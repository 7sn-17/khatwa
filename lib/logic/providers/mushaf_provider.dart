import 'package:khatwa/data/repositories/mushaf_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_provider.g.dart';

/// The local mushaf (pages, surah names and ayah ranges).
///
/// Kept alive: it is stateless and cheap, and the reader rebuilds often.
@Riverpod(keepAlive: true)
MushafRepository mushafRepository(Ref ref) => const MushafRepository();
