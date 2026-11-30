# Core Services Component

## Overview
Orchestrates offline-first data synchronization with Supabase, manages realtime event subscriptions, handles image caching and uploads, and tracks conflict resolution.

## Interface
- `SyncService`: Central coordinator managing pending synchronizations, backoff retries, and network connectivity listeners.
- `SyncSession`: Tracks active synchronization run state, session metrics, and error locks.
- `TableSyncConflicts`: Resolves concurrent modifications to billiard tables between multiple local and remote terminals.
- `InventoryMovementSyncService`: Manages bidirectional synchronization of stock movement logs.
- `OwnerTransactionOutbox`: Manages idempotent offline queueing of owner-specific administrative mutations.
- `PrivateImageService`: Uploads and signs private business and product images in Supabase Storage.

## Invariants
- `_isSyncing` flag prevents concurrent synchronization runs; incoming triggers set `_syncRequestedWhileRunning` to queue the next cycle.
- Offline mutations must be written to local SQLite tables with `sync_status = 'pending'` before attempting network transmission.
- Remote failures must trigger exponential backoff without throwing unhandled exceptions to UI threads.

## Side Effects
- Performs HTTP/WebSocket network calls to Supabase REST endpoints, Storage buckets, and Realtime channels.
- Updates local SQLite records (`sync_status`, `synced_at`, `remote_id`).

## Verification
- Run: `flutter test`
