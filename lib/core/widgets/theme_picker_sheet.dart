import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../menu/menu_style.dart';
import '../theme/kallah_theme_preset.dart';
import '../theme/theme_controller.dart';
import 'pos_design_primitives.dart';

/// Opens the KALLAH POS Theme & Appearance picker allowing instant switching
/// across all 8 Work 1 theme presets (Coral Red..Sakura Rose) and mobile drawer styles.
Future<void> showKallahThemePicker(BuildContext context) {
  return showPosAdaptiveModal<void>(
    context: context,
    title: 'Appearance & Theme',
    subtitle: 'Saved locally on this device · applies immediately across Windows & Android',
    maxDesktopWidth: 680,
    builder: (_) => const _ThemePickerBody(),
  );
}

class _ThemePickerBody extends ConsumerWidget {
  const _ThemePickerBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(themeControllerProvider);
    final controller = ref.read(themeControllerProvider.notifier);
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Color Theme (8 Presets)',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 520 ? 2 : 1;
            final cardWidth = (constraints.maxWidth - (10 * (cols - 1))) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final preset in KallahThemePreset.values)
                  _ThemePresetTile(
                    width: cardWidth,
                    preset: preset,
                    selected: appearance.preset == preset,
                    onTap: () => controller.setPreset(preset),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 22),
        Divider(height: 1, color: tokens.borderSubtle),
        const SizedBox(height: 16),
        Text(
          'Mobile Drawer Navigation Style',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Choose how the Android drawer renders alongside the adaptive bottom navigation bar.',
          style: theme.textTheme.bodySmall?.copyWith(color: tokens.muted),
        ),
        const SizedBox(height: 10),
        SegmentedButton<KallahMenuStyle>(
          segments: [
            for (final style in KallahMenuStyle.values)
              ButtonSegment<KallahMenuStyle>(
                value: style,
                label: Text(style.title),
                icon: Icon(
                  style == KallahMenuStyle.premiumCurve
                      ? Icons.auto_awesome_mosaic_outlined
                      : Icons.view_sidebar_outlined,
                  size: 18,
                ),
              ),
          ],
          selected: {appearance.menuStyle},
          onSelectionChanged: (selection) {
            if (selection.isNotEmpty) {
              controller.setMenuStyle(selection.first);
            }
          },
        ),
      ],
    );
  }
}

class _ThemePresetTile extends StatelessWidget {
  const _ThemePresetTile({
    required this.width,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final double width;
  final KallahThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = preset.palette;
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);

    return SizedBox(
      width: width,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? tokens.selected : tokens.canvas,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? theme.colorScheme.primary : tokens.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: p.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.ink.withValues(alpha: 0.16)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: p.primary,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: p.secondary,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 28,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.sidebar,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  color: theme.colorScheme.primary,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
