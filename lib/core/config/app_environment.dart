import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../activation/secure_device_store.dart';
import 'release_channel.dart';

enum KallahDbEnv {
  dev('dev', 'DEV', 'LD'),
  tst('tst', 'TST', 'LT'),
  prd('prd', 'PRD', 'LP');

  const KallahDbEnv(this.headerValue, this.shortLabel, this.licensePrefix);

  final String headerValue;
  final String shortLabel;
  final String licensePrefix;

  static KallahDbEnv? tryParse(String? raw) {
    final normalized = raw?.trim().toLowerCase();
    for (final env in values) {
      if (env.headerValue == normalized) return env;
    }
    return null;
  }
}

abstract final class AppEnvironment {
  static final buildEnvironment = KallahDbEnv.values.byName(releaseChannel);
  static bool _pinBuildEnvironment = false;
  static KallahDbEnv? get pinnedEnvironment =>
      _pinBuildEnvironment ? buildEnvironment : null;

  static const _legacyPrefKey = 'kallah_db_env';
  static final Uri legacyBaseUri = Uri.parse(
    const String.fromEnvironment(
      'KALLAH_API_BASE_URL',
      defaultValue: 'https://api.kallah.in',
    ),
  );
  static final Uri _root = Uri.parse('https://api.kallah.in');
  static KallahDbEnv _legacyEnvironment = KallahDbEnv.tryParse(
    const String.fromEnvironment('KALLAH_ENV', defaultValue: 'dev'),
  ) ?? KallahDbEnv.dev;

  static final ValueNotifier<KallahDbEnv?> _current = ValueNotifier(null);
  static ValueListenable<KallahDbEnv?> get current => _current;

  /// Dynamic license mode: one universal Windows/Android binary detects
  /// DEV (`LD-*`), TST (`LT-*`), or PRD (`LP-*`) directly from the license key.
  /// Pass `--dart-define=KALLAH_PIN_ENV=true` only if a locked single-channel
  /// build is explicitly desired.
  static const bool _pinByBuildFlag = bool.fromEnvironment(
    'KALLAH_PIN_ENV',
    defaultValue: false,
  );

  static Future<void> load() async {
    _pinBuildEnvironment = _pinByBuildFlag;
    _current.value = _pinBuildEnvironment ? buildEnvironment : null;
    try {
      final prefs = await SharedPreferences.getInstance();
      _legacyEnvironment =
          KallahDbEnv.tryParse(prefs.getString(_legacyPrefKey)) ?? _legacyEnvironment;
    } catch (_) {
      // Retain the previous build default for legacy activation records.
    }
  }

  static KallahDbEnv? licenseEnvironment(String licenseKey) {
    final normalized = licenseKey.trim().toUpperCase().replaceAll('-', '');
    if (normalized.length < 2) return null;
    final prefix = normalized.substring(0, 2);
    for (final environment in KallahDbEnv.values) {
      if (environment.licensePrefix == prefix) return environment;
    }
    return null;
  }

  static String? normalizeLicense(String? raw) {
    final value = (raw ?? '').trim().toUpperCase();
    final expected = pinnedEnvironment;
    final parts = RegExp(
      r'^(LC|LD|LT|LP)?([A-Z0-9]{4})([A-Z0-9]{4})$',
    ).firstMatch(value.replaceAll('-', ''));
    if (parts != null) {
      final prefix = parts[1] ?? expected?.licensePrefix ?? 'LC';
      final marked = licenseEnvironment('$prefix-');
      if (expected != null && marked != null && marked != expected) return null;
      return '$prefix-${parts[2]}-${parts[3]}';
    }
    // Historical fully formatted keys may still exist in a scoped database.
    if (RegExp(r'^[A-Z0-9]{4}(-[A-Z0-9]{4}){3}$').hasMatch(value)) {
      return value;
    }
    return null;
  }

