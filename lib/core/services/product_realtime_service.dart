import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../storage/preferences_service.dart';

class ProductRealtimeService {
  ProductRealtimeService._() : _channelFactory = null;

  @visibleForTesting
  ProductRealtimeService.forTesting(this._channelFactory);

  static final ProductRealtimeService instance = ProductRealtimeService._();

  final _changes = StreamController<void>.broadcast();
  final RealtimeChannel Function(String)? _channelFactory;
  RealtimeChannel? _channel;
  String? _billarId;
  PreferencesService? _scope;
  Object? _owner;

  Stream<void> get changes => _changes.stream;

  Object start() {
    final scope = PreferencesService().captureActiveScope();
    final billarId = scope.billarId;
    if (_channel != null &&
        _billarId == billarId &&
        _scope?.isCurrentAccountScope == true) {
      return _owner!;
    }

    stop();
    final owner = Object();
    _owner = owner;
    _scope = scope;
    _billarId = billarId;
    final topic = 'public:products:$billarId';
    _channel = (_channelFactory?.call(topic) ??
            Supabase.instance.client.channel(topic))
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'products',
          callback: (payload) {
            if (!identical(_owner, owner) || !scope.isCurrentAccountScope) {
              return;
            }
            final record =
                payload.newRecord.isNotEmpty
                    ? payload.newRecord
                    : payload.oldRecord;
            final eventBillarId = record['billar_id']?.toString();
            if (eventBillarId != null && eventBillarId != billarId) return;
            if (eventBillarId == null) {
              debugPrint(
                '[ProductRealtime] Evento ${payload.eventType} sin billar_id; '
                'se actualizará el catálogo local $billarId',
              );
            } else {
              debugPrint(
                '[ProductRealtime] Evento ${payload.eventType} recibido billar_id=$billarId',
              );
            }
            _changes.add(null);
          },
        )
        .subscribe((status, [error]) {
          debugPrint('[ProductRealtime] status=$status error=$error');
        });
    return owner;
  }

  void stop({Object? owner}) {
    if (owner != null && !identical(owner, _owner)) return;
    final channel = _channel;
    _channel = null;
    _billarId = null;
    _scope = null;
    _owner = null;
    if (channel != null) {
      unawaited(
        channel.unsubscribe().then<void>(
          (_) {},
          onError: (Object error, StackTrace stack) {
            debugPrint(
              '[ProductRealtime] No se pudo cerrar el canal: $error\n$stack',
            );
          },
        ),
      );
    }
  }
}
