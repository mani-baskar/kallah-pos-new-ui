import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/rbac_controller.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../module_registry.dart';
import '../providers/app_session_providers.dart';
import 'workspace_tabs_controller.dart';

/// Work 2-inspired keyboard-searchable Quick Module Launcher (`Ctrl+M`).
Future<void> showModuleLauncherDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _ModuleLauncherDialog(),
  );
}

class _ModuleLauncherDialog extends ConsumerStatefulWidget {
  const _ModuleLauncherDialog();

  @override
  ConsumerState<_ModuleLauncherDialog> createState() =>
      _ModuleLauncherDialogState();
}

class _ModuleLauncherDialogState extends ConsumerState<_ModuleLauncherDialog> {
  final _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rbac = ref.watch(rbacControllerProvider);
    final session = ref.watch(appSessionProvider);
    final tabs = ref.watch(workspaceTabsControllerProvider);
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    final q = _query.trim().toLowerCase();
    final filtered = kallahModules.where((m) {
      if (!rbac.canViewModule(m.id) || !session.isModuleEnabledInCatalog(m.id)) {
        return false;
      }
      if (q.isEmpty) return true;
      final title = session.moduleTitle(m).toLowerCase();
      return title.contains(q) ||
          m.description.toLowerCase().contains(q) ||
          m.group.label.toLowerCase().contains(q);
    }).toList(growable: false);

    return Dialog(
      backgroundColor: tokens.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
              child: TextField(
                controller: _queryController,
                autofocus: true,
                onChanged: (v) => setState(() => _query = v),
                onSubmitted: (_) {
                  if (filtered.isNotEmpty) {
                    ref
                        .read(workspaceTabsControllerProvider.notifier)
                        .openModule(filtered.first.id);
                    Navigator.of(context).pop();
                  }
                },
                decoration: InputDecoration(
                  hintText: 'Jump to any permitted POS module...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        'No permitted modules match "$_query".',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(10),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final mod = filtered[index];
                        final isActive = tabs.activeModuleId == mod.id;
                        return ListTile(
                          dense: true,
                          selected: isActive,
                          selectedTileColor: tokens.selected,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          leading: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: isActive
                                  ? primary.withValues(alpha: 0.14)
                                  : tokens.sidebar,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              mod.icon,
                              size: 18,
                              color: isActive ? primary : tokens.ink,
                            ),
                          ),
                          title: Text(
                            session.moduleTitle(mod),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${mod.group.label} · ${mod.description}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tokens.muted,
                              fontSize: 12,
                            ),
                          ),
                          onTap: () {
                            ref
                                .read(workspaceTabsControllerProvider.notifier)
                                .openModule(mod.id);
                            Navigator.of(context).pop();
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
