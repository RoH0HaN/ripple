/// 3:41 or 1:12:40
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
}

/// "1 song", "12 songs"
String songCount(int n) => n == 1 ? '1 song' : '$n songs';

const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Dec 2026". A date Android doesn't know (it says 1970) is "Older".
String monthAndYear(DateTime d) =>
    d.year < 1980 ? 'Older' : '${_monthNames[d.month - 1]} ${d.year}';
