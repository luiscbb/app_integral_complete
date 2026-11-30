# Core Network Component

## Overview
Monitors platform network connectivity transitions (WiFi, Mobile data, Offline) to trigger or pause sync operations.

## Interface
- `ConnectivityService`: Emits continuous connectivity states and stream changes (`connectionChanges`).

## Invariants
- Transition from offline to online triggers immediate notification to `SyncService.schedulePendingSync()`.

## Side Effects
- Listens to system network connectivity platform channels via `connectivity_plus`.

## Verification
- Run: `flutter test`
