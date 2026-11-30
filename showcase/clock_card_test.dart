import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/bar_theme.dart';
import 'package:remya_bar/features/clock/calendar_agenda.dart';
import 'package:remya_bar/features/clock/calendar_clock_hero.dart';
import 'package:remya_bar/features/clock/calendar_dates.dart';
import 'package:remya_bar/features/clock/calendar_events.dart';
import 'package:remya_bar/features/clock/calendar_grid.dart';
import 'package:remya_bar/features/clock/clock_card_controls.dart';
import 'package:remya_bar/features/popups/bar_card_surface.dart';
import 'package:remya_bar/features/tasks/tasks_block.dart';
import 'package:remya_bar/features/tasks/tasks_preferences.dart';
import 'package:remya_bar/features/tasks/tasks_store.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/remya_ui.dart';

void main() {
  testWidgets('renders the clock card with example calendar and tasks', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final inter = Process.runSync('env', [
        '-u',
        'FONTCONFIG_FILE',
        'fc-match',
        '--format=%{family}\n%{file}',
        'Inter',
      ]);
      final [family, path] = (inter.stdout as String).split('\n');
      expect(family.split(','), contains('Inter'));
      final bytes = ByteData.sublistView(await File(path).readAsBytes());
      await (FontLoader('Inter')..addFont(Future.value(bytes))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });

    const width = clockCardWideWidth + 80;
    tester.view.physicalSize = const Size(width * 2, 1256);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final store = _ExampleTasks(now);
    addTearDown(store.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: barTheme(const RemyaTheme().theme(.dark)),
        home: RepaintBoundary(
          key: const ValueKey('clock-card'),
          child: BarCardSurface(
            bodyWidth: clockCardWideWidth,
            child: _ClockCard(now: now, store: store),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Review prototype'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);
    expect(
      find.text(const DefaultMaterialLocalizations().formatMonthYear(now)),
      findsOneWidget,
    );
    expect(find.text('Design sprint'), findsOneWidget);
    expect(find.text('Collect references'), findsOneWidget);
    await expectLater(
      find.byKey(const ValueKey('clock-card')),
      matchesGoldenFile('clock-card.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _ClockCard extends StatelessWidget {
  const _ClockCard({required this.now, required this.store});

  final DateTime now;
  final TasksStore store;

  @override
  Widget build(BuildContext context) {
    final day = calendarDay(now);
    final events = [
      CalendarEvent.parse({
        'id': 'sprint',
        'calendarId': 'example',
        'summary': 'Design sprint',
        'backgroundColor': '#A9B7FF',
        'start': {'date': _date(day)},
        'end': {'date': _date(calendarDaysFrom(day, 1))},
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
          'start': {'dateTime': _time(now, offset, hour)},
          'end': {'dateTime': _time(now, offset, hour + 1)},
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

String _date(DateTime day) => day.toIso8601String().split('T').first;

String _time(DateTime now, int offset, int hour) => DateTime(
  now.year,
  now.month,
  now.day + offset,
  hour,
).toUtc().toIso8601String();

class _ExampleTasks extends TasksStore {
  _ExampleTasks(DateTime now)
    : tasks = [
        for (final (index, title, due) in [
          (0, 'Review prototype', 0),
          (1, 'Send release notes', 0),
          (2, 'Plan next sprint', 2),
          (3, 'Collect references', null),
        ])
          GoogleTask(
            id: '$index',
            listId: 'example',
            title: title,
            scheduled: due == null
                ? null
                : DateTime(now.year, now.month, now.day + due),
          ),
      ];

  @override
  GoogleAccountStatus get account => const GoogleAccountStatus(
    configured: true,
    pending: false,
    email: null,
    accountId: 'example',
    calendar: true,
    tasks: true,
    error: null,
  );

  @override
  TasksSyncState get state => .ready;

  @override
  final List<GoogleTask> tasks;

  @override
  Set<String> get workingOnIds => const {'0'};
}
