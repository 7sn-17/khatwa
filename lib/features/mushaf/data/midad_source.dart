import 'dart:convert';

import 'package:http/http.dart' as http;

/// Raised when a Midad collection page cannot be read.
class MidadSourceUnavailable implements Exception {
  /// Creates a failure with a machine reason.
  const MidadSourceUnavailable(this.reason);

  /// `offline`, `http-…`, `no-data`, or `no-audio`.
  final String reason;

  @override
  String toString() => 'MidadSourceUnavailable($reason)';
}

/// Resolves the signed audio URLs of a Midad Qur'an collection.
///
/// Midad (مidad.com) publishes its collections as a server-rendered Inertia
/// page whose `data-page` JSON carries one signed DigitalOcean Spaces URL per
/// entry. Those URLs expire after seven days, so they are resolved on demand
/// and cached for a short session window only; nothing is rehosted and no audio
/// is stored on the app's servers.
abstract final class MidadSource {
  /// The public collection page prefix.
  static const String collectionBase = 'https://midad.com/collection/';

  /// How long a resolved signed-URL map is reused in memory.
  static const Duration cacheLifetime = Duration(hours: 12);

  static final Map<int, ({DateTime fetchedAt, Map<int, String> urls})> _cache =
      <int, ({DateTime fetchedAt, Map<int, String> urls})>{};

  /// Clears the in-memory URL cache (tests / explicit refresh).
  static void clearCache() => _cache.clear();

  /// The audio URL for every full surah (1..114) the collection publishes.
  ///
  /// Excerpt entries use synthetic chapter ids outside 1..114 and are skipped.
  static Future<Map<int, String>> resolveUrls(
    int collectionId, {
    required http.Client client,
    DateTime Function()? now,
  }) async {
    final current = (now ?? DateTime.now)();
    final cached = _cache[collectionId];
    if (cached != null &&
        current.difference(cached.fetchedAt) < cacheLifetime) {
      return cached.urls;
    }

    final http.Response response;
    try {
      response = await client
          .get(Uri.parse('$collectionBase$collectionId'))
          .timeout(const Duration(seconds: 20));
    } on Object {
      throw const MidadSourceUnavailable('offline');
    }
    if (response.statusCode != 200) {
      throw MidadSourceUnavailable('http-${response.statusCode}');
    }

    final match = RegExp(
      r'<script[^>]*data-page="app"[^>]*>([\s\S]*?)</script>',
    ).firstMatch(response.body);
    if (match == null) throw const MidadSourceUnavailable('no-data');

    final Object? page;
    try {
      page = jsonDecode(match.group(1)!);
    } on Object {
      throw const MidadSourceUnavailable('no-data');
    }
    if (page is! Map) throw const MidadSourceUnavailable('no-data');
    final props = page['props'];
    final data = props is Map ? props['data'] : null;
    final entries = data is Map ? data['entries'] : null;
    final list = entries is Map ? entries['data'] : null;
    if (list is! List) throw const MidadSourceUnavailable('no-data');

    final urls = <int, String>{};
    for (final entry in list) {
      if (entry is! Map) continue;
      final chapters = entry['chapters'];
      if (chapters is! List || chapters.isEmpty) continue;
      final firstChapter = chapters.first;
      if (firstChapter is! Map) continue;
      final rawId = firstChapter['id'];
      final id = rawId is String ? rawId : rawId?.toString();
      final surah = int.tryParse(id ?? '');
      if (surah == null || surah < 1 || surah > 114) continue;

      final resources = entry['resources'];
      if (resources is! List) continue;
      for (final resource in resources) {
        if (resource is! Map) continue;
        final path = resource['path'];
        if (path is String && path.startsWith('https://')) {
          urls[surah] = path;
          break;
        }
      }
    }
    if (urls.isEmpty) throw const MidadSourceUnavailable('no-audio');

    final immutable = Map<int, String>.unmodifiable(urls);
    _cache[collectionId] = (fetchedAt: current, urls: immutable);
    return immutable;
  }
}
