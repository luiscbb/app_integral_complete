import 'package:flutter/material.dart';

import '../../../../core/services/owner_transaction_outbox.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/sync_session.dart';

class OwnerSaleReviewsPage extends StatefulWidget {
  const OwnerSaleReviewsPage({super.key});

  @override
  State<OwnerSaleReviewsPage> createState() => _OwnerSaleReviewsPageState();
}

class _OwnerSaleReviewsPageState extends State<OwnerSaleReviewsPage> {
  final _sync = SyncService();
  SyncSession? _session;
  List<OwnerSaleReview> _reviews = [];
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    try {
      _session = _sync.captureOwnerSaleReviewSession();
      _load();
    } catch (error) {
      _error = '$error';
      _loading = false;
    }
  }

  Future<void> _load() async {
    try {
      final reviews = await _sync.ownerSaleReviews(_session!);
      if (mounted) {
        setState(() {
          _reviews = reviews;
          _error = null;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _requeue(OwnerSaleReview review) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _sync.requeueOwnerSaleReview(
        session: _session!,
        localId: review.localId,
        requestId: review.requestId,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Venta encolada nuevamente; aún no está sincronizada.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('No se pudo reencolar: $error')));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ventas por revisar')),
    body:
        _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
              child: Text('No se pudieron consultar las revisiones: $_error'),
            )
            : _reviews.isEmpty
            ? const Center(child: Text('No hay ventas pendientes de revisión.'))
            : ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Estas ventas se conservan en este dispositivo y no se reintentan automáticamente.',
                  ),
                ),
                for (final review in _reviews)
                  OwnerSaleReviewTile(
                    review: review,
                    busy: _busy,
                    onRequeue: () => _requeue(review),
                  ),
              ],
            ),
  );
}

class OwnerSaleReviewTile extends StatelessWidget {
  const OwnerSaleReviewTile({
    super.key,
    required this.review,
    required this.busy,
    required this.onRequeue,
  });

  final OwnerSaleReview review;
  final bool busy;
  final Future<void> Function() onRequeue;

  @override
  Widget build(BuildContext context) {
    final sale = review.payload['p_sale'];
    final details = review.payload['p_details'];
    final header = sale is Map ? sale : const {};
    final items = details is List ? details : const [];
    return Card(
      child: ExpansionTile(
        title: Text('Venta local #${review.localId} · ${header['type'] ?? ''}'),
        subtitle: Text(
          '${header['date'] ?? ''} · Total: ${header['total'] ?? '?'}',
        ),
        childrenPadding: const EdgeInsets.all(16),
        children: [
          Text('${review.code ?? 'Error'}: ${review.message ?? 'Sin detalle'}'),
          for (final item in items)
            if (item is Map)
              ListTile(
                title: Text('${item['product_name'] ?? 'Producto'}'),
                subtitle: Text(
                  'Cantidad: ${item['quantity'] ?? '?'} · Precio: ${item['price_at_sale'] ?? '?'}',
                ),
              ),
          TextButton(
            onPressed:
                busy || review.code != 'PST04'
                    ? null
                    : () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder:
                            (context) => AlertDialog(
                              title: const Text('Reencolar venta'),
                              content: const Text(
                                'Verifica y corrige primero las existencias. Reencolar no ajusta el inventario ni garantiza la sincronización. La venta original se conserva.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed:
                                      () => Navigator.pop(context, false),
                                  child: const Text('Cancelar'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Reencolar'),
                                ),
                              ],
                            ),
                      );
                      if (confirmed == true) await onRequeue();
                    },
            child: const Text('Revisé el inventario'),
          ),
        ],
      ),
    );
  }
}
