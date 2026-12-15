import 'dart:async';

import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/core/app_updates.dart';
import 'package:akribos_app/core/installed_version_header.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('de.akribos.app/updates');
  const header = 'x-akribos-installed-version';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AppUpdateController updates;
  late AppApi api;
  late FakeHttpAdapter adapter;
  late Dio dio;

  Map<String, Object> metadata(String version) => {
    'version': version,
    'build': '30',
    'packageName': 'de.akribos.app',
    'platform': 'android',
  };

  setUp(() {
    updates = AppUpdateController();
    adapter = FakeHttpAdapter((_) async => success({'protocolVersion': 1}));
    dio = Dio()
      ..httpClientAdapter = adapter
      ..interceptors.add(InstalledVersionHeader(updates));
    api = AppApi(
      server: 'https://akribos.test',
      dio: dio,
      cookies: CookieJar(),
    );
  });
  tearDown(() {
    api.dispose();
    updates.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'first bootstrap shares local metadata without waiting for Play',
    () async {
      final started = Completer<void>();
      final local = Completer<Object?>();
      final store = Completer<Object?>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) {
        if (!started.isCompleted) started.complete();
        calls.add(call.method);
        return call.method == 'info' ? local.future : store.future;
      });

      final bootstrap = api.loadBootstrap();
      await started.future.timeout(const Duration(seconds: 2));
      expect(calls, ['info']);
      expect(adapter.requests, isEmpty);
      final check = updates.check();
      local.complete(metadata('0.9.1'));
      await bootstrap;
      expect(calls, ['info', 'check']);
      expect(adapter.requests.single.options.headers[header], '0.9.1');
      store.complete({'status': 'available', 'build': '32'});
      await check;
      expect(updates.showNotice, isTrue);

      await api.page('/news?entry=post');
      await api.page('/news?page=2');
      await api.action('/news', 'read', {'id': 'post'});
      await api.loadBootstrap();
      expect(adapter.requests, hasLength(5));
      for (final request in adapter.requests) {
        expect(request.options.headers[header], '0.9.1');
      }
      expect(calls, ['info', 'check']);
    },
  );

  test(
    'missing metadata permits requests and a later check can recover',
    () async {
      await api.loadBootstrap();
      expect(adapter.requests.single.options.headers, isNot(contains(header)));
      messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            call.method == 'info' ? metadata('1.0.0') : {'status': 'current'},
      );
      await updates.check(force: true);
      await api.page('/news');
      expect(adapter.requests.last.options.headers[header], '1.0.0');
    },
  );

  test('preview identifiers and unrelated requests omit the header', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'info'
          ? metadata('1.0.0-rc.2')
          : {'status': 'current'},
    );
    await updates.check();
    await api.page('/news');
    messenger.setMockMethodCallHandler(
      channel,
      (call) async =>
          call.method == 'info' ? metadata('1.0.0') : {'status': 'current'},
    );
    await updates.check(force: true);
    await api.get('/api/reader/resources');
    await dio.get('https://other.test/api/app/page');
    for (final request in adapter.requests) {
      expect(request.options.headers, isNot(contains(header)));
    }
  });
}
