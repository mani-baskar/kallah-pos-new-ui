import 'dart:io';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';

import '../instagram_share.dart';
import '../print/print_engine.dart';
import '../whatsapp_share.dart';

enum ShareDestination { system, whatsApp, instagramPost, instagramStory }

abstract final class DocumentShareEngine {
  static Future<void> share({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    required ShareDestination destination,
    required OutputAuthorization authorize,
    String caption = '',
    String? contact,
  }) async {
    if (bytes.isEmpty || bytes.length > 20 * 1024 * 1024) {
      throw ArgumentError('Attachment must be between 1 byte and 20 MB');
    }
    final extension = switch (mimeType) {
      'application/pdf' => 'pdf',
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      _ => throw ArgumentError('Unsupported attachment format'),
    };
    if (extension == 'pdf') PrintEngine.validatePdf(bytes);
    if (extension == 'png') {
      const signature = [137, 80, 78, 71, 13, 10, 26, 10];
      if (bytes.length < signature.length) {
        throw const FormatException('Invalid PNG image');
      }
      for (var index = 0; index < signature.length; index++) {
        if (bytes[index] != signature[index]) {
          throw const FormatException('Invalid PNG image');
        }
      }
    }
    if (extension == 'jpg' &&
        (bytes.length < 3 ||
            bytes[0] != 255 ||
            bytes[1] != 216 ||
            bytes[2] != 255)) {
      throw const FormatException('Invalid JPEG image');
    }
    final filename = PrintEngine.filename(name, extension);
    await authorize();
    if (destination == ShareDestination.whatsApp && Platform.isAndroid) {
      await WhatsAppShare.shareAttachment(
        bytes: bytes,
        filename: filename,
        mimeType: mimeType,
        caption: caption,
        contact: contact,
      );
      return;
    }
    if (destination == ShareDestination.instagramPost ||
        destination == ShareDestination.instagramStory) {
      if (!mimeType.startsWith('image/')) {
        throw ArgumentError('Instagram requires a receipt or product image');
      }
      if (destination == ShareDestination.instagramPost) {
        await InstagramShare.sharePost(
          bytes: bytes,
          filename: filename,
          mimeType: mimeType,
          caption: caption,
        );
      } else {
        await InstagramShare.shareStory(
          bytes: bytes,
          filename: filename,
          mimeType: mimeType,
          caption: caption,
        );
      }
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        title: name,
        text: caption,
        files: [XFile.fromData(bytes, mimeType: mimeType, name: filename)],
        fileNameOverrides: [filename],
      ),
    );
  }

  /// Rasterizes one page at a bounded resolution for user-reviewed receipt
  /// sharing. PDF remains the printable document.
  static Future<Uint8List> receiptImage(Uint8List pdf) async {
    PrintEngine.validatePdf(pdf);
    final pages = await Printing.raster(pdf, dpi: 120).take(2).toList();
    if (pages.length != 1) {
      throw StateError(
        'Share the complete PDF for invoices with multiple pages',
      );
    }
    final page = pages.single;
    if (page.width * page.height > 6000000) {
      throw StateError('Receipt image is too large');
    }
    return page.toPng();
  }
}
