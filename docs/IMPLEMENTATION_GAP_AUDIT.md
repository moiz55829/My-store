# My Store Project 1 — implementation audit (2026-12-24)

This audit compares the latest 58,185-byte HTML prototype (Library file `index(3).html`) with the current Flutter `main` branch. It is a gap report, not a claim that missing features have been implemented.

## Verified current Flutter state

- `lib/main.dart` contains a small SQLite schema with items, customers, single-line invoices, payments, party_ledger, stock_movements and audit_logs.
- The main navigation currently exposes Dashboard, Items, Sale, Parties, Payments and Print.
- Sale persistence is single-item only. It updates stock if an exact item name is found, permits negative stock, and records a party due when one exists.
- Payment entry reduces the party's aggregate balance and creates a ledger row/receipt number.
- `lib/invoice_printing.dart` creates a one-item English PDF and offers 58mm, 80mm, A4 and half-A4 page formats. It uses a logo asset path but the current `pubspec.yaml` declares no asset bundle.
- README explicitly describes this as a development milestone and lists major exclusions. A green APK workflow therefore proves compilation/upload only, not feature completeness.

## Prototype areas that need real Flutter implementation

1. Dashboard and privacy: company identity/date and low/out-of-stock only.
2. Inventory: item master fields (SKU, category, unit, cost, selling rate, thresholds), search/filter, edit, stock adjustments, movement history.
3. Invoice lifecycle: sale, purchase, sale return, purchase return, quotation; multi-line items; discounts/tax; invoice list, detail, edit, void/cancel, audit-safe reversal.
4. Fast invoice keyboard workflow: item autocomplete without silently selecting the first suggestion; item selection moves focus to quantity; Enter moves to rate and next item; reset new-item quantity; duplicate-item handling.
5. Parties: customers and suppliers, opening balances, complete individual ledgers and activity.
6. Payments/receipts: customer receipts and supplier payments, allocations, printable/shareable payment slips.
7. Expenses and cashbook: categorized inflow/outflow, bank/cash methods, date filters and reconciliation.
8. Reports: sales/returns, purchases, stock valuation/movement, party balances, gross profit and expenses.
9. Rate list PDF and supplier PDF/CSV/Excel import with extraction, mapping and review.
10. CRM, AI insights, automation, staff/roles, audit log, backup/restore, settings and subscription/admin screens.
11. Print/share: configurable 58/80mm and A4 layouts, print preview, real printer selection, logo handling, previous balance and payment context, WhatsApp PDF sharing.
12. Language: English/Urdu/bilingual UI and correctly shaped RTL PDF output with embedded Urdu fonts.
13. Security and platform: owner PIN/recovery, Google sign-in, role enforcement, encrypted cloud backup, multi-device sync, tenant/licensing service and Windows desktop build.

## Critical data-model gaps to resolve before expanding UI

- Current invoice table stores only one item name/quantity/rate; it needs invoice header and invoice line tables.
- No supplier table, purchase records, return records, expense table or cashbook table are present in the inspected schema.
- Aggregate customer balance is duplicated alongside ledger entries; every posting/edit/void must be transactional and reconciled to ledger history.
- Payment receipts are not allocated to invoices, and current payment flow only targets a customer.
- Invoice/receipt numbers are count-based, which can collide after deletions; use a persistent sequence.
- Current print code reads a logo asset, but no asset is declared in `pubspec.yaml`.
- Current audit rows have no actor identity or before/after snapshots; UI-only PINs are not secure authorization.
- Current print output is one-item, English-only; the available paper sizes do not establish that a printer has been tested.

## Release gate

Do not use this build for live accounting. Each module must have database migration tests, workflow tests, print/PDF checks, and Android device verification. Windows, cloud sync, secure recovery and subscription enforcement require separate implementation and integration; they cannot be truthfully marked complete from a prototype screen or successful APK build.
