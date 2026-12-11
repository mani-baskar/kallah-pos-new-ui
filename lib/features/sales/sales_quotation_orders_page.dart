import 'package:flutter/material.dart';

import '../../core/common/module_foundation/module_foundation.dart';
import 'sales_quotation_builder_page.dart';
import 'sales_service.dart';

/// Real durable Quotations & Proforma Invoices backed by `ops_document_steps`
/// with Control-First policy gating, short 5-char codes (`Q0001` / `P0001`),
/// and a dedicated Product-Based Builder (`SalesQuotationBuilderPage`).
class SalesQuotationOrdersPage extends StatefulWidget {
  const SalesQuotationOrdersPage({
    super.key,
    required this.service,
    required this.snapshot,
    required this.onSaved,
    required this.onConvertToBill,
  });

  final SalesService service;
  final SalesSnapshot snapshot;
  final VoidCallback onSaved;
  final ValueChanged<Map<String, Object?>> onConvertToBill;

  @override
  State<SalesQuotationOrdersPage> createState() =>
      _SalesQuotationOrdersPageState();
}

class _SalesQuotationOrdersPageState extends State<SalesQuotationOrdersPage> {
  String _filter = 'ALL';
  String _search = '';
  bool _busy = false;

  Future<void> _openBuilder(String kind) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SalesQuotationBuilderPage(
          service: widget.service,
          snapshot: widget.snapshot,
          initialKind: kind,
        ),
      ),
    );
    if (saved == true && mounted) widget.onSaved();
  }

  Future<void> _updateState(
    Map<String, Object?> doc,
    String nextState,
  ) async {
    setState(() => _busy = true);
    try {
      await widget.service.updateQuotationState(
        recordUid: '${doc['record_uid']}',
        nextState: nextState,
      );
      if (!mounted) return;
      final code = SalesService.shortDocCode(doc);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$code marked $nextState.')));
      widget.onSaved();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _previewDoc(Map<String, Object?> doc) {
    final code = SalesService.shortDocCode(doc);
    final decoded = SalesService.decodeQuotationNote(doc['note']);
    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      code,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${doc['counterparty_ref'] ?? 'Walk-in'}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    SalesService.money(
                      SalesService.integer(doc['charge_paise']),
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: Colors.green.shade800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${doc['step_kind']} · ${doc['state']} · Valid till ${ModuleFoundation.formatDate(SalesService.integer(doc['due_at_ms']))}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (decoded.lines.isNotEmpty) ...[
                const Divider(height: 18),
                for (final line in decoded.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${line['item_name'] ?? 'Item'} × ${SalesService.qty(SalesService.integer(line['qty_milli']))} ${line['unit_code'] ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          SalesService.money(
                            SalesService.integer(line['line_total_paise']),
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
              if (decoded.note.isNotEmpty) ...[
                const Divider(height: 18),
                Text(decoded.note, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final policy = widget.snapshot.policy;
    final canCreate = policy.can(SalesFunctionKeys.quotationsCreate);
    final canConvert = policy.can(SalesFunctionKeys.quotationsConvert);

    final q = _search.trim().toLowerCase();
    final docs = widget.snapshot.quotations.where((d) {
      if (_filter != 'ALL' && '${d['step_kind']}' != _filter) return false;
      if (q.isEmpty) return true;
      final shortCode = SalesService.shortDocCode(d).toLowerCase();
      return shortCode.contains(q) ||
          '${d['document_no']} ${d['counterparty_ref'] ?? ''}'
              .toLowerCase()
              .contains(q);
    }).toList();

    final openCount = widget.snapshot.quotations
        .where((d) => d['state'] == 'OPEN')
        .length;
    final totalOpenPaise = widget.snapshot.quotations
        .where((d) => d['state'] == 'OPEN')
        .fold<int>(0, (s, d) => s + SalesService.integer(d['charge_paise']));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Row 1: Compact 40px Search + New Quote button
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        onChanged: (v) => setState(() => _search = v),
                        style: theme.textTheme.bodyMedium,
                        decoration: InputDecoration(
                          prefixIcon: Icon(
                            Icons.search,
                            size: 19,
                            color: colors.primary,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 36,
                          ),
                          hintText: 'Search Q0001 / P0001 / customer',
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: colors.outlineVariant,
                            ),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (canCreate) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 40,
                      child: FilledButton.icon(
                        key: const ValueKey('sales-new-quotation-btn'),
                        onPressed: _busy
                            ? null
                            : () => _openBuilder('QUOTATION'),
                        icon: const Icon(Icons.add, size: 17),
                        label: const Text('Quote'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),

              // Row 2: Compact 2-column KPI Summary
              Row(
                children: [
                  Expanded(
                    child: _QuoteKpiTile(
                      label: 'Open Quotes',
                      value: '$openCount',
                      icon: Icons.request_quote_outlined,
                      accent: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuoteKpiTile(
                      label: 'Pipeline Value',
                      value: SalesService.money(totalOpenPaise),
                      icon: Icons.currency_rupee_outlined,
                      accent: Colors.green.shade800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Row 3: Filter Chips + Proforma shortcut
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const [
                      ('ALL', 'All'),
                      ('QUOTATION', 'Quotations'),
                      ('PROFORMA', 'Proforma'),
                    ]) ...[
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(opt.$2),
                        labelStyle: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        side: BorderSide(color: colors.outlineVariant),
                        selected: _filter == opt.$1,
                        onSelected: (_) => setState(() => _filter = opt.$1),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (canCreate)
                      ActionChip(
                        key: const ValueKey('sales-new-proforma-btn'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        avatar: Icon(
                          Icons.description_outlined,
                          size: 16,
                          color: colors.primary,
                        ),
                        label: const Text('+ Proforma'),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        onPressed: _busy ? null : () => _openBuilder('PROFORMA'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: docs.isEmpty
              ? Center(
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.all(14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.22),
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.request_quote_outlined,
                          size: 42,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No quotations or proforma invoices yet',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tap + Quote to pick products and create an estimate without affecting stock.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
                  itemCount: docs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final shortCode = SalesService.shortDocCode(doc);
                    final isProforma = doc['step_kind'] == 'PROFORMA';
                    final state = '${doc['state'] ?? 'OPEN'}';
                    final isOpen = state == 'OPEN';
                    final decoded = SalesService.decodeQuotationNote(
                      doc['note'],
                    );
                    final itemPreview = decoded.lines.isEmpty
                        ? decoded.note
                        : decoded.lines
                              .take(3)
                              .map(
                                (l) =>
                                    '${l['item_name']} ×${SalesService.qty(SalesService.integer(l['qty_milli']))}',
                              )
                              .join(' · ');

                    return Card(
                      margin: EdgeInsets.zero,
                      elevation: 0.8,
                      color: colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.85),
                        ),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _previewDoc(doc),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isProforma
                                          ? colors.tertiaryContainer
                                          : colors.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      shortCode,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12,
                                        color: isProforma
                                            ? colors.onTertiaryContainer
                                            : colors.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${doc['counterparty_ref'] ?? 'Walk-in'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                  Text(
                                    SalesService.money(
                                      SalesService.integer(doc['charge_paise']),
                                    ),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w900,
                                      color: Colors.green.shade800,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${isProforma ? 'Proforma' : 'Quotation'} · $state · Valid till ${ModuleFoundation.formatDate(SalesService.integer(doc['due_at_ms']))}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              if (itemPreview.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  itemPreview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              if (isOpen && canConvert) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 34,
                                        child: FilledButton.tonalIcon(
                                          onPressed: _busy
                                              ? null
                                              : () => widget.onConvertToBill(doc),
                                          icon: const Icon(
                                            Icons.receipt_long_outlined,
                                            size: 15,
                                          ),
                                          label: const Text('Convert to Bill'),
                                          style: FilledButton.styleFrom(
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      height: 34,
                                      child: OutlinedButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _updateState(doc, 'VOID'),
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: colors.error,
                                          side: BorderSide(
                                            color: colors.error.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                        ),
                                        child: const Text('Void'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _QuoteKpiTile extends StatelessWidget {
  const _QuoteKpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: accent),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
