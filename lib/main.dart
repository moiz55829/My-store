import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'invoice_printing.dart';
import 'business_modules.dart';
import 'advanced_modules.dart';
import 'backup_module.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await StoreDb.instance.init();
  runApp(const MyStoreApp());
}


class StoreDb {
  StoreDb._();
  static final instance = StoreDb._();
  late Database db;

  Future<void> init() async {
    final path = p.join(await getDatabasesPath(), 'my_store_project1.db');
    db = await openDatabase(path, version: 8,
      onCreate: (d, v) async {
        await d.execute('''CREATE TABLE items(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL, code TEXT, rate REAL NOT NULL DEFAULT 0,
          stock REAL NOT NULL DEFAULT 0)''');
        await d.execute('CREATE UNIQUE INDEX idx_items_code ON items(code) WHERE code IS NOT NULL');
        await d.execute('''CREATE TABLE customers(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE, balance REAL NOT NULL DEFAULT 0)''');
        await d.execute('''CREATE TABLE invoices(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          number TEXT NOT NULL UNIQUE, customer TEXT NOT NULL, item TEXT NOT NULL,
          qty REAL NOT NULL, rate REAL NOT NULL, total REAL NOT NULL,
          paid REAL NOT NULL, due REAL NOT NULL, paymentType TEXT NOT NULL,
          method TEXT NOT NULL DEFAULT 'Cash',
          previousBalance REAL NOT NULL DEFAULT 0, totalPayable REAL NOT NULL DEFAULT 0,
          createdAt TEXT NOT NULL)''');
        await d.execute('''CREATE TABLE payments(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          receiptNo TEXT, customer TEXT NOT NULL, amount REAL NOT NULL,
          method TEXT NOT NULL, note TEXT, createdAt TEXT NOT NULL)''');
        await _createAccountingTables(d);
        await _createInvoiceLines(d);
      },
      onUpgrade: (d, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await d.execute('ALTER TABLE invoices RENAME TO invoices_old');
          await d.execute('''CREATE TABLE invoices(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            number TEXT NOT NULL UNIQUE, customer TEXT NOT NULL, item TEXT NOT NULL,
            qty REAL NOT NULL, rate REAL NOT NULL, total REAL NOT NULL,
            paid REAL NOT NULL, due REAL NOT NULL, paymentType TEXT NOT NULL,
            createdAt TEXT NOT NULL)''');
          await d.execute('''INSERT INTO invoices
            (id,number,customer,item,qty,rate,total,paid,due,paymentType,createdAt)
            SELECT id,number,customer,item,qty,rate,total,paid,due,paymentType,createdAt
            FROM invoices_old''');
          await d.execute('DROP TABLE invoices_old');
          await d.execute('ALTER TABLE payments ADD COLUMN receiptNo TEXT');
          await _createAccountingTables(d);
          final items = await d.query('items');
          for (final item in items) {
            await d.insert('stock_movements', {
              'itemId': item['id'], 'itemName': item['name'],
              'qtyDelta': item['stock'], 'reason': 'Opening balance migration',
              'createdAt': DateTime.now().toIso8601String(),
            });
          }
          final customers = await d.query('customers');
          for (final customer in customers) {
            final balance = (customer['balance'] as num?)?.toDouble() ?? 0;
            if (balance != 0) {
              await d.insert('party_ledger', {
                'partyName': customer['name'], 'amount': balance,
                'entryType': 'Opening balance migration',
                'createdAt': DateTime.now().toIso8601String(),
              });
            }
          }
        }
        if (oldVersion < 3) await _createAccountingTables(d);
        if (oldVersion < 4) await _createInvoiceLines(d);
        if (oldVersion < 5) {
          await d.execute('ALTER TABLE items ADD COLUMN code TEXT');
          final items = await d.query('items', orderBy: 'id ASC');
          for (final item in items) {
            final id = item['id'] as int;
            await d.update('items', {'code': 'ITM-${id.toString().padLeft(6, '0')}'}, where: 'id = ?', whereArgs: [id]);
          }
          await d.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_items_code ON items(code) WHERE code IS NOT NULL');
        }
        if (oldVersion < 6) {
          await d.execute("ALTER TABLE invoices ADD COLUMN method TEXT NOT NULL DEFAULT 'Cash'");
        }
        if (oldVersion < 7) {
          await d.execute('ALTER TABLE invoices ADD COLUMN previousBalance REAL NOT NULL DEFAULT 0');
          await d.execute('ALTER TABLE invoices ADD COLUMN totalPayable REAL NOT NULL DEFAULT 0');
        }
        if (oldVersion < 8) {
          await d.execute('ALTER TABLE invoice_lines ADD COLUMN itemCode TEXT');
          await d.execute('UPDATE invoice_lines SET itemCode = (SELECT code FROM items WHERE items.id = invoice_lines.itemId) WHERE itemCode IS NULL');
        }
      });
  }

  static Future<void> _createAccountingTables(DatabaseExecutor d) async {
    await d.execute('''CREATE TABLE IF NOT EXISTS party_ledger(
      id INTEGER PRIMARY KEY AUTOINCREMENT, partyName TEXT NOT NULL,
      amount REAL NOT NULL, entryType TEXT NOT NULL, reference TEXT,
      createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS stock_movements(
      id INTEGER PRIMARY KEY AUTOINCREMENT, itemId INTEGER,
      itemName TEXT NOT NULL, qtyDelta REAL NOT NULL, reason TEXT NOT NULL,
      reference TEXT, createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS audit_logs(
      id INTEGER PRIMARY KEY AUTOINCREMENT, action TEXT NOT NULL,
      details TEXT NOT NULL, createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS suppliers(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE,
      balance REAL NOT NULL DEFAULT 0)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS purchases(
      id INTEGER PRIMARY KEY AUTOINCREMENT, number TEXT NOT NULL UNIQUE,
      supplier TEXT NOT NULL, item TEXT NOT NULL, qty REAL NOT NULL,
      rate REAL NOT NULL, total REAL NOT NULL, paid REAL NOT NULL,
      due REAL NOT NULL, createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS returns(
      id INTEGER PRIMARY KEY AUTOINCREMENT, number TEXT NOT NULL UNIQUE,
      kind TEXT NOT NULL, party TEXT NOT NULL, item TEXT NOT NULL,
      qty REAL NOT NULL, rate REAL NOT NULL, total REAL NOT NULL,
      note TEXT, createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS expenses(
      id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL,
      amount REAL NOT NULL, method TEXT NOT NULL, note TEXT,
      createdAt TEXT NOT NULL)''');
    await d.execute('''CREATE TABLE IF NOT EXISTS cashbook(
      id INTEGER PRIMARY KEY AUTOINCREMENT, entryType TEXT NOT NULL,
      amount REAL NOT NULL, method TEXT NOT NULL, reference TEXT,
      note TEXT, createdAt TEXT NOT NULL)''');
  }

  static Future<void> _createInvoiceLines(DatabaseExecutor d) async {
    await d.execute('''CREATE TABLE IF NOT EXISTS invoice_lines(
      id INTEGER PRIMARY KEY AUTOINCREMENT, invoiceId INTEGER NOT NULL,
      itemId INTEGER, itemCode TEXT, item TEXT NOT NULL, qty REAL NOT NULL,
      rate REAL NOT NULL, total REAL NOT NULL)''');
  }

  Future<List<Map<String, Object?>>> rows(String table) =>
      db.query(table, orderBy: 'id DESC');

  Future<void> _audit(Transaction txn, String action, String details) async {
    await txn.insert('audit_logs', {'action': action, 'details': details,
      'createdAt': DateTime.now().toIso8601String()});
  }

  Future<void> _ensureParty(Transaction txn, String name) async {
    await txn.insert('customers', {'name': name, 'balance': 0},
      conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<String> addItem(String name, double rate, double stock, {String? code}) async {
    if (name.trim().isEmpty || rate < 0 || !rate.isFinite || !stock.isFinite) {
      throw ArgumentError('Invalid item name, rate or stock.');
    }
    final generatedCode = await db.transaction((txn) async {
      final nextId = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COALESCE(MAX(id), 0) + 1 FROM items')) ?? 1;
      final itemCode = (code == null || code.trim().isEmpty)
          ? 'ITM-${nextId.toString().padLeft(6, '0')}'
          : code.trim().toUpperCase();
      final duplicate = await txn.query('items',
          where: 'upper(code)=?', whereArgs: [itemCode], limit: 1);
      if (duplicate.isNotEmpty) throw StateError('Item code already exists.');
      final id = await txn.insert('items',
          {'name': name.trim(), 'code': itemCode, 'rate': rate, 'stock': stock});
      await txn.insert('stock_movements', {
        'itemId': id, 'itemName': name.trim(), 'qtyDelta': stock,
        'reason': 'Opening stock', 'createdAt': DateTime.now().toIso8601String()});
      await _audit(txn, 'ITEM_CREATED',
          '$name; code=$itemCode; rate=$rate; stock=$stock');
      return itemCode;
    });
    return generatedCode;
  }

  Future<void> updateItem(int id, String name, double rate, double stock) async {
    if (name.trim().isEmpty || rate < 0 || !rate.isFinite || !stock.isFinite) {
      throw ArgumentError('Invalid item details.');
    }
    await db.transaction((txn) async {
      final oldRows = await txn.query('items', where: 'id = ?', whereArgs: [id], limit: 1);
      if (oldRows.isEmpty) throw StateError('Item not found.');
      final old = oldRows.first;
      final oldStock = (old['stock'] as num).toDouble();
      await txn.update('items', {'name': name.trim(), 'rate': rate, 'stock': stock},
        where: 'id = ?', whereArgs: [id]);
      final delta = stock - oldStock;
      if (delta != 0) {
        await txn.insert('stock_movements', {
          'itemId': id, 'itemName': name.trim(), 'qtyDelta': delta,
          'reason': 'Manual stock adjustment',
          'createdAt': DateTime.now().toIso8601String(),
        });
      }
      await _audit(txn, 'ITEM_UPDATED',
        'id=$id; ${old['name']} -> ${name.trim()}; rate ${old['rate']} -> $rate; stock $oldStock -> $stock');
    });
  }

  Future<void> addCustomer(String name) async {
    if (name.trim().isEmpty) throw ArgumentError('Customer name is required.');
    await db.transaction((txn) async {
      await txn.insert('customers', {'name': name.trim(), 'balance': 0},
        conflictAlgorithm: ConflictAlgorithm.ignore);
      await _audit(txn, 'PARTY_CREATED', name.trim());
    });
  }

  Future<void> makeSale({
    required String customer, required String item, required double qty,
    required double rate, required String paymentType, required double received,
  }) async {
    final party = customer.trim().isEmpty ? 'Walk-in Customer' : customer.trim();
    final itemName = item.trim();
    if (itemName.isEmpty || qty <= 0 || rate < 0 ||
        !qty.isFinite || !rate.isFinite || !received.isFinite) {
      throw ArgumentError('Invalid sale details.');
    }
    final total = qty * rate;
    if (!total.isFinite) throw ArgumentError('Invoice total is invalid.');
    final paid = paymentType == 'Cash' ? total : received.clamp(0.0, total);
    final due = total - paid;
    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM invoices')) ?? 0;
      final number = 'MS-${(count + 1).toString().padLeft(5, '0')}';
      await _ensureParty(txn, party);
      await txn.insert('invoices', {
        'number': number, 'customer': party, 'item': itemName, 'qty': qty,
        'rate': rate, 'total': total, 'paid': paid, 'due': due,
        'paymentType': paymentType, 'createdAt': DateTime.now().toIso8601String()});
      final found = await txn.query('items',
        where: 'lower(name)=?', whereArgs: [itemName.toLowerCase()], limit: 1);
      if (found.isNotEmpty) {
        await txn.rawUpdate('UPDATE items SET stock = stock - ? WHERE id = ?',
          [qty, found.first['id']]);
        await txn.insert('stock_movements', {
          'itemId': found.first['id'], 'itemName': itemName, 'qtyDelta': -qty,
          'reason': 'Sale', 'reference': number,
          'createdAt': DateTime.now().toIso8601String()});
      }
      if (due > 0) {
        await txn.rawUpdate('UPDATE customers SET balance = balance + ? WHERE name = ?',
          [due, party]);
        await txn.insert('party_ledger', {
          'partyName': party, 'amount': due, 'entryType': 'Sale due',
          'reference': number, 'createdAt': DateTime.now().toIso8601String()});
      }
      await _audit(txn, 'SALE_CREATED',
        '$number; party=$party; item=$itemName; qty=$qty; total=$total; received=$paid; due=$due');
    });
  }

  Future<void> makeMultiSale({
    required String customer,
    required List<Map<String, Object?>> lines,
    required double received,
    String paymentMethod = 'Cash',
  }) async {
    final party = customer.trim().isEmpty ? 'Walk-in Customer' : customer.trim();
    if (lines.isEmpty || !received.isFinite || received < 0) {
      throw ArgumentError('Invoice items and a valid received amount are required.');
    }
    final normalized = <Map<String, Object?>>[];
    double total = 0;
    for (final line in lines) {
      final name = (line['item'] ?? '').toString().trim();
      final qty = (line['qty'] as num?)?.toDouble() ?? 0;
      final rate = (line['rate'] as num?)?.toDouble() ?? 0;
      if (name.isEmpty || qty <= 0 || rate < 0 || !qty.isFinite || !rate.isFinite) {
        throw ArgumentError('Each invoice row needs an item, positive quantity and valid rate.');
      }
      final amount = qty * rate;
      if (!amount.isFinite) throw ArgumentError('Invalid line total.');
      total += amount;
      normalized.add({'item': name, 'itemId': line['itemId'], 'itemCode': line['itemCode'], 'qty': qty, 'rate': rate, 'total': amount});
    }
    if (!total.isFinite) throw ArgumentError('Invoice total is invalid.');
    final paid = received.clamp(0.0, total);
    final due = total - paid;
    await db.transaction((txn) async {
      final nextNumber = Sqflite.firstIntValue(await txn.rawQuery('SELECT COALESCE(MAX(id), 0) + 1 FROM invoices')) ?? 1;
      final number = 'MS-${nextNumber.toString().padLeft(5, '0')}';
      await _ensureParty(txn, party);
      final partyRows = await txn.query('customers', columns: ['balance'],
        where: 'name=?', whereArgs: [party], limit: 1);
      final previousBalance = partyRows.isEmpty ? 0.0 :
        ((partyRows.first['balance'] as num?)?.toDouble() ?? 0.0);
      final invoiceId = await txn.insert('invoices', {
        'number': number, 'customer': party,
        'previousBalance': previousBalance, 'totalPayable': previousBalance + due,
        'item': normalized.map((x) => x['item']).join(', '),
        'qty': normalized.fold<double>(0, (v, x) => v + (x['qty'] as double)),
        'rate': total / normalized.fold<double>(0, (v, x) => v + (x['qty'] as double)),
        'total': total, 'paid': paid, 'due': due,
        'paymentType': due == 0 ? 'Cash' : 'Credit', 'method': paymentMethod,
        'createdAt': DateTime.now().toIso8601String(),
      });
      for (final line in normalized) {
        final suppliedId = line['itemId'] as int?;
        final found = suppliedId == null
          ? await txn.query('items', where: 'lower(name)=?', whereArgs: [(line['item'] as String).toLowerCase()], limit: 1)
          : await txn.query('items', where: 'id=?', whereArgs: [suppliedId], limit: 1);
        final itemId = found.isEmpty ? null : found.first['id'] as int;
        final itemCode = found.isEmpty ? line['itemCode'] : found.first['code'];
        await txn.insert('invoice_lines', {
          'invoiceId': invoiceId, 'itemId': itemId, 'itemCode': itemCode, 'item': line['item'],
          'qty': line['qty'], 'rate': line['rate'], 'total': line['total'],
        });
        if (itemId != null) {
          await txn.rawUpdate('UPDATE items SET stock=stock-? WHERE id=?', [line['qty'], itemId]);
          await txn.insert('stock_movements', {
            'itemId': itemId, 'itemName': line['item'], 'qtyDelta': -(line['qty'] as double),
            'reason': 'Sale', 'reference': number,
            'createdAt': DateTime.now().toIso8601String(),
          });
        }
      }
      if (due > 0) {
        await txn.rawUpdate('UPDATE customers SET balance=balance+? WHERE name=?', [due, party]);
        await txn.insert('party_ledger', {'partyName': party, 'amount': due,
          'entryType': 'Sale due', 'reference': number, 'createdAt': DateTime.now().toIso8601String()});
      }
      if (paid > 0) {
        await txn.insert('cashbook', {'entryType': 'Sale receipt', 'amount': paid,
          'method': paymentMethod, 'reference': number, 'note': party,
          'createdAt': DateTime.now().toIso8601String()});
      }
      await _audit(txn, 'SALE_CREATED', '$number; party=$party; lines=${normalized.length}; total=$total; paid=$paid; due=$due');
    });
  }

  // Positive balance means the party owes the shop; negative means advance credit.
  Future<void> receivePayment(String customer, double amount,
      String method, String note) async {
    final party = customer.trim();
    if (party.isEmpty || amount <= 0 || !amount.isFinite) {
      throw ArgumentError('Customer and a valid positive amount are required.');
    }
    await db.transaction((txn) async {
      await _ensureParty(txn, party);
      final nextReceipt = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COALESCE(MAX(id), 0) + 1 FROM payments')) ?? 1;
      final receipt = 'RC-${nextReceipt.toString().padLeft(5, '0')}';
      await txn.insert('payments', {
        'receiptNo': receipt, 'customer': party, 'amount': amount,
        'method': method, 'note': note,
        'createdAt': DateTime.now().toIso8601String()});
      await txn.rawUpdate('UPDATE customers SET balance = balance - ? WHERE name = ?',
        [amount, party]);
      await txn.insert('party_ledger', {
        'partyName': party, 'amount': -amount, 'entryType': 'Payment received',
        'reference': receipt, 'createdAt': DateTime.now().toIso8601String()});
      await txn.insert('cashbook', {'entryType': 'Customer payment', 'amount': amount,
        'method': method, 'reference': receipt, 'note': party,
        'createdAt': DateTime.now().toIso8601String()});
      await _audit(txn, 'PAYMENT_RECEIVED',
        '$receipt; party=$party; amount=$amount; method=$method');
    });
  }
}

