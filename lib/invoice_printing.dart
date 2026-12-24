import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum InvoicePaper { thermal58, thermal80, a4, halfA4 }

class InvoicePrintProfile {
  final InvoicePaper paper;
  final String printerLabel;
  final double fontSize;
  final bool showLogo;
  const InvoicePrintProfile({this.paper = InvoicePaper.thermal80,
    this.printerLabel = 'Default printer', this.fontSize = 9,
    this.showLogo = true});

  InvoicePrintProfile copyWith({InvoicePaper? paper, String? printerLabel,
      double? fontSize, bool? showLogo}) => InvoicePrintProfile(
    paper: paper ?? this.paper,
    printerLabel: printerLabel ?? this.printerLabel,
    fontSize: fontSize ?? this.fontSize,
    showLogo: showLogo ?? this.showLogo,
  );

  static Future<InvoicePrintProfile> load({String? printerLabel}) async {
    final p = await SharedPreferences.getInstance();
    final label = printerLabel ?? p.getString('print.activePrinter') ?? 'Default printer';
    final key = label.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return InvoicePrintProfile(
      paper: InvoicePaper.values.firstWhere((e) => e.name == p.getString('print.$key.paper'), orElse: () => InvoicePaper.thermal80),
      printerLabel: label,
      fontSize: p.getDouble('print.$key.fontSize') ?? 9,
      showLogo: p.getBool('print.$key.showLogo') ?? true,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    final key = printerLabel.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    await p.setString('print.activePrinter', printerLabel);
    await p.setString('print.$key.paper', paper.name);
    await p.setDouble('print.$key.fontSize', fontSize);
    await p.setBool('print.$key.showLogo', showLogo);
  }
}

class InvoicePrinter {
  static String paperName(InvoicePaper p) => switch (p) {
    InvoicePaper.thermal58 => 'Thermal 58 mm',
    InvoicePaper.thermal80 => 'Thermal 80 mm',
    InvoicePaper.a4 => 'A4 full page',
    InvoicePaper.halfA4 => 'Half A4 / compact',
  };

  static PdfPageFormat pageFormat(InvoicePaper p) => switch (p) {
    InvoicePaper.thermal58 => PdfPageFormat(58 * PdfPageFormat.mm, 120 * PdfPageFormat.mm, marginAll: 3 * PdfPageFormat.mm),
    InvoicePaper.thermal80 => PdfPageFormat(80 * PdfPageFormat.mm, 135 * PdfPageFormat.mm, marginAll: 4 * PdfPageFormat.mm),
    InvoicePaper.a4 => PdfPageFormat.a4,
    InvoicePaper.halfA4 => PdfPageFormat(148 * PdfPageFormat.mm, 210 * PdfPageFormat.mm),
  };

