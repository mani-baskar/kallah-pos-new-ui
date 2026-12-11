import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/print_test_view.dart';
import '../../core/common/print/printer_models.dart';
import '../../core/common/scan/scan_engine.dart';
import '../../core/common/speech_to_text/speech_to_text_engine.dart';
import '../../core/database/app_database.dart';
import '../administration/data_import_service.dart';
import '../customers/customers_service.dart';
import '../inventory/inventory_service.dart';
import 'sales_service.dart';

/// Distinct payment button colors carried over from KALLAH Live v01.
abstract final class _SalesPaymentStyle {
  static const cash = Color(0xFF276337);
  static const upi = Color(0xFF245A9C);
  static const credit = Color(0xFF995019);

  static ButtonStyle button(Color color) => FilledButton.styleFrom(
    backgroundColor: color,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFFE0E0E0),
    disabledForegroundColor: const Color(0xFF616161),
  );
}

class _CatalogProduct {
  const _CatalogProduct({
    required this.id,
    required this.uid,
    required this.code,
    required this.name,
    required this.itemType,
    required this.unit,
    required this.decimals,
    required this.pricePaise,
    required this.available,
    required this.hasBranchRow,
    required this.stockMilli,
    required this.categoryId,
    required this.categoryUid,
    required this.categoryName,
    this.barcode,
  });

  final int id;
  final String uid;
  final String code;
  final String name;
  final String itemType;
  final String unit;
  final int decimals;
  final int pricePaise;
  final bool available;
  final bool hasBranchRow;
  final int stockMilli;
  final int? categoryId;
  final String? categoryUid;
  final String categoryName;
  final String? barcode;

  String get categoryKey =>
      categoryId != null ? 'cat:$categoryId' : 'name:$categoryName';

  factory _CatalogProduct.fromRow(Map<String, Object?> row) {
    final categoryRaw = (row['category_name']?.toString() ?? '').trim();
    return _CatalogProduct(
      id: SalesService.integer(row['item_id']),
      uid: (row['item_uid']?.toString() ?? '').trim(),
      code: (row['item_code']?.toString() ?? '').trim(),
      name: (row['item_name']?.toString() ?? 'Item').trim(),
      itemType: (row['item_type']?.toString() ?? 'PRODUCT').trim(),
      unit: (row['unit_code']?.toString() ?? 'PCS').trim(),
      decimals: SalesService.integer(row['decimal_precision']).clamp(0, 3),
      pricePaise: SalesService.integer(row['selling_price_paise']),
      available: SalesService.integer(row['is_available']) == 1,
      hasBranchRow: row['branch_item_id'] != null,
      stockMilli: SalesService.integer(row['stock_milli']),
      categoryId: row['category_id'] as int?,
      categoryUid: row['category_uid']?.toString(),
      categoryName: categoryRaw.isEmpty ? 'General' : categoryRaw,
      barcode: row['barcode']?.toString(),
    );
  }
}

class _CatalogCategory {
  _CatalogCategory({
    required this.key,
    required this.name,
    this.id,
    this.uid,
  });

  final String key;
  final String name;
  final int? id;
  final String? uid;
  final List<_CatalogProduct> products = <_CatalogProduct>[];
}

class _CartLine {
  _CartLine({
    required this.itemId,
    required int qtyMilli,
    this.discountPaise = 0,
    this.unitPricePaise,
    this.rememberCustomerPrice = false,
    this.customerPriceVersion = 0,
  }) : _qtyMilli = qtyMilli,
       controller = TextEditingController(text: _compactQty(qtyMilli));

  final int itemId;
  int _qtyMilli;
  int discountPaise;
  int? unitPricePaise;
  bool rememberCustomerPrice;
  int customerPriceVersion;
  final TextEditingController controller;
  bool invalidInput = false;

  int get qtyMilli => _qtyMilli;

  void setQtyMilli(int next) {
    _qtyMilli = next;
    invalidInput = false;
    final formatted = _compactQty(next);
    if (controller.text != formatted) {
      controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    }
  }

  void parseFromText(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) {
      invalidInput = true;
      return;
    }
    try {
      final parsed = SalesService.parseQty(clean);
      if (parsed <= 0 || parsed > 1000000000) {
        invalidInput = true;
        return;
      }
      _qtyMilli = parsed;
      invalidInput = false;
    } catch (_) {
      invalidInput = true;
    }
  }

  void dispose() => controller.dispose();

  static String _compactQty(int milli) {
    final full = SalesService.qty(milli);
    if (!full.contains('.')) return full;
    final parts = full.split('.');
    final frac = parts[1].replaceFirst(RegExp(r'0+$'), '');
    return frac.isEmpty ? parts[0] : '${parts[0]}.$frac';
  }
}

class _CustomerPriceDialog extends StatefulWidget {
  const _CustomerPriceDialog({
    required this.customer,
    required this.product,
    required this.pricePaise,
  });
  final String customer, product;
  final int pricePaise;
  @override
  State<_CustomerPriceDialog> createState() => _CustomerPriceDialogState();
}

class _CustomerPriceDialogState extends State<_CustomerPriceDialog> {
  late final _input = TextEditingController(
    text: (widget.pricePaise / 100).toStringAsFixed(2),
  );
  String? _error;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      final price = SalesService.parsePaise(_input.text);
      if (price <= 0)
        throw const FormatException('Enter a price greater than zero.');
      Navigator.pop(context, price);
    } catch (e) {
      setState(() => _error = e is FormatException ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Customer price \u00b7 ${widget.product}'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${widget.customer}: this rate is remembered after the bill is posted.',
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('customer-unit-price-input'),
          controller: _input,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Unit price (\u20b9)',
            errorText: _error,
          ),
          onSubmitted: (_) => _apply(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _apply, child: const Text('Apply')),
    ],
  );
}

class SalesNewBillPage extends StatefulWidget {
  const SalesNewBillPage({
    super.key,
    required this.service,
    required this.snapshot,
    required this.onSaved,
    this.draftSaleId,
    this.initialQuotation,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onResetDraft,
  });

  final SalesService service;
  final SalesSnapshot snapshot;
  final int? draftSaleId;
  final Map<String, Object?>? initialQuotation;
  final VoidCallback onSaved;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onResetDraft;

  @override
  State<SalesNewBillPage> createState() => _SalesNewBillPageState();
}

Future<String?> _readPrefString(String key) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  } catch (_) {
    return null;
  }
}

Future<void> _writePrefString(String key, String value) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  } catch (_) {}
}

class _SalesNewBillPageState extends State<SalesNewBillPage> {
  static const _prefsPrefix = 'kallah.pos.sales.new_bill.v1';

  final List<_CartLine> _lines = <_CartLine>[];
  final Map<int, String> _customers = <int, String>{};
  int? _customerId;
  String? _customerName;
  Map<int, ({int pricePaise, int version})> _customerPrices = {};
  bool _quickNewCustomer = false;
  bool _customerPricingLoading = false;
  String? _customerPricingError;
  int _customerPricingRequest = 0;
  bool _busy = false;
  bool _restoring = false;
  bool _listeningSpeech = false;
  String? _error;
  String? _statusBanner;
  Timer? _bannerTimer;
  BillPrinterSettings _printerSettings = const BillPrinterSettings();

  // Catalog picker state
  final TextEditingController _pickerSearch = TextEditingController();
  final TextEditingController _addTabSearch = TextEditingController();
  final ScrollController _pickerScroll = ScrollController();
  final ScrollController _categoryScroll = ScrollController();
  final ScrollController _tabsScroll = ScrollController();
  final Map<String, double> _tabOffsets = <String, double>{};
  String _tab = 'quick';
  String _query = '';
  String? _selectedCategoryKey;
  bool _compact = false;
  Set<int>? _quickSelection;
  Timer? _searchDebounce;

  // Persisted catalog ordering & responsive grid column counts
  List<int> _quickIds = <int>[];
  bool _quickCustomized = false;
  List<String> _categoryOrder = <String>[];
  Map<String, List<int>> _productOrders = <String, List<int>>{};
  final Map<String, int> _gridColumnsByFactor = <String, int>{};

  late List<_CatalogProduct> _allProducts;
  late Map<int, _CatalogProduct> _byId;
  late List<_CatalogCategory> _categories;

  String get _scopeKey =>
      '${widget.snapshot.policy.tenantUid}_${widget.snapshot.policy.branchId}';

  @override
  void initState() {
    super.initState();
    _rebuildCatalogIndex();
    _syncCustomersFromSnapshot();
    _loadPreferences();
    unawaited(_loadPrinterSettings());
    if (widget.draftSaleId != null) {
      for (final sale in widget.snapshot.drafts) {
        if (sale['sale_id'] == widget.draftSaleId) {
          _customerId = sale['customer_id'] as int?;
          if (_customerId != null) {
            _customerName = _customers[_customerId!];
          }
          break;
        }
      }
      _restoreDraft();
    } else if (widget.initialQuotation != null) {
      _loadInitialQuotation(widget.initialQuotation!);
    }
  }

  void _loadInitialQuotation(Map<String, Object?> doc) {
    final decoded = SalesService.decodeQuotationNote(doc['note']);
    for (final raw in decoded.lines) {
      final rawId = SalesService.integer(raw['item_id']);
      final rawCode = (raw['item_code']?.toString() ?? '').trim();
      final qtyMilli = SalesService.integer(raw['qty_milli']);
      if (qtyMilli <= 0) continue;
      _CatalogProduct? match = _byId[rawId];
      if (match == null && rawCode.isNotEmpty) {
        for (final p in _allProducts) {
          if (p.code.toLowerCase() == rawCode.toLowerCase()) {
            match = p;
            break;
          }
        }
      }
      if (match == null) continue;
      final existingIdx = _lines.indexWhere((l) => l.itemId == match!.id);
      if (existingIdx >= 0) {
        _lines[existingIdx].setQtyMilli(
          _lines[existingIdx].qtyMilli + qtyMilli,
        );
      } else {
        _lines.add(_CartLine(itemId: match.id, qtyMilli: qtyMilli));
      }
    }

    // Auto-select matching customer if present in branch customers.
    final partyUid = (doc['party_uid']?.toString() ?? '').trim();
    final partyName = (doc['counterparty_ref']?.toString() ?? '').trim();
    for (final c in widget.snapshot.customers) {
      final cId = SalesService.integer(c['party_id']);
      final cUid = (c['party_uid']?.toString() ?? '').trim();
      final cName = (c['party_name']?.toString() ?? '').trim();
      if ((partyUid.isNotEmpty && cUid == partyUid) ||
          (partyName.isNotEmpty &&
              cName.toLowerCase() == partyName.toLowerCase())) {
        _customerId = cId;
        _customerName = cName;
        unawaited(_selectCustomer(cId, cName));
        break;
      }
    }

    final code = SalesService.shortDocCode(doc);
    _statusBanner = _lines.isEmpty
        ? 'Loaded $code — add items and tap Cash, UPI, or Credit to convert.'
        : 'Converting $code (${_lines.length} ${_lines.length == 1 ? 'item' : 'items'}) — tap Cash, UPI, or Credit to complete.';
  }