class MyStoreApp extends StatelessWidget {
  const MyStoreApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'My Store',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff174a9c),
        primary: const Color(0xff174a9c),
        secondary: const Color(0xffd6a640),
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xfff4f7fc),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xff102b67),
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 1,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xffe7edf6)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffdce4f0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffdce4f0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xff174a9c), width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xff174a9c),
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xffe7eefb),
        labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          TextStyle(fontSize: 11, fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w800 : FontWeight.w500)),
      ),
    ),
    home: const HomePage(),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  int refresh = 0;
  void changed() => setState(() => refresh++);

  static const _destinations = <NavigationRailDestination>[
    NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Text('Dashboard')),
    NavigationRailDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2), label: Text('Inventory')),
    NavigationRailDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: Text('Sale invoice')),
    NavigationRailDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: Text('Parties')),
    NavigationRailDestination(icon: Icon(Icons.payments_outlined), selectedIcon: Icon(Icons.payments), label: Text('Payments')),
    NavigationRailDestination(icon: Icon(Icons.print_outlined), selectedIcon: Icon(Icons.print), label: Text('Print settings')),
    NavigationRailDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: Text('Purchases & accounts')),
    NavigationRailDestination(icon: Icon(Icons.swap_vert_circle_outlined), selectedIcon: Icon(Icons.swap_vert_circle), label: Text('Stock History')),
    NavigationRailDestination(icon: Icon(Icons.history), selectedIcon: Icon(Icons.history), label: Text('Full History')),
    NavigationRailDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: Text('Reports')),
    NavigationRailDestination(icon: Icon(Icons.picture_as_pdf_outlined), selectedIcon: Icon(Icons.picture_as_pdf), label: Text('Rate List PDF')),
    NavigationRailDestination(icon: Icon(Icons.backup_outlined), selectedIcon: Icon(Icons.backup), label: Text('Backup & Restore')),
  ];
  static const _mobileDestinations = <NavigationDestination>[
    NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Home'),
    NavigationDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2), label: 'Items'),
    NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Sale'),
    NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Parties'),
    NavigationDestination(icon: Icon(Icons.more_horiz), selectedIcon: Icon(Icons.more_horiz), label: 'More'),
  ];

  List<Widget> _pages() => [
    Dashboard(key: ValueKey('d$refresh')),
    ItemsPage(onChanged: changed, key: ValueKey('i$refresh')),
    SalePage(onChanged: changed, key: ValueKey('s$refresh')),
    CustomersPage(onChanged: changed, key: ValueKey('c$refresh')),
    PaymentsPage(onChanged: changed, key: ValueKey('p$refresh')),
    const PrintSettingsPage(),
    const BusinessModulesPage(),
    const AdvancedModulesPage(section: 'Stock History'),
    const AdvancedModulesPage(section: 'Full History'),
    const AdvancedModulesPage(section: 'Reports'),
    const AdvancedModulesPage(section: 'Rate List'),
    const BackupRestorePage(),
  ];

  Widget _desktopNavItem(int index, IconData icon, String label) {
    final selected = tab == index;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? const Color(0xff294d8e) : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          onTap: () => setState(() => tab = index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(children: [
              Icon(icon, size: 19,
                color: selected ? const Color(0xffffc857) : const Color(0xffc5d4f2)),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(
                color: selected ? Colors.white : const Color(0xffc5d4f2),
                fontSize: 12,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500))),
              if (selected) const Icon(Icons.chevron_right, size: 16, color: Color(0xffffc857)),
            ]),
          ),
        ),
      ),
    );
  }

  void _selectMobile(int index) {
    if (index == 4) {
      showModalBottomSheet<void>(
        context: context, showDragHandle: true,
        builder: (sheetContext) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.payments_outlined), title: const Text('Payments'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 4); }),
          ListTile(leading: const Icon(Icons.print_outlined), title: const Text('Print settings'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 5); }),
          ListTile(leading: const Icon(Icons.account_balance_wallet_outlined), title: const Text('Purchases, returns & cashbook'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 6); }),
          ListTile(leading: const Icon(Icons.swap_vert_circle_outlined), title: const Text('Stock History'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 7); }),
          ListTile(leading: const Icon(Icons.history), title: const Text('Full History'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 8); }),
          ListTile(leading: const Icon(Icons.bar_chart_outlined), title: const Text('Reports'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 9); }),
          ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Rate List PDF'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 10); }),
          ListTile(leading: const Icon(Icons.backup_outlined), title: const Text('Backup & Restore'), onTap: () { Navigator.pop(sheetContext); setState(() => tab = 11); }),
        ])),
      );
    } else { setState(() => tab = index); }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    final pages = _pages();
    final titles = ['Dashboard', 'Inventory', 'Sale invoice', 'Parties', 'Payments', 'Print settings', 'Purchases & accounts', 'Stock History', 'Full History', 'Reports', 'Rate List PDF', 'Backup & Restore'];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xff102b67), foregroundColor: Colors.white, elevation: 0,
        titleSpacing: desktop ? 24 : 16,
        title: Row(children: [
          Container(width: 38, height: 38,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .12), borderRadius: BorderRadius.circular(11)),
            child: const Icon(Icons.storefront_rounded, color: Color(0xffffc857))),
          const SizedBox(width: 11),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('MY STORE', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.1, fontSize: 17)),
            Text('Project 1  •  ${titles[tab]}', style: const TextStyle(fontSize: 11, color: Color(0xffd7e3ff))),
          ])),
        ]),
        actions: [if (desktop) const Padding(padding: EdgeInsets.only(right: 22), child: Center(child: Text('BUSINESS MANAGEMENT', style: TextStyle(fontSize: 10, letterSpacing: 1.1, color: Color(0xffd7e3ff), fontWeight: FontWeight.w700))))],
      ),
      body: desktop
        ? Row(children: [
            Container(
              width: 226,
              color: const Color(0xff102b67),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 20, 16, 10),
                  child: Text('WORKSPACE', style: TextStyle(
                    color: Color(0xff9eb7e9), fontSize: 10,
                    letterSpacing: 1.5, fontWeight: FontWeight.bold)),
                ),
                Expanded(child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                  children: [
                    _desktopNavItem(0, Icons.dashboard_outlined, 'Dashboard'),
                    _desktopNavItem(1, Icons.inventory_2_outlined, 'Inventory'),
                    _desktopNavItem(2, Icons.receipt_long_outlined, 'Sale invoice'),
                    const Padding(padding: EdgeInsets.fromLTRB(12, 18, 8, 6),
                      child: Text('PARTIES & ACCOUNTS', style: TextStyle(
                        color: Color(0xff819dce), fontSize: 9,
                        letterSpacing: 1.1, fontWeight: FontWeight.w800))),
                    _desktopNavItem(3, Icons.people_outline, 'Parties'),
                    _desktopNavItem(4, Icons.payments_outlined, 'Payments'),
                    _desktopNavItem(6, Icons.account_balance_wallet_outlined, 'Purchases & accounts'),
                    const Padding(padding: EdgeInsets.fromLTRB(12, 18, 8, 6),
                      child: Text('MANAGEMENT', style: TextStyle(
                        color: Color(0xff819dce), fontSize: 9,
                        letterSpacing: 1.1, fontWeight: FontWeight.w800))),
                    _desktopNavItem(7, Icons.swap_vert_circle_outlined, 'Stock History'),
                    _desktopNavItem(8, Icons.history, 'Full History'),
                    _desktopNavItem(9, Icons.bar_chart_outlined, 'Reports'),
                    _desktopNavItem(10, Icons.picture_as_pdf_outlined, 'Rate List PDF'),
                    const Padding(padding: EdgeInsets.fromLTRB(12, 18, 8, 6),
                      child: Text('SETTINGS', style: TextStyle(
                        color: Color(0xff819dce), fontSize: 9,
                        letterSpacing: 1.1, fontWeight: FontWeight.w800))),
                    _desktopNavItem(5, Icons.print_outlined, 'Print settings'),
                    _desktopNavItem(11, Icons.backup_outlined, 'Backup & Restore'),
                  ],
                )),
                const Padding(padding: EdgeInsets.all(16), child: Text(
                  'Modern Blue  •  Project 1',
                  style: TextStyle(color: Color(0xff9eb7e9), fontSize: 11))),
              ]),
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Color(0xffe3e9f3)),
            Expanded(child: ColoredBox(color: const Color(0xfff4f7fc), child: pages[tab])),
          ])
        : pages[tab],
      bottomNavigationBar: desktop ? null : NavigationBar(
        selectedIndex: tab < 4 ? tab : 4, onDestinationSelected: _selectMobile,
        destinations: _mobileDestinations,
      ),
    );
  }
}

