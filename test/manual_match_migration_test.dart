import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SQLite 63 keeps existing data and creates the manual match outbox',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'manual_migration_',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      final dbPath = path.join(
        directory.path,
        'BaumarSolutions',
        'database',
        'integral_pos_v1.db',
      );
      await Directory(path.dirname(dbPath)).create(recursive: true);
      ffi.sqfliteFfiInit();
      final oldDatabase = await ffi.databaseFactoryFfi.openDatabase(
        dbPath,
        options: ffi.OpenDatabaseOptions(
          version: 63,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE preserved (value TEXT NOT NULL)');
            await db.insert('preserved', {'value': 'kept'});
          },
        ),
      );
      await oldDatabase.close();
      final database = await DatabaseHelper.instance.database;
      try {
        expect(await database.getVersion(), 64);
        expect((await database.query('preserved')).single['value'], 'kept');
        await database.insert('pending_manual_matches', {
          'request_id': 'request-1',
          'actor_id': 'actor',
          'billar_id': 'billar',
          'match_id': 1,
          'player1_id': 1,
          'player2_id': 2,
          'payload': '{}',
          'created_at': '2026-01-01',
        });
        expect(await database.query('pending_manual_matches'), hasLength(1));
      } finally {
        await database.close();
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
