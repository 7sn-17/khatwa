import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/repositories/auth_repository.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockProfileRepository extends Mock implements ProfileRepository;

class _MockAuthRepository extends Mock implements AuthRepository;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockProfileRepository repository;
  late _MockAuthRepository auth;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    repository = _MockProfileRepository();
    auth = _MockAuthRepository();
  });

  ProviderContainer containerWith({AccountUser? account}) {
    final container = ProviderContainer(
      overrides: [
        profileRepositoryProvider.overrideWithValue(repository),
        authRepositoryProvider.overrideWithValue(auth),
        accountUserProvider.overrideWithValue(account),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('seeds the profile from Google when none exists yet', () async {
    when(() => repository.fetchProfile('u1')).thenAnswer((_) async => null);
    when(
      () => repository.upsertProfile(
        id: 'u1',
        displayName: 'Hasan',
        avatarUrl: 'https://img/1.png',
      ),
    ).thenAnswer((_) async => const Profile(id: 'u1', displayName: 'Hasan'));

    final container = containerWith(
      account: (
        id: 'u1',
        name: 'Hasan',
        avatarUrl: 'https://img/1.png',
        email: null,
      ),
    );
    final profile = await container.read(profileControllerProvider.future);

    expect(profile?.displayName, 'Hasan');
    verify(
      () => repository.upsertProfile(
        id: 'u1',
        displayName: 'Hasan',
        avatarUrl: 'https://img/1.png',
      ),
    ).called(1);
  });

  test('returns the stored profile when it already exists', () async {
    when(
      () => repository.fetchProfile('u1'),
    ).thenAnswer((_) async => const Profile(id: 'u1', displayName: 'Stored'));

    final container = containerWith(
      account: (id: 'u1', name: 'Hasan', avatarUrl: null, email: null),
    );
    final profile = await container.read(profileControllerProvider.future);

    expect(profile?.displayName, 'Stored');
    verifyNever(
      () => repository.upsertProfile(
        id: any(named: 'id'),
        displayName: any(named: 'displayName'),
        avatarUrl: any(named: 'avatarUrl'),
      ),
    );
  });

  test('is null when signed out and never hits the repository', () async {
    final container = containerWith();

    expect(await container.read(profileControllerProvider.future), isNull);
    verifyNever(() => repository.fetchProfile(any()));
  });

  test('rename trims the name and updates the state', () async {
    when(() => repository.fetchProfile('u1'))
        .thenAnswer((_) async => const Profile(id: 'u1', displayName: 'Old'));
    when(() => repository.updateDisplayName('u1', 'New'))
        .thenAnswer((_) async => const Profile(id: 'u1', displayName: 'New'));

    final container = containerWith(
      account: (id: 'u1', name: 'Old', avatarUrl: null, email: null),
    );
    await container.read(profileControllerProvider.future);
    await container.read(profileControllerProvider.notifier).rename('  New  ');

    expect(container.read(profileControllerProvider).value?.displayName, 'New');
    verify(() => repository.updateDisplayName('u1', 'New')).called(1);
  });

  test('deleteAccount delegates to the auth repository', () async {
    when(() => repository.fetchProfile('u1'))
        .thenAnswer((_) async => const Profile(id: 'u1', displayName: 'Hasan'));
    when(auth.deleteAccount).thenAnswer((_) async {});

    final container = containerWith(
      account: (id: 'u1', name: 'Hasan', avatarUrl: null, email: null),
    );
    await container.read(profileControllerProvider.future);
    await container.read(profileControllerProvider.notifier).deleteAccount();

    verify(auth.deleteAccount).called(1);
  });
}