class Dashboard extends StatelessWidget {
  const Dashboard({super.key});
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: StoreDb.instance.rows('items'),
    builder: (context, snap) {
      if (!snap.hasData) return const Center(child: CircularProgressIndicator());
      final low = snap.data!.where((x) => (x['stock'] as num) <= 5).toList();
      return ListView(padding: const EdgeInsets.all(18), children: [
        Center(child: Image.asset('my_store_logo.png', height: 88,
          errorBuilder: (_, __, ___) => const Text('MY STORE',
            style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900)))),
        const SizedBox(height: 12),
        Center(child: Text(DateFormat('EEEE, dd MMMM yyyy').format(DateTime.now()),
          style: const TextStyle(color: Colors.black54))),
        const SizedBox(height: 24),
        const Text('Low stock & out of stock',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        if (low.isEmpty) const Card(child: ListTile(
          leading: Icon(Icons.check_circle_outline, color: Colors.green),
          title: Text('No low-stock items')))
        else ...low.map((x) => Card(child: ListTile(
          leading: Icon(Icons.warning_amber_rounded,
            color: (x['stock'] as num) <= 0 ? Colors.red : Colors.orange),
          title: Text('${x['name']}'),
          trailing: Text('Stock: ${x['stock']}',
            style: const TextStyle(fontWeight: FontWeight.bold)))))
      ]);
    });
}

class ItemsPage extends StatefulWidget {
  final VoidCallback onChanged;
  const ItemsPage({required this.onChanged, super.key});
  @override State<ItemsPage> createState() => _ItemsPageState();
}
class _ItemsPageState extends State<ItemsPage> {
  final name = TextEditingController();
  final code = TextEditingController();
  final rate = TextEditingController();
  final stock = TextEditingController(text: '0');
  final search = TextEditingController();
  String filter = 'All';
  @override void dispose() { name.dispose(); code.dispose(); rate.dispose(); stock.dispose(); search.dispose(); super.dispose(); }

  Future<void> add() async {
    final r = double.tryParse(rate.text), st = double.tryParse(stock.text);
    if (name.text.trim().isEmpty || r == null || st == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Item name, valid rate aur stock enter karein.')));
      return;
    }
    try {
      final generated = await StoreDb.instance.addItem(name.text.trim(), r, st, code: code.text);
      name.clear(); code.clear(); rate.clear(); stock.text = '0';
      setState(() {}); widget.onChanged();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Item added. Code: $generated')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Item save nahi hua: $e')));
    }
  }

  List<Map<String, Object?>> _parsePdfItemRows(String text) {
    final result = <Map<String, Object?>>[];
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      List<String> cells;
      if (line.contains('|')) { cells = line.split('|').map((e) => e.trim()).toList(); }
      else if (line.contains('\t')) { cells = line.split('\t').map((e) => e.trim()).toList(); }
      else if (line.contains(';')) { cells = line.split(';').map((e) => e.trim()).toList(); }
      else if (RegExp(r'\s*,\s*').hasMatch(line)) { cells = line.split(RegExp(r'\s*,\s*')).map((e) => e.trim()).toList(); }
      else {
        final match = RegExp(r'^(.*?)\s+([A-Za-z0-9_-]{3,})?\s*([0-9,]+(?:\.[0-9]+)?)\s+([0-9,]+(?:\.[0-9]+)?)
    final n = TextEditingController(text: '${item['name']}');
    final r = TextEditingController(text: '${item['rate']}');
    final st = TextEditingController(text: '${item['stock']}');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit item / stock adjustment'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'Item name')),
        TextField(controller: r, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
        TextField(controller: st, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Actual stock')),
        const SizedBox(height: 6),
        const Text('Stock change automatically history mein record hogi.'),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save changes')),
      ],
    ));
    if (ok == true) {
      final newRate = double.tryParse(r.text), newStock = double.tryParse(st.text);
      if (n.text.trim().isEmpty || newRate == null || newStock == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter valid item details.')));
      } else {
        try {
          await StoreDb.instance.updateItem(item['id'] as int, n.text.trim(), newRate, newStock);
          if (mounted) { setState(() {}); widget.onChanged(); }
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
        }
      }
    }
    n.dispose(); r.dispose(); st.dispose();
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: StoreDb.instance.rows('items'),
    builder: (context, snap) {
      final all = snap.data ?? [];
      final q = search.text.trim().toLowerCase();
      final visible = all.where((x) {
        final matches = '${x['name']}'.toLowerCase().contains(q) || '${x['code'] ?? ''}'.toLowerCase().contains(q);
        final qty = (x['stock'] as num?)?.toDouble() ?? 0;
        return matches && (filter == 'All' || (filter == 'Low stock' && qty > 0 && qty <= 5) || (filter == 'Out of stock' && qty <= 0));
      }).toList();
      return ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Inventory management', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Align(alignment: Alignment.centerLeft, child: Text('Add new item', style: TextStyle(fontWeight: FontWeight.bold))),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: importPdf, icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Import items from PDF'))),
          const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('PDF columns: Item Name | Code | Rate | Stock. Import se pehle preview milega.', style: TextStyle(fontSize: 11, color: Colors.blueGrey))),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Item name / description')),
          TextField(controller: code, decoration: const InputDecoration(labelText: 'Item code / barcode (optional)', helperText: 'Blank chhor dein to app khud unique code banayegi.')),
          TextField(controller: rate, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
          TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening stock')),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('Add item'))),
        ]))),
        const SizedBox(height: 12),
        TextField(controller: search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search item by name')),
        const SizedBox(height: 8),
        SegmentedButton<String>(segments: const [
          ButtonSegment(value: 'All', label: Text('All')),
          ButtonSegment(value: 'Low stock', label: Text('Low')),
          ButtonSegment(value: 'Out of stock', label: Text('Out')),
        ], selected: {filter}, onSelectionChanged: (v) => setState(() => filter = v.first)),
        const SizedBox(height: 8),
        if (snap.connectionState != ConnectionState.done) const Center(child: CircularProgressIndicator())
        else if (snap.hasError) Text('Inventory load error: ${snap.error}')
        else if (visible.isEmpty) const Card(child: ListTile(title: Text('No matching items found.')))
        else ...visible.map((x) => Card(child: ListTile(
          leading: Icon(Icons.inventory_2_outlined,
            color: ((x['stock'] as num?)?.toDouble() ?? 0) <= 0 ? Colors.red : Colors.blue),
          title: Text('${x['name']}'),
          subtitle: Text('Code: ${x['code'] ?? '—'}  •  Rate: Rs ${x['rate']}  •  Stock: ${x['stock']}'),
          trailing: IconButton(tooltip: 'Edit item / stock', icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(x)),
          onTap: () => edit(x),
        ))),
      ]);
    },
  );
}

