import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/theme.dart';
import '../run_features/rf_common.dart';

// Constancia de pago en PDF: para quien cobra sin RUC (coach o titular de la
// app). Es una prueba del pago entre las partes, NO un comprobante de pago de
// SUNAT; el PDF lo dice. Todo se arma en el dispositivo: nada va al servidor.
// Los datos de quien cobra y el correlativo se recuerdan en SharedPreferences.

const receiptMethods = ['Yape', 'Plin', 'Transferencia', 'Efectivo', 'Otro'];

/// Leyenda obligatoria del PDF. No quitar: evita que se confunda con una boleta.
const receiptLegalNote =
    'Este documento es una constancia de pago entre las partes. No es un comprobante de pago '
    'autorizado por SUNAT (boleta de venta, factura o recibo por honorarios) y no sustenta costo, '
    'gasto ni crédito fiscal.';

class PaymentReceipt {
  final String number;
  final DateTime date;
  final String issuerName;
  final String issuerDoc;
  final String issuerContact;
  final String payerName;
  final String payerDoc;
  final String concept;
  final String period;
  final double amount;
  final String method;
  final String operation;

  const PaymentReceipt({
    required this.number,
    required this.date,
    required this.issuerName,
    required this.issuerDoc,
    this.issuerContact = '',
    required this.payerName,
    this.payerDoc = '',
    required this.concept,
    this.period = '',
    required this.amount,
    required this.method,
    this.operation = '',
  });
}

/// "150", "150,5" o "S/ 1 200.50" → soles. Null si no es un monto mayor que 0.
double? parseReceiptAmount(String raw) {
  var s = raw.replaceAll(RegExp(r'[^0-9.,]'), '');
  if (s.isEmpty) return null;
  // Con coma y punto, el último es el decimal; el otro separa miles.
  final dec = s.lastIndexOf(RegExp(r'[.,]'));
  if (dec >= 0) s = '${s.substring(0, dec).replaceAll(RegExp(r'[.,]'), '')}.${s.substring(dec + 1)}';
  final v = double.tryParse(s);
  if (v == null || v <= 0 || v > 1000000) return null;
  return (v * 100).round() / 100;
}

/// Correlativo legible: C-2026-0007.
String receiptNumber(int seq, DateTime date) => 'C-${date.year}-${seq.toString().padLeft(4, '0')}';

String receiptDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String receiptAmount(double v) => 'S/ ${v.toStringAsFixed(2)}';

/// Texto apto para las fuentes estándar del PDF (Latin-1): sin emojis.
String _latin(Object? v) => (v ?? '').toString().replaceAll('–', '-').replaceAll(RegExp(r'[^\u0000-ÿ]'), '').trim();

/// Arma el PDF. Pura (testeable).
Future<Uint8List> buildPaymentReceiptPdf(PaymentReceipt r) {
  final doc = pw.Document(title: 'Constancia de pago ${r.number}', creator: 'HybridPace');
  final orange = PdfColor.fromHex('#FF5A1F');
  const grey = PdfColors.grey700;

  pw.Widget field(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: grey)),
          pw.Text(_latin(value), style: const pw.TextStyle(fontSize: 11)),
        ]),
      );

  pw.Widget party(String title, String name, String docId, String extra) => pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(title, style: const pw.TextStyle(fontSize: 8, color: grey)),
          pw.Text(_latin(name), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          if (docId.trim().isNotEmpty) pw.Text(_latin('Documento: $docId'), style: const pw.TextStyle(fontSize: 9)),
          if (extra.trim().isNotEmpty) pw.Text(_latin(extra), style: const pw.TextStyle(fontSize: 9)),
        ]),
      );

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a5,
    margin: const pw.EdgeInsets.all(32),
    build: (ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 10),
        decoration: pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: orange, width: 2))),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Constancia de pago', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text(_latin('N.° ${r.number}'), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.Text(receiptDate(r.date), style: const pw.TextStyle(fontSize: 9, color: grey)),
          ]),
        ]),
      ),
      pw.SizedBox(height: 18),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        party('Recibe el pago', r.issuerName, r.issuerDoc, r.issuerContact),
        pw.SizedBox(width: 16),
        party('Paga', r.payerName, r.payerDoc, ''),
      ]),
      pw.SizedBox(height: 20),
      field('Concepto', r.concept),
      if (r.period.trim().isNotEmpty) field('Periodo', r.period),
      field('Medio de pago', r.operation.trim().isEmpty ? r.method : '${r.method} · operación ${r.operation}'),
      pw.SizedBox(height: 6),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(12),
        color: PdfColors.grey100,
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('Total pagado', style: const pw.TextStyle(fontSize: 11)),
          pw.Text(receiptAmount(r.amount), style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
        ]),
      ),
      pw.SizedBox(height: 14),
      pw.Text(_latin('${r.issuerName} declara haber recibido de ${r.payerName} el monto indicado por el concepto descrito.'), style: const pw.TextStyle(fontSize: 9)),
      pw.Spacer(),
      pw.Text(receiptLegalNote, style: const pw.TextStyle(fontSize: 7, color: grey)),
      pw.SizedBox(height: 4),
      pw.Text('Generado con HybridPace', style: const pw.TextStyle(fontSize: 7, color: grey)),
    ]),
  ));
  return doc.save();
}

