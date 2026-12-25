import 'package:flutter/material.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/storage/account_storage.dart';

Future<void> signOutManagedAccount(BuildContext context) async {
  Object? error;
  try {
    await AccountStorage.instance.signOut().timeout(
      const Duration(seconds: 12),
    );
  } catch (e, stack) {
    error = e;
    debugPrint(
      '[AccountAccess] No se pudo cerrar completamente la sesión: $e\n$stack',
    );
  }
  try {
    await AccountStorage.instance.deactivate().timeout(
      const Duration(seconds: 12),
    );
  } catch (e, stack) {
    error = e;
    debugPrint(
      '[AccountAccess] No se pudo cerrar el almacenamiento local: $e\n$stack',
    );
  }
  if (context.mounted) {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.login, (_) => false);
    if (error != null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo completar el cierre de sesión. Cierra y vuelve a abrir la aplicación.',
          ),
        ),
      );
    }
  }
}
