import 'package:flutter/material.dart';

import 'horizontal_scroll_template_view.dart';
import 'print/print_test_view.dart';
import 'notification/notification_engine.dart';
import 'notification/notification_test_view.dart';
import 'vertical_scroll_template_view.dart';
import 'sub_module_template_view.dart';
import 'voice_model/voice_model_page.dart';
import 'voice_search_test_view.dart';

/// Developer-only template playground, separate from customer POS screens.
/// Preview switching happens inside this page and never changes main menus,
/// module permissions, data, routes or application layout preferences.
class TestPage extends StatefulWidget {
  const TestPage({super.key, this.shareTestBuilder, this.notificationEngine});

  final NotificationEngine? notificationEngine;

  /// Provided by the app shell; this temporary gallery contains no share logic.
  final WidgetBuilder? shareTestBuilder;

  @override
  State<TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<TestPage> {
  int _selected = 0;

  Widget _button({
    required int index,
    required String title,
    required IconData icon,
  }) {
    final selected = _selected == index;
    void action() => setState(() => _selected = index);
    if (selected) {
      return FilledButton.icon(
        key: ValueKey('test-template-button-$index'),
        onPressed: action,
        icon: Icon(icon, size: 18),
        label: Text(title),
      );
    }
    return OutlinedButton.icon(
      key: ValueKey('test-template-button-$index'),
      onPressed: action,
      icon: Icon(icon, size: 18),
      label: Text(title),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('KALLAH UI Templates · Test')),
      body: Column(
        children: [
          Material(
            color: colors.surfaceContainerLow,
            child: SizedBox(
              width: double.infinity,
              height: 72,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    _button(
                      index: 0,
                      title: 'Horizontal Scroll Template',
                      icon: Icons.swipe,
                    ),
                    const SizedBox(width: 8),
                    _button(
                      index: 1,
                      title: 'Vertical Scroll Template',
                      icon: Icons.swap_vert,
                    ),
                    const SizedBox(width: 8),
                    _button(
                      index: 2,
                      title: 'Sub-Module Template',
                      icon: Icons.tab_outlined,
                    ),
                    if (widget.shareTestBuilder != null) ...[
                      const SizedBox(width: 8),
                      _button(
                        index: 3,
                        title: 'WhatsApp Share Test',
                        icon: Icons.share_outlined,
                      ),
                    ],
                    const SizedBox(width: 8),
                    _button(
                      index: 4,
                      title: 'Print Test',
                      icon: Icons.print_outlined,
                    ),
                    const SizedBox(width: 8),
                    _button(
                      index: 5,
                      title: 'Voice Search Test',
                      icon: Icons.mic_none_outlined,
                    ),
                    const SizedBox(width: 8),
                    _button(
                      index: 6,
                      title: 'Voice Model',
                      icon: Icons.record_voice_over_outlined,
                    ),
                    if (widget.notificationEngine != null) ...[
                      const SizedBox(width: 8),
                      _button(index: 7, title: 'Notification Test', icon: Icons.notifications_outlined),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: switch (_selected) {
              0 => const HorizontalScrollTemplateView(),
              1 => const VerticalScrollTemplateView(),
              2 => const SubModuleTemplateView(),
              4 => const PrintTestView(),
              5 => const VoiceSearchTestView(),
              6 => const VoiceModelPage(),
              7 => widget.notificationEngine == null ? const Center(child: Text('Activation required')) : NotificationTestView(engine: widget.notificationEngine!),
              _ => widget.shareTestBuilder?.call(context) ??
                  const Center(child: Text('Share test unavailable')),
            },
          ),
        ],
      ),
    );
  }
}