  @override
  void didUpdateWidget(covariant SalesNewBillPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.snapshot, widget.snapshot)) {
      _rebuildCatalogIndex();
      _syncCustomersFromSnapshot();
      if (_customerId != null && !_restoring && !_quickNewCustomer) {
        unawaited(
          _selectCustomer(_customerId, _customerName, clearOverrides: false),
        );
      }
    }
    if (oldWidget.draftSaleId != widget.draftSaleId &&
        widget.draftSaleId != null) {
      _restoreDraft();
    }
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _searchDebounce?.cancel();
    if (_listeningSpeech) {
      unawaited(SpeechToTextEngine.instance.cancelListening());
    }
    for (final line in _lines) {
      line.dispose();
    }
    _pickerSearch.dispose();
    _addTabSearch.dispose();
    _pickerScroll.dispose();
    _categoryScroll.dispose();
    _tabsScroll.dispose();
    super.dispose();
  }

  void _syncCustomersFromSnapshot() {
    for (final row in widget.snapshot.customers) {
      final id = SalesService.integer(row['party_id']);
      final name = (row['party_name']?.toString() ?? '').trim();
      if (id > 0 && name.isNotEmpty) {
        _customers[id] = name;
      }
    }
    if (_customerId != null && _customers.containsKey(_customerId)) {
      _customerName = _customers[_customerId!];
    }
  }

  void _rebuildCatalogIndex() {
    final parsed = widget.snapshot.products
        .map(_CatalogProduct.fromRow)
        .where((p) => p.id > 0)
        .toList(growable: false);
    _allProducts = parsed;
    _byId = {for (final p in parsed) p.id: p};

    final catMap = <String, _CatalogCategory>{};
    for (final row in widget.snapshot.categories) {
      final id = SalesService.integer(row['category_id']);
      final name = (row['name']?.toString() ?? '').trim();
      if (id <= 0 || name.isEmpty) continue;
      final key = 'cat:$id';
      catMap[key] = _CatalogCategory(
        key: key,
        name: name,
        id: id,
        uid: row['category_uid']?.toString(),
      );
    }
    for (final product in parsed) {
      final cat = catMap.putIfAbsent(
        product.categoryKey,
        () => _CatalogCategory(
          key: product.categoryKey,
          name: product.categoryName,
          id: product.categoryId,
          uid: product.categoryUid,
        ),
      );
      cat.products.add(product);
    }

    final rank = <String, int>{
      for (var i = 0; i < _categoryOrder.length; i++) _categoryOrder[i]: i,
    };
    final list = catMap.values.toList()
      ..sort((a, b) {
        final cmp = (rank[a.key] ?? 1000000).compareTo(rank[b.key] ?? 1000000);
        return cmp != 0
            ? cmp
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    _categories = list;
  }

  Future<void> _loadPreferences() async {
    try {
      final raw = await _readPrefString('$_prefsPrefix.catalog.$_scopeKey');
      if (!mounted || raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw);
      if (map is! Map) return;
      setState(() {
        if (map['compact'] is bool) {
          _compact = map['compact'] as bool;
        }
        if (map['quick_customized'] == true && map['quick_ids'] is List) {
          _quickCustomized = true;
          _quickIds = (map['quick_ids'] as List)
              .whereType<num>()
              .map((e) => e.toInt())
              .where((e) => e > 0)
              .toSet()
              .toList();
        }
        if (map['categories'] is List) {
          _categoryOrder = (map['categories'] as List)
              .whereType<String>()
              .toSet()
              .toList();
        }
        if (map['product_orders'] is Map) {
          final orders = map['product_orders'] as Map;
          _productOrders = {
            for (final e in orders.entries)
              if (e.key is String && e.value is List)
                e.key as String: (e.value as List)
                    .whereType<num>()
                    .map((n) => n.toInt())
                    .toSet()
                    .toList(),
          };
        }
        if (map['grid_columns'] is Map) {
          final cols = map['grid_columns'] as Map;
          for (final entry in cols.entries) {
            if (entry.key is String && entry.value is num) {
              _gridColumnsByFactor[entry.key as String] = (entry.value as num)
                  .toInt();
            }
          }
        }
        _rebuildCatalogIndex();
      });
    } catch (_) {
      // UI preferences never block local billing.
    }
  }

  Future<void> _saveCatalogPreferences() async {
    try {
      final payload = jsonEncode({
        'compact': _compact,
        'quick_customized': _quickCustomized,
        'quick_ids': _quickIds,
        'categories': _categoryOrder,
        'product_orders': _productOrders,
        'grid_columns': _gridColumnsByFactor,
      });
      await _writePrefString('$_prefsPrefix.catalog.$_scopeKey', payload);
    } catch (_) {}
  }

  Future<void> _restoreDraft() async {
    final draftId = widget.draftSaleId;
    if (draftId == null) return;
    setState(() {
      _restoring = true;
      _error = null;
    });
    try {
      final draft = widget.snapshot.drafts
          .where((s) => s['sale_id'] == draftId)
          .firstOrNull;
      _customerId = draft?['customer_id'] as int?;
      _customerName = _customers[_customerId];
      final savedLines = await widget.service.billLines(draftId);
      final prices = _customerId == null
          ? <int, ({int pricePaise, int version})>{}
          : await widget.service.customerPrices(_customerId!);
      if (!mounted || widget.draftSaleId != draftId) return;
      setState(() {
        _customerPrices = prices;
        _quickNewCustomer = false;
        _customerPricingError = null;
        for (final line in _lines) {
          line.dispose();
        }
        _lines.clear();
        for (final row in savedLines) {
          final id = SalesService.integer(row['item_id']);
          final qty = SalesService.integer(row['qty_milli']);
          final disc = SalesService.integer(row['discount_paise']);
          if (id <= 0 || qty <= 0) continue;
          final existing = _findLine(id);
          if (existing != null) {
            existing.setQtyMilli(existing.qtyMilli + qty);
            existing.discountPaise += disc;
          } else {
            _lines.add(
              _CartLine(
                itemId: id,
                qtyMilli: qty,
                discountPaise: disc,
                unitPricePaise: SalesService.integer(row['unit_price_paise']),
                rememberCustomerPrice: row['customer_price_override'] == 1,
                customerPriceVersion: SalesService.integer(
                  row['customer_price_version'],
                ),
              ),
            );
          }
        }
      });
    } catch (error) {
      if (mounted && widget.draftSaleId == draftId) {
        setState(() {
          _customerPricingError = '$error';
          _error = 'Unable to resume draft: $error';
        });
      }
    } finally {
      if (mounted && widget.draftSaleId == draftId)
        setState(() => _restoring = false);
    }
  }

  _CartLine? _findLine(int itemId) {
    for (final line in _lines) {
      if (line.itemId == itemId) return line;
    }
    return null;
  }

  void _showStatusBanner(String text) {
    _bannerTimer?.cancel();
    setState(() {
      _error = null;
      _statusBanner = text;
    });
    _bannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _statusBanner = null);
    });
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _addProduct(_CatalogProduct product) {
    if (_busy || _restoring) return;
    if (!widget.snapshot.policy.can(SalesFunctionKeys.billingAddCartItem)) {
      _notice('Adding cart items is not enabled for your role.');
      return;
    }
    if (!product.available) {
      setState(() {
        _error =
            '${product.name} is marked Not available in this branch. Enable it under the Add tab first.';
      });
      return;
    }
    final existing = _findLine(product.id);
    final nextQty = (existing?.qtyMilli ?? 0) + 1000;
    if (nextQty > 1000000000) {
      setState(() => _error = 'Maximum quantity exceeded for ${product.name}.');
      return;
    }
    setState(() {
      _error = null;
      if (existing != null) {
        existing.setQtyMilli(nextQty);
      } else {
        _lines.add(_CartLine(itemId: product.id, qtyMilli: 1000));
      }
    });
  }

  void _decreaseProduct(int itemId) {
    if (_busy || _restoring) return;
    final existing = _findLine(itemId);
    if (existing == null) return;
    final next = existing.qtyMilli - 1000;
    setState(() {
      if (next <= 0) {
        _lines.remove(existing);
        existing.dispose();
      } else {
        existing.setQtyMilli(next);
      }
    });
  }

  void _removeLine(_CartLine line) {
    if (_busy || _restoring) return;
    setState(() {
      _lines.remove(line);
      line.dispose();
    });
  }

  // Responsive layout column bounds requested by user:
  // Mobile (<600px): 1..4 columns (default 2)
  // Tablet (600..1023px): 2..6 columns (default 4)
  // Desktop / Windows (>=1024px): 2..8 columns (default 5)
  static String _formFactorForWidth(double screenWidth) {
    if (screenWidth < 600) return 'mobile';
    if (screenWidth < 1024) return 'tablet';
    return 'desktop';
  }

  static List<int> _columnOptionsForFactor(String factor) => switch (factor) {
    'mobile' => const [1, 2, 3, 4],
    'tablet' => const [2, 3, 4, 5, 6],
    _ => const [2, 3, 4, 5, 6, 7, 8],
  };

  static int _defaultColumnsForFactor(String factor) => switch (factor) {
    'mobile' => 2,
    'tablet' => 4,
    _ => 5,
  };

  int _activeGridColumns(double screenWidth) {
    final factor = _formFactorForWidth(screenWidth);
    final allowed = _columnOptionsForFactor(factor);
    final saved = _gridColumnsByFactor[factor];
    if (saved != null && allowed.contains(saved)) return saved;
    return _defaultColumnsForFactor(factor);
  }

  void _selectGridColumns(String factor, int columns) {
    setState(() {
      _gridColumnsByFactor[factor] = columns;
      _compact = false;
    });
    unawaited(_saveCatalogPreferences());
  }

  List<_CatalogProduct> get _effectiveQuickProducts {
    if (_quickCustomized) {
      return [for (final id in _quickIds) ?_byId[id]];
    }
    // First-run default: surface initial catalog items so Quick Access is immediately usable.
    return _allProducts.take(12).toList(growable: false);
  }

  List<_CatalogProduct> _ordered(String view, List<_CatalogProduct> source) {
    final saved = _productOrders[view];
    if (saved == null || saved.isEmpty) return source;
    final rank = <int, int>{
      for (var i = 0; i < saved.length; i++) saved[i]: i,
    };
    return [...source]..sort((a, b) {
      final cmp = (rank[a.id] ?? 1000000).compareTo(rank[b.id] ?? 1000000);
      return cmp != 0 ? cmp : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  void _moveProduct(
    String view,
    int fromId,
    int toId,
    List<_CatalogProduct> visible,
  ) {
    if (fromId == toId) return;
    final ids = visible.map((p) => p.id).toList();
    final fromIdx = ids.indexOf(fromId);
    final toIdx = ids.indexOf(toId);
    if (fromIdx < 0 || toIdx < 0) return;
    ids.removeAt(fromIdx);
    ids.insert(toIdx, fromId);
    setState(() {
      if (view == 'quick') {
        _quickCustomized = true;
        _quickIds = ids;
      } else {
        _productOrders[view] = ids;
      }
    });
    unawaited(_saveCatalogPreferences());
  }

  void _moveCategory(String fromKey, String toKey) {
    if (fromKey == toKey) return;
    final keys = _categories.map((c) => c.key).toList();
    final fromIdx = keys.indexOf(fromKey);
    final toIdx = keys.indexOf(toKey);
    if (fromIdx < 0 || toIdx < 0) return;
    keys.removeAt(fromIdx);
    keys.insert(toIdx, fromKey);
    setState(() {
      _categoryOrder = keys;
      _rebuildCatalogIndex();
    });
    unawaited(_saveCatalogPreferences());
  }

  int get _totalPaise {
    var sum = 0;
    for (final line in _lines) {
      if (line.invalidInput) continue;
      final base = SalesService.lineBase(line.qtyMilli, _unitPrice(line));
      final disc = line.discountPaise < base ? line.discountPaise : base;
      sum += base - disc;
    }
    return sum;
  }

  String get _totalFormatted {
    final rupees = (_totalPaise / 100).toStringAsFixed(2);
    return '\u20b9 $rupees';
  }

  String get _totalQuantityFormatted {
    if (_lines.any((l) => l.invalidInput)) return '?';
    final totalMilli = _lines.fold<int>(0, (sum, l) => sum + l.qtyMilli);
    return (totalMilli / 1000).toStringAsFixed(3);
  }

  static String _plainPrice(int paise) => (paise / 100).toStringAsFixed(2);

  Future<void> _scanBarcode([String? entered]) async {
    try {
      final code = entered == null
          ? await ScanEngine.scan(
              context: context,
              authorize: () =>
                  widget.service.authorizeOutput(SalesFunctionKeys.billingOpen),
            )
          : ScanEngine.normalize(entered);
      if (code == null || !mounted) return;
      await widget.service.authorizeOutput(SalesFunctionKeys.billingOpen);
      final matches = _allProducts
          .where((p) => p.barcode == code || p.code == code)
          .toList();
      if (matches.length != 1) {
        setState(() {
          _error = matches.isEmpty
              ? 'No catalog product matches code "$code".'
              : 'Code "$code" matches multiple products. Check Inventory.';
        });
        return;
      }
      _addProduct(matches.single);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _toggleVoiceInput() async {
    final engine = SpeechToTextEngine.instance;
    if (_listeningSpeech || engine.isListening) {
      await engine.stopListening();
      if (mounted) setState(() => _listeningSpeech = false);
      return;
    }
    if (kIsWeb || !Platform.isAndroid) {
      _notice('On-device offline voice input is available on Android devices.');
      return;
    }
    setState(() => _listeningSpeech = true);
    final locales = await engine.getAvailableLanguages();
    final preferredLocale = locales.isEmpty
        ? 'en_IN'
        : locales
              .firstWhere(
                (l) => l.localeId.toLowerCase().startsWith('en_in'),
                orElse: () => locales.first,
              )
              .localeId;
    final started = await engine.startListening(
      localeId: preferredLocale,
      onPartialResult: (_) {},
      onFinalResult: (recognized) {
        if (!mounted) return;
        setState(() => _listeningSpeech = false);
        _showVoiceResultDialog(recognized);
      },
      onError: (msg) {
        if (!mounted) return;
        setState(() => _listeningSpeech = false);
        _notice('Voice input unavailable: $msg');
      },
    );
    if (!started && mounted) {
      setState(() => _listeningSpeech = false);
    }
  }

  Future<void> _showVoiceResultDialog(String text) async {
    final useSearch = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Voice text'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Recognized speech (not automatically added to bill):'),
            const SizedBox(height: 10),
            SelectableText(
              text,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.search, size: 18),
            label: const Text('Search Product'),
          ),
        ],
      ),
    );
    if (useSearch == true && mounted) {
      setState(() {
        _tab = 'search';
        _pickerSearch.text = text;
        _query = text;
      });
    }
  }

  int _unitPrice(_CartLine line) =>
      line.unitPricePaise ??
      _customerPrices[line.itemId]?.pricePaise ??
      _byId[line.itemId]?.pricePaise ??
      0;

  Future<void> _selectCustomer(
    int? id,
    String? name, {
    bool newlyCreated = false,
    bool clearOverrides = true,
  }) async {
    final request = ++_customerPricingRequest;
    setState(() {
      _customerId = id;
      _customerName = name;
      if (id != null && name != null) _customers[id] = name;
      _quickNewCustomer = newlyCreated;
      _customerPrices = {};
      _customerPricingError = null;
      _customerPricingLoading = id != null && !newlyCreated;
      _error = null;
      if (clearOverrides) {
        for (final line in _lines) {
          line.unitPricePaise = null;
          line.rememberCustomerPrice = false;
          line.customerPriceVersion = 0;
        }
      }
    });
    if (id == null || newlyCreated) return;
    try {
      final prices = await widget.service.customerPrices(id);
      if (!mounted || request != _customerPricingRequest) return;
      setState(() => _customerPrices = prices);
    } catch (e) {
      if (!mounted || request != _customerPricingRequest) return;
      setState(() {
        _customerPricingError = '$e';
        _error = 'Unable to load customer prices: $e';
      });
    } finally {
      if (mounted && request == _customerPricingRequest) {
        setState(() => _customerPricingLoading = false);
      }
    }
  }

  Future<void> _editCustomerPrice(_CartLine line) async {
    if (_busy || _restoring) return;
    if (_customerId == null || _quickNewCustomer) {
      _notice('Select an existing saved customer to edit their unit price.');
      return;
    }
    if (!widget.snapshot.policy.isSupervisor ||
        !widget.snapshot.policy.can(SalesFunctionKeys.billingSelectCustomer)) {
      _notice('Only an Owner or Manager can change customer prices.');
      return;
    }
    if (_customerPricingLoading || _customerPricingError != null) return;
    final customerId = _customerId;
    final request = _customerPricingRequest;
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _CustomerPriceDialog(
        customer: _customerName ?? 'Customer',
        product: _byId[line.itemId]?.name ?? 'Product',
        pricePaise: _unitPrice(line),
      ),
    );
    if (!mounted ||
        value == null ||
        customerId != _customerId ||
        request != _customerPricingRequest ||
        !_lines.contains(line)) {
      return;
    }
    setState(() {
      line.unitPricePaise = value;
      line.customerPriceVersion = _customerPrices[line.itemId]?.version ?? 0;
      line.rememberCustomerPrice = true;
    });
  }

  Future<void> _browseCustomers() async {
    final selected = await showDialog<(int, String, bool)>(
      context: context,
      builder: (_) => _CustomerSearchDialog(
        customers: widget.snapshot.customers,
        service: widget.service,
      ),
    );
    if (selected != null && mounted) {
      await _selectCustomer(
        selected.$1,
        selected.$2,
        newlyCreated: selected.$3,
      );
      if (selected.$3) {
        AppDataProvider.shared.notifyCatalogChanged();
      }
    }
  }

  Future<void> _createNewCustomer() async {
    final created = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _QuickNewCustomerDialog(service: widget.service),
    );
    if (created != null && mounted) {
      await _selectCustomer(created.$1, created.$2, newlyCreated: true);
      AppDataProvider.shared.notifyCatalogChanged();
    }
  }

  void _resetCartInPlace() {
    for (final line in _lines) {
      line.dispose();
    }
    _lines.clear();
    _customerId = null;
    _customerName = null;
    _customerPricingRequest++;
    _customerPrices = {};
    _quickNewCustomer = false;
    _customerPricingError = null;
    _customerPricingLoading = false;
  }

  Future<void> _loadPrinterSettings() async {
    final loaded = await BillPrinterConfig.load(
      database: widget.service.database,
    );
    if (mounted) {
      setState(() => _printerSettings = loaded);
    }
  }

  Future<void> _openBillPrinterConfig() async {
    final header = await BillPrinterConfig.resolveBusinessHeader(
      widget.service.database,
      fallbackBranchName: widget.snapshot.policy.branchName,
      fallbackBranchCode: widget.snapshot.policy.branchCode,
    );
    if (!mounted) return;
    final updated = await Navigator.of(context).push<BillPrinterSettings>(
      MaterialPageRoute(
        builder: (_) => _BillPrinterSetupPage(
          database: widget.service.database,
          controller: widget.service.controller,
          initialSettings: _printerSettings,
          businessHeader: header,
        ),
      ),
    );
    if (!mounted) return;
    if (updated != null) {
      setState(() => _printerSettings = updated);
    } else {
      await _loadPrinterSettings();
    }
  }

  Future<void> _submitCheckout(String mode) async {
    if (_busy || _restoring || _customerPricingLoading) return;
    if (_customerPricingError != null) {
      setState(
        () => _error = 'Select the customer again to reload their prices.',
      );
      return;
    }
    if (_lines.isEmpty) {
      setState(() => _error = 'Add at least 1 product to the bill.');
      return;
    }
    if (_lines.length > 500) {
      setState(() => _error = 'A bill can contain at most 500 products.');
      return;
    }
    for (final line in _lines) {
      line.parseFromText(line.controller.text);
      if (line.invalidInput) {
        final name = _byId[line.itemId]?.name ?? 'Item #${line.itemId}';
        setState(() {
          _error = 'Enter a valid positive quantity (up to 3 decimals) for $name.';
        });
        return;
      }
    }

    var effectiveCustomerId = _customerId;
    var effectiveCustomerName = _customerName;
    var createdCustomerDuringCheckout = false;
    if (mode == 'CREDIT' && effectiveCustomerId == null) {
      final picked = await showDialog<(int, String, bool)>(
        context: context,
        builder: (_) => _CustomerSearchDialog(
          customers: widget.snapshot.customers,
          service: widget.service,
          forCreditCheckout: true,
        ),
      );
      if (!mounted || picked == null) return;
      createdCustomerDuringCheckout = picked.$3;
      await _selectCustomer(
        picked.$1,
        picked.$2,
        newlyCreated: picked.$3,
      );
      if (!mounted || _customerPricingError != null) return;
      effectiveCustomerId = picked.$1;
      effectiveCustomerName = picked.$2;
    }

    final post = mode != 'HOLD';
    final total = _totalPaise;
    final payments = <SalesPaymentInput>[];
    if (post && total > 0) {
      if (mode == 'CASH') {
        payments.add(SalesPaymentInput(method: 'CASH', amountPaise: total));
      } else if (mode == 'UPI') {
        payments.add(SalesPaymentInput(method: 'UPI', amountPaise: total));
      }
      // mode == 'CREDIT' posts with empty payments -> customer receivable in crd_obligations!
    }

    // Snapshot line details before saving/resetting the cart for auto-printing.
    var subtotalPaise = 0;
    var discountPaise = 0;
    final printItems = <ReceiptLineItem>[];
    for (final line in _lines) {
      final product = _byId[line.itemId];
      final itemName = product?.name ?? 'Item #${line.itemId}';
      final unit = product?.unit ?? '';
      final unitPrice = _unitPrice(line);
      final base = SalesService.lineBase(line.qtyMilli, unitPrice);
      final disc = line.discountPaise < base ? line.discountPaise : base;
      final lineTotal = base - disc;
      subtotalPaise += base;
      discountPaise += disc;
      final qtyLabel = unit.isNotEmpty
          ? '${_CartLine._compactQty(line.qtyMilli)} $unit'
          : _CartLine._compactQty(line.qtyMilli);
      printItems.add(
        ReceiptLineItem(
          name: itemName,
          qty: qtyLabel,
          rate: SalesService.money(unitPrice),
          amount: SalesService.money(lineTotal),
        ),
      );
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saleId = await widget.service.saveBill(
        lines: [
          for (final l in _lines)
            SalesLineInput(
              itemId: l.itemId,
              qtyMilli: l.qtyMilli,
              discountPaise: l.discountPaise,
              unitPricePaise: _unitPrice(l),
              priceCustomerId: effectiveCustomerId,
              rememberCustomerPrice: l.rememberCustomerPrice,
              customerPriceVersion: l.rememberCustomerPrice
                  ? l.customerPriceVersion
                  : (_customerPrices[l.itemId]?.version ?? 0),
            ),
        ],
        post: post,
        payments: payments,
        draftSaleId: widget.draftSaleId,
        customerId: effectiveCustomerId,
      );
      // Mark source Quotation / Proforma CONVERTED only after bill is actually posted!
      if (post && widget.initialQuotation != null) {
        final quoteUid = '${widget.initialQuotation!['record_uid'] ?? ''}'.trim();
        if (quoteUid.isNotEmpty) {
          await widget.service.updateQuotationState(
            recordUid: quoteUid,
            nextState: 'CONVERTED',
          );
        }
      }

      // Auto-print posted Cash / UPI / Credit bill when toggle is ON,
      // plus per-category counter slips for items with Auto-Print Slip ON.
      BillPrintOutcome? printOutcome;
      BillCategorySlipOutcome? slipOutcome;
      if (post) {
        var billCode = SalesService.shortBillCode({
          'sale_id': saleId,
          'status': 'POSTED',
        });
        var savedTimestampMs = DateTime.now().millisecondsSinceEpoch;
        var savedSubPaise = subtotalPaise;
        var savedDiscPaise = discountPaise;
        var savedTaxPaise = 0;
        var savedTotalPaise = total;
        try {
          final db = await widget.service.database.open();
          final rows = await db.query(
            'pos_sales',
            columns: [
              'sale_id',
              'sale_no',
              'status',
              'sub_total_paise',
              'discount_paise',
              'tax_paise',
              'total_paise',
              'posted_at_ms',
            ],
            where: 'sale_id=?',
            whereArgs: [saleId],
            limit: 1,
          );
          if (rows.isNotEmpty) {
            final row = rows.single;
            billCode = SalesService.shortBillCode(row);
            savedSubPaise = SalesService.integer(row['sub_total_paise']);
            savedDiscPaise = SalesService.integer(row['discount_paise']);
            savedTaxPaise = SalesService.integer(row['tax_paise']);
            savedTotalPaise = SalesService.integer(row['total_paise']);
            final postedMs = SalesService.integer(row['posted_at_ms']);
            if (postedMs > 0) savedTimestampMs = postedMs;
          }
        } catch (_) {}

        final savedLines = await widget.service.billLines(saleId);
        final slipItems = <BillSlipItem>[];
        if (savedLines.isNotEmpty) {
          printItems.clear();
          final itemIds = savedLines
              .map((r) => SalesService.integer(r['item_id']))
              .where((id) => id > 0)
              .toSet()
              .toList();
          final uidByItemId = <int, String>{};
          if (itemIds.isNotEmpty) {
            try {
              final db = await widget.service.database.open();
              final placeholders = List.filled(itemIds.length, '?').join(',');
              final itemRows = await db.rawQuery(
                'SELECT item_id, item_uid FROM mst_items WHERE item_id IN ($placeholders)',
                itemIds,
              );
              for (final ir in itemRows) {
                uidByItemId[SalesService.integer(ir['item_id'])] =
                    '${ir['item_uid'] ?? ''}';
              }
            } catch (_) {}
          }
          for (final row in savedLines) {
            final itemId = SalesService.integer(row['item_id']);
            final qtyText = SalesService.qty(SalesService.integer(row['qty_milli']));
            final unitP = SalesService.integer(row['unit_price_paise']);
            final lineP = SalesService.integer(row['line_total_paise']);
            printItems.add(
              ReceiptLineItem(
                name: row['item_name_snapshot'] as String,
                regionalNamesSnapshot:
                    row['regional_names_snapshot_json'] as String?,
                qty: qtyText,
                rate: SalesService.money(unitP),
                amount: SalesService.money(lineP),
              ),
            );
            final itemUid = uidByItemId[itemId] ?? '';
            if (itemUid.isNotEmpty) {
              slipItems.add(
                BillSlipItem(
                  itemUid: itemUid,
                  name: row['item_name_snapshot'] as String,
                  regionalNamesSnapshot:
                      row['regional_names_snapshot_json'] as String?,
                  qty: qtyText,
                  ratePaise: unitP,
                  amountPaise: lineP,
                ),
              );
            }
          }
        }

        final modeLabel = switch (mode) {
          'CASH' => 'CASH',
          'UPI' => 'UPI',
          'CREDIT' => 'CREDIT',
          _ => mode,
        };
        final customerName =
            (effectiveCustomerName ?? _customers[effectiveCustomerId] ?? '')
                .trim();

        if (_printerSettings.autoPrintOnSave) {
          printOutcome = await BillPrinterConfig.printBill(
            database: widget.service.database,
            fallbackBranchName: widget.snapshot.policy.branchName,
            fallbackBranchCode: widget.snapshot.policy.branchCode,
            request: BillPrintRequest(
              billCode: billCode,
              paymentModeLabel: modeLabel,
              timestampMs: savedTimestampMs,
              items: printItems,
              subtotalPaise: savedSubPaise,
              discountPaise: savedDiscPaise,
              taxPaise: savedTaxPaise,
              totalPaise: savedTotalPaise,
              customerName: customerName.isEmpty ? null : customerName,
            ),
            authorize: () async {},
          );
        }

        slipOutcome = await BillPrinterConfig.printCategorySlips(
          database: widget.service.database,
          billCode: billCode,
          paymentModeLabel: modeLabel,
          timestampMs: savedTimestampMs,
          items: slipItems,
          customerName: customerName.isEmpty ? null : customerName,
          fallbackBranchName: widget.snapshot.policy.branchName,
          fallbackBranchCode: widget.snapshot.policy.branchCode,
          authorize: () async {},
        );
      }

      if (!mounted) return;
      final customerLabel =
          (effectiveCustomerName ?? _customers[effectiveCustomerId] ?? '')
              .trim();
      final baseSummary = switch (mode) {
        'HOLD' => 'Bill #$saleId put on hold.',
        'CASH' => 'Cash bill #$saleId posted (${SalesService.money(total)}).',
        'UPI' =>
          'UPI bill #$saleId posted (${SalesService.money(total)} · pending verification).',
        _ =>
          'Credit bill #$saleId posted${customerLabel.isEmpty ? '' : ' to $customerLabel'} (${SalesService.money(total)}).',
      };
      final parts = <String>[baseSummary];
      if (printOutcome != null) {
        parts.add(
          printOutcome.submitted
              ? 'Printed to ${printOutcome.printerName}.'
              : 'Print failed: ${printOutcome.error ?? 'cancelled'}.',
        );
      }
      if (slipOutcome != null &&
          (slipOutcome.slipsPrinted > 0 || slipOutcome.error != null)) {
        parts.add(
          slipOutcome.error != null
              ? 'Counter slip failed: ${slipOutcome.error}.'
              : '${slipOutcome.slipsPrinted} counter slip(s): ${slipOutcome.categories.join(', ')}.',
        );
      }
      final summary = parts.join(' ');
      if (widget.draftSaleId == null) {
        setState(_resetCartInPlace);
      }
      _showStatusBanner(summary);
      if (createdCustomerDuringCheckout) {
        AppDataProvider.shared.notifyCatalogChanged();
      }
      widget.onSaved();
    } catch (error) {
      if (mounted) {
        final msg = error is StateError ? error.message.toString() : '$error';
        setState(() => _error = msg);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editable = !_busy && !_restoring && !_customerPricingLoading;
    final quantities = <int, String>{
      for (final line in _lines) line.itemId: line.controller.text,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >= 900 &&
            constraints.maxWidth > constraints.maxHeight;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy || _restoring || _customerPricingLoading)
              const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: _BillSplitWorkspace(
                storageKey: '$_prefsPrefix.split.$_scopeKey',
                minBillHeight:
                    196 *
                    (MediaQuery.textScalerOf(context).scale(13) / 13).clamp(
                      1.0,
                      2.5,
                    ),
                bill: _buildBillPane(context, editable, wide: wide),
                products: _buildCatalogPane(context, editable, quantities),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTopWorkspaceStrip(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final totalColor = isDark ? Colors.green.shade300 : Colors.green.shade800;
    final totalBg = isDark
        ? Colors.green.shade900.withValues(alpha: 0.35)
        : const Color(0xFFE6F4EA);

    return Material(
      color: colors.secondaryContainer.withValues(alpha: 0.45),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: colors.outlineVariant, width: 1),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        height: 46,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const ValueKey('bill-summary'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: 0.7),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.shopping_bag_outlined,
                            size: 13.5,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_lines.length} Items',
                            key: const ValueKey('bill-summary-items'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              '\u00b7',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Text(
                            '$_totalQuantityFormatted Qty',
                            key: const ValueKey('bill-summary-qty'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.draftSaleId != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Held #${widget.draftSaleId}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      if (widget.onResetDraft != null)
                        IconButton(
                          tooltip: 'Clear resumed draft and start fresh bill',
                          visualDensity: VisualDensity.compact,
                          onPressed: _busy ? null : widget.onResetDraft,
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('bill-printer-config'),
              tooltip: _printerSettings.autoPrintOnSave
                  ? 'Auto-print ON · ${_printerSettings.activePrinterSummary}'
                  : 'Bill printer setup (Auto-print OFF)',
              visualDensity: VisualDensity.compact,
              onPressed: _busy ? null : _openBillPrinterConfig,
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    _printerSettings.autoPrintOnSave
                        ? Icons.print
                        : Icons.print_outlined,
                    color: _printerSettings.autoPrintOnSave ? totalColor : null,
                    size: 20,
                  ),
                  if (_printerSettings.autoPrintOnSave)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: totalColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('bill-voice-input'),
              tooltip: _listeningSpeech ? 'Stop voice input' : 'Voice to text',
              visualDensity: VisualDensity.compact,
              onPressed: _busy ? null : _toggleVoiceInput,
              icon: Icon(
                _listeningSpeech ? Icons.mic : Icons.mic_none,
                color: _listeningSpeech ? Colors.redAccent : null,
                size: 20,
              ),
            ),
            IconButton(
              key: const ValueKey('bill-camera-input'),
              tooltip: 'Scan barcode / QR',
              visualDensity: VisualDensity.compact,
              onPressed: _busy ? null : () => _scanBarcode(),
              icon: const Icon(Icons.qr_code_scanner, size: 20),
            ),
            if (widget.onToggleFullscreen != null)
              IconButton(
                key: const ValueKey('bill-fullscreen-toggle'),
                tooltip: widget.isFullscreen
                    ? 'Exit full screen'
                    : 'Full screen workspace',
                visualDensity: VisualDensity.compact,
                onPressed: widget.onToggleFullscreen,
                icon: Icon(
                  widget.isFullscreen
                      ? Icons.fullscreen_exit
                      : Icons.fullscreen,
                  size: 21,
                ),
              ),
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: totalBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: totalColor.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _totalFormatted,
                key: const ValueKey('bill-summary-total'),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: totalColor,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBillPane(
    BuildContext context,
    bool editable, {
    required bool wide,
  }) {
    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        colorScheme: baseTheme.colorScheme.copyWith(
          brightness: Brightness.light,
          surface: Colors.white,
          onSurface: const Color(0xFF202124),
          onSurfaceVariant: const Color(0xFF454545),
          surfaceContainerLow: Colors.white,
          secondaryContainer: Colors.white,
          outline: const Color(0xFF777777),
          outlineVariant: const Color(0xFFDDDDDD),
        ),
        textTheme: baseTheme.textTheme.apply(
          bodyColor: const Color(0xFF202124),
          displayColor: const Color(0xFF202124),
        ),
      ),
      child: Builder(
        builder: (lightCtx) => ColoredBox(
          color: Colors.white,
          child: Column(
            children: [
              // Keep the top summary strip in the outer app theme right above the bill table.
              Theme(
                data: baseTheme,
                child: Builder(builder: _buildTopWorkspaceStrip),
              ),
              if (_error != null)
                _BillNoticeBanner(
                  message: _error!,
                  onDismiss: () => setState(() => _error = null),
                ),
              Expanded(
                child: _ResizableBillTable(
                  storageKey: '$_prefsPrefix.columns.$_scopeKey',
                  rows: [
                    for (final line in _lines)
                      _buildBillRowCells(lightCtx, line, editable),
                  ],
                ),
              ),
              if (_statusBanner != null)
                _StatusSuccessBanner(
                  message: _statusBanner!,
                  onDismiss: () => setState(() => _statusBanner = null),
                ),
              _BillActionsBar(
                wide: wide,
                customerControl: _BillCustomerDropdown(
                  customers: _customers,
                  value: _customerId,
                  selectedLabel: _customerName,
                  enabled: editable,
                  expandedWidth: wide,
                  onSelect: (id) =>
                      unawaited(_selectCustomer(id, _customers[id])),
                  onClear: () => unawaited(_selectCustomer(null, null)),
                  onBrowse: _browseCustomers,
                  onNew: _createNewCustomer,
                ),
                actionButtons: [
                  OutlinedButton(
                    key: const ValueKey('bill-hold'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: editable
                          ? const Color(0xFF1A56DB)
                          : const Color(0xFF9E9E9E),
                      side: BorderSide(
                        color: editable
                            ? const Color(0xFF1A56DB).withValues(alpha: 0.45)
                            : const Color(0xFFD0D0D0),
                      ),
                    ),
                    onPressed: editable &&
                            widget.snapshot.policy.can(
                              SalesFunctionKeys.billingHold,
                            )
                        ? () => _submitCheckout('HOLD')
                        : null,
                    child: const Text('Hold'),
                  ),
                  FilledButton(
                    key: const ValueKey('bill-cash'),
                    style: _SalesPaymentStyle.button(_SalesPaymentStyle.cash),
                    onPressed: editable &&
                            widget.snapshot.policy.can(
                              SalesFunctionKeys.billingCheckoutCash,
                            )
                        ? () => _submitCheckout('CASH')
                        : null,
                    child: const Text('Cash'),
                  ),
                  FilledButton(
                    key: const ValueKey('bill-upi'),
                    style: _SalesPaymentStyle.button(_SalesPaymentStyle.upi),
                    onPressed: editable &&
                            widget.snapshot.policy.can(
                              SalesFunctionKeys.paymentsRecordPendingNonCash,
                            )
                        ? () => _submitCheckout('UPI')
                        : null,
                    child: const Text('UPI'),
                  ),
                  FilledButton(
                    key: const ValueKey('bill-credit'),
                    style: _SalesPaymentStyle.button(_SalesPaymentStyle.credit),
                    onPressed: editable &&
                            widget.snapshot.policy.can(
                              SalesFunctionKeys.billingCreateCreditBill,
                            )
                        ? () => _submitCheckout('CREDIT')
                        : null,
                    child: const Text('Credit'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildBillRowCells(
    BuildContext context,
    _CartLine line,
    bool editable,
  ) {
    final product = _byId[line.itemId];
    final name = product?.name ?? 'Item #${line.itemId}';
    final unit = product?.unit ?? 'PCS';
    final unitPrice = _unitPrice(line);
    final lineTotal = line.invalidInput
        ? null
        : SalesService.lineBase(line.qtyMilli, unitPrice) -
              (line.discountPaise < SalesService.lineBase(line.qtyMilli, unitPrice)
                  ? line.discountPaise
                  : SalesService.lineBase(line.qtyMilli, unitPrice));

    return [
      Row(
        children: [
          Expanded(
            child: Text(
              '$name ($unit)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Remove $name',
            style: const ButtonStyle(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            padding: EdgeInsets.zero,
            onPressed: editable ? () => _removeLine(line) : null,
            icon: const Icon(Icons.remove_circle_outline, size: 18),
          ),
        ],
      ),
      _BillQtyCellInput(
        id: 'quantity-${line.itemId}',
        label: 'Quantity ($unit)',
        controller: line.controller,
        enabled: editable,
        hasError: line.invalidInput,
        onChanged: (val) => setState(() => line.parseFromText(val)),
      ),
      InkWell(
        key: ValueKey('bill-unit-price-${line.itemId}'),
        onLongPress: editable ? () => _editCustomerPrice(line) : null,
        child: Text(
          _plainPrice(unitPrice),
          textAlign: TextAlign.right,
          maxLines: 1,
          overflow: TextOverflow.clip,
        ),
      ),
      Text(
        lineTotal == null ? '-' : _plainPrice(lineTotal),
        textAlign: TextAlign.right,
        maxLines: 1,
        overflow: TextOverflow.clip,
      ),
    ];
  }

  Widget _buildCatalogPane(
    BuildContext context,
    bool editable,
    Map<int, String> quantities,
  ) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final factor = _formFactorForWidth(screenWidth);
    final allowedCols = _columnOptionsForFactor(factor);
    final activeCols = _activeGridColumns(screenWidth);

    final selectedCategory = _categories
        .where((c) => c.key == _selectedCategoryKey)
        .firstOrNull;
    final currentView = _tab == 'quick'
        ? 'quick'
        : 'products:${selectedCategory?.key ?? 'all'}';
    final sourceRows = _tab == 'quick'
        ? _effectiveQuickProducts
        : selectedCategory != null && _tab == 'products'
        ? selectedCategory.products
        : _allProducts;
    final orderedRows = _ordered(currentView, sourceRows);

    return Column(
      children: [
        _buildFrozenCatalogTabs(
          context,
          factor: factor,
          allowedCols: allowedCols,
          activeCols: activeCols,
        ),
        if (_quickSelection != null) _buildQuickSelectionBar(context),
        Expanded(
          child: _tab == 'add'
              ? _buildAddCatalogTab(context, editable, quantities)
              : LayoutBuilder(
                  builder: (context, box) => Column(
                    children: [
                      if (_tab == 'search') _buildSearchBar(context),
                      Expanded(
                        child: CustomScrollView(
                          key: PageStorageKey<String>('pos-bill-picker-$_tab'),
                          controller: _pickerScroll,
                          slivers: [
                            if (_tab == 'products')
                              SliverToBoxAdapter(
                                child: _buildCategoryStrip(
                                  context,
                                  quantities.keys.toSet(),
                                ),
                              ),
                            if (_tab == 'search')
                              ..._buildSearchSlivers(
                                context,
                                box.maxWidth,
                                activeCols,
                                editable,
                                quantities,
                              )
                            else
                              ..._buildProductGridSlivers(
                                context,
                                orderedRows,
                                box.maxWidth,
                                columns: activeCols,
                                view: currentView,
                                editable: editable,
                                quantities: quantities,
                              ),
                            if (orderedRows.isEmpty && _tab != 'search')
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(
                                    _allProducts.isEmpty
                                        ? 'No active products in local POS SQLite yet. Add products in Inventory first.'
                                        : _tab == 'quick'
                                        ? 'No Quick Access products pinned yet. Tap "Add product" below.'
                                        : 'No products in this category.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            if (_tab == 'quick' && _allProducts.isNotEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: OutlinedButton.icon(
                                    key: const ValueKey('quick-add-products'),
                                    onPressed: _startQuickSelection,
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add product'),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildFrozenCatalogTabs(
    BuildContext context, {
    required String factor,
    required List<int> allowedCols,
    required int activeCols,
  }) {
    final colors = Theme.of(context).colorScheme;
    final factorLabel = switch (factor) {
      'mobile' => 'Mobile (max 4)',
      'tablet' => 'Tablet (max 6)',
      _ => 'Desktop (max 8)',
    };

    return Material(
      color: colors.secondaryContainer.withValues(alpha: 0.45),
      child: Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, size) {
                  const definitions = <(String, String)>[
                    ('quick', 'Quick Access'),
                    ('products', 'Products'),
                    ('search', 'Search'),
                    ('add', 'Add'),
                  ];
                  final style =
                      (Theme.of(context).textTheme.labelLarge ??
                              const TextStyle())
                          .copyWith(
                            fontSize: factor == 'mobile' ? 13 : 14,
                            fontWeight: FontWeight.w500,
                            height: 1.2,
                          );
                  final widths = <double>[
                    for (final tab in definitions)
                      () {
                        final painter = TextPainter(
                          text: TextSpan(text: tab.$2, style: style),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                        )..layout();
                        final w = (painter.width + 10).clamp(
                          36.0,
                          double.infinity,
                        );
                        painter.dispose();
                        return w;
                      }(),
                  ];
                  final extra =
                      (size.maxWidth - widths.fold<double>(0, (a, b) => a + b))
                          .clamp(0.0, double.infinity) /
                      (definitions.length - 1);
                  var offset = 0.0;
                  for (var i = 0; i < definitions.length; i++) {
                    _tabOffsets[definitions[i].$1] = offset;
                    offset += widths[i] + extra;
                  }

                  Widget tabButton((String, String) tab) {
                    final active = _tab == tab.$1;
                    final disabled =
                        _quickSelection != null &&
                        !{'products', 'search'}.contains(tab.$1);
                    return TextButton(
                      key: ValueKey('picker-tab-${tab.$1}'),
                      onPressed: disabled
                          ? null
                          : () {
                              setState(() => _tab = tab.$1);
                              _revealTab();
                            },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(36, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        alignment: tab.$1 == 'quick'
                            ? Alignment.centerLeft
                            : tab.$1 == 'add'
                            ? Alignment.centerRight
                            : Alignment.center,
                        textStyle: style,
                        foregroundColor: active
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      child: Container(
                        padding: const EdgeInsets.only(bottom: 3),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              width: 2.2,
                              color: active
                                  ? colors.primary
                                  : Colors.transparent,
                            ),
                          ),
                        ),
                        child: Text(tab.$2, maxLines: 1, softWrap: false),
                      ),
                    );
                  }

                  return SingleChildScrollView(
                    controller: _tabsScroll,
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: size.maxWidth),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < definitions.length; i++)
                            SizedBox(
                              width: widths[i],
                              child: tabButton(definitions[i]),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            PopupMenuButton<int>(
              key: const ValueKey('picker-grid-columns'),
              tooltip: 'Product grid columns ($activeCols)',
              enabled: _tab != 'add',
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onSelected: (cols) => _selectGridColumns(factor, cols),
              icon: const Icon(Icons.grid_view_rounded, size: 20),
              itemBuilder: (context) => [
                PopupMenuItem<int>(
                  enabled: false,
                  height: 32,
                  child: Text(
                    'Columns · $factorLabel',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ),
                const PopupMenuDivider(height: 6),
                for (final col in allowedCols)
                  PopupMenuItem<int>(
                    key: ValueKey('picker-grid-col-$col'),
                    value: col,
                    child: Row(
                      children: [
                        Icon(
                          !_compact && activeCols == col
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          size: 18,
                          color: !_compact && activeCols == col
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          col == 1 ? '1 Column' : '$col Columns',
                          style: TextStyle(
                            fontWeight: !_compact && activeCols == col
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            IconButton(
              key: const ValueKey('picker-result-density'),
              tooltip: _compact
                  ? 'Expand product results'
                  : 'Compact product results',
              visualDensity: VisualDensity.compact,
              onPressed: _tab == 'add'
                  ? null
                  : () {
                      setState(() => _compact = !_compact);
                      if (_pickerScroll.hasClients) _pickerScroll.jumpTo(0);
                      unawaited(_saveCatalogPreferences());
                    },
              icon: Icon(_compact ? Icons.unfold_more : Icons.unfold_less),
            ),
          ],
        ),
      ),
    );
  }

  void _revealTab() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_tabsScroll.hasClients) return;
    final target = (_tabOffsets[_tab] ?? 0).clamp(
      0.0,
      _tabsScroll.position.maxScrollExtent,
    );
    _tabsScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
    );
  });

  void _startQuickSelection() {
    setState(() {
      _quickSelection = _effectiveQuickProducts.map((p) => p.id).toSet();
      _tab = 'products';
      _selectedCategoryKey = null;
    });
    _revealTab();
  }

  Widget _buildQuickSelectionBar(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${_quickSelection!.length} selected for Quick Access',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            key: const ValueKey('quick-selection-cancel'),
            tooltip: 'Cancel Quick Access selection',
            onPressed: () {
              setState(() {
                _quickSelection = null;
                _tab = 'quick';
              });
              _revealTab();
            },
            icon: const Icon(Icons.close),
          ),
          TextButton.icon(
            key: const ValueKey('quick-selection-done'),
            onPressed: () {
              final next = _quickSelection!.toList();
              setState(() {
                _quickCustomized = true;
                _quickIds = next;
                _quickSelection = null;
                _tab = 'quick';
              });
              _revealTab();
              unawaited(_saveCatalogPreferences());
            },
            icon: const Icon(Icons.done),
            label: const Text('Done'),
          ),
        ],
      ),
    ),
  );

  Widget _buildSearchBar(BuildContext context) => Padding(
    padding: const EdgeInsets.all(6),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('bill-picker-search'),
            controller: _pickerSearch,
            maxLength: 80,
            decoration: InputDecoration(
              hintText: 'Search product name, code, or barcode',
              labelText: 'Product search',
              counterText: '',
              isDense: true,
              suffixIcon: _pickerSearch.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _pickerSearch.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.clear, size: 18),
                    ),
            ),
            onChanged: (text) {
              _searchDebounce?.cancel();
              _searchDebounce = Timer(const Duration(milliseconds: 90), () {
                if (!mounted) return;
                setState(() => _query = text);
                if (_pickerScroll.hasClients) _pickerScroll.jumpTo(0);
              });
            },
            onSubmitted: (text) {
              _searchDebounce?.cancel();
              setState(() => _query = text);
            },
          ),
        ),
        IconButton(
          key: const ValueKey('picker-search-camera'),
          tooltip: 'Scan barcode / QR',
          onPressed: () => _scanBarcode(),
          icon: const Icon(Icons.qr_code_scanner),
        ),
        IconButton(
          tooltip: 'Search products',
          onPressed: () => setState(() => _query = _pickerSearch.text),
          icon: const Icon(Icons.search),
        ),
      ],
    ),
  );

  Widget _buildCategoryStrip(BuildContext context, Set<int> cartItemIds) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final markedCategories = <String>{
      for (final itemId in cartItemIds)
        if (_byId[itemId] case final p?) p.categoryKey,
    };

    return SizedBox(
      height: 112 + (scale - 1) * 36,
      child: ListView.builder(
        controller: _categoryScroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(6),
        itemCount: _categories.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildCategoryCard(
              context,
              key: 'all',
              name: 'All',
              uid: null,
              marked: cartItemIds.isNotEmpty,
              selected: _selectedCategoryKey == null,
              onTap: () => setState(() => _selectedCategoryKey = null),
            );
          }
          final cat = _categories[index - 1];
          final card = _buildCategoryCard(
            context,
            key: cat.key,
            name: cat.name,
            uid: cat.uid,
            marked: markedCategories.contains(cat.key),
            selected: _selectedCategoryKey == cat.key,
            onTap: () => setState(() => _selectedCategoryKey = cat.key),
          );
          return DragTarget<String>(
            onWillAcceptWithDetails: (d) => d.data != cat.key,
            onAcceptWithDetails: (d) => _moveCategory(d.data, cat.key),
            builder: (_, _, _) => LongPressDraggable<String>(
              data: cat.key,
              feedback: _dragFeedbackChip(context, cat.name),
              childWhenDragging: Opacity(opacity: 0.35, child: card),
              child: card,
            ),
          );
        },
      ),
    );
  }

  Widget _buildCategoryCard(
    BuildContext context, {
    required String key,
    required String name,
    required String? uid,
    required bool marked,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: SizedBox(
        width: 112,
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: InkWell(
            key: ValueKey('picker-category-$key'),
            onTap: onTap,
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: key == 'all'
                          ? ColoredBox(
                              color: const Color(0xFFE4E6EB),
                              child: const Icon(
                                Icons.category_outlined,
                                size: 34,
                                color: Color(0xFF172B4D),
                              ),
                            )
                          : _FullBleedEntityPhoto(
                              entityKind: 'category',
                              entityUid: uid ?? '',
                              label: name,
                              fallbackIcon: Icons.folder_copy_rounded,
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(5),
                      child: Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                if (marked)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      key: ValueKey('picker-category-mark-$key'),
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSearchSlivers(
    BuildContext context,
    double width,
    int activeCols,
    bool editable,
    Map<int, String> quantities,
  ) {
    final words = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    bool matches(_CatalogProduct p) {
      if (words.isEmpty) return true;
      final hay =
          '${p.name} ${p.code} ${p.barcode ?? ''} ${p.categoryName}'
              .toLowerCase();
      return words.every(hay.contains);
    }

    final markedCategories = <String>{
      for (final id in quantities.keys)
        if (_byId[id] case final p?) p.categoryKey,
    };

    final slivers = <Widget>[];
    var totalMatched = 0;
    for (final category in _categories) {
      final matched = category.products.where(matches).toList();
      if (matched.isEmpty) continue;
      totalMatched += matched.length;
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    category.name,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (markedCategories.contains(category.key))
                  const Icon(Icons.circle, color: Colors.redAccent, size: 10),
              ],
            ),
          ),
        ),
      );
      final ordered = _ordered('products:${category.key}', matched);
      slivers.addAll(
        _buildProductGridSlivers(
          context,
          ordered,
          width,
          columns: activeCols,
          view: 'products:${category.key}',
          editable: editable,
          quantities: quantities,
        ),
      );
    }
    if (totalMatched == 0) {
      slivers.add(
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text('No matching products'),
          ),
        ),
      );
    }
    return slivers;
  }

  List<Widget> _buildProductGridSlivers(
    BuildContext context,
    List<_CatalogProduct> rows,
    double width, {
    required int columns,
    required String view,
    required bool editable,
    required Map<int, String> quantities,
  }) {
    if (rows.isEmpty) return const <Widget>[];
    if (_compact) {
      return [
        SliverPadding(
          padding: const EdgeInsets.all(8),
          sliver: SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _buildReorderableProductTile(
                context,
                rows[i],
                rows,
                view,
                editable: editable,
                quantities: quantities,
                compact: true,
                denseCard: false,
              ),
            ),
          ),
        ),
      ];
    }

    final safeCols = columns.clamp(1, 8);
    final tileWidth = ((width - 16 - (safeCols - 1) * 8) / safeCols).clamp(
      64.0,
      600.0,
    );
    final denseCard = tileWidth < 130;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final imageHeight = (tileWidth * 0.78).clamp(68.0, 170.0);
    final footerHeight = (denseCard ? 58.0 : 68.0) * scale + 18;
    final mainExtent = imageHeight + footerHeight;

    return [
      SliverPadding(
        padding: const EdgeInsets.all(8),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: safeCols,
            mainAxisExtent: mainExtent,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: rows.length,
          itemBuilder: (_, i) => _buildReorderableProductTile(
            context,
            rows[i],
            rows,
            view,
            editable: editable,
            quantities: quantities,
            compact: false,
            denseCard: denseCard,
          ),
        ),
      ),
    ];
  }

  Widget _buildReorderableProductTile(
    BuildContext context,
    _CatalogProduct product,
    List<_CatalogProduct> rows,
    String view, {
    required bool editable,
    required Map<int, String> quantities,
    required bool compact,
    required bool denseCard,
  }) {
    final inQuickSelect = _quickSelection != null;
    final isQuickSelected = _quickSelection?.contains(product.id);
    final tile = _PosBillProductTile(
      key: ValueKey('picker-tile-${product.id}'),
      product: product,
      quantity: inQuickSelect ? null : quantities[product.id],
      compact: compact,
      denseCard: denseCard,
      selectedForQuickAccess: isQuickSelected,
      onAdd: inQuickSelect
          ? () => setState(() {
              if (!_quickSelection!.remove(product.id)) {
                _quickSelection!.add(product.id);
              }
            })
          : editable
          ? () => _addProduct(product)
          : null,
      onDecrease: !inQuickSelect && editable && quantities.containsKey(product.id)
          ? () => _decreaseProduct(product.id)
          : null,
    );

    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => d.data != product.id,
      onAcceptWithDetails: (d) => _moveProduct(view, d.data, product.id, rows),
      builder: (_, _, _) => LongPressDraggable<int>(
        key: ValueKey('picker-drag-${product.id}'),
        data: product.id,
        feedback: _dragFeedbackChip(context, product.name),
        childWhenDragging: Opacity(opacity: 0.35, child: tile),
        child: tile,
      ),
    );
  }

  Widget _dragFeedbackChip(BuildContext context, String label) => Material(
    elevation: 6,
    borderRadius: BorderRadius.circular(8),
    color: Theme.of(context).colorScheme.inverseSurface,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onInverseSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );

  Widget _buildAddCatalogTab(
    BuildContext context,
    bool editable,
    Map<int, String> quantities,
  ) {
    final q = _addTabSearch.text.trim().toLowerCase();
    final filtered = _allProducts.where((p) {
      if (q.isEmpty) return true;
      return '${p.name} ${p.code} ${p.categoryName} ${p.barcode ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();

    return Column(
      children: [
        const _BillInfoBanner(
          message:
              'Local POS SQLite branch catalog. Toggle branch availability, update selling price, or tap + to add directly to this bill.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: TextField(
            controller: _addTabSearch,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search),
              hintText: 'Filter branch products...',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No matching catalog products.'))
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final item = filtered[i];
                    final inCartQty = quantities[item.id];
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: EntityImageAvatar(
                        entityKind: 'product',
                        entityUid: item.uid,
                        label: '${item.name} ${item.categoryName}',
                        size: 38,
                        inactive: !item.available,
                      ),
                      title: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${item.categoryName} · ${SalesService.money(item.pricePaise)}'
                        '${item.itemType == 'PRODUCT' ? ' · Stock ${SalesService.qty(item.stockMilli)} ${item.unit}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch.adaptive(
                            value: item.available,
                            onChanged: editable
                                ? (val) => _toggleBranchAvailability(item, val)
                                : null,
                          ),
                          IconButton(
                            tooltip: 'Edit branch selling price',
                            icon: const Icon(Icons.edit_outlined, size: 19),
                            onPressed: editable
                                ? () => _editBranchSellingPrice(item)
                                : null,
                          ),
                          IconButton(
                            tooltip: 'Add to bill',
                            icon: Badge(
                              isLabelVisible: inCartQty != null,
                              label: Text(inCartQty ?? ''),
                              child: const Icon(Icons.add_circle_outline),
                            ),
                            onPressed: editable && item.available
                                ? () => _addProduct(item)
                                : null,
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _toggleBranchAvailability(
    _CatalogProduct item,
    bool nextAvailable,
  ) async {
    try {
      final inv = InventoryService(
        widget.service.database,
        controller: widget.service.controller,
      );
      await inv.saveBranchPricing(
        itemId: item.id,
        sellingPricePaise: item.pricePaise,
        isAvailable: nextAvailable,
      );
      AppDataProvider.shared.notifyCatalogChanged();
    } catch (error) {
      _notice('Could not update availability: $error');
    }
  }

  Future<void> _editBranchSellingPrice(_CatalogProduct item) async {
    final paise = await showDialog<int>(
      context: context,
      builder: (_) => _BranchPriceDialog(
        itemName: item.name,
        initialPriceText: _plainPrice(item.pricePaise),
      ),
    );
    if (paise == null || !mounted) return;
    try {
      final inv = InventoryService(
        widget.service.database,
        controller: widget.service.controller,
      );
      await inv.saveBranchPricing(
        itemId: item.id,
        sellingPricePaise: paise,
        isAvailable: true,
      );
      AppDataProvider.shared.notifyCatalogChanged();
    } catch (error) {
      _notice('Could not update price: $error');
    }
  }
}

class _BranchPriceDialog extends StatefulWidget {
  const _BranchPriceDialog({
    required this.itemName,
    required this.initialPriceText,
  });

  final String itemName;
  final String initialPriceText;

  @override
  State<_BranchPriceDialog> createState() => _BranchPriceDialogState();
}

class _BranchPriceDialogState extends State<_BranchPriceDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialPriceText,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final paise = SalesService.parsePaise(_controller.text);
      Navigator.pop(context, paise);
    } catch (e) {
      setState(() {
        _error = e is FormatException
            ? e.message
            : 'Enter a valid rupee price (up to 2 decimals).';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Branch price · ${widget.itemName}'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: 'Selling price (\u20b9)',
        border: const OutlineInputBorder(),
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}

// =============================================================================
// 30% to 70% Draggable Split Workspace
// =============================================================================

class _BillSplitWorkspace extends StatefulWidget {
  const _BillSplitWorkspace({
    required this.bill,
    required this.products,
    required this.storageKey,
    this.minBillHeight = 140,
  });

  final Widget bill;
  final Widget products;
  final String storageKey;
  final double minBillHeight;

  @override
  State<_BillSplitWorkspace> createState() => _BillSplitWorkspaceState();
}

class _BillSplitWorkspaceState extends State<_BillSplitWorkspace> {
  static const double _minShare = 0.30;
  static const double _maxShare = 0.70;
  static const double _dividerSize = 10.0;

  double _portrait = 0.36;
  double _landscape = 0.38;
  double _dragStart = 0.36;
  double _dragOffset = 0.0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _BillSplitWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storageKey != widget.storageKey) {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final raw = await _readPrefString(widget.storageKey);
      if (!mounted || raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        setState(() {
          final p = decoded['portrait'];
          final l = decoded['landscape'];
          if (p is num && p.isFinite) {
            _portrait = p.toDouble().clamp(_minShare, _maxShare);
          }
          if (l is num && l.isFinite) {
            _landscape = l.toDouble().clamp(_minShare, _maxShare);
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _save() => _writePrefString(
    widget.storageKey,
    jsonEncode({'portrait': _portrait, 'landscape': _landscape}),
  );

  void _resize(bool wide, double share) {
    setState(() {
      final clamped = share.clamp(_minShare, _maxShare);
      if (wide) {
        _landscape = clamped;
      } else {
        _portrait = clamped;
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide = size.maxWidth >= 900 && size.maxWidth > size.maxHeight;
      final available = (wide ? size.maxWidth : size.maxHeight) - _dividerSize;
      final minPortrait = !wide && available > 0
          ? (widget.minBillHeight / available).clamp(_minShare, _maxShare)
          : _minShare;
      final preferred = wide ? _landscape : _portrait;
      final billShare = (preferred < minPortrait ? minPortrait : preferred)
          .clamp(_minShare, _maxShare);
      final billFlex = (billShare * 1000).round();

      return Flex(
        key: const ValueKey('bill-workspace'),
        direction: wide ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            key: ValueKey(wide ? 'products-pane' : 'bill-pane'),
            flex: wide ? 1000 - billFlex : billFlex,
            child: wide ? widget.products : widget.bill,
          ),
          SizedBox(
            width: wide ? _dividerSize : null,
            height: wide ? null : _dividerSize,
            child: Semantics(
              label: 'Bill size. Drag between 30 and 70 percent',
              value: '${(billShare * 100).round()} percent',
              increasedValue:
                  '${((billShare + 0.05).clamp(_minShare, _maxShare) * 100).round()} percent',
              decreasedValue:
                  '${((billShare - 0.05).clamp(_minShare, _maxShare) * 100).round()} percent',
              onIncrease: () {
                _resize(wide, billShare + 0.05);
                unawaited(_save());
              },
              onDecrease: () {
                _resize(wide, billShare - 0.05);
                unawaited(_save());
              },
              child: MouseRegion(
                cursor: wide
                    ? SystemMouseCursors.resizeLeftRight
                    : SystemMouseCursors.resizeUpDown,
                child: GestureDetector(
                  key: const ValueKey('bill-resize-handle'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) {
                    _dragStart = billShare;
                    _dragOffset = 0;
                  },
                  onPanUpdate: (details) {
                    if (available <= 0) return;
                    final delta = wide ? -details.delta.dx : details.delta.dy;
                    _dragOffset += delta;
                    _resize(wide, _dragStart + _dragOffset / available);
                  },
                  onPanEnd: (_) => unawaited(_save()),
                  onPanCancel: () => unawaited(_save()),
                  child: DecoratedBox(
                    key: const ValueKey('bill-pane-separator'),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.10),
                          blurRadius: 3,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: wide ? 2.5 : 26,
                        height: wide ? 26 : 2.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFF454545),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            key: ValueKey(wide ? 'bill-pane' : 'products-pane'),
            flex: wide ? billFlex : 1000 - billFlex,
            child: wide ? widget.bill : widget.products,
          ),
        ],
      );
    },
  );
}

// =============================================================================
// 4-Column Resizable Bill Table
// =============================================================================

class _ResizableBillTable extends StatefulWidget {
  const _ResizableBillTable({
    required this.rows,
    required this.storageKey,
  });

  final List<List<Widget>> rows;
  final String storageKey;

  static const List<double> defaultWidths = [180.0, 88.0, 112.0, 128.0];
  static const List<double> minWidths = [96.0, 64.0, 72.0, 80.0];
  static const List<String> headings = [
    'Product',
    'Qty',
    'Unit Price',
    'Total Price',
  ];

  @override
  State<_ResizableBillTable> createState() => _ResizableBillTableState();
}

class _ResizableBillTableState extends State<_ResizableBillTable> {
  final List<double> _widths = List<double>.of(
    _ResizableBillTable.defaultWidths,
  );
  final ScrollController _rowScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _ResizableBillTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storageKey != widget.storageKey) {
      _load();
    }
    if (widget.rows.length > oldWidget.rows.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _rowScroll.hasClients) {
          _rowScroll.animateTo(
            _rowScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _rowScroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final raw = await _readPrefString(widget.storageKey);
      if (!mounted || raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw);
      if (list is List && list.length == 4 && list.every((v) => v is num)) {
        setState(() {
          for (var i = 0; i < 4; i++) {
            _widths[i] = (list[i] as num).toDouble().clamp(
              _ResizableBillTable.minWidths[i],
              640.0,
            );
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _save() =>
      _writePrefString(widget.storageKey, jsonEncode(_widths));

  double get _scale =>
      (MediaQuery.textScalerOf(context).scale(13) / 13).clamp(1.0, 3.0);

  void _resize(int col, double delta) {
    setState(() {
      _widths[col] = (_widths[col] + delta / _scale).clamp(
        _ResizableBillTable.minWidths[col],
        640.0,
      );
    });
  }

  Widget _buildRow(
    BuildContext context,
    List<Widget> cells,
    List<double> effectiveWidths, {
    bool header = false,
    Key? key,
  }) => Container(
    key: key,
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: Color(0xFFDDDDDD))),
    ),
    child: DefaultTextStyle.merge(
      style: header
          ? const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 14,
              height: 1.2,
              color: Color(0xFF202124),
            )
          : const TextStyle(
              fontSize: 15,
              height: 1.2,
              color: Color(0xFF202124),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < 4; i++)
            SizedBox(
              key: header ? ValueKey('bill-column-$i') : null,
              width: effectiveWidths[i],
              child: Stack(
                children: [
                  Padding(
                    padding: EdgeInsets.only(
                      left: 6,
                      right: header ? 18 : 6,
                      top: header ? 5 : 2,
                      bottom: header ? 5 : 2,
                    ),
                    child: ClipRect(
                      child: Align(
                        alignment: i >= 2 && !header
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: DefaultTextStyle.merge(
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          child: cells[i],
                        ),
                      ),
                    ),
                  ),
                  if (header)
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: 18,
                      child: Tooltip(
                        message:
                            'Drag to resize ${_ResizableBillTable.headings[i]} column',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            key: ValueKey('bill-resize-$i'),
                            behavior: HitTestBehavior.opaque,
                            onHorizontalDragUpdate: (d) =>
                                _resize(i, d.delta.dx),
                            onHorizontalDragEnd: (_) => unawaited(_save()),
                            onHorizontalDragCancel: () => unawaited(_save()),
                            child: const Icon(
                              Icons.drag_indicator,
                              size: 13,
                              color: Color(0xFF5F6368),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, viewport) {
      final scaled = [for (final w in _widths) w * _scale];
      final sum = scaled.fold<double>(0, (a, b) => a + b);
      if (viewport.maxWidth.isFinite && viewport.maxWidth > sum) {
        scaled[0] += viewport.maxWidth - sum;
      }
      final totalWidth = scaled.fold<double>(0, (a, b) => a + b);

      return Scrollbar(
        notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          key: const ValueKey('bill-horizontal-scroll'),
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: totalWidth,
            child: Column(
              children: [
                _buildRow(
                  context,
                  const [
                    Text('Product'),
                    Text('Qty'),
                    Text('Unit Price'),
                    Text('Total Price'),
                  ],
                  scaled,
                  header: true,
                ),
                Expanded(
                  child: widget.rows.isEmpty
                      ? const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(10),
                            child: Text(
                              'No items',
                              style: TextStyle(
                                fontSize: 15,
                                color: Color(0xFF202124),
                              ),
                            ),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('bill-row-scroll'),
                          controller: _rowScroll,
                          padding: EdgeInsets.zero,
                          itemCount: widget.rows.length,
                          itemBuilder: (ctx, i) => _buildRow(
                            ctx,
                            widget.rows[i],
                            scaled,
                            key: ValueKey('bill-row-$i'),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _BillQtyCellInput extends StatelessWidget {
  const _BillQtyCellInput({
    required this.id,
    required this.label,
    required this.controller,
    required this.enabled,
    required this.hasError,
    required this.onChanged,
  });

  final String id;
  final String label;
  final TextEditingController controller;
  final bool enabled;
  final bool hasError;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: Container(
      key: ValueKey('bill-cell-$id'),
      height: (MediaQuery.textScalerOf(context).scale(15) * 1.2 + 8).clamp(
        30.0,
        48.0,
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: hasError ? Colors.red.shade700 : const Color(0xFF777777),
          width: hasError ? 1.4 : 1.0,
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: TextField(
        key: ValueKey('bill-$id'),
        controller: controller,
        enabled: enabled,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(
          fontSize: 15,
          height: 1.2,
          color: Color(0xFF202124),
        ),
        textAlignVertical: TextAlignVertical.center,
        onChanged: onChanged,
        decoration: const InputDecoration.collapsed(hintText: ''),
      ),
    ),
  );
}

// =============================================================================
// Checkout Footer Bar & Customer Selector
// =============================================================================

class _BillActionsBar extends StatelessWidget {
  const _BillActionsBar({
    required this.customerControl,
    required this.actionButtons,
    required this.wide,
  });

  final Widget customerControl;
  final List<Widget> actionButtons;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final buttonHeight = wide ? 44.0 : 36.0;
    final barTheme = Theme.of(context).copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(52, buttonHeight),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 14 : 12,
            vertical: wide ? 8 : 4,
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: TextStyle(
            fontSize: wide ? 14.5 : 14,
            height: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: Size(52, buttonHeight),
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 14 : 10,
            vertical: wide ? 8 : 4,
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: TextStyle(
            fontSize: wide ? 14.5 : 14,
            height: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );

    return Material(
      color: Colors.white,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFE5E7EB), width: 1)),
        ),
        child: Theme(
          data: barTheme,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // On Windows/wide screens, justify-expand buttons up to 680px,
              // then cap width and center neatly when the bill pane gets wider.
              if (wide && constraints.maxWidth >= 360) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: SizedBox(
                        height: buttonHeight,
                        child: Row(
                          children: [
                            Expanded(flex: 3, child: customerControl),
                            for (final btn in actionButtons) ...[
                              const SizedBox(width: 8),
                              Expanded(flex: 2, child: btn),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                key: const ValueKey('bill-action-scroll'),
                scrollDirection: Axis.horizontal,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: buttonHeight + 4),
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.5),
                          child: customerControl,
                        ),
                        for (final child in actionButtons)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2.5,
                            ),
                            child: child,
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BillCustomerDropdown extends StatefulWidget {
  const _BillCustomerDropdown({
    required this.customers,
    required this.value,
    required this.selectedLabel,
    required this.enabled,
    required this.onSelect,
    required this.onClear,
    required this.onBrowse,
    required this.onNew,
    this.expandedWidth = false,
  });

  final Map<int, String> customers;
  final int? value;
  final String? selectedLabel;
  final bool enabled;
  final bool expandedWidth;
  final ValueChanged<int> onSelect;
  final VoidCallback onClear;
  final VoidCallback onBrowse;
  final VoidCallback onNew;

  @override
  State<_BillCustomerDropdown> createState() => _BillCustomerDropdownState();
}

class _BillCustomerDropdownState extends State<_BillCustomerDropdown> {
  final GlobalKey _anchorKey = GlobalKey();

  Future<void> _openMenu(Map<int, String> options) async {
    if (!widget.enabled) return;
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;

    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final bottomRight = box.localToGlobal(
      box.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final rect = Rect.fromPoints(topLeft, bottomRight);
    final menuHeight = (options.length * 44.0).clamp(120.0, 320.0);
    final openAbove = topLeft.dy > menuHeight + 12;
    final anchorRect = openAbove
        ? Rect.fromLTWH(rect.left, rect.top - menuHeight, rect.width, rect.height)
        : rect;

    final chosen = await showMenu<int>(
      context: context,
      color: Colors.white,
      constraints: BoxConstraints(
        minWidth: rect.width.clamp(190.0, 320.0),
        maxWidth: 320.0,
        maxHeight: 340.0,
      ),
      position: RelativeRect.fromRect(anchorRect, Offset.zero & overlay.size),
      items: [
        for (final entry in options.entries)
          PopupMenuItem<int>(
            value: entry.key,
            height: 40,
            child: Row(
              children: [
                Icon(
                  entry.key == -1
                      ? Icons.person_add_alt_1_outlined
                      : entry.key == -2
                      ? Icons.search
                      : Icons.person_outline,
                  size: 16,
                  color: const Color(0xFF454545),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    entry.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: (widget.value ?? -3) == entry.key
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: const Color(0xFF202124),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    if (chosen == null) return;
    if (chosen == -1) {
      widget.onNew();
    } else if (chosen == -2) {
      widget.onBrowse();
    } else if (chosen == -3) {
      widget.onClear();
    } else if (chosen > 0) {
      widget.onSelect(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final previewRows = <int, String>{};
    for (final entry in widget.customers.entries.take(25)) {
      previewRows[entry.key] = entry.value;
    }
    final options = <int, String>{
      -1: 'New customer...',
      -3: 'Walk in Customer',
      ...previewRows,
      if (widget.value != null && !previewRows.containsKey(widget.value))
        widget.value!: widget.selectedLabel ?? 'Customer #${widget.value}',
      -2: 'Search customer...',
    };
    final currentLabel =
        options[widget.value ?? -3] ??
        widget.selectedLabel ??
        'Walk in Customer';

    final button = InkWell(
      key: _anchorKey,
      borderRadius: BorderRadius.circular(8),
      onTap: widget.enabled ? () => _openMenu(options) : null,
      child: Container(
        key: const ValueKey('bill-customer'),
        height: widget.expandedWidth ? 44 : 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F9FA),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFD0D5DD)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.person_outline,
              size: 16,
              color: Color(0xFF475467),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                currentLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF202124),
                ),
              ),
            ),
            const Icon(
              Icons.arrow_drop_down,
              size: 20,
              color: Color(0xFF475467),
            ),
          ],
        ),
      ),
    );

    if (widget.expandedWidth) {
      return button;
    }
    return SizedBox(
      width: MediaQuery.textScalerOf(context).scale(152),
      child: button,
    );
  }
}

// =============================================================================
// Product Card Tile (Faithful KALLAH Live v01 Design + Responsive Density)
// =============================================================================

class _PosBillProductTile extends StatelessWidget {
  const _PosBillProductTile({
    super.key,
    required this.product,
    required this.onAdd,
    required this.onDecrease,
    this.quantity,
    this.compact = false,
    this.denseCard = false,
    this.selectedForQuickAccess,
  });

  final _CatalogProduct product;
  final VoidCallback? onAdd;
  final VoidCallback? onDecrease;
  final String? quantity;
  final bool compact;
  final bool denseCard;
  final bool? selectedForQuickAccess;

  String get _cleanQuantity {
    final raw = (quantity ?? '').trim();
    if (raw.isEmpty) return '1';
    try {
      final parsed = SalesService.parseQty(raw);
      return _CartLine._compactQty(parsed);
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final priceText = (product.pricePaise / 100).toStringAsFixed(2);
    final active = quantity != null || selectedForQuickAccess == true;

    final decreaseBtn = quantity == null
        ? null
        : IconButton(
            key: ValueKey('picker-minus-${product.id}'),
            tooltip: 'Decrease ${product.name}',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: denseCard ? 26 : 34,
              height: denseCard ? 26 : 34,
            ),
            onPressed: onDecrease,
            icon: Icon(
              Icons.remove_circle,
              color: Colors.redAccent,
              size: denseCard ? 22 : 28,
            ),
          );

    final nameWidget = Text(
      product.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: denseCard ? 12 : 14,
        fontWeight: FontWeight.w600,
        height: 1.18,
      ),
    );

    final priceWidget = Text(
      priceText,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: denseCard ? 12 : 14,
        color: Theme.of(context).brightness == Brightness.dark
            ? Colors.green.shade300
            : Colors.green.shade800,
      ),
    );

    return RepaintBoundary(
      child: Card(
        margin: EdgeInsets.zero,
        elevation: active ? 2 : 0.5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: active
                ? colors.primary
                : colors.outlineVariant.withValues(alpha: 0.75),
            width: active ? 1.5 : 0.8,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('picker-product-${product.id}'),
          onTap: onAdd,
          child: compact
              ? ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 62),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: _FullBleedEntityPhoto(
                              entityKind: 'product',
                              entityUid: product.uid,
                              label: '${product.name} ${product.categoryName}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              nameWidget,
                              Text(
                                product.categoryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              priceWidget,
                            ],
                          ),
                        ),
                        if (selectedForQuickAccess != null)
                          _buildQuickCheck(context)
                        else ...[
                          if (quantity != null) ...[
                            _buildQtyBadge(context),
                            const SizedBox(width: 4),
                          ],
                          ?decreaseBtn,
                        ],
                      ],
                    ),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _FullBleedEntityPhoto(
                            entityKind: 'product',
                            entityUid: product.uid,
                            label: '${product.name} ${product.categoryName}',
                          ),
                          Positioned(
                            top: 5,
                            left: 5,
                            right: 5,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: product.available
                                          ? const Color(0xFFFFD8EC)
                                          : const Color(0xFFDADCE0),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        product.available
                                            ? 'Available'
                                            : 'Not available',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: denseCard ? 9 : 10,
                                          fontWeight: FontWeight.w600,
                                          color: product.available
                                              ? const Color(0xFF5C1138)
                                              : const Color(0xFF3C4043),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (selectedForQuickAccess != null) ...[
                                  const SizedBox(width: 4),
                                  _buildQuickCheck(context),
                                ] else if (quantity != null) ...[
                                  const SizedBox(width: 4),
                                  Flexible(child: _buildQtyBadge(context)),
                                ],
                              ],
                            ),
                          ),
                          Positioned(
                            left: 5,
                            right: 5,
                            bottom: 5,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.surface.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  child: priceWidget,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        left: denseCard ? 6 : 8,
                        right: 3,
                        top: 4,
                        bottom: 5,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                nameWidget,
                                const SizedBox(height: 2),
                                Text(
                                  product.categoryName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: denseCard ? 10 : 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ?decreaseBtn,
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildQtyBadge(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('picker-quantity-${product.id}'),
      constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        _cleanQuantity,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: colors.onPrimary,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildQuickCheck(BuildContext context) => Icon(
    selectedForQuickAccess! ? Icons.check_circle : Icons.radio_button_unchecked,
    key: ValueKey('picker-quick-selection-${product.id}'),
    color: Theme.of(context).colorScheme.primary,
    size: 24,
  );
}

class _FullBleedEntityPhoto extends StatefulWidget {
  const _FullBleedEntityPhoto({
    required this.entityKind,
    required this.entityUid,
    required this.label,
    this.fallbackIcon,
  });

  final String entityKind;
  final String entityUid;
  final String label;
  final IconData? fallbackIcon;

  @override
  State<_FullBleedEntityPhoto> createState() => _FullBleedEntityPhotoState();
}

class _FullBleedEntityPhotoState extends State<_FullBleedEntityPhoto> {
  String? _resolved;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _FullBleedEntityPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entityUid != widget.entityUid ||
        oldWidget.entityKind != widget.entityKind) {
      _load();
    }
  }

  void _load() {
    final req = ++_req;
    final uid = widget.entityUid.trim();
    if (uid.isEmpty) {
      _resolved = null;
      return;
    }
    final engine = ImageProcessEngine.instance;
    if (engine.hasCached(widget.entityKind, uid)) {
      _resolved = engine.cachedPathSync(widget.entityKind, uid);
      return;
    }
    engine.resolveExisting(entityKind: widget.entityKind, entityUid: uid).then((
      res,
    ) {
      if (!mounted || req != _req) return;
      final next = res?.preferredThumbPath;
      if (next != _resolved) setState(() => _resolved = next);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: ImageProcessEngine.instance.version,
    builder: (context, ver, _) {
      final uid = widget.entityUid.trim();
      final engine = ImageProcessEngine.instance;
      final raw = uid.isNotEmpty && engine.hasCached(widget.entityKind, uid)
          ? engine.cachedPathSync(widget.entityKind, uid)
          : _resolved;
      final path = ImageProcessEngine.resolvePlatformPath(raw);
      if (path != null) {
        return Image.file(
          File(path),
          key: ValueKey('$path::$ver'),
          fit: BoxFit.cover,
          cacheWidth: ImageProcessEngine.windowsThumbSize,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _fallback(),
        );
      }
      return _fallback();
    },
  );

  Widget _fallback() => ColoredBox(
    color: const Color(0xFFE4E6EB),
    child: Center(
      child: FractionallySizedBox(
        widthFactor: 0.48,
        heightFactor: 0.48,
        child: FittedBox(
          child: Icon(
            widget.fallbackIcon ?? Icons.inventory_2_outlined,
            color: const Color(0xFF172B4D),
          ),
        ),
      ),
    ),
  );
}

// =============================================================================
// Notices & Customer Dialogs
// =============================================================================

class _BillNoticeBanner extends StatelessWidget {
  const _BillNoticeBanner({required this.message, this.onDismiss});
  final String message;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFFDECEA),
    child: InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Bill notice'),
          content: SingleChildScrollView(child: Text(message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16, color: Color(0xFFB3261E)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Color(0xFFB3261E)),
              ),
            ),
            if (onDismiss != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 24,
                  height: 24,
                ),
                onPressed: onDismiss,
                icon: const Icon(
                  Icons.close,
                  size: 16,
                  color: Color(0xFFB3261E),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _StatusSuccessBanner extends StatelessWidget {
  const _StatusSuccessBanner({required this.message, required this.onDismiss});
  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFE6F4EA),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: 16,
            color: Color(0xFF137333),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF137333),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 24),
            onPressed: onDismiss,
            icon: const Icon(Icons.close, size: 16, color: Color(0xFF137333)),
          ),
        ],
      ),
    ),
  );
}

class _BillInfoBanner extends StatelessWidget {
  const _BillInfoBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 16, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message, style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerSearchDialog extends StatefulWidget {
  const _CustomerSearchDialog({
    required this.customers,
    required this.service,
    this.forCreditCheckout = false,
  });

  final List<Map<String, Object?>> customers;
  final SalesService service;
  final bool forCreditCheckout;

  @override
  State<_CustomerSearchDialog> createState() => _CustomerSearchDialogState();
}

class _CustomerSearchDialogState extends State<_CustomerSearchDialog> {
  final TextEditingController _search = TextEditingController();
  late List<Map<String, Object?>> _rows = widget.customers;

  @override
  void initState() {
    super.initState();
    widget.service.customers().then((fresh) {
      if (mounted && fresh.isNotEmpty) setState(() => _rows = fresh);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _createAndPick() async {
    final created = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _QuickNewCustomerDialog(service: widget.service),
    );
    if (created != null && mounted) {
      Navigator.pop(context, (created.$1, created.$2, true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final filtered = _rows.where((row) {
      if (q.isEmpty) return true;
      final hay = '${row['party_name'] ?? ''} ${row['phone'] ?? ''}'
          .toLowerCase();
      return hay.contains(q);
    }).toList();

    return AlertDialog(
      title: Text(
        widget.forCreditCheckout
            ? 'Select customer for Credit bill'
            : 'Choose customer',
      ),
      content: SizedBox(
        width: 380,
        height: 370,
        child: Column(
          children: [
            if (widget.forCreditCheckout)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Pick an existing customer or create a new customer to post this Credit bill:',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(Icons.search),
                labelText: 'Search name or phone',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('No matching customers'),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _createAndPick,
                            icon: const Icon(Icons.person_add_alt_1_outlined),
                            label: const Text('New Customer'),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final r = filtered[i];
                        final id = SalesService.integer(r['party_id']);
                        final name = '${r['party_name'] ?? ''}';
                        final phone = (r['phone']?.toString() ?? '').trim();
                        return ListTile(
                          dense: true,
                          title: Text(name),
                          subtitle: phone.isEmpty ? null : Text(phone),
                          onTap: () => Navigator.pop(ctx, (id, name, false)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _createAndPick,
          icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
          label: const Text('New Customer'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _QuickNewCustomerDialog extends StatefulWidget {
  const _QuickNewCustomerDialog({required this.service});
  final SalesService service;

  @override
  State<_QuickNewCustomerDialog> createState() =>
      _QuickNewCustomerDialogState();
}

class _QuickNewCustomerDialogState extends State<_QuickNewCustomerDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cleanName = _name.text.trim();
    if (cleanName.isEmpty) {
      setState(() => _error = 'Customer name is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final custService = CustomersService(
        widget.service.database,
        controller: widget.service.controller,
      );
      final id = await custService.saveCustomer(
        name: cleanName,
        phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context, (id, cleanName));
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New customer'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextField(
          controller: _name,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Customer name *',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Phone (optional)',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving...' : 'Create & Select'),
      ),
    ],
  );
}

class _BillPrinterSetupPage extends StatefulWidget {
  const _BillPrinterSetupPage({
    required this.database,
    required this.initialSettings,
    required this.businessHeader,
    this.controller,
  });

  final AppDatabase database;
  final ControllingEngine? controller;
  final BillPrinterSettings initialSettings;
  final BillBusinessHeader businessHeader;

  @override
  State<_BillPrinterSetupPage> createState() => _BillPrinterSetupPageState();
}

class _BillPrinterSetupPageState extends State<_BillPrinterSetupPage> {
  late BillPrinterSettings _settings = widget.initialSettings;
  PrinterLayout? _selectedLayout;
  PrinterProfile? _selectedProfile;

  Future<Map<PrinterLayout, PrinterProfile>> _loadProfiles() async {
    final loaded = await BillPrinterConfig.load(database: widget.database);
    if (mounted) {
      setState(() => _settings = loaded);
    }
    return loaded.profiles;
  }

  Future<void> _saveProfile(
    PrinterLayout layout,
    PrinterProfile? profile,
  ) async {
    final updated = await BillPrinterConfig.saveProfile(
      layout,
      profile,
      database: widget.database,
    );
    // Best-effort sync to Administration device.printer.layouts if permitted.
    try {
      final admin = AdministrationService(
        widget.database,
        controller: widget.controller,
      );
      await admin.savePrinterProfile(layout, profile);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _settings = updated;
        _selectedLayout = layout;
        _selectedProfile = profile;
      });
    }
  }

  void _handleSelectionChanged(PrinterLayout layout, PrinterProfile profile) {
    _selectedLayout = layout;
    _selectedProfile = profile;
    unawaited(_persistActiveSelection(layout, profile));
  }

  Future<void> _persistActiveSelection(
    PrinterLayout layout,
    PrinterProfile profile,
  ) async {
    final nextProfiles = Map<PrinterLayout, PrinterProfile>.of(
      _settings.profiles,
    );
    if (profile.transport != PrinterTransport.systemDialog) {
      try {
        profile.validate();
        nextProfiles[layout] = profile;
      } catch (_) {}
    }
    final next = _settings.copyWith(
      activeLayout: layout,
      profiles: nextProfiles,
    );
    await BillPrinterConfig.save(next);
    if (mounted) {
      setState(() => _settings = next);
    }
  }

  Future<void> _toggleAutoPrint(bool enabled) async {
    final layout = _selectedLayout ?? _settings.activeLayout;
    final profile =
        _selectedProfile != null &&
            _selectedProfile!.transport != PrinterTransport.systemDialog
        ? _selectedProfile
        : null;
    final updated = await BillPrinterConfig.setAutoPrint(
      enabled,
      activeLayout: layout,
      activeProfile: profile,
      database: widget.database,
    );
    if (mounted) {
      setState(() => _settings = updated);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeSummary = _selectedProfile != null
        ? '${_selectedProfile!.name} · ${(_selectedLayout ?? _settings.activeLayout).title}'
        : _settings.activePrinterSummary;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_settings);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Bill Printer Setup'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(_settings),
              child: const Text('Done'),
            ),
          ],
        ),
        body: PrintTestView(
          headerTitle: 'Configure & Test Bill Printer',
          businessName: widget.businessHeader.businessName,
          branding: widget.businessHeader.branding,
          initialLayout: _settings.activeLayout,
          loadProfiles: _loadProfiles,
          saveProfile: _saveProfile,
          authorize: () async {},
          onActiveSelectionChanged: _handleSelectionChanged,
          topBanner: Card(
            elevation: 0,
            color: _settings.autoPrintOnSave
                ? Colors.green.withValues(alpha: 0.10)
                : colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: _settings.autoPrintOnSave
                    ? Colors.green.shade600
                    : colors.outlineVariant,
                width: _settings.autoPrintOnSave ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  key: const ValueKey('bill-auto-print-toggle'),
                  value: _settings.autoPrintOnSave,
                  onChanged: (v) => unawaited(_toggleAutoPrint(v)),
                  secondary: Icon(
                    _settings.autoPrintOnSave
                        ? Icons.print
                        : Icons.print_disabled_outlined,
                    color: _settings.autoPrintOnSave
                        ? Colors.green.shade700
                        : colors.onSurfaceVariant,
                  ),
                  title: const Text(
                    'Auto-print bill on Save',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    _settings.autoPrintOnSave
                        ? 'ON — Cash, UPI & Credit bills print automatically to $activeSummary'
                        : 'OFF — Turn ON after selecting your printer below to auto-print saved bills',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'Receipt Header: ${widget.businessHeader.businessName}'
                    '${widget.businessHeader.subtitle != null ? ' · ${widget.businessHeader.subtitle}' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
