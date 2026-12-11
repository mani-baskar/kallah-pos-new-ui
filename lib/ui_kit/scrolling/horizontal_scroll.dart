import 'package:flutter/material.dart';

import '../core/ui_item.dart';
import '../core/ui_styles.dart';

/// Developer-only, project-independent horizontal carousel.
///
/// - Lazy builders keep rendering proportional to visible items.
/// - Long press and drag reorders by stable item ID (enabled by default).
/// - The parent owns data and optional persistence via [onReorder].
/// - No API, SQLite, customer layout setting, or external package dependency.
/// - Image-based styles use images supplied by the caller, not bundled assets.
class UiHorizontalScroll<T> extends StatefulWidget {
  const UiHorizontalScroll({
    super.key,
    required this.items,
    required this.style,
    this.onTap,
    this.onReorder,
    this.reorderable = true,
    this.selectedId,
    this.height,
    this.itemWidth,
    this.spacing = 10,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.controller,
  }) : assert(spacing >= 0),
       assert(height == null || height > 0),
       assert(itemWidth == null || itemWidth > 0);

  final List<UiItem<T>> items;
  final UiHorizontalStyle style;
  final ValueChanged<UiItem<T>>? onTap;
  final ValueChanged<List<UiItem<T>>>? onReorder;
  final bool reorderable;
  final String? selectedId;
  final double? height;
  final double? itemWidth;
  final double spacing;
  final EdgeInsets padding;
  final ScrollController? controller;

  @override
  State<UiHorizontalScroll<T>> createState() => _UiHorizontalScrollState<T>();
}

class _UiHorizontalScrollState<T> extends State<UiHorizontalScroll<T>> {
  late List<UiItem<T>> _displayItems;

  @override
  void initState() {
    super.initState();
    _displayItems = List<UiItem<T>>.of(widget.items);
  }

  @override
  void didUpdateWidget(covariant UiHorizontalScroll<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      _displayItems = List<UiItem<T>>.of(widget.items);
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    setState(() {
      final item = _displayItems.removeAt(oldIndex);
      _displayItems.insert(newIndex, item);
    });
    widget.onReorder?.call(List<UiItem<T>>.unmodifiable(_displayItems));
  }

  double _width(UiItem<T> item) {
    if (widget.itemWidth case final double width) return width;
    if (widget.style == UiHorizontalStyle.pillChips) {
      return (82.0 + item.title.runes.length * 7.0)
          .clamp(105.0, 190.0)
          .toDouble();
    }
    return widget.style.defaultWidth;
  }

  Widget _item(UiItem<T> item) => _HorizontalTile<T>(
    item: item,
    style: widget.style,
    selected: widget.selectedId == item.id,
    onTap: item.enabled && widget.onTap != null
        ? () => widget.onTap!(item)
        : null,
  );

