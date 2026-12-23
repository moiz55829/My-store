
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'lib/data/advanced_schema.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await StoreDb.instance.init();
  await AdvancedSchema.install(StoreDb.instance.db);
  runApp(const MyStoreApp());
}

// DATABASE
class StoreDb {
  StoreDb._();

  static final instance = StoreDb._();
  late Database db;

  Future<void> init() async {
    final path = p.join(
      await getDatabasesPath(),
      'my_store_project1.db',
    );

    db = await openDatabase(
      path,
      version: 1,
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE items(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            rate REAL NOT NULL DEFAULT 0,
            stock REAL NOT NULL DEFAULT 0
          )
        ''');

        await d.execute('''
          CREATE TABLE customers(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE,
            balance REAL NOT NULL DEFAULT 0
          )
        ''');

        await d.execute('''
          CREATE TABLE invoices(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            number TEXT NOT NULL,
            customer TEXT NOT NULL,
            item TEXT NOT NULL,
            qty REAL NOT NULL,
            rate REAL NOT NULL,
            total REAL NOT NULL,
            paid REAL NOT NULL,
            due REAL NOT NULL,
            paymentType TEXT NOT NULL,
            createdAt TEXT NOT NULL
          )
        ''');

        await d.execute('''
          CREATE TABLE payments(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            customer TEXT NOT NULL,
            amount REAL NOT NULL,
            method TEXT NOT NULL,
            note TEXT,
            createdAt TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<List<Map<String, Object?>>> rows(String table) {
    return db.query(table, orderBy: 'id DESC');
  }

  Future<void> addItem(
    String name,
    double rate,
    double stock,
  ) async {
    await db.insert('items', {
      'name': name,
      'rate': rate,
      'stock': stock,
    });
  }

  Future<void> addCustomer(String name) async {
    await db.insert(
      'customers',
      {'name': name, 'balance': 0},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> makeSale({
    required String customer,
    required String item,
    required double qty,
    required double rate,
    required String paymentType,
    required double received,
  }) async {
    final total = qty * rate;
    final paid = paymentType == 'Cash'
        ? total
        : received.clamp(0.0, total).toDouble();

    final due = total - paid;

    await db.transaction((txn) async {
      final count = Sqflite.firstIntValue(
            await txn.rawQuery('SELECT COUNT(*) FROM invoices'),
          ) ??
          0;

      final number = 'MS-${(count + 1).toString().padLeft(5, '0')}';

      await txn.insert('invoices', {
        'number': number,
        'customer': customer,
        'item': item,
        'qty': qty,
        'rate': rate,
        'total': total,
        'paid': paid,
        'due': due,
        'paymentType': paymentType,
        'createdAt': DateTime.now().toIso8601String(),
      });

      // Zero ya kam stock par bhi billing allowed hai.
      final found = await txn.query(
        'items',
        where: 'lower(name)=?',
        whereArgs: [item.toLowerCase()],
        limit: 1,
      );

      if (found.isNotEmpty) {
        final old = (found.first['stock'] as num).toDouble();

        await txn.update(
          'items',
          {'stock': old - qty},
          where: 'id=?',
          whereArgs: [found.first['id']],
        );
      }

      if (due > 0) {
        final c = await txn.query(
          'customers',
          where: 'name=?',
          whereArgs: [customer],
          limit: 1,
        );

        if (c.isEmpty) {
          await txn.insert('customers', {
            'name': customer,
            'balance': due,
          });
        } else {
          final old = (c.first['balance'] as num).toDouble();

          await txn.update(
            'customers',
            {'balance': old + due},
            where: 'id=?',
            whereArgs: [c.first['id']],
          );
        }
      }
    });
  }

  Future<void> receivePayment(
    String customer,
    double amount,
    String method,
    String note,
  ) async {
    await db.transaction((txn) async {
      await txn.insert('payments', {
        'customer': customer,
        'amount': amount,
        'method': method,
        'note': note,
        'createdAt': DateTime.now().toIso8601String(),
      });

      final c = await txn.query(
        'customers',
        where: 'name=?',
        whereArgs: [customer],
        limit: 1,
      );

      if (c.isNotEmpty) {
        final old = (c.first['balance'] as num).toDouble();

        await txn.update(
          'customers',
          {
            'balance': (old - amount)
                .clamp(0.0, double.infinity)
                .toDouble(),
          },
          where: 'id=?',
          whereArgs: [c.first['id']],
        );
      }
    });
  }
}

// APPLICATION
class MyStoreApp extends StatelessWidget {
  const MyStoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Store',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xff174a9c),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xfff4f7fc),
      ),
      home: const HomePage(),
    );
  }
}

// HOME PAGE
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  int refresh = 0;

  void changed() {
    setState(() => refresh++);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      Dashboard(key: ValueKey('d$refresh')),
      ItemsPage(onChanged: changed, key: ValueKey('i$refresh')),
      SalePage(onChanged: changed, key: ValueKey('s$refresh')),
      CustomersPage(onChanged: changed, key: ValueKey('c$refresh')),
      PaymentsPage(onChanged: changed, key: ValueKey('p$refresh')),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xff102b67),
        foregroundColor: Colors.white,
        title: const Text(
          'MY STORE',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) {
          setState(() => tab = v);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Items',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long),
            label: 'Sale',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            label: 'Parties',
          ),
          NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            label: 'Payments',
          ),
        ],
      ),
    );
  }
}

