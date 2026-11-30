# Special Client (Cuentas Personales) Feature Package

## Overview
Provides personal credit and tab accounts for VIP customers, allowing consumption on credit, balance tracking, and subsequent payment settlements.

## Interface
- `PersonalClientRepository`: Manages VIP client accounts, credit limits, and statement history.
- `StaffPersonalAccountAdapter`: Adapter allowing authorized staff to charge table tabs to personal client accounts.
- `SpecialClientPage`: UI for client account creation, balance inquiry, and payment reception.

## Invariants
- Total outstanding balance cannot exceed the client's configured credit limit without owner approval.
- Every charge and payment must reference an active `client_id` and cashier ID.

## Side Effects
- Mutates `special_clients` and `personal_account_movements` in SQLite and Supabase.

## Verification
- Run: `flutter test`
