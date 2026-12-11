import '../../core/common/regional_name_service.dart';
import '../administration/data_import_service.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/barcode/barcode_engine.dart';
import '../../core/common/document_share/document_share_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/feature_json_store.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/scan/scan_engine.dart';
import 'inventory_service.dart';

/// Builds copy-ready AI social caption prompts (Instagram / WhatsApp) for a product.
abstract final class ProductSocialCaptionPromptBuilder {
  static String build({
    required String platform,
    required String productName,
    String categoryName = '',
    String branchName = '',
    String? priceText,
    String? availabilityText,
    String description = '',
  }) {
    final buf = StringBuffer()
      ..writeln(
        'Write an engaging, catchy $platform post caption and relevant hashtags for this shop product:',
      )
      ..writeln()
      ..writeln('Product Name: ${productName.trim()}');
    if (categoryName.trim().isNotEmpty) {
      buf.writeln('Category: ${categoryName.trim()}');
    }
    if (branchName.trim().isNotEmpty) {
      buf.writeln('Shop / Branch: ${branchName.trim()}');
    }
    if (priceText != null && priceText.trim().isNotEmpty) {
      buf.writeln('Price: ${priceText.trim()}');
    }
    if (availabilityText != null && availabilityText.trim().isNotEmpty) {
      buf.writeln('Availability: ${availabilityText.trim()}');
    }
    if (description.trim().isNotEmpty) {
      buf.writeln('Details: ${description.trim()}');
    }
    buf
      ..writeln()
      ..writeln('Requirements:')
      ..writeln(
        '- Provide 1 crisp, ready-to-paste caption (friendly local Tamil + English mix or clean English).',
      )
      ..writeln(
        '- Keep it short, appetizing/appealing, with a clear call-to-action to visit or order.',
      )
      ..writeln(
        platform.toLowerCase() == 'instagram'
            ? '- Include 8 to 12 relevant, high-reach local & product hashtags at the bottom.'
            : '- Keep formatting WhatsApp-friendly with clean emojis and short readable lines (3-5 light hashtags max).',
      )
      ..writeln(
        '- Return ONLY the final caption text so I can copy-paste and save it directly.',
      );
    return buf.toString().trimRight();
  }

  /// Composes the final share caption combining saved caption + optional price & availability.
  static String composeShareCaption({
    required String productName,
    required String savedCaption,
    bool includePrice = false,
    String? priceText,
    bool includeAvailability = false,
    String? availabilityText,
  }) {
    final lines = <String>[];
    final custom = savedCaption.trim();
    if (custom.isNotEmpty) {
      lines.add(custom);
    } else {
      lines.add(productName.trim());
    }
    if (includePrice && priceText != null && priceText.trim().isNotEmpty) {
      lines.add('Price: ${priceText.trim()}');
    }
    if (includeAvailability &&
        availabilityText != null &&
        availabilityText.trim().isNotEmpty) {
      lines.add('Status: ${availabilityText.trim()}');
    }
    return lines.join('\n');
  }
}

/// Full-page Product View & All-in-One Edit screen replacing the legacy 3-dot popup menu.
///
/// Top-left: Back button.
/// Top-right (exact order): Instagram Share -> WhatsApp Share -> Edit toggle.
/// Every action strictly respects canonical `inventory.*` feature keys.
class InventoryProductDetailPage extends StatefulWidget {
  const InventoryProductDetailPage({
    super.key,
    required this.snapshot,
    required this.service,
    this.product,
    this.initialEditMode = false,
  });

  final InventorySnapshot snapshot;
  final InventoryService service;
  final Map<String, Object?>? product;
  final bool initialEditMode;

  @override
  State<InventoryProductDetailPage> createState() =>
      _InventoryProductDetailPageState();
}

