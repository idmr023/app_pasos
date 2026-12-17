import 'dart:convert';
import '../../utils/live_speed.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/screens/tracking/route_3d_screen.dart';
import 'package:app_pasos/screens/tracking/runner_safety_controls.dart';
import 'package:app_pasos/screens/run_features/record_celebration.dart';
import 'package:app_pasos/services/route_3d_export.dart';
import 'package:app_pasos/config/api.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:app_pasos/widgets/tracking_notice_listener.dart';
import 'package:app_pasos/widgets/power_up_bar.dart';
import 'package:app_pasos/widgets/power_up_burst_overlay.dart';
import 'package:app_pasos/models/power_up.dart';
import 'package:app_pasos/screens/share_aura/cover_editor_screen.dart';
import 'package:app_pasos/services/error_messages.dart';
import 'package:app_pasos/utils/gpx.dart';
import 'package:app_pasos/utils/gpx_picker.dart';
import 'package:app_pasos/utils/gps_simulator.dart';
import 'package:app_pasos/widgets/pocket_lock_overlay.dart';
import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/widgets/runner_map_views.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import 'package:app_pasos/config/http_client.dart';

class TrackingRunnerScreen extends StatefulWidget {
  final String roomCode;
  final bool isRunner;
  final double goalDistance; // Meta en km (0 = sin meta)
  final GpxRoute? plannedRoute; // Ruta .gpx elegida antes de empezar
  final SimulatedPace? simulation; // != null: GPS simulado (modo desarrollo)
  final String sport; // 'run' | 'trail' | 'ride': en bici se muestra km/h

  const TrackingRunnerScreen({
    super.key,
    required this.roomCode,
    required this.isRunner,
    this.goalDistance = 5.0,
    this.plannedRoute,
    this.simulation,
    this.sport = 'run',
  });

  @override
  State<TrackingRunnerScreen> createState() => _TrackingRunnerScreenState();
}

class _TrackingRunnerScreenState extends State<TrackingRunnerScreen> {
  final TextEditingController _messageController = TextEditingController();
  String? _startError;
  bool _starting = true;
  bool _pocketLocked = false;
  // Referencia cacheada: en dispose() no se puede usar context.read.
  late final TrackingProvider _tracking;

