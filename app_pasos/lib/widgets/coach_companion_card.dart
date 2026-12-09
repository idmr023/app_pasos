import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/theme.dart';
import '../providers/chat_provider.dart';
import '../screens/coach/runner_profile_screen.dart';
import '../screens/coach/weekly_checkin_screen.dart';
import '../screens/main_shell.dart';
import '../services/coach_reminders.dart';
import '../services/run_features_api.dart';
import 'coach_avatar.dart';

/// Coach compañero en Inicio: un avatar que sabe qué te toca hoy y si ya
/// corriste, y te pregunta "¿ya entrenaste?" / "¿cómo te fue?". Tu respuesta
/// queda en el diario y en el chat. GET/POST/DELETE /api/coach/today.
/// Ver docs/COACH_COMPANION.md.
class CoachCompanionCard extends StatefulWidget {
  const CoachCompanionCard({super.key});

  @override
  State<CoachCompanionCard> createState() => CoachCompanionCardState();
}

/// Paso del mini formulario dentro de la tarjeta.
enum _Step { idle, how, skip }

class CoachCompanionCardState extends State<CoachCompanionCard> with WidgetsBindingObserver {
  final _api = RunFeaturesApi.instance;
  Map<String, dynamic>? _state;
  CoachAvatarStyle _style = const CoachAvatarStyle();
  bool _busy = false;
  bool _snoozed = false;
  bool _offerReminders = false;
  static const _offeredKey = 'coach_reminders_offered';
  _Step _step = _Step.idle;
  String _status = 'done'; // done | rest (recover/descanso)

