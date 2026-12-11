import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/module_foundation/module_foundation.dart';
import 'sales_service.dart';

class SalesHoldRecurringPage extends StatefulWidget {
  const SalesHoldRecurringPage({
    super.key,
    required this.service,
    required this.snapshot,
    required this.onResume,
    required this.onSaved,
  });
  final SalesService service;
  final SalesSnapshot snapshot;
  final ValueChanged<int> onResume;
  final VoidCallback onSaved;

  @override
  State<SalesHoldRecurringPage> createState() => _SalesHoldRecurringPageState();
}

class _SalesHoldRecurringPageState extends State<SalesHoldRecurringPage> {
  bool _busy = false;

  Future<void> _void(Map<String, Object?> bill) async {
    final shortCode = SalesService.shortBillCode(bill, draft: true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Cancel held bill?'),
        content: Text(
          'Mark $shortCode VOID? The audit trail will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void Draft'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.voidDraft(SalesService.integer(bill['sale_id']));
      if (mounted) widget.onSaved();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRecurringDialog() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RecurringScheduleDialog(service: widget.service),
    );
    if (saved == true && mounted) widget.onSaved();
  }

  Future<void> _toggleSchedule(Map<String, Object?> row) async {
    setState(() => _busy = true);
    try {
      final isActive = row['state'] == 'ACTIVE';
      await widget.service.toggleRecurringSchedule(
        recordUid: '${row['record_uid']}',
        active: !isActive,
      );
      if (mounted) widget.onSaved();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _decodePayload(Object? raw) {
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return {'customer_name': raw};
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canVoid = widget.snapshot.policy.can(SalesFunctionKeys.holdVoid);
    final canRecurring =
        widget.snapshot.policy.can(SalesFunctionKeys.recurringManage);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
      children: [
        Text(
          'Held Drafts (${widget.snapshot.drafts.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (widget.snapshot.drafts.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Text(
              'No held bills. Use Hold in New Billing to resume later.',
            ),
          ),
        for (final bill in widget.snapshot.drafts)
          () {
            final shortCode = SalesService.shortBillCode(bill, draft: true);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0.8,
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.85),
                ),
              ),
              child: ListTile(
                dense: true,
                leading: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    shortCode,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
                title: Text(
                  SalesService.money(SalesService.integer(bill['total_paise'])),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                subtitle: Text(
                  'Held draft · Not included in sales',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Resume',
                      onPressed: _busy
                          ? null
                          : () => widget.onResume(
                              SalesService.integer(bill['sale_id']),
                            ),
                      icon: Icon(
                        Icons.play_arrow_rounded,
                        color: colors.primary,
                      ),
                    ),
                    if (canVoid)
                      IconButton(
                        tooltip: 'Void draft',
                        onPressed: _busy ? null : () => _void(bill),
                        icon: Icon(Icons.cancel_outlined, color: colors.error),
                      ),
                  ],
                ),
              ),
            );
          }(),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recurring Schedules (${widget.snapshot.recurringSchedules.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (canRecurring)
              SizedBox(
                height: 38,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _openRecurringDialog,
                  icon: const Icon(Icons.event_repeat_outlined, size: 17),
                  label: const Text('Add Schedule'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.snapshot.recurringSchedules.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Text(
              'No recurring billing schedules yet. Set up daily, weekly, or monthly delivery billing.',
            ),
          )
        else
          for (final sch in widget.snapshot.recurringSchedules)
            Builder(
              builder: (_) {
                final info = _decodePayload(sch['source_uid']);
                final isActive = sch['state'] == 'ACTIVE';
                final amt = SalesService.integer(info['amount_paise']);
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  elevation: 0.8,
                  color: colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: 0.85),
                    ),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: isActive
                            ? colors.primaryContainer
                            : colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.event_repeat_outlined,
                        size: 20,
                        color: isActive ? colors.primary : colors.outline,
                      ),
                    ),
                    title: Text(
                      '${info['customer_name'] ?? 'Recurring Bill'} · ${sch['cadence']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      '${SalesService.money(amt)} · ${sch['state']} · Next '
                      '${ModuleFoundation.formatDate(SalesService.integer(sch['next_due_ms']))}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    trailing: canRecurring
                        ? SizedBox(
                            height: 34,
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : () => _toggleSchedule(sch),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(isActive ? 'Pause' : 'Resume'),
                            ),
                          )
                        : null,
                  ),
                );
              },
            ),
      ],
    );
  }
}

class _RecurringScheduleDialog extends StatefulWidget {
  const _RecurringScheduleDialog({required this.service});
  final SalesService service;

  @override
  State<_RecurringScheduleDialog> createState() =>
      _RecurringScheduleDialogState();
}

class _RecurringScheduleDialogState extends State<_RecurringScheduleDialog> {
  final _customer = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  String _cadence = 'MONTHLY';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _customer.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.saveRecurringSchedule(
        customerName: _customer.text,
        cadence: _cadence,
        amountPaise: SalesService.parsePaise(_amount.text),
        notes: _notes.text,
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('New Recurring Billing Schedule'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SmartSuggestionField(
                  controller: _customer,
                  database: widget.service.database,
                  kind: 'customer',
                  labelText: 'Customer Name *',
                  autofocus: true,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _cadence,
                  decoration: const InputDecoration(labelText: 'Billing Frequency'),
                  items: const [
                    DropdownMenuItem(value: 'DAILY', child: Text('Daily')),
                    DropdownMenuItem(value: 'WEEKLY', child: Text('Weekly')),
                    DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
                  ],
                  onChanged: (v) => setState(() => _cadence = v ?? 'MONTHLY'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Recurring Amount (₹) *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(labelText: 'Notes (optional)'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving...' : 'Save Schedule'),
          ),
        ],
      );
}
