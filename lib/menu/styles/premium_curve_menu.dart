import 'package:flutter/material.dart';

import '../menu_style.dart';

/// Original premium wave layers, dimensions and test keys retained.
class PremiumCurveMenuHeader extends StatelessWidget {
  const PremiumCurveMenuHeader({
    super.key,
    required this.palette,
    required this.child,
  });

  final MenuPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            key: const ValueKey('drawer-header-gradient'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.primary.withValues(alpha: 0.23),
                  p.selected.withValues(alpha: 0.65),
                  p.background,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: -60,
          right: -45,
          top: -115,
          child: Container(
            height: 181,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  p.primary.withValues(alpha: 0.38),
                  p.secondary.withValues(alpha: 0.13),
                ],
              ),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.elliptical(220, 93),
                bottomRight: Radius.elliptical(190, 94),
              ),
            ),
          ),
        ),
        Positioned(
          left: -50,
          right: -55,
          top: -122,
          child: Container(
            height: 165,
            decoration: BoxDecoration(
              color: p.background.withValues(alpha: 0.23),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.elliptical(210, 78),
                bottomRight: Radius.elliptical(190, 83),
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 10,
          bottom: 19,
          child: child,
        ),
      ],
    );
  }
}

/// Existing selected gradient, shadow, icon treatment and spacing retained.
class PremiumCurveMenuTile extends StatelessWidget {
  const PremiumCurveMenuTile({
    super.key,
    required this.module,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final MenuModule module;
  final MenuPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        key: ValueKey('drawer-tile-${module.id}'),
        decoration: BoxDecoration(
          color: selected
              ? null
              : (p.card ?? Colors.white).withValues(alpha: 0.32),
          gradient: selected
              ? LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    p.selected,
                    Color.lerp(p.selected, p.primary, 0.13)!,
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? p.primary.withValues(alpha: 0.25)
                : Colors.transparent,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: p.primary.withValues(alpha: 0.11),
                    blurRadius: 13,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          key: ValueKey('module-${module.id}'),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 40,
                  decoration: BoxDecoration(
                    color: selected ? p.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 9),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: selected
                        ? null
                        : p.primary.withValues(alpha: 0.10),
                    gradient: selected
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [p.primary, p.secondary],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    module.icon,
                    size: 22,
                    color: selected ? p.onPrimary : p.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    module.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected && p.brightness == Brightness.light
                          ? p.primary
                          : p.ink,
                      fontSize: 14,
                      fontWeight: selected
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
