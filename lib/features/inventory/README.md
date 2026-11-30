# Inventory Feature Package

## Overview
Manages the product catalog, stock levels, item categorization, unit/box conversions, cost calculations, promo composite item assemblies, and product image attachments.

## Interface
- `IProductRepository`: Abstract repository contract for CRUD operations on inventory.
- `ProductRepository`: SQLite and Supabase implementation with local caching and offline editing.
- `StaffInventoryRepository`: Scoped inventory reader enforcing staff visibility constraints.
- `OwnerPromoOutbox`: Queues promotion creation/updates made by business owners.
- `ProductEntity`: Domain entity defining SKU, name, prices, barcode, image path, and composite components.

## Invariants
- Promotion packages have cost dynamically computed as the sum of constituent product unit costs.
- Stock cannot drop below zero unless negative inventory is explicitly permitted in business settings.
- Barcode uniqueness must be enforced within the active business account scope.

## Side Effects
- Mutates product and stock tables in local SQLite.
- Stores local image files in application cache and uploads to Supabase Storage `product-images` bucket.

## Verification
- Run: `flutter test`
