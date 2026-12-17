import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import '../../models/cover_style.dart';
import '../../models/route.dart';
import '../../models/route_card_template.dart';
import '../../utils/share_route.dart';
import '../../widgets/aura_card_composer.dart';
import 'aura_cover_templates.dart';

/// MOLDE 3: "Distancia Rey" — El Río de Neón.
///
/// La ruta GPS del usuario (pre-renderizada como textura neón en
/// [AuraData.routeTexture]) vive ÚNICAMENTE dentro de la silueta de los
/// números gigantes, usando ShaderMask + ImageShader con BlendMode.srcIn.
/// El fondo permanece limpio (negro puro).
class DistanciaReyTemplateWidget extends StatelessWidget {
  final AuraData data;
  final AuraMetricsConfig config;
  final ui.Image? mapImage;

  const DistanciaReyTemplateWidget({
    super.key,
    required this.data,
    required this.config,
    this.mapImage,
  });

  @override
  Widget build(BuildContext context) {
    final distanceStr = data.distanceKm.toStringAsFixed(1);

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Fondo limpio — la ruta NO se dibuja aquí
        Container(color: Colors.black),

        // 2. Números MASIVOS con la ruta GPS como textura interna
        if (config.showDistance)
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (Rect bounds) {
                  final texture = data.routeTexture;
                  if (texture != null) {
                    // Escala la textura GPS para cubrir exactamente los bounds del texto
                    final matrix = Matrix4.identity()
                      ..scaleByDouble(bounds.width / texture.width, bounds.height / texture.height, 1.0, 1.0);
                    return ImageShader(
                      texture,
                      TileMode.clamp,
                      TileMode.clamp,
                      matrix.storage,
                    );
                  }
                  // Fallback si la ruta no tiene coordenadas GPS
                  return const LinearGradient(
                    colors: [Color(0xFF00F5D4), Color(0xFF7B2CBF)],
                  ).createShader(bounds);
                },
                child: Text(
                  distanceStr,
                  style: GoogleFonts.bebasNeue(
                    fontSize: 320,
                    fontWeight: FontWeight.w400,
                    height: 0.9,
                    letterSpacing: -4,
                  ),
                ),
              ),
            ),
          ),

        // 3. Etiqueta "KM" flotante
        if (config.showDistance)
          Positioned(
            top: 24,
            right: 24,
            child: Text(
              'KM',
              style: GoogleFonts.bebasNeue(
                fontSize: 28,
                color: Colors.white54,
                letterSpacing: 6,
              ),
            ),
          ),

        // 4. Panel de métricas complementarias — cápsulas transparentes
        Positioned(
          bottom: 32,
          left: 16,
          right: 16,
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              if (config.showPace) _buildSmallStat('RITMO', '${data.pace} /km'),
              if (config.showTime) _buildSmallStat('TIEMPO', data.duration),
              if (config.showCalories) _buildSmallStat('CALORÍAS', '${data.calories} kcal'),
              if (config.showElevation) _buildSmallStat('ELEVACIÓN', '+${data.elevationGain}m'),
              if (config.showHeartRate) _buildSmallStat('FC', '${data.heartRate} bpm'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSmallStat(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 1.5),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Data DTO unificada para alimentar los moldes.
class AuraData {
  final String title;
  final double distanceKm;
  final String pace;
  final String duration;
  final int elevationGain;
  final int calories;
  final int heartRate;
  final DateTime date;
  final List<Coordinate> coordinates;

  /// Textura neón de la ruta GPS (pre-renderizada por RouteTextureRenderer).
  /// Solo la consume "Distancia Rey".
  final ui.Image? routeTexture;

  /// Ritmo (s/km) en cada punto de [coordinates] (0 = desconocido). Vacío si
  /// la carrera no trae horas. Lo usa "Ritmo en Color".
  final List<double> pointPaces;

  /// Km acumulado en cada punto de [coordinates] (escalado a [distanceKm]).
  /// Se calcula antes de ocultar inicio y fin, así los km siguen siendo los
  /// reales. Vacío = se calcula del trazado ([kmAlong]).
  final List<double> pointKm;

  /// Parciales de cada km (vacío si la carrera no trae horas).
  final List<ShareSplit> kmSplits;

  /// Ánimos recibidos en vivo (recap de `/tracking/:code/cheers`).
  final int cheersTotal;
  final int cheersSupporters;

  /// Conteo por tipo de power-up (`turbo`, `agua`…).
  final Map<String, int> cheersByType;
  final String? topSupporterName;
  final int topSupporterCount;

  const AuraData({
    required this.title,
    required this.distanceKm,
    required this.pace,
    required this.duration,
    required this.elevationGain,
    required this.calories,
    required this.heartRate,
    required this.date,
    this.coordinates = const [],
    this.routeTexture,
    this.pointPaces = const [],
    this.pointKm = const [],
    this.kmSplits = const [],
    this.cheersTotal = 0,
    this.cheersSupporters = 0,
    this.cheersByType = const {},
    this.topSupporterName,
    this.topSupporterCount = 0,
  });

  bool get hasCheers => cheersTotal > 0;

  /// Km acumulado de cada punto ([pointKm] o calculado del trazado).
  List<double> get kmAlong =>
      pointKm.length == coordinates.length ? pointKm : pointKmAlong(coordinates, distanceKm);

  /// Construye los datos desde una carrera finalizada (tracking en vivo u
  /// otra fuente sin `UserRoute`). [pace] en formato `m:ss` (sin "/km");
  /// si es null se calcula con distancia y duración.
  factory AuraData.fromRun({
    required double distanceKm,
    required Duration duration,
    String? pace,
    List<LatLng> routePoints = const [],
    String title = 'Mi carrera',
    DateTime? date,
    int calories = 0,
    int elevationGain = 0,
    int heartRate = 0,
    List<DateTime?> routeTimes = const [],
    Map<String, dynamic>? cheers,
  }) {
    final secs = duration.inSeconds;
    final coords = [for (final p in routePoints) Coordinate(lat: p.latitude, lng: p.longitude)];
    final byType = <String, int>{};
    final rawByType = cheers?['byType'];
    if (rawByType is Map) {
      rawByType.forEach((k, v) {
        if (v is num && v > 0) byType[k.toString()] = v.toInt();
      });
    }
    final tops = cheers?['topSupporters'];
    final top = tops is List && tops.isNotEmpty && tops.first is Map ? tops.first as Map : null;
    final kms = pointKmAlong(coords, distanceKm);
    final computedPace = distanceKm > 0 && secs > 0
        ? AuraCardComposer.formatPace(secs / distanceKm)
        : '--';
    return AuraData(
      title: title,
      distanceKm: distanceKm,
      pace: (pace == null || pace.trim().isEmpty) ? computedPace : pace.replaceAll('/km', '').trim(),
      duration: AuraCardComposer.formatDuration(secs),
      elevationGain: elevationGain,
      calories: calories,
      heartRate: heartRate,
      date: date ?? DateTime.now(),
      coordinates: coords,
      pointPaces: routeTimes.length == coords.length ? rollingPaces(coords, routeTimes) : const [],
      pointKm: kms,
      kmSplits: kmSplitsFromTimes(kms, routeTimes),
      cheersTotal: (cheers?['total'] as num?)?.toInt() ?? 0,
      cheersSupporters: (cheers?['supporters'] as num?)?.toInt() ?? 0,
      cheersByType: byType,
      topSupporterName: top?['name']?.toString(),
      topSupporterCount: (top?['count'] as num?)?.toInt() ?? 0,
    );
  }

  AuraData copyWith({
    ui.Image? routeTexture,
    bool clearTexture = false,
    List<Coordinate>? coordinates,
    List<double>? pointPaces,
    List<double>? pointKm,
  }) {
    return AuraData(
      title: title,
      distanceKm: distanceKm,
      pace: pace,
      duration: duration,
      elevationGain: elevationGain,
      calories: calories,
      heartRate: heartRate,
      date: date,
      coordinates: coordinates ?? this.coordinates,
      routeTexture: clearTexture ? null : (routeTexture ?? this.routeTexture),
      pointPaces: pointPaces ?? this.pointPaces,
      pointKm: pointKm ?? this.pointKm,
      kmSplits: kmSplits,
      cheersTotal: cheersTotal,
      cheersSupporters: cheersSupporters,
      cheersByType: cheersByType,
      topSupporterName: topSupporterName,
      topSupporterCount: topSupporterCount,
    );
  }

  /// Copia sin los primeros y últimos [meters] metros de la ruta (privacidad:
  /// zona de casa). La distancia y los tiempos no cambian.
  AuraData withHiddenEnds({double meters = kShareHideEndsMeters}) {
    final (start, end) = trimEndsRange(coordinates, meters: meters);
    if (start == 0 && end == coordinates.length) return this;
    return copyWith(
      clearTexture: true,
      coordinates: coordinates.sublist(start, end),
      pointPaces: pointPaces.length == coordinates.length ? pointPaces.sublist(start, end) : const [],
      pointKm: kmAlong.sublist(start, end),
    );
  }

  Map<String, dynamic> toStatsMap() {
    return {
      'title': title,
      'distance': distanceKm * 1000,
      'pace': pace,
      'duration': duration,
      'elevationGain': elevationGain,
      'calories': calories,
      'heartRate': heartRate,
      'startDate': date.toIso8601String(),
    };
  }
}

/// Widget Builder (Switch de plantillas).
class AuraCardBuilder extends StatelessWidget {
  final TemplateType templateType;
  final AuraData data;
  final AuraMetricsConfig metricsConfig;
  final ui.Image? mapImage;

  /// Personalización (foto, acento, fuente, título, stickers). Las plantillas
  /// clásicas solo usan la foto pequeña y los stickers.
  final CoverStyle style;

  /// Si se pasa, los stickers se pueden arrastrar sobre la card.
  final void Function(int index, Alignment alignment)? onStickerMoved;

  const AuraCardBuilder({
    super.key,
    required this.templateType,
    required this.data,
    required this.metricsConfig,
    this.mapImage,
    this.style = const CoverStyle(),
    this.onStickerMoved,
    this.aspectRatio = 9 / 16,
    this.cornerRadius = 20,
  });

  /// Radio de las esquinas. Con 0 el PNG exportado sale a sangre (sin
  /// esquinas transparentes); redondea fuera del RepaintBoundary.
  final double cornerRadius;

  /// Ancho / alto. 9:16 por defecto; los diseños con
  /// [TemplateTypeX.supportsFormats] también se ven en 4:5 y 1:1.
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    // Relación de aspecto 9:16 fija (Historias de Instagram/TikTok)
    return AspectRatio(
      aspectRatio: templateType.supportsFormats ? aspectRatio : 9 / 16,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(cornerRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildTemplate(),
            if (style.insetBytes != null || style.stickers.isNotEmpty)
              CoverOverlays(
                style: style,
                accent: style.accent ?? templateType.accent,
                onStickerMoved: onStickerMoved,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTemplate() {
    switch (templateType) {
      case TemplateType.distanciaRey:
        // Medidas fijas en px: se dibuja en un lienzo de 360×640 y se escala.
        return FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: 360,
            height: 640,
            child: DistanciaReyTemplateWidget(data: data, config: metricsConfig, mapImage: mapImage),
          ),
        );
      default:
        return AuraCoverTemplate(
          type: templateType,
          data: data,
          config: metricsConfig,
          style: style,
          mapImage: mapImage,
        );
    }
  }
}
