/// Les lectures et écritures de la trace dans la base locale (F4).
///
/// Une règle y vit : la trace d'une collecte ne s'écrit que tant que la
/// collecte est un brouillon. Une mesure arrivée après « Terminer » (le
/// service ne s'arrête pas à la milliseconde) n'entre pas dans une collecte
/// figée pour l'envoi.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../commun/horodatage.dart';
import '../objets/objet_libre.dart';
import '../trace/decoupage.dart';
import '../trace/point_trace.dart';
import 'base_locale.dart';
import 'depot.dart';

abstract final class EtatTrace {
  static const enCours = 'en_cours';
  static const enPause = 'en_pause';
  static const arretee = 'arretee';
}

class TraceLocale {
  const TraceLocale({
    required this.collecteId,
    required this.etat,
    required this.reglage,
    required this.commenceeLe,
    this.arreteeLe,
    this.batterieDebut,
    this.batterieFin,
    this.enChargeVue = false,
    this.tronconEnSaisie,
  });

  final String collecteId;
  final String etat;
  final Map<String, dynamic> reglage;
  final String commenceeLe;
  final String? arreteeLe;
  final int? batterieDebut;
  final int? batterieFin;
  final bool enChargeVue;
  final String? tronconEnSaisie;

  static TraceLocale depuisLigne(Map<String, Object?> l) => TraceLocale(
        collecteId: l['collecte_id'] as String,
        etat: l['etat'] as String,
        reglage: jsonDecode(l['reglage'] as String) as Map<String, dynamic>,
        commenceeLe: l['commencee_le'] as String,
        arreteeLe: l['arretee_le'] as String?,
        batterieDebut: l['batterie_debut'] as int?,
        batterieFin: l['batterie_fin'] as int?,
        enChargeVue: l['en_charge_vue'] == 1,
        tronconEnSaisie: l['troncon_en_saisie'] as String?,
      );
}

class Pause {
  const Pause({required this.debut, this.fin});
  final String debut;
  final String? fin;
  Map<String, dynamic> versEnvoi() => {'debut': debut, if (fin != null) 'fin': fin};
}

const String _brouillon = "(SELECT etat FROM collectes WHERE id = ?) = '${EtatCollecte.brouillon}'";

extension DepotTrace on Depot {
  String get _instant => instantAvecDecalage(horloge.maintenant());

  /// Les collectes dont la trace était en cours ou en pause : à reprendre au
  /// démarrage de l'application, même si l'agent ne rouvre pas la collecte.
  Future<List<String>> collectesATraceActive() async => (await db.query('traces',
          columns: ['collecte_id'], where: 'etat IN (?, ?)', whereArgs: [EtatTrace.enCours, EtatTrace.enPause]))
      .map((l) => l['collecte_id'] as String)
      .toList();

  Future<TraceLocale?> trace(String collecteId) async {
    final l = await db.query('traces', where: 'collecte_id = ?', whereArgs: [collecteId]);
    return l.isEmpty ? null : TraceLocale.depuisLigne(l.first);
  }

  /// La trace commence, avec son premier tronçon ouvert. Refusée si la
  /// collecte n'est pas un brouillon.
  Future<void> creerTrace({
    required String collecteId,
    required Map<String, dynamic> reglage,
    required Troncon premier,
    int? batterieDebut,
    bool enCharge = false,
  }) async {
    await db.transaction((t) async {
      final c = await t.query('collectes', columns: ['etat'], where: 'id = ?', whereArgs: [collecteId]);
      if (c.isEmpty || c.first['etat'] != EtatCollecte.brouillon) {
        throw CollecteInterdite(MotifInterdiction.nonModifiable, collecteId);
      }
      await t.insert('traces', {
        'collecte_id': collecteId,
        'etat': EtatTrace.enCours,
        'reglage': jsonEncode(reglage),
        'commencee_le': premier.ouvertLe,
        'batterie_debut': batterieDebut,
        'en_charge_vue': enCharge ? 1 : 0,
      });
      await t.insert('troncons', _ligneTroncon(collecteId, premier));
    });
  }

