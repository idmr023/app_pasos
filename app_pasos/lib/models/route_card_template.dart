import 'package:flutter/material.dart';

enum TemplateType {
  cartografo,
  diario,
  distanciaRey,
  cyberHud,
  timeline,
  // Portadas (v4): construidas con widgets en aura_cover_templates.dart,
  // soportan foto de fondo, color de acento, fuente y título personalizados.
  revista,
  neonNocturno,
  minimal,
  polaroid,
  podio,
  dorsal,
  fotoMapa,
  atardecer,
  // Diseños para compartir (A-1, docs/IMPLEMENTACIONES_FUTURAS.md): en
  // aura_share_templates.dart; además de 9:16 admiten 4:5 y 1:1.
  lineaArte,
  ritmoColor,
  stickerDatos,
  animos,
  // Diseños pro (aura_pro_templates.dart). Sin fondo (PNG transparente):
  textoLimpio,
  bandaDatos,
  soloRuta,
  etiqueta,
  // Con tu foto:
  editorial,
  suizo,
  marco,
  fichaTecnica,
  // Bocetos (docs/Bocetos de portadas): todo en los bordes, la foto manda.
  // En aura_photo_templates.dart; admiten 4:5 y 1:1 y se ponen sobre video.
  rutaFirma,
  pulsoRitmo,
  constelacion,
  lineaMetro,
  boletoCombi,
  recortePeriodico,
  ofertaBodega,
  tableroAuto,
}

/// Formato de exportación. Las plantillas con [TemplateTypeX.supportsFormats]
/// admiten los tres; el resto siempre exporta historia 9:16.
enum ShareFormat {
  story(9 / 16, '9:16', 'Historia'),
  post(4 / 5, '4:5', 'Post'),
  square(1, '1:1', 'Cuadrado');

  final double ratio;
  final String label;
  final String title;
  const ShareFormat(this.ratio, this.label, this.title);
}

extension TemplateTypeX on TemplateType {
  String get id {
    switch (this) {
      case TemplateType.cartografo: return 'cartografo';
      case TemplateType.diario: return 'diario';
      case TemplateType.distanciaRey: return 'distancia_rey';
      case TemplateType.cyberHud: return 'cyber_hud';
      case TemplateType.timeline: return 'timeline';
      case TemplateType.revista: return 'revista';
      case TemplateType.neonNocturno: return 'neon_nocturno';
      case TemplateType.minimal: return 'minimal';
      case TemplateType.polaroid: return 'polaroid';
      case TemplateType.podio: return 'podio';
      case TemplateType.dorsal: return 'dorsal';
      case TemplateType.fotoMapa: return 'foto_mapa';
      case TemplateType.atardecer: return 'atardecer';
      case TemplateType.animos: return 'animos';
      case TemplateType.stickerDatos: return 'sticker_datos';
      case TemplateType.ritmoColor: return 'ritmo_color';
      case TemplateType.lineaArte: return 'linea_arte';
      case TemplateType.textoLimpio: return 'texto_limpio';
      case TemplateType.bandaDatos: return 'banda_datos';
      case TemplateType.soloRuta: return 'solo_ruta';
      case TemplateType.etiqueta: return 'etiqueta';
      case TemplateType.editorial: return 'editorial';
      case TemplateType.suizo: return 'suizo';
      case TemplateType.marco: return 'marco';
      case TemplateType.fichaTecnica: return 'ficha_tecnica';
      case TemplateType.rutaFirma: return 'ruta_firma';
      case TemplateType.pulsoRitmo: return 'pulso_ritmo';
      case TemplateType.constelacion: return 'constelacion';
      case TemplateType.lineaMetro: return 'linea_metro';
      case TemplateType.boletoCombi: return 'boleto_combi';
      case TemplateType.recortePeriodico: return 'recorte_periodico';
      case TemplateType.ofertaBodega: return 'oferta_bodega';
      case TemplateType.tableroAuto: return 'tablero_auto';
    }
  }

