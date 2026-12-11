import 'package:flutter/material.dart';
import 'sales_service.dart';

class SalesPaymentsPage extends StatefulWidget {
  const SalesPaymentsPage({
    super.key,
    required this.service,
    required this.snapshot,
    required this.onSaved,
  });
  final SalesService service;
  final SalesSnapshot snapshot;
  final VoidCallback onSaved;

  @override
  State<SalesPaymentsPage> createState() => _SalesPaymentsPageState();
}

class _SalesPaymentsPageState extends State<SalesPaymentsPage> {
  bool _busy = false;

  Future<void> _confirmPending(Map<String, Object?> payment) async {
    final paymentId = SalesService.integer(payment['payment_id']);
    final shortCode = SalesService.shortBillCode(payment);
    final amountText = SalesService.money(
      SalesService.integer(payment['amount_paise']),
    );
    final ref = await showDialog<String>(
      context: context,
      builder: (_) => _ConfirmDigitalPaymentDialog(
        saleNo: shortCode,
        method: '${payment['method']}',
        amountText: amountText,
        initialRef: (payment['reference_code']?.toString() ?? '').trim(),
      ),
    );
    if (ref == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.confirmPendingPayment(
        paymentId,
        referenceCode: ref.isEmpty ? null : ref,
      );
      if (mounted) widget.onSaved();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelPending(Map<String, Object?> payment) async {
    final shortCode = SalesService.shortBillCode(payment);
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Cancel pending ${payment['method']}?'),
        content: Text(
          'Mark the pending ${SalesService.money(SalesService.integer(payment['amount_paise']))} '
          'entry on $shortCode as CANCELLED so you can collect another payment method?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Pending'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel Pending'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.cancelPendingPayment(
        SalesService.integer(payment['payment_id']),
      );
      if (mounted) widget.onSaved();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _collect(Map<String, Object?> bill) async {
    final total = SalesService.integer(bill['total_paise']);
    final paid = SalesService.integer(bill['paid_paise']);
    final pending = SalesService.integer(bill['pending_paise']);
    final collectible = (total - paid - pending).clamp(0, total);
    if (collectible <= 0) return;

    final shortCode = SalesService.shortBillCode(bill);
    final result = await showDialog<(String, int)>(
      context: context,
      builder: (_) => _CollectInvoiceDialog(
        saleNo: shortCode,
        collectiblePaise: collectible,
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.service.collect(
        SalesService.integer(bill['sale_id']),
        SalesPaymentInput(method: result.$1, amountPaise: result.$2),
      );
      if (mounted) widget.onSaved();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pendingPayments = widget.snapshot.pendingPayments;
    final creditInvoices = widget.snapshot.posted.where((row) {
      final total = SalesService.integer(row['total_paise']);
      final paid = SalesService.integer(row['paid_paise']);
      final pending = SalesService.integer(row['pending_paise']);
      return (total - paid - pending) > 0;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
      children: [
        // Summary Banner Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colors.surface,
                Colors.orange.shade800.withValues(alpha: 0.1),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.orange.shade800.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.orange.shade800.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  color: Colors.orange.shade800,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pending & Credit Outstanding',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      SalesService.money(widget.snapshot.outstanding),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        const SizedBox(height: 14),
        Text(
          'Pending Digital Verification (${pendingPayments.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (pendingPayments.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Row(
              children: [
                Icon(Icons.check_circle_outline, size: 20),
                SizedBox(width: 10),
                Text('No pending UPI / Card / Bank payments'),
              ],
            ),
          )
        else
          for (final p in pendingPayments)
            () {
              final shortCode = SalesService.shortBillCode(p);
              final customer = (p['customer_name']?.toString() ?? '').trim();
              final amt = SalesService.money(
                SalesService.integer(p['amount_paise']),
              );
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                elevation: 0.8,
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: const Color(0xFF245A9C).withValues(alpha: 0.35),
                  ),
                ),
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
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF245A9C)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              shortCode,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                                color: Color(0xFF245A9C),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  customer.isEmpty
                                      ? 'Walk-in Customer'
                                      : customer,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  '${p['method']} · Pending verification',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            amt,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF245A9C),
                            ),
                          ),
                        ],
                      ),
                      if (widget.snapshot.policy.can(
                        SalesFunctionKeys.paymentsVerifyExternal,
                      )) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 36,
                                child: OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _cancelPending(p),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.error,
                                    side: BorderSide(
                                      color: colors.error.withValues(alpha: 0.5),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Cancel'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: SizedBox(
                                height: 36,
                                child: FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _confirmPending(p),
                                  style: FilledButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  child: const Text('Confirm'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }(),
        const SizedBox(height: 14),
        Text(
          'Credit & Unpaid Invoices (${creditInvoices.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (creditInvoices.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: const Text('No unpaid credit invoices'),
          )
        else
          for (final bill in creditInvoices)
            () {
              final shortCode = SalesService.shortBillCode(bill);
              final total = SalesService.integer(bill['total_paise']);
              final paid = SalesService.integer(bill['paid_paise']);
              final pending = SalesService.integer(bill['pending_paise']);
              final due = total - paid - pending;
              final customer = (bill['customer_name']?.toString() ?? '').trim();
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                elevation: 0.8,
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: const Color(0xFF995019).withValues(alpha: 0.35),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF995019)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          shortCode,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: Color(0xFF995019),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              customer.isEmpty ? 'Walk-in Customer' : customer,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Unpaid due: ${SalesService.money(due)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: const Color(0xFF995019),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 36,
                        child: FilledButton.tonal(
                          onPressed: _busy ? null : () => _collect(bill),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text('Collect'),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
      ],
    );
  }
}

class _ConfirmDigitalPaymentDialog extends StatefulWidget {
  const _ConfirmDigitalPaymentDialog({
    required this.saleNo,
    required this.method,
    required this.amountText,
    required this.initialRef,
  });

