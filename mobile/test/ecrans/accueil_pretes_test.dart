// L'accueil et les collectes prêtes (application 0.6.0) : la section
// « Prêtes à envoyer (N) », ses gestes Envoyer, Modifier, Voir et
// « Envoyer tout », et le rappel des collectes qui attendent depuis plus de
// 7 jours. Éprouvé en français et en arabe (droite à gauche), contre la base
// locale réelle et le faux serveur.
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/ecrans/ecran_accueil.dart';
import 'package:siipi_terrain/ecrans/ecran_collecte.dart';
import 'package:siipi_terrain/l10n/genere/textes.dart';

import '../outils/banc.dart';

Widget enveloppe(Services s, String langue) => MaterialApp(
      locale: Locale(langue),
      supportedLocales: Textes.supportedLocales,
      localizationsDelegates: [
        Textes.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: EcranAccueil(services: s),
    );

void main() {
  for (final langue in ['fr', 'ar']) {
    group('accueil, collectes prêtes ($langue)', () {
      late Banc b;
      late HorlogeFixe h;
      late Services s;
      late String ancienne;
      late String recente;
      final t = lookupTextes(Locale(langue));

      Future<String> prete(String circuit) async {
        final c = await ControleurCollecte.nouvelle(
            depot: b.depot,
            versionId: (await b.depot.formulaires()).single.versionId,
            dossierMedias: b.dossierMedias,
            nouvelId: Banc.nouvelId);
        await c.repondre('Nom_de_circuit', circuit);
        expect(await c.terminer(), isEmpty);
        return c.collecteId;
      }

      /// Les lectures de la base sont de vraies entrées-sorties : on leur
      /// laisse du temps réel, puis on traite leurs suites.
      Future<void> laisserLire(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      Future<void> monter(WidgetTester tester) async {
        // Le faux serveur SIIPI est un vrai serveur local : le banc des
        // widgets ne doit pas remplacer le client HTTP.
        HttpOverrides.global = null;
        await tester.runAsync(() async {
          h = HorlogeFixe(DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch));
          b = await Banc.monter(horloge: h);
          await b.connecterEtSynchroniser();
          ancienne = await prete('Circuit ancien');
          h.avancer(const Duration(days: 8));
          recente = await prete('Circuit récent');
          s = b.services();
        });
        // Largeur d'un téléphone, hauteur d'un long écran : la liste de
        // l'accueil ne construit que ce qui est visible, et tout doit l'être.
        tester.view.physicalSize = const Size(1080, 7200);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(enveloppe(s, langue));
        await laisserLire(tester);
      }

      Future<String> etat(WidgetTester tester, String id) async =>
          (await tester.runAsync(() => b.depot.collecte(id)))!.etat;

      tearDown(() async => b.demonter());

      testWidgets('la section des prêtes, ses gestes, et le rappel ; rien n\'est parti', (tester) async {
        await monter(tester);
        expect(tester.takeException(), isNull);
        expect(Directionality.of(tester.element(find.byType(EcranAccueil))),
            langue == 'ar' ? TextDirection.rtl : TextDirection.ltr);

        expect(find.text(t.accueilPretes(2)), findsOneWidget);
        expect(find.text(t.accueilPretesExplication), findsOneWidget);
        expect(find.byKey(const Key('envoyer-tout')), findsOneWidget);
        for (final id in [ancienne, recente]) {
          expect(find.byKey(ValueKey('envoyer-$id')), findsOneWidget);
          expect(find.byKey(ValueKey('modifier-$id')), findsOneWidget);
          expect(find.byKey(ValueKey('voir-$id')), findsOneWidget);
        }
        // Le rappel : la plus ancienne attend depuis 8 jours.
        expect(find.byKey(const Key('rappel-pretes')), findsOneWidget);
        expect(find.text(t.rappelPretes(1)), findsOneWidget);
        // « Tout est envoyé » serait faux.
        expect(find.text(t.fileAJour), findsNothing);
        expect(find.text(t.filePretesNonEnvoyees(2)), findsOneWidget);
        expect(b.serveur.collectes, isEmpty);

        // « Envoyer » sur une seule : elle quitte la section, l'autre reste.
        await tester.tap(find.byKey(ValueKey('envoyer-$ancienne')));
        await laisserLire(tester);
        expect(await etat(tester, ancienne), isNot(EtatCollecte.prete));
        expect(await etat(tester, recente), EtatCollecte.prete);
        expect(find.text(t.accueilPretes(1)), findsOneWidget);
        expect(find.byKey(const Key('rappel-pretes')), findsNothing, reason: 'la plus ancienne est envoyée');
        expect(find.text(t.envoiDemande(1)), findsOneWidget);

        // « Envoyer tout » prend la dernière.
        await tester.tap(find.byKey(const Key('envoyer-tout')));
        await laisserLire(tester);
        expect(await etat(tester, recente), isNot(EtatCollecte.prete));
        expect(find.byKey(const Key('envoyer-tout')), findsNothing);
        expect(find.text(t.accueilPretes(1)), findsNothing);
        expect(find.text(t.accueilPretes(0)), findsNothing, reason: 'sans collecte prête, pas de section');
        await tester.runAsync(() => b.file.arreter());
      });

      testWidgets('« Modifier » rend le brouillon et l\'ouvre ; « Voir » ouvre sans rien changer', (tester) async {
        await monter(tester);

        await tester.tap(find.byKey(ValueKey('voir-$recente')));
        await laisserLire(tester);
        expect(find.byType(EcranCollecte), findsOneWidget);
        expect(await etat(tester, recente), EtatCollecte.prete);
        expect(find.byKey(const Key('modifier')), findsOneWidget);
        expect(find.byKey(const Key('envoyer')), findsOneWidget);
        // Prête, elle se modifie encore : le pied de page le dit, et ne
        // prétend jamais le contraire à côté du bouton « Modifier ».
        expect(find.text(t.collectePreteAChoisir), findsOneWidget);
        expect(find.text(t.collecteNonModifiable), findsNothing);
        // Retour à l'accueil comme le geste système : l'écran n'a pas de
        // bouton propre à chercher.
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await laisserLire(tester);

        await tester.tap(find.byKey(ValueKey('modifier-$ancienne')));
        await laisserLire(tester);
        expect(await etat(tester, ancienne), EtatCollecte.brouillon);
        expect(find.byType(EcranCollecte), findsOneWidget);
        expect(find.byKey(const Key('terminer')), findsOneWidget);
        expect(find.text(t.enregistreAuFurEtAMesure), findsOneWidget);
        expect(b.serveur.collectes, isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets("« Envoyer » depuis l'écran de collecte dit ce qu'il a fait", (tester) async {
        await monter(tester);

        // La collecte a été envoyée depuis l'accueil pendant que l'écran
        // la montrait prête : le geste répond qu'elle ne l'est plus.
        await tester.tap(find.byKey(ValueKey('voir-$ancienne')));
        await laisserLire(tester);
        await tester.runAsync(() => b.depot.demanderEnvoi(ancienne));
        await tester.tap(find.byKey(const Key('envoyer')));
        await laisserLire(tester);
        // Le messager racine montre l'avis sur chaque Scaffold monté (l'accueil
        // reste dessous) : au moins un.
        expect(find.text(t.collectePlusPrete), findsWidgets);
        expect(find.text(t.envoiDemande(1)), findsNothing);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await laisserLire(tester);
        ScaffoldMessenger.of(tester.element(find.byType(EcranAccueil))).clearSnackBars();
        await tester.pump();

        // Envoyée d'ici : l'agent lit qu'elle attend le réseau.
        await tester.tap(find.byKey(ValueKey('voir-$recente')));
        await laisserLire(tester);
        await tester.tap(find.byKey(const Key('envoyer')));
        await laisserLire(tester);
        expect(await etat(tester, recente), isNot(EtatCollecte.prete));
        expect(find.text(t.envoiDemande(1)), findsWidgets);
        expect(find.text(t.collectePlusPrete), findsNothing);
        expect(find.text(t.collectePreteAChoisir), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.runAsync(() => b.file.arreter());
      });
    });
  }
}
