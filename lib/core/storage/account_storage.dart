import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/database_helper.dart';
import '../database/legacy_local_owner.dart';
import '../database/scoped_database.dart';
import 'preferences_service.dart';

class AccountStorage {
  static AccountStorage? _instance;

  static AccountStorage get instance {
    final instance = _instance;
    if (instance == null) {
      throw StateError('El almacenamiento por cuenta no está inicializado.');
    }
    return instance;
  }

  static void initialize(SupabaseClient client) {
    if (_instance != null) {
      throw StateError('El almacenamiento por cuenta ya está inicializado.');
    }
    final database = DatabaseHelper.instance;
    database.requireAccountScope();
    _instance = AccountStorage(
      client: client,
      database: database,
      preferences: PreferencesService(),
    );
  }

  AccountStorage({
    required SupabaseClient client,
    required DatabaseHelper database,
    required PreferencesService preferences,
    bool allowReactivationForTesting = false,
  }) : _client = client,
       _database = database,
       _preferences = preferences,
       _allowReactivationForTesting = allowReactivationForTesting {
    _subscription = client.auth.onAuthStateChange.listen((event) {
      if (_scopeToken == null) return;
      if (event.event == AuthChangeEvent.signedOut ||
          (event.event == AuthChangeEvent.signedIn &&
              !identical(event.session, _authorizedSession))) {
        retire();
      } else if ((event.event == AuthChangeEvent.tokenRefreshed ||
              event.event == AuthChangeEvent.userUpdated) &&
          event.session?.user.id == _actorId &&
          identical(event.session, client.auth.currentSession)) {
        _authorizedSession = event.session;
      }
    });
  }

  final SupabaseClient _client;
  final DatabaseHelper _database;
  final PreferencesService _preferences;
  final bool _allowReactivationForTesting;
  late final StreamSubscription<AuthState> _subscription;
  String? _actorId;
  String? _billarId;
  Session? _authorizedSession;
  Object? _scopeToken;
  bool _retired = false;
  bool _activating = false;
  bool _preferencesActivated = false;
  Completer<void>? _activationDone;
  Future<void>? _deactivation;
  Future<void>? _signOutOperation;

  bool get requiresRestart =>
      _retired ||
      _actorId != null ||
      _signOutOperation != null ||
      _database.requiresRestartAfterMigration;
  bool get isActive =>
      _actorId != null &&
      _scopeToken != null &&
      !_retired &&
      identical(_client.auth.currentSession, _authorizedSession);
  void retire() {
    if (_scopeToken != null || _actorId != null) {
      _retired = true;
      _scopeToken = null;
    }
  }

  Future<void> signOut() {
    retire();
    return _signOutOperation ??= _signOut();
  }

  Future<void> _signOut() async {
    await _client.auth.signOut();
    if (_client.auth.currentSession != null) {
      throw StateError('La sesión cambió durante el cierre remoto.');
    }
  }

  Future<void> deactivate() {
    retire();
    final closing = _deactivation;
    if (closing != null) return closing;
    late final Future<void> operation;
    operation = _deactivate().whenComplete(() {
      if (identical(_deactivation, operation)) _deactivation = null;
    });
    _deactivation = operation;
    return operation;
  }

  Future<void> _deactivate() async {
    final activation = _activationDone;
    if (activation != null) await activation.future;
    if (_preferencesActivated) {
      await _preferences.deactivateScope();
      _preferencesActivated = false;
    }
    await _database.deactivateAccountDatabase();
    if (_allowReactivationForTesting &&
        !_database.requiresRestartAfterMigration) {
      final signOut = _signOutOperation;
      if (signOut != null) await signOut;
      if (signOut != null && _client.auth.currentSession != null) {
        throw StateError('La sesión cambió durante el cierre remoto.');
      }
      _actorId = null;
      _billarId = null;
      _authorizedSession = null;
      _retired = false;
      _signOutOperation = null;
    }
  }

  String? verifiedOwnerBillar(String actorId) =>
      _preferences.verifiedOwnerBillar(actorId);

