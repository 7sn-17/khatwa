import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';

/// The offline note is announced **once per episode** (owner, 2026-12-14): the
/// member learns it on the first reading, and a phone that stays offline is not
/// told again on every resume — one honest sentence, not a nag.
void main() {
  test('the first offline reading is announced', () {
    expect(shouldAnnounceOffline(previous: null, online: false), isTrue);
  });

  test('a drop from online is announced', () {
    expect(shouldAnnounceOffline(previous: true, online: false), isTrue);
  });

  test('staying offline is not announced again', () {
    expect(shouldAnnounceOffline(previous: false, online: false), isFalse);
  });

  test('being online is never news', () {
    expect(shouldAnnounceOffline(previous: null, online: true), isFalse);
    expect(shouldAnnounceOffline(previous: true, online: true), isFalse);
    expect(shouldAnnounceOffline(previous: false, online: true), isFalse);
  });

  test('a recovery re-arms the next drop', () {
    // offline → online → offline: the second drop is a new episode.
    expect(shouldAnnounceOffline(previous: false, online: true), isFalse);
    expect(shouldAnnounceOffline(previous: true, online: false), isTrue);
  });
}
