import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Opens Instagram's image Post or Story composer on Android.
///
/// Instagram controls whether a draft can be saved and when it is published.
/// The image is never posted automatically. Captions are copied to the
/// clipboard because Instagram does not reliably accept EXTRA_TEXT.
class InstagramShare {
  InstagramShare._();

  static const MethodChannel _androidChannel =
      MethodChannel('kallah/instagram_direct');

  /// Set at build time with --dart-define=KALLAH_META_APP_ID=<Meta App ID>.
  /// The developer test page can also provide a registered App ID directly.
  static const String _configuredMetaAppId =
      String.fromEnvironment('KALLAH_META_APP_ID');

  static Future<void> sharePost({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    String caption = '',
  }) => _shareImage(
    bytes: bytes,
    filename: filename,
    mimeType: mimeType,
    caption: caption,
    destination: 'post',
  );

  static Future<void> shareStory({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    String caption = '',
    String? metaAppId,
  }) => _shareImage(
    bytes: bytes,
    filename: filename,
    mimeType: mimeType,
    caption: caption,
    destination: 'story',
    metaAppId: metaAppId,
  );

  static Future<void> _shareImage({
    required Uint8List bytes,
    required String filename,
    required String mimeType,
    required String caption,
    required String destination,
    String? metaAppId,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Direct Instagram Post and Story composers are Android-only.',
      );
    }
    if (bytes.isEmpty || bytes.lengthInBytes > 20 * 1024 * 1024) {
      throw ArgumentError('Image must be between 1 byte and 20 MB.');
    }
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,79}\.(png|jpe?g)$',
            caseSensitive: false)
        .hasMatch(filename)) {
      throw ArgumentError.value(filename, 'filename', 'Invalid image filename.');
    }
    if (!((mimeType == 'image/png' && filename.toLowerCase().endsWith('.png')) ||
        (mimeType == 'image/jpeg' &&
            (filename.toLowerCase().endsWith('.jpg') ||
                filename.toLowerCase().endsWith('.jpeg'))))) {
      throw ArgumentError('Only matching PNG and JPEG images are supported.');
    }

    final resolvedMetaAppId = (metaAppId?.trim().isNotEmpty ?? false)
        ? metaAppId!.trim()
        : _configuredMetaAppId.trim();
    if (destination == 'story' &&
        !RegExp(r'^[0-9]{5,30}$').hasMatch(resolvedMetaAppId)) {
      throw const FormatException(
        'Instagram Stories requires a registered numeric Meta App ID. '
        'Enter it in the test page or set KALLAH_META_APP_ID at build time.',
      );
    }

    // Instagram often ignores captions supplied via Android intents. Keep
    // the caption ready for manual pasting without modifying the source image.
    if (caption.trim().isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: caption));
    }

    await _androidChannel.invokeMethod<void>('openImageDraft', {
      'bytes': bytes,
      'filename': filename,
      'mimeType': mimeType,
      'caption': caption,
      'destination': destination,
      'metaAppId': destination == 'story' ? resolvedMetaAppId : '',
    });
  }
}