class SalePage extends StatefulWidget {
  final VoidCallback onChanged;
  const SalePage({required this.onChanged, super.key});
  @override State<SalePage> createState() => _SalePageState();
}
class _SalePageState extends State<SalePage> {
  final customer = TextEditingController(text: 'Walk-in Customer');
  final search = TextEditingController();
  final qty = TextEditingController(text: '0');
  final rate = TextEditingController(text: '0');
  final received = TextEditingController(text: '0');
  final qtyFocus = FocusNode();
  final rateFocus = FocusNode();
  final searchFocus = FocusNode();
  final List<Map<String, Object?>> lines = [];
  String message = '';
  String paymentType = 'Cash';
  String paymentMethod = 'Cash';
  String lastRateHint = '';
  Map<String, Object?>? savedInvoice;
  double get total => lines.fold<double>(0, (v, x) => v + (x['total'] as double));
  @override void dispose() {
    customer.dispose(); search.dispose(); qty.dispose(); rate.dispose(); received.dispose();
    qtyFocus.dispose(); rateFocus.dispose(); searchFocus.dispose(); super.dispose();
  }
  Future<void> loadLastPartyRate(String itemName) async {
    final party = customer.text.trim();
    if (party.isEmpty || itemName.trim().isEmpty) {
      if (mounted) setState(() => lastRateHint = '');
      return;
    }
    final rows = await StoreDb.instance.db.rawQuery('''
      SELECT il.rate, i.number, i.createdAt
      FROM invoice_lines il INNER JOIN invoices i ON i.id=il.invoiceId
      WHERE lower(i.customer)=? AND lower(il.item)=?
      ORDER BY i.id DESC LIMIT 1
    ''', [party.toLowerCase(), itemName.trim().toLowerCase()]);
    if (!mounted) return;
    if (rows.isEmpty) {
      setState(() => lastRateHint = 'Is customer ka is item ka previous rate record nahi mila.');
    } else {
      final row = rows.first;
      final date = DateFormat('dd MMM yyyy').format(
        DateTime.tryParse('${row['createdAt']}') ?? DateTime.now());
      setState(() => lastRateHint =
        'Customer last rate: Rs ${row['rate']}  •  ${row['number']}  •  $date');
    }
  }
  Future<void> addLine() async {
    final q = double.tryParse(qty.text) ?? 0, r = double.tryParse(rate.text) ?? 0;
    final entered = search.text.trim();
    if (entered.isEmpty || q <= 0 || r < 0) {
      setState(() => message = 'Item select/name, positive quantity aur valid rate enter karein.');
      return;
    }
    final matches = await StoreDb.instance.db.query('items',
      where: 'lower(name)=? OR upper(code)=?',
      whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
    final name = matches.isEmpty ? entered : (matches.first['name'] as String);
    final saleRate = r;
    final selectedId = matches.isEmpty ? null : matches.first['id'] as int;
    final index = lines.indexWhere((x) {
      final existingId = x['itemId'] as int?;
      if (selectedId != null || existingId != null) return selectedId != null && selectedId == existingId;
      return (x['item'] as String).toLowerCase() == name.toLowerCase();
    });
    setState(() {
      if (index >= 0) {
        final old = lines[index];
        final newQty = (old['qty'] as double) + q;
        lines[index] = {...old, 'qty': newQty, 'total': newQty * (old['rate'] as double)};
      } else {
        lines.add({'item': name, 'itemId': selectedId,
          'itemCode': matches.isEmpty ? null : matches.first['code'],
          'qty': q, 'rate': saleRate, 'total': q * saleRate});
      }
      search.clear(); qty.text = '0'; rate.text = '0'; message = '';
    });
    searchFocus.requestFocus();
  }
  Future<void> save() async {
    if (lines.isEmpty) { setState(() => message = 'Invoice mein kam az kam aik item add karein.'); return; }
    final rec = double.tryParse(received.text) ?? 0;
    try {
      final partyName = customer.text.trim().isEmpty ? 'Walk-in Customer' : customer.text.trim();
      final partyBefore = await StoreDb.instance.db.query('customers', columns: ['balance'],
        where: 'name=?', whereArgs: [partyName], limit: 1);
      final previousBalance = partyBefore.isEmpty ? 0.0 :
        ((partyBefore.first['balance'] as num?)?.toDouble() ?? 0.0);
      await StoreDb.instance.makeMultiSale(customer: customer.text, lines: lines, received: paymentType == 'Cash' ? total : rec, paymentMethod: paymentMethod);
      final latest = await StoreDb.instance.db.query('invoices', orderBy: 'id DESC', limit: 1);
      if (latest.isNotEmpty) {
        final invoice = Map<String, Object?>.from(latest.first);
        invoice['previousBalance'] = previousBalance;
        invoice['totalPayable'] = previousBalance + ((invoice['due'] as num?)?.toDouble() ?? 0.0);
        invoice['lines'] = await StoreDb.instance.db.query('invoice_lines',
          where: 'invoiceId=?', whereArgs: [invoice['id']], orderBy: 'item COLLATE NOCASE ASC');
        setState(() { savedInvoice = invoice; message = 'Invoice ${invoice['number']} saved successfully.'; });
      }
      widget.onChanged();
    } catch (e) { setState(() => message = 'Invoice save failed: $e'); }
  }
  @override Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Sale invoice', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    TextField(controller: customer, onChanged: (_) { if (search.text.trim().isNotEmpty) loadLastPartyRate(search.text.trim()); }, decoration: const InputDecoration(labelText: 'Customer / Party')),
    const SizedBox(height: 8),
    const Text('Add invoice item', style: TextStyle(fontWeight: FontWeight.bold)),
    RawAutocomplete<Map<String, Object?>>(
      textEditingController: search,
      focusNode: searchFocus,
      displayStringForOption: (item) => (item['name'] ?? '').toString(),
      optionsBuilder: (value) async {
        final query = value.text.trim();
        if (query.isEmpty) return const <Map<String, Object?>>[];
        return StoreDb.instance.db.query('items',
          where: 'lower(name) LIKE ? OR upper(code) LIKE ?',
          whereArgs: ['%${query.toLowerCase()}%', '%${query.toUpperCase()}%'],
          orderBy: 'name COLLATE NOCASE ASC', limit: 12);
      },
      onSelected: (item) {
        search.text = (item['name'] ?? '').toString();
        rate.text = '${item['rate'] ?? 0}';
        loadLastPartyRate((item['name'] ?? '').toString());
        qtyFocus.requestFocus();
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
        TextField(controller: controller, focusNode: focusNode,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) async {
            onFieldSubmitted();
            final entered = controller.text.trim();
            final found = await StoreDb.instance.db.query('items',
              where: 'lower(name)=? OR upper(code)=?',
              whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
            if (found.isNotEmpty) {
              controller.text = (found.first['name'] ?? '').toString();
              rate.text = '${found.first['rate'] ?? 0}';
            }
            qtyFocus.requestFocus();
          },
          decoration: const InputDecoration(labelText: 'Item name ya code / barcode enter karein',
            helperText: 'Naam ka hissa, exact item code ya barcode likhein; suggestion select karein.')),
      optionsViewBuilder: (context, onSelected, options) {
        final items = options.toList();
        return Align(alignment: Alignment.topLeft, child: Material(elevation: 6,
          child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.builder(padding: EdgeInsets.zero, shrinkWrap: true,
              itemCount: items.length, itemBuilder: (context, index) {
                final item = items[index];
                return ListTile(dense: true,
                  title: Text((item['name'] ?? '').toString()),
                  subtitle: Text('Code: ${item['code'] ?? '—'}  •  Rate: Rs ${item['rate'] ?? 0}'),
                  onTap: () => onSelected(item));
              }))));
      },
    ),
    if (lastRateHint.isNotEmpty)
      Padding(padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(lastRateHint, style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
    Row(children: [
      Expanded(child: TextField(controller: qty, focusNode: qtyFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next, onSubmitted: (_) => rateFocus.requestFocus(),
        decoration: const InputDecoration(labelText: 'Quantity'))),
      const SizedBox(width: 8),
      Expanded(child: TextField(controller: rate, focusNode: rateFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done, onSubmitted: (_) => addLine(),
        decoration: const InputDecoration(labelText: 'Rate (PKR)'))),
    ]),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: addLine, icon: const Icon(Icons.add), label: const Text('Add item to invoice')),
    const SizedBox(height: 10),
    Card(child: Column(children: [
      const ListTile(title: Text('Invoice items')),
      if (lines.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No items added yet.'))
      else ...List.generate(lines.length, (i) {
        final x = lines[i];
        return ListTile(title: Text('${x['item']}'),
          subtitle: Text('${x['qty']} × Rs ${x['rate']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Rs ${(x['total'] as double).toStringAsFixed(2)}'),
            IconButton(tooltip: 'Remove item', icon: const Icon(Icons.close), onPressed: () => setState(() => lines.removeAt(i))),
          ]));
      }),
      ListTile(title: const Text('Invoice total', style: TextStyle(fontWeight: FontWeight.bold)),
        trailing: Text('Rs ${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold))),
    ])),
    DropdownButtonFormField<String>(value: paymentType, decoration: const InputDecoration(labelText: 'Payment status'),
      items: const [DropdownMenuItem(value: 'Cash', child: Text('Fully paid')), DropdownMenuItem(value: 'Credit', child: Text('Credit / partial payment'))],
      onChanged: (v) => setState(() => paymentType = v ?? 'Cash')),
    DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Payment method'),
      items: const [
        DropdownMenuItem(value: 'Cash', child: Text('Cash')),
        DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer')),
        DropdownMenuItem(value: 'Card', child: Text('Card')),
        DropdownMenuItem(value: 'JazzCash', child: Text('JazzCash')),
        DropdownMenuItem(value: 'EasyPaisa', child: Text('EasyPaisa')),
        DropdownMenuItem(value: 'Other', child: Text('Other')),
      ],
      onChanged: (v) => setState(() => paymentMethod = v ?? 'Cash')),
    if (paymentType == 'Credit') TextField(controller: received, keyboardType: TextInputType.number,
      decoration: const InputDecoration(labelText: 'Amount received (PKR)', helperText: 'Enter zero for full credit or a partial amount.')),
    const Text('Zero stock par bhi billing allowed hai.'),
    FilledButton(onPressed: save, child: const Text('Save sale invoice')),
    if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message)),
    if (savedInvoice != null) ...[
      FilledButton.tonalIcon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.printSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.print), label: const Text('Print latest invoice')),
      FilledButton.icon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.shareSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.picture_as_pdf), label: const Text('Share invoice PDF')),
    ],
  ]);
}

class CustomersPage extends StatefulWidget{
  final VoidCallback onChanged;const CustomersPage({required this.onChanged,super.key});
  @override State<CustomersPage> createState()=>_CustomersPageState();
}
class _CustomersPageState extends State<CustomersPage>{
 final name=TextEditingController();
 Future<void> add()async{if(name.text.trim().isEmpty)return;await StoreDb.instance.addCustomer(name.text.trim());name.clear();setState((){});widget.onChanged();}
 @override Widget build(BuildContext context)=>FutureBuilder(
  future:StoreDb.instance.rows('customers'),
  builder:(context,s)=>ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Customers & balances',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
   TextField(controller:name,decoration:const InputDecoration(labelText:'Customer name')),
   FilledButton(onPressed:add,child:const Text('Add customer')),
   if(s.hasData)...s.data!.map((x)=>Card(child:ListTile(title:Text('${x['name']}'),subtitle:Text('Outstanding: Rs ${x['balance']}'))))
  ]));
}

class PaymentsPage extends StatefulWidget{
 final VoidCallback onChanged;const PaymentsPage({required this.onChanged,super.key});
 @override State<PaymentsPage> createState()=>_PaymentsPageState();
}
class _PaymentsPageState extends State<PaymentsPage>{
 final customer=TextEditingController(),amount=TextEditingController(),note=TextEditingController();
 String method='Cash';String msg=''; Map<String,Object?>? savedPayment;
 Future<void> save()async{
  final a=double.tryParse(amount.text)??0;if(customer.text.trim().isEmpty||a<=0){setState(()=>msg='Customer aur valid amount enter karein.');return;}
  final party=customer.text.trim();
  final before=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final previousDue=before.isEmpty?0.0:((before.first['balance'] as num?)?.toDouble()??0.0);
  await StoreDb.instance.receivePayment(party,a,method,note.text.trim());
  final after=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final remainingDue=after.isEmpty?0.0:((after.first['balance'] as num?)?.toDouble()??0.0);
  final latest=await StoreDb.instance.db.query('payments',orderBy:'id DESC',limit:1);
  setState(() {
   msg='Payment receipt entry saved.';
   savedPayment=latest.isEmpty?null:{...latest.first,'previousDue':previousDue,'remainingDue':remainingDue};
  });
  widget.onChanged();
 }
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('Receive customer payment',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
  TextField(controller:customer,decoration:const InputDecoration(labelText:'Customer name')),
  TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount (PKR)')),
  DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Payment method'),items:const[
   DropdownMenuItem(value:'Cash',child:Text('Cash')),
   DropdownMenuItem(value:'Bank Transfer',child:Text('Bank Transfer')),
   DropdownMenuItem(value:'JazzCash',child:Text('JazzCash')),
   DropdownMenuItem(value:'Easypaisa',child:Text('Easypaisa')),
  ],onChanged:(v)=>setState(()=>method=v??'Cash')),
  TextField(controller:note,decoration:const InputDecoration(labelText:'Note')),
  FilledButton(onPressed:save,child:const Text('Save payment')),
  if(msg.isNotEmpty)Text(msg),
  if(savedPayment!=null)FilledButton.icon(onPressed:()async{await InvoicePrinter.sharePaymentReceipt(payment:savedPayment!);},icon:const Icon(Icons.picture_as_pdf),label:const Text('Share payment receipt PDF on WhatsApp')),
 ]);
}


