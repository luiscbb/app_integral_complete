# Reports Feature Package

## Overview
Compiles analytical business reports: sales revenue breakdowns, cashier shift audits, product velocity, category distribution, profit margins, and export to PDF/Excel.

## Interface
- `ReportsRepository`: Queries aggregate sales data, payment distributions, and time ranges.
- `ReportsPage`: Dashboard presenting interactive charts and financial metrics.
- `SalesHistoryPage`: Detailed queryable transaction log.

## Invariants
- Financial aggregation queries must filter by active business scope and exclude cancelled/voided transactions.
- Historical reports are read-only and must never mutate transaction ledgers.

## Side Effects
- Reads SQLite and Supabase transaction tables.
- Generates downloadable PDF/CSV audit reports.

## Verification
- Run: `flutter test`
