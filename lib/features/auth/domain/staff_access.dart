const staffPilotEnabled = bool.fromEnvironment('STAFF_PILOT_ENABLED');

enum StaffModule {
  quickSale('quick_sale', 'Venta rápida'),
  billiardTables('billiard_tables', 'Mesas de billar'),
  billiardTablesOpen('billiard_tables_open', 'Abrir e iniciar tiempo'),
  billiardTablesConsume('billiard_tables_consume', 'Anotar consumos'),
  billiardTablesCharge('billiard_tables_charge', 'Cobrar o cerrar'),
  billiardTablesViewAll('billiard_tables_view_all', 'Ver servicios de otros'),
  dineIn('dine_in', 'Comandas'),
  dineInOpen('dine_in_open', 'Abrir comanda'),
  dineInConsume('dine_in_consume', 'Anotar consumos'),
  dineInCharge('dine_in_charge', 'Cobrar o cerrar'),
  dineInViewAll('dine_in_view_all', 'Ver servicios de otros'),
  personalAccount('personal_account', 'Cuenta personal'),
  personalAccountOpen('personal_account_open', 'Abrir cuenta'),
  personalAccountConsume('personal_account_consume', 'Anotar consumos'),
  personalAccountCharge('personal_account_charge', 'Cobrar o cerrar'),
  personalAccountViewAll('personal_account_view_all', 'Ver cuentas de otros'),
  personalAccountTransfer(
    'personal_account_transfer',
    'Pasar cuenta a otro personal',
  ),
  inventory('inventory', 'Inventario'),
  inventoryAdjustStock('inventory_adjust_stock', 'Ajustar existencias'),
  inventoryChangePrice('inventory_change_price', 'Modificar precios'),
  inventoryToggleProducts(
    'inventory_toggle_products',
    'Activar o desactivar productos',
  ),
  purchases('purchases', 'Compras'),
  purchasesRecord('purchases_record', 'Registrar compras'),
  purchasesHistory('purchases_history', 'Consultar historial de compras'),
  purchasesManageProviders(
    'purchases_manage_providers',
    'Crear y editar proveedores',
  ),
  purchasesArchiveProviders(
    'purchases_archive_providers',
    'Archivar proveedores',
  ),
  purchasesPaymentTerms(
    'purchases_payment_terms',
    'Elegir forma y condiciones de pago',
  ),
  cashOperations('cash_operations', 'Caja y turnos'),
  reports('reports', 'Informes'),
  reportsSales('reports_sales', 'Informes de ventas'),
  reportsPurchases('reports_purchases', 'Informes de compras'),
  reportsCashFlow('reports_cash_flow', 'Informes de flujo de caja'),
  reportsKardex('reports_kardex', 'Kardex'),
  reportsProfit('reports_profit', 'Informes de utilidad'),
  players('players', 'Jugadores y torneos'),
  playersCreate('players_create', 'Registrar jugadores'),
  settings('settings', 'Configuración');

  const StaffModule(this.id, this.label);

  final String id;
  final String label;

  StaffModule? get parent => switch (this) {
    billiardTablesOpen ||
    billiardTablesConsume ||
    billiardTablesCharge ||
    billiardTablesViewAll => billiardTables,
    dineInOpen || dineInConsume || dineInCharge || dineInViewAll => dineIn,
    personalAccountOpen ||
    personalAccountConsume ||
    personalAccountCharge ||
    personalAccountViewAll ||
    personalAccountTransfer => personalAccount,
    inventoryAdjustStock ||
    inventoryChangePrice ||
    inventoryToggleProducts => inventory,
    purchasesRecord ||
    purchasesHistory ||
    purchasesManageProviders ||
    purchasesArchiveProviders ||
    purchasesPaymentTerms => purchases,
    reportsSales ||
    reportsPurchases ||
    reportsCashFlow ||
    reportsKardex ||
    reportsProfit => reports,
    playersCreate => players,
    _ => null,
  };

