import 'package:material_ui/material_ui.dart';

class BarPopupButton extends StatelessWidget {
  const BarPopupButton(
    this.icon,
    this.label,
    this.onPressed, {
    super.key,
    this.selected = false,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton.filled(
      tooltip: label,
      isSelected: selected,
      onPressed: onPressed,
      icon: icon,
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        fixedSize: const WidgetStatePropertyAll(Size.square(40)),
        minimumSize: const WidgetStatePropertyAll(Size.square(40)),
        tapTargetSize: .shrinkWrap,
        // Unselected popup buttons sit flat on the card surface.
        backgroundColor: .resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? null : Colors.transparent,
        ),
        foregroundColor: .resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ||
                  states.contains(WidgetState.disabled)
              ? null
              : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