  final String saleNo;
  final String method;
  final String amountText;
  final String initialRef;

  @override
  State<_ConfirmDigitalPaymentDialog> createState() =>
      _ConfirmDigitalPaymentDialogState();
}

class _ConfirmDigitalPaymentDialogState
    extends State<_ConfirmDigitalPaymentDialog> {
  late final TextEditingController _ref = TextEditingController(
    text: widget.initialRef,
  );

  @override
  void dispose() {
    _ref.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Confirm ${widget.method} · ${widget.saleNo}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Verify bank/QR receipt of ${widget.amountText}:'),
        const SizedBox(height: 12),
        TextField(
          controller: _ref,
          maxLength: 150,
          decoration: const InputDecoration(
            labelText: 'UTR / Reference no. (optional)',
            border: OutlineInputBorder(),
            counterText: '',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _ref.text.trim()),
        child: const Text('Confirm Received'),
      ),
    ],
  );
}

class _CollectInvoiceDialog extends StatefulWidget {
  const _CollectInvoiceDialog({
    required this.saleNo,
    required this.collectiblePaise,
  });

  final String saleNo;
  final int collectiblePaise;

  @override
  State<_CollectInvoiceDialog> createState() => _CollectInvoiceDialogState();
}

class _CollectInvoiceDialogState extends State<_CollectInvoiceDialog> {
  late final TextEditingController _amount = TextEditingController(
    text: (widget.collectiblePaise / 100).toStringAsFixed(2),
  );
  String _method = 'CASH';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final paise = SalesService.parsePaise(_amount.text);
      if (paise <= 0 || paise > widget.collectiblePaise) {
        setState(() => _error = 'Amount must be between ₹0.01 and due.');
        return;
      }
      Navigator.pop(context, (_method, paise));
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Collect · ${widget.saleNo}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Unpaid balance: ${SalesService.money(widget.collectiblePaise)}'),
        const SizedBox(height: 10),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Collect amount (\u20b9)',
            border: const OutlineInputBorder(),
            errorText: _error,
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          initialValue: _method,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Method',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'CASH', child: Text('Cash (confirmed)')),
            DropdownMenuItem(value: 'UPI', child: Text('UPI (pending)')),
            DropdownMenuItem(value: 'CARD', child: Text('Card (pending)')),
            DropdownMenuItem(value: 'BANK', child: Text('Bank (pending)')),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _method = v);
          },
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Record')),
    ],
  );
}
