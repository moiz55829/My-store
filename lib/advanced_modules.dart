import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import 'main.dart';

class AdvancedModulesPage extends StatefulWidget {
  final String section;
  const AdvancedModulesPage({required this.section, super.key});
  @override State<AdvancedModulesPage> createState() => _AdvancedModulesPageState();
}

class _AdvancedModulesPageState extends State<AdvancedModulesPage> {
  late Future<List<Map<String, Object?>>> future;
  DateTime? fromDate;
  DateTime? toDate;
  final money = NumberFormat('#,##0.00');
  @override
  void initState() { super.initState(); future = _load(); }

  Future<List<Map<String, Object?>>> _load() async {
    final db = StoreDb.instance.db;
    switch (widget.section) {
      case 'Stock History':
        return db.query('stock_movements', orderBy: 'id DESC');
      case 'Full History':
        return db.rawQuery("""
          SELECT createdAt AS date, 'Sale' AS type, number AS reference,
            customer AS party, item AS detail, total AS amount FROM invoices
          UNION ALL SELECT createdAt, 'Purchase', number, supplier, item, total FROM purchases
          UNION ALL SELECT createdAt, kind, number, party, item, total FROM returns
          UNION ALL SELECT createdAt, 'Payment', receiptNo, customer, note, amount FROM payments
          UNION ALL SELECT createdAt, 'Expense', '', category, note, amount FROM expenses
          UNION ALL SELECT createdAt, 'Supplier payment', reference, partyName, entryType, amount
            FROM party_ledger WHERE entryType='Supplier payment'
          ORDER BY date DESC
        """);
      case 'Reports':
        final dateWhere = StringBuffer();
        final dateArgs = <Object?>[];
        if (fromDate != null) {
          dateWhere.write(' AND date(createdAt) >= date(?)');
          dateArgs.add(DateFormat('yyyy-MM-dd').format(fromDate!));
        }
        if (toDate != null) {
          dateWhere.write(' AND date(createdAt) <= date(?)');
          dateArgs.add(DateFormat('yyyy-MM-dd').format(toDate!));
        }
        final sales = await db.rawQuery('SELECT COALESCE(SUM(total),0) v, COALESCE(SUM(paid),0) p, COALESCE(SUM(due),0) d, COUNT(*) c FROM invoices WHERE 1=1$dateWhere', dateArgs);
        final purchases = await db.rawQuery('SELECT COALESCE(SUM(total),0) v, COALESCE(SUM(paid),0) p, COALESCE(SUM(due),0) d, COUNT(*) c FROM purchases WHERE 1=1$dateWhere', dateArgs);
        final expenses = await db.rawQuery('SELECT COALESCE(SUM(amount),0) v, COUNT(*) c FROM expenses WHERE 1=1$dateWhere', dateArgs);
        final customers = await db.rawQuery('SELECT COALESCE(SUM(balance),0) v, COUNT(*) c FROM customers');
        final suppliers = await db.rawQuery('SELECT COALESCE(SUM(balance),0) v, COUNT(*) c FROM suppliers');
        return [
          {'label':'Sales total', 'value':sales.first['v'], 'note':'${sales.first['c']} invoices'},
          {'label':'Cash received on sales', 'value':sales.first['p'], 'note':'Recorded at invoice creation'},
          {'label':'Customer outstanding', 'value':customers.first['v'], 'note':'${customers.first['c']} customer accounts'},
          {'label':'Purchases total', 'value':purchases.first['v'], 'note':'${purchases.first['c']} purchase entries'},
          {'label':'Supplier outstanding', 'value':suppliers.first['v'], 'note':'${suppliers.first['c']} supplier accounts'},
          {'label':'Expenses total', 'value':expenses.first['v'], 'note':'${expenses.first['c']} expense entries'},
          {'label':'Purchase dues', 'value':purchases.first['d'], 'note':'Unpaid purchase amount'},
        ];
      case 'Rate List':
        return db.query('items', orderBy: 'name COLLATE NOCASE ASC');
      default:
        return [];
    }
  }

