# My Store — Project 1 (Flutter source, milestone 0.1)

This is a **real Flutter source project**, not an HTML mockup. It currently implements a small local-first test milestone:
- Local SQLite database
- Add inventory items
- Add customer records
- Save sale invoices
- **Zero/negative stock does not block saving a sale invoice**
- Cash vs Credit payment handling
- Customer outstanding balance updates for credit invoices
- Record customer payments

## Build APK using GitHub (no coding needed)

1. Download and extract this ZIP.
2. Create a new GitHub repository, for example `my-store-project1`.
3. Upload **all files and folders inside this extracted folder** to the repository root (not the ZIP itself).
4. Open the repository's **Actions** tab.
5. Enable Actions if GitHub asks.
6. Select workflow **Build My Store Android APK** and click **Run workflow**. A push to `main`/`master` also starts it.
7. Wait for the green successful run.
8. Open that run, scroll to **Artifacts**, and download `my-store-test-apk`.
9. Extract the artifact ZIP; install `app-release.apk` on your Android phone. You may need to allow installing apps from that source.

## Test the zero-stock requirement

1. Open Items and add an item with stock `0`.
2. Open Sale and enter that exact item name, quantity `1`, rate e.g. `500`.
3. Select Cash or Credit and save.
4. The invoice should save; stock should become `-1` for that item.

## Important status / limitations

This is **Milestone 0.1**, not the complete My Store product. It is deliberately labelled as a first test build. It does not yet implement the complete approved master plan. Not yet included: Google OAuth, owner PIN/biometrics, online cloud database/live multi-device sync, encrypted cloud/Drive backups, supplier and purchase modules, sale/purchase returns, quotations/proforma, full ledgers and accounting, PDF/thermal/WhatsApp invoices and payment slips, bilingual Urdu RTL PDF rendering, AI features, staff permissions, subscriptions/admin panel, Windows packaging, and full audit/restore tooling.

Do not use this milestone for real business transactions. Test with sample data only. The database is local to this app installation and does not sync to another device.

## Windows later

The workflow currently builds Android APK only. Windows desktop build will be added after the shared Flutter app and platform-specific features are completed and tested.
