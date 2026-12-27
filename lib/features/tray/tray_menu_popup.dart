import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'tray_icon.dart';

const trayMenuMaxHeight = 480.0;

TextStyle? _rowStyle(ThemeData theme) =>
    theme.textTheme.bodySmall?.copyWith(fontSize: 14);

TextStyle? _titleStyle(ThemeData theme) =>
    theme.textTheme.bodySmallEmphasized?.copyWith(fontSize: 12);

/// The window width that fits the labels of one menu page, within limits.
double trayMenuWidth(BuildContext context, Map<String, Object?> data) {
  final theme = Theme.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final scale = scaler.scale(14) / 14;
  final minWidth = (160 * scale).clamp(160.0, 420.0);
  final maxWidth = (280 * scale).clamp(280.0, 420.0);
  final painter = TextPainter(
    textDirection: Directionality.of(context),
    textScaler: scaler,
    maxLines: 1,
  );
  var width = minWidth;
  void fit(String label, TextStyle? style, double chrome) {
    if (width >= maxWidth) return;
    painter
      ..text = TextSpan(text: label, style: style)
      ..layout();
    // One spare pixel keeps rounding from truncating the widest label.
    width = math.max(width, painter.width.ceilToDouble() + 1 + chrome);
  }

  // Menu and row padding, the icon slot and its gap.
  const row = 8 + 24 + 18 + 12.0;
  final style = _rowStyle(theme);
  final root = data['parent'] == 0;
  fit(
    data['title'] as String,
    root ? _titleStyle(theme) : style,
    root ? 8 + 24 + 18 + 8 : row,
  );
  if (root && data['canFold'] == true) {
    fit(_foldLabel(data), style, row);
  }
  if (data['nativeMenu'] == true) {
    fit(_openLabel, style, row);
    fit(_nativeLabel, style, row);
  }
  for (final entry in (data['entries'] as List).whereType<Map>()) {
    if (entry['separator'] == true) continue;
    fit(
      entry['label'] as String,
      style,
      entry['submenu'] == true ? row + 12 + 18 : row,
    );
  }
  painter.dispose();
  return math.min(width, maxWidth);
}

String get _openLabel => l10n.openApplication;
String get _nativeLabel => l10n.applicationMenu;

String _foldLabel(Map<String, Object?> data) =>
    data['folded'] == true ? l10n.pinToTray : l10n.moveToOverflow;

class TrayMenuPopup extends StatefulWidget {
  const TrayMenuPopup({super.key, required this.data, required this.onAction});
  final Map<String, Object?> data;
  final Future<void> Function(Map<String, Object?>) onAction;

  @override
  State<TrayMenuPopup> createState() => _TrayMenuPopupState();
}

class _TrayMenuPopupState extends State<TrayMenuPopup> {
  bool _busy = false;
  final _focus = FocusNode(debugLabel: 'Tray menu', skipTraversal: true);

