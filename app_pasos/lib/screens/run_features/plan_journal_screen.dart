import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/run_features_api.dart';
import '../../utils/gpx.dart';
import '../../utils/gpx_activity.dart';
import '../../utils/gpx_picker.dart';
import '../../widgets/strava_connect_dialog.dart';
import 'rf_common.dart';

/// Texto y color del estado de la bitácora respecto a lo planificado.
(String, Color) journalStatus(String? status) => switch (status) {
      'adelantada' => ('Vas adelantada 🚀', AppTheme.tertiary),
      'al-dia' => ('Vas al día ✅', AppTheme.primary),
      'atrasada' => ('Vas atrasada: ¡tú puedes! 💪', AppTheme.gold),
      _ => ('Aún sin entrenos registrados', AppTheme.grey),
    };

String journalSourceIcon(String? source) => switch (source) {
      'app' => '📡',
      'gpx' => '🗺️',
      'strava' => '🟧',
      _ => '✍️',
    };

String journalSourceLabel(String? source) => switch (source) {
      'app' => 'Grabada en la app',
      'gpx' => 'Archivo .gpx / .fit',
      'strava' => 'Strava',
      _ => 'Manual',
    };

/// "Faltan 6 semanas (42 días)" / "¡Es hoy!" / "Faltan 3 días".
String weeksLeftText(int daysLeft) {
  if (daysLeft <= 0) return '¡Es hoy! 🏁';
  if (daysLeft < 7) return 'Faltan $daysLeft día${daysLeft == 1 ? '' : 's'}';
  final w = (daysLeft / 7).ceil();
  return 'Faltan $w semanas ($daysLeft días)';
}

/// Bitácora del plan de carrera: meta, fecha, semanas que faltan y avance
/// (carreras de la app + .gpx + Strava + manual). GET /plan/journal.
class PlanJournalScreen extends StatefulWidget {
  const PlanJournalScreen({super.key});

  @override
  State<PlanJournalScreen> createState() => _PlanJournalScreenState();
}

