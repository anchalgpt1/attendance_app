/// Inclusive, date-only (local midnight) range.
class DayRange {
  const DayRange(this.from, this.to);

  final DateTime from;
  final DateTime to;

  @override
  bool operator ==(Object other) =>
      other is DayRange && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => 'DayRange($from, $to)';
}

enum RangePreset { yesterday, last7Days, thisMonth, lastMonth }

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// Six calendar months before [today], day clamped to the month length.
DateTime earliestSelectable(DateTime today) {
  final t = _d(today);
  final first = DateTime(t.year, t.month - 6, 1);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(first.year, first.month, t.day > lastDay ? lastDay : t.day);
}

/// Yesterday; today is never selectable.
DateTime latestSelectable(DateTime today) {
  final t = _d(today);
  return DateTime(t.year, t.month, t.day - 1);
}

/// Moves `from` up to [earliest]; keeps `to >= from`.
DayRange clampRange(DayRange r, DateTime earliest) {
  final e = _d(earliest);
  final from = _d(r.from).isBefore(e) ? e : _d(r.from);
  final to = _d(r.to).isBefore(from) ? from : _d(r.to);
  return DayRange(from, to);
}

/// Null when the preset is empty (this month on the 1st).
DayRange? presetRange(RangePreset p, DateTime today) {
  final t = _d(today);
  final yesterday = latestSelectable(t);
  final DayRange raw;
  switch (p) {
    case RangePreset.yesterday:
      raw = DayRange(yesterday, yesterday);
    case RangePreset.last7Days:
      raw = DayRange(DateTime(t.year, t.month, t.day - 7), yesterday);
    case RangePreset.thisMonth:
      if (t.day == 1) return null;
      raw = DayRange(DateTime(t.year, t.month, 1), yesterday);
    case RangePreset.lastMonth:
      raw = DayRange(
        DateTime(t.year, t.month - 1, 1),
        DateTime(t.year, t.month, 0),
      );
  }
  return clampRange(raw, earliestSelectable(t));
}