  Future<void> activate({
    required String billarId,
    required bool migrateLegacyOwner,
    bool offline = false,
  }) async {
    final session = _client.auth.currentSession;
    if (session == null || session.user.id.isEmpty || billarId.trim().isEmpty) {
      throw StateError('Se requiere una cuenta y un billar válidos.');
    }
    if (isActive && _actorId == session.user.id && _billarId == billarId) {
      return;
    }
    if (_retired ||
        _actorId != null ||
        _activating ||
        _deactivation != null ||
        _signOutOperation != null ||
        _database.requiresRestartAfterMigration) {
      throw StateError(
        'Cierra y vuelve a abrir la aplicación para cambiar de cuenta.',
      );
    }
    _activating = true;
    final activationDone = Completer<void>();
    _activationDone = activationDone;
    final scopeToken = Object();
    _scopeToken = scopeToken;
    _authorizedSession = session;
    ScopedDatabase? opened;
    var activated = false;
    var databaseActivated = false;
    bool isCurrentScope() =>
        !_retired &&
        identical(_scopeToken, scopeToken) &&
        _client.auth.currentSession?.user.id == session.user.id &&
        identical(_client.auth.currentSession, _authorizedSession) &&
        (_actorId == null ||
            (_actorId == session.user.id && _billarId == billarId));
    void requireInitialSession() {
      if (!isCurrentScope() ||
          !identical(_client.auth.currentSession, session)) {
        throw StateError('La sesión cambió durante la activación local.');
      }
    }

    try {
      if (offline &&
          (migrateLegacyOwner ||
              _preferences.verifiedOwnerBillar(session.user.id) != billarId)) {
        throw StateError(
          'La cuenta no tiene una vinculación local verificada.',
        );
      }
      final scopedPreferences = _preferences.forScope(
        actorId: session.user.id,
        billarId: billarId,
        isCurrentScope: isCurrentScope,
      );
      final oldBillar = _preferences.legacyPreferencesSnapshot?['billar_id'];
      final hasLegacy = await _database.hasLegacyDatabase();
      if (migrateLegacyOwner &&
          hasLegacy &&
          (oldBillar is! String || oldBillar.trim().isEmpty)) {
        throw StateError(
          'La base anterior no tiene un billar identificable; se conservó sin modificar.',
        );
      }
      final migrate =
          migrateLegacyOwner &&
          oldBillar == billarId &&
          hasLegacy &&
          !_database.legacyMigrationActivated;
      requireInitialSession();
      if (migrate) {
        final legacy = LegacyLocalOwner(
          openDatabase: () => _database.legacyDatabaseForMigration,
          client: _client,
          preferences: _preferences,
        );
        await legacy.bindConfirmedLegacyData(legacyBillarId: billarId);
        requireInitialSession();
        await legacy.migrateConfirmedPreferences(scopedPreferences);
        requireInitialSession();
        opened = await _database.migrateConfirmedLegacyDatabase(
          actorId: session.user.id,
          billarId: billarId,
          isCurrentScope: isCurrentScope,
        );
      } else {
        opened = await _database.openScopedDatabase(
          actorId: session.user.id,
          billarId: billarId,
          isCurrentScope: isCurrentScope,
          mustExist: offline,
        );
      }
      requireInitialSession();
      if (migrateLegacyOwner) {
        await _preferences.recordVerifiedOwner(session.user.id, billarId);
        requireInitialSession();
      }
      _actorId = session.user.id;
      _billarId = billarId;
      _authorizedSession = session;
      _database.activateAccountDatabase(opened);
      databaseActivated = true;
      _preferences.activateScope(scopedPreferences);
      _preferencesActivated = true;
      _database.confirmAccountActivation(opened);
      activated = true;
    } finally {
      try {
        if (!activated) {
          if (databaseActivated) {
            retire();
            await _database.deactivateAccountDatabase();
          } else if (opened != null) {
            await opened.close();
          }
          if (!_retired) {
            _scopeToken = null;
            _authorizedSession = null;
            _actorId = null;
            _billarId = null;
          }
        }
      } finally {
        _activating = false;
        if (identical(_activationDone, activationDone)) _activationDone = null;
        activationDone.complete();
      }
    }
  }

  Future<void> dispose() => _subscription.cancel();
}