  String get displayName {
    switch (this) {
      case TemplateType.cartografo: return 'El Cartógrafo';
      case TemplateType.diario: return 'El Diario';
      case TemplateType.distanciaRey: return 'Distancia Rey';
      case TemplateType.cyberHud: return 'Cyber HUD';
      case TemplateType.timeline: return 'Línea de Tiempo';
      case TemplateType.revista: return 'Portada Revista';
      case TemplateType.neonNocturno: return 'Neón Nocturno';
      case TemplateType.minimal: return 'Minimal';
      case TemplateType.polaroid: return 'Polaroid';
      case TemplateType.podio: return 'Podio';
      case TemplateType.dorsal: return 'Dorsal Retro';
      case TemplateType.fotoMapa: return 'Foto + Mapa';
      case TemplateType.atardecer: return 'Atardecer';
      case TemplateType.animos: return 'Ánimos del Público';
      case TemplateType.stickerDatos: return 'Sticker de Datos';
      case TemplateType.ritmoColor: return 'Ritmo en Color';
      case TemplateType.lineaArte: return 'Línea de Arte';
      case TemplateType.textoLimpio: return 'Texto limpio';
      case TemplateType.bandaDatos: return 'Banda de datos';
      case TemplateType.soloRuta: return 'Solo ruta';
      case TemplateType.etiqueta: return 'Etiqueta';
      case TemplateType.editorial: return 'Editorial';
      case TemplateType.suizo: return 'Suizo';
      case TemplateType.marco: return 'Marco';
      case TemplateType.fichaTecnica: return 'Ficha técnica';
      case TemplateType.rutaFirma: return 'Ruta-firma';
      case TemplateType.pulsoRitmo: return 'Pulso de ritmo';
      case TemplateType.constelacion: return 'Constelación';
      case TemplateType.lineaMetro: return 'Línea de metro';
      case TemplateType.boletoCombi: return 'Boleto de combi';
      case TemplateType.recortePeriodico: return 'Recorte de periódico';
      case TemplateType.ofertaBodega: return 'Oferta de bodega';
      case TemplateType.tableroAuto: return 'Tablero de auto';
    }
  }

  String get subtitle {
    switch (this) {
      case TemplateType.cartografo: return 'Minimalismo puro sobre mapa 3D';
      case TemplateType.diario: return 'Estética Editorial / Revista';
      case TemplateType.distanciaRey: return 'Río de neón dentro del KM';
      case TemplateType.cyberHud: return 'Interfaz Sci-Fi con Crosshairs';
      case TemplateType.timeline: return 'Storytelling e hitos de carrera';
      case TemplateType.revista: return 'Tu carrera en portada de revista';
      case TemplateType.neonNocturno: return 'Ruta brillante para salidas de noche';
      case TemplateType.minimal: return 'Solo números, tipografía limpia';
      case TemplateType.polaroid: return 'Foto instantánea con nota escrita';
      case TemplateType.podio: return 'Medalla de oro y podio de stats';
      case TemplateType.dorsal: return 'Número de carrera vintage';
      case TemplateType.fotoMapa: return 'Mitad foto, mitad mapa';
      case TemplateType.atardecer: return 'Degradado retro con sol';
      case TemplateType.animos: return 'Quién te animó en vivo';
      case TemplateType.stickerDatos: return 'PNG transparente para tu foto';
      case TemplateType.ritmoColor: return 'La ruta pintada por ritmo';
      case TemplateType.lineaArte: return 'Tu ruta como logotipo';
      case TemplateType.textoLimpio: return 'Solo texto, sin fondo';
      case TemplateType.bandaDatos: return 'Fila de datos al pie, sin fondo';
      case TemplateType.soloRuta: return 'Trazado y km, sin fondo';
      case TemplateType.etiqueta: return 'Ficha compacta para pegar';
      case TemplateType.editorial: return 'Tu foto con datos de revista';
      case TemplateType.suizo: return 'Retícula clara y tipografía';
      case TemplateType.marco: return 'Foto enmarcada con su ficha';
      case TemplateType.fichaTecnica: return 'Datos en retícula de celdas';
      case TemplateType.rutaFirma: return 'Tu recorrido como un autógrafo';
      case TemplateType.pulsoRitmo: return 'Cada km es un latido';
      case TemplateType.constelacion: return 'Cada km es una estrella';
      case TemplateType.lineaMetro: return 'Cada km es una estación';
      case TemplateType.boletoCombi: return 'Pasaje S/ 0.00: correr es gratis';
      case TemplateType.recortePeriodico: return 'Tu carrera en titular';
      case TemplateType.ofertaBodega: return 'Antes: sofá. Ahora: tu tiempo';
      case TemplateType.tableroAuto: return 'Velocímetro de ritmo y odómetro';
    }
  }

