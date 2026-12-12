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
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(15, 5, 5, 1),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 14,
                                bottom: 10,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight:
                                      MediaQuery.sizeOf(context).height * .2,
                                ),
                                child: SingleChildScrollView(
                                  primary: false,
                                  child: Semantics(
                                    header: true,
                                    child: Text(
                                      selection.reference,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            color: tokens.accent,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (selection.wordRange &&
                              selection.activeStyleId != null)
                            IconButton(
                              tooltip: 'Markierung entfernen',
                              onPressed: selection.onChoose == null
                                  ? null
                                  : () => selection.onChoose!(
                                      selection.activeStyleId!,
                                    ),
                              icon: const Icon(Icons.delete_outline, size: 20),
                            ),
                          IconButton(
                            tooltip: 'Auswahl aufheben',
                            onPressed: selection.onDismiss,
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: tokens.line),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: ReaderHighlightPalette(
                        key: const ValueKey('reader-highlight-palette'),
                        selection: selection,
                      ),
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
