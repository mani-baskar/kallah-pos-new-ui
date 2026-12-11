import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import 'print_engine.dart';
import 'printer_bluetooth_android.dart';
import 'printer_device_discovery.dart';
import 'printer_layout_renderer.dart';
import 'printer_models.dart';
import 'printer_service.dart';
import 'printer_usb_android.dart';

/// Interactive printer test console for both Mobile (Android/iOS) and
/// Desktop (Windows/macOS/Linux). Lets the user choose between Thermal POS
/// printers and Color / Canon printers, preview PDFs, and run live test prints.
class PrintTestView extends StatefulWidget {
  const PrintTestView({
    super.key,
    this.loadCapabilities = PrintEngine.capabilities,
    this.loadPrinters = PrintEngine.listPrinters,
    this.loadUsbPrinters = AndroidUsbPrinter.listPrinters,
    this.requestUsbPermission = AndroidUsbPrinter.requestPermission,
    this.loadBluetoothPrinters = AndroidBluetoothPrinter.listPairedPrinters,
    this.hasBluetoothPermission = AndroidBluetoothPrinter.hasPermission,
    this.requestBluetoothPermission = AndroidBluetoothPrinter.requestPermission,
    this.loadProfiles,
    this.saveProfile,
    this.authorize,
    this.businessName,
    this.branding,
    this.initialLayout,
    this.headerTitle,
    this.topBanner,
    this.onActiveSelectionChanged,
  });

  final Future<PrintingInfo> Function() loadCapabilities;
  final Future<List<DiscoveredPrinter>> Function() loadPrinters;
  final Future<List<UsbPrinterDevice>> Function() loadUsbPrinters;
  final Future<bool> Function(String endpoint) requestUsbPermission;
  final Future<List<BluetoothPrinterDevice>> Function() loadBluetoothPrinters;
  final Future<bool> Function() hasBluetoothPermission;
  final Future<bool> Function() requestBluetoothPermission;
  final Future<Map<PrinterLayout, PrinterProfile>> Function()? loadProfiles;
  final Future<void> Function(PrinterLayout, PrinterProfile?)? saveProfile;
  final OutputAuthorization? authorize;
  final String? businessName;
  final ReceiptBranding? branding;
  final PrinterLayout? initialLayout;
  final String? headerTitle;
  final Widget? topBanner;
  final void Function(PrinterLayout layout, PrinterProfile profile)?
      onActiveSelectionChanged;

  @override
  State<PrintTestView> createState() => _PrintTestViewState();
}

class _PrintTestViewState extends State<PrintTestView> {
  PrintingInfo _info = PrintingInfo.unavailable;
  List<DiscoveredPrinter> _printers = const [];
  List<UsbPrinterDevice> _usbPrinters = const [];
  List<BluetoothPrinterDevice> _btPrinters = const [];
  bool _btPermissionGranted = false;
  PrinterLayout _preset = PrinterLayout.thermal80;
  PrinterProfile _selected = PrinterProfile.dialog(PrinterLayout.thermal80);
  Map<PrinterLayout, PrinterProfile> _defaults = {};
  String _documentType = 'sales';
  Uint8List? _image;
  bool _firstRefresh = true;
  final _address = TextEditingController();
  final _port = TextEditingController(text: '9100');
  final _dots = TextEditingController(text: '576');

