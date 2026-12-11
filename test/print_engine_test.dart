import 'package:app_kallah_pos/core/common/regional_name_service.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:app_kallah_pos/core/common/print/bill_printer_config.dart';
import 'package:app_kallah_pos/core/common/print/print_engine.dart';
import 'package:app_kallah_pos/core/common/print/printer_models.dart';
import 'package:app_kallah_pos/core/common/print/printer_service.dart';
import 'package:app_kallah_pos/core/common/print/printer_layout_renderer.dart';
import 'package:app_kallah_pos/core/common/print/printer_bluetooth_android.dart';
import 'package:app_kallah_pos/core/common/print/printer_escpos_adapter.dart';
import 'package:app_kallah_pos/core/common/print/printer_usb_android.dart';
import 'package:app_kallah_pos/core/common/print/print_test_view.dart';
import 'package:app_kallah_pos/core/common/test_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Every regional script renders offline and saved names honor branch print mode', () async {
    const samples = {'ta':'பன்','hi':'बन','ml':'ബൺ','te':'బన్','kn':'ಬನ್','mr':'बन','bn':'বান'};
    for(final language in RegionalLanguage.values) {
      final brand=ReceiptBranding(design:ReceiptDesign.classicClean,businessName:'Bakery',language:language,nameMode:NameDisplayMode.regional);
      final item=ReceiptLineItem(name:'Bun',qty:'1',rate:'10',amount:'10',regionalNamesSnapshot:jsonEncode(samples));
      expect(item.displayName(brand),samples[language.code]);
      final bytes=await PrintEngine.receiptPdf(shopName:'Bakery',invoiceNo:'1',dateTimeText:'Today',paymentMode:'CASH',items:[item],subtotalText:'10',taxText:'0',grandTotalText:'10',branding:brand);
      expect(bytes.length,greaterThan(1000));
      expect(brand.withLogoBytes(null).language,language);
      expect(ReceiptBranding.fromTemplate(brand.toTemplatePatch()).nameMode,NameDisplayMode.regional);
    }
  });

  test(
    'Bundled receipt fonts validate and reject malformed or legacy Tamil input',
    () async {
      for (final font in ReceiptFont.values) {
        final bytes = await PrintEngine.bundledReceiptFont(font);
        ReceiptFont.validateBytes(bytes, requiredGlyph: font.scriptGlyph);
      }
      final latin = await PrintEngine.bundledReceiptFont(ReceiptFont.lato);
      expect(
        () => ReceiptFont.validateBytes(latin, requireTamil: true),
        throwsFormatException,
      );
      expect(
        () => ReceiptFont.validateBytes(Uint8List(12)),
        throwsFormatException,
      );
      expect(
        () => ReceiptFont.validateBytes(Uint8List(ReceiptFont.maxBytes + 1)),
        throwsFormatException,
      );
      final invalid = Uint8List.fromList(
        await PrintEngine.bundledReceiptFont(ReceiptFont.notoSansTamil),
      );
      ByteData.sublistView(invalid).setUint32(12 + 8, invalid.length + 1);
      expect(
        () => ReceiptFont.validateBytes(invalid, requireTamil: true),
        throwsFormatException,
      );
    },
  );

  test('Font selections render distinct glyphs and concurrent documents keep their own fonts', () async {
    Future<String> pixels(
      ReceiptFont english,
      ReceiptFont regional,
      String text, {
      bool bold = false,
    }) => PrintEngine.withReceiptFonts(
      ReceiptBranding(
        design: ReceiptDesign.classicClean,
        businessName: 'Bakery',
        englishFont: english,
        regionalFont: regional,
      ),
      () async {
        final widget = await PrintEngine.localText(
          text,
          size: 16,
          maxWidth: 280,
          bold: bold,
        );
        expect(widget, isA<pw.Image>());
        return base64Encode(
          ((widget as pw.Image).image as pw.MemoryImage).bytes,
        );
      },
    );
    const text = 'Bakery Invoice 123';
    final english = ReceiptFont.values
        .where((font) => !font.isRegional)
        .toList();
    final serial = [
      for (final font in english)
        await pixels(font, ReceiptFont.notoSansTamil, text),
    ];
    expect(
      serial.toSet().length,
      4,
      reason: 'Every English choice must change rendered glyphs',
    );
    final concurrent = await Future.wait([
      for (final font in english) pixels(font, ReceiptFont.notoSansTamil, text),
    ]);
    expect(concurrent, serial);
    final regional = await Future.wait([
      pixels(ReceiptFont.roboto, ReceiptFont.notoSansTamil, 'தமிழ் எழுத்து'),
      pixels(ReceiptFont.roboto, ReceiptFont.notoSerifTamil, 'தமிழ் எழுத்து'),
    ]);
    expect(regional.toSet().length, 2);
    expect(
      await pixels(
        ReceiptFont.roboto,
        ReceiptFont.notoSansTamil,
        text,
        bold: true,
      ),
      isNot(serial.first),
    );
    expect(
      await pixels(
        ReceiptFont.roboto,
        ReceiptFont.notoSansTamil,
        'தமிழ் எழுத்து',
        bold: true,
      ),
      isNot(regional.first),
    );
    expect(
      await PrintEngine.localText(text),
      isA<pw.Text>(),
      reason: 'No document font leaks to legacy prints',
    );
  });

  test(
    'Every English and Tamil combination prints on narrow and sheet layouts',
    () async {
      for (final english in ReceiptFont.values.where(
        (font) => !font.isRegional,
      )) {
        for (final regional in ReceiptFont.values.where(
          (font) => font.isRegional,
        )) {
          for (final layout in [
            PrinterLayout.thermal58,
            PrinterLayout.thermal80,
            PrinterLayout.a5Color,
          ]) {
            final pdf = await PrinterLayoutRenderer.sample(
              layout: layout,
              documentType: 'sales',
              includeTamil: true,
              includeColorStrip: false,
              branding: ReceiptBranding(
                design: ReceiptDesign.cafeCurve,
                businessName: 'KPS Bakery · தமிழ்',
                subtitle: 'Fresh bakes',
                englishFont: english,
                regionalFont: regional,
              ),
            );
            PrintEngine.validatePdf(pdf);
          }
        }
      }
    },
  );

  test('Branch typography serializes only small references and survives asset copies', () {
    final brand = ReceiptBranding(
      design: ReceiptDesign.minimalRibbon,
      businessName: 'Bakery',
      englishFont: ReceiptFont.montserrat,
      regionalFont: ReceiptFont.notoSerifTamil,
      customFontUid: 'font-branch-version',
      customFontSha256: 'a' * 64,
      customFontName: 'Tamil custom',
      customFontBytes: Uint8List.fromList([1, 2, 3]),
    );
    final restored = ReceiptBranding.fromTemplate(brand.toTemplatePatch());
    expect(restored.englishFont, ReceiptFont.montserrat);
    expect(restored.customFontUid, brand.customFontUid);
    expect(restored.customFontBytes, isNull);
    expect(jsonEncode(brand.toTemplatePatch()).length, lessThan(1024));
    expect(
      brand.withLogoBytes(Uint8List(1)).customFontBytes,
      same(brand.customFontBytes),
    );
    expect(brand.withFontBytes(null).englishFont, ReceiptFont.montserrat);
    expect(
      const ReceiptBranding(
        design: ReceiptDesign.classicClean,
        businessName: 'Legacy',
      ).hasTypography,
      isFalse,
    );
  });

  test('Dark receipt logo follows alpha with a thin white contour', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawCircle(
      const Offset(32, 32),
      16,
      Paint()..color = const Color(0xff1f5599),
    );
    canvas.drawCircle(
      const Offset(32, 32),
      8,
      Paint()..blendMode = BlendMode.clear,
    );
    final picture = recorder.endRecording();
    final original = await picture.toImage(64, 64);
    final source = (await original.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    original.dispose();
    picture.dispose();
    final prepared = await PrintEngine.prepareReceiptLogo(
      source,
      darkBackground: true,
    );
    final codec = await ui.instantiateImageCodec(prepared);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
        .buffer
        .asUint8List();
    List<int> pixel(int x, int y) =>
        rgba.sublist((y * image.width + x) * 4, (y * image.width + x + 1) * 4);
    expect(pixel(8, 8)[3], 0, reason: 'No rectangular white backing');
    expect(pixel(96, 96)[3], 0, reason: 'Transparent logo holes stay open');
    expect(pixel(128, 96), [
      31,
      85,
      153,
      255,
    ], reason: 'Original color retained');
    expect(pixel(144, 96), [255, 255, 255, 255], reason: 'White outer contour');
    expect(pixel(150, 96)[3], 0, reason: 'Contour stays thin');
    image.dispose();
  });

  test(
    'Logo preparation preserves light headers and image proportions',
    () async {
      for (final size in [const Size(80, 20), const Size(20, 80)]) {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          Offset.zero & size,
          Paint()..color = const Color(0xffcc2211),
        );
        final picture = recorder.endRecording();
        final original = await picture.toImage(
          size.width.toInt(),
          size.height.toInt(),
        );
        final source = (await original.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        original.dispose();
        picture.dispose();
        expect(
          await PrintEngine.prepareReceiptLogo(source, darkBackground: false),
          same(source),
        );
        final prepared = await PrintEngine.prepareReceiptLogo(
          source,
          darkBackground: true,
        );
        final codec = await ui.instantiateImageCodec(prepared);
        final image = (await codec.getNextFrame()).image;
        codec.dispose();
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        List<int> pixel(int x, int y) => rgba.sublist(
          (y * image.width + x) * 4,
          (y * image.width + x + 1) * 4,
        );
        expect(pixel(96, 96), [204, 34, 17, 255]);
        expect(pixel(8, 8)[3], 0);
        expect(size.width > size.height ? pixel(20, 96) : pixel(96, 20), [
          204,
          34,
          17,
          255,
        ]);
        expect(
          (size.width > size.height ? pixel(96, 65) : pixel(65, 96))[3],
          0,
          reason: 'Wide and tall logos keep their aspect ratio',
        );
        image.dispose();
      }
    },
  );

  test(
    'Four branch designs render sales and purchase on all supported papers',
    () async {
      expect(ReceiptDesign.cafeCurve.title, 'Caf\u00e9 Curve');
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawCircle(const Offset(32, 32), 30, Paint()..color = Colors.blue);
      final picture = recorder.endRecording();
      final image = await picture.toImage(64, 64);
      final logo = (await image.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      image.dispose();
      picture.dispose();
      final output = Platform.environment['KALLAH_PRINT_QA_DIR'];
      final qaFont = File(r'C:\Windows\Fonts\Nirmala.ttf');
      if (output != null && await qaFont.exists()) {
        await (FontLoader('Ahem')..addFont(
              Future.value(ByteData.sublistView(await qaFont.readAsBytes())),
            ))
            .load();
      }
      if (output != null) await Directory(output).create(recursive: true);
      for (final design in ReceiptDesign.values) {
        final brand = ReceiptBranding(
          design: design,
          businessName: 'My Bakery',
          subtitle: 'Bakery - Tea - Snacks',
          footer: 'Thank You!',
          logoBytes: logo,
        );
        for (final layout in PrinterLayout.values) {
          final sales = await BillPrinterConfig.buildBillPdf(
            layout: layout,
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
          PrintEngine.validatePdf(sales);
          final purchase = await PrinterLayoutRenderer.sample(
            layout: layout,
            documentType: 'purchase',
            includeTamil: true,
            includeColorStrip: false,
            businessName: brand.businessName,
            branding: brand,
          );
          PrintEngine.validatePdf(purchase);
          if (output != null) {
            await File('$output/${design.name}_${layout.name}.pdf')
                .writeAsBytes(sales);
            await File('$output/${design.name}_${layout.name}_purchase.pdf')
                .writeAsBytes(purchase);
          }
        }
      }
    },
  );

  test(
    'Purchase invoice four-column table fits the narrow 58mm printer',
    () async {
      final pdf = await PrinterLayoutRenderer.render(
        layout: PrinterLayout.thermal58,
        branding: const ReceiptBranding(
          design: ReceiptDesign.chefFrame,
          businessName: 'My Bakery',
        ),
        template: const PrintTemplate(
          title: 'Purchase Invoice',
          columns: [
            PrintColumn('item', 'Item', weight: 3),
            PrintColumn('qty', 'Qty', weight: 1.25, right: true),
            PrintColumn('rate', 'Rate', weight: 2, right: true),
            PrintColumn('amount', 'Amount', weight: 2, right: true),
          ],
        ),
        data: const PrintDocumentData(
          fields: {},
          rows: [
            {
              'item': 'Flour',
              'qty': '15.000',
              'rate': '50.00',
              'amount': '750.00',
            },
          ],
        ),
      );
      PrintEngine.validatePdf(pdf);
    },
  );

  test(
    'Branded narrow receipt wraps long Tamil names and footer without overflow',
    () async {
      for (final design in ReceiptDesign.values) {
        final brand = ReceiptBranding(
          design: design,
          businessName: List.filled(7, 'Bakery Name').join(' '),
          subtitle: 'Fresh bakes - Tea - Snacks - Main Branch',
          footer: List.filled(6, 'Thank you. Visit again!').join(' '),
        );
        final pdf = await PrintEngine.receiptPdf(
          branding: brand,
          shopName: brand.businessName,
          invoiceNo: 'B001',
          dateTimeText: '07-12-2026',
          paymentMode: 'CASH',
          items: const [
            ReceiptLineItem(
              name: 'பாதாம் பால் - Special Badam Milk',
              qty: '12',
              rate: '25.00',
              amount: '300.00',
            ),
          ],
          subtotalText: '300.00',
          taxText: '',
          grandTotalText: '300.00',
          preset: PrintPaperPreset.thermal58,
        );
        PrintEngine.validatePdf(pdf);
      }
    },
  );

  test('Layout selects matching physical queue instead of first queue', () {
    final devices = [
      const DiscoveredPrinter(printer: Printer(url: 'canon', name: 'Canon',
        isAvailable: true), category: PrinterCategory.colorOrStandard),
      const DiscoveredPrinter(printer: Printer(url: 'posiflow', name: 'POSIFLOW',
        isAvailable: true), category: PrinterCategory.thermal),
    ];
    expect(PrinterService.resolve(layout: PrinterLayout.thermal80,
      defaults: {}, installed: devices).endpoint, 'posiflow');
    expect(PrinterService.resolve(layout: PrinterLayout.a4Color,
      defaults: {}, installed: devices).endpoint, 'canon');
    expect(PrinterService.resolve(layout: PrinterLayout.a4Color,
      defaults: {}, installed: [devices.last]).transport, PrinterTransport.systemDialog);
  });

  test('Network profile validates and round trips', () {
    const profile = PrinterProfile(layout: PrinterLayout.thermal80,
      transport: PrinterTransport.escposNetwork, name: 'POSIFLOW',
      endpoint: '192.168.1.20');
    final restored = PrinterProfile.fromJson(profile.toJson());
    expect(restored.endpoint, profile.endpoint);
    expect(restored.dots, 576);
    expect(restored.layout, PrinterLayout.thermal80);
    expect(() => const PrinterProfile(layout: PrinterLayout.a4Color,
      transport: PrinterTransport.escposNetwork, name: 'Canon',
      endpoint: '192.168.1.21').validate(), throwsArgumentError);
  });

  test('USB ESC/POS profile validates VID:PID and round trips JSON', () {
    final profile = PrinterProfile.usb(
      layout: PrinterLayout.thermal80,
      name: 'TVS RP-3200 Thermal',
      endpoint: '0416:5011',
    );
    final restored = PrinterProfile.fromJson(profile.toJson());
    expect(restored.transport, PrinterTransport.escposUsb);
    expect(restored.endpoint, '0416:5011');
    expect(restored.dots, 576);
    expect(
      () => PrinterProfile.usb(
        layout: PrinterLayout.a4Color,
        name: 'Canon',
        endpoint: '04a9:176d',
      ).validate(),
      throwsArgumentError,
    );
    expect(
      () => PrinterProfile.usb(
        layout: PrinterLayout.thermal80,
        name: 'Invalid',
        endpoint: 'not-a-vid-pid',
      ).validate(),
      throwsArgumentError,
    );
  });

  test('Bluetooth ESC/POS profile validates MAC and round trips JSON', () {
    final profile = PrinterProfile.bluetooth(
      layout: PrinterLayout.thermal58,
      name: 'Rugtek BP02 BT',
      address: 'aa:bb:cc:11:22:33',
    );
    final restored = PrinterProfile.fromJson(profile.toJson());
    expect(restored.transport, PrinterTransport.escposBluetooth);
    expect(restored.endpoint, 'AA:BB:CC:11:22:33');
    expect(restored.dots, 384);
    expect(
      () => PrinterProfile.bluetooth(
        layout: PrinterLayout.a4Color,
        name: 'Canon',
        address: 'AA:BB:CC:11:22:33',
      ).validate(),
      throwsArgumentError,
    );
    expect(
      () => PrinterProfile.bluetooth(
        layout: PrinterLayout.thermal80,
        name: 'Bad MAC',
        address: 'not-a-mac',
      ).validate(),
      throwsArgumentError,
    );
  });

  test('ESC/POS raster packs opaque black, ignores transparent pixel', () {
    final pixels = Uint8List(128 * 4);
    for (var i = 0; i < 128; i++) {
      pixels.setRange(i * 4, i * 4 + 4, [255, 255, 255, 255]);
    }
    pixels.setRange(0, 4, [0, 0, 0, 255]);
    pixels.setRange(4, 8, [0, 0, 0, 0]);
    final bytes = PrinterEscPosAdapter.rasterCommands(
      rgba: pixels, width: 128, height: 1, dots: 128);
    expect(bytes.take(8), [0x1d, 0x76, 0x30, 0, 16, 0, 1, 0]);
    expect(bytes[8], 0x80);
  });

  test('ESC/POS autoCut appends feed + GS V 1 cut and round trips in profile', () {
    expect(
      PrinterEscPosAdapter.trailerCommands(autoCut: true),
      [0x1b, 0x64, 0x05, 0x1d, 0x56, 0x01],
    );
    expect(
      PrinterEscPosAdapter.trailerCommands(autoCut: false),
      [0x0a, 0x0a, 0x0a, 0x0a],
    );
    final profile = PrinterProfile.bluetooth(
      layout: PrinterLayout.thermal80,
      name: 'TVS BT',
      address: '11:22:33:44:55:66',
      autoCut: false,
    );
    final restored = PrinterProfile.fromJson(profile.toJson());
    expect(restored.autoCut, isFalse);
    expect(restored.copyWith(autoCut: true).autoCut, isTrue);
  });

  test(
    'Custom printer dots round trip and rasterize without fractional scaling',
    () {
      for (final profile in [
        PrinterProfile.bluetooth(
          layout: PrinterLayout.thermal80,
          name: 'Thermal',
          address: '66:12:34:56:78:9A',
        ),
        PrinterProfile.usb(
          layout: PrinterLayout.thermal80,
          name: 'Thermal',
          endpoint: '0416:5011',
        ),
        const PrinterProfile(
          layout: PrinterLayout.thermal80,
          transport: PrinterTransport.escposNetwork,
          name: 'Thermal',
          endpoint: '192.168.1.20',
        ),
      ]) {
        final updated = PrinterProfile.fromJson(
          profile.copyWith(printableDots: 560).toJson(),
        );
        expect(updated.dots, 560);
        expect(updated.transport, profile.transport);
        expect(updated.endpoint, profile.endpoint);
        expect(updated.copyWith(autoCut: false).dots, 560);
        expect(
          () => updated.copyWith(printableDots: 561).validate(),
          throwsArgumentError,
        );
      }
      for (final width in [58.0, 80.0, 102.0]) {
        expect(
          width *
              PrinterEscPosAdapter.targetDpiForDots(560, paperWidthMm: width) /
              25.4,
          closeTo(560, .000001),
        );
      }
      expect(
        () => PrinterEscPosAdapter.targetDpiForDots(561, paperWidthMm: 80),
        throwsArgumentError,
      );
      expect(
        () => PrinterEscPosAdapter.targetDpiForDots(560, paperWidthMm: 0),
        throwsArgumentError,
      );
    },
  );

  testWidgets(
    'Edited Bluetooth dots save and invalid dots cannot overwrite the profile',
    (tester) async {
      final saved = <PrinterProfile?>[];
      final bluetooth = PrinterProfile.bluetooth(
        layout: PrinterLayout.thermal80,
        name: 'Thermal BT',
        address: '66:12:34:56:78:9A',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrintTestView(
              loadCapabilities: () async => PrintingInfo.unavailable,
              loadPrinters: () async => [],
              loadUsbPrinters: () async => [],
              hasBluetoothPermission: () async => true,
              loadBluetoothPrinters: () async => [],
              loadProfiles: () async => {PrinterLayout.thermal80: bluetooth},
              saveProfile: (_, profile) async => saved.add(profile),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('printer-printable-dots'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, '560');
      final save = find.text('Save layout default');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved.single?.dots, 560);
      expect(saved.single?.transport, PrinterTransport.escposBluetooth);
      expect(find.textContaining('Default: 576 dots'), findsOneWidget);
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, '561');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved.length, 1);
      expect(find.textContaining('valid dot width'), findsOneWidget);
    },
  );

  test('Generic supplier and purchase templates render at 4-inch width', () async {
    for (final type in ['purchase', 'supplier']) {
      final pdf = await PrinterLayoutRenderer.sample(
        layout: PrinterLayout.thermal102, documentType: type,
        includeTamil: true, includeColorStrip: false);
      PrintEngine.validatePdf(pdf);
    }
  });

  test('PrintEngine classifies Thermal, Canon Color, and Virtual PDF printers', () {
    expect(
      PrintEngine.classifyPrinter(
        const Printer(url: 'p1', name: 'POS-80 Thermal Receipt Printer'),
      ),
      PrinterCategory.thermal,
    );
    expect(
      PrintEngine.classifyPrinter(
        const Printer(url: 'p2', name: 'Canon G3010 Series Color'),
      ),
      PrinterCategory.colorOrStandard,
    );
    expect(
      PrintEngine.classifyPrinter(
        const Printer(url: 'p3', name: 'Microsoft Print to PDF'),
      ),
      PrinterCategory.virtualPdf,
    );
  });

  test('PrintEngine builds valid Thermal 58mm, Thermal 80mm, A4 and A5 Color PDFs', () async {
    for (final preset in PrintPaperPreset.values) {
      final bytes = await PrintEngine.buildTestDocument(
        preset: preset,
        includeTamil: true,
        includeColorStrip: !preset.isThermal,
        targetPrinterName: preset.isThermal ? 'Thermal 80mm' : 'Canon Color',
      );
      PrintEngine.validatePdf(bytes);
    }
  });

  test('PrintEngine.tablePdf handles infinite thermal roll page format safely', () async {
    final bytes = await PrintEngine.tablePdf(
      title: 'Thermal Roll Table',
      headers: const ['Item', 'Qty', 'Amt'],
      rows: const [
        ['தேநீர்', '2', '₹20.00'],
      ],
      format: PdfPageFormat.roll57,
    );
    PrintEngine.validatePdf(bytes);
  });

  testWidgets('TestPage exposes Print Test button and renders PrintTestView', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: TestPage()));
    await tester.pump();

    final printBtn = find.byKey(const ValueKey('test-template-button-4'));
    expect(printBtn, findsOneWidget);
    expect(find.text('Print Test'), findsOneWidget);

    await tester.ensureVisible(printBtn);
    await tester.tap(printBtn);
    await tester.pump();
    // Advance past capabilities/listPrinters fallback timeouts in widget test.
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();

    expect(find.byType(PrintTestView), findsOneWidget);
    expect(find.byKey(const ValueKey('print-preset-thermal58')), findsOneWidget);
    expect(find.byKey(const ValueKey('print-preset-thermal80')), findsOneWidget);
    expect(find.byKey(const ValueKey('print-preset-a4Color')), findsOneWidget);
    expect(find.byKey(const ValueKey('print-preset-a5Color')), findsOneWidget);
    expect(find.byKey(const ValueKey('print-test-primary-button')), findsOneWidget);
  });

  testWidgets('PrintTestView lets user switch between Thermal and Canon Color printers', (tester) async {
    final printers = [
      const DiscoveredPrinter(
        printer: Printer(
          url: 'thermal-1',
          name: 'POS-80 Thermal',
          isDefault: true,
          isAvailable: true,
        ),
        category: PrinterCategory.thermal,
      ),
      const DiscoveredPrinter(
        printer: Printer(
          url: 'canon-1',
          name: 'Canon G3010 Color',
          isDefault: false,
          isAvailable: true,
        ),
        category: PrinterCategory.colorOrStandard,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrintTestView(
            loadCapabilities: () async => const PrintingInfo(
              directPrint: true,
              canListPrinters: true,
              canPrint: true,
            ),
            loadPrinters: () async => printers,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('POS-80 Thermal'), findsOneWidget);
    expect(find.text('Canon G3010 Color'), findsOneWidget);
    expect(find.text('Print to POS-80 Thermal'), findsOneWidget);

    await tester.tap(find.text('Canon G3010 Color'));
    await tester.pumpAndSettle();

    expect(find.text('Print to Canon G3010 Color'), findsOneWidget);
  });

  testWidgets('PrintTestView shows connected Android USB OTG printer and grants selection', (tester) async {
    var permissionRequestedFor = '';
    const usbPrinter = UsbPrinterDevice(
      endpoint: '0416:5011',
      deviceName: '/dev/bus/usb/001/002',
      vendorId: 0x0416,
      productId: 0x5011,
      name: 'POS-80 USB Thermal',
      manufacturer: 'Rugtek',
      hasPermission: false,
      isPrinterClass: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrintTestView(
            loadCapabilities: () async => const PrintingInfo(
              directPrint: false,
              canListPrinters: false,
              canPrint: true,
            ),
            loadPrinters: () async => const [],
            loadUsbPrinters: () async => const [usbPrinter],
            requestUsbPermission: (ep) async {
              permissionRequestedFor = ep;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Connected USB Printers (OTG)'), findsOneWidget);
    expect(find.text('Rugtek POS-80 USB Thermal'), findsOneWidget);

    await tester.tap(find.text('Rugtek POS-80 USB Thermal'));
    await tester.pumpAndSettle();

    expect(permissionRequestedFor, '0416:5011');
    expect(find.textContaining('Selected: Rugtek POS-80 USB Thermal'), findsOneWidget);
  });

  testWidgets('PrintTestView shows paired Android Bluetooth printer and allows selection', (tester) async {
    const btPrinter = BluetoothPrinterDevice(
      name: 'TVS RP-3200 BT',
      address: '66:12:34:56:78:9A',
      isPrinterClass: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrintTestView(
            loadCapabilities: () async => const PrintingInfo(
              directPrint: false,
              canListPrinters: false,
              canPrint: true,
            ),
            loadPrinters: () async => const [],
            loadUsbPrinters: () async => const [],
            hasBluetoothPermission: () async => true,
            loadBluetoothPrinters: () async => const [btPrinter],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Paired Bluetooth Printers'), findsOneWidget);
    expect(find.text('TVS RP-3200 BT'), findsOneWidget);
    expect(find.text('Print to TVS RP-3200 BT'), findsOneWidget);
  });

  test('BillPrinterConfig persists auto-print toggle & builds business-branded PDF without KALLAH text', () async {
    SharedPreferences.setMockInitialValues({});
    final btProfile = PrinterProfile.bluetooth(
      layout: PrinterLayout.thermal80,
      name: 'TVS RP-3200 BT',
      address: '66:12:34:56:78:9A',
    );
    await BillPrinterConfig.setAutoPrint(
      true,
      activeLayout: PrinterLayout.thermal80,
      activeProfile: btProfile,
    );
    final loaded = await BillPrinterConfig.load();
    expect(loaded.autoPrintOnSave, isTrue);
    expect(loaded.activeLayout, PrinterLayout.thermal80);
    expect(loaded.activeProfile?.name, 'TVS RP-3200 BT');

    const header = BillBusinessHeader(
      businessName: 'Sri Murugan Stores',
      subtitle: 'Main Branch',
      footerNote: 'Thank you! Visit again.',
    );
    const req = BillPrintRequest(
      billCode: 'B0042',
      paymentModeLabel: 'CASH',
      timestampMs: 1796500000000,
      items: [
        ReceiptLineItem(name: 'Ponni Rice 1kg', qty: '2', rate: '₹65.00', amount: '₹130.00'),
      ],
      subtotalPaise: 13000,
      discountPaise: 0,
      taxPaise: 0,
      totalPaise: 13000,
      customerName: 'Arun',
    );

    for (final layout in [PrinterLayout.thermal58, PrinterLayout.thermal80, PrinterLayout.a4Color]) {
      final pdf = await BillPrinterConfig.buildBillPdf(
        layout: layout,
        header: header,
        request: req,
      );
      expect(pdf.length, greaterThan(500));
      final raw = latin1.decode(pdf, allowInvalid: true);
      expect(raw.contains('Sri Murugan Stores'), isTrue);
      expect(raw.toUpperCase().contains('KALLAH'), isFalse);
    }
  });

  test('Option B ESC/POS rasterizer maps 58/80/102mm 1:1 and rejects light halo pixels', () {
    expect(
      (58 * PrinterEscPosAdapter.targetDpiForDots(384) / 25.4).round(),
      384,
    );
    expect(
      (80 * PrinterEscPosAdapter.targetDpiForDots(576) / 25.4).round(),
      576,
    );
    expect(
      (102 * PrinterEscPosAdapter.targetDpiForDots(832) / 25.4).round(),
      832,
    );

    final pixels = Uint8List(128 * 4);
    for (var i = 0; i < 128; i++) {
      pixels.setRange(i * 4, i * 4 + 4, [255, 255, 255, 255]);
    }
    // Pixel 0: dark text stroke (gray 120 < 155 -> black dot)
    pixels.setRange(0, 4, [120, 120, 120, 255]);
    // Pixel 1: light anti-aliased edge halo (gray 180 >= 155 -> white, no bloat)
    pixels.setRange(4, 8, [180, 180, 180, 255]);
    final bytes = PrinterEscPosAdapter.rasterCommands(
      rgba: pixels,
      width: 128,
      height: 1,
      dots: 128,
    );
    expect(bytes[8], 0x80);
  });

  test('Thermal receipt strips per-line currency symbols and supports Tamil + English + numbers', () async {
    final sym = PrintEngine.detectCurrencySymbol(const ['₹450.00', '₹400.00']);
    expect(sym, '₹');
    expect(PrintEngine.stripCurrencySymbol('₹400.00', sym), '400.00');
    expect(PrintEngine.stripCurrencySymbol('-₹25.00', sym), '-25.00');
    expect(PrintEngine.stripCurrencySymbol('₹ 50.00', sym), '50.00');

    final pdf = await PrintEngine.receiptPdf(
      shopName: 'KPS Bakery',
      subtitle: 'Mangal Nagar',
      invoiceNo: 'B0008',
      dateTimeText: '06-12-2026 16:28',
      paymentMode: 'UPI',
      items: const [
        ReceiptLineItem(
          name: 'BIRTHDAY CAKE 1KG',
          qty: '1 PCS',
          rate: '₹400.00',
          amount: '₹400.00',
        ),
        ReceiptLineItem(
          name: 'பாதாம் பால்',
          qty: '2 PCS',
          rate: '₹25.00',
          amount: '₹50.00',
        ),
      ],
      subtotalText: '₹450.00',
      taxText: '',
      grandTotalText: '₹450.00',
      footerNote: 'Thank you! Visit again.',
      preset: PrintPaperPreset.thermal80,
    );
    PrintEngine.validatePdf(pdf);
    expect(pdf.length, greaterThan(500));
  });
}
