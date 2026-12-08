class ProductEntity {
  final int? id;
  final String? barcode;
  final String? cloudId;
  final String name;
  final String description;
  final double price;
  final double? _cost;
  double? get costOrNull => _cost;
  double get cost =>
      _cost ?? (throw StateError('El costo del producto no está disponible.'));
  final double stock;
  final String? imagePath;
  final int isPromo;
  final int? parentId;
  final int piecesPerUnit;
  final String category;
  final String presentation;
  final bool isActive;

  const ProductEntity({
    this.id,
    this.barcode,
    this.cloudId,
    required this.name,
    this.description = '',
    required this.price,
    double? cost = 0.0,
    required this.stock,
    this.imagePath,
    this.isPromo = 0,
    this.parentId,
    this.piecesPerUnit = 1,
    this.category = '',
    this.presentation = '',
    this.isActive = true,
  }) : _cost = cost;

  ProductEntity copyWith({
    int? id,
    String? barcode,
    String? cloudId,
    String? name,
    String? description,
    double? price,
    double? cost,
    double? stock,
    String? imagePath,
    int? isPromo,
    int? parentId,
    int? piecesPerUnit,
    String? category,
    String? presentation,
    bool? isActive,
  }) {
    return ProductEntity(
      id: id ?? this.id,
      barcode: barcode ?? this.barcode,
      cloudId: cloudId ?? this.cloudId,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      cost: cost ?? _cost,
      stock: stock ?? this.stock,
      imagePath: imagePath ?? this.imagePath,
      isPromo: isPromo ?? this.isPromo,
      parentId: parentId ?? this.parentId,
      piecesPerUnit: piecesPerUnit ?? this.piecesPerUnit,
      category: category ?? this.category,
      presentation: presentation ?? this.presentation,
      isActive: isActive ?? this.isActive,
    );
  }

  factory ProductEntity.fromMap(Map<String, dynamic> m) {
    return ProductEntity(
      id: m['id'] as int?,
      barcode: m['barcode']?.toString(),
      cloudId: m['cloud_id']?.toString(),
      name: m['name'] ?? 'Sin nombre',
      description: m['description'] ?? '',
      price: (m['price'] as num?)?.toDouble() ?? 0.0,
      cost: (m['cost'] as num?)?.toDouble() ?? 0.0,
      stock: (m['stock'] as num?)?.toDouble() ?? 0.0,
      imagePath: m['image_path']?.toString(),
      isPromo: (m['is_promo'] as int?) ?? 0,
      parentId: m['parent_id'] as int?,
      piecesPerUnit: (m['pieces_per_unit'] as int?) ?? 1,
      category: m['category']?.toString() ?? '',
      presentation: m['presentation']?.toString() ?? '',
      isActive:
          m['is_active'] == null ||
          m['is_active'] == true ||
          m['is_active'] == 1,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'barcode': barcode,
      if (cloudId != null) 'cloud_id': cloudId,
      'name': name,
      'description': description,
      'price': price,
      'cost': cost,
      'stock': stock,
      'image_path': imagePath,
      'is_promo': isPromo,
      'parent_id': parentId,
      'pieces_per_unit': piecesPerUnit,
      'category': category,
      'presentation': presentation,
      'is_active': isActive ? 1 : 0,
    };
  }

  @override
  bool operator ==(Object other) => other is ProductEntity && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
