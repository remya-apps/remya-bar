import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'weather_backend.dart';
import 'weather_controller.dart';
import 'weather_presentation.dart';

/// The card header's location button: switches between saved places.
class WeatherLocationMenu extends StatelessWidget {
  const WeatherLocationMenu({
    super.key,
    required this.weather,
    required this.format,
    required this.onAdd,
  });

  final WeatherController weather;
  final WeatherFormat format;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = weather.location;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      // MD3E menu: a rounder container with inset, rounded items.
      // shortcut: material_ui lacks the MD3E grouped menu (separate segments
      // with gaps), so groups share one container; adopt it once it lands.
      style: const MenuStyle(
        padding: WidgetStatePropertyAll(.all(4)),
        minimumSize: WidgetStatePropertyAll(Size(240, 0)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: .all(.circular(16))),
        ),
      ),
      onOpen: () => unawaited(weather.loadPreviews()),
      menuChildren: [
        for (final entry in weather.menuLocations)
          _entry(context, entry, sameWeatherLocation(selected, entry)),
        const Divider(height: 9, indent: 12, endIndent: 12),
        MenuItemButton(
          style: _itemStyle(),
          leadingIcon: const Icon(Icons.add_rounded),
          onPressed: onAdd,
          child: Text(l10n.addLocation),
        ),
      ],
      builder: (context, menu, _) {
        final open = menu.isOpen;
        return FilledButton.tonal(
          onPressed: () => open ? menu.close() : menu.open(),
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const .fromLTRB(12, 0, 8, 0),
            tapTargetSize: .shrinkWrap,
            // Material animates the shape change: the MD3E morph on open.
            shape: RoundedRectangleBorder(
              borderRadius: .circular(open ? 12 : 20),
            ),
          ),
          // No pin: the narrow card header needs the room for the name.
          child: Row(
            mainAxisSize: .min,
            spacing: 2,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Text(
                    selected?.name ?? l10n.location,
                    maxLines: 1,
                    overflow: .ellipsis,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                child: Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 20,
                  color: colors.onSecondaryContainer,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _entry(BuildContext context, WeatherLocation entry, bool active) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = active
        ? weather.snapshot?.current
        : weather.previews[entry]?.snapshot?.current;
    final condition = current == null
        ? null
        : weatherCondition(current.condition, current.weatherCode);
    return MenuItemButton(
      style: _itemStyle(
        background: active ? colors.secondaryContainer : null,
        foreground: active ? colors.onSecondaryContainer : null,
        height: 56,
      ),
      leadingIcon: const Icon(Icons.location_on_outlined),
      trailingIcon: current == null
          ? null
          : Padding(
              padding: const .only(left: 24),
              child: Text(format.temperature(current.temperatureC)),
            ),
      onPressed: active
          ? () {}
          : () {
              final revision = weather.locationRevision;
              if (revision != null) {
                unawaited(weather.select(entry, revision));
              }
            },
      child: Semantics(
        selected: active,
        child: Column(
          crossAxisAlignment: .start,
          mainAxisSize: .min,
          spacing: 2,
          children: [
            Text(entry.name),
            if (condition != null)
              Text(
                condition,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: active
                      ? colors.onSecondaryContainer
                      : colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// M3 menu items: 16 px insets and room between icon, text and value.
  static ButtonStyle _itemStyle({
    Color? background,
    Color? foreground,
    double height = 48,
  }) => MenuItemButton.styleFrom(
    backgroundColor: background,
    foregroundColor: foreground,
    iconColor: foreground,
    padding: const .symmetric(horizontal: 12),
    minimumSize: Size(0, height),
    shape: const RoundedRectangleBorder(borderRadius: .all(.circular(12))),
  );
}
