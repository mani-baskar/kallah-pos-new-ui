import 'package:flutter/material.dart';

import '../core/ui_item.dart';
import '../core/ui_styles.dart';

/// Developer-selected, project-independent vertical category picker.
///
/// This is an icon-first stack of tappable tiles, not a business record list.
/// Parent pages own data, navigation, permissions and order persistence.
///
/// Place inside Expanded or another bounded-height parent. Supply a new items
/// list when external data/order changes; stable unique IDs are required.
class UiVerticalScroll<T> extends StatefulWidget {
  const UiVerticalScroll({
    super.key,
    required this.items,
    required this.style,
    this.onTap,
    this.onReorder,
    this.reorderable = true,
    this.selectedId,
    this.itemHeight,
    this.spacing = 10,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.controller,
  }) : assert(spacing >= 0),
       assert(itemHeight == null || itemHeight > 0);

  final List<UiItem<T>> items;
  final UiVerticalStyle style;
  final ValueChanged<UiItem<T>>? onTap;
  final ValueChanged<List<UiItem<T>>>? onReorder;
  final bool reorderable;
  final String? selectedId;
  final double? itemHeight;
  final double spacing;
  final EdgeInsets padding;
  final ScrollController? controller;

  @override
  State<UiVerticalScroll<T>> createState() => _UiVerticalScrollState<T>();
}

class _UiVerticalScrollState<T> extends State<UiVerticalScroll<T>> {
  late List<UiItem<T>> _displayItems;

  @override
  void initState() {
    super.initState();
    _displayItems = List<UiItem<T>>.of(widget.items);
  }

