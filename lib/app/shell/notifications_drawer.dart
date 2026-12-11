import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/common/notification/notification_models.dart';
import '../../core/theme/kallah_theme_preset.dart';
import '../providers/app_session_providers.dart';

/// End-drawer displaying live notifications from Work 1's `NotificationEngine`.
class KallahNotificationsDrawer extends ConsumerWidget {
  const KallahNotificationsDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(appSessionProvider);
    final engine = session.notificationEngine;
    final entries = session.notifications;
    final tokens = KallahThemeTokens.of(context);
    final theme = Theme.of(context);

    return Drawer(
      width: 360,
      backgroundColor: tokens.card,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notifications',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${session.unreadNotificationCount} unread · ${entries.length} total',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (engine != null && session.unreadNotificationCount > 0)
                    TextButton(
                      onPressed: () => engine.markAllAsRead(),
                      child: const Text('Mark all read'),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            Expanded(
              child: entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.notifications_none_rounded,
                              size: 36,
                              color: tokens.muted,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'All caught up',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Sync alerts, stock reorders, and system notices appear here.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: tokens.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = entries[index];
                        final tone = switch (item.priority) {
                          NotificationPriority.critical => tokens.danger,
                          NotificationPriority.warning => tokens.warning,
                          NotificationPriority.success => tokens.success,
                          NotificationPriority.info => theme.colorScheme.primary,
                        };
                        return InkWell(
                          onTap: () {
                            if (engine != null && !item.read) {
                              engine.markAsRead(item.uid);
                            }
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: item.read ? tokens.canvas : tokens.selected,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: tokens.borderSubtle),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.circle,
                                      size: 8,
                                      color: item.read ? tokens.muted : tone,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        style: theme.textTheme.bodyMedium?.copyWith(
                                          fontWeight: item.read
                                              ? FontWeight.w500
                                              : FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (item.dismissible && engine != null)
                                      IconButton(
                                        tooltip: 'Dismiss',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            engine.clear(item.uid),
                                        icon: Icon(
                                          Icons.close,
                                          size: 15,
                                          color: tokens.muted,
                                        ),
                                      ),
                                  ],
                                ),
                                if (item.message.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.message,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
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
