import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../l10n/l10n.dart';
import '../popups/bar_card_surface.dart';

import 'weather_backend.dart';
import 'weather_controller.dart';

/// Content shared by the bar card and the settings location dialog.
class WeatherLocationPicker extends StatefulWidget {
  const WeatherLocationPicker({
    super.key,
    required this.onClose,
    this.controller,
  });

  final VoidCallback onClose;
  final WeatherController? controller;

  @override
  State<WeatherLocationPicker> createState() => _WeatherLocationPickerState();
}

class _WeatherLocationPickerState extends State<WeatherLocationPicker> {
  late final _weather = widget.controller ?? WeatherController.instance;
  final _search = TextEditingController();
  String? _revision;
  String? _saveError;
  Timer? _debounce;
  int _searchGeneration = 0;
  bool _manual = false;
  bool _searching = false;
  List<WeatherLocation>? _matches;
  String? _searchError;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _searchChanged(String input) {
    _debounce?.cancel();
    final generation = ++_searchGeneration;
    final query = input.trim();
    final canSearch = !_manual && query.runes.length >= 2;
    setState(() {
      _searching = canSearch;
      _matches = null;
      _searchError = null;
    });
    if (!canSearch) return;

    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final matches = await _weather.backend.search(
          query,
          language: remyaLocale.languageCode,
        );
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _matches = matches;
          _searching = false;
        });
      } catch (_) {
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _searchError = l10n.couldNotFindLocationsTryAgain;
          _searching = false;
        });
      }
    });
  }

  void _setManual(bool value) {
    _manual = value;
    _searchChanged(_search.text);
  }

  Future<void> _select(WeatherLocation location) async {
    final revision = _revision;
    if (revision == null || _weather.savingLocation) return;
    setState(() => _saveError = null);
    if (await _weather.select(location, revision)) {
      if (mounted) widget.onClose();
    } else if (mounted) {
      setState(
        () =>
            _saveError = _weather.locationError ?? l10n.couldNotSaveTheLocation,
      );
    }
  }

  Future<void> _reloadLocations() async {
    await _weather.reload();
    if (mounted) {
      setState(() {
        _revision = _weather.locationRevision;
        _saveError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _weather,
    builder: (context, _) {
      _revision ??= _weather.locationRevision;
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final supporting = theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
      );
      final canSelect = _revision != null && !_weather.savingLocation;
      return BarCardSections(
        header: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                _manual ? l10n.enterCoordinates : l10n.locations,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            IconButton(
              tooltip: l10n.closeLocationPicker,
              onPressed: _weather.savingLocation ? null : widget.onClose,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
          ],
        ),
        children: [
          if (_saveError ?? (_revision == null ? _weather.locationError : null)
              case final error?)
            _PickerError(
              message: error,
              action: l10n.reload,
              onAction: _reloadLocations,
            ),
          if (_manual)
            _ManualLocationForm(
              onBack: () => _setManual(false),
              onSelect: canSelect ? _select : null,
              saving: _weather.savingLocation,
            )
          else ...[
            TextField(
              autofocus: true,
              controller: _search,
              enabled: !_weather.savingLocation,
              onChanged: _searchChanged,
              onSubmitted: (_) {
                final matches = _matches;
                if (canSelect && matches != null && matches.length == 1) {
                  unawaited(_select(matches.single));
                }
              },
              textInputAction: .search,
              decoration: InputDecoration(
                hintText: l10n.searchCityOrPostalCode,
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: colors.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: .circular(28),
                  borderSide: .none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: .circular(28),
                  borderSide: BorderSide(color: colors.primary, width: 2),
                ),
              ),
            ),
            if (_searching)
              LinearProgressIndicator(
                semanticsLabel: l10n.searchingForLocations,
              )
            else if (_searchError case final error?)
              _PickerError(
                message: error,
                action: l10n.retry,
                onAction: () => _searchChanged(_search.text),
              )
            else if (_matches case final results?)
              if (results.isEmpty)
                Semantics(
                  liveRegion: true,
                  child: Text(l10n.noMatchingLocations),
                )
              else
                for (final result in results)
                  _LocationResult(
                    location: result,
                    selected: sameWeatherLocation(_weather.location, result),
                    onTap: canSelect ? () => _select(result) : null,
                  )
            else if (_weather.saved.isNotEmpty) ...[
              Text(l10n.saved, style: theme.textTheme.labelLarge),
              for (final entry in _weather.saved)
                _LocationResult(
                  location: entry,
                  selected: sameWeatherLocation(_weather.location, entry),
                  onTap: canSelect ? () => _select(entry) : null,
                ),
            ],
            Align(
              alignment: .centerLeft,
              child: TextButton(
                onPressed: _weather.savingLocation
                    ? null
                    : () => _setManual(true),
                child: Text(l10n.enterCoordinates),
              ),
            ),
          ],
          Text(l10n.searchesAndCoordinatesAreSentToOpen, style: supporting),
        ],
      );
    },
  );
}

