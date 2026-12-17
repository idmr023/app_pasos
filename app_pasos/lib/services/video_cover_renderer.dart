import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_video_editor/pro_video_editor.dart' as pve;

import '../utils/share_route.dart';

/// Video elegido para poner un diseño encima (grupo «Sobre video»).
class CoverVideo {
  final String path;

  /// Tamaño tal como se ve (ya rotado).
  final Size size;
  final Duration duration;

  /// Primer cuadro (JPEG) para la galería; null si no se pudo sacar.
  final Uint8List? thumbnail;

  const CoverVideo({required this.path, required this.size, required this.duration, this.thumbnail});
}

/// Pone un PNG transparente (el diseño) encima de un video y exporta un .mp4
/// de 1080 px de ancho en el formato elegido (recorte centrado). Usa el
/// codificador nativo del teléfono (Media3 en Android, AVFoundation en
/// iOS/macOS) vía `pro_video_editor`: sin FFmpeg.
class VideoCoverRenderer {
  /// Duración máxima del video exportado (lo que admite una historia).
  static const maxDuration = Duration(seconds: 60);

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static pve.ProVideoEditor get _pve => pve.ProVideoEditor.instance;

  /// Lee tamaño, duración y primer cuadro del video.
  static Future<CoverVideo> inspect(String path) async {
    final video = pve.EditorVideo.file(path);
    final meta = await _pve.getMetadata(video);
    Uint8List? thumb;
    try {
      thumb = await _pve.getSingleThumbnail(pve.SingleThumbnailConfigs(
        video: video,
        position: pve.ThumbnailPosition.first,
        outputSize: const Size(360, 640),
        boxFit: pve.ThumbnailBoxFit.contain,
      ));
    } catch (_) {
      thumb = null; // la galería usa un fondo neutro
    }
    return CoverVideo(path: path, size: meta.resolution, duration: meta.duration, thumbnail: thumb);
  }

  /// Renderiza [video] con [overlayPng] encima (PNG del tamaño de salida, o
  /// cualquiera con la misma proporción: se estira al cuadro). [onProgress]
  /// recibe 0–1. Devuelve la ruta del .mp4 en la carpeta temporal.
  static Future<String> render({
    required CoverVideo video,
    required Uint8List overlayPng,
    required double ratio,
    void Function(double progress)? onProgress,
    void Function(String taskId)? onTask,
  }) async {
    final crop = videoCropRect(video.size, ratio);
    final out = videoOutputSize(ratio);
    final scale = out.width / crop.width;
    final data = pve.VideoRenderData(
      videoSegments: [pve.VideoSegment(video: pve.EditorVideo.file(video.path))],
      imageLayers: [pve.ImageLayer(image: pve.EditorLayerImage.memory(overlayPng))],
      transform: pve.ExportTransform(
        x: crop.x,
        y: crop.y,
        width: crop.width,
        height: crop.height,
        scaleX: scale,
        scaleY: scale,
      ),
      endTime: video.duration > maxDuration ? maxDuration : null,
      bitrate: 12000000,
    );
    onTask?.call(data.id);

    final dir = await getTemporaryDirectory();
    await _cleanOld(dir);
    final target = '${dir.path}/hybridpace_video_${DateTime.now().millisecondsSinceEpoch}.mp4';

    final sub = _pve.progressStreamById(data.id).listen((p) => onProgress?.call(p.progress.clamp(0.0, 1.0)));
    try {
      return await _pve.renderVideoToFile(target, data);
    } finally {
      await sub.cancel();
    }
  }

  static Future<void> cancel(String taskId) => _pve.cancel(taskId);

  /// Borra los .mp4 de exportaciones anteriores (la carpeta temporal no se
  /// vacía sola en todos los teléfonos).
  static Future<void> _cleanOld(Directory dir) async {
    try {
      await for (final f in dir.list()) {
        final name = f.uri.pathSegments.isEmpty ? '' : f.uri.pathSegments.last;
        if (f is File && name.startsWith('hybridpace_video_') && name.endsWith('.mp4')) {
          await f.delete();
        }
      }
    } catch (_) {}
  }

  /// Borra un .mp4 exportado.
  static Future<void> discard(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }
}
