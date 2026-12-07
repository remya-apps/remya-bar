import 'package:material_ui/material_ui.dart';

/// A card, or a card section, that cannot show anything until the user sets
/// it up (choose a location, connect Google) or retries a first load.
/// See docs/ui/setup-prompts.md.
class BarSetupPrompt extends StatelessWidget {
  const BarSetupPrompt({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    required this.detail,
    required this.action,
    required this.onAction,
    this.actionIcon,
    this.tonal = false,
    this.secondary,
    this.onSecondary,
    this.inline = false,
  }) : assert(icon != null || leading != null);

  /// The cookie glyph; [leading] replaces it with a feature-drawn glyph.
  final IconData? icon;
  final Widget? leading;

  final String title;
  final String detail;

  /// The one next step. Disabled with a null [onAction] when the
  /// installation cannot do it, with [detail] saying why.
  final String action;
  final VoidCallback? onAction;
  final IconData? actionIcon;

  /// Tonal for Retry and Cancel sign-in; filled for the step that sets up.
  final bool tonal;

  /// A way out, such as `Not now`, for prompts the user may dismiss.
  final String? secondary;
  final VoidCallback? onSecondary;

  /// A section that shares the card with other content uses the smaller size.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = inline ? 56.0 : 80.0;
    final label = Text(action);
    final icon = actionIcon == null ? null : Icon(actionIcon);
    final button = switch ((tonal, icon)) {
      (true, final icon?) => FilledButton.tonalIcon(
        onPressed: onAction,
        icon: icon,
        label: label,
      ),
      (true, null) => FilledButton.tonal(onPressed: onAction, child: label),
      (false, final icon?) => FilledButton.icon(
        onPressed: onAction,
        icon: icon,
        label: label,
      ),
      (false, null) => FilledButton(onPressed: onAction, child: label),
    };
    return Padding(
      padding: .symmetric(vertical: inline ? 16 : 24),
      child: Column(
        spacing: inline ? 8 : 12,
        children: [
          SizedBox.square(
            dimension: size,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.surfaceContainerHighest,
                shape: MaterialShapeBorder(shape: MaterialShapes.cookie12Sided),
              ),
              child: Center(
                child:
                    leading ??
                    Icon(
                      this.icon,
                      size: inline ? 28 : 36,
                      color: colors.onSurface,
                    ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            textAlign: .center,
            style: inline
                ? theme.textTheme.titleMedium
                : theme.textTheme.titleLarge,
          ),
          Text(
            detail,
            textAlign: .center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            alignment: .center,
            spacing: 8,
            runSpacing: 8,
            children: [
              button,
              if (secondary case final secondary?)
                TextButton(onPressed: onSecondary, child: Text(secondary)),
            ],
          ),
        ],
      ),
    );
  }
}
