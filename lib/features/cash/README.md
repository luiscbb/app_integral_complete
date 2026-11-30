# Cash Feature Package

## Overview
Manages cash register (caja) operations, opening balance, cash cuts (cortes de caja), income/expense cashflow entries, and cashier balance audits.

## Interface
- `SharedCashRepository`: Manages cash shift opening, cash inflow/outflow movements, and shift closing reconciliations.
- `CashOperationsPage`: Presentation UI for recording register deposits, withdrawals, and printing cash count receipts.

## Invariants
- A shift must be explicitly opened before cash transactions can be recorded in the register.
- Cash withdrawals cannot exceed available cash in the active drawer.
- Closing a shift generates a snapshot record locking all transactions within that time window.

## Side Effects
- Writes to local `cash_cuts` and `cash_movements` SQLite tables.
- Prints cash cut audit tickets on thermal printers.

## Verification
- Run: `flutter test`
