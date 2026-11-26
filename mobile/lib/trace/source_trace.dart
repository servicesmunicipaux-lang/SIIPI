/// Le service de trace d'Android, et la batterie, derrière des interfaces que
/// les tests remplacent par une simulation.
///
/// Sur le téléphone, la trace vit dans un service de premier plan déclaré
/// (`ServiceTrace.kt`, notification permanente, type `location`) : il
/// continue écran éteint et application en arrière-plan (F4.1), écrit chaque
/// mesure dans son journal au moment où il la reçoit, et la passe à
/// l'application si elle écoute. Il ne connaît que la collecte : aucun
/// compte, aucun nom.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'point_trace.dart';
import 'reglage_trace.dart';

/// Les textes de la notification permanente, dans la langue de l'agent,
/// tirés des fichiers ARB : aucun texte en dur ne part au service.
class TextesNotification {
  const TextesNotification({
    required this.titre,
    required this.enCours,
    required this.enPause,
    required this.gpsCoupe,
  });
  final String titre;
  final String enCours;
  final String enPause;

  /// Dit dans la notification quand le récepteur GPS ne donne plus rien
  /// (localisation désactivée, ou écoute refusée par Android).
  final String gpsCoupe;

  @override
  bool operator ==(Object other) =>
      other is TextesNotification &&
      other.titre == titre &&
      other.enCours == enCours &&
      other.enPause == enPause &&
      other.gpsCoupe == gpsCoupe;

  @override
  int get hashCode => Object.hash(titre, enCours, enPause, gpsCoupe);
}

/// Ce que fait le service : la collecte qu'il trace, s'il est en pause, et
/// si le récepteur GPS lui donne quelque chose.
class EtatService {
  const EtatService({required this.collecteId, required this.enPause, this.ecoute = true, this.gpsActif = true});
  final String collecteId;
  final bool enPause;

  /// Faux : Android a refusé l'écoute du récepteur (autorisation retirée,
  /// fournisseur absent) ; le service tourne sans rien mesurer.
  final bool ecoute;

  /// Faux : la localisation est désactivée sur le téléphone.
  final bool gpsActif;

  bool get enPanne => !enPause && (!ecoute || !gpsActif);
}

/// Ce que le service consigne dans son journal à côté des mesures : une
/// panne du récepteur, son retour, le téléphone mis en charge. Une ligne
/// d'événement n'a ni `seq` ni position : la lecture des mesures l'ignore.
enum NatureEvenement {
  gpsCoupe('gps_coupe'),
  gpsRetabli('gps_retabli'),
  ecouteImpossible('ecoute_impossible'),
  charge('charge');

  const NatureEvenement(this.code);
  final String code;
}

class EvenementTrace {
  const EvenementTrace({required this.collecteId, required this.nature, required this.instant});
  final String collecteId;
  final NatureEvenement nature;
  final DateTime instant;

  /// Nul si la ligne n'est pas un événement lisible (une mesure, une ligne
  /// coupée).
  static EvenementTrace? lire(Object? brut) {
    if (brut is! Map) return null;
    final c = brut['collecte'];
    final code = brut['evenement'];
    final ms = brut['horodatage'];
    if (c is! String || code is! String || ms is! num) return null;
    final nature = NatureEvenement.values.where((n) => n.code == code).firstOrNull;
    if (nature == null) return null;
    return EvenementTrace(
        collecteId: c, nature: nature, instant: DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true));
  }

  /// La forme d'une ligne d'événement du journal (`ServiceTrace.kt`).
  Map<String, Object?> versJson() =>
      {'collecte': collecteId, 'evenement': nature.code, 'horodatage': instant.millisecondsSinceEpoch};
}

/// Le service n'a pas pu démarrer la trace : rien n'a été écrit.
class DemarrageRefuse implements Exception {
  const DemarrageRefuse({required this.gpsDesactive});

  /// Vrai : la localisation est désactivée ; faux : l'autorisation manque,
  /// ou Android a refusé le service de premier plan.
  final bool gpsDesactive;

  @override
  String toString() => 'DemarrageRefuse(gpsDesactive: $gpsDesactive)';
}

abstract interface class SourceTrace {
  /// Lève [DemarrageRefuse] si le service ne peut pas tracer : l'agent le
  /// sait tout de suite, au lieu d'une notification « trajet en cours » qui
  /// ne mesure rien.
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes);
  Future<void> mettreEnPause(String collecteId);
  Future<void> reprendre(String collecteId);
  Future<void> arreter(String collecteId);

  /// Le service tourne-t-il, et pour quelle collecte ? `null` s'il est arrêté
  /// (ou si Android l'a arrêté).
  Future<EtatService?> etat();

  /// Les mesures reçues en direct, tant que l'application écoute.
  Stream<PositionTrace> get positions;

  /// Les événements reçus en direct (panne du GPS, mise en charge) ; ils
  /// sont aussi au journal, pour une application qui n'écoutait pas.
  Stream<EvenementTrace> get evenements;

  /// Le contenu brut du journal d'une collecte ; vide s'il n'y en a pas.
  Future<String> lireJournal(String collecteId);
  Future<void> effacerJournal(String collecteId);
}

