# Quick Sale (Punto de Venta) Feature Package

## Overview
Provides a high-throughput, counter-service Point of Sale interface. Manages the shopping cart, barcode scanning, promotion package auto-resolution, fast cash/card checkout, and inventory decrement.

## Interface
- `QuickSaleRepository`: Interface for product lookup, category filtering, and immediate sale registration.
- `QuickSaleRepositoryImpl`: Offline-first implementation reading from SQLite cache with Supabase remote sync.
- `StaffQuickSaleController`: UI state controller managing cart lines, discounts, and payment validation.
- `StaffQuickSaleOutbox`: Persistent queue for quick sales recorded while offline.
- `StaffQuickSaleReconciler`: Reconciles offline sales against remote stock levels upon reconnection.
- `StaffSaleCatalogRepository`: Provides cached, role-filtered product catalogs for staff terminals.

## Invariants
- Checkout cannot proceed with an empty cart or invalid payment amounts.
- Stock deduction must account for promo composite parts (decrementing each constituent product's inventory).
- Sales made offline must be persisted in SQLite before returning success to the cashier.

## Side Effects
- Inserts sales and sale items into local SQLite database.
- Triggers automatic stock movement ledger entries.
- Emits print commands to the default receipt printer.

## Verification
- Run: `flutter test`
