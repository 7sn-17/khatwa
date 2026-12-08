import 'package:material_ui/material_ui.dart';

/// A reserved action for a feature that ships in a later phase.
///
/// It renders nothing while [enabled] is false, so the screen already holds the
/// place and no layout work is needed when the feature lands.
class FeatureAction extends StatelessWidget {
  /// Creates a reserved action.
  const FeatureAction({
    required this.enabled,
    required this.icon,
    required this.label,
    this.onPressed,
    super.key,
  });

  /// Whether the feature is available in this build.
  final bool enabled;

  /// The action's icon.
  final IconData icon;

  /// The action's label (also its tooltip).
  final String label;

  /// Called when the action is pressed.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    return IconButton(onPressed: onPressed, icon: Icon(icon), tooltip: label);
  }
}