  @override
  void initState() {
    super.initState();
    _tracking = context.read<TrackingProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startTracking();
    });
  }

  Future<void> _startTracking() async {
    setState(() {
      _starting = true;
      _startError = null;
    });
    final provider = context.read<TrackingProvider>();
    try {
      await provider.startAsRunner(
        widget.roomCode,
        widget.goalDistance,
        widget.isRunner,
        plannedRoute: widget.plannedRoute,
        simulation: widget.simulation,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _startError = friendlyTrackingError(e));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _retry() {
    _startTracking();
  }

  void _backToHub() {
    Navigator.pop(context);
  }

  Future<bool> _confirmExit() async {
    final distanceKm = context.read<TrackingProvider>().currentDistance;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Detener el tracking'),
          content: Text(
            '¿Salir y detener el seguimiento en vivo?\n\n'
            'Se guardarán tus ${distanceKm.toStringAsFixed(2)} km '
            'y verás el resumen de la carrera.',
          ),
          actions: [
            TextButton(
              key: const ValueKey('runnerExitCancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Quedarme'),
            ),
            TextButton(
              key: const ValueKey('runnerExitConfirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Salir'),
            ),
          ],
        );
      },
    );
    return result == true;
  }

  /// Flujo único de salida (back y botón ⏹): confirma, cierra la sesión
  /// en el backend (guardado determinista), muestra el resumen y sale.
  Future<void> _exitFlow() async {
    final confirmed = await _confirmExit();
    if (!confirmed || !mounted) return;

    final provider = context.read<TrackingProvider>();
    final navigator = Navigator.of(context);

    // 1) Detener GPS/socket y capturar stats locales ANTES de cualquier reset
    provider.stopTracking();
    final localDistance = provider.currentDistance;
    final localElapsed = provider.elapsedTime;
    final routePoints = List<LatLng>.of(provider.routePoints);
    // Mismo filtro que routePoints: alineados para colorear por ritmo en 3D.
    final routeTimes = LiveRouteSnapshot.timesOf(provider.locations);
    // Fallback del recap de ánimos si el cierre en backend falla.
    final localCheers = <String, dynamic>{
      'total': provider.cheersTotal,
      'supporters': provider.cheersSupporters,
      'topSupporters': [
        if (provider.topSupporter != null) provider.topSupporter,
      ],
    };

    // 2) Entregar los puntos guardados sin señal y cerrar la sesión en el
    //    backend (persiste totalDistance/avgSpeed/...). Si no hay red, el
    //    servidor la cierra solo tras 20 min sin conexión.
    Map<String, dynamic>? serverStats;
    if (!mounted) return;
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    _showClosingDialog(); // sin await: se cierra tras la petición
    await provider.flushPendingLocations();
    serverStats = await _closeSessionOnBackend(localDistance);
    rootNavigator.pop(); // cierra el diálogo de "Guardando..."

    // 3) Liberar socket y resetear estado
    provider.leaveRoom();

    // 4) Resumen final: stats del server si están; si no, calculadas locally
    final elapsedSec = localElapsed.inSeconds;
    final serverDistance = (serverStats?['totalDistance'] as num?)?.toDouble();
    // El acumulado local es la referencia: incluye tramos que quizá no
    // llegaron al servidor por falta de señal.
    var distanceKm =
        (serverDistance != null && serverDistance > localDistance)
            ? serverDistance
            : localDistance;
    var avgPace = (serverStats?['avgPace'] as num?)?.toDouble() ?? 0;
    var avgSpeed = (serverStats?['avgSpeed'] as num?)?.toDouble() ?? 0;
    if (avgSpeed <= 0 && distanceKm > 0 && elapsedSec > 0) {
      avgSpeed = distanceKm / (elapsedSec / 3600);
    }
    if (avgPace <= 0 && distanceKm > 0 && elapsedSec > 0) {
      avgPace = (elapsedSec / 60) / distanceKm;
    }

    // Récords personales: confeti + voz + medalla antes del resumen.
    final newRecords = ((serverStats?['newRecords'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => NewRecord.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    if (mounted && newRecords.isNotEmpty) {
      await showRecordCelebration(context, newRecords);
    }

    if (mounted) {
      await _showSummaryDialog(
        achievements: serverStats,
        distanceKm: distanceKm,
        elapsed: localElapsed,
        avgPace: avgPace,
        avgSpeed: avgSpeed,
        routePoints: routePoints,
        routeTimes: routeTimes,
        cheers:
            serverStats?['cheers'] is Map
                ? Map<String, dynamic>.from(serverStats!['cheers'] as Map)
                : localCheers,
      );
    }

    // 5) Volver al hub
    if (mounted) navigator.pop();
  }

  Future<void> _showClosingDialog() async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (dialogContext) => const AlertDialog(
            backgroundColor: AppTheme.surface,
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Expanded(child: Text('Guardando tu carrera...')),
              ],
            ),
          ),
    );
  }

  Future<Map<String, dynamic>?> _closeSessionOnBackend(
    double localDistanceKm,
  ) async {
    final token = await const FlutterSecureStorage().read(key: 'auth_token');
    if (token == null) return null;
    // Hasta 3 intentos: en la meta la señal puede ser mala.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final response = await apiHttp
            .post(
              Uri.parse(
                '${ApiConfig.baseUrl}/tracking/${widget.roomCode}/close',
              ),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: json.encode({
                'totalDistance': double.parse(
                  localDistanceKm.toStringAsFixed(3),
                ),
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode != 200) return null;
        final data = json.decode(response.body);
        final session = data['session'];
        if (session is Map<String, dynamic>) {
          // El recap de ánimos viene junto a la sesión en la respuesta de /close.
          return {
            ...session,
            'cheers': data['cheers'],
            // Récords, segmentos, zapatilla y plan (runPostProcess en el backend).
            'newRecords': data['newRecords'],
            'segments': data['segments'],
            'shoe': data['shoe'],
            'plan': data['plan'],
            // Carrera de un evento: tiempo oficial por GPS (services/eventLive.js).
            'event': data['event'],
          };
        }
        return null;
      } catch (e) {
        debugPrint(
          '[Tracking] Error cerrando sesión (intento ${attempt + 1}): $e',
        );
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return null;
  }

  void _openFullMap() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const _FullRunnerMapScreen()),
    );
  }

  Future<void> _pickRoute() async {
    final route = await pickGpxRoute(context);
    if (route == null || !mounted) return;
    final error = await context.read<TrackingProvider>().uploadPlannedRoute(
      route,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ??
              'Ruta "${route.name}" (${route.totalKm.toStringAsFixed(1)} km) compartida con tus espectadores',
        ),
        backgroundColor: error == null ? null : AppTheme.error,
      ),
    );
  }

  Future<void> _showSummaryDialog({
    Map<String, dynamic>? achievements,
    required double distanceKm,
    required Duration elapsed,
    required double avgPace,
    required double avgSpeed,
    List<LatLng> routePoints = const [],
    List<DateTime?> routeTimes = const [],
    Map<String, dynamic>? cheers,
  }) async {
    if (!mounted) return;
    final cheersTotal = (cheers?['total'] as num?)?.toInt() ?? 0;
    final cheersSupporters = (cheers?['supporters'] as num?)?.toInt() ?? 0;
    final cheersTitle =
        cheersTotal > 0
            ? '🔥 $cheersTotal ${cheersTotal == 1 ? 'ánimo' : 'ánimos'} de '
                '$cheersSupporters ${cheersSupporters == 1 ? 'amigo' : 'amigos'}'
            : null;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text(
            '¡Carrera finalizada!',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.emoji_events,
                  size: 56,
                  color: AppTheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  '${distanceKm.toStringAsFixed(2)} km',
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Tiempo: ${_formatDuration(elapsed)}',
                  style: AppTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${liveSpeedOrPace(avgPace, widget.sport).label}: ${liveSpeedOrPace(avgPace, widget.sport).value}',
                  style: AppTheme.bodyMedium,
                ),
                if (cheersTotal > 0) ...[
                  const SizedBox(height: 16),
                  _CheersRecap(cheers: cheers!, title: cheersTitle!),
                ],
                ..._achievementLines(achievements),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                final paceText =
                    avgPace <= 0 ? '' : (widget.sport == 'ride' ? liveSpeedOrPace(avgPace, 'ride').value : '${_formatPace(avgPace)} min/km');
                final intro = widget.sport == 'ride' ? '¡Terminé mi salida en bici! 🚴' : '¡Terminé mi carrera! 🏃‍♂️';
                Share.share(
                  '$intro '
                  '${distanceKm.toStringAsFixed(2)} km en '
                  '${_formatDuration(elapsed)}'
                  '${paceText.isNotEmpty ? ' ($paceText)' : ''}'
                  '${cheersTitle != null ? ' con $cheersTitle' : ''}',
                );
              },
              child: const Text('Compartir'),
            ),
            if (routePoints.length >= 2)
              TextButton.icon(
                key: const ValueKey('runnerSummary3d'),
                icon: const Icon(Icons.view_in_ar, size: 18),
                label: const Text('Ver en 3D'),
                onPressed: () {
                  Navigator.of(dialogContext).push(
                    MaterialPageRoute(
                      builder: (_) => Route3DScreen(
                        roomCode: widget.roomCode,
                        points: routePoints,
                        times: routeTimes.length == routePoints.length ? routeTimes : null,
                        stats: Route3DStats(
                          title: 'Mi carrera',
                          date: DateTime.now().subtract(elapsed),
                          distanceKm: distanceKm,
                          duration: elapsed,
                        ),
                      ),
                    ),
                  );
                },
              ),
            TextButton.icon(
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('Crear portada'),
              onPressed: () {
                Navigator.of(dialogContext).push(
                  MaterialPageRoute(
                    builder:
                        (_) => CoverEditorScreen.forRun(
                          distanceKm: distanceKm,
                          duration: elapsed,
                          pace: avgPace > 0 ? _formatPace(avgPace) : null,
                          routePoints: routePoints,
                          routeTimes: routeTimes,
                          cheers: cheers,
                          title: cheersTitle ?? 'Carrera en vivo',
                          date: DateTime.now(),
                        ),
                  ),
                );
              },
            ),
            FilledButton(
              key: const ValueKey('runnerSummaryDone'),
              onPressed: () => Navigator.of(dialogContext).pop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Listo'),
            ),
          ],
        );
      },
    );
  }

  /// Segmentos, zapatilla y plan logrados en la carrera (respuesta de /close).
  List<Widget> _achievementLines(Map<String, dynamic>? a) {
    if (a == null) return const [];
    final lines = <Widget>[];
    Widget line(String text, Color color) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(text, textAlign: TextAlign.center, style: AppTheme.bodySmall.copyWith(color: color)),
        );
    for (final sg in ((a['segments'] as List?) ?? const []).whereType<Map>()) {
      final rank = (sg['rank'] as num?)?.toInt() ?? 0;
      final t = _formatDuration(Duration(seconds: (sg['elapsedSec'] as num?)?.toInt() ?? 0));
      lines.add(line(
        rank == 1
            ? '👑 ¡Eres el rey de "${sg['name']}"! ($t)'
            : '⛰️ "${sg['name']}": $t · puesto #$rank${sg['isPR'] == true ? ' · tu mejor 💪' : ''}',
        rank == 1 ? AppTheme.gold : AppTheme.tertiary,
      ));
    }
    final ev = a['event'];
    if (ev is Map && ev['time'] != null) {
      lines.add(line('🏁 Tiempo oficial por GPS: ${ev['time']}${ev['bib'] != null ? ' · dorsal #${ev['bib']}' : ''}', AppTheme.gold));
    }
    final plan = a['plan'];
    if (plan is Map) {
      lines.add(line('📅 Sesión del plan completada: ${plan['title']} ✅', AppTheme.primary));
    }
    final shoe = a['shoe'];
    if (shoe is Map) {
      final status = shoe['status'];
      lines.add(line(
        status == 'replace'
            ? '👟 ${shoe['name']}: ${shoe['totalKm']} km. ¡Hora de cambiarlas!'
            : status == 'warn'
                ? '👟 ${shoe['name']}: ${shoe['totalKm']} km. Se están gastando.'
                : '👟 ${shoe['name']}: ${shoe['totalKm']} km',
        status == 'ok' ? AppTheme.grey : AppTheme.gold,
      ));
    }
    if (lines.isNotEmpty) lines.insert(0, const SizedBox(height: 10));
    return lines;
  }

  @override
  void dispose() {
    _messageController.dispose();
    // Asegurar liberación de socket/GPS si la pantalla se destruye por
    // cualquier vía (error, navegación externa, etc.). leaveRoom es idempotente.
    _tracking.leaveRoom(notify: false);
    super.dispose();
  }

  String _formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = twoDigits(d.inHours);
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    if (d.inHours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _formatPace(double paceMinPerKm) {
    if (paceMinPerKm <= 0 || !paceMinPerKm.isFinite) return '--';
    final totalSeconds = (paceMinPerKm * 60).round();
    final min = totalSeconds ~/ 60;
    final sec = totalSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    context.read<TrackingProvider>().sendMessage(text);
    _messageController.clear();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_pocketLocked) return; // en modo bolsillo el "atrás" no hace nada
        await _exitFlow();
      },
      child: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              title: const Text('Tracking en Curso'),
              actions: [
                IconButton(
                  icon: const Icon(Icons.lock_outline),
                  tooltip: 'Modo bolsillo (bloquear pantalla)',
                  onPressed:
                      _starting || _startError != null
                          ? null
                          : () => setState(() => _pocketLocked = true),
                ),
                IconButton(
                  icon: const Icon(Icons.route),
                  tooltip: 'Cargar ruta GPX',
                  onPressed:
                      _starting || _startError != null ? null : _pickRoute,
                ),
                IconButton(
                  icon: const Icon(Icons.stop),
                  tooltip: 'Detener tracking',
                  onPressed: _exitFlow,
                ),
                IconButton(
                  icon: const Icon(Icons.share, color: AppTheme.primary),
                  tooltip: 'Compartir código',
                  onPressed: () {
                    final code =
                        Provider.of<TrackingProvider>(
                          context,
                          listen: false,
                        ).roomCode ??
                        '';
                    if (code.isNotEmpty) {
                      final base = ApiConfig.baseUrl.replaceFirst(
                        RegExp(r'/api/?$'),
                        '',
                      );
                      final link = '$base/track/$code';
                      final shareText = '¡Sígueme en mi carrera en vivo! $link';
                      Share.share(shareText);
                      Clipboard.setData(ClipboardData(text: link));
                    }
                  },
                ),
              ],
            ),
            body: _buildBody(),
          ),
          // 🎙️ Coach de voz y 🆘 SOS (también vigila caídas/inactividad).
          if (!_starting && _startError == null)
            Positioned(
              right: 12,
              bottom: 110,
              child: SafeArea(
                child: RunnerSafetyControls(
                  roomCode: widget.roomCode,
                  goalDistance: widget.goalDistance,
                ),
              ),
            ),
          // El modo bolsillo cubre toda la pantalla, AppBar incluida (⏹).
          if (_pocketLocked)
            Positioned.fill(
              child: Consumer<TrackingProvider>(
                builder:
                    (context, p, _) => PocketLockOverlay(
                      elapsed: _formatDuration(p.elapsedTime),
                      distanceKm: p.currentDistance,
                      remainingKm:
                          p.routeProgress == null
                              ? null
                              : p.routeProgress!.remainingMeters / 1000,
                      gpsStale: p.gpsStale,
                      offline: p.uploadFailing || p.pendingLocations > 20,
                      onUnlock: () => setState(() => _pocketLocked = false),
                    ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_startError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: AppTheme.error),
              const SizedBox(height: 16),
              Text(
                _startError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _retry,
                child: const Text('Reintentar'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _backToHub,
                child: const Text('Volver al Hub'),
              ),
            ],
          ),
        ),
      );
    }

    if (_starting) {
      return const Center(child: CircularProgressIndicator());
    }

    return Consumer<TrackingProvider>(
      builder: (context, provider, _) {
        // Los avisos (GPS, chat, reconexión) se muestran como SnackBar sin
        // ocultar el panel: el tracking sigue grabando aunque haya avisos.
        return TrackingNoticeListener(
          provider: provider,
          // Ráfaga animada por cada power-up de los espectadores.
          child: PowerUpBurstOverlay(
            events: provider.powerUpEvents,
            child: _buildRunnerBody(provider),
          ),
        );
      },
    );
  }

  Widget _buildRunnerBody(TrackingProvider provider) {
    final loc = provider.currentRunnerLocation;
    final speed = (loc?['speed'] as num?)?.toDouble();
    final instantSpeedKmh = speed != null && speed > 0 ? speed * 3.6 : null;
    final paceFromGps = (loc?['pace'] as num?)?.toDouble() ?? 0;
    final distanceKm = provider.currentDistance;

    // Fallback: si el GPS no entrega `speed` (común en Android), calculamos
    // la velocidad y el ritmo a partir de la distancia acumulada y el reloj.
    final elapsedSec = provider.elapsedTime.inSeconds;
    final avgSpeedKmh =
        distanceKm > 0 && elapsedSec > 3
            ? distanceKm / (elapsedSec / 3600)
            : null;

    final speedKmh = instantSpeedKmh ?? avgSpeedKmh;
    final pace =
        paceFromGps > 0
            ? paceFromGps
            : (avgSpeedKmh != null && avgSpeedKmh > 0 ? 60 / avgSpeedKmh : 0.0);

    final hasGps = speedKmh != null || pace > 0 || elapsedSec <= 8;

    final route = provider.plannedRoute;
    final routeProgress = provider.routeProgress;
    double progress = 0.0;
    if (route != null && routeProgress != null && route.totalMeters > 0) {
      progress = (routeProgress.alongMeters / route.totalMeters).clamp(
        0.0,
        1.0,
      );
    } else if (widget.goalDistance > 0) {
      progress = (distanceKm / widget.goalDistance).clamp(0.0, 1.0);
    }
    final eta = provider.estimatedRemaining;
    // El mapa crece con la pantalla pero deja sitio al chat.
    final screenH = MediaQuery.sizeOf(context).height;
    final mapHeight =
        (screenH * (route != null ? 0.28 : 0.18)).clamp(110.0, 280.0);

    return Column(
      children: [
        if (widget.goalDistance > 0 || route != null)
          LinearProgressIndicator(
            value: progress,
            backgroundColor: Colors.grey[900],
            color: AppTheme.primary,
          ),
        if (provider.gpsStale)
          const _StatusBanner(
            icon: Icons.gps_off,
            color: AppTheme.gold,
            text:
                'Sin señal GPS. El tiempo sigue; los km se recuperan al volver la señal.',
          ),
        if (provider.isSimulated)
          const _StatusBanner(
            icon: Icons.science_outlined,
            color: AppTheme.gold,
            text: 'MODO PRUEBA: recorrido simulado, no es tu GPS real.',
          ),
        // GPS impreciso: el mapa se mueve pero esos puntos no suman km.
        if (!provider.gpsStale &&
            (provider.lastGpsAccuracy ?? 0) > provider.maxAccuracyForDistance)
          _StatusBanner(
            icon: Icons.gps_not_fixed,
            color: AppTheme.gold,
            text:
                'GPS impreciso (±${provider.lastGpsAccuracy!.round()} m): estos puntos no suman km. '
                'Sal a cielo abierto o saca el celular del bolsillo un momento.',
          ),
        // Los puntos van por HTTP con cola en disco: el aviso depende de esas
        // subidas, no del socket (que solo lleva chat y ánimos).
        if (provider.uploadFailing || provider.pendingLocations > 20)
          _StatusBanner(
            icon: Icons.cloud_off,
            color: AppTheme.secondary,
            text:
                'Señal débil: ${provider.pendingLocations} puntos guardados en tu celular, se enviarán solos al volver la señal.',
          )
        else if (!provider.isConnected && provider.isTracking)
          const _StatusBanner(
            icon: Icons.chat_bubble_outline,
            color: AppTheme.secondary,
            text: 'Reconectando chat y ánimos… tu carrera se envía normal.',
          ),
        // Dashboard de métricas en vivo
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            decoration: BoxDecoration(
              color: Color(0xFF1E2235),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: AppTheme.primary.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              children: [
                Text(
                  _formatDuration(provider.elapsedTime),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 46,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'TIEMPO',
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    letterSpacing: 0.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _buildMetric(
                      'Distancia',
                      '${distanceKm.toStringAsFixed(2)} km',
                    ),
                    // Al correr solo ritmo (min/km); en bici, km/h.
                    _buildMetric(
                      liveSpeedOrPace(pace, widget.sport).label,
                      liveSpeedOrPace(pace, widget.sport).value,
                      valueKey: const ValueKey('trackingPaceText'),
                    ),
                  ],
                ),
                if (route != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    routeProgress == null
                        ? '${route.name} · ${route.totalKm.toStringAsFixed(1)} km'
                        : 'Faltan ${(routeProgress.remainingMeters / 1000).toStringAsFixed(1)} km de ${route.totalKm.toStringAsFixed(1)}'
                            '${eta != null ? ' · ~${_formatDuration(eta)}' : ''}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (routeProgress != null && provider.offRoute)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Fuera de la ruta (${routeProgress.offRouteMeters.round()} m)',
                        style: const TextStyle(
                          color: AppTheme.gold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
                if (hasGps && provider.lastGpsAccuracy != null) ...[
                  const SizedBox(height: 12),
                  _GpsAccuracyLabel(
                    accuracy: provider.lastGpsAccuracy!,
                    maxForDistance: provider.maxAccuracyForDistance,
                    ignored: provider.fixesTooImprecise,
                  ),
                ],
                if (!hasGps) ...[
                  const SizedBox(height: 14),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.gps_off, size: 14, color: AppTheme.error),
                      SizedBox(width: 6),
                      Text(
                        'Buscando señal GPS...',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        // Mapa del corredor: ruta, recorrido y posición en vivo.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            height: mapHeight,
            child: RunnerMapViews(
              provider: provider,
              compact: true,
              onExpand: _openFullMap,
            ),
          ),
        ),
        // Sala + copiar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.meeting_room, size: 18, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                'Sala: ${widget.roomCode}',
                key: const ValueKey('trackingRoomCodeText'),
                style: AppTheme.bodyMedium.copyWith(
                  color: AppTheme.primary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.4,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy, size: 16, color: AppTheme.primary),
                tooltip: 'Copiar código',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.roomCode));
                },
              ),
            ],
          ),
        ),
        // Energía del público (ánimos recibidos en vivo)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: CrowdEnergyChip(
            total: provider.cheersTotal,
            supporters: provider.cheersSupporters,
            topSupporter: provider.topSupporter,
          ),
        ),
        // Chat
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: const BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
            ),
            child: Column(
              children: [
                if (!provider.trackingStopped)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            onSubmitted: (_) => _sendMessage(),
                            decoration: InputDecoration(
                              hintText: 'Escribe un mensaje...',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.send, color: AppTheme.primary),
                          tooltip: 'Enviar',
                          onPressed: _sendMessage,
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child:
                      provider.messages.isEmpty
                          ? const Center(
                            child: Text(
                              'Manda ánimo a tu sala',
                              style: TextStyle(
                                color: Colors.white38,
                                fontSize: 13,
                              ),
                            ),
                          )
                          : ListView.builder(
                            itemCount: provider.messages.length,
                            itemBuilder: (context, index) {
                              final msg = provider.messages[index];
                              if (msg['kind'] == 'powerUp') {
                                return ListTile(
                                  dense: true,
                                  title: Text(
                                    msg['message'] ?? '',
                                    style: const TextStyle(
                                      color: AppTheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                );
                              }
                              return ListTile(
                                title: Text(
                                  msg['senderName'] ?? 'Espectador',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(msg['message'] ?? ''),
                              );
                            },
                          ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMetric(String label, String value, {Key? valueKey}) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            key: valueKey,
            maxLines: 1,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Recap de ánimos para el resumen de fin de carrera: conteo por tipo, top
/// supporters y algunos ánimos de voz.
/// "GPS ±8 m" con color según si ese fix suma km o no. Ayuda a entender en
/// la calle por qué la distancia no sube.
class _GpsAccuracyLabel extends StatelessWidget {
  final double accuracy;
  final double maxForDistance;
  final int ignored;
  const _GpsAccuracyLabel({
    required this.accuracy,
    required this.maxForDistance,
    required this.ignored,
  });

  @override
  Widget build(BuildContext context) {
    final color = accuracy <= 15
        ? AppTheme.tertiary
        : accuracy <= maxForDistance
            ? AppTheme.gold
            : AppTheme.error;
    return Row(
      key: const ValueKey('gpsAccuracyLabel'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.gps_fixed, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          'GPS ±${accuracy.round()} m'
          '${ignored > 0 ? ' · $ignored puntos sin sumar' : ''}',
          style: TextStyle(color: color, fontSize: 11, letterSpacing: 0.5),
        ),
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: color.withValues(alpha: 0.15),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _CheersRecap extends StatelessWidget {
  final Map<String, dynamic> cheers;
  final String title;

  const _CheersRecap({required this.cheers, required this.title});

  @override
  Widget build(BuildContext context) {
    final byType =
        cheers['byType'] is Map
            ? Map<String, dynamic>.from(cheers['byType'] as Map)
            : const <String, dynamic>{};
    final top =
        (cheers['topSupporters'] is List ? cheers['topSupporters'] as List : [])
            .whereType<Map>()
            .take(3)
            .toList();
    final samples =
        (cheers['samples'] is List ? cheers['samples'] as List : [])
            .whereType<Map>()
            .take(3)
            .toList();
    const medals = ['🥇', '🥈', '🥉'];

    return Container(
      key: const ValueKey('runnerCheersRecap'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          if (byType.values.any((v) => v is num && v > 0)) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final t in PowerUpType.all)
                  if ((byType[t.id] as num? ?? 0) > 0)
                    Text(
                      '${t.emoji} ${byType[t.id]}',
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
              ],
            ),
          ],
          if (top.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Top supporters',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            for (var i = 0; i < top.length; i++)
              Text(
                '${medals[i]} ${top[i]['name'] ?? 'Alguien'} · ${top[i]['count']}',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
          ],
          if (samples.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final sample in samples)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '🎙️ "${sample['text'] ?? ''}" — ${sample['senderName'] ?? ''}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}


/// Mapa del corredor a pantalla completa, con tiempo, distancia y lo que
/// falta de la ruta encima.
class _FullRunnerMapScreen extends StatelessWidget {
  const _FullRunnerMapScreen();

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return d.inHours > 0
        ? '${d.inHours}:${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}'
        : '${two(d.inMinutes)}:${two(d.inSeconds.remainder(60))}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mapa de la ruta')),
      body: Consumer<TrackingProvider>(
        builder: (context, p, _) {
          final rp = p.routeProgress;
          final route = p.plannedRoute;
          return Stack(
            children: [
              Positioned.fill(
                child: RunnerMapViews(provider: p),
              ),
              Positioned(
                left: 12,
                right: 60,
                top: 12,
                child: Card(
                  color: AppTheme.surface.withValues(alpha: 0.92),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _FullMapStat('Tiempo', _fmt(p.elapsedTime)),
                        _FullMapStat('Distancia', '${p.currentDistance.toStringAsFixed(2)} km'),
                        if (route != null && rp != null)
                          _FullMapStat('Faltan', '${(rp.remainingMeters / 1000).toStringAsFixed(1)} km'),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FullMapStat extends StatelessWidget {
  final String label;
  final String value;
  const _FullMapStat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
      ],
    );
  }
}
