import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../reader/reader_local_store.dart';
import 'plan.dart';
import 'sync.dart';

/// Immediate local reads and durable, account-bound changes for network sync.
class PlanShelf extends ChangeNotifier {
  PlanShelf(
    this.origin,
    this.owner, {
    this.transport,
    this.storage = const FlutterSecureStorage(),
  }) : key =
           'akribos.review.plans.v1.${ReaderLocalStore(origin: origin, userId: owner).scopeKey}' {
    ready = _restore();
  }
  final Uri origin;
  final PlanTransport? transport;
  PlanQueue? _queue;
  Future<void>? _syncing;
  bool _requested = false;
  bool offline = false;
  bool hasGuestPlans = false;
  bool get pending => _queue?.pending.isNotEmpty ?? false;
  bool get connected => _queue != null;
  bool get syncing => _syncing != null;
  final FlutterSecureStorage storage;
  final String? owner;
  final String key;
  late final Future<void> ready;
  final plans = <Plan>[];
  String? selectedId, problem;
  bool loaded = false, _disposed = false;
  static final _pending = <String, Future<void>>{};

  Plan? byId(String? id) => plans.where((plan) => plan.id == id).firstOrNull;
  Plan? get current {
    bool active(Plan plan) =>
        !plan.paused &&
        plan.nextIndex >= 0 &&
        !plan.dateAt(plan.sessions().first.day).isAfter(DateTime.now());
    final chosen = byId(selectedId);
    return chosen != null && active(chosen)
        ? chosen
        : plans.where(active).firstOrNull;
  }

  Future<void> _restore() async {
    try {
      await _pending[key];
      final raw = await storage.read(key: key);
      PlanJson? state;
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final restored = (data['plans'] as List)
            .map((value) => Plan.restore(Map<String, dynamic>.from(value)))
            .toList();
        plans.addAll(restored);
        selectedId = data['selected'];
        state = data['sync'] as PlanJson?;
      }
      if (_disposed) return;
      if (owner != null && transport != null) {
        _queue = PlanQueue(state);
        if (state == null) {
          _queue!.importPlans(plans, selectedId);
          if (plans.isNotEmpty) await _persist();
        }
        final guest = PlanShelf(origin, null, storage: storage);
        await guest.ready;
        hasGuestPlans = guest.plans.isNotEmpty;
        guest.dispose();
      }
      loaded = true;
    } catch (_) {
      problem = 'Die Lesepläne auf diesem Gerät konnten nicht geladen werden.';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> add(Plan plan) => _change(() {
    if (byId(plan.id) != null) return;
    plans.insert(0, plan);
    selectedId = plan.id;
    _queue?.add(plan);
  });

  Future<void> select(String id) => _change(() {
    if (byId(id) == null || id == selectedId) return;
    _select(id);
  });
  void _select(String id) {
    selectedId = id;
    _queue?.pending.add({'kind': 'select', 'id': id});
  }

  Future<void> pause(String id, bool paused) => _change(() {
    final plan = byId(id);
    if (plan == null || plan.paused == paused) return;
    plan.paused = paused;
    _queue?.pending.add({'kind': 'pause', 'id': id, 'paused': paused});
    if (!paused) _select(id);
  });

  Future<void> mark(String id, int day, bool done) => _change(() {
    final plan = byId(id);
    if (plan == null || plan.done.contains(day) == done) return;
    final index = plan.sessions().indexWhere((s) => s.day == day);
    if (index < 0) return;
    plan.setDone(day, done);
    _queue?.pending.add({
      'kind': 'mark',
      'id': id,
      'index': index,
      'at': plan.readAt(day)?.toUtc().toIso8601String(),
    });
  });

  Future<void> takeGuest() async {
    await ready;
    if (_disposed || !loaded || !connected || !hasGuestPlans) return;
    final guest = PlanShelf(origin, null, storage: storage);
    try {
      await guest.ready;
      if (!guest.loaded || _disposed) return;
      await _change(() {
        final incoming = guest.plans.where((p) => byId(p.id) == null).toList();
        _queue!.importPlans(incoming, guest.selectedId);
        plans.addAll(incoming);
        selectedId ??= guest.selectedId ?? plans.firstOrNull?.id;
      });
      if (problem != null || _disposed) return;
      await guest._change(() {
        guest.plans.clear();
        guest.selectedId = null;
      });
      hasGuestPlans = guest.problem != null;
      if (!_disposed) notifyListeners();
    } finally {
      guest.dispose();
    }
  }

  Future<void> _change(void Function() update) async {
    await ready;
    if (!loaded || _disposed) return;
    update();
    await _persist();
    if (connected && !_disposed) unawaited(refresh());
  }

  Future<void> refresh() async {
    await ready;
    if (_disposed || !loaded || !connected) return;
    _requested = true;
    if (_syncing != null) return _syncing!;
    _syncing = _flush();
    try {
      await _syncing;
    } finally {
      _syncing = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _flush() async {
    final queue = _queue!;
    try {
      while (!_disposed && _requested) {
        _requested = false;
        await _pending[key];
        if (_disposed) return;
        final sent = queue.request(owner!);
        final data = await transport!(sent);
        if (_disposed) return;
        final library = queue.accept(sent, data as PlanJson);
        if (library != null) {
          plans
            ..clear()
            ..addAll(library.plans);
          selectedId = library.active;
        }
        offline = false;
        if (data['library'] != null || problem != null) await _persist();
        if (pending) _requested = true;
      }
    } catch (_) {
      offline = true;
    }
  }

  Future<void> _persist() async {
    final value = jsonEncode({
      'selected': selectedId,
      if (_queue != null) 'sync': _queue!.encode(),
      'plans': plans.map((p) => p.encode()).toList(),
    });
    final prior = _pending[key];
    final write = () async {
      try {
        await prior;
      } catch (_) {
        /* A newer complete snapshot can persist. */
      }
      await storage.write(key: key, value: value);
    }();
    _pending[key] = write;
    if (!_disposed) notifyListeners();
    try {
      await write;
      if (identical(_pending[key], write)) problem = null;
    } catch (_) {
      if (identical(_pending[key], write)) {
        problem = 'Dieser Stand konnte auf dem Gerät nicht gesichert werden.';
      }
    } finally {
      if (identical(_pending[key], write)) _pending.remove(key);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
