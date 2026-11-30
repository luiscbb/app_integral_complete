# Core Routes Component

## Overview
Centralizes route names and declarative routing configuration with role-based access control guards.

## Interface
- `AppRoutes`: Constant route string definitions (`/login`, `/sales`, `/billiard_tables`, `/inventory`, `/purchases`, `/cash`, etc.).
- `AppRouter`: Static route generator (`onGenerateRoute`) wrapping protected routes with `StaffRouteGate`.

## Invariants
- Staff accounts (`account_type == 'staff'`) are intercepted and wrapped by `StaffRouteGate` before accessing non-whitelisted routes.

## Side Effects
- Pushes and pops navigator history stacks via Flutter `Navigator`.

## Verification
- Run: `flutter test`
