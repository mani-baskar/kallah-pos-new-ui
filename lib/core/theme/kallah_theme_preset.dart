import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../menu/menu_style.dart';

/// All 8 KALLAH POS Theme Presets preserved from Work 1 and elevated with
/// semantic tokens, single-elevation surfaces, and tabular numeral typography.
enum KallahThemePreset {
  coral,
  sunrise,
  ocean,
  orchid,
  midnightGold,
  mochaLatte,
  silverMist,
  sakuraRose;

  static KallahThemePreset fromStorage(String? raw) {
    if (raw == null || raw.trim().isEmpty) return KallahThemePreset.coral;
    for (final preset in values) {
      if (preset.name == raw.trim()) return preset;
    }
    return KallahThemePreset.coral;
  }

  String get title => switch (this) {
    KallahThemePreset.coral => 'Coral Red',
    KallahThemePreset.sunrise => 'Sunrise Orange',
    KallahThemePreset.ocean => 'Ocean Blue',
    KallahThemePreset.orchid => 'Royal Purple',
    KallahThemePreset.midnightGold => 'Midnight Gold',
    KallahThemePreset.mochaLatte => 'Mocha Latte',
    KallahThemePreset.silverMist => 'Silver Mist',
    KallahThemePreset.sakuraRose => 'Sakura Rose',
  };

  String get description => switch (this) {
    KallahThemePreset.coral => 'Clean white · red highlights',
    KallahThemePreset.sunrise => 'Soft cream · warm orange',
    KallahThemePreset.ocean => 'Bright white · deep blue',
    KallahThemePreset.orchid => 'Pearl white · purple',
    KallahThemePreset.midnightGold => 'Dark · charcoal black · champagne gold',
    KallahThemePreset.mochaLatte => 'Light · warm cream · coffee brown',
    KallahThemePreset.silverMist => 'Light · pearl grey · slate blue',
    KallahThemePreset.sakuraRose => 'Light · blush pink · dusty rose',
  };

  bool get isDark => palette.brightness == Brightness.dark;