  IconData get icon {
    switch (this) {
      case TemplateType.cartografo: return Icons.map;
      case TemplateType.diario: return Icons.auto_stories;
      case TemplateType.distanciaRey: return Icons.workspace_premium;
      case TemplateType.cyberHud: return Icons.radar;
      case TemplateType.timeline: return Icons.timeline;
      case TemplateType.revista: return Icons.menu_book;
      case TemplateType.neonNocturno: return Icons.nightlife;
      case TemplateType.minimal: return Icons.notes;
      case TemplateType.polaroid: return Icons.photo_camera_back;
      case TemplateType.podio: return Icons.military_tech;
      case TemplateType.dorsal: return Icons.confirmation_number;
      case TemplateType.fotoMapa: return Icons.splitscreen;
      case TemplateType.atardecer: return Icons.wb_twilight;
      case TemplateType.animos: return Icons.local_fire_department;
      case TemplateType.stickerDatos: return Icons.layers_outlined;
      case TemplateType.ritmoColor: return Icons.speed;
      case TemplateType.lineaArte: return Icons.gesture;
      case TemplateType.textoLimpio: return Icons.text_fields;
      case TemplateType.bandaDatos: return Icons.view_stream_outlined;
      case TemplateType.soloRuta: return Icons.route_outlined;
      case TemplateType.etiqueta: return Icons.label_outline;
      case TemplateType.editorial: return Icons.photo_outlined;
      case TemplateType.suizo: return Icons.grid_on;
      case TemplateType.marco: return Icons.crop_portrait;
      case TemplateType.fichaTecnica: return Icons.dashboard_outlined;
      case TemplateType.rutaFirma: return Icons.draw_outlined;
      case TemplateType.pulsoRitmo: return Icons.monitor_heart_outlined;
      case TemplateType.constelacion: return Icons.auto_awesome_outlined;
      case TemplateType.lineaMetro: return Icons.directions_subway_outlined;
      case TemplateType.boletoCombi: return Icons.receipt_long_outlined;
      case TemplateType.recortePeriodico: return Icons.newspaper_outlined;
      case TemplateType.ofertaBodega: return Icons.sell_outlined;
      case TemplateType.tableroAuto: return Icons.speed_outlined;
    }
  }

