import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../reader/reader_local_store.dart';
import 'plan.dart';

/// Review-build fixture only. Plans never leave this server/account's device scope.
class PlanShelf extends ChangeNotifier {
  PlanShelf(
    Uri origin,
    this.owner, {
    this.storage = const FlutterSecureStorage(),
  }) : key =
           'akribos.review.plans.v1.${ReaderLocalStore(origin: origin, userId: owner).scopeKey}' {
    ready = _restore();
  }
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
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final restored = (data['plans'] as List)
            .map((value) => Plan.restore(Map<String, dynamic>.from(value)))
            .toList();
        plans.addAll(restored);
        selectedId = data['selected'];
      }
      loaded = true;
    } catch (_) {
      problem = 'Die Lesepläne auf diesem Gerät konnten nicht geladen werden.';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> change(void Function() update) async {
    await ready;
    if (!loaded || _disposed) return;
    update();
    final value = jsonEncode({
      'selected': selectedId,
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
    notifyListeners();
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
