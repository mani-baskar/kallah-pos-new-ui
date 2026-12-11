import 'package:app_kallah_pos/core/common/test_page.dart';
import 'package:app_kallah_pos/ui_kit/ui_kit.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _tabs = <UiItem<int>>[
  UiItem(id: 'overview', title: 'Overview',
      icon: Icons.dashboard_outlined, value: 1),
  UiItem(id: 'sales', title: 'Sales',
      icon: Icons.point_of_sale_outlined, value: 2),
  UiItem(id: 'orders', title: 'Orders',
      icon: Icons.receipt_long_outlined, value: 3),
];

const _adminTitles = <UiItem<int>>[
  UiItem(id: 'overview', title: 'Overview'),
  UiItem(id: 'data_management', title: 'Data Management'),
  UiItem(id: 'access_security', title: 'Access & Security'),
  UiItem(id: 'license_devices', title: 'License & Devices'),
  UiItem(id: 'business_settings', title: 'Business Settings'),
  UiItem(id: 'backup_sync', title: 'Backup & Sync'),
  UiItem(id: 'system_maintenance', title: 'System & Maintenance'),
];

Widget _host(
  UiSubModuleStyle style, {
  List<UiItem<int>> items = _tabs,
  ValueChanged<UiItem<int>>? onChanged,
  ValueChanged<List<UiItem<int>>>? onReorder,
  bool reorderable = true,
  String? selectedId,
  Widget Function(BuildContext, UiItem<int>)? contentBuilder,
  ThemeData? theme,
  TextScaler? textScaler,
}) => MaterialApp(
  theme: theme,
  builder: textScaler == null
      ? null
      : (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: child!,
        ),
  home: Scaffold(
    body: SingleChildScrollView(
      child: UiSubModuleNavigation<int>(
        items: items,
        style: style,
        selectedId: selectedId,
        onChanged: onChanged,
        onReorder: onReorder,
        reorderable: reorderable,
        contentHeight: 260,
        pageBuilder:
            contentBuilder ??
            (_, item) => Center(child: Text('PAGE ' + item.id)),
      ),
    ),
  ),
);

