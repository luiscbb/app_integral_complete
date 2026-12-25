import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/services/config_remote_repository.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../../core/storage/account_storage.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../features/sales/data/repositories/sales_repository.dart';
import '../../data/auth_access_repository.dart';
import '../../domain/staff_access.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.enableStaffForIntegration = false});

  final bool enableStaffForIntegration;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const _useLegacyLogin = false;
  static const _loginBackgrounds = [
    'assets/login_backgrounds/joshua_filler.jpg',
    'assets/login_backgrounds/ajm_2.jpeg',
    'assets/login_backgrounds/atencio.jpeg',
    'assets/login_backgrounds/bolas.jpeg',
    'assets/login_backgrounds/joshua_2.jpeg',
    'assets/login_backgrounds/efren_2.jpeg',
    'assets/login_backgrounds/joshua.jpeg',
    'assets/login_backgrounds/svb_4.jpeg',
    'assets/login_backgrounds/katch_2.jpeg',
    'assets/login_backgrounds/shaw.jpeg',
    'assets/login_backgrounds/efren_3.jpeg',
    'assets/login_backgrounds/pia.jpeg',
    'assets/login_backgrounds/svb_2.jpeg',
  ];

  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _prefs = PreferencesService();
  bool _loading = false;
  bool _obscurePass = true;
  int _backgroundIndex = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now().toUtc();
    final week = (now.difference(DateTime.utc(2024, 1, 1)).inDays / 7).floor();
    _backgroundIndex = week % _loginBackgrounds.length;
  }

  Future<void> _login() async {
    if (AccountStorage.instance.requiresRestart) {
      _showError(
        'Cierra y vuelve a abrir la aplicación para cambiar de cuenta.',
      );
      return;
    }
    if (_emailCtrl.text.isEmpty || _passCtrl.text.isEmpty) return;
    setState(() => _loading = true);
    try {
      await _prefs.ensureLegacyPreferencesSnapshot();
      final identifier = _emailCtrl.text.trim();
      if (!identifier.contains('@') && !isValidStaffUsername(identifier)) {
        throw const AuthException('El usuario no tiene un formato válido.');
      }
      final email =
          identifier.contains('@')
              ? identifier
              : staffUsernameToAuthEmail(identifier);
      final res = await Supabase.instance.client.auth
          .signInWithPassword(email: email, password: _passCtrl.text)
          .timeout(const Duration(seconds: 12));

      if (res.user != null) {
        final session = res.session;
        if (session == null) {
          throw const AuthException('No se pudo confirmar la sesión.');
        }
        void requireLoginSession() {
          final current = Supabase.instance.client.auth.currentSession;
          if (!identical(current, session)) {
            throw StateError('La sesión cambió durante el inicio.');
          }
        }

        requireLoginSession();
        final account =
            await AuthAccessRepository(
              enableStaffForIntegration: widget.enableStaffForIntegration,
            ).resolveCurrentAccount();
        requireLoginSession();
        if (account.kind == AccountKind.blocked ||
            (account.kind == AccountKind.staff &&
                !widget.enableStaffForIntegration) ||
            (account.kind == AccountKind.unavailable &&
                requiresManagedAccountAccess(res.user!))) {
          await Supabase.instance.client.auth.signOut();
          throw const AuthException(
            'La cuenta está inactiva o no está vinculada al billar.',
          );
        }
        if (account.kind == AccountKind.player ||
            account.kind == AccountKind.manager ||
            account.kind == AccountKind.staff) {
          await AccountStorage.instance.activate(
            billarId: account.billarId,
            migrateLegacyOwner: false,
          );
          requireLoginSession();
          final accountPreferences = _prefs.captureActiveScope();
          if (mounted) context.read<ThemeProvider>().reloadFromPreferences();
          await accountPreferences.setUserName(
            res.user!.userMetadata?['full_name'] ?? 'Administrador',
          );
          await accountPreferences.setBusinessName(
            res.user!.userMetadata?['business_name'] ?? 'Baumar Billar',
          );
          if (account.billarId.isNotEmpty) {
            await accountPreferences.setBillarId(account.billarId);
          }
          if (account.kind == AccountKind.manager &&
              !account.mustChangePassword) {
            SyncService().schedulePendingSync();
          }
          final route =
              account.mustChangePassword
                  ? AppRoutes.changeTemporaryPassword
                  : account.kind == AccountKind.player
                  ? AppRoutes.playerPortal
                  : account.kind == AccountKind.staff
                  ? AppRoutes.staffPortal
                  : AppRoutes.managerPortal;
          if (mounted) {
            Navigator.pushNamedAndRemoveUntil(
              context,
              route,
              (_) => false,
              arguments: account.player,
            );
          }
          return;
        }
        // Descargar configuracion remota si existe
        final remote = ConfigRemoteRepository();
        final remoteSettings = await remote.fetchSettings();
        requireLoginSession();
        if (account.kind != AccountKind.owner) {
          if (remoteSettings != null) {
            throw StateError(
              'No se pudo verificar al administrador del negocio.',
            );
          }
          if (mounted) {
            Navigator.pushReplacementNamed(context, AppRoutes.initialSetup);
          }
          return;
        }
        if (remoteSettings == null ||
            account.mustChangePassword ||
            remoteSettings['billar_id'] != account.billarId) {
          throw StateError(
            'No se pudo verificar la configuración del administrador.',
          );
        }
        await AccountStorage.instance.activate(
          billarId: account.billarId,
          migrateLegacyOwner: true,
        );
        requireLoginSession();
        final accountPreferences = _prefs.captureActiveScope();
        if (mounted) context.read<ThemeProvider>().reloadFromPreferences();
        await accountPreferences.setUserName(
          res.user!.userMetadata?['full_name'] ?? 'Administrador',
        );
        await accountPreferences.setBusinessName(
          res.user!.userMetadata?['business_name'] ?? 'Baumar Billar',
        );
        await accountPreferences.setBillarId(
          account.billarId.isNotEmpty
              ? account.billarId
              : res.user!.userMetadata?['billar_id'] ?? 'BILLAR_001',
        );
        {
          await accountPreferences.setBusinessName(
            remoteSettings['business_name']?.toString() ??
                accountPreferences.businessName,
          );
          await accountPreferences.setBillarId(
            remoteSettings['billar_id']?.toString() ??
                accountPreferences.billarId,
          );
          final remoteLogoUrl = ConfigRemoteRepository.normalizeLogoUrl(
            remoteSettings['logo_url']?.toString(),
          );
          await accountPreferences.setLogoUrl(
            remoteLogoUrl.isNotEmpty
                ? remoteLogoUrl
                : accountPreferences.logoUrl,
          );
          await accountPreferences.setBusinessAddress(
            remoteSettings['business_address']?.toString() ??
                accountPreferences.businessAddress,
          );
          await accountPreferences.setBusinessStreet(
            remoteSettings['business_street']?.toString() ??
                accountPreferences.businessStreet,
          );
          await accountPreferences.setBusinessExtNumber(
            remoteSettings['business_ext_number']?.toString() ??
                accountPreferences.businessExtNumber,
          );
          await accountPreferences.setBusinessIntNumber(
            remoteSettings['business_int_number']?.toString() ??
                accountPreferences.businessIntNumber,
          );
          await accountPreferences.setBusinessColony(
            remoteSettings['business_colony']?.toString() ??
                accountPreferences.businessColony,
          );
          await accountPreferences.setBusinessZipCode(
            remoteSettings['business_zip_code']?.toString() ??
                accountPreferences.businessZipCode,
          );
          await accountPreferences.setBusinessCity(
            remoteSettings['business_city']?.toString() ??
                accountPreferences.businessCity,
          );
          await accountPreferences.setBusinessState(
            remoteSettings['business_state']?.toString() ??
                accountPreferences.businessState,
          );
          await accountPreferences.setBusinessPhone(
            remoteSettings['business_phone']?.toString() ??
                accountPreferences.businessPhone,
          );
          await accountPreferences.setBusinessWhatsapp(
            remoteSettings['business_whatsapp']?.toString() ??
                accountPreferences.businessWhatsapp,
          );
          await accountPreferences.setBusinessSlogan(
            remoteSettings['business_slogan']?.toString() ??
                accountPreferences.businessSlogan,
          );
          await accountPreferences.setBusinessWebsite(
            remoteSettings['business_website']?.toString() ??
                accountPreferences.businessWebsite,
          );
          await accountPreferences.setTicketFarewell(
            remoteSettings['ticket_farewell']?.toString() ??
                accountPreferences.ticketFarewell,
          );
          final rawSocials = remoteSettings['social_networks'];
          if (rawSocials != null) {
            try {
              Map<String, String> parsed = {};
              if (rawSocials is String) {
                parsed = (jsonDecode(rawSocials) as Map<String, dynamic>).map(
                  (k, v) => MapEntry(k, v.toString()),
                );
              } else if (rawSocials is Map) {
                parsed = rawSocials.map(
                  (k, v) => MapEntry(k.toString(), v.toString()),
                );
              }
              await accountPreferences.setSocialNetworks(parsed);
            } on FormatException catch (error) {
              debugPrint('[Login] Redes sociales inválidas: $error');
            } on TypeError catch (error) {
              debugPrint('[Login] Redes sociales inválidas: $error');
            }
          }
          final tableCount =
              (remoteSettings['table_count'] as num?)?.toInt() ??
              accountPreferences.tableCount;
          await accountPreferences.setTableCount(tableCount);
          await accountPreferences.setHourlyRate(
            (remoteSettings['hourly_rate'] as num?)?.toDouble() ??
                accountPreferences.hourlyRate,
          );
          final primaryColor =
              (remoteSettings['primary_color'] as num?)?.toInt();
          if (primaryColor != null) {
            await accountPreferences.setPrimaryColorValue(primaryColor);
            if (mounted) {
              context.read<ThemeProvider>().setPrimaryColor(
                Color(primaryColor),
              );
            }
          }

          // Recrear mesas en la base de datos local
          final repo = SalesRepository();
          await repo.ensureTablesExist(tableCount);

          // Descargar mesas desde la nube
          requireLoginSession();
          await SyncService().pullTablesFromCloud();

          requireLoginSession();
          await accountPreferences.setIsFirstRun(false);
          SyncService().schedulePendingSync();
          if (mounted) {
            Navigator.pushReplacementNamed(context, AppRoutes.home);
          }
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo iniciar sesión. Verifique sus datos.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on TimeoutException catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No hay respuesta del servidor. Intente de nuevo más tarde.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: ${e.message}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error de conexión: ${e.toString()}'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _forgotPassword() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      _showError('Ingresa tu correo electrónico para enviarte el código');
      return;
    }
    if (!email.contains('@')) {
      _showError('Solicita al administrador que restablezca tu contraseña.');
      return;
    }
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+');
    if (!emailRegex.hasMatch(email)) {
      _showError('Ingresa un correo electrónico válido');
      return;
    }
    setState(() => _loading = true);
    try {
      await Supabase.instance.client.auth
          .resetPasswordForEmail(email)
          .timeout(const Duration(seconds: 12));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Código enviado. Revisa tu correo e ingrésalo.'),
            backgroundColor: Colors.green,
          ),
        );
        await _showCodeResetDialog(email);
      }
    } on TimeoutException catch (_) {
      _showError('No hay respuesta del servidor. Intenta más tarde.');
    } on AuthException catch (e) {
      _showErrorDialog('Error', e.message);
    } catch (e) {
      _showErrorDialog('Error', e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showCodeResetDialog(String email) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => _CodeResetDialog(
            email: email,
            onSuccess: () {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Contraseña actualizada. Inicia sesión.'),
                    backgroundColor: Colors.green,
                  ),
                );
              }
            },
          ),
    );
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: Colors.orange),
    );
  }

  Future<void> _showRecoveryLinkDialog() async {
    final linkCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            title: const Text(
              'RESTABLECER CON CONTRASEÑA',
              style: TextStyle(color: Colors.orange, fontSize: 14),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Pega el enlace completo que recibiste por correo y la app lo procesará.',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 12),
                AppTextField(
                  controller: linkCtrl,
                  label: 'Pega el enlace',
                  icon: Icons.link,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Cancelar',
                  style: TextStyle(color: Colors.white38),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'CONTINUAR',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
    );

    if (confirmed != true) return;
    final raw = linkCtrl.text.trim();
    if (raw.isEmpty) return;

    Uri? uri;
    try {
      uri = Uri.parse(raw);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Enlace no válido'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    String? token;
    if (uri.fragment.isNotEmpty) {
      final params = Uri.splitQueryString(uri.fragment);
      token = params['access_token'];
    }
    if (token == null && uri.queryParameters.containsKey('access_token')) {
      token = uri.queryParameters['access_token'];
    }
    if (token == null && uri.queryParameters.containsKey('token')) {
      token = uri.queryParameters['token'];
    }

    if (token == null || token.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se encontró el token de recuperación en el enlace.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    if (token.startsWith('pkce_')) {
      _showErrorDialog(
        'Enlace no compatible',
        'El enlace que recibiste es del tipo PKCE y solo puede abrirse automáticamente desde la app cuando tocas el botón en el correo.\n\n'
            'Si no funciona el botón del correo, pide el código numérico de 6 dígitos o espera unos minutos y vuelve a enviar el correo con un esquema de app configurado.',
      );
      return;
    }

    setState(() => _loading = true);
    try {
      await Supabase.instance.client.auth
          .verifyOTP(type: OtpType.recovery, token: token)
          .timeout(const Duration(seconds: 12));
      if (mounted) {
        Navigator.pushReplacementNamed(context, AppRoutes.resetPassword);
      }
    } on TimeoutException catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No hay respuesta del servidor. Intenta más tarde.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        _showErrorDialog('Error de autenticación', e.message);
      }
    } catch (e, st) {
      if (mounted) {
        _showErrorDialog('Error inesperado', e.toString());
        debugPrint('[RecoveryLink] ERROR: $e');
        debugPrint('[RecoveryLink] STACK: $st');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              title,
              style: const TextStyle(color: Colors.redAccent, fontSize: 16),
            ),
            content: SingleChildScrollView(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cerrar',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ],
          ),
    );
  }

  Widget _buildLogoWidget() {
    return Image.asset(
      'assets/baumar_8_personal-sf.png',
      width: 160,
      height: 160,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_useLegacyLogin) return _buildLegacyLogin();

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: Image.asset(
              _loginBackgrounds[_backgroundIndex],
              key: ValueKey(_loginBackgrounds[_backgroundIndex]),
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              alignment: const Alignment(0.15, 0.2),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.2),
                  const Color(0xFF0B2035).withValues(alpha: 0.48),
                  const Color(0xFF06111F).withValues(alpha: 0.84),
                ],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 0),
              child: Align(
                alignment: Alignment.topRight,
                child: Image.asset(
                  'assets/baumar_8_personal-sf.png',
                  width: 92,
                  height: 92,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Spacer(),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 470),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.18),
                                  blurRadius: 32,
                                  offset: const Offset(0, 14),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                const SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    'BILLIARDS POS',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 29,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    'BAUMAR SOLUTIONS',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 2.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SizedBox(
                                  width: double.infinity,
                                  child: Text(
                                    'Sistema Integral Punto de Venta',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.7,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 22),
                                if (AccountStorage
                                    .instance
                                    .requiresRestart) ...[
                                  const Text(
                                    'Cierra y vuelve a abrir la aplicación para cambiar de cuenta.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.orangeAccent,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                TextField(
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  style: const TextStyle(color: Colors.white),
                                  decoration: _glassInputDecoration(
                                    label: 'Correo / Usuario',
                                    icon: Icons.person_outline_rounded,
                                  ),
                                ),
                                const SizedBox(height: 13),
                                TextField(
                                  controller: _passCtrl,
                                  obscureText: _obscurePass,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) {
                                    if (!_loading) _login();
                                  },
                                  style: const TextStyle(color: Colors.white),
                                  decoration: _glassInputDecoration(
                                    label: 'Contraseña',
                                    icon: Icons.lock_outline_rounded,
                                    suffix: IconButton(
                                      onPressed:
                                          () => setState(
                                            () => _obscurePass = !_obscurePass,
                                          ),
                                      color: Colors.white70,
                                      icon: Icon(
                                        _obscurePass
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    onPressed: _loading ? null : _login,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF52A8FF),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    child:
                                        _loading
                                            ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                            : const Text(
                                              'INICIAR SESIÓN',
                                              style: TextStyle(
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                  ),
                                ),
                                const SizedBox(height: 11),
                                TextButton(
                                  onPressed: _loading ? null : _forgotPassword,
                                  child: const Text(
                                    '¿Olvidaste tu contraseña?',
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed:
                                      _loading
                                          ? null
                                          : () =>
                                              Navigator.pushReplacementNamed(
                                                context,
                                                AppRoutes.initialSetup,
                                              ),
                                  child: const Text(
                                    'Continuar sin cuenta (modo local)',
                                    style: TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Center(
                    child: Text(
                      'BauMar · Soluciones Integrales',
                      style: TextStyle(color: Colors.white70, fontSize: 10),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _glassInputDecoration({
    required String label,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70),
      prefixIcon: Icon(icon, color: Colors.white70),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: Colors.white),
      ),
    );
  }

  Widget _buildLegacyLogin() {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: const Color(0xFF1A1A1A),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: primary.withValues(alpha: 0.4)),
                boxShadow: [
                  BoxShadow(
                    color: primary.withValues(alpha: 0.1),
                    blurRadius: 30,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildLogoWidget(),
                  const SizedBox(height: 16),
                  const Text(
                    'BAUMAR',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'BILLIARDS POS',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Sistema Integral de Punto de Venta',
                    style: TextStyle(color: Colors.white38, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  if (AccountStorage.instance.requiresRestart) ...[
                    const Text(
                      'Cierra y vuelve a abrir la aplicación para cambiar de cuenta.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.orangeAccent),
                    ),
                    const SizedBox(height: 16),
                  ],
                  AppTextField(
                    controller: _emailCtrl,
                    label: 'Correo o usuario',
                    icon: Icons.email_outlined,
                    selectAllOnTap: true,
                  ),
                  AppTextField(
                    controller: _passCtrl,
                    label: 'Contraseña',
                    icon: Icons.lock_outline,
                    obscure: _obscurePass,
                    selectAllOnTap: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePass ? Icons.visibility_off : Icons.visibility,
                        color: Colors.white54,
                        size: 20,
                      ),
                      onPressed:
                          () => setState(() => _obscurePass = !_obscurePass),
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'ENTRAR',
                    icon: Icons.login,
                    isLoading: _loading,
                    onPressed: _login,
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      onPressed: _loading ? null : _forgotPassword,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        '¿Olvidaste tu contraseña?',
                        style: TextStyle(
                          color: primary.withValues(alpha: 0.8),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(
                      onPressed: _loading ? null : _showRecoveryLinkDialog,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        //Tengo un enlace de recuperación
                        '',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed:
                        () => Navigator.pushReplacementNamed(
                          context,
                          AppRoutes.initialSetup,
                        ),
                    child: const Text(
                      'Continuar sin cuenta (modo local)',
                      style: TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CodeResetDialog extends StatefulWidget {
  final String email;
  final VoidCallback onSuccess;
  const _CodeResetDialog({required this.email, required this.onSuccess});

  @override
  State<_CodeResetDialog> createState() => _CodeResetDialogState();
}

class _CodeResetDialogState extends State<_CodeResetDialog> {
  final _codeCtrl = TextEditingController();
  bool _saving = false;

  Future<void> _verify() async {
    final code = _codeCtrl.text.trim();

    if (code.length < 6) {
      _showError('Código incompleto', 'Ingresa los 6 dígitos del correo.');
      return;
    }

    setState(() => _saving = true);
    try {
      await Supabase.instance.client.auth
          .verifyOTP(type: OtpType.recovery, token: code, email: widget.email)
          .timeout(const Duration(seconds: 12));
      if (mounted) {
        Navigator.pop(context);
        Navigator.pushReplacementNamed(context, AppRoutes.resetPassword);
      }
    } on TimeoutException catch (_) {
      _showError(
        'Sin respuesta',
        'No hay respuesta del servidor. Intenta más tarde.',
      );
    } on AuthException catch (e) {
      _showError('Error', e.message);
    } catch (e) {
      _showError('Error', e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(String title, String message) {
    showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Text(
              title,
              style: const TextStyle(color: Colors.redAccent, fontSize: 16),
            ),
            content: Text(
              message,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cerrar',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ],
          ),
    );
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1A1A1A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'RESTABLECER CONTRASEÑA',
        style: TextStyle(color: Colors.orange, fontSize: 15),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Ingresa el código de 6 dígitos enviado a ${widget.email}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 12),
            AppTextField(
              controller: _codeCtrl,
              label: 'Código de 6 dígitos',
              icon: Icons.pin,
              isNumber: true,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text(
            'Cancelar',
            style: TextStyle(color: Colors.white38),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
          onPressed: _saving ? null : _verify,
          child:
              _saving
                  ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                  : const Text(
                    'VERIFICAR',
                    style: TextStyle(color: Colors.white),
                  ),
        ),
      ],
    );
  }
}