InputDecoration _field(ColorScheme colors, String label, {String? helper}) =>
    InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 3,
      filled: true,
      fillColor: colors.surfaceContainerHighest,
      border: OutlineInputBorder(
        borderRadius: .circular(12),
        borderSide: .none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: .circular(12),
        borderSide: BorderSide(color: colors.primary, width: 2),
      ),
    );

class _LocationResult extends StatelessWidget {
  const _LocationResult({
    required this.location,
    required this.selected,
    required this.onTap,
  });

  final WeatherLocation location;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final region = weatherRegion(location);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colors.secondaryContainer
            : colors.surfaceContainerHigh,
        borderRadius: .circular(16),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: Padding(
              padding: const .symmetric(horizontal: 16, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      mainAxisSize: .min,
                      spacing: 2,
                      children: [
                        Text(location.name, style: theme.textTheme.bodyLarge),
                        if (region.isNotEmpty)
                          Text(
                            region,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, size: 20, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ManualLocationForm extends StatefulWidget {
  const _ManualLocationForm({
    required this.onBack,
    required this.onSelect,
    required this.saving,
  });

  final VoidCallback onBack;
  final ValueChanged<WeatherLocation>? onSelect;
  final bool saving;

  @override
  State<_ManualLocationForm> createState() => _ManualLocationFormState();
}

class _ManualLocationFormState extends State<_ManualLocationForm> {
  final _form = GlobalKey<FormState>();
  late String _name;
  late double _latitude;
  late double _longitude;

  static double? _parse(String? value) =>
      double.tryParse((value ?? '').trim().replaceAll(',', '.'));

  static String? _coordinateError(String? value, int bound) {
    final parsed = _parse(value);
    return parsed != null && parsed >= -bound && parsed <= bound
        ? null
        : l10n.enterAValueBetween(bound: bound);
  }

  void _submit() {
    final select = widget.onSelect;
    if (select == null || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    select(
      WeatherLocation(name: _name, latitude: _latitude, longitude: _longitude),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Form(
      key: _form,
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          TextFormField(
            autofocus: true,
            enabled: !widget.saving,
            textInputAction: .next,
            decoration: _field(colors, l10n.locationName),
            validator: (value) {
              final label = value?.trim() ?? '';
              return label.isEmpty ||
                      utf8.encode(label).length > 256 ||
                      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(label)
                  ? l10n.enterAValidLocationName
                  : null;
            },
            onSaved: (value) => _name = value!.trim(),
          ),
          TextFormField(
            enabled: !widget.saving,
            textInputAction: .next,
            decoration: _field(colors, l10n.latitude),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            validator: (value) => _coordinateError(value, 90),
            onSaved: (value) => _latitude = _parse(value)!,
          ),
          TextFormField(
            enabled: !widget.saving,
            decoration: _field(colors, l10n.longitude),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            onFieldSubmitted: (_) => _submit(),
            validator: (value) => _coordinateError(value, 180),
            onSaved: (value) => _longitude = _parse(value)!,
          ),
          Align(
            alignment: .centerRight,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: widget.saving ? null : widget.onBack,
                  child: Text(l10n.back),
                ),
                FilledButton(
                  onPressed: widget.onSelect == null ? null : _submit,
                  child: Text(widget.saving ? l10n.saving : l10n.saveLocation),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerError extends StatelessWidget {
  const _PickerError({
    required this.message,
    required this.action,
    required this.onAction,
  });

  final String message;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(child: Semantics(liveRegion: true, child: Text(message))),
      TextButton(onPressed: onAction, child: Text(action)),
    ],
  );
}
