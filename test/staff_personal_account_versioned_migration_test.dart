import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'upgrading version 66 preserves existing personal account data',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'personal_migration_',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      final file = path.join(
        directory.path,
        'BaumarSolutions',
        'database',
        'integral_pos_v1.db',
      );
      await Directory(path.dirname(file)).create(recursive: true);
      ffi.sqfliteFfiInit();
      final previous = await ffi.databaseFactoryFfi.openDatabase(
        file,
        options: ffi.OpenDatabaseOptions(
          version: 66,
          onCreate: (db, version) async {
            await db.execute('''
            CREATE TABLE personal_customer_accounts (
              client_key TEXT PRIMARY KEY, client_name TEXT, items_json TEXT
            )
          ''');
            await db.insert('personal_customer_accounts', {
              'client_key': 'client:original',
              'client_name': 'Cliente',
              'items_json': '[{"product_id":1,"quantity":2}]',
            });
          },
        ),
      );
      await previous.close();
      final db = await DatabaseHelper.instance.database;
      try {
        expect(await db.getVersion(), 70);
        final account = (await db.query('personal_customer_accounts')).single;
        expect(account['client_name'], 'Cliente');
        expect(account['items_json'], '[{"product_id":1,"quantity":2}]');
        expect(await db.query('staff_personal_account_checkpoints'), isEmpty);
        expect(await db.query('staff_personal_account_change_outbox'), isEmpty);
      } finally {
        await db.close();
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
