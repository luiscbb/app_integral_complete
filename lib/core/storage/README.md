# Core Storage Component

## Overview
Handles persistent key-value configuration, active account identification, tokens, and staff session metadata.

## Interface
- `PreferencesService`: Manages local settings (printer IP/paper size, primary color fallback, offline flags).
- `AccountStorage`: Manages current authenticated business ID, staff account role, and active session tokens.

## Invariants
- `AccountStorage.businessId` must never be null during scoped operations; unauthenticated states must route to `/login`.
- Keys in `PreferencesService` must have explicit default fallbacks to prevent null reference errors on clean installs.

## Side Effects
- Reads and writes to `SharedPreferences` (platform-native key-value store).

## Verification
- Run: `flutter test`