  Map<String, StaffModule> get sectionPermissions => switch (this) {
    billiardTables => const {
      'Iniciar tiempo': billiardTablesOpen,
      'Anotar consumos': billiardTablesConsume,
      'Cobrar o cerrar': billiardTablesCharge,
      'Ver servicios de otros': billiardTablesViewAll,
    },
    dineIn => const {
      'Abrir comanda': dineInOpen,
      'Anotar consumos': dineInConsume,
      'Cobrar o cerrar': dineInCharge,
      'Ver servicios de otros': dineInViewAll,
    },
    personalAccount => const {
      'Abrir cuenta': personalAccountOpen,
      'Anotar consumos': personalAccountConsume,
      'Cobrar o cerrar': personalAccountCharge,
      'Ver cuentas de otros': personalAccountViewAll,
      'Pasar cuenta a otro personal': personalAccountTransfer,
    },
    reports => const {
      'Ventas': reportsSales,
      'Compras': reportsPurchases,
      'Flujo de caja': reportsCashFlow,
      'Kardex': reportsKardex,
      'Utilidad': reportsProfit,
    },
    purchases => const {
      'Registrar compras': purchasesRecord,
      'Consultar historial de compras': purchasesHistory,
      'Crear y editar proveedores': purchasesManageProviders,
      'Archivar proveedores': purchasesArchiveProviders,
      'Elegir forma y condiciones de pago': purchasesPaymentTerms,
    },
    inventory => const {
      'Ajustar existencias': inventoryAdjustStock,
      'Modificar precios': inventoryChangePrice,
      'Activar o desactivar productos': inventoryToggleProducts,
    },
    players => const {'Registrar jugadores': playersCreate},
    _ => const {},
  };

  bool get isOperationalPermission =>
      parent == billiardTables || parent == dineIn || parent == personalAccount;

  bool get canAssignWhole =>
      sectionPermissions.isEmpty
          ? pilotModules.contains(this)
          : sectionPermissions.values.every(pilotModules.contains);

  List<String> get sections => switch (this) {
    quickSale => const ['Catálogo y carrito', 'Cobro y comprobante'],
    billiardTables => const [
      'Iniciar tiempo',
      'Anotar consumos',
      'Cobrar o cerrar',
      'Ver cuentas de otros',
      'Pasar cuenta a otro personal',
      'Ver servicios de otros',
      'Traspasar servicio',
    ],
    dineIn => const [
      'Abrir comanda',
      'Anotar consumos',
      'Cobrar o cerrar',
      'Ver servicios de otros',
      'Traspasar servicio',
    ],
    personalAccount => const [
      'Abrir cuenta',
      'Anotar consumos',
      'Cobrar o cerrar',
      'Ver cuentas de otros',
      'Pasar cuenta a otro personal',
    ],
    inventory => const [
      'Consultar productos, existencias y costos',
      'Ajustar existencias',
      'Modificar precios',
      'Activar o desactivar productos',
    ],
    purchases => const [
      'Registrar compras',
      'Consultar historial de compras',
      'Crear y editar proveedores',
      'Archivar proveedores',
      'Elegir forma y condiciones de pago',
    ],
    cashOperations => const [
      'Apertura y cierre de turno',
      'Retiros y gastos',
      'Conceptos de movimientos',
      'Cortes y comprobantes',
    ],
    reports => const [
      'Ventas',
      'Compras',
      'Flujo de caja',
      'Kardex',
      'Utilidad',
    ],
    reportsSales ||
    reportsPurchases ||
    reportsCashFlow ||
    reportsKardex ||
    reportsProfit ||
    purchasesRecord ||
    purchasesHistory ||
    purchasesManageProviders ||
    purchasesArchiveProviders ||
    purchasesPaymentTerms ||
    inventoryAdjustStock ||
    inventoryChangePrice ||
    inventoryToggleProducts ||
    playersCreate ||
    billiardTablesOpen ||
    billiardTablesConsume ||
    billiardTablesCharge ||
    billiardTablesViewAll ||
    dineInOpen ||
    dineInConsume ||
    dineInCharge ||
    dineInViewAll ||
    personalAccountOpen ||
    personalAccountConsume ||
    personalAccountCharge ||
    personalAccountViewAll ||
    personalAccountTransfer => const [],
    players => const ['Jugadores', 'Partidas', 'Torneos'],
    settings => const [
      'Datos del negocio',
      'Impresión de tickets',
      'Mesas de billar y comanda',
      'Ventas e inventario',
      'Apariencia',
      'Personal (solo administrador)',
    ],
  };

