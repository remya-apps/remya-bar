import 'package:material_ui/material_ui.dart';

ThemeData barTheme(ThemeData theme) => theme.copyWith(
  textTheme: _typography(theme.textTheme),
  primaryTextTheme: _typography(theme.primaryTextTheme),
);

// Emphasized styles follow their base style's bar size.
TextTheme _typography(TextTheme type) => type.copyWith(
  labelSmall: type.labelSmall?.copyWith(fontSize: 16, height: 1),
  labelMedium: type.labelMedium?.copyWith(fontSize: 16, height: 1),
  labelLarge: type.labelLarge?.copyWith(fontSize: 16, height: 1),
  bodySmall: type.bodySmall?.copyWith(fontSize: 13),
  bodyMedium: type.bodyMedium?.copyWith(fontSize: 16),
  bodyLarge: type.bodyLarge?.copyWith(fontSize: 16),
  titleMedium: type.titleMedium?.copyWith(fontSize: 19),
  titleLarge: type.titleLarge?.copyWith(fontSize: 22),
  labelSmallEmphasized: type.labelSmallEmphasized?.copyWith(
    fontSize: 16,
    height: 1,
  ),
  labelMediumEmphasized: type.labelMediumEmphasized?.copyWith(
    fontSize: 16,
    height: 1,
  ),
  labelLargeEmphasized: type.labelLargeEmphasized?.copyWith(
    fontSize: 16,
    height: 1,
  ),
  bodySmallEmphasized: type.bodySmallEmphasized?.copyWith(fontSize: 13),
  bodyMediumEmphasized: type.bodyMediumEmphasized?.copyWith(fontSize: 16),
  bodyLargeEmphasized: type.bodyLargeEmphasized?.copyWith(fontSize: 16),
  titleMediumEmphasized: type.titleMediumEmphasized?.copyWith(fontSize: 19),
  titleLargeEmphasized: type.titleLargeEmphasized?.copyWith(fontSize: 22),
);
