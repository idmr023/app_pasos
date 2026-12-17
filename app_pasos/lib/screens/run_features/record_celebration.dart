import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/theme.dart';
import '../../services/medal_image.dart';
import '../../services/tts_service.dart';
import 'rf_common.dart';

/// Récord nuevo devuelto por POST /tracking/:code/close (newRecords).
class NewRecord {
  final int distance;
  final String label;
  final int seconds;
  final int? previousSeconds;
  final bool first;

  NewRecord.fromJson(Map<String, dynamic> j)
      : distance = (j['distance'] as num).toInt(),
        label = j['label']?.toString() ?? '',
        seconds = (j['seconds'] as num).toInt(),
        previousSeconds = (j['previousSeconds'] as num?)?.toInt(),
        first = j['first'] == true;

  double get paceMin => seconds / 60 / (distance / 1000);
}

String _spokenLabel(String l) => switch (l) {
      '21K' => 'media maratón',
      '42K' => 'maratón',
      _ => l.replaceAll('K', ' K'),
    };

/// Confeti + voz + medalla para compartir. Llamar tras cerrar la carrera.
Future<void> showRecordCelebration(BuildContext context, List<NewRecord> records) async {
  if (records.isEmpty) return;
  HapticFeedback.heavyImpact();
  final improved = records.where((r) => !r.first).toList();
  final speech = improved.isNotEmpty
      ? '¡Nuevo récord personal en ${improved.map((r) => _spokenLabel(r.label)).join(' y ')}! ¡Felicitaciones!'
      : '¡Primer récord en ${records.map((r) => _spokenLabel(r.label)).join(', ')}! Ya tienes marca para superar.';
  TtsService().enqueue(speech);
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (_) => _CelebrationDialog(records: records),
  );
}

class _CelebrationDialog extends StatefulWidget {
  final List<NewRecord> records;
  const _CelebrationDialog({required this.records});

  @override
  State<_CelebrationDialog> createState() => _CelebrationDialogState();
}

class _CelebrationDialogState extends State<_CelebrationDialog> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))..forward();
  final _particles = List.generate(90, (i) => _Particle(math.Random(i)));
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _medal(NewRecord r, {required bool save}) async {
    setState(() => _busy = true);
    try {
      final bytes = await renderMedalImage(
        label: r.label,
        time: fmtSec(r.seconds),
        pace: fmtPaceMin(r.paceMin),
        date: fmtDay(DateTime.now()),
        improvement: r.previousSeconds != null ? '−${fmtSec(r.previousSeconds! - r.seconds)} vs tu récord anterior' : null,
      );
      final name = 'record_${r.label}_${DateTime.now().millisecondsSinceEpoch}';
      if (save && !kIsWeb) {
        if (!await Gal.hasAccess(toAlbum: true)) await Gal.requestAccess(toAlbum: true);
        await Gal.putImageBytes(bytes, album: 'HybridPace', name: name);
        if (mounted) rfSnack(context, 'Medalla guardada en tu galería 🏅');
      } else {
        await Share.shareXFiles(
          [XFile.fromData(bytes, mimeType: 'image/png', name: '$name.png')],
          text: '¡Nuevo récord personal en ${r.label}: ${fmtSec(r.seconds)}! 🏅 #HybridPace',
        );
      }
    } catch (e) {
      if (mounted) rfSnack(context, save ? 'No se pudo guardar (permite el acceso a la galería)' : 'No se pudo compartir');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final best = widget.records.reduce((a, b) => a.distance > b.distance ? a : b);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) => CustomPaint(painter: _ConfettiPainter(_particles, _ctrl.value)),
            ),
          ),
        ),
        Center(
          child: Material(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(4),
            child: Container(
              width: 340,
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🏅', style: TextStyle(fontSize: 64)),
                  Text(
                    widget.records.length == 1 ? '¡Nuevo récord personal!' : '¡${widget.records.length} récords nuevos!',
                    style: AppTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  for (final r in widget.records)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 56,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(color: AppTheme.gold, borderRadius: BorderRadius.circular(4)),
                            child: Text(r.label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.black)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(fmtSec(r.seconds), style: AppTheme.titleLarge),
                                Text(
                                  r.first
                                      ? 'Primera marca · ${fmtPaceMin(r.paceMin)}'
                                      : '−${fmtSec(r.previousSeconds! - r.seconds)} · ${fmtPaceMin(r.paceMin)}',
                                  style: AppTheme.bodySmall.copyWith(color: r.first ? AppTheme.grey : AppTheme.tertiary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _medal(best, save: true),
                          icon: const Icon(Icons.download),
                          label: const Text('Guardar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : () => _medal(best, save: false),
                          icon: const Icon(Icons.ios_share),
                          label: const Text('Medalla'),
                        ),
                      ),
                    ],
                  ),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Continuar')),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Particle {
  final double x;
  final double speed;
  final double size;
  final double drift;
  final double spin;
  final Color color;

  _Particle(math.Random r)
      : x = r.nextDouble(),
        speed = 0.6 + r.nextDouble() * 0.8,
        size = 6 + r.nextDouble() * 8,
        drift = (r.nextDouble() - 0.5) * 0.3,
        spin = r.nextDouble() * 10,
        color = const [
          Color(0xFFF59E0B),
          Color(0xFF3B82F6),
          Color(0xFFFF6B35),
          Color(0xFF10B981),
          Color(0xFFE100FF),
          Color(0xFFF8FAFC),
        ][r.nextInt(6)];
}

class _ConfettiPainter extends CustomPainter {
  final List<_Particle> particles;
  final double t;
  _ConfettiPainter(this.particles, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final p in particles) {
      final y = (t * p.speed * 1.3 - 0.15) * size.height;
      if (y < -20 || y > size.height + 20) continue;
      final x = (p.x + p.drift * t + 0.03 * math.sin(t * 12 + p.spin)) * size.width;
      paint.color = p.color.withValues(alpha: (1 - t * 0.6).clamp(0, 1));
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * p.spin);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.t != t;
}