  /// Color de acento por defecto (usado en tarjetas de la grilla y como
  /// acento base de las portadas cuando el usuario no elige uno).
  Color get accent {
    switch (this) {
      case TemplateType.cartografo: return const Color(0xFF00D4FF);
      case TemplateType.diario: return const Color(0xFFF3F4F6);
      case TemplateType.distanciaRey: return const Color(0xFF00F5D4);
      case TemplateType.cyberHud: return const Color(0xFF00FF66);
      case TemplateType.timeline: return const Color(0xFF38BDF8);
      case TemplateType.revista: return const Color(0xFFFF3B30);
      case TemplateType.neonNocturno: return const Color(0xFFFF2BD6);
      case TemplateType.minimal: return const Color(0xFF111111);
      case TemplateType.polaroid: return const Color(0xFFFFB703);
      case TemplateType.podio: return const Color(0xFFFFC94A);
      case TemplateType.dorsal: return const Color(0xFFE63946);
      case TemplateType.fotoMapa: return const Color(0xFF00E5A0);
      case TemplateType.atardecer: return const Color(0xFFFF7A45);
      case TemplateType.animos: return const Color(0xFFFF6B35);
      case TemplateType.stickerDatos: return const Color(0xFFFFC94A);
      case TemplateType.ritmoColor: return const Color(0xFFEF4444);
      case TemplateType.lineaArte: return const Color(0xFFFF4D2E);
      case TemplateType.textoLimpio: return const Color(0xFFFFFFFF);
      case TemplateType.bandaDatos: return const Color(0xFFFFFFFF);
      case TemplateType.soloRuta: return const Color(0xFFFFFFFF);
      case TemplateType.etiqueta: return const Color(0xFFFF4D2E);
      case TemplateType.editorial: return const Color(0xFFFF4D2E);
      case TemplateType.suizo: return const Color(0xFFE63322);
      case TemplateType.marco: return const Color(0xFFFF4D2E);
      case TemplateType.fichaTecnica: return const Color(0xFF00E5A0);
      case TemplateType.rutaFirma: return const Color(0xFFFF5A1F);
      case TemplateType.pulsoRitmo: return const Color(0xFFFF5A1F);
      case TemplateType.constelacion: return const Color(0xFFFF5A1F);
      case TemplateType.lineaMetro: return const Color(0xFFFF5A1F);
      case TemplateType.boletoCombi: return const Color(0xFFE8461E);
      case TemplateType.recortePeriodico: return const Color(0xFFE8461E);
      case TemplateType.ofertaBodega: return const Color(0xFFFF5A1F);
      case TemplateType.tableroAuto: return const Color(0xFFFF5A1F);
    }
  }

  /// true para las portadas v4 (soportan foto de fondo, acento, fuente y título).
  bool get isCover => index >= TemplateType.revista.index;

  /// true si además de 9:16 se puede exportar en 4:5 y 1:1.
  bool get supportsFormats => index >= TemplateType.lineaArte.index;

  /// true si el fondo exportado es transparente (sticker para pegar encima de
  /// una foto propia).
  bool get isTransparent => const {
        TemplateType.stickerDatos,
        TemplateType.textoLimpio,
        TemplateType.bandaDatos,
        TemplateType.soloRuta,
        TemplateType.etiqueta,
      }.contains(this);

  /// Grupos de la galería a los que pertenece (puede ser más de uno).
  Set<ShareGroup> get groups => {
        for (final g in ShareGroup.values)
          if (g != ShareGroup.todos && g.types.contains(this)) g,
      };

  /// true si se puede poner encima de un video (ver [ShareGroup.video]).
  bool get supportsVideo => ShareGroup.video.types.contains(this);
}

/// Filtros de la galería de diseños (burbujas arriba). Un diseño puede estar
/// en varios grupos; "Todos" los muestra todos.
enum ShareGroup {
  todos('Todos', 'Todos los diseños.'),
  serio('Serio', 'Retícula, datos claros y tipografía sobria.'),
  minimalista('Minimalista', 'Lo justo: la ruta o los números y nada más.'),
  conFoto('Con tu foto', 'Elige «Tu foto de fondo»: el diseño va encima.'),
  video('Sobre video', 'Elige un video: el diseño va encima y descargas el .mp4.'),
  sinFondo('Sin fondo', 'PNG transparente: en Instagram pégalo como sticker sobre tu foto o video.'),
  creativo('Creativo', 'Ilustraciones y juegos con tus datos.'),
  peru('Hecho en Perú', 'Objetos de papel pegados sobre la foto, con humor limeño.'),
  clasicas('Clásicas', 'Los primeros diseños. Historia 9:16.');

  final String label;
  final String note;
  const ShareGroup(this.label, this.note);

