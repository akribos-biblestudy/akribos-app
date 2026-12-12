import 'package:flutter/material.dart';

import '../../core/json.dart';
import '../../theme/akribos_theme.dart';
import 'reader_bottom_sheet.dart';

/// The reader owns the verse selection and applies the returned collection command.
Future<String?> showReaderCollectionSheet(
  BuildContext context, {
  required String reference,
  required List<Json> lists,
  required Set<String> selectedLists,
  required bool multiple,
}) {
  final theme = Theme.of(context);
  final eInk = AkribosThemeTokens.of(context).eInk;
  return showReaderBottomSheet<String>(
    context: context,
    constraints: const BoxConstraints(maxWidth: 840, maxHeight: 560),
    backgroundColor: theme.colorScheme.surfaceContainerLow,
    barrierColor: Colors.black.withValues(
      alpha: theme.brightness == Brightness.dark ? .68 : .50,
    ),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      side: BorderSide(
        color: eInk
            ? Colors.black
            : theme.colorScheme.onSurface.withValues(alpha: .45),
        width: eInk ? 2 : 1.5,
      ),
    ),
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Tooltip(
                      message: reference,
                      child: Text(
                        'Sammlungen · $reference',
                        style: theme.textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Sammlungen schließen',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: lists.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(
                      multiple
                          ? 'Neue Sammlung mit diesen Versen'
                          : 'Neue Sammlung mit diesem Vers',
                    ),
                    onTap: () => Navigator.pop(context, 'newList'),
                  );
                }
                final list = lists[index - 1];
                final id = asString(list['id']);
                final included = selectedLists.contains(id);
                return ListTile(
                  leading: Icon(
                    included ? Icons.playlist_add_check : Icons.playlist_add,
                  ),
                  title: Text(asString(list['title'])),
                  subtitle: Text(switch ((included, multiple)) {
                    (true, true) =>
                      'Alle Verse enthalten · Tippen zum Entfernen',
                    (true, false) => 'Vers enthalten · Tippen zum Entfernen',
                    (false, true) => 'Fehlende Verse hinzufügen',
                    (false, false) => 'Vers hinzufügen',
                  }),
                  onTap: () => Navigator.pop(context, 'list:$id'),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
