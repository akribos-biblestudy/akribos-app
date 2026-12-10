import 'dart:async';

import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/features/reader/passage_picker.dart';
import 'package:akribos_app/features/reader/reader_metadata_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_reader_test.dart' show ReaderApi, readerFixture;

class _NavigationApi extends ReaderApi {
  _NavigationApi() : super(readerFixture());

  final reply = Completer<Json>();
  @override
  Future<dynamic> get(String path) => reply.future;
}

void main() {
  testWidgets('a cached partial work opens before its navigation refresh', (
    tester,
  ) async {
    final api = _NavigationApi();
    addTearDown(api.dispose);
    final cache = ReaderMetadataCache(api.origin, 'reader');
    const key = 'navigation:BIBLE0';
    await cache.write(key, [
      {
        'book': 43,
        'chapters': [1, 3],
      },
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PassagePicker(
            initial: const {'book': 43, 'chapter': 1},
            resourceId: 'BIBLE0',
            api: api,
            cache: cache,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passage-chapter-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('passage-chapter-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('passage-chapter-2')), findsNothing);

    api.reply.complete({
      'books': [
        {
          'book': 43,
          'chapters': [2],
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passage-chapter-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('passage-chapter-3')), findsNothing);
    expect(await cache.read(key), [
      {
        'book': 43,
        'chapters': [2],
      },
    ]);
  });

  testWidgets('a denied refresh removes cached chapters', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _NavigationApi();
    addTearDown(api.dispose);
    final cache = ReaderMetadataCache(api.origin, 'reader');
    const key = 'navigation:BIBLE0';
    await cache.write(key, [
      {
        'book': 43,
        'chapters': [1],
      },
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PassagePicker(
            initial: const {'book': 43, 'chapter': 1},
            resourceId: 'BIBLE0',
            api: api,
            cache: cache,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passage-chapter-1')), findsOneWidget);
    api.reply.completeError(
      const ApiException('Unbekannte Ressource', status: 404),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('passage-chapter-1')), findsNothing);
    expect(await cache.read(key), isNull);
  });
}