  Set<TemplateType> get types {
    switch (this) {
      case ShareGroup.todos:
        return TemplateType.values.toSet();
      case ShareGroup.serio:
        return const {
          TemplateType.lineaMetro,
          TemplateType.pulsoRitmo,
          TemplateType.editorial,
          TemplateType.suizo,
          TemplateType.marco,
          TemplateType.fichaTecnica,
          TemplateType.bandaDatos,
          TemplateType.etiqueta,
          TemplateType.cartografo,
          TemplateType.diario,
          TemplateType.timeline,
        };
      case ShareGroup.minimalista:
        return const {
          TemplateType.rutaFirma,
          TemplateType.constelacion,
          TemplateType.textoLimpio,
          TemplateType.soloRuta,
          TemplateType.lineaArte,
          TemplateType.stickerDatos,
          TemplateType.minimal,
        };
      case ShareGroup.conFoto:
        return const {
          TemplateType.rutaFirma,
          TemplateType.pulsoRitmo,
          TemplateType.constelacion,
          TemplateType.lineaMetro,
          TemplateType.boletoCombi,
          TemplateType.recortePeriodico,
          TemplateType.ofertaBodega,
          TemplateType.tableroAuto,
          TemplateType.editorial,
          TemplateType.suizo,
          TemplateType.marco,
          TemplateType.fichaTecnica,
          TemplateType.lineaArte,
          TemplateType.ritmoColor,
          TemplateType.animos,
          TemplateType.revista,
          TemplateType.neonNocturno,
          TemplateType.minimal,
          TemplateType.polaroid,
          TemplateType.podio,
          TemplateType.dorsal,
          TemplateType.fotoMapa,
          TemplateType.atardecer,
        };
      case ShareGroup.video:
        // Diseños que dejan la imagen libre: van encima del video sin fondo.
        return const {
          TemplateType.rutaFirma,
          TemplateType.pulsoRitmo,
          TemplateType.constelacion,
          TemplateType.lineaMetro,
          TemplateType.boletoCombi,
          TemplateType.recortePeriodico,
          TemplateType.ofertaBodega,
          TemplateType.tableroAuto,
          TemplateType.textoLimpio,
          TemplateType.bandaDatos,
          TemplateType.soloRuta,
          TemplateType.stickerDatos,
          TemplateType.editorial,
        };
      case ShareGroup.sinFondo:
        return TemplateType.values.where((t) => t.isTransparent).toSet();
      case ShareGroup.creativo:
        return const {
          TemplateType.constelacion,
          TemplateType.tableroAuto,
          TemplateType.ritmoColor,
          TemplateType.animos,
          TemplateType.revista,
          TemplateType.neonNocturno,
          TemplateType.polaroid,
          TemplateType.podio,
          TemplateType.dorsal,
          TemplateType.fotoMapa,
          TemplateType.atardecer,
          TemplateType.distanciaRey,
          TemplateType.cyberHud,
        };
      case ShareGroup.peru:
        return const {TemplateType.boletoCombi, TemplateType.recortePeriodico, TemplateType.ofertaBodega};
      case ShareGroup.clasicas:
        return TemplateType.values.where((t) => !t.isCover).toSet();
    }
  }
}

class AuraMetricsConfig {
  final bool showMap;
  final bool showDistance;
  final bool showPace;
  final bool showTime;
  final bool showCalories;
  final bool showElevation;
  final bool showHeartRate;

  const AuraMetricsConfig({
    this.showMap = true,
    this.showDistance = true,
    this.showPace = true,
    this.showTime = true,
    this.showCalories = true,
    this.showElevation = true,
    this.showHeartRate = false,
  });

  AuraMetricsConfig copyWith({
    bool? showMap,
    bool? showDistance,
    bool? showPace,
    bool? showTime,
    bool? showCalories,
    bool? showElevation,
    bool? showHeartRate,
  }) {
    return AuraMetricsConfig(
      showMap: showMap ?? this.showMap,
      showDistance: showDistance ?? this.showDistance,
      showPace: showPace ?? this.showPace,
      showTime: showTime ?? this.showTime,
      showCalories: showCalories ?? this.showCalories,
      showElevation: showElevation ?? this.showElevation,
      showHeartRate: showHeartRate ?? this.showHeartRate,
    );
  }
}

class RouteCardTemplate {
  final String id;
  final String name;
  final String description;
  final TemplateType type;
  final Color routeColor;
  final Color glowColor;
  final Color primaryTextColor;
  final Color secondaryTextColor;
  final Color backgroundColor;
  final Color accentColor;
  final double routeLineWidth;
  final double glowWidth;
  final String mapboxStyleId;
  final String layoutType;
  final IconData icon;

