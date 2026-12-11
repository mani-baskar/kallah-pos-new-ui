import 'package:flutter/material.dart';

import '../../ui_kit/ui_kit.dart';

/// Shows all existing vertical icon-first templates without copying UI logic.
class VerticalScrollTemplateView extends StatefulWidget {
  const VerticalScrollTemplateView({super.key});

  @override
  State<VerticalScrollTemplateView> createState() =>
      _VerticalScrollTemplateViewState();
}

class _VerticalScrollTemplateViewState
    extends State<VerticalScrollTemplateView> {
  static const items = <UiItem<void>>[
    UiItem(id: 'tea', title: 'Tea', subtitle: 'Freshly made',
        icon: Icons.local_cafe_outlined, badge: 'Hot',
        color: Color(0xFF388E3C)),
    UiItem(id: 'bakery', title: 'Bakery', subtitle: 'Bread and cake',
        icon: Icons.bakery_dining_outlined, badge: 'New',
        color: Color(0xFFB7791F)),
    UiItem(id: 'grocery', title: 'Grocery', subtitle: 'Daily essentials',
        icon: Icons.shopping_basket_outlined,
        color: Color(0xFF2276BD)),
    UiItem(id: 'snacks', title: 'Snacks', subtitle: 'Quick bites',
        icon: Icons.fastfood_outlined,
        color: Color(0xFFCC5066)),
    UiItem(id: 'drinks', title: 'Drinks', subtitle: 'Chilled',
        icon: Icons.local_drink_outlined,
        color: Color(0xFF7651C4)),
    UiItem(id: 'fruits', title: 'Fruits', subtitle: 'Seasonal',
        icon: Icons.apple_outlined,
        color: Color(0xFF469949)),
    UiItem(id: 'dairy', title: 'Dairy', subtitle: 'Milk and more',
        icon: Icons.icecream_outlined,
        color: Color(0xFF2996BA)),
  ];

  final Map<UiVerticalStyle, List<UiItem<void>>> orders = {};
  final Map<UiVerticalStyle, String> selected = {};

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView.builder(
      key: const ValueKey('vertical-template-gallery'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 30),
      itemCount: UiVerticalStyle.values.length,
      itemBuilder: (context, index) {
        final style = UiVerticalStyle.values[index];
        final entries = orders.putIfAbsent(style, () => List.of(items));
        return Card(
          key: ValueKey('vertical-template-' + (index + 1).toString()),
          margin: const EdgeInsets.only(bottom: 13),
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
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
                      const Icon(Icons.swap_vert, size: 18),
                    ],
                  ),
                ),
                const SizedBox(height: 9),
                SizedBox(
                  height: 240,
                  child: UiVerticalScroll<void>(
                    key: ValueKey('vertical-style-' + style.id),
                    items: entries,
                    style: style,
                    selectedId: selected[style],
                    onTap: (item) =>
                        setState(() => selected[style] = item.id),
                    onReorder: (newOrder) =>
                        setState(() => orders[style] = newOrder),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
