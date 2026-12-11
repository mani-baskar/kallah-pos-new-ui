import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac_controller.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';

@immutable
class WorkspaceTabsState {
  const WorkspaceTabsState({
    this.openTabs = const ['dashboard'],
    this.activeModuleId = 'dashboard',
    this.pendingActionByModule = const {},
  });

  final List<String> openTabs;
  final String activeModuleId;

  /// Optional one-shot deep action passed when jumping from Dashboard Quick
  /// Access (e.g. jump to `cash` with `initialAction = 'open_shift'`).
  final Map<String, String> pendingActionByModule;

  WorkspaceTabsState copyWith({
    List<String>? openTabs,
    String? activeModuleId,
    Map<String, String>? pendingActionByModule,
  }) {
    return WorkspaceTabsState(
      openTabs: openTabs ?? this.openTabs,
      activeModuleId: activeModuleId ?? this.activeModuleId,
      pendingActionByModule:
          pendingActionByModule ?? this.pendingActionByModule,
    );
  }
}

/// Manages Windows Multi-Tab Workspace tabs and Android active module routing,
/// automatically filtering against both RBAC policies and SQLite catalog toggles.
class WorkspaceTabsController extends Notifier<WorkspaceTabsState> {
  static const int maxOpenTabs = 8;

  @override
  WorkspaceTabsState build() => const WorkspaceTabsState();

  /// Returns all modules permitted by both the SQLite catalog and active RBAC role.
  List<PosModuleDefinition> allowedModules() {
    final rbac = ref.read(rbacControllerProvider);
    final session = ref.read(appSessionProvider);
    return kallahModules
        .where(
          (m) =>
              rbac.canViewModule(m.id) &&
              session.isModuleEnabledInCatalog(m.id),
        )
        .toList(growable: false);
  }

  /// Opens [moduleId] as a tab (or focuses it if already open) and notifies
  /// Work 1's `ControllingEngine.selectPage(moduleId)` for background sync.
  bool openModule(String moduleId, {String? initialAction}) {
    final allowed = allowedModules();
    if (!allowed.any((m) => m.id == moduleId)) return false;

    final tabs = List<String>.of(state.openTabs);
    if (!tabs.contains(moduleId)) {
      if (tabs.length >= maxOpenTabs) {
        tabs.removeAt(0);
      }
      tabs.add(moduleId);
    }

    final actions = Map<String, String>.from(state.pendingActionByModule);
    if (initialAction != null && initialAction.isNotEmpty) {
      actions[moduleId] = initialAction;
    }

    state = state.copyWith(
      openTabs: tabs,
      activeModuleId: moduleId,
      pendingActionByModule: actions,
    );
    ref.read(appSessionProvider).controller?.selectPage(moduleId);
    return true;
  }

  void consumePendingAction(String moduleId) {
    if (!state.pendingActionByModule.containsKey(moduleId)) return;
    final next = Map<String, String>.from(state.pendingActionByModule)
      ..remove(moduleId);
    state = state.copyWith(pendingActionByModule: next);
  }

  void closeTab(String moduleId) {
    final tabs = List<String>.of(state.openTabs);
    if (tabs.length <= 1) return;
    final idx = tabs.indexOf(moduleId);
    if (idx < 0) return;
    tabs.removeAt(idx);
    final nextActive = state.activeModuleId == moduleId
        ? tabs[(idx - 1).clamp(0, tabs.length - 1)]
        : state.activeModuleId;
    state = state.copyWith(openTabs: tabs, activeModuleId: nextActive);
    ref.read(appSessionProvider).controller?.selectPage(nextActive);
  }

  void focusTabAtIndex(int index) {
    if (index < 0 || index >= state.openTabs.length) return;
    openModule(state.openTabs[index]);
  }

  /// Immediately removes any tabs that are no longer permitted after an RBAC
  /// or catalog sync change, ensuring zero unauthorized screen leakage.
  void reconcilePermissions() {
    final allowedIds = allowedModules().map((m) => m.id).toSet();
    if (allowedIds.isEmpty) return;

    final filteredTabs = state.openTabs.where(allowedIds.contains).toList();
    final fallback =
        allowedIds.contains('dashboard') ? 'dashboard' : allowedIds.first;
    if (filteredTabs.isEmpty) {
      filteredTabs.add(fallback);
    }
    final nextActive = allowedIds.contains(state.activeModuleId)
        ? state.activeModuleId
        : filteredTabs.first;

    state = state.copyWith(openTabs: filteredTabs, activeModuleId: nextActive);
    ref.read(appSessionProvider).controller?.selectPage(nextActive);
  }
}

final workspaceTabsControllerProvider =
    NotifierProvider<WorkspaceTabsController, WorkspaceTabsState>(
      WorkspaceTabsController.new,
    );
