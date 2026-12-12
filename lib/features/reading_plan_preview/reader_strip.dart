import 'package:flutter/material.dart';

import '../reader/reader_controller.dart';
import '../reader/reader_bottom_sheet.dart';
import 'plan.dart';
import 'plan_screen.dart';
import 'shelf.dart';

/// One quiet line within the Bible Reader. No chrome is reserved for an empty shelf.
class ReadingPlanStrip extends StatelessWidget {
  const ReadingPlanStrip({
    super.key,
    required this.shelf,
    required this.reader,
    required this.onDetails,
    required this.onRead,
  });
  final PlanShelf shelf;
  final ReaderController reader;
  final Future<void> Function(String) onDetails;
  final ReadPlannedChapter onRead;
  Future<void> _openDay(
    BuildContext context,
    Plan plan,
    ReadingSession entry,
    int current,
  ) async {
    final choice = await showReaderBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(plan.name, style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                '${planDate(plan.dateAt(entry.day))} · ${span(entry.first, entry.last)}',
              ),
              const SizedBox(height: 16),
              if (current < entry.last)
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(sheet, 'next'),
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text('${label(current + 1)} lesen'),
                ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(sheet, 'done'),
                icon: const Icon(Icons.check),
                label: const Text('Als gelesen markieren'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheet, 'details'),
                child: const Text('Leseplan öffnen'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted) return;
    if (choice == 'next') {
      await onRead(plan, current + 1);
    }
    if (choice == 'details') {
      await onDetails(plan.id);
    }
    if (choice == 'done') {
      await shelf.change(() => plan.setDone(entry.day, true));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shelf,
    builder: (context, _) {
      final plan = shelf.current;
      if (plan == null) return const SizedBox.shrink();
      final sessions = plan.sessions(), next = sessions[plan.nextIndex];
      return ValueListenableBuilder(
        valueListenable: reader.readingLocation,
        builder: (context, location, _) {
          final book = location.reference['book'],
              chapter = location.reference['chapter'];
          final current =
              book is int && book > 0 && book <= 66 && chapter is int
              ? firstOf(book - 1) + chapter - 1
              : -1;
          final matching = sessions
              .where(
                (s) =>
                    current >= s.first &&
                    current <= s.last &&
                    !plan.done.contains(s.day),
              )
              .firstOrNull;
          final entry = matching ?? next;
          final scheme = Theme.of(context).colorScheme;
          return Material(
            color: scheme.surface,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => matching != null
                        ? _openDay(context, plan, entry, current)
                        : onRead(plan, entry.first),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: Row(
                          children: [
                            Icon(
                              Icons.today_outlined,
                              size: 17,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${planDate(plan.dateAt(entry.day))} · ${span(entry.first, entry.last)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              matching == null ? 'Fortsetzen' : 'Details',
                              semanticsLabel: matching == null
                                  ? null
                                  : 'Details zum Lesetag',
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(color: scheme.primary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => onDetails(plan.id),
                  tooltip: 'Leseplan öffnen',
                  icon: const Icon(Icons.format_list_bulleted, size: 20),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
