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
  });

  final String reference;
  final List<Json> styles, marks;
  final String? activeStyleId;
  final bool signedIn;
  final void Function(String)? onChoose;
  final void Function()? onLogin, onCollections, onNote, onShare, onDismiss;
}
