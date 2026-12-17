import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../models/cover_style.dart';
import '../../models/route_card_template.dart';
import '../../models/wallet.dart';
import '../../providers/wallet_provider.dart';
import '../../widgets/aura_card_builder.dart';
import '../../widgets/route_texture_renderer.dart';
import '../../widgets/template_selector.dart';
import '../../widgets/wallet_widgets.dart';
import '../../services/video_cover_renderer.dart';
import 'video_cover_sheet.dart';

/// Editor de portadas (Share Aura v4).
///
/// - Galería (vista inicial): todos los diseños a la vez, con burbujas arriba
///   para filtrar por grupo ([ShareGroup]: Serio, Minimalista, Con tu foto,
///   Sobre video, Sin fondo, Creativo, Hecho en Perú, Clásicas). Tocar uno
///   abre una hoja con la vista grande y Descargar / Compartir / Editar.
/// - «Sobre video» (Android/iOS/macOS): eliges un video, el diseño va encima
///   y se descarga o comparte el .mp4 ([VideoCoverSheet]).
/// - Editor: carrusel animado (PageView) con TODAS las plantillas.
/// - Foto de fondo / foto pequeña desde galería o cámara (solo en el
///   dispositivo, en memoria como bytes: funciona también en web).
/// - Acento, fuente, título, métricas visibles y stickers arrastrables.
/// - Exporta la plantilla visible a PNG de 1080 px de ancho (9:16) y la
///   comparte (share_plus) o la guarda en la galería (gal).
/// - Diseños para compartir (Línea de Arte, Ritmo en Color, Sticker de Datos,
///   Ánimos): además en 4:5 y 1:1; el sticker sale con fondo transparente.
/// - "Ocultar inicio y fin" (activo por defecto) quita los primeros y últimos
///   200 m del trazado en todas las plantillas (zona de casa).
class CoverEditorScreen extends StatefulWidget {
  final AuraData data;
  final ui.Image? mapImage;
  final TemplateType initialTemplate;

  const CoverEditorScreen({
    super.key,
    required this.data,
    this.mapImage,
    this.initialTemplate = TemplateType.revista,
    this.title = 'Compartir',
    this.subtitle,
    this.onImageCard,
  });

  /// Título de la galería ("Estudio" cuando se entra desde una ruta).
  final String title;
  final String? subtitle;

  /// Si se pasa, la galería ofrece "Card con imagen" (pantalla aparte).
  final VoidCallback? onImageCard;

  /// Atajo para abrir el editor al terminar una carrera en vivo.
  /// [pace] en formato `m:ss` (opcional: se calcula si es null).
  CoverEditorScreen.forRun({
    super.key,
    required double distanceKm,
    required Duration duration,
    String? pace,
    List<LatLng> routePoints = const [],
    String title = 'Mi carrera',
    DateTime? date,
    List<DateTime?> routeTimes = const [],
    Map<String, dynamic>? cheers,
    this.initialTemplate = TemplateType.lineaArte,
  })  : title = 'Compartir',
        subtitle = null,
        onImageCard = null,
        data = AuraData.fromRun(
          distanceKm: distanceKm,
          duration: duration,
          pace: pace,
          routePoints: routePoints,
          title: title,
          date: date,
          routeTimes: routeTimes,
          cheers: cheers,
        ),
        mapImage = null;

  @override
  State<CoverEditorScreen> createState() => _CoverEditorScreenState();
}

class _CoverEditorScreenState extends State<CoverEditorScreen> with TickerProviderStateMixin {
  static const _maxStickers = 8;
  static const _stickerSlots = [
    Alignment(-0.6, -0.5),
    Alignment(0.6, -0.25),
    Alignment(0, 0.15),
    Alignment(-0.55, 0.5),
    Alignment(0.55, 0.65),
    Alignment(0, -0.75),
    Alignment(-0.7, 0.85),
    Alignment(0.7, -0.8),
  ];

  // Primero los bocetos nuevos, los sin fondo y los profesionales. "Ánimos"
  // solo si hubo ánimos; "Pulso de ritmo" solo con parciales por km.
  late final List<TemplateType> _templates = [
    ...TemplateType.values.where((t) => t.index >= TemplateType.rutaFirma.index && _available(t)),
    ...TemplateType.values.where((t) => t.isTransparent),
    ...TemplateType.values.where((t) =>
        t.supportsFormats && !t.isTransparent && t.index < TemplateType.rutaFirma.index && _available(t)),
    ...TemplateType.values.where((t) => t.isCover && !t.supportsFormats),
    ...TemplateType.values.where((t) => !t.isCover),
  ];

  bool _available(TemplateType t) {
    if (t == TemplateType.animos) return widget.data.hasCheers;
    if (t == TemplateType.pulsoRitmo) return widget.data.kmSplits.length >= 2;
    return true;
  }
  late final List<GlobalKey> _keys = List.generate(_templates.length, (_) => GlobalKey());
  late PageController _pageController;
  late bool _editing;
  late final TabController _tabController;
  late final TextEditingController _titleController;
  final ImagePicker _picker = ImagePicker();
  final math.Random _rnd = math.Random();

