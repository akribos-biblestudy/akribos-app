import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import 'offline_resource_manager.dart';

/// Lets the current account download, inspect and remove its offline works.
class OfflineResourcesScreen extends StatefulWidget {
  const OfflineResourcesScreen({
    super.key,
    required this.manager,
    this.onChanged,
    this.onReadOffline,
  });

  final OfflineResourceManager manager;
  final VoidCallback? onChanged;
  final VoidCallback? onReadOffline;

  @override
  State<OfflineResourcesScreen> createState() => _OfflineResourcesScreenState();
}

class _OfflineResourcesScreenState extends State<OfflineResourcesScreen> {
  List<Json> _available = [];
  Map<String, Json> _saved = {};
  bool _loading = true;
  bool _busy = false;
  final Set<String> _selected = {};
  String? _downloadTitle;
  String? _downloadStatus;
  double? _downloadFraction;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(OfflineResourcesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.manager, widget.manager)) {
      _available = [];
      _saved = {};
      _error = null;
      _busy = false;
      _selected.clear();
      _clearDownloadProgress();
      _refresh();
    }
  }

  Future<Map<String, Json>> _readSaved(OfflineResourceManager manager) async {
    final result = <String, Json>{};
    for (final id in await manager.store.ids()) {
      final resource = await manager.store.readResource(id);
      if (resource != null) result[id] = resource;
    }
    return result;
  }

  bool _current(int generation) => mounted && generation == _generation;

  bool _identityValid(OfflineResourceManager manager) {
    return manager.isCurrentAccount;
  }

  Future<void> _refresh() async {
    final generation = ++_generation;
    final manager = widget.manager;
    setState(() {
      _loading = true;
      _error = null;
    });
    var savedIds = <String>[];
    var reconciled = false;
    try {
      if (!_identityValid(manager)) {
        throw const ApiException('Das Konto hat sich geändert.');
      }
      savedIds = await manager.store.ids();
      final available = await manager.reconcile();
      reconciled = true;
      final verifiedSaved = await _readSaved(manager);
      if (!_current(generation)) return;
      if (savedIds.length != verifiedSaved.length ||
          savedIds.any((id) => !verifiedSaved.containsKey(id))) {
        widget.onChanged?.call();
      }
      setState(() {
        _available = available;
        _saved = verifiedSaved;
        _pruneSelection();
      });
    } catch (error) {
      if (!_current(generation)) return;
      var after = <String, Json>{};
      var available = <Json>[];
      if (_identityValid(manager)) {
        try {
          after = await _readSaved(manager);
        } catch (_) {
          // Leave the list empty if local state cannot be verified.
        }
        try {
          available = await manager.catalog();
        } catch (_) {
          // A failed v1 catalog must not invent any available works.
        }
      }
      if (!_current(generation)) return;
      if (reconciled ||
          savedIds.length != after.length ||
          savedIds.any((id) => !after.containsKey(id))) {
        widget.onChanged?.call();
      }
      setState(() {
        _available = _identityValid(manager) ? available : [];
        _saved = _identityValid(manager) ? after : {};
        _pruneSelection();
        _error = error;
      });
    } finally {
      if (_current(generation)) setState(() => _loading = false);
    }
  }

  void _pruneSelection() {
    _selected.removeWhere(
      (id) =>
          _saved.containsKey(id) ||
          !_available.any((resource) => resource['id'] == id),
    );
  }

  Future<void> _change(String id, {required bool remove}) async {
    if (_busy || _loading) return;
    final manager = widget.manager;
    final generation = _generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Json? downloaded;
      if (remove) {
        await manager.remove(id);
      } else {
        downloaded = await _download(manager, id, generation);
      }
      if (!_current(generation)) return;
      if (!_identityValid(manager)) {
        throw const ApiException('Das Konto hat sich geändert.');
      }
      setState(() {
        if (downloaded == null) {
          _saved.remove(id);
        } else {
          _saved[id] = downloaded;
          _selected.remove(id);
        }
      });
      widget.onChanged?.call();
    } catch (error) {
      if (_current(generation)) {
        setState(() {
          if (!_identityValid(manager)) {
            _available = [];
            _saved = {};
            _selected.clear();
          }
          _error = error;
        });
      }
    } finally {
      if (_current(generation)) {
        setState(() {
          _clearDownloadProgress();
          _busy = false;
        });
      }
    }
  }

  Future<void> _downloadSelection() async {
    if (_busy || _loading || _selected.isEmpty) return;
    final manager = widget.manager;
    final generation = _generation;
    final ids = _selected.toList();
    final failures = <String>[];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      for (var i = 0; i < ids.length; i++) {
        if (!_current(generation) || !_identityValid(manager)) break;
        final id = ids[i];
        final resource = _available
            .where((item) => item['id'] == id)
            .firstOrNull;
        if (resource == null) continue;
        final title = _resourceTitle(resource, id);
        try {
          final downloaded = await _download(
            manager,
            id,
            generation,
            position: '${i + 1} von ${ids.length}',
          );
          if (!_current(generation)) return;
          if (!_identityValid(manager)) break;
          setState(() {
            _saved[id] = downloaded;
            _selected.remove(id);
          });
          widget.onChanged?.call();
        } catch (error) {
          failures.add('$title: ${_errorMessage(error)}');
          if (!_identityValid(manager)) break;
        }
      }
      if (_current(generation) && failures.isNotEmpty) {
        setState(() => _error = ApiException(failures.join('\n')));
      }
    } finally {
      if (_current(generation)) {
        setState(() {
          if (!_identityValid(manager)) {
            _available = [];
            _saved = {};
            _selected.clear();
          }
          _clearDownloadProgress();
          _busy = false;
        });
      }
    }
  }

  String _resourceTitle(Json resource, String id) =>
      asString(resource['selectionTitle'], asString(resource['name'], id));

  void _clearDownloadProgress() {
    _downloadTitle = null;
    _downloadStatus = null;
    _downloadFraction = null;
  }

  Future<Json> _download(
    OfflineResourceManager manager,
    String id,
    int generation, {
    String? position,
  }) {
    final title = _resourceTitle(
      _available.firstWhere((resource) => resource['id'] == id),
      id,
    );
    final updates = Stopwatch()..start();
    var lastReceived = 0;
    setState(() {
      _downloadTitle = position == null ? title : '$position · $title';
      _downloadStatus = 'Freigabe wird geprüft';
      _downloadFraction = null;
    });
    return manager.download(
      id,
      onProgress: (received, total) {
        if (!_current(generation) || !_identityValid(manager)) return;
        if (lastReceived != 0 &&
            received != total &&
            updates.elapsedMilliseconds < 100) {
          return;
        }
        lastReceived = received;
        updates.reset();
        setState(() {
          final fraction = total == null ? null : received / total;
          _downloadFraction = fraction;
          _downloadStatus = fraction == null
              ? received == 0
                    ? 'Download startet'
                    : '${_formatReceived(received)} empfangen'
              : '${(fraction * 100).floor()} % empfangen';
        });
      },
      onSaving: () {
        if (!_current(generation) || !_identityValid(manager)) return;
        setState(() {
          if (_downloadFraction != null) _downloadFraction = 1;
          _downloadStatus = 'Werk wird geprüft und gespeichert';
        });
      },
    );
  }

  String _formatReceived(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${bytes ~/ 1024} KiB';
    final value = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return '${value.replaceAll('.', ',')} MiB';
  }

  String _errorMessage(Object error) => error is ApiException
      ? error.message
      : 'Die Offline-Werke konnten nicht aktualisiert werden. Bitte erneut versuchen.';

  @override
  Widget build(BuildContext context) {
    final resources = <String, Json>{
      for (final resource in _available) asString(resource['id']): resource,
      for (final entry in _saved.entries)
        if (!_available.any((resource) => resource['id'] == entry.key))
          entry.key: entry.value,
    };
    final downloadable = _available
        .where((resource) => !_saved.containsKey(resource['id']))
        .map((resource) => asString(resource['id']))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Offline-Werke')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_downloadTitle != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _downloadTitle!,
                        style: Theme.of(context).textTheme.titleSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      if (_downloadFraction case final fraction?) ...[
                        LinearProgressIndicator(
                          value: fraction,
                          semanticsLabel: 'Downloadfortschritt',
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        _downloadStatus!,
                        key: const ValueKey('offline-download-status'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Lade freigegebene Werke auf dieses Gerät herunter, um sie ohne Internet zu lesen.',
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _loading || _busy ? null : _refresh,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Freigaben aktualisieren'),
                      ),
                    ),
                    if (widget.onReadOffline != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: !_loading && !_busy && _saved.isNotEmpty
                              ? widget.onReadOffline
                              : null,
                          icon: const Icon(Icons.menu_book_outlined),
                          label: const Text('Offline lesen'),
                        ),
                      ),
                    ],
                    if (downloadable.isNotEmpty) ...[
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Alle verfügbaren Werke auswählen'),
                        value: downloadable.every(_selected.contains),
                        onChanged: _loading || _busy
                            ? null
                            : (checked) => setState(() {
                                if (checked == true) {
                                  _selected.addAll(downloadable);
                                } else {
                                  _selected.clear();
                                }
                              }),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.icon(
                          onPressed: _loading || _busy || _selected.isEmpty
                              ? null
                              : _downloadSelection,
                          icon: const Icon(Icons.download_outlined),
                          label: Text(
                            'Auswahl herunterladen (${_selected.length})',
                          ),
                        ),
                      ),
                    ],
                    if (_downloadTitle == null && (_loading || _busy)) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _errorMessage(_error!),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    if (!_loading && resources.isEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        _error == null
                            ? 'Zurzeit sind keine Werke für die Offline-Nutzung freigegeben.'
                            : 'Keine gespeicherten Werke verfügbar.',
                      ),
                    ],
                    for (final entry in resources.entries) ...[
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!_saved.containsKey(entry.key) &&
                                  downloadable.contains(entry.key))
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    asString(
                                      entry.value['selectionTitle'],
                                      asString(entry.value['name'], entry.key),
                                    ),
                                  ),
                                  value: _selected.contains(entry.key),
                                  onChanged: _loading || _busy
                                      ? null
                                      : (checked) => setState(() {
                                          if (checked == true) {
                                            _selected.add(entry.key);
                                          } else {
                                            _selected.remove(entry.key);
                                          }
                                        }),
                                )
                              else
                                Text(
                                  asString(
                                    entry.value['selectionTitle'],
                                    asString(entry.value['name'], entry.key),
                                  ),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              const SizedBox(height: 4),
                              Text(
                                _saved.containsKey(entry.key)
                                    ? 'Auf diesem Gerät gespeichert'
                                    : 'Zum Download verfügbar',
                              ),
                              const SizedBox(height: 8),
                              if (_saved.containsKey(entry.key))
                                OutlinedButton.icon(
                                  onPressed: _loading || _busy
                                      ? null
                                      : () => _change(entry.key, remove: true),
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('Entfernen'),
                                )
                              else
                                FilledButton.tonalIcon(
                                  onPressed: _loading || _busy
                                      ? null
                                      : () => _change(entry.key, remove: false),
                                  icon: const Icon(Icons.download_outlined),
                                  label: const Text('Herunterladen'),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
