import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/domain/update_failure.dart';

/// One place the same small JSON document is mirrored.
///
/// Tiers are tried in the order the list gives them; the first mirror that
/// answers with a readable document wins and the rest are never touched, so a
/// healthy check costs exactly one request.
class MirrorTier {
  /// Creates a tier.
  const MirrorTier({
    required this.name,
    required this.uri,
    this.headers = const <String, String>{},
    this.transform,
  });

  /// A short, stable identifier (`github`, `jsdelivr`, `raw`, `supabase`).
  /// It is recorded for diagnostics and never shown to the user.
  final String name;

  /// Where the document lives on this mirror.
  final Uri uri;

  /// Extra request headers (the Supabase tier needs its API key).
  final Map<String, String> headers;

  /// Turns a mirror-specific envelope into the document itself. A tier that
  /// answers with the wrong shape is skipped, not fatal.
  final JsonDocumentTransform? transform;

  /// Decodes this tier's answer, or null when it is not the document.
  Map<String, dynamic>? read(Object? decoded) {
    final transform = this.transform;
    if (transform != null) return transform(decoded);
    return decoded is Map<String, dynamic> ? decoded : null;
  }
}

/// Extracts the document from a mirror-specific payload.
typedef JsonDocumentTransform = Map<String, dynamic>? Function(Object? decoded);

/// A document that one mirror answered with.
class MirrorHit {
  /// Creates a hit.
  const MirrorHit({required this.document, required this.tier});

  /// The parsed JSON document.
  final Map<String, dynamic> document;

  /// The tier that answered; diagnostics only.
  final String tier;
}

/// One mirror's last good document and the validator it arrived with, so the
/// next check can ask "has this changed?" instead of downloading it again.
class _CachedBody {
  const _CachedBody({required this.etag, required this.json});

  /// The `ETag` the mirror sent with [json].
  final String etag;

  /// The decoded document, reused when the mirror answers `304`.
  final Object? json;
}

/// Fetches a small JSON document from a list of mirrors, silently.
///
/// The rules the whole update system depends on:
///
/// * **Silence.** A tier that fails is never reported; the next one is simply
///   tried. The caller sees either a document, `null` ("nothing published"), or
///   one [UpdateFailure] after every tier is exhausted.
/// * **Order.** Tiers are sequential, never parallel: the first mirror is the
///   source of truth and the others are only backups.
/// * **Time.** Every request is capped by [timeout]; the whole waterfall is
///   capped by [deadline]; transport failures retry with exponential backoff
///   (and jitter) inside their tier.
/// * **Determinism.** `404` means "not published here" and moves on
///   immediately; a `4xx`/`5xx` is not retried.
class MirroredJsonFetcher {
  /// Creates a fetcher around a client that it never closes.
  MirroredJsonFetcher(
    this._client, {
    this.timeout = const Duration(seconds: 10),
    this.attemptsPerTier = 2,
    this.initialBackoff = const Duration(milliseconds: 400),
    this.maxBackoff = const Duration(seconds: 3),
    this.deadline = const Duration(seconds: 40),
    Future<void> Function(Duration)? delay,
    math.Random? random,
  }) : _delay = delay ?? Future<void>.delayed,
       _random = random ?? math.Random();

  final http.Client _client;
  final Future<void> Function(Duration) _delay;
  final math.Random _random;

  /// Last good document per tier URL, for conditional requests. In memory only:
  /// one process, one catalog, and a miss just costs a normal full fetch.
  final Map<String, _CachedBody> _cache = <String, _CachedBody>{};

  /// Cap on a single request.
  final Duration timeout;

  /// Tries per tier, for transport failures only.
  final int attemptsPerTier;

  /// First retry delay; doubled per attempt, capped by [maxBackoff].
  final Duration initialBackoff;

  /// Ceiling for the retry delay.
  final Duration maxBackoff;

  /// Cap on the whole waterfall, so a manual check always ends.
  final Duration deadline;