  /// Resolves an environment-scoped SQLCipher filename so DEV, TST, and PRD
  /// databases never collide on the same Windows or Android device while
  /// keeping PRD backwards-compatible with existing production installations.
  static String databaseFileName(
    ActivationSession? session, {
    required String defaultPrdFileName,
  }) {
    final env = KallahDbEnv.tryParse(session?.environment) ??
        pinnedEnvironment ??
        _current.value;
    return switch (env) {
      KallahDbEnv.dev => 'kallah_pos_dev.db',
      KallahDbEnv.tst => 'kallah_pos_tst.db',
      KallahDbEnv.prd || null => defaultPrdFileName,
    };
  }

  static Future<Directory> documentsDirectory() {
    // Windows Documents is shared by all executables. DEV/TST media belongs
    // beside their app data, while PRD retains the existing Documents path.
    final active = pinnedEnvironment ?? _current.value;
    if (Platform.isWindows && active != null && active != KallahDbEnv.prd) {
      return getApplicationSupportDirectory();
    }
    return getApplicationDocumentsDirectory();
  }

  static Uri approvedBase(KallahDbEnv environment) => switch (environment) {
    KallahDbEnv.dev => localDevEnabled ? localIdentity : _root.replace(path: '/dev'),
    KallahDbEnv.tst => _root.replace(path: '/tst'),
    KallahDbEnv.prd => _root.replace(path: '/prd'),
  };

  // A local MariaDB database has a separate activation identity even though
  // it shares the DEV license format and wire header.
  static final Uri localIdentity = Uri.parse('https://local-dev.kallah.invalid/dev');
  static const _localUrl = String.fromEnvironment('KALLAH_LOCAL_DEV_URL');
  static bool get localDevEnabled =>
      kDebugMode &&
      (pinnedEnvironment == null || buildEnvironment == KallahDbEnv.dev) &&
      _localUrl.isNotEmpty;

  @visibleForTesting
  static Uri debugTransportBase(Uri canonical, String raw, {required bool debug}) {
    if (!debug || raw.isEmpty) {
      if (canonical == localIdentity) {
        throw StateError('LOCAL DEV activation requires a configured local debug build');
      }
      return canonical;
    }
    if (canonical != localIdentity) {
      throw StateError('Use a fresh LOCAL DEV activation; hosted activation cannot be reused');
    }
    final local = Uri.parse(raw);
    final parts = local.host.split('.');
    final octets = parts.map(int.tryParse).toList();
    final validIp = parts.length == 4 &&
        octets.every((n) => n != null && n >= 0 && n <= 255);
    final privateIp = validIp && (
        local.host == '127.0.0.1' || octets[0] == 10 ||
        (octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31) ||
        (octets[0] == 192 && octets[1] == 168));
    if (local.scheme != 'https' || !privateIp || !local.hasPort ||
        local.port < 1024 || local.port > 65535 || local.path != '/dev' ||
        local.userInfo.isNotEmpty || local.hasQuery || local.hasFragment) {
      throw const FormatException('Local DEV requires a private IPv4 HTTPS /dev URL');
    }
    return local;
  }

  static Uri activationBase(KallahDbEnv? environment) {
    final pinned = pinnedEnvironment;
    if (pinned != null) {
      if (environment != pinned) {
        throw StateError('License must match the ${pinned.shortLabel} build');
      }
      return approvedBase(pinned);
    }
    if (localDevEnabled && environment == KallahDbEnv.dev) {
      return approvedBase(KallahDbEnv.dev);
    }
    if (environment != null) {
      return approvedBase(environment);
    }
    return legacyBaseUri;
  }

  static bool usesPreviousProductionRoot(ActivationSession session) =>
      session.environment == KallahDbEnv.prd.headerValue &&
      session.apiBaseUrl == _root.toString();

  static void showSession(ActivationSession? session) {
    _current.value = pinnedEnvironment ??
        KallahDbEnv.tryParse(session?.environment ?? session?.legacyEnvironment);
  }

  static ActivationSession pinLegacySession(ActivationSession session) {
    if (pinnedEnvironment == KallahDbEnv.prd && usesPreviousProductionRoot(session)) {
      return session.copyWith(apiBaseUrl: approvedBase(KallahDbEnv.prd).toString());
    }
    if (pinnedEnvironment != null) return session;
    if (session.apiBaseUrl != null) return session;
    return session.copyWith(
      apiBaseUrl: legacyBaseUri.toString(),
      legacyEnvironment: _legacyEnvironment.headerValue,
    );
  }

