import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';

/// The order the update catalogs are read in.
///
/// This is a product rule, not an implementation detail: `github.com` is
/// blocked on some networks (Syria among them), so the **free mirrors lead**
/// and the GitHub release asset — the freshness authority — is the fallback
/// rather than the first thing a blocked member is asked to reach (owner,
/// 2026-12-16d).
void main() {
  const mirrors = UpdateMirrors(
    supabaseUrl: 'https://db.example.co',
    supabaseAnonKey: 'anon',
  );

  test('update.json is read free-mirror first, GitHub last', () {
    final tiers = mirrors.forUpdateDocument();
    expect(tiers.map((tier) => tier.name), <String>[
      'jsdelivr',
      'statically',
      'raw',
      'github',
      'supabase',
    ]);
  });

  test('patch.json follows the same order', () {
    final tiers = mirrors.forPatchDocument();
    expect(tiers.map((tier) => tier.name), <String>[
      'jsdelivr',
      'statically',
      'raw',
      'github',
      'supabase',
    ]);
  });

  test('every tier points at the same document, the right way', () {
    final uris = <String, String>{
      for (final tier in mirrors.forUpdateDocument())
        tier.name: tier.uri.toString(),
    };
    expect(
      uris['jsdelivr'],
      'https://cdn.jsdelivr.net/gh/7sn-17/khatwa@main/updates/update.json',
    );
    expect(
      uris['statically'],
      'https://cdn.statically.io/gh/7sn-17/khatwa/main/updates/update.json',
    );
    expect(
      uris['raw'],
      'https://raw.githubusercontent.com/7sn-17/khatwa/'
      'main/updates/update.json',
    );
    expect(
      uris['github'],
      'https://github.com/7sn-17/khatwa/releases/latest/download/update.json',
    );
    // The last resort is a query, not a file: one row of `app_catalogs`.
    expect(uris['supabase'], contains('app_catalogs'));
    expect(uris['supabase'], contains('kind=eq.update'));
  });

  test('patch.json names the rolling patches release, not the latest tag', () {
    final uris = <String, String>{
      for (final tier in mirrors.forPatchDocument())
        tier.name: tier.uri.toString(),
    };
    expect(
      uris['github'],
      'https://github.com/7sn-17/khatwa/releases/download/patches/patch.json',
    );
    expect(uris['jsdelivr'], endsWith('/updates/patch.json'));
    expect(uris['supabase'], contains('kind=eq.patch'));
  });

  test('an empty Supabase configuration simply drops the last tier', () {
    const bare = UpdateMirrors();
    expect(bare.forUpdateDocument().map((tier) => tier.name), <String>[
      'jsdelivr',
      'statically',
      'raw',
      'github',
    ]);
  });
}