  static Future<void> printSale({required Map<String, Object?> invoice,
      required InvoicePrintProfile profile}) async {
    final doc = pw.Document();
    pw.MemoryImage? logo;
    if (profile.showLogo) {
      try { logo = pw.MemoryImage((await rootBundle.load('assets/my_store_logo.png')).buffer.asUint8List()); }
      catch (_) { logo = null; }
    }
    final f = pageFormat(profile.paper);
    final compact = profile.paper == InvoicePaper.thermal58 || profile.paper == InvoicePaper.thermal80;
    final base = profile.fontSize;
    final total = (invoice['total'] as num).toDouble();
    final paid = (invoice['paid'] as num).toDouble();
    final due = (invoice['due'] as num).toDouble();
    final qty = (invoice['qty'] as num).toDouble();
    final rate = (invoice['rate'] as num).toDouble();
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(DateTime.tryParse('${invoice['createdAt']}') ?? DateTime.now());
    doc.addPage(pw.Page(
      pageFormat: f,
      margin: pw.EdgeInsets.all(compact ? 3 * PdfPageFormat.mm : 12 * PdfPageFormat.mm),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (logo != null) pw.Center(child: pw.Image(logo, height: compact ? 34 : 58, fit: pw.BoxFit.contain)),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text('MY STORE', style: pw.TextStyle(fontSize: base + 4, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Project 1', style: pw.TextStyle(fontSize: base))),
        pw.Divider(),
        pw.Text('SALE INVOICE', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base + 2, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 5),
        pw.Text('Invoice: ${invoice['number']}', style: pw.TextStyle(fontSize: base)),
        pw.Text('Date: $date', style: pw.TextStyle(fontSize: base)),
        pw.Text('Customer: ${invoice['customer']}', style: pw.TextStyle(fontSize: base)),
        pw.Divider(),
        pw.Text('ITEM DETAILS', style: pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('${invoice['item']}', style: pw.TextStyle(fontSize: base + 1, fontWeight: pw.FontWeight.bold)),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('${qty.toStringAsFixed(2)} x Rs ${rate.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: base)),
          pw.Text('Rs ${total.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.Divider(),
        _amountRow('Total', total, base + 1, bold: true),
        _amountRow('Received', paid, base),
        _amountRow('Balance due', due, base + 1, bold: true),
        pw.SizedBox(height: 12),
        pw.Center(child: pw.Text('Thank you for your business', style: pw.TextStyle(fontSize: base))),
      ]),
    ));
    await Printing.layoutPdf(name: '${invoice['number']}.pdf', onLayout: (_) async => doc.save());
  }


  static Future<void> shareSale({required Map<String, Object?> invoice,
      required InvoicePrintProfile profile}) async {
    final doc = pw.Document();
    pw.MemoryImage? logo;
    if (profile.showLogo) {
      try { logo = pw.MemoryImage((await rootBundle.load('assets/my_store_logo.png')).buffer.asUint8List()); }
      catch (_) { logo = null; }
    }
    final compact = profile.paper == InvoicePaper.thermal58 || profile.paper == InvoicePaper.thermal80;
    final base = profile.fontSize;
    final total = (invoice['total'] as num).toDouble();
    final paid = (invoice['paid'] as num).toDouble();
    final due = (invoice['due'] as num).toDouble();
    final qty = (invoice['qty'] as num).toDouble();
    final rate = (invoice['rate'] as num).toDouble();
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(DateTime.tryParse('${invoice['createdAt']}') ?? DateTime.now());
    doc.addPage(pw.Page(
      pageFormat: pageFormat(profile.paper),
      margin: pw.EdgeInsets.all(compact ? 3 * PdfPageFormat.mm : 12 * PdfPageFormat.mm),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (logo != null) pw.Center(child: pw.Image(logo, height: compact ? 34 : 58, fit: pw.BoxFit.contain)),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text('MY STORE', style: pw.TextStyle(fontSize: base + 4, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Project 1', style: pw.TextStyle(fontSize: base))),
        pw.Divider(),
        pw.Text('SALE INVOICE', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: base + 2, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 5),
        pw.Text('Invoice: ${invoice['number']}', style: pw.TextStyle(fontSize: base)),
        pw.Text('Date: $date', style: pw.TextStyle(fontSize: base)),
        pw.Text('Customer: ${invoice['customer']}', style: pw.TextStyle(fontSize: base)),
        pw.Divider(),
        pw.Text('ITEM DETAILS', style: pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Text('${invoice['item']}', style: pw.TextStyle(fontSize: base + 1, fontWeight: pw.FontWeight.bold)),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('${qty.toStringAsFixed(2)} x Rs ${rate.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: base)),
          pw.Text('Rs ${total.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.Divider(),
        _amountRow('Total', total, base + 1, bold: true),
        _amountRow('Received', paid, base),
        _amountRow('Balance due', due, base + 1, bold: true),
        pw.SizedBox(height: 12),
        pw.Center(child: pw.Text('Thank you for your business', style: pw.TextStyle(fontSize: base))),
      ]),
    ));
    await Printing.sharePdf(bytes: await doc.save(),
        filename: '${invoice['number']}.pdf');
  }


  static Future<void> sharePaymentReceipt({required Map<String, Object?> payment}) async {
    final doc = pw.Document();
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(
      DateTime.tryParse('${payment['createdAt']}') ?? DateTime.now());
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Center(child: pw.Text('MY STORE', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Project 1')),
        pw.SizedBox(height: 16),
        pw.Divider(),
        pw.Center(child: pw.Text('PAYMENT RECEIPT', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
        pw.SizedBox(height: 14),
        pw.Text('Receipt: ${payment['receiptNo']}'),
        pw.Text('Date: $date'),
        pw.Text('Received from: ${payment['customer']}'),
        pw.Text('Payment method: ${payment['method']}'),
        if ((payment['note'] ?? '').toString().isNotEmpty) pw.Text('Note: ${payment['note']}'),
        pw.SizedBox(height: 16),
        pw.Divider(),
        _amountRow('Amount received', (payment['amount'] as num).toDouble(), 15, bold: true),
        pw.SizedBox(height: 22),
        pw.Center(child: pw.Text('Thank you for your payment')),
      ]),
    ));
    await Printing.sharePdf(bytes: await doc.save(),
        filename: '${payment['receiptNo'] ?? 'payment_receipt'}.pdf');
  }

  static pw.Widget _amountRow(String label, double value, double size, {bool bold = false}) =>
    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [pw.Text(label, style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        pw.Text('Rs ${value.toStringAsFixed(2)}', style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal))],
    ));
}
