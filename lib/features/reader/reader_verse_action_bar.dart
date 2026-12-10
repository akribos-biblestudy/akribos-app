import 'package:flutter/material.dart';

import '../../theme/akribos_theme.dart';
import 'reader_highlight_palette.dart';
import 'reader_verse_selection.dart';

class ReaderVerseActionBar extends StatelessWidget {
  const ReaderVerseActionBar({super.key, required this.selection});

  final ReaderVerseSelection selection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AkribosThemeTokens.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Material(
              color: tokens.surfaceRaised,
              elevation: tokens.eInk ? 0 : 3,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: tokens.line,
                  width: tokens.eInk ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                container: true,
                label: 'Versmenü',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(left: 10, right: 3),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 94),
                            child: Text(
                              selection.reference,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: tokens.accent,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        Expanded(
                          child: ReaderHighlightPalette(
                            key: const ValueKey('reader-highlight-palette'),
                            selection: selection,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Auswahl aufheben',
                          onPressed: selection.onDismiss,
                          icon: const Icon(Icons.close, size: 20),
                        ),
                      ],
                    ),
                    Divider(height: 1, color: tokens.line),
                    Row(
                      children: [
                        if (selection.signedIn)
                          _action(
                            'Sammlungen',
                            'Auswahl zu Sammlungen',
                            Icons.playlist_add,
                            selection.onCollections,
                          ),
                        _action(
                          'Notiz',
                          'Notiz zur Auswahl',
                          Icons.note_add_outlined,
                          selection.onNote,
                        ),
                        _action(
                          'Teilen',
                          'Auswahl teilen',
                          Icons.share_outlined,
                          selection.onShare,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(
    String label,
    String tooltip,
    IconData icon,
    VoidCallback? callback,
  ) => Expanded(
    child: Tooltip(
      message: tooltip,
      child: TextButton(
        onPressed: callback,
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
