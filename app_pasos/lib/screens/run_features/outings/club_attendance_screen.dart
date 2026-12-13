import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/run_features_api.dart';
import '../rf_common.dart';

/// Asistencia por miembro en las últimas semanas (solo organizadores):
/// cuántas veces llegó, a cuántas se apuntó, faltas y última asistencia.
class ClubAttendanceList extends StatefulWidget {
  final String clubId;
  const ClubAttendanceList({super.key, required this.clubId});

  @override
  State<ClubAttendanceList> createState() => _ClubAttendanceListState();
}

class _ClubAttendanceListState extends State<ClubAttendanceList> {
  int _weeks = 8;

  @override
  Widget build(BuildContext context) {
    return LoadBuilder<Map<String, dynamic>>(
      key: ValueKey(_weeks),
      load: () => RunFeaturesApi.instance.clubAttendance(widget.clubId, weeks: _weeks),
      builder: (context, d, reload) {
        final members = (d['members'] as List).cast<Map>();
        final withAttendance = (d['withAttendance'] as num?)?.toInt() ?? 0;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 4, label: Text('4 sem')),
                ButtonSegment(value: 8, label: Text('8 sem')),
                ButtonSegment(value: 12, label: Text('12 sem')),
              ],
              selected: {_weeks},
              onSelectionChanged: (v) => setState(() => _weeks = v.first),
            ),
            const SizedBox(height: 10),
            Text(
              '${d['outings']} salidas · lista pasada en $withAttendance',
              style: AppTheme.mono(size: 12, color: AppTheme.grey),
            ),
            if (withAttendance == 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Aún no hay asistencia registrada. Los corredores marcan "Llegué" en la salida, o pasa lista desde su detalle.',
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
              ),
            const SizedBox(height: 8),
            for (final m in members)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(m['name']?.toString() ?? ''),
                subtitle: Text(
                  [
                    '${m['attended']} asistencias',
                    if ((m['noShows'] as num) > 0) '${m['noShows']} faltas',
                    if (m['lastAttended'] != null) 'última ${fmtDay(m['lastAttended'])}',
                  ].join(' · '),
                  style: AppTheme.bodySmall.copyWith(color: AppTheme.grey),
                ),
                trailing: SizedBox(
                  width: 64,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${m['rate']}%', style: AppTheme.mono(size: 13, weight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      RfProgressBar(percent: (m['rate'] as num).toDouble()),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ClubAttendanceScreen extends StatelessWidget {
  final String clubId;
  const ClubAttendanceScreen({super.key, required this.clubId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Asistencia')),
      body: ClubAttendanceList(clubId: clubId),
    );
  }
}
