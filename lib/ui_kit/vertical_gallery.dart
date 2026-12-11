import 'package:flutter/material.dart';

import 'core/ui_item.dart';
import 'core/ui_styles.dart';
import 'scrolling/vertical_scroll.dart';

/// Optional developer-only showcase of all 14 icon-first vertical styles.
///
/// Intentionally not registered in KALLAH navigation or customer Layout.
/// Open explicitly from a developer debug route or a widget test.
class UiVerticalDeveloperGallery extends StatefulWidget {
  const UiVerticalDeveloperGallery({super.key});

  @override
  State<UiVerticalDeveloperGallery> createState() =>
      _UiVerticalDeveloperGalleryState();
}

class _UiVerticalDeveloperGalleryState
    extends State<UiVerticalDeveloperGallery> {
  static const _samples = <UiItem<void>>[
    UiItem(
      id: 'tea',
      title: 'Tea',
      subtitle: 'Hot & Iced',
      icon: Icons.local_cafe_outlined,
      badge: 'Hot',
      color: Color(0xFF338F45),
    ),
    UiItem(
      id: 'bakery',
      title: 'Bakery',
      subtitle: 'Fresh Bakes',
      icon: Icons.bakery_dining_outlined,
      badge: 'New',
      color: Color(0xFFCE7C22),
    ),
    UiItem(
      id: 'grocery',
      title: 'Grocery',
      subtitle: 'Daily Essentials',
      icon: Icons.shopping_basket_outlined,
      badge: 'Daily',
      color: Color(0xFF247BC3),
    ),
    UiItem(
      id: 'snacks',
      title: 'Snacks',
      subtitle: 'Quick Bites',
      icon: Icons.fastfood_outlined,
      badge: 'Popular',
      color: Color(0xFFC84874),
    ),
    UiItem(
      id: 'drinks',
      title: 'Drinks',
      subtitle: 'Refreshments',
      icon: Icons.local_drink_outlined,
      badge: 'Chilled',
      color: Color(0xFF7651C4),
    ),
    UiItem(
      id: 'fruits',
      title: 'Fruits',
      subtitle: 'Fresh & Seasonal',
      icon: Icons.apple_outlined,
      badge: 'Fresh',
      color: Color(0xFF469949),
    ),
    UiItem(
      id: 'dairy',
      title: 'Dairy',
      subtitle: 'Milk & More',
      icon: Icons.icecream_outlined,
      badge: 'Daily',
      color: Color(0xFF2996BA),
    ),
  ];

  UiVerticalStyle _style = UiVerticalStyle.circleOutline;
  final Map<UiVerticalStyle, List<UiItem<void>>> _orders = {};
  final Map<UiVerticalStyle, String> _selectedIds = {};

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _orders.putIfAbsent(
      _style,
      () => List<UiItem<void>>.of(_samples),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('UI Kit · Vertical Developer Preview'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: UiVerticalStyle.values.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final style = UiVerticalStyle.values[index];
                  return ChoiceChip(
                    key: ValueKey('vertical-style-' + style.id),
                    label: Text((index + 1).toString() + ' · ' + style.title),
                    selected: _style == style,
                    onSelected: (_) => setState(() => _style = style),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 3, 16, 10),
              child: Text(
                (UiVerticalStyle.values.indexOf(_style) + 1).toString() +
                    '/14 · ' + _style.title +
                    ' · Tap to select · Long-press to reorder',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: UiVerticalScroll<void>(
                key: ValueKey('vertical-preview-' + _style.id),
                style: _style,
                items: items,
                selectedId: _selectedIds[_style],
                onTap: (item) =>
                    setState(() => _selectedIds[_style] = item.id),
                onReorder: (order) =>
                    setState(() => _orders[_style] = order),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
