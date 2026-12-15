import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent, ScrollDirection;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/app_scope.dart';
import '../../widgets/app_update_notice.dart';
import '../../widgets/common.dart';
import '../search/search_screen.dart';
import 'books.dart';
import 'passage_picker.dart';
import 'reader_bottom_sheet.dart';
import 'reader_dialogs.dart';
import 'reader_controller.dart';
import 'reader_lexicon_sheet.dart';
import 'reader_group_badge.dart';
import 'reader_verse_action_bar.dart';
import 'reader_verse_selection.dart';
import 'reader_word_selection.dart';
import 'reader_tab_card.dart';
import 'reader_collection_sheet.dart';
import 'reader_state.dart';
import 'verse_text.dart';
import 'reader_local_store.dart';
import 'reader_metadata_cache.dart';
import 'reader_resource_picker.dart';
import 'reader_companion.dart';
import 'reader_notes_companion.dart';
import 'reader_tab_grid.dart';
import 'reading_scroll.dart';
import 'reading_location_label.dart';

class _SelectedVerse {
  _SelectedVerse(this.reference, this.chapter, this.cell);
  final Json reference, chapter, cell;
  int get number => asInt(reference['verse']);
  int get lastVerse => asInt(reference['verseEnd'], number);
  late final int lastWord =
      verseRuns(cell['segments'] as List? ?? const [])
          .where((run) => run.wordIndex != null)
          .lastOrNull
          ?.wordIndex ??
      0;

  bool directlyBefore(_SelectedVerse next) {
    final ref = next.reference;
    if (reference['book'] == ref['book'] &&
        reference['chapter'] == ref['chapter']) {
      return lastVerse + 1 == next.number;
    }
    final navigation = asMap(asMap(chapter['navigation'])['next']);
    if (navigation['book'] != ref['book'] ||
        navigation['chapter'] != ref['chapter'] ||
        next.number != 1) {
      return false;
    }
    final rows = asMaps(asMap(chapter['chapter'])['rows']);
    return rows.isNotEmpty &&
        asInt(asMap((rows.last['cells'] as List?)?.firstOrNull)['verse']) ==
            number;
  }

  // The highlight API cannot span chapters. Save only the two clipped ends
  // as translation-specific marks, and keep complete rows as ordinary verses.
  ReaderWordRange? clippedEnd(ReaderWordRange? words) {
    if (words == null || !words.spansChapters) return null;
    final start = words.sameChapter(reference) && words.first.verse == number
        ? words.first.index
        : 0;
    final end = words.endsIn(reference) && words.last.verse == number
        ? words.last.index
        : lastWord;
    return start == 0 && end == lastWord
        ? null
        : ReaderWordRange.between(reference, start, reference, end);
  }
}

// A mark's priority depends on the number of words across its full range,
// even when only one of its verses is in the current paragraph.
int _markedWordCount(ReaderWordRange range, Iterable<_SelectedVerse> rows) {
  var count = range.last.index - range.first.index + 1;
  if (range.first.verse == range.last.verse) return count;
  for (final row in rows) {
    if (row.number >= range.first.verse && row.number < range.last.verse) {
      count += row.lastWord + 1;
    }
  }
  return count;
}

typedef _HighlightBand = ({Json item, int start, int end});

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.path,
    this.controller,
    this.active = true,
    this.focusedReading = false,
    this.onReadingFocusChanged,
    this.readingPlanStrip,
    this.localStore,
  });
  final String path;
  final ReaderController? controller;
  final bool active, focusedReading;
  final Widget? readingPlanStrip;
  final ValueChanged<bool>? onReadingFocusChanged;
  final ReaderLocalStore? localStore;
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  AppApi? _api;
  ReaderLocalStore? _store;
  Json? _data;
  Object? _error;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final api = AppScope.of(context).api;
    final id = asString(asMap(api.bootstrap['user'])['id']);
    final store =
        widget.localStore ??
        ReaderLocalStore(origin: api.origin, userId: id.isEmpty ? null : id);
    if (_api != api || _store?.scopeKey != store.scopeKey) {
      _api = api;
      _store = store;
      _load();
    }
  }

  @override
  void didUpdateWidget(ReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.localStore != widget.localStore) {
      if (widget.localStore != null) _store = widget.localStore;
      _load();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final api = _api!, store = _store!;
    setState(() {
      _data = null;
      _error = null;
    });
    try {
      final saved = await store.read();
      var destination = localReaderStartPath(widget.path, saved, api.bootstrap);
      for (var redirects = 0; redirects < 6; redirects++) {
        if (!mounted || generation != _generation) return;
        try {
          final data = await api.page(
            readerActionPath(
              destination,
              {},
              readerState: Uri.parse(destination).query,
            ),
          );
          if (!mounted || generation != _generation) return;
          if (data.containsKey('user') && !store.acceptsUser(data['user'])) {
            await AppScope.of(context).authenticationChanged();
            throw const ApiException(
              'Die Anmeldung hat sich geändert. Bitte öffne die Leseansicht erneut.',
            );
          }
          if (asMap(data['workspace']).isEmpty) {
            throw const ApiException(
              'Die Leseansicht konnte nicht geladen werden.',
            );
          }
          final workspace = asMap(data['workspace']);
          workspace['layoutSizes'] = asMap(saved?['layoutSizes']);
          data['readerWorkspaceDetached'] = true;
          data['versePerLine'] = saved?['versePerLine'] == true;
          data['companion'] = ReaderCompanion.fromJson(saved?['companion'])
              .toJson();
          await store.write(
            readerPath(workspace, asString(data['readerState'])),
            layoutSizes: asMap(workspace['layoutSizes']),
            versePerLine: data['versePerLine'] == true,
            companion: ReaderCompanion.fromJson(data['companion']),
          );
          if (mounted && generation == _generation) {
            setState(() => _data = data);
            if (data['readerResources'] is List) {
              unawaited(
                ReaderMetadataCache(api.origin, store.userId).write(
                  'catalog',
                  readerCatalogMetadata(data['readerResources']),
                ),
              );
            }
          }
          return;
        } on AppRedirect catch (redirect) {
          final uri = Uri.parse(redirect.location);
          if (uri.path.startsWith('/search') ||
              uri.path.startsWith('/login') ||
              RegExp(r'^/[GH]\d+$').hasMatch(uri.path)) {
            if (mounted && generation == _generation) {
              await AppScope.of(context).open(redirect.location);
            }
            return;
          }
          destination = localReaderStartPath(redirect.location, {
            'path': destination,
          }, api.bootstrap);
        }
      }
      throw const ApiException(
        'Die Reader-Adresse konnte nicht aufgelöst werden.',
      );
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$_error', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Erneut versuchen'),
              ),
            ],
          ),
        ),
      );
    }
    if (_data == null) return const Center(child: CircularProgressIndicator());
    return _ReaderView(
      key: ValueKey(_store!.scopeKey),
      data: _data!,
      store: _store!,
      controller: widget.controller,
      active: widget.active,
      focusedReading: widget.focusedReading,
      onReadingFocusChanged: widget.onReadingFocusChanged,
      readingPlanStrip: widget.readingPlanStrip,
    );
  }
}

class _ReaderView extends StatefulWidget {
  const _ReaderView({
    super.key,
    required this.data,
    required this.store,
    required this.controller,
    required this.active,
    required this.focusedReading,
    this.onReadingFocusChanged,
    this.readingPlanStrip,
  });
  final Json data;
  final ReaderLocalStore store;
  final ReaderController? controller;
  final bool active, focusedReading;
  final Widget? readingPlanStrip;
  final ValueChanged<bool>? onReadingFocusChanged;
  @override
  State<_ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends State<_ReaderView> with WidgetsBindingObserver {
  late Json _data, _workspace, _searches;
  late String _filterState;
  AppScope? _scope;
  Timer? _timer;
  Timer? _highlightPoll;
  int _highlightGeneration = 0;
  Future<bool>? _saving;
  final _panes = <String, GlobalKey<_ChapterPaneState>>{};
  // Keep the live label independent of the chapter viewport and storage.
  final _referenceRevision = ValueNotifier(0);
  final _chapterCaches = <String, _ChapterCache>{};
  final _columnsByTab = <String, Json>{};
  final _lexiconTabs = <String, Json>{};
  final _displayedTabs = <String, String>{};
  final _deferredPositions = <String, Json>{};
  final _activations = <Json>[];
  final _pageControllers = <String, PageController>{};
  final _selectedVerses = <String, _SelectedVerse>{};
  ReaderWordRange? _wordRange;
  String? _selectionTab;
  Future<bool>? _switching;
  bool _activationInFlight = false;
  bool _discardPending = false;
  Json? _failedActivation;
  bool _busy = false, _dirty = false;
  int _revision = 0;
  final _warmedNavigation = <String>{};
  String? _saveError;
  String? _mobileTile;
  bool _versePerLine = false;
  ReaderCompanion _companion = const ReaderCompanion();
  final _companionPane = GlobalKey<ReaderNotesCompanionState>();
  void _adopt([Json? incoming]) {
    _data = asMap(jsonDecode(jsonEncode(incoming ?? widget.data)));
    if (_data.containsKey('versePerLine')) {
      _versePerLine = _data['versePerLine'] == true;
    }
    if (_data.containsKey('companion')) {
      _companion = ReaderCompanion.fromJson(_data['companion']);
    }
    _data['readerWorkspaceDetached'] = true;
    _workspace = asMap(_data['workspace']);
    _searches = asMap(_data['searchQueries']);
    _filterState = asString(_data['readerState']);
    _mobileTile = asString(_workspace['focusedTileId']);
    final tiles = asMaps(_workspace['tiles']);
    if (!tiles.any(
      (tile) => tile['id'] == _mobileTile && asMaps(tile['tabs']).isNotEmpty,
    )) {
      final firstReadable = tiles
          .where((tile) => asMaps(tile['tabs']).isNotEmpty)
          .firstOrNull;
      if (firstReadable != null) _mobileTile = asString(firstReadable['id']);
    }
    for (final column in asMaps(_data['columns'])) {
      final tile = asMaps(
        _workspace['tiles'],
      ).firstWhere((tile) => tile['id'] == column['tileId'], orElse: () => {});
      final tab = activeTab(tile);
      _columnsByTab['${tab['id']}:${tab['resourceId']}'] = column;
    }
    _dirty = false;
  }

  @override
  void initState() {
    super.initState();
    _adopt();
    WidgetsBinding.instance.addObserver(this);
    _scheduleHighlightPoll();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = AppScope.of(context);
    _scope!.setNavigationGuard(this, widget.active ? _flush : null);
    _bindController();
  }

  @override
  void didUpdateWidget(_ReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _adopt();
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach(this);
      _bindController();
    }
    if (oldWidget.active != widget.active) {
      if (!widget.active) {
        _selectedVerses.clear();
        _wordRange = null;
        _selectionTab = null;
      }
      _scope?.setNavigationGuard(this, widget.active ? _flush : null);
      _scheduleHighlightPoll();
      if (widget.active) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_refreshHighlights());
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _referenceRevision.dispose();
    _timer?.cancel();
    _highlightPoll?.cancel();
    _scope?.setNavigationGuard(this, null);
    widget.controller?.detach(this);
    for (final controller in _pageControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _scheduleHighlightPoll();
    if (!widget.active) return;
    if (state == AppLifecycleState.inactive) {
      unawaited(_flush());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_refreshHighlights());
    }
  }