  static const pilotModules = {
    StaffModule.quickSale,
    StaffModule.billiardTables,
    StaffModule.billiardTablesOpen,
    StaffModule.billiardTablesConsume,
    StaffModule.billiardTablesCharge,
    StaffModule.billiardTablesViewAll,
    StaffModule.dineIn,
    StaffModule.dineInOpen,
    StaffModule.dineInConsume,
    StaffModule.dineInCharge,
    StaffModule.dineInViewAll,
    StaffModule.personalAccount,
    StaffModule.personalAccountOpen,
    StaffModule.personalAccountConsume,
    StaffModule.personalAccountCharge,
    StaffModule.personalAccountViewAll,
    StaffModule.personalAccountTransfer,
    StaffModule.inventory,
    StaffModule.inventoryAdjustStock,
    StaffModule.inventoryChangePrice,
    StaffModule.inventoryToggleProducts,
    StaffModule.purchases,
    StaffModule.purchasesRecord,
    StaffModule.purchasesHistory,
    StaffModule.purchasesManageProviders,
    StaffModule.purchasesArchiveProviders,
    StaffModule.purchasesPaymentTerms,
    StaffModule.reportsSales,
    StaffModule.reportsPurchases,
    StaffModule.reportsCashFlow,
    StaffModule.reportsKardex,
    StaffModule.reportsProfit,
    StaffModule.players,
    StaffModule.playersCreate,
  };
}

enum StaffRoleRecommendation {
  waiter(
    'Mesero',
    {
      StaffModule.billiardTables,
      StaffModule.billiardTablesOpen,
      StaffModule.billiardTablesConsume,
      StaffModule.dineIn,
      StaffModule.dineInOpen,
      StaffModule.dineInConsume,
      StaffModule.personalAccount,
      StaffModule.personalAccountOpen,
      StaffModule.personalAccountConsume,
    },
    'Mesas y comandas propias: abrir y anotar consumos, sin cobrar ni ver '
        'servicios de otros. El traspaso sigue pendiente.',
  ),
  cashier(
    'Cajero',
    {
      StaffModule.quickSale,
      StaffModule.billiardTables,
      StaffModule.billiardTablesCharge,
      StaffModule.billiardTablesViewAll,
      StaffModule.dineIn,
      StaffModule.dineInCharge,
      StaffModule.dineInViewAll,
      StaffModule.personalAccount,
      StaffModule.personalAccountCharge,
      StaffModule.personalAccountViewAll,
    },
    'Venta rápida; cobro y consulta de servicios/cuentas ajenos en los cuatro '
        'módulos de venta. No incluye abrir ni anotar consumos.',
  ),
  supervisor(
    'Encargado',
    {
      StaffModule.quickSale,
      StaffModule.billiardTables,
      StaffModule.billiardTablesCharge,
      StaffModule.billiardTablesViewAll,
      StaffModule.dineIn,
      StaffModule.dineInCharge,
      StaffModule.dineInViewAll,
      StaffModule.personalAccount,
      StaffModule.personalAccountCharge,
      StaffModule.personalAccountViewAll,
      StaffModule.players,
      StaffModule.playersCreate,
    },
    'Mismos permisos de venta que Cajero, más registrar jugadores. No puede '
        'editar, archivar, renovar ni restablecer jugadores.',
  ),
  administrator(
    'Administrador',
    {},
    'Esta recomendación no concede acceso de administrador. '
        'El acceso administrativo se controla por separado.',
  );

  const StaffRoleRecommendation(this.title, this.modules, this.description);

  final String title;
  final Set<StaffModule> modules;
  final String description;
}

