import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/services/config_remote_repository.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/account_storage.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../inventory/presentation/pages/inventory_page.dart';
import '../../../home/presentation/pages/staff_home_page.dart';
import '../../../players/presentation/pages/player_access_pages.dart';
import '../../../players/presentation/pages/players_list_page.dart';
import '../../../quick_sale/presentation/pages/quick_sale_page.dart';
import '../../../purchases/presentation/pages/purchases_page.dart';
import '../../../reports/presentation/pages/reports_page.dart';
import '../../../special_client/presentation/pages/special_client_page.dart';
import '../../../sales/data/repositories/staff_table_admin_adapter.dart';
import '../../../sales/presentation/pages/billiard_tables_page.dart';
import '../../data/auth_access_repository.dart';
import '../../domain/staff_access.dart';
import 'managed_account_sign_out.dart';

const _staffModuleRoutes = {
  StaffModule.quickSale: AppRoutes.quickSale,
  StaffModule.billiardTablesOpen: AppRoutes.billiardTables,
  StaffModule.billiardTablesConsume: AppRoutes.billiardTables,
  StaffModule.billiardTablesCharge: AppRoutes.billiardTables,
  StaffModule.billiardTablesViewAll: AppRoutes.billiardTables,
  StaffModule.dineInOpen: AppRoutes.dineIn,
  StaffModule.dineInConsume: AppRoutes.dineIn,
  StaffModule.dineInCharge: AppRoutes.dineIn,
  StaffModule.dineInViewAll: AppRoutes.dineIn,
  StaffModule.personalAccount: AppRoutes.specialClient,
  StaffModule.personalAccountOpen: AppRoutes.specialClient,
  StaffModule.personalAccountConsume: AppRoutes.specialClient,
  StaffModule.personalAccountCharge: AppRoutes.specialClient,
  StaffModule.personalAccountViewAll: AppRoutes.specialClient,
  StaffModule.personalAccountTransfer: AppRoutes.specialClient,
  StaffModule.inventory: AppRoutes.inventory,
  StaffModule.purchasesRecord: AppRoutes.purchases,
  StaffModule.purchasesHistory: AppRoutes.purchases,
  StaffModule.purchasesManageProviders: AppRoutes.purchases,
  StaffModule.purchasesArchiveProviders: AppRoutes.purchases,
  StaffModule.reportsSales: AppRoutes.reports,
  StaffModule.reportsPurchases: AppRoutes.reports,
  StaffModule.reportsCashFlow: AppRoutes.reports,
  StaffModule.reportsKardex: AppRoutes.reports,
  StaffModule.reportsProfit: AppRoutes.reports,
  StaffModule.playersCreate: AppRoutes.players,
};

class _VerifiedStaffAccess {
  const _VerifiedStaffAccess({required this.account, required this.branding});

  final AccountAccess account;
  final BusinessBranding? branding;
}

class StaffRouteGate extends StatefulWidget {
  const StaffRouteGate({
    super.key,
    required this.routeName,
    this.enableForIntegration = false,
  });

  final String? routeName;
  final bool enableForIntegration;

  @override
  State<StaffRouteGate> createState() => _StaffRouteGateState();
}

