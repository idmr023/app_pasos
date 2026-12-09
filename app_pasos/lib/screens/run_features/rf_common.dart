import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// Piezas comunes de las pantallas de corredor (récords, plan, clubes, …).

String rfError(Object e) => e.toString().replaceFirst('Exception: ', '');

void rfSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// 1:23:45 / 4:05
String fmtSec(num? seconds) {
  if (seconds == null) return '—';
  final s = seconds.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// 5:30 /km
String fmtPaceMin(num? minPerKm) {
  if (minPerKm == null || minPerKm <= 0 || minPerKm > 60) return '—';
  return '${fmtSec(minPerKm * 60)} /km';
}

String fmtKm(num? km, {int decimals = 1}) => km == null ? '—' : '${km.toStringAsFixed(decimals)} km';

DateTime? parseDate(dynamic v) {
  if (v == null) return null;
  return DateTime.tryParse(v.toString())?.toLocal();
}

const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const weekdayShort = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

String fmtDay(dynamic v) {
  final d = v is DateTime ? v : parseDate(v);
  if (d == null) return '';
  return '${d.day} ${_months[d.month - 1]}';
}

String fmtDayTime(dynamic v) {
  final d = v is DateTime ? v : parseDate(v);
  if (d == null) return '';
  return '${weekdayShort[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}, '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String timeAgo(dynamic v) {
  final d = v is DateTime ? v : parseDate(v);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'ahora';
  if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'hace ${diff.inHours} h';
  if (diff.inDays < 7) return 'hace ${diff.inDays} d';
  return fmtDay(d);
}

class RfCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final Gradient? gradient;

  const RfCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.onTap,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: gradient == null ? (color ?? AppTheme.surface) : null,
            gradient: gradient,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class RfEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  const RfEmpty({super.key, required this.icon, required this.title, this.subtitle, this.action});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Icon(icon, size: 56, color: AppTheme.grey),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: AppTheme.titleMedium),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, textAlign: TextAlign.center, style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Carga asíncrona con estados de carga/error y "tirar para recargar".
class LoadBuilder<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  const LoadBuilder({super.key, required this.load, required this.builder});

  @override
  State<LoadBuilder<T>> createState() => LoadBuilderState<T>();
}

class LoadBuilderState<T> extends State<LoadBuilder<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await widget.load();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          children: [
            RfEmpty(
              icon: Icons.cloud_off,
              title: 'No se pudo cargar',
              subtitle: rfError(_error ?? 'Error'),
              action: OutlinedButton(onPressed: reload, child: const Text('Reintentar')),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(onRefresh: reload, child: widget.builder(context, _data as T, reload));
  }
}

class RfSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const RfSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Row(
        children: [
          Expanded(child: Text(text, style: AppTheme.titleMedium)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Barra de progreso con etiqueta.
class RfProgressBar extends StatelessWidget {
  final double percent; // 0–100
  final Color color;
  const RfProgressBar({super.key, required this.percent, this.color = AppTheme.tertiary});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: (percent / 100).clamp(0, 1).toDouble(),
        minHeight: 10,
        backgroundColor: AppTheme.surfaceAlt,
        valueColor: AlwaysStoppedAnimation(color),
      ),
    );
  }
}
