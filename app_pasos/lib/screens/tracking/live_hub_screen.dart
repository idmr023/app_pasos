import 'package:app_pasos/utils/gpx.dart';
import 'package:app_pasos/utils/gpx_picker.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/error_messages.dart';
import 'package:app_pasos/widgets/location_permission_gate.dart';
import 'package:app_pasos/widgets/battery_optimization_prompt.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/utils/gps_simulator.dart';
import 'tracking_runner_screen.dart';
import 'tracking_spectator_screen.dart';
import 'tracking_trash_screen.dart';
import 'run_detail_screen.dart';
import 'package:app_pasos/services/tracking_trash_api.dart';
import 'package:app_pasos/config/http_client.dart';

class LiveHubScreen extends StatefulWidget {
  const LiveHubScreen({super.key});

  @override
  State<LiveHubScreen> createState() => _LiveHubScreenState();
}

class _LiveHubScreenState extends State<LiveHubScreen> {
  final _storage = const FlutterSecureStorage();
  bool _isLoading = false;
  List<Map<String, dynamic>> _pastSessions = [];
  int _trashCount = 0;
  bool _loadingSessions = false;

  @override
  void initState() {
    super.initState();
    _loadPastSessions();
    // Puntos de carreras anteriores que quedaron en el celular (la app se
    // cerró o no había señal al terminar): se suben en segundo plano.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<TrackingProvider>().uploadSavedLocations();
    });
  }

  Future<void> _loadPastSessions() async {
    if (_loadingSessions) return;
    setState(() => _loadingSessions = true);
    try {
      final token = await _storage.read(key: 'auth_token');
      if (token == null) return;
      final response = await apiHttp
          .get(
            Uri.parse('${ApiConfig.baseUrl}/tracking/sessions'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(ApiConfig.timeout);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final sessions = data['sessions'];
        if (sessions is List && mounted) {
          setState(() {
            _pastSessions =
                sessions
                    .map((s) => Map<String, dynamic>.from(s as Map))
                    .toList();
            _trashCount = (data['trashCount'] as num?)?.toInt() ?? 0;
          });
        }
      }
    } catch (e) {
      debugPrint('[Tracking] Error cargando historial: $e');
    } finally {
      if (mounted) setState(() => _loadingSessions = false);
    }
  }

  /// Mueve la carrera a la papelera (quita de la lista al instante) con
  /// "Deshacer". Si el servidor falla, la devuelve a su sitio.
  Future<void> _moveToTrash(Map<String, dynamic> session) async {
    final code = session['code']?.toString();
    if (code == null) return;
    final index = _pastSessions.indexOf(session);
    setState(() {
      _pastSessions.remove(session);
      _trashCount++;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await TrackingTrashApi.moveToTrash(code);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Movida a la papelera (15 días para recuperarla)'),
            action: SnackBarAction(
              label: 'Deshacer',
              onPressed: () async {
                try {
                  await TrackingTrashApi.restore(code);
                } catch (_) {}
                if (mounted) _loadPastSessions();
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pastSessions.insert(index.clamp(0, _pastSessions.length), session);
        _trashCount = (_trashCount - 1).clamp(0, 1 << 30);
      });
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _openRunDetail(Map<String, dynamic> session) async {
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RunDetailScreen(session: session)),
    );
    if (deleted == true && mounted) _loadPastSessions();
  }

  Future<void> _openTrash() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const TrackingTrashScreen()),
    );
    if (mounted) _loadPastSessions();
  }

  String _formatSessionDate(dynamic isoDate) {
    try {
      final date = DateTime.parse(isoDate.toString()).toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '${two(date.day)}/${two(date.month)} ${two(date.hour)}:${two(date.minute)}';
    } catch (_) {
      return '';
    }
  }

  /// Devuelve el roomCode creado, o lanza con un mensaje apto para el usuario.
  Future<String> _createTrackingSession({String title = 'Carrera en Vivo'}) async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) {
      throw Exception('Sesión no válida. Cierra sesión y vuelve a entrar.');
    }

    final response = await apiHttp
        .post(
          Uri.parse('${ApiConfig.baseUrl}/tracking/create'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: json.encode({'title': title, 'isPublic': true}),
        )
        .timeout(ApiConfig.timeout);

    debugPrint('[Tracking] POST /tracking/create → ${response.statusCode}');
    debugPrint('[Tracking] Body: ${response.body}');

    if (response.statusCode == 201) {
      final data = json.decode(response.body);
      final code = data['roomCode'] as String?;
      if (code != null) return code;
      throw Exception('Respuesta del servidor inválida');
    }

    String serverMsg = '';
    try {
      serverMsg = (json.decode(response.body)['error'] ?? '').toString();
    } catch (_) {}

    if (response.statusCode == 401) {
      throw Exception(
        serverMsg.isNotEmpty
            ? '$serverMsg. Cierra sesión y vuelve a entrar.'
            : 'Sesión expirada. Cierra sesión y vuelve a entrar.',
      );
    }
    throw Exception(
      serverMsg.isNotEmpty
          ? 'El servidor rechazó la sala: $serverMsg'
          : 'Error del servidor (${response.statusCode})',
    );
  }

  Future<bool> _validateRoomCode(String code) async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) return false;

    final response = await apiHttp
        .post(
          Uri.parse('${ApiConfig.baseUrl}/tracking/join'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: json.encode({'roomCode': code}),
        )
        .timeout(ApiConfig.timeout);

    debugPrint('[Tracking] POST /tracking/join → ${response.statusCode}');
    return response.statusCode == 200;
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppTheme.error),
    );
  }

  /// Modo de prueba (solo builds de desarrollo): elige el ritmo y arranca
  /// una carrera con GPS simulado, sin tener que salir a caminar.
  Future<void> _startSimulated() async {
    final pace = await showDialog<SimulatedPace>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Recorrido simulado'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Genera puntos GPS falsos (con ruido realista) desde tu última '
              'ubicación conocida. Si cargas un GPX, sigue esa ruta. Todo lo '
              'demás es real: km, subida al servidor y mapa del espectador.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          for (final p in SimulatedPace.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, p),
              child: Text(p.label),
            ),
        ],
      ),
    );
    if (pace == null || !mounted) return;
    await _startAsRunner(simulation: pace);
  }

  Future<void> _startAsRunner({SimulatedPace? simulation}) async {
    // Crear sesión real en el backend para obtener un roomCode válido
    // y arrancar la grabación de inmediato (sin elegir meta previa).
    // Antes de crear la sala: verificar GPS/permisos y explicar lo que falte.
    if (_isLoading) return;
    setState(() => _isLoading = true);
    if (simulation == null) {
      final canTrack = await ensureTrackingLocationAccess(context);
      if (!mounted) return;
      if (!canTrack) {
        setState(() => _isLoading = false);
        return;
      }
      // Sin cable, el ahorro de batería de Android puede cortar el GPS o los
      // datos a mitad de carrera. Se ofrece la excepción (nunca bloquea).
      await ensureBatteryOptimizationExemption(context);
      if (!mounted) return;
    }
    // Ruta planificada opcional (.gpx): los espectadores verán cuánto falta.
    final choice = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: AppTheme.surface,
            title: const Text('¿Tienes la ruta en GPX?'),
            content: const Text(
              'Si la cargas, tus espectadores verán el recorrido completo, cuánto llevas y cuánto falta. '
              'También puedes cargarla después desde la carrera.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'none'),
                child: const Text('Sin ruta'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'gpx'),
                icon: const Icon(Icons.route),
                label: const Text('Cargar GPX'),
              ),
            ],
          ),
    );
    if (!mounted) return;
    if (choice == null) {
      setState(() => _isLoading = false);
      return;
    }
    GpxRoute? plannedRoute;
    if (choice == 'gpx') {
      plannedRoute = await pickGpxRoute(context);
      if (!mounted) return;
      if (plannedRoute == null) {
        setState(() => _isLoading = false);
        return;
      }
    }
    String? roomCode;
    String? errorMsg;
    try {
      roomCode = await _createTrackingSession(
        title: simulation == null ? 'Carrera en Vivo' : 'Prueba simulada',
      );
    } on Exception catch (e) {
      debugPrint('[Tracking] Error creando sala: $e');
      errorMsg = friendlyTrackingError(e);
    } catch (e) {
      errorMsg =
          'No se pudo conectar con el servidor. ¿Está el backend activo?';
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (roomCode == null) {
      _showError(errorMsg ?? 'No se pudo crear la sala de tracking');
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => TrackingRunnerScreen(
              roomCode: roomCode!,
              isRunner: true,
              goalDistance: 0, // Sin meta: se muestra la distancia en vivo
              plannedRoute: plannedRoute,
              simulation: simulation,
            ),
      ),
    ).then((_) => _loadPastSessions());
  }

  Future<void> _joinAsSpectator() async {
    final codeController = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Unirse a Sala en Vivo'),
          content: TextField(
            controller: codeController,
            decoration: const InputDecoration(
              hintText: 'Código de 6 caracteres',
            ),
            keyboardType: TextInputType.text,
            maxLength: 6,
            textCapitalization: TextCapitalization.characters,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                final code = codeController.text.trim().toUpperCase();
                if (code.length == 6) {
                  Navigator.of(dialogContext).pop(code);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Unirse'),
            ),
          ],
        );
      },
    );

    if (code == null || code.length != 6) return;

    // Validar que la sala existe y está activa antes de navegar
    setState(() => _isLoading = true);
    bool valid = false;
    try {
      valid = await _validateRoomCode(code);
    } catch (e) {
      _showError('No se pudo conectar con el servidor');
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (!valid) {
      _showError('Sala no encontrada o ya finalizó');
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TrackingSpectatorScreen(roomCode: code),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    Icons.live_tv,
                    size: 120,
                    color: AppTheme.primary.withValues(alpha: 0.5),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Live Track & Support',
                    style: AppTheme.headlineLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Comparte tu carrera en tiempo real con amigos y familiares',
                    style: AppTheme.bodyMedium.copyWith(color: AppTheme.grey),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 48),
                  ElevatedButton.icon(
                    onPressed: _isLoading ? null : () => _startAsRunner(),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 56),
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 2,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 24),
                    label: const Text(
                      'Iniciar mi seguimiento',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (GpsSimulator.isAvailable) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: const ValueKey('startSimulatedRun'),
                      onPressed: _isLoading ? null : _startSimulated,
                      icon: const Icon(Icons.science_outlined, size: 18),
                      label: const Text('Probar con recorrido simulado (modo desarrollo)'),
                    ),
                  ],
                  const SizedBox(height: 24),
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : _joinAsSpectator,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 56),
                      foregroundColor: AppTheme.primary,
                      side: const BorderSide(color: AppTheme.primary, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 2,
                    ),
                    icon: const Icon(Icons.person_search, size: 24),
                    label: const Text(
                      'Unirme como espectador',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 48),
                  Text(
                    'O ingresa un código de 6 caracteres',
                    style: AppTheme.bodySmall.copyWith(
                      color: AppTheme.darkGrey,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  // --- Historial de carreras del usuario ---
                  if (_loadingSessions && _pastSessions.isEmpty) ...[
                    const SizedBox(height: 32),
                    const CircularProgressIndicator(),
                  ],
                  if (_pastSessions.isNotEmpty || _trashCount > 0) ...[
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Mis carreras',
                            style: AppTheme.titleMedium.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _openTrash,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: Text(
                            _trashCount > 0
                                ? 'Papelera ($_trashCount)'
                                : 'Papelera',
                          ),
                        ),
                      ],
                    ),
                    if (_pastSessions.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Toca para ver el detalle · desliza a la izquierda para eliminar',
                          style: AppTheme.bodySmall.copyWith(
                            color: AppTheme.darkGrey,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    ..._pastSessions.take(10).map((session) {
                      final distance =
                          (session['totalDistance'] as num?)?.toDouble() ?? 0;
                      final status = session['status'] ?? '';
                      final endedAt = session['endedAt'];
                      final card = Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color:
                                status == 'active'
                                    ? AppTheme.primary.withValues(alpha: 0.4)
                                    : Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              status == 'active'
                                  ? Icons.live_tv
                                  : Icons.check_circle_outline,
                              size: 20,
                              color:
                                  status == 'active'
                                      ? AppTheme.primary
                                      : AppTheme.grey,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    session['title'] ?? 'Carrera en Vivo',
                                    style: AppTheme.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    _formatSessionDate(
                                      endedAt ?? session['startedAt'],
                                    ),
                                    style: AppTheme.bodySmall.copyWith(
                                      color: AppTheme.darkGrey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${distance.toStringAsFixed(2)} km',
                                  style: AppTheme.bodyMedium.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary,
                                  ),
                                ),
                                if (((session['cheersCount'] as num?) ?? 0) > 0)
                                  Text(
                                    '🔥 ${session['cheersCount']} ánimos',
                                    style: AppTheme.bodySmall.copyWith(
                                      color: Colors.white70,
                                    ),
                                  ),
                                Text(
                                  status == 'active'
                                      ? 'En curso'
                                      : 'Finalizada',
                                  style: AppTheme.bodySmall.copyWith(
                                    color:
                                        status == 'active'
                                            ? AppTheme.primary
                                            : AppTheme.darkGrey,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                      // Una carrera en curso no se elimina (el servidor da 409).
                      if (status == 'active') return card;
                      final tappable = GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _openRunDetail(session),
                        child: card,
                      );
                      return Dismissible(
                        key: ValueKey('run-${session['code']}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.only(right: 20),
                          alignment: Alignment.centerRight,
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.delete_outline,
                            color: Colors.white,
                          ),
                        ),
                        onDismissed: (_) => _moveToTrash(session),
                        child: tappable,
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          if (_isLoading)
            Container(
              color: Colors.black54,
              child: const Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}
