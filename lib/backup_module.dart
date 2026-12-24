import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'main.dart';

class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({super.key});

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  bool busy = false;
  String status = 'Backup is saved as a database file. Choose Google Drive in the Android save-location picker to keep it outside the phone.';

  Future<String> _databasePath() async =>
      p.join(await getDatabasesPath(), 'my_store_project1.db');

  Future<void> _exportBackup() async {
    setState(() { busy = true; status = 'Preparing a consistent offline backup…'; });
    try {
      final db = StoreDb.instance.db;
      await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
      await db.close();
      final source = File(await _databasePath());
      if (!await source.exists()) throw StateError('Local database file was not found.');
      final bytes = await source.readAsBytes();
      await StoreDb.instance.init();
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Save My Store backup to phone or Google Drive',
        fileName: 'MyStore_Backup_$stamp.db',
        type: FileType.custom,
        allowedExtensions: ['db'],
        bytes: bytes,
      );
      if (saved == null) {
        setState(() => status = 'Backup save cancelled. Your local data is unchanged.');
      } else {
        setState(() => status = 'Backup file exported. Confirm the selected location in your file manager / Google Drive.');
      }
    } catch (e) {
      try { await StoreDb.instance.init(); } catch (_) {}
      setState(() => status = 'Backup failed: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    File? safetyCopy;
    bool databaseClosed = false;
    setState(() { busy = true; status = 'Choose a My Store .db backup file…'; });
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Select My Store backup file',
        type: FileType.custom,
        allowedExtensions: ['db', 'sqlite'],
        withData: true,
        allowMultiple: false,
      );
      if (picked == null || picked.files.isEmpty) {
        setState(() => status = 'Restore cancelled. Existing data was not changed.');
        return;
      }
      final Uint8List? bytes = picked.files.single.bytes;
      if (bytes == null || bytes.length < 100 ||
          String.fromCharCodes(bytes.take(16)) != 'SQLite format 3\u0000') {
        throw const FormatException('This is not a valid SQLite backup file.');
      }
      final tempDir = await getTemporaryDirectory();
      final testPath = p.join(tempDir.path, 'my_store_restore_validation.db');
      final testFile = File(testPath);
      if (await testFile.exists()) await testFile.delete();
      await testFile.writeAsBytes(bytes, flush: true);
      final testDb = await openDatabase(testPath, readOnly: true);
      try {
        final check = await testDb.rawQuery('PRAGMA integrity_check');
        final ok = check.isNotEmpty && check.first.values.first == 'ok';
        final tables = await testDb.rawQuery("SELECT name FROM sqlite_master WHERE type='table' AND name IN ('items','invoices')");
        if (!ok || tables.length < 2) {
          throw const FormatException('Backup integrity check failed or this is not a My Store backup.');
        }
      } finally {
        await testDb.close();
        await testFile.delete();
      }

      final destination = File(await _databasePath());
      safetyCopy = File('${destination.path}.before_restore');
      if (await destination.exists()) await destination.copy(safetyCopy.path);
      await StoreDb.instance.db.close();
      databaseClosed = true;
      await destination.writeAsBytes(bytes, flush: true);
      await StoreDb.instance.init();
      databaseClosed = false;
      if (await safetyCopy.exists()) await safetyCopy.delete();
      setState(() => status = 'Restore successful. My Store is now using the selected backup. Please reopen the app if any screen still shows old data.');
    } catch (e) {
      try {
        if (databaseClosed && safetyCopy != null && await safetyCopy.exists()) {
          final destination = File(await _databasePath());
          await safetyCopy.copy(destination.path);
        }
        if (databaseClosed) await StoreDb.instance.init();
      } catch (_) {}
      setState(() => status = 'Restore failed: $e. Existing data was preserved where possible.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      const Text('Offline Backup & Restore',
          style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('No internet or cloud account is required. Save the .db file to Google Drive, USB, memory card or another safe location. After reinstalling My Store, select that same file to restore your records.'),
      const SizedBox(height: 18),
      Card(child: ListTile(
        leading: const Icon(Icons.save_alt, size: 30),
        title: const Text('Export backup file'),
        subtitle: const Text('Save a copy of items, invoices, parties, payments, stock history and accounts.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: busy ? null : _exportBackup,
      )),
      Card(child: ListTile(
        leading: const Icon(Icons.restore, size: 30),
        title: const Text('Restore from backup file'),
        subtitle: const Text('Choose a previously saved My Store .db file. The selected backup replaces current local records.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: busy ? null : _restoreBackup,
      )),
      if (busy) const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
      const SizedBox(height: 12),
      Card(color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Padding(padding: const EdgeInsets.all(14), child: Text(status))),
      const SizedBox(height: 8),
      const Text('Important: keep at least two copies in separate places. A backup stored only inside the app folder can be lost if the app is uninstalled.'),
    ],
  );
}
