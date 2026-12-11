import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_ffi/sqflite_ffi.dart' show sqfliteDatabaseFactoryFfi;

import '../Secret Page/secret_page.dart';
import '../Secret Page/secret_db_service.dart';
import '../core/config/app_environment.dart';
import '../core/database/app_database.dart';
import '../core/database/database_tables.dart';
import 'activation_service.dart';
import 'secure_device_store.dart';

/// Formats 8 alphanumeric characters as uppercase XXXX-XXXX after a fixed prefix.
class _PrefixedKeyInputFormatter extends TextInputFormatter {
  const _PrefixedKeyInputFormatter(this.prefix);

  final String prefix;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var upper = newValue.text.toUpperCase();
    final pWithDash = '$prefix-';
    if (upper.startsWith(pWithDash)) {
      upper = upper.substring(pWithDash.length);
    } else if (upper.startsWith(prefix) && upper.length > 8) {
      upper = upper.substring(prefix.length);
    }
    final clean = upper.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final clipped = clean.length > 8 ? clean.substring(0, 8) : clean;
    final formatted = clipped.length > 4
        ? '${clipped.substring(0, 4)}-${clipped.substring(4)}'
        : clipped;
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class _LicenseKeyInputFormatter extends TextInputFormatter {
  const _LicenseKeyInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!newValue.composing.isCollapsed) return newValue;
    final upper = newValue.text.toUpperCase();
    if (RegExp(r'^[A-Z0-9]{5,8}$').hasMatch(upper)) {
      final formatted = '${upper.substring(0, 4)}-${upper.substring(4)}';
      final offset = newValue.selection.end;
      return TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: offset > 4 ? offset + 1 : offset),
      );
    }
    return newValue.copyWith(text: upper, composing: TextRange.empty);
  }
}

class ActivationPage extends StatefulWidget {
  const ActivationPage({
    super.key,
    required this.service,
    required this.onActivated,
    this.initialError,
  });

  final ActivationService service;
  final Future<void> Function(ActivationSession session) onActivated;
  final String? initialError;

  @override
  State<ActivationPage> createState() => _ActivationPageState();
}

