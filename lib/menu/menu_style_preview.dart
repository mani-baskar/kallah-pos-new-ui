import 'package:flutter/material.dart';

import 'menu_style.dart';

/// Compact, theme-aware visual sample. Selection is saved by the existing
/// AppDataProvider from the parent Layout page.
class MenuStylePreview extends StatelessWidget {
  const MenuStylePreview({
    super.key,
    required this.style,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final KallahMenuStyle style;
  final MenuPalette palette;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final premium = style == KallahMenuStyle.premiumCurve;
    return Material(
      color: p.background,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        key: ValueKey('menu-style-${style.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(15),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected ? p.primary : p.muted.withValues(alpha: 0.3),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      style.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.ink,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    size: 19,
                    color: p.primary,
                  ),
                ],
              ),
              const SizedBox(height: 11),
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  height: 116,
                  color: p.sidebar,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 78,
                        child: Column(
                          children: [
                            SizedBox(
                              height: 42,
                              child: premium
                                  ? Stack(
                                      clipBehavior: Clip.hardEdge,
                                      children: [
                                        Positioned.fill(
                                          child: ColoredBox(
                                            color: p.primary.withValues(alpha: 0.14),
                                          ),
                                        ),
                                        Positioned(
                                          left: -15,
                                          right: -10,
                                          top: -25,
                                          child: Container(
                                            height: 47,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [p.primary, p.secondary],
                                              ),
                                              borderRadius: const BorderRadius.only(
                                                bottomLeft: Radius.elliptical(90, 38),
                                                bottomRight: Radius.elliptical(65, 33),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : ColoredBox(
                                      color: p.selected.withValues(alpha: 0.8),
                                    ),
                            ),
                            for (var i = 0; i < 3; i++)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(7, 5, 7, 0),
                                child: Container(
                                  height: premium ? 17 : 13,
                                  decoration: BoxDecoration(
                                    color: i == 0
                                        ? p.selected
                                        : p.background.withValues(alpha: 0.7),
                                    borderRadius:
                                        BorderRadius.circular(premium ? 6 : 2),
                                    border: premium && i == 0
                                        ? Border.all(
                                            color: p.primary.withValues(alpha: 0.25),
                                          )
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 5),
                                      Icon(
                                        Icons.square_rounded,
                                        size: 8,
                                        color: p.primary,
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Container(
                                          height: 3,
                                          color: p.muted.withValues(alpha: 0.35),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(width: 1, color: p.muted.withValues(alpha: 0.18)),
                      Expanded(
                        child: Center(
                          child: Icon(
                            premium ? Icons.auto_awesome_outlined : Icons.menu,
                            size: 26,
                            color: p.primary.withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 9),
              Text(
                style.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.muted, fontSize: 11),
              ),
              const SizedBox(height: 4),
              Text(
                'Available for all plans',
                style: TextStyle(color: p.primary, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
