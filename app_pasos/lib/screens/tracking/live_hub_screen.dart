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
import 'package:app_pasos/screens/training/run_workouts_screen.dart';
import 'package:app_pasos/screens/training/training_log_screen.dart';
import 'package:app_pasos/screens/training/gpx_upload_screen.dart';
import 'package:app_pasos/screens/gym/warmup_player_screen.dart';
import 'package:app_pasos/data/warmups.dart';
import 'package:app_pasos/utils/run_workout_format.dart';
import 'package:app_pasos/screens/run_features/plan_screen.dart';
import 'package:app_pasos/screens/run_features/segments_screen.dart';
import 'package:app_pasos/screens/run_features/shoes_screen.dart';
import 'package:app_pasos/screens/run_features/social_runs_screen.dart';
import 'package:app_pasos/screens/run_features/clubs_screen.dart';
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
    _loadSport();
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
          .get(Uri.parse('${ApiConfig.baseUrl}/tracking/sessions'), headers: {'Authorization': 'Bearer $token'})
          .timeout(ApiConfig.timeout);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final sessions = data['sessions'];
        if (sessions is List && mounted) {
          setState(() {
            _pastSessions = sessions.map((s) => Map<String, dynamic>.from(s as Map)).toList();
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
      messenger.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    }
  }

  Future<void> _openRunDetail(Map<String, dynamic> session) async {
    final deleted = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => RunDetailScreen(session: session)));
    if (deleted == true && mounted) _loadPastSessions();
  }

  Future<void> _openTrash() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const TrackingTrashScreen()));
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

  /// Devuelve la respuesta de /tracking/create (`roomCode` y, si es la carrera
  /// de un evento, `event`), o lanza con un mensaje apto para el usuario.
  Future<Map<String, dynamic>> _createTrackingSession({String title = 'Carrera en Vivo', String sport = 'run', Map<String, String>? eventRegistration}) async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) {
      throw Exception('Sesión no válida. Cierra sesión y vuelve a entrar.');
    }

    final response = await apiHttp
        .post(
          Uri.parse('${ApiConfig.baseUrl}/tracking/create'),
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
          body: json.encode({'title': title, 'sport': sport, 'isPublic': true, if (eventRegistration != null) 'eventRegistration': eventRegistration}),
        )
        .timeout(ApiConfig.timeout);

    debugPrint('[Tracking] POST /tracking/create → ${response.statusCode}');
    debugPrint('[Tracking] Body: ${response.body}');

    if (response.statusCode == 201) {
      final data = Map<String, dynamic>.from(json.decode(response.body) as Map);
      if (data['roomCode'] is String) return data;
      throw Exception('Respuesta del servidor inválida');
    }

    String serverMsg = '';
    try {
      serverMsg = (json.decode(response.body)['error'] ?? '').toString();
    } catch (_) {}

    if (response.statusCode == 401) {
      throw Exception(serverMsg.isNotEmpty ? '$serverMsg. Cierra sesión y vuelve a entrar.' : 'Sesión expirada. Cierra sesión y vuelve a entrar.');
    }
    // Inscripción no encontrada, sin confirmar, fuera del día…: el mensaje tal cual.
    if (eventRegistration != null && serverMsg.isNotEmpty) throw Exception(serverMsg);
    throw Exception(serverMsg.isNotEmpty ? 'El servidor rechazó la sala: $serverMsg' : 'Error del servidor (${response.statusCode})');
  }

  Future<_JoinCheck> _validateRoomCode(String code) async {
    final token = await _storage.read(key: 'auth_token');
    if (token == null) return _JoinCheck.notFound;

    final response = await apiHttp
        .post(
          Uri.parse('${ApiConfig.baseUrl}/tracking/join'),
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: AppTheme.error));
  }

  /// Modo de prueba (solo builds de desarrollo): elige el ritmo y arranca
  /// una carrera con GPS simulado, sin tener que salir a caminar.
  Future<void> _startSimulated() async {
    final pace = await showDialog<SimulatedPace>(
      context: context,
      builder:
          (ctx) => SimpleDialog(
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
              for (final p in SimulatedPace.values) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, p), child: Text(p.label)),
            ],
          ),
    );
    if (pace == null || !mounted) return;
    await _startAsRunner(simulation: pace);
  }

  /// Carrera de un evento del club con seguimiento en vivo: pide el código de
  /// inscripción y el documento (como en la web del evento). La carrera sale en
  /// el mapa del evento (/e/:slug/vivo) y el tiempo oficial se calcula por GPS.
  Future<void> _startEventRun() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final code = TextEditingController(text: prefs.getString('event_reg_code') ?? '');
    final doc = TextEditingController(text: prefs.getString('event_reg_doc') ?? '');
    var simulated = false;
    final ok = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (ctx, setLocal) => AlertDialog(
                  backgroundColor: AppTheme.surface,
                  title: const Text('Correr un evento'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Usa el código de tu inscripción (te llegó al inscribirte) y tu documento. '
                          'Saldrás en el mapa en vivo del evento y tu tiempo se calcula por GPS.',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: code,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(labelText: 'Código de inscripción', hintText: 'Ej. K7MP2QXA'),
                        ),
                        const SizedBox(height: 8),
                        TextField(controller: doc, decoration: const InputDecoration(labelText: 'Número de documento')),
                        if (GpsSimulator.isAvailable)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: simulated,
                            onChanged: (v) => setLocal(() => simulated = v ?? false),
                            title: const Text('GPS simulado (modo desarrollo)', style: TextStyle(fontSize: 13)),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                    ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Empezar')),
                  ],
                ),
          ),
    );
    final reg = {'code': code.text.trim().toUpperCase(), 'doc': doc.text.trim()};
    code.dispose();
    doc.dispose();
    if (ok != true || !mounted) return;
    if (reg['code']!.isEmpty || reg['doc']!.isEmpty) {
      _showError('Escribe el código de inscripción y tu documento');
      return;
    }
    await prefs.setString('event_reg_code', reg['code']!);
    await prefs.setString('event_reg_doc', reg['doc']!);
    if (!mounted) return;
    await _startAsRunner(simulation: simulated ? SimulatedPace.correr : null, eventRegistration: reg);
  }

  Future<void> _startAsRunner({SimulatedPace? simulation, Map<String, String>? eventRegistration}) async {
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
    // En un evento la ruta la pone el organizador.
    final choice =
        eventRegistration != null
            ? 'none'
            : await showDialog<String>(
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
                      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                      TextButton(onPressed: () => Navigator.pop(ctx, 'none'), child: const Text('Sin ruta')),
                      ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, 'gpx'), icon: const Icon(Icons.route), label: const Text('Cargar GPX')),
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
    var runSport = 'run';
    try {
      // El evento con dorsal siempre es carrera; si no, el deporte elegido arriba.
      final sport = eventRegistration != null || simulation != null || _sport == 'swim' ? 'run' : _sport;
      final created = await _createTrackingSession(
        title: simulation != null ? 'Prueba simulada' : (sport == 'ride' ? 'Salida en bici' : 'Carrera en Vivo'),
        sport: sport,
        eventRegistration: eventRegistration,
      );
      runSport = sport;
      roomCode = created['roomCode'] as String;
      final ev = created['event'];
      final route = ev is Map ? ev['plannedRoute'] : null;
      if (route is Map && route['points'] is List) {
        final pts = (route['points'] as List).map(GpxPoint.fromJson).whereType<GpxPoint>().toList();
        if (pts.length >= 2) plannedRoute = GpxRoute((route['name'] ?? 'Ruta del evento').toString(), pts);
      }
    } on Exception catch (e) {
      debugPrint('[Tracking] Error creando sala: $e');
      errorMsg = friendlyTrackingError(e);
    } catch (e) {
      errorMsg = 'No se pudo conectar con el servidor. ¿Está el backend activo?';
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
              sport: runSport,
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
    nameController.text = normalizeSpectatorName(lastName) ?? normalizeSpectatorName(context.read<AuthProvider>().user?.displayName) ?? '';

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
                    decoration: InputDecoration(labelText: 'Código de la sala', hintText: 'Código de 6 caracteres', errorText: codeError),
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
                TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancelar')),
                ElevatedButton(
                  onPressed: submit,
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary, foregroundColor: Colors.white),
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Esa carrera ya terminó: verás el recorrido completo, el resumen y el 3D')));
    }

    Navigator.push(context, MaterialPageRoute(builder: (_) => TrackingSpectatorScreen(roomCode: code, spectatorName: name)));
  }

  /// Deporte elegido arriba (se recuerda entre aperturas).
  String _sport = 'run';
  static const _sportPrefKey = 'sports_hub_sport';
  static const _sportIcons = {'run': Icons.directions_run, 'trail': Icons.terrain, 'ride': Icons.directions_bike, 'swim': Icons.pool};

  Future<void> _loadSport() async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString(_sportPrefKey);
    if (s != null && runWorkoutSports.containsKey(s) && mounted) setState(() => _sport = s);
  }

  Future<void> _setSport(String s) async {
    setState(() => _sport = s);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sportPrefKey, s);
  }

  String get _sportName => (runWorkoutSports[_sport] ?? '').toLowerCase();

  Widget _sportSelector() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          for (final e in runWorkoutSports.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: ValueKey('sport-${e.key}'),
                avatar: Icon(_sportIcons[e.key], size: 16),
                label: Text(e.value),
                selected: _sport == e.key,
                onSelected: (_) => _setSport(e.key),
              ),
            ),
        ],
      ),
    );
  }

  /// Rutinas, calentamiento y registro del deporte elegido.
  Widget _routinesSection() {
    final warmup = warmupForSport(_sport);
    return RowGroup(
      children: [
        NavRow(
          icon: Icons.list_alt,
          title: 'Mis rutinas de $_sportName',
          subtitle: switch (_sport) {
            'swim' => 'Series, técnica, estilos y «sales cada»',
            'ride' => 'Rodadas, series y subidas',
            'trail' => 'Rodajes, cuestas y fondos con desnivel',
            _ => 'Series, tempo, rodajes… y cómo mejoras',
          },
          onTap: () => pushScreen(context, RunWorkoutsScreen(sport: _sport)),
        ),
        NavRow(
          icon: Icons.self_improvement,
          title: 'Calentamiento',
          subtitle: '${warmup.title} · ~${warmup.minutes} min',
          onTap: () => pushScreen(context, WarmupPlayerScreen(warmup: warmup)),
        ),
        NavRow(
          icon: Icons.upload_file,
          title: 'Subir actividad',
          subtitle: 'Archivo .gpx o .fit de tu reloj',
          onTap: () => pushScreen(context, GpxUploadScreen(sport: _sport)),
        ),
        NavRow(
          icon: Icons.edit_note,
          title: 'Registrar a mano',
          subtitle: 'Tiempo, distancia y sensación',
          onTap: () => pushScreen(context, TrainingLogScreen(sport: _sport)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = _sport == 'run' || _sport == 'trail';
    final swim = _sport == 'swim';
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const PageHeader(title: 'Deportes', subtitle: 'Correr, trail, bici y natación'),
              _sportSelector(),
              // Clima, UV y aire antes de salir + puntos sin subir.
              const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: PendingUploadsBanner()),
              if (!swim) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: WeatherCard()),
              if (running) const TodayPlanCard(),
              if (running) ...[
                const SectionLabel('Correr con otros'),
                RowGroup(
                  children: [
                    NavRow(
                      icon: Icons.near_me_outlined,
                      title: 'Social runs cerca de ti',
                      subtitle: 'Salidas grupales y carreras',
                      onTap: () => pushScreen(context, const SocialRunsScreen()),
                    ),
                    NavRow(
                      icon: Icons.groups_outlined,
                      title: 'Clubes',
                      subtitle: 'Ranking, salidas y retos solidarios',
                      onTap: () => pushScreen(context, const ClubsScreen()),
                    ),
                  ],
                ),
              ],
              SectionLabel('Rutinas de $_sportName'),
              _routinesSection(),
              if (!swim) const SectionLabel('En vivo'),
              if (!swim)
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
                          label: Text(_sport == 'ride' ? 'Iniciar salida en vivo' : 'Iniciar carrera en vivo', style: const TextStyle(fontSize: 16)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 50,
                        child: OutlinedButton.icon(
                          onPressed: _isLoading ? null : _joinAsSpectator,
                          icon: const Icon(Icons.visibility_outlined, size: 20),
                          label: Text(_sport == 'ride' ? 'Seguir a alguien en vivo' : 'Seguir a un corredor'),
                        ),
                      ),
                      if (running) const SizedBox(height: 8),
                      if (running)
                        SizedBox(
                          height: 50,
                          child: OutlinedButton.icon(
                            key: const ValueKey('startEventRun'),
                            onPressed: _isLoading ? null : _startEventRun,
                            icon: const Icon(Icons.flag_outlined, size: 20),
                            label: const Text('Correr un evento (con dorsal)'),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text('Comparte tu GPS con un enlace o entra con un código de 6 caracteres.', style: AppTheme.bodySmall),
                      if (GpsSimulator.isAvailable && running)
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
              RowGroup(
                children: [
                  if (running)
                    NavRow(
                      icon: Icons.event_note_outlined,
                      title: 'Plan de carrera',
                      subtitle: '5K a maratón, día a día',
                      onTap: () => pushScreen(context, const PlanScreen()),
                    ),
                  NavRow(
                    icon: Icons.monitor_heart_outlined,
                    title: 'Entrenamiento',
                    subtitle: 'Carga, ritmos y todas tus sesiones',
                    onTap: () => pushScreen(context, const TrainingHubScreen()),
                  ),
                  if (!swim)
                    NavRow(
                      icon: Icons.terrain_outlined,
                      title: 'Segmentos',
                      subtitle: 'Rey de la montaña',
                      onTap: () => pushScreen(context, const SegmentsScreen()),
                    ),
                  if (running)
                    NavRow(
                      icon: Icons.do_not_step,
                      title: 'Zapatillas',
                      subtitle: 'Km y cuándo cambiarlas',
                      onTap: () => pushScreen(context, const ShoesScreen()),
                    ),
                  if (!swim)
                    NavRow(
                      icon: Icons.health_and_safety_outlined,
                      title: 'Seguridad SOS',
                      subtitle: 'Contactos y detección de caídas',
                      onTap: () => pushScreen(context, const SafetyScreen()),
                    ),
                ],
              ),
              if (!swim && _loadingSessions && _pastSessions.isEmpty)
                const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
              if (!swim && (_pastSessions.isNotEmpty || _trashCount > 0)) ...[
                SectionLabel(
                  'Mis carreras en vivo',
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
          if (_isLoading) Container(color: Colors.black54, child: const Center(child: CircularProgressIndicator())),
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
                Text(session['title'] ?? 'Carrera en vivo', style: AppTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  [_formatSessionDate(endedAt ?? session['startedAt']), if (active) 'EN CURSO', if (cheers > 0) '$cheers ánimos'].join(' · '),
                  style: AppTheme.bodySmall.copyWith(color: active ? AppTheme.primary : AppTheme.darkGrey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: distance.toStringAsFixed(2), style: AppTheme.counterMedium.copyWith(fontSize: 20)),
                TextSpan(text: ' km', style: AppTheme.mono(size: 11, color: AppTheme.grey)),
              ],
            ),
          ),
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
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _openRunDetail(session), child: card),
    );
  }
}

enum _JoinCheck { live, ended, notFound }