  static Uri sessionBase(ActivationSession session) {
    final raw = session.apiBaseUrl;
    final environment = KallahDbEnv.tryParse(session.environment);
    final pinned = pinnedEnvironment;
    if (pinned != null) {
      final approved = approvedBase(pinned);
      if (environment == pinned &&
          (raw == approved.toString() ||
              (pinned == KallahDbEnv.prd && usesPreviousProductionRoot(session)))) {
        return approved;
      }
      throw StateError('Saved activation does not match this ${pinned.shortLabel} build');
    }
    if (session.environment != null && environment == null) {
      throw StateError('Invalid saved activation environment');
    }
    if (localDevEnabled && (environment != KallahDbEnv.dev || raw != localIdentity.toString())) {
      throw StateError('Hosted activation cannot be used with LOCAL DEV. Use a fresh test installation.');
    }
    if (!localDevEnabled && raw == localIdentity.toString()) {
      throw StateError('LOCAL DEV activation cannot be used on hosting. Use a fresh installation.');
    }
    if (usesPreviousProductionRoot(session)) {
      return _root;
    }
    final approved = environment == null
        ? legacyBaseUri
        : approvedBase(environment);
    if ((environment != null || raw != null) && raw != approved.toString()) {
      throw StateError('Invalid saved activation API URL');
    }
    return approved;
  }

  static Map<String, String> sessionHeaders(ActivationSession session) {
    final pinned = pinnedEnvironment;
    if (pinned != null) {
      sessionBase(session);
      return {'X-Kallah-Env': pinned.headerValue};
    }
    final value = session.environment ??
        session.legacyEnvironment ??
        (session.apiBaseUrl == null ? _legacyEnvironment.headerValue : null);
    if (value == null) return const {};
    final parsed = KallahDbEnv.tryParse(value);
    if (parsed == null) throw StateError('Invalid saved database environment');
    return {'X-Kallah-Env': parsed.headerValue};
  }

  static bool sameRoute(ActivationSession first, ActivationSession second) =>
      sessionBase(first) == sessionBase(second) &&
      sessionHeaders(first)['X-Kallah-Env'] ==
          sessionHeaders(second)['X-Kallah-Env'];

  static Uri transportBase(Uri base) =>
      debugTransportBase(base, _localUrl, debug: localDevEnabled);

  static Uri endpoint(
    Uri base,
    String path, {
    Map<String, String>? query,
  }) {
    final pinned = pinnedEnvironment;
    if (pinned != null && base != approvedBase(pinned)) {
      throw StateError('API URL does not match this ${pinned.shortLabel} build');
    }
    final relative = Uri.parse(path);
    if (base.scheme != 'https' ||
        base.host.isEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        base.userInfo.isNotEmpty ||
        !path.startsWith('/api/v1/') ||
        !relative.path.startsWith('/api/v1/') ||
        relative.hasAuthority ||
        relative.hasQuery ||
        relative.hasFragment ||
        path.split('/').map(Uri.decodeComponent).any(
          (segment) => segment == '.' || segment == '..',
        )) {
      throw const FormatException('Invalid KALLAH API endpoint');
    }
    if (!kDebugMode && (base.host != _root.host || base.port != 443 ||
        !['', '/', '/dev', '/tst', '/prd'].contains(base.path))) {
      throw const FormatException('Release API must use the approved hosting origin');
    }
    final transport = transportBase(base);
    final prefix = transport.path.endsWith('/')
        ? transport.path.substring(0, transport.path.length - 1)
        : transport.path;
    return transport.replace(path: '$prefix${relative.path}', queryParameters: query);
  }

  static Future<http.Response> send(
    http.Client client,
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) async {
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers.addAll(headers);
    if (body != null) request.body = body;
    return http.Response.fromStream(await client.send(request));
  }
}
