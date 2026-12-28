import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';

import '../features/popups/bar_card_surface.dart';
import '../features/popups/bar_popup.dart';
import 'bar_hover_card.dart';
import 'bar_pill_reorder.dart';

class BarPillCard {
  const BarPillCard({
    required this.kind,
    required this.size,
    this.data = const {},
    this.loadData,
    this.dataChanges,
    this.seedColor,
    this.openOnTap = false,
    this.hoverOpens = true,
    this.openOnSecondaryTap = false,
  });

  final String kind;
  final Size size;
  final Map<String, Object?> data;
  final ValueGetter<Map<String, Object?>>? loadData;
  final Listenable? dataChanges;
  final Color? seedColor;
  final bool openOnTap;
  final bool hoverOpens;

  /// A secondary click opens the card with keyboard focus.
  final bool openOnSecondaryTap;
}

/// Card kinds whose pills open their card on click rather than on hover.
class BarCardTriggers extends InheritedWidget {
  const BarCardTriggers({
    super.key,
    required this.clickKinds,
    required super.child,
  });

  final Set<String> clickKinds;

  /// Whether [kind] opens on click, or null without a configured trigger.
  static bool? clickOf(BuildContext context, String kind) => context
      .dependOnInheritedWidgetOfExactType<BarCardTriggers>()
      ?.clickKinds
      .contains(kind);

  @override
  bool updateShouldNotify(BarCardTriggers oldWidget) =>
      !setEquals(clickKinds, oldWidget.clickKinds);
}

class BarPillState {
  const BarPillState({
    required this.expanded,
    required this.pressed,
    required this.foreground,
  });

  final bool expanded;
  final bool pressed;
  final Color foreground;
}

class BarPill extends StatefulWidget {
  const BarPill({
    super.key,
    required this.builder,
    this.scheme,
    this.color,
    this.foreground,
    this.background,
    this.padding = EdgeInsets.zero,
    this.expandedPadding,
    this.onTap,
    this.onSecondaryTap,
    this.toggled,
    this.semanticsLabel,
    this.semanticsHint,
    this.card,
    this.pillKey,
    this.group = false,
  });

  final Widget Function(BuildContext context, BarPillState state) builder;
  final ColorScheme? scheme;
  final Color? color;

  /// Content colour for the resting [color]; pressed, toggled and attached
  /// states use their own.
  final Color? foreground;
  final Widget? background;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? expandedPadding;
  final VoidCallback? onTap;
  final VoidCallback? onSecondaryTap;
  final bool? toggled;
  final String? semanticsLabel;
  final String? semanticsHint;
  final BarPillCard? card;
  final GlobalKey? pillKey;

  /// Several controls share the capsule. It sizes, attaches and colours like
  /// any pill, but its controls draw their own hover, press and focus states.
  final bool group;

  @override
  State<BarPill> createState() => _BarPillState();
}

