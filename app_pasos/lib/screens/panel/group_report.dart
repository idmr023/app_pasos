import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../services/run_features_api.dart';
import '../gym/routine_import_screen.dart' show shareCsv;

// Reporte del grupo (Sprint 7): CSV para Excel (lo arma el backend,
// GET …/groups/:gid/report.csv) y PDF (lo arma la app con los mismos datos).
// En web se descarga; en el celular se abre el menú de compartir.

const _riskLabel = {'high': 'Alto', 'moderate': 'Moderado', 'low': 'Bajo'};

Future<Map<String, dynamic>> _reportData(String groupBase) =>
    RunFeaturesApi.instance.get('$groupBase/report.csv', {'tz': '${RunFeaturesApi.tzOffsetMin}'});

/// Descarga / comparte el reporte en CSV (Excel).
Future<void> exportGroupCsv(String groupBase) async {
  final r = await _reportData(groupBase);
  await shareCsv(r['csv'] as String, r['filename'] as String);
}

String _pace(num? minPerKm) {
  if (minPerKm == null || minPerKm <= 0) return '-';
  final s = (minPerKm * 60).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

String _pct(Object? v) => v == null ? '-' : '$v %';

/// Texto apto para las fuentes estándar del PDF (Latin-1): sin emojis.
String _latin(Object? v) => (v ?? '').toString().replaceAll('–', '-').replaceAll(RegExp(r'[^\u0000-ÿ]'), '').trim();

/// Arma el PDF del reporte. Pura (testeable): recibe la respuesta del backend.
Future<Uint8List> buildGroupReportPdf(String groupName, Map<String, dynamic> data) {
  final doc = pw.Document(title: 'Reporte $groupName', creator: 'HybridPace');
  final s = (data['summary'] as Map?) ?? const {};
  final rows = (data['athletes'] as List? ?? const []).cast<Map>();
  final today = data['today']?.toString() ?? '';
  final orange = PdfColor.fromHex('#FF5A1F');

  pw.Widget stat(String value, String label) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(value, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ]);

  final head = ['Atleta', 'Plan', 'Cumpl. total', 'Cumpl. 14 d', 'Semana (plan)', 'Km 28 d', 'Ritmo medio', 'Riesgo', 'Ult. carrera', 'Ritmos (suave / umbral / series)', 'Avisos'];
  final body = [
    for (final r in rows)
      () {
        final c = (r['compliance'] as Map?) ?? const {};
        final l = r['load'] as Map;
        final risk = l['risk'] as Map;
        final p = ((r['paces'] as Map?)?['labels'] as Map?) ?? const {};
        final days = l['daysSinceRun'];
        return [
          _latin((r['user'] as Map)['name']),
          r['following'] == true ? 'Grupo' : (r['planName'] == null ? 'Sin plan' : 'Propio'),
          _pct(c['adherence']),
          _pct(c['adherence14']),
          c.isEmpty ? '-' : '${c['weekDoneKm']} / ${c['weekPlannedKm']} km',
          '${l['km28']}',
          _pace(l['avgPace'] as num?),
          '${_riskLabel[risk['level']] ?? '-'}${risk['acwr'] != null ? ' (${risk['acwr']})' : ''}',
          days == null ? '-' : (days == 0 ? 'hoy' : 'hace $days d'),
          p.isEmpty ? '-' : _latin('${p['easy'] ?? '-'} / ${p['threshold'] ?? '-'} / ${p['interval'] ?? '-'}'),
          _latin(((r['alerts'] as List?) ?? const []).map((a) => (a as Map)['text']).join('; ')),
        ];
      }(),
  ];

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    header: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 8),
      decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: orange, width: 2))),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(_latin('Reporte del grupo $groupName'), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.Text('HybridPace · $today', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      ]),
    ),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
    ),
    build: (ctx) => [
      pw.SizedBox(height: 10),
      pw.Wrap(spacing: 28, runSpacing: 8, children: [
        stat('${s['athletes'] ?? 0}', 'atletas'),
        stat('${s['following'] ?? 0}', 'siguen el plan'),
        stat(_pct(s['avgAdherence14']), 'cumplimiento 14 d (promedio)'),
        stat('${s['weekKm'] ?? 0} km', 'esta semana (todo el grupo)'),
        stat('${s['atRisk'] ?? 0}', 'en riesgo de lesión'),
      ]),
      pw.SizedBox(height: 14),
      if (rows.isEmpty)
        pw.Text('El grupo aún no tiene atletas.')
      else
        pw.TableHelper.fromTextArray(
          headers: head,
          data: body,
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: pw.BoxDecoration(color: orange),
          cellStyle: const pw.TextStyle(fontSize: 8),
          cellAlignment: pw.Alignment.centerLeft,
          oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
          columnWidths: {0: const pw.FlexColumnWidth(1.6), 9: const pw.FlexColumnWidth(1.8), 10: const pw.FlexColumnWidth(2.6)},
        ),
      pw.SizedBox(height: 12),
      pw.Text(
        'Cumplimiento: sesiones del plan hechas (con la app, .gpx, Strava o marcadas a mano) sobre las que ya tocaban. '
        'Riesgo: relación carga aguda/crónica (ACWR); sobre 1,3 conviene bajar la carga.',
        style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
      ),
    ],
  ));
  return doc.save();
}

/// Descarga / comparte el reporte en PDF.
Future<void> exportGroupPdf(String groupBase, String groupName) async {
  final data = await _reportData(groupBase);
  final bytes = await buildGroupReportPdf(groupName, data);
  final filename = (data['filename'] as String? ?? 'reporte.csv').replaceAll(RegExp(r'\.csv$'), '.pdf');
  await Share.shareXFiles(
    [XFile.fromData(bytes, mimeType: 'application/pdf', name: filename)],
    fileNameOverrides: [filename],
    subject: filename,
  );
}
