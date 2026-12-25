# Supabase Backend Component

## Overview
Houses the backend database schema, Row Level Security (RLS) policies, operational migration scripts, audit triggers, and TypeScript Edge Functions powering the POS cloud infrastructure.

## Interface
- `functions/player-admin`: Deno/TypeScript Edge Function handling privileged operations (staff creation workflows, password management, administrative verification).
- `*.sql` Migrations: Declarative database schemas establishing tables (`products`, `sales`, `sale_items`, `billar_sessions`, `providers`, `purchases`, `shared_cash`, `staff_roles`), RLS policies, and sync triggers.

## Invariants
- All customer and business tables must enforce Row Level Security (RLS) restricting operations to the authenticated business owner or authorized staff members.
- Sensitive administrative operations (such as staff creation or password resets) must route through Edge Functions validating caller claims.

## Side Effects
- Manages Postgres database tables, triggers, and functions on Supabase.
- Dispatches Realtime publication events to connected Flutter POS client instances.

## Verification
- Run: `flutter test`

## Owner sale compatibility
- Owner sale review is local to the device and account that queued the sale.
  Requeueing preserves the rejected snapshot; it does not adjust stock.
- The existing `sync_owner_sale` does not debit stock atomically. Legacy owner
  clients also write product stock separately. Authenticated direct-write grants
  and permissive RLS policies remain in place; product revision checks do not
  coordinate those writes with the reservation advisory lock. Global stock
  coordination is therefore not guaranteed while those paths remain available.
