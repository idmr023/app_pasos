import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../config/theme.dart';
import '../../data/warmups.dart';
import '../../services/tts_service.dart';
import '../../widgets/screen_top_bar.dart';
import '../../widgets/ui_kit.dart';

/// Lista de calentamientos: por zona del cuerpo y por deporte.
class WarmupsScreen extends StatelessWidget {
  const WarmupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget section(String label, String group) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(label, padding: const EdgeInsets.fromLTRB(4, 20, 4, 8)),
            for (final w in warmups.where((w) => w.group == group)) _WarmupCard(warmup: w),
          ],
        );
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const ScreenTopBar(title: 'Calentamientos'),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Guiados paso a paso con temporizador y voz. 5 a 10 minutos que preparan músculos y articulaciones.',
                  style: AppTheme.bodyMedium,
                ),
              ),
              section('POR ZONA DEL CUERPO', 'body'),
              section('POR DEPORTE', 'sport'),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _WarmupCard extends StatelessWidget {
  final Warmup warmup;
  const _WarmupCard({required this.warmup});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          side: const BorderSide(color: AppTheme.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          onTap: () => pushScreen(context, WarmupPlayerScreen(warmup: warmup)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(warmup.icon, color: AppTheme.primary, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(warmup.title, style: AppTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(warmup.subtitle, style: AppTheme.bodySmall),
                ]),
              ),
              const SizedBox(width: 8),
              Text('~${warmup.minutes} min', style: AppTheme.mono(size: 12, color: AppTheme.grey)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Reproductor guiado: primero la lista de movimientos, luego uno por uno con
/// cuenta atrás (los de tiempo avanzan solos) o "Hecho" (los de repeticiones),
/// y la voz anuncia cada uno. Devuelve `true` si se terminó.
class WarmupPlayerScreen extends StatefulWidget {
  final Warmup warmup;

  /// Texto del botón final ("Empezar entrenamiento" si viene de una rutina).
  final String finishLabel;
  const WarmupPlayerScreen({super.key, required this.warmup, this.finishLabel = 'Terminar'});

  @override
  State<WarmupPlayerScreen> createState() => _WarmupPlayerScreenState();
}

class _WarmupPlayerScreenState extends State<WarmupPlayerScreen> {
  /// -1 = antes de empezar; moves.length = terminado.
  int _index = -1;
  Timer? _ticker;

  /// Fin del movimiento con tiempo (por reloj: no se atrasa si la app se pausa).
  DateTime? _endsAt;

  /// Segundos que quedaban al pausar (null = corriendo).
  int? _pausedLeft;
  int _left = 0;
  bool _voice = true;

  List<WarmupMove> get _moves => widget.warmup.moves;
  bool get _started => _index >= 0;
  bool get _finished => _index >= _moves.length;
  WarmupMove? get _move => _started && !_finished ? _moves[_index] : null;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WakelockPlus.disable().catchError((_) {});
    TtsService().stop().catchError((_) {});
    super.dispose();
  }

  void _say(String text) {
    if (_voice) TtsService().speak(text).catchError((_) {});
  }

  void _goTo(int index) {
    _ticker?.cancel();
    setState(() {
      _index = index.clamp(0, _moves.length);
      _pausedLeft = null;
      _endsAt = null;
    });
    final move = _move;
    if (move == null) {
      _say('Calentamiento terminado. ¡A entrenar!');
      return;
    }
    _say('${move.name}. ${move.amount}');
    if (move.timed) {
      _left = move.seconds!;
      _endsAt = DateTime.now().add(Duration(seconds: move.seconds!));
      _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    }
  }

  void _tick() {
    final ends = _endsAt;
    if (ends == null || _pausedLeft != null) return;
    final left = (ends.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    if (left != _left) {
      if (left <= 3 && left > 0) HapticFeedback.selectionClick();
      setState(() => _left = left < 0 ? 0 : left);
    }
    if (left <= 0) {
      HapticFeedback.mediumImpact();
      _goTo(_index + 1);
    }
  }

  void _togglePause() {
    setState(() {
      if (_pausedLeft == null) {
        _pausedLeft = _left;
      } else {
        _endsAt = DateTime.now().add(Duration(seconds: _pausedLeft!));
        _pausedLeft = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenTopBar(
            title: widget.warmup.title,
            actions: [
              IconButton(
                tooltip: _voice ? 'Silenciar voz' : 'Activar voz',
                icon: Icon(_voice ? Icons.volume_up : Icons.volume_off),
                onPressed: () {
                  setState(() => _voice = !_voice);
                  if (!_voice) TtsService().stop().catchError((_) {});
                },
              ),
            ],
          ),
          if (_started) LinearProgressIndicator(value: _index / _moves.length, minHeight: 3, color: AppTheme.primary),
          Expanded(child: !_started ? _intro() : (_finished ? _done() : _current())),
        ]),
      ),
    );
  }

  Widget _intro() {
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('${_moves.length} movimientos · ~${widget.warmup.minutes} min', style: AppTheme.labelLarge),
          const SizedBox(height: 12),
          for (var i = 0; i < _moves.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 28, child: Text('${i + 1}', style: AppTheme.mono(size: 13, color: AppTheme.grey))),
                Expanded(child: Text(_moves[i].name, style: AppTheme.bodyLarge)),
                Text(_moves[i].amount, style: AppTheme.mono(size: 12, color: AppTheme.grey)),
              ]),
            ),
        ]),
      ),
      _bottom(ElevatedButton.icon(
        icon: const Icon(Icons.play_arrow),
        label: const Text('Empezar'),
        onPressed: () => _goTo(0),
      )),
    ]);
  }

  Widget _current() {
    final move = _move!;
    final next = _index + 1 < _moves.length ? _moves[_index + 1] : null;
    final paused = _pausedLeft != null;
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 16), children: [
          Text('MOVIMIENTO ${_index + 1} DE ${_moves.length}', style: AppTheme.labelLarge),
          const SizedBox(height: 8),
          Text(move.name, style: AppTheme.displayMedium),
          const SizedBox(height: 12),
          Text(move.cue, style: AppTheme.bodyLarge),
          const SizedBox(height: 32),
          Center(
            child: move.timed
                ? Text(
                    _fmt(paused ? _pausedLeft! : _left),
                    style: AppTheme.counterLarge.copyWith(fontSize: 72, color: paused ? AppTheme.grey : AppTheme.white),
                  )
                : Text(move.amount, textAlign: TextAlign.center, style: AppTheme.counterMedium),
          ),
          if (paused) Center(child: Padding(padding: const EdgeInsets.only(top: 8), child: Text('En pausa', style: AppTheme.bodySmall))),
          if (next != null) ...[
            const SizedBox(height: 32),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: AppTheme.panel(),
              child: Row(children: [
                Text('LO QUE VIENE', style: AppTheme.labelLarge),
                const SizedBox(width: 12),
                Expanded(child: Text(next.name, style: AppTheme.bodyMedium, overflow: TextOverflow.ellipsis)),
                Text(next.amount, style: AppTheme.mono(size: 12, color: AppTheme.grey)),
              ]),
            ),
          ],
        ]),
      ),
      _bottom(Row(children: [
        IconButton(
          tooltip: 'Anterior',
          onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
          icon: const Icon(Icons.skip_previous),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: move.timed
              ? ElevatedButton.icon(
                  icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                  label: Text(paused ? 'Seguir' : 'Pausa'),
                  onPressed: _togglePause,
                )
              : ElevatedButton.icon(
                  icon: const Icon(Icons.check),
                  label: const Text('Hecho'),
                  onPressed: () => _goTo(_index + 1),
                ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Saltar',
          onPressed: () => _goTo(_index + 1),
          icon: const Icon(Icons.skip_next),
        ),
      ])),
    ]);
  }

  Widget _done() {
    return Column(children: [
      Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, color: AppTheme.tertiary, size: 64),
              const SizedBox(height: 16),
              Text('Calentamiento listo', style: AppTheme.displayMedium, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text('Músculos y articulaciones preparados. Empieza suave las primeras series.',
                  style: AppTheme.bodyMedium, textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
      _bottom(ElevatedButton.icon(
        icon: const Icon(Icons.arrow_forward),
        label: Text(widget.finishLabel),
        onPressed: () => Navigator.pop(context, true),
      )),
    ]);
  }

  Widget _bottom(Widget child) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
        child: SizedBox(width: double.infinity, height: 52, child: child),
      );

  static String _fmt(int sec) => '${sec ~/ 60}:${(sec % 60).toString().padLeft(2, '0')}';
}
