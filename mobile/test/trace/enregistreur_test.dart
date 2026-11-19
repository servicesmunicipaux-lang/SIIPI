// La trace d'une collecte (F4), contre la base locale réelle (SQLite sur le
// poste) et un service de trace simulé qui tient son journal comme
// `ServiceTrace.kt`. On commence par ce qui est refusé.
import 'dart:convert';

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
import 'package:siipi_terrain/trace/reglage_trace.dart';
import 'package:siipi_terrain/trace/registre_traces.dart';
import 'package:siipi_terrain/trace/source_trace.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../outils/banc.dart';

final t0 = DateTime.utc(2026, 11, 19, 7);

/// Une collecte du formulaire de référence, engin choisi dans la liste.
Future<ControleurCollecte> collecteAvecEngin(Banc b, {RegistreTraces? registre}) async {
  final c = await ControleurCollecte.nouvelle(
    depot: b.depot,
    versionId: (await b.depot.formulaires()).single.versionId,
    dossierMedias: b.dossierMedias,
    nouvelId: Banc.nouvelId,
  );
  await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
  await c.repondre('type_engin', 'benne');
  await c.repondre('engin', 'e-1');
  await c.brancherTrace(registre ?? b.traces);
  return c;
}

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
      // Saisie à la main (branche « Collecte depuis le terrain ») : la liste
      // n'est plus pertinente, l'engin est proposé.
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      expect(c.enginPourTrace, EtatEngin.propose);
      await c.demarrerTrace();
      expect(b.sourceTrace.actif, c.collecteId);
    });

    test('un formulaire qui ne désigne aucun engin ne trace pas', () async {
      final def = definitionReference();
      // Le même formulaire sans la question des engins.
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
      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie);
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

      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie);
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
      final registre = RegistreTraces(source: b.sourceTrace, batterie: b.batterie);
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
      final i1 = await c.poserPoint(PositionMesuree(
          latitude: 36.801, longitude: 10.18, precision: 3, altitude: 10, horodatage: t0.add(const Duration(seconds: 21))));
      expect(c.moteur.valeur('Localisation', index: i1), startsWith('36.801 10.18'),
          reason: 'le geopoint du point est rempli');
      final ferme = await c.couperIci();
      expect(ferme.rangFin, 5);
      await rouler(b, e, 4, depuis: 5);
      final i2 = await c.poserPoint(PositionMesuree(latitude: 36.802, longitude: 10.18, horodatage: t0.add(const Duration(seconds: 46))));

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
      await c.poserPoint(PositionMesuree(latitude: 36.8, longitude: 10.18, horodatage: t0));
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
      final c = await ControleurCollecte.nouvelle(
          depot: b.depot, versionId: 'v-troncon', dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.brancherTrace(b.traces);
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
        null,
      ]);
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
      await c.poserPoint(PositionMesuree(latitude: 36.8, longitude: 10.18, horodatage: t0.add(const Duration(seconds: 31))));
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
        containsPair('rang_fin', 6),
      ]);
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
      final c = await ControleurCollecte.nouvelle(
          depot: b.depot, versionId: 'v-trajet-requis', dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.brancherTrace(b.traces);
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
}
