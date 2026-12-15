import 'package:material_ui/material_ui.dart';

/// A card header's refresh action: the standard header button, which gives its
/// place to a contained loading indicator of the same size while [busy].
///
/// Card header actions are plain `IconButton.filledTonal`s without a style:
/// the MD3E small icon button draws [size] inside an [extent] hit target.
class BarRefreshButton extends StatelessWidget {
  const BarRefreshButton({
    super.key,
    required this.busy,
    required this.onPressed,
    this.tooltip = 'Refresh',
  });

  final bool busy;
  final VoidCallback? onPressed;
  final String tooltip;

  /// The visible MD3E small icon button.
  static const size = 40.0;

  /// The layout box of a header action, including its hit target.
  static const extent = kMinInteractiveDimension;

  @override
  Widget build(BuildContext context) => busy
      ? const SizedBox.square(
          dimension: extent,
          child: Center(
            child: LoadingIndicator.contained(
              constraints: .tightFor(width: size, height: size),
              semanticsLabel: 'Refreshing',
            ),
          ),
        )
      : IconButton.filledTonal(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: const Icon(Icons.refresh_rounded),
        );
}
