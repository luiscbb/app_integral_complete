# Core Database Component

## Overview
Provides the local SQLite persistence layer for offline-first operation. It encapsulates database initialization, table schema creation, migrations, and tenant account data isolation.

## Interface
- `DatabaseHelper`: Singleton access (`DatabaseHelper.instance`), manages lifecycle, migration flags, and database handles.
- `ScopedDatabase`: Encapsulates an account-isolated SQLite database instance preventing cross-account data leaks.
- `PurchaseScope`: Scoping filters and helpers for purchases, providers, and payment records.

## Invariants
- When `requireAccountScope()` is active, calling `database` before activating a valid `ScopedDatabase` throws a `StateError`.
- Concurrency locks (`_scopeLocks`) must be respected during migration to prevent corrupting `integral_pos_v1.db`.
- All offline primary keys must use UUID v4 strings (`UuidV4.generate()`) rather than autoincrement integers to avoid collisions upon remote sync.

## Side Effects
- Reads and writes to local SQLite database files in the application documents directory (`integral_pos_v1.db` and scoped account files).
- Acquires file and thread mutex locks during schema migrations.

## Verification
- Run: `flutter test`
