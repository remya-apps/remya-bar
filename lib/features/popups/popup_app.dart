import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_client/settings_contract.dart';
import 'package:remya_ui/preview_ui.dart';
import 'package:remya_ui/remya_ui.dart';

import '../../bar_theme.dart';
import '../../l10n/l10n.dart';
import '../formats/bar_formats.dart';
import '../keyboard/keyboard_panel.dart';
import '../ai_usage/ai_usage_data.dart';
import '../notifications/notification_toasts.dart';
import '../notifications/notification_view.dart';
import '../osd/osd_slider.dart';
import '../time/bar_time.dart';
import '../time/time_backend.dart';
import '../time/time_pinned.dart';
import '../tray/tray_menu_popup.dart';
import '../workspaces/workspace_preview_card.dart';
import '../workspaces/workspace_preview_data.dart';
import 'bar_card_surface.dart';
import 'bar_detail_card.dart';
import 'bar_popup.dart';
import 'popup_measure.dart';
import '../shelf/bar_shelf.dart';
import '../shelf/shelf_backend.dart';
import '../shelf/shelf_panel.dart';
import '../sidebar/right_sidebar.dart';

class BarPopupApp extends StatefulWidget {
  const BarPopupApp({
    super.key,
    required this.channel,
    this.notificationExpansion,
  });

  final MethodChannel channel;
  final NotificationExpansion? notificationExpansion;

  @override
  State<BarPopupApp> createState() => _BarPopupAppState();
}