// DASHBOARD
class Dashboard extends StatelessWidget {
  const Dashboard({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Future.wait([
        StoreDb.instance.rows('items'),
        StoreDb.instance.rows('customers'),
        StoreDb.instance.rows('invoices'),
        StoreDb.instance.rows('payments'),
      ]),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(
            child: CircularProgressIndicator(),
          );
        }

        final d = snap.data!;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Business overview',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                metric('Items', d[0].length),
                metric('Customers', d[1].length),
                metric('Invoices', d[2].length),
                metric('Payment slips', d[3].length),
              ],
            ),
            const SizedBox(height: 16),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Test build notice',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Local database only. Cloud login, online sync, '
                      'full accounting and backup are not connected '
                      'in this milestone.',
                    ),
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

Widget metric(String label, int value) {
  return SizedBox(
    width: 155,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: Colors.black54),
            ),
            Text(
              '$value',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ITEMS PAGE
class ItemsPage extends StatefulWidget {
  final VoidCallback onChanged;

  const ItemsPage({
    required this.onChanged,
    super.key,
  });

  @override
  State<ItemsPage> createState() => _ItemsPageState();
}

class _ItemsPageState extends State<ItemsPage> {
  final name = TextEditingController();
  final rate = TextEditingController();
  final stock = TextEditingController(text: '0');

  @override
  void dispose() {
    name.dispose();
    rate.dispose();
    stock.dispose();
    super.dispose();
  }

  Future<void> add() async {
    if (name.text.trim().isEmpty) return;

    await StoreDb.instance.addItem(
      name.text.trim(),
      double.tryParse(rate.text) ?? 0,
      double.tryParse(stock.text) ?? 0,
    );

    name.clear();
    rate.clear();
    stock.text = '0';

    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: StoreDb.instance.rows('items'),
      builder: (context, s) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Inventory items',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Item name',
              ),
            ),
            TextField(
              controller: rate,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Selling rate (PKR)',
              ),
            ),
            TextField(
              controller: stock,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Opening stock',
              ),
            ),
            FilledButton(
              onPressed: add,
              child: const Text('Add item'),
            ),
            const SizedBox(height: 12),
            if (s.hasData)
              ...s.data!.map(
                (x) => Card(
                  child: ListTile(
                    title: Text('${x['name']}'),
                    subtitle: Text('Rate: Rs ${x['rate']}'),
                    trailing: Text(
                      'Stock: ${x['stock']}',
                      style: TextStyle(
                        color: ((x['stock'] as num) <= 0)
                            ? Colors.red
                            : Colors.green,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// SALE PAGE
class SalePage extends StatefulWidget {
  final VoidCallback onChanged;

  const SalePage({
    required this.onChanged,
    super.key,
  });

  @override
  State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> {
  final customer = TextEditingController(
    text: 'Walk-in Customer',
  );
  final item = TextEditingController();
  final qty = TextEditingController(text: '1');
  final rate = TextEditingController(text: '0');
  final received = TextEditingController(text: '0');

  String payment = 'Cash';
  String message = '';

  @override
  void dispose() {
    customer.dispose();
    item.dispose();
    qty.dispose();
    rate.dispose();
    received.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final q = double.tryParse(qty.text) ?? 0;
    final r = double.tryParse(rate.text) ?? 0;
    final rec = double.tryParse(received.text) ?? 0;

    if (item.text.trim().isEmpty || q <= 0) {
      setState(() {
        message = 'Item name aur valid quantity enter karein.';
      });
      return;
    }

    await StoreDb.instance.makeSale(
      customer: customer.text.trim().isEmpty
          ? 'Walk-in Customer'
          : customer.text.trim(),
      item: item.text.trim(),
      qty: q,
      rate: r,
      paymentType: payment,
      received: rec,
    );

    setState(() {
      message =
          'Invoice saved. Total Rs ${(q * r).toStringAsFixed(2)}';
    });

    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Sale invoice',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        TextField(
          controller: customer,
          decoration: const InputDecoration(
            labelText: 'Customer / Party',
          ),
        ),
        TextField(
          controller: item,
          decoration: const InputDecoration(
            labelText: 'Item name',
          ),
        ),
        TextField(
          controller: qty,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Quantity',
          ),
        ),
        TextField(
          controller: rate,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Rate (PKR)',
          ),
        ),
        DropdownButtonFormField<String>(
          initialValue: payment,
          decoration: const InputDecoration(
            labelText: 'Payment type',
          ),
          items: const [
            DropdownMenuItem(
              value: 'Cash',
              child: Text('Cash'),
            ),
            DropdownMenuItem(
              value: 'Credit',
              child: Text('Credit'),
            ),
          ],
          onChanged: (v) {
            setState(() => payment = v ?? 'Cash');
          },
        ),
        if (payment == 'Credit')
          TextField(
            controller: received,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Received amount',
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Zero stock par bhi billing allowed hai.',
            style: TextStyle(color: Colors.green),
          ),
        ),
        FilledButton(
          onPressed: save,
          child: const Text('Save sale invoice'),
        ),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(message),
          ),
      ],
    );
  }
}