  void _scheduleHighlightPoll() {
    _highlightGeneration++;
    _highlightPoll?.cancel();
    _highlightPoll = null;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!widget.active ||
        _data['user'] == null ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    _highlightPoll = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_refreshHighlights()),
    );
  }

  Future<void> _refreshHighlights() async {
    if (_highlightPoll == null || _busy) return;
    final tile = asMaps(_workspace['tiles'])
        .firstWhere((item) => item['id'] == _mobileTile, orElse: () => {});
    final tab = _shownTab(tile);
    final pane = _panes[asString(tab['id'])]?.currentState;
    if (pane == null || pane.widget.resource['kind'] != 'bible') return;
    final api = _scope!.api;
    final identity = api.offlineIdentityGeneration;
    final generation = _highlightGeneration;
    await pane.refreshHighlights(
      pollGeneration: generation,
      canApply: () =>
          mounted &&
          !_busy &&
          generation == _highlightGeneration &&
          identity == api.offlineIdentityGeneration,
      onChanged: () {
        if (_selectionTab != null) setState(() {});
      },
    );
  }

  @override
  void didChangeMetrics() {
    // Window metrics arrive before relayout, while the old glyph positions and
    // transforms can still be read. Finish a pending scroll capture now.
    for (final pane in _panes.values) {
      pane.currentState?.capturePosition();
    }
  }

  String get _state => encodeReaderState(_workspace, _searches, _filterState);
  void _bindController() {
    widget.controller?.attach(
      this,
      showTabs: _showTabs,
      flush: _flush,
      openReadingPlan: (reference) async {
        final tiles = asMaps(_workspace['tiles']);
        final tile =
            tiles.where((tile) => tile['id'] == _mobileTile).firstOrNull ??
            tiles.firstOrNull;
        final tab = tile == null ? null : _shownTab(tile);
        final bible = asMaps(_data['readerResources']).any(
          (resource) =>
              resource['id'] == tab?['resourceId'] &&
              resource['kind'] == 'bible',
        );
        if (bible && tile != null && tab != null) {
          await _mutate('setTabReference', {
            'tileId': tile['id'],
            'tabId': tab['id'],
            'reference': referenceLabel(reference),
          });
        } else {
          await _mutate('openBibleReference', {
            'reference': referenceLabel(reference),
          });
        }
      },
      setVersePerLine: _setVersePerLine,
      setCompanion: _setCompanion,
    );
  }

  Future<bool> _setCompanion(ReaderCompanion value) async {
    if (_companion == value) return _flush();
    if (!await _flush() || !mounted) return false;
    setState(() {
      _companion = value;
      _dirty = true;
      _revision++;
    });
    return _save();
  }

  Future<bool> _setVersePerLine(bool value) async {
    if (_versePerLine == value) return _flush();
    if (!await _flush() || !mounted) return false;
    setState(() {
      _versePerLine = value;
      _dirty = true;
      _revision++;
    });
    return _save();
  }

  Future<bool> _flush() async {
    if (_discardPending) return true;
    // Navigation can interrupt a drag before its ScrollEndNotification arrives.
    // Commit the currently visible page before the guard allows leaving.
    _activateVisiblePage(onlyWhileScrolling: true);
    if (_switching != null && !await _switching!) return false;
    if (_failedActivation != null) return false;
    final saved = await _flushPositions();
    final tile = asMaps(_workspace['tiles'])
        .firstWhere((item) => item['id'] == _mobileTile, orElse: () => {});
    widget.controller?.updateReference(asMap(_shownTab(tile)['reference']));
    return saved;
  }

  Future<bool> _flushPositions() {
    for (final pane in _panes.values) {
      pane.currentState?.capturePosition();
    }
    _timer?.cancel();
    if (_saving != null) return _saving!;
    final task = _save();
    _saving = task;
    task.whenComplete(() => _saving = null);
    return task;
  }

  Future<bool> _save() async {
    if (!_dirty) return true;
    try {
      while (_dirty && mounted) {
        final revision = _revision;
        await widget.store.write(
          readerPath(_workspace, _state),
          layoutSizes: asMap(_workspace['layoutSizes']),
          versePerLine: _versePerLine,
          companion: _companion,
        );
        if (revision == _revision) _dirty = false;
      }
      if (mounted && _saveError != null) setState(() => _saveError = null);
      return true;
    } catch (error) {
      if (mounted) {
        setState(
          () => _saveError =
              'Die Tabs konnten auf diesem Gerät nicht gespeichert werden: $error',
        );
      }
      return false;
    }
  }

  void _position(Json tile, Json tab, Json reference) {
    final currentTile = asMaps(_workspace['tiles'])
        .firstWhere((item) => item['id'] == tile['id'], orElse: () => {});
    if (currentTile.isEmpty) return;
    if (_activationInFlight || activeTab(currentTile)['id'] != tab['id']) {
      _deferredPositions[asString(tab['id'])] = reference;
      return;
    }
    if (_busy) return;
    final previous = asMap(activeTab(currentTile)['reference']);
    if (jsonEncode(previous) == jsonEncode(reference)) {
      return;
    }
    updateReadingPosition(
      _workspace,
      asString(tile['id']),
      asString(tab['id']),
      reference,
    );
    _referenceRevision.value++;
    widget.controller?.updateReference(reference);
    _companionPane.currentState?.follow(reference);
    _dirty = true;
    _revision++;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 700), _saveWhenPagesIdle);
    if (previous['book'] != reference['book'] ||
        previous['chapter'] != reference['chapter']) {
      unawaited(_refreshHighlights());
    }
    if (tab['linkSet'] != null) {
      for (final otherTile in asMaps(_workspace['tiles'])) {
        final other = activeTab(otherTile);
        if (other['id'] != tab['id'] && other['linkSet'] == tab['linkSet']) {
          _panes[asString(other['id'])]?.currentState?.align(reference);
        }
      }
    }
  }

  void _saveWhenPagesIdle() {
    if (!mounted) return;
    if (_pageControllers.values.any(
      (controller) =>
          controller.hasClients &&
          controller.position.isScrollingNotifier.value,
    )) {
      // A vertical position timer may expire during the next horizontal drag.
      // Only explicit navigation may interrupt that gesture to flush state.
      _timer = Timer(const Duration(milliseconds: 200), _saveWhenPagesIdle);
      return;
    }
    unawaited(_flush());
  }

  Future<void> _mutate(
    String action,
    Json fields, {
    ReaderWordRange? words,
  }) async {
    if (_busy ||
        !await _flush() ||
        !mounted ||
        _busy ||
        words != null && words != _wordRange) {
      return;
    }
    _highlightGeneration++;
    setState(() => _busy = true);
    try {
      final path = readerPath(_workspace, _state);
      final response = await _scope!.api.action(
        readerActionPath(path, _data, readerState: _state),
        action,
        fields,
      );
      if (!mounted) return;
      if (response.isRedirect) {
        await _scope!.open(response.location!);
      } else if (!response.isSuccess) {
        throw ApiException(response.message);
      } else if (response.data['readerState'] != null) {
        await _reloadView(
          '${response.data['path'] ?? Uri.parse(path).path}?${response.data['readerState']}',
          mobileTile: response.data['tileId'] as String?,
        );
      } else {
        if (words != null) {
          setState(() {
            _selectedVerses.clear();
            _wordRange = null;
            _selectionTab = null;
          });
        }
        await _reloadView(readerPath(_workspace, _state));
        if (mounted && words != null) {
          final tab = _shownTab(
            asMaps(
              _workspace['tiles'],
            ).firstWhere((tile) => tile['id'] == _mobileTile, orElse: () => {}),
          );
          final key = '${tab['id']}:${tab['resourceId']}';
          final initial = asMap(_columnsByTab[key]?['initialChapter']);
          if (!words.sameChapter(asMap(initial['reference'])) &&
              tab['resourceId'] == fields['resourceId']) {
            await _panes[tab['id']]?.currentState?.refreshMarkChapters({
              (words.book, words.chapter),
            });
          }
        }
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Json _shownTab(Json tile) => asMaps(tile['tabs']).firstWhere(
    (tab) =>
        tab['id'] ==
        (_displayedTabs[asString(tile['id'])] ?? tile['activeTabId']),
    orElse: () => activeTab(tile),
  );

  Json _studyTab(Json tab) {
    final key = asString(tab['id']);
    final study = <String, dynamic>{
      'resourceId': tab['resourceId'],
      'lookup': tab['lookup'],
      'studyContext': tab['studyContext'],
    };
    if (jsonEncode(_lexiconTabs[key]) != jsonEncode(study)) {
      _lexiconTabs[key] = study;
    }
    return _lexiconTabs[key]!;
  }

  void _activateTab(String tileId, String tabId) {
    if (_busy) return;
    final tile = asMaps(_workspace['tiles'])
        .firstWhere((item) => item['id'] == tileId);
    if (_shownTab(tile)['id'] == tabId &&
        _mobileTile == tileId &&
        _failedActivation == null) {
      return;
    }
    // Capture the departing viewport before replacing it. Saving remains serial.
    for (final pane in _panes.values) {
      pane.currentState?.capturePosition();
    }
    setState(() {
      _selectedVerses.clear();
      _wordRange = null;
      _selectionTab = null;
      _displayedTabs[tileId] = tabId;
      _mobileTile = tileId;
      _failedActivation = null;
      _saveError = null;
    });
    // A burst of swipes only needs the most recent unsent choice in each tile.
    _activations.removeWhere((item) => item['tileId'] == tileId);
    _activations.add({'tileId': tileId, 'tabId': tabId});
    if (_switching == null) {
      final task = _commitActivations();
      _switching = task;
      task.whenComplete(() {
        _switching = null;
      });
    }
  }

  String _verseKey(Json reference) =>
      '${reference['book']}:${reference['chapter']}:${reference['verse']}:${reference['verseEnd'] ?? ''}';

  void _toggleVerse(Json tab, Json chapter, Json cell, Json reference) {
    if (_busy) return;
    final tabKey = '${tab['id']}:${tab['resourceId']}';
    final key = _verseKey(reference);
    final verse = _SelectedVerse(reference, chapter, cell);
    final sameTab = _selectionTab == tabKey;
    final removing = sameTab && _selectedVerses.containsKey(key);
    if (sameTab) {
      final rows = _orderedSelection;
      final allowed = removing
          ? _selectedVerses[key] == rows.first ||
                _selectedVerses[key] == rows.last
          : rows.last.directlyBefore(verse) || verse.directlyBefore(rows.first);
      if (_isExcerpt || !allowed) {
        _dismissSelection();
        return;
      }
    }
    setState(() {
      if (!sameTab) _selectedVerses.clear();
      _wordRange = null;
      if (removing) {
        _selectedVerses.remove(key);
      } else {
        _selectedVerses[key] = verse;
      }
      _selectionTab = _selectedVerses.isEmpty ? null : tabKey;
    });
  }

  // An explicitly reopened word mark can cover complete verses. Keep its
  // original coordinates for editing, but allow ordinary adjacent verse taps.
  bool get _isExcerpt {
    final words = _wordRange;
    return words != null &&
        (words.first.index != 0 ||
            words.last.index != _orderedSelection.last.lastWord);
  }

  ReaderWordRange? get _visibleRange {
    if (_wordRange != null || _selectedVerses.isEmpty) return _wordRange;
    final rows = _orderedSelection;
    return ReaderWordRange.between(
      rows.first.reference,
      0,
      rows.last.reference,
      rows.last.lastWord,
    );
  }

  List<_SelectedVerse> get _orderedSelection {
    final verses = _selectedVerses.values.toList();
    verses.sort((a, b) {
      for (final key in ['book', 'chapter', 'verse']) {
        final difference = asInt(a.reference[key])
            .compareTo(asInt(b.reference[key]));
        if (difference != 0) return difference;
      }
      return 0;
    });
    return verses;
  }

  Iterable<({ReaderWordRange range, String style})> _wordMarks(
    String tabKey,
    String resource,
    ReaderWordRange words,
  ) sync* {
    final chapter = _chapterCaches[tabKey]?.chapters
        .where((c) => words.sameChapter(asMap(c['reference'])))
        .firstOrNull;
    if (chapter == null) return;
    for (final mark in asMaps(chapter['highlights'])) {
      final range = ReaderWordRange.fromMark(words.reference, mark, resource);
      if (range != null) yield (range: range, style: asString(mark['styleId']));
    }
  }

  void _dismissSelection() {
    if (_busy || _selectionTab == null) return;
    setState(() {
      _selectedVerses.clear();
      _wordRange = null;
      _selectionTab = null;
    });
  }

  String get _selectionTitle {
    final label = verseSelectionLabel(
      _selectedVerses.values.map((v) => v.reference),
    );
    return _isExcerpt ? '$label (Auszug)' : label;
  }

  // Prefer the narrowest mark under this display word. Count actual words,
  // since an excerpt across two verses can be shorter than one in a single row.
  ReaderWordRange? _savedMarkAt(Json tab, ReaderWordRange point) {
    final resource = asString(tab['resourceId']);
    final key = '${tab['id']}:$resource';
    ReaderWordRange? closest;
    int? fewest;
    for (final mark in _wordMarks(key, resource, point)) {
      final range = mark.range;
      if (!range.contains(point.first)) continue;
      final rows = _rowsForRange(key, range);
      if (rows == null) continue;
      final count = _markedWordCount(range, rows);
      if (fewest == null || count < fewest) {
        closest = range;
        fewest = count;
      }
    }
    // A repeat hold on an already open mark should isolate the touched word.
    if (_selectionTab == key && _wordRange?.sameBounds(closest) == true) {
      return null;
    }
    return closest;
  }

  List<_SelectedVerse>? _rowsForRange(String key, ReaderWordRange words) {
    final verses = <_SelectedVerse>[];
    for (final chapter in _chapterCaches[key]?.chapters ?? const <Json>[]) {
      final location = asMap(chapter['reference']);
      if (!words.includesChapter(location)) continue;
      for (final row in asMaps(asMap(chapter['chapter'])['rows'])) {
        final cell = asMap((row['cells'] as List?)?.firstOrNull);
        final ref = <String, dynamic>{
          'book': location['book'],
          'chapter': location['chapter'],
          'verse': cell['verse'],
          if (cell['verseEnd'] != null) 'verseEnd': cell['verseEnd'],
        };
        if (!words.includesVerse(ref)) continue;
        final verse = _SelectedVerse(ref, chapter, cell);
        if (verses.isNotEmpty && !verses.last.directlyBefore(verse)) {
          return null;
        }
        verses.add(verse);
      }
    }
    if (verses.isEmpty ||
        !words.sameChapter(verses.first.reference) ||
        !words.endsIn(verses.last.reference) ||
        verses.first.number != words.first.verse ||
        verses.last.number != words.last.verse ||
        words.first.index < 0 ||
        words.first.index > verses.first.lastWord ||
        words.last.index < 0 ||
        words.last.index > verses.last.lastWord) {
      return null;
    }
    return verses;
  }

  // The range describes the text to highlight/share. The selected rows provide
  // the actual source verses for adding to collections and attaching notes.
  void _selectWords(
    Json tab,
    ReaderWordRange words, {
    required bool reopening,
  }) {
    if (_busy || !widget.active) return;
    final key = '${tab['id']}:${tab['resourceId']}';
    final verses = _rowsForRange(key, words);
    if (verses == null) return;
    final allWords =
        !reopening &&
        words.first.index == 0 &&
        words.last.index == verses.last.lastWord;
    setState(() {
      _selectedVerses.clear();
      for (final verse in verses) {
        _selectedVerses[_verseKey(verse.reference)] = verse;
      }
      _selectionTab = key;
      _wordRange = allWords ? null : words;
    });
  }

  void _finishRows(Iterable<String> completed) {
    for (final key in completed) {
      _selectedVerses.remove(key);
    }
    if (_selectedVerses.isEmpty) {
      _wordRange = null;
      _selectionTab = null;
    } else if (_wordRange case final words?) {
      // Multi-step operations stop at the first error. Retain the unconfirmed
      // suffix for retry, including the original word boundary on its last row.
      final rows = _orderedSelection;
      final first = rows.first;
      if (!words.sameChapter(first.reference) ||
          first.number != words.first.verse) {
        _wordRange = words.last.index == rows.last.lastWord
            ? null
            : ReaderWordRange.between(
                first.reference,
                0,
                rows.last.reference,
                words.last.index,
              );
      }
    }
  }

  ReaderVerseSelection? _selectionFor(Json tab) {
    final tabKey = '${tab['id']}:${tab['resourceId']}';
    if (!widget.active || _selectionTab != tabKey || _selectedVerses.isEmpty) {
      return null;
    }
    (Object?, Object?) chapterKey(Json reference) =>
        (reference['book'], reference['chapter']);
    final initial = asMap(_columnsByTab[tabKey]?['initialChapter']);
    final chapters = {
      for (final chapter in _chapterCaches[tabKey]?.chapters ?? const <Json>[])
        chapterKey(asMap(chapter['reference'])): chapter,
      if (initial.isNotEmpty) chapterKey(asMap(initial['reference'])): initial,
    };
    final marks = <(Object?, Object?, Object?, bool), Json>{};
    final words = _wordRange;
    final resource = asString(tab['resourceId']);
    final wholeStyles = <Set<String>>[];
    for (final verse in _selectedVerses.values) {
      final reference = verse.reference;
      final chapter = chapters[chapterKey(reference)] ?? verse.chapter;
      final start = asInt(reference['verse']);
      final end = asInt(reference['verseEnd'], start);
      final styles = <String>{};
      wholeStyles.add(styles);
      final clipped = verse.clippedEnd(words);
      if (clipped != null) {
        for (final mark in _wordMarks(tabKey, resource, clipped)) {
          if (mark.range.sameBounds(clipped)) {
            styles.add(mark.style);
          }
        }
        continue;
      }
      for (final mark in asMaps(chapter['highlights'])) {
        final source = mark['resourceId'];
        final first = asInt(mark['verse']);
        final last = asInt(mark['endVerse'], first);
        if (last < start ||
            first > (source == null ? end : start) ||
            (source != null && source != tab['resourceId'])) {
          continue;
        }
        marks[(mark['styleId'], mark['name'], mark['color'], source != null)] =
            mark;
        if (source == null && first <= start) {
          styles.add(asString(mark['styleId']));
        }
      }
    }
    final firstStyle = wholeStyles.first.singleOrNull;
    final activeStyle = words != null && !words.spansChapters
        ? _wordMarks(
            tabKey,
            resource,
            words,
          ).where((m) => m.range.sameBounds(words)).firstOrNull?.style
        : firstStyle != null &&
              wholeStyles.every((styles) => styles.singleOrNull == firstStyle)
        ? firstStyle
        : null;
    final signedIn = _data['user'] != null;
    return ReaderVerseSelection(
      reference: _selectionTitle,
      wordRange: words != null,
      styles: asMaps(_data['highlightStyles']),
      marks: words == null ? marks.values.toList() : const [],
      activeStyleId: activeStyle,
      signedIn: signedIn,
      onChoose: _busy || !signedIn
          ? null
          : words != null && !words.spansChapters
          ? (id) => _mutate(
              activeStyle == id ? 'removeHighlight' : 'setHighlight',
              {
                'reference': referenceLabel(words.reference),
                ...words.fields(resource),
                if (activeStyle != id) 'styleId': id,
              },
              words: words,
            )
          : (id) => _applySelection(
              _orderedSelection,
              id == activeStyle ? 'removeHighlight' : 'highlight:$id',
              null,
              const {},
              words: words,
              resource: resource,
            ),
      onLogin: _busy || signedIn ? null : () => _scope!.open('/login'),
      onCollections: _busy || !signedIn ? null : _selectionLists,
      onNote: _busy ? null : () => _selectionNote(tab),
      onShare: _busy ? null : _shareSelection,
      onDismiss: _busy ? null : _dismissSelection,
    );
  }

  Future<void> _selectionNote(Json tab) async {
    if (_data['user'] == null) {
      await _scope!.open('/login');
      return;
    }
    final verses = _orderedSelection;
    final title = await _ask('Neue Notiz zur Auswahl', hint: 'Titel der Notiz');
    if (title == null ||
        title.trim().isEmpty ||
        !mounted ||
        !await _flush() ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    final completed = <String>[];
    String? documentId;
    Object? failure;
    try {
      final resource = asString(tab['resourceId']);
      final created = await _scope!.api.action('/notes', 'create', {
        'kind': 'note',
        'title': title.trim(),
        'readerSidecar': '1',
        'passage': referenceLabel(verses.first.reference),
        'resourceId': resource,
      });
      if (!created.isSuccess) {
        throw ApiException(
          created.isRedirect
              ? 'Die Anmeldung ist erforderlich.'
              : created.message,
        );
      }
      final id = asString(created.data['documentId']);
      if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
        throw const ApiException(
          'Die Notiz wurde angelegt, ihre Kennung fehlt aber. Bitte prüfe die Notizbibliothek.',
        );
      }
      documentId = id;
      completed.add(_verseKey(verses.first.reference));
      final path = '/notes/$id';
      if (verses.length > 1) {
        final document = asMap((await _scope!.api.page(path))['document']);
        var revision = document['revision'];
        if (revision is! int || revision < 0) {
          throw const ApiException(
            'Die aktuelle Notizrevision konnte nicht gelesen werden.',
          );
        }
        for (final verse in verses.skip(1)) {
          final response = await _scope!.api.action(path, 'addPassage', {
            'passage': referenceLabel(verse.reference),
            'resourceId': resource,
            'revision': revision,
          });
          if (!response.isSuccess) {
            throw ApiException(
              response.isRedirect
                  ? 'Die Anmeldung ist erforderlich.'
                  : response.message,
            );
          }
          completed.add(_verseKey(verse.reference));
          final nextRevision = response.data['revision'];
          if (nextRevision is! int || nextRevision <= revision) {
            throw const ApiException(
              'Die neue Notizrevision fehlt in der Antwort.',
            );
          }
          revision = nextRevision;
        }
      }
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    setState(() {
      _finishRows(completed);
      _busy = false;
    });
    final destination = documentId == null
        ? null
        : '/notes/$documentId?returnTo=%2F';
    if (failure != null) {
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Notiz nicht vollständig verknüpft'),
          content: Text(
            '${completed.length} von ${verses.length} Stellen bestätigt. Die übrigen bleiben ausgewählt. '
            '${destination == null ? 'Prüfe die Notizbibliothek auf eine eventuell bereits angelegte Notiz.' : 'Öffne die angelegte Notiz und ergänze die übrigen Stellen dort.'} '
            'Prüfe das Ergebnis der letzten Anfrage, bevor du sie erneut ausführst. $failure',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Schließen'),
            ),
            if (destination != null)
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Notiz öffnen'),
              ),
          ],
        ),
      );
      if (open != true || !mounted) return;
    }
    if (destination != null && mounted) await _scope!.open(destination);
  }

  Future<void> _shareSelection() async {
    final items = _orderedSelection;
    final words = _isExcerpt ? _wordRange : null;
    final text = words == null || words.spansChapters
        ? items
              .map((item) {
                final clipped = item.clippedEnd(words);
                if (clipped != null) {
                  return clipped.shareText(
                    [item.cell],
                    '${verseSelectionLabel([item.reference])} (Auszug)',
                    _scope!.api.origin,
                  );
                }
                final ref = referenceLabel(item.reference);
                return '${versePlainText(item.cell['segments'] as List? ?? [])} ($ref)\n${_scope!.api.origin.resolve('/$ref')}';
              })
              .join('\n\n')
        : words.shareText(
            [for (final item in items) item.cell],
            _selectionTitle,
            _scope!.api.origin,
          );
    await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: _shareOrigin),
    );
  }

  List<int> _verseNumbers(_SelectedVerse verse) {
    final start = asInt(verse.reference['verse']);
    final end = asInt(verse.reference['verseEnd'], start);
    if (start < 1 || end < start || end - start > 200) {
      throw const ApiException('Der gewählte Versbereich ist ungültig.');
    }
    return [for (var number = start; number <= end; number++) number];
  }

  bool _verseInList(_SelectedVerse verse, String id, int number) =>
      asMaps(verse.chapter['markedVerses'])
          .any((item) => item['listId'] == id && item['verse'] == number);

  Future<void> _selectionLists() async {
    final verses = _orderedSelection;
    if (verses.isEmpty) return;
    try {
      for (final verse in verses) {
        _verseNumbers(verse);
      }
    } catch (error) {
      showError(context, error);
      return;
    }
    final lists = asMaps(_data['lists']);
    final selectedLists = <String>{
      for (final list in lists)
        if (verses.every(
          (verse) => _verseNumbers(verse).every(
            (number) => _verseInList(verse, asString(list['id']), number),
          ),
        ))
          asString(list['id']),
    };
    final result = await showReaderCollectionSheet(
      context,
      reference: _selectionTitle,
      lists: lists,
      selectedLists: selectedLists,
      multiple: verses.length > 1 || _verseNumbers(verses.single).length > 1,
    );
    if (!mounted || result == null) return;
    String? title;
    if (result == 'newList') {
      title = await _ask('Neue Sammlung', hint: 'Name der Sammlung');
      if (title == null || title.trim().isEmpty || !mounted) return;
    }
    if (result == 'newList' || result.startsWith('list:')) {
      await _applySelection(verses, result, title, selectedLists);
    }
  }

  Future<void> _applySelection(
    List<_SelectedVerse> verses,
    String result,
    String? title,
    Set<String> selectedLists, {
    ReaderWordRange? words,
    String? resource,
  }) async {
    final selectionTab = _selectionTab;
    if (_busy ||
        !await _flush() ||
        !mounted ||
        _busy ||
        _selectionTab != selectionTab ||
        words != null && words != _wordRange) {
      return;
    }
    _highlightGeneration++;
    setState(() => _busy = true);
    final collection = result == 'newList' || result.startsWith('list:');
    final completed = <String>[];
    final changedChapters = <(int, int)>{};
    var confirmed = 0;
    var total = 0;
    String? createdList;
    Object? failure;
    try {
      final path = readerPath(_workspace, _state);
      total = verses.fold(
        0,
        (sum, verse) => sum + (collection ? _verseNumbers(verse).length : 1),
      );
      for (final verse in verses) {
        final clipped = verse.clippedEnd(words);
        final numbers = collection
            ? _verseNumbers(verse)
            : [asInt(verse.reference['verse'])];
        for (final number in numbers) {
          final reference = referenceLabel(
            collection
                ? {...verse.reference, 'verse': number, 'verseEnd': null}
                : clipped?.reference ?? verse.reference,
          );
          String action;
          Json fields;
          if (result.startsWith('highlight:')) {
            action = 'setHighlight';
            fields = {
              'reference': reference,
              ...?clipped?.fields(resource!),
              'styleId': result.substring(10),
            };
          } else if (result == 'removeHighlight') {
            action = 'removeHighlight';
            fields = {'reference': reference, ...?clipped?.fields(resource!)};
          } else {
            final id = result == 'newList'
                ? (createdList ?? '')
                : result.substring(5);
            final remove = selectedLists.contains(id) && result != 'newList';
            if (!remove && id.isNotEmpty && _verseInList(verse, id, number)) {
              confirmed++;
              continue;
            }
            action = remove ? 'removeFromList' : 'addToList';
            fields = {
              'reference': reference,
              'listId': id,
              if (id.isEmpty) 'title': title,
            };
          }
          final response = await _scope!.api.action(
            readerActionPath(path, _data, readerState: _state),
            action,
            fields,
          );
          if (response.isRedirect) {
            throw const ApiException('Die Anmeldung ist erforderlich.');
          }
          if (!response.isSuccess) throw ApiException(response.message);
          confirmed++;
          if (!collection) {
            changedChapters.add((
              asInt(verse.reference['book']),
              asInt(verse.reference['chapter']),
            ));
          }
          if (result == 'newList' && createdList == null) {
            createdList = asString(response.data['listId']);
            if (createdList.isEmpty) {
              throw const ApiException(
                'Die neue Sammlung wurde angelegt, ihre Kennung fehlt aber in der Antwort.',
              );
            }
          }
        }
        completed.add(_verseKey(verse.reference));
      }
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    if (_selectionTab == selectionTab && (collection || failure != null)) {
      setState(() {
        _finishRows(completed);
      });
    }
    Object? reloadFailure;
    try {
      await _reloadView(readerPath(_workspace, _state));
      if (mounted && changedChapters.isNotEmpty) {
        final initial = asMap(_columnsByTab[selectionTab]?['initialChapter']);
        final reference = asMap(initial['reference']);
        changedChapters.remove((
          asInt(reference['book']),
          asInt(reference['chapter']),
        ));
        final pane = _panes[selectionTab?.split(':').first]?.currentState;
        if (pane != null &&
            selectionTab?.endsWith(':${pane.widget.resource['id']}') == true) {
          await pane.refreshMarkChapters(changedChapters);
        }
      }
    } catch (error) {
      reloadFailure = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && failure != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Aktion nicht vollständig ausgeführt'),
          content: Text(
            '$confirmed von $total Versen bestätigt. Unvollständig bearbeitete Versblöcke bleiben ausgewählt. '
            '${result == 'newList' ? 'Prüfe die Sammlungsübersicht auf die eventuell bereits angelegte Sammlung „$title“ und wähle sie für die übrigen Verse. ' : ''}'
            'Prüfe das Ergebnis der letzten Anfrage, bevor du sie erneut ausführst. $failure',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Schließen'),
            ),
          ],
        ),
      );
    } else if (mounted && reloadFailure != null) {
      showError(
        context,
        'Alle $confirmed Vorgänge wurden bestätigt, aber die Ansicht konnte nicht aktualisiert werden: $reloadFailure',
      );
    }
  }

  Future<bool> _commitActivations() async {
    while (_activations.isNotEmpty && mounted) {
      final selection = _activations.removeAt(0);
      try {
        if (!await _flushPositions()) {
          throw const ApiException(
            'Die bisherige Leseposition konnte nicht gespeichert werden.',
          );
        }
        if (!mounted) return false;
        final tileId = asString(selection['tileId']),
            tabId = asString(selection['tabId']);
        final predicted = asMap(jsonDecode(jsonEncode(_workspace)));
        activateReaderTab(predicted, tileId, tabId);
        _activationInFlight = true;
        final targetTab = activeTab(
          asMaps(predicted['tiles']).firstWhere((item) => item['id'] == tileId),
        );
        final targetResource = asMaps(_data['readerResources']).firstWhere(
          (item) => item['id'] == targetTab['resourceId'],
          orElse: () => {},
        );
        final needsArticle =
            targetResource['kind'] == 'lexicon' &&
            asString(targetTab['lookup']).isNotEmpty &&
            !RegExp(r'^[GH]\d+$').hasMatch(asString(targetTab['lookup'])) &&
            !_columnsByTab.containsKey('$tabId:${targetTab['resourceId']}');
        setState(() {
          _workspace = predicted;
          _data['workspace'] = predicted;
          _dirty = true;
          _revision++;
        });
        if (needsArticle) {
          await _reloadView(
            readerPath(_workspace, _state),
            mobileTile: _mobileTile,
          );
        }
        _activationInFlight = false;
        if (_displayedTabs[tileId] == tabId) _displayedTabs.remove(tileId);
        final reference = _deferredPositions.remove(tabId);
        if (reference != null) {
          updateReadingPosition(_workspace, tileId, tabId, reference);
          _dirty = true;
          _revision++;
        }
      } catch (error) {
        _activationInFlight = false;
        if (mounted) {
          setState(() {
            _failedActivation = _activations.isNotEmpty
                ? _activations.last
                : selection;
            _activations.clear();
            _displayedTabs.clear();
            _mobileTile = asString(_workspace['focusedTileId']);
            _saveError = 'Tabwechsel nicht gespeichert: $error';
            _showSelectedPage();
          });
        }
        return false;
      }
    }
    final focus = _workspace['focusedTileId'];
    for (final tile in asMaps(_workspace['tiles'])) {
      final tabId = asString(activeTab(tile)['id']);
      final reference = _deferredPositions.remove(tabId);
      if (reference == null) continue;
      updateReadingPosition(_workspace, asString(tile['id']), tabId, reference);
      _dirty = true;
      _revision++;
    }
    _workspace['focusedTileId'] = focus;
    if (!await _flushPositions()) return false;
    // A swipe may arrive while the final disk write is pending. The navigation
    // guard must drain that choice too before reporting the Reader as saved.
    if (_activations.isNotEmpty && mounted) return _commitActivations();
    return true;
  }

  Future<void> _retrySave() async {
    final failed = _failedActivation;
    if (failed == null) {
      await _flush();
      return;
    }
    _activateTab(asString(failed['tileId']), asString(failed['tabId']));
  }

  Future<void> _reloadView(String path, {String? mobileTile}) async {
    var destination = path;
    for (var redirects = 0; redirects < 6; redirects++) {
      try {
        final data = await _scope!.api.page(
          readerActionPath(
            destination,
            {},
            readerState: Uri.parse(destination).query,
          ),
        );
        if (data.containsKey('user') &&
            !widget.store.acceptsUser(data['user'])) {
          await _scope!.authenticationChanged();
          throw const ApiException(
            'Die Anmeldung hat sich geändert. Bitte öffne die Leseansicht erneut.',
          );
        }
        if (mounted) {
          setState(() {
            asMap(data['workspace'])['layoutSizes'] = _workspace['layoutSizes'];
            _adopt(data);
            _dirty = true;
            _revision++;
            if (mobileTile != null &&
                asMaps(_workspace['tiles']).any(
                  (tile) =>
                      tile['id'] == mobileTile &&
                      asMaps(tile['tabs']).isNotEmpty,
                )) {
              _mobileTile = mobileTile;
            }
            _showSelectedPage();
          });
          await _save();
        }
        return;
      } on AppRedirect catch (redirect) {
        destination = redirect.location;
      }
    }
    throw const ApiException(
      'Die Reader-Adresse konnte nicht aufgelöst werden.',
    );
  }

  Future<String?> _ask(
    String title, {
    String initial = '',
    String? hint,
    int lines = 1,
  }) => showDialog<String>(
    context: context,
    builder: (context) => ReaderTextDialog(
      title: title,
      initial: initial,
      hint: hint,
      lines: lines,
    ),
  );

  Rect get _shareOrigin {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _warmNavigation(Json resource) async {
    final id = asString(resource['id']);
    if (id.isEmpty ||
        resource['kind'] == 'lexicon' ||
        !_warmedNavigation.add(id)) {
      return;
    }
    final api = _scope!.api;
    final generation = api.offlineIdentityGeneration;
    final cache = ReaderMetadataCache(api.origin, widget.store.userId);
    final key = 'navigation:$id';
    try {
      if (await cache.read(key) != null ||
          !mounted ||
          generation != api.offlineIdentityGeneration) {
        return;
      }
      final rows = await api.loadReaderNavigation(id);
      if (mounted && generation == api.offlineIdentityGeneration) {
        await cache.write(key, rows);
      }
    } catch (_) {
      // The chooser can retry on demand.
    }
  }

  Future<void> _goTo(Json tile, Json tab) async {
    // The reader reports scroll positions after a pause. Capture the visible
    // location before opening the picker, including while a tab is activating.
    final tabId = asString(tab['id']);
    final reference =
        _panes[tabId]?.currentState?.capturePosition() ??
        _deferredPositions[tabId] ??
        asMap(tab['reference']);
    final value = await showReaderBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => PassagePicker(
        initial: reference,
        resourceId: asString(tab['resourceId']),
        api: _scope!.api,
        cache: ReaderMetadataCache(_scope!.api.origin, widget.store.userId),
        isLexicon: asMaps(_data['readerResources']).any(
          (resource) =>
              resource['id'] == tab['resourceId'] &&
              resource['kind'] == 'lexicon',
        ),
      ),
    );
    if (value != null) {
      await _mutate('setTabReference', {
        'tileId': tile['id'],
        'tabId': tab['id'],
        'reference': value,
      });
    }
  }

  Future<void> _chooseResource(Json tile, {Json? replace}) async {
    final api = _scope!.api;
    final owner = widget.store.userId;
    final generation = api.offlineIdentityGeneration;
    final cache = ReaderMetadataCache(api.origin, owner);
    final resource = await showReaderBottomSheet<Json>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => ReaderResourcePicker(
        initial: asMaps(_data['readerResources']),
        initialKind: asMaps(_data['readerResources'])
            .where((row) => row['id'] == replace?['resourceId'])
            .map((row) => asString(row['kind']))
            .firstOrNull,
        refresh: () async {
          final rows = await api.loadReaderCatalog(owner);
          if (!mounted || generation != api.offlineIdentityGeneration) {
            throw const ApiException('Die Anmeldung hat sich geändert.');
          }
          unawaited(cache.write('catalog', readerCatalogMetadata(rows)));
          return rows;
        },
      ),
    );
    if (resource != null &&
        mounted &&
        generation == api.offlineIdentityGeneration) {
      await _mutate(replace == null ? 'addTab' : 'replaceTabResource', {
        'tileId': tile['id'],
        if (replace != null) 'tabId': replace['id'],
        'resource': resource['id'],
      });
    }
  }

  Future<void> _word(
    Json tile,
    Json tab,
    Json reference,
    Json word,
    int position,
  ) async {
    final ids = strongNumbers(word);
    if (ids.isEmpty) return;
    final selected = ids.length == 1
        ? ids.first
        : await showReaderBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (context) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: Text(asString(word['text'])),
                    subtitle: Text(asString(word['morph'])),
                  ),
                  for (final id in ids)
                    ListTile(
                      title: Text(id),
                      onTap: () => Navigator.pop(context, id),
                    ),
                ],
              ),
            ),
          );
    if (selected == null || !mounted) return;
    final result = await showReaderLexiconSheet(
      context,
      strong: selected,
      lexiconId: preferredReaderLexicon(
        workspace: _workspace,
        resources: asMaps(_data['readerResources']),
        sourceTileId: asString(tile['id']),
        sourceTab: tab,
        strong: selected,
      ),
      sourceResourceId: asString(tab['resourceId']),
      reference: reference,
      word: asString(word['text']),
      wordPosition: position,
    );
    if (result == null || !mounted) return;
    if (result['reference'] is Map) {
      await _mutate('openBibleReference', {
        'reference': referenceLabel(asMap(result['reference'])),
        if (tab['linkSet'] != null) 'linkSet': tab['linkSet'],
      });
    } else if (result['path'] is String) {
      await _scope!.open(asString(result['path']));
    }
  }

  Future<void> _openLexiconEntry(Json tile, Json tab) async {
    final query = await _ask(
      'Lexikoneintrag öffnen',
      initial: asString(tab['lookup']),
    );
    if (query == null) return;
    await _mutate('setTabLookup', {
      'tileId': tile['id'],
      'tabId': tab['id'],
      'lookup': query,
      'clearLookup': query.isEmpty ? 'true' : 'false',
    });
  }

  Future<void> _tabMenu(Json tile, Json tab, String action) async {
    if (action == 'replace') {
      await _chooseResource(tile, replace: tab);
    } else if (action == 'lookup') {
      await _openLexiconEntry(tile, tab);
    } else if (action == 'close') {
      await _mutate('closeTab', {
        'tileId': tile['id'],
        'tabId': tab['id'],
        'currentTabId': tab['id'],
        'currentReference': referenceLabel(asMap(tab['reference'])),
      });
    } else if (action.startsWith('link:')) {
      await _mutate('setTabLinkSet', {
        'tileId': tile['id'],
        'tabId': tab['id'],
        'linkSet': action.substring(5),
      });
    } else if (action == 'details') {
      final resource = asMaps(
        _data['readerResources'],
      ).firstWhere((item) => item['id'] == tab['resourceId'], orElse: () => {});
      await showReaderBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * .8,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                asString(resource['name']),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                '${resource['language']} · ${resource['sourceRevision'] ?? ''}',
              ),
              if (asString(resource['usageNotesHtml']).isNotEmpty)
                HtmlContent(html: asString(resource['usageNotesHtml'])),
              if (asString(resource['licenseHtml']).isNotEmpty)
                HtmlContent(html: asString(resource['licenseHtml'])),
            ],
          ),
        ),
      );
    }
  }

  String _resourceTitle(Json tab) {
    final resource = asMaps(
      _data['readerResources'],
    ).firstWhere((item) => item['id'] == tab['resourceId'], orElse: () => {});
    return asString(
      resource['tabTitle'],
      asString(resource['name'], asString(tab['resourceId'])),
    );
  }

  String _previewText(Json tab) {
    final key = '${tab['id']}:${tab['resourceId']}';
    final reference = asMap(tab['reference']);
    final chapter = _chapterCaches[key]?.chapters.firstWhere(
      (item) =>
          asMap(item['reference'])['book'] == reference['book'] &&
          asMap(item['reference'])['chapter'] == reference['chapter'],
      orElse: () => {},
    );
    final initial = chapter != null && chapter.isNotEmpty
        ? chapter
        : asMap(_columnsByTab[key]?['initialChapter']);
    final rows = asMaps(asMap(initial['chapter'])['rows']);
    final text = rows
        .where((row) => asInt(row['verse']) >= asInt(reference['verse'], 1))
        .take(3)
        .map((row) {
          final cell = (row['cells'] as List? ?? []).firstOrNull;
          return versePlainText(asMap(cell)['segments'] as List? ?? []);
        })
        .join(' ');
    if (text.isNotEmpty) return text;
    final commentary = asMaps(
      asMap(initial['referenceResources'])['commentaries'],
    ).firstOrNull;
    final entry = asMap(_columnsByTab[key]?['lexiconEntry']);
    return asString(commentary?['bodyHtml'], asString(entry['bodyHtml']))
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> _showTabs() async {
    if (!mounted) return;
    await showReaderBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheetState) => readerOverlayScope(
          context,
          SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .86,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Geöffnete Werke',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fertig',
                        onPressed: () => Navigator.pop(sheet),
                        icon: const Icon(Icons.check),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final tiles = asMaps(_workspace['tiles']);
                      final choices = _flatTabs(tiles);
                      final scaler = MediaQuery.textScalerOf(context);
                      final columns =
                          constraints.maxWidth < 360 || scaler.scale(14) > 20
                          ? 1
                          : constraints.maxWidth < 640
                          ? 2
                          : (constraints.maxWidth / 230).floor().clamp(3, 5);
                      Widget card(int index) {
                        if (index == choices.length) {
                          return Card(
                            key: const ValueKey('reader-add-tab'),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                Navigator.pop(sheet);
                                final tile = _addTargetTile();
                                if (tile.isNotEmpty) _chooseResource(tile);
                              },
                              child: const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.add, size: 40),
                                    SizedBox(height: 12),
                                    Text('Neuer Tab'),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }
                        final tile = asMap(choices[index]['tile']),
                            tab = asMap(choices[index]['tab']);
                        final resource = asMaps(_data['readerResources'])
                            .firstWhere(
                              (item) => item['id'] == tab['resourceId'],
                              orElse: () => {},
                            );
                        return ReaderTabCard(
                          title: _resourceTitle(tab),
                          reference: referenceLabel(asMap(tab['reference'])),
                          previewText: _previewText(tab),
                          resourceKind: asString(resource['kind']),
                          linkSet: tab['linkSet'] as String?,
                          eInk: _scope!.eInk,
                          selected:
                              _shownTab(tile)['id'] == tab['id'] &&
                              _mobileTile == tile['id'],
                          onTap: () {
                            Navigator.pop(sheet);
                            _activateTab(
                              asString(tile['id']),
                              asString(tab['id']),
                            );
                            _showSelectedPage();
                          },
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Werk verwalten',
                            onSelected: (value) {
                              Navigator.pop(sheet);
                              _tabMenu(tile, tab, value);
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'close',
                                child: Text('Schließen'),
                              ),
                              const PopupMenuItem(
                                value: 'replace',
                                child: Text('Werk wechseln'),
                              ),
                              if (resource['kind'] == 'lexicon')
                                const PopupMenuItem(
                                  value: 'lookup',
                                  child: Text('Lexikoneintrag öffnen'),
                                ),
                              const PopupMenuItem(
                                value: 'details',
                                child: Text('Informationen zum Werk'),
                              ),
                              const PopupMenuDivider(),
                              for (final group in ['', 'A', 'B', 'C', 'D', 'E'])
                                PopupMenuItem(
                                  value: 'link:$group',
                                  child: _groupChoice(tab, group),
                                ),
                            ],
                          ),
                        );
                      }

                      return ReaderTabGrid(
                        ids: [
                          for (final choice in choices)
                            asString(asMap(choice['tab'])['id']),
                        ],
                        cards: [
                          for (var index = 0; index < choices.length; index++)
                            card(index),
                        ],
                        addCard: card(choices.length),
                        columns: columns,
                        cardHeight: ReaderTabCard.heightFor(scaler),
                        enabled: !_busy,
                        onMove: (id, index) async {
                          await _moveTab(id, index);
                          if (sheet.mounted) setSheetState(() {});
                        },
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: 'Schrift verkleinern',
                          onPressed: () {
                            Navigator.pop(sheet);
                            _mutate('adjustFontSize', {'delta': -5});
                          },
                          icon: const Icon(Icons.text_decrease),
                        ),
                        IconButton(
                          tooltip: 'Schrift vergrößern',
                          onPressed: () {
                            Navigator.pop(sheet);
                            _mutate('adjustFontSize', {'delta': 5});
                          },
                          icon: const Icon(Icons.text_increase),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _moveTab(String id, int destination) async {
    if (_busy || !await _flush() || !mounted) return;
    setState(() {
      if (!moveReaderTab(_workspace, id, destination)) return;
      _mobileTile = asString(_workspace['focusedTileId']);
      _displayedTabs.clear();
      _dirty = true;
      _revision++;
      _showSelectedPage();
    });
    await _save();
  }

  Json _addTargetTile() {
    final tiles = asMaps(_workspace['tiles']);
    return tiles.firstWhere(
      (tile) => tile['id'] == _mobileTile,
      orElse: () => tiles.firstOrNull ?? <String, dynamic>{},
    );
  }

  // Every ordinary resource is one local tab. The optional tablet companion
  // follows the visible Bible without becoming a tab or a server workspace.
  List<Json> _flatTabs(List<Json> tiles) => [
    for (final tile in tiles)
      for (final tab in asMaps(tile['tabs'])) {'tile': tile, 'tab': tab},
  ];

  void _showSelectedPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final entry in _pageControllers.entries) {
        if (!entry.value.hasClients) continue;
        final tiles = asMaps(_workspace['tiles']);
        final choices = _flatTabs(tiles);
        final selected = choices.indexWhere(
          (item) =>
              _shownTab(asMap(item['tile']))['id'] ==
                  asMap(item['tab'])['id'] &&
              asMap(item['tile'])['id'] == _mobileTile,
        );
        if (selected >= 0 && (entry.value.page ?? -1).round() != selected) {
          entry.value.jumpToPage(selected);
        }
      }
    });
  }

  Widget _resourcePages(List<Json> tiles) {
    final choices = _flatTabs(tiles);
    if (choices.isEmpty) return _tile(_addTargetTile());
    const deckKey = 'mobile';
    final selected = choices.indexWhere(
      (item) =>
          _shownTab(asMap(item['tile']))['id'] == asMap(item['tab'])['id'] &&
          asMap(item['tile'])['id'] == _mobileTile,
    );
    final controller = _pageControllers.putIfAbsent(
      deckKey,
      () => PageController(initialPage: selected < 0 ? 0 : selected),
    );
    return NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.horizontal) {
          _activateVisiblePage();
        }
        return false;
      },
      child: PageView.builder(
        key: ValueKey('reader-pages:$deckKey'),
        controller: controller,
        itemCount: choices.length,
        physics: _busy
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(),
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          final index = choices.indexWhere(
            (item) => asMap(item['tab'])['id'] == key.value,
          );
          return index < 0 ? null : index;
        },
        itemBuilder: (_, index) {
          final item = choices[index],
              tile = asMap(item['tile']),
              tab = asMap(item['tab']);
          return _KeepReaderTab(
            key: ValueKey(asString(tab['id'])),
            child: _tile(tile, selectedTab: tab),
          );
        },
      ),
    );
  }

  void _activateVisiblePage({bool onlyWhileScrolling = false}) {
    final controller = _pageControllers['mobile'];
    if (controller == null || !controller.hasClients) return;
    if (onlyWhileScrolling && !controller.position.isScrollingNotifier.value) {
      return;
    }
    final choices = _flatTabs(asMaps(_workspace['tiles']));
    if (choices.isEmpty) return;
    final page = (controller.page ?? 0).round().clamp(0, choices.length - 1);
    if (onlyWhileScrolling) controller.jumpToPage(page);
    final item = choices[page];
    _activateTab(
      asString(asMap(item['tile'])['id']),
      asString(asMap(item['tab'])['id']),
    );
  }

  Widget _readerPanes(
    List<Json> tiles,
    Json selectedTab,
    Json selectedResource,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final reader = _resourcePages(tiles);
      if (!_companion.enabled ||
          selectedResource['kind'] != 'bible' ||
          !canShowReaderCompanion(
            constraints.maxWidth,
            MediaQuery.textScalerOf(context),
          )) {
        return reader;
      }
      final companion = Flexible(
        key: const ValueKey('reader-companion'),
        flex: widget.focusedReading ? 0 : 1,
        fit: FlexFit.tight,
        child: Offstage(
          offstage: widget.focusedReading,
          child: SizedBox(
            width: constraints.maxWidth / 2,
            child: Material(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'Notizen',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Notizenspalte schließen',
                        icon: const Icon(Icons.close),
                        onPressed: () =>
                            _setCompanion(_companion.copyWith(enabled: false)),
                      ),
                    ],
                  ),
                  if (_scope!.eInk)
                    const SizedBox(
                      width: double.infinity,
                      height: 2,
                      child: ColoredBox(color: Colors.black),
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        bottom: widget.focusedReading
                            ? 0
                            : MediaQuery.paddingOf(context).bottom,
                      ),
                      child: ReaderNotesCompanion(
                        key: _companionPane,
                        reference: Map.of(asMap(selectedTab['reference'])),
                        active: widget.active,
                        flush: _flush,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final primary = Expanded(
        key: const ValueKey('reader-primary'),
        child: reader,
      );
      return Row(
        key: const ValueKey('reader-two-columns'),
        children: [
          _companion.onLeft ? companion : primary,
          Opacity(
            opacity: widget.focusedReading ? 0 : 1,
            child: VerticalDivider(
              width: _scope!.eInk ? 2 : 1,
              thickness: _scope!.eInk ? 2 : 1,
              color: _scope!.eInk
                  ? Colors.black
                  : Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          _companion.onLeft ? primary : companion,
        ],
      );
    },
  );

  Widget _groupChoice(Json tab, String group) {
    final link = group.isEmpty ? null : group;
    final selected = tab['linkSet'] == link;
    return Row(
      children: [
        ReaderGroupBadge(linkSet: link, selected: selected, eInk: _scope!.eInk),
        const SizedBox(width: 8),
        Expanded(
          child: Text(link == null ? 'Unabhängig lesen' : 'Tabgruppe $link'),
        ),
        if (selected) const Icon(Icons.check, size: 18),
      ],
    );
  }

  Widget _tile(Json tile, {Json? selectedTab}) {
    final tab = selectedTab ?? _shownTab(tile);
    if (tab.isEmpty) {
      return Center(
        child: FilledButton.tonalIcon(
          onPressed: () => _chooseResource(tile),
          icon: const Icon(Icons.add),
          label: const Text('Werk hinzufügen'),
        ),
      );
    }
    final resource = asMaps(
      _data['readerResources'],
    ).firstWhere((item) => item['id'] == tab['resourceId'], orElse: () => {});
    final column = _columnsByTab['${tab['id']}:${tab['resourceId']}'] ?? {};
    final query = asString(_searches[tab['id']]);
    final tabKey = asString(tab['id']);
    final selecting = _selectionTab == '$tabKey:${resource['id']}';
    final showHeader = !widget.focusedReading || widget.controller == null;
    final paneKey = _panes.putIfAbsent(
      tabKey,
      () => GlobalKey<_ChapterPaneState>(),
    );
    final chrome = _resourceToolbar(context, tile, tab, resource);
    Widget body(double topInset) => Column(
      children: [
        if (query.isNotEmpty || resource['kind'] == 'lexicon')
          SizedBox(height: showHeader ? topInset : 0),
        if (query.isNotEmpty)
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              dense: true,
              title: Text('Suche: $query'),
              trailing: IconButton(
                tooltip: 'Suche schließen',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    _searches.remove(tab['id']);
                    _dirty = true;
                    _revision++;
                  });
                  _flush();
                },
              ),
            ),
          ),
        Expanded(
          child: query.isNotEmpty
              ? TabSearchPanel(
                  resourceId: asString(tab['resourceId']),
                  query: query,
                  onOpen: (reference) => _mutate('setTabReference', {
                    'tileId': tile['id'],
                    'tabId': tab['id'],
                    'reference': referenceLabel(reference),
                  }),
                )
              : resource['kind'] == 'lexicon'
              ? LexiconStudy(
                  tab: _studyTab(tab),
                  entry: column['lexiconEntry'] is Map
                      ? asMap(column['lexiconEntry'])
                      : const {},
                  onOpen: (reference) => _mutate('openBibleReference', {
                    'reference': referenceLabel(reference),
                    if (tab['linkSet'] != null) 'linkSet': tab['linkSet'],
                  }),
                )
              : _ChapterPane(
                  key: paneKey,
                  cache: _chapterCaches.putIfAbsent(
                    '$tabKey:${resource['id']}',
                    _ChapterCache.new,
                  ),
                  initial: asMap(column['initialChapter']),
                  active:
                      widget.active &&
                      _shownTab(tile)['id'] == tab['id'] &&
                      _mobileTile == tile['id'],
                  resource: resource,
                  reference: asMap(tab['reference']),
                  topInset: topInset,
                  focusedReading: !showHeader,
                  fontScale: asInt(_data['readerFontScale'], 100) / 100,
                  versePerLine: _versePerLine,
                  selectionMode: selecting && !_isExcerpt,
                  wordRange: selecting ? _visibleRange : null,
                  savedMarkAt: (point) => _savedMarkAt(tab, point),
                  onWords: (range, {required reopening}) =>
                      _selectWords(tab, range, reopening: reopening),
                  onDismissSelection: _dismissSelection,
                  selectedKeys: selecting && !_isExcerpt
                      ? _selectedVerses.keys.join('|')
                      : '',
                  onReadingFocusChanged: (focused) {
                    if (widget.active && resource['kind'] == 'bible') {
                      widget.onReadingFocusChanged?.call(focused);
                    }
                  },
                  onPosition: (reference) => _position(tile, tab, reference),
                  onWord: (reference, word, position) =>
                      _word(tile, tab, reference, word, position),
                  onSelect: (chapter, cell, reference) =>
                      _toggleVerse(tab, chapter, cell, reference),
                  onReference: (reference) => _mutate('openBibleReference', {
                    'reference': referenceLabel(reference),
                    if (tab['linkSet'] != null) 'linkSet': tab['linkSet'],
                  }),
                  onReferenceText: (reference) =>
                      _mutate('openBibleReference', {
                        'reference': reference,
                        if (tab['linkSet'] != null) 'linkSet': tab['linkSet'],
                      }),
                ),
        ),
        if (showHeader && (query.isNotEmpty || resource['kind'] == 'lexicon'))
          SizedBox(height: MediaQuery.paddingOf(context).bottom),
      ],
    );

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: widget.controller == null
          ? Column(
              children: [
                chrome,
                Expanded(child: body(0)),
              ],
            )
          : ReadingTopOverlay(
              chrome: ReadingChrome(
                visible: showHeader,
                maintainSize: true,
                child: chrome,
              ),
              body: body,
            ),
    );
  }

  Widget _resourceToolbar(
    BuildContext context,
    Json tile,
    Json tab,
    Json resource,
  ) {
    final controller = widget.controller;
    final ownsLocation =
        controller != null &&
        widget.active &&
        _mobileTile == tile['id'] &&
        _shownTab(tile)['id'] == tab['id'];
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          if (controller != null) const AppUpdateNotice(),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: widget.focusedReading
                      ? () => widget.onReadingFocusChanged?.call(false)
                      : () => _goTo(tile, tab),
                  child: ValueListenableBuilder(
                    valueListenable: _referenceRevision,
                    builder: (context, _, _) {
                      // Resolve the current tab, since a navigation can replace
                      // the workspace without recreating this pane.
                      final currentTile = asMaps(_workspace['tiles'])
                          .firstWhere(
                            (item) => item['id'] == tile['id'],
                            orElse: () => tile,
                          );
                      final currentTab = asMaps(currentTile['tabs']).firstWhere(
                        (item) => item['id'] == tab['id'],
                        orElse: () => tab,
                      );
                      final reference = referenceLabel(
                        asMap(currentTab['reference']),
                        spaced: true,
                      );
                      final label = ReadingLocationLabel(
                        key: ownsLocation
                            ? controller.readingLocationOrigin
                            : null,
                        title: _resourceTitle(tab),
                        reference: reference,
                      );
                      if (!ownsLocation) return label;
                      return ValueListenableBuilder(
                        valueListenable: controller.readingLocationInFlight,
                        child: label,
                        builder: (_, moving, child) =>
                            Opacity(opacity: moving ? 0 : 1, child: child),
                      );
                    },
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Tab-Einstellungen',
                onSelected: (action) => _tabMenu(tile, tab, action),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'replace',
                    child: Text('Werk wechseln'),
                  ),
                  const PopupMenuItem(
                    value: 'close',
                    child: Text('Tab schließen'),
                  ),
                  if (resource['kind'] == 'lexicon')
                    const PopupMenuItem(
                      value: 'lookup',
                      child: Text('Lexikoneintrag öffnen'),
                    ),
                  const PopupMenuItem(
                    value: 'details',
                    child: Text('Informationen zum Werk'),
                  ),
                  const PopupMenuDivider(),
                  for (final link in ['', 'A', 'B', 'C', 'D', 'E'])
                    PopupMenuItem(
                      value: 'link:$link',
                      child: _groupChoice(tab, link),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ReaderGroupBadge(
                    linkSet: tab['linkSet'] as String?,
                    eInk: _scope!.eInk,
                  ),
                ),
              ),
            ],
          ),
          if (_scope!.eInk)
            const SizedBox(
              width: double.infinity,
              height: 2,
              child: ColoredBox(color: Colors.black),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tiles = asMaps(_workspace['tiles']);
    final selectedTile = tiles.firstWhere(
      (tile) => tile['id'] == _mobileTile,
      orElse: () => tiles.isEmpty ? {} : tiles.first,
    );
    final selectedTab = _shownTab(selectedTile);
    final selectedResource = asMaps(_data['readerResources']).firstWhere(
      (resource) => resource['id'] == selectedTab['resourceId'],
      orElse: () => {},
    );
    if (widget.active) unawaited(_warmNavigation(selectedResource));
    final resourceName = asString(
      selectedResource['name'],
      _resourceTitle(selectedTab),
    );
    final abbreviation = asString(selectedResource['abbrev']);
    widget.controller?.update(
      tabCount: _flatTabs(tiles).length,
      companion: _companion,
      versePerLine: _versePerLine,
      activeTitle: _resourceTitle(selectedTab),
      reference: asMap(selectedTab['reference']),
      activeResource: selectedResource.isEmpty
          ? null
          : ReaderSearchResource(
              id: asString(selectedResource['id']),
              title: abbreviation.isEmpty || abbreviation == resourceName
                  ? resourceName
                  : '$resourceName ($abbreviation)',
              kind: asString(selectedResource['kind']),
              direction: asString(selectedResource['direction'], 'ltr'),
            ),
    );
    final selection = _selectionFor(selectedTab);
    widget.controller?.updateVerseSelection(this, selection);
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (widget.controller == null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _showTabs,
              icon: const Icon(Icons.tab_outlined),
              label: Text('Tabs (${_flatTabs(tiles).length})'),
            ),
          ),
        if (widget.readingPlanStrip != null &&
            widget.active &&
            !widget.focusedReading &&
            selectedResource['kind'] == 'bible' &&
            selection == null)
          widget.readingPlanStrip!,
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (_saveError != null)
          Material(
            color: colors.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(child: Text(_saveError!)),
                  TextButton(
                    onPressed: _retrySave,
                    child: const Text('Erneut speichern'),
                  ),
                  IconButton(
                    tooltip: 'Gespeicherten Stand laden',
                    onPressed: () async {
                      if (await confirmAction(
                        context,
                        'Gespeicherten Stand laden?',
                        'Die noch nicht gespeicherte Leseposition und Suche werden verworfen.',
                      )) {
                        _dirty = false;
                        _failedActivation = null;
                        _deferredPositions.clear();
                        _discardPending = true;
                        try {
                          if (mounted) await _scope!.open('/');
                        } finally {
                          _discardPending = false;
                        }
                      }
                    },
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: tiles.isEmpty
              ? const Center(child: Text('Kein Werk verfügbar.'))
              : _readerPanes(tiles, selectedTab, selectedResource),
        ),
        if (widget.controller == null && selection != null)
          ReaderVerseActionBar(selection: selection),
      ],
    );
  }
}

