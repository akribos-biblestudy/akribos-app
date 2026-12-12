import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chapter_weights.dart';
import 'plan.dart';

class CreateReadingPlan extends StatefulWidget {
  const CreateReadingPlan({super.key, required this.initial});
  final Plan initial;
  @override
  State<CreateReadingPlan> createState() => _CreateReadingPlanState();
}

enum _Rhythm { everyDay, mondayToFriday, custom }

class _CreateReadingPlanState extends State<CreateReadingPlan> {
  late final plan = widget.initial;
  bool timing = false;
  final scroll = ScrollController();
  _Rhythm rhythm = _Rhythm.everyDay;
  final selection = <int>{};

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Widget select<T>(
    String field,
    T value,
    List<T> values,
    String Function(T) label,
    void Function(T) apply,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((field, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: field),
    items: [
      for (final v in values)
        DropdownMenuItem(
          value: v,
          child: Text(label(v), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) setState(() => apply(v));
    },
  );

  Widget endpoint(bool end) {
    final at = end ? plan.to : plan.from;
    final book = chapters[at].book;
    void assign(int i) {
      if (end) {
        plan.to = i;
        if (plan.from > i) plan.from = i;
      } else {
        plan.from = i;
        if (plan.to < i) plan.to = i;
      }
    }

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: select(
            end ? 'Bis Buch' : 'Von Buch',
            book,
            List.generate(bookData.length, (i) => i),
            (v) => bookData[v].$1,
            (v) => assign(firstOf(v) + (end ? bookData[v].$3.length - 1 : 0)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: select(
            end ? 'Endkapitel' : 'Startkapitel',
            chapters[at].chapter,
            List.generate(bookData[book].$3.length, (i) => i + 1),
            (v) => '$v',
            (v) => assign(firstOf(book) + v - 1),
          ),
        ),
      ],
    );
  }

  void stage(bool next) {
    FocusScope.of(context).unfocus();
    setState(() => timing = next);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void changeRhythm(_Rhythm value) {
    rhythm = value;
    plan.weekdays = switch (value) {
      _Rhythm.everyDay => daily,
      _Rhythm.mondayToFriday => weekdaysOnly,
      _Rhythm.custom => selection,
    };
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        plan.amount >= 1 && plan.amount <= 366 && plan.name.trim().isNotEmpty;
    final sessions = valid ? plan.sessions() : <ReadingSession>[];
    final theme = Theme.of(context);
    return PopScope(
      canPop: !timing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && timing) stage(false);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Leseplan erstellen'),
          leading: BackButton(
            onPressed: () => timing ? stage(false) : Navigator.pop(context),
          ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  LinearProgressIndicator(
                    value: timing ? 1 : 0.5,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                    semanticsLabel: 'Schritt ${timing ? 2 : 1} von 2',
                  ),
                  const SizedBox(height: 18),
                  Text(
                    timing ? 'Dein Leserhythmus' : 'Was möchtest du lesen?',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (!timing) ...[
                    TextFormField(
                      key: const ValueKey('plan-name'),
                      initialValue: plan.name,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'Name des Plans',
                      ),
                      onChanged: (v) => setState(() => plan.name = v),
                    ),
                    const SizedBox(height: 8),
                    endpoint(false),
                    const SizedBox(height: 14),
                    endpoint(true),
                    const SizedBox(height: 14),
                    Text(
                      '${plan.to - plan.from + 1} Kapitel · ${span(plan.from, plan.to)}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: plan.name.trim().isEmpty
                          ? null
                          : () => stage(true),
                      child: const Text('Weiter'),
                    ),
                  ] else ...[
                    Text(
                      '${plan.name} · ${span(plan.from, plan.to)}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 18),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: const ValueKey('plan-duration'),
                            initialValue: '${plan.amount}',
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(3),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Dauer',
                              errorText: plan.amount < 1 || plan.amount > 366
                                  ? '1 bis 366'
                                  : null,
                            ),
                            onChanged: (v) => setState(
                              () => plan.amount = int.tryParse(v) ?? 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: select(
                            'Einheit',
                            plan.unit,
                            ['Tage', 'Wochen', 'Monate', 'Jahre'],
                            (v) => plan.amount == 1
                                ? const {
                                    'Tage': 'Tag',
                                    'Wochen': 'Woche',
                                    'Monate': 'Monat',
                                    'Jahre': 'Jahr',
                                  }[v]!
                                : v,
                            (v) => plan.unit = v,
                          ),
                        ),
                      ],
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today_outlined),
                      title: const Text('Startdatum'),
                      subtitle: Text(planDate(plan.start)),
                      trailing: const Icon(Icons.edit_calendar_outlined),
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: plan.start,
                          firstDate: DateTime(DateTime.now().year - 10),
                          lastDate: DateTime(DateTime.now().year + 25),
                        );
                        if (mounted && d != null) {
                          setState(() => plan.start = d);
                        }
                      },
                    ),
                    const SizedBox(height: 8),
                    select(
                      'Lesetage',
                      rhythm,
                      _Rhythm.values,
                      (value) => switch (value) {
                        _Rhythm.everyDay => 'Jeden Tag',
                        _Rhythm.mondayToFriday => 'Montag bis Freitag',
                        _Rhythm.custom => 'Eigene Auswahl',
                      },
                      changeRhythm,
                    ),
                    if (rhythm == _Rhythm.custom) ...[
                      const SizedBox(height: 10),
                      _daySelection(context),
                    ],
                    if (valid && sessions.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          plan.weekdays.isEmpty
                              ? 'Wähle mindestens einen Lesetag.'
                              : 'In diesem Zeitraum liegt keiner deiner Lesetage. Ändere das Startdatum oder die Dauer.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Nach Versanzahl verteilen'),
                      subtitle: Text(
                        plan.weighted
                            ? 'Die Länge der Kapitel zählt mit. Jedes Kapitel bleibt zusammen.'
                            : 'Jede Leseeinheit enthält möglichst gleich viele Kapitel.',
                      ),
                      value: plan.weighted,
                      onChanged: (v) => setState(() => plan.weighted = v),
                    ),
                    if (sessions.isNotEmpty) _preview(context, sessions),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: sessions.isNotEmpty
                          ? () {
                              plan.name = plan.name.trim();
                              Navigator.pop(context, plan);
                            }
                          : null,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Plan starten'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _daySelection(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimum = MediaQuery.textScalerOf(context).scale(23) + 12;
        final columns =
            constraints.maxWidth >= 332 &&
                constraints.maxWidth >= minimum * 7 + 24
            ? 7
            : 4;
        final width = (constraints.maxWidth - 4 * (columns - 1)) / columns;
        return Wrap(
          spacing: 4,
          runSpacing: 4,
          alignment: WrapAlignment.center,
          children: [
            for (final day in daily)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: selection.contains(day),
                  child: Tooltip(
                    message: weekdayNames[day - 1],
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        backgroundColor: selection.contains(day)
                            ? colors.primary
                            : colors.surface,
                        foregroundColor: selection.contains(day)
                            ? colors.onPrimary
                            : colors.onSurface,
                      ),
                      onPressed: () => setState(() {
                        if (!selection.remove(day)) selection.add(day);
                      }),
                      child: Text(shortWeekdays[day - 1]),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _preview(BuildContext context, List<ReadingSession> sessions) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Vorschau', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '${sessions.length} ${sessions.length == 1 ? 'Lesetag' : 'Lesetage'} · bis ${planDate(plan.dateAt(sessions.last.day))}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final entry in sessions.take(3))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Text(planDate(plan.dateAt(entry.day))),
                    Text(
                      span(entry.first, entry.last),
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
