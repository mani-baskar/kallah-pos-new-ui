import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';

import 'core/ui_item.dart';
import 'core/ui_styles.dart';

/// Module-level navigation, not a replacement for the application's main menu.
///
/// The parent supplies stable sub-module IDs and existing pages. This widget
/// owns only the selected tab and swipe synchronization; it never reads a
/// database, changes module permissions, or creates a second route registry.
class UiSubModuleNavigation<T> extends StatefulWidget {
  const UiSubModuleNavigation({
    super.key,
    required this.items,
    required this.style,
    required this.pageBuilder,
    this.onChanged,
    this.onReorder,
    this.reorderable = true,
    this.selectedId,
    this.contentHeight = 260,
    this.navigationWidth = 226,
  }) : assert(contentHeight > 0),
       assert(navigationWidth > 0);

  final List<UiItem<T>> items;
  final UiSubModuleStyle style;
  final Widget Function(BuildContext, UiItem<T>) pageBuilder;
  final ValueChanged<UiItem<T>>? onChanged;

  /// Emits the new sub-module order using original stable item IDs.
  /// The parent can persist it locally when real module pages are connected.
  final ValueChanged<List<UiItem<T>>>? onReorder;
  final bool reorderable;
  final String? selectedId;
  final double contentHeight;
  final double navigationWidth;

  @override
  State<UiSubModuleNavigation<T>> createState() => _UiSubModuleNavigationState<T>();
}

class _UiSubModuleNavigationState<T> extends State<UiSubModuleNavigation<T>> {
  static const _idleDelay = Duration(seconds: 5);
  static const _slideDuration = Duration(milliseconds: 260);
  late final PageController _pageController;
  late final ScrollController _tabScrollController;
  late List<UiItem<T>> _displayItems;
  late int _selectedIndex;
  Timer? _idleTimer;
  bool _tabsVisible = true;
  bool _draggingTab = false;
  int _activePointers = 0;
  List<double> _compactWidths = const [];
  double _compactHeight = 32;

  // All business modules share this rule. Never depend on a label, its
  // translation, or a caller's incoming order to locate Overview.
  List<UiItem<T>> _overviewFirst(List<UiItem<T>> items) => [
    ...items.where((item) => item.id == 'overview'),
    ...items.where((item) => item.id != 'overview'),
  ];

  List<UiItem<T>> get _available =>
      _displayItems.where((item) => item.enabled).toList(growable: false);

  int _indexFor(List<UiItem<T>> items, String? id) {
    final found = items.indexWhere((item) => item.id == id);
    return found < 0 ? 0 : found;
  }

  @override
  void initState() {
    super.initState();
    _displayItems = _overviewFirst(widget.items);
    _selectedIndex = _indexFor(_available, widget.selectedId);
    _pageController = PageController(initialPage: _selectedIndex);
    _tabScrollController = ScrollController();
    _restartIdleTimer();
    _scheduleActiveTabScroll(jump: true);
  }

