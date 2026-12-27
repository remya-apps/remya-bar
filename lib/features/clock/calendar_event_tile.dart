part of 'calendar_agenda.dart';

class _EventTile extends StatefulWidget {
  const _EventTile({
    super.key,
    required this.event,
    required this.day,
    required this.now,
    required this.focusNode,
    required this.past,
    required this.live,
    required this.soon,
    required this.radius,
    required this.onOpen,
    required this.onJoin,
  });

  final CalendarEvent event;
  final DateTime day;
  final DateTime now;
  final FocusNode? focusNode;
  final bool past;
  final bool live;
  final bool soon;
  final BorderRadius radius;
  final VoidCallback? onOpen;
  final VoidCallback? onJoin;

  @override
  State<_EventTile> createState() => _EventTileState();
}

class _EventTileState extends State<_EventTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final colors = Theme.of(context).colorScheme;
    final fill = widget.past
        ? calendarReadableFill(
            Color.alphaBlend(
              event.fill.withValues(alpha: .45),
              colors.surfaceContainer,
            ),
          )
        : event.fill;
    final foreground = widget.past ? _pastForeground(fill) : Colors.white;
    final dashed =
        event.response == .awaitingReply || event.response == .tentative;
    final start = _time(context, event.start);
    final end = _time(context, event.end);
    final fullTime = event.allDay ? l10n.allDay : '$start – $end';
    final segment = event.allDay ? l10n.allDay : _segment(start, end);
    final location = calendarLocationLabel(event.location);
    final response = switch (event.response) {
      .awaitingReply => l10n.awaitingReply,
      .tentative => l10n.maybe,
      .declined => l10n.declined,
      _ => '',
    };
    final live = widget.live ? _timeLeft(event.end.difference(widget.now)) : '';
    final allDayNote = event.allDay && event.duration.inDays > 1
        ? l10n.dayOf(
            day: widget.day.difference(event.start).inDays + 1,
            total: event.duration.inDays,
          )
        : '';
    final meta = [
      response,
      segment,
      widget.live ? live : location,
    ].where((part) => part.isNotEmpty).join(' · ');
    final title = event.allDay && (allDayNote.isNotEmpty || response.isNotEmpty)
        ? [
            event.title,
            allDayNote,
            response,
          ].where((part) => part.isNotEmpty).join(' · ')
        : event.title;
    final semanticsLabel = [
      event.title,
      event.allDay ? l10n.allDay : l10n.timeRangeSpoken(start: start, end: end),
      allDayNote,
      response,
      widget.live ? l10n.inProgress(remaining: live) : '',
      location,
      if (widget.onJoin != null) l10n.hasMeetingLink,
    ].where((part) => part.isNotEmpty).join(', ');
    void copy() => Clipboard.setData(
      ClipboardData(
        text:
            '${event.title}\n${widget.day.toIso8601String().split('T').first} · $fullTime',
      ),
    );
    final join = widget.onJoin;
    final open = widget.onOpen;
    final showChip = widget.live || widget.soon;
    final verticalPadding = event.allDay ? (join == null ? 7.0 : 2.0) : 9.0;
    return MenuAnchor(
      childFocusNode: widget.focusNode,
      menuChildren: [
        MenuItemButton(onPressed: open, child: Text(l10n.openInGoogleCalendar)),
        if (join != null)
          MenuItemButton(onPressed: join, child: Text(l10n.joinMeeting)),
        MenuItemButton(onPressed: copy, child: Text(l10n.copyTitleTime)),
        if (event.location.isNotEmpty)
          MenuItemButton(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: event.location)),
            child: Text(l10n.copyLocation),
          ),
      ],
      builder: (context, menu, _) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              FocusManager.instance.primaryFocus?.focusInDirection(.up),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              FocusManager.instance.primaryFocus?.focusInDirection(.down),
          const SingleActivator(LogicalKeyboardKey.keyC): copy,
          const SingleActivator(LogicalKeyboardKey.keyJ): ?join,
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              menu.open(),
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
              menu.open(),
        },
        child: GestureDetector(
          onSecondaryTapUp: (details) =>
              menu.open(position: details.localPosition),
          child: CustomPaint(
            foregroundPainter: _focused
                ? ClockCardRowFocus(widget.radius, colors.secondary)
                : dashed
                ? _TileOutline(widget.radius, event.rawColor)
                : null,
            child: Material(
              color: fill,
              clipBehavior: .antiAlias,
              borderRadius: widget.radius,
              child: Stack(
                children: [
                  Semantics(
                    label: semanticsLabel,
                    button: open != null,
                    child: InkWell(
                      onTap: open,
                      onFocusChange: (focused) =>
                          setState(() => _focused = focused),
                      focusNode: widget.focusNode,
                      onLongPress: () => menu.open(),
                      borderRadius: widget.radius,
                      child: Tooltip(
                        message: event.title,
                        waitDuration: const Duration(milliseconds: 600),
                        excludeFromSemantics: true,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: event.allDay ? 32 : 56,
                          ),
                          child: Padding(
                            padding: .fromLTRB(
                              14,
                              verticalPadding,
                              10,
                              verticalPadding,
                            ),
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: ExcludeSemantics(
                                    child: Column(
                                      mainAxisSize: .min,
                                      crossAxisAlignment: .start,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: .ellipsis,
                                          style: _agendaType(
                                            context,
                                            event.allDay ? 13 : 14,
                                            event.allDay ? 18 : 20,
                                            foreground,
                                            .w500,
                                          ),
                                        ),
                                        if (!event.allDay)
                                          Text(
                                            meta,
                                            maxLines: 1,
                                            overflow: .ellipsis,
                                            style: _agendaType(
                                              context,
                                              12,
                                              16,
                                              foreground,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (showChip)
                                  ExcludeSemantics(
                                    child: _EventChip(
                                      widget.live
                                          ? l10n.now
                                          : l10n.inTime(
                                              time: l10n.minutes(
                                                minutes: _minutes(
                                                  event.start.difference(
                                                    widget.now,
                                                  ),
                                                ),
                                              ),
                                            ),
                                      fill,
                                      live: widget.live,
                                    ),
                                  ),
                                if (join != null)
                                  _JoinMeetingButton(onPressed: join),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.live)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3,
                        alignment: .centerLeft,
                        color: colors.shadow.withValues(alpha: .18),
                        child: FractionallySizedBox(
                          widthFactor:
                              widget.now
                                  .difference(event.start)
                                  .inMicroseconds /
                              event.duration.inMicroseconds,
                          heightFactor: 1,
                          child: ColoredBox(color: event.rawColor),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _segment(String start, String end) {
    final event = widget.event;
    final day = widget.day;
    final startDay = _civilDate(event.start);
    final endDay = _civilDate(event.end);
    if (startDay == endDay) return '$start – $end';
    if (day == startDay) return l10n.fromTime(time: start);
    if (day == endDay) return l10n.untilTime(time: end);
    return l10n.continuesAllDay;
  }
}

class _JoinMeetingButton extends StatelessWidget {
  const _JoinMeetingButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: l10n.joinMeeting,
    child: TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: .22),
        foregroundColor: Colors.white,
        minimumSize: const Size(65, 28),
        padding: const .fromLTRB(8, 0, 12, 0),
        tapTargetSize: .shrinkWrap,
        visualDensity: .standard,
        textStyle: _agendaType(context, 12, 16, Colors.white, .w600),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 4,
        children: [
          SvgPicture.asset('assets/icons/datetime/videocam.svg'),
          ExcludeSemantics(child: Text(l10n.join)),
        ],
      ),
    ),
  );
}

class _TileOutline extends CustomPainter {
  const _TileOutline(this.radius, this.color);

  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = radius.toRRect(Offset.zero & size).deflate(1);
    final stroke = Paint()
      ..color = color
      ..style = .stroke
      ..strokeWidth = 1.5;
    for (final edge in (Path()..addRRect(outline)).computeMetrics()) {
      for (var offset = 0.0; offset < edge.length; offset += 7) {
        canvas.drawPath(
          edge.extractPath(offset, math.min(offset + 4, edge.length)),
          stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TileOutline old) =>
      old.radius != radius || old.color != color;
}

class _EventChip extends StatelessWidget {
  const _EventChip(this.label, this.fill, {required this.live});

  final String label;
  final Color fill;
  final bool live;

  @override
  Widget build(BuildContext context) => Container(
    padding: const .symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: live
          ? Colors.white
          : Theme.of(context).colorScheme.shadow.withValues(alpha: .14),
      borderRadius: .circular(999),
    ),
    child: Text(
      label,
      style: _agendaType(context, 12, 16, live ? fill : Colors.white, .w500),
    ),
  );
}

int _minutes(Duration elapsed) =>
    (elapsed.inMicroseconds / Duration.microsecondsPerMinute).ceil();

String _timeLeft(Duration elapsed) {
  final minutes = _minutes(elapsed);
  if (minutes <= 0) return l10n.timeLeft(time: l10n.underAMinute);
  if (minutes < 60) return l10n.timeLeft(time: l10n.minutes(minutes: minutes));
  final remainder = minutes % 60;
  return remainder == 0
      ? l10n.timeLeft(time: l10n.hours(hours: minutes ~/ 60))
      : l10n.timeLeft(
          time: l10n.hoursMinutes(hours: minutes ~/ 60, minutes: remainder),
        );
}

Color _pastForeground(Color fill) {
  final limit = 4.5 * (fill.computeLuminance() + .05) - .05;
  for (var alpha = .45; alpha < 1; alpha += .05) {
    final color = Color.alphaBlend(Colors.white.withValues(alpha: alpha), fill);
    if (color.computeLuminance() >= limit) return color;
  }
  return Colors.white;
}
