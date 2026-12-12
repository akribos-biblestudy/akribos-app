import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show GlobalKey;

import '../../core/json.dart';
import 'reader_companion.dart';
import 'reader_verse_selection.dart';

/// Exact resource currently displayed by the native Reader, independent of the
/// saved workspace's other tiles and translations.
@immutable
class ReaderSearchResource {
  const ReaderSearchResource({
    required this.id,
    required this.title,
    required this.kind,
    this.direction = 'ltr',
  });
  final String id, title, kind, direction;

  @override
  bool operator ==(Object other) =>
      other is ReaderSearchResource &&
      id == other.id &&
      title == other.title &&
      kind == other.kind &&
      direction == other.direction;
  @override
  int get hashCode => Object.hash(id, title, kind, direction);
}

/// Shell commands stay attached to the current Reader instance, including when
/// the shell temporarily keeps that Reader offstage.
class ReaderController extends ChangeNotifier {
  Object? _owner;
  Future<void> Function()? _showTabs;
  Future<bool> Function()? _flush;
  Future<void> Function(Json)? _openReadingPlan;
  bool get canOpenReadingPlan => _openReadingPlan != null;
  Future<void> openReadingPlan(Json reference) async =>
      _openReadingPlan?.call(reference);
  Future<bool> Function(bool)? _setVersePerLine;
  Future<bool> Function(ReaderCompanion)? _setCompanion;
  ReaderCompanion _companion = const ReaderCompanion();
  ReaderCompanion get companion => _companion;
  bool get canSetCompanion => _setCompanion != null;
  Future<bool> setCompanion(ReaderCompanion value) async =>
      await _setCompanion?.call(value) ?? false;
  bool _versePerLine = false;
  bool get versePerLine => _versePerLine;
  bool get canSetTextPresentation => _setVersePerLine != null;
  Future<bool> setVersePerLine(bool value) async =>
      await _setVersePerLine?.call(value) ?? false;
  int _tabCount = 0;
  String _activeTitle = '';
  ReaderSearchResource? _activeResource;
  bool _disposed = false;
  final readingLocationOrigin = GlobalKey();
  final readingLocationInFlight = ValueNotifier(false);
  Json _reference = {};
  final _readingLocation = ValueNotifier<({String title, Json reference})>((
    title: '',
    reference: const {},
  ));
  Json get reference => Map.unmodifiable(_reference);
  ValueListenable<({String title, Json reference})> get readingLocation =>
      _readingLocation;

  void updateReference(Json value) {
    if (mapEquals(_reference, value)) return;
    _reference = Map.of(value);
    _publishReadingLocation();
  }

  void _publishReadingLocation() {
    // The Reader also updates the title during build. Publish to the shell
    // after that frame's synchronous build work, without rebuilding navigation.
    scheduleMicrotask(() {
      if (_disposed) return;
      final current = _readingLocation.value;
      if (current.title != _activeTitle ||
          !mapEquals(current.reference, _reference)) {
        _readingLocation.value = (title: _activeTitle, reference: reference);
      }
    });
  }

  final _verseSelection = ValueNotifier<ReaderVerseSelection?>(null);
  ValueListenable<ReaderVerseSelection?> get verseSelection => _verseSelection;

  void updateVerseSelection(Object owner, ReaderVerseSelection? selection) {
    scheduleMicrotask(() {
      if (!_disposed && identical(_owner, owner)) {
        _verseSelection.value = selection;
      }
    });
  }

  int get tabCount => _tabCount;
  String get activeTitle => _activeTitle;
  ReaderSearchResource? get activeResource => _activeResource;
  Future<void> showTabs() async => _showTabs?.call();
  Future<bool> flush() async => await _flush?.call() ?? true;

  void attach(
    Object owner, {
    required Future<void> Function() showTabs,
    required Future<bool> Function() flush,
    Future<void> Function(Json)? openReadingPlan,
    Future<bool> Function(bool)? setVersePerLine,
    Future<bool> Function(ReaderCompanion)? setCompanion,
  }) {
    _owner = owner;
    _showTabs = showTabs;
    _flush = flush;
    _openReadingPlan = openReadingPlan;
    _setVersePerLine = setVersePerLine;
    _setCompanion = setCompanion;
  }

  void detach(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    scheduleMicrotask(() {
      if (!_disposed && _owner == null) _verseSelection.value = null;
    });
    _showTabs = null;
    _flush = null;
    _openReadingPlan = null;
    _setVersePerLine = null;
    _setCompanion = null;
    update(tabCount: 0, activeTitle: '');
  }

  void update({
    required int tabCount,
    required String activeTitle,
    ReaderSearchResource? activeResource,
    Json reference = const {},
    bool versePerLine = false,
    ReaderCompanion companion = const ReaderCompanion(),
  }) {
    updateReference(reference);
    if (_tabCount == tabCount &&
        _activeTitle == activeTitle &&
        _activeResource == activeResource &&
        _versePerLine == versePerLine &&
        _companion == companion) {
      return;
    }
    _versePerLine = versePerLine;
    _companion = companion;
    _activeResource = activeResource;
    _tabCount = tabCount;
    if (_activeTitle != activeTitle) {
      _activeTitle = activeTitle;
      _publishReadingLocation();
    }
    scheduleMicrotask(() {
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _readingLocation.dispose();
    _verseSelection.dispose();
    readingLocationInFlight.dispose();
    super.dispose();
  }
}
