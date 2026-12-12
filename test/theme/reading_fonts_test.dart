import 'dart:convert';

import 'package:akribos_app/core/json.dart';
import 'package:akribos_app/main.dart' show readingFontLicenses;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the native reader bundles six Akribos Text faces', () async {
    final manifest = asMaps(
      jsonDecode(await rootBundle.loadString('FontManifest.json')),
    );
    final family = manifest.singleWhere((f) => f['family'] == 'AkribosText');
    final faces = asMaps(family['fonts']);
    expect(faces, hasLength(6));
    final loader = FontLoader('AkribosText');
    for (final (weight, upright, italic) in const [
      (400, 'regular', 'italic'),
      (600, 'semibold', 'semibold-italic'),
      (700, 'bold', 'bold-italic'),
    ]) {
      for (final (style, name) in [('normal', upright), ('italic', italic)]) {
        final face = faces.singleWhere(
          (f) => f['weight'] == weight && (f['style'] ?? 'normal') == style,
        );
        final path = 'assets/fonts/akribos-text-$name.ttf';
        expect(face['asset'], path);
        loader.addFont(rootBundle.load(path));
      }
    }
    await loader.load();
  });

  test('the license page gets both local font notices by family', () async {
    final notices = {
      await for (final entry in readingFontLicenses())
        entry.packages.single: entry.paragraphs.map((p) => p.text).join('\n'),
    };
    expect(notices.keys, unorderedEquals(['Akribos Text', 'Noto Sans Hebrew']));
    for (final text in notices.values) {
      expect(text, contains('SIL OPEN FONT LICENSE Version 1.1'));
      expect(text, contains('DISCLAIMER'));
    }
    expect(
      notices['Akribos Text'],
      allOf(
        contains('Adobe'),
        contains('Source'),
        contains('SIL Global'),
        contains('Gentium'),
        contains('Akribos contributors'),
      ),
    );
    expect(notices['Noto Sans Hebrew'], contains('Noto Project Authors'));
  });
}
