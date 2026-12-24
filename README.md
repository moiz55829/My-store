# My Store — Project 1 (Flutter development build 0.4)

This is an improved **development milestone**, not a production-ready business system.

## Included in this milestone
- Flutter application source for Android.
- Local SQLite database.
- Inventory item creation with opening stock movement history.
- Customer / party records.
- Basic sale invoices; zero or insufficient stock does not block a sale.
- Cash and credit sale handling.
- Customer payments with receipt numbers.
- Purchase entry workflow with supplier records, stock-in movements, supplier due ledger entries and cashbook outflow.
- Sale-return and purchase-return entry workflows with stock movement and party-ledger adjustment.
- Expense entry and basic cashbook entries.
- New Business Modules screen with purchase, return, expense and cashbook history tabs.
- Database v3 migration adds supplier, purchase, return, expense and cashbook tables.
- Append-only party ledger entries for sale dues and received payments.
- Stock movement records for opening stock and sales.
- Basic audit records for item creation, party creation, sales and payments.
- Dashboard privacy rule: logo, current date, and low/out-of-stock items only.
- GitHub Actions workflow for an Android APK build.

## Important accounting behavior
A positive party balance means the party owes the shop. A negative balance means the party has advance credit. Payments above the outstanding balance are therefore retained as credit instead of being silently discarded.

## Not included / not production-ready
- Multi-line sale invoice editor and full invoice lifecycle remain pending. Purchase and return workflows are initial single-item entry screens, not complete invoice lifecycle.
- Payment allocation to individual invoices, receipt PDF/WhatsApp, A4 and thermal print layouts.
- Complete double-entry accounting, invoice-linked cashbook reconciliation, supplier payment allocation, COGS and profit reports.
- Full item search/keyboard workflow, barcode support and rate history.
- Urdu/English/bilingual invoice generation with correct Urdu RTL PDF shaping.
- Owner PIN, secure recovery, staff roles and authorization.
- Cloud backend, encrypted backup/restore, conflict-safe multi-device sync.
- Google Sign-In, subscriptions, SaaS admin dashboard and tenant isolation.
- Windows packaging.
- Automated migration, accounting and end-to-end device tests.

## Build
1. Extract the ZIP.
2. Upload the files and folders inside it to a GitHub repository root.
3. Open Actions and run **Build My Store Android APK**.
4. Download the APK artifact only after the workflow succeeds.

## Before real business use
Do not enter live business transactions yet. This environment does not have Flutter/Dart installed, so the updated Dart source could not be compiled or run here. A successful Android build and end-to-end tests on a device are still required. Back up any existing database before installing a new build over an older test build.


## Milestone 0.5 navigation and records update

- Restored a desktop sidebar and mobile navigation shell in the Modern Blue / Gold direction.
- Added dedicated Stock History and Full History screens backed by saved local database records.
- Added a basic all-time summary report for sales, customer balances, purchases, supplier balances and expenses.
- Added an alphabetically sorted A4 Rate List PDF share/export with item name, selling rate and stock; purchase cost is not shown.
- These are initial local reports and history views, not the complete date-filtered accounting/reporting suite. Gross profit, COGS, invoice-level settlement, Urdu PDF, filters, CSV/Excel export and report validation remain pending.
- The current GitHub Actions workflow did not return a build run for the latest commit at the time this note was written; compilation and device testing remain unverified.

## Milestone 0.4 business modules update

Purchase entry, single-item sale/purchase return entries, expense entry and manual cashbook entries have been added. These are development workflows only. Returns adjust stock and party balances but are not yet linked to original invoices; purchase payments and supplier settlements are not fully allocated; the reports are not complete accounting reports. No end-to-end device test has been completed.

## Milestone 0.3 printing update

A basic invoice PDF/print action is now wired to the saved sale invoice. Layouts include 58mm thermal, 80mm thermal, A4 and half-A4. Local named print profiles store paper size, font size and logo visibility. The operating-system print dialog is used for actual printer selection. This is still a development milestone: the template is English-only and based on the current single-item invoice schema; Urdu RTL, multi-line invoices, receipt slips and real-device printer validation remain pending.
