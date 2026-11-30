# Purchases Feature Package

## Overview
Handles procurement management: supplier catalog, purchase orders, incoming stock reception, payment terms (Cash, Credit, Installments), and accounts payable tracking.

## Interface
- `PurchasesRepository`: Manages purchase records, purchase item lines, and supplier ledger entries.
- `StaffPurchasesRepository`: Staff-restricted procurement repository.
- `StaffPurchasesAdminAdapter`: Adapter bridging staff purchase creation with administrative review rules.
- `StaffProviderOutbox`: Queues supplier additions and edits performed offline.
- `StaffPurchaseOutbox`: Queues offline purchase transactions for remote sync.
- `ProviderEntity`: Domain model representing supplier contacts, RFC/tax ID, and default credit terms.
- `PurchaseEntity`: Domain model representing purchase documents, totals, and payment status.

## Invariants
- Receiving a purchase order automatically increments inventory stock for all received items.
- Purchase payment terms must record due dates when marked as credit.
- Deleting or cancelling a purchase reverses stock increments and generates compensatory audit entries.

## Side Effects
- Updates local SQLite `purchases`, `purchase_items`, and `providers` tables.
- Updates inventory stock ledger.
- Synchronizes with remote Supabase `purchases` and `providers` tables.

## Verification
- Run: `flutter test`