  // Formulario.
  int? _feeling;
  double? _rpe;
  final Map<String, double> _pain = {};
  String? _reason;
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CoachAvatarStyle.load().then((s) {
      if (mounted) setState(() => _style = s);
    });
    reload();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notes.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver a la app (p. ej. después de correr) el coach se pone al día.
    if (state == AppLifecycleState.resumed) reload();
  }

  static String _snoozeKey(String day) => 'coach_snooze_$day';

  Future<void> reload() async {
    try {
      final d = await _api.get('/coach/today', {'tz': '${RunFeaturesApi.tzOffsetMin}'});
      final prefs = await SharedPreferences.getInstance();
      final until = prefs.getInt(_snoozeKey(d['today']?.toString() ?? ''));
      final reminders = await CoachReminderSettings.load();
      if (!mounted) return;
      setState(() {
        _state = d;
        _snoozed = d['ask'] == 'done' && until != null && DateTime.now().millisecondsSinceEpoch < until;
        if (d['stage'] == 'answered') _step = _Step.idle;
        _offerReminders = CoachReminders.supported &&
            !reminders.enabled &&
            prefs.getBool(_offeredKey) != true &&
            (d['hasPlan'] == true || d['hasProfile'] == true);
      });
      // Al día con lo que toca: reprograma "Hoy toca…" / "¿Ya entrenaste?".
      if (reminders.enabled) CoachReminders.instance.sync(coachName: _style.name);
    } catch (_) {
      // Sin red o sin sesión: Inicio sigue sin el coach.
    }
  }

  void _resetForm() {
    _feeling = null;
    _rpe = null;
    _pain.clear();
    _reason = null;
    _notes.clear();
  }

  Future<void> _onReply(String id) async {
    HapticFeedback.selectionClick();
    final st = _state!;
    switch (id) {
      case 'done':
      case 'trained':
        setState(() {
          _resetForm();
          _status = 'done';
          _step = _Step.how;
        });
      case 'later':
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(_snoozeKey(st['today'].toString()), DateTime.now().add(const Duration(hours: 3)).millisecondsSinceEpoch);
        setState(() => _snoozed = true);
      case 'skip':
        setState(() {
          _resetForm();
          _step = _Step.skip;
        });
      case 'rested':
        await _send({'status': 'rest'});
      case 'better':
      case 'same':
      case 'worse':
        setState(() {
          _resetForm();
          _status = 'rest';
          _feeling = id == 'better' ? 4 : id == 'same' ? 3 : 2;
          _step = _Step.how;
        });
      case 'edit':
        setState(() => _busy = true);
        try {
          await _api.delete('/coach/today?tz=${RunFeaturesApi.tzOffsetMin}');
        } catch (_) {}
        if (mounted) setState(() => _busy = false);
        await reload();
      case 'chat':
        MainShellScope.of(context)?.goToTab(3);
      case 'remind':
        await _openReminders();
      case 'profile':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const RunnerProfileScreen()));
        reload();
      case 'weekly':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const WeeklyCheckinScreen()));
        reload();
      default:
        if (id.startsWith('feel')) {
          setState(() {
            _resetForm();
            _status = 'done';
            _feeling = int.tryParse(id.substring(4));
            _step = _Step.how;
          });
        }
    }
  }

  Map<String, dynamic>? _painPayload() {
    if (_pain.isEmpty) return null;
    final injuries = (_state?['injuries'] as List? ?? const []).cast<Map>();
    // La lesión que más duele manda (el diario guarda una).
    final top = _pain.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final inj = injuries.where((i) => i['injuryId'] == top.key).firstOrNull;
    return {'injuryId': top.key, 'label': inj?['label'] ?? 'Dolor', 'level': top.value.round()};
  }

  Future<void> _send(Map<String, dynamic> body) async {
    setState(() => _busy = true);
    try {
      final d = await _api.post('/coach/today', {...body, 'tzOffsetMin': RunFeaturesApi.tzOffsetMin});
      HapticFeedback.mediumImpact();
      if (mounted) {
        // La conversación del chat ya tiene la pregunta, tu respuesta y la devolución.
        try {
          context.read<ChatProvider>().loadHistory();
        } catch (_) {}
        // Ya respondiste: hoy no llega "¿Ya entrenaste?".
        CoachReminders.instance.sync(coachName: _style.name);
        setState(() {
          _state = d;
          _step = _Step.idle;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No pude guardar tu respuesta. Revisa tu conexión.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openReminders() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_offeredKey, true);
    if (!mounted) return;
    setState(() => _offerReminders = false);
    await showCoachReminderSettings(context, coachName: _style.name);
  }

  Future<void> _customize() async {
    final s = await showCoachAvatarCustomizer(context, _style);
    if (s != null && mounted) setState(() => _style = s);
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    if (st == null) return const SizedBox.shrink();
    final mood = coachMoodFrom(st['mood'] as String?);

    if (_snoozed && _step == _Step.idle) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: Material(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => setState(() => _snoozed = false),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                CoachAvatar(size: 40, mood: CoachMood.calm, style: _style),
                const SizedBox(width: 10),
                Expanded(child: Text('${_style.name}: te pregunto más tarde ⏰', style: AppTheme.bodySmall)),
                const Icon(Icons.expand_more, color: AppTheme.grey),
              ]),
            ),
          ),
        ),
      );
    }

    final replies = (st['quickReplies'] as List? ?? const []).cast<Map>();
    final actions = (st['actions'] as List? ?? const []).cast<Map>();
    final followUp = st['followUp'] as String?;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 14, 14, 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_style.color.withValues(alpha: 0.22), AppTheme.surface],
          ),
          border: Border.all(color: _style.color.withValues(alpha: 0.35)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () => MainShellScope.of(context)?.goToTab(3),
              onLongPress: _customize,
              child: Column(children: [
                CoachAvatar(size: 76, mood: mood, style: _style),
                Text(_style.name, style: AppTheme.bodySmall.copyWith(fontWeight: FontWeight.w800, fontSize: 11)),
              ]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SpeechBubble(text: st['bubble']?.toString() ?? '', color: AppTheme.surfaceAlt),
                if (followUp != null && st['stage'] != 'answered') ...[
                  const SizedBox(height: 6),
                  SpeechBubble(text: followUp, color: AppTheme.surfaceAlt, small: true),
                ],
              ]),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Personalizar avatar',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.tune, size: 18, color: AppTheme.grey),
                onPressed: _customize,
              ),
              if (CoachReminders.supported)
                IconButton(
                  tooltip: 'Recordatorios',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.notifications_none, size: 18, color: AppTheme.grey),
                  onPressed: _openReminders,
                ),
            ]),
          ]),
          const SizedBox(height: 10),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            alignment: Alignment.topCenter,
            child: switch (_step) {
              _Step.how => _howForm(),
              _Step.skip => _skipForm(),
              _Step.idle => Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final r in replies) _chip(r['label'].toString(), () => _onReply(r['id'].toString()), big: (r['id'] as String).startsWith('feel')),
                  for (final a in actions) _chip(a['label'].toString(), () => _onReply(a['id'].toString()), accent: true),
                  if (_offerReminders) _chip('🔔 Avísame para entrenar', () => _onReply('remind'), accent: true),
                ]),
            },
          ),
        ]),
      ),
    );
  }

  Widget _chip(String label, VoidCallback onTap, {bool accent = false, bool big = false}) => ActionChip(
        label: Text(label, style: TextStyle(fontSize: big ? 22 : 13)),
        onPressed: _busy ? null : onTap,
        backgroundColor: accent ? AppTheme.secondary.withValues(alpha: 0.2) : AppTheme.surfaceAlt,
        side: BorderSide(color: (accent ? AppTheme.secondary : _style.color).withValues(alpha: 0.4)),
        padding: big ? const EdgeInsets.symmetric(horizontal: 2, vertical: 2) : null,
      );

  Widget _painSliders() {
    final injuries = (_state?['injuries'] as List? ?? const []).cast<Map>();
    if (injuries.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final i in injuries)
        Row(children: [
          SizedBox(width: 96, child: Text(i['label'].toString(), style: AppTheme.bodySmall, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: Slider(
              value: _pain[i['injuryId']] ?? 0,
              max: 10,
              divisions: 10,
              activeColor: (_pain[i['injuryId']] ?? 0) >= 4 ? AppTheme.error : (_pain[i['injuryId']] ?? 0) >= 2 ? AppTheme.gold : AppTheme.tertiary,
              label: '${(_pain[i['injuryId']] ?? 0).round()}/10',
              onChanged: (v) => setState(() => _pain[i['injuryId'].toString()] = v),
            ),
          ),
          SizedBox(width: 34, child: Text('${(_pain[i['injuryId']] ?? 0).round()}/10', style: AppTheme.bodySmall)),
        ]),
    ]);
  }

  Widget _howForm() {
    const faces = ['😫', '😕', '😐', '🙂', '🤩'];
    final rest = _status == 'rest';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(rest ? '¿Cómo te sientes?' : '¿Cómo te sentiste?', style: AppTheme.titleMedium.copyWith(fontSize: 14)),
      const SizedBox(height: 4),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        for (var f = 1; f <= 5; f++)
          GestureDetector(
            onTap: () => setState(() => _feeling = f),
            child: AnimatedScale(
              scale: _feeling == f ? 1.3 : 1,
              duration: const Duration(milliseconds: 150),
              child: Opacity(opacity: _feeling == null || _feeling == f ? 1 : 0.4, child: Text(faces[f - 1], style: const TextStyle(fontSize: 30))),
            ),
          ),
      ]),
      if (!rest) ...[
        const SizedBox(height: 6),
        Row(children: [
          Text('Esfuerzo (RPE)', style: AppTheme.bodySmall),
          Expanded(
            child: Slider(
              value: _rpe ?? 5,
              min: 1,
              max: 10,
              divisions: 9,
              label: '${(_rpe ?? 5).round()}',
              onChanged: (v) => setState(() => _rpe = v),
            ),
          ),
          Text(_rpe == null ? '—' : '${_rpe!.round()}/10', style: AppTheme.bodySmall),
        ]),
      ],
      _painSliders(),
      TextField(
        controller: _notes,
        maxLength: 200,
        decoration: const InputDecoration(hintText: 'Algo más (opcional)', isDense: true, counterText: ''),
      ),
      const SizedBox(height: 8),
      Row(children: [
        TextButton(onPressed: _busy ? null : () => setState(() => _step = _Step.idle), child: const Text('Atrás')),
        const Spacer(),
        FilledButton(
          onPressed: _busy || _feeling == null
              ? null
              : () => _send({
                    'status': _status,
                    'feeling': _feeling,
                    if (!rest && _rpe != null) 'rpe': _rpe!.round(),
                    'pain': _painPayload(),
                    'notes': _notes.text.trim(),
                  }),
          child: _busy ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Contarle al coach'),
        ),
      ]),
    ]);
  }

  Widget _skipForm() {
    const reasons = [('tired', '😴 Cansancio'), ('pain', '🤕 Dolor'), ('time', '⏱️ Sin tiempo'), ('sick', '🤒 Enfermo/a'), ('weather', '🌧️ Clima'), ('other', '🤷 Otro')];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('¿Qué pasó?', style: AppTheme.titleMedium.copyWith(fontSize: 14)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 4, children: [
        for (final r in reasons)
          ChoiceChip(label: Text(r.$2), selected: _reason == r.$1, onSelected: (_) => setState(() => _reason = r.$1)),
      ]),
      if (_reason == 'pain') _painSliders(),
      Row(children: [
        TextButton(onPressed: _busy ? null : () => setState(() => _step = _Step.idle), child: const Text('Atrás')),
        const Spacer(),
        FilledButton(
          onPressed: _busy || _reason == null ? null : () => _send({'status': 'skipped', 'reason': _reason, 'pain': _reason == 'pain' ? _painPayload() : null}),
          child: const Text('Contarle al coach'),
        ),
      ]),
    ]);
  }
}

