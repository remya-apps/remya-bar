const calendarWeekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

DateTime calendarDay(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

DateTime calendarDaysFrom(DateTime date, int days) =>
    date.add(Duration(days: days));

DateTime calendarWeekStart(DateTime day, int firstWeekday) =>
    calendarDaysFrom(day, -((day.weekday - firstWeekday) % 7));

DateTime calendarMonthFrom(DateTime day, int months) {
  final target = DateTime.utc(day.year, day.month + months);
  final last = DateTime.utc(target.year, target.month + 1, 0).day;
  return DateTime.utc(target.year, target.month, day.day.clamp(1, last));
}

int calendarWeekNumber(DateTime start, int cutoffWeekday) {
  final cutoff = calendarDaysFrom(start, (cutoffWeekday - start.weekday) % 7);
  return (cutoff.difference(DateTime.utc(cutoff.year)).inDays ~/ 7) + 1;
}

typedef CalendarWindow = ({DateTime start, DateTime end});

CalendarWindow calendarWindow(DateTime day, DateTime gridStart) {
  final end = calendarDaysFrom(DateTime.utc(day.year, day.month + 1), 60);
  return (start: gridStart.isBefore(day) ? gridStart : day, end: end);
}

String calendarBoundary(DateTime date) =>
    DateTime(date.year, date.month, date.day).toUtc().toIso8601String();
