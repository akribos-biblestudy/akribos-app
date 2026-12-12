import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'browser.dart' if (dart.library.js_interop) 'browser_web.dart';
import 'books.dart';
import 'plan_model.dart';

String dateLabel(DateTime d) => '${d.day}.${d.month}.${d.year}';

class Plans extends StatefulWidget {
  const Plans({super.key, required this.variant, required this.imported});
  final int variant;
  final Plan? imported;
  @override
  State<Plans> createState() => _PlansState();
}

class _PlansState extends State<Plans> {
  late Plan plan = widget.imported?.copy() ?? Plan.preset(0);
  final active = <Plan>[];
  int step = 0;
  late bool editingTemplate = widget.imported != null;
  bool archive = false;
  final scroll = ScrollController();
  void change(void Function() update) => setState(update);
  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(Plans old) {
    super.didUpdateWidget(old);
    if (widget.variant != old.variant) {
      step = 0;
      editingTemplate = false;
      archive = false;
      top();
    }
  }

  Widget title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 12, top: 8),
    child: Text(t, style: Theme.of(context).textTheme.titleLarge),
  );
  Widget select<T>(
    String name,
    T value,
    List<T> items,
    String Function(T) describe,
    void Function(T) apply,
  ) => DropdownButtonFormField<T>(
    key: ValueKey((name, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: name),
    items: [
      for (final v in items)
        DropdownMenuItem(
          value: v,
          child: Text(describe(v), overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) change(() => apply(v));
    },
  );
  Widget range(bool end) {
    final at = end ? plan.to : plan.from, book = chapters[at].book;
    void assign(int index) {
      if (end) {
        plan.to = index;
        if (plan.from > index) plan.from = index;
      } else {
        plan.from = index;
        if (plan.to < index) plan.to = index;
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: select(
              end ? 'Bis Buch' : 'Von Buch',
              book,
              [for (var i = 0; i < bookData.length; i++) i],
              (v) => bookData[v].$1,
              (v) => assign(firstOf(v) + (end ? bookData[v].$3.length - 1 : 0)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: select(
              end ? 'Endkapitel' : 'Startkapitel',
              chapters[at].chapter,
              [for (var i = 1; i <= bookData[book].$3.length; i++) i],
              (v) => '$v',
              (v) => assign(firstOf(book) + v - 1),
            ),
          ),
        ],
      ),
    );
  }

  Widget name() => TextFormField(
    key: ObjectKey(plan),
    initialValue: plan.name,
    maxLength: 80,
    decoration: const InputDecoration(labelText: 'Name des Plans'),
    onChanged: (v) => change(() => plan.name = v),
  );
  Widget timing() => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: TextFormField(
              key: ValueKey(('duration', identityHashCode(plan))),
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
                helperText: null,
              ),
              onChanged: (v) =>
                  change(() => plan.amount = int.tryParse(v) ?? 0),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: select(
              'Einheit',
              plan.unit,
              ['Tage', 'Wochen', 'Monate', 'Jahre'],
              (v) => v,
              (v) => plan.unit = v,
            ),
          ),
        ],
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Beginnt am'),
        subtitle: Text(dateLabel(plan.start)),
        trailing: const Icon(Icons.calendar_today_outlined),
        onTap: () async {
          final now = DateTime.now();
          final d = await showDatePicker(
            context: context,
            initialDate: plan.start,
            firstDate: DateTime(now.year - 50),
            lastDate: DateTime(now.year + 100),
          );
          if (mounted && d != null) {
            change(() => plan.start = d);
          }
        },
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Nach Kapitellänge verteilen'),
        subtitle: const Text(
          'Die Verszahl bestimmt das Tagespensum. Kapitel bleiben ganz.',
        ),
        value: plan.weighted,
        onChanged: (v) => change(() => plan.weighted = v),
      ),
    ],
  );
  bool get valid =>
      plan.name.trim().isNotEmpty && plan.amount >= 1 && plan.amount <= 366;
  Widget schedule(Plan p, {bool interactive = false}) {
    if (p.amount < 1 || p.amount > 366) {
      return const Text('Eine Dauer zwischen 1 und 366 eingeben.');
    }
    final sessions = p.sessions();
    Widget row(int i) {
      final s = sessions[i],
          date = DateTime(p.start.year, p.start.month, p.start.day + s.day);
      final words = '${dateLabel(date)}  ·  ${span(s.first, s.last)}';
      final count = chapters
          .sublist(s.first, s.last + 1)
          .fold(0, (v, c) => v + c.verses);
      return interactive
          ? CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: p.done.contains(i),
              onChanged: (v) =>
                  change(() => v == true ? p.done.add(i) : p.done.remove(i)),
              title: Text(words),
            )
          : ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.menu_book_outlined),
              title: Text(words),
              subtitle: Text('$count Verse'),
            );
    }

    Widget all(BuildContext c) => Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: StatefulBuilder(
        builder: (c, redraw) => ListView.builder(
          itemCount: sessions.length,
          itemBuilder: (c, i) {
            if (!interactive) return row(i);
            final s = sessions[i];
            return CheckboxListTile(
              value: p.done.contains(i),
              title: Text(span(s.first, s.last)),
              subtitle: Text(
                dateLabel(
                  DateTime(p.start.year, p.start.month, p.start.day + s.day),
                ),
              ),
              onChanged: (v) {
                change(() => v == true ? p.done.add(i) : p.done.remove(i));
                redraw(() {});
              },
            );
          },
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title(
          interactive
              ? 'Fortschritt ${p.done.length} / ${sessions.length}'
              : '${sessions.length} Leseeinheiten',
        ),
        Text('${span(p.from, p.to)} · ${p.days} Kalendertage'),
        if (sessions.length < p.days)
          Text(
            '${p.days - sessions.length} lesefreie Tage sind im Zeitraum verteilt.',
          ),
        for (var i = 0; i < sessions.length && i < 3; i++) row(i),
        if (sessions.length > 3)
          OutlinedButton(
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: all)),
            child: const Text('Alle Termine ansehen'),
          ),
      ],
    );
  }

  Future<void> share(Plan p) async {
    final isWeb = {'http', 'https'}.contains(Uri.base.scheme);
    final uri = p.share(isWeb ? Uri.base : Uri.parse('akribos-probe://plan'));
    var copyFailed = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) => AlertDialog(
          title: const Text('Planvorlage teilen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Wer die Vorlage öffnet, startet mit eigenem Fortschritt und eigener Erinnerung.',
                ),
                const SizedBox(height: 12),
                SelectableText(uri.toString()),
                if (copyFailed)
                  Semantics(
                    liveRegion: true,
                    child: const Text(
                      'Bitte den Vorlagenlink markieren und kopieren.',
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Schließen'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  if (useBrowserCopy) {
                    if (!copyInBrowser(uri.toString())) {
                      throw PlatformException(code: 'clipboard_unavailable');
                    }
                  } else {
                    await Clipboard.setData(
                      ClipboardData(text: uri.toString()),
                    );
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                } on PlatformException {
                  if (ctx.mounted) redraw(() => copyFailed = true);
                }
              },
              child: const Text('Kopieren'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> importPlan() async {
    String value = '';
    String? error;
    final result = await showDialog<Plan>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) => AlertDialog(
          title: const Text('Geteilten Plan übernehmen'),
          content: TextField(
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Vorlagenlink',
              errorText: error,
            ),
            onChanged: (v) => value = v,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed: () {
                final uri = Uri.tryParse(value.trim());
                final imported = uri == null ? null : Plan.imported(uri);
                if (imported != null) {
                  Navigator.pop(ctx, imported);
                } else {
                  redraw(() => error = 'Dieser Vorlagenlink ist ungültig.');
                }
              },
              child: const Text('Übernehmen'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) {
      change(() {
        active.add(result);
        archive = true;
      });
      top();
    }
  }

  Widget startButton() => FilledButton.icon(
    onPressed: !valid
        ? null
        : () {
            change(() {
              active.add(plan.copy());
              archive = true;
            });
            top();
          },
    icon: const Icon(Icons.add_task),
    label: const Text('Plan starten'),
  );
  Widget editor() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [name(), range(false), range(true), timing()],
  );
  Widget template(int i) {
    final item = Plan.preset(i);
    return Card(
      child: ListTile(
        leading: Icon(
          [Icons.menu_book, Icons.groups_outlined, Icons.auto_stories][i],
        ),
        title: Text(item.name),
        subtitle: Text(
          '${span(item.from, item.to)} · ${item.amount} ${item.unit}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          change(() {
            plan = item;
            editingTemplate = true;
          });
          top();
        },
      ),
    );
  }

  Widget catalog() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      title('Womit möchtest du beginnen?'),
      for (var i = 0; i < 3; i++) template(i),
      OutlinedButton.icon(
        onPressed: importPlan,
        icon: const Icon(Icons.link),
        label: const Text('Geteilten Plan übernehmen'),
      ),
    ],
  );
  Widget library() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      title('Meine Lesepläne'),
      for (final p in active)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                if (p.paused)
                  Text('Pausiert · ${p.done.length} Einheiten gelesen')
                else
                  schedule(p, interactive: true),
                Wrap(
                  children: [
                    TextButton.icon(
                      icon: Icon(p.paused ? Icons.play_arrow : Icons.pause),
                      onPressed: () => change(() => p.paused = !p.paused),
                      label: Text(p.paused ? 'Fortsetzen' : 'Pausieren'),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () => share(p),
                      label: const Text('Vorlage teilen'),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.notifications_none),
                      onPressed: p.paused
                          ? null
                          : () async {
                              if (p.reminder != null) {
                                change(() => p.reminder = null);
                                return;
                              }
                              final t = await showTimePicker(
                                context: context,
                                initialTime: const TimeOfDay(
                                  hour: 8,
                                  minute: 0,
                                ),
                              );
                              if (mounted && t != null) {
                                change(() => p.reminder = t.format(context));
                              }
                            },
                      label: Text(
                        p.reminder == null
                            ? 'Erinnerung testen'
                            : '${p.reminder} · ausschalten',
                      ),
                    ),
                  ],
                ),
                if (p.reminder != null && !p.paused)
                  const Text(
                    'Erinnerung simuliert · keine Zustellung in der Vorschau.',
                  ),
              ],
            ),
          ),
        ),
      if (active.isEmpty) const Text('Starte oder übernimm einen Plan.'),
      OutlinedButton.icon(
        onPressed: importPlan,
        icon: const Icon(Icons.link),
        label: const Text('Vorlagenlink einfügen'),
      ),
      FilledButton(
        onPressed: () {
          change(() {
            archive = false;
            editingTemplate = false;
            step = 0;
            plan = Plan.preset(0);
          });
          top();
        },
        child: const Text('Weiteren Plan erstellen'),
      ),
    ],
  );
  Widget wizard() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LinearProgressIndicator(value: (step + 1) / 3),
      title(
        ['1 · Lesebereich', '2 · Zeitraum und Pensum', '3 · Plan prüfen'][step],
      ),
      if (step == 0) ...[name(), range(false), range(true)],
      if (step == 1) timing(),
      if (step == 2) ...[Text(plan.name), schedule(plan), startButton()],
      Wrap(
        spacing: 8,
        children: [
          if (step > 0)
            OutlinedButton(
              onPressed: () {
                change(() => step--);
                top();
              },
              child: const Text('Zurück'),
            ),
          if (step < 2)
            FilledButton(
              onPressed: valid
                  ? () {
                      change(() => step++);
                      top();
                    }
                  : null,
              child: const Text('Weiter'),
            ),
        ],
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: scroll,
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    archive ? 'Lesepläne' : 'Plan erstellen',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                if (!archive)
                  TextButton(
                    onPressed: () {
                      change(() => archive = true);
                      top();
                    },
                    child: Text('Meine Pläne (${active.length})'),
                  ),
              ],
            ),
            const Divider(),
            if (archive)
              library()
            else if (widget.variant == 0)
              wizard()
            else if (widget.variant == 2 && !editingTemplate)
              catalog()
            else
              LayoutBuilder(
                builder: (context, box) {
                  final settings = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.variant == 2)
                        TextButton(
                          onPressed: () =>
                              change(() => editingTemplate = false),
                          child: const Text('Vorlagen anzeigen'),
                        ),
                      title(
                        widget.variant == 2
                            ? 'Vorlage anpassen'
                            : 'Planwerkstatt',
                      ),
                      editor(),
                    ],
                  );
                  final preview = Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [schedule(plan), startButton()],
                      ),
                    ),
                  );
                  return box.maxWidth >= 680
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: settings),
                            const SizedBox(width: 24),
                            Expanded(child: preview),
                          ],
                        )
                      : Column(children: [settings, preview]);
                },
              ),
          ],
        ),
      ),
    ),
  );
}
