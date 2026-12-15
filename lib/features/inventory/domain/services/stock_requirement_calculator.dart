import 'dart:math' as math;

import '../entities/product_entity.dart';

class StockRequirementCalculator {
  const StockRequirementCalculator._();

  static Map<int, double> forProduct(
    ProductEntity product, {
    required Map<int, ProductEntity> productsById,
    required Map<int, Map<int, int>> promoComponents,
  }) {
    final productId = product.id;
    if (productId == null) {
      throw StateError('No se puede calcular stock de un producto sin ID.');
    }
    return Map.unmodifiable(
      _expand(
        productId,
        1,
        productsById: productsById,
        promoComponents: promoComponents,
        path: <int>{},
      ),
    );
  }

  static Map<int, double> forLines(
    Map<int, double> quantitiesByProductId, {
    required Map<int, ProductEntity> productsById,
    required Map<int, Map<int, int>> promoComponents,
  }) {
    final requirements = <int, double>{};
    for (final entry in quantitiesByProductId.entries) {
      if (!entry.value.isFinite || entry.value < 0) {
        throw ArgumentError.value(entry.value, 'quantity');
      }
      if (entry.value == 0) continue;
      final product = productsById[entry.key];
      if (product == null) {
        throw StateError(
          'El producto reservado ${entry.key} no está en el catálogo.',
        );
      }
      for (final requirement
          in forProduct(
            product,
            productsById: productsById,
            promoComponents: promoComponents,
          ).entries) {
        requirements.update(
          requirement.key,
          (quantity) => quantity + requirement.value * entry.value,
          ifAbsent: () => requirement.value * entry.value,
        );
      }
    }
    return Map.unmodifiable(requirements);
  }

  static double availableUnits(
    ProductEntity product, {
    required Map<int, ProductEntity> productsById,
    required Map<int, Map<int, int>> promoComponents,
    required Map<int, double> reservedByBaseProduct,
  }) {
    if (!product.isActive) return 0;
    final requirements = forProduct(
      product,
      productsById: productsById,
      promoComponents: promoComponents,
    );
    var available = double.infinity;
    for (final requirement in requirements.entries) {
      final base = productsById[requirement.key];
      if (base == null ||
          base.parentId != null ||
          base.isPromo == 1 ||
          !base.stock.isFinite ||
          !requirement.value.isFinite ||
          requirement.value <= 0) {
        throw StateError(
          'La configuración de existencias de ${product.name} no es válida.',
        );
      }
      final remaining =
          base.stock - (reservedByBaseProduct[requirement.key] ?? 0);
      available =
          math
              .min(available, math.max(0, remaining) / requirement.value)
              .toDouble();
    }
    if (!available.isFinite) return 0;
    return product.isPromo == 1 || product.parentId != null
        ? available.floorToDouble()
        : available;
  }

  static Map<int, double> _expand(
    int productId,
    double multiplier, {
    required Map<int, ProductEntity> productsById,
    required Map<int, Map<int, int>> promoComponents,
    required Set<int> path,
  }) {
    if (!multiplier.isFinite || multiplier <= 0) {
      throw StateError('La configuración de existencias no es válida.');
    }
    if (!path.add(productId)) {
      throw StateError('La configuración de productos contiene un ciclo.');
    }
    try {
      final product = productsById[productId];
      if (product == null) {
        throw StateError(
          'El producto requerido $productId no está disponible.',
        );
      }
      if (product.parentId != null) {
        if (product.piecesPerUnit <= 0) {
          throw StateError(
            'La presentación ${product.name} no tiene piezas válidas.',
          );
        }
        return _expand(
          product.parentId!,
          multiplier * product.piecesPerUnit,
          productsById: productsById,
          promoComponents: promoComponents,
          path: path,
        );
      }
      if (product.isPromo == 1) {
        final components = promoComponents[productId];
        if (components == null || components.isEmpty) {
          throw StateError(
            'La promoción ${product.name} no tiene componentes.',
          );
        }
        final requirements = <int, double>{};
        for (final component in components.entries) {
          if (component.value <= 0) {
            throw StateError(
              'La promoción ${product.name} tiene cantidades inválidas.',
            );
          }
          final expanded = _expand(
            component.key,
            multiplier * component.value,
            productsById: productsById,
            promoComponents: promoComponents,
            path: path,
          );
          for (final entry in expanded.entries) {
            requirements.update(
              entry.key,
              (quantity) => quantity + entry.value,
              ifAbsent: () => entry.value,
            );
          }
        }
        return requirements;
      }
      return {productId: multiplier};
    } finally {
      path.remove(productId);
    }
  }
}