  @override
  void didUpdateWidget(covariant UiVerticalScroll<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.items, widget.items)) {
      _displayItems = List<UiItem<T>>.of(widget.items);
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    setState(() {
      final moved = _displayItems.removeAt(oldIndex);
      _displayItems.insert(newIndex, moved);
    });
    widget.onReorder?.call(List<UiItem<T>>.unmodifiable(_displayItems));
  }

  Widget _tile(UiItem<T> item) => _VerticalTile<T>(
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
      'UiVerticalScroll: item IDs must be unique.',
    );

    final copyLines = 1 + (_displayItems.any((x) => x.subtitle != null) ? 1 : 0) +
        (_displayItems.any((x) => x.detail != null) ? 1 : 0);
    final accessibleIconHeight = 110.0 +
        MediaQuery.textScalerOf(context).scale(copyLines * 20.0);
    final defaultHeight = widget.style == UiVerticalStyle.iconTopSquares &&
            accessibleIconHeight > widget.style.defaultItemHeight
        ? accessibleIconHeight
        : widget.style.defaultItemHeight;
    final height = widget.itemHeight ?? defaultHeight;
    if (!widget.reorderable) {
      return ListView.builder(
        controller: widget.controller,
        padding: widget.padding,
        itemCount: _displayItems.length,
        itemBuilder: (context, index) {
          final item = _displayItems[index];
          return Padding(
            key: ValueKey(item.id),
            padding: EdgeInsets.only(bottom: widget.spacing),
            child: SizedBox(height: height, child: _tile(item)),
          );
        },
      );
    }

    return ReorderableListView.builder(
      scrollController: widget.controller,
      padding: widget.padding,
      buildDefaultDragHandles: false,
      itemCount: _displayItems.length,
      onReorderItem: _reorder,
      proxyDecorator: (child, index, animation) =>
          Material(type: MaterialType.transparency, child: child),
      itemBuilder: (context, index) {
        final item = _displayItems[index];
        final platform = Theme.of(context).platform;
        final desktop = platform == TargetPlatform.windows ||
            platform == TargetPlatform.macOS ||
            platform == TargetPlatform.linux;
        return Padding(
          key: ValueKey(item.id),
          padding: EdgeInsets.only(bottom: widget.spacing),
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ReorderableDelayedDragStartListener(
                  index: index,
                  enabled: item.enabled,
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: desktop ? 34 : 0,
                    ),
                    child: _tile(item),
                  ),
                ),
                if (desktop && item.enabled)
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    bottom: 0,
                    child: ReorderableDragStartListener(
                      index: index,
                      child: Tooltip(
                        message: 'Drag to reorder',
                        child: SizedBox(
                          width: 32,
                          child: Center(
                            child: Icon(
                              Icons.drag_indicator,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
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

class _VerticalTile<T> extends StatelessWidget {
  const _VerticalTile({
    required this.item,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final UiItem<T> item;
  final UiVerticalStyle style;
  final bool selected;
  final VoidCallback? onTap;

  Color _accent(BuildContext context) =>
      item.color ?? Theme.of(context).colorScheme.primary;

  Widget _art(Color accent, {double size = 30, BoxFit fit = BoxFit.contain}) {
    if (item.image case final ImageProvider image) {
      return Image(
        image: image,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stackTrace) => Center(
          child: Icon(item.icon ?? Icons.image_outlined, color: accent, size: size),
        ),
      );
    }
    return Center(
      child: Icon(item.icon ?? Icons.category_outlined, color: accent, size: size),
    );
  }

  Widget _copy(
    BuildContext context, {
    bool onAccent = false,
    CrossAxisAlignment alignment = CrossAxisAlignment.start,
    TextAlign textAlign = TextAlign.start,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final ink = onAccent ? Colors.white : scheme.onSurface;
    final secondary = onAccent
        ? Colors.white.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Text(
          item.title,
          textAlign: textAlign,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        if (item.subtitle != null) ...[
          const SizedBox(height: 3),
          Text(
            item.subtitle!,
            textAlign: textAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: secondary),
          ),
        ],
        if (item.detail != null) ...[
          const SizedBox(height: 3),
          Text(
            item.detail!,
            textAlign: textAlign,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: secondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _badge(BuildContext context, Color accent, {bool onAccent = false}) {
    final label = item.badge;
    if (label == null || label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: onAccent
            ? Colors.white.withValues(alpha: 0.18)
            : accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: onAccent ? Colors.white : accent,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _chevron(BuildContext context, {bool onAccent = false}) => Icon(
    Icons.chevron_right_rounded,
    size: 21,
    color: onAccent ? Colors.white : Theme.of(context).colorScheme.onSurfaceVariant,
  );

  BoxDecoration _dec(
    BuildContext context,
    Color accent, {
    double radius = 18,
    Color? color,
    Gradient? gradient,
    bool elevated = false,
    bool outlined = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: gradient == null ? (color ?? scheme.surfaceContainerLow) : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: selected
            ? scheme.primary
            : outlined
                ? accent.withValues(alpha: 0.4)
                : scheme.outlineVariant.withValues(alpha: 0.4),
        width: selected ? 2.2 : 1,
      ),
      boxShadow: elevated
          ? [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: 0.09),
                blurRadius: 9,
                offset: const Offset(0, 3),
              ),
            ]
          : null,
    );
  }

  Widget _circle(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: _dec(context, accent, radius: 42, outlined: true),
    child: Row(
      children: [
        Container(
          width: 54,
          height: 54,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accent, width: 2),
          ),
          child: ClipOval(child: _art(accent, size: 30)),
        ),
        const SizedBox(width: 12),
        Expanded(child: _copy(context)),
        _badge(context, accent),
        const SizedBox(width: 4),
        _chevron(context),
      ],
    ),
  );

  Widget _rounded(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
    decoration: _dec(
      context,
      accent,
      radius: 19,
      color: accent.withValues(alpha: 0.11),
    ),
    child: Row(
      children: [
        Container(
          width: 55,
          height: 55,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.17),
            borderRadius: BorderRadius.circular(15),
          ),
          padding: const EdgeInsets.all(8),
          child: _art(accent, size: 34),
        ),
        const SizedBox(width: 13),
        Expanded(child: _copy(context)),
        _badge(context, accent),
      ],
    ),
  );

  Widget _premium(BuildContext context, Color accent) => Container(
    decoration: _dec(context, accent, radius: 20, elevated: true),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        SizedBox(
          width: 112,
          height: double.infinity,
          child: ColoredBox(
            color: accent.withValues(alpha: 0.17),
            child: _art(accent, size: 67, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 13),
        Expanded(child: _copy(context)),
        Padding(
          padding: const EdgeInsets.only(right: 11),
          child: _badge(context, accent),
        ),
      ],
    ),
  );

  Widget _pill(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: _dec(
      context,
      accent,
      radius: 48,
      color: accent.withValues(alpha: 0.13),
    ),
    child: Row(
      children: [
        SizedBox(width: 44, height: 44, child: _art(accent, size: 30)),
        const SizedBox(width: 9),
        Expanded(child: _copy(context)),
        _badge(context, accent),
        const SizedBox(width: 4),
        CircleAvatar(
          radius: 16,
          backgroundColor: accent.withValues(alpha: 0.14),
          child: Icon(Icons.chevron_right, color: accent, size: 19),
        ),
      ],
    ),
  );

  Widget _imageBadge(BuildContext context, Color accent) => Container(
    decoration: _dec(context, accent, radius: 22, elevated: true),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    child: Row(
      children: [
        Container(
          width: 62,
          height: 62,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: _art(accent, size: 36, fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        Expanded(child: _copy(context)),
        _badge(context, accent),
      ],
    ),
  );

  Widget _minimal(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
    decoration: _dec(context, accent, radius: 15, outlined: true),
    child: Row(
      children: [
        SizedBox(width: 47, height: 47, child: _art(accent, size: 35)),
        const SizedBox(width: 13),
        Expanded(child: _copy(context)),
        _badge(context, accent),
        const SizedBox(width: 5),
        _chevron(context),
      ],
    ),
  );

  Widget _gradient(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    decoration: _dec(
      context,
      accent,
      radius: 19,
      elevated: true,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accent, Color.lerp(accent, Colors.black, 0.22)!],
      ),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 54,
          height: 54,
          child: IconTheme(
            data: const IconThemeData(color: Colors.white),
            child: item.image == null
                ? Icon(item.icon ?? Icons.category_outlined, size: 35)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(13),
                    child: _art(Colors.white, size: 35, fit: BoxFit.cover),
                  ),
          ),
        ),
        const SizedBox(width: 11),
        Container(width: 1, height: 39, color: Colors.white54),
        const SizedBox(width: 12),
        Expanded(child: _copy(context, onAccent: true)),
        _badge(context, accent, onAccent: true),
        _chevron(context, onAccent: true),
      ],
    ),
  );

  /// A glass-like surface without expensive per-item BackdropFilter.
  Widget _glass(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
    decoration: _dec(
      context,
      accent,
      radius: 24,
      elevated: true,
      gradient: LinearGradient(
        colors: [
          Theme.of(context).colorScheme.surfaceContainerLow,
          accent.withValues(alpha: 0.15),
        ],
      ),
    ),
    child: Row(
      children: [
        Container(
          height: 54,
          width: 54,
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(17),
          ),
          child: _art(accent, size: 32),
        ),
        const SizedBox(width: 12),
        Expanded(child: _copy(context)),
        _badge(context, accent),
        const SizedBox(width: 4),
        _chevron(context),
      ],
    ),
  );

  Widget _filledAvatar(BuildContext context, Color accent) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
    decoration: _dec(context, accent, radius: 22, elevated: true),
    child: Row(
      children: [
        Container(
          width: 61,
          height: 61,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.22),
            shape: BoxShape.circle,
          ),
          child: _art(accent, size: 39, fit: BoxFit.cover),
        ),
        const SizedBox(width: 13),
        Expanded(child: _copy(context)),
        _badge(context, accent),
      ],
    ),
  );

  Widget _editorial(BuildContext context, Color accent) => Container(
    decoration: _dec(context, accent, radius: 18, elevated: true),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        SizedBox(
          width: 125,
          height: double.infinity,
          child: ColoredBox(
            color: accent.withValues(alpha: 0.12),
            child: _art(accent, size: 65, fit: BoxFit.cover),
          ),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _copy(context),
              if (item.badge != null) ...[
                const SizedBox(height: 7),
                _badge(context, accent),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 9),
          child: _chevron(context),
        ),
      ],
    ),
  );

  Widget _ticket(BuildContext context, Color accent) => Stack(
    children: [
      Positioned.fill(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 7),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: _dec(
            context,
            accent,
            radius: 17,
            elevated: true,
            color: accent.withValues(alpha: 0.12),
          ),
          child: Row(
            children: [
              SizedBox(width: 53, height: 53, child: _art(accent, size: 37)),
              const SizedBox(width: 12),
              Container(width: 1, height: 51, color: accent.withValues(alpha: 0.4)),
              const SizedBox(width: 13),
              Expanded(child: _copy(context)),
              _badge(context, accent),
            ],
          ),
        ),
      ),
      Positioned(
        left: 0,
        top: 35,
        child: CircleAvatar(
          radius: 9,
          backgroundColor: Theme.of(context).colorScheme.surface,
        ),
      ),
      Positioned(
        right: 0,
        top: 35,
        child: CircleAvatar(
          radius: 9,
          backgroundColor: Theme.of(context).colorScheme.surface,
        ),
      ),
    ],
  );

  Widget _doubleLayer(BuildContext context, Color accent) => Stack(
    children: [
      Positioned(
        top: 9,
        bottom: 1,
        left: 10,
        right: 5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(19),
          ),
        ),
      ),
      Positioned(
        top: 1,
        bottom: 9,
        left: 1,
        right: 14,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: _dec(context, accent, radius: 19, elevated: true),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: _art(accent, size: 34),
              ),
              const SizedBox(width: 12),
              Expanded(child: _copy(context)),
              _badge(context, accent),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _iconTop(BuildContext context, Color accent) => Container(
    decoration: _dec(
      context,
      accent,
      radius: 19,
      elevated: true,
      color: accent.withValues(alpha: 0.10),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(height: 53, width: 66, child: _art(accent, size: 45)),
        const SizedBox(height: 5),
        Flexible(
          child: _copy(
            context,
            alignment: CrossAxisAlignment.center,
            textAlign: TextAlign.center,
          ),
        ),
        if (item.badge != null) ...[
          const SizedBox(height: 4),
          _badge(context, accent),
        ],
      ],
    ),
  );

  Widget _mixedMedia(BuildContext context, Color accent) => Container(
    decoration: _dec(context, accent, radius: 20, elevated: true),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        const SizedBox(width: 10),
        SizedBox(
          height: 42,
          width: 42,
          child: Icon(item.icon ?? Icons.category_outlined, color: accent, size: 30),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _copy(context),
              if (item.badge != null) ...[
                const SizedBox(height: 5),
                _badge(context, accent),
              ],
            ],
          ),
        ),
        SizedBox(
          width: 116,
          height: double.infinity,
          child: ColoredBox(
            color: accent.withValues(alpha: 0.15),
            child: _art(accent, size: 58, fit: BoxFit.cover),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = _accent(context);
    final surface = switch (style) {
      UiVerticalStyle.circleOutline => _circle(context, accent),
      UiVerticalStyle.roundedTiles => _rounded(context, accent),
      UiVerticalStyle.premiumCards => _premium(context, accent),
      UiVerticalStyle.pillChips => _pill(context, accent),
      UiVerticalStyle.imageBadgeTiles => _imageBadge(context, accent),
      UiVerticalStyle.minimalTiles => _minimal(context, accent),
      UiVerticalStyle.gradientCards => _gradient(context, accent),
      UiVerticalStyle.softGlassChips => _glass(context, accent),
      UiVerticalStyle.circularFilledAvatars => _filledAvatar(context, accent),
      UiVerticalStyle.editorialMiniCards => _editorial(context, accent),
      UiVerticalStyle.ticketPromoCards => _ticket(context, accent),
      UiVerticalStyle.doubleLayerCards => _doubleLayer(context, accent),
      UiVerticalStyle.iconTopSquares => _iconTop(context, accent),
      UiVerticalStyle.mixedMediaCards => _mixedMedia(context, accent),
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
            borderRadius: BorderRadius.circular(19),
            child: surface,
          ),
        ),
      ),
    );
  }
}
