class StaffInventoryProduct {
  const StaffInventoryProduct({
    required this.id,
    required this.name,
    required this.price,
    required this.cost,
    required this.stock,
    required this.category,
    required this.presentation,
    required this.barcode,
    required this.stockRevision,
    required this.isActive,
    required this.isPromo,
    required this.parentId,
  });

  final int id;
  final String name;
  final double price;
  final double? cost;
  final double stock;
  final String category;
  final String presentation;
  final String? barcode;
  final int stockRevision;
  final bool isActive;
  final bool isPromo;
  final int? parentId;

  factory StaffInventoryProduct.fromMap(
    Map<String, dynamic> row, {
    required String billarId,
  }) {
    final id = row['id'];
    final name = row['name'];
    final price = row['price'];
    final cost = row['cost'];
    final stock = row['stock'];
    final category = row['category'];
    final presentation = row['presentation'];
    final barcode = row['barcode'];
    final stockRevision = row['stock_revision'];
    final active = row['is_active'];
    final promo = row['is_promo'];
    final parent = row['parent_id'];
    if (row['billar_id'] != billarId ||
        id is! int ||
        id <= 0 ||
        name is! String ||
        name.trim().isEmpty ||
        price is! num ||
        !price.toDouble().isFinite ||
        price < 0 ||
        !row.containsKey('cost') ||
        cost != null &&
            (cost is! num || !cost.toDouble().isFinite || cost < 0) ||
        stock is! num ||
        !stock.toDouble().isFinite ||
        category != null && category is! String ||
        presentation != null && presentation is! String ||
        barcode != null && barcode is! String ||
        promo is! int ||
        (promo != 0 && promo != 1) ||
        parent != null && (parent is! int || parent <= 0 || parent == id) ||
        stockRevision is! int ||
        stockRevision < 0 ||
        active is! bool) {
      throw const FormatException(
        'La información del inventario no es válida.',
      );
    }
    return StaffInventoryProduct(
      id: id,
      name: name,
      price: price.toDouble(),
      cost: (cost as num?)?.toDouble(),
      stock: stock.toDouble(),
      category: category as String? ?? '',
      presentation: presentation as String? ?? '',
      barcode: barcode as String?,
      stockRevision: stockRevision,
      isActive: active,
      isPromo: promo == 1,
      parentId: parent as int?,
    );
  }
}
