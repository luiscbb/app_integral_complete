# Core Theme Component

## Overview
Defines the visual design system, custom typography, dark palette, and persistent brand primary color customization.

## Interface
- `AppTheme`: Static factory providing `darkTheme` and `lightTheme` configurations.
- `ThemeProvider`: `ChangeNotifier` providing reactive primary color mutation across the widget tree.

## Invariants
- Custom color updates persist to SQLite/SharedPreferences (`billar_settings`) and restore automatically on application reboot.

## Side Effects
- Mutates in-memory `ThemeData` and emits reactive updates via `notifyListeners()`.

## Verification
- Run: `flutter test`
