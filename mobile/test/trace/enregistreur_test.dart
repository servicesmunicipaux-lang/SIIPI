// La trace d'une collecte (F4), contre la base locale réelle (SQLite sur le
// poste) et un service de trace simulé qui tient son journal comme
// `ServiceTrace.kt`. On commence par ce qui est refusé.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/moteur/definition.dart';
import 'package:siipi_terrain/moteur/moteur_formulaire.dart';
import 'package:siipi_terrain/trace/decoupage.dart';
import 'package:siipi_terrain/trace/enregistreur_trace.dart';
import 'package:siipi_terrain/trace/point_trace.dart';
import 'package:siipi_terrain/trace/reglage_trace.dart';
import 'package:siipi_terrain/trace/registre_traces.dart';
import 'package:siipi_terrain/trace/source_trace.dart';
import 'package:siipi_terrain/widgets/messages.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../outils/banc.dart';

final t0 = DateTime.utc(2026, 11, 19, 7);

/// Une collecte du formulaire de référence, engin choisi dans la liste.
Future<ControleurCollecte> collecteAvecEngin(Banc b, {RegistreTraces? registre, String? versionId}) async {
  final c = await ControleurCollecte.nouvelle(
    depot: b.depot,
    versionId: versionId ?? (await b.depot.formulaires()).single.versionId,
    dossierMedias: b.dossierMedias,
    nouvelId: Banc.nouvelId,
  );
  await choisirEngin(c);
  await c.brancherTrace(registre ?? b.traces);
  return c;
}

Future<void> choisirEngin(ControleurCollecte c) async {
  await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
  await c.repondre('type_engin', 'benne');
  await c.repondre('engin', 'e-1');
}

/// Une position de la carte prise à l'instant : un point posé exige une
/// position de moins de 30 s.
PositionMesuree positionRecente(double lat, double lng, {double? precision}) =>
    PositionMesuree(latitude: lat, longitude: lng, precision: precision, horodatage: DateTime.now().toUtc());

/// Laisse la file de l'enregistreur passer une mesure livrée en direct, sans
/// relire le journal : le chemin réel du téléphone.
Future<void> attendrePoints(EnregistreurTrace e, int n) =>
    Banc.attendre(() async => e.points.length >= n, limite: const Duration(seconds: 5));

