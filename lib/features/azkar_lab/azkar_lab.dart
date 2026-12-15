/// The Azkar Lab's public surface.
///
/// One import for anything outside the module. Nothing in the production app
/// imports it, and the isolation test fails the build if that ever changes.
/// The lab stays disconnected until the owner approves integration; see
/// `docs/azkar-lab.md`.
library;

export 'application/azkar_lab_providers.dart';
export 'data/azkar_repository.dart';
export 'data/demo_azkar_data.dart';
export 'data/demo_azkar_repository.dart';
export 'domain/azkar_category.dart';
export 'domain/azkar_validation.dart';
export 'domain/zikr.dart';
export 'domain/zikr_schedule.dart';
export 'presentation/azkar_lab_home_screen.dart';
