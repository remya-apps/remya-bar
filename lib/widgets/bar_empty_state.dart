import 'package:material_ui/material_ui.dart';

/// Nothing to list: an icon in a soft circle above a short label.
class BarEmptyState extends StatelessWidget {
  const BarEmptyState({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const .symmetric(vertical: 32),
      child: Column(
        mainAxisSize: .min,
        spacing: 12,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: colors.surfaceContainerHigh,
            child: Icon(icon, size: 24, color: colors.onSurfaceVariant),
          ),
          Text(label, style: theme.textTheme.labelLarge),
        ],
      ),
    );
  }
}
