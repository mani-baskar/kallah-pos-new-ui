import 'package:flutter/material.dart';

import '../menu_style.dart';

/// Flat, understated alternative to the signature premium curved header.
class ClassicMenuHeader extends StatelessWidget {
  const ClassicMenuHeader({
    super.key,
    required this.palette,
    required this.child,
  });

  final MenuPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            key: const ValueKey('drawer-header-classic'),
            decoration: BoxDecoration(
              color: palette.sidebar,
              border: Border(
                bottom: BorderSide(
                  color: palette.primary.withValues(alpha: 0.18),
                ),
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

class ClassicMenuTile extends StatelessWidget {
  const ClassicMenuTile({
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
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: Ink(
        key: ValueKey('drawer-tile-${module.id}'),
        decoration: BoxDecoration(
          color: selected ? palette.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: InkWell(
          key: ValueKey('module-${module.id}'),
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  module.icon,
                  color: selected ? palette.primary : palette.muted,
                  size: 22,
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Text(
                    module.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? palette.primary : palette.ink,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
