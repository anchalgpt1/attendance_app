import 'package:attendance_app/report/date_ranges.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 11, 29);
  DayRange r(int fm, int fd, int tm, int td, [int y = 2026]) =>
      DayRange(DateTime(y, fm, fd), DateTime(y, tm, td));

  test('presets on 29 Nov 2026', () {
    expect(presetRange(RangePreset.yesterday, today), r(11, 28, 11, 28));
    expect(presetRange(RangePreset.last7Days, today), r(11, 22, 11, 28));
    expect(presetRange(RangePreset.thisMonth, today), r(11, 1, 11, 28));
    expect(presetRange(RangePreset.lastMonth, today), r(10, 1, 10, 31));
  });

  test('1 Dec: thisMonth null, lastMonth is November', () {
    final d = DateTime(2026, 12, 1);
    expect(presetRange(RangePreset.thisMonth, d), isNull);
    expect(presetRange(RangePreset.lastMonth, d), r(11, 1, 11, 30));
  });

  test('1 Mar: lastMonth is February', () {
    expect(
      presetRange(RangePreset.lastMonth, DateTime(2026, 3, 1)),
      r(2, 1, 2, 28),
    );
  });

  test('time of day on today is ignored', () {
    expect(
      presetRange(RangePreset.yesterday, DateTime(2026, 11, 29, 23, 59)),
      r(11, 28, 11, 28),
    );
  });

  test('earliest / latest selectable', () {
    expect(earliestSelectable(DateTime(2026, 8, 31)), DateTime(2026, 2, 28));
    expect(earliestSelectable(DateTime(2026, 11, 29)), DateTime(2026, 5, 29));
    expect(earliestSelectable(DateTime(2026, 1, 15)), DateTime(2025, 7, 15));
    expect(latestSelectable(DateTime(2027, 1, 1)), DateTime(2026, 12, 31));
  });

  test('clampRange moves from up to earliest and keeps to >= from', () {
    final earliest = DateTime(2026, 11, 10);
    expect(
      clampRange(r(11, 1, 11, 28), earliest),
      DayRange(DateTime(2026, 11, 10), DateTime(2026, 11, 28)),
    );
    expect(
      clampRange(r(10, 1, 10, 31), earliest),
      DayRange(DateTime(2026, 11, 10), DateTime(2026, 11, 10)),
    );
    expect(clampRange(r(11, 12, 11, 20), earliest), r(11, 12, 11, 20));
  });

  test('presets are clamped to earliestSelectable', () {
    // 31 Aug: earliest is 28 Feb; last 7 days is fine, nothing clamped.
    final d = DateTime(2026, 8, 31);
    expect(presetRange(RangePreset.last7Days, d), r(8, 24, 8, 30));
  });
}
