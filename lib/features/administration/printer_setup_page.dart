import '../../core/common/regional_name_service.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../activation/activation_service.dart';
import '../../core/common/app_data_provider.dart';
import '../../core/common/controlling/controlling_engine.dart';
import '../../core/common/image_process/image_process_engine.dart';
import '../../core/common/print/bill_printer_config.dart';
import '../../core/common/print/print_engine.dart';
import '../../core/common/print/print_test_view.dart';
import '../../core/common/print/printer_models.dart';
import '../../core/database/app_database.dart';
import 'data_import_service.dart';

class PrinterSetupPage extends StatefulWidget {
  const PrinterSetupPage({
    super.key,
    required this.database,
    this.api,
    this.controller,
  });
  final AppDatabase database;
  final ActivationService? api;
  final ControllingEngine? controller;

  @override
  State<PrinterSetupPage> createState() => _PrinterSetupPageState();
}

class _PrinterSetupPageState extends State<PrinterSetupPage> {
  late final _service = AdministrationService(
    widget.database,
    api: widget.api,
    controller: widget.controller,
  );
  final _name = TextEditingController();
  final _subtitle = TextEditingController();
  final _footer = TextEditingController();
  RegionalLanguage _language = RegionalLanguage.tamil;
  NameDisplayMode _nameMode = NameDisplayMode.english;
  ReceiptDesign _design = ReceiptDesign.classicClean;
  String? _logoUid, _logoHash, _error, _message;
  Uint8List? _logo;
  ReceiptFont _englishFont = ReceiptFont.roboto;
  ReceiptFont _regionalFont = ReceiptFont.notoSansTamil;
  String? _fontUid, _fontHash, _fontName, _customFamily;
  Uint8List? _font;
  late final _fontFamilies = _loadFontFamilies();
  bool _loading = true, _busy = false, _canEdit = false, _dirty = false;
  Map<ReceiptDesign, Future<Uint8List>> _previews = {};
  Timer? _debounce;
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _load();
    _changes = AppDataProvider.shared.catalogChanges.listen((_) {
      if (!_dirty && !_busy) _load();
    });
    ImageProcessEngine.instance.version.addListener(_mediaChanged);
  }

  @override
  void dispose() {
    _changes?.cancel();
    _debounce?.cancel();
    ImageProcessEngine.instance.version.removeListener(_mediaChanged);
    _name.dispose();
    _subtitle.dispose();
    _footer.dispose();
    super.dispose();
  }

  void _mediaChanged() {
    if (!_dirty && !_busy) _load();
  }

  Future<void> _load() async {
    try {
      await _service.authorizePrinterSetup();
      var canEdit = true;
      try {
        await _service.authorizeReceiptDesign();
      } catch (_) {
        canEdit = false;
      }
      final header = await BillPrinterConfig.resolveBusinessHeader(
        widget.database,
      );
      final raw = await BillPrinterConfig.readReceiptTemplate(widget.database);
      final brand = raw['branding'] == null
          ? ReceiptBranding(
              language: RegionalLanguage.parse(raw['regional_language'] as String? ?? 'ta'),
              nameMode: NameDisplayMode.values.byName(raw['name_display_mode'] as String? ?? 'english'),
              design: ReceiptDesign.classicClean,
              businessName: header.businessName,
              subtitle: header.subtitle ?? '',
              footer: header.footerNote ?? 'Thank You!',
            )
          : ReceiptBranding.fromTemplate(raw);
      final logo = await BillPrinterConfig.loadReceiptLogo(
        widget.database,
        brand,
      );
      final font = await BillPrinterConfig.loadReceiptFont(
        widget.database,
        brand,
      );
      final family = font == null
          ? null
          : await PrintEngine.registerReceiptFont(font, requiredGlyph: ReceiptFont.forLanguage(brand.language).scriptGlyph);
      if (!mounted || _dirty || _busy) return;
      _name.text = brand.businessName;
      _subtitle.text = brand.subtitle;
      _footer.text = brand.footer;
      setState(() {
        _language = brand.language; _nameMode = brand.nameMode;
        _design = brand.design;
        _logoUid = brand.logoUid;
        _logoHash = brand.logoSha256;
        _logo = logo;
        _englishFont = brand.englishFont ?? ReceiptFont.roboto;
        _regionalFont = brand.regionalFont?.scriptGlyph == ReceiptFont.forLanguage(brand.language).scriptGlyph ? brand.regionalFont! : ReceiptFont.forLanguage(brand.language);
        _fontUid = brand.customFontUid;
        _fontHash = brand.customFontSha256;
        _fontName = brand.customFontName;
        _font = font;
        _customFamily = family;
        _canEdit = canEdit;
        _loading = false;
        _error = null;
        _message = brand.customFontUid != null && font == null
            ? 'Font is downloading. Printing keeps the last complete design.'
            : brand.logoUid != null && logo == null
            ? 'Logo is downloading. Printing keeps the last complete design.'
            : null;
        _refreshPreviews();
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    }
  }

  ReceiptBranding _brand([ReceiptDesign? design]) => ReceiptBranding(
    language: _language, nameMode: _nameMode,
    design: design ?? _design,
    businessName: _name.text.trim(),
    subtitle: _subtitle.text.trim(),
    footer: _footer.text.trim(),
    logoUid: _logoUid,
    logoSha256: _logoHash,
    logoBytes: _logo,
    englishFont: _englishFont,
    regionalFont: _regionalFont,
    customFontUid: _fontUid,
    customFontSha256: _fontHash,
    customFontName: _fontName,
    customFontBytes: _font,
  );

  Future<Uint8List> _preview(ReceiptBranding brand) async {
    final pdf = await BillPrinterConfig.buildBillPdf(
      layout: PrinterLayout.thermal80,
      header: BillBusinessHeader(
        businessName: brand.businessName,
        branding: brand,
      ),
      request: const BillPrintRequest(
        billCode: 'PREVIEW-001',
        paymentModeLabel: 'CASH',
        timestampMs: 1796620800000,
        items: [
          ReceiptLineItem(
            name: 'Butter Bun',
            qty: '2',
            rate: '12.00',
            amount: '24.00',
          ),
          ReceiptLineItem(
            name: 'Masala Tea',
            qty: '2',
            rate: '15.00',
            amount: '30.00',
          ),
          ReceiptLineItem(
            name: 'Ghee Biscuit',
            qty: '1',
            rate: '40.00',
            amount: '40.00',
          ),
        ],
        subtotalPaise: 9400,
        discountPaise: 0,
        taxPaise: 0,
        totalPaise: 9400,
      ),
    );
    return (await Printing.raster(pdf, pages: [0], dpi: 96).first).toPng();
  }

  void _refreshPreviews() {
    final name = _name.text.trim();
    final footer = _footer.text.trim();
    _previews = {
      for (final design in ReceiptDesign.values)
        design: _preview(
          ReceiptBranding(
            language: _language, nameMode: _nameMode,
            design: design,
            businessName: name.isEmpty ? 'My Bakery' : name,
            subtitle: _subtitle.text.trim(),
            footer: footer.isEmpty ? 'Thank You!' : footer,
            logoBytes: _logo,
            englishFont: _englishFont,
            regionalFont: _regionalFont,
            customFontUid: _fontUid,
            customFontSha256: _fontHash,
            customFontName: _fontName,
            customFontBytes: _font,
          ),
        ),
    };
  }

  void _edited() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(_refreshPreviews);
    });
  }

  Future<Map<ReceiptFont, String>> _loadFontFamilies() async => Map.fromEntries(
    await Future.wait(
      ReceiptFont.values.map(
        (font) async =>
            MapEntry(font, await PrintEngine.bundledReceiptFontFamily(font)),
      ),
    ),
  );

  Future<void> _openFontImport() async {
    try {
      await _service.authorizeReceiptDesign();
      if (!mounted) return;
      final result = await Navigator.of(context).push<ReceiptBranding>(
        MaterialPageRoute(
          builder: (_) =>
              _ReceiptFontImportPage(service: _service, brand: _brand()),
        ),
      );
      if (result == null || !mounted) return;
      final family = await PrintEngine.registerReceiptFont(
        result.customFontBytes!,
        requiredGlyph: ReceiptFont.forLanguage(result.language).scriptGlyph,
      );
      if (!mounted) return;
      setState(() {
        _fontUid = result.customFontUid;
        _fontHash = result.customFontSha256;
        _fontName = result.customFontName;
        _font = result.customFontBytes;
        _customFamily = family;
        _dirty = true;
        _error = null;
        _refreshPreviews();
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Widget _fontControls() => FutureBuilder<Map<ReceiptFont, String>>(
    future: _fontFamilies,
    builder: (context, snapshot) {
      final families = snapshot.data ?? const <ReceiptFont, String>{};
      final enabled = _canEdit && !_busy && snapshot.hasData;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Receipt fonts', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'English font',
              border: OutlineInputBorder(),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ReceiptFont>(
                key: const ValueKey('receipt-english-font'),
                value: _englishFont,
                isExpanded: true,
                isDense: true,
                items: [
                  for (final font in ReceiptFont.values.where(
                    (f) => !f.isRegional,
                  ))
                    DropdownMenuItem(
                      value: font,
                      child: Text(
                        font.title,
                        style: TextStyle(fontFamily: families[font]),
                      ),
                    ),
                ],
                onChanged: !enabled
                    ? null
                    : (font) {
                        if (font == null) return;
                        setState(() {
                          _englishFont = font;
                          _dirty = true;
                          _refreshPreviews();
                        });
                      },
              ),
            ),
          ),
          const SizedBox(height: 12),
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Regional font',
              border: OutlineInputBorder(),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('receipt-regional-font'),
                value: _fontUid == null ? _regionalFont.name : 'custom',
                isExpanded: true,
                isDense: true,
                items: [
                  for (final font in ReceiptFont.values.where(
                    (f) => f.scriptGlyph == ReceiptFont.forLanguage(_language).scriptGlyph,
                  ))
                    DropdownMenuItem(value: font.name, child: Text(font.title)),
                  DropdownMenuItem(
                    value: 'custom',
                    child: Text(
                      _fontUid == null
                          ? 'Add custom font...'
                          : 'Custom: $_fontName',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: !enabled
                    ? null
                    : (value) {
                        if (value == 'custom') {
                          _openFontImport();
                          return;
                        }
                        if (value == null) return;
                        setState(() {
                          _regionalFont = ReceiptFont.values.byName(value);
                          _fontUid = null;
                          _fontHash = null;
                          _fontName = null;
                          _font = null;
                          _customFamily = null;
                          _dirty = true;
                          _refreshPreviews();
                        });
                      },
              ),
            ),
          ),
          if (_fontUid != null)
            TextButton.icon(
              onPressed: !enabled ? null : _openFontImport,
              icon: const Icon(Icons.font_download_outlined),
              label: const Text('Manage custom font'),
            ),
          const SizedBox(height: 10),
          Text(
            'Bakery 12345',
            style: TextStyle(fontFamily: families[_englishFont], fontSize: 18),
          ),
          Text(
            '${_language.sample} 123',
            style: TextStyle(
              fontFamily: _customFamily ?? families[_regionalFont],
              fontSize: 18,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Fonts apply to the whole receipt. Save for this Branch to share your selection.',
            style: TextStyle(fontSize: 12),
          ),
          if (snapshot.hasError)
            Text('Font preview unavailable: ${snapshot.error}'),
        ],
      );
    },
  );

  Future<void> _pickLogo() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final brand = await _service.pickReceiptLogo(_brand());
      if (mounted && brand != null) {
        setState(() {
          _logoUid = brand.logoUid;
          _logoHash = brand.logoSha256;
          _logo = brand.logoBytes;
          _dirty = true;
          _refreshPreviews();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await _service.saveReceiptBranding(_brand());
      // Prime the complete local design before another device's media update.
      await BillPrinterConfig.resolveReceiptBranding(widget.database);
      if (mounted) {
        setState(() {
          _dirty = false;
          _message =
              'Saved for this branch. Other devices receive it through sync.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openConnection() async {
    final header = await BillPrinterConfig.resolveBusinessHeader(
      widget.database,
    );
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Printer Connection & Test')),
          body: PrintTestView(
            loadProfiles: _service.loadPrinterProfiles,
            saveProfile: (layout, profile) async {
              await _service.savePrinterProfile(layout, profile);
              await BillPrinterConfig.saveProfile(
                layout,
                profile,
                database: widget.database,
              );
            },
            authorize: _service.authorizePrinterSetup,
            businessName: header.businessName,
            branding: header.branding,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.tonalIcon(
          onPressed: _busy
              ? null
              : () async {
                  try {
                    await _openConnection();
                  } catch (error) {
                    if (mounted) setState(() => _error = '$error');
                  }
                },
          icon: const Icon(Icons.print_outlined),
          label: const Text('Printer Connection & Test'),
        ),
        const SizedBox(height: 20),
        _fontControls(),
        const SizedBox(height: 20),
        Text(
          'Branch receipt design',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        const Text(
          'Choose a header and footer for sales, purchases and other documents. '
          'The same branch design is used on every synced device.',
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1000
                ? 4
                : constraints.maxWidth >= 550
                ? 2
                : 1;
            final width = (constraints.maxWidth - 12 * (columns - 1)) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final design in ReceiptDesign.values)
                  SizedBox(
                    width: width,
                    child: Semantics(
                      selected: _design == design,
                      button: true,
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: _design == design
                                ? colors.primary
                                : colors.outlineVariant,
                            width: _design == design ? 2 : 1,
                          ),
                        ),
                        child: InkWell(
                          onTap: !_canEdit || _busy
                              ? null
                              : () => setState(() {
                                  _design = design;
                                  _dirty = true;
                                }),
                          child: Column(
                            children: [
                              Container(
                                height: 275,
                                color: Colors.white,
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                child: FutureBuilder<Uint8List>(
                                  future: _previews[design],
                                  builder: (context, snapshot) {
                                    if (snapshot.hasError) {
                                      return const Center(
                                        child: Text(
                                          'Preview unavailable',
                                          style: TextStyle(color: Colors.black),
                                        ),
                                      );
                                    }
                                    if (!snapshot.hasData) {
                                      return const Center(
                                        child: CircularProgressIndicator(),
                                      );
                                    }
                                    return Image.memory(
                                      snapshot.data!,
                                      fit: BoxFit.contain,
                                      semanticLabel:
                                          '${design.title} receipt preview',
                                    );
                                  },
                                ),
                              ),
                              ListTile(
                                dense: true,
                                title: Text(design.title),
                                trailing: Icon(
                                  _design == design
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: _design == design
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Text(
          'Customize ${_design.title}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          enabled: _canEdit && !_busy,
          maxLength: 140,
          onChanged: (_) => _edited(),
          decoration: const InputDecoration(
            labelText: 'Business name on print',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _subtitle,
          enabled: _canEdit && !_busy,
          maxLength: 160,
          onChanged: (_) => _edited(),
          decoration: const InputDecoration(
            labelText: 'Subtitle (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_logo != null)
              Image.memory(_logo!, width: 64, height: 64, fit: BoxFit.contain),
            OutlinedButton.icon(
              onPressed: !_canEdit || _busy ? null : _pickLogo,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_logoUid == null ? 'Upload logo' : 'Replace logo'),
            ),
            if (_logoUid != null)
              TextButton(
                onPressed: !_canEdit || _busy
                    ? null
                    : () => setState(() {
                        _logo = null;
                        _logoUid = null;
                        _logoHash = null;
                        _dirty = true;
                        _refreshPreviews();
                      }),
                child: const Text('Remove logo'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _footer,
          enabled: _canEdit && !_busy,
          maxLength: 240,
          maxLines: 2,
          onChanged: (_) => _edited(),
          decoration: const InputDecoration(
            labelText: 'Thank-you / footer message',
            border: OutlineInputBorder(),
          ),
        ),
        if (!_canEdit)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'An owner or manager with receipt settings access can change this design.',
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_error!, style: TextStyle(color: colors.error)),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_message!),
          ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: !_canEdit || _busy ? null : _save,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Save for this Branch'),
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _ReceiptFontImportPage extends StatefulWidget {
  const _ReceiptFontImportPage({required this.service, required this.brand});
  final AdministrationService service;
  final ReceiptBranding brand;
  @override
  State<_ReceiptFontImportPage> createState() => _ReceiptFontImportPageState();
}

class _ReceiptFontImportPageState extends State<_ReceiptFontImportPage> {
  ReceiptBranding? _selected;
  String? _family, _error;
  bool _busy = false;

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final brand = await widget.service.pickReceiptFont(widget.brand);
      if (brand == null) return;
      final family = await PrintEngine.registerReceiptFont(
        brand.customFontBytes!,
        requiredGlyph: ReceiptFont.forLanguage(brand.language).scriptGlyph,
      );
      if (mounted) {
        setState(() {
          _selected = brand;
          _family = family;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download() async {
    try {
      final opened = await launchUrl(
        Uri.https('fonts.google.com', '/', {'subset': 'tamil'}),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        throw StateError('Could not open the font download page.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Custom regional font')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Download a Unicode font for your selected regional language, then select its TTF or OTF file (up to 5 MB). '
          'If the download is a ZIP, extract it first.',
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _busy ? null : _download,
          icon: const Icon(Icons.download_outlined),
          label: const Text('Download fonts'),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _pick,
          icon: const Icon(Icons.file_open_outlined),
          label: const Text('Set downloaded font'),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.all(16),
            child: LinearProgressIndicator(),
          ),
        if (_selected != null) ...[
          const SizedBox(height: 20),
          Text(
            _selected!.customFontName!,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Text(
            '${widget.brand.language.sample} 123',
            style: TextStyle(fontFamily: _family, fontSize: 24),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _busy || _selected == null
              ? null
              : () => Navigator.pop(context, _selected),
          icon: const Icon(Icons.check),
          label: const Text('Use this font'),
        ),
        const SizedBox(height: 10),
        const Text(
          'After choosing the font, tap Save for this Branch. '
          'Other branch devices receive the font through sync, and keep their previous design until it is ready.',
        ),
      ],
    ),
  );
}