class _PlanJournalScreenState extends State<PlanJournalScreen> {
  final _api = RunFeaturesApi.instance;
  Map<String, dynamic>? _j;
  String? _error;
  bool _busy = false;
  bool _autoSynced = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.get('/plan/journal', {'tz': '${RunFeaturesApi.tzOffsetMin}'});
      if (!mounted) return;
      setState(() {
        _j = Map<String, dynamic>.from(d['journal'] as Map);
        _error = null;
      });
      _maybeAutoSync();
    } catch (e) {
      if (mounted) setState(() => _error = rfError(e));
    }
  }

  bool get _hasStrava => context.read<AuthProvider>().user?.hasStrava == true;

  /// Con Strava conectado, trae lo nuevo solo (como mucho cada 6 h).
  void _maybeAutoSync() {
    if (_autoSynced || !_hasStrava) return;
    _autoSynced = true;
    final last = parseDate(_j?['stravaSyncedAt']);
    if (last != null && DateTime.now().difference(last) < const Duration(hours: 6)) return;
    _syncStrava(silent: true);
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() call, {String? Function(Map<String, dynamic>)? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = await call();
      if (!mounted) return;
      setState(() => _j = Map<String, dynamic>.from(d['journal'] as Map));
      final msg = ok?.call(d);
      if (msg != null) rfSnack(context, msg);
    } catch (e) {
      if (mounted) rfSnack(context, rfError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncStrava({bool silent = false}) async {
    if (!_hasStrava) {
      if (silent) return;
      final connected = await StravaConnectDialog.show(context, onConnectedMessage: 'Strava conectado');
      if (!connected || !mounted) return;
      await context.read<AuthProvider>().refreshProfile();
      if (!mounted) return;
    }
    await _run(
      () => _api.post('/plan/strava-sync'),
      ok: (d) {
        final added = d['added'] as int? ?? 0;
        if (silent && added == 0) return null;
        return added == 0 ? 'Strava al día: no hay carreras nuevas' : 'Strava: $added carrera${added == 1 ? '' : 's'} nueva${added == 1 ? '' : 's'} en tu bitácora';
      },
    );
  }

  Future<void> _uploadGpx() async {
    final picked = await pickActivityFile(context);
    if (picked == null || !mounted) return;
    final fit = picked.fitBase64;
    if (fit != null) return _uploadFit(fit);
    GpxActivity act;
    try {
      act = summarizeGpxActivity(picked.gpx!, fallbackName: picked.baseName.isEmpty ? 'Entreno GPX' : picked.baseName, tzOffsetMin: RunFeaturesApi.tzOffsetMin);
    } on GpxParseException catch (e) {
      rfSnack(context, e.message);
      return;
    }
    final confirmed = await showDialog<GpxActivity>(context: context, builder: (_) => _GpxConfirmDialog(activity: act));
    if (confirmed == null || !mounted) return;
    await _run(
      () => _api.post('/plan/log', {
        'date': confirmed.date,
        'km': confirmed.km,
        'durationSec': confirmed.durationSec,
        'name': confirmed.name,
        'source': 'gpx',
        'externalId': confirmed.externalId,
      }),
      ok: (d) => _addedMessage(d, confirmed.km),
    );
  }

  /// .fit / .zip de Garmin: lo lee el servidor. Entra en Entrenamiento y, si
  /// es una carrera, en la bitácora del plan (POST /training/sessions/gpx).
  Future<void> _uploadFit(String fitBase64) async {
    await _run(
      () async {
        final r = await _api.post('/training/sessions/gpx', {'fit': fitBase64, 'tzOffsetMin': RunFeaturesApi.tzOffsetMin});
        final j = await _api.get('/plan/journal', {'tz': '${RunFeaturesApi.tzOffsetMin}'});
        return {...j, 'upload': r};
      },
      ok: (d) {
        final s = (d['upload'] as Map?)?['session'] as Map?;
        final km = ((s?['distance'] as num?) ?? 0) / 1000;
        final plan = (d['upload'] as Map?)?['plan'] as Map?;
        if (plan == null) return 'Guardado en Entrenamiento (${km.toStringAsFixed(1)} km), pero no suma al plan: no es una carrera o es de fuera de sus fechas.';
        return plan['marked'] == true ? '✅ ${km.toStringAsFixed(1)} km · cumpliste una sesión del plan' : '✅ ${km.toStringAsFixed(1)} km agregados a tu bitácora';
      },
    );
  }

  String _addedMessage(Map<String, dynamic> d, double km) {
    if (d['outside'] == true) return 'Guardado, pero es de fuera de las fechas del plan: no suma al avance.';
    final marked = d['marked'] as Map?;
    return marked != null ? '✅ ${km.toStringAsFixed(1)} km · cumpliste "${marked['title']}"' : '✅ ${km.toStringAsFixed(1)} km agregados a tu bitácora';
  }

  Future<void> _addManual() async {
    final entry = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _ManualEntryDialog());
    if (entry == null || !mounted) return;
    await _run(() => _api.post('/plan/log', {...entry, 'source': 'manual'}), ok: (d) => _addedMessage(d, (entry['km'] as num).toDouble()));
  }

  Future<void> _delete(Map e) async {
    await _run(() => _api.delete('/plan/log/${e['_id']}'), ok: (_) => 'Entrada eliminada');
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bitácora de entrenamiento'),
        actions: [
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
        ],
      ),
      body: j == null
          ? (_error != null
              ? RfEmpty(icon: Icons.menu_book, title: _error!, action: OutlinedButton(onPressed: _load, child: const Text('Reintentar')))
              : const Center(child: CircularProgressIndicator()))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  JournalHeader(journal: j),
                  const SizedBox(height: 12),
                  _Actions(busy: _busy, hasStrava: _hasStrava, onGpx: _uploadGpx, onStrava: () => _syncStrava(), onManual: _addManual, syncedAt: j['stravaSyncedAt']),
                  const SizedBox(height: 12),
                  _ProgressChart(weeks: (j['weeks'] as List).cast<Map>()),
                  const SizedBox(height: 12),
                  Text('Semana a semana', style: AppTheme.titleMedium),
                  const SizedBox(height: 6),
                  for (final w in (j['weeks'] as List).cast<Map>()) _WeekRow(week: w),
                  const SizedBox(height: 16),
                  Text('Entrenos registrados (${j['runs']})', style: AppTheme.titleMedium),
                  const SizedBox(height: 6),
                  if ((j['entries'] as List).isEmpty)
                    const RfEmpty(
                      icon: Icons.directions_run,
                      title: 'Todavía no hay entrenos',
                      subtitle: 'Corre con la app, sube un .gpx o .fit, o sincroniza Strava y aquí verás tu avance hacia la carrera.',
                    ),
                  for (final e in (j['entries'] as List).cast<Map>()) _EntryTile(entry: e, onDelete: e['source'] == 'app' ? null : () => _delete(e)),
                ],
              ),
            ),
    );
  }
}