  Map<String, Object?> _ligneTroncon(String collecteId, Troncon x) => {
        'id': x.id,
        'collecte_id': collecteId,
        'rang': x.rang,
        'rang_debut': x.rangDebut,
        'rang_fin': x.rangFin,
        'ouvert_le': x.ouvertLe,
        'ferme_le': x.fermeLe,
        'reponses': x.reponses == null ? null : jsonEncode(x.reponses),
      };

  Future<void> changerEtatTrace(String collecteId, String etat) => db.update(
        'traces',
        {'etat': etat, 'arretee_le': etat == EtatTrace.arretee ? _instant : null},
        where: 'collecte_id = ? AND $_brouillon',
        whereArgs: [collecteId, collecteId],
      );

  Future<void> changerReglageTrace(String collecteId, Map<String, dynamic> reglage) => db.update(
        'traces',
        {'reglage': jsonEncode(reglage)},
        where: 'collecte_id = ? AND $_brouillon',
        whereArgs: [collecteId, collecteId],
      );

  /// Le niveau de batterie à l'arrêt ; « en charge » ne s'efface jamais : une
  /// charge vue une fois rend la consommation non mesurable.
  Future<void> noterBatterie(String collecteId, {int? fin, bool enCharge = false}) => db.rawUpdate(
        'UPDATE traces SET batterie_fin = ?, en_charge_vue = MAX(en_charge_vue, ?) WHERE collecte_id = ?',
        [fin, enCharge ? 1 : 0, collecteId],
      );

  // -------------------------------------------------------------------------
  // Points de trace
  // -------------------------------------------------------------------------

  /// Écrit un point dès sa réception. Rend `false` s'il était déjà là (même
  /// numéro du service) ou si la collecte n'est plus un brouillon.
  Future<bool> ajouterPointTrace(String collecteId, PointTrace p) async {
    final n = await db.rawInsert('''
      INSERT OR IGNORE INTO points_trace
        (collecte_id, rang, seq, horodatage, latitude, longitude, altitude, precision_m, vitesse_kmh, cap, ecarte, motif_ecart)
      SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
      WHERE $_brouillon''', [
      collecteId,
      p.rang,
      p.seq,
      p.horodatage,
      p.latitude,
      p.longitude,
      p.altitude,
      p.precisionM,
      p.vitesseKmh,
      p.cap,
      p.ecarte ? 1 : 0,
      p.motifEcart,
      collecteId,
    ]);
    return n > 0;
  }

  Future<List<PointTrace>> pointsTrace(String collecteId) async =>
      (await db.query('points_trace', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'rang'))
          .map(PointTrace.depuisLigne)
          .toList();

  // -------------------------------------------------------------------------
  // Tronçons
  // -------------------------------------------------------------------------

  Future<List<Troncon>> troncons(String collecteId) async {
    final l = await db.query('troncons', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'rang');
    return [
      for (final x in l)
        Troncon(
          id: x['id'] as String,
          rang: x['rang'] as int,
          rangDebut: x['rang_debut'] as int,
          rangFin: x['rang_fin'] as int?,
          ouvertLe: x['ouvert_le'] as String,
          fermeLe: x['ferme_le'] as String?,
          reponses: x['reponses'] == null
              ? null
              : (jsonDecode(x['reponses'] as String) as Map).map((k, v) => MapEntry(k.toString(), v.toString())),
        ),
    ];
  }