class _KeepReaderTab extends StatefulWidget {
  const _KeepReaderTab({super.key, required this.child});
  final Widget child;
  @override
  State<_KeepReaderTab> createState() => _KeepReaderTabState();
}

class _KeepReaderTabState extends State<_KeepReaderTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _ChapterCache {
  final chapters = <Json>[];
  final requests = <String, Future<Json>>{};
  double offset = 0;
  String? anchorKey;
  Json? reference;
  double? fontScale;
  bool? versePerLine;
  double? viewportWidth;
}

class _ChapterPane extends StatefulWidget {
  const _ChapterPane({
    super.key,
    required this.initial,
    required this.cache,
    required this.resource,
    required this.reference,
    required this.topInset,
    required this.focusedReading,
    required this.onPosition,
    required this.onReadingFocusChanged,
    required this.onWord,
    required this.onDismissSelection,
    required this.onSelect,
    required this.savedMarkAt,
    required this.onWords,
    required this.wordRange,
    required this.onReference,
    required this.onReferenceText,
    required this.active,
    this.fontScale = 1,
    this.versePerLine = false,
    this.selectionMode = false,
    this.selectedKeys = '',
  });
  final Json initial, resource, reference;
  final double topInset;
  final bool focusedReading;
  final _ChapterCache cache;
  final double fontScale;
  final bool active, versePerLine;
  final bool selectionMode;
  final ReaderWordRange? wordRange;
  final ReaderWordRange? Function(ReaderWordRange point) savedMarkAt;
  final void Function(ReaderWordRange range, {required bool reopening}) onWords;
  final String selectedKeys;
  final void Function(Json) onPosition, onReference;
  final ValueChanged<bool> onReadingFocusChanged;
  final void Function(String) onReferenceText;
  final void Function(Json, Json, int) onWord;
  final VoidCallback onDismissSelection;
  final void Function(Json, Json, Json) onSelect;
  @override
  State<_ChapterPane> createState() => _ChapterPaneState();
}