  late AuraData _data;

  /// [_data] tal como se dibuja (sin inicio/fin si [_hideEnds]).
  late AuraData _view;
  bool _hideEnds = true;
  int _textureJob = 0;
  ShareFormat _format = ShareFormat.story;
  late int _index;
  CoverStyle _style = const CoverStyle();
  AuraMetricsConfig _config = const AuraMetricsConfig();
  bool _isProcessing = false;

  /// Filtro de la galería (burbujas de arriba).
  ShareGroup _group = ShareGroup.todos;

  /// Video del grupo «Sobre video» (null = aún no elegido).
  CoverVideo? _video;
  bool _loadingVideo = false;

  bool get _videoMode => _group == ShareGroup.video;

  /// Estilo con el que se dibuja [t]: en modo video, sin fondo.
  CoverStyle _styleFor(TemplateType t) =>
      _videoMode && t.supportsVideo ? _style.copyWith(hideBackground: true) : _style;

  TemplateType get _current => _templates[_index];

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    _index = math.max(0, _templates.indexOf(widget.initialTemplate));
    _pageController = PageController(viewportFraction: 0.72, initialPage: _index);
    _editing = false;
    _tabController = TabController(length: 4, vsync: this)..addListener(() => setState(() {}));
    _titleController = TextEditingController(text: _data.title);
    // Portadas premium / stickers: estado del monedero de pasos.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ensureWalletLoaded(context);
    });

    _updateView();
  }

  /// Recalcula [_view] y, si hace falta, la textura neón de "Distancia Rey"
  /// (se pinta con el trazado ya recortado para no revelar la zona de casa).
  void _updateView() {
    final base = _hideEnds ? _data.withHiddenEnds() : _data;
    _view = base;
    if (base.routeTexture == null && base.coordinates.length >= 2) {
      final job = ++_textureJob;
      RouteTextureRenderer.render(coordinates: base.coordinates).then((tex) {
        if (!mounted || tex == null || job != _textureJob) return;
        setState(() => _view = _view.copyWith(routeTexture: tex));
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _tabController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  /// Abre el editor (carrusel) en [t].
  void _openEditor(TemplateType t) {
    final i = math.max(0, _templates.indexOf(t));
    _pageController.dispose();
    _pageController = PageController(viewportFraction: 0.72, initialPage: i);
    setState(() {
      _index = i;
      _editing = true;
    });
  }

  void _goTo(int i) {
    _pageController.animateToPage(i, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  void _surprise() {
    final covers = [for (var i = 0; i < _templates.length; i++) if (_templates[i].isCover && i != _index) i];
    final next = covers[_rnd.nextInt(covers.length)];
    setState(() {
      _style = _style.copyWith(
        accent: coverAccentPresets[_rnd.nextInt(coverAccentPresets.length)],
        fontFamily: coverFonts[_rnd.nextInt(coverFonts.length)],
      );
    });
    _goTo(next);
  }

  // ───────────── Fotos ─────────────

  Future<Uint8List?> _pick(ImageSource source) async {
    try {
      final file = await _picker.pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 90);
      if (file == null) return null;
      return await file.readAsBytes();
    } catch (_) {
      _snack(source == ImageSource.camera
          ? 'No se pudo abrir la cámara en este dispositivo'
          : 'No se pudo abrir la galería', error: true);
      return null;
    }
  }

  Future<void> _pickBackground(ImageSource source) async {
    final bytes = await _pick(source);
    if (bytes == null || !mounted) return;
    setState(() => _style = _style.copyWith(photoBytes: bytes));
    if (_editing && !_current.isCover) _snack('La foto de fondo se ve en las portadas nuevas (Revista, Polaroid...)');
  }

  Future<void> _pickInset() async {
    final bytes = await _pick(ImageSource.gallery);
    if (bytes == null || !mounted) return;
    setState(() => _style = _style.copyWith(insetBytes: bytes));
  }

  /// Elige un video de la galería. true si quedó uno listo.
  Future<bool> _pickVideo() async {
    if (_loadingVideo) return false;
    XFile? file;
    try {
      file = await _picker.pickVideo(source: ImageSource.gallery);
    } catch (_) {
      _snack('No se pudo abrir la galería de videos', error: true);
      return false;
    }
    if (file == null || !mounted) return false;
    setState(() => _loadingVideo = true);
    try {
      final video = await VideoCoverRenderer.inspect(file.path);
      if (!mounted) return false;
      setState(() => _video = video);
      return true;
    } catch (_) {
      _snack('No se pudo leer ese video', error: true);
      return false;
    } finally {
      if (mounted) setState(() => _loadingVideo = false);
    }
  }

  // ───────────── Stickers ─────────────

  void _addSticker(String text, {bool badge = false}) {
    if (_style.stickers.length >= _maxStickers) {
      _snack('Máximo $_maxStickers stickers');
      return;
    }
    final slot = _stickerSlots[_style.stickers.length % _stickerSlots.length];
    setState(() => _style = _style.copyWith(
          stickers: [..._style.stickers, CoverSticker(text: text, isBadge: badge, alignment: slot)],
        ));
  }

  void _moveSticker(int i, Alignment a) {
    final list = [..._style.stickers];
    if (i >= list.length) return;
    list[i] = list[i].copyWith(alignment: a);
    setState(() => _style = _style.copyWith(stickers: list));
  }

  void _removeSticker(int i) {
    final list = [..._style.stickers]..removeAt(i);
    setState(() => _style = _style.copyWith(stickers: list));
  }

  // ───────────── Portadas premium (tienda de pasos) ─────────────

  bool _isLocked(TemplateType t) => !context.read<WalletProvider>().isTemplateUnlocked(t);

  Future<void> _unlockCurrent() => _unlock(_current);

  Future<void> _unlock(TemplateType t) async {
    final itemId = premiumCoverItems[t];
    if (itemId == null) return;
    final ok = await showWalletPurchaseSheet(
      context,
      itemId: itemId,
      title: 'Portada ${t.displayName}',
      subtitle: 'Desbloquéala para exportarla y compartirla cuando quieras',
      icon: t.icon,
    );
    if (ok) _snack('¡Portada ${t.displayName} desbloqueada!');
  }

  Future<void> _unlockStickers(StickerPack pack) async {
    final ok = await showWalletPurchaseSheet(
      context,
      itemId: pack.itemId,
      title: pack.name,
      subtitle: 'Stickers extra para tus portadas',
      icon: Icons.emoji_emotions_rounded,
    );
    if (ok) _snack('¡${pack.name} desbloqueado!');
  }

  // ───────────── Exportación ─────────────

  Future<Uint8List?> _capture(GlobalKey key) async {
    final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || boundary.size.width == 0) return null;
    // PNG de 1080 px de ancho sin importar el tamaño de pantalla.
    final ratio = (1080 / boundary.size.width).clamp(1.0, 8.0);
    final image = await boundary.toImage(pixelRatio: ratio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return byteData?.buffer.asUint8List();
  }

  /// Comparte el diseño [t] dibujado en [key]. true si se abrió el menú.
  Future<bool> _shareDesign(TemplateType t, GlobalKey key) async {
    if (_isLocked(t)) {
      await _unlock(t);
      return false;
    }
    try {
      final bytes = await _capture(key);
      if (bytes == null) return false;
      final xfile = XFile.fromData(
        bytes,
        mimeType: 'image/png',
        name: 'hybridpace_${t.id}_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await Share.shareXFiles([xfile], text: 'Mi entrenamiento en HybridPace');
      return true;
    } catch (e) {
      _snack('Error al compartir: $e', error: true);
      return false;
    }
  }

  /// Guarda el diseño [t] en la galería (álbum HybridPace). En web descarga.
  Future<bool> _saveDesign(TemplateType t, GlobalKey key) async {
    if (kIsWeb) return _shareDesign(t, key);
    if (_isLocked(t)) {
      await _unlock(t);
      return false;
    }
    try {
      final bytes = await _capture(key);
      if (bytes == null) return false;
      if (!await Gal.hasAccess(toAlbum: true)) {
        await Gal.requestAccess(toAlbum: true);
      }
      await Gal.putImageBytes(bytes, album: 'HybridPace');
      _snack(t.isTransparent ? 'Guardado sin fondo en la galería' : 'Guardado en la galería');
      return true;
    } catch (_) {
      _snack('No se pudo guardar (disponible en Android/iOS)', error: true);
      return false;
    }
  }

  Future<void> _share() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      await _shareDesign(_current, _keys[_index]);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _save() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      await _saveDesign(_current, _keys[_index]);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppTheme.error : AppTheme.secondary),
    );
  }

  // ───────────── UI ─────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _editing = false);
      },
      child: _editing ? _buildEditor(context) : _buildGallery(context),
    );
  }

  Widget _buildEditor(BuildContext context) {
    final accent = _style.accent ?? _current.accent;
    final uiAccent = accent.computeLuminance() < 0.05 ? Colors.white : accent;
    final locked = context.watch<WalletProvider>().lockedTemplates;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: 'Ver todos los diseños',
          icon: const Icon(Icons.grid_view_rounded),
          onPressed: () => setState(() => _editing = false),
        ),
        title: Text('Editar diseño', style: AppTheme.titleLarge),
        actions: [
          const Center(child: WalletBalanceChip()),
          IconButton(
            tooltip: 'Sorpréndeme',
            icon: const Icon(Icons.casino_outlined),
            onPressed: _surprise,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _buildCarousel(locked)),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: Padding(
                key: ValueKey(_current),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Column(children: [
                  Text(_current.displayName,
                      style: TextStyle(color: uiAccent, fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(_current.subtitle, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                  if (_current.supportsFormats) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      for (final f in ShareFormat.values)
                        _choice('${f.title} ${f.label}', _format == f, () => setState(() => _format = f)),
                    ]),
                  ],
                ]),
              ),
            ),
            TemplateSelector(
              templates: _templates,
              selected: _current,
              locked: locked,
              onChanged: (t) => _goTo(_templates.indexOf(t)),
            ),
            TabBar(
              controller: _tabController,
              indicatorColor: uiAccent,
              labelColor: uiAccent,
              unselectedLabelColor: Colors.white54,
              labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              tabs: const [
                Tab(height: 44, icon: Icon(Icons.photo_outlined, size: 18), text: 'Foto'),
                Tab(height: 44, icon: Icon(Icons.palette_outlined, size: 18), text: 'Estilo'),
                Tab(height: 44, icon: Icon(Icons.bar_chart, size: 18), text: 'Datos'),
                Tab(height: 44, icon: Icon(Icons.emoji_emotions_outlined, size: 18), text: 'Stickers'),
              ],
            ),
            SizedBox(
              height: 170,
              child: TabBarView(
                controller: _tabController,
                children: [_photoTab(), _styleTab(), _dataTab(), _stickerTab()],
              ),
            ),
            if (locked.contains(_current))
              _buildUnlockAction()
            else if (_videoMode && _current.supportsVideo)
              _buildVideoAction()
            else
              _buildActions(uiAccent),
          ],
        ),
      ),
    );
  }

  // ───────────── Galería ─────────────

  /// Grupos que se ofrecen arriba (sin «Sobre video» donde no se puede
  /// codificar video, p. ej. en la web).
  List<ShareGroup> get _groups => [
        for (final g in ShareGroup.values)
          if (g != ShareGroup.video || VideoCoverRenderer.supported)
            if (_templates.any(g.types.contains)) g,
      ];

  /// Diseños del grupo elegido. En 4:5 y 1:1 solo los que admiten el formato.
  List<TemplateType> get _visible => [
        for (final t in _templates)
          if (_group.types.contains(t) && (_format == ShareFormat.story || t.supportsFormats)) t,
      ];

  Widget _buildGallery(BuildContext context) {
    final locked = context.watch<WalletProvider>().lockedTemplates;
    final items = _visible;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: AppTheme.titleLarge),
            if (widget.subtitle != null)
              Text(widget.subtitle!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ],
        ),
        actions: [
          const Center(child: WalletBalanceChip()),
          IconButton(
            tooltip: 'Editar título, color y datos',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => _openEditor(items.contains(_current) || items.isEmpty ? _current : items.first),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _groupBubbles(),
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                const pad = 16.0;
                const gap = 12.0;
                final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 600 ? 3 : 2);
                final cellW = (box.maxWidth - pad * 2 - gap * (cols - 1)) / cols;
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: _galleryToolbar()),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(pad, 14, pad, 10),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          items.isEmpty
                              ? 'Ningún diseño de «${_group.label}» sale en ${_format.title} ${_format.label}: prueba Historia 9:16.'
                              : '${_group.note} ${items.length} diseño${items.length == 1 ? '' : 's'}.',
                          style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                        ),
                      ),
                    ),
                    if (items.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: pad),
                        sliver: SliverGrid(
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            mainAxisSpacing: gap,
                            crossAxisSpacing: gap,
                            // Tarjeta + nombre debajo. Todas iguales: en 4:5 y 1:1
                            // solo salen las que admiten el formato.
                            mainAxisExtent: cellW / _format.ratio + 30,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, i) => _galleryCard(items[i], locked.contains(items[i])),
                            childCount: items.length,
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  /// Burbujas para filtrar la galería por grupo.
  Widget _groupBubbles() {
    final groups = _groups;
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        itemCount: groups.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final g = groups[i];
          final selected = g == _group;
          return ChoiceChip(
            key: ValueKey('shareGroup_${g.name}'),
            label: Text(g.label),
            avatar: g == ShareGroup.video
                ? Icon(Icons.movie_outlined, size: 16, color: selected ? Colors.black : Colors.white70)
                : null,
            selected: selected,
            onSelected: (_) => setState(() => _group = g),
            showCheckmark: false,
            selectedColor: AppTheme.primary,
            backgroundColor: AppTheme.surfaceAlt,
            labelStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.black : Colors.white70,
            ),
            side: BorderSide(color: selected ? AppTheme.primary : AppTheme.border),
            shape: const StadiumBorder(),
            visualDensity: VisualDensity.compact,
          );
        },
      ),
    );
  }

  /// Formato + foto de fondo o video (se aplican a todos los diseños a la vez).
  Widget _galleryToolbar() {
    final s = _style;
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: AppTheme.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<ShareFormat>(
            segments: [
              for (final f in ShareFormat.values)
                ButtonSegment(value: f, label: Text('${f.title} ${f.label}', style: const TextStyle(fontSize: 12))),
            ],
            selected: {_format},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _format = v.first),
            style: SegmentedButton.styleFrom(
              foregroundColor: Colors.white70,
              selectedForegroundColor: Colors.black,
              selectedBackgroundColor: AppTheme.primary,
              side: const BorderSide(color: AppTheme.border),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(height: 10),
          if (_videoMode)
            Row(
              children: [
                if (_video?.thumbnail != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(_video!.thumbnail!, width: 36, height: 36, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loadingVideo ? null : _pickVideo,
                    icon: _loadingVideo
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.video_library_outlined, size: 18),
                    label: Text(_video == null ? 'Elegir video' : 'Cambiar video'),
                    style: buttonStyle,
                  ),
                ),
                if (_video != null)
                  IconButton(
                    tooltip: 'Quitar video',
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => setState(() => _video = null),
                  ),
              ],
            )
          else
            Row(
              children: [
                if (s.photoBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(s.photoBytes!, width: 36, height: 36, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _pickBackground(ImageSource.gallery),
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                    label: Text(s.hasPhoto ? 'Cambiar tu foto' : 'Tu foto de fondo'),
                    style: buttonStyle,
                  ),
                ),
                if (s.hasPhoto)
                  IconButton(
                    tooltip: 'Quitar foto',
                    icon: const Icon(Icons.close, color: Colors.white54),
                    onPressed: () => setState(() => _style = _style.copyWith(clearPhoto: true)),
                  ),
              ],
            ),
          if (widget.onImageCard != null && !_videoMode) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: widget.onImageCard,
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('Card con imagen y panel de datos'),
                style: buttonStyle,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            _videoMode
                ? 'Toca un diseño para verlo sobre tu video y descargar el .mp4.'
                : 'Toca un diseño para descargarlo o compartirlo.',
            style: AppTheme.bodySmall.copyWith(color: AppTheme.darkGrey),
          ),
        ],
      ),
    );
  }

  Widget _galleryCard(TemplateType t, bool locked) {
    final onVideo = _videoMode && t.supportsVideo;
    return GestureDetector(
      key: ValueKey('galleryCard_${t.id}'),
      onTap: () => _openActions(t),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (onVideo && _video?.thumbnail != null)
                    Image.memory(_video!.thumbnail!, fit: BoxFit.cover, gaplessPlayback: true)
                  else if (t.isTransparent || onVideo)
                    const CustomPaint(painter: _CheckerPainter()),
                  RepaintBoundary(
                    child: IgnorePointer(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox(
                          // Se dibuja a 360 px y se escala: mismas proporciones que el PNG.
                          width: 360,
                          child: AuraCardBuilder(
                            templateType: t,
                            data: _view,
                            metricsConfig: _config,
                            mapImage: widget.mapImage,
                            style: _styleFor(t),
                            aspectRatio: _format.ratio,
                            cornerRadius: 0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (locked)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: LockedPriceBadge(
                        price: context.read<WalletProvider>().priceOf(premiumCoverItems[t]!),
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(t.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  /// Hoja del video: el diseño [t] encima y Descargar / Compartir el .mp4.
  Future<void> _openVideoSheet(TemplateType t) async {
    if (_video == null && !await _pickVideo()) return;
    if (!mounted || _video == null) return;
    var next = 0; // 1 = cambiar video, 2 = editar
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(8))),
      builder: (sheetContext) => VideoCoverSheet(
        template: t,
        data: _view,
        config: _config,
        style: _styleFor(t),
        mapImage: widget.mapImage,
        format: _format,
        video: _video!,
        onChangeVideo: () {
          next = 1;
          Navigator.of(sheetContext).pop();
        },
        onEdit: () {
          next = 2;
          Navigator.of(sheetContext).pop();
        },
      ),
    );
    if (!mounted) return;
    if (next == 1 && await _pickVideo() && mounted) {
      await _openVideoSheet(t);
    } else if (next == 2) {
      _openEditor(t);
    }
  }

  /// Hoja con la vista grande del diseño y Descargar / Compartir / Editar.
  Future<void> _openActions(TemplateType t) async {
    if (_videoMode && t.supportsVideo && VideoCoverRenderer.supported) return _openVideoSheet(t);
    final key = GlobalKey();
    var busy = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(8))),
      builder: (sheetContext) => StatefulBuilder(builder: (sheetContext, setSheet) {
        final locked = !sheetContext.watch<WalletProvider>().isTemplateUnlocked(t);
        final ratio = t.supportsFormats ? _format.ratio : 9 / 16;
        final size = MediaQuery.of(sheetContext).size;
        final w = math.min(size.width - 48, size.height * 0.58 * ratio);

        Future<void> run(Future<bool> Function() action, {bool closeOnDone = false}) async {
          if (busy) return;
          setSheet(() => busy = true);
          final ok = await action();
          if (!sheetContext.mounted) return;
          setSheet(() => busy = false);
          if (ok && closeOnDone) Navigator.of(sheetContext).pop();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(width: 36, height: 4, color: Colors.white24),
                const SizedBox(height: 14),
                SizedBox(
                  width: w,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Stack(
                      children: [
                        if (t.isTransparent) const Positioned.fill(child: CustomPaint(painter: _CheckerPainter())),
                        RepaintBoundary(
                          key: key,
                          child: AuraCardBuilder(
                            templateType: t,
                            data: _view,
                            metricsConfig: _config,
                            mapImage: widget.mapImage,
                            style: _style,
                            aspectRatio: _format.ratio,
                            cornerRadius: 0,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(t.displayName, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  t.isTransparent ? 'PNG sin fondo · ${t.subtitle}' : t.subtitle,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 16),
                if (locked)
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _unlock(t),
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(
                          'Desbloquear por ${formatPasos(context.read<WalletProvider>().priceOf(premiumCoverItems[t] ?? ''))} pasos'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.gold,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: busy ? null : () => run(() => _saveDesign(t, key), closeOnDone: true),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Descargar'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: AppTheme.border),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: busy ? null : () => run(() => _shareDesign(t, key)),
                          icon: busy
                              ? const SizedBox(
                                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                              : const Icon(Icons.ios_share_rounded, size: 18),
                          label: Text(busy ? 'Generando…' : 'Compartir'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                      ),
                    ],
                  ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(sheetContext).pop();
                    _openEditor(t);
                  },
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Editar título, color, datos y stickers'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildUnlockAction() {
    final price = context.read<WalletProvider>().priceOf(premiumCoverItems[_current] ?? '');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: _unlockCurrent,
          icon: const Icon(Icons.lock_open_rounded, size: 18),
          label: Text('Desbloquear por ${formatPasos(price)} pasos'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.gold,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
        ),
      ),
    );
  }

  Widget _buildCarousel(Set<TemplateType> locked) {
    // En la pestaña Stickers se bloquea el swipe para poder arrastrarlos.
    final dragStickers = _tabController.index == 3;
    return PageView.builder(
      controller: _pageController,
      itemCount: _templates.length,
      physics: dragStickers ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
      onPageChanged: (i) => setState(() => _index = i),
      itemBuilder: (context, i) {
        return AnimatedBuilder(
          animation: _pageController,
          builder: (context, child) {
            var page = _index.toDouble();
            if (_pageController.hasClients && _pageController.position.haveDimensions) {
              page = _pageController.page ?? page;
            }
            final diff = (page - i).abs().clamp(0.0, 1.0);
            return Opacity(
              opacity: 1 - diff * 0.45,
              child: Transform.scale(scale: 1 - diff * 0.12, child: child),
            );
          },
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: GestureDetector(
                onTap: i == _index ? null : () => _goTo(i),
                child: Stack(
                  alignment: Alignment.topRight,
                  children: [
                    // Cuadro del video detrás (no sale en el PNG).
                    if (_videoMode && _templates[i].supportsVideo && _video?.thumbnail != null)
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(_video!.thumbnail!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                      )
                    // Damero para ver la transparencia (no sale en el PNG).
                    else if (_templates[i].isTransparent || (_videoMode && _templates[i].supportsVideo))
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: const CustomPaint(painter: _CheckerPainter()),
                        ),
                      ),
                    // Redondeo fuera del RepaintBoundary: el PNG sale a sangre.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: RepaintBoundary(
                        key: _keys[i],
                        child: AuraCardBuilder(
                          templateType: _templates[i],
                          data: _view,
                          metricsConfig: _config,
                          mapImage: widget.mapImage,
                          style: _styleFor(_templates[i]),
                          aspectRatio: _format.ratio,
                          cornerRadius: 0,
                          onStickerMoved: (i == _index && dragStickers) ? _moveSticker : null,
                        ),
                      ),
                    ),
                    // Fuera del RepaintBoundary: no sale en la imagen exportada.
                    if (locked.contains(_templates[i]))
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: GestureDetector(
                          onTap: i == _index ? _unlockCurrent : null,
                          child: LockedPriceBadge(
                            price: context.read<WalletProvider>().priceOf(premiumCoverItems[_templates[i]]!),
                            fontSize: 13,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// En modo video: vuelve a la hoja del video con el diseño editado.
  Widget _buildVideoAction() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () {
            final t = _current;
            setState(() => _editing = false);
            _openActions(t);
          },
          icon: const Icon(Icons.movie_creation_outlined, size: 18),
          label: Text(_video == null ? 'Elegir video' : 'Ponerlo en el video'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primary,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
        ),
      ),
    );
  }

  Widget _buildActions(Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _isProcessing ? null : _save,
              icon: const Icon(Icons.download, size: 18),
              label: const Text('Guardar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: AppTheme.border),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: ElevatedButton.icon(
              onPressed: _isProcessing ? null : _share,
              icon: _isProcessing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                  : const Icon(Icons.share, size: 18),
              label: Text(_isProcessing ? 'Generando...' : 'Compartir'),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: accent.computeLuminance() > 0.5 ? Colors.black : Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────── Pestañas ─────────────

  Widget _panel(List<Widget> children) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(color: Colors.white38, fontSize: 11)),
      );

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 6),
        child: Text(text.toUpperCase(),
            style: AppTheme.labelLarge.copyWith(fontSize: 11)),
      );

  Widget _smallButton(IconData icon, String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white70,
          side: const BorderSide(color: AppTheme.border),
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(width: 92, child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12))),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 2, overlayShape: SliderComponentShape.noOverlay),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: AppTheme.primary,
              inactiveColor: Colors.white24,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _photoTab() {
    final s = _style;
    return _panel([
      if (!_current.isCover) _hint('Las plantillas clásicas no usan foto de fondo: prueba Revista, Polaroid, Dorsal...'),
      if (_current.isTransparent) _hint('El sticker sale con fondo transparente: pégalo encima de tu foto en Instagram.'),
      Wrap(children: [
        _smallButton(Icons.photo_library_outlined, 'Galería', () => _pickBackground(ImageSource.gallery)),
        _smallButton(Icons.photo_camera_outlined, 'Cámara', () => _pickBackground(ImageSource.camera)),
        if (s.hasPhoto)
          _smallButton(Icons.delete_outline, 'Quitar', () => setState(() => _style = s.copyWith(clearPhoto: true))),
      ]),
      if (s.hasPhoto) ...[
        _slider('Oscurecer', s.photoDarken, 0, 0.85, (v) => setState(() => _style = _style.copyWith(photoDarken: v))),
        _slider('Desenfoque', s.photoBlur, 0, 15, (v) => setState(() => _style = _style.copyWith(photoBlur: v))),
        _slider('Zoom', s.photoZoom, 1, 2.5, (v) => setState(() => _style = _style.copyWith(photoZoom: v))),
        _slider('Encuadre ↔', s.photoAlignment.x, -1, 1,
            (v) => setState(() => _style = _style.copyWith(photoAlignment: Alignment(v, _style.photoAlignment.y)))),
        _slider('Encuadre ↕', s.photoAlignment.y, -1, 1,
            (v) => setState(() => _style = _style.copyWith(photoAlignment: Alignment(_style.photoAlignment.x, v)))),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          _choice('Rellenar', s.photoFit == BoxFit.cover, () => setState(() => _style = _style.copyWith(photoFit: BoxFit.cover))),
          _choice('Completa', s.photoFit == BoxFit.contain, () => setState(() => _style = _style.copyWith(photoFit: BoxFit.contain))),
        ]),
      ],
      _section('Foto pequeña'),
      Wrap(children: [
        _smallButton(Icons.add_photo_alternate_outlined, s.insetBytes == null ? 'Añadir' : 'Cambiar', _pickInset),
        if (s.insetBytes != null)
          _smallButton(Icons.delete_outline, 'Quitar', () => setState(() => _style = s.copyWith(clearInset: true))),
      ]),
      if (s.insetBytes != null)
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final (label, a) in const [
            ('Arriba izq.', Alignment.topLeft),
            ('Arriba der.', Alignment.topRight),
            ('Abajo izq.', Alignment.bottomLeft),
            ('Abajo der.', Alignment.bottomRight),
          ])
            _choice(label, s.insetAlignment == a, () => setState(() => _style = _style.copyWith(insetAlignment: a))),
        ]),
    ]);
  }

  Widget _choice(String label, bool selected, VoidCallback onTap, {TextStyle? style}) {
    return ChoiceChip(
      label: Text(label, style: (style ?? const TextStyle()).copyWith(fontSize: 12, color: selected ? Colors.black : Colors.white70)),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.primary,
      backgroundColor: AppTheme.surfaceAlt,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
  }

  Widget _styleTab() {
    final s = _style;
    return _panel([
      TextField(
        controller: _titleController,
        maxLength: 40,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          labelText: 'Título de la portada',
          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide.none),
        ),
        onChanged: (v) => setState(() => _style = _style.copyWith(customTitle: v)),
      ),
      _section('Color de acento'),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _colorDot(null, s.accent == null),
        for (final c in coverAccentPresets) _colorDot(c, s.accent == c),
      ]),
      _section('Tipografía'),
      Wrap(spacing: 8, runSpacing: 6, children: [
        _choice('Auto', s.fontFamily == null, () => setState(() => _style = _style.copyWith(clearFont: true))),
        for (final f in coverFonts)
          _choice(f, s.fontFamily == f, () => setState(() => _style = _style.copyWith(fontFamily: f)),
              style: GoogleFonts.getFont(f)),
      ]),
    ]);
  }

  Widget _colorDot(Color? color, bool selected) {
    return GestureDetector(
      onTap: () => setState(() => _style = color == null ? _style.copyWith(clearAccent: true) : _style.copyWith(accent: color)),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          gradient: color == null
              ? const SweepGradient(colors: [Colors.red, Colors.yellow, Colors.green, Colors.cyan, Colors.blue, Colors.purple, Colors.red])
              : null,
          border: Border.all(color: selected ? Colors.white : Colors.white24, width: selected ? 3 : 1),
        ),
        child: color == null ? const Center(child: Text('A', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))) : null,
      ),
    );
  }

  Widget _dataTab() {
    Widget chip(String label, bool value, ValueChanged<bool> onSelected) {
      return FilterChip(
        label: Text(label),
        selected: value,
        onSelected: onSelected,
        selectedColor: AppTheme.primary.withValues(alpha: 0.2),
        checkmarkColor: AppTheme.primary,
        backgroundColor: AppTheme.surfaceAlt,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: value ? AppTheme.primary : Colors.transparent),
        ),
        labelStyle: TextStyle(color: value ? AppTheme.primary : Colors.white60, fontSize: 11),
      );
    }

    Widget toggle(String label, bool value, AuraMetricsConfig Function(bool) update) =>
        chip(label, value, (v) => setState(() => _config = update(v)));

    final c = _config;
    return _panel([
      _hint('Elige qué datos aparecen en la portada. Los valores en 0 se ocultan solos.'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        toggle('Mapa', c.showMap, (v) => c.copyWith(showMap: v)),
        toggle('Kilómetros', c.showDistance, (v) => c.copyWith(showDistance: v)),
        toggle('Ritmo', c.showPace, (v) => c.copyWith(showPace: v)),
        toggle('Tiempo', c.showTime, (v) => c.copyWith(showTime: v)),
        toggle('Calorías', c.showCalories, (v) => c.copyWith(showCalories: v)),
        toggle('Elevación', c.showElevation, (v) => c.copyWith(showElevation: v)),
        toggle('FC', c.showHeartRate, (v) => c.copyWith(showHeartRate: v)),
      ]),
      _section('Privacidad'),
      chip('Ocultar inicio y fin (200 m)', _hideEnds, (v) => setState(() {
            _hideEnds = v;
            _updateView();
          })),
      const SizedBox(height: 4),
      _hint('Protege la zona de tu casa: el trazado empieza y termina un poco después. Distancia y tiempo no cambian.'),
    ]);
  }

  Widget _stickerTab() {
    final stickers = _style.stickers;
    final wallet = context.watch<WalletProvider>();
    return _panel([
      _hint('Toca para añadir y arrastra los stickers sobre la portada.'),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final e in coverEmojiStickers)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _addSticker(e),
            child: Padding(padding: const EdgeInsets.all(6), child: Text(e, style: const TextStyle(fontSize: 22))),
          ),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final b in coverBadgeStickers)
          ActionChip(
            label: Text(b, style: const TextStyle(fontSize: 11, color: Colors.white)),
            backgroundColor: AppTheme.surfaceAlt,
            visualDensity: VisualDensity.compact,
            onPressed: () => _addSticker(b, badge: true),
          ),
      ]),
      // Packs premium de la tienda de pasos
      for (final pack in premiumStickerPacks)
        if (wallet.owns(pack.itemId)) ...[
          _section(pack.name),
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final e in pack.emojis)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _addSticker(e),
                child: Padding(padding: const EdgeInsets.all(6), child: Text(e, style: const TextStyle(fontSize: 22))),
              ),
            for (final b in pack.badges)
              ActionChip(
                label: Text(b, style: const TextStyle(fontSize: 11, color: Colors.white)),
                backgroundColor: AppTheme.surfaceAlt,
                visualDensity: VisualDensity.compact,
                onPressed: () => _addSticker(b, badge: true),
              ),
          ]),
        ],
      if (premiumStickerPacks.any((p) => !wallet.owns(p.itemId))) ...[
        _section('Más stickers'),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final pack in premiumStickerPacks)
            if (!wallet.owns(pack.itemId))
              ActionChip(
                avatar: const Icon(Icons.lock_rounded, size: 14, color: AppTheme.gold),
                label: Text(
                  '${pack.name} · ${pack.emojis.isNotEmpty ? pack.emojis.take(3).join() : pack.badges.first} · ${formatPasos(wallet.priceOf(pack.itemId))}',
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                ),
                backgroundColor: AppTheme.surfaceAlt,
                visualDensity: VisualDensity.compact,
                onPressed: () => _unlockStickers(pack),
              ),
        ]),
      ],
      if (stickers.isNotEmpty) ...[
        _section('En la portada'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < stickers.length; i++)
            InputChip(
              label: Text(stickers[i].text, style: const TextStyle(fontSize: 11, color: Colors.white)),
              backgroundColor: AppTheme.surfaceAlt,
              visualDensity: VisualDensity.compact,
              onDeleted: () => _removeSticker(i),
              deleteIconColor: Colors.white54,
            ),
          ActionChip(
            label: const Text('Quitar todos', style: TextStyle(fontSize: 11, color: AppTheme.error)),
            backgroundColor: AppTheme.surfaceAlt,
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _style = _style.copyWith(stickers: const [])),
          ),
        ]),
      ],
    ]);
  }
}

/// Damero gris para previsualizar diseños con fondo transparente.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 12.0;
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF2A2A33));
    final dark = Paint()..color = const Color(0xFF1C1C23);
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = (y % 2); x * cell < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), dark);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter oldDelegate) => false;
}
