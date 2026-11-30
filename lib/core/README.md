# Core Infrastructure Blueprint

## Overview
Groups the cross-cutting technical foundations of the POS application, including offline-first SQLite database management, two-way Supabase synchronization, network state monitoring, secure key-value storage, navigation routing with staff guards, and the reactive design system.

## Subdirectories & Boundaries
- [database](./database/README.md) - SQLite persistence layer, migration management, and multi-tenant scoped database handles.
- [services](./services/README.md) - Sync orchestrator, conflict resolution, outbox processing, and Supabase Storage integrations.
- [storage](./storage/README.md) - Persistent device preferences, active business ID, and staff token storage.
- [network](./network/README.md) - Platform connectivity monitoring and transition triggers.
- [theme](./theme/README.md) - Visual theme system, custom colors, and reactive ThemeProvider.
- [routes](./routes/README.md) - Application route definitions and StaffRouteGate access interceptors.
