import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:app_pasos/services/map_tile_cache.dart';
import 'package:provider/provider.dart';
import 'package:app_pasos/config/theme.dart';
import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:app_pasos/services/error_messages.dart';
import 'package:app_pasos/widgets/tracking_notice_listener.dart';
import 'package:app_pasos/widgets/power_up_bar.dart';
import 'package:app_pasos/providers/auth_provider.dart';
import 'package:app_pasos/screens/tracking/route_3d_screen.dart';
import 'package:app_pasos/screens/tracking/run_detail_screen.dart';
import 'package:app_pasos/services/route_3d_export.dart';
import 'package:app_pasos/utils/spectator_name.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app_pasos/models/live_route_snapshot.dart';
import 'package:app_pasos/models/tracking_view_mode.dart';
import 'package:app_pasos/services/live_terrain_controller.dart';
import 'package:app_pasos/widgets/tracking_view_switcher.dart';
import 'package:app_pasos/widgets/tracking_viewport.dart';

class TrackingSpectatorScreen extends StatefulWidget {
  final String roomCode;

  /// Nombre con el que entra a la sala. Si falta o no es válido, la pantalla
  /// lo pide antes de conectar (ver la sala exige nombre).
  final String? spectatorName;

  /// Sin cuenta (enlace público en Flutter Web): entra como invitado.
  final bool asGuest;

  const TrackingSpectatorScreen({
    super.key,
    required this.roomCode,
    this.spectatorName,
    this.asGuest = false,
  });

  @override
  State<TrackingSpectatorScreen> createState() =>
      _TrackingSpectatorScreenState();
}

class _TrackingSpectatorScreenState extends State<TrackingSpectatorScreen> {
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final MapController _mapController = MapController();
  final CachedTileProvider _tiles = CachedTileProvider();
  String? _startError;
  bool _starting = true;
  bool _followRunner = true;

  // Vista: Mapa · Satélite · 3D · Seguir (se recuerda por rol).
  TrackingViewMode _viewMode = TrackingViewMode.map2d;
  final LiveTerrainController _terrain = LiveTerrainController();
  // Mientras se ve el 3D el FlutterMap no existe: su controller no se toca.
  bool _mapMounted = false;
  LatLng? _lastCentered;
  // Nombre validado con el que se entró; null = falta pedirlo.
  String? _name;
  String? _nameError;
  // Referencia cacheada: en dispose() no se puede usar context.read.
  late final TrackingProvider _tracking;

