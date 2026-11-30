import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'gpx.dart';

/// Ritmos del modo de prueba. "Rápido" sirve para ver km subir en segundos
/// sin pasar el límite de 12 m/s que `DistanceAccumulator` toma como salto
/// imposible.
enum SimulatedPace {
  caminar(1.4, 'Caminata'),
  trotar(2.8, 'Trote'),
  correr(3.6, 'Carrera'),
  rapido(8, 'Prueba rápida');

  const SimulatedPace(this.metersPerSecond, this.title);
  final double metersPerSecond;
  final String title;

  double get kmh => metersPerSecond * 3.6;

  /// Ritmo en min/km ("11:54"). Más bajo = más rápido.
  String get pace {
    final secPerKm = (1000 / metersPerSecond).round();
    return '${secPerKm ~/ 60}:${(secPerKm % 60).toString().padLeft(2, '0')}';
  }

  /// "Caminata · ritmo 11:54 /km" (solo ritmo, como se mide al correr).
  String get label {
    final base = '$title · ritmo $pace /km';
    return this == SimulatedPace.rapido ? '$base (no es humano: solo para ver subir los km)' : base;
  }
}

/// Genera posiciones GPS falsas pero realistas (ruido de precisión 4–12 m,
/// velocidad con variación) para probar el tracking sin salir a caminar.
/// Recorre la ruta GPX si hay una; si no, da vueltas a un rectángulo de
/// ~1,3 km alrededor del punto de partida.
///
/// Solo está disponible en builds de desarrollo (`flutter run`) o con
/// `--dart-define=GPS_SIMULATOR=true`: un APK normal no lo muestra.
class GpsSimulator {
  GpsSimulator({
    required this.pace,
    required List<GpxPoint> path,
    this.loop = true,
    math.Random? random,
  })  : assert(path.length >= 2),
        _path = path,
        _random = random ?? math.Random() {
    _cumulative = [0];
    for (var i = 1; i < _path.length; i++) {
      _cumulative.add(_cumulative.last +
          haversineMeters(_path[i - 1].lat, _path[i - 1].lng, _path[i].lat, _path[i].lng));
    }
  }

  static bool get isAvailable =>
      kDebugMode || kProfileMode || const bool.fromEnvironment('GPS_SIMULATOR');

  /// Parque Kennedy (Miraflores) si no hay ninguna posición conocida.
  static const GpxPoint defaultStart = GpxPoint(-12.1211, -77.0297);

  /// Rectángulo de 400 × 250 m (≈1,3 km por vuelta) que empieza en [start].
  static List<GpxPoint> loopAround(GpxPoint start) {
    GpxPoint offset(double east, double north) {
      final dLat = north / 111320.0;
      final dLng = east / (111320.0 * math.cos(start.lat * math.pi / 180));
      return GpxPoint(start.lat + dLat, start.lng + dLng);
    }

    return [start, offset(400, 0), offset(400, 250), offset(0, 250), start];
  }

  final SimulatedPace pace;
  final bool loop;
  final List<GpxPoint> _path;
  final math.Random _random;
  late final List<double> _cumulative;
  double _traveled = 0;

  double get totalPathMeters => _cumulative.last;

  /// Metros recorridos "de verdad" por el simulador (sin ruido).
  double get traveledMeters => _traveled;

  /// Avanza [dtSeconds] y devuelve la posición (con ruido) en [now].
  Position next(DateTime now, double dtSeconds) {
    final speed = pace.metersPerSecond * (0.9 + _random.nextDouble() * 0.2);
    _traveled += speed * dtSeconds;

    var along = _traveled;
    if (along >= totalPathMeters) {
      along = loop ? along % totalPathMeters : totalPathMeters;
    }
    var i = 1;
    while (i < _cumulative.length - 1 && _cumulative[i] < along) {
      i++;
    }
    final a = _path[i - 1];
    final b = _path[i];
    final segLen = _cumulative[i] - _cumulative[i - 1];
    final t = segLen <= 0 ? 0.0 : ((along - _cumulative[i - 1]) / segLen).clamp(0.0, 1.0);
    var lat = a.lat + (b.lat - a.lat) * t;
    var lng = a.lng + (b.lng - a.lng) * t;

    // Ruido del GPS: la posición se desvía ~30 % de la precisión reportada.
    final accuracy = 4 + _random.nextDouble() * 8;
    final noise = accuracy * 0.3;
    final angle = _random.nextDouble() * 2 * math.pi;
    final r = _random.nextDouble() * noise;
    lat += (r * math.sin(angle)) / 111320.0;
    lng += (r * math.cos(angle)) / (111320.0 * math.cos(lat * math.pi / 180));

    final heading = (math.atan2(b.lng - a.lng, b.lat - a.lat) * 180 / math.pi + 360) % 360;
    final arrived = !loop && _traveled >= totalPathMeters;

    return Position(
      latitude: lat,
      longitude: lng,
      timestamp: now,
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: heading,
      headingAccuracy: 0,
      speed: arrived ? 0 : speed,
      speedAccuracy: 0,
      isMocked: true,
    );
  }

  /// Emite una posición cada [interval] (como el GPS real, cada 3 s).
  Stream<Position> stream({Duration interval = const Duration(seconds: 3)}) {
    late final StreamController<Position> controller;
    Timer? timer;
    DateTime? last;
    void tick() {
      final now = DateTime.now();
      final dt = last == null ? 0.0 : now.difference(last!).inMilliseconds / 1000;
      last = now;
      controller.add(next(now, dt));
    }

    controller = StreamController<Position>(
      onListen: () {
        tick();
        timer = Timer.periodic(interval, (_) => tick());
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }
}
