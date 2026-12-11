import 'package:flutter/material.dart';

import '../../ui_kit/ui_kit.dart';

/// Developer-only approval gallery for module-level sub-module navigation.
/// The sample pages are deliberately local dummy UI, not functional POS pages.
class SubModuleTemplateView extends StatefulWidget {
  const SubModuleTemplateView({super.key});

  @override
  State<SubModuleTemplateView> createState() => _SubModuleTemplateViewState();
}

class _SubModuleTemplateViewState extends State<SubModuleTemplateView> {
  // The gallery keeps each design's sample order while its Test page is open.
  final Map<UiSubModuleStyle, List<UiItem<void>>> _orders = {};

  static const _sections = <UiItem<void>>[
    UiItem(id: 'overview', title: 'Overview', subtitle: 'Module summary',
        icon: Icons.dashboard_outlined, color: Color(0xFF315B91)),
    UiItem(id: 'new_sale', title: 'New Sale', subtitle: 'Start a bill',
        icon: Icons.point_of_sale_outlined, color: Color(0xFFBB6A31)),
    UiItem(id: 'bills', title: 'Bills', subtitle: 'Recent bills',
        icon: Icons.receipt_long_outlined, color: Color(0xFF7749A4)),
    UiItem(id: 'products', title: 'Products', subtitle: 'Available items',
        icon: Icons.inventory_2_outlined, color: Color(0xFF29807A)),
    UiItem(id: 'stock', title: 'Stock', subtitle: 'Stock activity',
        icon: Icons.warehouse_outlined, color: Color(0xFFA84871)),
    UiItem(id: 'reports', title: 'Reports', subtitle: 'Business insights',
        icon: Icons.bar_chart_outlined, color: Color(0xFF456B9E)),
    UiItem(id: 'settings', title: 'Settings', subtitle: 'Module preferences',
        icon: Icons.tune_outlined, color: Color(0xFF8B6A3D)),
  ];

  Widget _demoContent(BuildContext context, UiItem<void> item) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('sub-module-demo-' + item.id),
      margin: const EdgeInsets.all(9),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(item.icon, color: colors.primary, size: 25),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'DEMO',
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(item.subtitle ?? '',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
          const SizedBox(height: 13),
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  'Preview content for ' + item.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView.builder(
      key: const ValueKey('sub-module-template-gallery'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 30),
      itemCount: UiSubModuleStyle.values.length,
      itemBuilder: (context, index) {
        final style = UiSubModuleStyle.values[index];
        return Card(
          key: ValueKey('sub-module-template-' + (index + 1).toString()),
          margin: const EdgeInsets.only(bottom: 15),
          color: colors.surface,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
                child: Row(
                  children: [
                    Text(
                      'Template ' + (index + 1).toString().padLeft(2, '0'),
                      style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(style.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Icon(style.isVertical
                        ? Icons.swap_vert
                        : Icons.swipe, size: 18),
                  ],
                ),
              ),
              UiSubModuleNavigation<void>(
                key: ValueKey('sub-module-preview-' + style.id),
                items: _orders[style] ?? _sections,
                style: style,
                contentHeight: 214,
                pageBuilder: _demoContent,
                onReorder: (newOrder) => setState(
                  () => _orders[style] = newOrder,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                child: Text(
                  style.isPoster
                      ? 'Full-card poster + text overlay (image supplied by a module, or gradient demo). Long-press to reorder.'
                      : 'Long-press a tab to drag and reorder; tap or swipe to navigate.',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