/// Globo de diálogo con efecto de escritura (el texto aparece letra a letra).
class SpeechBubble extends StatefulWidget {
  final String text;
  final Color color;
  final bool small;
  const SpeechBubble({super.key, required this.text, required this.color, this.small = false});

  @override
  State<SpeechBubble> createState() => _SpeechBubbleState();
}

class _SpeechBubbleState extends State<SpeechBubble> {
  int _shown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _type();
  }

  @override
  void didUpdateWidget(SpeechBubble old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _type();
  }

  void _type() {
    _timer?.cancel();
    _shown = 0;
    final total = widget.text.runes.length;
    // ~1,2 s para todo el texto, sin importar su largo.
    final step = (total / 40).ceil().clamp(1, 20);
    _timer = Timer.periodic(const Duration(milliseconds: 30), (t) {
      if (!mounted) return t.cancel();
      setState(() => _shown = (_shown + step).clamp(0, total));
      if (_shown >= total) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final runes = widget.text.runes.toList();
    final visible = String.fromCharCodes(runes.take(_shown));
    final style = (widget.small ? AppTheme.bodySmall : AppTheme.bodyMedium).copyWith(height: 1.3);
    return CustomPaint(
      painter: _BubblePainter(widget.color),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        // El texto completo reserva el alto; encima se escribe lo visible.
        child: Stack(children: [
          Opacity(opacity: 0, child: Text(widget.text, style: style)),
          Text(visible, style: style),
        ]),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  final Color color;
  _BubblePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(6, 0, size.width - 6, size.height), const Radius.circular(16));
    canvas.drawRRect(r, p);
    final tail = Path()
      ..moveTo(6, 14)
      ..lineTo(0, 22)
      ..lineTo(8, 24)
      ..close();
    canvas.drawPath(tail, p);
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.color != color;
}