/// Le récepteur donne une mesure toutes les [pas] secondes, [metres] mètres
/// plus au nord à chaque fois ; on laisse l'enregistreur l'écrire.
Future<void> rouler(Banc b, EnregistreurTrace e, int n,
    {double pas = 5, double metres = 30, int depuis = 0, double? precision = 4}) async {
  for (var i = depuis; i < depuis + n; i++) {
    b.sourceTrace.emettre(
      latitude: 36.8 + i * metres / 111195,
      longitude: 10.18,
      instant: t0.add(Duration(milliseconds: (i * pas * 1000).round())),
      precision: precision,
      vitesseMs: 5,
    );
    // La mesure arrive en direct (le flux la livre au tour suivant), puis on
    // attend que la file de l'enregistreur soit passée.
    await Future<void>.delayed(Duration.zero);
    await e.rattraper();
  }
}

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter();
    await b.connecterEtSynchroniser();
  });

  tearDown(() async => b.demonter());

  group('refus', () {
    test('pas de trace sans engin : une trace appartient à la collecte et à son engin', () async {
      final c = await ControleurCollecte.nouvelle(
        depot: b.depot,
        versionId: (await b.depot.formulaires()).single.versionId,
        dossierMedias: b.dossierMedias,
        nouvelId: Banc.nouvelId,
      );
      await c.brancherTrace(b.traces);
      await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
      expect(c.enginPourTrace, EtatEngin.manquant);
      await expectLater(c.demarrerTrace(),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.sansEngin)));
      expect(b.sourceTrace.actif, isNull, reason: 'le service n\'a pas été lancé');
      expect(await b.depot.trace(c.collecteId), isNull);

      // « Autre » sans dire quoi : toujours pas d'engin.
      await c.repondre('engin', 'autre');
      expect(c.enginPourTrace, EtatEngin.manquant);
      // « Autre » précisé : engin proposé, la trace est permise.
      await c.preciserAutre('engin', 'Camion TEST prêté');
      expect(c.enginPourTrace, EtatEngin.propose);
      // Branche « Collecte depuis le terrain » de la VERSION 1 du formulaire
      // de la FNCT : la liste n'est plus pertinente ; l'engin y est DÉCRIT
      // (type et matricule, décision du 30/11/2026). Le type seul ne suffit
      // pas : le refus nomme le matricule (engin_decrit_test.dart).
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.repondre('Type_d_engin', (c.definition.listes[c.definition.parNom['Type_d_engin']!.liste]!.first).nom);
      expect(c.enginPourTrace, EtatEngin.manquant);
      await expectLater(c.demarrerTrace(),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.enginDecritSansMatricule)));
      expect(b.sourceTrace.actif, isNull);
      // De retour sur la liste, « Autre » précisé : la trace part.
      await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
      await c.repondre('type_engin', 'benne');
      expect(c.enginPourTrace, EtatEngin.propose);
      await c.demarrerTrace();
      expect(b.sourceTrace.actif, c.collecteId);
    });

    test('l\'engin effacé après le départ : la collecte ne se termine pas', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      await c.repondre('engin', null);
      final anomalies = await c.terminer();
      expect(anomalies.map((a) => a.code), contains(CodeAnomalie.enginAbsent));
      expect(c.modifiable, isTrue, reason: 'la collecte reste un brouillon');
      expect(b.sourceTrace.actif, c.collecteId, reason: 'la trace n\'est pas arrêtée');
      await c.repondre('engin', 'e-2');
      expect(await c.terminer(), isEmpty);
    });

    test('localisation désactivée : la trace est refusée, rien n\'est écrit', () async {
      final c = await collecteAvecEngin(b);
      b.sourceTrace.refuserDemarrage = true;
      await expectLater(c.demarrerTrace(),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.gpsDesactive)));
      expect(await b.depot.trace(c.collecteId), isNull, reason: 'aucune trace « en cours » qui ne mesure rien');
      expect(c.trace!.etat, isNull);
      b.sourceTrace.refuserDemarrage = false;
      await c.demarrerTrace();
      expect(c.trace!.etat, EtatTrace.enCours);
    });

    test('un point posé sur une position trop ancienne est refusé', () async {
      final c = await collecteAvecEngin(b);
      final ancienne = PositionMesuree(
          latitude: 36.8, longitude: 10.18, horodatage: DateTime.now().toUtc().subtract(const Duration(minutes: 3)));
      await expectLater(c.poserPoint(ancienne),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.positionPerimee)));
      expect(c.moteur.instances('group_yr3lt49'), isEmpty, reason: 'aucune instance créée');
      expect(await b.depot.pointsPoses(c.collecteId), isEmpty);
      await c.poserPoint(positionRecente(36.8, 10.18));
      expect(await b.depot.pointsPoses(c.collecteId), hasLength(1));
    });

    test('un formulaire qui ne désigne aucun engin ne trace pas', () async {
      final def = definitionReference();
      // Le même formulaire sans la question des engins, et sans l'engin décrit
      // (sa branche terrain le décrit par le type et le matricule).
      def.remove('engin_decrit');
      void retirer(List<dynamic> l) {
        l.removeWhere((n) => (n as Map)['nom'] == 'engin');
        for (final n in l) {
          retirer(((n as Map)['enfants'] as List?) ?? []);
        }
      }

      retirer(def['questions'] as List);
      await b.depot.enregistrerFormulaire(
        versionId: 'v-sans-engin',
        formulaireId: 'f-sans-engin',
        code: 'sans_engin',
        numero: 1,
        titre: const Libelle(fr: 'TEST sans engin'),
        definition: def,
      );
      final c = await ControleurCollecte.nouvelle(
          depot: b.depot, versionId: 'v-sans-engin', dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      await c.brancherTrace(b.traces);
      expect(c.enginPourTrace, EtatEngin.aucuneQuestion);
      await expectLater(c.demarrerTrace(),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.formulaireSansEngin)));
    });

    test('un seul trajet à la fois : le service ne trace pas deux collectes', () async {
      final a = await collecteAvecEngin(b);
      final c = await collecteAvecEngin(b);
      await a.demarrerTrace();
      await expectLater(c.demarrerTrace(),
          throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.autreCollecte)));
      expect(b.sourceTrace.actif, a.collecteId);
    });

    test('couper sans trajet lancé, ou dans un tronçon vide, est refusé', () async {
      final c = await collecteAvecEngin(b);
      await expectLater(c.couperIci(),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.aucunTronconOuvert)));
      await c.demarrerTrace();
      await expectLater(c.couperIci(),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.tronconVide)));
    });

    test('une collecte terminée ne reçoit plus de point, même si le service en livre encore un', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 3);
      expect(await c.terminer(), isEmpty);
      expect(b.sourceTrace.actif, isNull, reason: 'Terminer arrête le service');
      // Une mesure en retard, livrée après l'arrêt (le service relancé à la
      // main pour la simuler).
      await b.sourceTrace.demarrer(c.collecteId, e.reglage, e.textes);
      await rouler(b, e, 1, depuis: 3);
      expect(await b.depot.pointsTrace(c.collecteId), hasLength(3));
    });
  });

  group('enregistrement', () {
    test('chaque point est écrit dans la base dès sa réception (F4.9)', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      expect(b.sourceTrace.reglage!.cadenceMs, 5000, reason: 'le réglage du formulaire de la FNCT : 5 s');
      expect(b.sourceTrace.textes, isNotNull, reason: 'la notification permanente a ses textes');
      for (var i = 0; i < 4; i++) {
        await rouler(b, e, 1, depuis: i);
        final enBase = await b.depot.pointsTrace(c.collecteId);
        expect(enBase, hasLength(i + 1), reason: 'écrit avant la mesure suivante');
        expect(enBase.last.rang, i + 1);
      }
      expect(c.moteur.trajetEnregistre, isTrue);
      final ligne = await b.depot.trace(c.collecteId);
      expect(ligne!.batterieDebut, 80);
      expect(ligne.etat, EtatTrace.enCours);
    });

    test('intervalle en mètres choisi par l\'agent : le service et le tri suivent', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace(reglage: c.trace!.reglage.choisi(mode: ModeIntervalle.metres, distanceM: 50));
      final e = c.trace!;
      expect(b.sourceTrace.reglage!.distanceDemandeeM, 50);
      // Une mesure par seconde, 20 m plus loin à chaque fois : un point tous
      // les trois pas (60 m).
      await rouler(b, e, 10, pas: 1, metres: 20);
      expect(e.points.map((p) => p.seq), [1, 4, 7, 10]);
      expect((await b.depot.trace(c.collecteId))!.reglage['origine'], 'agent');
    });

    test('pause et reprise : rien n\'est mesuré pendant la pause, la pause est consignée', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 2);
      await c.mettreTraceEnPause();
      expect(b.sourceTrace.enPause, isTrue);
      await rouler(b, e, 3, depuis: 2);
      expect(e.points, hasLength(2));
      await c.demarrerTrace(); // reprend
      expect(e.etat, EtatTrace.enCours);
      await rouler(b, e, 2, depuis: 5);
      expect(e.points, hasLength(4));
      final pauses = await b.depot.pauses(c.collecteId);
      expect(pauses, hasLength(1));
      expect(pauses.single.fin, isNotNull);
    });

    test('points de mauvaise précision : gardés en base, marqués, hors de la longueur', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 2);
      await rouler(b, e, 1, depuis: 2, precision: 40);
      await rouler(b, e, 1, depuis: 3, precision: null);
      final enBase = await b.depot.pointsTrace(c.collecteId);
      expect(enBase.map((p) => p.ecarte), [false, false, true, true]);
      expect(e.pointsFiables, hasLength(2));
      expect(e.nombreEcartes, 2);
      expect(e.longueurTotaleM, closeTo(30, 1));
    });
  });

  group('reprise après un arrêt involontaire (F4.9)', () {
    test('l\'application meurt, le service continue : à la réouverture, le journal est rattrapé', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 3);
      // Android tue l'application : plus personne n'écoute ; le service
      // continue d'écrire son journal, dont une dernière ligne coupée.
      c.trace!.dispose();
      b.sourceTrace.applicationEcoute = false;
      for (var i = 3; i < 8; i++) {
        b.sourceTrace.emettre(
            latitude: 36.8 + i * 30 / 111195, longitude: 10.18, instant: t0.add(Duration(seconds: i * 5)));
      }
      b.sourceTrace.couperDerniereLigne(c.collecteId);
      expect(await b.depot.pointsTrace(c.collecteId), hasLength(3));

      // L'application redémarre : un nouveau registre, comme un nouveau
      // processus ; la trace en cours reprend sans que l'agent rouvre sa
      // collecte.
      b.sourceTrace.applicationEcoute = true;
      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie, textes: textesEssai);
      expect(await registre.reprendreTracesActives(b.depot, Banc.nouvelId), 1);
      final e = await registre.ouvrir(depot: b.depot, collecteId: c.collecteId, nouvelId: Banc.nouvelId);
      expect(e.relances, 0, reason: 'le service tournait encore');
      final enBase = await b.depot.pointsTrace(c.collecteId);
      expect(enBase.map((p) => p.rang), [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(enBase.map((p) => p.seq), [1, 2, 3, 4, 5, 6, 7, 8], reason: 'aucun point perdu, aucun en double');

      // La suite arrive en direct, sans trou ni doublon.
      await rouler(b, e, 2, depuis: 8);
      expect((await b.depot.pointsTrace(c.collecteId)).map((p) => p.rang), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
    });

    test('Android a tué le service aussi : il est relancé à la réouverture, rien de déjà enregistré n\'est perdu', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 4);
      c.trace!.dispose();
      b.sourceTrace.tuerService();
      expect(b.sourceTrace.emettre(latitude: 36.9, longitude: 10.2, instant: t0.add(const Duration(minutes: 5))),
          isNull, reason: 'service arrêté : aucune mesure');

      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie, textes: textesEssai);
      final e = await registre.ouvrir(depot: b.depot, collecteId: c.collecteId, nouvelId: Banc.nouvelId);
      expect(e.relances, 1);
      expect(b.sourceTrace.actif, c.collecteId, reason: 'le service a été relancé');
      expect(e.points, hasLength(4));
      await rouler(b, e, 2, depuis: 10);
      expect((await b.depot.pointsTrace(c.collecteId)).map((p) => p.rang), [1, 2, 3, 4, 5, 6]);
    });

    test('une trace en pause reste en pause à la réouverture', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      await c.mettreTraceEnPause();
      c.trace!.dispose();
      b.sourceTrace.tuerService();
      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie, textes: textesEssai);
      final e = await registre.ouvrir(depot: b.depot, collecteId: c.collecteId, nouvelId: Banc.nouvelId);
      expect(e.etat, EtatTrace.enPause);
      expect(b.sourceTrace.actif, isNull, reason: 'pas de relance pendant une pause');
    });

    test('le même enregistreur pour une collecte rouverte : pas deux numérotations', () async {
      final c = await collecteAvecEngin(b);
      final d = await ControleurCollecte.reprendre(
          depot: b.depot, collecteId: c.collecteId, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      await d.brancherTrace(b.traces);
      expect(identical(c.trace, d.trace), isTrue);
    });
  });

  group('tronçons et points posés (F4.7, F4.8)', () {
    test('couper ici, poser des points, corriger le découpage après coup', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 5);
      final i1 = await c.poserPoint(positionRecente(36.801, 10.18, precision: 3));
      expect(c.moteur.valeur('Localisation', index: i1), startsWith('36.801 10.18'),
          reason: 'le geopoint du point est rempli');
      final ferme = await c.couperIci();
      expect(ferme.rangFin, 5);
      await rouler(b, e, 4, depuis: 5);
      final i2 = await c.poserPoint(positionRecente(36.802, 10.18));

      final poses = await b.depot.pointsPoses(c.collecteId);
      expect(poses, hasLength(2));
      final instances = c.moteur.instances('group_yr3lt49');
      expect(poses.map((p) => p.instanceId), [instances[i1].id, instances[i2].id]);
      expect(poses[0].tronconId, e.troncons[0].id);
      expect(poses[1].tronconId, e.troncons[1].id);
      expect(poses[0].rangTrace, 5);

      // La coupure était trop tard : la fin du tronçon 1 recule de deux points.
      // Le premier point posé (au rang 5) passe dans le tronçon 2.
      await c.corrigerCoupure(0, 3);
      expect(e.troncons[0].rangFin, 3);
      expect(e.troncons[1].rangDebut, 4);
      expect((await b.depot.pointsPoses(c.collecteId)).first.tronconId, e.troncons[1].id);
      expect((await b.depot.troncons(c.collecteId))[0].rangFin, 3, reason: 'écrit en base');

      // Un point retiré de la répétition quitte la carte.
      await c.retirerInstance('group_yr3lt49', i1);
      expect(await b.depot.pointsPoses(c.collecteId), hasLength(1));
      expect(e.pointsPoses, hasLength(1));
    });

    test('un point posé sans trajet lancé reste un point relevé, sans tronçon', () async {
      final c = await collecteAvecEngin(b);
      await c.poserPoint(positionRecente(36.8, 10.18));
      final poses = await b.depot.pointsPoses(c.collecteId);
      expect(poses.single.tronconId, isNull);
    });

    test('les questions du groupe `troncon` partent sur leur tronçon, pas dans la racine', () async {
      // Le formulaire de référence n'a pas de groupe `troncon` : un
      // formulaire de test en ajoute un (une question requise).
      final def = definitionReference();
      (def['questions'] as List).add({
        'nom': 'troncon',
        'type': 'groupe',
        'role': 'troncon',
        'ligne': 900,
        'libelle': {'fr': 'Tronçon'},
        'enfants': [
          {
            'nom': 'mode_troncon',
            'type': 'text',
            'ligne': 901,
            'requis': true,
            'libelle': {'fr': 'Mode de collecte du tronçon'},
          },
        ],
      });
      def['troncon'] = 'troncon';
      await b.depot.enregistrerFormulaire(
        versionId: 'v-troncon',
        formulaireId: 'f-troncon',
        code: 'troncon',
        numero: 1,
        titre: const Libelle(fr: 'TEST tronçons'),
        definition: def,
      );
      final c = await collecteAvecEngin(b, versionId: 'v-troncon');
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 3);
      final ferme = await c.couperIci();
      expect(e.tronconEnSaisie, ferme.id, reason: 'les questions du tronçon fermé sont posées');
      expect(c.moteur.anomaliesGroupe('troncon').single.code, CodeAnomalie.requise);
      await c.repondre('mode_troncon', 'porte-à-porte');
      await c.enregistrerTroncon();
      expect(e.tronconEnSaisie, isNull);
      expect(e.troncons.first.reponses, {'mode_troncon': 'porte-à-porte'});
      expect(c.moteur.valeur('mode_troncon'), '', reason: 'la racine est libre pour le tronçon suivant');
      // Le tronçon suivant, laissé en saisie, s'enregistre à « Terminer ».
      await rouler(b, e, 2, depuis: 3);
      final second = await c.couperIci();
      await c.repondre('mode_troncon', 'points de regroupement');
      expect(await c.terminer(), isEmpty);
      final envoi = (await b.depot.collecte(c.collecteId))!.envoi!;
      expect((envoi['reponses'] as Map).containsKey('mode_troncon'), isFalse);
      final troncons = (envoi['trace'] as Map)['troncons'] as List;
      expect(troncons.map((t) => (t as Map)['reponses']), [
        {'mode_troncon': 'porte-à-porte'},
        {'mode_troncon': 'points de regroupement'},
      ], reason: 'le dernier tronçon, coupé juste avant la fin, n\'a aucun point : il ne part pas');
      expect((troncons[1] as Map)['id'], second.id);
    });
  });

  group('ce qui part vers SIIPI', () {
    test('la trace part avec la collecte : points, tronçons, points posés, pauses, batterie ; jamais un compte', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 3);
      await c.mettreTraceEnPause();
      await c.demarrerTrace();
      await rouler(b, e, 3, depuis: 3, precision: 30);
      await c.poserPoint(positionRecente(36.8, 10.18));
      b.batterie.niveau = const NiveauBatterie(pourcentage: 71, enCharge: false);
      expect(await c.terminer(), isEmpty);

      final envoi = (await b.depot.collecte(c.collecteId))!.envoi!;
      final trace = envoi['trace'] as Map<String, dynamic>;
      expect(trace['question'], 'trajet');
      expect(trace['reglage'], {
        'mode': 'secondes',
        'intervalle_s': 5,
        'distance_m': null,
        'seuil_precision_m': 15.0,
        'origine': 'formulaire',
      });
      expect(trace['points'], hasLength(6));
      expect((trace['points'] as List).where((p) => (p as Map)['ecarte'] == true), hasLength(3));
      expect((trace['points'] as List).first, containsPair('vitesse_kmh', 18.0));
      expect(trace['pauses'], hasLength(1));
      expect(trace['batterie'], {'debut_pct': 80, 'fin_pct': 71, 'consommee_pct': 9, 'en_charge_vue': false});
      expect(trace['troncons'], [
        allOf(containsPair('rang_fin', 6), containsPair('ferme_le', trace['arretee_le'])),
      ], reason: 'le dernier tronçon part fermé, sur le dernier rang, à l\'heure de l\'arrêt');
      expect(trace['points_poses'], hasLength(1));
      expect(trace['arretee_le'], isNotNull);
      expect(DateTime.parse(trace['commencee_le'] as String), isNotNull);
      expect(envoi['reponses'], isNot(contains('trajet')), reason: 'le trajet vit dans la trace, pas en réponse');

      // Ligne rouge : rien qui désigne une personne, ni dans l'envoi de la
      // trace, ni dans les tables de la trace sur le téléphone.
      final texte = jsonEncode(trace);
      for (final interdit in ['depose', 'agent', 'user', 'compte', 'nom', 'email', 'device', 'telephone']) {
        expect(texte.contains('"$interdit'), isFalse, reason: 'clé interdite : $interdit');
      }
      for (final table in ['traces', 'points_trace', 'troncons', 'points_poses', 'pauses_trace']) {
        final colonnes = (await b.db.rawQuery('PRAGMA table_info($table)')).map((l) => l['name'] as String);
        expect(colonnes.where((n) => RegExp('compte|user|agent|depose|nom|email').hasMatch(n)), isEmpty,
            reason: 'table $table');
      }

      // Le journal du service est effacé : tout est en base et dans l'envoi.
      expect(await b.sourceTrace.lireJournal(c.collecteId), isEmpty);
    });

    test('batterie : un téléphone mis en charge rend la consommation non mesurable', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      b.batterie.niveau = const NiveauBatterie(pourcentage: 90, enCharge: true);
      expect(await c.terminer(), isEmpty);
      final trace = (await b.depot.collecte(c.collecteId))!.envoi!['trace'] as Map;
      expect((trace['batterie'] as Map).containsKey('consommee_pct'), isFalse);
      expect((trace['batterie'] as Map)['en_charge_vue'], isTrue);
    });

    test('un trajet requis sans point fiable empêche de terminer', () async {
      final def = definitionReference();
      void requis(List<dynamic> l) {
        for (final n in l) {
          final m = n as Map;
          if (m['nom'] == 'trajet') m['requis'] = true;
          requis((m['enfants'] as List?) ?? []);
        }
      }

      requis(def['questions'] as List);
      await b.depot.enregistrerFormulaire(
        versionId: 'v-trajet-requis',
        formulaireId: 'f-trajet-requis',
        code: 'trajet_requis',
        numero: 1,
        titre: const Libelle(fr: 'TEST trajet requis'),
        definition: def,
      );
      final c = await collecteAvecEngin(b, versionId: 'v-trajet-requis');
      expect((await c.terminer()).map((a) => a.code), contains(CodeAnomalie.trajetAbsent));
      await c.demarrerTrace();
      await rouler(b, c.trace!, 1, precision: 50);
      expect((await c.terminer()).map((a) => a.code), contains(CodeAnomalie.trajetAbsent),
          reason: 'un point écarté n\'est pas un trajet');
      await rouler(b, c.trace!, 1, depuis: 1);
      expect((await c.terminer()).map((a) => a.code), isNot(contains(CodeAnomalie.trajetAbsent)));
    });
  });

  group('base locale', () {
    test('un téléphone passé de F3 à F4 garde ses collectes, et reçoit les tables de la trace', () async {
      final chemin = p.join(b.dossier.path, 'f3.db');
      final ancienne = await databaseFactoryFfi.openDatabase(chemin,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) async {
              await db.execute('CREATE TABLE collectes (id TEXT PRIMARY KEY, etat TEXT)');
              await db.insert('collectes', {'id': 'c-f3', 'etat': 'brouillon'});
            },
          ));
      await ancienne.close();
      final db = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
      expect(await db.getVersion(), versionSchema);
      final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((l) => l['name'])
          .toSet();
      expect(tables, containsAll(['traces', 'points_trace', 'troncons', 'points_poses', 'pauses_trace']));
      expect(await db.query('collectes'), hasLength(1));
      await db.close();
    });

    test('la purge emporte la trace avec sa collecte, après l\'accusé', () async {
      final horloge = HorlogeFixe(DateTime(2026, 11, 19, 8));
      final depot = Depot(b.db, horloge: horloge);
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      expect(await c.terminer(), isEmpty);
      await b.db.update('collectes', {'etat': EtatCollecte.recue, 'recue_le': '2026-11-01T08:00:00.000+01:00'},
          where: 'id = ?', whereArgs: [c.collecteId]);
      expect(await depot.purger(), 1);
      expect(await b.db.query('points_trace'), isEmpty);
      expect(await b.db.query('traces'), isEmpty);
    });
  });

  group('relecture de F4', () {
    /// Un formulaire de test avec un groupe `troncon` (une question requise).
    Future<ControleurCollecte> collecteAvecTroncon() async {
      final def = definitionReference();
      (def['questions'] as List).add({
        'nom': 'troncon',
        'type': 'groupe',
        'role': 'troncon',
        'ligne': 900,
        'libelle': {'fr': 'Tronçon'},
        'enfants': [
          {
            'nom': 'mode_troncon',
            'type': 'text',
            'ligne': 901,
            'requis': true,
            'libelle': {'fr': 'Mode de collecte du tronçon'},
          },
        ],
      });
      def['troncon'] = 'troncon';
      await b.depot.enregistrerFormulaire(
        versionId: 'v-troncon-relecture',
        formulaireId: 'f-troncon-relecture',
        code: 'troncon_relecture',
        numero: 1,
        titre: const Libelle(fr: 'TEST tronçons'),
        definition: def,
      );
      return collecteAvecEngin(b, versionId: 'v-troncon-relecture');
    }

    test('la feuille d\'un tronçon fermée sans « Enregistrer » puis rouverte garde ses réponses', () async {
      final c = await collecteAvecTroncon();
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 3);
      final ferme = await c.couperIci();
      await c.repondre('mode_troncon', 'porte-à-porte');
      // La feuille est fermée d'un glissement, puis rouverte depuis la
      // feuille du trajet : rien n'est effacé.
      await c.ouvrirSaisieTroncon(ferme.id);
      expect(c.moteur.valeur('mode_troncon'), 'porte-à-porte');
      expect(e.tronconEnSaisie, ferme.id);
      await c.enregistrerTroncon();
      expect(e.troncons.first.reponses, {'mode_troncon': 'porte-à-porte'});
    });

    test('un tronçon requis non renseigné empêche de terminer ; le dernier est posé avant la fin', () async {
      final c = await collecteAvecTroncon();
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 3);
      await c.couperIci();
      // La feuille du premier tronçon est fermée sans réponse.
      await rouler(b, e, 2, depuis: 3);
      // Le dernier tronçon (sans « Couper ici ») est à poser avant la fin.
      expect(c.tronconAPoserAvantFin()?.id, e.troncons.last.id);
      final anomalies = await c.terminer();
      final duTroncon = anomalies.where((a) => a.code == CodeAnomalie.tronconARenseigner).toList();
      expect(duTroncon.map((a) => a.troncon), [1, 2], reason: 'chaque tronçon contrôlé sur ses propres réponses');
      expect(duTroncon.every((a) => a.question == 'mode_troncon'), isTrue);
      expect(c.modifiable, isTrue);
      expect(e.etat, EtatTrace.enCours, reason: 'rien n\'est figé tant qu\'une anomalie reste');

      await c.ouvrirSaisieTroncon(e.troncons[0].id);
      await c.repondre('mode_troncon', 'porte-à-porte');
      await c.enregistrerTroncon();
      await c.ouvrirSaisieTroncon(e.troncons[1].id);
      await c.repondre('mode_troncon', 'regroupement');
      expect(c.tronconAPoserAvantFin(), isNull, reason: 'le dernier est en saisie');
      expect(await c.terminer(), isEmpty);
      final troncons = ((await b.depot.collecte(c.collecteId))!.envoi!['trace'] as Map)['troncons'] as List;
      expect(troncons.map((t) => (t as Map)['reponses']), [
        {'mode_troncon': 'porte-à-porte'},
        {'mode_troncon': 'regroupement'},
      ]);
      expect(c.moteur.valeur('mode_troncon'), '', reason: 'la racine est rendue telle quelle après le contrôle');
    });

    test('une collecte rouverte qui reprend son trajet : l\'arrêt est consigné comme une pause', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 2);
      expect(await c.terminer(), isEmpty);
      final arretee = (await b.depot.trace(c.collecteId))!.arreteeLe!;
      await c.rouvrir();
      await c.demarrerTrace();
      expect(e.etat, EtatTrace.enCours);
      final pauses = await b.depot.pauses(c.collecteId);
      expect(pauses, hasLength(1));
      expect(pauses.single.debut, arretee);
      expect(pauses.single.fin, isNotNull);
      expect((await b.depot.trace(c.collecteId))!.arreteeLe, isNull);
    });

    test('batterie : un niveau qui monte, ou une charge vue par le service, n\'est jamais une consommation', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      // Branché puis débranché entre deux lectures : le niveau a monté.
      b.batterie.niveau = const NiveauBatterie(pourcentage: 95, enCharge: false);
      expect(await c.trace!.batterieConsommee(), isNull);
      expect(await c.terminer(), isEmpty);
      final batterie = ((await b.depot.collecte(c.collecteId))!.envoi!['trace'] as Map)['batterie'] as Map;
      expect(batterie.containsKey('consommee_pct'), isFalse);

      // Le service voit la mise en charge (ACTION_POWER_CONNECTED), même
      // quand le niveau final paraît plus bas.
      final d = await collecteAvecEngin(b);
      b.batterie.niveau = const NiveauBatterie(pourcentage: 80, enCharge: false);
      await d.demarrerTrace();
      await rouler(b, d.trace!, 1);
      b.sourceTrace.signaler(NatureEvenement.charge, DateTime.now());
      await d.trace!.rattraper();
      b.batterie.niveau = const NiveauBatterie(pourcentage: 70, enCharge: false);
      expect(await d.terminer(), isEmpty);
      final bd = ((await b.depot.collecte(d.collecteId))!.envoi!['trace'] as Map)['batterie'] as Map;
      expect(bd['en_charge_vue'], isTrue);
      expect(bd.containsKey('consommee_pct'), isFalse);
    });

    test('une panne du GPS se voit : en direct, et au journal pour une application qui n\'écoutait pas', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 1);
      expect(e.gpsEnPanne, isFalse);
      b.sourceTrace.signaler(NatureEvenement.gpsCoupe, DateTime.now());
      await Banc.attendre(() async => e.gpsEnPanne, limite: const Duration(seconds: 5));
      expect(b.sourceTrace.emettre(latitude: 36.9, longitude: 10.2, instant: t0), isNull,
          reason: 'GPS coupé : aucune mesure');
      b.sourceTrace.signaler(NatureEvenement.gpsRetabli, DateTime.now());
      await Banc.attendre(() async => !e.gpsEnPanne, limite: const Duration(seconds: 5));

      // L'application meurt ; la panne survient sans elle ; à la réouverture,
      // le journal la dit.
      e.dispose();
      b.sourceTrace.applicationEcoute = false;
      b.sourceTrace.signaler(NatureEvenement.gpsCoupe, DateTime.now());
      b.sourceTrace.applicationEcoute = true;
      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie, textes: textesEssai);
      final rouverte = await registre.ouvrir(depot: b.depot, collecteId: c.collecteId, nouvelId: Banc.nouvelId);
      expect(rouverte.gpsEnPanne, isTrue);
    });

    test('la langue change : le service qui trace repart avec les textes de l\'agent', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final avant = b.sourceTrace.demarrages;
      const arabe = TextesNotification(titre: 'ع', enCours: 'ع ع', enPause: 'ع ع ع', gpsCoupe: 'ع ع ع ع');
      await b.traces.poserTextes(arabe);
      expect(b.sourceTrace.textes, arabe);
      expect(b.sourceTrace.demarrages, avant + 1);
      await b.traces.poserTextes(arabe);
      expect(b.sourceTrace.demarrages, avant + 1, reason: 'mêmes textes : pas de relance');
      // En pause, le service n'est pas relancé (il reprendrait la mesure).
      await c.mettreTraceEnPause();
      await b.traces.poserTextes(textesEssai);
      expect(b.sourceTrace.enPause, isTrue);
      expect(b.sourceTrace.demarrages, avant + 1);
    });

    test('au démarrage, la notification prend la langue de l\'agent, tirée des fichiers ARB', () {
      final ar = textesNotification(textesHorsEcran('ar', 'fr'));
      final fr = textesNotification(textesHorsEcran(null, 'en'));
      final telephone = textesNotification(textesHorsEcran(null, 'ar'));
      expect(ar, telephone, reason: 'sans choix de l\'agent, la langue du téléphone si c\'est l\'arabe');
      expect(fr.enCours, isNot(ar.enCours));
      expect(RegExp('[\u0600-\u06FF]').hasMatch(ar.enCours), isTrue);
      expect(RegExp('[\u0600-\u06FF]').hasMatch(ar.gpsCoupe), isTrue);
      expect(RegExp('[\u0600-\u06FF]').hasMatch(fr.enCours), isFalse);
    });

    test('le réglage par défaut de SIIPI part avec l\'origine « defaut »', () async {
      final reference = (await b.depot.formulaires()).single.versionId;
      final def = definitionReference();
      def['trace'] = {'question': 'trajet', 'intervalle_s': 5, 'distance_m': null, 'intervalle_origine': 'defaut'};
      await b.depot.enregistrerFormulaire(
        versionId: 'v-defaut',
        formulaireId: 'f-defaut',
        code: 'defaut',
        numero: 1,
        titre: const Libelle(fr: 'TEST défaut'),
        definition: def,
      );
      final c = await collecteAvecEngin(b, versionId: 'v-defaut');
      expect(c.trace!.reglage.origine, OrigineReglage.defaut);
      await c.demarrerTrace();
      expect((await b.depot.trace(c.collecteId))!.reglage['origine'], 'defaut');
      // Le formulaire de la FNCT, lui, donne son intervalle.
      final f = await collecteAvecEngin(b, versionId: reference);
      expect(f.trace!.reglage.origine, OrigineReglage.formulaire);
    });

    test('chemin réel : mesures livrées en direct, sans relire le journal, et numéros sautés rattrapés', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      PositionTrace? mesure(int i, {bool enDirect = true}) => b.sourceTrace.emettre(
          latitude: 36.8 + i * 30 / 111195,
          longitude: 10.18,
          instant: t0.add(Duration(seconds: i * 5)),
          enDirect: enDirect);
      mesure(0);
      mesure(1);
      await attendrePoints(e, 2);
      // 3 et 4 vont au journal sans passer en direct (application occupée).
      mesure(2, enDirect: false);
      mesure(3, enDirect: false);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(e.points, hasLength(2), reason: 'rien ne relit le journal tant que rien ne manque');
      // Le 5 arrive en direct : le numéro sauté fait rattraper 3 et 4 d'abord.
      mesure(4);
      await attendrePoints(e, 5);
      expect(e.points.map((p) => p.seq), [1, 2, 3, 4, 5]);
      expect((await b.depot.pointsTrace(c.collecteId)).map((p) => p.rang), [1, 2, 3, 4, 5]);
    });

    test('un numéro réémis n\'est gardé qu\'une fois, et le service relancé ne réutilise aucun numéro', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      final p2 = b.sourceTrace.emettre(latitude: 36.8, longitude: 10.18, instant: t0)!;
      b.sourceTrace.emettre(latitude: 36.8003, longitude: 10.18, instant: t0.add(const Duration(seconds: 5)));
      await attendrePoints(e, 2);
      b.sourceTrace.relivrer(p2);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await e.rattraper();
      expect(e.points, hasLength(2), reason: 'la même mesure, livrée deux fois, n\'est qu\'un point');

      // Le service est tué avant d'avoir écrit son compteur ; relancé, il
      // reprend la numérotation depuis son journal : la mesure suivante est
      // la 3, jamais une seconde 2 qui serait ignorée.
      b.sourceTrace.perdreCompteur(c.collecteId);
      final p3 = b.sourceTrace.emettre(latitude: 36.8006, longitude: 10.18, instant: t0.add(const Duration(seconds: 10)));
      expect(p3!.seq, 3);
      await attendrePoints(e, 3);
      expect(e.points.map((p) => p.seq), [1, 2, 3]);
    });

    test('la purge efface aussi le GPX exporté de la collecte, et lui seul', () async {
      final horloge = HorlogeFixe(DateTime(2026, 11, 19, 8));
      final depot = Depot(b.db, horloge: horloge)..dossierExports = p.join(b.dossier.path, 'exports');
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      expect(await c.terminer(), isEmpty);
      final dossier = Directory(depot.dossierExports!)..createSync(recursive: true);
      final sien = File(p.join(dossier.path, nomExportGpx('2026-11-19', c.collecteId)))..writeAsStringSync('<gpx/>');
      final autre = File(p.join(dossier.path, nomExportGpx('2026-11-19', 'autre-collecte')))..writeAsStringSync('<gpx/>');
      await b.db.update('collectes', {'etat': EtatCollecte.recue, 'recue_le': '2026-11-01T08:00:00.000+01:00'},
          where: 'id = ?', whereArgs: [c.collecteId]);
      expect(await depot.purger(), 1);
      expect(sien.existsSync(), isFalse, reason: 'les positions de la tournée ne restent pas sur le téléphone');
      expect(autre.existsSync(), isTrue);
    });
  });
}
