import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/sync_session.dart';
import '../../../core/storage/preferences_service.dart';
import '../../inventory/domain/entities/product_entity.dart';
import 'personal_client_repository.dart';

class StaffPersonalAccountData {
  const StaffPersonalAccountData({
    required this.products,
    required this.clients,
    required this.accounts,
    required this.transferTargets,
  });

  final List<ProductEntity> products;
  final List<PersonalClient> clients;
  final List<PersonalCustomerAccount> accounts;
  final List<StaffPersonalAccountTarget> transferTargets;
}

class StaffPersonalAccountTarget {
  const StaffPersonalAccountTarget({
    required this.userId,
    required this.fullName,
    required this.username,
    required this.jobTitle,
  });

  final String userId;
  final String fullName;
  final String username;
  final String jobTitle;

  factory StaffPersonalAccountTarget.fromMap(Map<dynamic, dynamic> map) {
    final userId = map['user_id']?.toString();
    final fullName = map['full_name']?.toString().trim();
    final username = map['username']?.toString().trim();
    final jobTitle = map['job_title']?.toString().trim();
    if (userId == null ||
        userId.isEmpty ||
        fullName == null ||
        fullName.isEmpty ||
        username == null ||
        username.isEmpty ||
        jobTitle == null ||
        jobTitle.isEmpty) {
      throw const FormatException(
        'Un destinatario de cuenta personal no es válido.',
      );
    }
    return StaffPersonalAccountTarget(
      userId: userId,
      fullName: fullName,
      username: username,
      jobTitle: jobTitle,
    );
  }
}

class StaffPersonalAccountAdapter {
  StaffPersonalAccountAdapter(this.client, this.requireSession);

  final SupabaseClient client;
  final void Function(SyncSession) requireSession;

  SyncSession capture() =>
      SyncSessionGuard(client, PreferencesService()).capture();

  Future<StaffPersonalAccountData> load() async {
    final session = capture();
    final response = await client
        .rpc(
          'staff_personal_account_read',
          params: {'requested_billar_id': session.billarId},
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map ||
        response['billar_id'] != session.billarId ||
        response['products'] is! List ||
        response['clients'] is! List ||
        response['accounts'] is! List ||
        (response['transfer_targets'] != null &&
            response['transfer_targets'] is! List)) {
      throw const FormatException('La cuenta personal no es válida.');
    }
    final products =
        (response['products'] as List)
            .map((row) {
              if (row is! Map) {
                throw const FormatException('Un producto de cuenta no es válido.');
              }
              return ProductEntity(
                id: row['id'] as int?,
                barcode: row['barcode'] as String?,
                cloudId: row['cloud_id'] as String?,
                name: row['name']?.toString() ?? '',
                description: row['description']?.toString() ?? '',
                price: (row['price'] as num).toDouble(),
                stock: (row['stock'] as num).toDouble(),
                imagePath: row['image_path'] as String?,
                isPromo: (row['is_promo'] as int?) ?? 0,
                parentId: row['parent_id'] as int?,
                piecesPerUnit: (row['pieces_per_unit'] as int?) ?? 1,
                category: row['category']?.toString() ?? '',
                presentation: row['presentation']?.toString() ?? '',
                isActive: row['is_active'] == true,
              );
            })
            .toList(growable: false);
    final clients =
        (response['clients'] as List)
            .map(
              (row) => PersonalClient.fromMap(
                Map<String, Object?>.from(row as Map),
              ),
            )
            .toList(growable: false);
    final accounts =
        (response['accounts'] as List)
            .map(
              (row) => PersonalCustomerAccount.fromCloudMap(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList(growable: false);
    final targets =
        ((response['transfer_targets'] as List?) ?? const <Object>[])
            .map(
              (row) => StaffPersonalAccountTarget.fromMap(
                Map<String, Object?>.from(row as Map),
              ),
            )
            .toList(growable: false);
    return StaffPersonalAccountData(
      products: products,
      clients: clients,
      accounts: accounts,
      transferTargets: targets,
    );
  }

  Future<void> saveClient(PersonalClient personalClient) async {
    final session = capture();
    await client.rpc(
      'staff_personal_save_client',
      params: {
        'requested_billar_id': session.billarId,
        'requested_client_id': personalClient.clientId,
        'requested_name': personalClient.name,
        'requested_phone': personalClient.phone,
        'requested_email': personalClient.email,
        'requested_notes': personalClient.notes,
      },
    ).setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
  }

  Future<void> archiveClient(String clientId) async {
    final session = capture();
    await client.rpc(
      'staff_personal_archive_client',
      params: {
        'requested_billar_id': session.billarId,
        'requested_client_id': clientId,
      },
    ).setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
  }

  Future<void> saveAccount({
    required String clientKey,
    required String clientName,
    required List<Map<String, dynamic>> items,
  }) async {
    final session = capture();
    await client
        .rpc(
          'staff_personal_save_account',
          params: {
            'requested_billar_id': session.billarId,
            'requested_client_key': clientKey,
            'requested_client_name': clientName,
            'requested_items': items,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
  }

  Future<void> transferAccount({
    required String clientKey,
    required String targetActorId,
  }) async {
    final session = capture();
    await client
        .rpc(
          'staff_personal_transfer_account',
          params: {
            'requested_billar_id': session.billarId,
            'requested_client_key': clientKey,
            'requested_target_actor_id': targetActorId,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
  }
}