  /// Fetches the first available copy of a document.
  ///
  /// Returns `null` when at least one mirror honestly answered `404`/`410` and
  /// none had the document — "nothing published yet", which is a success.
  /// Throws [UpdateFailure] only when every tier failed for another reason.
  Future<MirrorHit?> fetch(List<MirrorTier> tiers) async {
    final failures = <UpdateFailure>[];
    final started = DateTime.now();
    var missing = false;

    for (final tier in tiers) {
      if (DateTime.now().difference(started) >= deadline) {
        failures.add(
          const UpdateFailure(
            UpdateFailureKind.timeout,
            detail: 'overall deadline reached',
          ),
        );
        break;
      }

      for (var attempt = 1; attempt <= attemptsPerTier; attempt++) {
        try {
          // Conditional request: when this tier answered before, send its
          // validator, so an unchanged catalog comes back as a cheap `304` with
          // no body. That is the difference between a few KB on every open and
          // "almost nothing", and it keeps the mirrors quiet as the user base
          // grows.
          final key = tier.uri.toString();
          final cached = _cache[key];
          final headers = <String, String>{
            ..._headersFor(tier),
            if (cached != null) 'If-None-Match': cached.etag,
          };
          final response = await _client
              .get(tier.uri, headers: headers)
              .timeout(timeout);

          // Unchanged since the last check: reuse the copy we already have.
          if (response.statusCode == 304 && cached != null) {
            final unchanged = tier.read(cached.json);
            if (unchanged != null) {
              return MirrorHit(document: unchanged, tier: tier.name);
            }
          }

          // Not published at this mirror: an answer, not a failure.
          if (response.statusCode == 404 || response.statusCode == 410) {
            missing = true;
            break;
          }
          if (response.statusCode < 200 || response.statusCode >= 300) {
            failures.add(
              UpdateFailure(
                UpdateFailureKind.server,
                detail: '${tier.name}: HTTP ${response.statusCode}',
              ),
            );
            break;
          }

          final json = jsonDecode(utf8.decode(response.bodyBytes));
          final document = tier.read(json);
          if (document == null) {
            failures.add(
              UpdateFailure(
                UpdateFailureKind.malformed,
                detail: '${tier.name}: unexpected document shape',
              ),
            );
            break;
          }
          final etag = response.headers['etag'];
          if (etag != null && etag.isNotEmpty) {
            _cache[key] = _CachedBody(etag: etag, json: json);
          }
          return MirrorHit(document: document, tier: tier.name);
        } on TimeoutException catch (error) {
          failures.add(
            UpdateFailure(
              UpdateFailureKind.timeout,
              detail: '${tier.name}: $error',
            ),
          );
        } on SocketException catch (error) {
          failures.add(
            UpdateFailure(
              UpdateFailureKind.offline,
              detail: '${tier.name}: $error',
            ),
          );
        } on http.ClientException catch (error) {
          // A dropped connection, a truncated response, or a client closed
          // under us. Retrying is the right move; the client is long-lived.
          failures.add(
            UpdateFailure(
              UpdateFailureKind.offline,
              detail: '${tier.name}: $error',
            ),
          );
        } on FormatException catch (error) {
          failures.add(
            UpdateFailure(
              UpdateFailureKind.malformed,
              detail: '${tier.name}: $error',
            ),
          );
          break;
        } on Object catch (error) {
          failures.add(
            UpdateFailure(
              UpdateFailureKind.unknown,
              detail: '${tier.name}: $error',
            ),
          );
        }

        if (attempt < attemptsPerTier) await _backoff(attempt);
      }
    }

    // A mirror that says "not published" is authoritative when nothing
    // succeeded: the caller must treat this as "no update", not as an error.
    if (missing) return null;

    throw UpdateFailure(
      UpdateFailure.dominant(failures),
      detail: failures.map((failure) => failure.detail).join(' | '),
    );
  }

  /// The delay before retry [attempt] (1-based): exponential, capped, with
  /// ±25% jitter so many devices never retry in lockstep.
  Duration backoffFor(int attempt) {
    final exponent = math.min(attempt - 1, 10);
    final base = initialBackoff.inMilliseconds * (1 << exponent);
    final capped = math.min(base, maxBackoff.inMilliseconds);
    final jitter = 0.75 + _random.nextDouble() * 0.5;
    return Duration(
      milliseconds: math.min(
        (capped * jitter).round(),
        maxBackoff.inMilliseconds,
      ),
    );
  }

  Future<void> _backoff(int attempt) => _delay(backoffFor(attempt));

  Map<String, String> _headersFor(MirrorTier tier) => <String, String>{
    'Accept': 'application/json',
    'User-Agent': 'Khatwa-Android',
    ...tier.headers,
  };
}