const _kName = 'receipt_issuer_name';
const _kDoc = 'receipt_issuer_doc';
const _kContact = 'receipt_issuer_contact';
const _kSeq = 'receipt_seq';

/// Formulario de la constancia; al guardar arma el PDF y lo comparte/descarga.
Future<void> showPaymentReceiptDialog(BuildContext context, {String payerName = '', String concept = ''}) async {
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  final now = DateTime.now();
  final seq = (prefs.getInt(_kSeq) ?? 0) + 1;
  final issuer = TextEditingController(text: prefs.getString(_kName) ?? '');
  final issuerDoc = TextEditingController(text: prefs.getString(_kDoc) ?? '');
  final contact = TextEditingController(text: prefs.getString(_kContact) ?? '');
  final payer = TextEditingController(text: payerName);
  final payerDoc = TextEditingController();
  final conceptC = TextEditingController(text: concept);
  final period = TextEditingController();
  final amount = TextEditingController();
  final operation = TextEditingController();
  var method = receiptMethods.first;
  String? error;

  final receipt = await showDialog<PaymentReceipt>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: Text('Constancia de pago ${receiptNumber(seq, now)}'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Prueba del pago para tu cliente. No es boleta ni factura: no reemplaza un comprobante de SUNAT.', style: AppTheme.bodySmall.copyWith(color: AppTheme.grey)),
              const SizedBox(height: 8),
              TextField(controller: issuer, maxLength: 80, decoration: const InputDecoration(labelText: 'Quién recibe el pago (tu nombre)')),
              TextField(controller: issuerDoc, maxLength: 20, decoration: const InputDecoration(labelText: 'Tu DNI o RUC')),
              TextField(controller: contact, maxLength: 80, decoration: const InputDecoration(labelText: 'Tu contacto (opcional)', hintText: 'Celular o correo')),
              TextField(controller: payer, maxLength: 80, decoration: const InputDecoration(labelText: 'Quién paga')),
              TextField(controller: payerDoc, maxLength: 20, decoration: const InputDecoration(labelText: 'Su DNI o RUC (opcional)')),
              TextField(controller: conceptC, maxLength: 120, decoration: const InputDecoration(labelText: 'Concepto', hintText: 'Ej.: Plan de entrenamiento mensual')),
              TextField(controller: period, maxLength: 40, decoration: const InputDecoration(labelText: 'Periodo (opcional)', hintText: 'Ej.: enero 2027')),
              TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Monto', prefixText: 'S/ ')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Medio de pago'),
                items: [for (final m in receiptMethods) DropdownMenuItem(value: m, child: Text(m))],
                onChanged: (v) => method = v ?? method,
              ),
              TextField(controller: operation, maxLength: 30, decoration: const InputDecoration(labelText: 'N.° de operación (opcional)')),
              if (error != null) Text(error!, style: AppTheme.bodySmall.copyWith(color: AppTheme.error)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              final value = parseReceiptAmount(amount.text);
              final missing = [issuer, issuerDoc, payer, conceptC].any((c) => c.text.trim().isEmpty);
              if (missing || value == null) {
                setD(() => error = missing ? 'Completa tu nombre, tu documento, quién paga y el concepto.' : 'Escribe un monto mayor que 0.');
                return;
              }
              Navigator.pop(
                d,
                PaymentReceipt(
                  number: receiptNumber(seq, now),
                  date: now,
                  issuerName: issuer.text.trim(),
                  issuerDoc: issuerDoc.text.trim(),
                  issuerContact: contact.text.trim(),
                  payerName: payer.text.trim(),
                  payerDoc: payerDoc.text.trim(),
                  concept: conceptC.text.trim(),
                  period: period.text.trim(),
                  amount: value,
                  method: method,
                  operation: operation.text.trim(),
                ),
              );
            },
            child: const Text('Crear PDF'),
          ),
        ],
      ),
    ),
  );
  if (receipt == null) return;

  try {
    final bytes = await buildPaymentReceiptPdf(receipt);
    await prefs.setString(_kName, receipt.issuerName);
    await prefs.setString(_kDoc, receipt.issuerDoc);
    await prefs.setString(_kContact, receipt.issuerContact);
    await prefs.setInt(_kSeq, seq);
    final filename = 'constancia-${receipt.number}.pdf';
    await Share.shareXFiles(
      [XFile.fromData(bytes, mimeType: 'application/pdf', name: filename)],
      fileNameOverrides: [filename],
      subject: 'Constancia de pago ${receipt.number}',
    );
  } catch (e) {
    if (context.mounted) rfSnack(context, rfError(e));
  }
}
