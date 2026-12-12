import 'dart:math' as math;

import 'books.dart';

typedef Chapter = ({int book, int chapter, int verses});

final chapters = [
  for (int b = 0; b < bookData.length; b++)
    for (int c = 0; c < bookData[b].$3.length; c++)
      (book: b, chapter: c + 1, verses: bookData[b].$3[c]),
];

int firstOf(int book) => chapters.indexWhere((chapter) => chapter.book == book);
String label(int index) =>
    '${bookData[chapters[index].book].$2} ${chapters[index].chapter}';
String span(int a, int b) => a == b ? label(a) : '${label(a)} – ${label(b)}';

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
  String? reminder;
  final done = <int>{};

  factory Plan.preset(int i) {
    final today = DateTime.now();
    return switch (i) {
      1 => Plan(
        'Gemeinsam im Markusevangelium',
        firstOf(40),
        firstOf(41) - 1,
        4,
        'Wochen',
        true,
        today,
      ),
      2 => Plan(
        'Die ganze Bibel',
        0,
        chapters.length - 1,
        1,
        'Jahre',
        true,
        today,
      ),
      _ => Plan(
        'Johannes lesen',
        firstOf(42),
        firstOf(43) - 1,
        7,
        'Tage',
        false,
        today,
      ),
    };
  }
  Plan copy() => Plan(name, from, to, amount, unit, weighted, start);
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

  /// Whole chapters; choose the cumulative cut nearest to the day's target.
  List<({int day, int first, int last})> sessions() {
    final count = math.min(days, to - from + 1);
    final prefix = [0];
    for (var c = from; c <= to; c++) {
      prefix.add(prefix.last + (weighted ? chapters[c].verses : 1));
    }
    final result = <({int day, int first, int last})>[];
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
      result.add((
        day: count == 1 ? 0 : ((i - 1) * (days - 1) / (count - 1)).round(),
        first: from + left,
        last: from + right - 1,
      ));
      left = right;
    }
    return result;
  }

  Uri share(Uri base) => base.replace(
    queryParameters: {
      'demo': 'lesen',
      'variant': 'C',
      'name': name,
      'from': '$from',
      'to': '$to',
      'n': '$amount',
      'unit': unit,
      'weight': weighted ? '1' : '0',
      'start': start.toIso8601String().substring(0, 10),
    },
    fragment: '',
  );
  static Plan? imported(Uri uri) {
    final q = uri.queryParameters;
    final a = int.tryParse(q['from'] ?? ''),
        b = int.tryParse(q['to'] ?? ''),
        n = int.tryParse(q['n'] ?? '');
    final name = q['name']?.trim(), unit = q['unit'];
    final date = DateTime.tryParse(q['start'] ?? '');
    if (name == null ||
        name.isEmpty ||
        name.length > 80 ||
        a == null ||
        b == null ||
        a < 0 ||
        b < a ||
        b >= chapters.length ||
        n == null ||
        n < 1 ||
        n > 366 ||
        !['Tage', 'Wochen', 'Monate', 'Jahre'].contains(unit) ||
        date == null ||
        date.year < DateTime.now().year - 49 ||
        date.year > DateTime.now().year + 99) {
      return null;
    }
    return Plan(name, a, b, n, unit!, q['weight'] == '1', date);
  }
}
