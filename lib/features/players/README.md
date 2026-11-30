# Players Feature Package

## Overview
Manages billiard players profiles, skill handicaps, historical performance statistics, and match tracking.

## Interface
- `PlayersRepository`: CRUD for players, avatars, handicaps, and registration records.
- `PlayerStats`: Domain entity calculating win/loss ratios, average scores, and tournament history.
- `PlayersHubPage`: Presentation hub for player rankings and match records.

## Invariants
- Player ranking calculations must be deterministic based on verified match results.
- Avatars must conform to dimension and file size limits before remote upload.

## Side Effects
- Mutates player tables in local SQLite and Supabase.
- Stores avatar images in Supabase Storage.

## Verification
- Run: `flutter test`
