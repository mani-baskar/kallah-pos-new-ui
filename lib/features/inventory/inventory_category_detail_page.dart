import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/common/document_share/document_share_engine.dart';
import '../../core/common/dropdown_suggestion/dropdown_suggestion_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import 'inventory_product_detail_page.dart';
import 'inventory_service.dart';

/// Builds copy-ready AI social caption prompts (Instagram / WhatsApp) for a category.
abstract final class CategorySocialCaptionPromptBuilder {
  static String build({
    required String platform,
    required String categoryName,
    String parentName = '',
    String branchName = '',
    int productCount = 0,
    List<String> highlightProducts = const <String>[],
  }) {
    final buf = StringBuffer()
      ..writeln(
        'Write an engaging, catchy $platform post caption and relevant hashtags showcasing this shop category:',
      )
      ..writeln()
      ..writeln('Category Name: ${categoryName.trim()}');
    if (parentName.trim().isNotEmpty) {
      buf.writeln('Parent Category: ${parentName.trim()}');
    }
    if (branchName.trim().isNotEmpty) {
      buf.writeln('Shop / Branch: ${branchName.trim()}');
    }
    if (productCount > 0) {
      buf.writeln('Available Items: $productCount products');
    }
    if (highlightProducts.isNotEmpty) {
      buf.writeln('Popular Items: ${highlightProducts.take(5).join(', ')}');
    }
    buf
      ..writeln()
      ..writeln('Requirements:')
      ..writeln(
        '- Provide 1 crisp, ready-to-paste caption (friendly local Tamil + English mix or clean English).',
      )
      ..writeln(
        '- Highlight the variety and freshness in this category with a clear call-to-action to visit or order.',
      )
      ..writeln(
        platform.toLowerCase() == 'instagram'
            ? '- Include 8 to 12 relevant, high-reach local & category hashtags at the bottom.'
            : '- Keep formatting WhatsApp-friendly with clean emojis and short readable lines (3-5 light hashtags max).',
      )
      ..writeln(
        '- Return ONLY the final caption text so I can copy-paste and save it directly.',
      );
    return buf.toString().trimRight();
  }

  /// Composes the final share caption combining saved caption + optional item count & top products.
  static String composeShareCaption({
    required String categoryName,
    required String savedCaption,
    bool includeProductCount = false,
    int productCount = 0,
    bool includeTopProducts = false,
    List<String> topProducts = const <String>[],
  }) {
    final lines = <String>[];
    final custom = savedCaption.trim();
    if (custom.isNotEmpty) {
      lines.add(custom);
    } else {
      lines.add(categoryName.trim());
    }
    if (includeProductCount && productCount > 0) {
      lines.add(
        '$productCount ${productCount == 1 ? 'item' : 'items'} available now',
      );
    }
    if (includeTopProducts && topProducts.isNotEmpty) {
      lines.add('Featured: ${topProducts.take(5).join(' · ')}');
    }
    return lines.join('\n');
  }
}

/// Full-page Category View & All-in-One Edit screen matching the Products
/// detail pattern.
///
/// Top-left: Back button.
/// Top-right: Camera (Edit mode only) -> Instagram -> WhatsApp -> Edit toggle.
/// Strictly respects canonical `inventory.categories_units.*` feature keys.
class InventoryCategoryDetailPage extends StatefulWidget {
  const InventoryCategoryDetailPage({
    super.key,
    required this.snapshot,
    required this.service,
    this.category,
    this.initialEditMode = false,
  });

  final InventorySnapshot snapshot;
  final InventoryService service;
  final Map<String, Object?>? category;
  final bool initialEditMode;

  @override
  State<InventoryCategoryDetailPage> createState() =>
      _InventoryCategoryDetailPageState();
}