Future<void> _longPressAndMove(
  WidgetTester tester,
  Finder target,
  Offset movement,
) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  final gesture = await tester.startGesture(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 750));
  await tester.pump();
  for (var step = 0; step < 10; step++) {
    await gesture.moveBy(movement / 10);
    await tester.pump(const Duration(milliseconds: 40));
  }
  await tester.pump(const Duration(milliseconds: 350));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final style in [
    UiSubModuleStyle.compactPills,
    UiSubModuleStyle.verticalPillMenu,
  ]) {
    testWidgets(
      'Windows keeps navigation visible while idle and scrolling: ${style.id}',
      (tester) async {
        final previousPlatform = debugDefaultTargetPlatformOverride;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            _host(
              style,
              contentBuilder: (_, item) => ListView.builder(
                key: ValueKey('pinned-content-${item.id}'),
                itemCount: 30,
                itemBuilder: (_, i) =>
                    SizedBox(height: 64, child: Text('Activity $i')),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final tab = find.byKey(
            ValueKey('sub-module-tab-${style.id}-overview'),
          );
          final before = tester.getRect(tab);
          await tester.pump(const Duration(seconds: 8));
          await tester.pumpAndSettle();
          expect(tab, findsOneWidget);
          expect(tester.getRect(tab), before);
          await tester.drag(
            find.byKey(const ValueKey('pinned-content-overview')),
            const Offset(0, -180),
          );
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 8));
          await tester.pumpAndSettle();
          expect(tab, findsOneWidget);
          expect(tester.getRect(tab), before);
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = previousPlatform;
          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  }

  for (final viewport in [
    (size: const Size(1920, 1080), scale: 1.0),
    (size: const Size(1024, 768), scale: 1.0),
    (size: const Size(390, 844), scale: 1.0),
    (size: const Size(390, 844), scale: 1.8),
  ]) {
    testWidgets(
      'Overview cards stay compact and readable at ${viewport.size} / ${viewport.scale}',
      (tester) async {
        tester.view.physicalSize = viewport.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(viewport.scale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: UiOverviewGrid(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Container(
                          key: ValueKey('overview-metric-$i'),
                          padding: const EdgeInsets.all(12),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Outstanding bills'),
                              Text('INR 123456.00'),
                              Text('3 open bills'),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 5; i++) {
          final rect = tester.getRect(
            find.byKey(ValueKey('overview-metric-$i')),
          );
          expect(rect.height, lessThan(180 * viewport.scale));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(viewport.size.width));
        }
        if (viewport.size.width > 1400) {
          expect(
            tester.getRect(find.byKey(const ValueKey('overview-metric-0'))).top,
            tester.getRect(find.byKey(const ValueKey('overview-metric-4'))).top,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Compact pills justify the full width without icons or extra height',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(_host(UiSubModuleStyle.compactPills));
        await tester.pumpAndSettle();
        final first = tester.getRect(
          find.byKey(
            const ValueKey('sub-module-tab-sub_compact_pills-overview'),
          ),
        );
        final last = tester.getRect(
          find.byKey(const ValueKey('sub-module-tab-sub_compact_pills-orders')),
        );
        expect(first.left, closeTo(8, 0.1));
        expect(last.right, closeTo(382, 0.1));
        expect(first.height, 32);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('sub-module-tab-strip')))
              .height,
          32,
        );
        final pill = tester.getRect(
          find.byKey(const ValueKey('sub-module-active-pill')),
        );
        final label = tester.getRect(
          find.descendant(
            of: find.byKey(
              const ValueKey('sub-module-tab-sub_compact_pills-overview'),
            ),
            matching: find.text('Overview'),
          ),
        );
        expect(pill.height - label.height, closeTo(6, 1));
        expect(pill.height, lessThanOrEqualTo(23));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('sub-module-tab-strip')),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );
        final sales = tester.getSemantics(
          find.byKey(const ValueKey('sub-module-tab-sub_compact_pills-sales')),
        );
        sales.owner!.performAction(sales.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(find.text('PAGE sales'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  for (final scale in [1.0, 1.8]) {
    testWidgets(
      'Compact pills show full selected long label at text scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(430, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _host(
            UiSubModuleStyle.compactPills,
            items: _adminTitles,
            selectedId: 'system_maintenance',
            textScaler: TextScaler.linear(scale),
          ),
        );
        await tester.pumpAndSettle();
        final tab = find.byKey(
          const ValueKey('sub-module-tab-sub_compact_pills-system_maintenance'),
        );
        final rect = tester.getRect(tab);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(430));
        final label = find.descendant(
          of: tab,
          matching: find.text('System & Maintenance'),
        );
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse,
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey('sub-module-active-pill')))
              .left,
          closeTo(rect.left, 0.5),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Compact pill slides between tabs and follows a content swipe', (
    tester,
  ) async {
    await tester.pumpWidget(_host(UiSubModuleStyle.compactPills));
    await tester.pumpAndSettle();
    final pill = find.byKey(const ValueKey('sub-module-active-pill'));
    final before = tester.getRect(pill);
    final sales = find.byKey(
      const ValueKey('sub-module-tab-sub_compact_pills-sales'),
    );
    final target = tester.getRect(sales);
    await tester.tap(sales);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final between = tester.getRect(pill);
    expect(between.left, greaterThan(before.left));
    expect(between.left, lessThan(target.left));
    await tester.pumpAndSettle();
    expect(tester.getRect(pill).left, closeTo(target.left, 0.5));
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    final orders = tester.getRect(
      find.byKey(const ValueKey('sub-module-tab-sub_compact_pills-orders')),
    );
    expect(tester.getRect(pill).left, closeTo(orders.left, 0.5));
    expect(find.text('PAGE orders'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Compact pill follows theme colors and ignores item accent colors',
    (tester) async {
      for (final brightness in Brightness.values) {
        final scheme = ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: brightness,
        );
        await tester.pumpWidget(
          _host(
            UiSubModuleStyle.compactPills,
            theme: ThemeData(colorScheme: scheme),
            items: [
              const UiItem(
                id: 'overview',
                title: 'Overview',
                color: Colors.red,
              ),
              _tabs[1],
            ],
          ),
        );
        await tester.pumpAndSettle();
        final box = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey('sub-module-active-pill')),
        );
        expect(
          (box.decoration as BoxDecoration).color,
          scheme.primaryContainer,
        );
        final label = find.descendant(
          of: find.byKey(
            const ValueKey('sub-module-tab-sub_compact_pills-overview'),
          ),
          matching: find.byType(AnimatedDefaultTextStyle),
        );
        expect(
          tester.widget<AnimatedDefaultTextStyle>(label).style.color,
          scheme.onPrimaryContainer,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  test('sub-module styles have 18 stable unique IDs and preserve old styles', () {
    expect(UiSubModuleStyle.values, hasLength(18));
    expect(
      UiSubModuleStyle.values.map((style) => style.id).toSet(),
      hasLength(18),
    );
    expect(UiSubModuleStyle.values.where((style) => style.isVertical),
        hasLength(7));
    expect(UiSubModuleStyle.values.where((style) => style.isPoster),
        hasLength(3));
    expect(UiHorizontalStyle.values, hasLength(14));
    expect(UiVerticalStyle.values, hasLength(14));
  });

  // Only Templates 02 and 05 receive portrait artwork tiles.
  for (final style in [
    UiSubModuleStyle.segmentedCards,
    UiSubModuleStyle.glassCards,
  ]) {
    testWidgets('portrait card has a large top icon: ' + style.id,
        (tester) async {
      await tester.pumpWidget(_host(style));
      final tab = find.byKey(
        ValueKey('sub-module-tab-' + style.id + '-overview'),
      );
      final bounds = tester.getSize(tab);
      expect(bounds.height, greaterThan(bounds.width));
      expect(bounds.width, 128);
      final icon = find.descendant(
        of: tab,
        matching: find.byIcon(Icons.dashboard_outlined),
      );
      expect(icon, findsOneWidget);
      expect(tester.widget<Icon>(icon).size, 54);
      expect(find.text('Overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  // New poster templates show full-bleed artwork behind the title and never
  // introduce an icon on the tab itself.
  for (final config in [
    (UiSubModuleStyle.cinematicPoster, 150.0),
    (UiSubModuleStyle.centerHeadlinePoster, 168.0),
    (UiSubModuleStyle.editorialStripPoster, 160.0),
  ]) {
    final style = config.$1;
    testWidgets('full poster with overlaid text: ' + style.id,
        (tester) async {
      await tester.pumpWidget(_host(style));
      final tab = find.byKey(
        ValueKey('sub-module-tab-' + style.id + '-overview'),
      );
      final bounds = tester.getSize(tab);
      expect(bounds.height, greaterThan(bounds.width));
      expect(bounds.width, config.$2);
      expect(find.descendant(of: tab, matching: find.text('Overview')),
          findsOneWidget);
      expect(find.descendant(of: tab, matching: find.byType(Icon)),
          findsNothing);
      expect(find.text('PAGE overview'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final style in UiSubModuleStyle.values) {
    testWidgets('renders module navigator ' + style.id, (tester) async {
      await tester.pumpWidget(_host(style));
      expect(find.byType(UiSubModuleNavigation<int>), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      expect(
        find.byKey(ValueKey('sub-module-tab-' + style.id + '-overview')),
        findsOneWidget,
      );
      expect(find.text('PAGE overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Template 04 shows full Administration titles without fixed-width cutoff',
      (tester) async {
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.underlinedTabs,
        items: _adminTitles,
        selectedId: 'data_management',
      ),
    );
    await tester.pumpAndSettle();
    for (final item in _adminTitles.skip(1).take(2)) {
      final tab = find.byKey(
        ValueKey('sub-module-tab-sub_underlined_tabs-' + item.id),
      );
      expect(tab, findsOneWidget);
      expect(find.descendant(of: tab, matching: find.text(item.title)),
          findsOneWidget);
      final context = tester.element(tab);
      final painter = TextPainter(
        text: TextSpan(
          text: item.title,
          style: DefaultTextStyle.of(context).style.merge(
            const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      expect(tester.getSize(tab).width, greaterThanOrEqualTo(painter.width + 24));
      expect(tester.getSize(tab).width, greaterThan(104));
      painter.dispose();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Template 04 scrolls complete last title into narrow viewport',
      (tester) async {
    tester.view.physicalSize = const Size(430, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.underlinedTabs,
        items: _adminTitles,
        selectedId: 'system_maintenance',
      ),
    );
    await tester.pumpAndSettle();
    const key = ValueKey('sub-module-tab-sub_underlined_tabs-system_maintenance');
    final tab = find.byKey(key);
    expect(tab, findsOneWidget);
    expect(find.descendant(
      of: tab,
      matching: find.text('System & Maintenance'),
    ), findsOneWidget);
    final rect = tester.getRect(tab);
    expect(rect.left, greaterThanOrEqualTo(-1));
    expect(rect.right, lessThanOrEqualTo(431));
    expect(rect.width, greaterThan(104));
    expect(find.text('PAGE system_maintenance'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tab selection changes the matching existing content page',
      (tester) async {
    UiItem<int>? selection;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.pillTabs,
        onChanged: (item) => selection = item,
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-sales')),
    );
    await tester.pumpAndSettle();
    expect(selection?.id, 'sales');
    expect(selection?.value, 2);
    expect(find.text('PAGE sales'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swiping a content page updates the selected sub-module',
      (tester) async {
    UiItem<int>? selection;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.verticalPillMenu,
        onChanged: (item) => selection = item,
      ),
    );
    await tester.drag(find.byType(PageView), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(selection?.id, 'sales');
    expect(find.text('PAGE sales'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabled sub-module is absent from navigation',
      (tester) async {
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.iconLabelTabs,
        items: [
          _tabs[0],
          const UiItem<int>(
            id: 'disabled', title: 'Disabled', enabled: false,
          ),
          _tabs[2],
        ],
      ),
    );
    expect(find.text('Disabled'), findsNothing);
    expect(find.text('PAGE overview'), findsOneWidget);
  });

  testWidgets('horizontal reorder preserves pinned Overview and active ID',
      (tester) async {
    List<UiItem<int>>? reordered;
    final changed = <String>[];
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.pillTabs,
        selectedId: 'sales',
        onReorder: (items) => reordered = items,
        onChanged: (item) => changed.add(item.id),
      ),
    );
    // Move Orders before Sales; Overview always occupies index zero.
    await _longPressAndMove(
      tester,
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-orders')),
      const Offset(-125, 0),
    );
    expect(reordered, isNotNull);
    expect(reordered!.map((item) => item.id).toList(), [
      'overview', 'orders', 'sales',
    ]);
    expect(find.text('PAGE sales'), findsOneWidget);
    expect(changed, isEmpty, reason: 'Reorder must not navigate to a new page.');

    await tester.drag(find.byType(PageView), const Offset(650, 0));
    await tester.pumpAndSettle();
    expect(changed.last, 'orders');
    expect(find.text('PAGE orders'), findsOneWidget);
  });

  testWidgets('vertical reorder leaves Overview first and preserves item IDs',
      (tester) async {
    List<UiItem<int>>? reordered;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.verticalPillMenu,
        onReorder: (items) => reordered = items,
      ),
    );
    await _longPressAndMove(
      tester,
      find.byKey(const ValueKey('sub-module-tab-sub_vertical_pills-orders')),
      const Offset(0, -61),
    );
    expect(reordered, isNotNull);
    expect(reordered!.map((item) => item.id).toList(), [
      'overview', 'orders', 'sales',
    ]);
    expect(reordered![1].value, 3);
    expect(find.text('PAGE overview'), findsOneWidget);
  });

  testWidgets('accordion navigation remains reorderable',
      (tester) async {
    List<UiItem<int>>? reordered;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.accordionSections,
        onReorder: (items) => reordered = items,
      ),
    );
    await _longPressAndMove(
      tester,
      find.byKey(const ValueKey('sub-module-tab-sub_accordion-orders')),
      const Offset(0, -104),
    );
    expect(reordered, isNotNull);
    expect(reordered!.first.id, 'overview');
    expect(reordered![1].id, 'orders');
  });

  testWidgets('reorder can be disabled without losing normal navigation',
      (tester) async {
    await tester.pumpWidget(
      _host(UiSubModuleStyle.pillTabs, reorderable: false),
    );
    expect(find.byType(ReorderableListView), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-sales')),
    );
    await tester.pumpAndSettle();
    expect(find.text('PAGE sales'), findsOneWidget);
  });

  testWidgets('incoming order always pins Overview at index zero',
      (tester) async {
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.pillTabs,
        items: [_tabs[2], _tabs[1], _tabs[0]],
      ),
    );
    final overview = tester.getTopLeft(
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-overview')),
    );
    final orders = tester.getTopLeft(
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-orders')),
    );
    expect(overview.dx, lessThan(orders.dx));
    expect(find.text('PAGE overview'), findsOneWidget);
  });

  testWidgets('long-press cannot drag pinned Overview', (tester) async {
    List<UiItem<int>>? reordered;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.pillTabs,
        onReorder: (items) => reordered = items,
      ),
    );
    await _longPressAndMove(
      tester,
      find.byKey(const ValueKey('sub-module-tab-sub_pill_tabs-overview')),
      const Offset(165, 0),
    );
    expect(reordered, isNull);
    expect(find.text('PAGE overview'), findsOneWidget);
  });

  for (final style in [
    UiSubModuleStyle.pillTabs,
    UiSubModuleStyle.cinematicPoster,
    UiSubModuleStyle.verticalPillMenu,
  ]) {
    testWidgets('active distant tab automatically scrolls into view: ' +
        style.id, (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final many = [
        _tabs[0],
        ...List.generate(
          8,
          (i) => UiItem<int>(
            id: 'extra_$i',
            title: 'Extra $i',
            icon: Icons.star_outline,
          ),
        ),
      ];
      await tester.pumpWidget(
        _host(
          style,
          items: many,
          selectedId: 'extra_6',
        ),
      );
      await tester.pumpAndSettle();
      // A real content swipe changes to the last tab; navigation must track it.
      await tester.drag(find.byType(PageView), const Offset(-620, 0));
      await tester.pumpAndSettle();
      final target = find.byKey(
        ValueKey('sub-module-tab-' + style.id + '-extra_7'),
      );
      expect(target, findsOneWidget);
      final rect = tester.getRect(target);
      if (style.isVertical) {
        expect(rect.top, greaterThanOrEqualTo(-1));
        expect(rect.bottom, lessThanOrEqualTo(161));
      } else {
        expect(rect.left, greaterThanOrEqualTo(-1));
        expect(rect.right, lessThanOrEqualTo(391));
      }
      expect(find.text('PAGE extra_7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final style in [
    UiSubModuleStyle.pillTabs,
    UiSubModuleStyle.verticalPillMenu,
  ]) {
    testWidgets('tabs hide after five idle seconds, swipe reveals: ' +
        style.id, (tester) async {
      await tester.pumpWidget(_host(style));
      final key = ValueKey('sub-module-tab-' + style.id + '-overview');
      expect(find.byKey(key), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsNothing);
      await tester.drag(find.byType(PageView), const Offset(-550, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsOneWidget);
      expect(find.text('PAGE sales'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('content button restarts five-second idle countdown',
      (tester) async {
    var presses = 0;
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.underlinedTabs,
        contentBuilder: (_, item) => Center(
          child: FilledButton(
            key: const ValueKey('content-action'),
            onPressed: () => presses++,
            child: Text('Process ' + item.id),
          ),
        ),
      ),
    );
    const navTab = ValueKey('sub-module-tab-sub_underlined_tabs-overview');
    await tester.pump(const Duration(seconds: 4));
    await tester.tap(find.byKey(const ValueKey('content-action')));
    await tester.pump();
    expect(presses, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(navTab), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(navTab), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('vertical content scroll reveals an auto-hidden tab strip',
      (tester) async {
    await tester.pumpWidget(
      _host(
        UiSubModuleStyle.pillTabs,
        contentBuilder: (_, item) => ListView.builder(
          key: const ValueKey('inner-scroll-content'),
          itemCount: 25,
          itemBuilder: (_, i) => SizedBox(
            height: 65,
            child: Text('Row $i'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    const tabKey = ValueKey('sub-module-tab-sub_pill_tabs-overview');
    expect(find.byKey(tabKey), findsNothing);
    await tester.drag(
      find.byKey(const ValueKey('inner-scroll-content')),
      const Offset(0, -180),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(tabKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bounded module content expands when the strip slides up',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 390,
              height: 316,
              child: UiSubModuleNavigation<int>(
                items: _tabs,
                style: UiSubModuleStyle.underlinedTabs,
                contentHeight: 260,
                pageBuilder: (_, item) =>
                    Center(child: Text('PAGE ' + item.id)),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(PageView)).height, 260);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(PageView)).height, 316);
    expect(find.byKey(const ValueKey(
      'sub-module-tab-sub_underlined_tabs-overview',
    )), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('common Test page swaps its three previews in place',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: TestPage()));
    expect(
      find.byKey(const ValueKey('horizontal-template-gallery')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('test-template-button-1')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('vertical-template-gallery')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('test-template-button-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('test-template-button-2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('sub-module-template-gallery')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
