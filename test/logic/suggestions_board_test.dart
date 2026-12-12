import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/suggestion_exception.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/repositories/suggestions_repository.dart';
import 'package:khatwa/logic/providers/suggestions_provider.dart';
import 'package:mocktail/mocktail.dart';

class _MockSuggestions extends Mock implements SuggestionsRepository {}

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
      ),
    ).thenAnswer((_) async => const <Suggestion>[]);
    when(
      () => repository.fetchDone(
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
      ),
    ).thenAnswer((_) async => const <Suggestion>[]);
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [suggestionsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  void stubActive(List<Suggestion> rows) {
    when(
      () => repository.fetchActive(
        sort: any(named: 'sort'),
        limit: any(named: 'limit'),
        offset: any(named: 'offset'),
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
    when(() => repository.toggleLike('a'))
        .thenAnswer((_) async => _suggestion('a', likes: 3, liked: true));

    final container = makeContainer();
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);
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

  test('a refused like puts the card back exactly and rethrows', () async {
    stubActive(<Suggestion>[_suggestion('a', likes: 2)]);
    when(() => repository.toggleLike('a'))
        .thenThrow(const SuggestionException(SuggestionError.notFound));

    final container = makeContainer();
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);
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
    when(() => repository.toggleLike('b'))
        .thenAnswer((_) async => _suggestion('b', likes: 5, liked: true));

    final container = makeContainer();
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);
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
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);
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
      ),
    ).thenAnswer((_) async => List<Suggestion>.of(rows));
    when(() => repository.delete('a')).thenAnswer((_) async {
      rows = <Suggestion>[_suggestion('b')];
      return _suggestion('a', likes: 2);
    });
    when(() => repository.restore('a'))
        .thenAnswer((_) async => _suggestion('a', likes: 2));

    final container = makeContainer();
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);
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
    await container.read(suggestionsBoardProvider.future);
    final notifier = container.read(suggestionsBoardProvider.notifier);

    notifier.insert(_suggestion('new'));
    // Zero likes: after the liked card, and first among the zero-like ones
    // (it is the newest, and that is the server's tie order).
    expect(
      container.read(suggestionsBoardProvider).value!.active.map((s) => s.id),
      <String>['a', 'new', 'b'],
    );
  });
}