  const RouteCardTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.routeColor,
    required this.glowColor,
    required this.primaryTextColor,
    required this.secondaryTextColor,
    required this.backgroundColor,
    required this.accentColor,
    required this.routeLineWidth,
    required this.glowWidth,
    required this.mapboxStyleId,
    required this.layoutType,
    required this.icon,
  });
}

final List<RouteCardTemplate> auraTemplates = [
  const RouteCardTemplate(
    id: 'cartografo',
    name: 'El Cartógrafo',
    description: 'Mapa 3D al 100% con tarjeta Glassmorphism en la parte inferior',
    type: TemplateType.cartografo,
    routeColor: Color(0xFF00D4FF),
    glowColor: Color(0xFF00D4FF),
    primaryTextColor: Colors.white,
    secondaryTextColor: Color(0xFF8A8A9E),
    backgroundColor: Color(0xFF0A0A1A),
    accentColor: Color(0xFFFF00FF),
    routeLineWidth: 6,
    glowWidth: 18,
    mapboxStyleId: 'mapbox/dark-v11',
    layoutType: 'cartografo',
    icon: Icons.map,
  ),
  const RouteCardTemplate(
    id: 'diario',
    name: 'El Diario',
    description: 'Día de la semana gigante y estética de revista de moda',
    type: TemplateType.diario,
    routeColor: Color(0xFFF3F4F6),
    glowColor: Colors.white24,
    primaryTextColor: Colors.white,
    secondaryTextColor: Color(0xFF9CA3AF),
    backgroundColor: Color(0xFF111827),
    accentColor: Color(0xFFE5E7EB),
    routeLineWidth: 4,
    glowWidth: 8,
    mapboxStyleId: 'mapbox/dark-v11',
    layoutType: 'diario',
    icon: Icons.auto_stories,
  ),
  const RouteCardTemplate(
    id: 'distancia_rey',
    name: 'Distancia Rey',
    description: 'Número de KM masivo usando ShaderMask con la foto/mapa de fondo',
    type: TemplateType.distanciaRey,
    routeColor: Color(0xFFFFD700),
    glowColor: Color(0xFFFFD700),
    primaryTextColor: Colors.white,
    secondaryTextColor: Color(0xFFFFE57F),
    backgroundColor: Color(0xFF0D0D11),
    accentColor: Color(0xFFFFD700),
    routeLineWidth: 6,
    glowWidth: 16,
    mapboxStyleId: 'mapbox/dark-v11',
    layoutType: 'distancia_rey',
    icon: Icons.workspace_premium,
  ),
  const RouteCardTemplate(
    id: 'cyber_hud',
    name: 'Cyber HUD',
    description: 'Interfaz Sci-Fi con verde fósforo, crosshairs y corchetes angulares',
    type: TemplateType.cyberHud,
    routeColor: Color(0xFF00FF66),
    glowColor: Color(0xFF00FF66),
    primaryTextColor: Colors.white,
    secondaryTextColor: Color(0xFF00FF66),
    backgroundColor: Color(0xFF050811),
    accentColor: Color(0xFFFF0055),
    routeLineWidth: 5,
    glowWidth: 15,
    mapboxStyleId: 'mapbox/dark-v11',
    layoutType: 'cyber_hud',
    icon: Icons.radar,
  ),
  const RouteCardTemplate(
    id: 'timeline',
    name: 'Línea de Tiempo',
    description: 'Storytelling e hitos visuales estilo pase de abordar premium',
    type: TemplateType.timeline,
    routeColor: Color(0xFF38BDF8),
    glowColor: Color(0xFF38BDF8),
    primaryTextColor: Colors.white,
    secondaryTextColor: Color(0xFF94A3B8),
    backgroundColor: Color(0xFF0F172A),
    accentColor: Color(0xFF38BDF8),
    routeLineWidth: 4,
    glowWidth: 10,
    mapboxStyleId: 'mapbox/streets-v12',
    layoutType: 'timeline',
    icon: Icons.timeline,
  ),
];

RouteCardTemplate getTemplateById(String id) {
  return auraTemplates.firstWhere((t) => t.id == id, orElse: () => auraTemplates[0]);
}

