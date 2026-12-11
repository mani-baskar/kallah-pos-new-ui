import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Opens a WhatsApp media draft directly on Android, without the system share sheet.
///
/// Uses ACTION_SEND with a WhatsApp-specific recipient hint. WhatsApp can ignore
/// that hint, especially when no prior chat exists. The user always presses Send.
class WhatsAppShare {
  WhatsAppShare._();

  static const MethodChannel _androidChannel =
      MethodChannel('kallah/whatsapp_direct');

  static Future<void> shareAttachment({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String caption,
    String? contact,
  }) async {
    if (bytes.isEmpty) {
      throw ArgumentError('Attachment cannot be empty');
    }
    if (bytes.lengthInBytes > 20 * 1024 * 1024) {
      throw ArgumentError('Test attachment exceeds 20 MB');
    }
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$').hasMatch(filename)) {
      throw ArgumentError.value(filename, 'filename', 'Invalid attachment name');
    }

    const formats = {
      'image/png': '.png',
      'image/jpeg': '.jpg',
      'application/pdf': '.pdf',
    };
    final suffix = formats[mimeType];
    if (suffix == null ||
        !(filename.toLowerCase().endsWith(suffix) ||
            (mimeType == 'image/jpeg' &&
                filename.toLowerCase().endsWith('.jpeg')))) {
      throw ArgumentError('Attachment name and MIME type do not match');
    }

    String? phone;
    final input = contact?.trim() ?? '';
    if (input.isNotEmpty) {
      if (!RegExp(r'^[+0-9()\s-]+$').hasMatch(input)) {
        throw const FormatException('Only digits and phone separators are allowed');
      }
      final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.length < 10 || digits.length > 15) {
        throw const FormatException('Contact must contain 10 to 15 digits');
      }
      // Accept common India-local 10-digit numbers in the stock test.
      phone = digits.length == 10 ? '91$digits' : digits;
    }

    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Direct WhatsApp attachment opening is Android-only. '
        'No system share sheet is used.',
      );
    }

    // WhatsApp often ignores EXTRA_TEXT on PDF/document ACTION_SEND. Keep the
    // best-effort intent caption, but also make it available to paste manually.
    // Do not change the working image share path.
    if (mimeType == 'application/pdf' && caption.trim().isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: caption));
    }

    await _androidChannel.invokeMethod<void>('openAttachmentDraft', {
      'bytes': bytes,
      'filename': filename,
      'mimeType': mimeType,
      'caption': caption,
      'phone': phone,
    });
  }
}
