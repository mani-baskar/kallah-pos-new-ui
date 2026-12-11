import '../../core/common/regional_name_service.dart';
import 'package:flutter/material.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/document_share/document_share_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/common/print/print_engine.dart';
import 'sales_service.dart';

enum _InvoiceAction { save, print, whatsApp, share, receiptImage, instagram }

class SalesHistoryPage extends StatefulWidget {
  const SalesHistoryPage({
    super.key,
    required this.service,
    required this.snapshot,
    this.onChanged,
  });

  final SalesService service;
  final SalesSnapshot snapshot;
  final VoidCallback? onChanged;

  @override
  State<SalesHistoryPage> createState() => _SalesHistoryPageState();
}

class _SalesHistoryPageState extends State<SalesHistoryPage> {
  final _query = TextEditingController();
  String _statusFilter = 'all'; // 'all' | 'paid' | 'pending' | 'due'
  bool _compact = false;
  bool _busy = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _output(Map<String, Object?> bill, _InvoiceAction action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final image =
          action == _InvoiceAction.receiptImage ||
          action == _InvoiceAction.instagram;
      final key = image
          ? SalesFunctionKeys.shareReceipt
          : SalesFunctionKeys.sharePdf;
      Future<void> authorize() => widget.service.authorizeOutput(key);
      final snapshot = await widget.service.invoiceForOutput(
        SalesService.integer(bill['sale_id']),
        key,
      );
      final sale = snapshot.sale;
      final shortCode = SalesService.shortBillCode(sale);
      String money(Object? value) {
        final paise = SalesService.integer(value);
        return '${paise ~/ 100}.${(paise.abs() % 100).toString().padLeft(2, '0')}';
      }

      final header = await BillPrinterConfig.resolveBusinessHeader(
        widget.service.database,
        fallbackBranchName: widget.snapshot.policy.branchName,
        fallbackBranchCode: widget.snapshot.policy.branchCode,
      );
      final safeBiz = header.businessName
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final name = '${safeBiz.isEmpty ? 'Invoice' : safeBiz}_$shortCode';

      if (action == _InvoiceAction.print) {
        final payments = await widget.service.billPayments(
          SalesService.integer(bill['sale_id']),
        );
        final modeLabel = payments.isEmpty
            ? 'CREDIT'
            : payments
                  .map((p) => '${p['method'] ?? ''}'.trim().toUpperCase())
                  .where((m) => m.isNotEmpty)
                  .toSet()
                  .join(' / ');
        final outcome = await BillPrinterConfig.printBill(
          database: widget.service.database,
          fallbackBranchName: widget.snapshot.policy.branchName,
          fallbackBranchCode: widget.snapshot.policy.branchCode,
          request: BillPrintRequest(
            billCode: shortCode,
            paymentModeLabel: modeLabel.isEmpty ? 'PAID' : modeLabel,
            timestampMs: SalesService.integer(sale['posted_at_ms']),
            items: [
              for (final row in snapshot.lines)
                ReceiptLineItem(
                  name: row['item_name_snapshot'].toString(),
                  regionalNamesSnapshot: row['regional_names_snapshot_json'] as String?,
                  qty: SalesService.qty(SalesService.integer(row['qty_milli'])),
                  rate: '${header.currencySymbol}${money(row['unit_price_paise'])}',
                  amount: '${header.currencySymbol}${money(row['line_total_paise'])}',
                ),
            ],
            subtotalPaise: SalesService.integer(sale['sub_total_paise']),
            discountPaise: SalesService.integer(sale['discount_paise']),
            taxPaise: SalesService.integer(sale['tax_paise']),
            totalPaise: SalesService.integer(sale['total_paise']),
            customerName: '${sale['customer_name'] ?? ''}'.trim().isEmpty
                ? null
                : '${sale['customer_name'] ?? ''}'.trim(),
          ),
          authorize: authorize,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                outcome.submitted
                    ? 'Bill $shortCode sent to ${outcome.printerName}.'
                    : 'Print failed: ${outcome.error ?? 'cancelled'}',
              ),
            ),
          );
        }
        return;
      }

      final bytes = await PrintEngine.tablePdf(
        branding: header.branding,
        title: '${header.businessName} · INVOICE $shortCode',
        details: [
          if (header.subtitle != null) header.subtitle!,
          'Total ${header.currencySymbol}${money(sale['total_paise'])}',
          'Discount ${header.currencySymbol}${money(sale['discount_paise'])} · Tax ${header.currencySymbol}${money(sale['tax_paise'])}',
        ],
        headers: const ['Product', 'Quantity', 'Rate', 'Amount'],
        rows: [
          for (final row in snapshot.lines)
            [
              RegionalNameService.snapshotDisplay(row['item_name_snapshot'].toString(), row['regional_names_snapshot_json'] as String?, header.branding?.language ?? RegionalLanguage.tamil, header.branding?.nameMode ?? NameDisplayMode.english),
              SalesService.qty(SalesService.integer(row['qty_milli'])),
              money(row['unit_price_paise']),
              money(row['line_total_paise']),
            ],
        ],
      );
      switch (action) {
        case _InvoiceAction.save:
          await PrintEngine.savePdf(
            bytes: bytes,
            name: name,
            authorize: authorize,
          );
        case _InvoiceAction.print:
          break;
        case _InvoiceAction.whatsApp:
        case _InvoiceAction.share:
        case _InvoiceAction.receiptImage:
        case _InvoiceAction.instagram:
          final output = image
              ? await DocumentShareEngine.receiptImage(bytes)
              : bytes;
          await DocumentShareEngine.share(
            bytes: output,
            name: name,
            mimeType: image ? 'image/png' : 'application/pdf',
            destination: switch (action) {
              _InvoiceAction.whatsApp ||
              _InvoiceAction.receiptImage => ShareDestination.whatsApp,
              _InvoiceAction.instagram => ShareDestination.instagramPost,
              _ => ShareDestination.system,
            },
            authorize: authorize,
            caption: 'Invoice $shortCode · INR ${money(sale['total_paise'])}',
          );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDeleteBill(Map<String, Object?> bill) async {
    if (_busy) return;
    final saleId = SalesService.integer(bill['sale_id']);
    final shortCode = SalesService.shortBillCode(bill);
    final total = SalesService.money(SalesService.integer(bill['total_paise']));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Bill $shortCode?'),
        content: Text(
          'This will change bill $shortCode ($total) status to VOID and hide it from active sales history, KPIs, and outstanding dues. The record stays safely preserved in the database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.voidPostedBill(saleId, reason: 'Deleted from Sales History');
      if (!mounted) return;
      widget.onChanged?.call();
      AppDataProvider.shared.notifyCatalogChanged();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bill $shortCode deleted (marked VOID).')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _preview(Map<String, Object?> sale) {
    final policy = widget.snapshot.policy;
    final shortCode = SalesService.shortBillCode(sale);
    final customer = (sale['customer_name']?.toString() ?? '').trim();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * 0.70,
            child: Column(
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
                        color: Theme.of(sheet).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        shortCode,
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Theme.of(sheet).colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        customer.isEmpty ? 'Walk-in Customer' : customer,
                        style: Theme.of(sheet).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      SalesService.money(
                        SalesService.integer(sale['total_paise']),
                      ),
                      style: Theme.of(sheet).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: Colors.green.shade800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: FutureBuilder<List<Map<String, Object?>>>(
                    future: widget.service.billLines(
                      SalesService.integer(sale['sale_id']),
                    ),
                    builder: (_, result) {
                      if (result.hasError) return Text(result.error.toString());
                      if (!result.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return ListView(
                        children: [
                          for (final row in result.requireData)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                row['item_name_snapshot'].toString(),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${SalesService.qty(SalesService.integer(row['qty_milli']))} × ${SalesService.money(SalesService.integer(row['unit_price_paise']))}',
                              ),
                              trailing: Text(
                                SalesService.money(
                                  SalesService.integer(row['line_total_paise']),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const Divider(),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (policy.can(SalesFunctionKeys.historyOpenReturns))
                      OutlinedButton.icon(
                        icon: const Icon(Icons.assignment_return_outlined, size: 16),
                        label: const Text('Returns Handoff'),
                        onPressed: () async {
                          final navigator = Navigator.of(sheet);
                          final messenger = ScaffoldMessenger.of(context);
                          try {
                            final handoff = await widget.service
                                .returnsHandoffForInvoice(
                                  SalesService.integer(sale['sale_id']),
                                );
                            navigator.pop();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Returns handoff ready for ${SalesService.shortBillCode(handoff.sale)} (${handoff.lines.length} line(s)). Open Returns module to process.',
                                ),
                              ),
                            );
                          } catch (e) {
                            messenger.showSnackBar(
                              SnackBar(content: Text('$e')),
                            );
                          }
                        },
                      ),
                    for (final action in _InvoiceAction.values)
                      if (policy.can(
                        action == _InvoiceAction.receiptImage ||
                                action == _InvoiceAction.instagram
                            ? SalesFunctionKeys.shareReceipt
                            : SalesFunctionKeys.sharePdf,
                      ))
                        OutlinedButton.icon(
                          icon: Icon(
                            action == _InvoiceAction.print
                                ? Icons.print_outlined
                                : Icons.share_outlined,
                            size: 16,
                          ),
                          label: Text(switch (action) {
                            _InvoiceAction.save => 'Save PDF',
                            _InvoiceAction.print => 'Print',
                            _InvoiceAction.whatsApp => 'WhatsApp PDF',
                            _InvoiceAction.share => 'Share PDF',
                            _InvoiceAction.receiptImage => 'WhatsApp Image',
                            _InvoiceAction.instagram => 'Instagram',
                          }),
                          onPressed: () {
                            Navigator.pop(sheet);
                            _output(sale, action);
                          },
                        ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final query = _query.text.trim().toLowerCase();

    final bills = widget.snapshot.posted.where((r) {
      final total = SalesService.integer(r['total_paise']);
      final paid = SalesService.integer(r['paid_paise']);
      final pending = SalesService.integer(r['pending_paise']);
      final isPaid = paid >= total && total > 0;
      if (_statusFilter == 'paid' && !isPaid) return false;
      if (_statusFilter == 'pending' && pending <= 0) return false;
      if (_statusFilter == 'due' && (total - paid - pending) <= 0) return false;
      if (query.isEmpty) return true;
      final shortCode = SalesService.shortBillCode(r).toLowerCase();
      final customer = (r['customer_name']?.toString() ?? '').toLowerCase();
      return shortCode.contains(query) ||
          customer.contains(query) ||
          r['sale_no'].toString().toLowerCase().contains(query);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            children: [
              // Row 1: Compact 40px Search bar
              SizedBox(
                height: 40,
                child: TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  style: theme.textTheme.bodyMedium,
                  decoration: InputDecoration(
                    prefixIcon: Icon(
                      Icons.search,
                      size: 19,
                      color: colors.primary,
                    ),
                    prefixIconConstraints: const BoxConstraints(minWidth: 36),
                    hintText: 'Search B0001 / customer / ref',
                    isDense: true,
                    filled: true,
                    fillColor: colors.surfaceContainerLow,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Row 2: Payment Status Filter Chips + Frozen Compact/Expand Toggle
              SizedBox(
                height: 36,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final opt in const [
                            ('all', 'All'),
                            ('paid', 'Paid'),
                            ('pending', 'Pending'),
                            ('due', 'Credit Due'),
                          ]) ...[
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              label: Text(opt.$2),
                              labelStyle: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(color: colors.outlineVariant),
                              selected: _statusFilter == opt.$1,
                              onSelected: (_) =>
                                  setState(() => _statusFilter = opt.$1),
                            ),
                            const SizedBox(width: 6),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: _compact ? 'Expand cards' : 'Compact list',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      onPressed: () => setState(() => _compact = !_compact),
                      icon: Icon(
                        _compact ? Icons.unfold_more : Icons.unfold_less,
                        size: 21,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: bills.isEmpty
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
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.receipt_long_outlined,
                          size: 42,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 10),
                        const Text('No matching posted bills.'),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 92),
                  itemCount: bills.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(height: _compact ? 6 : 8),
                  itemBuilder: (context, index) {
                    final bill = bills[index];
                    final shortCode = SalesService.shortBillCode(bill);
                    final total = SalesService.integer(bill['total_paise']);
                    final paid = SalesService.integer(bill['paid_paise']);
                    final pending = SalesService.integer(bill['pending_paise']);
                    final customer = (bill['customer_name']?.toString() ?? '')
                        .trim();
                    final when = _formatTime(
                      SalesService.integer(
                        bill['posted_at_ms'] ?? bill['created_at_ms'],
                      ),
                    );
                    final isPaid = paid >= total && total > 0;
                    final statusLabel = isPaid
                        ? 'Paid'
                        : pending > 0
                        ? 'Pending'
                        : 'Due';
                    final statusColor = isPaid
                        ? const Color(0xFF2E7D32)
                        : pending > 0
                        ? const Color(0xFF245A9C)
                        : Colors.orange.shade800;

                    return Card(
                      margin: EdgeInsets.zero,
                      elevation: _compact ? 0 : 0.8,
                      color: _compact
                          ? colors.surfaceContainerLow
                          : colors.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          _compact ? 12 : 14,
                        ),
                        side: BorderSide(
                          color: colors.outlineVariant.withValues(alpha: 0.85),
                        ),
                      ),
                      child: ListTile(
                        dense: _compact,
                        visualDensity: _compact
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: _compact ? 2 : 4,
                        ),
                        onTap: _busy ? null : () => _preview(bill),
                        leading: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            shortCode,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 12,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                        title: Text(
                          customer.isEmpty ? 'Walk-in Customer' : customer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        subtitle: Text(
                          when.isEmpty ? statusLabel : '$when · $statusLabel',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  SalesService.money(total),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              key: ValueKey('history-delete-$shortCode'),
                              tooltip: 'Delete bill',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_outline,
                                size: 20,
                                color: colors.error,
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => _confirmDeleteBill(bill),
                            ),
                          ],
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