class _StaffRouteGateState extends State<StaffRouteGate>
    with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _authChanges;
  AccountAccess? _account;
  BusinessBranding? _branding;
  String? _error;
  int _request = 0;
  bool _loading = false;
  Future<void>? _verifyInFlight;
  static final Map<String, _VerifiedStaffAccess> _verifiedAccess = {};

  String _scopeKey(SyncSession session) =>
      '${session.actorId}|${session.billarId}|${session.scopeGeneration}';

  Set<StaffModule> get _routeModules => {
    for (final entry in _staffModuleRoutes.entries)
      if (entry.value == widget.routeName) entry.key,
  };

  @override
  void initState() {
    super.initState();
    if (!widget.enableForIntegration) return;
    WidgetsBinding.instance.addObserver(this);
    _authChanges = Supabase.instance.client.auth.onAuthStateChange.listen((
      event,
    ) {
      if (event.event == AuthChangeEvent.signedOut) _verifiedAccess.clear();
      unawaited(_verify());
    });
    unawaited(_verify());
  }

  Future<void> _verify() {
    final active = _verifyInFlight;
    if (active != null) return active;
    late final Future<void> next;
    next = _performVerify().whenComplete(() {
      if (identical(_verifyInFlight, next)) _verifyInFlight = null;
    });
    _verifyInFlight = next;
    return next;
  }

  Future<void> _performVerify() async {
    if (!mounted) return;
    final request = ++_request;
    SyncSession? capturedSession;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      if (!AccountStorage.instance.isActive) {
        throw StateError(
          'El almacenamiento de la cuenta no está activo. Reinicia la aplicación.',
        );
      }
      final client = Supabase.instance.client;
      final guard = SyncSessionGuard(client, PreferencesService());
      final session = guard.capture();
      capturedSession = session;
      final account =
          await AuthAccessRepository(
            client: client,
            enableStaffForIntegration: true,
          ).resolveCurrentAccount();
      guard.require(session);
      if (account.kind != AccountKind.staff ||
          account.billarId != session.billarId) {
        throw StateError(
          'La cuenta de personal no tiene acceso activo a este billar.',
        );
      }
      final modules = _routeModules;
      if (modules.isNotEmpty &&
          !account.mustChangePassword &&
          !modules.any(account.hasModule)) {
        final routeLabel = switch (widget.routeName) {
          AppRoutes.reports => 'informes',
          AppRoutes.purchases => 'compras',
          _ => modules.first.label.toLowerCase(),
        };
        throw StateError('No tienes permiso para usar $routeLabel.');
      }
      final portal =
          widget.routeName == AppRoutes.staffPortal ||
          widget.routeName == AppRoutes.changeTemporaryPassword;
      final branding =
          portal && !account.mustChangePassword
              ? await ConfigRemoteRepository().fetchStaffBranding()
              : null;
      guard.require(session);
      if (mounted && request == _request) {
        setState(() {
          _account = account;
          _branding = branding;
          _verifiedAccess[_scopeKey(session)] = _VerifiedStaffAccess(
            account: account,
            branding: branding,
          );
        });
      }
    } on StateError catch (error, stack) {
      if (!_useVerifiedOfflineState(request, capturedSession, error, stack)) {
        _deny(request, error, stack);
      }
    } on Exception catch (error, stack) {
      if (!_useVerifiedOfflineState(request, capturedSession, error, stack)) {
        _deny(request, error, stack);
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  bool _useVerifiedOfflineState(
    int request,
    SyncSession? session,
    Object error,
    StackTrace stack,
  ) {
    if (!_isOfflineError(error) || session == null) {
      return false;
    }
    final cached = _verifiedAccess[_scopeKey(session)];
    if (cached == null) return false;
    final routeModules = _routeModules;
    if (routeModules.isNotEmpty &&
        !routeModules.any(cached.account.hasModule)) {
      return false;
    }
    final portal =
        widget.routeName == AppRoutes.staffPortal ||
        widget.routeName == AppRoutes.changeTemporaryPassword;
    if (portal && cached.branding == null) return false;
    log(
      'Conservando acceso de personal validado sin conexión',
      error: error,
      stackTrace: stack,
    );
    if (mounted && request == _request) {
      _account = cached.account;
      _branding = cached.branding;
    }
    return mounted && request == _request;
  }

  bool _isOfflineError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return true;
    }
    final message = error.toString().toLowerCase();
    return message.contains('no address associated') ||
        message.contains('failed host lookup') ||
        message.contains('socketexception') ||
        message.contains('network is unreachable');
  }

  void _deny(int request, Object error, StackTrace stack) {
    log('Acceso de personal rechazado', error: error, stackTrace: stack);
    if (mounted && request == _request) {
      setState(() => _error = error.toString());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_verify());
  }

  @override
  void dispose() {
    _request++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_authChanges?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enableForIntegration) {
      return _blocked('El acceso de personal aún no está habilitado.');
    }
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) return _blocked(_error!, retry: true);
    final account = _account;
    if (account == null) return _blocked('No se pudo verificar el acceso.');
    if (account.mustChangePassword) {
      return const ChangeTemporaryPasswordPage(enableStaffForIntegration: true);
    }
    if (widget.routeName == AppRoutes.billiardTables) {
      return BilliardTablesPage(
        tableType: 'Billar',
        staffAdapter: StaffTableAdminAdapter(
          tableType: 'Billar',
          allowedModules: account.allowedModules,
        ),
      );
    }
    if (widget.routeName == AppRoutes.dineIn) {
      return BilliardTablesPage(
        tableType: 'Comanda',
        staffAdapter: StaffTableAdminAdapter(
          tableType: 'Comanda',
          allowedModules: account.allowedModules,
        ),
      );
    }
    if (widget.routeName == AppRoutes.quickSale) {
      return const QuickSalePage(staffIntegration: true);
    }
    if (widget.routeName == AppRoutes.inventory) {
      return InventoryPage(
        staffIntegration: true,
        staffModules: account.allowedModules,
      );
    }
    if (widget.routeName == AppRoutes.purchases) {
      return PurchasesPage(
        staffIntegration: true,
        staffModules: account.allowedModules,
      );
    }
    if (widget.routeName == AppRoutes.reports) {
      return ReportsPage(
        staffReports:
            account.allowedModules
                .where((module) => module.parent == StaffModule.reports)
                .toSet(),
      );
    }
    if (widget.routeName == AppRoutes.players) {
      return const StaffPlayerRegistrationPage();
    }
    if (widget.routeName == AppRoutes.specialClient) {
      return SpecialClientPage(
        staffIntegration: true,
        staffModules: account.allowedModules,
      );
    }
    if (widget.routeName == AppRoutes.staffPortal ||
        widget.routeName == AppRoutes.changeTemporaryPassword) {
      return _portal(account);
    }
    return _blocked('Esta ruta aún no está habilitada para personal.');
  }

  Widget _blocked(String message, {bool retry = false}) => Scaffold(
    appBar: AppBar(title: const Text('ACCESO DE PERSONAL')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (retry)
              TextButton(onPressed: _verify, child: const Text('REINTENTAR')),
            TextButton(
              onPressed: () => signOutManagedAccount(context),
              child: const Text('CERRAR SESIÓN'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _portal(AccountAccess account) {
    final branding = _branding;
    if (branding == null) {
      return _blocked(
        'No se pudo cargar la identidad del negocio.',
        retry: true,
      );
    }
    return StaffHomePage(
      branding: branding,
      username: account.username,
      allowedRoutes: {
        for (final entry in _staffModuleRoutes.entries)
          if (account.hasModule(entry.key)) entry.value,
      },
      onRefresh: _verify,
      onSignOut: () => signOutManagedAccount(context),
    );
  }
}
