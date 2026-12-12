import 'package:flutter/material.dart';

import 'plan.dart';

typedef HistoryEntry = ({Plan plan, ReadingSession session, DateTime? at});

List<HistoryEntry> readingHistory(List<Plan> plans) {
  final entries = <HistoryEntry>[
    for (final plan in plans)
      for (final session in plan.sessions())
        if (plan.done.contains(session.day))
          (plan: plan, session: session, at: plan.readAt(session.day)),
  ];
  entries.sort((a, b) {
    final byTime = (b.at?.microsecondsSinceEpoch ?? 0).compareTo(
      a.at?.microsecondsSinceEpoch ?? 0,
    );
    if (byTime != 0) return byTime;
    final byPlan = a.plan.name.compareTo(b.plan.name);
    return byPlan != 0 ? byPlan : a.session.day.compareTo(b.session.day);
  });
  return entries;
}

class ReadingHistory extends StatelessWidget {
  const ReadingHistory({super.key, required this.plans, required this.onRead});
  final List<Plan> plans;
  final Future<void> Function(Plan, int) onRead;

  @override
  Widget build(BuildContext context) {
    final entries = readingHistory(plans);
    final theme = Theme.of(context);
    if (entries.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(28),
        children: [
          Icon(
            Icons.history_outlined,
            size: 38,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Dein Leseverlauf',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Hier siehst du die Abschnitte, die du im Reader oder im Leseplan als gelesen markierst.',
            textAlign: TextAlign.center,
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      itemCount: entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _recentDays(context, entries);
        final entry = entries[index - 1], at = entry.at;
        final previous = index == 1 ? null : entries[index - 2].at;
        final firstOfDate = index == 1 || !DateUtils.isSameDay(at, previous);
        final passage = span(entry.session.first, entry.session.last);
        final time = at == null
            ? null
            : TimeOfDay.fromDateTime(at).format(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (firstOfDate) ...[
              const SizedBox(height: 22),
              Text(
                at == null ? 'Ohne Lesedatum' : planDate(at),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Divider(),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(passage),
              subtitle: Text([?time, entry.plan.name].join(' · ')),
              leading: Icon(
                Icons.check_circle_outline,
                color: theme.colorScheme.primary,
              ),
              trailing: const Tooltip(
                message: 'Erneut lesen',
                child: Icon(Icons.menu_book_outlined),
              ),
              onTap: () => onRead(entry.plan, entry.session.first),
            ),
            const Divider(),
          ],
        );
      },
    );
  }

  Widget _recentDays(BuildContext context, List<HistoryEntry> entries) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final dates = List.generate(
      7,
      (i) => DateTime(now.year, now.month, now.day + i - 6),
    );
    final readDays = entries
        .map((entry) => entry.at)
        .whereType<DateTime>()
        .map(DateUtils.dateOnly)
        .toSet();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Letzte 7 Tage', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final date in dates)
                  Expanded(
                    child: Semantics(
                      label:
                          '${planDate(date)}, ${readDays.contains(date) ? 'gelesen' : 'kein Eintrag'}',
                      excludeSemantics: true,
                      child: Column(
                        children: [
                          Text(
                            shortWeekdays[date.weekday - 1],
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          Icon(
                            readDays.contains(date)
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: readDays.contains(date)
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
