import 'dart:math' as math;

import 'chapter_weights.dart';

typedef Chapter = ({int book, int chapter, int verses});
typedef ReadingSession = ({int day, int first, int last});

final chapters = [
  for (int b = 0; b < bookData.length; b++)
    for (int c = 0; c < bookData[b].$3.length; c++)
      (book: b, chapter: c + 1, verses: bookData[b].$3[c]),
];

int firstOf(int book) => chapters.indexWhere((chapter) => chapter.book == book);
String label(int index) =>
    '${bookData[chapters[index].book].$2} ${chapters[index].chapter}';
String span(int a, int b) {
  if (a == b) return label(a);
  if (chapters[a].book == chapters[b].book) {
    return '${label(a)}–${chapters[b].chapter}';
  }
  return '${label(a)} – ${label(b)}';
}

const daily = {1, 2, 3, 4, 5, 6, 7};
const weekdaysOnly = {1, 2, 3, 4, 5};
const shortWeekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const weekdayNames = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

String planDate(DateTime date) =>
    '${shortWeekdays[date.weekday - 1]}, ${date.day}.${date.month}.${date.year}';

enum PlanTemplate { bible, newTestament, oldTestament, custom }

class Plan {
  Plan(
    this.name,
    this.from,
    this.to,
    this.amount,
    this.unit,
    this.weighted,
    this.start,
  );
  String name, unit;
  int from, to, amount;
  bool weighted;
  bool paused = false;
  DateTime start;
  Set<int> weekdays = daily;
  String id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  // Keys are calendar offsets, including non-reading days. Old checkmarks
  // have no timestamp; their planned dates cannot establish when someone read.
  final _completed = <int, DateTime?>{};
  Iterable<int> get done => _completed.keys;
  DateTime? readAt(int day) => _completed[day];
  void setDone(int day, bool value, {DateTime? at}) {
    if (value) {
      _completed.putIfAbsent(day, () => at ?? DateTime.now());
    } else {
      _completed.remove(day);
    }
  }

  int get nextIndex => sessions().indexWhere((s) => !done.contains(s.day));
  DateTime dateAt(int day) =>
      DateTime(start.year, start.month, start.day + day);
  String get rhythm {
    if (weekdays.length == 7) return 'Jeden Tag';
    if (weekdays.length == 5 && weekdays.containsAll(weekdaysOnly)) {
      return 'Montag bis Freitag';
    }
    return daily
        .where(weekdays.contains)
        .map((d) => shortWeekdays[d - 1])
        .join(', ');
  }

  Map<String, dynamic> encode() => {
    'id': id,
    'name': name,
    'from': from,
    'to': to,
    'amount': amount,
    'unit': unit,
    'weighted': weighted,
    'start': start.toIso8601String(),
    'weekdays': weekdays.toList(),
    'paused': paused,
    'done': done.toList(),
    'readAt': {
      for (final entry in _completed.entries)
        if (entry.value != null)
          '${entry.key}': entry.value!.toUtc().toIso8601String(),
    },
  };

  static Plan restore(Map<String, dynamic> data) {
    final value = Plan(
      data['name'],
      data['from'],
      data['to'],
      data['amount'],
      data['unit'],
      data['weighted'],
      DateTime.parse(data['start']),
    );
    if (data['weekdays'] case final List stored) {
      value.weekdays = stored.whereType<int>().where(daily.contains).toSet();
    }
    if (value.from < 0 ||
        value.to >= chapters.length ||
        value.from > value.to ||
        value.amount < 1 ||
        value.amount > 366 ||
        !['Tage', 'Wochen', 'Monate', 'Jahre'].contains(value.unit) ||
        value.sessions().isEmpty) {
      throw const FormatException('Ungültiger lokaler Leseplan.');
    }
    value.id = data['id'];
    value.paused = data['paused'] == true;
    final days = value.sessions().map((session) => session.day).toSet();
    final timestamps = data['readAt'] as Map? ?? {};
    for (final day in (data['done'] as List).whereType<int>().where(
      days.contains,
    )) {
      value._completed[day] = DateTime.tryParse(timestamps['$day'] ?? '')
          ?.toLocal();
    }
    return value;
  }

  factory Plan.preset(PlanTemplate template) {
    final today = DateTime.now();
    // Book IDs in the native chapter table start at zero. Matthew is index 39.
    final matthew = firstOf(39);
    return switch (template) {
      PlanTemplate.bible => Plan(
        'Die ganze Bibel',
        0,
        chapters.length - 1,
        1,
        'Jahre',
        true,
        today,
      ),
      PlanTemplate.newTestament => Plan(
        'Neues Testament',
        matthew,
        chapters.length - 1,
        3,
        'Monate',
        true,
        today,
      ),
      PlanTemplate.oldTestament => Plan(
        'Altes Testament',
        0,
        matthew - 1,
        9,
        'Monate',
        true,
        today,
      ),
      PlanTemplate.custom => Plan(
        'Mein Leseplan',
        firstOf(42), // Johannes
        firstOf(43) - 1,
        7,
        'Tage',
        true,
        today,
      ),
    };
  }

  int get days {
    final date = DateTime.utc(start.year, start.month, start.day);
    if (unit == 'Tage') return amount;
    if (unit == 'Wochen') return 7 * amount;
    final months = unit == 'Jahre' ? 12 * amount : amount;
    final endMonth = DateTime.utc(date.year, date.month + months + 1, 0);
    return DateTime.utc(
      endMonth.year,
      endMonth.month,
      math.min(endMonth.day, date.day),
    ).difference(date).inDays;
  }

  /// Eligible offsets in a week relative to the start, then repeat whole weeks.
  /// This bounds work by chapter count, even for long custom calendar spans.
  List<ReadingSession> sessions() {
    final duration = days;
    final offsets = [
      for (var day = 0; day < 7; day++)
        if (weekdays.contains((start.weekday - 1 + day) % 7 + 1)) day,
    ];
    final slots =
        duration ~/ 7 * offsets.length +
        offsets.where((day) => day < duration % 7).length;
    if (slots == 0) return [];
    final count = math.min(slots, to - from + 1);
    final prefix = [0];
    for (var c = from; c <= to; c++) {
      prefix.add(prefix.last + (weighted ? chapters[c].verses : 1));
    }
    final result = <ReadingSession>[];
    var left = 0;
    for (var i = 1; i <= count; i++) {
      final target = prefix.last * i / count;
      final limit = prefix.length - 1 - (count - i);
      var right = left + 1;
      while (right < limit &&
          (prefix[right + 1] - target).abs() <=
              (prefix[right] - target).abs()) {
        right++;
      }
      final slot = count == 1
          ? 0
          : ((i - 1) * (slots - 1) / (count - 1)).round();
      result.add((
        day: slot ~/ offsets.length * 7 + offsets[slot % offsets.length],
        first: from + left,
        last: from + right - 1,
      ));
      left = right;
    }
    return result;
  }
}
