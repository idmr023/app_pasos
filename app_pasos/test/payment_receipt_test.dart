import 'dart:convert';

import 'package:app_pasos/screens/panel/payment_receipt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('monto: coma, punto, miles y símbolo', () {
    expect(parseReceiptAmount('150'), 150);
    expect(parseReceiptAmount('150,5'), 150.5);
    expect(parseReceiptAmount('S/ 1,200.50'), 1200.5);
    expect(parseReceiptAmount('1.200,50'), 1200.5);
    expect(parseReceiptAmount('0'), isNull);
    expect(parseReceiptAmount('abc'), isNull);
    expect(parseReceiptAmount(''), isNull);
  });

  test('correlativo, fecha y formato del monto', () {
    final d = DateTime(2027, 1, 5);
    expect(receiptNumber(7, d), 'C-2027-0007');
    expect(receiptDate(d), '05/01/2027');
    expect(receiptAmount(80), 'S/ 80.00');
  });

  test('el PDF se arma con emojis y campos opcionales vacíos', () async {
    final bytes = await buildPaymentReceiptPdf(PaymentReceipt(
      number: 'C-2027-0001',
      date: DateTime(2027, 1, 5),
      issuerName: 'Coach Ana 🏃',
      issuerDoc: '12345678',
      payerName: 'Luis Pérez',
      concept: 'Plan mensual – enero',
      amount: 120,
      method: 'Yape',
    ));
    expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(800));
  });

  test('la leyenda aclara que no es comprobante de SUNAT', () {
    expect(receiptLegalNote, contains('No es un comprobante de pago'));
    expect(receiptLegalNote, contains('SUNAT'));
  });
}