/// Cabecera: meta, fecha, semanas que faltan y barras de avance.
class JournalHeader extends StatelessWidget {
  final Map journal;
  const JournalHeader({super.key, required this.journal});

  @override
  Widget build(BuildContext context) {
    final j = journal;
    final goal = j['goal'] as Map;
    final km = j['km'] as Map;
    final (statusText, statusColor) = journalStatus(j['status'] as String?);
    final raceName = (goal['raceName'] as String?)?.isNotEmpty == true ? goal['raceName'] as String : 'Mi ${goal['label']}';
    final raceDate = DateTime.tryParse(goal['raceDate'].toString());
    final timePct = ((j['timePct'] as num?) ?? 0).toDouble() / 100;
    final kmPct = ((km['pct'] as num?) ?? 0).toDouble() / 100;
    final longest = (j['longestKm'] as num?)?.toDouble() ?? 0;
    final longTarget = (j['longTargetKm'] as num?)?.toDouble() ?? 0;

    return RfCard(
      color: Color(0xFF3B82F6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('🎯 META', style: AppTheme.bodySmall.copyWith(letterSpacing: 0.4, fontWeight: FontWeight.w800)),
          Text(raceName, style: AppTheme.headlineMedium),
          Text(
            '${goal['label']} · ${raceDate != null ? '${fmtDay(raceDate)} ${raceDate.year}' : goal['raceDate']}',
            style: AppTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.hourglass_bottom, size: 18),
              const SizedBox(width: 6),
              Text(weeksLeftText((j['daysLeft'] as num?)?.toInt() ?? 0), style: AppTheme.titleMedium),
              const Spacer(),
              if (j['currentWeek'] != null) Text('Semana ${j['currentWeek']} de ${j['weeksTotal']}', style: AppTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 12),
          _Bar(label: 'Tiempo del plan', value: timePct, trailing: '${j['timePct']} %', color: Colors.white70),
          const SizedBox(height: 8),
          _Bar(
            label: 'Km hechos',
            value: kmPct,
            trailing: '${(km['done'] as num).toStringAsFixed(1)} / ${(km['planned'] as num).toStringAsFixed(0)} km',
            color: AppTheme.secondary,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: statusColor.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(4)),
            child: Text(
              '$statusText · ${(km['done'] as num).toStringAsFixed(1)} de ${(km['plannedToDate'] as num).toStringAsFixed(1)} km previstos a hoy',
              style: AppTheme.bodySmall.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Stat(value: '${j['runs']}', label: 'entrenos'),
              _Stat(value: longest > 0 ? '${longest.toStringAsFixed(1)} km' : '—', label: longTarget > 0 ? 'más larga (meta ${longTarget.toStringAsFixed(0)})' : 'más larga'),
              _Stat(value: fmtPaceMin(j['avgPaceMinKm'] as num?).replaceAll(' /km', ''), label: 'ritmo medio'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final String label;
  final double value;
  final String trailing;
  final Color color;
  const _Bar({required this.label, required this.value, required this.trailing, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [Text(label, style: AppTheme.bodySmall), const Spacer(), Text(trailing, style: AppTheme.bodySmall.copyWith(fontWeight: FontWeight.w700))]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(value: value.clamp(0.0, 1.0), minHeight: 8, color: color, backgroundColor: Colors.white12),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Text(value, style: AppTheme.titleMedium),
            Text(label, style: AppTheme.bodySmall, textAlign: TextAlign.center, maxLines: 2),
          ],
        ),
      );
}

class _Actions extends StatelessWidget {
  final bool busy;
  final bool hasStrava;
  final VoidCallback onGpx;
  final VoidCallback onStrava;
  final VoidCallback onManual;
  final dynamic syncedAt;
  const _Actions({required this.busy, required this.hasStrava, required this.onGpx, required this.onStrava, required this.onManual, this.syncedAt});

  @override
  Widget build(BuildContext context) {
    return RfCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Registra tu avance', style: AppTheme.titleMedium),
          Text('Las carreras grabadas en la app se suman solas.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(onPressed: busy ? null : onGpx, icon: const Icon(Icons.upload_file), label: const Text('Subir .gpx / .fit')),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFC4C02)),
                onPressed: busy ? null : onStrava,
                icon: const Icon(Icons.sync),
                label: Text(hasStrava ? 'Sincronizar Strava' : 'Conectar Strava'),
              ),
              OutlinedButton.icon(onPressed: busy ? null : onManual, icon: const Icon(Icons.edit_note), label: const Text('Manual')),
            ],
          ),
          if (hasStrava && syncedAt != null) ...[
            const SizedBox(height: 6),
            Text('Strava sincronizado ${timeAgo(syncedAt)} · se actualiza solo al abrir', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ],
        ],
      ),
    );
  }
}