class NiveauBatterie {
  const NiveauBatterie({required this.pourcentage, required this.enCharge});

  /// Nul si Android ne le donne pas : jamais 0 à sa place.
  final int? pourcentage;
  final bool enCharge;
}

abstract interface class SourceBatterie {
  Future<NiveauBatterie?> lire();
}

// ---------------------------------------------------------------------------
// Simulations (tests)
// ---------------------------------------------------------------------------

/// Le service simulé : il tient un journal comme `ServiceTrace.kt`, et
/// continue d'écrire quand l'application ne l'écoute plus (arrêt simulé).
class SourceTraceSimulee implements SourceTrace {
  final Map<String, StringBuffer> journaux = {};
  final Map<String, int> _seq = {};
  final _flux = StreamController<PositionTrace>.broadcast();
  final _fluxEvenements = StreamController<EvenementTrace>.broadcast();

  String? actif;
  bool enPause = false;
  ReglageEnregistrement? reglage;
  TextesNotification? textes;
  int demarrages = 0;

  /// Faux : l'application ne reçoit plus rien en direct (elle a été tuée), le
  /// service continue d'écrire son journal.
  bool applicationEcoute = true;

  /// Faux : la localisation est désactivée sur le téléphone simulé.
  bool gpsActif = true;

  /// Vrai : les démarrages sont refusés (localisation désactivée).
  bool refuserDemarrage = false;

  @override
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes) async {
    if (refuserDemarrage) throw const DemarrageRefuse(gpsDesactive: true);
    actif = collecteId;
    enPause = false;
    this.reglage = reglage;
    this.textes = textes;
    demarrages++;
  }

  @override
  Future<void> mettreEnPause(String collecteId) async {
    if (actif == collecteId) enPause = true;
  }

  @override
  Future<void> reprendre(String collecteId) async {
    if (actif == collecteId) enPause = false;
  }

  @override
  Future<void> arreter(String collecteId) async {
    if (actif == collecteId) {
      actif = null;
      enPause = false;
    }
  }

  /// Android a tué le service (et l'application avec lui) : plus rien
  /// n'est mesuré jusqu'à ce que l'application le relance.
  void tuerService() {
    actif = null;
    enPause = false;
  }

  /// Android a tué le service avant que son compteur soit sur le disque :
  /// relancé, il reprend la numérotation depuis la dernière ligne lisible de
  /// son journal, comme `ServiceTrace.kt` — jamais un numéro déjà donné.
  void perdreCompteur(String collecteId) {
    var dernier = 0;
    for (final l in const LineSplitter().convert(journaux[collecteId]?.toString() ?? '')) {
      Object? brut;
      try {
        brut = jsonDecode(l);
      } on FormatException {
        continue;
      }
      final seq = brut is Map ? brut['seq'] : null;
      if (seq is num && seq > dernier) dernier = seq.toInt();
    }
    _seq[collecteId] = dernier;
  }

  /// Livre de nouveau, en direct, une mesure déjà livrée (même numéro).
  void relivrer(PositionTrace p) => _flux.add(p);

  /// Le récepteur s'éteint ou revient, ou le téléphone est mis en charge :
  /// consigné au journal, et passé à l'application si elle écoute.
  void signaler(NatureEvenement nature, DateTime instant) {
    final c = actif;
    if (c == null) return;
    if (nature == NatureEvenement.gpsCoupe) gpsActif = false;
    if (nature == NatureEvenement.gpsRetabli) gpsActif = true;
    final ev = EvenementTrace(collecteId: c, nature: nature, instant: instant.toUtc());
    journaux.putIfAbsent(c, StringBuffer.new).writeln(jsonEncode(ev.versJson()));
    if (applicationEcoute) _fluxEvenements.add(ev);
  }

  @override
  Future<EtatService?> etat() async =>
      actif == null ? null : EtatService(collecteId: actif!, enPause: enPause, gpsActif: gpsActif);

  @override
  Stream<PositionTrace> get positions => _flux.stream;

  @override
  Stream<EvenementTrace> get evenements => _fluxEvenements.stream;

  /// Le récepteur donne une mesure. Rend `null` si le service ne trace pas
  /// (arrêté, en pause, GPS coupé) : la mesure n'existe alors nulle part.
  PositionTrace? emettre({
    required double latitude,
    required double longitude,
    required DateTime instant,
    double? precision = 4,
    double? altitude = 10,
    double? vitesseMs,
    double? cap,
    bool enDirect = true,
  }) {
    final c = actif;
    if (c == null || enPause || !gpsActif) return null;
    final seq = (_seq[c] ?? 0) + 1;
    _seq[c] = seq;
    final p = PositionTrace(
      collecteId: c,
      seq: seq,
      latitude: latitude,
      longitude: longitude,
      instant: instant.toUtc(),
      precisionM: precision,
      altitude: altitude,
      vitesseMs: vitesseMs,
      cap: cap,
    );
    journaux.putIfAbsent(c, StringBuffer.new).writeln(jsonEncode(p.versJson()));
    if (applicationEcoute && enDirect) _flux.add(p);
    return p;
  }

  /// Une ligne coupée en fin de journal, comme après un arrêt brutal pendant
  /// l'écriture.
  void couperDerniereLigne(String collecteId) => journaux.putIfAbsent(collecteId, StringBuffer.new).write('{"collecte":"');

  @override
  Future<String> lireJournal(String collecteId) async => journaux[collecteId]?.toString() ?? '';

  @override
  Future<void> effacerJournal(String collecteId) async => journaux.remove(collecteId);

  Future<void> fermer() async {
    await _flux.close();
    await _fluxEvenements.close();
  }
}