class _ReaderEntry {
  const _ReaderEntry(this.id, this.builder, [this.reference]);
  final String id;
  final Widget Function() builder;
  final Json? reference;
}

class _ChapterPaneState extends State<_ChapterPane> {
  late final ScrollController _scroll;
  final _viewport = GlobalKey();
  final _center = GlobalKey();
  final _visible = <String, BuildContext>{};
  final _references = <String, Json>{};
  List<_ReaderEntry> _entries = [];
  final _paragraphKeys = <String, GlobalKey<VerseTextState>>{};
  final _paragraphReferences = <String, List<Json>>{};
  List<Json> get _chapters => widget.cache.chapters;
  final _highlightRequests = <(int, int, int)>{};
  int _highlightRevision = 0;
  bool? _loadingPrevious;
  bool get _loading => _loadingPrevious != null;
  bool _aligning = false, _userScroll = false, _needsCapture = false;
  String? _error, _anchorKey;
  final _chapterLoadErrors = <bool, String>{};
  Timer? _timer;
  Json? _nextAlignment;
  Json? _requestedReference;
  int _generation = 0;
  Object? _contentInputs;
  Widget? _content;

  String _key(Json reference) =>
      '${reference['book']}:${reference['chapter']}:${reference['verse'] ?? 0}';

