import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_ranking_provider.g.dart';

/// A request, from outside the ranking tab, to show the current points board.
///
/// The season announcement's «عرض التصنيف» asks for the live ranking, never the
/// ended period: the shell switches to the Ranking tab and the tab resets to
/// the all-time points classification when this counter rises.
@Riverpod(keepAlive: true)
class OpenRanking extends _$OpenRanking {
  @override
  int build() => 0;

  void request() => state++;
}
