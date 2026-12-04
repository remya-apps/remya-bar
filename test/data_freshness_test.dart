import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/widgets/data_freshness.dart';

void main() {
  test('isStale and updatedAgo describe retrieved data age', () {
    final now = DateTime.utc(2026, 12, 4, 12);
    expect(isStale(null, now, 30), isFalse);
    expect(
      isStale(now.subtract(const Duration(minutes: 29)), now, 30),
      isFalse,
    );
    expect(isStale(now.subtract(const Duration(minutes: 30)), now, 30), isTrue);
    expect(updatedAgo(const Duration(seconds: 30)), 'Updated just now');
    expect(updatedAgo(const Duration(minutes: 42)), 'Updated 42 min ago');
    expect(
      updatedAgo(const Duration(hours: 3, minutes: 5)),
      'Updated 3 hr ago',
    );
    expect(updatedAgo(const Duration(hours: 30)), 'Updated 1 day ago');
    expect(updatedAgo(const Duration(days: 3)), 'Updated 3 days ago');
    expect(staleAfterLabels([10, 60, 360]), {
      10: '10 min',
      60: '1 hr',
      360: '6 hr',
    });
  });
}