  @override
  Widget build(BuildContext context) {
    assert(
      _displayItems.map((item) => item.id).toSet().length ==
          _displayItems.length,
      'UiHorizontalScroll: item IDs must be unique.',
    );
    if (_displayItems.isEmpty) return const SizedBox.shrink();
    final height = widget.height ?? widget.style.defaultHeight;

    if (!widget.reorderable) {
      return SizedBox(
        height: height,
        child: ListView.builder(
          controller: widget.controller,
          scrollDirection: Axis.horizontal,
          padding: widget.padding,
          itemCount: _displayItems.length,
          itemBuilder: (context, index) {
            final item = _displayItems[index];
            return Padding(
              key: ValueKey(item.id),
              padding: EdgeInsetsDirectional.only(end: widget.spacing),
              child: SizedBox(width: _width(item), child: _item(item)),
            );
          },
        ),
      );
    }

    return SizedBox(
      height: height,
      child: ReorderableListView.builder(
        scrollController: widget.controller,
        scrollDirection: Axis.horizontal,
        padding: widget.padding,
        buildDefaultDragHandles: false,
        itemCount: _displayItems.length,
        onReorderItem: _reorder,
        proxyDecorator: (child, index, animation) => Material(
          type: MaterialType.transparency,
          child: child,
        ),
        itemBuilder: (context, index) {
          final item = _displayItems[index];
          return Padding(
            key: ValueKey(item.id),
            padding: EdgeInsetsDirectional.only(end: widget.spacing),
            child: SizedBox(
              width: _width(item),
              child: ReorderableDelayedDragStartListener(
                index: index,
                enabled: item.enabled,
                child: _item(item),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HorizontalTile<T> extends StatelessWidget {
  const _HorizontalTile({
    required this.item,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final UiItem<T> item;
  final UiHorizontalStyle style;
  final bool selected;
  final VoidCallback? onTap;

  Color _accent(BuildContext context) =>
      item.color ?? Theme.of(context).colorScheme.primary;

  Widget _label(
    BuildContext context, {
    String? text,
    double size = 12,
    bool bold = true,
    Color? color,
    TextAlign align = TextAlign.center,
    int maxLines = 1,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text ?? item.title,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: TextStyle(
        fontSize: size,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color ?? scheme.onSurface,
        height: 1.2,
      ),
    );
  }

  Widget _art(
    Color accent, {
    double size = 34,
    BoxFit fit = BoxFit.contain,
  }) {
    final image = item.image;
    if (image == null) {
      return Center(
        child: Icon(
          item.icon ?? Icons.category_outlined,
          size: size,
          color: accent,
        ),
      );
    }
    return Image(
      image: image,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (context, error, stackTrace) => Center(
        child: Icon(
          item.icon ?? Icons.image_outlined,
          size: size,
          color: accent,
        ),
      ),
    );
  }

  BoxDecoration _dec(
    BuildContext context,
    Color accent, {
    double radius = 18,
    bool outline = false,
    bool elevated = false,
    Color? color,
    Gradient? gradient,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: color ?? (gradient == null ? scheme.surface : null),
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected
            ? scheme.primary
            : outline
                ? accent.withValues(alpha: 0.48)
                : scheme.outlineVariant.withValues(alpha: 0.45),
        width: selected ? 2.2 : 1,
      ),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.10),
                blurRadius: 9,
                offset: const Offset(0, 4),
              ),
            ]
          : null,
    );
  }

  Widget _circleOutline(BuildContext context, Color accent) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 72,
        height: 72,
        padding: const EdgeInsets.all(6),
        decoration: _dec(
          context,
          accent,
          radius: 50,
          outline: true,
          color: accent.withValues(alpha: 0.035),
        ),
        child: ClipOval(child: _art(accent)),
      ),
      const SizedBox(height: 7),
      _label(context),
    ],
  );

  Widget _roundedTile(BuildContext context, Color accent) => Container(
    margin: const EdgeInsets.symmetric(vertical: 3),
    padding: const EdgeInsets.all(9),
    decoration: _dec(
      context,
      accent,
      radius: 23,
      color: accent.withValues(alpha: 0.11),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(height: 51, child: _art(accent)),
        const SizedBox(height: 7),
        _label(context),
      ],
    ),
  );

  Widget _premiumCard(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: _dec(context, accent, radius: 20, elevated: true),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: accent.withValues(alpha: 0.20),
            child: _art(accent, size: 76, fit: BoxFit.cover),
          ),
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Color(0x22000000),
                  Color(0xB5000000),
                ],
              ),
            ),
          ),
          Positioned(
            left: 13,
            bottom: 15,
            right: 47,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(
                  context,
                  size: 17,
                  color: Colors.white,
                  align: TextAlign.start,
                ),
                if (item.subtitle != null) ...[
                  const SizedBox(height: 3),
                  _label(
                    context,
                    text: item.subtitle,
                    size: 11,
                    bold: false,
                    color: Colors.white,
                    align: TextAlign.start,
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            right: 10,
            bottom: 14,
            child: CircleAvatar(
              radius: 15,
              backgroundColor: scheme.surface,
              child: Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurface,
                size: 22,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(BuildContext context, Color accent) => Align(
    alignment: Alignment.center,
    child: Container(
      height: 49,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: _dec(
        context,
        accent,
        radius: 32,
        color: accent.withValues(alpha: 0.11),
        elevated: true,
      ),
      child: Row(
        children: [
          SizedBox(width: 25, child: _art(accent, size: 21)),
          const SizedBox(width: 7),
          Expanded(child: _label(context, size: 12)),
        ],
      ),
    ),
  );

  Widget _imageBadge(BuildContext context, Color accent) => Container(
    margin: const EdgeInsets.symmetric(vertical: 4),
    decoration: _dec(context, accent, radius: 17, elevated: true),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: accent.withValues(alpha: 0.14),
          child: _art(accent, size: 65, fit: BoxFit.cover),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.center,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0x9A000000)],
            ),
          ),
        ),
        if (item.badge != null)
          Positioned(
            top: 8,
            left: 7,
            right: 7,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: _label(
                  context,
                  text: item.badge,
                  size: 10,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        Positioned(
          left: 9,
          right: 9,
          bottom: 10,
          child: _label(
            context,
            size: 13,
            color: Colors.white,
            align: TextAlign.start,
          ),
        ),
      ],
    ),
  );

  Widget _minimal(BuildContext context, Color accent) => Container(
    margin: const EdgeInsets.symmetric(vertical: 5),
    decoration: _dec(
      context,
      accent,
      radius: 14,
      outline: true,
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(height: 53, child: _art(accent)),
        const SizedBox(height: 6),
        _label(context),
      ],
    ),
  );

  Widget _gradient(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(13),
      decoration: _dec(
        context,
        accent,
        radius: 21,
        elevated: true,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.06),
            accent.withValues(alpha: 0.23),
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 33, height: 36, child: _art(accent, size: 29)),
          const Spacer(),
          _label(context, size: 15, align: TextAlign.start),
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: _label(
                  context,
                  text: item.subtitle ?? '',
                  size: 10,
                  bold: false,
                  align: TextAlign.start,
                ),
              ),
              CircleAvatar(
                backgroundColor: scheme.surface,
                radius: 13,
                child: Icon(
                  Icons.chevron_right,
                  size: 17,
                  color: scheme.onSurface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Lightweight glass appearance: no per-item BackdropFilter/GPU blur.
  Widget _glass(BuildContext context, Color accent) => Container(
    margin: const EdgeInsets.symmetric(vertical: 7),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    decoration: _dec(
      context,
      accent,
      radius: 25,
      elevated: true,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.15),
          accent.withValues(alpha: 0.20),
          accent.withValues(alpha: 0.10),
        ],
      ),
    ),
    child: Column(
      children: [
        Expanded(child: _art(accent)),
        const SizedBox(height: 8),
        _label(context),
      ],
    ),
  );

  Widget _filledCircle(BuildContext context, Color accent) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        width: 83,
        height: 83,
        decoration: _dec(
          context,
          accent,
          radius: 55,
          color: accent.withValues(alpha: 0.17),
        ),
        clipBehavior: Clip.antiAlias,
        child: _art(accent, size: 47, fit: BoxFit.cover),
      ),
      const SizedBox(height: 6),
      _label(context),
    ],
  );

  Widget _editorial(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: _dec(context, accent, radius: 15, elevated: true),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: SizedBox(
              width: double.infinity,
              child: ColoredBox(
                color: accent.withValues(alpha: 0.12),
                child: _art(accent, size: 55, fit: BoxFit.cover),
              ),
            ),
          ),
          ColoredBox(
            color: scheme.surface,
            child: SizedBox(
              width: double.infinity,
              height: 32,
              child: Center(child: _label(context)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticket(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: 0.08),
            blurRadius: 9,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipPath(
        clipper: const _TicketClipper(),
        child: ColoredBox(
          color: accent.withValues(alpha: 0.12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 10, 11, 9),
            child: Column(
              children: [
                if (item.badge != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4,
                        ),
                        child: _label(
                          context,
                          text: item.badge,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  )
                else
                  const SizedBox(height: 24),
                Expanded(child: _art(accent, size: 36)),
                _label(context, size: 13),
                const SizedBox(height: 8),
                Container(
                  height: 1,
                  color: accent.withValues(alpha: 0.35),
                ),
                const SizedBox(height: 6),
                _label(
                  context,
                  text: item.detail ?? '',
                  size: 11,
                  color: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _doubleLayer(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: 45,
          left: 3,
          right: 3,
          bottom: 5,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 40, 8, 11),
            decoration: _dec(
              context,
              accent,
              radius: 20,
              elevated: true,
              color: scheme.surface,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _label(context, size: 15),
                if (item.subtitle != null) ...[
                  const SizedBox(height: 5),
                  _label(
                    context,
                    text: item.subtitle,
                    size: 10,
                    bold: false,
                    maxLines: 2,
                  ),
                ],
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Container(
            width: 79,
            height: 79,
            margin: const EdgeInsets.only(top: 5),
            decoration: _dec(
              context,
              accent,
              radius: 23,
              elevated: true,
              color: accent.withValues(alpha: 0.13),
            ),
            child: _art(accent, size: 41),
          ),
        ),
      ],
    );
  }

  Widget _iconSquare(BuildContext context, Color accent) => Container(
    margin: const EdgeInsets.symmetric(vertical: 5),
    decoration: _dec(context, accent, radius: 17, elevated: true),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Expanded(child: _art(accent)),
        _label(context),
        const SizedBox(height: 10),
        Container(
          height: 5,
          width: double.infinity,
          color: accent,
        ),
      ],
    ),
  );

  Widget _mixedMedia(BuildContext context, Color accent) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: _dec(
        context,
        accent,
        radius: 20,
        elevated: true,
        gradient: LinearGradient(
          colors: [
            accent.withValues(alpha: 0.18),
            accent.withValues(alpha: 0.07),
          ],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          SizedBox(
            width: 85,
            height: double.infinity,
            child: ColoredBox(
              color: accent.withValues(alpha: 0.10),
              child: _art(accent, size: 55, fit: BoxFit.cover),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 11, 9, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(context, size: 14, align: TextAlign.start),
                  const SizedBox(height: 5),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: _label(
                        context,
                        text: item.subtitle ?? '',
                        size: 11,
                        bold: false,
                        maxLines: 2,
                        align: TextAlign.start,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: CircleAvatar(
                      radius: 13,
                      backgroundColor: scheme.surface,
                      child: Icon(
                        Icons.chevron_right,
                        size: 19,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent(context);
    final child = switch (style) {
      UiHorizontalStyle.circleOutline => _circleOutline(context, accent),
      UiHorizontalStyle.roundedTiles => _roundedTile(context, accent),
      UiHorizontalStyle.premiumCards => _premiumCard(context, accent),
      UiHorizontalStyle.pillChips => _pill(context, accent),
      UiHorizontalStyle.imageBadgeTiles => _imageBadge(context, accent),
      UiHorizontalStyle.minimalTiles => _minimal(context, accent),
      UiHorizontalStyle.gradientCards => _gradient(context, accent),
      UiHorizontalStyle.softGlassChips => _glass(context, accent),
      UiHorizontalStyle.circularFilledAvatars =>
        _filledCircle(context, accent),
      UiHorizontalStyle.editorialMiniCards => _editorial(context, accent),
      UiHorizontalStyle.ticketPromoCards => _ticket(context, accent),
      UiHorizontalStyle.doubleLayerCards => _doubleLayer(context, accent),
      UiHorizontalStyle.iconTopSquares => _iconSquare(context, accent),
      UiHorizontalStyle.mixedMediaCards => _mixedMedia(context, accent),
    };

    return Opacity(
      opacity: item.enabled ? 1 : 0.46,
      child: Semantics(
        button: onTap != null,
        label: item.title,
        enabled: item.enabled,
        selected: selected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Actual ticket silhouette with two side notches; no extra painter package.
class _TicketClipper extends CustomClipper<Path> {
  const _TicketClipper();

  @override
  Path getClip(Size size) {
    final outer = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(17),
        ),
      );
    final notches = Path()
      ..addOval(
        Rect.fromCircle(
          center: Offset(0, size.height * 0.73),
          radius: 7,
        ),
      )
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width, size.height * 0.73),
          radius: 7,
        ),
      );
    return Path.combine(PathOperation.difference, outer, notches);
  }

  @override
  bool shouldReclip(covariant _TicketClipper oldClipper) => false;
}
