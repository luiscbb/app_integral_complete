# Tournaments Feature Package

## Overview
Manages billiard tournament organization: participant seeding, single/double elimination bracket generation, match scheduling, score recording, and prize allocation.

## Interface
- `TournamentsRepository`: Handles tournament creation, rules configuration, and bracket state persistence.
- `TournamentsPage`: Presentation interface displaying interactive bracket trees and match progression.

## Invariants
- Match progression is strictly sequential: winners advance to subsequent bracket rounds.
- Double-elimination brackets must maintain separate Winners and Losers tiers until final confrontation.

## Side Effects
- Writes tournament and match records to SQLite and Supabase.

## Verification
- Run: `flutter test`
