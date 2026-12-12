import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'browser_url.dart' if (dart.library.js_interop) 'browser_url_web.dart';
import 'marking.dart';
import 'plan_model.dart';
import 'plans.dart';

final launchUri = Uri.base;
void main() {
  setUrlStrategy(null);
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) binding.ensureSemantics();
  runApp(
    MaterialApp(
      title: 'Akribos Werkstatt',
      debugShowCheckedModeBanner: false,
      locale: const Locale('de'),
      supportedLocales: const [Locale('de')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff146756)),
        scaffoldBackgroundColor: const Color(0xfffafaf6),
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: const Workshop(),
      initialRoute: '/',
    ),
  );
}

const modes = [
  ['Schritt für Schritt', 'Planwerkstatt', 'Vorlagenbibliothek'],
  ['Ziehen und Griffe', 'Anfang und Endwort'],
];

class Workshop extends StatefulWidget {
  const Workshop({super.key});
  @override
  State<Workshop> createState() => _WorkshopState();
}

class _WorkshopState extends State<Workshop> {
  late int topic = launchUri.queryParameters['demo'] == 'markieren' ? 1 : 0;
  late int variant = ('ABC'.indexOf(
    launchUri.queryParameters['variant'] ?? 'A',
  )).clamp(0, modes[topic].length - 1);
  late final Plan? imported = Plan.imported(launchUri);
  void select(int t, int v) {
    setState(() {
      topic = t;
      variant = v;
    });
    if (kIsWeb) {
      final uri = Uri.base.replace(
        queryParameters: {
          'demo': t == 0 ? 'lesen' : 'markieren',
          'variant': 'ABC'[v],
        },
        fragment: '',
      );
      setPreviewAddress(uri);
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(changeVariantWithArrow);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(changeVariantWithArrow);
    super.dispose();
  }

  bool changeVariantWithArrow(KeyEvent e) {
    if (e is! KeyDownEvent || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final key = e.logicalKey;
    if (key != LogicalKeyboardKey.arrowRight &&
        key != LogicalKeyboardKey.arrowLeft) {
      return false;
    }
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx?.findAncestorWidgetOfExactType<EditableText>() != null ||
        ctx?.widget is EditableText ||
        ctx?.findAncestorWidgetOfExactType<Marking>() != null) {
      return false;
    }
    next(key == LogicalKeyboardKey.arrowRight ? 1 : -1);
    return true;
  }

  void next(int n) => select(topic, (variant + n) % modes[topic].length);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 48,
      backgroundColor: const Color(0xff164f47),
      foregroundColor: Colors.white,
      title: const Text(
        'Akribos · Konzeptwerkstatt',
        style: TextStyle(fontSize: 18),
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Lesepläne')),
                ButtonSegment(value: 1, label: Text('Wortmarkierung')),
              ],
              selected: {topic},
              onSelectionChanged: (v) => select(v.first, 0),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: topic,
              children: [
                Plans(variant: topic == 0 ? variant : 0, imported: imported),
                Marking(variant: topic == 1 ? variant : 0),
              ],
            ),
          ),
          Material(
            color: const Color(0xff203936),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  color: Colors.white,
                  tooltip: 'Vorheriger Entwurf',
                  onPressed: () => next(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Flexible(
                  child: Text(
                    '${'ABC'[variant]} · ${modes[topic][variant]}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  color: Colors.white,
                  tooltip: 'Nächster Entwurf',
                  onPressed: () => next(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
