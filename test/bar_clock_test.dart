import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remya_bar/features/clock/bar_clock.dart';
import 'package:remya_bar/features/clock/calendar_dates.dart';
import 'package:remya_bar/features/clock/calendar_links.dart';
import 'package:remya_bar/features/clock/clock_capsule.dart';
import 'package:remya_client/remya_client.dart';
import 'package:remya_ui/remya_ui.dart';

import 'support/fixed_formats.dart';

void main() {
  testWidgets('the capsule follows the shared time and date formats', (
    tester,
  ) async {
    final formats = await fixedFormats(
      const FormatsConfig(timeFormat: '12h', dateFormat: 'dmy'),
    );
    addTearDown(formats.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            RemyaFormatsScope(controller: formats, child: child!),
        home: Center(
          child: SizedBox(
            width: 220,
            child: ClockCapsule(
              time: DateTime(2026, 11, 29, 15, 4, 5),
              showSeconds: true,
            ),
          ),
        ),
      ),
    );
    final clock = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.textSpan != null,
      ),
    );
    expect(clock.textSpan!.toPlainText(), '3:04:05 PM');
    expect(find.text('29/11 Sun'), findsOneWidget);
  });

  testWidgets('only seconds use tabular digits in the standard clock', (
    tester,
  ) async {
    final formats = await fixedFormats(const FormatsConfig(timeFormat: '12h'));
    addTearDown(formats.dispose);
    Future<Rect> slot(DateTime time, {double width = 400}) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              RemyaFormatsScope(controller: formats, child: child!),
          home: Center(
            child: SizedBox(
              width: width,
              child: ClockCapsule(time: time, showSeconds: true),
            ),
          ),
        ),
      );
      final box = find.byType(FittedBox);
      final bounds = tester.getRect(box);
      final clock = find.descendant(of: box, matching: find.byType(Text));
      final text = tester.widget<Text>(clock);
      expect(text.style!.fontFeatures, isNull);
      final seconds = (text.textSpan! as TextSpan).children!.first as TextSpan;
      expect(seconds.text, ':${time.second}');
      expect(seconds.style!.fontFeatures, const [FontFeature.tabularFigures()]);
      expect(tester.widget<FittedBox>(box).alignment, Alignment.centerRight);
      expect(tester.takeException(), isNull);
      return bounds;
    }

    final first = await slot(DateTime(2026, 1, 1, 9, 11, 11));
    final second = await slot(DateTime(2026, 12, 23, 22, 58, 58));
    expect(second.left, first.left);
    expect(second.right, first.right);
    final date = find.text('12/23 Wed');
    expect(tester.widget<Text>(date).textAlign, TextAlign.left);
    expect(first.width, 80);
    expect(tester.getRect(date).left - first.right, 20);
    await slot(DateTime(2026, 12, 23, 22, 58, 58), width: 48);
    expect(date, findsNothing);
  });

  testWidgets('24-hour capsule wraps the date with 16 pixels on each side', (
    tester,
  ) async {
    final formats = await fixedFormats();
    addTearDown(formats.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            RemyaFormatsScope(controller: formats, child: child!),
        home: Center(
          child: ClockCapsule(
            time: DateTime(2026, 12, 13, 20, 10),
            showSeconds: true,
          ),
        ),
      ),
    );
    final pill = tester.getRect(find.byType(ClockCapsule));
    final time = tester.getRect(find.byType(FittedBox));
    final date = tester.getRect(find.text('12/13 Sun'));
    expect(time.width, 60);
    expect(time.left - pill.left, 16);
    expect(pill.right - date.right, 16);
  });

  testWidgets('a custom pattern is shown whole in the capsule', (tester) async {
    final formats = await fixedFormats(
      const FormatsConfig(
        timeFormat: 'custom',
        timePattern: "HH'h'mm",
        dateFormat: 'custom',
        datePattern: 'yyyy.MM.dd',
      ),
    );
    addTearDown(formats.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            RemyaFormatsScope(controller: formats, child: child!),
        home: Center(
          child: SizedBox(
            width: 260,
            child: ClockCapsule(
              time: DateTime(2026, 11, 29, 15, 4, 5),
              showSeconds: true,
            ),
          ),
        ),
      ),
    );
    final clock = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.textSpan != null,
      ),
    );
    expect(clock.textSpan!.toPlainText(), '15h04');
    expect(clock.textSpan!.style!.fontFeatures, const [
      FontFeature.tabularFigures(),
    ]);
    expect(find.text('2026.11.29 Sun'), findsOneWidget);
  });

  test('week numbers follow the configured week across New Year', () {
    final jan1 = DateTime.utc(2021);
    final iso = calendarWeekStart(jan1, DateTime.monday);
    final sunday = calendarWeekStart(jan1, DateTime.sunday);
    expect(iso, DateTime.utc(2020, 12, 28));
    expect(calendarWeekNumber(iso, DateTime.thursday), 53);
    expect(sunday, DateTime.utc(2020, 12, 27));
    expect(calendarWeekNumber(sunday, DateTime.saturday), 1);
    expect(
      calendarMonthFrom(DateTime.utc(2024, 1, 31), 1),
      DateTime.utc(2024, 2, 29),
    );
  });

  test('new-event handoff keeps day, duration and account', () {
    final link = calendarNewEvent(
      DateTime.utc(2024, 6, 12),
      DateTime(2024, 6, 11, 23, 13),
      'Asia/Taipei',
      'test@example.com',
    );
    expect(link.host, 'calendar.google.com');
    expect(link.queryParameters['authuser'], 'test@example.com');
    expect(link.queryParameters['ctz'], 'Asia/Taipei');
    final [start, end] = link.queryParameters['dates']!
        .split('/')
        .map(DateTime.parse)
        .toList();
    expect(start.toLocal(), DateTime(2024, 6, 12, 9));
    expect(end.difference(start), const Duration(hours: 1));
  });

  test('Google legacy event links open with the connected account', () {
    final link = calendarEventLink(
      Uri.parse('https://www.google.com/calendar/event?eid=example&hl=en'),
      'account@example.com',
    );
    expect(
      link.toString(),
      'https://calendar.google.com/calendar/event?eid=example&hl=en&authuser=account%40example.com',
    );
    expect(
      calendarEventLink(Uri.parse('https://www.google.com/url?q=example')),
      isNull,
    );
    expect(
      calendarEventLink(
        Uri.parse('https://www.google.com.other.test/calendar/event'),
      ),
      isNull,
    );
  });

  testWidgets('shared clock publishes at each consumer cadence', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 18, 12, 34, 58, 500);
    final source = BarClockSource(now: () => now);
    final minutes = <DateTime>[];
    final seconds = <DateTime>[];
    final onMinute = minutes.add;
    final onSecond = seconds.add;

    Future<void> advance(int millis) async {
      final duration = Duration(milliseconds: millis);
      now = now.add(duration);
      await tester.pump(duration);
    }

    expect(source.attach(onMinute, seconds: false), now);
    source.attach(onSecond, seconds: true);
    await advance(500);
    expect(seconds, [now]);
    expect(minutes, isEmpty);
    await advance(1000);
    expect(seconds.length, 2);
    expect(minutes, [now]);

    source.detach(onSecond);
    await advance(59000);
    expect(seconds.length, 2);
    expect(minutes.length, 1);
    await advance(1000);
    expect(minutes.length, 2);
    source.detach(onMinute);
    await advance(60000);
    expect(minutes.length, 2);
  });
}
