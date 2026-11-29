import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Estado del acceso a ubicación antes de iniciar una carrera.
enum LocationAccess { serviceDisabled, denied, deniedForever, whileInUse, always }

/// Servicio singleton de geolocalización para el tracking en vivo.
///
/// Emite un stream de posiciones GPS mientras el tracking está activo.
/// El TrackingProvider es quien reenvía esas posiciones por el socket.
class LocationService {
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  Position? _currentPosition;
  bool _isTracking = false;
  StreamSubscription<Position>? _positionSubscription;

  static const int _distanceFilterMeters = 5;

  bool get isTracking => _isTracking;
  Position? get currentPosition => _currentPosition;

  Future<void> init() async {
    await _checkAndRequestPermissions();
  }

  Future<void> _checkAndRequestPermissions() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('El servicio de ubicación está desactivado');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw Exception(
        'Necesitamos tu ubicación para registrar la carrera. Concede el permiso de ubicación para continuar.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Permiso de ubicación bloqueado. Actívalo en Ajustes > Aplicaciones > app pasos > Permisos > Ubicación.',
      );
    }
    if (permission == LocationPermission.denied) {
      throw Exception('Permiso de ubicación denegado.');
    }

    // "whileInUse" es suficiente: geolocator levanta un servicio en primer
    // plano con foregroundServiceType="location", que conserva el GPS con la
    // pantalla apagada o con la app en segundo plano. Además, en Android 11+
    // no se puede pedir "Permitir siempre" desde un diálogo, así que bloquear
    // el inicio aquí solo dejaba el tracking sin arrancar.
  }

  /// Revisa (y si [request] es true, solicita) el acceso a ubicación antes de
  /// iniciar una carrera, para que la UI muestre el diálogo adecuado.
  Future<LocationAccess> checkAccess({bool request = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceDisabled;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && request) {
      permission = await Geolocator.requestPermission();
    }
    switch (permission) {
      case LocationPermission.always:
        return LocationAccess.always;
      case LocationPermission.whileInUse:
        return LocationAccess.whileInUse;
      case LocationPermission.deniedForever:
        return LocationAccess.deniedForever;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAccess.denied;
    }
  }

  /// Inicia el tracking y devuelve un stream de posiciones.
  ///
  /// Obtiene primero una posición inicial y luego escucha el stream
  /// periódico de GPS con alta precisión.
  Stream<Position> startTracking() async* {
    if (_isTracking) return;

    await _checkAndRequestPermissions();
    _isTracking = true;

    // No emitimos getLastKnownPosition: puede ser antiguo y producir un
    // salto falso al calcular la distancia, especialmente al volver a la app.
    final locationSettings =
        defaultTargetPlatform == TargetPlatform.android
            ? AndroidSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: _distanceFilterMeters,
              intervalDuration: const Duration(seconds: 3),
              foregroundNotificationConfig: const ForegroundNotificationConfig(
                notificationTitle: 'App Pasos está registrando tu carrera',
                notificationText:
                    'El tracking continúa activo mientras usas otra app.',
                notificationChannelName: 'Tracking en vivo',
                enableWakeLock: true,
                enableWifiLock: true,
                setOngoing: true,
              ),
            )
            : const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: _distanceFilterMeters,
            );

    // Intento de fix actual con timeout: si no responde en 8s no bloqueamos
    // el arranque; el stream periódico de abajo seguirá entregando datos.
    try {
      final current = await Geolocator.getCurrentPosition(
        locationSettings: locationSettings,
      ).timeout(const Duration(seconds: 8));
      _currentPosition = current;
      yield current;
    } catch (_) {}

    // Stream periódico de ubicaciones.
    final stream = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    );

    await for (final position in stream) {
      if (!_isTracking) break;
      _currentPosition = position;
      yield position;
    }
  }

  Future<void> stopTracking() async {
    _isTracking = false;
    await _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  Future<void> restartTracking() async {
    await stopTracking();
  }
}
