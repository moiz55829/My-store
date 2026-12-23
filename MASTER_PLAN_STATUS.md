# My Store — Project 1 Master Feature Register

Status key:
- **Implemented in source**: code exists in the repository; still needs build and tests.
- **Foundation added**: database/service foundation exists; user-facing flow is not yet connected.
- **Pending**: not implemented.
- **Integration required**: needs hosted service, credentials, or platform integration.
- **Verification required**: must pass automated and device testing before being called complete.

## Implemented / foundation added in this milestone

| Feature | Status | Notes |
|---|---|---|
| My Store / Project 1 identity | Implemented in source | Business label remains editable work-in-progress |
| Local SQLite database | Implemented in source | Existing v1 tables retained |
| Item and customer creation | Implemented in source | Existing basic screens |
| Basic sale invoice | Implemented in source | Existing single-item screen; not full invoice editor |
| Zero/negative stock must not block billing | Implemented in source | Existing sale path permits negative stock |
| Privacy-first dashboard | Implemented in source | Shows Project 1, date and low/out-of-stock only |
| Expanded database schema | Foundation added | Suppliers, invoice headers/lines, ledgers, expenses, rate history, audit, staff, sync outbox, receipts and license records |
| Transactional invoice posting service | Foundation added | Sale, purchase, sale return, purchase return and quotation types; A–Z line ordering; stock/ledger posting |
| Payment receipt posting service | Foundation added | Creates receipt and customer/supplier ledger entries with audit record |
| App settings seed | Foundation added | Business name Project 1, PKR, English default |
| Existing GitHub Actions Android workflow | Included | Not run/verified in this milestone |

## Pending user-facing modules and integrations

| Feature | Status |
|---|---|
| Full multi-line invoice UI and invoice numbering/editor | Pending |
| Purchase, sale return, purchase return and quotation screens | Pending |
| Invoice edit, void, reversal and permission-aware audit UI | Pending |
| Customer and supplier screens with complete date-wise ledgers | Pending |
| Party-specific previous rate shown while billing | Pending |
| Purchase costs, stock valuation and reliable gross-profit accounting | Pending |
| Cashbook, expenses, supplier payments and financial reports | Pending |
| Payment receipt PDF and WhatsApp sharing | Integration required |
| A4, 58mm and 80mm print layouts | Pending |
| English / Urdu / bilingual invoice with proper RTL PDF rendering | Pending |
| Owner PIN setup, secure hash, recovery and staff roles | Pending |
| Enforced permissions and audit review screen | Pending |
| Cloud database, tenant isolation and live 3-device sync | Integration required |
| Encrypted backup, restore and device replacement workflow | Pending |
| Subscription/trial/grace-period enforcement and super-admin dashboard | Integration required |
| AI business intelligence and smart automation | Integration required |
| Android and Windows responsive layouts | Pending |
| Automated tests, migration tests and end-to-end verification | Pending |

## Important

A database table or service class is not the same as a finished user-facing feature. Do not mark any item complete until it is connected to the UI, its accounting effects are tested, and relevant platform behavior is verified. Cloud sync, WhatsApp delivery, subscription billing and hosted AI require external services and configuration. The current app remains a development prototype; do not use it for live business accounting.
