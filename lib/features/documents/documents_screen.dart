import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/api_client.dart';
import '../../widgets/common.dart';
import '../../widgets/remote_page.dart';
import 'document_editor.dart';
import 'document_widgets.dart';
import '../reader/books.dart';

const notesLibraryPath = '/notes?kind=note';

/// Removed mobile tools must never reach their API pages or the document editor.
/// Keep the note kind explicit for compatibility with older mixed libraries.
String mobileDocumentPath(String path) {
  final uri = Uri.parse(path);
  if (uri.path == '/notes/import' || uri.path.startsWith('/notes/import/')) {
    return notesLibraryPath;
  }
  if (uri.path == '/sermons/templates' ||
      uri.path.startsWith('/sermons/templates/')) {
    return '/sermons';
  }
  if (uri.path == '/notes') {
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'kind': 'note'})
        .toString();
  }
  return path;
}

class DocumentsScreen extends StatelessWidget {
  const DocumentsScreen({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) {
    final effectivePath = mobileDocumentPath(path);
    final uri = Uri.parse(effectivePath);
    final pathname = uri.path;
    if (pathname.startsWith('/notes/published/')) {
      return RemotePage(
        path: effectivePath,
        builder: (context, data, reload) {
          final publication = asMap(data['publication']);
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              FeatureHeading(
                asString(publication['title']),
                subtitle: asString(publication['authorName']),
              ),
              if (asString(publication['excerpt']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(asString(publication['excerpt'])),
                ),
              HtmlContent(html: asString(publication['bodyHtml'])),
              if (publication['tags'] is List &&
                  (publication['tags'] as List).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 24),
                  child: ExpansionTile(
                    leading: const Icon(Icons.label_outline),
                    title: const Text('Tags'),
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final tag in publication['tags'] as List)
                            Chip(
                              label: Text(
                                tag is Map
                                    ? asString(tag['path'])
                                    : asString(tag),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );
    }
    if (pathname.startsWith('/notes/')) {
      return DocumentEditor(path: effectivePath);
    }
    final chapter = AppScope.of(context).notesChapter;
    final params = uri.queryParameters;
    // The API expects an explicit passage. MAX_PASSAGE_VERSE covers the whole
    // chapter across translations. Keep this bound out of navigation and forms.
    final requestPath =
        pathname == '/notes' &&
            chapter.isNotEmpty &&
            params['passage'] == chapter
        ? uri
              .replace(
                queryParameters: {...params, 'passage': '$chapter,1-999'},
              )
              .toString()
        : effectivePath;
    return RemotePage(
      path: requestPath,
      builder: (context, data, reload) {
        return _Library(
          path: effectivePath,
          data: data,
          reload: reload,
          sermons: pathname == '/sermons',
        );
      },
    );
  }
}

class _Library extends StatelessWidget {
  const _Library({
    required this.path,
    required this.data,
    required this.reload,
    required this.sermons,
  });
  final String path;
  final Json data;
  final Future<void> Function() reload;
  final bool sermons;

  Future<void> _create(BuildContext context) async {
    final fields = await editFeatureFields(
      context,
      sermons ? 'Neue Ausarbeitung' : 'Neue Notiz',
      [
        const FeatureField('title', 'Titel', required: true),
        FeatureField(
          'passage',
          'Bibelstelle (optional)',
          value:
              Uri.parse(path).queryParameters['reference'] ??
              Uri.parse(path).queryParameters['passage'] ??
              '',
        ),
        if (sermons) ...[
          const FeatureField(
            'format',
            'Format',
            value: 'sermon',
            options: sermonFormats,
          ),
          const FeatureField('date', 'Geplanter Termin (JJJJ-MM-TT)'),
          const FeatureField('series', 'Serie (optional)'),
        ],
      ],
      submit: 'Anlegen',
    );
    if (fields == null || !context.mounted) return;
    await runAction(context, sermons ? '/sermons' : '/notes', 'create', {
      ...fields,
      'kind': sermons ? 'sermon' : 'note',
      'returnTo': path,
      if (Uri.parse(path).queryParameters['bible'] case final String bible)
        'resourceId': bible,
    }, reload: reload);
  }

  bool _chapterActive(AppScope scope, String? passage) =>
      scope.setNotesChapterEnabled != null &&
      scope.notesChapterEnabled &&
      scope.notesChapter.isNotEmpty &&
      passage == scope.notesChapter;

  Future<void> _filter(BuildContext context) async {
    final scope = AppScope.of(context);
    final filters = asMap(data['filters']);
    final passage = Uri.parse(path).queryParameters['passage'];
    final chapterActive = _chapterActive(scope, passage);
    final setChapter = scope.setNotesChapterEnabled;
    const chapterToggle = 'currentChapter';
    final fields = await editFeatureFields(
      context,
      'Bibliothek filtern',
      [
        FeatureField('q', 'Suchtext', value: asString(filters['q'])),
        if (sermons) ...[
          FeatureField(
            'status',
            'Vorbereitungsschritt',
            value: asString(filters['status']),
            options: itemOptions(
              asMap(data['board'])['columns'],
              label: 'name',
              empty: 'Alle Schritte',
            ),
          ),
          FeatureField(
            'format',
            'Format',
            value: asString(filters['format']),
            options: {'': 'Alle Formate', ...sermonFormats},
          ),
          FeatureField('series', 'Serie', value: asString(filters['series'])),
        ] else ...[
          FeatureField(
            'tag',
            'Tag / Untertag',
            value: asString(filters['tag']),
          ),
          FeatureField(
            'passage',
            'Bibelstelle',
            value: chapterActive ? '' : passage ?? asString(filters['passage']),
          ),
          FeatureField(
            'book',
            'Bibelbuch',
            value: asString(filters['book']),
            options: {
              '': 'Alle Bücher',
              for (final book in bibleBooks) '${book.id}': book.name,
            },
          ),
          FeatureField(
            'resource',
            'Bibel für Stellenfilter',
            value: asString(filters['resourceId']),
            options: {
              '': 'Alle Bibeln',
              'canonical': 'Ohne Übersetzungsbindung',
              ...itemOptions(data['bibles'], label: 'tabTitle'),
            },
          ),
        ],
        FeatureField('year', 'Jahr', value: asString(filters['year'])),
      ],
      submit: 'Anwenden',
      toggle: !sermons && setChapter != null && scope.notesChapter.isNotEmpty
          ? (
              name: chapterToggle,
              label: 'Aktuelles Kapitel',
              subtitle: _passageCaption(scope.notesChapter),
              value: chapterActive,
              hides: const {'passage', 'book', 'resource'},
            )
          : null,
    );
    if (fields == null || !context.mounted) return;
    final currentChapter = fields.remove(chapterToggle);
    final params = <String, String>{
      if (!sermons) 'kind': 'note',
      for (final entry in fields.entries)
        if (asString(entry.value).isNotEmpty) entry.key: asString(entry.value),
      if (filters['deleted'] == true) 'deleted': '1',
    };
    if (setChapter != null &&
        currentChapter is bool &&
        currentChapter != scope.notesChapterEnabled) {
      await setChapter(currentChapter, filters: params);
      return;
    }
    await scope.open(
      Uri(
        path: sermons ? '/sermons' : '/notes',
        queryParameters: params.isEmpty ? null : params,
      ).toString(),
    );
  }

  Widget _documentCard(
    BuildContext context,
    Json document, {
    bool deleted = false,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: deleted
            ? null
            : () => AppScope.of(context).open(
                '/notes/${document['id']}?returnTo=${Uri.encodeComponent(path)}',
              ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    sermons || document['kind'] == 'sermon'
                        ? Icons.edit_note_rounded
                        : Icons.description_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      asString(document['title']),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  _documentActions(context, document, deleted: deleted),
                ],
              ),
              if (asString(document['plainText']).isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  asString(document['plainText']),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 12),
              Text(
                sermons
                    ? [
                        sermonFormats[document['sermonFormat']] ??
                            'Ausarbeitung',
                        shortDate(document['sermonDate']),
                        asString(document['sermonSeries']),
                      ].where((part) => part.isNotEmpty).join(' · ')
                    : shortDate(document['updatedAt']),
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _documentActions(
    BuildContext context,
    Json document, {
    required bool deleted,
  }) {
    final columns = asMaps(asMap(data['board'])['columns']);
    return PopupMenuButton<String>(
      tooltip: 'Dokumentaktionen',
      onSelected: (action) async {
        if (action.startsWith('move:')) {
          await runAction(context, '/sermons', 'move', {
            'id': document['id'],
            'revision': document['revision'],
            'status': action.substring(5),
          }, reload: reload);
        } else {
          if (action == 'softDelete' &&
              !await _confirm(context, 'In den Papierkorb verschieben?')) {
            return;
          }
          if (!context.mounted) return;
          await runAction(context, '/notes', action, {
            'id': document['id'],
            'revision': document['revision'],
          }, reload: reload);
        }
      },
      itemBuilder: (_) => [
        if (sermons)
          for (final column in columns)
            PopupMenuItem(
              value: 'move:${column['id']}',
              child: Text('Verschieben: ${column['name']}'),
            ),
        PopupMenuItem(
          value: deleted ? 'restore' : 'softDelete',
          child: Text(deleted ? 'Wiederherstellen' : 'In den Papierkorb'),
        ),
      ],
    );
  }

  String _passageCaption(String passage) {
    for (final book in bibleBooks) {
      final match = RegExp('^${RegExp.escape(book.abbreviation)}(?=[0-9])')
          .firstMatch(passage);
      if (match != null) {
        return '${book.id == 19 ? 'Psalm' : book.name} ${passage.substring(match.end)}';
      }
    }
    return passage;
  }

  Widget _noteRow(
    BuildContext context,
    Json document, {
    required bool deleted,
  }) {
    final theme = Theme.of(context);
    final excerpt = asString(document['plainText']).trim();
    final date = shortDate(document['updatedAt']);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 2),
      minVerticalPadding: 8,
      onTap: deleted
          ? null
          : () => AppScope.of(context).open(
              '/notes/${document['id']}?returnTo=${Uri.encodeComponent(path)}',
            ),
      title: Text(
        asString(document['title']),
        style: theme.textTheme.titleSmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: excerpt.isEmpty && date.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (excerpt.isNotEmpty)
                  Text(excerpt, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (date.isNotEmpty)
                  Text(date, style: theme.textTheme.labelSmall),
              ],
            ),
      trailing: _documentActions(context, document, deleted: deleted),
    );
  }

  Widget _libraryHeader(
    BuildContext context, {
    required bool hasFilters,
    bool deleted = false,
    String? resetPath,
  }) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    Widget tab(String label, String target, {required bool selected}) {
      final color = selected
          ? theme.colorScheme.primary
          : theme.colorScheme.onSurfaceVariant;
      return Semantics(
        selected: selected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? color : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: color,
              disabledForegroundColor: color,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: selected ? null : () => scope.open(target),
            child: Text(label),
          ),
        ),
      );
    }

    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          tab('Notizen', notesLibraryPath, selected: !sermons),
          tab('Ausarbeitungen', '/sermons', selected: sermons),
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!deleted)
          IconButton(
            tooltip: sermons ? 'Neue Ausarbeitung' : 'Neue Notiz',
            onPressed: () => _create(context),
            icon: const Icon(Icons.add),
          ),
        IconButton(
          tooltip: 'Filtern',
          onPressed: () => _filter(context),
          color: hasFilters ? theme.colorScheme.primary : null,
          icon: const Icon(Icons.tune),
        ),
        PopupMenuButton<String>(
          tooltip: 'Weitere Optionen',
          onSelected: scope.open,
          itemBuilder: (_) => [
            if (resetPath != null)
              PopupMenuItem(
                value: resetPath,
                child: const Text('Filter zurücksetzen'),
              ),
            PopupMenuItem(
              value: deleted ? notesLibraryPath : '/notes?kind=note&deleted=1',
              child: Text(deleted ? 'Zur Bibliothek' : 'Papierkorb'),
            ),
          ],
        ),
      ],
    );
    if (deleted) {
      return Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text('Papierkorb', style: theme.textTheme.titleLarge),
            ),
          ),
          actions,
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final tabsWidth = MediaQuery.textScalerOf(context).scale(184);
        if (constraints.maxWidth >= tabsWidth + 3 * 48) {
          return Row(
            children: [
              Expanded(child: tabs),
              actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tabs,
            Align(alignment: Alignment.centerRight, child: actions),
          ],
        );
      },
    );
  }

  Widget _notes(BuildContext context) {
    final scope = AppScope.of(context);
    final theme = Theme.of(context);
    final documents = asMaps(data['documents']);
    final deleted = asMap(data['filters'])['deleted'] == true;
    final pagination = asMap(data['pagination']);
    final params = Uri.parse(path).queryParameters;
    final passage = params['passage'] ?? '';
    final setChapter = scope.setNotesChapterEnabled;
    final chapterActive = _chapterActive(scope, passage);
    final otherFilters = params.entries.any(
      (entry) =>
          const {
            'q',
            'tag',
            'passage',
            'book',
            'resource',
            'year',
          }.contains(entry.key) &&
          entry.value.isNotEmpty &&
          !(entry.key == 'passage' && chapterActive),
    );
    final hasFilters = chapterActive || otherFilters;
    final canPage = asInt(pagination['pageCount']) > 1;
    final resetPath = deleted ? '/notes?kind=note&deleted=1' : notesLibraryPath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _libraryHeader(
            context,
            deleted: deleted,
            hasFilters: hasFilters,
            resetPath: otherFilters ? resetPath : null,
          ),
          if (hasFilters)
            Wrap(
              spacing: 6,
              children: [
                if (chapterActive)
                  InputChip(
                    key: const ValueKey('notes-current-chapter'),
                    label: Text(_passageCaption(passage)),
                    tooltip: 'Aktuelles Kapitel',
                    deleteButtonTooltipMessage: 'Kapitelbeschränkung aufheben',
                    onDeleted: () => setChapter?.call(false),
                    visualDensity: VisualDensity.compact,
                  ),
                if (otherFilters)
                  ActionChip(
                    label: Text(
                      chapterActive || passage.isEmpty
                          ? 'Filter aktiv'
                          : _passageCaption(passage),
                    ),
                    onPressed: () => _filter(context),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          if (data['filterError'] != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Ein Filter war ungültig. Bitte prüfe die Filterauswahl.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: reload,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                itemCount: documents.isEmpty
                    ? 1
                    : documents.length + (canPage ? 1 : 0),
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (documents.isEmpty) {
                    final title = passage.isNotEmpty && !deleted
                        ? 'Keine Notizen zu ${_passageCaption(passage)}'
                        : hasFilters
                        ? 'Keine passenden Notizen'
                        : deleted
                        ? 'Der Papierkorb ist leer'
                        : 'Noch keine Notizen';
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          if (chapterActive && !otherFilters && !deleted)
                            TextButton(
                              onPressed: () => setChapter?.call(false),
                              child: const Text('Alle Notizen anzeigen'),
                            )
                          else if (otherFilters)
                            TextButton(
                              onPressed: () => scope.open(resetPath),
                              child: const Text('Filter zurücksetzen'),
                            ),
                        ],
                      ),
                    );
                  }
                  return index == documents.length
                      ? _pagination(context, pagination)
                      : _noteRow(context, documents[index], deleted: deleted);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!sermons) return _notes(context);
    final documents = asMaps(data['sermons']);
    final columns = asMaps(asMap(data['board'])['columns']);
    final hasFilters = Uri.parse(path).queryParameters.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _libraryHeader(context, hasFilters: hasFilters),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 16,
                ),
                children: [
                  if (hasFilters)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => AppScope.of(context).open('/sermons'),
                        icon: const Icon(Icons.filter_alt_off_outlined),
                        label: const Text('Filter zurücksetzen'),
                      ),
                    ),
                  if (data['filterError'] != null)
                    const Text(
                      'Ein Filter war ungültig. Bitte prüfe die Filterauswahl.',
                    ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      Widget boardColumn(Json column) => SizedBox(
                        width: constraints.maxWidth >= 720
                            ? 300
                            : constraints.maxWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              asString(column['name']),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            for (final document in documents.where(
                              (item) => item['sermonStatus'] == column['id'],
                            ))
                              _documentCard(context, document),
                            const SizedBox(height: 16),
                          ],
                        ),
                      );
                      return constraints.maxWidth >= 720
                          ? SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final column in columns)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 16),
                                      child: boardColumn(column),
                                    ),
                                ],
                              ),
                            )
                          : Column(children: columns.map(boardColumn).toList());
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pagination(BuildContext context, Json pagination) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton(
        tooltip: 'Vorherige Seite',
        onPressed: asInt(pagination['page']) > 1
            ? () => _page(context, asInt(pagination['page']) - 1)
            : null,
        icon: const Icon(Icons.chevron_left),
      ),
      Text('${pagination['page']} / ${pagination['pageCount']}'),
      IconButton(
        tooltip: 'Nächste Seite',
        onPressed: asInt(pagination['page']) < asInt(pagination['pageCount'])
            ? () => _page(context, asInt(pagination['page']) + 1)
            : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );

  void _page(BuildContext context, int page) {
    final uri = Uri.parse(path);
    AppScope.of(context).open(
      uri
          .replace(queryParameters: {...uri.queryParameters, 'page': '$page'})
          .toString(),
    );
  }
}

Future<bool> _confirm(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bestätigen'),
          ),
        ],
      ),
    ) ??
    false;
