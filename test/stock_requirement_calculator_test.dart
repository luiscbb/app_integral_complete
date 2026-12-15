import 'package:app_integral_complete/features/inventory/domain/entities/product_entity.dart';
import 'package:app_integral_complete/features/inventory/domain/services/stock_requirement_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final products = <int, ProductEntity>{
    1: const ProductEntity(id: 1, name: 'Coca-Cola', price: 20, stock: 18),
    2: const ProductEntity(id: 2, name: 'Adobadas', price: 25, stock: 20),
    3: const ProductEntity(
      id: 3,
      name: 'Promo',
      price: 40,
      stock: 0,
      isPromo: 1,
    ),
    4: const ProductEntity(
      id: 4,
      name: 'Caja de Coca-Cola',
      price: 120,
      stock: 0,
      parentId: 1,
      piecesPerUnit: 6,
    ),
  };
  final promoComponents = <int, Map<int, int>>{
    3: {1: 1, 2: 1},
  };

  test('promo availability is limited by its scarcest component', () {
    expect(
      StockRequirementCalculator.availableUnits(
        products[3]!,
        productsById: products,
        promoComponents: promoComponents,
        reservedByBaseProduct: const {},
      ),
      18,
    );
  });

  test('promo and presentation reservations reduce shared base stock', () {
    final reserved = StockRequirementCalculator.forLines(
      {3: 4, 4: 1},
      productsById: products,
      promoComponents: promoComponents,
    );

    expect(reserved, {1: 10, 2: 4});
    expect(
      StockRequirementCalculator.availableUnits(
        products[3]!,
        productsById: products,
        promoComponents: promoComponents,
        reservedByBaseProduct: reserved,
      ),
      8,
    );
    expect(
      StockRequirementCalculator.availableUnits(
        products[4]!,
        productsById: products,
        promoComponents: promoComponents,
        reservedByBaseProduct: reserved,
      ),
      1,
    );
  });
}