class _InventoryProductDetailPageState
    extends State<InventoryProductDetailPage> {
  late bool _editing;
  late String _imageUid;
  late final TextEditingController _name;
  late final TextEditingController _barcode;
  late final TextEditingController _description;
  late final TextEditingController _sellPrice;
  late final TextEditingController _costPrice;
  late final TextEditingController _reorderLevel;
  late final TextEditingController _stockQty;

  late String _unitCode;
  String? _categoryCode;
  late bool _isActive;
  late bool _isAvailable;
  late bool _trackInventory;
  late bool _wasTrackedInitially;
  late int _initialQtyMilli;
  bool _autoPrintSlip = false;
  String? _printCategoryId;
  List<PrintCategory> _printCategories = PrintCategoryStore.defaultCategories;
  bool _saving = false;
  bool _hasChanges = false;
  String? _error;
  String _savedCaption = '';

  bool get _isNew => widget.product == null;
  InventoryPolicySnapshot get _policy => widget.snapshot.policy;
  bool get _canCreate => _policy.can(InventoryFunctionKeys.productsCreate);
  bool get _canSell => _policy.can(InventoryFunctionKeys.productsSellingPrice);
  bool get _canCost => _policy.can(InventoryFunctionKeys.productsCostPrice);
  bool get _canThreshold =>
      _policy.can(InventoryFunctionKeys.alertsEditThresholdHandoff) || _canSell;
  bool get _canLifecycle =>
      _policy.can(InventoryFunctionKeys.productsLifecycle);
  bool get _canLookup => _policy.can(InventoryFunctionKeys.productsLookup);
  bool get _canAdjustStock =>
      _policy.can(InventoryFunctionKeys.countPostAdjustment);
  bool get _canViewOnHand => _policy.can(InventoryFunctionKeys.balanceOnHand);

  bool get _canEditAny =>
      _canCreate || _canSell || _canCost || _canThreshold || _canLifecycle;

  bool get _requiresMandatoryStockInput =>
      _trackInventory &&
      _canAdjustStock &&
      (_isNew || !_wasTrackedInitially || _initialQtyMilli <= 0);

  List<Map<String, Object?>> get _activeUnits => widget.snapshot.units
      .where((u) => InventoryService.number(u['is_active'] ?? 1) == 1)
      .toList(growable: false);

  List<Map<String, Object?>> get _activeCategories => widget.snapshot.categories
      .where((c) => InventoryService.number(c['is_active'] ?? 1) == 1)
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    _editing = widget.initialEditMode || _isNew;
    _imageUid =
        '${p?['item_uid'] ?? 'draft_prd_${DateTime.now().millisecondsSinceEpoch}'}';
    _name = TextEditingController(text: '${p?['item_name'] ?? ''}');
    _barcode = TextEditingController(text: '${p?['barcode'] ?? ''}');
    _description = TextEditingController(text: '${p?['description'] ?? ''}');

    final sellPaise = InventoryService.number(p?['selling_price_paise']);
    final costPaise = InventoryService.number(p?['cost_price_paise']);
    final reorderMilli = InventoryService.number(p?['reorder_level_milli']);
    _initialQtyMilli = InventoryService.number(p?['qty_milli']);

    _sellPrice = TextEditingController(
      text: p == null || p['branch_item_id'] == null
          ? ''
          : (sellPaise / 100).toStringAsFixed(2),
    );
    _costPrice = TextEditingController(
      text: p == null || p['branch_item_id'] == null
          ? ''
          : (costPaise / 100).toStringAsFixed(2),
    );
    _reorderLevel = TextEditingController(
      text: reorderMilli == 0 ? '' : InventoryService.quantity(reorderMilli),
    );
    _stockQty = TextEditingController(
      text: _initialQtyMilli > 0
          ? InventoryService.quantity(_initialQtyMilli)
          : '',
    );

    final activeUnits = _activeUnits;
    _unitCode =
        '${p?['unit_code'] ?? (activeUnits.isEmpty ? '' : activeUnits.first['unit_code'])}';
    final rawCat = '${p?['category_code'] ?? ''}';
    _categoryCode = rawCat.isEmpty ? null : rawCat;
    _isActive = p == null ? true : InventoryService.number(p['is_active'] ?? 1) == 1;
    _isAvailable = p == null || p['branch_item_id'] == null
        ? true
        : InventoryService.number(p['is_available'] ?? 1) == 1;
    final rawType =
        (p?['item_type']?.toString() ?? (_isNew ? 'SERVICE' : 'PRODUCT'))
            .toUpperCase();
    _trackInventory = rawType != 'SERVICE';
    _wasTrackedInitially = !_isNew && _trackInventory;

    if (!_isNew) {
      _loadSavedCaption();
    }
    _loadPrintCategoryConfig();
  }

  Future<void> _loadPrintCategoryConfig() async {
    final snap = await PrintCategoryStore.load(widget.service.database);
    if (!mounted) return;
    final rule = _isNew ? const ProductPrintRule() : snap.ruleFor(_imageUid);
    setState(() {
      _printCategories = snap.categories;
      _autoPrintSlip = rule.autoPrint;
      _printCategoryId = rule.categoryId ??
          (snap.categories.isNotEmpty ? snap.categories.first.id : null);
    });
  }

  Future<void> _addPrintCategoryDialog() async {
    final createdName = await showDialog<String>(
      context: context,
      builder: (_) => const _AddPrintCategoryDialog(),
    );
    if (createdName == null || createdName.isEmpty || !mounted) return;
    final updated = await PrintCategoryStore.addCategory(
      widget.service.database,
      createdName,
      controller: widget.service.controller,
    );
    if (!mounted) return;
    final matched = updated.lastWhere(
      (c) => c.name.toLowerCase() == createdName.toLowerCase(),
      orElse: () => updated.last,
    );
    setState(() {
      _printCategories = updated;
      _printCategoryId = matched.id;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _barcode.dispose();
    _description.dispose();
    _sellPrice.dispose();
    _costPrice.dispose();
    _reorderLevel.dispose();
    _stockQty.dispose();
    super.dispose();
  }

  Future<void> _loadSavedCaption() async {
    final cap = await widget.service.loadProductSocialCaption(_imageUid);
    if (mounted) setState(() => _savedCaption = cap);
  }

  String _currentCategoryName() {
    if (_categoryCode == null || _categoryCode!.isEmpty) {
      return '${widget.product?['category_name'] ?? 'Uncategorized'}';
    }
    for (final c in widget.snapshot.categories) {
      if ('${c['category_code']}' == _categoryCode) {
        return '${c['name']}';
      }
    }
    return 'Uncategorized';
  }

  String _currentPriceText() {
    final parsed = _sellPrice.text.trim().isEmpty
        ? InventoryService.number(widget.product?['selling_price_paise'])
        : InventoryService.parsePaise(_sellPrice.text);
    if (parsed <= 0) return '';
    return InventoryService.rupees(parsed);
  }

  String _currentAvailabilityText() {
    if (!_isActive) return 'Currently Inactive';
    if (!_isAvailable) return 'Currently Out of Stock';
    if (_trackInventory && _initialQtyMilli > 0) {
      return 'Available Now (${InventoryService.quantity(_initialQtyMilli)} $_unitCode in stock)';
    }
    return 'Available Now';
  }

  Future<void> _authorize(String key) async {
    final policy = await widget.service.loadPolicy();
    if (!policy.can(key)) throw StateError('Permission denied for $key');
  }

  Future<void> _scanBarcodeIntoField() async {
    try {
      final code = await ScanEngine.scan(
        context: context,
        authorize: () => _authorize(InventoryFunctionKeys.productsLookup),
      );
      if (code != null && mounted) {
        setState(() => _barcode.text = code);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _showBarcodeLabel() async {
    final prod = widget.product;
    if (prod == null) return;
    try {
      await _authorize(InventoryFunctionKeys.productsLifecycle);
      final preview = widget.service.buildBarcodeLabelPreview(prod, _policy);
      if (!mounted) return;
      await BarcodeEngine.previewLabel(
        context: context,
        value: preview['barcode'].toString(),
        title: preview['item_name'].toString(),
        businessName: preview['branch_name'].toString(),
        price: _canSell
            ? preview['selling_price'].toString().replaceAll('₹', 'INR ')
            : null,
        authorize: () => _authorize(InventoryFunctionKeys.productsLifecycle),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

  Future<void> _openSocialShareSheet(ShareDestination destination) async {
    if (_isNew) return;
    final platform = destination == ShareDestination.instagramPost
        ? 'Instagram'
        : 'WhatsApp';
    final updatedCaption = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => _ProductSocialShareSheet(
        platform: platform,
        destination: destination,
        productName: _name.text.trim(),
        categoryName: _currentCategoryName(),
        branchName: _policy.branchName,
        description: _description.text.trim(),
        canSell: _canSell,
        priceText: _currentPriceText(),
        availabilityText: _currentAvailabilityText(),
        itemUid: _imageUid,
        itemId: InventoryService.number(widget.product?['item_id']),
        initialSavedCaption: _savedCaption,
        service: widget.service,
        authorizeShare: () =>
            _authorize(InventoryFunctionKeys.productsLifecycle),
      ),
    );
    if (updatedCaption != null && mounted) {
      setState(() => _savedCaption = updatedCaption);
    }
  }

  Future<void> _confirmAndDeleteProduct() async {
    if (_isNew || !_canLifecycle || _saving) return;
    final prodName = _name.text.trim().isEmpty
        ? '${widget.product?['item_name'] ?? 'this product'}'
        : _name.text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Product?'),
        content: Text(
          'Delete "$prodName"? It will be hidden across all devices while keeping past bills and database records safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.deleteProduct(
        itemId: InventoryService.number(widget.product!['item_id']),
      );
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"$prodName" deleted across all devices.')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst(
          RegExp(r'^(FormatException|StateError):\s*'),
          '',
        );
        _saving = false;
      });
    }
  }

  Future<void> _saveAll() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // 1. Validate mandatory stock quantity when Inventory Tracked is ON
      int? enteredStockMilli;
      if (_trackInventory && _canAdjustStock) {
        final rawStock = _stockQty.text.trim();
        if (rawStock.isNotEmpty) {
          enteredStockMilli = InventoryService.parseMilli(rawStock);
          if (enteredStockMilli < 0) {
            throw const FormatException('Stock quantity cannot be negative.');
          }
        }
        if (_requiresMandatoryStockInput &&
            (enteredStockMilli == null || enteredStockMilli <= 0)) {
          throw const FormatException(
            'Inventory tracking is ON — please enter the available stock quantity.',
          );
        }
      }

      // 2. Save Master Product Details (if allowed)
      int itemId;
      if (_isNew) {
        if (!_canCreate) {
          throw StateError(
            'Permission denied for ${InventoryFunctionKeys.productsCreate}.',
          );
        }
        itemId = await widget.service.saveProduct(
          itemName: _name.text,
          unitCode: _unitCode,
          categoryCode: _categoryCode,
          barcode: _barcode.text,
          description: _description.text,
          itemType: _trackInventory ? 'PRODUCT' : 'SERVICE',
        );
        // Promote draft local photo to real item_uid so it syncs with readable name.
        final db = await widget.service.database.open();
        final rows = await db.query(
          'mst_items',
          columns: ['item_uid'],
          where: 'item_id=?',
          whereArgs: [itemId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final realUid = '${rows.single['item_uid'] ?? ''}';
          if (realUid.isNotEmpty) {
            await ImageProcessEngine.instance.promoteDraft(
              entityKind: 'product',
              fromUid: _imageUid,
              toUid: realUid,
              entityName: _name.text.trim(),
            );
            _imageUid = realUid;
          }
        }
      } else {
        itemId = InventoryService.number(widget.product!['item_id']);
        if (_canCreate) {
          await widget.service.saveProduct(
            itemId: itemId,
            itemName: _name.text,
            unitCode: _unitCode,
            categoryCode: _categoryCode,
            barcode: _barcode.text,
            description: _description.text,
            itemType: _trackInventory ? 'PRODUCT' : 'SERVICE',
          );
        }
      }

      await PrintCategoryStore.saveProductRule(
        widget.service.database,
        itemUid: _imageUid,
        autoPrint: _autoPrintSlip,
        categoryId: _printCategoryId,
        controller: widget.service.controller,
      );

      // 3. Save Branch Pricing, Reorder Level & Availability (respecting feature keys)
      final int? sellPaise = _canSell && _sellPrice.text.trim().isNotEmpty
          ? InventoryService.parsePaise(_sellPrice.text)
          : (_canSell && _isNew ? 0 : null);
      final int? costPaise = _canCost && _costPrice.text.trim().isNotEmpty
          ? InventoryService.parsePaise(_costPrice.text)
          : null;
      final int? reorderMilli =
          _canThreshold && _reorderLevel.text.trim().isNotEmpty
          ? InventoryService.parseMilli(_reorderLevel.text)
          : null;
      final bool? availUpdate = (_canLifecycle || _canSell)
          ? _isAvailable
          : null;

      // Check if we can post opening stock via saveBranchPricing vs adjustment delta.
      int? openingMilli;
      int? adjustDeltaMilli;
      if (_trackInventory && _canAdjustStock && enteredStockMilli != null) {
        if (_isNew) {
          openingMilli = enteredStockMilli;
        } else if (enteredStockMilli != _initialQtyMilli) {
          final db = await widget.service.database.open();
          final prior = await db.query(
            'inv_stock_movements',
            columns: ['movement_id'],
            where: 'branch_id=? AND item_id=? AND deleted_at_ms IS NULL',
            whereArgs: [_policy.branchId, itemId],
            limit: 1,
          );
          if (prior.isEmpty && enteredStockMilli > 0) {
            openingMilli = enteredStockMilli;
          } else {
            adjustDeltaMilli = enteredStockMilli - _initialQtyMilli;
          }
        }
      }

      if (sellPaise != null ||
          costPaise != null ||
          reorderMilli != null ||
          availUpdate != null ||
          openingMilli != null) {
        await widget.service.saveBranchPricing(
          itemId: itemId,
          sellingPricePaise: sellPaise,
          costPricePaise: costPaise,
          reorderLevelMilli: reorderMilli,
          isAvailable: availUpdate,
          openingQtyMilli: openingMilli,
        );
      }

      if (adjustDeltaMilli != null && adjustDeltaMilli != 0) {
        await widget.service.postIdempotentMovement(
          canonicalKey: InventoryFunctionKeys.countPostAdjustment,
          itemId: itemId,
          reason: 'ADJUSTMENT',
          qtyDeltaMilli: adjustDeltaMilli,
          notes: 'Stock updated from product editor',
          unitCostPaise: costPaise,
        );
      }

      // 4. Save Active / Inactive lifecycle toggle (if changed & allowed)
      if (!_isNew && _canLifecycle) {
        final origActive =
            InventoryService.number(widget.product!['is_active'] ?? 1) == 1;
        if (_isActive != origActive) {
          await widget.service.setProductActive(
            itemId: itemId,
            isActive: _isActive,
          );
        }
      }

      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isNew
                ? 'Product "${_name.text.trim()}" created.'
                : 'Product "${_name.text.trim()}" updated.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst(RegExp(r'^(FormatException|StateError):\s*'), '');
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleText = _isNew
        ? 'Add Product'
        : (_name.text.trim().isEmpty
              ? '${widget.product?['item_name'] ?? 'Product'}'
              : _name.text.trim());

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_hasChanges);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('product-detail-back-btn'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_hasChanges),
          ),
          title: Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            if (_editing && _canCreate)
              IconButton(
                key: const ValueKey('product-detail-camera-btn'),
                tooltip: 'Camera',
                icon: const Icon(Icons.photo_camera_outlined),
                onPressed: _saving
                    ? null
                    : () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Camera action ready to configure.'),
                          ),
                        );
                      },
              ),
            if (!_isNew && _canLifecycle) ...[
              IconButton(
                key: const ValueKey('product-detail-instagram-btn'),
                tooltip: 'Share to Instagram (with AI caption)',
                icon: const InventoryInstagramLogoIcon(size: 22),
                onPressed: _saving
                    ? null
                    : () => _openSocialShareSheet(
                        ShareDestination.instagramPost,
                      ),
              ),
              IconButton(
                key: const ValueKey('product-detail-whatsapp-btn'),
                tooltip: 'Share to WhatsApp',
                icon: const InventoryWhatsAppLogoIcon(size: 22),
                onPressed: _saving
                    ? null
                    : () => _openSocialShareSheet(ShareDestination.whatsApp),
              ),
            ],
            if (!_isNew && _canEditAny)
              IconButton(
                key: const ValueKey('product-detail-edit-btn'),
                tooltip: _editing ? 'Switch to View Mode' : 'Edit Product',
                icon: Icon(_editing ? Icons.close : Icons.edit_outlined),
                onPressed: _saving
                    ? null
                    : () => setState(() {
                        _editing = !_editing;
                        _error = null;
                      }),
              ),
          ],
        ),
        body: _editing
            ? _buildEditBody(theme, colors)
            : _buildViewBody(theme, colors),
      ),
    );
  }

  Widget _buildAmbientBackdrop(ColorScheme colors) => ValueListenableBuilder<int>(
    valueListenable: ImageProcessEngine.instance.version,
    builder: (_, _, _) {
      final raw = ImageProcessEngine.instance.cachedPathSync(
        'product',
        _imageUid,
      );
      final resolved = ImageProcessEngine.resolvePlatformPath(raw);
      return Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF6F2FA),
                  Color(0xFFF1F4FA),
                  Color(0xFFF9F1F6),
                ],
              ),
            ),
          ),
          if (resolved != null)
            Opacity(
              opacity: 0.24,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Image.file(
                  File(resolved),
                  fit: BoxFit.cover,
                  cacheWidth: 256,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.surface.withValues(alpha: 0.58),
                  colors.surface.withValues(alpha: 0.72),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _buildViewBody(ThemeData theme, ColorScheme colors) {
    final prod = widget.product!;
    final priceText = prod['branch_item_id'] == null
        ? 'Not set'
        : (_canSell
              ? InventoryService.rupees(
                  InventoryService.number(prod['selling_price_paise']),
                )
              : 'Hidden');
    final costText = prod['branch_item_id'] == null
        ? 'Not set'
        : (_canCost
              ? InventoryService.rupees(
                  InventoryService.number(prod['cost_price_paise']),
                )
              : 'Hidden');

    return Stack(
      fit: StackFit.expand,
      children: [
        _buildAmbientBackdrop(colors),
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          children: [
            // Hero Split Row: Left = Big Product Image, Right = Title, Code & Status Pills
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: EntityImageAvatar(
                      entityKind: 'product',
                      entityUid: _imageUid,
                      label: '${_name.text} ${_currentCategoryName()}',
                      size: 148,
                      inactive: !_isActive,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 2),
                      Text(
                        _name.text.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${prod['item_code']} · ${_currentCategoryName()} · $_unitCode',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          InventoryStatusBadge(
                            label: _isActive ? 'Active' : 'Inactive',
                            color: _isActive
                                ? const Color(0xFF2E7D32)
                                : colors.error,
                          ),
                          InventoryStatusBadge(
                            label: _isAvailable ? 'Available' : 'Not available',
                            color: _isAvailable
                                ? const Color(0xFF7B3FA0)
                                : Colors.orange.shade800,
                          ),
                          InventoryStatusBadge(
                            label: _trackInventory
                                ? 'Inventory Tracked'
                                : 'Non-Inventory',
                            color: _trackInventory
                                ? const Color(0xFF2B6CB0)
                                : Colors.teal.shade700,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Card 1: Pricing & Stock (Frosted Glass Card)
            InventoryFrostedDetailCard(
              title: 'Pricing & Stock',
              trailingIcon: Icons.credit_card_outlined,
              gradientColors: const [Color(0xE8FFFFFF), Color(0xE0F5ECF9)],
              child: Column(
                children: [
                  InventoryDetailRow(
                    icon: Icons.sell_outlined,
                    label: 'Selling Price',
                    value: priceText,
                    highlightValue: true,
                  ),
                  if (_canCost)
                    InventoryDetailRow(
                      icon: Icons.receipt_long_outlined,
                      label: 'Cost Price',
                      value: costText,
                    ),
                  if (_trackInventory && _canViewOnHand)
                    InventoryDetailRow(
                      icon: Icons.inventory_2_outlined,
                      label: 'On-Hand Stock',
                      value:
                          '${InventoryService.quantity(_initialQtyMilli)} $_unitCode',
                    ),
                  if (_trackInventory)
                    InventoryDetailRow(
                      icon: Icons.warning_amber_rounded,
                      label: 'Reorder Level',
                      value: _reorderLevel.text.trim().isEmpty
                          ? '0'
                          : '${_reorderLevel.text.trim()} $_unitCode',
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card 2: Product Information (Frosted Glass Card)
            InventoryFrostedDetailCard(
              title: 'Product Information',
              trailingIcon: Icons.info_outline,
              gradientColors: const [Color(0xE8FDF2F6), Color(0xE0EEF3FC)],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InventoryDetailRow(
                    icon: Icons.folder_outlined,
                    label: 'Category',
                    value: _currentCategoryName(),
                  ),
                  InventoryDetailRow(
                    icon: Icons.view_in_ar_outlined,
                    label: 'Unit',
                    value: _unitCode,
                  ),
                  InventoryDetailRow(
                    icon: Icons.qr_code_2_outlined,
                    label: 'Barcode / QR',
                    value: _barcode.text.trim().isEmpty
                        ? 'Not assigned'
                        : _barcode.text.trim(),
                    mutedValue: _barcode.text.trim().isEmpty,
                  ),
                  if (_description.text.trim().isNotEmpty)
                    InventoryDetailRow(
                      icon: Icons.notes_outlined,
                      label: 'Description',
                      value: _description.text.trim(),
                    ),
                  if (_canLifecycle) ...[
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _showBarcodeLabel,
                      icon: const Icon(Icons.qr_code_2_outlined, size: 18),
                      label: const Text('Barcode Label Preview'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4A2574),
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_savedCaption.isNotEmpty) ...[
              const SizedBox(height: 14),
              InventoryFrostedDetailCard(
                title: 'Saved Social Share Caption',
                trailingIcon: Icons.auto_awesome_outlined,
                gradientColors: const [Color(0xE8FFFFFF), Color(0xE0F3F0FA)],
                child: Text(_savedCaption, style: theme.textTheme.bodySmall),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildEditBody(ThemeData theme, ColorScheme colors) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
    children: [
      if (_error != null) ...[
        Container(
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: colors.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _error!,
            style: TextStyle(
              color: colors.onErrorContainer,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],

      // 1. Image + Master Details
      Card(
        elevation: 0,
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Product Identity & Image',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              SmartSuggestionField(
                controller: _name,
                database: widget.service.database,
                kind: 'product',
                labelText: 'Product name *',
                autofocus: _isNew,
              ),
              const SizedBox(height: 12),
              if (!_isNew) TextButton.icon(icon: const Icon(Icons.translate), label: const Text('Regional name'), onPressed: () async {
                final settings = await RegionalNameService.settings(widget.service.database);
                if (!context.mounted) return;
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RegionalNamesPage(
                  service: RegionalNameService(widget.service.database, controller: widget.service.controller),
                  language: settings.language, mode: settings.mode, initialEntity: RegionalEntity.product,
                  initialUid: widget.product!['item_uid'] as String,
                  saveSettings: AdministrationService(widget.service.database, controller: widget.service.controller).saveRegionalSettings)));
              }),
              EntityImagePickerField(
                entityKind: 'product',
                entityUid: _imageUid,
                label: _name.text,
                labelController: _name,
                onChanged: (_) {},
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                key: const ValueKey('product-category-dropdown'),
                initialValue: _categoryCode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Uncategorized'),
                  ),
                  for (final c in _activeCategories)
                    DropdownMenuItem<String?>(
                      value: '${c['category_code']}',
                      child: Text('${c['name']}'),
                    ),
                ],
                onChanged: !_canCreate
                    ? null
                    : (v) => setState(() => _categoryCode = v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const ValueKey('product-unit-dropdown'),
                initialValue: _unitCode.isEmpty ? null : _unitCode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Unit *',
                  isDense: true,
                ),
                items: [
                  for (final row in _activeUnits)
                    DropdownMenuItem(
                      value: '${row['unit_code']}',
                      child: Text(
                        '${row['unit_name']} (${row['unit_code']}, ${row['decimal_precision']} dec)',
                      ),
                    ),
                ],
                onChanged: !_canCreate
                    ? null
                    : (v) => setState(() => _unitCode = v ?? ''),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _barcode,
                enabled: _canCreate,
                decoration: InputDecoration(
                  labelText: 'Barcode / QR (optional)',
                  isDense: true,
                  suffixIcon: _canLookup && _canCreate
                      ? IconButton(
                          tooltip: 'Scan barcode',
                          icon: const Icon(Icons.qr_code_scanner_outlined),
                          onPressed: _scanBarcodeIntoField,
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                enabled: _canCreate,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // 2. Pricing & Reorder Level
      if (_canSell || _canCost || _canThreshold)
        Card(
          elevation: 0,
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Branch Pricing & Reorder',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (_canSell)
                      Expanded(
                        child: TextField(
                          key: const ValueKey('product-sell-price-field'),
                          controller: _sellPrice,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Selling Price (₹)',
                            isDense: true,
                          ),
                        ),
                      ),
                    if (_canSell && _canCost) const SizedBox(width: 10),
                    if (_canCost)
                      Expanded(
                        child: TextField(
                          key: const ValueKey('product-cost-price-field'),
                          controller: _costPrice,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Cost Price (₹)',
                            isDense: true,
                          ),
                        ),
                      ),
                  ],
                ),
                if (_canThreshold && _trackInventory) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reorderLevel,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Reorder Alert Level ($_unitCode)',
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      const SizedBox(height: 12),

      // 3. Availability, Active & Inventory Tracking Toggles
      Card(
        elevation: 0,
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Availability & Inventory Mode',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!_isNew && _canLifecycle)
                SwitchListTile(
                  key: const ValueKey('toggle-product-active'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Product Active'),
                  subtitle: const Text(
                    'Inactive products are hidden from active POS billing',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              if (_canLifecycle || _canSell)
                SwitchListTile(
                  key: const ValueKey('toggle-product-available'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Available for Sale'),
                  subtitle: const Text(
                    'Turn OFF to mark temporarily unavailable on billing screen',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: _isAvailable,
                  onChanged: (v) => setState(() => _isAvailable = v),
                ),
              if (_canCreate)
                SwitchListTile(
                  key: const ValueKey('toggle-track-inventory'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Track Inventory Stock'),
                  subtitle: Text(
                    _trackInventory
                        ? 'ON: Deducts stock on every sale (opening/available stock required)'
                        : 'OFF: Non-inventory item (e.g. Tea, Milk, Juice — stock will NOT reduce on billing)',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _trackInventory,
                  onChanged: (v) => setState(() => _trackInventory = v),
                ),
              if (_canCreate)
                SwitchListTile(
                  key: const ValueKey('toggle-auto-print-slip'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-Print Counter Slip on Bill'),
                  subtitle: Text(
                    _autoPrintSlip
                        ? 'ON: Prints grouped counter slip for this item when billed (auto-cuts per Print Category)'
                        : 'OFF (Default): Does not trigger separate counter slip printing',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _autoPrintSlip,
                  onChanged: (v) => setState(() {
                    _autoPrintSlip = v;
                    if (v &&
                        (_printCategoryId == null ||
                            !_printCategories.any(
                              (c) => c.id == _printCategoryId,
                            )) &&
                        _printCategories.isNotEmpty) {
                      _printCategoryId = _printCategories.first.id;
                    }
                  }),
                ),
              if (_canCreate && _autoPrintSlip) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: const ValueKey('product-print-category-dropdown'),
                        isExpanded: true,
                        initialValue: _printCategories.any(
                          (c) => c.id == _printCategoryId,
                        )
                            ? _printCategoryId
                            : (_printCategories.isNotEmpty
                                  ? _printCategories.first.id
                                  : null),
                        decoration: const InputDecoration(
                          labelText: 'Print Category',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final cat in _printCategories)
                            DropdownMenuItem(
                              value: cat.id,
                              child: Text(
                                cat.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _printCategoryId = v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('add-print-category-btn'),
                      onPressed: _addPrintCategoryDialog,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (_trackInventory && _canAdjustStock) ...[
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('mandatory-stock-qty-field'),
                  controller: _stockQty,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: _requiresMandatoryStockInput
                        ? 'Available Stock Quantity ($_unitCode) *'
                        : 'Current On-Hand Stock ($_unitCode)',
                    hintText: 'Enter stock count (e.g. 50)',
                    helperText: _requiresMandatoryStockInput
                        ? 'Required when Track Inventory is enabled'
                        : 'Edit only if you want to adjust current stock',
                    isDense: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),

      FilledButton.icon(
        key: const ValueKey('save-product-detail-btn'),
        onPressed: _saving ? null : _saveAll,
        icon: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.save_outlined),
        label: Text(
          _saving
              ? 'Saving...'
              : (_isNew ? 'Create Product' : 'Save Changes'),
        ),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      if (!_isNew && _canLifecycle) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('delete-product-detail-btn'),
          onPressed: _saving ? null : _confirmAndDeleteProduct,
          icon: Icon(Icons.delete_outline, color: colors.error),
          label: Text(
            'Delete Product',
            style: TextStyle(color: colors.error, fontWeight: FontWeight.w700),
          ),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 46),
            side: BorderSide(color: colors.error.withValues(alpha: 0.65)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ],
    ],
  );
}

class _ProductSocialShareSheet extends StatefulWidget {
  const _ProductSocialShareSheet({
    required this.platform,
    required this.destination,
    required this.productName,
    required this.categoryName,
    required this.branchName,
    required this.description,
    required this.canSell,
    required this.priceText,
    required this.availabilityText,
    required this.itemUid,
    required this.itemId,
    required this.initialSavedCaption,
    required this.service,
    required this.authorizeShare,
  });

  final String platform;
  final ShareDestination destination;
  final String productName;
  final String categoryName;
  final String branchName;
  final String description;
  final bool canSell;
  final String priceText;
  final String availabilityText;
  final String itemUid;
  final int itemId;
  final String initialSavedCaption;
  final InventoryService service;
  final Future<void> Function() authorizeShare;

  @override
  State<_ProductSocialShareSheet> createState() =>
      _ProductSocialShareSheetState();
}

class _ProductSocialShareSheetState extends State<_ProductSocialShareSheet> {
  late final TextEditingController _captionController;
  late bool _includePrice;
  bool _includeAvailability = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _captionController = TextEditingController(
      text: widget.initialSavedCaption,
    );
    _includePrice = widget.canSell && widget.priceText.isNotEmpty;
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  String get _composedCaption =>
      ProductSocialCaptionPromptBuilder.composeShareCaption(
        productName: widget.productName,
        savedCaption: _captionController.text,
        includePrice: _includePrice,
        priceText: widget.priceText,
        includeAvailability: _includeAvailability,
        availabilityText: widget.availabilityText,
      );

  Future<void> _copyAiCaptionPrompt() async {
    final prompt = ProductSocialCaptionPromptBuilder.build(
      platform: widget.platform,
      productName: widget.productName,
      categoryName: widget.categoryName,
      branchName: widget.branchName,
      priceText: _includePrice ? widget.priceText : null,
      availabilityText: _includeAvailability ? widget.availabilityText : null,
      description: widget.description,
    );
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    setState(() {
      _statusMessage =
          'AI caption prompt copied! Paste in Gemini/ChatGPT, then paste the response below and save.';
      _statusIsError = false;
    });
  }

  Future<void> _saveCaption() async {
    setState(() => _busy = true);
    try {
      await widget.service.saveProductSocialCaption(
        itemUid: widget.itemUid,
        caption: _captionController.text,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Caption saved for "${widget.productName}".';
        _statusIsError = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = 'Save failed: $e';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareNow() async {
    setState(() {
      _busy = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await widget.authorizeShare();
      // Auto-persist caption if edited before sharing
      if (_captionController.text.trim() != widget.initialSavedCaption.trim()) {
        await widget.service.saveProductSocialCaption(
          itemUid: widget.itemUid,
          caption: _captionController.text,
        );
      }
      final image = await ImageProcessEngine.instance.resolveExisting(
        entityKind: 'product',
        entityUid: widget.itemUid,
      );
      if (image == null) {
        throw StateError('Upload a product image first before sharing.');
      }
      final origFile = File(image.originalPath);
      final thumbFile = File(image.preferredThumbPath);
      Uint8List bytes = origFile.existsSync()
          ? await origFile.readAsBytes()
          : await thumbFile.readAsBytes();
      String mime = detectSupportedImageMime(bytes);
      // If original is WebP/GIF/BMP (not PNG/JPEG), fall back to our HD local PNG thumb.
      if (mime.isEmpty && thumbFile.existsSync()) {
        bytes = await thumbFile.readAsBytes();
        mime = detectSupportedImageMime(bytes);
      }
      if (mime.isEmpty) {
        throw const FormatException(
          'Unsupported image format for sharing. Please re-upload as PNG or JPG.',
        );
      }
      await DocumentShareEngine.share(
        bytes: bytes,
        name: 'Product_${widget.itemId}',
        mimeType: mime,
        destination: widget.destination,
        caption: _composedCaption,
        authorize: widget.authorizeShare,
      );
      if (mounted) {
        Navigator.of(context).pop(_captionController.text.trim());
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusMessage = '$e'.replaceFirst('Bad state: ', '');
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomInset + 18),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                widget.platform == 'Instagram'
                    ? const InventoryInstagramLogoIcon(size: 22)
                    : const InventoryWhatsAppLogoIcon(size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Share to ${widget.platform} · ${widget.productName}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (widget.canSell && widget.priceText.isNotEmpty)
                  FilterChip(
                    key: const ValueKey('share-include-price-chip'),
                    label: Text('Include Price (${widget.priceText})'),
                    selected: _includePrice,
                    onSelected: (v) => setState(() => _includePrice = v),
                  ),
                FilterChip(
                  key: const ValueKey('share-include-avail-chip'),
                  label: const Text('Include Stock Availability'),
                  selected: _includeAvailability,
                  onSelected: (v) => setState(() => _includeAvailability = v),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Product Caption & Hashtags',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('copy-social-caption-prompt-btn'),
                  onPressed: _busy ? null : _copyAiCaptionPrompt,
                  icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: const Text('AI Caption Prompt'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('social-caption-field'),
              controller: _captionController,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText:
                    'Paste AI-generated caption + hashtags here and save for reuse...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? colors.errorContainer
                      : colors.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statusMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: _statusIsError
                        ? colors.onErrorContainer
                        : colors.onPrimaryContainer,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('save-social-caption-btn'),
                  onPressed: _busy ? null : _saveCaption,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                  label: const Text('Save Caption'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('share-social-now-btn'),
                    onPressed: _busy ? null : _shareNow,
                    icon: const Icon(Icons.share_outlined, size: 17),
                    label: Text('Share to ${widget.platform}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Detects PNG or JPEG directly from file magic bytes so WhatsApp/Instagram
/// share never fails when extension metadata differs from actual bytes.
String detectSupportedImageMime(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 137 &&
      bytes[1] == 80 &&
      bytes[2] == 78 &&
      bytes[3] == 71 &&
      bytes[4] == 13 &&
      bytes[5] == 10 &&
      bytes[6] == 26 &&
      bytes[7] == 10) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 255 &&
      bytes[1] == 216 &&
      bytes[2] == 255) {
    return 'image/jpeg';
  }
  return '';
}

class InventoryStatusBadge extends StatelessWidget {
  const InventoryStatusBadge({
    super.key,
    required this.label,
    required this.color,
  });
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.90),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withValues(alpha: 0.35)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class InventoryFrostedDetailCard extends StatelessWidget {
  const InventoryFrostedDetailCard({
    super.key,
    required this.title,
    required this.trailingIcon,
    required this.gradientColors,
    required this.child,
  });

  final String title;
  final IconData trailingIcon;
  final List<Color> gradientColors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradientColors,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Icon(
                trailingIcon,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class InventoryDetailRow extends StatelessWidget {
  const InventoryDetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.highlightValue = false,
    this.mutedValue = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlightValue;
  final bool mutedValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 17, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: mutedValue ? FontWeight.w500 : FontWeight.w800,
                fontSize: highlightValue ? 15.5 : 14,
                color: mutedValue ? colors.onSurfaceVariant : colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp vector Instagram brand glyph (gradient rounded square + lens + dot).
class InventoryInstagramLogoIcon extends StatelessWidget {
  const InventoryInstagramLogoIcon({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _InstagramLogoPainter()),
  );
}

class _InstagramLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(size.width * 0.04),
      Radius.circular(size.width * 0.28),
    );
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [
          Color(0xFFFEDA75),
          Color(0xFFFA7E1E),
          Color(0xFFD62976),
          Color(0xFF962FBF),
          Color(0xFF4F5BD5),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, bgPaint);

    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.09;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(size.width * 0.2),
        Radius.circular(size.width * 0.17),
      ),
      stroke,
    );
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.5),
      size.width * 0.16,
      stroke,
    );
    canvas.drawCircle(
      Offset(size.width * 0.7, size.height * 0.3),
      size.width * 0.055,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AddPrintCategoryDialog extends StatefulWidget {
  const _AddPrintCategoryDialog();

  @override
  State<_AddPrintCategoryDialog> createState() =>
      _AddPrintCategoryDialogState();
}

class _AddPrintCategoryDialogState extends State<_AddPrintCategoryDialog> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New Print Category'),
    content: TextField(
      controller: _ctrl,
      autofocus: true,
      onSubmitted: (v) => Navigator.pop(context, v.trim()),
      decoration: const InputDecoration(
        labelText: 'Category name (e.g. Tea Counter, Ponda)',
        border: OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
        child: const Text('Add'),
      ),
    ],
  );
}

/// Crisp vector WhatsApp brand glyph (green speech circle with tail + handset).
class InventoryWhatsAppLogoIcon extends StatelessWidget {
  const InventoryWhatsAppLogoIcon({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _WhatsAppLogoPainter()),
  );
}

class _WhatsAppLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final green = Paint()..color = const Color(0xFF25D366);
    canvas.drawCircle(Offset(w * 0.52, h * 0.48), w * 0.44, green);

    // Classic bottom-left speech bubble tail
    final tail = Path()
      ..moveTo(w * 0.22, h * 0.72)
      ..lineTo(w * 0.08, h * 0.94)
      ..lineTo(w * 0.35, h * 0.85)
      ..close();
    canvas.drawPath(tail, green);

    // White telephone handset curve inside
    final handset = Path()
      ..moveTo(w * 0.37, h * 0.33)
      ..quadraticBezierTo(w * 0.32, h * 0.38, w * 0.36, h * 0.48)
      ..quadraticBezierTo(w * 0.44, h * 0.61, w * 0.58, h * 0.66)
      ..quadraticBezierTo(w * 0.67, h * 0.68, w * 0.71, h * 0.61)
      ..lineTo(w * 0.64, h * 0.55)
      ..quadraticBezierTo(w * 0.61, h * 0.59, w * 0.54, h * 0.55)
      ..quadraticBezierTo(w * 0.47, h * 0.50, w * 0.44, h * 0.43)
      ..quadraticBezierTo(w * 0.46, h * 0.39, w * 0.42, h * 0.33)
      ..close();
    canvas.drawPath(handset, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