class _BarPopupAppState extends State<BarPopupApp>
    with SingleTickerProviderStateMixin {
  late final _emergence = AnimationController(vsync: this);
  // Created when the shelf first shows code, so other popups open no bus.
  SettingsClient? _settings;
  RemyaCodeHighlightController? _code;
  bool _dismissing = false;
  int _dismissGeneration = 0;
  bool get _card => const {
    'media',
    'battery',
    'datetime',
    'weather',
    'resources',
    timeKind,
    shelfKind,
    aiUsageKind,
    workspacePreviewKind,
  }.contains(_kind);
  bool get _fitsInput =>
      (_card && _kind != shelfKind && _kind != 'datetime') ||
      _kind == 'sidebar' ||
      _kind == 'notifications';

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) == true ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;

  void _emerge({required bool opening}) {
    final resume =
        _dismissing || (!_emergence.isAnimating && _emergence.value == 0);
    _dismissing = false;
    _dismissGeneration++;
    if (!opening && !resume) return;
    if (_reduceMotion) {
      _emergence.value = 1;
      return;
    }
    if (opening) _emergence.value = 0;
    _emergence
        .animateWith(
          SpringSimulation(
            Springs.expressiveDefaultSpatial,
            _emergence.value,
            1,
            0,
          ),
        )
        .then((_) {
          if (mounted && !_dismissing) _emergence.value = 1;
        });
  }

  Future<void> _dismiss() async {
    if (!_card || _dismissing) return;
    final generation = ++_dismissGeneration;
    _dismissing = true;
    try {
      if (_reduceMotion) {
        _emergence.value = 0;
      } else {
        await _emergence
            .animateBack(
              0,
              duration: const Duration(milliseconds: 200),
              curve: Easing.emphasizedAccelerate,
            )
            .orCancel;
      }
      if (mounted && _dismissing && generation == _dismissGeneration) {
        await widget.channel.invokeMethod<void>('hidden');
      }
    } on TickerCanceled {
      // A new hover resumes the same shape from its current progress.
    }
  }

  final _navigator = GlobalKey<NavigatorState>();
  late final _panelRoutes = _PanelRoutes(_panelRouteChanged);
  double _panelHeight = sidebarSize.height;
  bool _hasPanelRoute = false;
  String? _kind;
  int _contentGeneration = 0;
  int _opening = 0;
  Map<String, Object?> _data = const {};
  bool _bottom = false;
  RemyaTheme? _theme;
  String? _actionError;
  bool _batteryActionPending = false;

  @override
  void initState() {
    super.initState();
    widget.channel.setMethodCallHandler((call) async {
      if (call.method == 'dismiss') {
        _send(_dismiss());
        return;
      }
      if (call.method == 'closed') {
        setState(() {
          _contentGeneration++;
          _kind = null;
          _theme = null;
          _data = const {};
          _actionError = null;
          _hasPanelRoute = false;
        });
        return;
      }
      if (call.method != 'content') throw MissingPluginException();
      final arguments = call.arguments;
      if (arguments is! Map ||
          arguments['theme'] is! Map ||
          arguments['data'] is! Map ||
          !const {
            'tooltip',
            'sidebar',
            keyboardKind,
            'resources',
            'media',
            'battery',
            'datetime',
            'weather',
            'tray-menu',
            'notifications',
            timeKind,
            timePinnedKind,
            shelfKind,
            aiUsageKind,
            notificationToastsKind,
            osdKind,
            workspacePreviewKind,
          }.contains(arguments['kind'])) {
        throw PlatformException(
          code: 'invalid-content',
          message: l10n.invalidPopupContent,
        );
      }
      final baseTheme = RemyaTheme.fromConfig(
        ThemeConfig.fromMap(
          Map<String, dynamic>.from(arguments['theme'] as Map),
        ),
        typography: switch (arguments['typography']) {
          final Map map => TypographyConfig.fromMap(
            Map<String, dynamic>.from(map),
          ),
          _ => const TypographyConfig(),
        },
      );
      final seed = _seedColor(arguments['seed']);
      final theme = seed == null
          ? baseTheme
          : RemyaTheme(
              styleVariant: baseTheme.styleVariant,
              mode: baseTheme.mode,
              contrast: baseTheme.contrast,
              seedColor: seed,
              typography: baseTheme.typography,
            );
      final data = Map<String, Object?>.from(arguments['data'] as Map);
      if (arguments['kind'] == 'tooltip' &&
          (data['message'] is! String || data['scale'] is! num)) {
        throw PlatformException(
          code: 'invalid-content',
          message: l10n.invalidTooltipContent,
        );
      }
      if (arguments['kind'] == _kind && !data.containsKey('scale')) {
        data['scale'] = _data['scale'];
      }
      if (mounted) {
        setState(() {
          if (_kind != arguments['kind'] || _data['token'] != data['token']) {
            _actionError = null;
          }
          final opening =
              arguments['opening'] == true || _kind != arguments['kind'];
          _contentGeneration++;
          if (opening) {
            _navigator.currentState?.popUntil((route) => route.isFirst);
            _opening++;
          }
          _kind = arguments['kind'] as String;
          _bottom = arguments['bottom'] == true;
          _data = data;
          _theme = theme;
          if (_card) {
            _emerge(opening: opening);
          } else {
            _dismissing = false;
            _dismissGeneration++;
            _emergence.stop();
          }
        });
      }
    });
    _send(widget.channel.invokeMethod<void>('ready'));
  }

  @override
  void dispose() {
    widget.channel.setMethodCallHandler(null);
    _emergence.dispose();
    _code?.dispose();
    unawaited(_settings?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    if (theme == null) {
      // The Linux embedder drops frames that draw nothing, so a reopened panel
      // would flash its old content. This alpha draws, but rounds to 0.
      return const ColoredBox(
        color: Color.from(alpha: .001, red: 0, green: 0, blue: 0),
      );
    }
    final scale = _data['scale'];
    final textScale = scale is num && scale.isFinite && scale > 0
        ? scale.toDouble()
        : 1.0;
    final details = switch (_kind) {
      'battery' => {
        ..._data,
        'pending': _batteryActionPending,
        'error': _actionError,
      },
      'media' || 'tray-menu' when _actionError != null => {
        ..._data,
        'error': _actionError,
      },
      _ => _data,
    };
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      navigatorObservers: [_panelRoutes],
      locale: remyaLocale,
      supportedLocales: remyaSupportedLocales,
      localizationsDelegates: remyaLocalizationsDelegates,
      theme: barTheme(theme.theme(.light)),
      darkTheme: barTheme(theme.theme(.dark)),
      themeMode: theme.mode,
      builder: (context, child) => BarPopupScope(
        theme: theme,
        bottom: _bottom,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: .linear(textScale)),
          child: RemyaFormatsScope(
            controller: barFormats,
            child: MouseRegion(
              onEnter: (_) => _send(widget.channel.invokeMethod<void>('enter')),
              onExit: (_) {
                if (_kind != 'sidebar' &&
                    _kind != 'notifications' &&
                    _kind != shelfKind &&
                    _kind != keyboardKind) {
                  _navigator.currentState?.popUntil((route) => route.isFirst);
                }
                _send(widget.channel.invokeMethod<void>('leave'));
              },
              child: child!,
            ),
          ),
        ),
      ),
      home: _kind == timePinnedKind
          ? TimePinned(channel: widget.channel, backend: TimeBackend.instance)
          : _kind == keyboardKind
          ? ClipRect(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_opening),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                tween: Tween(begin: 1, end: 0),
                builder: (_, offset, child) => FractionalTranslation(
                  translation: Offset(0, offset),
                  child: child,
                ),
                child: KeyboardPanel(data: details, channel: widget.channel),
              ),
            )
          : _kind == 'sidebar' || _kind == 'notifications'
          ? Align(
              // The surface stays at the usable output height.
              alignment: switch ((_kind == 'notifications', _bottom)) {
                (true, false) => .topLeft,
                (true, true) => .bottomLeft,
                (false, false) => .topRight,
                (false, true) => .bottomRight,
              },
              child: TweenAnimationBuilder<double>(
                key: ValueKey(_opening),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                tween: Tween(begin: _kind == 'notifications' ? -1 : 1, end: 0),
                builder: (context, offset, child) => FractionalTranslation(
                  translation: Offset(offset, 0),
                  child: child,
                ),
                child: _kind == 'notifications'
                    ? NotificationCenterCard(
                        data: details,
                        onAction: _action,
                        onHeight: _resizePanel,
                        expansion: widget.notificationExpansion,
                        actionError: _actionError,
                      )
                    : RightSidebar(
                        editor: BarPopup.editorFor(details['barViewId']),
                        data: details,
                        onAction: (action) =>
                            widget.channel.invokeMethod<void>('action', action),
                        onHeight: _resizePanel,
                      ),
              ),
            )
          : _kind == 'datetime'
          ? _content(details, textScale)
          : _PopupOverflow(
              scrollsBody: _card || _kind == 'tray-menu',
              bottom: _bottom,
              child: PopupMeasure(
                generation: _fitsInput ? _opening : _contentGeneration,
                onHeight: _fitsInput ? _resizePanel : _resize,
                child:
                    _kind == 'tooltip' ||
                        _card ||
                        _kind == notificationToastsKind
                    ? _content(details, textScale)
                    : TweenAnimationBuilder<double>(
                        key: ValueKey(_opening),
                        duration: const Duration(milliseconds: 150),
                        tween: Tween(begin: 0, end: 1),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, child) => Opacity(
                          opacity: progress,
                          child: Transform.scale(
                            scale: .96 + .04 * progress,
                            alignment: switch ((_kind, _bottom)) {
                              ('tray-menu', false) => .topLeft,
                              ('tray-menu', true) => .bottomLeft,
                              (_, false) => .topCenter,
                              (_, true) => .bottomCenter,
                            },
                            child: child,
                          ),
                        ),
                        child: _content(details, textScale),
                      ),
              ),
            ),
    );
  }

  Widget _content(Map<String, Object?> details, double textScale) => Column(
    mainAxisSize: .min,
    crossAxisAlignment: .stretch,
    children: [
      if (_actionError case final error?
          when _kind != 'media' && _kind != 'battery' && _kind != 'tray-menu')
        MaterialBanner(
          content: Text(error),
          actions: [
            TextButton(
              onPressed: () => setState(() => _actionError = null),
              child: Text(l10n.dismiss),
            ),
          ],
        ),
      Flexible(
        child: switch (_kind) {
          'tooltip' => _TooltipContent(
            message: _data['message'] as String,
            scale: textScale,
            tray: _data['tray'] == true,
          ),
          workspacePreviewKind => WorkspacePreviewCard(
            key: ValueKey(_opening),
            data: details,
            onAction: _action,
            styleVariant: _theme!.styleVariant,
            emergence: _emergence,
          ),
          notificationToastsKind => NotificationToasts(
            data: details,
            bottom: _bottom,
            onAction: _action,
          ),
          osdKind => Material(
            type: .transparency,
            child: OsdCapsuleSlider.fromData(
              details,
              onDrag: (type, value, {start = false}) => _send(
                widget.channel.invokeMethod<void>('action', {
                  'action': 'osd.drag',
                  'type': type.name,
                  'value': value,
                  'start': start,
                }),
              ),
            ),
          ),
          shelfKind => BarCardSurface(
            pill: cardPill(details['pill']),
            bodyWidth: cardBodyWidth(details['cardWidth']),
            styleVariant: _theme!.styleVariant,
            emergence: _emergence,
            child: RemyaCodeHighlighter(
              controller: _code ??= .service(_settings ??= SettingsClient()),
              child: ShelfPanel(
                key: ValueKey(_opening),
                backend: ShelfBackend.instance,
                dragging: details['dragging'] == true,
                onAction: (action) =>
                    widget.channel.invokeMethod<Object?>('action', action),
              ),
            ),
          ),
          'tray-menu' => TrayMenuPopup(
            key: ValueKey(_data['token']),
            data: details,
            onAction: _action,
          ),
          _ => BarDetailCard(
            kind: _kind!,
            data: details,
            onAction: _action,
            styleVariant: _theme!.styleVariant,
            seedColor: _seedColor(details['cardSeed']),
            emergence: _emergence,
          ),
        },
      ),
    ],
  );

  // For variable-height cards and panels GTK follows only the input region.
  // A modal route can extend beyond the card and needs its entire barrier.
  void _resizePanel(double height) {
    _panelHeight = height;
    if (!_hasPanelRoute) _resize(height);
  }

  void _panelRouteChanged(bool overlay) {
    if (_hasPanelRoute == overlay) return;
    _hasPanelRoute = overlay;
    if (!_fitsInput) return;
    final view = View.of(context);
    _resize(
      overlay ? view.physicalSize.height / view.devicePixelRatio : _panelHeight,
    );
  }

  void _resize(double height) => _send(
    widget.channel.invokeMethod<void>('resize', {'height': height.ceil()}),
  );

  void _send(Future<void> request) {
    request.catchError((Object error) => debugPrint('Bar popup: $error'));
  }

  Future<void> _action(Map<String, Object?> action) async {
    final kind = _kind;
    final token = _data['token'];
    final battery = kind == 'battery';
    if (battery) {
      if (_batteryActionPending) return;
      setState(() => _batteryActionPending = true);
    }
    try {
      await widget.channel.invokeMethod<void>('action', action);
      if (mounted && _kind == kind && _data['token'] == token) {
        if (kind == 'notifications' &&
            ((action['action'] == 'notification.invoke' &&
                    action['key'] == 'default') ||
                action['action'] == 'notification.settings')) {
          await widget.channel.invokeMethod<void>('action', const {
            'action': 'close',
          });
          return;
        }
        setState(() => _actionError = null);
      }
    } catch (error) {
      debugPrint('Bar popup action: $error');
      if (mounted && _kind == kind && _data['token'] == token) {
        setState(() => _actionError = l10n.actionFailedPleaseTryAgain);
      }
    } finally {
      if (mounted && battery) setState(() => _batteryActionPending = false);
    }
  }
}

