# My Store — Project 1 (Flutter development build 0.2)

This is an improved **development milestone**, not a production-ready business system.

## Included in this milestone
- Flutter application source for Android.
- Local SQLite database.
- Inventory item creation with opening stock movement history.
- Customer / party records.
- Basic sale invoices; zero or insufficient stock does not block a sale.
- Cash and credit sale handling.
- Customer payments with receipt numbers.
- Append-only party ledger entries for sale dues and received payments.
- Stock movement records for opening stock and sales.
- Basic audit records for item creation, party creation, sales and payments.
- Dashboard privacy rule: logo, current date, and low/out-of-stock items only.
- GitHub Actions workflow for an Android APK build.

## Important accounting behavior
A positive party balance means the party owes the shop. A negative balance means the party has advance credit. Payments above the outstanding balance are therefore retained as credit instead of being silently discarded.

## Not included / not production-ready
- Multi-line invoice editor, full invoice lifecycle, returns, purchase and supplier modules.
- Payment allocation to individual invoices, receipt PDF/WhatsApp, A4 and thermal print layouts.
- Complete double-entry accounting, cashbook, expenses, COGS and profit reports.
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


## Milestone 0.3 printing update

A basic invoice PDF/print action is now wired to the saved sale invoice. Layouts include 58mm thermal, 80mm thermal, A4 and half-A4. Local named print profiles store paper size, font size and logo visibility. The operating-system print dialog is used for actual printer selection. This is still a development milestone: the template is English-only and based on the current single-item invoice schema; Urdu RTL, multi-line invoices, receipt slips and real-device printer validation remain pending.
