import 'package:flutter/material.dart';

import '../../ui_kit/ui_kit.dart';

/// Visual preview only. All scrolling and reorder behaviour stays in ui_kit.
class HorizontalScrollTemplateView extends StatefulWidget {
  const HorizontalScrollTemplateView({super.key});

  @override
  State<HorizontalScrollTemplateView> createState() =>
      _HorizontalScrollTemplateViewState();
}

class _HorizontalScrollTemplateViewState
    extends State<HorizontalScrollTemplateView> {
  static const items = <UiItem<void>>[
    UiItem(id: 'tea', title: 'Tea', subtitle: 'Hot and fresh',
        icon: Icons.local_cafe_outlined, badge: 'Popular',
        detail: 'From ₹10', color: Color(0xFF4E9D3A)),
    UiItem(id: 'bakery', title: 'Bakery', subtitle: 'Fresh bakes',
        icon: Icons.bakery_dining_outlined, badge: 'New',
        detail: 'Daily', color: Color(0xFFE18F21)),
    UiItem(id: 'grocery', title: 'Grocery', subtitle: 'Essentials',
        icon: Icons.shopping_basket_outlined, badge: 'Deals',
        detail: 'Up to 30%', color: Color(0xFF328AD2)),
    UiItem(id: 'snacks', title: 'Snacks', subtitle: 'Quick bites',
        icon: Icons.fastfood_outlined, badge: 'Fresh',
        detail: '₹99', color: Color(0xFFDD5D73)),
    UiItem(id: 'drinks', title: 'Drinks', subtitle: 'Cool drinks',
        icon: Icons.local_drink_outlined, badge: 'Chilled',
        color: Color(0xFF9762CD)),
    UiItem(id: 'fruits', title: 'Fruits', subtitle: 'Seasonal',
        icon: Icons.apple_outlined, color: Color(0xFFD95870)),
    UiItem(id: 'dairy', title: 'Dairy', subtitle: 'Everyday',
        icon: Icons.icecream_outlined, color: Color(0xFF539CCB)),
  ];

  final Map<UiHorizontalStyle, List<UiItem<void>>> orders = {};
  final Map<UiHorizontalStyle, String> selected = {};

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView.builder(
      key: const ValueKey('horizontal-template-gallery'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 30),
      itemCount: UiHorizontalStyle.values.length,
      itemBuilder: (context, index) {
        final style = UiHorizontalStyle.values[index];
        final entries = orders.putIfAbsent(style, () => List.of(items));
        return Card(
          key: ValueKey('horizontal-template-' + (index + 1).toString()),
          margin: const EdgeInsets.only(bottom: 13),
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Text(
                        'Template ' + (index + 1).toString().padLeft(2, '0'),
                        style: TextStyle(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(style.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const Icon(Icons.swipe, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                UiHorizontalScroll<void>(
                  key: ValueKey('horizontal-style-' + style.id),
                  items: entries,
                  style: style,
                  selectedId: selected[style],
                  onTap: (item) =>
                      setState(() => selected[style] = item.id),
                  onReorder: (newOrder) =>
                      setState(() => orders[style] = newOrder),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
