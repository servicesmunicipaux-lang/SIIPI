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

/// Les textes de la notification permanente, dans la langue de l'agent.
class TextesNotification {
  const TextesNotification({required this.titre, required this.enCours, required this.enPause});
  final String titre;
  final String enCours;
  final String enPause;
}

/// Ce que fait le service : la collecte qu'il trace, et s'il est en pause.
class EtatService {
  const EtatService({required this.collecteId, required this.enPause});
  final String collecteId;
  final bool enPause;
}

abstract interface class SourceTrace {
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes);
  Future<void> mettreEnPause(String collecteId);
  Future<void> reprendre(String collecteId);
  Future<void> arreter(String collecteId);

  /// Le service tourne-t-il, et pour quelle collecte ? `null` s'il est arrêté
  /// (ou si Android l'a arrêté).
  Future<EtatService?> etat();

  /// Les mesures reçues en direct, tant que l'application écoute.
  Stream<PositionTrace> get positions;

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

  String? actif;
  bool enPause = false;
  ReglageEnregistrement? reglage;
  TextesNotification? textes;
  int demarrages = 0;

  /// Faux : l'application ne reçoit plus rien en direct (elle a été tuée), le
  /// service continue d'écrire son journal.
  bool applicationEcoute = true;

  @override
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes) async {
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

  @override
  Future<EtatService?> etat() async =>
      actif == null ? null : EtatService(collecteId: actif!, enPause: enPause);

  @override
  Stream<PositionTrace> get positions => _flux.stream;

  /// Le récepteur donne une mesure. Rend `null` si le service ne trace pas
  /// (arrêté ou en pause) : la mesure n'existe alors nulle part.
  PositionTrace? emettre({
    required double latitude,
    required double longitude,
    required DateTime instant,
    double? precision = 4,
    double? altitude = 10,
    double? vitesseMs,
    double? cap,
  }) {
    final c = actif;
    if (c == null || enPause) return null;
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
    if (applicationEcoute) _flux.add(p);
    return p;
  }

  /// Une ligne coupée en fin de journal, comme après un arrêt brutal pendant
  /// l'écriture.
  void couperDerniereLigne(String collecteId) => journaux.putIfAbsent(collecteId, StringBuffer.new).write('{"collecte":"');

  @override
  Future<String> lireJournal(String collecteId) async => journaux[collecteId]?.toString() ?? '';

  @override
  Future<void> effacerJournal(String collecteId) async => journaux.remove(collecteId);

  Future<void> fermer() => _flux.close();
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
  static const _evenements = EventChannel('tn.org.fnct.siipi_terrain/trace');

  @override
  Future<void> demarrer(String collecteId, ReglageEnregistrement reglage, TextesNotification textes) async {
    // Android 13 : sans cette autorisation, la notification permanente est
    // cachée — le service tourne quand même. Un refus n'empêche pas la trace.
    try {
      await _methodes.invokeMethod<String>('autorisationNotifications');
    } on PlatformException {
      // La trace ne dépend pas de la notification.
    }
    await _methodes.invokeMethod<void>('demarrerTrace', {
      'collecte': collecteId,
      'cadence_ms': reglage.cadenceMs,
      'distance_m': reglage.distanceDemandeeM,
      'titre': textes.titre,
      'texte_en_cours': textes.enCours,
      'texte_pause': textes.enPause,
    });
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
      return EtatService(collecteId: c, enPause: m?['en_pause'] == true);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Stream<PositionTrace> get positions => _evenements
      .receiveBroadcastStream()
      .map(PositionTrace.lire)
      .where((p) => p != null)
      .cast<PositionTrace>()
      .handleError((Object _) {});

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
