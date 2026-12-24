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

  static List<Map<String, Object?>> _invoiceLines(Map<String, Object?> invoice) {
    final raw = invoice['lines'];
    if (raw is List) {
      final lines = raw.whereType<Map>().map((row) => <String, Object?>{
        'item': (row['item'] ?? '').toString(),
        'itemCode': (row['itemCode'] ?? '').toString(),
        'qty': (row['qty'] as num?)?.toDouble() ?? 0,
        'rate': (row['rate'] as num?)?.toDouble() ?? 0,
        'total': (row['total'] as num?)?.toDouble() ?? 0,
      }).toList();
      if (lines.isNotEmpty) {
        lines.sort((a, b) => (a['item'] as String).toLowerCase().compareTo((b['item'] as String).toLowerCase()));
        return lines;
      }
    }
    return [{
      'item': (invoice['item'] ?? '').toString(),
      'qty': (invoice['qty'] as num?)?.toDouble() ?? 0,
      'rate': (invoice['rate'] as num?)?.toDouble() ?? 0,
      'total': (invoice['total'] as num?)?.toDouble() ?? 0,
    }];
  }

  static Future<pw.Document> _saleDocument({
    required Map<String, Object?> invoice,
    required InvoicePrintProfile profile,
  }) async {
    final doc = pw.Document();
    pw.MemoryImage? logo;
    if (profile.showLogo) {
      try {
        logo = pw.MemoryImage((await rootBundle.load('my_store_logo.png')).buffer.asUint8List());
      } catch (_) { logo = null; }
    }
    final compact = profile.paper == InvoicePaper.thermal58 || profile.paper == InvoicePaper.thermal80;
    final base = profile.fontSize;
    final total = (invoice['total'] as num?)?.toDouble() ?? 0;
    final paid = (invoice['paid'] as num?)?.toDouble() ?? 0;
    final due = (invoice['due'] as num?)?.toDouble() ?? 0;
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(
      DateTime.tryParse('${invoice['createdAt']}') ?? DateTime.now());
    final lines = _invoiceLines(invoice);
    doc.addPage(pw.MultiPage(
      pageFormat: pageFormat(profile.paper),
      margin: pw.EdgeInsets.all(compact ? 3 * PdfPageFormat.mm : 12 * PdfPageFormat.mm),
      build: (_) => [
        if (logo != null) pw.Center(child: pw.Image(logo, height: compact ? 34 : 58, fit: pw.BoxFit.contain)),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text('MY STORE', style: pw.TextStyle(fontSize: base + 4, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Project 1', style: pw.TextStyle(fontSize: base))),
        pw.Divider(),
        pw.Text('SALE INVOICE', textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: base + 2, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 5),
        pw.Text('Invoice: ${invoice['number']}', style: pw.TextStyle(fontSize: base)),
        pw.Text('Date: $date', style: pw.TextStyle(fontSize: base)),
        pw.Text('Customer: ${invoice['customer']}', style: pw.TextStyle(fontSize: base)),
        pw.Text('Payment method: ${invoice['method'] ?? invoice['paymentType'] ?? 'Cash'}', style: pw.TextStyle(fontSize: base)),
        pw.Divider(),
        pw.Text('ITEM DETAILS', style: pw.TextStyle(fontSize: base, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        pw.Table(
          border: pw.TableBorder(bottom: pw.BorderSide(color: PdfColors.grey400, width: .5)),
          columnWidths: compact
            ? {0: const pw.FlexColumnWidth(3), 1: const pw.FlexColumnWidth(1.1), 2: const pw.FlexColumnWidth(1.5)}
            : {0: const pw.FlexColumnWidth(3), 1: const pw.FlexColumnWidth(1), 2: const pw.FlexColumnWidth(1.5), 3: const pw.FlexColumnWidth(1.7)},
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                _cell('Item', base, bold: true),
                _cell('Qty', base, bold: true, align: pw.TextAlign.right),
                if (!compact) _cell('Rate', base, bold: true, align: pw.TextAlign.right),
                _cell('Amount', base, bold: true, align: pw.TextAlign.right),
              ]),
            ...lines.map((line) => pw.TableRow(children: [
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                _cell('${line['item']}', base, bold: true),
                if ((line['itemCode'] ?? '').toString().isNotEmpty)
                  _cell('Code: ${line['itemCode']}', base - 2),
              ]),
              _cell(((line['qty'] as num?) ?? 0).toStringAsFixed(2), base, align: pw.TextAlign.right),
              if (!compact) _cell('Rs ${((line['rate'] as num?) ?? 0).toStringAsFixed(2)}', base, align: pw.TextAlign.right),
              _cell('Rs ${((line['total'] as num?) ?? 0).toStringAsFixed(2)}', base, align: pw.TextAlign.right),
            ])),
          ],
        ),
        pw.Divider(),
        if (invoice['previousBalance'] != null)
          _amountRow('Previous balance', (invoice['previousBalance'] as num).toDouble(), base),
        _amountRow('Invoice total', total, base + 1, bold: true),
        _amountRow('Received on this bill', paid, base),
        _amountRow('Current bill due', due, base, bold: true),
        if (invoice['totalPayable'] != null)
          _amountRow('Total payable balance', (invoice['totalPayable'] as num).toDouble(), base + 1, bold: true),
        pw.SizedBox(height: 12),
        pw.Center(child: pw.Text('Thank you for your business', style: pw.TextStyle(fontSize: base))),
      ],
    ));
    return doc;
  }

  static Future<void> shareSupplierPaymentReceipt({required Map<String, Object?> payment}) async {
    final doc = pw.Document();
    pw.MemoryImage? logo;
    try {
      logo = pw.MemoryImage((await rootBundle.load('my_store_logo.png')).buffer.asUint8List());
    } catch (_) { logo = null; }
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(
      DateTime.tryParse('${payment['createdAt']}') ?? DateTime.now());
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (logo != null) pw.Center(child: pw.Image(logo, height: 54, fit: pw.BoxFit.contain)),
        pw.Center(child: pw.Text('MY STORE', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold))),
        pw.Center(child: pw.Text('Project 1')),
        pw.SizedBox(height: 16), pw.Divider(),
        pw.Center(child: pw.Text('SUPPLIER PAYMENT RECEIPT',
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
        pw.SizedBox(height: 14),
        pw.Text('Receipt: ${payment['receiptNo']}'),
        pw.Text('Date: $date'),
        pw.Text('Paid to: ${payment['supplier']}'),
        pw.Text('Payment method: ${payment['method']}'),
        _amountRow('Previous payable', (payment['previousPayable'] as num).toDouble(), 11),
        _amountRow('Amount paid', (payment['amount'] as num).toDouble(), 15, bold: true),
        _amountRow('Remaining payable', (payment['remainingPayable'] as num).toDouble(), 12, bold: true),
        pw.SizedBox(height: 20),
        pw.Center(child: pw.Text('Payment recorded by My Store')),
      ]),
    ));
    await Printing.sharePdf(bytes: await doc.save(),
      filename: '${payment['receiptNo'] ?? 'supplier_payment'}.pdf');
  }

  static pw.Widget _cell(String value, double size, {bool bold = false,
      pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2),
    child: pw.Text(value, textAlign: align,
      style: pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
  );

  static Future<void> printSale({required Map<String, Object?> invoice,
      required InvoicePrintProfile profile}) async {
    final doc = await _saleDocument(invoice: invoice, profile: profile);
    await Printing.layoutPdf(name: '${invoice['number']}.pdf',
      onLayout: (_) async => doc.save());
  }

  static Future<void> shareSale({required Map<String, Object?> invoice,
      required InvoicePrintProfile profile}) async {
    final doc = await _saleDocument(invoice: invoice, profile: profile);
    await Printing.sharePdf(bytes: await doc.save(),
      filename: '${invoice['number']}.pdf');
  }

  static Future<void> sharePaymentReceipt({required Map<String, Object?> payment}) async {
    final doc = pw.Document();
    pw.MemoryImage? logo;
    try {
      logo = pw.MemoryImage((await rootBundle.load('my_store_logo.png')).buffer.asUint8List());
    } catch (_) { logo = null; }
    final date = DateFormat('dd MMM yyyy  hh:mm a').format(
      DateTime.tryParse('${payment['createdAt']}') ?? DateTime.now());
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        if (logo != null) pw.Center(child: pw.Image(logo, height: 54, fit: pw.BoxFit.contain)),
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
        if (payment['previousDue'] != null)
          _amountRow('Previous balance', (payment['previousDue'] as num).toDouble(), 11),
        if (payment['remainingDue'] != null)
          _amountRow('Remaining balance', (payment['remainingDue'] as num).toDouble(), 11, bold: true),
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