class PrintSettingsPage extends StatefulWidget {
  const PrintSettingsPage({super.key});
  @override State<PrintSettingsPage> createState() => _PrintSettingsPageState();
}
class _PrintSettingsPageState extends State<PrintSettingsPage> {
  InvoicePrintProfile profile = const InvoicePrintProfile();
  final printer = TextEditingController(text: 'Default printer');
  bool loaded = false;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final p = await InvoicePrintProfile.load(); if (!mounted) return; setState(() { profile = p; printer.text = p.printerLabel; loaded = true; }); }
  @override void dispose() { printer.dispose(); super.dispose(); }
  Future<void> _loadNamedProfile(String label) async {
    final p = await InvoicePrintProfile.load(printerLabel: label.trim().isEmpty ? 'Default printer' : label.trim());
    if (mounted) setState(() => profile = p);
  }
  Future<void> _save() async { profile = profile.copyWith(printerLabel: printer.text.trim().isEmpty ? 'Default printer' : printer.text.trim()); await profile.save(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Print settings saved on this device.'))); }
  @override Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Invoice print settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Thermal aur A4 dono supported layouts. Print dabane par Android/Windows ka printer dialog khulega.'),
      DropdownButtonFormField<InvoicePaper>(value: profile.paper, decoration: const InputDecoration(labelText: 'Paper / layout'), items: InvoicePaper.values.map((p) => DropdownMenuItem(value: p, child: Text(InvoicePrinter.paperName(p)))).toList(), onChanged: (v) { if (v != null) setState(() => profile = profile.copyWith(paper: v)); }),
      TextField(controller: printer, onSubmitted: _loadNamedProfile, decoration: const InputDecoration(labelText: 'Printer profile name (label)', helperText: 'Naam enter karne par us profile ki saved settings load hongi.')),
      const SizedBox(height: 12),
      Text('Font size: ${profile.fontSize.toStringAsFixed(0)}'),
      Slider(min: 7, max: 14, divisions: 7, value: profile.fontSize, onChanged: (v) => setState(() => profile = profile.copyWith(fontSize: v))),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show shop logo'), value: profile.showLogo, onChanged: (v) => setState(() => profile = profile.copyWith(showLogo: v))),
      FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save print settings')),
      const SizedBox(height: 10),
      const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Current development limitation: invoice template abhi English-only hai aur current single-item sale record print hota hai. Urdu RTL, multi-line invoice, customer/shop duplicate copies, printer-specific auto-detection aur per-printer independent profiles aglay implementation steps mein hain.'))),
    ]);
  }
}
).firstMatch(line);
        if (match != null) { cells = [match.group(1)!.trim(), match.group(2) ?? '', match.group(3)!, match.group(4)!]; }
        else { final single = RegExp(r'^(.*?)\s+([0-9,]+(?:\.[0-9]+)?)
    final n = TextEditingController(text: '${item['name']}');
    final r = TextEditingController(text: '${item['rate']}');
    final st = TextEditingController(text: '${item['stock']}');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit item / stock adjustment'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'Item name')),
        TextField(controller: r, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
        TextField(controller: st, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Actual stock')),
        const SizedBox(height: 6),
        const Text('Stock change automatically history mein record hogi.'),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save changes')),
      ],
    ));
    if (ok == true) {
      final newRate = double.tryParse(r.text), newStock = double.tryParse(st.text);
      if (n.text.trim().isEmpty || newRate == null || newStock == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter valid item details.')));
      } else {
        try {
          await StoreDb.instance.updateItem(item['id'] as int, n.text.trim(), newRate, newStock);
          if (mounted) { setState(() {}); widget.onChanged(); }
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
        }
      }
    }
    n.dispose(); r.dispose(); st.dispose();
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: StoreDb.instance.rows('items'),
    builder: (context, snap) {
      final all = snap.data ?? [];
      final q = search.text.trim().toLowerCase();
      final visible = all.where((x) {
        final matches = '${x['name']}'.toLowerCase().contains(q) || '${x['code'] ?? ''}'.toLowerCase().contains(q);
        final qty = (x['stock'] as num?)?.toDouble() ?? 0;
        return matches && (filter == 'All' || (filter == 'Low stock' && qty > 0 && qty <= 5) || (filter == 'Out of stock' && qty <= 0));
      }).toList();
      return ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Inventory management', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Align(alignment: Alignment.centerLeft, child: Text('Add new item', style: TextStyle(fontWeight: FontWeight.bold))),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Item name / description')),
          TextField(controller: code, decoration: const InputDecoration(labelText: 'Item code / barcode (optional)', helperText: 'Blank chhor dein to app khud unique code banayegi.')),
          TextField(controller: rate, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
          TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening stock')),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('Add item'))),
        ]))),
        const SizedBox(height: 12),
        TextField(controller: search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search item by name')),
        const SizedBox(height: 8),
        SegmentedButton<String>(segments: const [
          ButtonSegment(value: 'All', label: Text('All')),
          ButtonSegment(value: 'Low stock', label: Text('Low')),
          ButtonSegment(value: 'Out of stock', label: Text('Out')),
        ], selected: {filter}, onSelectionChanged: (v) => setState(() => filter = v.first)),
        const SizedBox(height: 8),
        if (snap.connectionState != ConnectionState.done) const Center(child: CircularProgressIndicator())
        else if (snap.hasError) Text('Inventory load error: ${snap.error}')
        else if (visible.isEmpty) const Card(child: ListTile(title: Text('No matching items found.')))
        else ...visible.map((x) => Card(child: ListTile(
          leading: Icon(Icons.inventory_2_outlined,
            color: ((x['stock'] as num?)?.toDouble() ?? 0) <= 0 ? Colors.red : Colors.blue),
          title: Text('${x['name']}'),
          subtitle: Text('Code: ${x['code'] ?? '—'}  •  Rate: Rs ${x['rate']}  •  Stock: ${x['stock']}'),
          trailing: IconButton(tooltip: 'Edit item / stock', icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(x)),
          onTap: () => edit(x),
        ))),
      ]);
    },
  );
}

