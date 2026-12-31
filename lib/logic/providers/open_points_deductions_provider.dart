import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'open_points_deductions_provider.g.dart';

/// A request, from outside Statistics, to open «مصدر النقاط» on its
/// deductions detail. Triggered by tapping a points-deduction notification.
@Riverpod(keepAlive: true)
class OpenPointsDeductions extends _$OpenPointsDeductions {
  @override
  int build() => 0;

  void request() => state++;
}