Color? _seedColor(Object? rgb) =>
    rgb is int && rgb >= 0 && rgb <= 0xFFFFFF ? Color(0xFF000000 | rgb) : null;

class _TooltipContent extends StatelessWidget {
  const _TooltipContent({
    required this.message,
    required this.scale,
    required this.tray,
  });
  final String message;
  final double scale;
  final bool tray;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: tray
          ? theme.colorScheme.inverseSurface
          : theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: .circular(tray ? 4 : 8),
        side: tray
            ? .none
            : BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      clipBehavior: .antiAlias,
      child: Padding(
        padding: .symmetric(horizontal: tray ? 8 : 12, vertical: tray ? 4 : 8),
        child: Text(
          message,
          textScaler: .linear(scale),
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: tray ? 12 : null,
            color: tray
                ? theme.colorScheme.onInverseSurface
                : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}

/// Scrolls overlong popups as a whole. Cards and tray menus instead keep their
/// shape and header fixed and scroll only their body.
class _PopupOverflow extends StatelessWidget {
  const _PopupOverflow({
    required this.scrollsBody,
    required this.bottom,
    required this.child,
  });
  final bool bottom;
  final bool scrollsBody;
  final Widget child;

  @override
  Widget build(BuildContext context) => scrollsBody
      ? Align(alignment: bottom ? .bottomCenter : .topCenter, child: child)
      : SingleChildScrollView(child: child);
}

class _PanelRoutes extends NavigatorObserver {
  _PanelRoutes(this.onRoute);

  final ValueChanged<bool> onRoute;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    onRoute(!topRoute.isFirst);
  }
}