  /// Écrit le découpage entier (coupure, correction), les points posés et les
  /// objets libres (F5) réattribués, d'un seul geste.
  Future<void> ecrireDecoupage(String collecteId, List<Troncon> troncons,
      {List<PointPose> points = const [], List<ObjetLibre> objets = const []}) async {
    await db.transaction((t) async {
      final c = await t.query('collectes', columns: ['etat'], where: 'id = ?', whereArgs: [collecteId]);
      if (c.isEmpty || c.first['etat'] != EtatCollecte.brouillon) {
        throw CollecteInterdite(MotifInterdiction.nonModifiable, collecteId);
      }
      for (final x in troncons) {
        await t.insert('troncons', _ligneTroncon(collecteId, x), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final p in points) {
        await t.update('points_poses', {'troncon_id': p.tronconId},
            where: 'instance_id = ? AND collecte_id = ?', whereArgs: [p.instanceId, collecteId]);
      }
      for (final o in objets) {
        await t.update('objets_libres', {'troncon_id': o.tronconId},
            where: 'id = ? AND collecte_id = ?', whereArgs: [o.id, collecteId]);
      }
    });
  }

  Future<void> poserTronconEnSaisie(String collecteId, String? tronconId) => db.update(
        'traces',
        {'troncon_en_saisie': tronconId},
        where: 'collecte_id = ?',
        whereArgs: [collecteId],
      );

  // -------------------------------------------------------------------------
  // Points posés
  // -------------------------------------------------------------------------

  Future<void> ajouterPointPose(String collecteId, PointPose p) => db.insert('points_poses', {
        'instance_id': p.instanceId,
        'collecte_id': collecteId,
        'troncon_id': p.tronconId,
        'rang_trace': p.rangTrace,
        'horodatage': p.horodatage,
        'latitude': p.latitude,
        'longitude': p.longitude,
        'precision_m': p.precisionM,
      });

  Future<List<PointPose>> pointsPoses(String collecteId) async =>
      (await db.query('points_poses', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'horodatage'))
          .map((l) => PointPose(
                instanceId: l['instance_id'] as String,
                tronconId: l['troncon_id'] as String?,
                rangTrace: l['rang_trace'] as int,
                horodatage: l['horodatage'] as String,
                latitude: (l['latitude'] as num).toDouble(),
                longitude: (l['longitude'] as num).toDouble(),
                precisionM: (l['precision_m'] as num?)?.toDouble(),
              ))
          .toList();

  /// Une instance de point retirée d'un brouillon : son point posé part avec
  /// elle (il n'a jamais quitté le téléphone).
  Future<void> retirerPointsPosesSauf(String collecteId, Set<String> instancesGardees) async {
    for (final p in await pointsPoses(collecteId)) {
      if (!instancesGardees.contains(p.instanceId)) {
        await db.delete('points_poses', where: 'instance_id = ?', whereArgs: [p.instanceId]);
      }
    }
  }

  // -------------------------------------------------------------------------
  // Pauses
  // -------------------------------------------------------------------------

  Future<void> ouvrirPause(String collecteId) =>
      db.insert('pauses_trace', {'collecte_id': collecteId, 'debut': _instant},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> fermerPause(String collecteId) => db.update(
        'pauses_trace',
        {'fin': _instant},
        where: 'collecte_id = ? AND fin IS NULL',
        whereArgs: [collecteId],
      );

  /// Une pause déjà close : l'arrêt d'une trace qui reprend (collecte
  /// rouverte). Sans elle, l'arrêt partirait comme du trajet continu.
  Future<void> ajouterPause(String collecteId, {required String debut, required String fin}) =>
      db.insert('pauses_trace', {'collecte_id': collecteId, 'debut': debut, 'fin': fin},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  /// Le service a vu le téléphone mis en charge : la consommation de la
  /// tournée n'est plus mesurable. Ne s'efface jamais.
  Future<void> noterChargeVue(String collecteId) =>
      db.update('traces', {'en_charge_vue': 1}, where: 'collecte_id = ?', whereArgs: [collecteId]);

  Future<List<Pause>> pauses(String collecteId) async =>
      (await db.query('pauses_trace', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'debut'))
          .map((l) => Pause(debut: l['debut'] as String, fin: l['fin'] as String?))
          .toList();
}
