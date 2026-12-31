import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/repositories/reading_position_repository.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/mushaf_reader_provider.dart';
import 'package:khatwa/logic/services/mushaf_prefs_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The account's reading position, held down: which of the two values wins,
/// that one account never reads another's page, and that a page turn reaches
/// the account without ever waiting for it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;
  late MushafPrefsStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    store = MushafPrefsStore(preferences);
  });

  final at = DateTime(2026, 12, 13, 9);
  final later = DateTime(2026, 12, 13, 10);

  group('which value wins', () {
    test('a later account position takes the device', () {
      expect(
        readingPositionTakesAccount(localAt: at, accountAt: later),
        isTrue,
      );
    });

    test('a later device position is kept', () {
      expect(
        readingPositionTakesAccount(localAt: later, accountAt: at),
        isFalse,
      );
    });

    test('an undated local value always yields to the account', () {
      // The mushaf's old device-only note, or a backup restored onto a new
      // phone: it cannot claim to be newer than a page that travelled.
      expect(readingPositionTakesAccount(localAt: null, accountAt: at), isTrue);
    });

    test('a tie goes to the account, so a replay cannot flip the page', () {
      expect(readingPositionTakesAccount(localAt: at, accountAt: at), isFalse);
    });

    test('nothing on the account leaves the device alone', () {
      expect(
        readingPositionTakesAccount(localAt: at, accountAt: null),
        isFalse,
      );
      expect(
        readingPositionTakesAccount(localAt: null, accountAt: null),
        isFalse,
      );
    });
  });

  group('the device record', () {
    test('keeps one position per account, never a device-wide one', () async {
      await store.writePosition(
        'account-a',
        const StoredReadingPosition(page: 40),
      );
      await store.writePosition(
        'account-b',
        const StoredReadingPosition(page: 12),
      );
      expect(store.readPosition('account-a')!.page, 40);
      expect(store.readPosition('account-b')!.page, 12);
      // A third account has none: nothing is inherited from the others.
      expect(store.readPosition('account-c'), isNull);
    });

    test('round-trips the page, the moment and the pending flag', () async {
      await store.writePosition(
        'account-a',
        StoredReadingPosition(page: 15, updatedAt: at, pending: true),
      );
      final read = store.readPosition('account-a')!;
      expect(read.page, 15);
      expect(read.updatedAt, at);
      expect(read.pending, isTrue);
      expect(read.isDated, isTrue);
    });

    test(
      'hands the pre-account page to the first account only, undated',
      () async {
        // The old device-only note.
        await preferences.setInt('mushaf_last_page_v1', 35);

        final first = store.readPosition('account-a')!;
        expect(first.page, 35);
        // Undated: the account wins whenever it knows a page (a new phone
        // must not overwrite a real position with a restored one).
        expect(first.isDated, isFalse);

        // …and the second account on this phone inherits nothing.
        expect(store.readPosition('account-b'), isNull);
      },
    );

    test('a corrupted record is dropped, not fatal', () async {
      await preferences.setString('mushaf_position_v1:account-a', 'not json');
      expect(store.readPosition('account-a'), isNull);
    });
  });

  group('the one reader start rule', () {
    final now = DateTime(2026, 12, 31, 10);
    test('no saved position falls back to the wird start', () {
      expect(
        resolveReaderStartPage(
          savedPage: null,
          savedAt: null,
          fallbackPage: 34,
          wirdPages: <int>[34, 35, 36],
          now: now,
        ),
        34,
      );
      expect(
        resolveReaderStartPage(
          savedPage: null,
          savedAt: null,
          fallbackPage: 300,
          wirdPages: <int>[34, 35, 36],
          now: now,
        ),
        34,
      );
    });

    test('saved page 120 wins over a wird starting at 110', () {
      expect(
        resolveReaderStartPage(
          savedPage: 120,
          savedAt: DateTime(2026, 12, 31, 9),
          fallbackPage: 110,
          wirdPages: <int>[110, 111, 112, 113, 114],
          now: now,
        ),
        120,
      );
    });

    test('a same-day backward page is kept for re-reading', () {
      expect(
        resolveReaderStartPage(
          savedPage: 90,
          savedAt: DateTime(2026, 12, 31, 9),
          fallbackPage: 110,
          wirdPages: <int>[110, 111, 112],
          now: now,
        ),
        90,
      );
    });

    test("a new day skips a finished page before today's start", () {
      expect(
        resolveReaderStartPage(
          savedPage: 110,
          savedAt: DateTime(2026, 12, 30, 20),
          fallbackPage: 111,
          wirdPages: <int>[111, 112, 113],
          now: now,
        ),
        111,
      );
      expect(
        resolveReaderStartPage(
          savedPage: 120,
          savedAt: DateTime(2026, 12, 30, 20),
          fallbackPage: 111,
          wirdPages: <int>[111, 112, 113],
          now: now,
        ),
        120,
      );
    });

    test('clamps to the 604-page khatmah bounds', () {
      expect(
        resolveReaderStartPage(
          savedPage: 900,
          savedAt: now,
          fallbackPage: 1,
          wirdPages: const <int>[],
          now: now,
        ),
        604,
      );
    });
  });

  group('the position notifier', () {
    /// A repository that answers without a network, and counts what it was
    /// asked.
    late _FakePositionRepository repository;
    late ProviderContainer container;

    User user(String id) => User.fromJson(<String, dynamic>{
      'id': id,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': '$id@khatwa.test',
      'app_metadata': <String, dynamic>{'provider': 'google'},
      'user_metadata': <String, dynamic>{'full_name': 'قارئ'},
      'created_at': '2026-12-13T08:00:00.000Z',
    })!;

    ProviderContainer build({String account = 'account-a'}) {
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          currentUserProvider.overrideWithValue(user(account)),
          readingPositionRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      repository = _FakePositionRepository();
    });

    test(
      'adopts the account position when it is newer (a second phone)',
      () async {
        repository.account = AccountReadingPosition(
          page: 40,
          updatedAt: later,
          scope: 'free',
        );
        container = build();
        // The build answers from the device, and the reconcile follows it.
        expect(container.read(mushafReadingPositionProvider), isNull);
        await container
            .read(mushafReadingPositionProvider.notifier)
            .reconciled();
        expect(container.read(mushafReadingPositionProvider), 40);
        expect(store.readPosition('account-a')!.page, 40);
        expect(repository.saves, isEmpty);
      },
    );

    test('hands the device position over when it is newer', () async {
      await store.writePosition(
        'account-a',
        StoredReadingPosition(page: 15, updatedAt: at, scope: 'free'),
      );
      repository.account = AccountReadingPosition(
        page: 8,
        updatedAt: at,
        scope: 'free',
      );
      container = build();
      expect(container.read(mushafReadingPositionProvider), 15);
      await container.read(mushafReadingPositionProvider.notifier).reconciled();
      expect(repository.saves.map((s) => s.page), <int>[15]);
    });

    test('a page turn is saved at once and sent', () async {
      container = build();
      await container
          .read(mushafReadingPositionProvider.notifier)
          .setPage(22, scope: 'assignment-7');
      expect(container.read(mushafReadingPositionProvider), 22);
      expect(store.readPosition('account-a')!.page, 22);
      expect(store.readPosition('account-a')!.scope, 'assignment-7');
      expect(repository.saves.map((s) => s.page), <int>[22]);
      expect(repository.saves.single.scope, 'assignment-7');
      // The account heard about it: nothing is left pending.
      expect(store.readPosition('account-a')!.pending, isFalse);
    });

    test('reopening on the same page is not a navigation', () async {
      await store.writePosition(
        'account-a',
        StoredReadingPosition(page: 22, updatedAt: at, scope: 'free'),
      );
      // The account already holds exactly this: the reconcile has nothing to
      // hand over, so anything saved after this can only come from setPage.
      repository.account = AccountReadingPosition(
        page: 22,
        updatedAt: at,
        scope: 'free',
      );
      container = build();
      expect(container.read(mushafReadingPositionProvider), 22);
      await container.read(mushafReadingPositionProvider.notifier).setPage(22);
      // No write, no request: the moment can never drift because a reader was
      // opened again.
      expect(repository.saves, isEmpty);
      expect(store.readPosition('account-a')!.updatedAt, at);
    });

    test(
      'an offline turn keeps the page on the device, marked pending',
      () async {
        container = build();
        repository.offline = true;
        await container
            .read(mushafReadingPositionProvider.notifier)
            .setPage(50);
        final kept = store.readPosition('account-a')!;
        expect(kept.page, 50);
        expect(kept.pending, isTrue);
        expect(container.read(mushafReadingPositionProvider), 50);
      },
    );

    test('the pending page goes up on the next session', () async {
      container = build();
      repository.offline = true;
      await container.read(mushafReadingPositionProvider.notifier).setPage(50);
      // Same device, next launch: the account is reachable again.
      repository.offline = false;
      container.dispose();
      container = build();
      await container.read(mushafReadingPositionProvider.notifier).reconciled();
      expect(repository.saves.map((s) => s.page), <int>[50]);
      expect(store.readPosition('account-a')!.pending, isFalse);
    });

    test('saveNow always writes and uploads the current page', () async {
      await store.writePosition(
        'account-a',
        StoredReadingPosition(page: 22, updatedAt: at, scope: 'free'),
      );
      repository.account = AccountReadingPosition(
        page: 22,
        updatedAt: at,
        scope: 'free',
      );
      container = build();
      await container.read(mushafReadingPositionProvider.notifier).saveNow(120);
      expect(store.readPosition('account-a')!.page, 120);
      expect(store.readPosition('account-a')!.pending, isFalse);
      expect(repository.saves.map((s) => s.page), <int>[120]);
    });

    test('flushPending sends an offline page on reconnect', () async {
      container = build();
      repository.offline = true;
      await container.read(mushafReadingPositionProvider.notifier).saveNow(120);
      expect(store.readPosition('account-a')!.pending, isTrue);
      repository.offline = false;
      await container
          .read(mushafReadingPositionProvider.notifier)
          .flushPending();
      expect(repository.saves.map((s) => s.page), <int>[120]);
      expect(store.readPosition('account-a')!.pending, isFalse);
    });

    test(
      'browsing position is local and never moves the read position',
      () async {
        container = build();
        await container
            .read(mushafBrowsingPositionProvider.notifier)
            .setPage(90);
        expect(container.read(mushafBrowsingPositionProvider), 90);
        expect(store.readBrowsing('account-a'), 90);
        expect(container.read(mushafReadingPositionProvider), isNull);
        expect(store.readPosition('account-a'), isNull);
        expect(repository.saves, isEmpty);
      },
    );

    test(
      'a legacy record without scope becomes browsing, not read position',
      () async {
        await store.writePosition(
          'account-a',
          const StoredReadingPosition(page: 77, updatedAt: at),
        );
        repository.account = AccountReadingPosition(page: 77, updatedAt: later);
        container = build();
        expect(container.read(mushafReadingPositionProvider), isNull);
        expect(store.readBrowsing('account-a'), 77);
        await container
            .read(mushafReadingPositionProvider.notifier)
            .reconciled();
        // The legacy account row (scope null) is ignored too.
        expect(container.read(mushafReadingPositionProvider), isNull);
        expect(repository.saves, isEmpty);
      },
    );

    test(
      'a counted page from another assignment falls back to the new start',
      () async {
        container = build();
        await container
            .read(mushafReadingPositionProvider.notifier)
            .setPage(120, scope: 'assignment-old');
        repository.account = AccountReadingPosition(
          page: 120,
          updatedAt: later.add(const Duration(minutes: 1)),
          scope: 'assignment-old',
        );
        final now = DateTime(2026, 12, 31, 10);
        expect(
          resolveReaderStartPage(
            savedPage: 120,
            savedAt: now,
            fallbackPage: 1,
            wirdPages: <int>[1, 2, 3, 4, 5],
            now: now,
            savedScope: 'assignment-old',
            currentScope: 'assignment-new',
          ),
          1,
        );
        // Mazayada pages of the SAME assignment stay the computed position.
        expect(
          resolveReaderStartPage(
            savedPage: 120,
            savedAt: now,
            fallbackPage: 110,
            wirdPages: <int>[110, 111, 112],
            now: now,
            savedScope: 'assignment-same',
            currentScope: 'assignment-same',
          ),
          120,
        );
      },
    );

    test("switching accounts loads the other member's page", () async {
      repository.account = AccountReadingPosition(
        page: 40,
        updatedAt: later,
        scope: 'free',
      );
      container = build();
      await container.read(mushafReadingPositionProvider.notifier).reconciled();
      expect(container.read(mushafReadingPositionProvider), 40);

      repository.account = AccountReadingPosition(
        page: 12,
        updatedAt: later,
        scope: 'free',
      );
      container.dispose();
      container = build(account: 'account-b');
      expect(container.read(mushafReadingPositionProvider), isNull);
      await container.read(mushafReadingPositionProvider.notifier).reconciled();
      expect(container.read(mushafReadingPositionProvider), 12);
      // The first account's page is untouched.
      expect(store.readPosition('account-a')!.page, 40);
    });
  });
}

/// A [ReadingPositionRepository] that answers from memory.
class _FakePositionRepository extends ReadingPositionRepository {
  AccountReadingPosition? account;
  bool offline = false;
  final List<({int page, DateTime at, String? scope})> saves = [];

  @override
  Future<AccountReadingPosition?> fetch() async {
    if (offline) throw const ReadingPositionException(offline: true);
    return account;
  }

  @override
  Future<AccountReadingPosition?> save({
    required int page,
    required DateTime at,
    String? scope,
    String? idempotencyKey,
  }) async {
    if (offline) throw const ReadingPositionException(offline: true);
    saves.add((page: page, at: at, scope: scope));
    return account = AccountReadingPosition(
      page: page,
      updatedAt: at,
      scope: scope ?? account?.scope,
    );
  }
}