/// Km acumulados: lo planificado (línea punteada) vs lo hecho, por semana.
class _ProgressChart extends StatelessWidget {
  final List<Map> weeks;
  const _ProgressChart({required this.weeks});

  @override
  Widget build(BuildContext context) {
    if (weeks.isEmpty) return const SizedBox.shrink();
    final planned = [const FlSpot(0, 0), for (final w in weeks) FlSpot((w['index'] as num).toDouble(), (w['plannedCumKm'] as num).toDouble())];
    final done = [
      const FlSpot(0, 0),
      for (final w in weeks)
        if (w['doneCumKm'] != null) FlSpot((w['index'] as num).toDouble(), (w['doneCumKm'] as num).toDouble()),
    ];
    final maxY = [...planned, ...done].map((s) => s.y).fold<double>(1, (a, b) => b > a ? b : a) * 1.1;
    const axis = TextStyle(color: AppTheme.grey, fontSize: 10);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              children: [
                Text('Camino a la meta', style: AppTheme.titleMedium),
                const Spacer(),
                const _Legend(color: AppTheme.secondary, text: 'Hecho'),
                const SizedBox(width: 10),
                const _Legend(color: Colors.white54, text: 'Plan'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 170,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: weeks.length.toDouble(),
                minY: 0,
                maxY: maxY,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      getTitlesWidget: (v, meta) => v == meta.min || v == meta.max ? Text('${v.round()}', style: axis) : const SizedBox.shrink(),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 20,
                      interval: weeks.length > 12 ? 2 : 1,
                      getTitlesWidget: (v, meta) => v == 0 ? const SizedBox.shrink() : Text('S${v.round()}', style: axis),
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: planned,
                    color: Colors.white54,
                    barWidth: 2,
                    dashArray: const [6, 4],
                    dotData: const FlDotData(show: false),
                  ),
                  LineChartBarData(
                    spots: done,
                    color: AppTheme.secondary,
                    barWidth: 3,
                    dotData: const FlDotData(show: true),
                    belowBarData: BarAreaData(show: true, color: AppTheme.secondary.withValues(alpha: 0.15)),
                  ),
                ],
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.only(left: 8), child: Text('km acumulados por semana', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String text;
  const _Legend({required this.color, required this.text});

  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(text, style: AppTheme.bodySmall),
      ]);
}

class _WeekRow extends StatelessWidget {
  final Map week;
  const _WeekRow({required this.week});

