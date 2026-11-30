// Le bouton « Importer un formulaire » de l'accueil (décision du 30/11/2026,
// partie 2) : le refus et ses erreurs ligne par ligne, le succès et le
// formulaire qui apparaît, le hors-réseau sans file. En français et en arabe
// (droite à gauche), contre la base locale réelle et le faux serveur.
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/appareil/selecteur_classeur.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/ecrans/ecran_accueil.dart';
import 'package:siipi_terrain/ecrans/ecran_refus_import.dart';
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
    group('import d’un formulaire depuis l’accueil ($langue)', () {
      late Banc b;
      late Services s;
      late SelecteurClasseurSimule selecteur;
      final t = lookupTextes(Locale(langue));

      Future<void> laisserFaire(WidgetTester tester) async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      /// Attend qu'un élément paraisse, en laissant aux entrées-sorties réelles
      /// (base locale, faux serveur) le temps de finir ; sans dormir à l'aveugle.
      Future<void> attendre(WidgetTester tester, Finder f) async {
        for (var i = 0; i < 300 && f.evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      Future<void> monter(WidgetTester tester) async {
        HttpOverrides.global = null;
        selecteur = SelecteurClasseurSimule();
        await tester.runAsync(() async {
          b = await Banc.monter();
          await b.connecterEtSynchroniser();
          s = b.services(classeur: selecteur);
        });
        tester.view.physicalSize = const Size(1080, 7200);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(enveloppe(s, langue));
        await laisserFaire(tester);
      }

      Future<void> demonter(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() => b.demonter());
      }

      Future<void> importer(WidgetTester tester) async {
        await tester.tap(find.byKey(const Key('importer-formulaire')));
        await laisserFaire(tester);
      }

      testWidgets('le bouton et son aide, dans le sens de la langue', (tester) async {
        await monter(tester);
        expect(find.text(t.importerFormulaire), findsOneWidget);
        expect(find.text(t.importerFormulaireAide), findsOneWidget);
        final sens = Directionality.of(tester.element(find.byKey(const Key('importer-formulaire'))));
        expect(sens, langue == 'ar' ? TextDirection.rtl : TextDirection.ltr);
        // L'agent renonce dans le sélecteur : rien ne part.
        await importer(tester);
        expect(selecteur.appels, 1);
        expect(b.serveur.importsRecus, isEmpty);
        await demonter(tester);
      });

      testWidgets('refusé : les erreurs, ligne par ligne, dans un écran à part', (tester) async {
        await monter(tester);
        b.serveur.erreursImport = [
          {'feuille': 'survey', 'ligne': 12, 'colonne': 'type', 'message': 'Ligne 12 : le type « geoshape » n’est pas lu.'},
          {'feuille': 'settings', 'ligne': null, 'colonne': 'form_id', 'message': 'Le form_id contient une espace.'},
          {'feuille': 'classeur', 'ligne': null, 'colonne': null, 'message': 'Le classeur n’a pas de feuille survey.'},
        ];
        selecteur.prochain = ClasseurChoisi(nom: 'mauvais.xls', octets: List<int>.filled(64, 1));
        await importer(tester);
        await attendre(tester, find.byType(EcranRefusImport));
        expect(find.byType(EcranRefusImport), findsOneWidget);
        expect(find.text(t.importRefuseTitre), findsOneWidget);
        expect(find.text(t.importRefuseExplication('mauvais.xls')), findsOneWidget);
        expect(find.text(t.importNombreErreurs(3)), findsOneWidget);
        expect(find.text('${t.importLieuLigne('survey', 12)} · ${t.importLieuColonne('type')}'), findsOneWidget);
        expect(find.text('${t.importLieuFeuille('settings')} · ${t.importLieuColonne('form_id')}'), findsOneWidget);
        expect(find.text(t.importLieuClasseur), findsOneWidget);
        expect(find.text('Ligne 12 : le type « geoshape » n’est pas lu.'), findsOneWidget);
        // En arabe, l'écran dit que les messages de SIIPI sont en français.
        expect(find.text(t.importMessagesEnFrancais), langue == 'ar' ? findsOneWidget : findsNothing);
        final sens = Directionality.of(tester.element(find.byKey(const Key('erreur-import-0'))));
        expect(sens, langue == 'ar' ? TextDirection.rtl : TextDirection.ltr);
        await tester.tap(find.text(t.fermer));
        await laisserFaire(tester);
        expect(find.byType(EcranAccueil), findsOneWidget);
        await demonter(tester);
      });

      testWidgets('accepté : le formulaire apparaît sur l’accueil', (tester) async {
        await monter(tester);
        final avant = tester.widgetList(find.textContaining(t.nouvelleCollecte)).length;
        selecteur.prochain = ClasseurChoisi(nom: 'nouveau.xlsx', octets: List<int>.filled(64, 2));
        await importer(tester);
        await attendre(tester, find.text(t.importReussi(langue == 'ar' ? 'استمارة مستوردة 1' : 'Formulaire importé 1', 1)));
        await attendre(tester, find.text(langue == 'ar' ? 'استمارة مستوردة 1' : 'Formulaire importé 1'));
        expect(find.text(t.importReussi(langue == 'ar' ? 'استمارة مستوردة 1' : 'Formulaire importé 1', 1)), findsOneWidget);
        expect(find.text(langue == 'ar' ? 'استمارة مستوردة 1' : 'Formulaire importé 1'), findsOneWidget);
        expect(tester.widgetList(find.textContaining(t.nouvelleCollecte)).length, avant + 1);
        await demonter(tester);
      });

      testWidgets('hors réseau : un message, rien en file', (tester) async {
        await monter(tester);
        b.reseau.poser(EtatReseau.horsLigne);
        selecteur.prochain = ClasseurChoisi(nom: 'nouveau.xlsx', octets: List<int>.filled(64, 3));
        await importer(tester);
        await attendre(tester, find.text(t.importHorsReseau));
        expect(find.text(t.importHorsReseau), findsOneWidget);
        expect(b.serveur.importsRecus, isEmpty);
        await demonter(tester);
      });

      testWidgets('un fichier illisible sur le téléphone : dit, rien ne part', (tester) async {
        await monter(tester);
        selecteur.erreur = ErreurLectureClasseur('illisible');
        await importer(tester);
        await attendre(tester, find.text(t.importLectureImpossible));
        expect(find.text(t.importLectureImpossible), findsOneWidget);
        expect(b.serveur.importsRecus, isEmpty);
        await demonter(tester);
      });
    });
  }
}
