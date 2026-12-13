import 'dart:async';
import 'dart:convert';

import 'package:akribos_app/features/reading_plan_preview/plan.dart';
import 'package:akribos_app/features/reading_plan_preview/shelf.dart';
import 'package:akribos_app/features/reading_plan_preview/sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final uri = Uri.parse('https://reader.example');
  Plan sample() =>
      Plan('Freie Tage', 0, 20, 2, 'Wochen', true, DateTime(2026, 1, 3))
        ..weekdays = {6, 7};
  final at = DateTime.utc(2026, 1, 10, 14, 30);
  PlanJson result(PlanJson sent, List<Plan> plans, {String? owner}) => {
    'owner': owner ?? sent['owner'],
    'through': (sent['after'] as int) + (sent['changes'] as List).length,
    'revision': (sent['revision'] as int? ?? 0) + 1,
    'library': {
      'plans': plans.map(toAccountPlan).toList(),
      'active': plans.firstOrNull?.id,
    },
  };
  test(
    'wire ordinals preserve skipped weekdays, undated ticks and UTC history',
    () {
      final p = sample()
        ..setDone(7, true, at: at)
        ..setDone(8, true);
      final data = toAccountPlan(p);
      expect(data['start'], '2026-01-03');
      expect(data['done'], [2, 3]);
      expect(data.containsKey('readAt'), isFalse);
      data['completedAt'].remove('3');
      final restored = fromAccountPlan(jsonDecode(jsonEncode(data)));
      expect(restored.done, [7, 8]);
      expect(restored.readAt(7)?.toUtc(), at);
      expect(restored.readAt(8), isNull);
    },
  );
  test('old account migrates once, survives restart offline and accepts web removal', () async {
    final old = PlanShelf(uri, 'one');
    final p = sample()..setDone(7, true, at: at);
    await old.add(p);
    old.dispose();
    final requests = <PlanJson>[];
    final offline = PlanShelf(
      uri,
      'one',
      transport: (data) async {
        requests.add(data);
        throw StateError('offline');
      },
    );
    await offline.refresh();
    expect(offline.offline, isTrue);
    await offline.mark(p.id, 7, false);
    await offline.refresh();
    expect(offline.pending, isTrue);
    offline.dispose();
    final server = sample()..id = p.id;
    final other = sample()..name = 'Vom Browser';
    final sent = <PlanJson>[];
    final account = PlanShelf(
      uri,
      'one',
      transport: (data) async {
        sent.add(data);
        return result(data, sent.length <= 2 ? [server, other] : [other]);
      },
    );
    await account.refresh();
    expect(sent.first['client'], requests.first['client']);
    expect(sent.first['changes'].single['imported'], true);
    expect(sent.first['changes'].single['plan']['done'], [2]);
    expect(sent[1]['changes'].single, {
      'kind': 'mark',
      'id': p.id,
      'at': null,
      'index': 2,
    });
    expect(account.plans.length, 2);
    expect(account.byId(p.id)!.done, isEmpty);
    await account.refresh();
    expect(sent.last['changes'], isEmpty);
    expect(account.byId(p.id), isNull);
    account.dispose();
  });
  test(
    'guest import requires a choice and never submits via another account',
    () async {
      final guest = PlanShelf(uri, null);
      final p = sample()..setDone(7, true, at: at);
      await guest.add(p);
      guest.dispose();
      final sent = <PlanJson>[];
      final account = PlanShelf(
        uri,
        'one',
        transport: (data) async {
          sent.add(data);
          return result(data, sent.length == 1 ? [] : [p]);
        },
      );
      await account.refresh();
      expect(account.hasGuestPlans, isTrue);
      expect(sent.single['changes'], isEmpty);
      await account.takeGuest();
      await account.refresh();
      expect(sent[1]['changes'].single['plan']['id'], p.id);
      expect(account.byId(p.id)?.readAt(7)?.toUtc(), at);
      expect(account.hasGuestPlans, isFalse);
      final other = PlanShelf(
        uri,
        'two',
        transport: (data) async => result(data, [p], owner: 'one'),
      );
      await other.refresh();
      expect(other.hasGuestPlans, isFalse);
      expect(other.plans, isEmpty);
      expect(other.offline, isTrue);
      account.dispose();
      other.dispose();
    },
  );
  test(
    'a change made during refresh stays queued until its own confirmation',
    () async {
      final old = PlanShelf(uri, 'one');
      final p = sample();
      await old.add(p);
      old.dispose();
      final started = Completer<void>(), resume = Completer<void>();
      final sent = <PlanJson>[];
      final account = PlanShelf(
        uri,
        'one',
        transport: (data) async {
          sent.add(data);
          if (sent.length == 1) {
            started.complete();
            await resume.future;
          } else {
            p.setDone(7, true, at: at);
          }
          return result(data, [p]);
        },
      );
      final run = account.refresh();
      await started.future;
      await account.mark(p.id, 7, true);
      expect(account.plans.single.done, [7]);
      resume.complete();
      await run;
      expect(sent[1]['changes'].single['index'], 2);
      expect(account.plans.single.done, [7]);
      expect(account.pending, isFalse);
      account.dispose();
    },
  );
}
