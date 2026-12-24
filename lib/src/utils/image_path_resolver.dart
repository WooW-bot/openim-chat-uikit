import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Resolves persisted local image paths across iOS sandbox container UUID changes.
class ImagePathResolver {
  ImagePathResolver._();

  static String? _cacheDir;

  /// Call once at app startup (optional; falls back lazily when needed).
  static Future<void> warmUp() async {
    if (!Platform.isIOS) return;
    try {
      _cacheDir = (await getApplicationCacheDirectory()).path;
    } catch (_) {}
  }

  /// Synchronously relocates `/Library/Caches/` or `/tmp/` suffixes on iOS when
  /// the cached container directory is available, then checks `existsSync()`.
  static String? resolveExisting(String? rawPath) {
    final trimmed = rawPath?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;

    if (File(trimmed).existsSync()) return trimmed;

    if (Platform.isIOS) {
      final cacheBase = _cacheDir;
      if (cacheBase != null && trimmed.contains('/Library/Caches/')) {
        final suffix = trimmed.split('/Library/Caches').last;
        final candidate = '$cacheBase$suffix';
        if (File(candidate).existsSync()) return candidate;
      }

      if (trimmed.contains('/tmp/')) {
        final suffix = trimmed.split('/tmp').last;
        final candidate = '${Directory.systemTemp.path}$suffix';
        if (File(candidate).existsSync()) return candidate;
      }
    }

    return null;
  }
}
