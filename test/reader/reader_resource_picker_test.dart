import 'dart:async';

import 'package:akribos_app/core/api_client.dart';
import 'package:akribos_app/features/reader/reader_metadata_cache.dart';
import 'package:akribos_app/features/reader/reader_resource_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('groups the initial works while refreshing in the background', (
    tester,
  ) async {
    final refresh = Completer<List<Json>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderResourcePicker(
            initial: const [
              {
                'id': 'comment',
                'kind': 'commentary',
                'name': 'Alter Kommentar',
              },
              {'id': 'b', 'kind': 'bible', 'name': 'Zweite Bibel'},
              {'id': 'a', 'kind': 'bible', 'name': 'Erste Bibel'},
            ],
            refresh: () => refresh.future,
          ),
        ),
      ),
    );
    final list = tester.widget<ListView>(find.byType(ListView));
    final tiles = (list.childrenDelegate as SliverChildListDelegate).children
        .whereType<ListTile>();
    expect(
      tiles.map((tile) {
        final title = tile.title;
        return title is Semantics
            ? (title.child as Text).data
            : (title as Text).data;
      }),
      [
        'Werk auswählen',
        'Bibeln',
        'Zweite Bibel',
        'Erste Bibel',
        'Kommentare',
        'Alter Kommentar',
      ],
    );
    refresh.complete([
      {'id': 'new', 'kind': 'lexicon', 'name': 'Aktuelles Lexikon'},
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Aktuelles Lexikon'), findsOneWidget);
    expect(find.text('Alter Kommentar'), findsNothing);
  });

  test('reader metadata is scoped by server and account', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlutterSecureStorage.setMockInitialValues({});
    final origin = Uri.parse('https://first.example');
    final owner = ReaderMetadataCache(origin, 'alice');
    await owner.write('catalog', ['private']);
    expect(await owner.read('catalog'), ['private']);
    expect(await ReaderMetadataCache(origin, 'bob').read('catalog'), isNull);
    expect(await ReaderMetadataCache(origin, null).read('catalog'), isNull);
    expect(
      await ReaderMetadataCache(
        Uri.parse('https://second.example'),
        'alice',
      ).read('catalog'),
      isNull,
    );
  });
}