  KallahPalette get palette => switch (this) {
    KallahThemePreset.coral => const KallahPalette(
      primary: Color(0xFFD83731),
      secondary: Color(0xFFF58A32),
      ink: Color(0xFF292125),
      muted: Color(0xFF75696B),
      background: Color(0xFFFFFAF8),
      sidebar: Color(0xFFFFF7F3),
      selected: Color(0xFFFFECE7),
      card: Colors.white,
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.sunrise => const KallahPalette(
      primary: Color(0xFFC45113),
      secondary: Color(0xFFE08B18),
      ink: Color(0xFF302318),
      muted: Color(0xFF746457),
      background: Color(0xFFFFFBF4),
      sidebar: Color(0xFFFFF4E5),
      selected: Color(0xFFFFEED6),
      card: Colors.white,
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.ocean => const KallahPalette(
      primary: Color(0xFF225DBC),
      secondary: Color(0xFF0684AF),
      ink: Color(0xFF192941),
      muted: Color(0xFF657284),
      background: Color(0xFFF9FBFF),
      sidebar: Color(0xFFF0F5FD),
      selected: Color(0xFFE7F0FF),
      card: Colors.white,
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.orchid => const KallahPalette(
      primary: Color(0xFF7938B1),
      secondary: Color(0xFFB24981),
      ink: Color(0xFF30253C),
      muted: Color(0xFF75687D),
      background: Color(0xFFFDFAFF),
      sidebar: Color(0xFFF8F2FE),
      selected: Color(0xFFF4EAFC),
      card: Colors.white,
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.midnightGold => const KallahPalette(
      primary: Color(0xFF8F6F34),
      secondary: Color(0xFF80602B),
      ink: Color(0xFFF4EFE5),
      muted: Color(0xFFB7AD9D),
      background: Color(0xFF171614),
      sidebar: Color(0xFF211F1A),
      selected: Color(0xFF3A3020),
      card: Color(0xFF2B2822),
      onPrimary: Colors.white,
      brightness: Brightness.dark,
    ),
    KallahThemePreset.mochaLatte => const KallahPalette(
      primary: Color(0xFF76533A),
      secondary: Color(0xFF8D6748),
      ink: Color(0xFF34271F),
      muted: Color(0xFF78685D),
      background: Color(0xFFFBF6EF),
      sidebar: Color(0xFFF3EBDD),
      selected: Color(0xFFEADBC8),
      card: Color(0xFFFFFCF8),
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.silverMist => const KallahPalette(
      primary: Color(0xFF536D86),
      secondary: Color(0xFF405B73),
      ink: Color(0xFF293744),
      muted: Color(0xFF687987),
      background: Color(0xFFF4F6F8),
      sidebar: Color(0xFFE9EEF2),
      selected: Color(0xFFDCE5ED),
      card: Colors.white,
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
    KallahThemePreset.sakuraRose => const KallahPalette(
      primary: Color(0xFFB05272),
      secondary: Color(0xFF93405F),
      ink: Color(0xFF3E2932),
      muted: Color(0xFF826D76),
      background: Color(0xFFFFF6F8),
      sidebar: Color(0xFFFCECEF),
      selected: Color(0xFFF5DCE4),
      card: Color(0xFFFFFCFD),
      onPrimary: Colors.white,
      brightness: Brightness.light,
    ),
  };
}

class KallahPalette {
  const KallahPalette({
    required this.primary,
    required this.secondary,
    required this.ink,
    required this.muted,
    required this.background,
    required this.sidebar,
    required this.selected,
    required this.card,
    required this.onPrimary,
    required this.brightness,
  });

  final Color primary;
  final Color secondary;
  final Color ink;
  final Color muted;
  final Color background;
  final Color sidebar;
  final Color selected;
  final Color card;
  final Color onPrimary;
  final Brightness brightness;

  MenuPalette asMenuPalette() => MenuPalette(
    primary: primary,
    secondary: secondary,
    ink: ink,
    muted: muted,
    background: background,
    sidebar: sidebar,
    selected: selected,
    card: card,
    onPrimary: onPrimary,
    brightness: brightness,
  );
}

/// Semantic ThemeExtension providing clean single-elevation tokens for all
/// Windows Desktop & Android Mobile POS modules.
@immutable
class KallahThemeTokens extends ThemeExtension<KallahThemeTokens> {
  const KallahThemeTokens({
    required this.preset,
    required this.canvas,
    required this.sidebar,
    required this.tabStrip,
    required this.card,
    required this.selected,
    required this.borderSubtle,
    required this.ink,
    required this.muted,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final KallahThemePreset preset;
  final Color canvas;
  final Color sidebar;
  final Color tabStrip;
  final Color card;
  final Color selected;
  final Color borderSubtle;
  final Color ink;
  final Color muted;
  final Color success;
  final Color warning;
  final Color danger;

  static KallahThemeTokens of(BuildContext context) {
    return Theme.of(context).extension<KallahThemeTokens>() ??
        KallahThemeTokens.fromPreset(KallahThemePreset.coral);
  }

  factory KallahThemeTokens.fromPreset(KallahThemePreset preset) {
    final p = preset.palette;
    final isDark = p.brightness == Brightness.dark;
    return KallahThemeTokens(
      preset: preset,
      canvas: p.background,
      sidebar: p.sidebar,
      tabStrip: isDark ? const Color(0xFF141310) : Color.lerp(p.sidebar, p.ink, 0.04)!,
      card: p.card,
      selected: p.selected,
      borderSubtle: p.ink.withValues(alpha: isDark ? 0.14 : 0.09),
      ink: p.ink,
      muted: p.muted,
      success: isDark ? const Color(0xFF34D399) : const Color(0xFF15803D),
      warning: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      danger: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
    );
  }

  /// Helper style enforcing tabular figures for currency, SKU, and count columns.
  TextStyle tabularStyle(TextStyle? base) => (base ?? const TextStyle()).copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  @override
  KallahThemeTokens copyWith({
    KallahThemePreset? preset,
    Color? canvas,
    Color? sidebar,
    Color? tabStrip,
    Color? card,
    Color? selected,
    Color? borderSubtle,
    Color? ink,
    Color? muted,
    Color? success,
    Color? warning,
    Color? danger,
  }) {
    return KallahThemeTokens(
      preset: preset ?? this.preset,
      canvas: canvas ?? this.canvas,
      sidebar: sidebar ?? this.sidebar,
      tabStrip: tabStrip ?? this.tabStrip,
      card: card ?? this.card,
      selected: selected ?? this.selected,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  KallahThemeTokens lerp(ThemeExtension<KallahThemeTokens>? other, double t) {
    if (other is! KallahThemeTokens) return this;
    return KallahThemeTokens(
      preset: t < 0.5 ? preset : other.preset,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      tabStrip: Color.lerp(tabStrip, other.tabStrip, t)!,
      card: Color.lerp(card, other.card, t)!,
      selected: Color.lerp(selected, other.selected, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

/// Builds the complete Material 3 ThemeData for any of the 8 KALLAH presets.
ThemeData buildKallahTheme(KallahThemePreset preset) {
  final p = preset.palette;
  final tokens = KallahThemeTokens.fromPreset(preset);
  final scheme = ColorScheme.fromSeed(
    seedColor: p.primary,
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: p.onPrimary,
    secondary: p.secondary,
    surface: p.background,
    onSurface: p.ink,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.card,
    surfaceContainerLow: p.card,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.sidebar,
    surfaceContainerHighest: p.selected,
    outline: tokens.borderSubtle,
    outlineVariant: tokens.borderSubtle,
  );

  final baseText = (p.brightness == Brightness.dark
          ? Typography.material2021().white
          : Typography.material2021().black)
      .apply(bodyColor: p.ink, displayColor: p.ink);

  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    cardColor: p.card,
    dividerColor: tokens.borderSubtle,
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tokens.borderSubtle),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: tokens.borderSubtle),
      ),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: p.sidebar,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: tokens.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: p.primary, width: 1.5),
      ),
    ),
    textTheme: baseText,
    extensions: [tokens],
  );
}
