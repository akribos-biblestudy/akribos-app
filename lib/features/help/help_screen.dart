import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/operator_browser.dart';
import '../../widgets/common.dart';
import '../../widgets/app_update_details.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) {
    final entry = Uri.tryParse(path);
    final scope = AppScope.of(context);

    Widget lesson(String title, String instructions, String article) {
      final destination = Uri.parse(article);
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        expansionAnimationStyle: scope.eInk ? AnimationStyle.noAnimation : null,
        initiallyExpanded:
            entry?.path == destination.path &&
            entry?.fragment == destination.fragment,
        title: Text(title),
        children: [
          Text(instructions),
          const SizedBox(height: 12),
          ActionButton(
            label: 'Video im Browser',
            icon: Icons.open_in_new,
            onPressed: () =>
                openOperatorPage(scope.api.origin.resolveUri(destination)),
          ),
        ],
      );
    }

    return PageBody(
      maxWidth: 700,
      children: [
        Text(
          'Hilfe & Anleitungen',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 12),
        const Text(
          'Tippe auf eine Frage, um die Anleitung zu lesen. Für die Videos mit deutschen Untertiteln brauchst du eine Internetverbindung.',
        ),
        const SizedBox(height: 20),
        SectionCard(
          title: 'Lesen in der App',
          children: [
            lesson(
              'Wie finde ich Notizen zu einem Kapitel?',
              'Tippe unter „Lesen“ auf die Stellenangabe und wähle Buch und Kapitel. '
                  'Öffne nach der Anmeldung „Notizen“. Wenn das Kapitel dort noch fehlt, '
                  'tippe auf den Filter, aktiviere „Aktuelles Kapitel“ und wähle „Anwenden“. '
                  'Mit dem × neben dem Kapitel hebst du den Filter auf.',
              '/help/mobil#app--lesen',
            ),
            lesson(
              'Wie lese ich auf einem E-Ink-Gerät?',
              'Öffne „Mehr → Einstellungen“ und schalte unter „Darstellung“ den E-Ink-Modus ein. '
                  'Wähle „Schwarzweiß“ oder „Farb-E-Ink“. Über „Tabs → A+“ vergrößerst du den Bibeltext.',
              '/help/mobil#app--e-ink',
            ),
          ],
        ),
        SectionCard(
          title: 'Lesepläne',
          children: [
            lesson(
              'Wie erstelle ich einen Leseplan?',
              'Öffne „Mehr → Lesepläne“ und tippe auf „Eigene Auswahl“. '
                  'Wähle zum Beispiel Johannes 1–21 und tippe auf „Weiter“. '
                  'Wähle zwei Wochen und unter „Lesetage → Eigene Auswahl“ Montag, Mittwoch und Freitag. '
                  'Prüfe die Vorschau und tippe auf „Plan starten“. Das Video zeigt den Weg im Browser.',
              '/help/leseplaene#erstellen',
            ),
            lesson(
              'Wie lese ich auf einem anderen Gerät weiter?',
              'Melde dich auf beiden Geräten mit demselben Konto an. Öffne „Mehr → Lesepläne“ '
                  'und tippe bei Bedarf auf „Jetzt abgleichen“. Wähle den Plan und „Im Reader lesen“. '
                  'Wenn du alle Kapitel des Abschnitts gelesen hast, tippe auf „Details → Als gelesen markieren“.',
              '/help/leseplaene#weiterlesen',
            ),
            lesson(
              'Wie hole ich einen Lesetag nach?',
              'Öffne im Plan unter „Abschnitte“ die verpasste Stelle. '
                  'Der „Verlauf“ zeigt, wann du den Abschnitt abgehakt hast. '
                  'Hast du versehentlich einen Haken gesetzt, tippe unter „Abschnitte“ erneut darauf.',
              '/help/leseplaene#nachholen',
            ),
            lesson(
              'Wie teile ich meinen Plan?',
              'Öffne deinen Leseplan im Browser. Wähle unter „Plan verwalten“ die Aktion „Plan teilen“ '
                  'und dann „Link kopieren“. Der Link enthält die Vorlage mit dem Plannamen. '
                  'Deine Haken und dein Verlauf bleiben privat.',
              '/help/leseplaene#teilen',
            ),
          ],
        ),
      ],
    );
  }
}

class InformationScreen extends StatelessWidget {
  const InformationScreen({super.key, required this.path});
  final String path;
  @override
  Widget build(BuildContext context) => PageBody(
    maxWidth: 700,
    children: [
      Text(
        Uri.parse(path).path == '/datenschutz'
            ? 'Datenschutz'
            : Uri.parse(path).path == '/impressum'
            ? 'Impressum'
            : path.startsWith('/api')
            ? 'API-Dokumentation'
            : 'Über Akribos',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 20),
      if (Uri.parse(path).path == '/about') const AppUpdateDetails(),
      const Text(
        'Akribos verbindet Bibeltext, Wortstudien, Notizen und gemeinsame Stellensammlungen. Deine Inhalte werden auf deinem Akribos-Server gespeichert.',
      ),
      const SizedBox(height: 16),
      const Text(
        'Die App speichert deine Sitzung und noch nicht übertragene Dokumententwürfe im sicheren Gerätespeicher. Sie lädt kein Analyseskript. Exportdateien liegen vorübergehend im privaten App-Verzeichnis, damit du sie speichern oder teilen kannst.',
      ),
      const SizedBox(height: 16),
      ActionButton(
        onPressed: () =>
            openOperatorPage(AppScope.of(context).api.origin.resolve(path)),
        icon: Icons.open_in_new,
        label: 'Aktuelle Angaben des Betreibers öffnen',
      ),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: () =>
            showLicensePage(context: context, applicationName: 'Akribos'),
        child: const Text('Open-Source-Lizenzen'),
      ),
    ],
  );
}
