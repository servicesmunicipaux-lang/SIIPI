// L'écran de collecte avec la trace (F4) : la fenêtre de la carte reste fixe,
// la carte y vit (trajet, tronçons, points posés), les actions de terrain sont
// par-dessus la carte, et le panneau des questions défile et se recompose
// dessous sans la recréer. Éprouvé en portrait, sur petit écran, en français
// et en arabe (droite à gauche).
import 'dart:io';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/trace/source_trace.dart';
import 'package:siipi_terrain/widgets/carte_terrain.dart';

import '../outils/banc.dart';
import 'ecran_collecte_test.dart' show enveloppe, panneau;

final t0 = DateTime.utc(2026, 11, 19, 7);

void main() {
  for (final langue in ['fr', 'ar']) {
    group('carte et trace ($langue)', () {
      late Banc b;
      late Services s;
      late PositionSimulee position;
      late ControleurCollecte c;
      var compteur = 0;

      Future<void> laisserEcrire(WidgetTester tester, {int tours = 12}) async {
        for (var i = 0; i < tours; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump();
        }
      }

      Future<void> monter(WidgetTester tester, {Size taille = const Size(320, 568)}) async {
        HttpOverrides.global = null;
        await tester.runAsync(() async {
          b = await Banc.monter();
          await b.connecterEtSynchroniser();
          // Une position de l'instant : un point n'est posé que sur une
          // position de moins de 30 s.
          position = PositionSimulee(
              initiale: PositionMesuree(
                  latitude: 36.80, longitude: 10.18, altitude: 10, precision: 4, horodatage: DateTime.now().toUtc()));
          s = b.services(position: position);
          c = await ControleurCollecte.nouvelle(
            depot: b.depot,
            versionId: (await b.depot.formulaires()).single.versionId,
            dossierMedias: b.dossierMedias,
            nouvelId: Banc.nouvelId,
            langue: langue,
          );
          // L'engin choisi dans la liste : une trace appartient à la collecte
          // et à son engin.
          await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
          await c.repondre('type_engin', 'benne');
          await c.repondre('engin', 'e-1');
        });
        tester.view.physicalSize = taille * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(enveloppe(s, c, langue));
        await laisserEcrire(tester);
      }

      /// Le récepteur donne des mesures, 30 m plus au nord toutes les 5 s.
      /// L'enregistreur les traite dans la zone de l'écran (temps simulé) :
      /// on laisse les écritures se faire, pompe après pompe, jusqu'à les voir.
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
          expect(c.trace!.points, hasLength(attendu), reason: 'point écrit');
        }
        await tester.pump();
      }

      setUp(() => compteur = 0);
      tearDown(() async => b.demonter());

      testWidgets('les actions de terrain sont par-dessus la carte, du côté du début de ligne', (tester) async {
        await monter(tester);
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        for (final cle in ['trace-lancer', 'poser-point']) {
          final bouton = find.byKey(Key(cle));
          expect(bouton, findsOneWidget, reason: cle);
          final centre = tester.getCenter(bouton);
          expect(fenetre.contains(centre), isTrue, reason: '$cle par-dessus la carte');
          if (langue == 'ar') {
            expect(centre.dx, greaterThan(160), reason: 'en arabe, le début de ligne est à droite');
          } else {
            expect(centre.dx, lessThan(160));
          }
        }
        expect(find.byKey(const Key('trace-couper')), findsNothing, reason: 'rien à couper avant le départ');
        expect(find.byKey(const Key('ouvrir-trajet')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('le trajet se dessine sans recréer la carte ni déplacer la fenêtre, pendant que le panneau défile',
          (tester) async {
        await monter(tester);
        final cle = find.byType(CarteTerrain);
        final etat = tester.state<EtatCarteTerrain>(cle);
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));

        await tester.tap(find.byKey(const Key('trace-lancer')));
        await laisserEcrire(tester);
        expect(b.sourceTrace.actif, c.collecteId, reason: 'le service de trace est lancé');
        expect(find.byKey(const Key('trace-pause')), findsOneWidget);
        expect(find.byKey(const Key('trace-couper')), findsOneWidget);

        final avant = etat.misesAJourTrace;
        await rouler(tester, 4);
        expect(etat.misesAJourTrace, greaterThan(avant), reason: 'la carte se redessine à chaque point');
        expect(identical(tester.state<EtatCarteTerrain>(cle), etat), isTrue, reason: 'la carte n\'est pas recréée');
        final traits = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
        expect(traits.polylines.single.points, hasLength(4));
        expect(find.byKey(const Key('bandeau-trace')), findsOneWidget);

        // Une panne du GPS se dit dans le bandeau, dans la langue de l'agent.
        String bandeau() => tester
            .widget<Text>(find.descendant(of: find.byKey(const Key('bandeau-trace')), matching: find.byType(Text)))
            .data!;
        final coupe = langue == 'ar' ? 'الموقع مقطوع' : 'Position coupée';
        expect(bandeau(), isNot(contains(coupe)));
        b.sourceTrace.signaler(NatureEvenement.gpsCoupe, DateTime.now());
        await laisserEcrire(tester);
        expect(bandeau(), startsWith(coupe));
        b.sourceTrace.signaler(NatureEvenement.gpsRetabli, DateTime.now());
        await laisserEcrire(tester);
        expect(bandeau(), isNot(contains(coupe)));

        // Le panneau défile ; la fenêtre ne bouge pas ; la carte continue de vivre.
        await tester.drag(find.byKey(const Key('panneau-questions')), const Offset(0, -200));
        await tester.pump();
        expect(tester.state<ScrollableState>(panneau).position.pixels, greaterThan(0));
        await rouler(tester, 2);
        expect(tester.getRect(find.byKey(const Key('fenetre-carte'))), fenetre);
        expect(tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines.single.points, hasLength(6));

        // Pause : le bouton devient « reprendre ».
        await tester.tap(find.byKey(const Key('trace-pause')));
        await laisserEcrire(tester);
        expect(b.sourceTrace.enPause, isTrue);
        expect(find.byKey(const Key('trace-reprendre')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('poser un point : une instance, son geopoint, son marqueur, ses questions amenées à l\'écran',
          (tester) async {
        await monter(tester);
        await tester.tap(find.byKey(const Key('poser-point')));
        await laisserEcrire(tester, tours: 20);
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        final instances = c.moteur.instances('group_yr3lt49');
        expect(instances, hasLength(1));
        expect(c.moteur.valeur('Localisation', index: 0), startsWith('36.8 10.18'));
        expect(find.byKey(ValueKey('point-pose-${instances.single.id}')), findsOneWidget,
            reason: 'le point posé est sur la carte');
        final q = find.byKey(const ValueKey('q-Localisation-0'));
        expect(q, findsOneWidget);
        final zone = tester.getRect(find.byKey(const Key('panneau-questions')));
        expect(tester.getRect(q).top, lessThan(zone.bottom), reason: 'ses questions sont à l\'écran');
        expect(tester.getRect(q).bottom, greaterThan(zone.top));
        expect(tester.takeException(), isNull);
      });

      testWidgets('couper ici, puis la feuille du trajet : tronçons, correction de la coupure, export GPX',
          (tester) async {
        await monter(tester);
        await tester.tap(find.byKey(const Key('trace-lancer')));
        await laisserEcrire(tester);
        await rouler(tester, 5);
        await tester.tap(find.byKey(const Key('trace-couper')));
        await laisserEcrire(tester);
        expect(c.trace!.troncons, hasLength(2));
        await rouler(tester, 3);
        expect(tester.widget<PolylineLayer>(find.byType(PolylineLayer)).polylines, hasLength(2),
            reason: 'un trait par tronçon');

        await tester.tap(find.byKey(const Key('ouvrir-trajet')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('feuille-trajet')), findsOneWidget);
        expect(find.byKey(ValueKey('troncon-${c.trace!.troncons[1].id}')), findsOneWidget);
        // La feuille défile : sur un petit écran, en français (libellés plus
        // longs), la ligne du tronçon 1 peut être sous le bord.
        await tester.ensureVisible(find.byKey(const Key('coupure-0-tot')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('coupure-0-tot')));
        await laisserEcrire(tester);
        expect(c.trace!.troncons[0].rangFin, 4, reason: 'la fin du tronçon 1 a reculé d\'un point');
        expect((await tester.runAsync(() => b.depot.troncons(c.collecteId)))![0].rangFin, 4);

        // La fenêtre de la carte reste visible au-dessus de la feuille : elle
        // montre où tombe la coupure.
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        expect(tester.getRect(find.byKey(const Key('feuille-trajet'))).top, greaterThanOrEqualTo(fenetre.bottom - 1));
        expect(c.trace!.rangSurligne, 4, reason: 'le point de la coupure est mis en avant');
        expect(find.byKey(const Key('coupure-surlignee')), findsOneWidget);
        expect(fenetre.contains(tester.getCenter(find.byKey(const Key('coupure-surlignee')))), isTrue);

        // Le curseur déplace la coupure loin d'un seul geste.
        final curseur = find.byKey(const ValueKey('coupure-0-curseur'));
        await tester.ensureVisible(curseur);
        await tester.pump();
        final rect = tester.getRect(curseur);
        // Vers la fin de la piste (à droite en français, à gauche en arabe).
        final cible = langue == 'ar' ? rect.centerLeft + const Offset(30, 0) : rect.centerRight - const Offset(30, 0);
        await tester.tapAt(cible);
        await laisserEcrire(tester);
        final fin = c.trace!.troncons[0].rangFin!;
        expect(fin, greaterThan(5), reason: 'la coupure a avancé de plusieurs points d\'un geste');
        expect(c.trace!.rangSurligne, fin);
        expect((await tester.runAsync(() => b.depot.troncons(c.collecteId)))![0].rangFin, fin);

        await tester.ensureVisible(find.byKey(const Key('exporter-gpx')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('exporter-gpx')));
        await laisserEcrire(tester);
        final fichiers = await tester.runAsync(() => Directory(s.dossierExports).list().toList());
        final gpx = fichiers!.whereType<File>().single;
        expect(gpx.path, endsWith('-${c.collecteId}.gpx'), reason: 'la purge retrouve l\'export de sa collecte');
        final contenu = await tester.runAsync(gpx.readAsString);
        // Un segment par tronçon qui a des points : le second est vide si la
        // coupure a été portée au dernier point.
        expect(RegExp('<trkseg>').allMatches(contenu!).length, fin < c.trace!.dernierRang ? 2 : 1);

        // La feuille fermée, la carte ne met plus rien en avant.
        Navigator.of(tester.element(find.byKey(const Key('feuille-trajet')))).pop();
        await tester.pumpAndSettle();
        expect(c.trace!.rangSurligne, isNull);
        expect(tester.takeException(), isNull);
      });

      testWidgets('écran très court (clavier ouvert) : carte au minimum, actions et bandeau sans débordement',
          (tester) async {
        await monter(tester, taille: const Size(320, 330));
        await tester.tap(find.byKey(const Key('trace-lancer')));
        await laisserEcrire(tester);
        await rouler(tester, 2);
        final fenetre = tester.getRect(find.byKey(const Key('fenetre-carte')));
        expect(fenetre.height, 96);
        for (final cle in ['trace-pause', 'trace-couper', 'poser-point', 'objet-libre', 'carte-recentrer', 'bandeau-trace']) {
          final r = tester.getRect(find.byKey(Key(cle)));
          expect(fenetre.contains(r.topLeft) && fenetre.contains(r.bottomRight - const Offset(1, 1)), isTrue,
              reason: '$cle tient dans la fenêtre');
        }
        final bandeau = tester.getRect(find.byKey(const Key('bandeau-trace')));
        final actions = tester.getRect(find.byKey(const Key('actions-terrain')));
        expect(bandeau.overlaps(actions), isFalse);
        expect(bandeau.overlaps(tester.getRect(find.byKey(const Key('carte-recentrer')))), isFalse);
        expect(await tester.runAsync(() => b.depot.trace(c.collecteId)).then((t) => t?.etat), EtatTrace.enCours);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