class _InventoryCategoryDetailPageState
    extends State<InventoryCategoryDetailPage> {
  late bool _editing;
  late String _imageUid;
  late final TextEditingController _name;
  int? _parentId;
  late bool _isActive;
  bool _saving = false;
  bool _hasChanges = false;
  String? _error;
  String _savedCaption = '';

  bool get _isNew => widget.category == null;
  int? get _selfId => _isNew
      ? null
      : InventoryService.number(widget.category!['category_id']);

  InventoryPolicySnapshot get _policy => widget.snapshot.policy;
  bool get _canCat => _policy.can(InventoryFunctionKeys.categoriesList);
  bool get _canViewProducts => _policy.can(InventoryFunctionKeys.productsList);
  bool get _canSell => _policy.can(InventoryFunctionKeys.productsSellingPrice);

  List<Map<String, Object?>> get _categoryProducts {
    if (_isNew) return const <Map<String, Object?>>[];
    final code = '${widget.category?['category_code'] ?? ''}'.trim();
    final id = _selfId;
    return widget.snapshot.products.where((p) {
      final pCatId = p['category_id'] == null
          ? null
          : InventoryService.number(p['category_id']);
      if (id != null && pCatId != null) return pCatId == id;
      return code.isNotEmpty && '${p['category_code'] ?? ''}'.trim() == code;
    }).toList(growable: false);
  }

  List<Map<String, Object?>> get _subCategories {
    if (_isNew || _selfId == null) return const <Map<String, Object?>>[];
    return widget.snapshot.categories
        .where(
          (c) =>
              c['parent_category_id'] != null &&
              InventoryService.number(c['parent_category_id']) == _selfId,
        )
        .toList(growable: false);
  }

  String _currentParentName() {
    if (_parentId == null) return 'Top-level';
    for (final c in widget.snapshot.categories) {
      if (InventoryService.number(c['category_id']) == _parentId) {
        return '${c['name']}';
      }
    }
    return '${widget.category?['parent_name'] ?? 'Top-level'}';
  }

  @override
  void initState() {
    super.initState();
    final c = widget.category;
    _editing = widget.initialEditMode || _isNew;
    _imageUid =
        '${c?['category_uid'] ?? 'draft_cat_${DateTime.now().microsecondsSinceEpoch}'}';
    _name = TextEditingController(text: '${c?['name'] ?? ''}');
    _parentId = c?['parent_category_id'] == null
        ? null
        : InventoryService.number(c!['parent_category_id']);
    _isActive = c == null ? true : InventoryService.number(c['is_active'] ?? 1) == 1;
    if (!_isNew) {
      _loadSavedCaption();
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadSavedCaption() async {
    final cap = await widget.service.loadCategorySocialCaption(_imageUid);
    if (mounted) setState(() => _savedCaption = cap);
  }

  Future<void> _authorize(String key) async {
    final policy = await widget.service.loadPolicy();
    if (!policy.can(key)) throw StateError('Permission denied for $key');
  }

  Future<void> _openSocialShareSheet(ShareDestination destination) async {
    if (_isNew || !_canCat) return;
    final platform = destination == ShareDestination.instagramPost
        ? 'Instagram'
        : 'WhatsApp';
    final products = _categoryProducts;
    final activeProductNames = products
        .where((p) => InventoryService.number(p['is_active'] ?? 1) == 1)
        .map((p) => '${p['item_name'] ?? ''}'.trim())
        .where((name) => name.isNotEmpty)
        .toList(growable: false);

    final updatedCaption = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CategorySocialShareSheet(
        platform: platform,
        destination: destination,
        categoryName: _name.text.trim(),
        parentName: _parentId == null ? '' : _currentParentName(),
        branchName: _policy.branchName,
        productCount: products.length,
        topProducts: activeProductNames,
        categoryUid: _imageUid,
        categoryId: _selfId ?? 0,
        initialSavedCaption: _savedCaption,
        service: widget.service,
        authorizeShare: () => _authorize(InventoryFunctionKeys.categoriesList),
      ),
    );
    if (updatedCaption != null && mounted) {
      setState(() => _savedCaption = updatedCaption);
    }
  }

  Future<void> _openProduct(Map<String, Object?> product) async {
    if (!_canViewProducts) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InventoryProductDetailPage(
          snapshot: widget.snapshot,
          service: widget.service,
          product: product,
        ),
      ),
    );
    if (changed == true && mounted) {
      _hasChanges = true;
    }
  }

  Future<void> _confirmAndDeleteCategory() async {
    if (_isNew || !_canCat || _saving) return;
    final catName = _name.text.trim().isEmpty
        ? '${widget.category?['name'] ?? 'this category'}'
        : _name.text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Category?'),
        content: Text(
          'Delete "$catName"? It will be hidden across all devices (products in this category will move to Uncategorized, and database records stay safe).',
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
      await widget.service.deleteCategory(categoryId: _selfId!);
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Category "$catName" deleted across all devices.')),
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
      if (!_canCat) {
        throw StateError(
          'Permission denied for ${InventoryFunctionKeys.categoriesList}.',
        );
      }
      final savedId = await widget.service.saveCategory(
        categoryId: _selfId,
        name: _name.text.trim(),
        parentCategoryId: _parentId,
        isActive: _isActive,
      );
      if (_isNew) {
        final db = await widget.service.database.open();
        final rows = await db.query(
          'mst_categories',
          columns: ['category_uid'],
          where: 'category_id=?',
          whereArgs: [savedId],
          limit: 1,
        );
        if (rows.isNotEmpty) {
          final realUid = '${rows.single['category_uid'] ?? ''}';
          if (realUid.isNotEmpty) {
            await ImageProcessEngine.instance.promoteDraft(
              entityKind: 'category',
              fromUid: _imageUid,
              toUid: realUid,
              entityName: _name.text.trim(),
            );
            _imageUid = realUid;
          }
        }
      }
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isNew
                ? 'Category "${_name.text.trim()}" created.'
                : 'Category "${_name.text.trim()}" updated.',
          ),
        ),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleText = _isNew
        ? 'Add Category'
        : (_name.text.trim().isEmpty
              ? '${widget.category?['name'] ?? 'Category'}'
              : _name.text.trim());

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_hasChanges);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('category-detail-back-btn'),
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
            if (_editing && _canCat)
              IconButton(
                key: const ValueKey('category-detail-camera-btn'),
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
            if (!_isNew && _canCat) ...[
              IconButton(
                key: const ValueKey('category-detail-instagram-btn'),
                tooltip: 'Share to Instagram (with AI caption)',
                icon: const InventoryInstagramLogoIcon(size: 22),
                onPressed: _saving
                    ? null
                    : () => _openSocialShareSheet(
                        ShareDestination.instagramPost,
                      ),
              ),
              IconButton(
                key: const ValueKey('category-detail-whatsapp-btn'),
                tooltip: 'Share to WhatsApp',
                icon: const InventoryWhatsAppLogoIcon(size: 22),
                onPressed: _saving
                    ? null
                    : () => _openSocialShareSheet(ShareDestination.whatsApp),
              ),
            ],
            if (!_isNew && _canCat)
              IconButton(
                key: const ValueKey('category-detail-edit-btn'),
                tooltip: _editing ? 'Switch to View Mode' : 'Edit Category',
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

  Widget _buildAmbientBackdrop(ColorScheme colors) =>
      ValueListenableBuilder<int>(
        valueListenable: ImageProcessEngine.instance.version,
        builder: (_, _, _) {
          final raw = ImageProcessEngine.instance.cachedPathSync(
            'category',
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
    final cat = widget.category!;
    final products = _categoryProducts;
    final activeProductsCount = products
        .where((p) => InventoryService.number(p['is_active'] ?? 1) == 1)
        .length;
    final subCats = _subCategories;

    return Stack(
      fit: StackFit.expand,
      children: [
        _buildAmbientBackdrop(colors),
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
          children: [
            // Hero Split Row: Left = Big Category Image, Right = Name, Code & Pills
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
                      entityKind: 'category',
                      entityUid: _imageUid,
                      label: _name.text,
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
                        '${cat['category_code']} · ${_currentParentName()}',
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
                            label:
                                '${products.length} ${products.length == 1 ? 'Product' : 'Products'}',
                            color: const Color(0xFF7B3FA0),
                          ),
                          if (subCats.isNotEmpty)
                            InventoryStatusBadge(
                              label:
                                  '${subCats.length} ${subCats.length == 1 ? 'Sub-category' : 'Sub-categories'}',
                              color: const Color(0xFF2B6CB0),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Card 1: Category Summary (Frosted Glass Card)
            InventoryFrostedDetailCard(
              title: 'Category Summary',
              trailingIcon: Icons.category_outlined,
              gradientColors: const [Color(0xE8FFFFFF), Color(0xE0F5ECF9)],
              child: Column(
                children: [
                  InventoryDetailRow(
                    icon: Icons.tag_outlined,
                    label: 'Category Code',
                    value: '${cat['category_code'] ?? '-'}',
                    highlightValue: true,
                  ),
                  InventoryDetailRow(
                    icon: Icons.account_tree_outlined,
                    label: 'Hierarchy',
                    value: _parentId == null
                        ? 'Top-level category'
                        : 'Sub of ${_currentParentName()}',
                  ),
                  InventoryDetailRow(
                    icon: Icons.inventory_2_outlined,
                    label: 'Products',
                    value:
                        '$activeProductsCount active · ${products.length} total',
                  ),
                  if (subCats.isNotEmpty)
                    InventoryDetailRow(
                      icon: Icons.folder_copy_outlined,
                      label: 'Sub-categories',
                      value: subCats.map((s) => '${s['name']}').join(', '),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Card 2: Products in this Category (Frosted Glass Card)
            InventoryFrostedDetailCard(
              title: 'Products in Category (${products.length})',
              trailingIcon: Icons.grid_view_outlined,
              gradientColors: const [Color(0xE8FDF2F6), Color(0xE0EEF3FC)],
              child: products.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No products assigned to this category yet.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (var i = 0; i < products.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 10,
                              color: colors.outlineVariant.withValues(
                                alpha: 0.45,
                              ),
                            ),
                          _CategoryProductPreviewTile(
                            product: products[i],
                            canSell: _canSell,
                            onTap: _canViewProducts
                                ? () => _openProduct(products[i])
                                : null,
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

      // 1. Category Identity & Image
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
                'Category Identity & Image',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              SmartSuggestionField(
                controller: _name,
                database: widget.service.database,
                kind: 'category',
                labelText: 'Category name *',
                autofocus: _isNew,
              ),
              const SizedBox(height: 12),
              EntityImagePickerField(
                entityKind: 'category',
                entityUid: _imageUid,
                label: _name.text,
                labelController: _name,
                onChanged: (_) {},
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                key: const ValueKey('category-parent-dropdown'),
                initialValue: _parentId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Parent category (optional)',
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Top-level category'),
                  ),
                  for (final c in widget.snapshot.categories)
                    if (InventoryService.number(c['category_id']) != _selfId)
                      DropdownMenuItem<int?>(
                        value: InventoryService.number(c['category_id']),
                        child: Text('${c['name']}'),
                      ),
                ],
                onChanged: (v) => setState(() => _parentId = v),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // 2. Category Status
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
                'Visibility & Lifecycle',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              SwitchListTile(
                key: const ValueKey('toggle-category-active'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Category Active'),
                subtitle: const Text(
                  'Inactive categories are hidden from active POS filters',
                  style: TextStyle(fontSize: 12),
                ),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),

      FilledButton.icon(
        key: const ValueKey('save-category-detail-btn'),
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
              : (_isNew ? 'Create Category' : 'Save Changes'),
        ),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      if (!_isNew && _canCat) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const ValueKey('delete-category-detail-btn'),
          onPressed: _saving ? null : _confirmAndDeleteCategory,
          icon: Icon(Icons.delete_outline, color: colors.error),
          label: Text(
            'Delete Category',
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

class _CategoryProductPreviewTile extends StatelessWidget {
  const _CategoryProductPreviewTile({
    required this.product,
    required this.canSell,
    required this.onTap,
  });

  final Map<String, Object?> product;
  final bool canSell;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isActive = InventoryService.number(product['is_active'] ?? 1) == 1;
    final sellPaise = InventoryService.number(product['selling_price_paise']);
    final itemName = '${product['item_name'] ?? ''}';
    final itemCode = '${product['item_code'] ?? ''}';
    final unitCode = '${product['unit_code'] ?? ''}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            EntityImageAvatar(
              entityKind: 'product',
              entityUid: '${product['item_uid'] ?? ''}',
              label: itemName,
              size: 40,
              inactive: !isActive,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    itemName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$itemCode · $unitCode${isActive ? '' : ' · Inactive'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isActive ? colors.onSurfaceVariant : colors.error,
                    ),
                  ),
                ],
              ),
            ),
            if (canSell && product['branch_item_id'] != null)
              Text(
                InventoryService.rupees(sellPaise),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Colors.green.shade800,
                  fontSize: 13,
                ),
              ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategorySocialShareSheet extends StatefulWidget {
  const _CategorySocialShareSheet({
    required this.platform,
    required this.destination,
    required this.categoryName,
    required this.parentName,
    required this.branchName,
    required this.productCount,
    required this.topProducts,
    required this.categoryUid,
    required this.categoryId,
    required this.initialSavedCaption,
    required this.service,
    required this.authorizeShare,
  });

  final String platform;
  final ShareDestination destination;
  final String categoryName;
  final String parentName;
  final String branchName;
  final int productCount;
  final List<String> topProducts;
  final String categoryUid;
  final int categoryId;
  final String initialSavedCaption;
  final InventoryService service;
  final Future<void> Function() authorizeShare;

  @override
  State<_CategorySocialShareSheet> createState() =>
      _CategorySocialShareSheetState();
}

class _CategorySocialShareSheetState extends State<_CategorySocialShareSheet> {
  late final TextEditingController _captionController;
  bool _includeCount = true;
  bool _includeTopProducts = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _captionController = TextEditingController(
      text: widget.initialSavedCaption,
    );
    _includeCount = widget.productCount > 0;
    _includeTopProducts = widget.topProducts.isNotEmpty;
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  String get _composedCaption =>
      CategorySocialCaptionPromptBuilder.composeShareCaption(
        categoryName: widget.categoryName,
        savedCaption: _captionController.text,
        includeProductCount: _includeCount,
        productCount: widget.productCount,
        includeTopProducts: _includeTopProducts,
        topProducts: widget.topProducts,
      );

  Future<void> _copyAiCaptionPrompt() async {
    final prompt = CategorySocialCaptionPromptBuilder.build(
      platform: widget.platform,
      categoryName: widget.categoryName,
      parentName: widget.parentName,
      branchName: widget.branchName,
      productCount: _includeCount ? widget.productCount : 0,
      highlightProducts: _includeTopProducts ? widget.topProducts : const [],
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
      await widget.service.saveCategorySocialCaption(
        categoryUid: widget.categoryUid,
        caption: _captionController.text,
      );
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Caption saved for "${widget.categoryName}".';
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
      if (_captionController.text.trim() != widget.initialSavedCaption.trim()) {
        await widget.service.saveCategorySocialCaption(
          categoryUid: widget.categoryUid,
          caption: _captionController.text,
        );
      }
      final image = await ImageProcessEngine.instance.resolveExisting(
        entityKind: 'category',
        entityUid: widget.categoryUid,
      );
      if (image == null) {
        throw StateError('Upload a category image first before sharing.');
      }
      final origFile = File(image.originalPath);
      final thumbFile = File(image.preferredThumbPath);
      Uint8List bytes = origFile.existsSync()
          ? await origFile.readAsBytes()
          : await thumbFile.readAsBytes();
      String mime = detectSupportedImageMime(bytes);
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
        name: 'Category_${widget.categoryId}',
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
                    'Share to ${widget.platform} · ${widget.categoryName}',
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
                if (widget.productCount > 0)
                  FilterChip(
                    key: const ValueKey('cat-share-include-count-chip'),
                    label: Text('Include Item Count (${widget.productCount})'),
                    selected: _includeCount,
                    onSelected: (v) => setState(() => _includeCount = v),
                  ),
                if (widget.topProducts.isNotEmpty)
                  FilterChip(
                    key: const ValueKey('cat-share-include-items-chip'),
                    label: const Text('Include Featured Items'),
                    selected: _includeTopProducts,
                    onSelected: (v) => setState(() => _includeTopProducts = v),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Category Caption & Hashtags',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('cat-copy-social-caption-prompt-btn'),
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
              key: const ValueKey('cat-social-caption-field'),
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
                  key: const ValueKey('cat-save-social-caption-btn'),
                  onPressed: _busy ? null : _saveCaption,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                  label: const Text('Save Caption'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('cat-share-social-now-btn'),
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
