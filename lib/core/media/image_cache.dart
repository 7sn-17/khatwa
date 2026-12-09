import 'dart:typed_data';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The app's single disk cache for remote images.
///
/// Avatars and covers are downloaded once and kept for a year, so opening the
/// app never waits for the network again. Changing an image means a new URL
/// (ImageKit names files uniquely), so a long staleness is safe.
class KhatwaImageCache {
  KhatwaImageCache._();

  /// Cache namespace. Bump the suffix to invalidate every cached image.
  static const String key = 'khatwa_images_v1';

  /// The shared manager used by every cached image in the app.
  static final CacheManager instance = CacheManager(
    Config(
      key,
      stalePeriod: const Duration(days: 365),
      maxNrOfCacheObjects: 400,
      repo: JsonCacheInfoRepository(databaseName: key),
      fileService: HttpFileService(),
    ),
  );

  /// Seeds the cache with bytes we already have (e.g. just uploaded), so the
  /// image renders instantly even before the network round-trip.
  static Future<void> seed(String url, Uint8List bytes) async {
    try {
      await instance.putFile(
        url,
        bytes,
        key: url,
        maxAge: const Duration(days: 365),
        fileExtension: _extension(url),
      );
    } on Object {
      // A cache miss is harmless: the image will simply download once.
    }
  }

  /// Removes everything (used when signing out).
  static Future<void> clear() async {
    try {
      await instance.emptyCache();
    } on Object {
      // Best effort.
    }
  }

  /// Keeps only the extension when the URL has one, so the cached file can be
  /// decoded by the platform.
  static String _extension(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return 'jpg';
    final ext = path.substring(dot + 1).toLowerCase();
    return ext.length <= 5 ? ext : 'jpg';
  }
}
