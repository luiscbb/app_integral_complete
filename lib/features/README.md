# Features Blueprint

## Overview
Groups the core business capabilities of the application. The system follows clean architecture principles, cleanly separating UI presentation, domain entities, and data repositories across business modules.

## Subdirectories & Boundaries
- [auth](./auth/README.md) - Authentication, staff role-based access control, route gates, and permission templates.
- [sales](./sales/README.md) - Billiard table rental sessions, time billing rates, itemized table orders, outbox sync, and receipt printing.
- [quick_sale](./quick_sale/README.md) - Fast counter-service Point of Sale, barcode scanning, promo resolution, and cart management.
- [inventory](./inventory/README.md) - Product catalog, stock tracking, categories, promo item assemblies, and unit costs.
- [purchases](./purchases/README.md) - Procurement, supplier orders, incoming stock reception, credit terms, and accounts payable.
- [cash](./cash/README.md) - Cash register drawer management, shift opening/closing cuts, and cashflow logs.
- [special_client](./special_client/README.md) - VIP personal client credit accounts, debt limits, and balance settlements.
- [players](./players/README.md) - Billiard player profiles, skill handicaps, rankings, and match history.
- [tournaments](./tournaments/README.md) - Tournament organization, elimination bracket trees, and match scoring.
- [reports](./reports/README.md) - Business intelligence, financial analytics, cashier shift audits, and export.
