# Sales Feature Package

## Overview
Manages billiard table rental sessions, time billing rates, itemized table consumption, staff table orders, outbox synchronization, payment checkout, and PDF receipt printing.

## Interface
- `BilliardTableRepository`: Core repository for billiard table states (Available, Occupied, Paused), session timers, and bill calculations.
- `SalesRepository`: Handles completed sale records, payment methods (Cash, Card, Transfer), and ticket generation.
- `StaffTableServiceOutbox`: Local transactional outbox queuing table orders created by staff offline.
- `StaffTableServiceSync`: Background sync engine relaying table service events to Supabase.
- `StaffTableCheckoutOutbox`: Manages idempotent checkout queues for billiard table session closings.
- `StaffTableConflictRepository`: Detects and resolves concurrent modifications on the same table from multiple devices.
- `StockReservationService`: Locks product stock while open table tabs are active.
- `TicketService`: Renders 58mm/80mm PDF sales receipts and communicates with thermal printers via Bluetooth/ESC-POS.

## Invariants
- A table cannot be closed without finalizing or voiding its pending consumption items.
- Time billing calculation must compute exact durations against the table's hourly rate configured in `billar_settings`.
- Outbox mutations must be idempotent and stamped with client-generated UUIDs.

## Side Effects
- Reads and updates local SQLite tables (`billar_sessions`, `sales`, `sale_items`, `table_outbox`).
- Communicates with Bluetooth thermal printers and generates PDF files on the filesystem.
- Synchronizes table session state via Supabase Realtime channels.

## Verification
- Run: `flutter test`
