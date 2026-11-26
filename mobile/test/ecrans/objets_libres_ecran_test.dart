// Les objets libres à l'écran (F5) : le bouton est par-dessus la carte avec
// les actions de terrain, l'objet se prend sans quitter l'écran de collecte,
// apparaît sur la carte à sa position sans recréer la carte ni bouger la
// fenêtre, et se lit dans la fiche de la collecte. Éprouvé en portrait, sur
// petit écran, en français et en arabe (droite à gauche).
import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:siipi_terrain/appareil/capture_objets.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/depot_objets.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/objets/objet_libre.dart';
import 'package:siipi_terrain/widgets/carte_terrain.dart';

import '../outils/banc.dart';
import 'ecran_collecte_test.dart' show enveloppe, panneau;

final t0 = DateTime.utc(2026, 11, 19, 7);

void main() {
  for (final langue in ['fr', 'ar']) {
    group('objets libres à l\'écran ($langue)', () {
      late Banc b;
      late Services s;
      late ControleurCollecte c;
      late EnregistreurSonSimule son;
      late CapturePhotoSimulee photo;
      var compteur = 0;

      Future<void> laisserEcrire(WidgetTester tester, {int tours = 12}) async {
        for (var i = 0; i < tours; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      Future<void> monter(WidgetTester tester) async {
        HttpOverrides.global = null;
        await tester.runAsync(() async {
          b = await Banc.monter();
          await b.connecterEtSynchroniser();
          son = EnregistreurSonSimule(octets: photoFictive(800), duree: const Duration(seconds: 7));
          photo = CapturePhotoSimulee(photoFictive(900));
          s = b.services(
            position: PositionSimulee(
                initiale: PositionMesuree(
                    latitude: 36.80, longitude: 10.18, precision: 4, horodatage: DateTime.now().toUtc())),
            photo: photo,
            son: son,
          );
          c = await ControleurCollecte.nouvelle(
            depot: b.depot,
            versionId: (await b.depot.formulaires()).single.versionId,
            dossierMedias: b.dossierMedias,
            nouvelId: Banc.nouvelId,
            langue: langue,
          );
          await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
          await c.repondre('type_engin', 'benne');
          await c.repondre('engin', 'e-1');
        });
        tester.view.physicalSize = const Size(320, 568) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(enveloppe(s, c, langue));
        await laisserEcrire(tester);
      }

      Future<void> rouler(WidgetTester tester, int n) async {
        for (var i = 0; i < n; i++) {
          final attendu = c.trace!.points.length + 1;
          b.sourceTrace.emettre(
            latitude: 36.8 + compteur * 30 / 111195,
            longitude: 10.18,
            instant: t0.add(Duration(seconds: compteur * 5)),
          );
          compteur++;
          for (var j = 0; j < 40 && c.trace!.points.length < attendu; j++) {
            await laisserEcrire(tester, tours: 1);
          }
        }
        await tester.pump();
      }

      /// Ouvre le bouton des objets libres et choisit une nature.
      Future<void> choisir(WidgetTester tester, NatureObjet n) async {
        await tester.tap(find.byKey(const Key('objet-libre')));
        await tester.pumpAndSettle();
        final feuille = find.byKey(Key('objet-${n.name}'));
        expect(feuille, findsOneWidget);
        // Le choix s'ouvre sous la fenêtre de la carte, qui reste visible.
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        expect(tester.getRect(feuille).top, greaterThanOrEqualTo(fenetre.bottom - 1));
        await tester.tap(feuille);
        await laisserEcrire(tester);
        await tester.pumpAndSettle();
      }

      setUp(() => compteur = 0);
      tearDown(() async => b.demonter());

      testWidgets('le bouton des objets libres est par-dessus la carte, du côté du début de ligne', (tester) async {
        await monter(tester);
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        final centre = tester.getCenter(find.byKey(const Key('objet-libre')));
        expect(fenetre.contains(centre), isTrue);
        final recentrer = tester.getRect(find.byKey(const Key('carte-recentrer')));
        expect(tester.getRect(find.byKey(const Key('actions-terrain'))).overlaps(recentrer), isFalse);
        if (langue == 'ar') {
          expect(centre.dx, greaterThan(recentrer.center.dx), reason: 'en arabe, du côté droit, loin de « Recentrer »');
        } else {
          expect(centre.dx, lessThan(recentrer.center.dx));
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('une note prise sans quitter l\'écran apparaît sur la carte ; la fenêtre et le panneau ne bougent pas',
          (tester) async {
        await monter(tester);
        final cle = find.byType(CarteTerrain);
        final etat = tester.state<EtatCarteTerrain>(cle);
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        await tester.drag(find.byKey(const Key('panneau-questions')), const Offset(0, -150));
        await tester.pumpAndSettle();
        final defile = tester.state<ScrollableState>(panneau).position.pixels;
        expect(defile, greaterThan(0));

        await choisir(tester, NatureObjet.note);
        await tester.enterText(find.byKey(const Key('objet-note-texte')), 'Bac TEST renversé');
        await tester.tap(find.byKey(const Key('objet-note-garder')));
        await laisserEcrire(tester, tours: 20);
        await tester.pumpAndSettle();

        final objets = c.objetsLibres.value;
        expect(objets, hasLength(1));
        expect(objets.single.texte, 'Bac TEST renversé');
        expect(objets.single.position!.latitude, 36.80);
        final marqueur = find.byKey(ValueKey('objet-libre-${objets.single.id}'));
        expect(marqueur, findsOneWidget, reason: 'l\'objet est sur la carte');
        expect(fenetre.contains(tester.getCenter(marqueur)), isTrue);
        expect(identical(tester.state<EtatCarteTerrain>(cle), etat), isTrue, reason: 'la carte n\'est pas recréée');
        expect(etat.misesAJourObjets, greaterThan(0), reason: 'la carte s\'est redessinée elle-même');
        expect(tester.getRect(find.byKey(const Key('fenetre-carte'))), fenetre);
        expect(tester.state<ScrollableState>(panneau).position.pixels, defile, reason: 'le panneau n\'a pas bougé');

        // La fiche de la collecte le montre, avec son heure et sans tronçon.
        await tester.tap(find.byKey(const Key('ouvrir-objets')));
        await tester.pumpAndSettle();
        final ligne = find.byKey(Key('fiche-objet-${objets.single.id}'));
        expect(ligne, findsOneWidget);
        expect(tester.getRect(ligne).top, greaterThanOrEqualTo(fenetre.bottom - 1), reason: 'sous la carte');
        expect(find.text('Bac TEST renversé'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('pendant la trace : un son et une photo, rattachés au tronçon, la trace ne s\'arrête pas',
          (tester) async {
        await monter(tester);
        await tester.tap(find.byKey(const Key('trace-lancer')));
        await laisserEcrire(tester);
        await rouler(tester, 3);

        await choisir(tester, NatureObjet.son);
        expect(find.byKey(const Key('objet-son-compteur')), findsOneWidget);
        expect(son.enCours, isTrue, reason: 'le micro écrit');
        expect(son.derniereDureeMax, const Duration(seconds: 120));
        expect(son.derniersOctetsMax, 8 * 1024 * 1024);
        // La trace continue pendant l'enregistrement.
        await rouler(tester, 2);
        await tester.tap(find.byKey(const Key('objet-son-arreter')));
        await laisserEcrire(tester, tours: 20);
        await tester.pumpAndSettle();

        await choisir(tester, NatureObjet.photo);
        await laisserEcrire(tester, tours: 20);
        await tester.pumpAndSettle();
        expect(photo.dernierPixelsMax, 2048);

        final objets = await tester.runAsync(() => b.depot.objetsLibres(c.collecteId));
        expect(objets!.map((o) => o.nature), [NatureObjet.son, NatureObjet.photo]);
        final troncon = c.trace!.troncons.single.id;
        expect(objets.every((o) => o.tronconId == troncon), isTrue);
        expect(objets.first.rangTrace, 3, reason: 'le son est situé où l\'agent a appuyé');
        for (final o in objets) {
          expect(find.byKey(ValueKey('objet-libre-${o.id}')), findsOneWidget);
        }
        expect(await tester.runAsync(() => b.depot.trace(c.collecteId)).then((t) => t?.etat), EtatTrace.enCours);
        expect(c.trace!.points.length, 5);
        expect(tester.takeException(), isNull);
      });

      testWidgets('le retour d\'Android pendant un son vaut « Annuler » : le micro s\'arrête, rien n\'est gardé',
          (tester) async {
        await monter(tester);
        await choisir(tester, NatureObjet.son);
        expect(son.enCours, isTrue);
        await tester.binding.handlePopRoute();
        await laisserEcrire(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('objet-son-compteur')), findsNothing, reason: 'la feuille est fermée');
        expect(son.enCours, isFalse, reason: 'le micro ne tourne jamais sans rien à l\'écran');
        expect(son.abandons, 1);
        expect(await tester.runAsync(() => b.depot.objetsLibres(c.collecteId)), isEmpty);
        expect(await tester.runAsync(() => b.depot.parametre(cleObjetEnAttente)), isNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets('une erreur de l\'appareil se dit à l\'agent, dans sa langue', (tester) async {
        await monter(tester);
        son.erreur = PlatformException(code: 'son_impossible', message: 'micro occupé');
        await choisir(tester, NatureObjet.son);
        await laisserEcrire(tester);
        await tester.pumpAndSettle();
        final attendu = langue == 'ar' ? 'تعذّر على الجهاز' : 'L\'appareil n\'a pas pu prendre';
        expect(find.textContaining(attendu), findsOneWidget);
        expect(await tester.runAsync(() => b.depot.objetsLibres(c.collecteId)), isEmpty);
        expect(tester.takeException(), isNull);
      });

      testWidgets('une note refusée est rendue à l\'agent avec son texte', (tester) async {
        await monter(tester);
        await choisir(tester, NatureObjet.note);
        await tester.enterText(find.byKey(const Key('objet-note-texte')), '   ');
        await tester.tap(find.byKey(const Key('objet-note-garder')));
        await laisserEcrire(tester);
        await tester.pumpAndSettle();
        final champ = find.byKey(const Key('objet-note-texte'));
        expect(champ, findsOneWidget, reason: 'le dialogue est rouvert');
        expect(tester.widget<TextField>(champ).controller!.text, '   ');
        await tester.enterText(champ, 'Bac TEST');
        await tester.tap(find.byKey(const Key('objet-note-garder')));
        await laisserEcrire(tester, tours: 20);
        await tester.pumpAndSettle();
        expect(c.objetsLibres.value.single.texte, 'Bac TEST');
        expect(tester.takeException(), isNull);
      });

      testWidgets('un refus se dit dans la langue de l\'agent, et rien n\'est gardé', (tester) async {
        await monter(tester);
        son.micro = false;
        await choisir(tester, NatureObjet.son);
        await laisserEcrire(tester);
        await tester.pump();
        final attendu = langue == 'ar' ? 'الميكروفون مرفوض' : 'Micro refusé';
        expect(find.textContaining(attendu), findsOneWidget);
        expect(await tester.runAsync(() => b.depot.objetsLibres(c.collecteId)), isEmpty);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
