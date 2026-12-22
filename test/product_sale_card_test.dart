import 'package:app_integral_complete/features/inventory/domain/entities/product_entity.dart';
import 'package:app_integral_complete/features/inventory/presentation/widgets/product_sale_card.dart';
import 'package:app_integral_complete/core/utils/smart_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('quantity controls overlay the image and respect permission', (
    tester,
  ) async {
    const product = ProductEntity(id: 1, name: 'COCA', price: 10, stock: 3);

    Widget card({required bool showButtons}) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 170,
            height: 190,
            child: ProductSaleCard(
              product: product,
              quantity: 1,
              onAdd: () {},
              onRemove: () {},
              showButtons: showButtons,
              quantityControlsEnabled: false,
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(card(showButtons: false));
    final imageWithoutControls = tester.getRect(find.byType(SmartImage));

    await tester.pumpWidget(card(showButtons: true));
    await tester.pumpAndSettle();
    final imageWithControls = tester.getRect(find.byType(SmartImage));
    expect(imageWithControls, imageWithoutControls);

    final addButton = find.widgetWithIcon(IconButton, Icons.add_circle);
    final removeButton = find.widgetWithIcon(IconButton, Icons.remove_circle);
    expect(addButton, findsOneWidget);
    expect(removeButton, findsOneWidget);
    expect(tester.widget<IconButton>(addButton).onPressed, isNull);
    expect(tester.widget<IconButton>(removeButton).onPressed, isNull);
    expect(tester.getRect(addButton).overlaps(imageWithControls), isTrue);
  });
}
