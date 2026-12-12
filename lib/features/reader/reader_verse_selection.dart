import '../../core/json.dart';

/// Reader-owned state and actions for the bottom verse menu.
class ReaderVerseSelection {
  const ReaderVerseSelection({
    required this.reference,
    required this.styles,
    required this.marks,
    required this.activeStyleId,
    required this.signedIn,
    this.onChoose,
    this.onLogin,
    this.onCollections,
    this.onNote,
    this.onShare,
    this.onDismiss,
    this.wordRange = false,
  });

  final String reference;
  final List<Json> styles, marks;
  final String? activeStyleId;
  final bool signedIn;
  // Translation-local marks remain editable as word ranges even when they
  // cover every word and their title no longer needs the excerpt suffix.
  final bool wordRange;
  final void Function(String)? onChoose;
  final void Function()? onLogin, onCollections, onNote, onShare, onDismiss;
}
