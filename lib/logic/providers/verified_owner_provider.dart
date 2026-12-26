import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'verified_owner_provider.g.dart';

/// The verified app owner's member id, read once from the server.
@Riverpod(keepAlive: true)
Future<String?> verifiedOwnerId(Ref ref) =>
    ref.watch(profileRepositoryProvider).fetchVerifiedOwnerId();
