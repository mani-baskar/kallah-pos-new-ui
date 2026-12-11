import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/kallah_app.dart';
import 'core/config/app_environment.dart';

/// KALLAH POS v2 Entry Point (Windows Desktop & Android Mobile).
///
/// Environment (`DEV` / `TST` / `PRD`) is resolved dynamically from the
/// entered license key (`LD-*` / `LT-*` / `LP-*`) inside [AppEnvironment].
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppEnvironment.localDevEnabled) {
    const ca = String.fromEnvironment('KALLAH_LOCAL_DEV_CA_B64');
    if (ca.isEmpty) {
      throw StateError('Local DEV requires the trusted local HTTPS CA');
    }
    SecurityContext.defaultContext.setTrustedCertificatesBytes(base64Decode(ca));
    debugPrint('KALLAH local DEV transport enabled (HTTPS)');
  }
  await AppEnvironment.load();
  if (!kIsWeb && Platform.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  runApp(const KallahApp());
}