  @override
  Widget build(BuildContext context) {
    final target = (week['targetKm'] as num?)?.toDouble() ?? 0;
    final done = (week['doneKm'] as num?)?.toDouble() ?? 0;
    final future = week['past'] != true && week['current'] != true;
    final current = week['current'] == true;
    final pct = target > 0 ? (done / target).clamp(0.0, 1.0) : 0.0;
    final color = done >= target * 0.9 && target > 0 ? AppTheme.tertiary : (current ? AppTheme.secondary : AppTheme.gold);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: current ? AppTheme.secondary.withValues(alpha: 0.12) : AppTheme.surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: current ? AppTheme.secondary : AppTheme.border),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('S${week['index']}${current ? ' · hoy' : ''}', style: AppTheme.titleMedium.copyWith(fontSize: 14)),
                Text(fmtDay(week['weekStart']), style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              ],
            ),
          ),
          Expanded(
            child: future
                ? Text('Meta ${target.toStringAsFixed(0)} km', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey))
                : ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: pct, minHeight: 10, color: color, backgroundColor: Colors.white10),
                  ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Text(
              future ? '${week['sessionsTotal']} sesiones' : '${done.toStringAsFixed(1)}/${target.toStringAsFixed(0)} km · ${week['sessionsDone']}/${week['sessionsTotal']}✅',
              textAlign: TextAlign.right,
              style: AppTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  final Map entry;
  final VoidCallback? onDelete;
  const _EntryTile({required this.entry, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final km = (entry['km'] as num).toDouble();
    final dur = entry['durationSec'] as num?;
    final pace = dur != null && km >= 0.1 ? dur / 60 / km : null;
    final date = DateTime.tryParse(entry['date'].toString());
    final tile = Card(
      color: AppTheme.surface,
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        leading: Text(journalSourceIcon(entry['source'] as String?), style: const TextStyle(fontSize: 24)),
        title: Text('${km.toStringAsFixed(2)} km · ${(entry['name'] as String?)?.isNotEmpty == true ? entry['name'] : journalSourceLabel(entry['source'] as String?)}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text([
          if (date != null) '${weekdayShort[date.weekday - 1]} ${fmtDay(date)}',
          if (dur != null) fmtSec(dur),
          if (pace != null) fmtPaceMin(pace),
          journalSourceLabel(entry['source'] as String?),
        ].join(' · ')),
        trailing: entry['planSessionId'] != null ? const Tooltip(message: 'Cumplió la sesión del plan', child: Icon(Icons.check_circle, color: AppTheme.tertiary)) : null,
      ),
    );
    if (onDelete == null) return tile;
    return Dismissible(
      key: ValueKey(entry['_id']),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: AppTheme.error,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: (_) async => await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Quitar de la bitácora?'),
          content: Text('${km.toStringAsFixed(2)} km del ${fmtDay(date)}'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Quitar')),
          ],
        ),
      ) ==
          true,
      onDismissed: (_) => onDelete!(),
      child: tile,
    );
  }
}

String _dateKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Confirma lo leído del .gpx (y pide la fecha si el archivo no la trae).
class _GpxConfirmDialog extends StatefulWidget {
  final GpxActivity activity;
  const _GpxConfirmDialog({required this.activity});

  @override
  State<_GpxConfirmDialog> createState() => _GpxConfirmDialogState();
}

class _GpxConfirmDialogState extends State<_GpxConfirmDialog> {
  late String? _date = widget.activity.date;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date != null ? DateTime.parse(_date!) : now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
    );
    if (d != null) setState(() => _date = _dateKey(d));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.activity;
    return AlertDialog(
      title: const Text('Agregar a la bitácora'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(a.name, style: AppTheme.titleMedium),
          const SizedBox(height: 8),
          Text('📏 ${a.km.toStringAsFixed(2)} km'),
          if (a.durationSec != null) Text('⏱️ ${fmtSec(a.durationSec)} · ${fmtPaceMin(a.paceMinKm)}'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(_date == null ? 'Elige la fecha' : '${fmtDay(DateTime.parse(_date!))} ${DateTime.parse(_date!).year}'),
            subtitle: a.date == null ? const Text('El archivo no trae la hora del entreno') : null,
            trailing: const Icon(Icons.edit_calendar),
            onTap: _pickDate,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _date == null ? null : () => Navigator.pop(context, a.withDate(_date!)), child: const Text('Agregar')),
      ],
    );
  }
}

class _ManualEntryDialog extends StatefulWidget {
  const _ManualEntryDialog();

  @override
  State<_ManualEntryDialog> createState() => _ManualEntryDialogState();
}

class _ManualEntryDialogState extends State<_ManualEntryDialog> {
  final _km = TextEditingController();
  final _min = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _km.dispose();
    _min.dispose();
    super.dispose();
  }

  double? get _kmValue => double.tryParse(_km.text.replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final km = _kmValue;
    return AlertDialog(
      title: const Text('Entreno manual'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text('${fmtDay(_date)} ${_date.year}'),
            trailing: const Icon(Icons.edit_calendar),
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(context: context, initialDate: _date, firstDate: now.subtract(const Duration(days: 365)), lastDate: now);
              if (d != null) setState(() => _date = d);
            },
          ),
          TextField(
            controller: _km,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Kilómetros', suffixText: 'km'),
            onChanged: (_) => setState(() {}),
          ),
          TextField(
            controller: _min,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Minutos (opcional)', suffixText: 'min'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: km == null || km < 0.1 || km > 300
              ? null
              : () {
                  final min = int.tryParse(_min.text.trim());
                  Navigator.pop(context, {
                    'date': _dateKey(_date),
                    'km': km,
                    if (min != null && min > 0) 'durationSec': min * 60,
                    'name': 'Entreno manual',
                  });
                },
          child: const Text('Agregar'),
        ),
      ],
    );
  }
}
