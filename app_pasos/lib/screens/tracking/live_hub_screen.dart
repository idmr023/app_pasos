import 'package:app_pasos/utils/gpx.dart';
import 'package:app_pasos/utils/gpx_picker.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:app_pasos/widgets/pending_uploads_banner.dart';
import 'package:app_pasos/widgets/weather_card.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/services/error_messages.dart';
import 'package:app_pasos/widgets/location_permission_gate.dart';
import 'package:app_pasos/widgets/battery_optimization_prompt.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/utils/gps_simulator.dart';
import 'package:app_pasos/widgets/ui_kit.dart';
import 'package:app_pasos/widgets/today_plan_card.dart';
import 'package:app_pasos/screens/training/training_hub_screen.dart';
import 'package:app_pasos/screens/run_features/plan_screen.dart';
import 'package:app_pasos/screens/run_features/segments_screen.dart';
import 'package:app_pasos/screens/run_features/shoes_screen.dart';
import 'package:app_pasos/screens/run_features/safety_screen.dart';
import 'tracking_runner_screen.dart';
import 'tracking_spectator_screen.dart';
import 'tracking_trash_screen.dart';
import 'run_detail_screen.dart';
import 'package:app_pasos/services/tracking_trash_api.dart';
import 'package:app_pasos/config/http_client.dart';
import 'package:app_pasos/providers/auth_provider.dart';
import 'package:app_pasos/utils/spectator_name.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  Future<_JoinCheck> _validateRoomCode(String code) async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) return _JoinCheck.notFound;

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
    if (response.statusCode == 200) {
      try {
        if (json.decode(response.body)['ended'] == true) return _JoinCheck.ended;
      } catch (_) {}
      return _JoinCheck.live;
    }
    // Servidor anterior a este cambio: 400 = sala existente pero finalizada.
    if (response.statusCode == 400) return _JoinCheck.ended;
    return _JoinCheck.notFound;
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
    final nameController = TextEditingController();
    // Precargar el último nombre usado o el del perfil.
    String? lastName;
    try {
      lastName = (await SharedPreferences.getInstance()).getString(spectatorNamePrefKey);
    } catch (_) {}
    if (!mounted) return;
    nameController.text = normalizeSpectatorName(lastName) ??
        normalizeSpectatorName(context.read<AuthProvider>().user?.displayName) ??
        '';

    final result = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) {
        String? codeError, nameError;
        return StatefulBuilder(
          builder: (ctx, setDialog) {
            void submit() {
              final code = codeController.text.trim().toUpperCase();
              final name = normalizeSpectatorName(nameController.text);
              setDialog(() {
                codeError = code.length == 6 ? null : 'El código tiene 6 caracteres';
                nameError = name == null ? 'Escribe tu nombre (mínimo 2 letras)' : null;
              });
              if (codeError == null && name != null) {
                Navigator.of(dialogContext).pop((code, name));
              }
            }

            return AlertDialog(
              backgroundColor: AppTheme.surface,
              title: const Text('Unirse a Sala en Vivo'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    key: const ValueKey('joinCodeField'),
                    controller: codeController,
                    decoration: InputDecoration(
                      labelText: 'Código de la sala',
                      hintText: 'Código de 6 caracteres',
                      errorText: codeError,
                    ),
                    keyboardType: TextInputType.text,
                    maxLength: 6,
                    textCapitalization: TextCapitalization.characters,
                  ),
                  TextField(
                    key: const ValueKey('joinNameField'),
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: 'Tu nombre',
                      helperText: 'El corredor verá y escuchará quién lo anima',
                      errorText: nameError,
                      prefixIcon: const Icon(Icons.person_outline),
                    ),
                    maxLength: spectatorNameMax,
                    textCapitalization: TextCapitalization.words,
                    onSubmitted: (_) => submit(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                ElevatedButton(
                  onPressed: submit,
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
      },
    );
    codeController.dispose();
    nameController.dispose();

    if (result == null) return;
    final (code, name) = result;
    try {
      await (await SharedPreferences.getInstance()).setString(spectatorNamePrefKey, name);
    } catch (_) {}

    // Validar que la sala existe antes de navegar (las finalizadas también
    // se pueden abrir: se ven en modo repetición con resumen y 3D).
    setState(() => _isLoading = true);
    _JoinCheck check = _JoinCheck.notFound;
    try {
      check = await _validateRoomCode(code);
    } catch (e) {
      _showError('No se pudo conectar con el servidor');
      if (mounted) setState(() => _isLoading = false);
      return;
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (check == _JoinCheck.notFound) {
      _showError('Sala no encontrada');
      return;
    }
    if (check == _JoinCheck.ended) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Esa carrera ya terminó: verás el recorrido completo, el resumen y el 3D')),
      );
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TrackingSpectatorScreen(roomCode: code, spectatorName: name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const PageHeader(title: 'Correr', subtitle: 'En vivo, plan y entrenamiento'),
              // Clima, UV y aire antes de salir + puntos sin subir.
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [WeatherCard(), PendingUploadsBanner()]),
              ),
              const TodayPlanCard(),
              const SectionLabel('En vivo'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: _isLoading ? null : () => _startAsRunner(),
                        icon: const Icon(Icons.play_arrow, size: 22),
                        label: const Text('Iniciar carrera en vivo', style: TextStyle(fontSize: 16)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: _isLoading ? null : _joinAsSpectator,
                        icon: const Icon(Icons.visibility_outlined, size: 20),
                        label: const Text('Seguir a un corredor'),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Comparte tu GPS con un enlace o entra con un código de 6 caracteres.',
                      style: AppTheme.bodySmall,
                    ),
                    if (GpsSimulator.isAvailable)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const ValueKey('startSimulatedRun'),
                          onPressed: _isLoading ? null : _startSimulated,
                          icon: const Icon(Icons.science_outlined, size: 18),
                          label: const Text('Probar con recorrido simulado (modo desarrollo)'),
                        ),
                      ),
                  ],
                ),
              ),
              const SectionLabel('Entrenar'),
              RowGroup(children: [
                NavRow(icon: Icons.event_note_outlined, title: 'Plan de carrera', subtitle: '5K a maratón, día a día', onTap: () => pushScreen(context, const PlanScreen())),
                NavRow(icon: Icons.monitor_heart_outlined, title: 'Entrenamiento', subtitle: 'Carga, ritmos, rutinas de correr y .gpx', onTap: () => pushScreen(context, const TrainingHubScreen())),
                NavRow(icon: Icons.terrain_outlined, title: 'Segmentos', subtitle: 'Rey de la montaña', onTap: () => pushScreen(context, const SegmentsScreen())),
                NavRow(icon: Icons.do_not_step, title: 'Zapatillas', subtitle: 'Km y cuándo cambiarlas', onTap: () => pushScreen(context, const ShoesScreen())),
                NavRow(icon: Icons.health_and_safety_outlined, title: 'Seguridad SOS', subtitle: 'Contactos y detección de caídas', onTap: () => pushScreen(context, const SafetyScreen())),
              ]),
              if (_loadingSessions && _pastSessions.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_pastSessions.isNotEmpty || _trashCount > 0) ...[
                SectionLabel(
                  'Mis carreras',
                  trailing: TextButton.icon(
                    onPressed: _openTrash,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(_trashCount > 0 ? 'Papelera ($_trashCount)' : 'Papelera'),
                  ),
                ),
                if (_pastSessions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('Toca para ver el detalle · desliza a la izquierda para eliminar', style: AppTheme.bodySmall),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(children: [for (final session in _pastSessions.take(10)) _sessionRow(session)]),
                ),
              ],
            ],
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

  Widget _sessionRow(Map<String, dynamic> session) {
    final distance = (session['totalDistance'] as num?)?.toDouble() ?? 0;
    final status = session['status'] ?? '';
    final active = status == 'active';
    final endedAt = session['endedAt'];
    final cheers = (session['cheersCount'] as num?) ?? 0;
    final card = Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: active ? AppTheme.accentPanel() : AppTheme.panel(),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  session['title'] ?? 'Carrera en vivo',
                  style: AppTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    _formatSessionDate(endedAt ?? session['startedAt']),
                    if (active) 'EN CURSO',
                    if (cheers > 0) '$cheers ánimos',
                  ].join(' · '),
                  style: AppTheme.bodySmall.copyWith(color: active ? AppTheme.primary : AppTheme.darkGrey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text.rich(TextSpan(children: [
            TextSpan(text: distance.toStringAsFixed(2), style: AppTheme.counterMedium.copyWith(fontSize: 20)),
            TextSpan(text: ' km', style: AppTheme.mono(size: 11, color: AppTheme.grey)),
          ])),
        ],
      ),
    );
    // Una carrera en curso no se elimina (el servidor da 409).
    if (active) return card;
    return Dismissible(
      key: ValueKey('run-${session['code']}'),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.only(right: 20),
        alignment: Alignment.centerRight,
        color: AppTheme.error,
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => _moveToTrash(session),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _openRunDetail(session),
        child: card,
      ),
    );
  }
}

enum _JoinCheck { live, ended, notFound }