  @override
  void didUpdateWidget(covariant UiSubModuleNavigation<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previousItems = _available;
    final previousId = previousItems.isEmpty
        ? null
        : previousItems[_selectedIndex < previousItems.length
            ? _selectedIndex
            : previousItems.length - 1].id;
    if (!identical(oldWidget.items, widget.items)) {
      _displayItems = _overviewFirst(widget.items);
    }
    final items = _available;
    final externalSelectionChanged = oldWidget.selectedId != widget.selectedId;
    final targetId = externalSelectionChanged && widget.selectedId != null
        ? widget.selectedId
        : previousId;
    final nextIndex = _indexFor(items, targetId);
    if (_selectedIndex == nextIndex) return;
    _selectedIndex = nextIndex;
    if (_pageController.hasClients && items.isNotEmpty) {
      _pageController.jumpToPage(nextIndex);
    }
    _onActivity();
    _scheduleActiveTabScroll();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _tabScrollController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  bool get _keepNavigationVisible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  bool get _showNavigation => _keepNavigationVisible || _tabsVisible;

  void _restartIdleTimer() {
    _idleTimer?.cancel();
    if (_keepNavigationVisible) return;
    _idleTimer = Timer(_idleDelay, () {
      if (!mounted || _keepNavigationVisible) return;
      if (_draggingTab || _activePointers > 0) {
        _restartIdleTimer();
        return;
      }
      if (_tabsVisible) setState(() => _tabsVisible = false);
    });
  }

  // Pointer down/up and nested content scrolls count as activity. The timer
  // never changes business data and costs no frames while the user is idle.
  void _onActivity() {
    if (!mounted) return;
    if (!_tabsVisible) {
      setState(() => _tabsVisible = true);
      _scheduleActiveTabScroll();
    }
    _restartIdleTimer();
  }

  void _beginTabDrag(int index) {
    _draggingTab = true;
    _idleTimer?.cancel();
  }

  void _endTabDrag(int index) {
    _draggingTab = false;
    _onActivity();
  }

  // Lazy tab builders do not guarantee that a distant tab has a render object.
  // Scroll by stable item widths / measured viewport instead of ensureVisible,
  // which cannot find a fourth or fifth tab until it has been built.
  void _scheduleActiveTabScroll({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showNavigation || !_tabScrollController.hasClients) return;
      final items = _available;
      if (items.isEmpty || _selectedIndex >= items.length) return;
      final viewport = _tabScrollController.position.viewportDimension;
      if (viewport <= 0) return;

      double center;
      if (widget.style.isVertical) {
        // Vertical templates use a compact stack; larger cards and accordion
        // sections have correspondingly taller rows.
        double rowHeight(int i) => switch (widget.style) {
          UiSubModuleStyle.stackedCards ||
          UiSubModuleStyle.categoryTiles => 70.0,
          UiSubModuleStyle.hybridCardList =>
            (_selectedIndex == i ? 65.0 : 44.0) + 6.0,
          UiSubModuleStyle.accordionSections => 98.0,
          _ => 50.0,
        };
        center = 8;
        for (var i = 0; i < _selectedIndex; i++) {
          center += rowHeight(i);
        }
        center += rowHeight(_selectedIndex) / 2;
      } else {
        final compact = widget.style == UiSubModuleStyle.compactPills;
        if (compact && _compactWidths.length != items.length) return;
        final gap = compact ? 4.0 : 8.0;
        double width(int i) => compact
            ? _compactWidths[i]
            : _horizontalWidth(context, items[i]);
        center = compact ? 8 : 12;
        for (var i = 0; i < _selectedIndex; i++) {
          center += width(i) + gap;
        }
        center += width(_selectedIndex) / 2;
      }

      final target = (center - viewport / 2)
          .clamp(0.0, _tabScrollController.position.maxScrollExtent)
          .toDouble();
      if ((_tabScrollController.offset - target).abs() < 2) return;
      if (jump) {
        _tabScrollController.jumpTo(target);
      } else {
        _tabScrollController.animateTo(
          target,
          duration: _slideDuration,
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _select(int index, {bool fromSwipe = false}) {
    final items = _available;
    if (index < 0 || index >= items.length) return;
    _onActivity();
    if (index != _selectedIndex) {
      setState(() => _selectedIndex = index);
      widget.onChanged?.call(items[index]);
    }
    _scheduleActiveTabScroll();
    if (!fromSwipe && _pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  // Match the existing horizontal/vertical UI Kit's delayed-drag ordering
  // contract. Page selection follows the stable ID, never the old index.
  void _reorder(int oldIndex, int newIndex) {
    final items = _available.toList();
    if (oldIndex < 0 || oldIndex >= items.length ||
        newIndex < 0 || newIndex >= items.length) return;
    final overviewPinned = items.first.id == 'overview';
    if (overviewPinned && oldIndex == 0) return;
    final destination = overviewPinned && newIndex == 0 ? 1 : newIndex;
    if (oldIndex == destination) return;
    final activeId = items[_selectedIndex].id;
    final moved = items.removeAt(oldIndex);
    items.insert(destination, moved);
    setState(() {
      // Disabled items are not shown in navigation or moved accidentally.
      _displayItems = _overviewFirst([
        ...items,
        ..._displayItems.where((item) => !item.enabled),
      ]);
      _selectedIndex = _indexFor(_available, activeId);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(_selectedIndex);
      }
    });
    widget.onReorder?.call(List<UiItem<T>>.unmodifiable(_displayItems));
    _onActivity();
    _scheduleActiveTabScroll();
  }

  Widget _pages(List<UiItem<T>> items) => Listener(
    onPointerDown: (_) {
      _activePointers++;
      _onActivity();
    },
    onPointerMove: (_) {
      if (!_tabsVisible) _onActivity();
    },
    onPointerUp: (_) {
      if (_activePointers > 0) _activePointers--;
      _onActivity();
    },
    onPointerCancel: (_) {
      if (_activePointers > 0) _activePointers--;
      _onActivity();
    },
    onPointerSignal: (_) => _onActivity(),
    child: NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification ||
            notification is UserScrollNotification) {
          _onActivity();
        }
        return false;
      },
      child: SizedBox(
        height: widget.contentHeight,
        child: PageView.builder(
          controller: _pageController,
          itemCount: items.length,
          onPageChanged: (index) => _select(index, fromSwipe: true),
          itemBuilder: (context, index) => KeyedSubtree(
            key: ValueKey('sub-module-page-' + items[index].id),
            child: widget.pageBuilder(context, items[index]),
          ),
        ),
      ),
    ),
  );

  double get _horizontalHeight => switch (widget.style) {
    UiSubModuleStyle.compactPills => _compactHeight,
    // Templates 02 and 05: taller portrait cards with prominent artwork.
    UiSubModuleStyle.segmentedCards ||
    UiSubModuleStyle.glassCards => 166,
    UiSubModuleStyle.featureCards => 90,
    UiSubModuleStyle.cinematicPoster => 218,
    UiSubModuleStyle.centerHeadlinePoster => 204,
    UiSubModuleStyle.editorialStripPoster => 196,
    _ => 56,
  };

  // Template 04 uses the real label width rather than a 104px fixed slot.
  // Measure with the theme and system text scaler so every title fits at
  // larger accessibility fonts too. Keep other 16 templates unchanged.
  double _underlinedTabWidth(BuildContext context, UiItem<T> item) {
    final painter = TextPainter(
      text: TextSpan(
        text: item.title,
        style: DefaultTextStyle.of(context).style.merge(
          const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final measured = (painter.width + 32).ceilToDouble();
    painter.dispose();
    return measured < 104 ? 104 : measured;
  }

  double _horizontalWidth(BuildContext context, UiItem<T> item) =>
      switch (widget.style) {
        UiSubModuleStyle.pillTabs => 110,
        UiSubModuleStyle.segmentedCards => 128,
        UiSubModuleStyle.iconLabelTabs => 136,
        UiSubModuleStyle.underlinedTabs => _underlinedTabWidth(context, item),
        UiSubModuleStyle.glassCards => 128,
        UiSubModuleStyle.compactChips => 118,
        UiSubModuleStyle.featureCards => 178,
        UiSubModuleStyle.cinematicPoster => 150,
        UiSubModuleStyle.centerHeadlinePoster => 168,
        UiSubModuleStyle.editorialStripPoster => 160,
        _ => 116,
      };

  static const _compactLabelStyle = TextStyle(
    fontSize: 13,
    height: 1.2,
    fontWeight: FontWeight.w600,
  );

  // A single highlight follows the real PageView position, including finger
  // swipes. Text is measured at the user's font scale rather than truncated.
  Widget _compactNavigation(List<UiItem<T>> items) => LayoutBuilder(
    builder: (context, constraints) {
      final widths = <double>[];
      final labelStyle = DefaultTextStyle.of(context).style
          .merge(_compactLabelStyle);
      final maxLabelWidth = constraints.maxWidth.isFinite
          ? (constraints.maxWidth - 40).clamp(1.0, double.infinity).toDouble()
          : double.infinity;
      var labelHeight = 0.0;
      for (final item in items) {
        final painter = TextPainter(
          text: TextSpan(text: item.title, style: labelStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: maxLabelWidth);
        widths.add(
          (painter.width + 24)
              .ceilToDouble()
              .clamp(48.0, double.infinity)
              .toDouble(),
        );
        labelHeight = labelHeight > painter.height
            ? labelHeight
            : painter.height;
        painter.dispose();
      }
      const gap = 4.0;
      const inset = 8.0;
      final naturalWidth =
          widths.fold<double>(0, (sum, width) => sum + width) +
          gap * (items.length - 1) +
          inset * 2;
      final extra =
          constraints.maxWidth.isFinite && constraints.maxWidth > naturalWidth
          ? (constraints.maxWidth - naturalWidth) / items.length
          : 0.0;
      final nextWidths = widths.map((width) => width + extra).toList();
      final metricsChanged =
          _compactWidths.length != nextWidths.length ||
          List.generate(
            nextWidths.length,
            (i) => i,
          ).any((i) => _compactWidths[i] != nextWidths[i]);
      _compactWidths = nextWidths;
      if (metricsChanged) _scheduleActiveTabScroll(jump: true);
      final pillHeight = (labelHeight + 6).ceilToDouble();
      _compactHeight = (pillHeight + 4).clamp(32.0, double.infinity).toDouble();
      final starts = <double>[];
      var start = inset;
      for (final width in _compactWidths) {
        starts.add(start);
        start += width + gap;
      }
      final colors = Theme.of(context).colorScheme;
      double extent(int index) =>
          _compactWidths[index] + (index == items.length - 1 ? 0 : gap);

      Widget tab(int index) {
        final item = items[index];
        return SizedBox(
          width: _compactWidths[index],
          child: Semantics(
            button: true,
            selected: index == _selectedIndex,
            label: item.title,
            excludeSemantics: true,
            onTap: () => _select(index),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('sub-module-tab-${widget.style.id}-${item.id}'),
                borderRadius: BorderRadius.circular(_compactHeight / 2),
                onTap: () => _select(index),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 120),
                      style: labelStyle.copyWith(
                        color: index == _selectedIndex
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                      ),
                      child: Text(item.title, textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return SizedBox(
        height: _compactHeight,
        child: ClipRect(
          child: SingleChildScrollView(
            controller: _tabScrollController,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: start - gap + inset,
              height: _compactHeight,
              child: AnimatedBuilder(
                animation: _pageController,
                builder: (context, _) {
                  final page =
                      _pageController.hasClients &&
                          _pageController.position.hasContentDimensions
                      ? (_pageController.page ?? _selectedIndex.toDouble())
                            .clamp(0.0, items.length - 1.0)
                      : _selectedIndex.toDouble();
                  final first = page.floor();
                  final last = page.ceil();
                  final fraction = page - first;
                  return Stack(
                    children: [
                      PositionedDirectional(
                        start:
                            starts[first] +
                            (starts[last] - starts[first]) * fraction,
                        width:
                            _compactWidths[first] +
                            (_compactWidths[last] - _compactWidths[first]) *
                                fraction,
                        top: (_compactHeight - pillHeight) / 2,
                        height: pillHeight,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            key: const ValueKey('sub-module-active-pill'),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(
                                _compactHeight / 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.reorderable)
                        ReorderableListView.builder(
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          primary: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: inset,
                          ),
                          buildDefaultDragHandles: false,
                          itemExtentBuilder: (index, _) => extent(index),
                          onReorderStart: _beginTabDrag,
                          onReorderEnd: _endTabDrag,
                          onReorderItem: _reorder,
                          proxyDecorator: (child, index, animation) => Material(
                            type: MaterialType.transparency,
                            child: child,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, index) => Padding(
                            key: ValueKey(items[index].id),
                            padding: EdgeInsetsDirectional.only(
                              end: index == items.length - 1 ? 0 : gap,
                            ),
                            child: ReorderableDelayedDragStartListener(
                              index: index,
                              enabled: items[index].id != 'overview',
                              child: tab(index),
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: inset,
                          ),
                          child: Row(
                            children: [
                              for (var index = 0; index < items.length; index++)
                                Padding(
                                  padding: EdgeInsetsDirectional.only(
                                    end: index == items.length - 1 ? 0 : gap,
                                  ),
                                  child: tab(index),
                                ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );

  /// Image-backed poster tabs use the existing UiItem.image model. When an
  /// image is absent (e.g. offline Test previews), theme-based abstract artwork
  /// fills the same surface; no new assets, network or custom icon is needed.
  Widget _posterContent(
    BuildContext context,
    UiItem<T> item,
    UiSubModuleStyle style,
  ) {
    final colors = Theme.of(context).colorScheme;
    final center = style == UiSubModuleStyle.centerHeadlinePoster;
    final editorial = style == UiSubModuleStyle.editorialStripPoster;
    final primary = item.color ?? colors.primary;
    final secondary = colors.tertiary;
    final fallback = Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.lerp(primary, secondary, 0.20)!,
                Color.lerp(primary, secondary, 0.70)!,
                colors.secondary.withValues(alpha: 0.92),
              ],
            ),
          ),
        ),
        Positioned(
          top: -32,
          right: -37,
          child: Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.27),
                width: 20,
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 23,
          left: -42,
          child: Transform.rotate(
            angle: -0.35,
            child: Container(
              width: 144,
              height: 60,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.17),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ],
    );
    final photo = item.image == null
        ? fallback
        : Image(
            image: item.image!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          );
    final caption = Text(
      item.title,
      textAlign: center ? TextAlign.center : TextAlign.left,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 17,
        fontWeight: FontWeight.w800,
        height: 1.12,
        shadows: [
          Shadow(
            color: Colors.black54,
            blurRadius: 9,
            offset: Offset(0, 2),
          ),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        photo,
        // Keep text readable even when callers supply bright product photos.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: center ? Alignment.topCenter : Alignment.center,
              end: Alignment.bottomCenter,
              colors: center
                  ? [
                      Colors.black.withValues(alpha: 0.32),
                      Colors.black.withValues(alpha: 0.28),
                    ]
                  : [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.14),
                      Colors.black.withValues(alpha: 0.78),
                    ],
            ),
          ),
        ),
        if (center)
          Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 15,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.34),
                ),
              ),
              child: caption,
            ),
          )
        else if (editorial)
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 11,
                vertical: 13,
              ),
              color: colors.primary.withValues(alpha: 0.88),
              child: caption,
            ),
          )
        else
          Positioned(
            left: 12,
            right: 12,
            bottom: 16,
            child: caption,
          ),
      ],
    );
  }

  Widget _tile(BuildContext context, UiItem<T> item, int index) {
    final colors = Theme.of(context).colorScheme;
    final active = _selectedIndex == index;
    final style = widget.style;
    final labelColor = active ? colors.onPrimary : colors.onSurface;
    final muted = active
        ? colors.onPrimary.withValues(alpha: 0.80)
        : colors.onSurfaceVariant;
    final accent = active ? colors.onPrimary : colors.primary;
    final isUnderline = style == UiSubModuleStyle.underlinedTabs;
    final isPoster = style.isPoster;
    final isIconLabel = style == UiSubModuleStyle.iconLabelTabs;
    final isCompact = style == UiSubModuleStyle.compactChips;
    final isRail = style == UiSubModuleStyle.iconRail;
    final isStepper = style == UiSubModuleStyle.steppedNavigation;
    final isFeature = style == UiSubModuleStyle.featureCards;
    final isCard = style == UiSubModuleStyle.segmentedCards ||
        style == UiSubModuleStyle.glassCards;
    final isStacked = style == UiSubModuleStyle.stackedCards ||
        style == UiSubModuleStyle.categoryTiles;
    final isHybrid = style == UiSubModuleStyle.hybridCardList;
    // Underlined Tabs (Template 04) use a transparent tab surface so the
    // active label and its theme-coloured underline remain visible.
    final background = isUnderline || isPoster
        ? Colors.transparent
        : (active ? colors.primary : colors.surfaceContainerLow);
    final title = Text(
      item.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: isUnderline
            ? (active ? colors.primary : colors.onSurface)
            : labelColor,
        fontSize: isCompact ? 11 : 12.5,
        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
      ),
    );
    final icon = Icon(
      item.icon ?? Icons.view_module_outlined,
      color: isUnderline ? colors.primary : accent,
      size: isCard ? 54 : (isFeature ? 30 : 19),
    );

    Widget content;
    if (isPoster) {
      content = _posterContent(context, item, style);
    } else if (isStepper) {
      content = Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: active ? colors.onPrimary : colors.primaryContainer,
            child: Text(
              (index + 1).toString(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: active ? colors.primary : colors.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(child: title),
        ],
      );
    } else if (isFeature) {
      content = Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 5),
                Text(
                  item.subtitle ?? 'Open section',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 10),
                ),
              ],
            ),
          ),
          icon,
        ],
      );
    } else if (isCard) {
      // Templates 02/05: large icon or supplied image at the top, label
      // anchored below. Reuses UiItem.image; no additional image assets.
      content = Column(
        children: [
          Expanded(
            child: Center(
              child: item.image == null
                  ? icon
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Image(
                        image: item.image!,
                        width: 78,
                        height: 78,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => icon,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: title,
          ),
        ],
      );
    } else if (isStacked || (isHybrid && active)) {
      content = Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                if (item.subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 10),
                  ),
                ],
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: muted, size: 18),
        ],
      );
    } else if (style.isVertical || isIconLabel || isCompact) {
      content = Row(
        children: [
          if (isRail)
            Container(
              width: 35,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? colors.onPrimary.withValues(alpha: 0.15)
                    : colors.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: icon,
            )
          else icon,
          const SizedBox(width: 8),
          Expanded(child: title),
          if (isHybrid) Icon(Icons.chevron_right, size: 15, color: muted),
        ],
      );
    } else {
      content = Center(child: title);
    }

    return Semantics(
      button: true,
      selected: active,
      label: item.title,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('sub-module-tab-' + style.id + '-' + item.id),
          onTap: () => _select(index),
          borderRadius: BorderRadius.circular(isUnderline ? 3 : 13),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            alignment: Alignment.center,
            clipBehavior: isPoster ? Clip.antiAlias : Clip.none,
            padding: isPoster
                ? EdgeInsets.zero
                : EdgeInsets.symmetric(
                    horizontal: isCompact ? 9 : 12,
                    vertical: 7,
                  ),
            decoration: BoxDecoration(
              color: background,
              gradient: style == UiSubModuleStyle.glassCards && active
                  ? LinearGradient(
                      colors: [
                        colors.primary,
                        colors.tertiary,
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.circular(
                isUnderline ? 3 : (isFeature ? 18 : 13),
              ),
              border: Border.all(
                color: isUnderline
                    ? Colors.transparent
                    : active
                        ? colors.primary
                        : colors.outlineVariant.withValues(alpha: 0.6),
                width: isPoster && active ? 3 : 1,
              ),
              boxShadow: active && (isFeature || isCard || isStacked)
                  ? [
                      BoxShadow(
                        color: colors.primary.withValues(alpha: 0.16),
                        blurRadius: 9,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            foregroundDecoration: isUnderline
                ? BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: active ? colors.primary : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  )
                : null,
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _horizontalNavigation(List<UiItem<T>> items) {
    if (widget.style == UiSubModuleStyle.compactPills) {
      return _compactNavigation(items);
    }
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 5);
    if (!widget.reorderable) {
      return SizedBox(
        height: _horizontalHeight,
        child: ListView.separated(
          controller: _tabScrollController,
          scrollDirection: Axis.horizontal,
          padding: padding,
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) => SizedBox(
            width: _horizontalWidth(context, items[index]),
            child: _tile(context, items[index], index),
          ),
        ),
      );
    }
    return SizedBox(
      height: _horizontalHeight,
      child: ReorderableListView.builder(
        scrollController: _tabScrollController,
        scrollDirection: Axis.horizontal,
        padding: padding,
        buildDefaultDragHandles: false,
        onReorderStart: _beginTabDrag,
        onReorderEnd: _endTabDrag,
        itemCount: items.length,
        // Exact extents avoid an underestimated initial scroll range when
        // the selected last tab is wider than the lazily built earlier tabs.
        itemExtentBuilder: (index, _) => _horizontalWidth(context, items[index]) + 8,
        onReorderItem: _reorder,
        proxyDecorator: (child, index, animation) =>
            Material(type: MaterialType.transparency, child: child),
        itemBuilder: (context, index) => Padding(
          key: ValueKey(items[index].id),
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: SizedBox(
            width: _horizontalWidth(context, items[index]),
            child: ReorderableDelayedDragStartListener(
              index: index,
              enabled: items[index].id != 'overview',
              child: _tile(context, items[index], index),
            ),
          ),
        ),
      ),
    );
  }

  Widget _verticalNavigation(List<UiItem<T>> items) {
    final style = widget.style;
    if (widget.reorderable) {
      // One sortable list allows moves across every position, including
      // Accordion Sections. Expanding an accordion item reveals its tab.
      return ReorderableListView.builder(
        scrollController: _tabScrollController,
        padding: const EdgeInsets.all(8),
        buildDefaultDragHandles: false,
        onReorderStart: _beginTabDrag,
        onReorderEnd: _endTabDrag,
        itemCount: items.length,
        onReorderItem: _reorder,
        proxyDecorator: (child, index, animation) =>
            Material(type: MaterialType.transparency, child: child),
        itemBuilder: (context, index) {
          final item = items[index];
          final accordion = style == UiSubModuleStyle.accordionSections;
          final height = switch (style) {
            UiSubModuleStyle.stackedCards ||
            UiSubModuleStyle.categoryTiles => 64.0,
            UiSubModuleStyle.hybridCardList when _selectedIndex == index => 65.0,
            _ => 44.0,
          };
          return Padding(
            key: ValueKey(item.id),
            padding: const EdgeInsets.only(bottom: 6),
            child: ReorderableDelayedDragStartListener(
              index: index,
              enabled: item.id != 'overview',
              child: accordion
                  ? ExpansionTile(
                      key: ValueKey('sub-module-accordion-' + item.id),
                      initiallyExpanded: true,
                      leading: Icon(item.icon,
                          color: Theme.of(context).colorScheme.primary),
                      title: Text(item.title),
                      onExpansionChanged: (expanded) {
                        if (expanded) _select(index);
                      },
                      children: [
                        SizedBox(
                          height: height,
                          child: _tile(context, item, index),
                        ),
                      ],
                    )
                  : SizedBox(
                      height: height,
                      child: _tile(context, item, index),
                    ),
            ),
          );
        },
      );
    }
    if (style == UiSubModuleStyle.accordionSections) {
      final middle = (items.length / 2).ceil();
      return ListView(
        controller: _tabScrollController,
        padding: const EdgeInsets.all(5),
        children: [
          for (var group = 0; group < 2; group++)
            if ((group == 0 ? items.take(middle) : items.skip(middle))
                .isNotEmpty)
              ExpansionTile(
                key: ValueKey('sub-module-group-' + group.toString()),
                initiallyExpanded: true,
                tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                title: Text(group == 0 ? 'Operations' : 'Insights'),
                children: [
                  for (var i = group == 0 ? 0 : middle;
                      i < (group == 0 ? middle : items.length);
                      i++)
                    SizedBox(
                      height: 43,
                      child: _tile(context, items[i], i),
                    ),
                ],
              ),
        ],
      );
    }
    return ListView.separated(
      controller: _tabScrollController,
      padding: const EdgeInsets.all(8),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) => SizedBox(
        height: switch (style) {
          UiSubModuleStyle.stackedCards ||
          UiSubModuleStyle.categoryTiles => 64,
          UiSubModuleStyle.hybridCardList when _selectedIndex == index => 65,
          _ => 44,
        },
        child: _tile(context, items[index], index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    assert(
      widget.items.map((item) => item.id).toSet().length == widget.items.length,
      'Sub-module IDs must be unique.',
    );
    final items = _available;
    if (items.isEmpty) return const SizedBox.shrink();

    if (!widget.style.isVertical) {
      return LayoutBuilder(
        builder: (context, constraints) {
          // Actual module pages use bounded height; let the content grow
          // smoothly into the space vacated by the sliding tab strip.
          // Gallery previews are unbounded, so retain their fixed page height.
          final fillHeight = constraints.maxHeight.isFinite &&
              (widget.style == UiSubModuleStyle.compactPills ||
              constraints.maxHeight >= widget.contentHeight + _horizontalHeight - 1);
          return Column(
            mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [
              AnimatedSize(
                key: const ValueKey('sub-module-tab-strip'),
                duration: _slideDuration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: _showNavigation
                    ? NotificationListener<ScrollMetricsNotification>(
                        onNotification: (_) {
                          _scheduleActiveTabScroll();
                          return false;
                        },
                        child: _horizontalNavigation(items),
                      )
                    : const SizedBox.shrink(),
              ),
              if (fillHeight)
                Expanded(child: _pages(items))
              else
                _pages(items),
            ],
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // A narrow phone stacks the vertically scrollable selector above
        // content; wider Windows/tablet screens retain the left navigation.
        final wide = constraints.maxWidth >= 620;
        if (!wide) {
          final fillHeight = constraints.maxHeight.isFinite &&
              constraints.maxHeight >= widget.contentHeight + 160 - 1;
          return Column(
            mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
            children: [
              AnimatedSize(
                key: const ValueKey('sub-module-tab-strip'),
                duration: _slideDuration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: _showNavigation
                    ? SizedBox(height: 160, child: _verticalNavigation(items))
                    : const SizedBox.shrink(),
              ),
              if (fillHeight)
                Expanded(child: _pages(items))
              else
                _pages(items),
            ],
          );
        }
        return SizedBox(
          height: widget.contentHeight,
          child: Row(
            children: [
              AnimatedSize(
                key: const ValueKey('sub-module-tab-strip'),
                duration: _slideDuration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.centerLeft,
                child: _showNavigation
                    ? SizedBox(
                        width: widget.navigationWidth,
                        height: widget.contentHeight,
                        child: _verticalNavigation(items),
                      )
                    : SizedBox(height: widget.contentHeight),
              ),
              if (_showNavigation) const VerticalDivider(width: 1),
              Expanded(child: _pages(items)),
            ],
          ),
        );
      },
    );
  }
}