class _BarPillState extends State<BarPill> {
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final popup = card == null ? null : BarPopup.maybeOf(context);
    final click = card == null
        ? null
        : BarCardTriggers.clickOf(context, card.kind);
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: card == null || popup == null
          ? _buildPill(context, widget.onTap)
          : ValueListenableBuilder<String?>(
              valueListenable: popup.openCard,
              builder: (context, _, _) => BarHoverCard(
                kind: card.kind,
                size: card.size,
                data: card.data,
                loadData: card.loadData,
                dataChanges: card.dataChanges,
                seedColor: card.seedColor,
                openOnTap: card.openOnTap || click == true,
                hoverOpens: click == null ? card.hoverOpens : !click,
                openOnSecondaryTap: card.openOnSecondaryTap,
                onTap: widget.onTap,
                builder: _buildPill,
              ),
            ),
    );
  }

  Widget _buildPill(BuildContext context, VoidCallback? onTap) {
    final scheme = widget.scheme ?? Theme.of(context).colorScheme;
    final reordering = BarReorderScope.activeOf(context);
    final attached =
        !reordering &&
        widget.card != null &&
        BarPopup.maybeOf(context)?.openCard.value == widget.card!.kind;
    // Only an attached pill takes the card's colours; it needs a popup scope.
    final cardScheme = !attached
        ? scheme
        : BarCardSurface.colors(
            Theme.of(context),
            widget.card!.seedColor,
            BarPopupScope.themeOf(context).styleVariant,
            contrastLevel: BarPopupScope.contrastOf(context),
          );
    final pressed = !reordering && _pressed;
    final hovered = !reordering && _hovered;
    final focused = !reordering && _focused;
    final expanded = hovered || focused || pressed || attached;
    final base = attached
        ? pressed
              ? Color.alphaBlend(
                  scheme.primary.withValues(alpha: .14),
                  cardScheme.surfaceContainer,
                )
              : cardScheme.surfaceContainer
        : pressed
        ? scheme.primaryContainer
        : widget.toggled == true
        ? scheme.primary
        : widget.color ?? scheme.surfaceContainerHigh;
    final surface =
        !widget.group && !attached && !pressed && (hovered || focused)
        ? Color.alphaBlend(scheme.onSurface.withValues(alpha: .08), base)
        : base;
    final foreground = pressed
        ? scheme.onPrimaryContainer
        : widget.toggled == true
        ? scheme.onPrimary
        : attached
        ? scheme.onSurface
        : widget.foreground ?? scheme.onSurface;
    // The attached side opens into the card, which faces away from the bar edge.
    final bottom = BarPopupScope.bottomOf(context);
    final radius = attached
        ? bottom
              ? const BorderRadius.vertical(
                  bottom: Radius.circular(attachedPillRadius),
                )
              : const BorderRadius.vertical(
                  top: Radius.circular(attachedPillRadius),
                )
        : BorderRadius.circular(
            pressed
                ? 12
                : expanded
                ? 20
                : 16,
          );
    final shape = BarPillBorder(
      radius: radius,
      cardBodyWidth: attached ? widget.card!.size.width : null,
      bottom: bottom,
    );
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return Semantics(
      label: widget.semanticsLabel,
      hint: widget.semanticsHint,
      button: onTap != null,
      toggled: widget.toggled,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          key: widget.pillKey,
          duration: duration,
          curve: Easing.emphasizedDecelerate,
          height: expanded ? 40 : 32,
          decoration: ShapeDecoration(color: surface, shape: shape),
          foregroundDecoration: ShapeDecoration(
            shape: shape.copyWith(
              side: focused && !widget.group
                  ? BorderSide(color: scheme.secondary, width: 3)
                  : .none,
            ),
          ),
          clipBehavior: .antiAlias,
          child: Stack(
            children: [
              if (widget.background case final background? when !attached)
                Positioned.fill(child: background),
              if (widget.group)
                Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onFocusChange: (value) => setState(() => _focused = value),
                  child: _content(
                    context,
                    duration,
                    expanded,
                    pressed,
                    foreground,
                  ),
                )
              else
                Material(
                  type: .transparency,
                  child: InkWell(
                    onTap: onTap,
                    onSecondaryTap: widget.onSecondaryTap,
                    onFocusChange: (value) => setState(() => _focused = value),
                    onHighlightChanged: (value) =>
                        setState(() => _pressed = value),
                    overlayColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    splashFactory: NoSplash.splashFactory,
                    child: _content(
                      context,
                      duration,
                      expanded,
                      pressed,
                      foreground,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // Fill the pill height so content is centred and the whole pill is the tap
  // target.
  Widget _content(
    BuildContext context,
    Duration duration,
    bool expanded,
    bool pressed,
    Color foreground,
  ) => SizedBox(
    height: double.infinity,
    child: Align(
      widthFactor: 1,
      child: AnimatedPadding(
        duration: duration,
        curve: Easing.emphasizedDecelerate,
        padding: expanded
            ? widget.expandedPadding ?? widget.padding
            : widget.padding,
        child: widget.builder(
          context,
          BarPillState(
            expanded: expanded,
            pressed: pressed,
            foreground: foreground,
          ),
        ),
      ),
    ),
  );
}

/// The capsule behind a pill made of several controls, such as workspaces.
class BarPillGroup extends StatelessWidget {
  const BarPillGroup({super.key, required this.child, this.card});

  final Widget child;
  final BarPillCard? card;

  @override
  Widget build(BuildContext context) =>
      BarPill(group: true, card: card, builder: (_, _) => child);
}

/// A pill outline whose corners on an attached card's side round where the
/// pill overhangs a narrower card body, which it only knows once laid out.
class BarPillBorder extends OutlinedBorder {
  const BarPillBorder({
    super.side,
    required this.radius,
    this.cardBodyWidth,
    this.bottom = false,
  });

  final BorderRadius radius;
  final double? cardBodyWidth;

  /// Whether the bar is on the bottom edge, so the card side is the top.
  final bool bottom;

  BorderRadius _resolve(Rect rect) {
    final body = cardBodyWidth;
    if (body == null) return radius;
    final open = Radius.circular(attachedPillOverhangRadius(rect.width, body));
    // Never sharpen a corner that is still animating away from round.
    Radius max(Radius a) => a.x >= open.x ? a : open;
    return bottom
        ? radius.copyWith(
            topLeft: max(radius.topLeft),
            topRight: max(radius.topRight),
          )
        : radius.copyWith(
            bottomLeft: max(radius.bottomLeft),
            bottomRight: max(radius.bottomRight),
          );
  }

  RoundedRectangleBorder _border(Rect rect) =>
      RoundedRectangleBorder(side: side, borderRadius: _resolve(rect));

  @override
  BarPillBorder copyWith({BorderSide? side}) => BarPillBorder(
    side: side ?? this.side,
    radius: radius,
    cardBodyWidth: cardBodyWidth,
    bottom: bottom,
  );

  @override
  ShapeBorder scale(double t) => BarPillBorder(
    side: side.scale(t),
    radius: radius * t,
    cardBodyWidth: cardBodyWidth,
    bottom: bottom,
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is BarPillBorder
      ? BarPillBorder(
          side: BorderSide.lerp(a.side, side, t),
          radius: BorderRadius.lerp(a.radius, radius, t)!,
          // Keep the overhang rounding through the whole attach or detach.
          cardBodyWidth: cardBodyWidth ?? a.cardBodyWidth,
          bottom: bottom,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) =>
      b is BarPillBorder ? b.lerpFrom(this, t) : super.lerpTo(b, t);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _border(rect).getInnerPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _border(rect).getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      _border(rect).paint(canvas, rect, textDirection: textDirection);

  @override
  bool operator ==(Object other) =>
      other is BarPillBorder &&
      other.side == side &&
      other.radius == radius &&
      other.cardBodyWidth == cardBodyWidth &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(side, radius, cardBodyWidth, bottom);
}

/// How far something has run, filled behind a pill's content from the start.
/// Media and countdowns share it: [active] while playing or counting.
class BarPillProgress extends StatelessWidget {
  const BarPillProgress({
    super.key,
    required this.value,
    required this.active,
    this.scheme,
  });

  final double value;
  final bool active;
  final ColorScheme? scheme;

  @override
  Widget build(BuildContext context) {
    final colors = scheme ?? Theme.of(context).colorScheme;
    return FractionallySizedBox(
      alignment: .centerLeft,
      widthFactor: value.clamp(0.0, 1.0),
      child: ColoredBox(
        color: active
            ? colors.secondaryContainer
            : colors.surfaceContainerHighest,
      ),
    );
  }
}
