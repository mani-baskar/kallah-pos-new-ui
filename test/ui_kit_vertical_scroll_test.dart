import 'package:app_kallah_pos/ui_kit/ui_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _items = <UiItem<int>>[
  UiItem(
    id: 'tea',
    title: 'Tea',
    subtitle: 'Hot drinks',
    icon: Icons.local_cafe_outlined,
    badge: 'Hot',
    detail: 'Freshly brewed',
    value: 1,
  ),
  UiItem(
    id: 'bakery',
    title: 'Bakery',
    subtitle: 'Fresh bakes',
    icon: Icons.bakery_dining_outlined,
    value: 2,
  ),
  UiItem(
    id: 'grocery',
    title: 'Grocery',
    subtitle: 'Essentials',
    icon: Icons.shopping_basket_outlined,
    value: 3,
  ),
  UiItem(
    id: 'snacks',
    title: 'Snacks',
    icon: Icons.fastfood_outlined,
    value: 4,
  ),
];

Widget _host(
  UiVerticalStyle style, {
  List<UiItem<int>> items = _items,
  ValueChanged<UiItem<int>>? onTap,
  ValueChanged<List<UiItem<int>>>? onReorder,
  bool reorderable = true,
  String? selectedId,
}) =>
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 500,
          child: UiVerticalScroll<int>(
            style: style,
            items: items,
            onTap: onTap,
            onReorder: onReorder,
            reorderable: reorderable,
            selectedId: selectedId,
          ),
        ),
      ),
    );

void main() {
  test('vertical style registry has 14 stable unique IDs', () {
    expect(UiVerticalStyle.values, hasLength(14));
    expect(
      UiVerticalStyle.values.map((style) => style.id).toSet(),
      hasLength(14),
    );
    expect(
      UiHorizontalStyle.values,
      hasLength(14),
      reason: 'Do not alter the existing horizontal style registry.',
    );
  });

  for (final style in UiVerticalStyle.values) {
    testWidgets('renders icon-first vertical style: ' + style.id,
        (tester) async {
      await tester.pumpWidget(_host(style));
      expect(find.byType(UiVerticalScroll<int>), findsOneWidget);
      expect(find.text('Tea'), findsOneWidget);
      expect(find.text('Bakery'), findsOneWidget);
      expect(find.text('Hot drinks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tap exposes original typed item to parent', (tester) async {
    UiItem<int>? tapped;
    await tester.pumpWidget(
      _host(
        UiVerticalStyle.circleOutline,
        onTap: (item) => tapped = item,
      ),
    );
    await tester.tap(find.text('Tea'));
    await tester.pump();
    expect(tapped?.id, 'tea');
    expect(tapped?.value, 1);
  });

  testWidgets('disabled item cannot be tapped', (tester) async {
    final disabledItems = [
      const UiItem<int>(
        id: 'tea',
        title: 'Tea',
        icon: Icons.local_cafe_outlined,
        enabled: false,
      ),
      _items[1],
    ];
    var taps = 0;
    await tester.pumpWidget(
      _host(
        UiVerticalStyle.roundedTiles,
        items: disabledItems,
        onTap: (_) => taps++,
      ),
    );
    await tester.tap(find.text('Tea'));
    await tester.pump();
    expect(taps, 0);
  });

  testWidgets('long press can reorder and notify parent', (tester) async {
    List<UiItem<int>>? saved;
    await tester.pumpWidget(
      _host(
        UiVerticalStyle.circleOutline,
        onReorder: (order) => saved = order,
      ),
    );
    final drag = await tester.startGesture(tester.getCenter(find.text('Tea')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    for (var step = 0; step < 10; step++) {
      await drag.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pump(const Duration(milliseconds: 500));
    await drag.up();
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.map((item) => item.id).toSet(), {
      'tea', 'bakery', 'grocery', 'snacks',
    });
  });

  testWidgets('non-reorderable mode still scrolls and taps', (tester) async {
    String? selected;
    await tester.pumpWidget(
      _host(
        UiVerticalStyle.gradientCards,
        reorderable: false,
        onTap: (item) => selected = item.id,
      ),
    );
    expect(find.byType(ListView), findsOneWidget);
    await tester.tap(find.text('Bakery'));
    expect(selected, 'bakery');
  });

  testWidgets('new parent list snapshot replaces old order', (tester) async {
    await tester.pumpWidget(_host(UiVerticalStyle.pillChips));
    expect(
      tester.getTopLeft(find.text('Tea')).dy,
      lessThan(tester.getTopLeft(find.text('Bakery')).dy),
    );

    await tester.pumpWidget(
      _host(
        UiVerticalStyle.pillChips,
        items: List<UiItem<int>>.of(_items.reversed),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Snacks')).dy,
      lessThan(tester.getTopLeft(find.text('Bakery')).dy),
    );
  });

  testWidgets('developer gallery keeps one active vertical list',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: UiVerticalDeveloperGallery()),
    );
    expect(find.byType(UiVerticalScroll<void>), findsOneWidget);
    expect(find.text('Tea'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('vertical-style-vertical_circle_outline')),
      findsOneWidget,
    );
  });
}
