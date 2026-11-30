# Auth Feature Package

## Overview
Manages user authentication, session security, password resets, and staff role-based access control (RBAC). Enforces operational restrictions that prevent staff accounts from performing unauthorized business-level mutations.

## Interface
- `StaffRouteGate`: Route widget wrapper intercepting staff navigation and enforcing permission checks.
- `AuthAccessRepository`: Authentication repository managing Supabase auth, staff sign-in, and token refreshes.
- `StaffAccess`: Domain entity representing staff permission flags and assigned business profile.
- `StaffModuleAccessGuard`: Domain guard checking module access (Sales, Inventory, Purchases, Reports, Settings).
- `StaffRoleTemplateRepository`: Loads role templates and permissions from Supabase.
- `StaffAccountCreationRepository`: Handles staff user creation workflow.

## Invariants
- Unauthenticated requests must redirect to `/login`.
- Staff accounts are strictly forbidden from accessing owner-only settings or executing unrestricted schema migrations.
- Password change and creation workflows must be validated via Supabase Edge Functions.

## Side Effects
- Mutates Supabase Auth session tokens in secure storage.
- Makes HTTP calls to Supabase Auth API and Edge Functions (`player-admin`).

## Verification
- Run: `flutter test`
