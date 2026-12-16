import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/suggestion_exception.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/repositories/suggestions_repository.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:mocktail/mocktail.dart';

class _MockSuggestions extends Mock implements SuggestionsRepository;

Suggestion _suggestion(
  String id, {
  int likes = 0,
  bool liked = false,
  SuggestionStatus status = SuggestionStatus.open,
}) => Suggestion(
  id: id,
  title: 'اقتراح $id',
  body: '',
  category: SuggestionCategory.newFeature,
  status: status,
  likesCount: likes,
  likedByMe: liked,
);

/// The board's write contract, held down without a server:
///
///   * both lists load together, and nothing is invented locally;
///   * a like is optimistic, then takes the server's own row;
///   * a refused like puts the card back exactly as it was and rethrows;
///   * the re-sort waits for the screen (so a card cannot jump under a finger)
///     and keeps the server's own tie order when it does run;
///   * a state change moves the card between the two lists;
///   * a delete takes the card out, and its undo brings it back in place.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => registerFallbackValue(SuggestionSort.likes));

  late _MockSuggestions repository;

  setUp(() {
    repository = _MockSuggestions();
    when(
      () => repository.fetchActive(
        sort: any(named: 'sort'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer((_) async => const <Suggestion>[]);
    when(
      () => repository.fetchDone(
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer((_) async => const <Suggestion>[]);
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        suggestionsRepositoryProvider.overrideWithValue(repository),
        // The board asks the app-admin flag before it asks for the admin read;
        // this keeps the test off the network and on the public shape.
        myAppAdminProvider.overrideWith((ref) async => false),
      ],
    );
    addTearDown(container.dispose);
    // The board is auto-disposed, so a bare `read` of its future loses its
    // listener and Riverpod disposes it mid-load. Keeping one listener is what
    // the widget tree does in the app.
    final sub = container.listen(suggestionsBoardProvider, (_, _) {});
    addTearDown(sub.close);
    return container;
  }

  void stubActive(List<Suggestion> rows) {
    when(
      () => repository.fetchActive(
        sort: any(named: 'sort'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer((_) async => rows);
  }

  test('the board loads the active list and the implemented one', () async {
    stubActive(<Suggestion>[
      _suggestion('a', likes: 4),
      _suggestion('b', likes: 1),
    ]);
    when(
      () => repository.fetchDone(
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer((_) async => <Suggestion>[_suggestion('done')]);

    final container = makeContainer();
    final state = await container.read(suggestionsBoardProvider.future);

    expect(state.active.map((s) => s.id), <String>['a', 'b']);
    expect(state.done.single.id, 'done');
    expect(state.sort, SuggestionSort.likes);
    // Two rows is under one page, so there is nothing more to fetch.
    expect(state.hasMoreActive, isFalse);
  });

  test('a like is optimistic, then settles on the server number', () async {
    stubActive(<Suggestion>[_suggestion('a', likes: 2)]);
    when(() => repository.setLike('a', liked: true))
        .thenAnswer((_) async => _suggestion('a', likes: 3, liked: true));

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.active.single;

    final pending = notifier.like(card);
    // Before the server answers: the heart and the count have already moved.
    final optimistic = container.read(suggestionsBoardProvider).value!.active;
    expect(optimistic.single.likesCount, 3);
    expect(optimistic.single.likedByMe, isTrue);

    await pending;
    final settled = container.read(suggestionsBoardProvider).value!.active;
    expect(settled.single.likesCount, 3);
    expect(settled.single.likedByMe, isTrue);
  });

  // The reported bug (owner, 2026-12-17): the admin read had lost
  // `liked_by_me`, so a card the member had already liked came back looking
  // unliked and the next tap *removed* the like — the heart went out and the
  // number fell. The write now says what the member means, so a stale card can
  // only ever be corrected, never inverted.
  test('a stale card cannot invert the member’s intent', () async {
    stubActive(<Suggestion>[_suggestion('a', likes: 3)]);
    when(() => repository.setLike('a', liked: true))
        .thenAnswer((_) async => _suggestion('a', likes: 3, liked: true));

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.active.single;

    await notifier.like(card);

    // The server was told «I like this», and its own row is what lands: the
    // like is there and the count is the server's — never 4, never 2.
    verify(() => repository.setLike('a', liked: true)).called(1);
    final settled = container.read(suggestionsBoardProvider).value!.active;
    expect(settled.single.likedByMe, isTrue);
    expect(settled.single.likesCount, 3);
  });

  // The reported bug (owner, 2026-12-13): the like handler searched only the
  // active list and returned early otherwise, so a tap on an implemented card
  // did nothing at all — no heart, no count, and no request.
  test('an implemented suggestion takes a like, and its count moves', () async {
    when(
      () => repository.fetchDone(
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer(
      (_) async => <Suggestion>[
        _suggestion('done', likes: 5, status: SuggestionStatus.done),
      ],
    );
    when(() => repository.setLike('done', liked: true)).thenAnswer(
      (_) async => _suggestion(
        'done',
        likes: 6,
        liked: true,
        status: SuggestionStatus.done,
      ),
    );

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.done.single;

    final pending = notifier.like(card);
    // Before the server answers: the tap is never dropped.
    final optimistic = container.read(suggestionsBoardProvider).value!.done;
    expect(optimistic.single.likesCount, 6);
    expect(optimistic.single.likedByMe, isTrue);

    await pending;
    final settled = container.read(suggestionsBoardProvider).value!.done;
    expect(settled.single.likesCount, 6);
    expect(settled.single.likedByMe, isTrue);
    verify(() => repository.setLike('done', liked: true)).called(1);
    // «تم تنفيذها» keeps its own order, and the active list is untouched.
    expect(container.read(suggestionsBoardProvider).value!.active, isEmpty);
  });

  test('a refused like puts the card back exactly and rethrows', () async {
    stubActive(<Suggestion>[_suggestion('a', likes: 2)]);
    when(() => repository.setLike('a', liked: true))
        .thenThrow(const SuggestionException(SuggestionError.notFound));

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.active.single;

    await expectLater(notifier.like(card), throwsA(isA<SuggestionException>()));
    final after = container.read(suggestionsBoardProvider).value!.active;
    expect(after.single.likesCount, 2);
    expect(after.single.likedByMe, isFalse);
  });

  test('the re-sort keeps the server’s tie order', () async {
    stubActive(<Suggestion>[
      _suggestion('a', likes: 2),
      _suggestion('b', likes: 2),
    ]);
    when(() => repository.setLike('b', liked: true))
        .thenAnswer((_) async => _suggestion('b', likes: 5, liked: true));

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container
        .read(suggestionsBoardProvider)
        .value!
        .active
        .firstWhere((s) => s.id == 'b');
    await notifier.like(card);

    // Still where it was until the screen asks (the 520ms beat).
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['a', 'b'],
    );

    notifier.resortLikes();
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['b', 'a'],
    );
  });

  test('a state change moves the card between the two lists', () async {
    stubActive(<Suggestion>[_suggestion('a'), _suggestion('b')]);
    when(() => repository.setStatus('a', SuggestionStatus.done)).thenAnswer(
      (_) async => _suggestion('a', likes: 3, status: SuggestionStatus.done),
    );

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.active.first;

    final updated = await notifier.setStatus(card, SuggestionStatus.done);
    expect(updated.status, SuggestionStatus.done);

    final state = container.read(suggestionsBoardProvider).value!;
    expect(state.active.map((s) => s.id), <String>['b']);
    expect(state.done.single.id, 'a');
    // The write is no longer in flight, so the card is live again.
    expect(state.saving, isEmpty);
  });

  test('a delete takes the card out and the undo brings it back', () async {
    var rows = <Suggestion>[_suggestion('a', likes: 2), _suggestion('b')];
    when(
      () => repository.fetchActive(
        sort: any(named: 'sort'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
        asAdmin: any(named: 'asAdmin'),
      ),
    ).thenAnswer((_) async => List<Suggestion>.of(rows));
    when(() => repository.delete('a')).thenAnswer((_) async {
      rows = <Suggestion>[_suggestion('b')];
      return _suggestion('a', likes: 2);
    });
    when(() => repository.restore('a'))
        .thenAnswer((_) async => _suggestion('a', likes: 2));

    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;
    final card = container.read(suggestionsBoardProvider).value!.active.first;

    final where = await notifier.delete(card);
    expect(where.index, 0);
    expect(where.done, isFalse);
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['b'],
    );

    await notifier.restore(card, where);
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['a', 'b'],
    );
  });

  test('a fresh suggestion goes where the like order would put it', () async {
    stubActive(<Suggestion>[_suggestion('a', likes: 3), _suggestion('b')]);
    final container = makeContainer();
    final notifier = container.read(suggestionsBoardProvider.notifier);
    await notifier.future;

    notifier.insert(_suggestion('new'));
    // Zero likes: after the liked card, and first among the zero-like ones
    // (it is the newest, and that is the server's tie order).
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['a', 'new', 'b'],
    );
  });
}