  @override
  void didUpdateWidget(TrayMenuPopup oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Changing page removes the focused row.
    if (oldWidget.data['parent'] != widget.data['parent']) {
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _focusEdge({required bool last}) {
    final rows = _focus.traversalDescendants;
    if (rows.isEmpty) return;
    final row = last ? rows.last : rows.first;
    row.requestFocus();
    Scrollable.ensureVisible(
      row.context!,
      alignmentPolicy: last ? .keepVisibleAtEnd : .keepVisibleAtStart,
    );
  }

  void _moveFocus({required bool forward}) {
    final row = FocusManager.instance.primaryFocus;
    if (row == null || row == _focus) {
      _focusEdge(last: !forward);
    } else {
      forward ? row.nextFocus() : row.previousFocus();
    }
  }

  Future<void> _dispatch(String action, [Map<String, Object?>? entry]) async {
    if (_busy && action != 'close') return;
    setState(() => _busy = true);
    try {
      await widget.onAction({
        'action': action,
        'token': widget.data['token'],
        ...?entry,
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final root = data['parent'] == 0;
    final entries = (data['entries'] as List).whereType<Map>().toList();
    final lastDivider = entries.lastIndexWhere(
      (entry) => entry['separator'] == true,
    );
    final tailStart = lastDivider == -1
        ? entries.indexWhere(_isDestructive)
        : lastDivider + 1;
    final pinTail =
        root &&
        tailStart != -1 &&
        entries.length - tailStart <= 3 &&
        entries.skip(tailStart).any(_isDestructive);
    final tail = pinTail ? entries.sublist(tailStart) : const <Map>[];
    final body = !pinTail
        ? entries
        : entries.sublist(0, lastDivider == -1 ? tailStart : lastDivider);
    final canFold = root && data['canFold'] == true;
    final colors = Theme.of(context).colorScheme;
    final titleStyle = _titleStyle(Theme.of(context))
        ?.copyWith(color: colors.onSurfaceVariant);
    final fold = _MenuRow(
      label: _foldLabel(data),
      icon: data['folded'] == true
          ? const Icon(Icons.push_pin_outlined)
          : const _DrawerIcon(),
      onTap: _busy ? null : () => _dispatch('tray.fold'),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            _dispatch('close'),
        if (!root)
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _dispatch('tray.back'),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveFocus(forward: true),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveFocus(forward: false),
        const SingleActivator(LogicalKeyboardKey.home): () =>
            _focusEdge(last: false),
        const SingleActivator(LogicalKeyboardKey.end): () =>
            _focusEdge(last: true),
      },
      // Reading order would mix clipped rows with the pinned ones below them.
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: trayMenuMaxHeight),
            child: Material(
              color: colors.surfaceContainer,
              borderRadius: .circular(16),
              elevation: 2,
              clipBehavior: .antiAlias,
              child: Padding(
                padding: const .all(4),
                child: Column(
                  mainAxisSize: .min,
                  crossAxisAlignment: .stretch,
                  children: [
                    if (root)
                      Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        padding: const .symmetric(horizontal: 12, vertical: 5),
                        child: Row(
                          spacing: 8,
                          children: [
                            TrayIcon(data: data['artwork'] as Map, size: 18),
                            Expanded(
                              child: Text(
                                data['title'] as String,
                                style: titleStyle,
                                overflow: .ellipsis,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      _MenuRow(
                        label: data['title'] as String,
                        icon: const Icon(Icons.chevron_left_rounded),
                        onTap: _busy ? null : () => _dispatch('tray.back'),
                      ),
                    if (body.isNotEmpty ||
                        data['nativeMenu'] == true ||
                        !root) ...[
                      const _MenuDivider(),
                      Flexible(
                        child: _MenuScroll(
                          key: PageStorageKey((data['token'], data['parent'])),
                          children: [
                            if (data['nativeMenu'] == true) ...[
                              _MenuRow(
                                label: _openLabel,
                                icon: const Icon(Icons.open_in_new_rounded),
                                onTap: _busy
                                    ? null
                                    : () => _dispatch('tray.activate'),
                              ),
                              _MenuRow(
                                label: _nativeLabel,
                                icon: const Icon(Icons.more_horiz_rounded),
                                onTap: _busy
                                    ? null
                                    : () => _dispatch('tray.context'),
                              ),
                            ],
                            for (final entry in body) _entry(entry),
                            if (entries.isEmpty && !root)
                              _MenuRow(label: l10n.noMenuItems),
                          ],
                        ),
                      ),
                    ],
                    if (canFold) ...[const _MenuDivider(), fold],
                    if (tail.isNotEmpty) ...[
                      const _MenuDivider(),
                      for (final entry in tail) _entry(entry),
                    ],
                    if (data['error'] case final String error)
                      Padding(
                        padding: const .all(12),
                        child: Text(
                          error,
                          style: TextStyle(color: colors.error),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _entry(Map entry) => entry['separator'] == true
      ? const _MenuDivider()
      : _applicationRow(entry);

  Widget _applicationRow(Map entry) {
    final label = entry['label'] as String;
    final submenu = entry['submenu'] == true;
    final state = entry['toggleState'];
    final destructive = _isDestructive(entry);
    final icon = switch (entry['toggleType']) {
      'radio' => Icon(
        state == 1 ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      'checkmark' => Icon(switch (state) {
        1 => Icons.check_box_outlined,
        0 => Icons.check_box_outline_blank_rounded,
        _ => Icons.indeterminate_check_box_outlined,
      }),
      (_) when entry['icon'] is Uint8List => Image.memory(
        entry['icon'] as Uint8List,
        width: 18,
        height: 18,
        filterQuality: .medium,
        fit: .contain,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      _ when destructive => const Icon(Icons.close_rounded),
      _ => null,
    };
    return _MenuRow(
      label: label,
      icon: icon,
      destructive: destructive,
      submenu: submenu,
      onTap: _busy || entry['enabled'] != true
          ? null
          : () => _dispatch(submenu ? 'tray.submenu' : 'tray.menu', {
              'entry': entry['id'],
              'label': label,
            }),
    );
  }
}

final _exitLabel = RegExp(r'^(quit|exit)\b', caseSensitive: false);

bool _isDestructive(Map entry) =>
    entry['iconName'] == 'application-exit' ||
    entry['iconName'] == 'system-log-out' ||
    _exitLabel.hasMatch(entry['label'] as String? ?? '');

class _DrawerIcon extends StatelessWidget {
  const _DrawerIcon();

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _DrawerPainter(IconTheme.of(context).color!),
    size: const Size.square(18),
  );
}

class _DrawerPainter extends CustomPainter {
  const _DrawerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = .round
      ..style = .stroke;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 2, 14, 14),
        const .circular(2),
      ),
      stroke,
    );
    canvas.drawLine(const Offset(2, 9), const Offset(16, 9), stroke);
    canvas.drawLine(const Offset(7, 5.5), const Offset(11, 5.5), stroke);
    canvas.drawLine(const Offset(7, 12.5), const Offset(11, 12.5), stroke);
  }

  @override
  bool shouldRepaint(_DrawerPainter oldDelegate) => oldDelegate.color != color;
}

class _MenuScroll extends StatefulWidget {
  const _MenuScroll({super.key, required this.children});
  final List<Widget> children;

  @override
  State<_MenuScroll> createState() => _MenuScrollState();
}

class _MenuScrollState extends State<_MenuScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      thickness: 4,
      child: SingleChildScrollView(
        controller: _controller,
        // Scrolling moves one layer instead of repainting every row.
        child: RepaintBoundary(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: widget.children,
          ),
        ),
      ),
    ),
  );
}

class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) => Divider(
    indent: 12,
    endIndent: 12,
    height: 9,
    thickness: 1,
    color: Theme.of(context).colorScheme.outlineVariant,
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.label,
    this.icon,
    this.onTap,
    this.destructive = false,
    this.submenu = false,
  });

  final String label;
  final Widget? icon;
  final VoidCallback? onTap;
  final bool destructive;
  final bool submenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive
        ? theme.colorScheme.error
        : theme.colorScheme.onSurface;
    return TextButton(
      onPressed: onTap,
      style: ButtonStyle(
        alignment: .centerLeft,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
        tapTargetSize: .shrinkWrap,
        visualDensity: .standard,
        shape: .all(RoundedRectangleBorder(borderRadius: .circular(12))),
        // A menu row, not a button: no expressive disabled container.
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        textStyle: .all(_rowStyle(theme)),
        foregroundColor: .resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? theme.colorScheme.onSurface.withValues(alpha: .38)
              : color,
        ),
        overlayColor: .resolveWith(
          (states) => color.withValues(
            alpha:
                states.contains(WidgetState.pressed) ||
                    states.contains(WidgetState.focused)
                ? .10
                : .08,
          ),
        ),
      ),
      child: Row(
        spacing: 12,
        children: [
          SizedBox.square(
            dimension: 18,
            child: IconTheme.merge(
              data: const IconThemeData(size: 18),
              child: icon ?? const SizedBox.shrink(),
            ),
          ),
          Expanded(child: _MenuLabel(label)),
          if (submenu) const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: DefaultTextStyle.of(context).style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout(maxWidth: constraints.maxWidth);
      final truncated = painter.didExceedMaxLines;
      painter.dispose();
      final text = Text(label, maxLines: 1, overflow: .ellipsis);
      return truncated
          ? Tooltip(
              message: label,
              waitDuration: const Duration(milliseconds: 500),
              child: text,
            )
          : text;
    },
  );
}
