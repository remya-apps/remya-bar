import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/clock/calendar_agenda.dart';
import 'package:remya_bar/features/clock/calendar_clock_hero.dart';
import 'package:remya_bar/features/clock/calendar_dates.dart';
import 'package:remya_bar/features/clock/calendar_events.dart';
import 'package:remya_bar/features/clock/calendar_grid.dart';
import 'package:remya_bar/features/clock/clock_card_controls.dart';
import 'package:remya_bar/features/tasks/tasks_block.dart';
import 'package:remya_bar/features/tasks/tasks_preferences.dart';
import 'package:remya_bar/features/tasks/tasks_store.dart';

/// The wide clock card, built from its parts so the calendar and tasks
/// integrations can be fed sample data.
class ShowcaseClockCard extends StatelessWidget {
  const ShowcaseClockCard({super.key, required this.now, required this.store});

  final DateTime now;
  final TasksStore store;

  @override
  Widget build(BuildContext context) {
    final day = calendarDay(now);
    String date(DateTime day) => day.toIso8601String().split('T').first;
    String time(int offset, int hour) => DateTime(
      now.year,
      now.month,
      now.day + offset,
      hour,
    ).toUtc().toIso8601String();
    final events = [
      CalendarEvent.parse({
        'id': 'sprint',
        'calendarId': 'example',
        'summary': 'Design sprint',
        'backgroundColor': '#A9B7FF',
        'start': {'date': date(day)},
        'end': {'date': date(calendarDaysFrom(day, 1))},
      })!,
      for (final (offset, hour, title, color) in [
        (1, 10, 'Project sync', '#A4D9B2'),
        (2, 15, 'Studio time', '#F8BFD1'),
      ])
        CalendarEvent.parse({
          'id': title,
          'calendarId': 'example',
          'summary': title,
          'backgroundColor': color,
          'start': {'dateTime': time(offset, hour)},
          'end': {'dateTime': time(offset, hour + 1)},
        })!,
    ];
    return Padding(
      padding: const .all(24),
      child: Row(
        crossAxisAlignment: .stretch,
        spacing: 24,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                CalendarClockHero(showSeconds: false, onSettings: () {}),
                Expanded(
                  child: TasksBlock(
                    store: store,
                    preferences: const TasksPreferences(),
                    onSettings: () {},
                    now: now,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                ClockCardHeader(
                  title: 'Calendar',
                  newTooltip: 'New event',
                  googleLabel: 'Open in Google Calendar',
                  onNew: () {},
                  onGoogle: () {},
                  onRefresh: () {},
                  onSettings: () {},
                ),
                CalendarGrid(
                  today: day,
                  selected: day,
                  firstWeekday: DateTime.monday,
                  cutoffWeekday: DateTime.thursday,
                  week: true,
                  showWeekNumbers: true,
                  events: events,
                  onSelect: (_) {},
                  onOpenDay: (_) {},
                  onToggle: () {},
                  onAgenda: () {},
                  autofocus: false,
                ),
                Expanded(
                  child: CalendarAgenda(
                    selectedDay: day,
                    now: now,
                    events: events,
                    rangeDays: 7,
                    foldFinished: true,
                    showDeclined: false,
                    onOpen: (_) {},
                    onJoin: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
