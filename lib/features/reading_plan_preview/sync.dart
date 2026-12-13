import 'dart:math';

import 'plan.dart';

typedef PlanJson = Map<String, dynamic>;
typedef PlanTransport = Future<dynamic> Function(PlanJson request);

String _clientId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// The wire format uses portion indices. Native v1 storage uses elapsed calendar
/// days instead. Weekends, short ranges and non-daily schedules leave gaps.
PlanJson toAccountPlan(Plan plan) {
  final sessions = plan.sessions();
  final done = <int>[];
  final completedAt = <String, String>{};
  for (final (i, session) in sessions.indexed) {
    if (!plan.done.contains(session.day)) continue;
    done.add(i);
    final at = plan.readAt(session.day);
    if (at != null) completedAt['$i'] = at.toUtc().toIso8601String();
  }
  return {
    ...(plan.encode()..remove('readAt')),
    'start': plan.start.toIso8601String().split('T').first,
    'done': done,
    'completedAt': completedAt,
    'selected': max(0, plan.nextIndex),
  };
}

Plan fromAccountPlan(PlanJson data) {
  final plan = Plan.restore({...data, 'done': <int>[]});
  final sessions = plan.sessions();
  final at = data['completedAt'] as Map? ?? {};
  final days = <int>[];
  final times = <String, String>{};
  for (final i in (data['done'] as List).cast<int>()) {
    final day = sessions[i].day;
    days.add(day);
    if (at['$i'] case final String time) times['$day'] = time;
  }
  return Plan.restore({...data, 'done': days, 'readAt': times});
}

class PlanQueue {
  PlanQueue(PlanJson? data)
    : client = data?['client'] ?? _clientId(),
      revision = data?['revision'],
      after = data?['after'] ?? 0,
      pending = (data?['pending'] as List? ?? []).cast<PlanJson>().toList();
  final String client;
  int? revision;
  int after;
  final List<PlanJson> pending;

  void add(Plan plan, {bool imported = false}) {
    pending.add({
      'kind': 'add',
      'plan': toAccountPlan(plan),
      'imported': imported,
    });
  }

  void importPlans(List<Plan> plans, String? selected) {
    for (final plan in [
      ...plans.where((p) => p.id == selected),
      ...plans.where((p) => p.id != selected),
    ]) {
      add(plan, imported: true);
    }
  }

  PlanJson encode() => {
    'client': client,
    'revision': revision,
    'after': after,
    'pending': pending,
  };
  PlanJson request(String owner) {
    // Isolate creates, which may contain a lifetime of checkmarks.
    final firstAdd = pending.indexWhere((c) => c['kind'] == 'add');
    final count = firstAdd < 0
        ? 64
        : firstAdd == 0
        ? 1
        : min(64, firstAdd);
    return {
      'owner': owner,
      'client': client,
      'after': after,
      'revision': revision,
      'changes': pending.take(count).toList(),
    };
  }

  // Changes made during a request already exist in local storage. Keep that
  // optimistic state until the server has seen the entire queue.
  ({List<Plan> plans, String? active})? accept(PlanJson sent, PlanJson reply) {
    final through = reply['through'] as int;
    final next = reply['revision'] as int;
    if (reply['owner'] != sent['owner'] ||
        sent['after'] != after ||
        through < after + (sent['changes'] as List).length ||
        through > after + pending.length ||
        next < (revision ?? 0)) {
      throw const FormatException('Unerwartete Antwort beim Abgleich.');
    }
    if (reply['library'] == null) {
      if (through != after ||
          revision != next ||
          (sent['changes'] as List).isNotEmpty) {
        throw const FormatException('Unvollständige Antwort beim Abgleich.');
      }
      return null;
    }
    final library = reply['library'] as PlanJson;
    final plans = (library['plans'] as List)
        .cast<PlanJson>()
        .map(fromAccountPlan)
        .toList();
    final selected = library['active'] as String?;
    pending.removeRange(0, through - after);
    after = through;
    revision = next;
    return pending.isEmpty ? (plans: plans, active: selected) : null;
  }
}
