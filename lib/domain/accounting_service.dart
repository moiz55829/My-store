import 'dart:convert';
import 'package:sqflite/sqflite.dart';

/// Transaction-safe posting rules for sales, purchases and returns.
/// All amounts are PKR. Callers must pass a valid party and line collection.
class AccountingService {
  AccountingService(this.db);
  final Database db;

  Future<int> postInvoice({
    required String invoiceNo,
    required String type,
    required String partyType,
    required int? partyId,
    required String partyName,
    required DateTime date,
    required List<Map<String, Object?>> lines,
    double discount = 0,
    double tax = 0,
    double received = 0,
    String? notes,
    String actor = 'Owner',
  }) async {
    const allowed = {
      'sale', 'purchase', 'sale_return', 'purchase_return', 'quotation'
    };
    if (!allowed.contains(type)) throw ArgumentError('Unsupported invoice type');
    if (partyName.trim().isEmpty || lines.isEmpty) {
      throw ArgumentError('Party and at least one invoice line are required');
    }
    if (lines.any((x) => (x['quantity'] as num? ?? 0) <= 0)) {
      throw ArgumentError('Every line quantity must be greater than zero');
    }

    return db.transaction((txn) async {
      final existing = await txn.query('invoice_headers',
          where: 'invoice_no = ?', whereArgs: [invoiceNo], limit: 1);
      if (existing.isNotEmpty) throw StateError('Invoice number already exists');

      double subtotal = 0;
      for (final line in lines) {
        final q = (line['quantity'] as num).toDouble();
        final rate = (line['rate'] as num).toDouble();
        final lineDiscount = (line['discount'] as num? ?? 0).toDouble();
        subtotal += q * rate - lineDiscount;
      }
      final total = (subtotal - discount + tax).clamp(0, double.infinity).toDouble();
      final paid = received.clamp(0, total).toDouble();
      final due = total - paid;
      final now = DateTime.now().toIso8601String();
      final invoiceId = await txn.insert('invoice_headers', {
        'invoice_no': invoiceNo,
        'type': type,
        'party_type': partyType,
        'party_id': partyId,
        'party_name': partyName.trim(),
        'invoice_date': date.toIso8601String(),
        'subtotal': subtotal,
        'discount': discount,
        'tax': tax,
        'total': total,
        'received': paid,
        'due': due,
        'status': type == 'quotation' ? 'draft' : 'posted',
        'notes': notes,
        'created_by': actor == 'Owner' ? 1 : null,
        'created_at': now,
        'updated_at': now,
      });

      final sorted = [...lines]..sort((a, b) =>
          (a['item_name'] as String).toLowerCase().compareTo(
              (b['item_name'] as String).toLowerCase()));
      for (final line in sorted) {
        final itemId = line['item_id'] as int?;
        final name = (line['item_name'] as String).trim();
        final q = (line['quantity'] as num).toDouble();
        final rate = (line['rate'] as num).toDouble();
        final cost = (line['cost_rate'] as num? ?? 0).toDouble();
        final lineDiscount = (line['discount'] as num? ?? 0).toDouble();
        await txn.insert('invoice_lines', {
          'invoice_id': invoiceId, 'item_id': itemId, 'item_name': name,
          'quantity': q, 'unit': line['unit'] ?? 'pcs',
          'cost_rate': cost, 'sale_rate': rate,
          'line_discount': lineDiscount,
          'line_total': q * rate - lineDiscount,
          'sort_name': name.toLowerCase(),
        });

        if (itemId != null && type != 'quotation') {
          final stockDelta = switch (type) {
            'sale' || 'purchase_return' => -q,
            'purchase' || 'sale_return' => q,
            _ => 0.0,
          };
          if (stockDelta != 0) {
            await txn.rawUpdate('UPDATE items SET stock = stock + ? WHERE id = ?',
                [stockDelta, itemId]);
          }
          if (type == 'sale' || type == 'sale_return') {
            await txn.insert('item_rate_history', {
              'item_id': itemId, 'party_type': partyType,
              'party_id': partyId, 'party_name': partyName.trim(),
              'invoice_id': invoiceId, 'rate': rate, 'recorded_at': now,
            });
          }
        }
      }

      if (type != 'quotation') {
        final customerSide = type == 'sale' || type == 'sale_return';
        final increase = type == 'sale' || type == 'purchase';
        final debit = customerSide == increase ? due : 0.0;
        final credit = customerSide != increase ? due : 0.0;
        if (due > 0) {
          await txn.insert('ledger_entries', {
            'party_type': partyType, 'party_id': partyId,
            'party_name': partyName.trim(), 'entry_date': date.toIso8601String(),
            'entry_type': type, 'reference_type': 'invoice',
            'reference_id': invoiceId, 'debit': debit, 'credit': credit,
            'narration': 'Invoice $invoiceNo', 'created_at': now,
          });
        }
        await txn.insert('audit_log', {
          'actor': actor, 'action': 'create', 'entity_type': 'invoice',
          'entity_id': invoiceId, 'after_json': jsonEncode({
            'invoice_no': invoiceNo, 'type': type, 'total': total, 'due': due
          }), 'created_at': now,
        });
      }
      return invoiceId;
    });
  }

  /// Customer receipt reduces receivable; supplier payment reduces payable.
  Future<int> recordPayment({
    required String receiptNo,
    required String partyType,
    required int? partyId,
    required String partyName,
    required double amount,
    required String method,
    required DateTime date,
    String? note,
    String actor = 'Owner',
  }) async {
    if (amount <= 0) throw ArgumentError('Payment must be greater than zero');
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('Party type must be customer or supplier');
    }
    return db.transaction((txn) async {
      final now = DateTime.now().toIso8601String();
      final id = await txn.insert('payment_receipts', {
        'receipt_no': receiptNo, 'party_type': partyType, 'party_id': partyId,
        'party_name': partyName, 'amount': amount, 'method': method,
        'note': note, 'receipt_date': date.toIso8601String(), 'created_at': now,
      });
      await txn.insert('ledger_entries', {
        'party_type': partyType, 'party_id': partyId, 'party_name': partyName,
        'entry_date': date.toIso8601String(),
        'entry_type': partyType == 'customer' ? 'receipt' : 'supplier_payment',
        'reference_type': 'payment_receipt', 'reference_id': id,
        'debit': partyType == 'supplier' ? amount : 0,
        'credit': partyType == 'customer' ? amount : 0,
        'narration': 'Receipt $receiptNo', 'created_at': now,
      });
      await txn.insert('audit_log', {
        'actor': actor, 'action': 'create', 'entity_type': 'payment_receipt',
        'entity_id': id, 'after_json': jsonEncode({
          'receipt_no': receiptNo, 'amount': amount, 'party': partyName
        }), 'created_at': now,
      });
      return id;
    });
  }
}
