import 'package:sqflite/sqflite.dart';

/// Additive schema for the next My Store milestone.
/// Existing v1 tables are preserved; this installer is safe to run repeatedly.
class AdvancedSchema {
  static Future<void> install(Database db) async {
    final statements = <String>[
      '''CREATE TABLE IF NOT EXISTS suppliers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE, phone TEXT, address TEXT,
        opening_balance REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS invoice_headers(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_no TEXT NOT NULL UNIQUE,
        type TEXT NOT NULL CHECK(type IN
          ('sale','purchase','sale_return','purchase_return','quotation')),
        party_type TEXT NOT NULL DEFAULT 'customer',
        party_id INTEGER, party_name TEXT NOT NULL,
        invoice_date TEXT NOT NULL, due_date TEXT,
        subtotal REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        tax REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL DEFAULT 0,
        received REAL NOT NULL DEFAULT 0,
        due REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'posted',
        notes TEXT, created_by INTEGER,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS invoice_lines(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        item_id INTEGER, item_name TEXT NOT NULL,
        quantity REAL NOT NULL CHECK(quantity > 0),
        unit TEXT NOT NULL DEFAULT 'pcs',
        cost_rate REAL NOT NULL DEFAULT 0,
        sale_rate REAL NOT NULL DEFAULT 0,
        line_discount REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL,
        sort_name TEXT NOT NULL,
        FOREIGN KEY(invoice_id) REFERENCES invoice_headers(id))''',
      '''CREATE TABLE IF NOT EXISTS ledger_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        party_type TEXT NOT NULL CHECK(party_type IN ('customer','supplier')),
        party_id INTEGER, party_name TEXT NOT NULL,
        entry_date TEXT NOT NULL, entry_type TEXT NOT NULL,
        reference_type TEXT NOT NULL, reference_id INTEGER,
        debit REAL NOT NULL DEFAULT 0, credit REAL NOT NULL DEFAULT 0,
        narration TEXT, is_reversed INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        expense_date TEXT NOT NULL, category TEXT NOT NULL,
        description TEXT, amount REAL NOT NULL CHECK(amount > 0),
        payment_method TEXT NOT NULL DEFAULT 'Cash',
        created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS item_rate_history(
        id INTEGER PRIMARY KEY AUTOINCREMENT, item_id INTEGER NOT NULL,
        party_type TEXT NOT NULL, party_id INTEGER, party_name TEXT NOT NULL,
        invoice_id INTEGER NOT NULL, rate REAL NOT NULL,
        recorded_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS audit_log(
        id INTEGER PRIMARY KEY AUTOINCREMENT, actor TEXT NOT NULL,
        action TEXT NOT NULL, entity_type TEXT NOT NULL,
        entity_id INTEGER, before_json TEXT, after_json TEXT,
        reason TEXT, created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS app_settings(
        setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS staff_users(
        id INTEGER PRIMARY KEY AUTOINCREMENT, display_name TEXT NOT NULL,
        pin_hash TEXT NOT NULL, role TEXT NOT NULL,
        permissions_json TEXT NOT NULL DEFAULT '[]',
        is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS sync_outbox(
        id INTEGER PRIMARY KEY AUTOINCREMENT, entity_type TEXT NOT NULL,
        entity_id INTEGER NOT NULL, operation TEXT NOT NULL,
        payload_json TEXT NOT NULL, created_at TEXT NOT NULL,
        synced_at TEXT, retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT)''',
      '''CREATE TABLE IF NOT EXISTS payment_receipts(
        id INTEGER PRIMARY KEY AUTOINCREMENT, receipt_no TEXT NOT NULL UNIQUE,
        party_type TEXT NOT NULL, party_id INTEGER, party_name TEXT NOT NULL,
        amount REAL NOT NULL CHECK(amount > 0), method TEXT NOT NULL,
        note TEXT, receipt_date TEXT NOT NULL, created_at TEXT NOT NULL)''',
      '''CREATE TABLE IF NOT EXISTS shop_licenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT, shop_key TEXT NOT NULL UNIQUE,
        plan TEXT NOT NULL DEFAULT 'trial', trial_ends_at TEXT,
        paid_until TEXT, device_limit INTEGER NOT NULL DEFAULT 3,
        status TEXT NOT NULL DEFAULT 'trial', grace_ends_at TEXT,
        created_at TEXT NOT NULL)''',
      '''CREATE INDEX IF NOT EXISTS idx_invoice_date ON invoice_headers(invoice_date)''',
      '''CREATE INDEX IF NOT EXISTS idx_invoice_party ON invoice_headers(party_type, party_id)''',
      '''CREATE INDEX IF NOT EXISTS idx_ledger_party_date ON ledger_entries(party_type, party_id, entry_date)''',
      '''CREATE INDEX IF NOT EXISTS idx_rate_party_item ON item_rate_history(party_name, item_id, recorded_at)''',
      '''CREATE INDEX IF NOT EXISTS idx_audit_entity ON audit_log(entity_type, entity_id, created_at)''',
    ];
    await db.transaction((txn) async {
      for (final sql in statements) {
        await txn.execute(sql);
      }
      await txn.insert('app_settings', {
        'setting_key': 'business_name',
        'setting_value': 'Project 1',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('app_settings', {
        'setting_key': 'currency',
        'setting_value': 'PKR',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('app_settings', {
        'setting_key': 'invoice_language',
        'setting_value': 'English',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }
}
