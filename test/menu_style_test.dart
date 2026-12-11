import 'package:app_kallah_pos/app.dart';
import 'package:app_kallah_pos/core/common/app_data_provider.dart';
import 'package:app_kallah_pos/menu/menu_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    rootBundle.clear();
    final previous = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
  });

  test('Menu style IDs and unknown preference fallback preserve premium UI', () {
    expect(KallahMenuStyle.classic.id, 'classic');
    expect(KallahMenuStyle.premiumCurve.id, 'premium_curve');
    expect(KallahMenuStyle.fromStorage(null), KallahMenuStyle.premiumCurve);
    expect(KallahMenuStyle.fromStorage('unknown_future_style'), KallahMenuStyle.premiumCurve);
    expect(KallahMenuStyle.fromStorage('classic'), KallahMenuStyle.classic);
    expect(KallahMenuStyle.values, hasLength(2));
  });

  test('Menu preference is independent of existing theme and shortcuts',
      () async {
    final provider = AppDataProvider(preferences: SharedPreferencesAsync());
    expect(await provider.read('ui.menu_style'), isNull);
    await provider.write('ui.theme', data: 'orchid');
    await provider.write('ui.shortcuts', data: <String>['dashboard', 'sales']);
    await provider.write('ui.menu_style', data: 'classic');

    final reloaded = AppDataProvider(preferences: SharedPreferencesAsync());
    expect(await reloaded.read('ui.menu_style'), 'classic');
    expect(await reloaded.read('ui.theme'), 'orchid');
    expect(
      await reloaded.read('ui.shortcuts'),
      <String>['dashboard', 'sales'],
    );
    await reloaded.write('ui.menu_style', data: 'premium_curve');
    expect(await reloaded.read('ui.theme'), 'orchid');
    await expectLater(
      reloaded.write('ui.menu_style', data: ''),
      throwsA(isA<ArgumentError>()),
    );
  });

  testWidgets('Layout selects Classic and restores Premium Curve navigation',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const KallahApp.testing());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('drawer-header-gradient')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('module-dashboard')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-exit')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();
    final classicCard = find.byKey(const ValueKey('menu-style-classic'));
    await tester.scrollUntilVisible(classicCard, 180);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-style-premium_curve')),
        findsOneWidget);
    await tester.tap(classicCard);
    await tester.pumpAndSettle();
    expect(find.text('Selected menu: Classic'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('drawer-header-classic')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-layout')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-exit')), findsOneWidget);
    expect(find.byKey(const ValueKey('module-dashboard')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu-layout')));
    await tester.pumpAndSettle();
    final premiumCard =
        find.byKey(const ValueKey('menu-style-premium_curve'));
    await tester.scrollUntilVisible(premiumCard, 180);
    await tester.pumpAndSettle();
    await tester.tap(premiumCard);
    await tester.pumpAndSettle();
    expect(find.text('Selected menu: Premium Curve'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open-drawer')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('drawer-header-gradient')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('drawer-brand-lockup')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