  Future<void> _pickReportDate(bool isFrom) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: (isFrom ? fromDate : toDate) ?? DateTime.now(),
      firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked == null) return;
    setState(() {
      if (isFrom) { fromDate = picked; } else { toDate = picked; }
      future = _load();
    });
  }

  Future<void> _printRateList(List<Map<String, Object?>> rows) async {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (_) => [
        pw.Text('MY STORE — PROJECT 1', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 5),
        pw.Text('Item Rate List     Date: ${DateFormat('dd MMM yyyy').format(DateTime.now())}'),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: ['#', 'Item name', 'Selling rate (PKR)', 'Stock'],
          data: [for (var i=0;i<rows.length;i++) [ '${i+1}', '${rows[i]['name'] ?? ''}', money.format((rows[i]['rate'] as num?)?.toDouble() ?? 0), '${rows[i]['stock'] ?? 0}' ]],
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellAlignment: pw.Alignment.centerLeft,
        ),
      ],
    ));
    await Printing.sharePdf(bytes: await doc.save(), filename: 'my_store_rate_list.pdf');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text('Could not load ${widget.section}: ${snap.error}'));
      final rows = snap.data ?? [];
      if (widget.section == 'Rate List') {
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text('Rate List', style: Theme.of(context).textTheme.headlineSmall),
          const Text('Items are sorted alphabetically. Purchase cost is hidden from this customer-facing list.'),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: () => _printRateList(rows), icon: const Icon(Icons.picture_as_pdf), label: const Text('Share / Save A4 Rate List PDF')),
          const SizedBox(height: 8),
          for (final x in rows)
            Card(child: ListTile(
              title: Text('${x['name'] ?? 'Item'}'),
              subtitle: Text('Stock: ${x['stock'] ?? 0}'),
              trailing: Text('Rs ${money.format((x['rate'] as num?)?.toDouble() ?? 0)}'),
            )),
        ]);
      }
      if (widget.section == 'Reports') {
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text('Business Reports', style: Theme.of(context).textTheme.headlineSmall),
          const Text('Sales, purchases and expenses are filtered by the selected date range. Current party balances remain live balances.'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => _pickReportDate(true),
              icon: const Icon(Icons.calendar_today), label: Text(fromDate == null ? 'From date' : DateFormat('dd MMM yyyy').format(fromDate!))),
            OutlinedButton.icon(onPressed: () => _pickReportDate(false),
              icon: const Icon(Icons.calendar_month), label: Text(toDate == null ? 'To date' : DateFormat('dd MMM yyyy').format(toDate!))),
            TextButton(onPressed: () => setState(() { fromDate = null; toDate = null; future = _load(); }),
              child: const Text('Clear dates')),
          ]),
          const SizedBox(height: 12),
          for (final x in rows) Card(child: ListTile(title: Text('${x['label']}'), subtitle: Text('${x['note']}'), trailing: Text('Rs ${money.format((x['value'] as num?)?.toDouble() ?? 0)}', style: const TextStyle(fontWeight: FontWeight.bold)))),
        ]);
      }
      if (rows.isEmpty) return Center(child: Text('No ${widget.section.toLowerCase()} records yet.'));
      return ListView(padding: const EdgeInsets.all(12), children: [
        Text(widget.section, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 8),
        for (final x in rows)
          Card(child: ListTile(
            title: Text(widget.section == 'Stock History'
              ? '${x['itemName'] ?? 'Item'}  •  ${x['reason'] ?? ''}'
              : '${x['type'] ?? ''}  •  ${x['party'] ?? ''}'),
            subtitle: Text(widget.section == 'Stock History'
              ? '${x['createdAt'] ?? ''}  |  Ref: ${x['reference'] ?? '-'}'
              : '${x['date'] ?? ''}  |  ${x['reference'] ?? ''}  |  ${x['detail'] ?? ''}'),
            trailing: Text(widget.section == 'Stock History'
              ? '${(x['qtyDelta'] as num?)?.toString() ?? '0'}'
              : 'Rs ${money.format((x['amount'] as num?)?.toDouble() ?? 0)}'),
          )),
      ]);
    },
  );
}