// CUSTOMERS PAGE
class CustomersPage extends StatefulWidget {
  final VoidCallback onChanged;

  const CustomersPage({
    required this.onChanged,
    super.key,
  });

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final name = TextEditingController();

  Future<void> add() async {
    if (name.text.trim().isEmpty) return;

    await StoreDb.instance.addCustomer(name.text.trim());

    name.clear();
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: StoreDb.instance.rows('customers'),
      builder: (context, s) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Customers & balances',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            TextField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Customer name',
              ),
            ),
            FilledButton(
              onPressed: add,
              child: const Text('Add customer'),
            ),
            if (s.hasData)
              ...s.data!.map(
                (x) => Card(
                  child: ListTile(
                    title: Text('${x['name']}'),
                    subtitle: Text(
                      'Outstanding: Rs ${x['balance']}',
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

// PAYMENTS PAGE
class PaymentsPage extends StatefulWidget {
  final VoidCallback onChanged;

  const PaymentsPage({
    required this.onChanged,
    super.key,
  });

  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  final customer = TextEditingController();
  final amount = TextEditingController();
  final note = TextEditingController();

  String method = 'Cash';
  String msg = '';

  @override
  void dispose() {
    customer.dispose();
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final a = double.tryParse(amount.text) ?? 0;

    if (customer.text.trim().isEmpty || a <= 0) {
      setState(() {
        msg = 'Customer aur valid amount enter karein.';
      });
      return;
    }

    await StoreDb.instance.receivePayment(
      customer.text.trim(),
      a,
      method,
      note.text.trim(),
    );

    setState(() {
      msg = 'Payment entry saved. PDF receipt abhi included nahi.';
    });

    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Receive customer payment',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        TextField(
          controller: customer,
          decoration: const InputDecoration(
            labelText: 'Customer name',
          ),
        ),
        TextField(
          controller: amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Amount (PKR)',
          ),
        ),
        DropdownButtonFormField<String>(
          initialValue: method,
          decoration: const InputDecoration(
            labelText: 'Payment method',
          ),
          items: const [
            DropdownMenuItem(
              value: 'Cash',
              child: Text('Cash'),
            ),
            DropdownMenuItem(
              value: 'Bank Transfer',
              child: Text('Bank Transfer'),
            ),
            DropdownMenuItem(
              value: 'JazzCash',
              child: Text('JazzCash'),
            ),
            DropdownMenuItem(
              value: 'Easypaisa',
              child: Text('Easypaisa'),
            ),
          ],
          onChanged: (v) {
            setState(() => method = v ?? 'Cash');
          },
        ),
        TextField(
          controller: note,
          decoration: const InputDecoration(
            labelText: 'Note',
          ),
        ),
        FilledButton(
          onPressed: save,
          child: const Text('Save payment'),
        ),
        if (msg.isNotEmpty) Text(msg),
      ],
    );
  }
}
