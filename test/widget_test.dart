import 'dart:convert';
import 'dart:io';

import 'package:app_kallah_pos/activation/Page.dart';
import 'package:app_kallah_pos/activation/activation_service.dart';
import 'package:app_kallah_pos/Secret Page/secret_page.dart';
import 'package:app_kallah_pos/app.dart';
import 'package:app_kallah_pos/core/database/app_database.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The in-memory async mock is part of shared_preferences' test platform API.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:app_kallah_pos/core/common/app_data_provider.dart';
import 'package:app_kallah_pos/core/common/sync/system_sync/system_sync_engine.dart';
import 'package:app_kallah_pos/features/dashboard/dashboard_page.dart';
import 'package:app_kallah_pos/features/administration/administration_page.dart';
import 'package:app_kallah_pos/features/administration/data_management_page.dart';
import 'package:app_kallah_pos/features/administration/access_security_page.dart';
import 'package:app_kallah_pos/features/administration/license_devices_page.dart';
import 'package:app_kallah_pos/ui_kit/ui_kit.dart';
import 'package:app_kallah_pos/menu/menu_drawer.dart';
import 'package:app_kallah_pos/menu/menu_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows focus loss keeps sync active; hidden and Android inactive pause', () {
    for (final platform in TargetPlatform.values) {
      expect(KallahApp.keepsSyncRunning(AppLifecycleState.resumed, platform), isTrue);
      expect(KallahApp.keepsSyncRunning(AppLifecycleState.inactive, platform),
          platform == TargetPlatform.windows);
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.detached]) {
        expect(KallahApp.keepsSyncRunning(state, platform), isFalse);
      }
    }
  });

  setUp(() {
    rootBundle.clear();
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  });

  testWidgets('Activation page requests all four required credentials',
      (WidgetTester tester) async {
    final service = ActivationService();
    await tester.pumpWidget(
      MaterialApp(
        home: ActivationPage(
          service: service,
          onActivated: (_) async {},
        ),
      ),
    );

    expect(find.byKey(const ValueKey('activation-username')), findsOneWidget);
    expect(find.byKey(const ValueKey('activation-password')), findsOneWidget);
    expect(find.byKey(const ValueKey('activation-license-key')), findsOneWidget);
    expect(find.byKey(const ValueKey('activation-device-key')), findsOneWidget);
    expect(find.text('KALLAH POS'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('activation-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsNWidgets(4));
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  test('AppDatabase uses SQLCipher and rejects a wrong per-device key',
      () async {
    sqfliteFfiInit();
    final directory =
        await Directory.systemTemp.createTemp('kallah_sqlcipher_test_');
    final databasePath = path.join(directory.path, 'kallah.db');
    final correctKey =
        base64UrlEncode(List<int>.generate(32, (index) => index + 1));
    final wrongKey =
        base64UrlEncode(List<int>.generate(32, (index) => 255 - index));

    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: databasePath,
      databaseKey: correctKey,
    );

    try {
      final opened = await database.open();
      final cipher = await opened.rawQuery('PRAGMA cipher_version');
      expect(cipher, isNotEmpty);
      expect(cipher.first.values.first, isA<String>());
      final tables = await opened.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
      );
      expect(tables.length, greaterThanOrEqualTo(25));
    } finally {
      await database.close();
    }

    final wrongDatabase = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: databasePath,
      databaseKey: wrongKey,
    );
    try {
      await expectLater(wrongDatabase.open(), throwsA(anything));
    } finally {
      await wrongDatabase.close();
      await directory.delete(recursive: true);
    }
  });
  testWidgets('15-module UI loads with bottom navigation and layout',
      (WidgetTester tester) async {
    // மொபைல் screen-க்கு ஏற்ற அளவு.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('hub-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey('kallah-header-logo')), findsOneWidget);
    expect(find.byKey(const ValueKey('hub-more')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('hub-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-exit')), findsOneWidget);
    expect(find.byKey(const ValueKey('kallah-app-version')), findsNothing);
    expect(find.byKey(const ValueKey('menu-test')), findsNothing);
    expect(find.text('Device Role'), findsNothing);
    expect(find.text('Not assigned'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();

    // Layout screen-ல் எட்டு themes-உம் icon arrange option-உம் இருக்க வேண்டும்.
    for (final name in [
      'coral',
      'sunrise',
      'ocean',
      'orchid',
      'midnightGold',
      'mochaLatte',
      'silverMist',
      'sakuraRose',
    ]) {
      expect(find.byKey(ValueKey('theme-$name')), findsOneWidget);
    }
    final rearrange = find.byKey(const ValueKey('layout-icon-rearrange'));
    await tester.scrollUntilVisible(rearrange, 160.0);
    await tester.pumpAndSettle();
    await tester.tap(rearrange);
    await tester.pumpAndSettle();

    // More fixed; மற்ற icons-ஐ மாற்றிக் கொள்ளலாம்.
    expect(find.text('More'), findsWidgets);
    expect(find.byKey(const ValueKey('save-layout')), findsOneWidget);
  });


  testWidgets('More About identifies KALLAH POS developer and support',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('hub-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-about')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-about')));
    await tester.pumpAndSettle();
    expect(find.text('About KALLAH POS'), findsOneWidget);
    expect(find.text('Developed by'), findsOneWidget);
    expect(find.text('dnatechy'), findsOneWidget);
    expect(find.text('https://kallah.in'), findsOneWidget);
    expect(find.text('support@dnatechy.com'), findsOneWidget);
    expect(find.byKey(const ValueKey('about-developer-link')), findsOneWidget);
    expect(find.byKey(const ValueKey('about-website-link')), findsOneWidget);
    expect(find.byKey(const ValueKey('about-email-link')), findsOneWidget);
    expect(find.text('Version:'), findsOneWidget);
    final context = tester.element(find.byKey(const ValueKey('about-website-link')));
    final accent = Theme.of(context).colorScheme.primary;
    for (final key in ['about-developer-link', 'about-website-link', 'about-email-link']) {
      final button = tester.widget<TextButton>(find.byKey(ValueKey(key)));
      expect(button.style!.foregroundColor!.resolve({}), accent);
      expect(button.onPressed, isNotNull);
    }
  });


  testWidgets('Header notifications open the animated right drawer and Help opens Test Page',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('notifications-button')), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byKey(const ValueKey('help-button')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('notifications-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notifications-drawer')), findsOneWidget);
    expect(find.text('No notifications'), findsOneWidget);
    expect(find.byKey(const ValueKey('notifications-clear-all')), findsOneWidget);
    final notificationDrawer = tester.widget<Drawer>(
      find.byKey(const ValueKey('notifications-drawer')),
    );
    final notificationShape =
        notificationDrawer.shape! as RoundedRectangleBorder;
    final notificationRadius =
        notificationShape.borderRadius as BorderRadius;
    expect(notificationRadius.topLeft, const Radius.circular(26));
    expect(notificationRadius.bottomLeft, const Radius.circular(26));
    // The themed header starts at the drawer top, not below a white SafeArea.
    final notificationSafeArea = tester.widget<SafeArea>(
      find.descendant(
        of: find.byKey(const ValueKey('notifications-drawer')),
        matching: find.byType(SafeArea),
      ).first,
    );
    expect(notificationSafeArea.top, isFalse);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('notifications-header'))).dy,
      tester.getTopLeft(find.byKey(const ValueKey('notifications-drawer'))).dy,
    );
    final notificationHeader = tester.widget<Container>(
      find.byKey(const ValueKey('notifications-header')),
    );
    expect((notificationHeader.decoration! as BoxDecoration).gradient,
        isA<LinearGradient>());
    await tester.tap(find.byKey(const ValueKey('notifications-close')));
    await tester.pumpAndSettle();

    final subtitle = tester.widget<Text>(
      find.byKey(const ValueKey('kallah-header-subtitle')),
    );
    expect(subtitle.style?.fontSize, 12);
    expect(subtitle.style?.fontWeight, FontWeight.w500);

    await tester.tap(find.byKey(const ValueKey('hub-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-test')), findsNothing);
    await tester.longPress(find.byKey(const ValueKey('menu-about')));
    await tester.pumpAndSettle();
    expect(find.text('KALLAH UI Templates · Test'), findsOneWidget);
    expect(find.byKey(const ValueKey('test-template-button-0')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Added themes apply one dark and three light palettes',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();

    const expected = <String, Brightness>{
      'midnightGold': Brightness.dark,
      'mochaLatte': Brightness.light,
      'silverMist': Brightness.light,
      'sakuraRose': Brightness.light,
    };
    const backgrounds = <String, Color>{
      'midnightGold': Color(0xFF171614),
      'mochaLatte': Color(0xFFFBF6EF),
      'silverMist': Color(0xFFF4F6F8),
      'sakuraRose': Color(0xFFFFF6F8),
    };
    const cardSurfaces = <String, Color>{
      'midnightGold': Color(0xFF2B2822),
      'mochaLatte': Color(0xFFFFFCF8),
      'silverMist': Colors.white,
      'sakuraRose': Color(0xFFFFFCFD),
    };

    for (final entry in expected.entries) {
      final card = find.byKey(ValueKey('theme-${entry.key}'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();

      final theme = Theme.of(tester.element(card));
      expect(theme.brightness, entry.value);
      expect(theme.scaffoldBackgroundColor, backgrounds[entry.key]);
      expect(theme.colorScheme.surface, backgrounds[entry.key]);
      expect(theme.cardColor, cardSurfaces[entry.key]);
      expect(theme.colorScheme.surfaceContainerLow, cardSurfaces[entry.key]);
      expect(theme.colorScheme.onPrimary, Colors.white);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Shared main header uses selected-theme gradient on mobile and desktop',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    void expectMainHeader({Color? primary}) {
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.primary, isTrue); // Includes the top system-bar inset.
      expect(appBar.foregroundColor, Colors.white);
      expect(appBar.systemOverlayStyle?.statusBarColor, Colors.transparent);
      expect(appBar.systemOverlayStyle?.statusBarIconBrightness, Brightness.light);

      final background = appBar.flexibleSpace;
      expect(background, isA<DecoratedBox>());
      final decoration = (background! as DecoratedBox).decoration as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      final scheme = Theme.of(tester.element(find.byType(AppBar))).colorScheme;
      expect(gradient.begin, Alignment.topLeft);
      expect(gradient.end, Alignment.bottomRight);
      expect(gradient.colors.first, scheme.primary);
      expect(gradient.colors.first, appBar.backgroundColor);
      expect(gradient.colors.last, Color.lerp(scheme.primary, scheme.secondary, 0.65));
      if (primary != null) expect(gradient.colors.first, primary);
    }

    expectMainHeader();

    // Selecting an existing Layout preset must recolor the shared header,
    // without a separate hardcoded Dashboard color.
    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-orchid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expectMainHeader(primary: const Color(0xFF7938B1));
    expect(find.byKey(const ValueKey('hub-more')), findsOneWidget);

    // The common AppBar should retain its gradient at Windows-sized widths.
    tester.view.physicalSize = const Size(1152, 768);
    await tester.pumpAndSettle();
    expectMainHeader(primary: const Color(0xFF7938B1));
    expect(tester.takeException(), isNull);
  });

  test('Dashboard Quick Access preferences stay isolated by branch and user',
      () async {
    final previousPreferencesPlatform =
        SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    addTearDown(() {
      SharedPreferencesAsyncPlatform.instance = previousPreferencesPlatform;
    });
    final provider = AppDataProvider(
      preferences: SharedPreferencesAsync(),
    );
    const branchOneUserOne = <String, Object?>{
      'branch_uid': 'branch-one',
      'user_uid': 'user-11',
    };
    const branchOneUserTwo = <String, Object?>{
      'branch_uid': 'branch-one',
      'user_uid': 'user-12',
    };
    const branchTwoUserOne = <String, Object?>{
      'branch_uid': 'branch-two',
      'user_uid': 'user-11',
    };

    await provider.write(
      'ui.dashboard.quick_access',
      data: const ['sales.open', 'cash.open_register'],
      params: branchOneUserOne,
    );
    await provider.write(
      'ui.dashboard.quick_access_style',
      data: 'large_cards',
      params: branchOneUserOne,
    );

    expect(
      await provider.read(
        'ui.dashboard.quick_access',
        params: branchOneUserOne,
      ),
      ['sales.open', 'cash.open_register'],
    );
    expect(
      await provider.read(
        'ui.dashboard.quick_access',
        params: branchOneUserTwo,
      ),
      isNull,
    );
    expect(
      await provider.read(
        'ui.dashboard.quick_access',
        params: branchTwoUserOne,
      ),
      isNull,
    );
    expect(
      await provider.read(
        'ui.dashboard.quick_access_style',
        params: branchOneUserOne,
      ),
      'large_cards',
    );
    await expectLater(
      provider.read('ui.dashboard.quick_access'),
      throwsStateError,
    );
  });

  testWidgets('Dashboard has the two approved submodules in a fixed order',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DashboardPage.testing())),
    );
    await tester.pumpAndSettle();

    final navigation = tester.widget<UiSubModuleNavigation<void>>(
      find.byKey(const ValueKey('dashboard-submodules')),
    );
    expect(
      navigation.items.map((item) => item.id).toList(),
      ['quick_access', 'kpi_trends'],
    );
    expect(navigation.reorderable, isFalse);
    expect(navigation.selectedId, 'kpi_trends');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard reads three periods and KPI values from JSON',
      (WidgetTester tester) async {
    // Dashboard data: JSON assets மட்டும்; SQLite/API mock தேவையில்லை.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DashboardPage.testing())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Overall Sales'), findsOneWidget);
    expect(find.text('₹6,353.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-kpi-Collections')), findsOneWidget);

    final selector = find.byType(DropdownButtonFormField<String>);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    expect(find.text('₹1,142.00'), findsWidgets);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 30 Days').last);
    await tester.pumpAndSettle();
    expect(find.text('₹28,540.00'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey('dashboard-list')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dashboard-trend-plot')), findsOneWidget);
  });


  testWidgets('Redesigned dashboard keeps sourced KPIs and trend selection',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DashboardPage.testing())),
    );
    await tester.pumpAndSettle();

    // Featured, supporting and full-width cash cards reuse the same JSON.
    expect(find.byKey(const ValueKey('dashboard-kpi-Overall Sales')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-kpi-UPI Bills · Saved')), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-kpi-Cash drawer')), findsOneWidget);
    expect(find.text('₹6,353.00'), findsOneWidget);
    expect(find.text('₹5,000.00'), findsOneWidget);
    expect(find.text('+12.4%'), findsNothing); // No invented growth metric.
    expect(find.byKey(const ValueKey('dashboard-refresh')), findsOneWidget);

    // The existing painter and previous/next controls remain interactive.
    final previous = find.byTooltip('Previous trend point');
    await tester.scrollUntilVisible(
      previous,
      220.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('₹1,068.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('dashboard-trend-plot')), findsOneWidget);
  });

  testWidgets('Dashboard KPI icon sizes remain readable on mobile',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DashboardPage.testing())),
    );
    await tester.pumpAndSettle();

    final heroIcon = find.descendant(
      of: find.byKey(const ValueKey('dashboard-kpi-Overall Sales')),
      matching: find.byIcon(Icons.storefront_rounded),
    );
    expect(tester.widget<Icon>(heroIcon).size, 36);

    final upiIcon = find.descendant(
      of: find.byKey(const ValueKey('dashboard-kpi-UPI Bills · Saved')),
      matching: find.byIcon(Icons.qr_code_2_outlined),
    );
    expect(tester.widget<Icon>(upiIcon).size, 35);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dashboard-kpi-Cash drawer')),
      160.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final cashIcon = find.descendant(
      of: find.byKey(const ValueKey('dashboard-kpi-Cash drawer')),
      matching: find.byIcon(Icons.point_of_sale_outlined),
    );
    expect(tester.widget<Icon>(cashIcon).size, 37);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KPI cards show title first, icon and value second, description last',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DashboardPage.testing())),
    );
    await tester.pumpAndSettle();

    final upi = find.byKey(const ValueKey('dashboard-kpi-UPI Bills · Saved'));
    final icon = find.descendant(
      of: upi,
      matching: find.byIcon(Icons.qr_code_2_outlined),
    );
    final title = find.text('UPI Bills · Saved');
    final value = find.text('₹5,000.00');
    final description = find.text('Local UPI · payment not verified');

    expect(tester.widget<Icon>(icon).size, 35);
    // Title has its own full-width row above both columns.
    expect(tester.getRect(title).bottom, lessThan(tester.getRect(icon).top));
    expect(tester.getRect(title).bottom, lessThan(tester.getRect(value).top));
    expect(tester.getRect(title).left, lessThan(tester.getRect(icon).left));
    // Icon and value share the middle row; neither is pushed below the other.
    expect(tester.getRect(icon).right, lessThan(tester.getRect(value).left));
    expect(tester.getRect(icon).center.dy,
        closeTo(tester.getRect(value).center.dy, 2.0));
    // Full-width description stays at the bottom of the card.
    expect(tester.getRect(description).top, greaterThan(tester.getRect(icon).bottom));
    expect(tester.getRect(description).left, lessThan(tester.getRect(icon).left));
    expect(find.text('₹6,353.00'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The three existing summary cards below the trend are taller with
    // larger icons; the underlying KPI values remain unchanged.
    final summary = find.byKey(const ValueKey('dashboard-summary-Sales Bills'));
    await tester.scrollUntilVisible(
      summary,
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(tester.getSize(summary).height, greaterThanOrEqualTo(116));
    final summaryIcon = find.descendant(
      of: summary,
      matching: find.byIcon(Icons.receipt_long_outlined),
    );
    expect(tester.widget<Icon>(summaryIcon).size, 34);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard keeps KPI & Trends hidden until authentication',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DashboardPage.testing(privacyUnlocked: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('KPI & Trends is protected'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dashboard-sensitive-content')),
      findsNothing,
    );
    expect(find.text('Overall Sales'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dashboard privacy unlocks after OS authentication and hides after 30 seconds',
      (WidgetTester tester) async {
    var authenticationCalls = 0;
    await tester.pumpWidget(
      KallahApp.testing(
        authenticatePrivacy: () async {
          authenticationCalls++;
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('KPI & Trends is protected'), findsOneWidget);
    await tester.tap(find.text('Unlock KPI & Trends'));
    await tester.pumpAndSettle();

    expect(authenticationCalls, 1);
    expect(find.text('KPI & Trends is protected'), findsNothing);
    expect(find.text('₹6,353.00'), findsOneWidget);

    await tester.pump(const Duration(seconds: 29));
    expect(find.text('KPI & Trends is protected'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('KPI & Trends is protected'), findsOneWidget);
  });

  testWidgets('Failed or cancelled dashboard authentication stays hidden',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      KallahApp.testing(authenticatePrivacy: () async => false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Unlock KPI & Trends'));
    await tester.pumpAndSettle();

    expect(find.text('KPI & Trends is protected'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dashboard-sensitive-content')),
      findsNothing,
    );
    expect(find.text('₹6,353.00'), findsNothing);
  });

  testWidgets('Dashboard privacy hides immediately on app background or screen lock',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      KallahApp.testing(authenticatePrivacy: () async => true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock KPI & Trends'));
    await tester.pumpAndSettle();

    expect(find.text('KPI & Trends is protected'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('KPI & Trends is protected'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('KPI & Trends is protected'), findsOneWidget);
  });

  testWidgets('Dashboard screen activity restarts the 30-second privacy idle timer',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      KallahApp.testing(authenticatePrivacy: () async => true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock KPI & Trends'));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 20));
    await tester.tap(find.byKey(const ValueKey('dashboard-refresh')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('KPI & Trends is protected'), findsNothing);

    await tester.pump(const Duration(seconds: 10));
    expect(find.text('KPI & Trends is protected'), findsOneWidget);
  });

  testWidgets('Common provider reads modules, business and dashboard data',
      (WidgetTester tester) async {
    final provider = AppDataProvider();

    final moduleData = await provider.read('modules');
    expect(moduleData, isA<List<Map<String, dynamic>>>());
    final modules = moduleData as List<Map<String, dynamic>>;
    expect(modules.length, 15);
    expect(modules.any((m) => m['id'] == 'dashboard'), isTrue);

    final business = await provider.read('business');
    expect(business, isA<Map<String, dynamic>>());
    expect((business as Map<String, dynamic>)['name'], isNotEmpty);

    final dashboardData = await provider.read('dashboard');
    expect(dashboardData, isA<Map<String, dynamic>>());
    final periods =
        (dashboardData as Map<String, dynamic>)['dashboard']['periods']
            as Map<String, dynamic>;
    expect(periods.keys, containsAll(['today', 'last_7_days', 'last_30_days']));

    // JSON assets read-only; business write must fail clearly.
    await expectLater(
      provider.write('sales', data: {'amount': 100}),
      throwsA(isA<UnsupportedError>()),
    );
  });


  testWidgets('Premium drawer preserves active modules, footer, and exit confirmation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();

    final drawer = tester.widget<Drawer>(find.byKey(const ValueKey('menu-drawer')));
    expect(drawer.width, 300);
    final shape = drawer.shape! as RoundedRectangleBorder;
    final radius = shape.borderRadius as BorderRadius;
    expect(radius.topRight, const Radius.circular(26));
    expect(radius.bottomRight, const Radius.circular(26));
    expect(find.byKey(const ValueKey('drawer-header-gradient')), findsOneWidget);
    // Regression: the decorative wave starts at the drawer's top edge;
    // SafeArea must not insert a white strip above it.
    final drawerSafeArea = tester.widget<SafeArea>(
      find.descendant(
        of: find.byKey(const ValueKey('menu-drawer')),
        matching: find.byType(SafeArea),
      ).first,
    );
    expect(drawerSafeArea.top, isFalse);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('drawer-header-gradient'))).dy,
      tester.getTopLeft(find.byKey(const ValueKey('menu-drawer'))).dy,
    );
    expect(find.text('YOUR SHOP'), findsOneWidget);
    expect(find.byKey(const ValueKey('module-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-exit')), findsOneWidget);

    final activeTile = tester.widget<Ink>(
      find.byKey(const ValueKey('drawer-tile-dashboard')),
    );
    final activeDecoration = activeTile.decoration! as BoxDecoration;
    expect(activeDecoration.gradient, isA<LinearGradient>());

    await tester.tap(find.byTooltip('Close menu'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR SHOP'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu-exit')));
    await tester.pumpAndSettle();
    expect(find.text('Exit KALLAH?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows starts expanded and tablet sidebar keeps manual themed toggles',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
    tester.view.physicalSize = const Size(1152, 768);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
    expect(sidebar, findsOneWidget);
    if (Theme.of(tester.element(sidebar)).platform == TargetPlatform.windows) {
      expect(tester.getSize(sidebar).width, 300);
      expect(find.byKey(const ValueKey('compact-sidebar')), findsNothing);
      expect(find.byKey(const ValueKey('drawer-header-gradient')), findsOneWidget);
      await tester.tap(find.byTooltip('Close menu'));
      await tester.pumpAndSettle();
    }
    expect(tester.getSize(sidebar).width, 76);
    expect(find.byKey(const ValueKey('compact-sidebar')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-about')), findsOneWidget);
    expect(find.byKey(const ValueKey('hub-more')), findsNothing);
    expect(find.byKey(const ValueKey('open-drawer')), findsNothing);
    expect(find.byKey(const ValueKey('drawer-header-gradient')), findsNothing);

    // No duplicate hamburger in the tablet / Windows AppBar.
    final appBar = tester.widget<AppBar>(find.byType(AppBar).first);
    expect(appBar.leading, isNull);
    expect(appBar.automaticallyImplyLeading, isFalse);
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);

    // Hamburger replaces the compact sidebar logo and opens the full menu.
    await tester.tap(find.byKey(const ValueKey('sidebar-expand')));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 300);
    expect(find.byKey(const ValueKey('compact-sidebar')), findsNothing);
    expect(find.byKey(const ValueKey('drawer-header-gradient')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-exit')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-about')), findsOneWidget);
    expect(find.text('Device Role'), findsNothing);
    expect(find.text('Not assigned'), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-test')), findsNothing);
    expect(tester.getSize(find.byKey(const ValueKey('menu-layout'))).height, lessThan(48));
    expect(tester.getSize(find.byKey(const ValueKey('menu-exit'))).height, lessThan(48));
    expect(tester.getSize(find.byKey(const ValueKey('menu-about'))).height, lessThan(48));

    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-orchid')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    final header = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('drawer-header-gradient')),
    );
    final gradient = (header.decoration as BoxDecoration).gradient as LinearGradient;
    expect(gradient.colors.first,
        const Color(0xFF7938B1).withValues(alpha: 0.23));
    expect(find.byKey(const ValueKey('drawer-tile-dashboard')), findsOneWidget);

    // Keep the existing branded header spacing and theme-coloured POS label.
    final brand = tester.widget<Row>(
      find.byKey(const ValueKey('drawer-brand-lockup')),
    );
    expect(brand.mainAxisSize, MainAxisSize.min);
    final kallahLabel = find.text('KALLAH');
    final posLabel = find.text('POS');
    expect(kallahLabel, findsOneWidget);
    expect(posLabel, findsOneWidget);
    expect((brand.children[1] as SizedBox).width, 8);
    expect(
      tester.getRect(posLabel).left - tester.getRect(kallahLabel).right,
      greaterThan(5),
    );
    expect(tester.widget<Text>(posLabel).style!.color,
        const Color(0xFF7938B1));

    await tester.tap(find.byTooltip('Close menu'));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 76);
    expect(find.byKey(const ValueKey('open-drawer')), findsNothing);
    expect(find.byKey(const ValueKey('compact-sidebar')), findsOneWidget);

    // Narrower tablet-size layout still uses the persistent collapsed sidebar.
    tester.view.physicalSize = const Size(600, 768);
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 76);
    await tester.tap(find.byKey(const ValueKey('sidebar-expand')));
    await tester.pumpAndSettle();
    expect(tester.getSize(sidebar).width, 300);
    expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });


  testWidgets('More drawer KALLAH POS triggers only on 10 consecutive taps',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var triggers = 0;
    await tester.pumpWidget(
      KallahApp.testing(onSecretAccessTriggered: () => triggers++),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();

    final target = find.byKey(
      const ValueKey('drawer-secret-access-trigger'),
    );
    expect(target, findsOneWidget);

    for (var i = 0; i < 9; i++) {
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(triggers, 0);

    await tester.tap(target);
    await tester.pump();
    expect(triggers, 1);

    // A pause resets the sequence; isolated taps cannot trigger access.
    await tester.pump(const Duration(seconds: 5));
    for (var i = 0; i < 9; i++) {
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(triggers, 1);
  });

  testWidgets('Secret Page opens only after the OTP verifier accepts the code',
      (WidgetTester tester) async {
    var verifiedCode = '';
    final challenge = SecretAccessChallenge(
      requestId: 'test-request',
      expiresAt: DateTime.now().toUtc().add(const Duration(seconds: 90)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SecretAccessPage(
          challenge: challenge,
          onVerify: (code) async {
            verifiedCode = code;
          },
        ),
      ),
    );
    expect(find.byKey(const ValueKey('secret-page')), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('secret-access-code')),
      '0123',
    );
    await tester.tap(find.byKey(const ValueKey('secret-access-verify')));
    await tester.pumpAndSettle();

    expect(verifiedCode, '0123');
    expect(find.byKey(const ValueKey('secret-page')), findsOneWidget);
  });

  testWidgets('Wrong OTP or unavailable internet never opens Secret Page',
      (WidgetTester tester) async {
    final challenge = SecretAccessChallenge(
      requestId: 'test-request',
      expiresAt: DateTime.now().toUtc().add(const Duration(seconds: 90)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SecretAccessPage(
          challenge: challenge,
          onVerify: (_) async {
            throw const ActivationException(
              'Internet connection required or OTP is invalid.',
            );
          },
        ),
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('secret-access-code')),
      '9999',
    );
    await tester.tap(find.byKey(const ValueKey('secret-access-verify')));
    await tester.pumpAndSettle();

    expect(
      find.text('Internet connection required or OTP is invalid.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('secret-page')), findsNothing);
  });

  test('SQLite outbox and inbound PULL are atomic and do not echo', () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('kallah_sync_');
    final databasePath = path.join(directory.path, 'sync.db');
    final key = base64UrlEncode(List<int>.generate(32, (i) => i + 1));
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: databasePath,
      databaseKey: key,
      deviceId: 7,
      branchUid: 'branch-1',
      tenantUid: 'tenant-1',
    );

    try {
      final db = await database.open();
      await db.insert('org_branches', {
        'branch_uid': 'branch-1',
        'tenant_uid': 'tenant-1',
        'branch_code': 'B1',
        'name': 'Tea Shop',
        'business_type': 'tea',
      });
      expect(await db.query('syn_queue'), isEmpty);
      final localBranch = (await db.query('org_branches')).single['branch_id'];
      await db.insert('mst_parties', {
        'party_uid':'party-1','tenant_uid':'tenant-1','branch_id':localBranch,
        'party_type':'CUSTOMER','party_name':'Tea Shop',
      });
      var queued = await db.query('syn_queue', orderBy: 'id ASC');
      expect(queued.length, 1);
      expect(queued.first['direction'], 'PUSH');
      expect(queued.first['status'], 'PENDING');

      await db.update(
        'mst_parties',
        {'party_name': 'Tea and Coffee'},
        where: 'party_uid=?',
        whereArgs: ['party-1'],
      );
      queued = await db.query('syn_queue', orderBy: 'id ASC');
      expect(queued.length, 2);
      final firstUid = queued.first['event_uid'] as String;
      final secondUid = queued.last['event_uid'] as String;
      await database.acknowledgePush(firstUid);
      var party = (await db.query('mst_parties')).single;
      expect(party['sync_status'], 'NOT_SYNCED');

      await database.acknowledgePush(secondUid);
      party = (await db.query('mst_parties')).single;
      expect(party['sync_status'], 'SYNCED');

      final applied = await database.applyPulledEvent(
        eventUid: 'remote-event-1',
        tableName: 'mst_parties',
        recordUid: 'party-1',
        sourceDeviceUid: '8',
        sourceBranchUid: 'branch-1',
        serverSequence: 1,
        changes: {
          'op': 'UPDATE',
          'old': {'party_name': 'Tea and Coffee'},
          'new': {'party_name': 'Coffee Shop'},
        },
      );
      expect(applied, isTrue);
      expect(await database.lastPulledSequence(), 1);
      party = (await db.query('mst_parties')).single;
      expect(party['party_name'], 'Coffee Shop');
      expect(party['sync_status'], 'SYNCED');
      queued = await db.query('syn_queue', orderBy: 'id ASC');
      expect(queued.length, 3);
      expect(queued.last['direction'], 'PULL');
      expect(queued.last['status'], 'SYNCED');
      expect((await database.pendingPush()).length, 0);

      final replay = await database.applyPulledEvent(
        eventUid: 'remote-event-1',
        tableName: 'mst_parties',
        recordUid: 'party-1',
        sourceDeviceUid: '8',
        sourceBranchUid: 'branch-1',
        serverSequence: 1,
        changes: {
          'op': 'UPDATE',
          'old': {'party_name': 'Tea and Coffee'},
          'new': {'party_name': 'Coffee Shop'},
        },
      );
      expect(replay, isTrue);
      expect((await db.query('syn_queue')).length, 3);
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  testWidgets('System notice is under header and each notice can be closed',
      (WidgetTester tester) async {
    final notices = <SystemNotice>[
      SystemNotice.fromJson({
        'id': 'test-update',
        'kind': 'app_update',
        'title': 'New app version',
        'message': 'Version 1.0.2 available',
        'dismiss_policy': 'repeat',
        'condition': {'until_app_version': '1.0.2'},
      }),
      SystemNotice.fromJson({
        'id': 'test-renewal',
        'kind': 'license_renewal',
        'title': 'Renewal',
        'message': 'License expires soon',
        'dismiss_policy': 'repeat',
        'condition': {'max_days_remaining': 30},
      }),
    ];
    String? dismissed;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('KALLAH POS')),
        body: Column(children: [
          const SystemSyncLoadingLine(active: false),
          SystemNoticeBar(
            notices: notices,
            onDismiss: (note) => dismissed = note.id,
          ),
          const Expanded(child: Text('Sales page content')),
        ]),
      ),
    ));
    expect(find.text('New app version'), findsOneWidget);
    expect(find.text('Sales page content'), findsOneWidget);
    await tester.tap(
        find.byKey(const ValueKey('system-notice-dismiss-test-update')));
    expect(dismissed, 'test-update');
    expect(tester.takeException(), isNull);
  });

  testWidgets('System Sync indicator appears only while the request runs',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SystemSyncLoadingLine(active: true)),
    ));
    expect(tester.getSize(find.byType(SystemSyncLoadingLine)).height, 3);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SystemSyncLoadingLine(active: false)),
    ));
    // Reserve the same height while idle, avoiding a page jump after each sync.
    expect(tester.getSize(find.byType(SystemSyncLoadingLine)).height, 3);
    expect(find.byType(FractionallySizedBox), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('Server system catalog is applied without creating a new PUSH',
      () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('kallah_system_');
    final dbPath = path.join(directory.path, 'kallah.db');
    final key = base64UrlEncode(List<int>.generate(32, (i) => i + 1));
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: dbPath,
      databaseKey: key,
      deviceId: 12,
      tenantUid: '11',
      branchUid: '22',
    );
    try {
      await database.open();
      await database.upsertHostedBranch(
        hostedTenantUid: '11',
        hostedBranchUid: '22',
        hostedBranchCode: 'B1',
        hostedBranchName: 'Local Shop',
        hostedBusinessType: 'tea',
      );
      final modules = [
        {'module_key': 'sales', 'enabled': true},
        {'module_key': 'dashboard', 'enabled': false},
      ];
      final features = [
        {'module_key': 'sales', 'feature_key': 'sales.view',
          'enabled': true, 'reason_code': 'ROLE_GRANTED'},
      ];
      final assets = <Map<String, dynamic>>[
        {'id': 'sales', 'title': 'Sales & Billing',
          'group': 'YOUR SHOP', 'icon': 'point_of_sale', 'order': 3},
        {'id': 'dashboard', 'title': 'Dashboard',
          'group': 'YOUR SHOP', 'icon': 'space_dashboard', 'order': 1},
      ];
      await database.applySystemCatalog(
          modules: modules, features: features, assetModules: assets);
      expect(await database.hasSystemCatalog(), isTrue);
      final local = await database.readSystemModules();
      expect(local.length, 2);
      expect(local.firstWhere((m) => m['module_key'] == 'sales')['enabled'], 1);
      final featureRows = await database.readSystemFeatures();
      expect(featureRows.length, 1);
      expect(featureRows.single['feature_key'], 'sales.view');
      expect(await database.pendingPush(), isEmpty);
      await database.applySystemCatalog(
          modules: modules, features: features, assetModules: assets);
      expect((await database.readSystemModules()).length, 2);
      expect((await database.readSystemFeatures()).length, 1);
      expect(await database.pendingPush(), isEmpty);
    } finally {
      await database.close();
      await directory.delete(recursive: true);
    }
  });

  test('System Sync populates real org_devices, org_users and assignments',
      () async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp(
        'kallah_branch_roster_');
    final dbPath = path.join(directory.path, 'roster.db');
    final key = base64UrlEncode(List<int>.generate(32, (i) => i + 2));
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: dbPath,
      databaseKey: key,
      deviceId: 21,
      tenantUid: 'tenant-A',
      branchUid: 'branch-1',
    );
    final provider = AppDataProvider()..bindDatabase(database);
    try {
      final db = await database.open();
      await database.upsertHostedBranch(
        hostedTenantUid: 'tenant-A',
        hostedBranchUid: 'branch-1',
        hostedBranchCode: 'B1',
        hostedBranchName: 'Branch One',
        hostedBusinessType: 'tea',
      );
      final branch = (await db.query('org_branches')).single;
      final branchId = branch['branch_id'] as int;

      final devices = [
        <String, dynamic>{
          'device_id': 21,
          'label': 'Main Cash Counter',
          'platform': 'android',
          'status': 'active',
        },
        for (final id in [22, 23, 24])
          <String, dynamic>{
            'device_id': id,
            'label': 'Counter $id',
            'platform': id == 24 ? 'windows' : 'android',
            'status': 'active',
          },
      ];
      final users = <Map<String, dynamic>>[
        {
          'user_id': 42, 'display_name': 'Branch Manager',
          'role_code': 'manager', 'status': 'active',
        },
        {
          'user_id': 43, 'display_name': 'Employee One',
          'role_code': 'employee', 'status': 'active',
        },
      ];

      expect(await database.hasSystemRoster(), isFalse);
      await database.applySystemRoster(devices: devices, users: users);
      expect(await database.hasSystemRoster(), isTrue);

      // Physical tables, not a JSON blob inside app_settings.
      final physicalDevices = await db.query(
        'org_devices', orderBy: 'device_id ASC');
      expect(physicalDevices.length, 4);
      expect(physicalDevices.first.keys.toSet(), {
        'device_id', 'branch_id', 'device_label', 'platform', 'status',
        'assigned_user_id',
      });
      expect(physicalDevices.first['device_label'], 'Main Cash Counter');
      expect(physicalDevices.first['device_id'], 21);
      expect(physicalDevices.every((d) => d['branch_id'] == branchId), isTrue);

      final physicalUsers = await db.query(
        'org_users', where: 'deleted_at_ms IS NULL', orderBy: 'user_id');
      expect(physicalUsers.length, 2);
      expect(physicalUsers.first['user_id'], 42);
      expect(physicalUsers.first['display_name'], 'Branch Manager');
      expect(physicalUsers.first['status'], 'ACTIVE');
      expect(physicalUsers.every((u) => u['tenant_uid'] == 'tenant-A'),
          isTrue);
      final assignments = await db.query(
        'org_user_branches', where: 'deleted_at_ms IS NULL',
        orderBy: 'user_id');
      expect(assignments.length, 2);
      expect(assignments.first['role_code'], 'MANAGER');
      expect(assignments.first['user_id'], 42);
      expect(assignments.every((a) => a['branch_id'] == branchId), isTrue);

      // UI receives the exact admin-provided label and never the numeric ID.
      final labels = await provider.read('branch.devices') as List;
      expect(labels.length, 4);
      expect(labels.first['label'], 'Main Cash Counter');
      expect(labels.first.containsKey('device_id'), isFalse);
      final uiRoster = await provider.read('branch.roster') as Map;
      expect((uiRoster['devices'] as List).first.containsKey('device_id'),
          isFalse);
      final people = await provider.read('branch.users') as List;
      expect(people.length, 2);
      expect(people.first['display_name'], 'Branch Manager');

      // Repeating the same authoritative snapshot must UPSERT, not duplicate.
      await database.applySystemRoster(devices: devices, users: users);
      expect((await db.query('org_devices')).length, 4);
      expect((await db.query('org_users')).length, 2);
      expect((await db.query('org_user_branches')).length, 2);
      expect(await database.pendingPush(), isEmpty);
      expect((await db.query('app_settings',
        where: "setting_key='system.branch_roster.v1' "
               'AND deleted_at_ms IS NULL')).length, 0);

      // Revoke one device and remove one assignment on hosting.
      await database.applySystemRoster(
        devices: devices.where((d) => d['device_id'] != 24).toList(),
        users: users.where((u) => u['user_id'] != 43).toList(),
      );
      expect((await db.query('org_devices')).length, 3);
      expect((await db.query('org_user_branches',
          where: 'deleted_at_ms IS NULL')).length, 1);
      expect((await db.query('org_user_branches',
          where: 'user_id=? AND deleted_at_ms IS NOT NULL',
          whereArgs: [43])).length, 1);
      expect((await db.query('org_users',
          where: 'user_id=? AND deleted_at_ms IS NOT NULL',
          whereArgs: [43])).length, 1);
      expect((await provider.read('branch.users') as List).length, 1);
      expect(await database.pendingPush(), isEmpty);

      // A malicious/outdated roster cannot replace the active device/branch.
      await expectLater(
        database.applySystemRoster(
          devices: devices.where((d) => d['device_id'] != 21).toList(),
          users: users,
        ),
        throwsFormatException,
      );
      expect((await db.query('org_devices')).length, 3);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      provider.bindDatabase(null);
      await database.close();
      await directory.delete(recursive: true);
    }
  });



  testWidgets('SQLite menu label and disable state are reflected in the drawer',
      (WidgetTester tester) async {
    sqfliteFfiInit();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final folder = (await tester.runAsync(() => Directory.systemTemp.createTemp('kallah_menu_sql_')))!;
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'menu.db'),
      databaseKey: base64UrlEncode(List<int>.generate(32, (i) => i + 1)),
      tenantUid: 'tenant-menu', branchUid: 'branch-menu', deviceId: 9,
    );
    final provider = AppDataProvider()..bindDatabase(database);

    const palette = MenuPalette(
      primary: Color(0xFF225DBC), secondary: Color(0xFF0684AF),
      ink: Color(0xFF192941), muted: Color(0xFF657284),
      background: Colors.white, sidebar: Colors.white,
      selected: Color(0xFFE7F0FF), card: Colors.white,
      onPrimary: Colors.white, brightness: Brightness.light,
    );
    Future<void> showMenu() async {
      final rows = (await tester.runAsync(() => provider.read('modules'))) as List<Map<String, dynamic>>;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: MenuDrawer(
              style: KallahMenuStyle.classic,
              palette: palette,
              groups: const ['YOUR SHOP'],
              modules: [
                for (final row in rows)
                  if (row['status'] == 'enable')
                    MenuModule(
                      id: row['id'] as String,
                      title: row['title'] as String,
                      group: row['group'] as String,
                      icon: Icons.apps_outlined,
                    ),
              ],
              selectedId: 'dashboard',
              businessName: 'Demo Shop',
              currentUserRole: 'Manager',
              logoAsset: 'assets/Kallah Logo.png',
              topInset: 0,
              onNavigate: (_) {},
              onLayout: () {},
              onExit: () {},
              onClose: () {},
              onSecretTap: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    try {
      await tester.runAsync(database.open);
      await database.upsertHostedBranch(
        hostedTenantUid: 'tenant-menu', hostedBranchUid: 'branch-menu',
        hostedBranchCode: 'B1', hostedBranchName: 'Demo Shop',
        hostedBusinessType: 'retail',
      );
      await tester.runAsync(() => database.applySystemCatalog(
        modules: [
          {'module_key': 'dashboard', 'enabled': true},
          {'module_key': 'sales', 'enabled': true},
          {'module_key': 'suppliers', 'enabled': false},
        ],
        features: const [],
        assetModules: [
          {'id': 'dashboard', 'title': 'Dashboard', 'group': 'YOUR SHOP',
            'icon': 'space_dashboard', 'order': 1},
          {'id': 'sales', 'title': 'Sales & Billing', 'group': 'YOUR SHOP',
            'icon': 'point_of_sale', 'order': 2},
          {'id': 'suppliers', 'title': 'Suppliers', 'group': 'YOUR SHOP',
            'icon': 'local_shipping', 'order': 3},
        ],
      ));
      await showMenu();
      expect(find.text('Manager'), findsOneWidget);
      expect(find.text('Sales & Billing'), findsOneWidget);
      expect(find.text('Suppliers'), findsNothing);

      final db = (await tester.runAsync(database.open))!;
      await tester.runAsync(() => db.update('app_modules', {'title': 'Express Checkout'},
          where: 'module_key=?', whereArgs: ['sales']));
      await showMenu();
      expect(find.text('Express Checkout'), findsOneWidget);
      expect(find.text('Sales & Billing'), findsNothing);

      await tester.runAsync(() => db.update('app_modules', {'enabled': 0},
          where: 'module_key=?', whereArgs: ['sales']));
      await showMenu();
      expect(find.text('Express Checkout'), findsNothing);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      provider.bindDatabase(null);
      await tester.runAsync(database.close);
      await tester.runAsync(() => folder.delete(recursive: true));
    }
  });


  testWidgets('Administration uses compact text pills with seven fixed pages',
      (WidgetTester tester) async {
    sqfliteFfiInit();
    final folder = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('kallah_admin_nav_'),
    ))!;
    final database = AppDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: path.join(folder.path, 'admin_nav.db'),
      databaseKey: base64UrlEncode(List<int>.filled(32, 7)),
    );

    try {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AdministrationPage(database: database)),
      ));
      await tester.pumpAndSettle();

      final navigation = tester.widget<UiSubModuleNavigation<void>>(
        find.byKey(const ValueKey('admin-submodule-navigation')),
      );
      expect(navigation.style, UiSubModuleStyle.compactPills);
      expect(navigation.reorderable, isFalse);
      expect(navigation.items.map((section) => section.id).toList(), [
        'overview',
        'data_management',
        'access_security',
        'license_devices',
        'business_settings',
        'backup_sync',
        'system_maintenance',
      ]);
      expect(navigation.selectedId, 'overview');
      expect(find.byKey(const ValueKey('admin-overview-page')), findsOneWidget);

      // The existing CSV/Excel workflow is routed through its own page,
      // without rebuilding its service or opening the database in this test.
      final dataSection = navigation.items[1];
      expect(
        navigation.pageBuilder(
          tester.element(find.byKey(
              const ValueKey('admin-submodule-navigation'))),
          dataSection,
        ),
        isA<DataManagementPage>(),
      );

      // Overview shortcuts navigate inside Admin; the global menu is untouched.
      final shortcut =
          find.byKey(const ValueKey('admin-overview-open-access_security'));
      await tester.ensureVisible(shortcut);
      await tester.tap(shortcut);
      await tester.pumpAndSettle();
      expect(find.byType(AccessSecurityPage), findsOneWidget);

      // Swiping the content advances to the next Admin sub-module.
      await tester.drag(find.byType(PageView), const Offset(-650, 0));
      await tester.pumpAndSettle();
      expect(find.byType(LicenseDevicesPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await database.close();
        await folder.delete(recursive: true);
      });
    }
  });

}