Set<StaffModule> parseStaffModules(Object? modules) {
  if (modules is! List || modules.isEmpty) {
    throw const FormatException('Los módulos del personal no son válidos.');
  }
  final selected = <StaffModule>{};
  for (final id in modules) {
    final matches = StaffModule.values.where((module) => module.id == id);
    if (matches.length != 1 || !selected.add(matches.single)) {
      throw const FormatException('Los módulos del personal no son válidos.');
    }
  }
  for (final parent in [
    StaffModule.billiardTables,
    StaffModule.dineIn,
    StaffModule.personalAccount,
  ]) {
    final hasParent = selected.contains(parent);
    final hasPermission = selected.any(
      (module) => module.isOperationalPermission && module.parent == parent,
    );
    if (hasParent != hasPermission) {
      throw const FormatException(
        'Cada módulo operativo debe incluir al menos un permiso propio.',
      );
    }
  }
  if (selected.contains(StaffModule.playersCreate) &&
      !selected.contains(StaffModule.players)) {
    throw const FormatException(
      'Registrar jugadores requiere el módulo Jugadores.',
    );
  }
  if (selected.contains(StaffModule.purchasesPaymentTerms) &&
      !selected.contains(StaffModule.purchasesRecord) &&
      !selected.contains(StaffModule.purchases)) {
    throw const FormatException(
      'Elegir condiciones de pago requiere permiso para registrar compras.',
    );
  }
  if (selected.any(
        (module) =>
            module.parent == StaffModule.inventory &&
            module != StaffModule.inventory,
      ) &&
      !selected.contains(StaffModule.inventory)) {
    throw const FormatException(
      'Los permisos de Inventario requieren el módulo Inventario.',
    );
  }
  return Set.unmodifiable(selected);
}

String normalizeStaffUsername(String value) => value.trim().toLowerCase();

bool isValidStaffUsername(String value) {
  final username = normalizeStaffUsername(value);
  return RegExp(r'^[a-z0-9][a-z0-9._-]{2,31}$').hasMatch(username);
}

String staffUsernameToAuthEmail(String value) {
  final username = normalizeStaffUsername(value);
  if (!isValidStaffUsername(username)) {
    throw ArgumentError('El usuario no tiene un formato válido.');
  }
  final encoded =
      username.codeUnits
          .map((unit) => unit.toRadixString(16).padLeft(2, '0'))
          .join();
  return '$encoded@staff.baumar.invalid';
}

class StaffAccountDraft {
  StaffAccountDraft({
    required this.fullName,
    required this.username,
    required this.jobTitle,
    required Set<StaffModule> modules,
  }) : modules = Set.unmodifiable(modules);

  final String fullName;
  final String username;
  final String jobTitle;
  final Set<StaffModule> modules;
}

class StaffAccount {
  const StaffAccount({
    required this.userId,
    required this.billarId,
    required this.draft,
    required this.isActive,
    required this.mustChangePassword,
    required this.revision,
  });

  final String userId;
  final String billarId;
  final StaffAccountDraft draft;
  final bool isActive;
  final bool mustChangePassword;
  final int revision;

  factory StaffAccount.fromMap(Map<dynamic, dynamic> row) {
    final userId = row['user_id'];
    final billarId = row['billar_id'];
    final username = row['username'];
    final name = row['full_name'];
    final jobTitle = row['job_title'];
    final modules = row['allowed_modules'];
    final active = row['is_active'];
    final mustChange = row['must_change_password'];
    final revision = row['staff_revision'];
    if (userId is! String ||
        userId.isEmpty ||
        billarId is! String ||
        billarId.isEmpty ||
        username is! String ||
        !isValidStaffUsername(username) ||
        username != normalizeStaffUsername(username) ||
        name is! String ||
        name.trim().isEmpty ||
        jobTitle is! String ||
        jobTitle.trim().isEmpty ||
        modules is! List ||
        modules.isEmpty ||
        active is! bool ||
        mustChange is! bool ||
        revision is! int ||
        revision < 0) {
      throw const FormatException('La información del personal no es válida.');
    }
    final selected = parseStaffModules(modules);
    return StaffAccount(
      userId: userId,
      billarId: billarId,
      draft: StaffAccountDraft(
        username: username,
        fullName: name,
        jobTitle: jobTitle,
        modules: selected,
      ),
      isActive: active,
      mustChangePassword: mustChange,
      revision: revision,
    );
  }
}
