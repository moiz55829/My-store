# Master Feature Register — development milestone 0.3

Status key: Implemented in source (not yet runtime-verified), Pending, Needs integration.

| Feature | Status |
|---|---|
| My Store / Project 1 identity | Implemented in source |
| Local SQLite database | Implemented in source; migration needs runtime verification |
| Item creation and opening stock movement | Implemented in source |
| Customer / party creation | Implemented in source |
| Basic sale invoice | Implemented in source; single item only |
| Zero / negative stock sale | Implemented in source; runtime test pending |
| Cash / credit handling | Implemented in source |
| Party ledger for sale due and payment | Implemented in source; runtime test pending |
| Advance / overpayment retained as negative party balance | Implemented in source; runtime test pending |
| Stock movement history | Implemented in source for opening stock and sales |
| Basic audit log | Implemented in source; not tamper-proof and no staff identity yet |
| Privacy-safe dashboard (logo/date/low stock only) | Implemented in source |
| Purchase / purchase return / sale return | Pending |
| Multi-line invoice editor and edit/void reversals | Pending |
| Supplier ledger and purchase intelligence | Pending |
| Payment allocation, printable receipts and WhatsApp PDF | Pending |
| Full double-entry accounting, cashbook, expenses and profit | Pending |
| English / Urdu / bilingual invoices with RTL | Pending |
| Basic sale-invoice PDF/print path with 58mm, 80mm, A4 and half-A4 page formats; saved named print profiles, font-size and logo controls | Implemented in source; compile and physical-printer verification pending |
| Urdu RTL print rendering, multi-line invoices, payment slips, shop/customer copies, print-preview refinements and printer discovery | Pending |
| Owner PIN, recovery and staff permissions | Pending |
| Cloud backend, encrypted backup and multi-device sync | Pending |
| Google sign-in, subscriptions and admin panel | Pending |
| AI business intelligence and automation | Pending |
| Advanced reports and analytics | Pending |
| Android build | Workflow included; must be run and verified |
| Windows EXE | Pending |

**Verification note:** Flutter/Dart are not installed in the current build environment. Source-level changes have been made, but compile, migration, accounting and device tests have not been completed. Do not use this milestone for real business transactions.


**Printing scope note:** This milestone adds a first English-only print path for the current one-item sale record. The system print dialog handles printer selection. Named settings are stored locally by profile label; this is not automatic printer discovery. Thermal output dimensions and paper-feed/cut behaviour still require testing on real 58mm and 80mm devices. No Urdu RTL support is claimed yet.