  @override
  void initState() {
    super.initState();
    if (_chapters.isEmpty && widget.initial.isNotEmpty) {
      _chapters.add(widget.initial);
    }
    _refreshEntries();
    final restore =
        jsonEncode(widget.cache.reference) == jsonEncode(widget.reference) &&
        widget.cache.fontScale == widget.fontScale &&
        widget.cache.versePerLine == widget.versePerLine;
    _anchorKey = restore
        ? widget.cache.anchorKey
        : _targetKey(widget.reference);
    _scroll = ScrollController(
      initialScrollOffset: restore ? widget.cache.offset : 0,
    )..addListener(_onScroll);
    if (widget.active && (!restore || _chapters.isEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => align(widget.reference),
      );
    }
  }

  @override
  void didUpdateWidget(_ChapterPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final resourceChanged = oldWidget.resource['id'] != widget.resource['id'];
    if (resourceChanged) {
      _generation++;
      _aligning = false;
      _loadingPrevious = null;
      _chapterLoadErrors.clear();
      _nextAlignment = null;
      _chapters.clear();
      if (widget.initial.isNotEmpty) _chapters.add(widget.initial);
      _anchorKey = null;
      _refreshEntries();
      if (widget.active) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => align(widget.reference),
        );
      }
    }

    if (widget.initial.isNotEmpty &&
        !identical(oldWidget.initial, widget.initial)) {
      final index = _chapters.indexWhere(
        (chapter) =>
            _key(asMap(chapter['reference'])) ==
            _key(asMap(widget.initial['reference'])),
      );
      if (index >= 0) _chapters[index] = widget.initial;
      _refreshEntries();
    }
    if (oldWidget.versePerLine != widget.versePerLine) {
      _refreshEntries();
      _anchorKey = _targetKey(widget.reference);
    }
    if (widget.active &&
        (!oldWidget.active ||
            jsonEncode(oldWidget.reference) != jsonEncode(widget.reference) ||
            oldWidget.fontScale != widget.fontScale ||
            oldWidget.versePerLine != widget.versePerLine)) {
      if (jsonEncode(widget.cache.reference) != jsonEncode(widget.reference) ||
          widget.cache.fontScale != widget.fontScale ||
          widget.cache.versePerLine != widget.versePerLine) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => align(widget.reference),
        );
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_scroll.hasClients) widget.cache.offset = _scroll.offset;
    widget.cache.anchorKey = _anchorKey;
    _scroll.dispose();
    super.dispose();
  }

  Future<Json> _fetch(Json reference) {
    final key = _key({...reference, 'verse': null});
    final cache = widget.cache;
    return cache.requests.putIfAbsent(key, () {
      final task = _requestChapter(reference);
      task.whenComplete(() => cache.requests.remove(key)).ignore();
      return task;
    });
  }

  Future<Json> _requestChapter(Json reference) => AppScope.of(context).api
      .get(
        '/api/reader/${reference['book']}/${reference['chapter']}?resource=${Uri.encodeComponent(asString(widget.resource['id']))}',
      )
      .then(asMap);

  String? _targetKey(Json reference) {
    String? target;
    var bestVerse = -1;
    for (final entry in _entries) {
      final candidate = entry.reference;
      if (candidate == null ||
          candidate['book'] != reference['book'] ||
          candidate['chapter'] != reference['chapter']) {
        continue;
      }
      final verse = asInt(candidate['verse']);
      if (verse <= asInt(reference['verse']) && verse >= bestVerse) {
        target = entry.id;
        bestVerse = verse;
      }
    }
    return target;
  }

  Future<void> align(Json reference) async {
    if (!mounted || !widget.active || reference.isEmpty) return;
    _requestedReference = Map.of(reference);
    if (_aligning) {
      _nextAlignment = Map.of(reference);
      return;
    }
    _aligning = true;
    final generation = _generation;
    try {
      if (!_chapters.any(
        (chapter) =>
            asMap(chapter['reference'])['book'] == reference['book'] &&
            asMap(chapter['reference'])['chapter'] == reference['chapter'],
      )) {
        final chapter = await _fetch(reference);
        if (!mounted || generation != _generation) return;
        setState(() {
          _chapters
            ..clear()
            ..add(chapter);
          _refreshEntries();
        });
      }
      if (!mounted || !widget.active || generation != _generation) return;
      final target = _targetKey(reference);
      if (target != null && _visible[target]?.mounted != true) {
        // Rebase the two lazy slivers on the target. No measured heights
        // of the preceding verses are needed for an exact jump.
        setState(() {
          _anchorKey = target;
          widget.cache.anchorKey = target;
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || !widget.active || generation != _generation) return;
      final viewport = _viewport.currentContext?.findRenderObject();
      final item = _visible[target]?.findRenderObject();
      if (viewport is RenderBox && item is RenderBox && _scroll.hasClients) {
        final paragraph = _paragraphKeys[target]?.currentState;
        final render = paragraph?.paragraph;
        final refs = _paragraphReferences[target] ?? [];
        final index = refs.lastIndexWhere(
          (ref) => asInt(ref['verse']) <= asInt(reference['verse']),
        );
        final top = !widget.versePerLine && paragraph != null && render != null
            ? render.localToGlobal(Offset(0, paragraph.passageTop(index))).dy
            : item.localToGlobal(Offset.zero).dy;
        final delta =
            top - viewport.localToGlobal(Offset.zero).dy - _visibleTopInset;
        _scroll.jumpTo(
          (_scroll.offset + delta).clamp(
            _scroll.position.minScrollExtent,
            _scroll.position.maxScrollExtent,
          ),
        );
      }
      widget.cache.reference = Map.of(reference);
      widget.cache.versePerLine = widget.versePerLine;
      widget.cache.fontScale = widget.fontScale;
      if (_error != null && mounted) {
        setState(() => _error = null);
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = '$error';
          _refreshEntries();
        });
      }
    } finally {
      if (generation == _generation) {
        _aligning = false;
        final pending = _nextAlignment;
        _nextAlignment = null;
        if (mounted && pending != null) unawaited(align(pending));
      }
    }
  }

  Future<void> _load(bool previous) async {
    if (_loading || _chapters.isEmpty) return;
    final edge = previous ? _chapters.first : _chapters.last;
    final generation = _generation;
    final reference = asMap(
      asMap(edge['navigation'])[previous ? 'previous' : 'next'],
    );
    if (reference.isEmpty) return;
    setState(() {
      _loadingPrevious = previous;
      _error = null;
      _chapterLoadErrors.remove(previous);
    });
    try {
      final chapter = await _fetch(reference);
      if (!mounted ||
          generation != _generation ||
          !_chapters.any(
            (item) =>
                _key(asMap(item['reference'])) ==
                _key(asMap(edge['reference'])),
          )) {
        return;
      }
      setState(() {
        if (!_chapters.any(
          (item) =>
              _key(asMap(item['reference'])) ==
              _key(asMap(chapter['reference'])),
        )) {
          previous ? _chapters.insert(0, chapter) : _chapters.add(chapter);
        }
        _refreshEntries();
      });
      // The center sliver stays on the same verse when a chapter is prepended.
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() => _chapterLoadErrors[previous] = '$error');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingPrevious = null);
      }
    }
  }

  void _preloadChapter(bool previous) {
    if (!_aligning &&
        widget.active &&
        !_chapterLoadErrors.containsKey(previous)) {
      unawaited(_load(previous));
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScroll = true;
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll != 0) {
      _preloadChapter(notification.overscroll < 0);
    }
    return false;
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    widget.cache.offset = position.pixels;
    widget.cache.anchorKey = _anchorKey;
    if (!_userScroll || _aligning || !widget.active) return;
    if (position.userScrollDirection == ScrollDirection.forward &&
        position.extentBefore < 500) {
      _preloadChapter(true);
    } else if (position.userScrollDirection == ScrollDirection.reverse &&
        position.extentAfter < 500) {
      _preloadChapter(false);
    }
    _needsCapture = true;
    _timer ??= Timer(const Duration(milliseconds: 120), () {
      _timer = null;
      capturePosition();
    });
  }

  Json? capturePosition() {
    if (!_needsCapture || !mounted || !widget.active || _aligning) return null;
    _needsCapture = false;
    final viewport = _viewport.currentContext?.findRenderObject();
    if (viewport is! RenderBox) return null;
    final top = viewport.localToGlobal(Offset.zero).dy + _visibleTopInset;
    Json? closest;
    var distance = double.infinity;
    for (final entry in _visible.entries) {
      final render = entry.value.findRenderObject();
      if (render is! RenderBox ||
          !render.attached ||
          !_references.containsKey(entry.key)) {
        continue;
      }
      final y = render.localToGlobal(Offset.zero).dy - top;
      // A flow paragraph may span several screens. Its text at the viewport
      // top wins over a following chapter heading that happens to be closer
      // to the top than the paragraph's offscreen start.
      final candidateDistance = y <= 0 && y + render.size.height > 0
          ? 0.0
          : y.abs();
      if (y >= -render.size.height && candidateDistance < distance) {
        distance = candidateDistance;
        closest = _references[entry.key];
        final paragraph = _paragraphKeys[entry.key]?.currentState;
        final refs = _paragraphReferences[entry.key];
        final text = paragraph?.paragraph;
        if (!widget.versePerLine &&
            paragraph != null &&
            text != null &&
            refs != null &&
            refs.isNotEmpty) {
          final index = paragraph.passageAtHeight(
            top - text.localToGlobal(Offset.zero).dy,
          );
          closest = refs[index.clamp(0, refs.length - 1)];
        }
      }
    }
    if (closest != null) {
      widget.cache.reference = Map.of(closest);
      widget.onPosition(closest);
    }
    return closest;
  }

  double get _visibleTopInset => widget.focusedReading ? 0 : widget.topInset;

  Json _cell(Json row) => asMap((row['cells'] as List).first);
  Json _verseReference(Json chapter, Json cell) => {
    ...asMap(chapter['reference']),
    'verse': cell['verse'],
    if (cell['verseEnd'] != null) 'verseEnd': cell['verseEnd'],
  };

  List<Json> _highlights(Json chapter, Json cell) {
    final verse = asInt(cell['verse']);
    final cellEnd = asInt(cell['verseEnd'], verse);
    final scope = AppScope.of(context);
    final showHighlightLabels = scope.eInk && !scope.eInkColor;
    final items = asMaps(chapter['highlights']);
    int endOf(Json item) => asInt(item['endVerse'], asInt(item['verse']));
    bool sameStyle(Json a, Json b) => a['styleId'] != null
        ? a['styleId'] == b['styleId']
        : b['styleId'] == null &&
              a['name'] == b['name'] &&
              a['color'] == b['color'];
    bool isWhole(Json item) => item['resourceId'] == null;
    bool hasLaterVisibleVerse(Json item) {
      var end = endOf(item);
      if (isWhole(item)) {
        // Expand over adjacent whole-verse records, including records for
        // verses absent from this translation.
        final candidates =
            items
                .where((next) => isWhole(next) && sameStyle(item, next))
                .toList()
              ..sort((a, b) => asInt(a['verse']).compareTo(asInt(b['verse'])));
        for (final next in candidates) {
          if (asInt(next['verse']) > end + 1) break;
          if (endOf(next) > end) end = endOf(next);
        }
      }
      for (final row in asMaps(asMap(chapter['chapter'])['rows'])) {
        final cells = row['cells'] as List? ?? [];
        if (cells.isEmpty || cells.first == null) continue;
        final next = asMap(cells.first);
        final nextVerse = asInt(next['verse']);
        if (nextVerse > cellEnd && nextVerse <= end) return true;
      }
      return false;
    }

    final bands = [
      for (final item in items)
        if ((isWhole(item) ? cellEnd : verse) >= asInt(item['verse']) &&
            verse <= endOf(item) &&
            (item['resourceId'] == null ||
                item['resourceId'] == widget.resource['id']))
          (
            item: item,
            start: verse == item['verse'] ? asInt(item['startWord']) : 0,
            end: verse == endOf(item) ? asInt(item['endWord'], 100000) : 100000,
          ),
    ];
    return [
      for (final band in _visibleBands(chapter, cell, bands))
        {
          'start': band.start,
          'end': band.end,
          'color': band.item['color'],
          'name': band.item['name'],
          // Label consecutive whole-verse records only at the end of the run.
          'label': showHighlightLabels && !hasLaterVisibleVerse(band.item),
        },
    ];
  }

  // Older chapter payloads could contain a whole-verse color underneath
  // several word colors. Resolve only overlapping bands when building text,
  // never in the painter. Keep the originals intact for precise edit actions.
  List<_HighlightBand> _visibleBands(
    Json chapter,
    Json cell,
    List<_HighlightBand> bands,
  ) {
    if (bands.length < 2) return bands;
    final ordered = [...bands]..sort((a, b) => a.start.compareTo(b.start));
    var overlap = false;
    for (var i = 1; i < ordered.length; i++) {
      if (ordered[i - 1].end >= ordered[i].start) {
        overlap = true;
        break;
      }
    }
    if (!overlap) return bands;

    final ref = _verseReference(chapter, cell);
    final words = _SelectedVerse(ref, chapter, cell).lastWord + 1;
    final owners = List<Json?>.filled(words, null);
    final widths = List<int?>.filled(words, null);
    late final rows = asMaps(asMap(chapter['chapter'])['rows']).map((row) {
      final source = _cell(row);
      return _SelectedVerse(_verseReference(chapter, source), chapter, source);
    }).toList();
    for (final band in bands) {
      final range = ReaderWordRange.fromMark(
        ref,
        band.item,
        asString(widget.resource['id']),
      );
      final width = range == null
          ? null
          : _markedWordCount(
              range,
              range.first.verse == range.last.verse ? const [] : rows,
            );
      final limit = (band.end + 1).clamp(0, words);
      for (var i = band.start.clamp(0, words); i < limit; i++) {
        final current = widths[i];
        if (owners[i] == null ||
            width != null && (current == null || width < current)) {
          owners[i] = band.item;
          widths[i] = width;
        }
      }
    }
    final result = <_HighlightBand>[];
    for (var start = 0; start < words;) {
      final item = owners[start];
      var end = start;
      while (end + 1 < words && identical(owners[end + 1], item)) {
        end++;
      }
      if (item != null) result.add((item: item, start: start, end: end));
      start = end + 1;
    }
    return result;
  }

  VersePassage _passage(Json chapter, Json row) {
    final cell = _cell(row), reference = _verseReference(chapter, _cell(row));
    return VersePassage(
      segments: cell['segments'] as List? ?? [],
      number:
          '${cell['verse']}${cell['verseEnd'] == null ? '' : '–${cell['verseEnd']}'}',
      highlights: _highlights(chapter, cell),
      onOpen: () => widget.onSelect(chapter, cell, reference),
      // A Strong span would win the tap before the paragraph can handle it.
      // Let whole verses and excerpts use the same hits as untagged words.
      onWord: widget.wordRange == null
          ? (word, position) => widget.onWord(reference, word, position)
          : null,
      onSelect: () => widget.onSelect(chapter, cell, reference),
      selected: widget.selectedKeys
          .split('|')
          .contains('${_key(reference)}:${reference['verseEnd'] ?? ''}'),
    );
  }

  Widget _bibleBlock(Json chapter, List<Json> rows, String id) {
    final passages = rows.map((row) => _passage(chapter, row)).toList();
    final heading = asString(_cell(rows.first)['heading']);
    final first = passages.first;
    final hasSourceLineBreak = verseHasSourceLineBreak(first.segments);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: hasSourceLineBreak ? 0 : 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (heading.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                heading,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 19 * widget.fontScale * 1.2,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          VerseText(
            key: _paragraphKeys.putIfAbsent(id, GlobalKey<VerseTextState>.new),
            selectable: false,
            segments: first.segments,
            passages: widget.versePerLine || hasSourceLineBreak
                ? null
                : passages,
            verseNumber: first.number,
            onVerseNumber: first.onOpen,
            onSelectVerse: first.onSelect,
            selected: first.selected,
            selectionMode: widget.selectionMode,
            wordSelection: true,
            onTextTap: (hit) {
              final range = widget.wordRange;
              if (hit != null && range != null) {
                final ref = _paragraphReferences[id]![hit.passage];
                if (range.containsAt(ref, hit.index)) {
                  return;
                }
              }
              widget.onDismissSelection();
            },
            onWord: first.onWord,
            fontSize: 19 * widget.fontScale,
            highlights: first.highlights,
            showHighlightLabels:
                AppScope.of(context).eInk && !AppScope.of(context).eInkColor,
            direction: widget.resource['direction'] == 'rtl'
                ? TextDirection.rtl
                : TextDirection.ltr,
          ),
        ],
      ),
    );
  }

  void _refreshEntries() {
    _references.clear();
    _paragraphReferences.clear();
    final entries = <_ReaderEntry>[
      _ReaderEntry('previous', () => _chapterBoundary(previous: true)),
    ];
    for (final chapter in _chapters) {
      final chapterReference = asMap(chapter['reference']);
      final reference = <String, dynamic>{
        'book': chapterReference['book'],
        'chapter': chapterReference['chapter'],
      };
      final works = asMap(chapter['referenceResources']);
      final chapterKey = _key(reference);
      final usedVerses = <int>{};
      void add(String id, Widget Function() builder, [Json? ref]) {
        if (ref != null) _references[id] = ref;
        entries.add(_ReaderEntry(id, builder, ref));
      }

      Json? anchor(int verse) =>
          usedVerses.add(verse) ? {...reference, 'verse': verse} : null;
      add(
        '$chapterKey:heading',
        () => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 12),
          child: Text(
            asString(chapter['fullTitle']),
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontSize: 19 * widget.fontScale * 1.4, height: 1.35),
          ),
        ),
        reference,
      );
      if (widget.resource['kind'] == 'bible') {
        if (asMap(chapter['chapter'])['empty'] == true) {
          add(
            '$chapterKey:empty',
            () => const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Dieses Werk enthält keinen Text für dieses Kapitel.',
              ),
            ),
          );
        }
        final groups = <List<Json>>[];
        for (final row in asMaps(asMap(chapter['chapter'])['rows'])) {
          final cells = row['cells'] as List? ?? [];
          if (cells.isEmpty || cells.first == null) continue;
          if (widget.versePerLine ||
              groups.isEmpty ||
              verseHasSourceLineBreak(_cell(row)['segments']) ||
              verseHasSourceLineBreak(_cell(groups.last.last)['segments']) ||
              asString(_cell(row)['heading']).isNotEmpty) {
            groups.add([]);
          }
          groups.last.add(row);
        }
        for (final rows in groups) {
          final ref = _verseReference(chapter, _cell(rows.first));
          final id = '$chapterKey:verse:${ref['verse']}';
          _paragraphReferences[id] = [
            for (final row in rows) _verseReference(chapter, _cell(row)),
          ];
          add(id, () => _bibleBlock(chapter, rows, id), ref);
        }
      }
      var index = 0;
      for (final entry in asMaps(works['commentaries'])) {
        final ref = {
          ...reference,
          if (entry['verseStart'] != null) 'verse': entry['verseStart'],
        };
        add(
          '$chapterKey:comment:${index++}',
          () => Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextButton(
                  onPressed: () => widget.onReference(ref),
                  child: Text(referenceLabel(ref)),
                ),
                if (entry['title'] != null)
                  Text(
                    asString(entry['title']),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 19 * widget.fontScale * 1.2,
                      height: 1.4,
                    ),
                  ),
                HtmlContent(
                  html: asString(entry['bodyHtml']),
                  textStyle: readingTextStyle(
                    context,
                    fontScale: widget.fontScale,
                  ),
                  scalableListMarkers: true,
                  onTapUrl: _openCommentaryLink,
                ),
              ],
            ),
          ),
          anchor(asInt(entry['verseStart'], 1)),
        );
      }
      for (final entry in asMaps(works['crossReferences'])) {
        final target = {
          'book': entry['toBook'],
          'chapter': entry['toChapter'],
          'verse': entry['toVerse'],
          if (entry['toVerseEnd'] != entry['toVerse'])
            'verseEnd': entry['toVerseEnd'],
        };
        add(
          '$chapterKey:cross:${index++}',
          () => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Vers ${entry['fromVerse']} → ${referenceLabel(target)}',
            ),
            onTap: () => widget.onReference(target),
          ),
          anchor(asInt(entry['fromVerse'], 1)),
        );
      }
      if (asMaps(chapter['documentAnchors']).isNotEmpty) {
        add(
          '$chapterKey:notes',
          () => ExpansionTile(
            title: const Text('Eigene Notizen und Dokumente zu diesem Kapitel'),
            children: [
              for (final document in asMaps(chapter['documentAnchors']))
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(asString(document['title'])),
                  onTap: () =>
                      AppScope.of(context)
                          .open('/notes/${document['documentId']}'),
                ),
            ],
          ),
        );
      }
    }
    entries.add(_ReaderEntry('next', () => _chapterBoundary(previous: false)));
    _entries = entries;
    _paragraphKeys.removeWhere(
      (id, _) => !_paragraphReferences.containsKey(id),
    );
    _anchorKey ??= _targetKey(widget.reference) ?? entries.first.id;
  }

  Widget _chapterBoundary({required bool previous}) {
    final edge = previous ? _chapters.first : _chapters.last;
    final target = asMap(
      asMap(edge['navigation'])[previous ? 'previous' : 'next'],
    );
    final error = _chapterLoadErrors[previous] ?? (previous ? null : _error);
    return Column(
      children: [
        if (error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text(error)),
        if (_loadingPrevious == previous)
          const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          ),
        if (target.isNotEmpty)
          TextButton.icon(
            onPressed: _loading ? null : () => _load(previous),
            icon: Icon(previous ? Icons.expand_less : Icons.expand_more),
            label: Text(previous ? 'Vorheriges Kapitel' : 'Nächstes Kapitel'),
          ),
      ],
    );
  }

  Future<bool> _openCommentaryLink(String url) async {
    final scope = AppScope.of(context);
    final uri = scope.api.origin.resolve(url);
    if (['http', 'https'].contains(uri.scheme) &&
        uri.origin == scope.api.origin.origin) {
      if (!RegExp(r'^/[GH]\d+$').hasMatch(uri.path) &&
          RegExp(r'^/[1-3]?[A-Za-zÄÖÜäöüß]+\d+(?:,\d+(?:-\d+)?)?$')
              .hasMatch(uri.path)) {
        widget.onReferenceText(Uri.decodeComponent(uri.path.substring(1)));
      } else {
        await scope.open('${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}');
      }
      return true;
    }
    if (!['http', 'https', 'mailto'].contains(uri.scheme)) return false;
    if (await confirmAction(context, 'Externen Link öffnen?', uri.toString())) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return true;
  }

  Widget _item(int index) {
    final entry = _entries[index];
    return _ReaderViewportItem(
      key: ValueKey(entry.id),
      id: entry.id,
      visible: _visible,
      child: entry.builder(),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final previousWidth = widget.cache.viewportWidth;
      widget.cache.viewportWidth = constraints.maxWidth;
      if (!widget.active &&
          previousWidth != null &&
          previousWidth != constraints.maxWidth) {
        widget.cache.reference = null;
      }
      if (widget.active &&
          previousWidth != null &&
          previousWidth != constraints.maxWidth) {
        // Settings flush before changing the split; didChangeMetrics captures
        // window resizes before layout. Reuse their verse, never an old pixel
        // offset or transforms from a tree that is currently being laid out.
        final reference = Map<String, dynamic>.of(
          widget.cache.reference ?? widget.reference,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) => align(reference));
      }
      final content = _buildContent(context);
      if (widget.resource['kind'] != 'bible') return content;
      return ReaderWordSelector(
        paragraphs: _paragraphKeys,
        visible: _visible.keys,
        references: _paragraphReferences,
        scroll: _scroll,
        topInset: _visibleTopInset,
        enabled: widget.active,
        onBlankTap: widget.selectionMode || widget.wordRange != null
            ? widget.onDismissSelection
            : null,
        range: widget.wordRange,
        savedMarkAt: widget.savedMarkAt,
        onChange: widget.onWords,
        child: content,
      );
    },
  );

  Future<void> refreshMarkChapters(Set<(int, int)> chapters) async {
    if (chapters.isEmpty) return;
    final generation = _generation;
    final replacements = await Future.wait([
      for (final (book, chapter) in chapters)
        _fetch({'book': book, 'chapter': chapter}),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      for (final chapter in replacements) {
        final key = _key(asMap(chapter['reference']));
        final index = _chapters.indexWhere(
          (item) => _key(asMap(item['reference'])) == key,
        );
        if (index >= 0) _chapters[index] = chapter;
      }
      _refreshEntries();
    });
  }

  Future<void> refreshHighlights({
    required int pollGeneration,
    required bool Function() canApply,
    required VoidCallback onChanged,
  }) async {
    if (!widget.active) return;
    final reference = widget.cache.reference ?? widget.reference;
    final book = asInt(reference['book']);
    final number = asInt(reference['chapter']);
    bool matchesChapter(Json data) {
      final reference = asMap(data['reference']);
      return asInt(reference['book']) == book &&
          asInt(reference['chapter']) == number;
    }

    final chapter = _chapters.where(matchesChapter).firstOrNull;
    final request = (book, number, pollGeneration);
    if (chapter == null || !_highlightRequests.add(request)) return;
    final generation = _generation;
    try {
      // Mutation readbacks must never reuse a poll that started before the write.
      final response = await _requestChapter(reference);
      final marks = response['highlights'];
      if (!mounted ||
          !widget.active ||
          generation != _generation ||
          !canApply() ||
          !_chapters.any((current) => identical(current, chapter)) ||
          !matchesChapter(response) ||
          marks is! List ||
          jsonEncode(marks) == jsonEncode(chapter['highlights'])) {
        return;
      }
      setState(() {
        chapter['highlights'] = marks;
        if (matchesChapter(widget.initial)) {
          widget.initial['highlights'] = marks;
        }
        _highlightRevision++;
      });
      onChanged();
    } catch (_) {
      // Keep the last confirmed markings during a temporary read failure.
    } finally {
      _highlightRequests.remove(request);
    }
  }

  Widget _buildContent(BuildContext context) {
    // Tab activation and local saves do not change the chapter's presentation.
    // Keep the lazy sliver tree (and its shaped paragraphs) across those updates.
    // Data replacements, reading preferences and inherited presentation changes
    // still invalidate it; callbacks read the current widget when invoked.
    final inputs = (
      _entries,
      _highlightRevision,
      _anchorKey,
      _loadingPrevious,
      _chapterLoadErrors[true],
      _chapterLoadErrors[false],
      _error,
      widget.topInset,
      widget.fontScale,
      widget.versePerLine,
      widget.selectionMode,
      widget.wordRange != null,
      widget.selectedKeys,
      widget.resource['direction'],
      Theme.of(context),
      MediaQuery.textScalerOf(context),
      Directionality.of(context),
      Localizations.maybeLocaleOf(context),
      AppScope.of(context).eInk,
    );
    if (_content != null && _contentInputs == inputs) return _content!;
    _contentInputs = inputs;
    return _content = _createContent(context);
  }

  Widget _createContent(BuildContext context) {
    if (_chapters.isEmpty) {
      return Center(
        child: _error == null
            ? const CircularProgressIndicator()
            : TextButton.icon(
                onPressed: () => align(_requestedReference ?? widget.reference),
                icon: const Icon(Icons.refresh),
                label: Text('Erneut laden: $_error'),
              ),
      );
    }
    var anchor = _entries.indexWhere((entry) => entry.id == _anchorKey);
    if (anchor < 0) anchor = 0;
    return Column(
      children: [
        Expanded(
          child: ReadingScroll(
            onFocusChanged: (value) {
              if (widget.active &&
                  !widget.selectionMode &&
                  widget.wordRange == null) {
                widget.onReadingFocusChanged(value);
              }
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: Scrollbar(
                controller: _scroll,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final height = constraints.maxHeight;
                    final topInset = widget.topInset.clamp(0.0, height);
                    final bottomInset = MediaQuery.paddingOf(context).bottom;
                    return CustomScrollView(
                      key: _viewport,
                      controller: _scroll,
                      center: _center,
                      anchor: height == 0 ? 0 : topInset / height,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(280),
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(20, topInset, 20, 0),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, index) => _item(anchor - 1 - index),
                              childCount: anchor,
                              addAutomaticKeepAlives: false,
                            ),
                          ),
                        ),
                        SliverPadding(
                          key: _center,
                          padding: EdgeInsets.fromLTRB(20, 0, 20, bottomInset),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, index) => _item(anchor + index),
                              childCount: _entries.length - anchor,
                              addAutomaticKeepAlives: false,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Registration follows the viewport child's lifetime, so position capture scans
/// mounted rows only, even after reading hundreds of chapters.
class _ReaderViewportItem extends StatefulWidget {
  const _ReaderViewportItem({
    super.key,
    required this.id,
    required this.visible,
    required this.child,
  });
  final String id;
  final Map<String, BuildContext> visible;
  final Widget child;
  @override
  State<_ReaderViewportItem> createState() => _ReaderViewportItemState();
}

class _ReaderViewportItemState extends State<_ReaderViewportItem> {
  @override
  Widget build(BuildContext context) {
    widget.visible[widget.id] = context;
    return widget.child;
  }

  @override
  void dispose() {
    if (identical(widget.visible[widget.id], context)) {
      widget.visible.remove(widget.id);
    }
    super.dispose();
  }
}