class _ActivationPageState extends State<ActivationPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _licenseKey = TextEditingController();
  final _deviceKey = TextEditingController();

  bool _loading = false;
  bool _showPassword = false;
  bool _requestingSecretRecovery = false;
  bool _recoveryConsoleActive = false;
  int _secretTapCount = 0;
  Timer? _secretTapResetTimer;
  AppDatabase? _recoveryDatabase;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialError;
  }

  @override
  void dispose() {
    _secretTapResetTimer?.cancel();
    _closeRecoveryDatabase();
    _username.dispose();
    _password.dispose();
    _licenseKey.dispose();
    _deviceKey.dispose();
    super.dispose();
  }

  void _recordSecretTap() {
    if (_loading || _requestingSecretRecovery) return;
    _secretTapCount++;
    _secretTapResetTimer?.cancel();
    _secretTapResetTimer = Timer(const Duration(seconds: 4), () {
      _secretTapCount = 0;
    });
    if (_secretTapCount < 10) return;
    _secretTapCount = 0;
    _secretTapResetTimer?.cancel();
    unawaited(_openSecretOptionsSheet());
  }

  Future<void> _openSecretOptionsSheet() async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return ValueListenableBuilder<KallahDbEnv?>(
          valueListenable: AppEnvironment.current,
          builder: (context, activeEnv, _) {
            final colors = Theme.of(context).colorScheme;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Secret Settings',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (activeEnv != null)
                      Text('Device environment: ${activeEnv.shortLabel}'),
                    const Divider(height: 20),
                    OutlinedButton.icon(
                      key: const ValueKey('secret-open-recovery'),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_requestSecretRecovery());
                      },
                      icon: const Icon(Icons.admin_panel_settings_outlined),
                      label: const Text('Secret DB Recovery (Admin OTP)'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('secret-reset-local-device'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.error,
                        side: BorderSide(
                          color: colors.error.withValues(alpha: 0.55),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_confirmResetLocalDevice());
                      },
                      icon: const Icon(Icons.restart_alt_rounded),
                      label: const Text(
                        'Reset Local Device Data (Fresh Setup)',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _closeRecoveryDatabase() {
    _recoveryConsoleActive = false;
    final database = _recoveryDatabase;
    _recoveryDatabase = null;
    if (database != null) {
      unawaited(database.close());
    }
  }

  Future<void> _confirmResetLocalDevice() async {
    if (_loading || _requestingSecretRecovery) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Local Device Data?'),
        content: const Text(
          'This clears the old cached activation session and archives any old local kallah.db on this device so you can activate a brand-new Tenant / Branch / Device key.\n\nUse this after cleaning the hosting database or switching this device to a new store.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset & Prepare Fresh Setup'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _closeRecoveryDatabase();
      final support = await getApplicationSupportDirectory();
      final dbPath = path.join(support.path, DatabaseTables.suggestedFileName);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final archiveDir = Directory(
        path.join(support.path, 'kallah_reset_archive_$ts'),
      );
      final documents = await AppEnvironment.documentsDirectory();
      for (final directory in [
        Directory(path.join(documents.path, 'kallah_media')),
        Directory(path.join(support.path, 'voice_model')),
      ]) {
        if (await directory.exists()) {
          await directory.rename('${directory.path}_reset_archive_$ts');
        }
      }
      for (final suffix in const ['', '-wal', '-shm', '-journal']) {
        final f = File('$dbPath$suffix');
        if (await f.exists()) {
          if (!await archiveDir.exists()) {
            await archiveDir.create(recursive: true);
          }
          await f.rename(path.join(archiveDir.path, path.basename(f.path)));
        }
      }
      await SecureDeviceStore().clearForFreshSetup();
      AppEnvironment.showSession(null);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Old local device session cleared (previous DB archived safely). You can now enter new activation keys.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Local reset failed: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestSecretRecovery() async {
    if (_requestingSecretRecovery || _loading) return;
    setState(() {
      _requestingSecretRecovery = true;
      _error = null;
    });

    try {
      // Read the protected activation record even when the license expired.
      // Never generate or overwrite the existing per-device SQLCipher key.
      final saved = await SecureDeviceStore().readActivation();
      if (saved == null || saved.databaseKey.trim().isEmpty) {
        throw StateError(
          'இந்த device-ல் ஏற்கனவே சேமிக்கப்பட்ட activation / database key இல்லை. '
          'Existing local data-வை பாதுகாப்பாக திறக்க முடியாது.',
        );
      }

      final support = await getApplicationSupportDirectory();
      final dbPath = path.join(
        support.path,
        DatabaseTables.suggestedFileName,
      );
      if (!await File(dbPath).exists()) {
        throw StateError(
          'இந்த device-ல் existing SQLite database file கிடைக்கவில்லை. '
          'புதிய empty database உருவாக்கப்படாது.',
        );
      }

      // Recover without refreshing the inactive business login. The separate
      // API verifies the original identity and still requires Admin OTP approval.
      final challenge = await widget.service.requestSecretAccess(recovery: true);
      if (!mounted) return;

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => SecretAccessPage(
            challenge: challenge,
            onVerify: (code) => widget.service.verifySecretAccess(
              requestId: challenge.requestId,
              code: code,
              recovery: true,
            ),
            openVerifiedConsole: () async {
              // Strictly after server OTP confirmation: reopen the SAME
              // on-disk SQLCipher database with its protected original key.
              final latest = await SecureDeviceStore().readActivation();
              if (latest == null ||
                  latest.databaseKey != saved.databaseKey ||
                  latest.deviceUid != saved.deviceUid ||
                  !await File(dbPath).exists()) {
                throw StateError(
                  'Saved database identity மாற்றப்பட்டுள்ளது. Access denied.',
                );
              }
              final database = AppDatabase(
                databaseFactory: sqfliteDatabaseFactoryFfi,
                databasePath: dbPath,
                databaseKey: latest.databaseKey,
                deviceId: int.tryParse(latest.deviceUid ?? ''),
                branchUid: latest.branchUid,
                tenantUid: latest.tenantUid,
              );
              try {
                await database.open();
                if (!mounted || _recoveryDatabase != null) {
                  throw StateError('Recovery session no longer available.');
                }
                _recoveryDatabase = database;
                _recoveryConsoleActive = true;
                return SecretDbService(
                  database,
                  isActive: () => mounted &&
                      _recoveryConsoleActive &&
                      identical(_recoveryDatabase, database),
                );
              } catch (_) {
                await database.close();
                rethrow;
              }
            },
            onConsoleExit: _closeRecoveryDatabase,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _requestingSecretRecovery = false);
    }
  }

  Future<void> _submit() async {
    if (_loading || _requestingSecretRecovery ||
        !_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    String formatKey(String prefix, String raw) {
      final clean = raw.trim().toUpperCase();
      if (clean.startsWith('$prefix-')) return clean;
      return '$prefix-$clean';
    }

    try {
      final session = await widget.service.activate(
        username: _username.text,
        password: _password.text,
        licenseKey: _licenseKey.text,
        deviceKey: formatKey('DA', _deviceKey.text),
      );
      await widget.onActivated(session);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String? _required(String? value) {
    if (value == null || value.trim().isEmpty) return 'Required';
    return null;
  }

  String? _validateKey(String? value) {
    final clean = (value ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (clean.isEmpty) return 'Required';
    if (clean.length != 8) return 'Enter 8 characters (XXXX-XXXX)';
    return null;
  }

  InputDecoration _decoration({
    required String label,
    required IconData icon,
    Widget? suffix,
    String? prefixText,
    String? hintText,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
      hintText: hintText,
      suffixIcon: suffix,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Theme.of(context).dividerColor),
      ),
      filled: true,
      fillColor: Theme.of(context).colorScheme.surface,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Image.asset(
                            'assets/Kallah Logo.png',
                            height: 84,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.storefront_rounded,
                              size: 54,
                              color: colors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        GestureDetector(
                          key: const ValueKey('activation-secret-access-trigger'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _recordSecretTap,
                          child: Text(
                            'KALLAH POS',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: colors.primary,
                                ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        if (_requestingSecretRecovery) ...[
                          const Center(
                            child: SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Requesting Admin OTP...',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          'Activate this device to continue',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 26),
                        TextFormField(
                          key: const ValueKey('activation-username'),
                          controller: _username,
                          validator: _required,
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.username],
                          decoration: _decoration(
                            label: 'Username',
                            icon: Icons.person_outline,
                          ),
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          key: const ValueKey('activation-password'),
                          controller: _password,
                          validator: _required,
                          obscureText: !_showPassword,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.password],
                          decoration: _decoration(
                            label: 'Password',
                            icon: Icons.lock_outline,
                            suffix: IconButton(
                              tooltip: _showPassword ? 'Hide password' : 'Show password',
                              onPressed: () => setState(
                                () => _showPassword = !_showPassword,
                              ),
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          key: const ValueKey('activation-license-key'),
                          controller: _licenseKey,
                          onChanged: (_) => setState(() {}),
                          validator: (value) =>
                              _required(value) ??
                              (AppEnvironment.normalizeLicense(value) == null
                                  ? 'Enter a valid LD (DEV), LT (TST), or LP (PRD) license key'
                                  : null),
                          autocorrect: false,
                          enableSuggestions: false,
                          inputFormatters: const [_LicenseKeyInputFormatter()],
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                          textInputAction: TextInputAction.next,
                          decoration: _decoration(
                            label: AppEnvironment.pinnedEnvironment != null
                                ? 'License Key (${AppEnvironment.pinnedEnvironment!.licensePrefix})'
                                : 'License Key (LD · LT · LP)',
                            icon: Icons.vpn_key_outlined,
                            hintText: 'LP-XXXX-XXXX / LT-XXXX-XXXX / LD-XXXX-XXXX',
                          ),
                        ),
                        Builder(
                          builder: (context) {
                            final detected = AppEnvironment.licenseEnvironment(
                              _licenseKey.text,
                            );
                            if (detected == null) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 6, left: 4),
                                child: Text(
                                  'Environment auto-detects from prefix: LD = DEV · LT = TST · LP = PRD',
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                ),
                              );
                            }
                            final targetBase = AppEnvironment.approvedBase(detected);
                            return Padding(
                              padding: const EdgeInsets.only(top: 6, left: 4),
                              child: Text(
                                'Target: ${detected.shortLabel} · ${targetBase.host}${targetBase.path}',
                                key: const ValueKey('activation-detected-env'),
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          key: const ValueKey('activation-device-key'),
                          controller: _deviceKey,
                          validator: _validateKey,
                          autocorrect: false,
                          enableSuggestions: false,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: const [
                            _PrefixedKeyInputFormatter('DA'),
                          ],
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: _decoration(
                            label: 'Device Key',
                            icon: Icons.phonelink_lock_outlined,
                            prefixText: 'DA-',
                            hintText: '____-____',
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            key: const ValueKey('activation-error'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  color: colors.onErrorContainer,
                                  size: 20,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: TextStyle(
                                      color: colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            key: const ValueKey('activation-submit'),
                            onPressed: _loading || _requestingSecretRecovery
                                ? null
                                : _submit,
                            icon: _loading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.verified_user_outlined),
                            label: Text(
                              _loading ? 'Activating...' : 'Activate KALLAH',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Your activation keys and encrypted local data stay on this device.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