class BatterieSimulee implements SourceBatterie {
  BatterieSimulee([this.niveau]);
  NiveauBatterie? niveau;
  @override
  Future<NiveauBatterie?> lire() async => niveau;
}

// ---------------------------------------------------------------------------
// Android
// ---------------------------------------------------------------------------

const MethodChannel _methodes = MethodChannel('tn.org.fnct.siipi_terrain/appareil');

class SourceTraceAndroid implements SourceTrace {
  static const _canal = EventChannel('tn.org.fnct.siipi_terrain/trace');

  /// Un seul abonnement au canal, partagé par les mesures et les événements :
  /// un second `receiveBroadcastStream` remplacerait l'écoute du premier
  /// côté Android (`ServiceTrace.sortie`).
  late final Stream<dynamic> _flux = _canal.receiveBroadcastStream();

  @override
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes) async {
    // Android 13 : sans cette autorisation, la notification permanente est
    // cachée — le service tourne quand même. Un refus n'empêche pas la trace.
    try {
      await _methodes.invokeMethod<String>('autorisationNotifications');
    } on PlatformException {
      // La trace ne dépend pas de la notification.
    }
    try {
      await _methodes.invokeMethod<void>('demarrerTrace', {
        'collecte': collecteId,
        'cadence_ms': reglage.cadenceMs,
        'distance_m': reglage.distanceDemandeeM,
        'titre': textes.titre,
        'texte_en_cours': textes.enCours,
        'texte_pause': textes.enPause,
        'texte_gps_coupe': textes.gpsCoupe,
      });
    } on PlatformException catch (e) {
      // Les codes que rend MainActivity.kt avant de lancer le service.
      if (e.code == 'gps_desactive') throw const DemarrageRefuse(gpsDesactive: true);
      if (e.code == 'position_refusee' || e.code == 'service_refuse') {
        throw const DemarrageRefuse(gpsDesactive: false);
      }
      rethrow;
    }
  }

  @override
  Future<void> mettreEnPause(String collecteId) =>
      _methodes.invokeMethod<void>('pauseTrace', {'collecte': collecteId});

  @override
  Future<void> reprendre(String collecteId) =>
      _methodes.invokeMethod<void>('reprendreTrace', {'collecte': collecteId});

  @override
  Future<void> arreter(String collecteId) =>
      _methodes.invokeMethod<void>('arreterTrace', {'collecte': collecteId});

  @override
  Future<EtatService?> etat() async {
    try {
      final m = await _methodes.invokeMethod<Map<Object?, Object?>>('etatTrace');
      final c = m?['collecte'];
      if (c is! String) return null;
      return EtatService(
        collecteId: c,
        enPause: m?['en_pause'] == true,
        ecoute: m?['ecoute'] != false,
        gpsActif: m?['gps_actif'] != false,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Stream<PositionTrace> get positions =>
      _flux.map(PositionTrace.lire).where((p) => p != null).cast<PositionTrace>().handleError((Object _) {});

  @override
  Stream<EvenementTrace> get evenements =>
      _flux.map(EvenementTrace.lire).where((e) => e != null).cast<EvenementTrace>().handleError((Object _) {});

  Future<File?> _journal(String collecteId) async {
    final dossier = await _methodes.invokeMethod<String>('dossierJournalTrace');
    if (dossier == null) return null;
    return File('$dossier/$collecteId.jsonl');
  }

  @override
  Future<String> lireJournal(String collecteId) async {
    final f = await _journal(collecteId);
    if (f == null || !await f.exists()) return '';
    return f.readAsString();
  }

  @override
  Future<void> effacerJournal(String collecteId) async {
    final f = await _journal(collecteId);
    if (f != null && await f.exists()) await f.delete();
  }
}

class BatterieAndroid implements SourceBatterie {
  @override
  Future<NiveauBatterie?> lire() async {
    try {
      final m = await _methodes.invokeMethod<Map<Object?, Object?>>('niveauBatterie');
      if (m == null) return null;
      final n = m['niveau'];
      return NiveauBatterie(pourcentage: n is num ? n.toInt() : null, enCharge: m['en_charge'] == true);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
