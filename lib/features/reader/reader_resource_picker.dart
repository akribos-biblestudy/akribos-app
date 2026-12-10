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
    this.offlineIds,
  });

  final List<Json> initial;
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

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .75,
    child: ListView(
      children: [
        const ListTile(title: Text('Werk auswählen')),
        if (_rows.isEmpty)
          const ListTile(title: Text('Keine Werke verfügbar.')),
        for (final group in _resourceGroups.entries)
          if (_rows.any((row) => row['kind'] == group.key)) ...[
            ListTile(
              dense: true,
              title: Semantics(header: true, child: Text(group.value)),
            ),
            for (final row in _rows.where((row) => row['kind'] == group.key))
              _workTile(row),
          ],
      ],
    ),
  );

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