class SalePage extends StatefulWidget {
  final VoidCallback onChanged;
  const SalePage({required this.onChanged, super.key});
  @override State<SalePage> createState() => _SalePageState();
}
class _SalePageState extends State<SalePage> {
  final customer = TextEditingController(text: 'Walk-in Customer');
  final search = TextEditingController();
  final qty = TextEditingController(text: '0');
  final rate = TextEditingController(text: '0');
  final received = TextEditingController(text: '0');
  final qtyFocus = FocusNode();
  final rateFocus = FocusNode();
  final searchFocus = FocusNode();
  final List<Map<String, Object?>> lines = [];
  String message = '';
  String paymentType = 'Cash';
  String paymentMethod = 'Cash';
  String lastRateHint = '';
  Map<String, Object?>? savedInvoice;
  double get total => lines.fold<double>(0, (v, x) => v + (x['total'] as double));
  @override void dispose() {
    customer.dispose(); search.dispose(); qty.dispose(); rate.dispose(); received.dispose();
    qtyFocus.dispose(); rateFocus.dispose(); searchFocus.dispose(); super.dispose();
  }
  Future<void> loadLastPartyRate(String itemName) async {
    final party = customer.text.trim();
    if (party.isEmpty || itemName.trim().isEmpty) {
      if (mounted) setState(() => lastRateHint = '');
      return;
    }
    final rows = await StoreDb.instance.db.rawQuery('''
      SELECT il.rate, i.number, i.createdAt
      FROM invoice_lines il INNER JOIN invoices i ON i.id=il.invoiceId
      WHERE lower(i.customer)=? AND lower(il.item)=?
      ORDER BY i.id DESC LIMIT 1
    ''', [party.toLowerCase(), itemName.trim().toLowerCase()]);
    if (!mounted) return;
    if (rows.isEmpty) {
      setState(() => lastRateHint = 'Is customer ka is item ka previous rate record nahi mila.');
    } else {
      final row = rows.first;
      final date = DateFormat('dd MMM yyyy').format(
        DateTime.tryParse('${row['createdAt']}') ?? DateTime.now());
      setState(() => lastRateHint =
        'Customer last rate: Rs ${row['rate']}  •  ${row['number']}  •  $date');
    }
  }
  Future<void> addLine() async {
    final q = double.tryParse(qty.text) ?? 0, r = double.tryParse(rate.text) ?? 0;
    final entered = search.text.trim();
    if (entered.isEmpty || q <= 0 || r < 0) {
      setState(() => message = 'Item select/name, positive quantity aur valid rate enter karein.');
      return;
    }
    final matches = await StoreDb.instance.db.query('items',
      where: 'lower(name)=? OR upper(code)=?',
      whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
    final name = matches.isEmpty ? entered : (matches.first['name'] as String);
    final saleRate = r;
    final selectedId = matches.isEmpty ? null : matches.first['id'] as int;
    final index = lines.indexWhere((x) {
      final existingId = x['itemId'] as int?;
      if (selectedId != null || existingId != null) return selectedId != null && selectedId == existingId;
      return (x['item'] as String).toLowerCase() == name.toLowerCase();
    });
    setState(() {
      if (index >= 0) {
        final old = lines[index];
        final newQty = (old['qty'] as double) + q;
        lines[index] = {...old, 'qty': newQty, 'total': newQty * (old['rate'] as double)};
      } else {
        lines.add({'item': name, 'itemId': selectedId,
          'itemCode': matches.isEmpty ? null : matches.first['code'],
          'qty': q, 'rate': saleRate, 'total': q * saleRate});
      }
      search.clear(); qty.text = '0'; rate.text = '0'; message = '';
    });
    searchFocus.requestFocus();
  }
  Future<void> save() async {
    if (lines.isEmpty) { setState(() => message = 'Invoice mein kam az kam aik item add karein.'); return; }
    final rec = double.tryParse(received.text) ?? 0;
    try {
      final partyName = customer.text.trim().isEmpty ? 'Walk-in Customer' : customer.text.trim();
      final partyBefore = await StoreDb.instance.db.query('customers', columns: ['balance'],
        where: 'name=?', whereArgs: [partyName], limit: 1);
      final previousBalance = partyBefore.isEmpty ? 0.0 :
        ((partyBefore.first['balance'] as num?)?.toDouble() ?? 0.0);
      await StoreDb.instance.makeMultiSale(customer: customer.text, lines: lines, received: paymentType == 'Cash' ? total : rec, paymentMethod: paymentMethod);
      final latest = await StoreDb.instance.db.query('invoices', orderBy: 'id DESC', limit: 1);
      if (latest.isNotEmpty) {
        final invoice = Map<String, Object?>.from(latest.first);
        invoice['previousBalance'] = previousBalance;
        invoice['totalPayable'] = previousBalance + ((invoice['due'] as num?)?.toDouble() ?? 0.0);
        invoice['lines'] = await StoreDb.instance.db.query('invoice_lines',
          where: 'invoiceId=?', whereArgs: [invoice['id']], orderBy: 'item COLLATE NOCASE ASC');
        setState(() { savedInvoice = invoice; message = 'Invoice ${invoice['number']} saved successfully.'; });
      }
      widget.onChanged();
    } catch (e) { setState(() => message = 'Invoice save failed: $e'); }
  }
  @override Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Sale invoice', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    TextField(controller: customer, onChanged: (_) { if (search.text.trim().isNotEmpty) loadLastPartyRate(search.text.trim()); }, decoration: const InputDecoration(labelText: 'Customer / Party')),
    const SizedBox(height: 8),
    const Text('Add invoice item', style: TextStyle(fontWeight: FontWeight.bold)),
    RawAutocomplete<Map<String, Object?>>(
      textEditingController: search,
      focusNode: searchFocus,
      displayStringForOption: (item) => (item['name'] ?? '').toString(),
      optionsBuilder: (value) async {
        final query = value.text.trim();
        if (query.isEmpty) return const <Map<String, Object?>>[];
        return StoreDb.instance.db.query('items',
          where: 'lower(name) LIKE ? OR upper(code) LIKE ?',
          whereArgs: ['%${query.toLowerCase()}%', '%${query.toUpperCase()}%'],
          orderBy: 'name COLLATE NOCASE ASC', limit: 12);
      },
      onSelected: (item) {
        search.text = (item['name'] ?? '').toString();
        rate.text = '${item['rate'] ?? 0}';
        loadLastPartyRate((item['name'] ?? '').toString());
        qtyFocus.requestFocus();
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
        TextField(controller: controller, focusNode: focusNode,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) async {
            onFieldSubmitted();
            final entered = controller.text.trim();
            final found = await StoreDb.instance.db.query('items',
              where: 'lower(name)=? OR upper(code)=?',
              whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
            if (found.isNotEmpty) {
              controller.text = (found.first['name'] ?? '').toString();
              rate.text = '${found.first['rate'] ?? 0}';
            }
            qtyFocus.requestFocus();
          },
          decoration: const InputDecoration(labelText: 'Item name ya code / barcode enter karein',
            helperText: 'Naam ka hissa, exact item code ya barcode likhein; suggestion select karein.')),
      optionsViewBuilder: (context, onSelected, options) {
        final items = options.toList();
        return Align(alignment: Alignment.topLeft, child: Material(elevation: 6,
          child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.builder(padding: EdgeInsets.zero, shrinkWrap: true,
              itemCount: items.length, itemBuilder: (context, index) {
                final item = items[index];
                return ListTile(dense: true,
                  title: Text((item['name'] ?? '').toString()),
                  subtitle: Text('Code: ${item['code'] ?? '—'}  •  Rate: Rs ${item['rate'] ?? 0}'),
                  onTap: () => onSelected(item));
              }))));
      },
    ),
    if (lastRateHint.isNotEmpty)
      Padding(padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(lastRateHint, style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
    Row(children: [
      Expanded(child: TextField(controller: qty, focusNode: qtyFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next, onSubmitted: (_) => rateFocus.requestFocus(),
        decoration: const InputDecoration(labelText: 'Quantity'))),
      const SizedBox(width: 8),
      Expanded(child: TextField(controller: rate, focusNode: rateFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done, onSubmitted: (_) => addLine(),
        decoration: const InputDecoration(labelText: 'Rate (PKR)'))),
    ]),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: addLine, icon: const Icon(Icons.add), label: const Text('Add item to invoice')),
    const SizedBox(height: 10),
    Card(child: Column(children: [
      const ListTile(title: Text('Invoice items')),
      if (lines.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No items added yet.'))
      else ...List.generate(lines.length, (i) {
        final x = lines[i];
        return ListTile(title: Text('${x['item']}'),
          subtitle: Text('${x['qty']} × Rs ${x['rate']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Rs ${(x['total'] as double).toStringAsFixed(2)}'),
            IconButton(tooltip: 'Remove item', icon: const Icon(Icons.close), onPressed: () => setState(() => lines.removeAt(i))),
          ]));
      }),
      ListTile(title: const Text('Invoice total', style: TextStyle(fontWeight: FontWeight.bold)),
        trailing: Text('Rs ${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold))),
    ])),
    DropdownButtonFormField<String>(value: paymentType, decoration: const InputDecoration(labelText: 'Payment status'),
      items: const [DropdownMenuItem(value: 'Cash', child: Text('Fully paid')), DropdownMenuItem(value: 'Credit', child: Text('Credit / partial payment'))],
      onChanged: (v) => setState(() => paymentType = v ?? 'Cash')),
    DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Payment method'),
      items: const [
        DropdownMenuItem(value: 'Cash', child: Text('Cash')),
        DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer')),
        DropdownMenuItem(value: 'Card', child: Text('Card')),
        DropdownMenuItem(value: 'JazzCash', child: Text('JazzCash')),
        DropdownMenuItem(value: 'EasyPaisa', child: Text('EasyPaisa')),
        DropdownMenuItem(value: 'Other', child: Text('Other')),
      ],
      onChanged: (v) => setState(() => paymentMethod = v ?? 'Cash')),
    if (paymentType == 'Credit') TextField(controller: received, keyboardType: TextInputType.number,
      decoration: const InputDecoration(labelText: 'Amount received (PKR)', helperText: 'Enter zero for full credit or a partial amount.')),
    const Text('Zero stock par bhi billing allowed hai.'),
    FilledButton(onPressed: save, child: const Text('Save sale invoice')),
    if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message)),
    if (savedInvoice != null) ...[
      FilledButton.tonalIcon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.printSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.print), label: const Text('Print latest invoice')),
      FilledButton.icon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.shareSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.picture_as_pdf), label: const Text('Share invoice PDF')),
    ],
  ]);
}

class CustomersPage extends StatefulWidget{
  final VoidCallback onChanged;const CustomersPage({required this.onChanged,super.key});
  @override State<CustomersPage> createState()=>_CustomersPageState();
}
class _CustomersPageState extends State<CustomersPage>{
 final name=TextEditingController();
 Future<void> add()async{if(name.text.trim().isEmpty)return;await StoreDb.instance.addCustomer(name.text.trim());name.clear();setState((){});widget.onChanged();}
 @override Widget build(BuildContext context)=>FutureBuilder(
  future:StoreDb.instance.rows('customers'),
  builder:(context,s)=>ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Customers & balances',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
   TextField(controller:name,decoration:const InputDecoration(labelText:'Customer name')),
   FilledButton(onPressed:add,child:const Text('Add customer')),
   if(s.hasData)...s.data!.map((x)=>Card(child:ListTile(title:Text('${x['name']}'),subtitle:Text('Outstanding: Rs ${x['balance']}'))))
  ]));
}

class PaymentsPage extends StatefulWidget{
 final VoidCallback onChanged;const PaymentsPage({required this.onChanged,super.key});
 @override State<PaymentsPage> createState()=>_PaymentsPageState();
}
class _PaymentsPageState extends State<PaymentsPage>{
 final customer=TextEditingController(),amount=TextEditingController(),note=TextEditingController();
 String method='Cash';String msg=''; Map<String,Object?>? savedPayment;
 Future<void> save()async{
  final a=double.tryParse(amount.text)??0;if(customer.text.trim().isEmpty||a<=0){setState(()=>msg='Customer aur valid amount enter karein.');return;}
  final party=customer.text.trim();
  final before=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final previousDue=before.isEmpty?0.0:((before.first['balance'] as num?)?.toDouble()??0.0);
  await StoreDb.instance.receivePayment(party,a,method,note.text.trim());
  final after=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final remainingDue=after.isEmpty?0.0:((after.first['balance'] as num?)?.toDouble()??0.0);
  final latest=await StoreDb.instance.db.query('payments',orderBy:'id DESC',limit:1);
  setState(() {
   msg='Payment receipt entry saved.';
   savedPayment=latest.isEmpty?null:{...latest.first,'previousDue':previousDue,'remainingDue':remainingDue};
  });
  widget.onChanged();
 }
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('Receive customer payment',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
  TextField(controller:customer,decoration:const InputDecoration(labelText:'Customer name')),
  TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount (PKR)')),
  DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Payment method'),items:const[
   DropdownMenuItem(value:'Cash',child:Text('Cash')),
   DropdownMenuItem(value:'Bank Transfer',child:Text('Bank Transfer')),
   DropdownMenuItem(value:'JazzCash',child:Text('JazzCash')),
   DropdownMenuItem(value:'Easypaisa',child:Text('Easypaisa')),
  ],onChanged:(v)=>setState(()=>method=v??'Cash')),
  TextField(controller:note,decoration:const InputDecoration(labelText:'Note')),
  FilledButton(onPressed:save,child:const Text('Save payment')),
  if(msg.isNotEmpty)Text(msg),
  if(savedPayment!=null)FilledButton.icon(onPressed:()async{await InvoicePrinter.sharePaymentReceipt(payment:savedPayment!);},icon:const Icon(Icons.picture_as_pdf),label:const Text('Share payment receipt PDF on WhatsApp')),
 ]);
}


