import 'package:flutter/material.dart';

import '../../core/api_client.dart';

const _resourceGroups = {
  'bible': 'Bibeln',
  'commentary': 'Kommentare',
  'lexicon': 'Lexika',
  'xrefs': 'Querverweise',
};

List<Json> readerCatalogMetadata(Object? rows) => [
  for (final row in asMaps(rows))
    if (row['id'] is String && _resourceGroups.containsKey(row['kind']))
      {
        for (final field in [
          'id',
          'kind',
          'name',
          'selectionTitle',
          'selectionSubtitle',
          'language',
        ])
          if (row[field] is String) field: row[field],
      },
];

class ReaderResourcePicker extends StatefulWidget {
  const ReaderResourcePicker({
    super.key,
    required this.initial,
    this.refresh,
    this.initialKind,
    this.offlineIds,
  });

  final List<Json> initial;
  final String? initialKind;
  final Future<List<Json>> Function()? refresh;
  final Set<String>? offlineIds;

  @override
  State<ReaderResourcePicker> createState() => _ReaderResourcePickerState();
}

class _ReaderResourcePickerState extends State<ReaderResourcePicker> {
  late List<Json> _rows = widget.initial;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final refresh = widget.refresh;
    if (refresh == null) return;
    try {
      final rows = await refresh();
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      // Keep using the last verified list during a connection failure.
    }
  }

  late final _kinds = _resourceGroups.keys.toList(growable: false);
  late final int _initialIndex = _kinds.indexOf(
    _resourceGroups.containsKey(widget.initialKind)
        ? widget.initialKind!
        : _kinds.firstWhere(
            (kind) => widget.initial.any((row) => row['kind'] == kind),
            orElse: () => _kinds.first,
          ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .75,
    child: DefaultTabController(
      length: _kinds.length,
      initialIndex: _initialIndex,
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Semantics(
              header: true,
              child: Text(
                'Werk auswählen',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            tabs: [for (final kind in _kinds) Tab(text: _resourceGroups[kind])],
          ),
          Expanded(
            child: TabBarView(
              children: [for (final kind in _kinds) _works(kind)],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _works(String kind) {
    final rows = _rows.where((row) => row['kind'] == kind).toList();
    return ListView.builder(
      key: PageStorageKey('work-category-$kind'),
      itemCount: rows.isEmpty ? 1 : rows.length,
      itemBuilder: (_, index) => rows.isEmpty
          ? const ListTile(title: Text('Keine Werke verfügbar.'))
          : _workTile(rows[index]),
    );
  }

  Widget _workTile(Json row) {
    final available = widget.offlineIds?.contains(row['id']) ?? true;
    final subtitle = available
        ? asString(row['selectionSubtitle'], asString(row['language']))
        : 'Nicht heruntergeladen';
    return ListTile(
      title: Text(asString(row['selectionTitle'], asString(row['name']))),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      enabled: available,
      onTap: available ? () => Navigator.pop(context, row) : null,
    );
  }
}