  @override
  void initState() {
    super.initState();
    _tracking = context.read<TrackingProvider>();
    TrackingViewMode.load(runner: false).then((m) {
      if (mounted) setState(() => _viewMode = m);
    });
    _name = normalizeSpectatorName(widget.spectatorName);
    if (_name != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _joinRoom());
    } else {
      _starting = false;
      _prefillName();
    }
  }

  Future<void> _prefillName() async {
    String? last;
    try {
      last = (await SharedPreferences.getInstance()).getString(spectatorNamePrefKey);
    } catch (_) {}
    if (!mounted) return;
    final profile = widget.asGuest ? null : context.read<AuthProvider>().user?.displayName;
    _nameController.text = normalizeSpectatorName(last) ?? normalizeSpectatorName(profile) ?? '';
    setState(() {});
  }

  Future<void> _submitName() async {
    final name = normalizeSpectatorName(_nameController.text);
    if (name == null) {
      setState(() => _nameError = 'Escribe tu nombre (mínimo 2 letras)');
      return;
    }
    try {
      await (await SharedPreferences.getInstance()).setString(spectatorNamePrefKey, name);
    } catch (_) {}
    setState(() {
      _name = name;
      _nameError = null;
    });
    _joinRoom();
  }

  Future<void> _joinRoom() async {
    final name = _name;
    if (name == null) return;
    setState(() {
      _starting = true;
      _startError = null;
    });
    final provider = context.read<TrackingProvider>();
    try {
      if (widget.asGuest) {
        await provider.joinAsGuest(widget.roomCode, guestName: name);
      } else {
        await provider.joinAsSpectator(widget.roomCode, displayName: name);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _startError = friendlyTrackingError(e));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _openFinishedSummary(TrackingProvider provider) {
    final session = provider.finishedSessionSummary;
    if (session == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => RunDetailScreen(session: session, readOnly: true)),
    );
  }

  void _openFinished3d(TrackingProvider provider) {
    final pts = provider.routePoints;
    if (pts.length < 2) return;
    final info = provider.finishedSessionSummary ?? const {};
    final start = DateTime.tryParse(info['startedAt']?.toString() ?? '');
    final end = DateTime.tryParse(info['endedAt']?.toString() ?? '');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Route3DScreen(
          roomCode: widget.roomCode,
          points: List.of(pts),
          times: LiveRouteSnapshot.timesOf(provider.locations),
          stats: Route3DStats(
            title: info['runnerName'] != null ? 'Carrera de ${info['runnerName']}' : (info['title']?.toString() ?? 'Carrera'),
            date: start?.toLocal(),
            distanceKm: ((info['totalDistance'] as num?) ?? provider.currentDistance).toDouble(),
            duration: start != null && end != null ? end.difference(start) : Duration.zero,
          ),
        ),
      ),
    );
  }

  void _retry() {
    _joinRoom();
  }

  void _backToHub() {
    Navigator.pop(context);
  }

  @override
  void dispose() {
    _messageController.dispose();
    _nameController.dispose();
    _tracking.leaveRoom(notify: false);
    _terrain.dispose();
    super.dispose();
  }

  void _sendMessage() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    context.read<TrackingProvider>().sendMessage(text);
    _messageController.clear();
  }

  String _formatEta(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    return h > 0 ? '$h h ${m.toString().padLeft(2, '0')} min' : '$m min';
  }

  void _setViewMode(TrackingViewMode m) {
    setState(() {
      _viewMode = m;
      if (m.is3D) _mapMounted = false;
      _lastCentered = null;
    });
    TrackingViewMode.save(m, runner: false);
  }

  void _centerOnRunner(TrackingProvider provider) {
    if (!_followRunner || _viewMode.is3D || !_mapMounted) return;
    final loc = provider.currentRunnerLocation;
    if (loc == null) return;
    final lat = (loc['latitude'] as num?)?.toDouble();
    final lng = (loc['longitude'] as num?)?.toDouble();
    if (lat == null || lng == null) return;
    final target = LatLng(lat, lng);
    // Evitar movers el mapa si ya está recientrado en esta posición
    if (_lastCentered != null &&
        (_lastCentered!.latitude - target.latitude).abs() < 1e-6 &&
        (_lastCentered!.longitude - target.longitude).abs() < 1e-6) {
      return;
    }
    _lastCentered = target;
    _mapController.move(
      target,
      _mapController.camera.zoom < 14 ? 16 : _mapController.camera.zoom,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Sala: ${widget.roomCode}'),
        actions: [
          if (_name != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Chip(
                  avatar: const Icon(Icons.person, size: 16),
                  label: Text(_name!, overflow: TextOverflow.ellipsis),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _nameGate() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.badge_outlined, size: 56, color: AppTheme.secondary),
              const SizedBox(height: 12),
              const Text('¿Cómo te llamas?',
                  style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text(
                'Para ver al corredor y entrar al chat necesitas un nombre: así sabe quién lo está animando (¡lo escucha en voz alta!).',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 20),
              TextField(
                key: const ValueKey('spectatorNameField'),
                controller: _nameController,
                autofocus: _nameController.text.isEmpty,
                maxLength: spectatorNameMax,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _submitName(),
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Tu nombre',
                  prefixIcon: const Icon(Icons.person_outline),
                  errorText: _nameError,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('spectatorNameSubmit'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.secondary,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _submitName,
                  icon: const Icon(Icons.login),
                  label: Text('Entrar a la sala ${widget.roomCode}'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_name == null) return _nameGate();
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
        // Antes cualquier aviso del servidor reemplazaba mapa+chat por una
        // pantalla de error sin salida; ahora es un SnackBar.
        return TrackingNoticeListener(
          provider: provider,
          child: _buildSpectatorBody(provider),
        );
      },
    );
  }

  Widget _buildSpectatorBody(TrackingProvider provider) {
    final currentLoc = provider.currentRunnerLocation;
    final routePoints = provider.routePoints;
    final plannedPoints = provider.plannedRoutePoints;
    final plannedRoute = provider.plannedRoute;
    final routeProgress = provider.routeProgress;
    final eta = provider.estimatedRemaining;

    // Centrar el mapa en el corredor cuando llega una nueva posición
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerOnRunner(provider);
    });

    final LatLng? runnerLatLng =
        currentLoc != null &&
                currentLoc['latitude'] is num &&
                currentLoc['longitude'] is num
            ? LatLng(
              (currentLoc['latitude'] as num).toDouble(),
              (currentLoc['longitude'] as num).toDouble(),
            )
            : (routePoints.isNotEmpty ? routePoints.last : null);

    final distanceKm = provider.currentDistance;
    final pace = (currentLoc?['pace'] as num?)?.toDouble() ?? 0;

    return Stack(
      children: [
        // --- Vista: mapa (calles o satélite) o terreno 3D ---
        // En 3D la escena empieza bajo la tarjeta de métricas y termina sobre
        // el panel del chat (310 px) para que nada la tape.
        Positioned(
          top: _viewMode.is3D ? (provider.trackingStopped ? 60 : 12) + 70 : 0,
          left: 0,
          right: 0,
          bottom: _viewMode.is3D ? 310 : 0,
          child: LiveRouteSnapshotBuilder(
            asRunner: false,
            clock: _viewMode.is3D,
            builder: (context, snap) => TrackingViewport(
              mode: _viewMode,
              snapshot: snap,
              controller: _terrain,
              onBackTo2D: () => _setViewMode(TrackingViewMode.map2d),
              map2d: FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: runnerLatLng ?? const LatLng(-12.0464, -77.0428),
              initialZoom: 15,
              onMapReady: () {
                _mapMounted = true;
                _centerOnRunner(provider);
              },
              interactionOptions: const InteractionOptions(
                flags:
                    InteractiveFlag.pinchZoom |
                    InteractiveFlag.drag |
                    InteractiveFlag.doubleTapZoom,
              ),
              onPositionChanged: (pos, hasGesture) {
                if (hasGesture) {
                  // El usuario movió el mapa manualmente: pausar el seguimiento
                  setState(() => _followRunner = false);
                }
              },
            ),
            children: [
              if (_viewMode.isSatellite)
                TileLayer(
                  urlTemplate: MapTileCache.satelliteTemplate,
                  userAgentPackageName: MapTileCache.userAgentPackageName,
                  maxZoom: 19,
                )
              else
                TileLayer(
                  // OSM en el celular, Esri en Flutter Web (ver MapTileCache).
                  urlTemplate: MapTileCache.urlTemplate,
                  userAgentPackageName: MapTileCache.userAgentPackageName,
                  tileProvider: _tiles,
                  maxZoom: 19,
                ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(_viewMode.isSatellite ? MapTileCache.satelliteAttribution : MapTileCache.attribution),
                ],
              ),
              // Ruta planificada (.gpx del corredor) debajo del recorrido real.
              if (plannedPoints.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: plannedPoints,
                      strokeWidth: 7,
                      color: Colors.white.withValues(alpha: 0.35),
                      borderStrokeWidth: 1.5,
                      borderColor: Colors.black.withValues(alpha: 0.25),
                    ),
                  ],
                ),
              if (plannedPoints.length > 1)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: plannedPoints.last,
                      width: 36,
                      height: 36,
                      child: const Icon(Icons.sports_score, color: AppTheme.secondary, size: 32),
                    ),
                  ],
                ),
              if (routePoints.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 5,
                      color: AppTheme.primary,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (runnerLatLng != null)
                    Marker(
                      point: runnerLatLng,
                      width: 48,
                      height: 48,
                      child: const Icon(
                        Icons.person_pin_circle,
                        color: AppTheme.primary,
                        size: 48,
                      ),
                    ),
                ],
              ),
            ],
          ),
            ),
          ),
        ),

        // Selector de vista, justo sobre el panel del chat.
        Positioned(
          left: 12,
          right: 12,
          bottom: 318,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TrackingViewSwitcher(mode: _viewMode, onChanged: _setViewMode),
            ),
          ),
        ),

        // --- Overlay de métricas del corredor ---
        Positioned(
          top: provider.trackingStopped ? 60 : 12,
          left: 12,
          right: 12,
          child: Card(
            color: AppTheme.surface.withValues(alpha: 0.92),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child:
                  currentLoc != null
                      ? Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildStat(
                            'Distancia',
                            '${distanceKm.toStringAsFixed(2)} km',
                          ),
                          _buildStat(
                            'Ritmo',
                            pace > 0 ? '${_formatPace(pace)} /km' : '--',
                          ),
                        ],
                      )
                      : const Center(
                        child: Text(
                          'Esperando datos del corredor...',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
            ),
          ),
        ),

        // Progreso sobre la ruta planificada: cuánto lleva y cuánto falta.
        if (plannedRoute != null)
          Positioned(
            top: (provider.trackingStopped ? 60 : 12) + 66,
            left: 12,
            right: 64,
            child: Card(
              color: AppTheme.surface.withValues(alpha: 0.92),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      routeProgress == null
                          ? '${plannedRoute.name} · ${plannedRoute.totalKm.toStringAsFixed(1)} km'
                          : 'Faltan ${(routeProgress.remainingMeters / 1000).toStringAsFixed(1)} km de ${plannedRoute.totalKm.toStringAsFixed(1)}'
                              '${eta != null ? ' · llega en ~${_formatEta(eta)}' : ''}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    if (routeProgress != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: plannedRoute.totalMeters > 0
                              ? (routeProgress.alongMeters / plannedRoute.totalMeters).clamp(0.0, 1.0)
                              : 0,
                          minHeight: 6,
                          backgroundColor: AppTheme.surfaceAlt,
                          color: AppTheme.secondary,
                        ),
                      ),
                      if (routeProgress.isOffRoute)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'El corredor está a ${routeProgress.offRouteMeters.round()} m de la ruta',
                            style: const TextStyle(color: AppTheme.gold, fontSize: 11),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),

        // Botón para reanudar el seguimiento del corredor
        if (!_followRunner && runnerLatLng != null && !_viewMode.is3D)
          Positioned(
            top: provider.trackingStopped ? 130 : 84,
            right: 12,
            child: FloatingActionButton.small(
              backgroundColor: AppTheme.primary,
              tooltip: 'Seguir al corredor',
              onPressed: () {
                setState(() {
                  _followRunner = true;
                  _lastCentered = null;
                });
                _centerOnRunner(provider);
              },
              child: const Icon(Icons.my_location, color: Colors.white),
            ),
          ),

        // Banner: alerta SOS del corredor (encima de todo)
        if (provider.sosAlert != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _SosBanner(alert: provider.sosAlert!),
          ),

        // Banner: tracking detenido
        if (provider.trackingStopped && provider.sosAlert == null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Material(
              color: AppTheme.error,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.flag, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          provider.finalStats != null
                              ? 'Carrera finalizada — ${((provider.finalStats!['totalDistance'] as num?) ?? 0).toStringAsFixed(2)} km'
                              : 'El corredor ha detenido el tracking',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      // La carrera terminada se puede seguir viendo: resumen
                      // completo (parciales, elevación) y recorrido en 3D.
                      TextButton(
                        key: const ValueKey('spectatorFinishedSummary'),
                        style: TextButton.styleFrom(foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                        onPressed: () => _openFinishedSummary(provider),
                        child: const Text('Resumen'),
                      ),
                      if (routePoints.length >= 2)
                        FilledButton.icon(
                          key: const ValueKey('spectatorFinished3d'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppTheme.error,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _openFinished3d(provider),
                          icon: const Icon(Icons.view_in_ar, size: 18),
                          label: const Text('3D'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Chat section
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            height: 310,
            color: AppTheme.surface,
            child: Column(
              children: [
                // Ánimo en vivo: energía del público + power-ups
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: CrowdEnergyChip(
                    total: provider.cheersTotal,
                    supporters: provider.cheersSupporters,
                    topSupporter: provider.topSupporter,
                  ),
                ),
                if (!provider.trackingStopped) PowerUpBar(provider: provider),
                const Divider(height: 1),
                // Messages list
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: provider.messages.length,
                    itemBuilder: (context, index) {
                      final msg = provider.messages[index];
                      if (msg['kind'] == 'powerUp') {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            msg['message'] ?? '',
                            style: const TextStyle(
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        );
                      }
                      return ListTile(
                        title: Text(
                          msg['senderName'] ?? 'Espectador',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(msg['message'] ?? ''),
                      );
                    },
                  ),
                ),
                if (!provider.trackingStopped)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    color: AppTheme.surface,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            onSubmitted: (_) => _sendMessage(),
                            decoration: const InputDecoration(
                              hintText: 'Escribe un mensaje...',
                              border: OutlineInputBorder(),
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
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _formatPace(double paceMinPerKm) {
    if (paceMinPerKm <= 0 || !paceMinPerKm.isFinite) return '--';
    final totalSeconds = (paceMinPerKm * 60).round();
    final min = totalSeconds ~/ 60;
    final sec = totalSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  Widget _buildStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}


/// Alerta SOS del corredor para el espectador: motivo y botón a Google Maps.
class _SosBanner extends StatelessWidget {
  final Map<String, dynamic> alert;
  const _SosBanner({required this.alert});

  @override
  Widget build(BuildContext context) {
    final reason = switch (alert['reason']) {
      'fall' => 'posible caída',
      'inactivity' => 'sin moverse varios minutos',
      _ => 'pidió ayuda',
    };
    final maps = alert['mapsUrl'] as String?;
    return Material(
      color: const Color(0xFFB91C1C),
      elevation: 6,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              const Text('🆘', style: TextStyle(fontSize: 26)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${alert['runnerName'] ?? 'El corredor'}: $reason. Llámale o ve a su ubicación.',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
              if (maps != null)
                TextButton(
                  onPressed: () => launchUrl(Uri.parse(maps), mode: LaunchMode.externalApplication),
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('MAPA'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