class PrintSettingsPage extends StatefulWidget {
  const PrintSettingsPage({super.key});
  @override State<PrintSettingsPage> createState() => _PrintSettingsPageState();
}
class _PrintSettingsPageState extends State<PrintSettingsPage> {
  InvoicePrintProfile profile = const InvoicePrintProfile();
  final printer = TextEditingController(text: 'Default printer');
  bool loaded = false;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final p = await InvoicePrintProfile.load(); if (!mounted) return; setState(() { profile = p; printer.text = p.printerLabel; loaded = true; }); }
  @override void dispose() { printer.dispose(); super.dispose(); }
  Future<void> _loadNamedProfile(String label) async {
    final p = await InvoicePrintProfile.load(printerLabel: label.trim().isEmpty ? 'Default printer' : label.trim());
    if (mounted) setState(() => profile = p);
  }
  Future<void> _save() async { profile = profile.copyWith(printerLabel: printer.text.trim().isEmpty ? 'Default printer' : printer.text.trim()); await profile.save(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Print settings saved on this device.'))); }
  @override Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Invoice print settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Thermal aur A4 dono supported layouts. Print dabane par Android/Windows ka printer dialog khulega.'),
      DropdownButtonFormField<InvoicePaper>(value: profile.paper, decoration: const InputDecoration(labelText: 'Paper / layout'), items: InvoicePaper.values.map((p) => DropdownMenuItem(value: p, child: Text(InvoicePrinter.paperName(p)))).toList(), onChanged: (v) { if (v != null) setState(() => profile = profile.copyWith(paper: v)); }),
      TextField(controller: printer, onSubmitted: _loadNamedProfile, decoration: const InputDecoration(labelText: 'Printer profile name (label)', helperText: 'Naam enter karne par us profile ki saved settings load hongi.')),
      const SizedBox(height: 12),
      Text('Font size: ${profile.fontSize.toStringAsFixed(0)}'),
      Slider(min: 7, max: 14, divisions: 7, value: profile.fontSize, onChanged: (v) => setState(() => profile = profile.copyWith(fontSize: v))),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show shop logo'), value: profile.showLogo, onChanged: (v) => setState(() => profile = profile.copyWith(showLogo: v))),
      FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save print settings')),
      const SizedBox(height: 10),
      const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Current development limitation: invoice template abhi English-only hai aur current single-item sale record print hota hai. Urdu RTL, multi-line invoice, customer/shop duplicate copies, printer-specific auto-detection aur per-printer independent profiles aglay implementation steps mein hain.'))),
    ]);
  }
}
).firstMatch(line); if (single == null) continue; cells = [single.group(1)!.trim(), single.group(2)!]; }
      }
      if (cells.length < 2) continue;
      final header = cells.map((e) => e.toLowerCase()).toList();
      if (header.any((e) => ['item','item name','product','description'].contains(e))) continue;
      String clean(String v) => v.replaceAll(',', '').replaceAll('Rs.', '').replaceAll('Rs', '').trim();
      final itemName = cells[0].trim();
      String code = '', rateText = '', stockText = '0';
      if (cells.length >= 4) { code = cells[1].trim(); rateText = clean(cells[2]); stockText = clean(cells[3]); }
      else if (cells.length == 3) { code = cells[1].trim(); rateText = clean(cells[2]); }
      else { rateText = clean(cells[1]); }
      final parsedRate = double.tryParse(rateText);
      final parsedStock = double.tryParse(stockText) ?? 0;
      if (itemName.isEmpty || parsedRate == null || parsedRate < 0 || !parsedRate.isFinite || !parsedStock.isFinite) continue;
      result.add({'name': itemName, 'code': code, 'rate': parsedRate, 'stock': parsedStock});
    }
    return result;
  }

  Future<void> importPdf() async {
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
      if (picked == null || picked.files.isEmpty) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null) throw Exception('PDF file read nahi ho saki.');
      final document = PdfDocument(inputBytes: bytes);
      final extracted = PdfTextExtractor(document).extractText();
      document.dispose();
      final parsed = _parsePdfItemRows(extracted);
      if (!mounted) return;
      if (parsed.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PDF se item list read nahi hui. Text-based PDF aur Name | Code | Rate | Stock format use karein; scanned PDF ke liye OCR chahiye.'))); return; }
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text('PDF import preview (${parsed.length} items)'),
        content: SizedBox(width: 560, height: 360, child: Column(children: [
          const Text('Save se pehle items aur rates check karein. Existing codes/names duplicate hon to skip honge.'),
          const SizedBox(height: 8),
          Expanded(child: ListView.builder(itemCount: parsed.length, itemBuilder: (_, i) {
            final item = parsed[i];
            return ListTile(dense: true, title: Text('${item['name']}'),
              subtitle: Text('Code: ${item['code'].toString().isEmpty ? 'Auto' : item['code']}  •  Stock: ${item['stock']}'),
              trailing: Text('Rs ${item['rate']}'));
          })),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Import items'))],
      ));
      if (accepted != true) return;
      var added = 0, skipped = 0;
      for (final item in parsed) {
        try {
          final itemName = item['name'] as String;
          final itemCode = (item['code'] as String).trim();
          final sameName = await StoreDb.instance.db.query('items', where: 'lower(name)=?', whereArgs: [itemName.toLowerCase()], limit: 1);
          final sameCode = itemCode.isEmpty ? <Map<String, Object?>>[] : await StoreDb.instance.db.query('items', where: 'upper(code)=?', whereArgs: [itemCode.toUpperCase()], limit: 1);
          if (sameName.isNotEmpty || sameCode.isNotEmpty) { skipped++; continue; }
          await StoreDb.instance.addItem(itemName, item['rate'] as double, item['stock'] as double, code: itemCode);
          added++;
        } catch (_) { skipped++; }
      }
      if (!mounted) return;
      setState(() {}); widget.onChanged();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('PDF import complete: $added added, $skipped skipped.')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('PDF import failed: $e'))); }
  }
  Future<void> edit(Map<String, Object?> item) async {
    final n = TextEditingController(text: '${item['name']}');
    final r = TextEditingController(text: '${item['rate']}');
    final st = TextEditingController(text: '${item['stock']}');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Edit item / stock adjustment'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: n, decoration: const InputDecoration(labelText: 'Item name')),
        TextField(controller: r, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
        TextField(controller: st, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Actual stock')),
        const SizedBox(height: 6),
        const Text('Stock change automatically history mein record hogi.'),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save changes')),
      ],
    ));
    if (ok == true) {
      final newRate = double.tryParse(r.text), newStock = double.tryParse(st.text);
      if (n.text.trim().isEmpty || newRate == null || newStock == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter valid item details.')));
      } else {
        try {
          await StoreDb.instance.updateItem(item['id'] as int, n.text.trim(), newRate, newStock);
          if (mounted) { setState(() {}); widget.onChanged(); }
        } catch (e) {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
        }
      }
    }
    n.dispose(); r.dispose(); st.dispose();
  }

  @override Widget build(BuildContext context) => FutureBuilder<List<Map<String, Object?>>>(
    future: StoreDb.instance.rows('items'),
    builder: (context, snap) {
      final all = snap.data ?? [];
      final q = search.text.trim().toLowerCase();
      final visible = all.where((x) {
        final matches = '${x['name']}'.toLowerCase().contains(q) || '${x['code'] ?? ''}'.toLowerCase().contains(q);
        final qty = (x['stock'] as num?)?.toDouble() ?? 0;
        return matches && (filter == 'All' || (filter == 'Low stock' && qty > 0 && qty <= 5) || (filter == 'Out of stock' && qty <= 0));
      }).toList();
      return ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Inventory management', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const Align(alignment: Alignment.centerLeft, child: Text('Add new item', style: TextStyle(fontWeight: FontWeight.bold))),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Item name / description')),
          TextField(controller: code, decoration: const InputDecoration(labelText: 'Item code / barcode (optional)', helperText: 'Blank chhor dein to app khud unique code banayegi.')),
          TextField(controller: rate, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Selling rate (PKR)')),
          TextField(controller: stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Opening stock')),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: add, icon: const Icon(Icons.add), label: const Text('Add item'))),
        ]))),
        const SizedBox(height: 12),
        TextField(controller: search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search item by name')),
        const SizedBox(height: 8),
        SegmentedButton<String>(segments: const [
          ButtonSegment(value: 'All', label: Text('All')),
          ButtonSegment(value: 'Low stock', label: Text('Low')),
          ButtonSegment(value: 'Out of stock', label: Text('Out')),
        ], selected: {filter}, onSelectionChanged: (v) => setState(() => filter = v.first)),
        const SizedBox(height: 8),
        if (snap.connectionState != ConnectionState.done) const Center(child: CircularProgressIndicator())
        else if (snap.hasError) Text('Inventory load error: ${snap.error}')
        else if (visible.isEmpty) const Card(child: ListTile(title: Text('No matching items found.')))
        else ...visible.map((x) => Card(child: ListTile(
          leading: Icon(Icons.inventory_2_outlined,
            color: ((x['stock'] as num?)?.toDouble() ?? 0) <= 0 ? Colors.red : Colors.blue),
          title: Text('${x['name']}'),
          subtitle: Text('Code: ${x['code'] ?? '—'}  •  Rate: Rs ${x['rate']}  •  Stock: ${x['stock']}'),
          trailing: IconButton(tooltip: 'Edit item / stock', icon: const Icon(Icons.edit_outlined),
            onPressed: () => edit(x)),
          onTap: () => edit(x),
        ))),
      ]);
    },
  );
}

