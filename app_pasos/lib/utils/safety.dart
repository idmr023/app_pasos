/// SOS: teléfonos para WhatsApp, mensaje de alerta y detectores de caída e
/// inactividad. Puro y testeado (la lectura de sensores está en
/// services/safety_monitor.dart). `normalizePhone` replica
/// backend/utils/safety.js.
library;

import 'dart:math' as math;

String normalizePhone(String raw, {String defaultCountry = '51'}) {
  var d = raw.replaceAll(RegExp(r'[^\d+]'), '');
  if (d.startsWith('+')) {
    d = d.substring(1);
  } else if (d.startsWith('00')) {
    d = d.substring(2);
  }
  d = d.replaceAll(RegExp(r'\D'), '');
  if (d.length == 9 && d.startsWith('9') && defaultCountry.isNotEmpty) d = '$defaultCountry$d';
  return d.length >= 10 && d.length <= 15 ? d : '';
}

enum SosReason { manual, inactivity, fall }

String sosReasonText(SosReason r) => switch (r) {
      SosReason.manual => 'Necesito ayuda',
      SosReason.inactivity => 'No me he movido en varios minutos y no respondí',
      SosReason.fall => 'La app detectó una posible caída y no respondí',
    };

String buildSosMessage({
  required String name,
  required SosReason reason,
  double? lat,
  double? lng,
  String? liveUrl,
}) {
  final b = StringBuffer('🆘 SOS de $name (HybridPace): ${sosReasonText(reason)}.');
  if (lat != null && lng != null) {
    b.write('\n📍 Ubicación: https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}');
  }
  if (liveUrl != null && liveUrl.isNotEmpty) b.write('\n🔴 Sígueme en vivo: $liveUrl');
  return b.toString();
}

Uri whatsappUri(String phone, String message) =>
    Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(message)}');

/// Detector de caídas con el acelerómetro: caída libre (< 0.6 g) seguida en
/// ≤ 1 s de un impacto (> 2.7 g) y luego ~3 s casi quieto (como alguien en
/// el suelo). Correr también tiene fases de vuelo e impactos, pero nunca se
/// queda quieto justo después: eso evita falsas alarmas.
class FallDetector {
  static const double g = 9.81;
  final double freeFallG;
  final double impactG;
  final Duration impactWindow;
  final Duration stillWindow;
  final double stillStdG;

  FallDetector({
    this.freeFallG = 0.6,
    this.impactG = 2.7,
    this.impactWindow = const Duration(seconds: 1),
    this.stillWindow = const Duration(seconds: 3),
    this.stillStdG = 0.15,
  });

  DateTime? _lastFreeFall;
  DateTime? _impactAt;
  final List<double> _after = [];

  /// Devuelve true UNA vez cuando se confirma la caída.
  bool add(double x, double y, double z, DateTime t) {
    final mag = math.sqrt(x * x + y * y + z * z) / g;
    if (_impactAt != null) {
      if (t.difference(_impactAt!) < const Duration(milliseconds: 300)) return false; // rebote
      _after.add(mag);
      if (t.difference(_impactAt!) >= stillWindow) {
        final mean = _after.reduce((a, b) => a + b) / _after.length;
        final variance = _after.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) / _after.length;
        final still = math.sqrt(variance) < stillStdG && (mean - 1).abs() < 0.3;
        _impactAt = null;
        _after.clear();
        _lastFreeFall = null;
        return still;
      }
      return false;
    }
    if (mag < freeFallG) {
      _lastFreeFall = t;
    } else if (mag > impactG && _lastFreeFall != null && t.difference(_lastFreeFall!) <= impactWindow) {
      _impactAt = t;
      _after.clear();
    }
    return false;
  }

  void reset() {
    _lastFreeFall = null;
    _impactAt = null;
    _after.clear();
  }
}

/// Inactividad: el corredor no avanzó más de [minMoveMeters] en [threshold].
class InactivityMonitor {
  final Duration threshold;
  final double minMoveMeters;
  DateTime? _anchorTime;
  double _anchorDistance = 0;

  InactivityMonitor({required this.threshold, this.minMoveMeters = 25});

  void update(DateTime t, double distanceMeters) {
    if (_anchorTime == null || distanceMeters - _anchorDistance >= minMoveMeters) {
      _anchorTime = t;
      _anchorDistance = distanceMeters;
    }
  }

  bool isInactive(DateTime now) => _anchorTime != null && now.difference(_anchorTime!) >= threshold;

  /// Tras "Estoy bien": se vuelve a contar desde ahora.
  void reset(DateTime now, double distanceMeters) {
    _anchorTime = now;
    _anchorDistance = distanceMeters;
  }
}
