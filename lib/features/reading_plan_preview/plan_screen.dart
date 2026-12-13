import 'package:flutter/material.dart';

import '../../widgets/common.dart';
import 'create_plan.dart';
import 'plan.dart';
import 'reading_history.dart';
import 'shelf.dart';

typedef ReadPlannedChapter = Future<void> Function(Plan plan, int chapterIndex);

class ReadingPlansPreview extends StatelessWidget {
  const ReadingPlansPreview({
    super.key,
    required this.shelf,
    required this.planId,
    required this.onDetails,
    required this.onRead,
  });
  final PlanShelf shelf;
  final String? planId;
  final Future<void> Function(String id) onDetails;
  final ReadPlannedChapter onRead;

  Future<void> create(BuildContext context, Plan initial) async {
    final plan = await Navigator.of(context).push<Plan>(
      MaterialPageRoute(builder: (_) => CreateReadingPlan(initial: initial)),
    );
    if (plan == null || !context.mounted) return;
    await shelf.add(plan);
    if (context.mounted) await onDetails(plan.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: shelf,
    builder: (context, _) {
      if (!shelf.loaded) {
        return Center(
          child: shelf.problem == null
              ? const CircularProgressIndicator()
              : Text(shelf.problem!),
        );
      }
      final plan = shelf.byId(planId);
      final theme = Theme.of(context).textTheme;
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: DefaultTabController(
            key: ValueKey(plan?.id),
            length: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                  child: Text(
                    plan?.name ?? 'Lesepläne',
                    style: theme.headlineMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TabBar(
                  tabs: [
                    Tab(text: plan == null ? 'Meine Pläne' : 'Abschnitte'),
                    const Tab(text: 'Verlauf'),
                  ],
                ),
                if (shelf.connected)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: shelf.refresh,
                      icon: Icon(
                        shelf.offline ? Icons.cloud_off_outlined : Icons.sync,
                        size: 17,
                      ),
                      label: Text(
                        shelf.offline
                            ? 'Abgleich ausstehend · Erneut versuchen'
                            : shelf.pending
                            ? 'Änderungen werden übertragen …'
                            : 'Jetzt abgleichen',
                      ),
                    ),
                  ),
                if (shelf.problem case final message?)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(message),
                  ),
                Expanded(
                  child: TabBarView(
                    children: [
                      plan == null
                          ? _overview(context)
                          : _detail(context, plan),
                      ReadingHistory(
                        plans: plan == null ? shelf.plans : [plan],
                        onRead: onRead,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _overview(BuildContext context) {
    final theme = Theme.of(context);
    return PageBody(
      children: [
        if (shelf.hasGuestPlans)
          OutlinedButton.icon(
            onPressed: () async {
              final take = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Gastpläne übernehmen?'),
                  content: const Text(
                    'Die Gastpläne auf diesem Gerät werden mit ihrem Verlauf in dein Konto verschoben.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Abbrechen'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Übernehmen'),
                    ),
                  ],
                ),
              );
              if (take == true && context.mounted) await shelf.takeGuest();
            },
            label: const Text('Gastpläne übernehmen'),
            icon: const Icon(Icons.person_add_alt),
          ),
        if (shelf.plans.isNotEmpty) ...[
          for (final plan in shelf.plans) _planCard(context, plan),
          const SizedBox(height: 20),
        ],
        Text('Neuen Leseplan erstellen', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final template in PlanTemplate.values) ...[
                if (template != PlanTemplate.bible)
                  const Divider(indent: 16, endIndent: 16),
                _template(context, template),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          shelf.owner == null
              ? 'Als Gast speicherst du deine Pläne nur auf diesem Gerät.'
              : 'Deine Pläne und dein Fortschritt werden mit deinem Konto abgeglichen.',
          style: theme.textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _template(BuildContext context, PlanTemplate template) {
    final plan = Plan.preset(template);
    final scheme = Theme.of(context).colorScheme;
    final icon = switch (template) {
      PlanTemplate.bible => Icons.menu_book_outlined,
      PlanTemplate.newTestament => Icons.auto_stories_outlined,
      PlanTemplate.oldTestament => Icons.import_contacts_outlined,
      PlanTemplate.custom => Icons.edit_outlined,
    };
    return ListTile(
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: scheme.onPrimaryContainer),
        ),
      ),
      title: Text(
        template == PlanTemplate.custom ? 'Eigene Auswahl' : plan.name,
      ),
      subtitle: Text(
        template == PlanTemplate.custom
            ? 'Bücher und Kapitel frei wählen'
            : '${plan.to - plan.from + 1} Kapitel · ${plan.amount == 1 ? '1 Jahr' : '${plan.amount} Monate'}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => create(context, plan),
    );
  }

  Widget _planCard(BuildContext context, Plan plan) {
    final theme = Theme.of(context);
    final sessions = plan.sessions();
    final next = plan.nextIndex;
    final status = switch ((next, plan.paused)) {
      (-1, _) => 'Abgeschlossen',
      (_, true) => 'Pausiert',
      _ =>
        '${span(sessions[next].first, sessions[next].last)} · ${planDate(plan.dateAt(sessions[next].day))}',
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onDetails(plan.id),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(plan.name, style: theme.textTheme.titleMedium),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 4),
              Text(status, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              _progress(context, plan, sessions.length),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress(BuildContext context, Plan plan, int total) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LinearProgressIndicator(
        value: plan.done.length / total,
        minHeight: 5,
        borderRadius: BorderRadius.circular(5),
        semanticsLabel: 'Lesefortschritt',
      ),
      const SizedBox(height: 6),
      Text(
        '${plan.done.length} von $total Leseeinheiten gelesen',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  Widget _detail(BuildContext context, Plan plan) {
    final sessions = plan.sessions(), next = plan.nextIndex;
    final current = next >= 0 ? sessions[next] : null;
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      itemCount: sessions.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${span(plan.from, plan.to)} · ${plan.rhythm}',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              _progress(context, plan, sessions.length),
              const SizedBox(height: 12),
              if (current == null)
                Text('Plan abgeschlossen', style: theme.textTheme.headlineSmall)
              else if (plan.paused)
                OutlinedButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Plan fortsetzen'),
                  onPressed: () => shelf.pause(plan.id, false),
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Nächster Abschnitt · ${planDate(plan.dateAt(current.day))}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          span(current.first, current.last),
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => onRead(plan, current.first),
                          icon: const Icon(Icons.menu_book_outlined),
                          label: const Text('Im Reader lesen'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Leseeinheiten', style: theme.textTheme.titleLarge),
                  if (next >= 0 && !plan.paused)
                    TextButton(
                      onPressed: () => shelf.pause(plan.id, true),
                      child: const Text('Pausieren'),
                    ),
                ],
              ),
            ],
          );
        }
        final entry = sessions[index - 1], done = plan.done.contains(entry.day);
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: IconButton(
            tooltip: done ? 'Gelesen zurücknehmen' : 'Als gelesen markieren',
            icon: Icon(
              done ? Icons.check_circle : Icons.circle_outlined,
              color: done
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: () => shelf.mark(plan.id, entry.day, !done),
          ),
          title: Text(span(entry.first, entry.last)),
          subtitle: Text(planDate(plan.dateAt(entry.day))),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => onRead(plan, entry.first),
        );
      },
    );
  }
}
