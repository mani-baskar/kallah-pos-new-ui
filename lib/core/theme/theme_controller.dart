import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../menu/menu_style.dart';
import '../common/app_data_provider.dart';
import 'kallah_theme_preset.dart';

const _windowThemeChannel = MethodChannel('kallah/window_theme');

@immutable
class KallahAppearanceState {
  const KallahAppearanceState({
    this.preset = KallahThemePreset.coral,
    this.menuStyle = KallahMenuStyle.premiumCurve,
    this.sidebarCollapsed = false,
  });

  final KallahThemePreset preset;
  final KallahMenuStyle menuStyle;
  final bool sidebarCollapsed;

  KallahAppearanceState copyWith({
    KallahThemePreset? preset,
    KallahMenuStyle? menuStyle,
    bool? sidebarCollapsed,
  }) {
    return KallahAppearanceState(
      preset: preset ?? this.preset,
      menuStyle: menuStyle ?? this.menuStyle,
      sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
    );
  }
}

/// Manages the 8 KALLAH Theme Presets, mobile drawer style, and Windows
/// sidebar collapse state, persisted to SQLite (`ui.theme`, `ui.menu_style`)
/// via Work 1's `AppDataProvider`.
class ThemeController extends Notifier<KallahAppearanceState> {
  AppDataProvider? _provider;

  @override
  KallahAppearanceState build() => const KallahAppearanceState();

  void attachProvider(AppDataProvider provider) {
    _provider = provider;
  }

  Future<void> hydrateFromStorage(AppDataProvider provider) async {
    _provider = provider;
    try {
      final rawTheme = await provider.read('ui.theme');
      final rawMenu = await provider.read('ui.menu_style');
      final rawCollapsed = await provider.read('ui.sidebar_collapsed');

      final preset = KallahThemePreset.fromStorage(
        rawTheme is String ? rawTheme : null,
      );
      final menuStyle = KallahMenuStyle.fromStorage(
        rawMenu is String ? rawMenu : null,
      );
      final collapsed = rawCollapsed == true;

      state = state.copyWith(
        preset: preset,
        menuStyle: menuStyle,
        sidebarCollapsed: collapsed,
      );
      await _syncWindowsTitleBar(preset);
    } catch (_) {
      // Keep default appearance if settings table is not yet seeded.
    }
  }

  Future<bool> setPreset(KallahThemePreset next) async {
    final previous = state.preset;
    state = state.copyWith(preset: next);
    await _syncWindowsTitleBar(next);
    try {
      await _provider?.write('ui.theme', data: next.name);
      return true;
    } catch (_) {
      state = state.copyWith(preset: previous);
      await _syncWindowsTitleBar(previous);
      return false;
    }
  }

  Future<bool> setMenuStyle(KallahMenuStyle next) async {
    final previous = state.menuStyle;
    state = state.copyWith(menuStyle: next);
    try {
      await _provider?.write('ui.menu_style', data: next.id);
      return true;
    } catch (_) {
      state = state.copyWith(menuStyle: previous);
      return false;
    }
  }

  Future<void> toggleSidebarCollapsed() async {
    final next = !state.sidebarCollapsed;
    state = state.copyWith(sidebarCollapsed: next);
    try {
      await _provider?.write('ui.sidebar_collapsed', data: next);
    } catch (_) {
      // Non-critical UI preference.
    }
  }

  Future<void> _syncWindowsTitleBar(KallahThemePreset preset) async {
    if (kIsWeb || !Platform.isWindows) return;
    final p = preset.palette;
    try {
      await _windowThemeChannel.invokeMethod<bool>(
        'setTitleBarColors',
        <String, int>{
          'background': p.primary.toARGB32() & 0x00FFFFFF,
          'foreground': p.onPrimary.toARGB32() & 0x00FFFFFF,
        },
      );
    } catch (_) {
      // Native title bar tint is optional on older Windows builds.
    }
  }
}

final themeControllerProvider =
    NotifierProvider<ThemeController, KallahAppearanceState>(
      ThemeController.new,
    );
