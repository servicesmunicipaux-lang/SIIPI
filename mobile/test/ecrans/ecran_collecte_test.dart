// La mise en page de l'écran de collecte (consigne du 16/11/2026,
// MAQUETTE_MOBILE.md) : la fenêtre de la carte est fixe pendant le défilement
// des questions, la carte y reste vivante, le panneau se recompose sans la
// reconstruire. Éprouvée en portrait, sur petit écran, en français et en
// arabe (droite à gauche).
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/ecrans/ecran_collecte.dart';
import 'package:siipi_terrain/l10n/genere/textes.dart';
import 'package:siipi_terrain/widgets/carte_terrain.dart';

import '../outils/banc.dart';

PositionMesuree positionTest(double lat, double lng) => PositionMesuree(
      latitude: lat,
      longitude: lng,
      altitude: 10,
      precision: 4,
      horodatage: DateTime.utc(2026, 11, 19, 7),
    );

Widget enveloppe(Services s, ControleurCollecte c, String langue) => MaterialApp(
      locale: Locale(langue),
      supportedLocales: Textes.supportedLocales,
      localizationsDelegates: [
        Textes.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: EcranCollecte(services: s, controleur: c),
    );

/// Le défilement du panneau des questions (les champs de texte ont aussi le
/// leur : on ne prend pas « le dernier Scrollable »).
final panneau = find
    .descendant(of: find.byKey(const Key('panneau-questions')), matching: find.byType(Scrollable))
    .first;

/// Amène une question à l'écran et laisse le défilement s'arrêter : un appui
/// pendant l'élan arrêterait le défilement au lieu de toucher la question.
Future<void> afficher(WidgetTester tester, Finder cible) async {
  await tester.scrollUntilVisible(cible, 200, scrollable: panneau);
  await tester.pump(const Duration(seconds: 1));
}

/// Petit écran de téléphone, en portrait : 320 × 568 points.
void petitEcran(WidgetTester tester) {
  tester.view.physicalSize = const Size(960, 1704);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  for (final langue in ['fr', 'ar']) {
    group('écran de collecte ($langue)', () {
      late Banc b;
      late Services s;
      late PositionSimulee position;
      late CapturePhotoSimulee photo;
      late ControleurCollecte c;

      Future<void> monter(WidgetTester tester) async {
        // Le banc de test des widgets remplace tout client HTTP par un faux
        // qui répond 400 ; le faux serveur SIIPI de ces tests est un vrai
        // serveur local, sur l'interface de bouclage.
        HttpOverrides.global = null;
        await tester.runAsync(() async {
          b = await Banc.monter();
          await b.connecterEtSynchroniser();
          position = PositionSimulee(initiale: positionTest(36.80, 10.18));
          photo = CapturePhotoSimulee(photoFictive(4096));
          s = b.services(position: position, photo: photo);
          c = await ControleurCollecte.nouvelle(
            depot: b.depot,
            versionId: (await b.depot.formulaires()).single.versionId,
            dossierMedias: b.dossierMedias,
            nouvelId: Banc.nouvelId,
            langue: langue,
          );
        });
        petitEcran(tester);
        await tester.pumpWidget(enveloppe(s, c, langue));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }

      /// Les écritures sur la base et le disque sont de vraies entrées-sorties :
      /// on leur laisse du temps réel, puis on traite leurs suites, plusieurs
      /// fois, une écriture en appelant une autre.
      Future<void> laisserEcrire(WidgetTester tester) async {
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      tearDown(() async => b.demonter());

      testWidgets('la fenêtre de la carte reste en place pendant le défilement', (tester) async {
        await monter(tester);
        expect(tester.takeException(), isNull);
        expect(Directionality.of(tester.element(find.byType(CarteTerrain))),
            langue == 'ar' ? TextDirection.rtl : TextDirection.ltr);

        final fenetre = find.byKey(const Key('fenetre-carte'));
        final avant = tester.getRect(fenetre);
        expect(avant.top, lessThan(120), reason: 'la carte est en haut de l\'écran');
        expect(avant.height, greaterThanOrEqualTo(carteMin));
        expect(avant.width, 320);

        // Une question du panneau, avant et après le défilement.
        final circuit = find.byKey(const ValueKey('q-Nom_de_circuit-'));
        await afficher(tester, circuit);
        final questionAvant = tester.getRect(circuit);
        await tester.drag(find.byKey(const Key('panneau-questions')), const Offset(0, -150));
        await tester.pump();
        expect(tester.getRect(circuit).top, lessThan(questionAvant.top), reason: 'le panneau a défilé');
        expect(tester.getRect(fenetre), avant, reason: 'la fenêtre de la carte n\'a pas bougé');
        expect(tester.takeException(), isNull);
      });

      testWidgets('les questions se recomposent sans reconstruire ni déplacer la carte', (tester) async {
        await monter(tester);
        final cle = find.byType(CarteTerrain);
        final etat = tester.state<EtatCarteTerrain>(cle);
        final rect = tester.getRect(cle);

        expect(find.byKey(const ValueKey('q-chiffres_matricule-')), findsNothing);
        final aiguillage = find.byKey(const ValueKey('choix-Comment_souhaitez_vous_aliment--collecte_depuis_le_terrain'));
        await afficher(tester, aiguillage);
        await tester.tap(aiguillage);
        await laisserEcrire(tester);

        final matricule = find.byKey(const ValueKey('q-chiffres_matricule-'));
        await afficher(tester, matricule);
        expect(matricule, findsOneWidget, reason: 'le bloc pertinent est apparu');
        expect(identical(tester.state<EtatCarteTerrain>(cle), etat), isTrue, reason: 'même état : la carte n\'a pas été recréée');
        expect(tester.getRect(cle), rect);

        // Une contrainte et son message, sous la question.
        await tester.enterText(find.descendant(of: matricule, matching: find.byType(TextField)), '12');
        await laisserEcrire(tester);
        expect(find.byKey(const ValueKey('anomalie-chiffres_matricule-')), findsOneWidget);
        expect(c.moteur.valeur('chiffres_matricule'), '12');
        expect(tester.getRect(cle), rect, reason: 'le clavier et la saisie ne déplacent pas la fenêtre');
      });

      testWidgets('la carte vit : elle suit chaque position reçue', (tester) async {
        await monter(tester);
        final etat = tester.state<EtatCarteTerrain>(find.byType(CarteTerrain));
        final rect = tester.getRect(find.byType(CarteTerrain));
        final avant = etat.misesAJour;
        position.poser(positionTest(36.81, 10.19));
        await tester.pump();
        position.poser(positionTest(36.82, 10.20));
        await tester.pump();
        expect(etat.misesAJour, avant + 2);
        expect(etat.position!.latitude, 36.82);
        expect(tester.getRect(find.byType(CarteTerrain)), rect);
        expect(tester.takeException(), isNull);
      });

      testWidgets('les actions de la carte sont du côté de la fin de ligne', (tester) async {
        await monter(tester);
        final bouton = tester.getCenter(find.byKey(const Key('carte-recentrer')));
        if (langue == 'ar') {
          expect(bouton.dx, lessThan(160), reason: 'en arabe, la fin de ligne est à gauche');
        } else {
          expect(bouton.dx, greaterThan(160));
        }
        final carte = tester.getRect(find.byKey(const Key('fenetre-carte')));
        expect(carte.contains(bouton), isTrue, reason: 'par-dessus la carte');
      });

      testWidgets('une photo prise depuis le panneau est enregistrée et rattachée', (tester) async {
        await monter(tester);
        final aiguillage = find.byKey(const ValueKey('choix-Comment_souhaitez_vous_aliment--collecte_depuis_le_terrain'));
        await afficher(tester, aiguillage);
        await tester.tap(aiguillage);
        await laisserEcrire(tester);
        final bouton = find.byKey(const ValueKey('photo-Photo_001-'));
        await afficher(tester, bouton);
        await tester.tap(bouton);
        await laisserEcrire(tester);
        await laisserEcrire(tester);
        expect(photo.dernierPixelsMax, 2048);
        final medias = await tester.runAsync(() => b.depot.medias(c.collecteId));
        expect(medias!.single.question, 'Photo_001');
        expect(c.moteur.valeur('Photo_001'), medias.single.nomFichier);
        expect(tester.takeException(), isNull);
      });

      testWidgets('une collecte reprise s\'ouvre sur la question où l\'agent s\'était arrêté (F3.4)', (tester) async {
        HttpOverrides.global = null;
        late ControleurCollecte reprise;
        await tester.runAsync(() async {
          b = await Banc.monter();
          await b.connecterEtSynchroniser();
          s = b.services();
          c = await ControleurCollecte.nouvelle(
            depot: b.depot,
            versionId: (await b.depot.formulaires()).single.versionId,
            dossierMedias: b.dossierMedias,
            nouvelId: Banc.nouvelId,
            langue: langue,
          );
          await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
          await c.repondre('chiffres_matricule', '12345');
          // L'application est tuée ; la collecte se rouvre depuis la base.
          reprise = await ControleurCollecte.reprendre(
              depot: b.depot, collecteId: c.collecteId, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
        });
        petitEcran(tester);
        await tester.pumpWidget(enveloppe(s, reprise, langue));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final q = find.byKey(const ValueKey('q-chiffres_matricule-'));
        expect(q, findsOneWidget);
        final zone = tester.getRect(find.byKey(const Key('panneau-questions')));
        final rect = tester.getRect(q);
        expect(rect.top, greaterThanOrEqualTo(zone.top));
        expect(rect.top, lessThan(zone.bottom), reason: 'la question est à l\'écran, sans que l\'agent défile');
        expect(tester.state<ScrollableState>(panneau).position.pixels, greaterThan(0),
            reason: 'elle était sous le pli : le panneau y est descendu');
        expect(tester.takeException(), isNull);
      });

      testWidgets('« autre » sur une liste servie ouvre une saisie hors liste', (tester) async {
        await monter(tester);
        await tester.runAsync(() async {
          await c.repondre('gouvernorat', '11');
          await c.repondre('commune', '1111');
          await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
          await c.repondre('type_engin', 'benne');
          await c.repondre('engin', 'autre');
        });
        await tester.pump();
        final champ = find.byKey(const ValueKey('autre-engin-'));
        await afficher(tester, champ);
        expect(champ, findsOneWidget);
        await tester.enterText(find.descendant(of: champ, matching: find.byType(TextField)), 'Engin TEST hors liste');
        await laisserEcrire(tester);
        expect(c.moteur.precisionAutre('engin'), 'Engin TEST hors liste');
        final ligne = find.byKey(const ValueKey('choix-engin--autre'));
        expect(tester.widget<Text>(find.descendant(of: ligne, matching: find.byType(Text))).data,
            langue == 'ar' ? 'أخرى' : 'Autre', reason: 'le libellé vient des fichiers ARB');
      });

      testWidgets('Terminer avec une réponse requise manquante : la liste, et la collecte reste un brouillon', (tester) async {
        await monter(tester);
        await tester.runAsync(() async {
          await c.ajouterInstance('group_yr3lt49');
          await c.repondre('Point', 'conteneur', index: 0);
        });
        await tester.pump();
        await tester.tap(find.byKey(const Key('terminer')));
        await laisserEcrire(tester);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(c.etat, EtatCollecte.brouillon);
      });
    });
  }

  test('la hauteur de la carte est bornée', () {
    expect(hauteurCarte(200), carteMin);
    expect(hauteurCarte(500), 190);
    expect(hauteurCarte(2000), carteMax);
  });
}