  bool get _hasDirectTarget => _selected.transport != PrinterTransport.systemDialog;
  DiscoveredPrinter? get _selectedPrinter {
    if (_selected.transport != PrinterTransport.systemQueue) return null;
    for (final printer in _printers) {
      if (printer.url == _selected.endpoint) return printer;
    }
    return null;
  }
  String? get _selectedUsbEndpoint =>
      _selected.transport == PrinterTransport.escposUsb ? _selected.endpoint : null;
  String? get _selectedBtAddress =>
      _selected.transport == PrinterTransport.escposBluetooth ? _selected.endpoint : null;
  bool _includeTamil = true;
  bool _includeColorStrip = true;
  bool _autoCut = true;
  bool _loadingPrinters = true;
  bool _busy = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialLayout != null) {
      _preset = widget.initialLayout!;
      _selected = PrinterProfile.dialog(_preset);
    }
    _refreshPrinters();
  }

  void _notifySelection() {
    widget.onActiveSelectionChanged?.call(
      _preset,
      _selected.copyWith(autoCut: _autoCut),
    );
  }

  @override
  void dispose() {
    _address.dispose();
    _port.dispose();
    _dots.dispose();
    super.dispose();
  }

  Future<void> _authorizeTestPrint() async {
    await widget.authorize?.call();
  }

  PrinterProfile _resolve() => PrinterService.resolve(
    layout: _preset, defaults: _defaults, installed: _printers,
  );

  PrinterProfile _outputProfile() {
    final direct =
        _selected.transport == PrinterTransport.escposNetwork ||
        _selected.transport == PrinterTransport.escposUsb ||
        _selected.transport == PrinterTransport.escposBluetooth;
    final profile = _selected.copyWith(
      autoCut: _autoCut,
      printableDots: direct ? int.tryParse(_dots.text.trim()) ?? -1 : null,
    );
    profile.validate();
    return profile;
  }

  void _updateNetworkFields() {
    _dots.text = _preset.isThermal ? _preset.defaultDots.toString() : '';
    if (_selected.transport == PrinterTransport.escposNetwork) {
      _address.text = _selected.endpoint;
      _port.text = _selected.port.toString();
      _dots.text = _selected.dots.toString();
    } else if (_selected.transport == PrinterTransport.escposUsb ||
        _selected.transport == PrinterTransport.escposBluetooth) {
      _dots.text = _selected.dots.toString();
    }
  }

  Future<void> _refreshPrinters() async {
    setState(() {
      _loadingPrinters = true;
      _statusMessage = null;
      _statusIsError = false;
    });
    try {
      await _authorizeTestPrint();
      final info = await widget.loadCapabilities();
      final printers = await widget.loadPrinters();
      List<UsbPrinterDevice> usbPrinters = const [];
      try {
        usbPrinters = await widget.loadUsbPrinters();
      } catch (_) {
        usbPrinters = const [];
      }
      bool btPerm = false;
      List<BluetoothPrinterDevice> btPrinters = const [];
      try {
        btPerm = await widget.hasBluetoothPermission();
        if (btPerm) {
          btPrinters = await widget.loadBluetoothPrinters();
        }
      } catch (_) {
        btPrinters = const [];
      }
      final profiles = await widget.loadProfiles?.call();
      if (!mounted) return;
      setState(() {
        _info = info;
        _printers = printers;
        _usbPrinters = usbPrinters;
        _btPermissionGranted = btPerm;
        _btPrinters = btPrinters;
        if (profiles != null) _defaults = Map.of(profiles);
        if (_firstRefresh && _defaults.isEmpty && widget.initialLayout == null) {
          final usable = printers.where((p) =>
              p.isAvailable && p.category != PrinterCategory.virtualPdf);
          if (usable.isNotEmpty) {
            _preset = usable.first.category == PrinterCategory.thermal
                ? PrinterLayout.thermal80 : PrinterLayout.a4Color;
          } else if (usbPrinters.isNotEmpty || btPrinters.isNotEmpty) {
            _preset = PrinterLayout.thermal80;
          }
        }
        _firstRefresh = false;
        _selected = _resolve();
        _autoCut = _selected.autoCut;
        // Auto-select first detected USB or Bluetooth printer when no OS queue/default exists.
        if (_selected.transport == PrinterTransport.systemDialog && _preset.isThermal) {
          if (usbPrinters.isNotEmpty) {
            final firstUsb = usbPrinters.first;
            _selected = PrinterProfile.usb(
              layout: _preset,
              name: firstUsb.displayLabel,
              endpoint: firstUsb.endpoint,
              autoCut: _autoCut,
            );
          } else if (btPrinters.isNotEmpty) {
            final firstBt = btPrinters.first;
            _selected = PrinterProfile.bluetooth(
              layout: _preset,
              name: firstBt.displayLabel,
              address: firstBt.address,
              autoCut: _autoCut,
            );
          }
        }
        _updateNetworkFields();
        _loadingPrinters = false;
      });
      _notifySelection();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingPrinters = false;
        _printers = const [];
        _usbPrinters = const [];
        _btPrinters = const [];
        _statusMessage = 'Could not inspect printers: $error';
        _statusIsError = true;
      });
    }
  }

  Future<void> _grantBluetoothAndScan() => _manage(() async {
    final granted = await widget.requestBluetoothPermission();
    if (!granted) {
      throw StateError(
        'Bluetooth permission denied. Allow Nearby Devices permission to list paired Bluetooth printers.',
      );
    }
    final btPrinters = await widget.loadBluetoothPrinters();
    if (mounted) {
      setState(() {
        _btPermissionGranted = true;
        _btPrinters = btPrinters;
      });
    }
    return btPrinters.isEmpty
        ? 'Bluetooth allowed. Pair your thermal printer in Android Bluetooth Settings, then tap Refresh Printers.'
        : 'Found ${btPrinters.length} paired Bluetooth device(s). Tap your printer below.';
  });

  Future<void> _selectBluetoothPrinter(BluetoothPrinterDevice bt) => _manage(() async {
    final targetLayout = _preset.isThermal ? _preset : PrinterLayout.thermal80;
    final parsedDots = int.tryParse(_dots.text.trim());
    final dots = (parsedDots != null &&
            parsedDots >= 128 &&
            parsedDots <= 1024 &&
            parsedDots % 8 == 0)
        ? parsedDots
        : targetLayout.defaultDots;
    final profile = PrinterProfile.bluetooth(
      layout: targetLayout,
      name: bt.displayLabel,
      address: bt.address,
      printableDots: dots,
      autoCut: _autoCut,
    );
    profile.validate();
    if (mounted) {
      setState(() {
        _preset = targetLayout;
        _selected = profile;
        _updateNetworkFields();
      });
      _notifySelection();
    }
    return 'Bluetooth printer ${bt.displayLabel} (${bt.address}) selected for ${targetLayout.title}.';
  });

  Future<void> _selectUsbPrinter(UsbPrinterDevice usb) => _manage(() async {
    final targetLayout = _preset.isThermal ? _preset : PrinterLayout.thermal80;
    final granted = usb.hasPermission
        ? true
        : await widget.requestUsbPermission(usb.endpoint);
    if (!granted) {
      throw StateError(
        'USB access denied for ${usb.displayLabel}. Tap again and press Allow on the Android USB popup.',
      );
    }
    final parsedDots = int.tryParse(_dots.text.trim());
    final dots = (parsedDots != null &&
            parsedDots >= 128 &&
            parsedDots <= 1024 &&
            parsedDots % 8 == 0)
        ? parsedDots
        : targetLayout.defaultDots;
    final profile = PrinterProfile.usb(
      layout: targetLayout,
      name: usb.displayLabel,
      endpoint: usb.endpoint,
      printableDots: dots,
      autoCut: _autoCut,
    );
    profile.validate();
    List<UsbPrinterDevice> refreshed = _usbPrinters;
    try {
      refreshed = await widget.loadUsbPrinters();
    } catch (_) {}
    if (mounted) {
      setState(() {
        _preset = targetLayout;
        _usbPrinters = refreshed;
        _selected = profile;
        _updateNetworkFields();
      });
      _notifySelection();
    }
    return 'USB printer ${usb.displayLabel} (${usb.endpoint}) ready for ${targetLayout.title}.';
  });

  void _chooseLayout(PrinterLayout layout) {
    setState(() {
      _preset = layout;
      _selected = _resolve();
      _autoCut = _selected.autoCut;
      _updateNetworkFields();
      _statusMessage = null;
      _statusIsError = false;
    });
    _notifySelection();
  }

  void _selectPrinter(DiscoveredPrinter printer) {
    if (_busy || _loadingPrinters || !printer.isAvailable) return;
    if (printer.category == PrinterCategory.virtualPdf) {
      setState(() {
        _selected = PrinterProfile.dialog(_preset);
        _statusMessage = 'Use the system print dialog to save as PDF.';
        _statusIsError = false;
      });
      _notifySelection();
      return;
    }
    setState(() {
      if (!_preset.matches(printer)) {
        _preset = printer.category == PrinterCategory.thermal
            ? PrinterLayout.thermal80 : PrinterLayout.a4Color;
      }
      _selected = PrinterProfile.queue(_preset, printer);
      _updateNetworkFields();
      _statusMessage = 'Selected ${printer.name} for ${_preset.title}';
      _statusIsError = false;
    });
    _notifySelection();
  }

  Future<void> _manage(Future<String> Function() operation) async {
    if (_busy || _loadingPrinters) return;
    setState(() { _busy = true; _statusMessage = null; _statusIsError = false; });
    try {
      await _authorizeTestPrint();
      final message = await operation();
      if (mounted) setState(() => _statusMessage = message);
    } catch (e) {
      if (mounted) setState(() {
        _statusMessage = e.toString();
        _statusIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectNetwork() => _manage(() async {
    final profile = PrinterProfile(
      layout: _preset, transport: PrinterTransport.escposNetwork,
      name: 'ESC/POS ${_address.text.trim()}',
      endpoint: _address.text.trim(),
      port: int.tryParse(_port.text.trim()) ?? -1,
      printableDots: int.tryParse(_dots.text.trim()) ?? -1,
      autoCut: _autoCut,
    );
    profile.validate();
    await PrinterDeviceDiscovery.probe(profile);
    if (mounted) {
      setState(() => _selected = profile);
      _notifySelection();
    }
    return 'Port reachable. Verify this is your ESC/POS printer before printing.';
  });

  Future<void> _remember({bool remove = false}) => _manage(() async {
    final profile = remove ? null : _outputProfile();
    profile?.validate();
    await widget.saveProfile?.call(_preset, profile);
    if (!mounted) return 'Cancelled';
    setState(() {
      if (profile == null) {
        _defaults.remove(_preset);
        _selected = _resolve();
        _updateNetworkFields();
      } else {
        _defaults[_preset] = profile;
        _selected = profile;
      }
    });
    _notifySelection();
    return remove ? 'Default removed' : widget.saveProfile == null
        ? 'Added for this test session' : 'Device-local layout default saved';
  });

  Future<void> _pickImage() => _manage(() async {
    final picked = await FilePicker.pickFiles(type: FileType.image);
    if (picked.isEmpty) return 'Selection cancelled';
    final bytes = await picked.first.readAsBytes();
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
      throw ArgumentError('Select an image under 10 MB');
    }
    if (mounted) setState(() => _image = bytes);
    return 'Image selected. Preview before printing.';
  });

  Future<Uint8List> _generatePdf() => _image != null
      ? PrinterLayoutRenderer.imagePdf(_image!, _preset)
      : PrinterLayoutRenderer.sample(
        layout: _preset, documentType: _documentType,
        includeTamil: _includeTamil, includeColorStrip: _includeColorStrip,
        targetPrinterName: _selected.name,
        businessName: widget.businessName,
        branding: widget.branding,
      );

  String get _jobBaseName {
    final clean = (widget.businessName ?? '')
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return clean.isEmpty ? 'Print_Test_${_preset.name}' : '${clean}_Test_${_preset.name}';
  }

  Future<void> _runPrint({bool forceSystemDialog = false}) => _manage(() async {
    final profile = forceSystemDialog
        ? PrinterProfile.dialog(_preset)
        : _outputProfile();
    if (profile.transport == PrinterTransport.escposNetwork) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm thermal printer'),
          content: Text('Send ${_preset.title} to ${profile.endpoint}:${profile.port}? '
              'Use only with a compatible ESC/POS printer.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Print')),
          ],
        ),
      );
      if (confirm != true || !mounted) return 'Cancelled';
    }
    final bytes = await _generatePdf();
    final ok = await PrinterService.submit(
      layout: _preset, profile: profile, bytes: bytes,
      name: _jobBaseName,
      authorize: _authorizeTestPrint,
    );
    return ok
        ? 'Submitted to ${profile.name}. Verify the physical paper output.'
        : 'Print cancelled or not submitted.';
  });

  Future<void> _runPreview() => _manage(() async {
    final bytes = await _generatePdf();
    if (!mounted) return 'Cancelled';
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text('Print Test · ${_preset.title}')),
        body: PdfPreview(
          initialPageFormat: PrinterLayoutRenderer.finiteFormat(_preset),
          canChangePageFormat: false, canChangeOrientation: false,
          allowSharing: false, allowPrinting: false,
          build: (_) async { await _authorizeTestPrint(); return bytes; },
        ),
      ),
    ));
    return 'Preview closed. Use Print Now to submit to the selected printer.';
  });

  Future<void> _runSavePdf() async {
    if (_busy || _loadingPrinters) return;
    setState(() {
      _busy = true;
      _statusMessage = 'Saving ${_preset.title} PDF...';
      _statusIsError = false;
    });
    try {
      await _authorizeTestPrint();
      final bytes = await _generatePdf();
      final saved = await PrintEngine.savePdf(
        bytes: bytes,
        name: _jobBaseName,
        authorize: _authorizeTestPrint,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusIsError = false;
        _statusMessage = saved
            ? 'Saved ${_preset.title} test PDF.'
            : 'Save cancelled.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusIsError = true;
        _statusMessage = 'Save failed: $error';
      });
    }
  }

  IconData _categoryIcon(PrinterCategory category) => switch (category) {
    PrinterCategory.thermal => Icons.receipt_long_outlined,
    PrinterCategory.colorOrStandard => Icons.print_outlined,
    PrinterCategory.virtualPdf => Icons.picture_as_pdf_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final platformName = defaultTargetPlatform.name.toUpperCase();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.topBanner != null) ...[
                widget.topBanner!,
                const SizedBox(height: 14),
              ],
              // Header & Platform Capabilities
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.print_rounded, color: colors.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.headerTitle ?? 'Printer Setup & Test',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _loadingPrinters || _busy
                                ? null
                                : _refreshPrinters,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Refresh Printers'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _CapabilityChip(
                            label: 'Platform: $platformName',
                            active: true,
                          ),
                          _CapabilityChip(
                            label: 'Printer List',
                            active: _info.canListPrinters,
                          ),
                          _CapabilityChip(
                            label: 'Direct Print',
                            active: _info.directPrint,
                          ),
                          _CapabilityChip(
                            label: 'System Dialog',
                            active: _info.canPrint,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Step 1: Connected Printers Selector
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '1. Choose Target Printer (Thermal / Canon Color / PDF)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (_loadingPrinters)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_info.canListPrinters) ...[
                        if (_printers.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'No installed printers detected on this device. Connect your Thermal or Canon printer and tap Refresh Printers, or use System Print Dialog.',
                            ),
                          )
                        else
                          Column(
                            children: [
                              for (final p in _printers)
                                _PrinterTile(
                                  printer: p,
                                  selected: _selectedPrinter?.url == p.url,
                                  icon: _categoryIcon(p.category),
                                  onTap: () => _selectPrinter(p),
                                ),
                            ],
                          ),
                      ] else ...[
                        if (_usbPrinters.isNotEmpty) ...[
                          Text(
                            'Connected USB Printers (OTG)',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final usb in _usbPrinters)
                            Card(
                              elevation: 0,
                              margin: const EdgeInsets.only(bottom: 8),
                              color: _selectedUsbEndpoint == usb.endpoint
                                  ? colors.primaryContainer.withValues(alpha: 0.45)
                                  : colors.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: _selectedUsbEndpoint == usb.endpoint
                                      ? colors.primary
                                      : colors.outlineVariant,
                                ),
                              ),
                              child: ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.usb_rounded,
                                  color: _selectedUsbEndpoint == usb.endpoint
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                title: Text(
                                  usb.displayLabel,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'USB ${usb.endpoint} · '
                                  '${usb.isPrinterClass ? "USB Printer" : "USB Serial/Bulk"} · '
                                  '${usb.hasPermission ? "Permission Granted" : "Tap to allow USB"}',
                                ),
                                trailing: _selectedUsbEndpoint == usb.endpoint
                                    ? Icon(Icons.check_circle, color: colors.primary)
                                    : const Icon(Icons.chevron_right),
                                onTap: _busy ? null : () => _selectUsbPrinter(usb),
                              ),
                            ),
                        ] else if (_btPrinters.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer.withValues(
                                alpha: 0.45,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.usb_outlined,
                                  color: colors.secondary,
                                ),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    'No USB OTG or paired Bluetooth printer detected yet. Connect via OTG cable or pair your printer in Android Bluetooth Settings, then tap Refresh Printers.',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (_btPrinters.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Paired Bluetooth Printers',
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final bt in _btPrinters)
                            Card(
                              elevation: 0,
                              margin: const EdgeInsets.only(bottom: 8),
                              color: _selectedBtAddress == bt.address
                                  ? colors.primaryContainer.withValues(alpha: 0.45)
                                  : colors.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: _selectedBtAddress == bt.address
                                      ? colors.primary
                                      : colors.outlineVariant,
                                ),
                              ),
                              child: ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.bluetooth_connected_rounded,
                                  color: _selectedBtAddress == bt.address
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                ),
                                title: Text(
                                  bt.displayLabel,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'BT ${bt.address} · '
                                  '${bt.isPrinterClass ? "Bluetooth Printer" : "Paired Bluetooth Device"}',
                                ),
                                trailing: _selectedBtAddress == bt.address
                                    ? Icon(Icons.check_circle, color: colors.primary)
                                    : const Icon(Icons.chevron_right),
                                onTap: _busy ? null : () => _selectBluetoothPrinter(bt),
                              ),
                            ),
                        ] else if (!_btPermissionGranted &&
                            AndroidBluetoothPrinter.isSupported) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _grantBluetoothAndScan,
                            icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                            label: const Text('Allow Bluetooth to Find Paired Printers'),
                          ),
                        ],
                      ],
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _busy || _loadingPrinters ? null : () => setState(() {
                          _selected = PrinterProfile.dialog(_preset);
                        }),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Select System Print Dialog'),
                      ),
                      if (_preset.isThermal) ...[
                        const Divider(),
                        TextField(
                          key: const ValueKey('printer-printable-dots'),
                          controller: _dots,
                          enabled: !_busy && !_loadingPrinters,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Printable width (dots)',
                            helperText: 'Default: ${_preset.defaultDots} dots for ${_preset.title}. '
                                '128-1024, in multiples of 8. Used for direct Bluetooth/USB/LAN printing.',
                            helperMaxLines: 3,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text('Direct LAN / Wi-Fi ESC/POS', style: theme.textTheme.titleSmall),
                        const Text('Use the IP from your thermal printer self-test. A reachable port is not proof of printer compatibility.'),
                        TextField(controller: _address, enabled: !_busy && !_loadingPrinters,
                          decoration: const InputDecoration(labelText: 'Printer IPv4 address',
                            hintText: '192.168.1.100')),
                        TextField(controller: _port,
                            enabled: !_busy && !_loadingPrinters,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'TCP port')),
                        OutlinedButton.icon(
                          onPressed: _busy || _loadingPrinters ? null : _selectNetwork,
                          icon: const Icon(Icons.add_link),
                          label: const Text('Check & select network printer'),
                        ),
                      ],
                      Text('Selected: ${_selected.name} · ${_preset.title}'),
                      Text('Saved default: ${_defaults[_preset]?.name ?? "Not set"}'),
                      Wrap(spacing: 8, children: [
                        OutlinedButton(
                          onPressed: _busy || _loadingPrinters ? null : () => _remember(),
                          child: Text(widget.saveProfile == null
                              ? 'Add for this session' : 'Save layout default'),
                        ),
                        if (_defaults.containsKey(_preset))
                          TextButton(
                            onPressed: _busy || _loadingPrinters ? null : () => _remember(remove: true),
                            child: const Text('Remove default'),
                          ),
                      ]),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Step 2: Paper & Layout Mode
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '2. Select Paper & Layout Format',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final preset in PrinterLayout.values)
                            ChoiceChip(
                              key: ValueKey('print-preset-${preset.name}'),
                              selected: _preset == preset,
                              avatar: Icon(
                                preset.isThermal
                                    ? Icons.receipt_long_outlined
                                    : Icons.palette_outlined,
                                size: 18,
                              ),
                              label: Text(
                                preset.title,
                              ),
                              onSelected: _busy || _loadingPrinters
                                  ? null
                                  : (_) => _chooseLayout(preset),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _documentType,
                        decoration: const InputDecoration(labelText: 'Sample document'),
                        items: const [
                          DropdownMenuItem(value: 'sales', child: Text('Sales bill')),
                          DropdownMenuItem(value: 'purchase', child: Text('Purchase invoice')),
                          DropdownMenuItem(value: 'supplier', child: Text('Supplier statement')),
                        ],
                        onChanged: _busy || _loadingPrinters ? null : (v) {
                          if (v != null) setState(() { _documentType = v; _image = null; });
                        },
                      ),
                      Wrap(spacing: 8, children: [
                        OutlinedButton(onPressed: _busy || _loadingPrinters ? null : _pickImage,
                          child: const Text('Choose image')),
                        if (_image != null)
                          TextButton(onPressed: _busy ? null : () => setState(() => _image = null),
                            child: const Text('Use sample document')),
                      ]),
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          FilterChip(
                            label: const Text('Include Tamil + ₹ Text'),
                            selected: _includeTamil,
                            onSelected: _busy
                                ? null
                                : (v) => setState(() => _includeTamil = v),
                          ),
                          if (_preset.isThermal)
                            FilterChip(
                              label: const Text('Auto Cut Paper'),
                              selected: _autoCut,
                              onSelected: _busy
                                  ? null
                                  : (v) {
                                      setState(() => _autoCut = v);
                                      _notifySelection();
                                    },
                            ),
                          if (!_preset.isThermal)
                            FilterChip(
                              label: const Text('Color Calibration Strip'),
                              selected: _includeColorStrip,
                              onSelected: _busy
                                  ? null
                                  : (v) =>
                                      setState(() => _includeColorStrip = v),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Step 3: Action Buttons
              Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            key: const ValueKey('print-test-primary-button'),
                            onPressed: _busy || _loadingPrinters ? null : () => _runPrint(),
                            icon: _busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.print),
                            label: Text(
                              _hasDirectTarget
                                  ? 'Print to ${_selected.name}'
                                  : 'Print Now (${_preset.title})',
                            ),
                          ),
                          if (_info.canPrint)
                            OutlinedButton.icon(
                              key: const ValueKey('print-test-dialog-button'),
                              onPressed: _busy
                                  ? null
                                  : () => _runPrint(forceSystemDialog: true),
                              icon: const Icon(Icons.tune_outlined, size: 18),
                              label: const Text('System Print Dialog'),
                            ),
                          OutlinedButton.icon(
                            key: const ValueKey('print-test-preview-button'),
                            onPressed: _busy || _loadingPrinters ? null : _runPreview,
                            icon: const Icon(
                              Icons.visibility_outlined,
                              size: 18,
                            ),
                            label: const Text('Preview PDF'),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('print-test-save-button'),
                            onPressed: _busy || _loadingPrinters ? null : _runSavePdf,
                            icon: const Icon(
                              Icons.download_outlined,
                              size: 18,
                            ),
                            label: const Text('Save PDF'),
                          ),
                        ],
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _statusIsError
                                ? colors.errorContainer
                                : colors.primaryContainer.withValues(
                                    alpha: 0.55,
                                  ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              color: _statusIsError
                                  ? colors.onErrorContainer
                                  : colors.onPrimaryContainer,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CapabilityChip extends StatelessWidget {
  const _CapabilityChip({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active
            ? colors.primaryContainer.withValues(alpha: 0.6)
            : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            active ? Icons.check_circle_outline : Icons.info_outline,
            size: 14,
            color: active ? colors.primary : colors.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrinterTile extends StatelessWidget {
  const _PrinterTile({
    required this.printer,
    required this.selected,
    required this.icon,
    required this.onTap,
  });

  final DiscoveredPrinter printer;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? colors.primaryContainer.withValues(alpha: 0.45)
                : colors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? colors.primary : colors.onSurfaceVariant,
                size: 20,
              ),
              const SizedBox(width: 10),
              Icon(icon, color: colors.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      printer.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (printer.model != null && printer.model!.isNotEmpty)
                      Text(
                        printer.model!,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  _MiniTag(
                    label: printer.category.badgeLabel,
                    bg: colors.secondaryContainer,
                    fg: colors.onSecondaryContainer,
                  ),
                  if (printer.isDefault)
                    _MiniTag(
                      label: 'Default',
                      bg: colors.primaryContainer,
                      fg: colors.onPrimaryContainer,
                    ),
                  if (!printer.isAvailable)
                    _MiniTag(
                      label: 'Offline',
                      bg: colors.errorContainer,
                      fg: colors.onErrorContainer,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}
