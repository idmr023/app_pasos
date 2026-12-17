import '../screens/run_features/rf_common.dart';

/// Social run o carrera de `GET /social-runs` (ver docs/SOCIAL_RUNS.md).
class SocialRun {
  final String name;
  final String url;
  final bool isSocial;
  final bool trail;
  final DateTime startAt;
  final bool allDay;
  final String organizer;
  final String place;
  final String locality;
  final String region;
  final double? lat;
  final double? lng;

  /// true = ubicado en el centro del distrito, no en el punto de encuentro.
  final bool approx;
  final List<double> distancesKm;
  final double? price;

  /// Distancia desde el usuario; null sin ubicación.
  final double? distanceKm;

  const SocialRun({
    required this.name,
    required this.url,
    required this.startAt,
    this.isSocial = true,
    this.trail = false,
    this.allDay = false,
    this.organizer = '',
    this.place = '',
    this.locality = '',
    this.region = '',
    this.lat,
    this.lng,
    this.approx = true,
    this.distancesKm = const [],
    this.price,
    this.distanceKm,
  });

  factory SocialRun.fromJson(Map<String, dynamic> j) => SocialRun(
        name: j['name'].toString(),
        url: j['url'].toString(),
        isSocial: j['kind'] == 'social',
        trail: j['trail'] == true,
        startAt: DateTime.parse(j['startAt'].toString()),
        allDay: j['allDay'] == true,
        organizer: j['organizer']?.toString() ?? '',
        place: j['place']?.toString() ?? '',
        locality: j['locality']?.toString() ?? '',
        region: j['region']?.toString() ?? '',
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        approx: j['approx'] != false,
        distancesKm: [for (final d in (j['distancesKm'] as List? ?? const [])) (d as num).toDouble()],
        price: (j['price'] as num?)?.toDouble(),
        distanceKm: (j['distanceKm'] as num?)?.toDouble(),
      );

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Hora del evento en Perú (UTC-5 todo el año), aunque el celular esté en otra zona.
  String get whenLabel {
    final lima = startAt.toUtc().subtract(const Duration(hours: 5));
    final local = DateTime(lima.year, lima.month, lima.day, lima.hour, lima.minute);
    return allDay ? '${weekdayShort[local.weekday - 1]} ${fmtDay(local)}, hora por confirmar' : fmtDayTime(local);
  }

  /// "Parque Kennedy, Miraflores" sin repetir el distrito.
  String get whereLabel {
    final parts = <String>[];
    for (final p in [place, locality, region]) {
      if (p.isNotEmpty && !parts.any((e) => e.toLowerCase().contains(p.toLowerCase()))) parts.add(p);
    }
    return parts.join(', ');
  }

  /// "a 3,2 km" con el punto exacto; "a ~3 km" si solo se conoce el distrito.
  String? get awayLabel {
    final d = distanceKm;
    if (d == null) return null;
    if (approx) return d < 1 ? 'a ~1 km' : 'a ~${d.round()} km';
    return 'a ${d.toStringAsFixed(d < 10 ? 1 : 0).replaceAll('.', ',')} km';
  }

  String? get priceLabel => price == null ? null : (price == 0 ? 'Gratis' : 'S/ ${_num(price!)}');

  String get distancesLabel => distancesKm.map((d) => '${_num(d)}K').join(' · ');

  Uri get mapsUri => Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': !approx && lat != null && lng != null ? '$lat,$lng' : '$whereLabel, Perú',
      });
}