class SalePage extends StatefulWidget {
  final VoidCallback onChanged;
  const SalePage({required this.onChanged, super.key});
  @override State<SalePage> createState() => _SalePageState();
}
class _SalePageState extends State<SalePage> {
  final customer = TextEditingController(text: 'Walk-in Customer');
  final search = TextEditingController();
  final qty = TextEditingController(text: '0');
  final rate = TextEditingController(text: '0');
  final received = TextEditingController(text: '0');
  final qtyFocus = FocusNode();
  final rateFocus = FocusNode();
  final searchFocus = FocusNode();
  final List<Map<String, Object?>> lines = [];
  String message = '';
  String paymentType = 'Cash';
  String paymentMethod = 'Cash';
  String lastRateHint = '';
  Map<String, Object?>? savedInvoice;
  double get total => lines.fold<double>(0, (v, x) => v + (x['total'] as double));
  @override void dispose() {
    customer.dispose(); search.dispose(); qty.dispose(); rate.dispose(); received.dispose();
    qtyFocus.dispose(); rateFocus.dispose(); searchFocus.dispose(); super.dispose();
  }
  Future<void> loadLastPartyRate(String itemName) async {
    final party = customer.text.trim();
    if (party.isEmpty || itemName.trim().isEmpty) {
      if (mounted) setState(() => lastRateHint = '');
      return;
    }
    final rows = await StoreDb.instance.db.rawQuery('''
      SELECT il.rate, i.number, i.createdAt
      FROM invoice_lines il INNER JOIN invoices i ON i.id=il.invoiceId
      WHERE lower(i.customer)=? AND lower(il.item)=?
      ORDER BY i.id DESC LIMIT 1
    ''', [party.toLowerCase(), itemName.trim().toLowerCase()]);
    if (!mounted) return;
    if (rows.isEmpty) {
      setState(() => lastRateHint = 'Is customer ka is item ka previous rate record nahi mila.');
    } else {
      final row = rows.first;
      final date = DateFormat('dd MMM yyyy').format(
        DateTime.tryParse('${row['createdAt']}') ?? DateTime.now());
      setState(() => lastRateHint =
        'Customer last rate: Rs ${row['rate']}  •  ${row['number']}  •  $date');
    }
  }
  Future<void> addLine() async {
    final q = double.tryParse(qty.text) ?? 0, r = double.tryParse(rate.text) ?? 0;
    final entered = search.text.trim();
    if (entered.isEmpty || q <= 0 || r < 0) {
      setState(() => message = 'Item select/name, positive quantity aur valid rate enter karein.');
      return;
    }
    final matches = await StoreDb.instance.db.query('items',
      where: 'lower(name)=? OR upper(code)=?',
      whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
    final name = matches.isEmpty ? entered : (matches.first['name'] as String);
    final saleRate = r;
    final selectedId = matches.isEmpty ? null : matches.first['id'] as int;
    final index = lines.indexWhere((x) {
      final existingId = x['itemId'] as int?;
      if (selectedId != null || existingId != null) return selectedId != null && selectedId == existingId;
      return (x['item'] as String).toLowerCase() == name.toLowerCase();
    });
    setState(() {
      if (index >= 0) {
        final old = lines[index];
        final newQty = (old['qty'] as double) + q;
        lines[index] = {...old, 'qty': newQty, 'total': newQty * (old['rate'] as double)};
      } else {
        lines.add({'item': name, 'itemId': selectedId,
          'itemCode': matches.isEmpty ? null : matches.first['code'],
          'qty': q, 'rate': saleRate, 'total': q * saleRate});
      }
      search.clear(); qty.text = '0'; rate.text = '0'; message = '';
    });
    searchFocus.requestFocus();
  }
  Future<void> save() async {
    if (lines.isEmpty) { setState(() => message = 'Invoice mein kam az kam aik item add karein.'); return; }
    final rec = double.tryParse(received.text) ?? 0;
    try {
      final partyName = customer.text.trim().isEmpty ? 'Walk-in Customer' : customer.text.trim();
      final partyBefore = await StoreDb.instance.db.query('customers', columns: ['balance'],
        where: 'name=?', whereArgs: [partyName], limit: 1);
      final previousBalance = partyBefore.isEmpty ? 0.0 :
        ((partyBefore.first['balance'] as num?)?.toDouble() ?? 0.0);
      await StoreDb.instance.makeMultiSale(customer: customer.text, lines: lines, received: paymentType == 'Cash' ? total : rec, paymentMethod: paymentMethod);
      final latest = await StoreDb.instance.db.query('invoices', orderBy: 'id DESC', limit: 1);
      if (latest.isNotEmpty) {
        final invoice = Map<String, Object?>.from(latest.first);
        invoice['previousBalance'] = previousBalance;
        invoice['totalPayable'] = previousBalance + ((invoice['due'] as num?)?.toDouble() ?? 0.0);
        invoice['lines'] = await StoreDb.instance.db.query('invoice_lines',
          where: 'invoiceId=?', whereArgs: [invoice['id']], orderBy: 'item COLLATE NOCASE ASC');
        setState(() { savedInvoice = invoice; message = 'Invoice ${invoice['number']} saved successfully.'; });
      }
      widget.onChanged();
    } catch (e) { setState(() => message = 'Invoice save failed: $e'); }
  }
  @override Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: [
    const Text('Sale invoice', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
    TextField(controller: customer, onChanged: (_) { if (search.text.trim().isNotEmpty) loadLastPartyRate(search.text.trim()); }, decoration: const InputDecoration(labelText: 'Customer / Party')),
    const SizedBox(height: 8),
    const Text('Add invoice item', style: TextStyle(fontWeight: FontWeight.bold)),
    RawAutocomplete<Map<String, Object?>>(
      textEditingController: search,
      focusNode: searchFocus,
      displayStringForOption: (item) => (item['name'] ?? '').toString(),
      optionsBuilder: (value) async {
        final query = value.text.trim();
        if (query.isEmpty) return const <Map<String, Object?>>[];
        return StoreDb.instance.db.query('items',
          where: 'lower(name) LIKE ? OR upper(code) LIKE ?',
          whereArgs: ['%${query.toLowerCase()}%', '%${query.toUpperCase()}%'],
          orderBy: 'name COLLATE NOCASE ASC', limit: 12);
      },
      onSelected: (item) {
        search.text = (item['name'] ?? '').toString();
        rate.text = '${item['rate'] ?? 0}';
        loadLastPartyRate((item['name'] ?? '').toString());
        qtyFocus.requestFocus();
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
        TextField(controller: controller, focusNode: focusNode,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) async {
            onFieldSubmitted();
            final entered = controller.text.trim();
            final found = await StoreDb.instance.db.query('items',
              where: 'lower(name)=? OR upper(code)=?',
              whereArgs: [entered.toLowerCase(), entered.toUpperCase()], limit: 1);
            if (found.isNotEmpty) {
              controller.text = (found.first['name'] ?? '').toString();
              rate.text = '${found.first['rate'] ?? 0}';
            }
            qtyFocus.requestFocus();
          },
          decoration: const InputDecoration(labelText: 'Item name ya code / barcode enter karein',
            helperText: 'Naam ka hissa, exact item code ya barcode likhein; suggestion select karein.')),
      optionsViewBuilder: (context, onSelected, options) {
        final items = options.toList();
        return Align(alignment: Alignment.topLeft, child: Material(elevation: 6,
          child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.builder(padding: EdgeInsets.zero, shrinkWrap: true,
              itemCount: items.length, itemBuilder: (context, index) {
                final item = items[index];
                return ListTile(dense: true,
                  title: Text((item['name'] ?? '').toString()),
                  subtitle: Text('Code: ${item['code'] ?? '—'}  •  Rate: Rs ${item['rate'] ?? 0}'),
                  onTap: () => onSelected(item));
              }))));
      },
    ),
    if (lastRateHint.isNotEmpty)
      Padding(padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(lastRateHint, style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
    Row(children: [
      Expanded(child: TextField(controller: qty, focusNode: qtyFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next, onSubmitted: (_) => rateFocus.requestFocus(),
        decoration: const InputDecoration(labelText: 'Quantity'))),
      const SizedBox(width: 8),
      Expanded(child: TextField(controller: rate, focusNode: rateFocus, keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done, onSubmitted: (_) => addLine(),
        decoration: const InputDecoration(labelText: 'Rate (PKR)'))),
    ]),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: addLine, icon: const Icon(Icons.add), label: const Text('Add item to invoice')),
    const SizedBox(height: 10),
    Card(child: Column(children: [
      const ListTile(title: Text('Invoice items')),
      if (lines.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No items added yet.'))
      else ...List.generate(lines.length, (i) {
        final x = lines[i];
        return ListTile(title: Text('${x['item']}'),
          subtitle: Text('${x['qty']} × Rs ${x['rate']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('Rs ${(x['total'] as double).toStringAsFixed(2)}'),
            IconButton(tooltip: 'Remove item', icon: const Icon(Icons.close), onPressed: () => setState(() => lines.removeAt(i))),
          ]));
      }),
      ListTile(title: const Text('Invoice total', style: TextStyle(fontWeight: FontWeight.bold)),
        trailing: Text('Rs ${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold))),
    ])),
    DropdownButtonFormField<String>(value: paymentType, decoration: const InputDecoration(labelText: 'Payment status'),
      items: const [DropdownMenuItem(value: 'Cash', child: Text('Fully paid')), DropdownMenuItem(value: 'Credit', child: Text('Credit / partial payment'))],
      onChanged: (v) => setState(() => paymentType = v ?? 'Cash')),
    DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Payment method'),
      items: const [
        DropdownMenuItem(value: 'Cash', child: Text('Cash')),
        DropdownMenuItem(value: 'Bank Transfer', child: Text('Bank Transfer')),
        DropdownMenuItem(value: 'Card', child: Text('Card')),
        DropdownMenuItem(value: 'JazzCash', child: Text('JazzCash')),
        DropdownMenuItem(value: 'EasyPaisa', child: Text('EasyPaisa')),
        DropdownMenuItem(value: 'Other', child: Text('Other')),
      ],
      onChanged: (v) => setState(() => paymentMethod = v ?? 'Cash')),
    if (paymentType == 'Credit') TextField(controller: received, keyboardType: TextInputType.number,
      decoration: const InputDecoration(labelText: 'Amount received (PKR)', helperText: 'Enter zero for full credit or a partial amount.')),
    const Text('Zero stock par bhi billing allowed hai.'),
    FilledButton(onPressed: save, child: const Text('Save sale invoice')),
    if (message.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(message)),
    if (savedInvoice != null) ...[
      FilledButton.tonalIcon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.printSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.print), label: const Text('Print latest invoice')),
      FilledButton.icon(onPressed: () async {
        final profile = await InvoicePrintProfile.load();
        await InvoicePrinter.shareSale(invoice: savedInvoice!, profile: profile);
      }, icon: const Icon(Icons.picture_as_pdf), label: const Text('Share invoice PDF')),
    ],
  ]);
}

class CustomersPage extends StatefulWidget{
  final VoidCallback onChanged;const CustomersPage({required this.onChanged,super.key});
  @override State<CustomersPage> createState()=>_CustomersPageState();
}
class _CustomersPageState extends State<CustomersPage>{
 final name=TextEditingController();
 Future<void> add()async{if(name.text.trim().isEmpty)return;await StoreDb.instance.addCustomer(name.text.trim());name.clear();setState((){});widget.onChanged();}
 @override Widget build(BuildContext context)=>FutureBuilder(
  future:StoreDb.instance.rows('customers'),
  builder:(context,s)=>ListView(padding:const EdgeInsets.all(16),children:[
   const Text('Customers & balances',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
   TextField(controller:name,decoration:const InputDecoration(labelText:'Customer name')),
   FilledButton(onPressed:add,child:const Text('Add customer')),
   if(s.hasData)...s.data!.map((x)=>Card(child:ListTile(title:Text('${x['name']}'),subtitle:Text('Outstanding: Rs ${x['balance']}'))))
  ]));
}

class PaymentsPage extends StatefulWidget{
 final VoidCallback onChanged;const PaymentsPage({required this.onChanged,super.key});
 @override State<PaymentsPage> createState()=>_PaymentsPageState();
}
class _PaymentsPageState extends State<PaymentsPage>{
 final customer=TextEditingController(),amount=TextEditingController(),note=TextEditingController();
 String method='Cash';String msg=''; Map<String,Object?>? savedPayment;
 Future<void> save()async{
  final a=double.tryParse(amount.text)??0;if(customer.text.trim().isEmpty||a<=0){setState(()=>msg='Customer aur valid amount enter karein.');return;}
  final party=customer.text.trim();
  final before=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final previousDue=before.isEmpty?0.0:((before.first['balance'] as num?)?.toDouble()??0.0);
  await StoreDb.instance.receivePayment(party,a,method,note.text.trim());
  final after=await StoreDb.instance.db.query('customers',columns:['balance'],where:'name=?',whereArgs:[party],limit:1);
  final remainingDue=after.isEmpty?0.0:((after.first['balance'] as num?)?.toDouble()??0.0);
  final latest=await StoreDb.instance.db.query('payments',orderBy:'id DESC',limit:1);
  setState(() {
   msg='Payment receipt entry saved.';
   savedPayment=latest.isEmpty?null:{...latest.first,'previousDue':previousDue,'remainingDue':remainingDue};
  });
  widget.onChanged();
 }
 @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.all(16),children:[
  const Text('Receive customer payment',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
  TextField(controller:customer,decoration:const InputDecoration(labelText:'Customer name')),
  TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Amount (PKR)')),
  DropdownButtonFormField<String>(value:method,decoration:const InputDecoration(labelText:'Payment method'),items:const[
   DropdownMenuItem(value:'Cash',child:Text('Cash')),
   DropdownMenuItem(value:'Bank Transfer',child:Text('Bank Transfer')),
   DropdownMenuItem(value:'JazzCash',child:Text('JazzCash')),
   DropdownMenuItem(value:'Easypaisa',child:Text('Easypaisa')),
  ],onChanged:(v)=>setState(()=>method=v??'Cash')),
  TextField(controller:note,decoration:const InputDecoration(labelText:'Note')),
  FilledButton(onPressed:save,child:const Text('Save payment')),
  if(msg.isNotEmpty)Text(msg),
  if(savedPayment!=null)FilledButton.icon(onPressed:()async{await InvoicePrinter.sharePaymentReceipt(payment:savedPayment!);},icon:const Icon(Icons.picture_as_pdf),label:const Text('Share payment receipt PDF on WhatsApp')),
 ]);
}


class PrintSettingsPage extends StatefulWidget {
  const PrintSettingsPage({super.key});
  @override State<PrintSettingsPage> createState() => _PrintSettingsPageState();
}
class _PrintSettingsPageState extends State<PrintSettingsPage> {
  InvoicePrintProfile profile = const InvoicePrintProfile();
  final printer = TextEditingController(text: 'Default printer');
  bool loaded = false;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { final p = await InvoicePrintProfile.load(); if (!mounted) return; setState(() { profile = p; printer.text = p.printerLabel; loaded = true; }); }
  @override void dispose() { printer.dispose(); super.dispose(); }
  Future<void> _loadNamedProfile(String label) async {
    final p = await InvoicePrintProfile.load(printerLabel: label.trim().isEmpty ? 'Default printer' : label.trim());
    if (mounted) setState(() => profile = p);
  }
  Future<void> _save() async { profile = profile.copyWith(printerLabel: printer.text.trim().isEmpty ? 'Default printer' : printer.text.trim()); await profile.save(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Print settings saved on this device.'))); }
  @override Widget build(BuildContext context) {
    if (!loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Invoice print settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Thermal aur A4 dono supported layouts. Print dabane par Android/Windows ka printer dialog khulega.'),
      DropdownButtonFormField<InvoicePaper>(value: profile.paper, decoration: const InputDecoration(labelText: 'Paper / layout'), items: InvoicePaper.values.map((p) => DropdownMenuItem(value: p, child: Text(InvoicePrinter.paperName(p)))).toList(), onChanged: (v) { if (v != null) setState(() => profile = profile.copyWith(paper: v)); }),
      TextField(controller: printer, onSubmitted: _loadNamedProfile, decoration: const InputDecoration(labelText: 'Printer profile name (label)', helperText: 'Naam enter karne par us profile ki saved settings load hongi.')),
      const SizedBox(height: 12),
      Text('Font size: ${profile.fontSize.toStringAsFixed(0)}'),
      Slider(min: 7, max: 14, divisions: 7, value: profile.fontSize, onChanged: (v) => setState(() => profile = profile.copyWith(fontSize: v))),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Show shop logo'), value: profile.showLogo, onChanged: (v) => setState(() => profile = profile.copyWith(showLogo: v))),
      FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save print settings')),
      const SizedBox(height: 10),
      const Card(child: Padding(padding: EdgeInsets.all(12), child: Text('Current development limitation: invoice template abhi English-only hai aur current single-item sale record print hota hai. Urdu RTL, multi-line invoice, customer/shop duplicate copies, printer-specific auto-detection aur per-printer independent profiles aglay implementation steps mein hain.'))),
    ]);
  }
}
