import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:gal/gal.dart';
import 'package:pro_video_editor/pro_video_editor.dart' show RenderCanceledException;
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../../config/theme.dart';
import '../../models/cover_style.dart';
import '../../models/route_card_template.dart';
import '../../services/video_cover_renderer.dart';
import '../../widgets/aura_card_builder.dart';

/// Hoja del grupo «Sobre video»: el diseño encima del video (en bucle, sin
/// sonido) y Descargar / Compartir el .mp4 con el diseño ya pegado.
class VideoCoverSheet extends StatefulWidget {
  final TemplateType template;
  final AuraData data;
  final AuraMetricsConfig config;
  final CoverStyle style;
  final ui.Image? mapImage;
  final ShareFormat format;
  final CoverVideo video;
  final VoidCallback onEdit;
  final VoidCallback onChangeVideo;

  const VideoCoverSheet({
    super.key,
    required this.template,
    required this.data,
    required this.config,
    required this.style,
    required this.format,
    required this.video,
    required this.onEdit,
    required this.onChangeVideo,
    this.mapImage,
  });

  @override
  State<VideoCoverSheet> createState() => _VideoCoverSheetState();
}

class _VideoCoverSheetState extends State<VideoCoverSheet> {
  final _overlayKey = GlobalKey();
  late final VideoPlayerController _player;
  bool _ready = false;
  double? _progress;
  String? _taskId;
  String? _output;

  bool get _busy => _progress != null;

  @override
  void initState() {
    super.initState();
    _player = VideoPlayerController.file(File(widget.video.path));
    _player.initialize().then((_) async {
      if (!mounted) return;
      await _player.setLooping(true);
      await _player.setVolume(0);
      await _player.play();
      if (mounted) setState(() => _ready = true);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    final task = _taskId;
    if (_busy && task != null) VideoCoverRenderer.cancel(task);
    VideoCoverRenderer.discard(_output);
    _player.dispose();
    super.dispose();
  }

  /// PNG transparente del diseño a 1080 px de ancho.
  Future<Uint8List?> _overlay() async {
    final boundary = _overlayKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || boundary.size.width == 0) return null;
    final image = await boundary.toImage(pixelRatio: 1080 / boundary.size.width);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes?.buffer.asUint8List();
  }

  /// Crea el .mp4 una sola vez (Descargar y Compartir lo reutilizan).
  Future<String?> _render() async {
    if (_output != null) return _output;
    final png = await _overlay();
    if (png == null) return null;
    setState(() => _progress = 0);
    try {
      final path = await VideoCoverRenderer.render(
        video: widget.video,
        overlayPng: png,
        ratio: widget.format.ratio,
        onTask: (id) => _taskId = id,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) {
        VideoCoverRenderer.discard(path);
        return null;
      }
      setState(() {
        _output = path;
        _progress = null;
      });
      return path;
    } on RenderCanceledException {
      if (mounted) setState(() => _progress = null);
      return null;
    } catch (e) {
      if (mounted) {
        setState(() => _progress = null);
        _snack('No se pudo crear el video: $e', error: true);
      }
      return null;
    }
  }

  Future<void> _save() async {
    final path = await _render();
    if (path == null || !mounted) return;
    try {
      if (!await Gal.hasAccess(toAlbum: true)) {
        await Gal.requestAccess(toAlbum: true);
      }
      await Gal.putVideo(path, album: 'HybridPace');
      _snack('Video guardado en la galería');
    } catch (_) {
      _snack('No se pudo guardar el video en la galería', error: true);
    }
  }

  Future<void> _share() async {
    final path = await _render();
    if (path == null || !mounted) return;
    try {
      await Share.shareXFiles(
        [XFile(path, mimeType: 'video/mp4', name: 'hybridpace_${widget.template.id}.mp4')],
        text: 'Mi entrenamiento en HybridPace',
      );
    } catch (e) {
      _snack('Error al compartir: $e', error: true);
    }
  }

  void _cancel() {
    final task = _taskId;
    if (task != null) VideoCoverRenderer.cancel(task);
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppTheme.error : AppTheme.secondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ratio = widget.format.ratio;
    final size = MediaQuery.of(context).size;
    final w = math.min(size.width - 48, size.height * 0.56 * ratio);
    final v = widget.video;
    final secs = math.min(v.duration.inSeconds, VideoCoverRenderer.maxDuration.inSeconds);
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
                child: AspectRatio(
                  aspectRatio: ratio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Colors.black),
                      if (_ready)
                        FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: _player.value.size.width,
                            height: _player.value.size.height,
                            child: VideoPlayer(_player),
                          ),
                        )
                      else if (v.thumbnail != null)
                        Image.memory(v.thumbnail!, fit: BoxFit.cover, gaplessPlayback: true),
                      RepaintBoundary(
                        key: _overlayKey,
                        child: AuraCardBuilder(
                          templateType: widget.template,
                          data: widget.data,
                          metricsConfig: widget.config,
                          mapImage: widget.mapImage,
                          style: widget.style,
                          aspectRatio: ratio,
                          cornerRadius: 0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(widget.template.displayName,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              'Video ${widget.format.label} · $secs s${v.duration > VideoCoverRenderer.maxDuration ? ' (primeros 60 s)' : ''} · recorte al centro · con su audio',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 16),
            if (_busy) ...[
              LinearProgressIndicator(
                value: _progress == 0 ? null : _progress,
                color: AppTheme.primary,
                backgroundColor: Colors.white12,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Creando video… ${((_progress ?? 0) * 100).round()} %',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  const Spacer(),
                  TextButton(onPressed: _cancel, child: const Text('Cancelar')),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _save,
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
                      onPressed: _share,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('Compartir'),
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
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: _busy ? null : widget.onChangeVideo,
                  icon: const Icon(Icons.video_library_outlined, size: 16),
                  label: const Text('Cambiar video'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : widget.onEdit,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Editar título, color y datos'),
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
