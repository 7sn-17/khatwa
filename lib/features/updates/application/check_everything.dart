import 'package:khatwa/features/updates/application/patch_controller.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';

/// The **one** update action the member has: check the full APK, then the fast
/// update — in that order, silently (owner, 2026-12-13).
///
/// There is deliberately no second switch and no status readout. The member
/// taps «تحديثات التطبيق» once and the app does the rest:
///
/// * the **full release** is asked first, and it wins — a newer APK supersedes
///   any patch of this build, so the member is never shown two prompts;
/// * only when there is no full release does the **fast update** run, which
///   downloads in the background behind the top progress strip and applies on
///   the next launch, where «ما الجديد» greets it.
///
/// Errors never surface from here: the release channel states its own one
/// sentence, and the patch channel is silent by design — a failed background
/// check must not become a dialog.
///
/// It is a plain function over the two notifiers, so its order and its
/// step-aside are testable without a screen.
Future<void> checkEverything({
  required UpdateController updates,
  required PatchController patches,
}) async {
  await updates.check(force: true);
  // The full release wins: nothing else should download or prompt.
  if (updates.state.hasUpdate) return;
  await patches.checkNow();
}
