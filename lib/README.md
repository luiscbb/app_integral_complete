# Application Source (lib) Blueprint

## Overview
Root of the Flutter application codebase. Orchestrates the app lifecycle, dependency injection providers, global theme injection, and top-level navigation while bridging the core infrastructure with the domain features.

## Local Interface & Invariants
- `main()`: Initializes Flutter bindings, configures error dispatchers, loads `.env` / `--dart-define` Supabase credentials, and runs `AppBootstrap`.
- `AppBootstrap`: Stateful root managing asynchronous initialization of Supabase, SQLite, Preferences, ThemeProvider, and deep links.
- `BaumarPOSApp`: Material application wrapper binding the reactive `ThemeProvider`, `AppRouter.onGenerateRoute`, and localization delegates.

## Subdirectories & Boundaries
- [core](./core/README.md) - Cross-cutting technical infrastructure: SQLite database, sync services, persistent preferences, network connectivity, and routing.
- [features](./features/README.md) - Business domain packages: auth, sales, quick sale, inventory, purchases, cash, players, tournaments, and reports.

## Global Invariants
- Application startup must gracefully display `AppBootstrap` loading spinner until Supabase and SQLite services report initialized.
- If Supabase environment variables are missing, the UI must display a configuration guide rather than silently crashing.
- Multi-tenancy isolation must be maintained: queries and remote mutations must always scope to the active business identifier.

## Global Side Effects
- Connects to local SQLite database in app sandbox storage.
- Connects to remote Supabase backend over WebSocket Realtime channels and HTTPS REST APIs.

## System Verification
- Run: `flutter test`
