/// L'enregistrement de la trace d'une collecte (F4) : départ, pause, reprise,
/// arrêt, coupures, points posés, et la reprise après un arrêt involontaire.
///
/// Chaque point gardé est écrit dans la base locale dès sa réception, avant
/// le suivant (F4.9). Le service Android écrit en plus chaque mesure dans son
/// journal : si l'application meurt pendant la tournée, le service continue,
/// et l'application rattrape le journal à sa réouverture, avec le même tri et
/// les mêmes rangs. Une mesure n'est gardée qu'une fois (numéro du service).
///
/// La trace appartient à la collecte et à son engin, jamais au compte.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../commun/horodatage.dart';
import '../donnees/depot.dart';
import '../donnees/depot_objets.dart';
import '../donnees/depot_trace.dart';
import '../objets/objet_libre.dart';
import 'decoupage.dart';
import 'echantillonneur.dart';
import 'journal_trace.dart';
import 'point_trace.dart';
import 'reglage_trace.dart';
import 'source_trace.dart';

enum MotifTraceInterdite {
  /// Le formulaire n'a pas de question `trajet`.
  sansTrajet,

  /// Le formulaire ne désigne aucun engin : une session sans engin ne trace
  /// pas (cadrage F0 § 1.4).
  formulaireSansEngin,

  /// L'engin n'est pas encore choisi.
  sansEngin,

  /// L'engin est décrit par le formulaire (type et matricule, décision du
  /// 30/11/2026) : le type n'est pas choisi.
  enginDecritSansType,

  /// L'engin décrit : les chiffres du matricule ne sont pas saisis.
  enginDecritSansMatricule,

  /// L'engin décrit : ni le type ni le matricule.
  enginDecritSansTypeNiMatricule,

  /// L'engin décrit : le matricule saisi n'est pas fait de chiffres.
  enginDecritMatriculeIllisible,

  /// L'engin décrit : le matricule ne respecte pas la contrainte de sa
  /// question (la version 1 de la FNCT : 4 à 6 chiffres).
  enginDecritMatriculeHorsContrainte,

  /// Le service trace déjà une autre collecte.
  autreCollecte,

  /// La position est refusée (autorisation), ou Android a refusé le
  /// service de trace.
  positionRefusee,

  /// La localisation est désactivée sur le téléphone : le service ne
  /// mesurerait rien.
  gpsDesactive,

  /// La position de la carte est trop ancienne : un point posé là serait
  /// posé où l'agent n'est plus.
  positionPerimee,

  /// Le formulaire n'a pas de répétition de points (`definition.point`).
  sansPoints,

  /// Ce geste ne va pas avec l'état de la trace (déjà lancée, pas lancée…).
  etat,
}

class TraceInterdite implements Exception {
  const TraceInterdite(this.motif);
  final MotifTraceInterdite motif;
  @override
  String toString() => 'TraceInterdite(${motif.name})';
}

class EnregistreurTrace extends ChangeNotifier {
  EnregistreurTrace._({
    required this.depot,
    required this.source,
    required this.batterie,
    required this.collecteId,
    required this.nouvelId,
    required this.questionTrajet,
    required ReglageEnregistrement reglageFormulaire,
    required this.textes,
  }) : reglage = reglageFormulaire;

  final Depot depot;
  final SourceTrace source;
  final SourceBatterie batterie;
  final String collecteId;
  final String Function() nouvelId;

  /// Le nom de la question `geotrace` du formulaire (`trajet`), ou nul.
  final String? questionTrajet;

  /// Nul : aucune trace pour cette collecte. Sinon un état de [EtatTrace].
  String? etat;
  ReglageEnregistrement reglage;
  final List<PointTrace> points = [];
  List<Troncon> troncons = const [];
  List<PointPose> pointsPoses = const [];
  String? tronconEnSaisie;

  /// Nombre de fois où le service a dû être relancé à la réouverture
  /// (Android l'avait arrêté) : dit à l'agent, et éprouvé par les tests.
  int relances = 0;

  /// Les textes de la notification, dans la langue de l'agent (ARB).
  TextesNotification textes;

  /// Le service tourne sans rien mesurer : localisation désactivée, ou
  /// écoute du récepteur refusée par Android. Dit à l'agent (bandeau de la
  /// carte) et dans la notification ; jamais une trace « en cours » muette.
  bool gpsEnPanne = false;

  /// Le rang de la trace mis en avant sur la carte (la coupure que l'agent
  /// déplace dans la feuille du trajet) ; nul sinon.
  int? rangSurligne;

  int _dernierSeq = 0;
  StreamSubscription<PositionTrace>? _abonnement;
  StreamSubscription<EvenementTrace>? _abonnementEvenements;
  Future<void> _file = Future<void>.value();
  bool _ferme = false;

  bool get actif => etat == EtatTrace.enCours || etat == EtatTrace.enPause;
  int get dernierRang => points.isEmpty ? 0 : points.last.rang;
  Iterable<PointTrace> get pointsFiables => points.where((p) => !p.ecarte);
  int get nombreEcartes => points.where((p) => p.ecarte).length;
  PointTrace? get dernierPoint => points.isEmpty ? null : points.last;
  double get longueurTotaleM => longueurM(points);
  Troncon? get tronconOuvert => troncons.isNotEmpty && troncons.last.ouvert ? troncons.last : null;

  /// Ouvre l'enregistreur d'une collecte, depuis la base. Une trace qui était
  /// en cours reprend : le journal du service est rattrapé, et le service est
  /// relancé si Android l'avait arrêté.
  static Future<EnregistreurTrace> ouvrir({
    required Depot depot,
    required SourceTrace source,
    required SourceBatterie batterie,
    required String collecteId,
    required String Function() nouvelId,
    required ReglageEnregistrement reglageFormulaire,
    required TextesNotification textes,
    String? questionTrajet,
  }) async {
    final e = EnregistreurTrace._(
      depot: depot,
      source: source,
      batterie: batterie,
      collecteId: collecteId,
      nouvelId: nouvelId,
      questionTrajet: questionTrajet,
      reglageFormulaire: reglageFormulaire,
      textes: textes,
    );
    await e._charger();
    if (e.actif) await e._raccrocher();
    return e;
  }

  Future<void> _charger() async {
    final ligne = await depot.trace(collecteId);
    points
      ..clear()
      ..addAll(await depot.pointsTrace(collecteId));
    _dernierSeq = points.fold(0, (m, p) => math.max(m, p.seq));
    troncons = await depot.troncons(collecteId);
    pointsPoses = await depot.pointsPoses(collecteId);
    if (ligne == null) return;
    etat = ligne.etat;
    tronconEnSaisie = ligne.tronconEnSaisie;
    reglage = _lireReglage(ligne.reglage, reglage);
  }

  static ReglageEnregistrement _lireReglage(Map<String, dynamic> j, ReglageEnregistrement defaut) {
    final mode = j['mode'] == ModeIntervalle.metres.name ? ModeIntervalle.metres : ModeIntervalle.secondes;
    return ReglageEnregistrement(
      mode: mode,
      intervalleS: (j['intervalle_s'] as num?)?.toInt() ?? defaut.intervalleS,
      distanceM: (j['distance_m'] as num?)?.toInt() ?? defaut.distanceM,
      origine: ReglageEnregistrement.lireOrigine(j['origine']),
    );
  }

  /// Les gestes s'exécutent l'un après l'autre, et après les mesures déjà
  /// reçues : un point arrivé juste avant « couper ici » est dans le tronçon
  /// fermé, jamais perdu entre deux.
  Future<T> _enchainer<T>(Future<T> Function() geste) {
    final resultat = _file.then((_) => geste());
    _file = resultat.then((_) {}, onError: (Object _) {});
    return resultat;
  }

  void _ecouter() {
    _abonnement ??= source.positions
        .where((p) => p.collecteId == collecteId)
        .listen((p) => _enchainer(() => _recevoir(p)));
    _abonnementEvenements ??= source.evenements
        .where((ev) => ev.collecteId == collecteId)
        .listen((ev) => _enchainer(() => _appliquer([ev])));
  }

  /// Une panne du récepteur, son retour, une mise en charge : l'état du GPS
  /// suit le dernier événement ; une charge vue rend la consommation de
  /// batterie non mesurable, pour toujours.
  Future<void> _appliquer(List<EvenementTrace> evenements) async {
    if (_ferme || evenements.isEmpty) return;
    final avant = gpsEnPanne;
    var charge = false;
    for (final ev in evenements) {
      switch (ev.nature) {
        case NatureEvenement.gpsCoupe:
        case NatureEvenement.ecouteImpossible:
          gpsEnPanne = true;
        case NatureEvenement.gpsRetabli:
          gpsEnPanne = false;
        case NatureEvenement.charge:
          charge = true;
      }
    }
    if (charge) await depot.noterChargeVue(collecteId);
    if (avant != gpsEnPanne) notifyListeners();
  }

  Future<void> _raccrocher() async {
    _ecouter();
    final service = await source.etat();
    if (service != null && service.collecteId != collecteId) {
      // Le service trace une autre collecte : on ne la lui prend pas.
      await rattraper();
      return;
    }
    if (etat == EtatTrace.enCours && service == null) {
      relances++;
      try {
        await source.demarrer(collecteId, reglage, textes);
      } on DemarrageRefuse {
        // La trace reste « en cours » en base, le journal est gardé, et
        // l'agent voit que rien ne se mesure.
        gpsEnPanne = true;
      }
    } else if (etat == EtatTrace.enPause && service != null && !service.enPause) {
      await source.mettreEnPause(collecteId);
    }
    if (service != null && service.collecteId == collecteId && service.enPanne) gpsEnPanne = true;
    await rattraper();
  }

  Future<void> _recevoir(PositionTrace p) async {
    if (_ferme || p.seq <= _dernierSeq) return;
    // Un numéro sauté : des mesures sont au journal sans être passées par ici
    // (l'application était arrêtée ou n'écoutait pas). On les reprend d'abord,
    // dans l'ordre.
    if (p.seq > _dernierSeq + 1) {
      await _rattraperJournal();
      if (p.seq <= _dernierSeq) return;
    }
    await _examiner(p);
  }

  Future<void> _examiner(PositionTrace p) async {
    _dernierSeq = math.max(_dernierSeq, p.seq);
    PointTrace? fiable;
    for (var i = points.length - 1; i >= 0; i--) {
      if (!points[i].ecarte) {
        fiable = points[i];
        break;
      }
    }
    final d = Echantillonneur(reglage).examiner(p, dernier: dernierPoint, dernierFiable: fiable);
    if (d == null) return;
    final point = PointTrace.depuisMesure(p, rang: dernierRang + 1, ecarte: d.ecarte, motif: d.motif);
    if (await depot.ajouterPointTrace(collecteId, point)) {
      points.add(point);
      notifyListeners();
    }
  }

  /// Relit le journal du service et garde ce qui n'y était pas encore.
  Future<void> rattraper() => _enchainer(_rattraperJournal);

  Future<void> _rattraperJournal() async {
    final brut = await source.lireJournal(collecteId);
    for (final p in lireJournal(brut, collecteId: collecteId, apresSeq: _dernierSeq)) {
      await _examiner(p);
    }
    await _appliquer(lireEvenementsJournal(brut, collecteId: collecteId));
  }

  /// Le démarrage du service, dont le refus devient un refus de la trace
  /// dit à l'agent.
  Future<void> _demarrerService(ReglageEnregistrement r) async {
    try {
      await source.demarrer(collecteId, r, textes);
    } on DemarrageRefuse catch (e) {
      throw TraceInterdite(e.gpsDesactive ? MotifTraceInterdite.gpsDesactive : MotifTraceInterdite.positionRefusee);
    }
    gpsEnPanne = false;
  }

  // -------------------------------------------------------------------------
  // Gestes de l'agent
  // -------------------------------------------------------------------------

  /// Lance la trace (F4.1), avec le réglage choisi ou celui du formulaire.
  Future<void> demarrer({ReglageEnregistrement? choisi}) => _enchainer(() async {
        if (etat != null) throw const TraceInterdite(MotifTraceInterdite.etat);
        final service = await source.etat();
        if (service != null && service.collecteId != collecteId) {
          throw const TraceInterdite(MotifTraceInterdite.autreCollecte);
        }
        final r = choisi ?? reglage;
        final b = await batterie.lire();
        final premier = premierTroncon(
            id: nouvelId(), prochainRang: dernierRang + 1, instant: instantAvecDecalage(depot.horloge.maintenant()));
        // Le service d'abord : refusé, il ne laisse aucune trace « en cours »
        // en base. Les mesures arrivées avant l'écoute sont au journal, et le
        // numéro sauté les fait rattraper.
        await _demarrerService(r);
        try {
          await depot.creerTrace(
            collecteId: collecteId,
            reglage: r.versJson(),
            premier: premier,
            batterieDebut: b?.pourcentage,
            enCharge: b?.enCharge ?? false,
          );
        } on Object {
          await source.arreter(collecteId);
          rethrow;
        }
        reglage = r;
        troncons = [premier];
        etat = EtatTrace.enCours;
        _ecouter();
        notifyListeners();
      });

  /// Suspend la trace (F4.9) : le service cesse de mesurer.
  Future<void> mettreEnPause() => _enchainer(() async {
        if (etat != EtatTrace.enCours) throw const TraceInterdite(MotifTraceInterdite.etat);
        await source.mettreEnPause(collecteId);
        await _rattraperJournal();
        await depot.ouvrirPause(collecteId);
        await depot.changerEtatTrace(collecteId, EtatTrace.enPause);
        await _noterBatterie();
        etat = EtatTrace.enPause;
        notifyListeners();
      });

  /// Reprend une trace en pause, ou arrêtée (collecte rouverte).
  Future<void> reprendre() => _enchainer(() async {
        if (etat != EtatTrace.enPause && etat != EtatTrace.arretee) {
          throw const TraceInterdite(MotifTraceInterdite.etat);
        }
        final service = await source.etat();
        if (service != null && service.collecteId != collecteId) {
          throw const TraceInterdite(MotifTraceInterdite.autreCollecte);
        }
        if (service == null) {
          await _demarrerService(reglage);
        } else {
          await source.reprendre(collecteId);
        }
        if (etat == EtatTrace.enPause) {
          await depot.fermerPause(collecteId);
        } else {
          // L'arrêt (collecte terminée puis rouverte) est une pause : sans
          // elle, il partirait comme du trajet continu, durée et vitesse
          // fausses, et la carte tracerait un trait droit par-dessus.
          final arretee = (await depot.trace(collecteId))?.arreteeLe;
          if (arretee != null) {
            await depot.ajouterPause(collecteId, debut: arretee, fin: instantAvecDecalage(depot.horloge.maintenant()));
          }
        }
        await depot.changerEtatTrace(collecteId, EtatTrace.enCours);
        etat = EtatTrace.enCours;
        _ecouter();
        notifyListeners();
      });

  /// Arrête la trace : le service s'arrête, son journal est rattrapé, le
  /// niveau de batterie est noté (F4.10).
  Future<void> arreter() => _enchainer(() async {
        if (!actif) return;
        await source.arreter(collecteId);
        await _rattraperJournal();
        if (etat == EtatTrace.enPause) await depot.fermerPause(collecteId);
        await depot.changerEtatTrace(collecteId, EtatTrace.arretee);
        await _noterBatterie();
        etat = EtatTrace.arretee;
        notifyListeners();
      });

  Future<void> _noterBatterie() async {
    final b = await batterie.lire();
    await depot.noterBatterie(collecteId, fin: b?.pourcentage, enCharge: b?.enCharge ?? false);
  }

  /// Change l'intervalle (F4.2). En cours de trace, le service repart avec le
  /// réglage nouveau ; les points déjà gardés ne changent pas.
  Future<void> changerReglage(ReglageEnregistrement nouveau) => _enchainer(() async {
        reglage = nouveau;
        if (etat != null) {
          await depot.changerReglageTrace(collecteId, nouveau.versJson());
          if (etat == EtatTrace.enCours) await _demarrerService(nouveau);
        }
        notifyListeners();
      });

  /// « Couper ici » (F4.7) : ferme le tronçon ouvert sur le dernier point
  /// gardé et ouvre le suivant. Rend le tronçon fermé.
  Future<Troncon> couperIci() => _enchainer(() async {
        if (!actif) throw const CoupureImpossible(MotifCoupure.aucunTronconOuvert);
        await _rattraperJournal();
        final nouveaux = couper(
          troncons,
          dernierRang: dernierRang,
          nouvelId: nouvelId(),
          instant: instantAvecDecalage(depot.horloge.maintenant()),
        );
        await depot.ecrireDecoupage(collecteId, nouveaux);
        troncons = nouveaux;
        notifyListeners();
        return nouveaux[nouveaux.length - 2];
      });

  /// Corrige après coup la coupure entre le tronçon d'indice [k] et le
  /// suivant (F4.7) ; les points posés traversés changent de tronçon.
  Future<void> corrigerCoupure(int k, int nouveauRangFin) => _enchainer(() async {
        final nouveaux = deplacerCoupure(troncons, k, nouveauRangFin: nouveauRangFin, dernierRang: dernierRang);
        final changes = reattribuer(pointsPoses, nouveaux[k], nouveaux[k + 1], nouveauRangFin);
        // Les objets libres (F5) traversés changent de tronçon dans la même
        // écriture : jamais un découpage nouveau avec des objets restés sur
        // l'ancien.
        final objets = reattribuerObjets(await depot.objetsLibres(collecteId), nouveaux[k], nouveaux[k + 1], nouveauRangFin);
        await depot.ecrireDecoupage(collecteId, nouveaux, points: changes, objets: objets);

        troncons = nouveaux;
        final parId = {for (final p in changes) p.instanceId: p};
        pointsPoses = [for (final p in pointsPoses) parId[p.instanceId] ?? p];
        notifyListeners();
      });

  /// Les réponses du groupe `troncon` d'un tronçon.
  Future<void> poserReponsesTroncon(String tronconId, Map<String, String> reponses) => _enchainer(() async {
        troncons = [for (final t in troncons) t.id == tronconId ? t.copier(reponses: reponses) : t];
        await depot.ecrireDecoupage(collecteId, troncons);
        notifyListeners();
      });

  /// Met un rang de la trace en avant sur la carte, ou plus aucun.
  void surligner(int? rang) {
    if (rang == rangSurligne) return;
    rangSurligne = rang;
    notifyListeners();
  }

  /// Le point de trace d'un rang, ou nul.
  PointTrace? pointDuRang(int rang) {
    // Les rangs se suivent depuis 1 : l'indice est le rang moins un ; on le
    // vérifie avant de chercher.
    final i = rang - 1;
    if (i >= 0 && i < points.length && points[i].rang == rang) return points[i];
    return points.where((p) => p.rang == rang).firstOrNull;
  }

  /// Les textes de la notification changent (langue de l'agent) : un
  /// service qui trace repart avec eux, pour ne pas garder une notification
  /// dans l'autre langue.
  Future<void> changerTextes(TextesNotification nouveaux) => _enchainer(() async {
        if (nouveaux == textes) return;
        textes = nouveaux;
        if (etat != EtatTrace.enCours) return;
        final service = await source.etat();
        if (service == null || service.collecteId != collecteId || service.enPause) return;
        try {
          await source.demarrer(collecteId, reglage, textes);
        } on DemarrageRefuse {
          gpsEnPanne = true;
          notifyListeners();
        }
      });

  Future<void> marquerEnSaisie(String? tronconId) async {
    tronconEnSaisie = tronconId;
    await depot.poserTronconEnSaisie(collecteId, tronconId);
    notifyListeners();
  }

  /// Un point posé à la position courante (F4.8), rattaché au tronçon ouvert.
  Future<PointPose> enregistrerPointPose({
    required String instanceId,
    required double latitude,
    required double longitude,
    required DateTime instant,
    double? precisionM,
  }) =>
      _enchainer(() async {
        // Les mesures déjà au journal d'abord : le point se situe après elles.
        if (actif) await _rattraperJournal();
        final p = PointPose(
          instanceId: instanceId,
          tronconId: etat == null ? null : tronconOuvert?.id,
          rangTrace: dernierRang,
          horodatage: instantAvecDecalage(instant.toLocal()),
          latitude: latitude,
          longitude: longitude,
          precisionM: precisionM,
        );
        await depot.ajouterPointPose(collecteId, p);
        pointsPoses = [...pointsPoses, p];
        notifyListeners();
        return p;
      });

  /// Où se situe, dans la trace, ce qui est pris maintenant (un objet libre,
  /// F5) : le tronçon ouvert et le nombre de points gardés, après les mesures
  /// déjà au journal — comme un point posé. Nul quand la collecte n'a pas de
  /// trace : l'objet n'appartient alors qu'à la collecte.
  Future<SituationTrace?> situer() => _enchainer(() async {
        if (etat == null) return null;
        if (actif) await _rattraperJournal();
        return SituationTrace(tronconId: tronconOuvert?.id, rangTrace: dernierRang);
      });

  Future<void> retirerPointsPosesSauf(Set<String> instances) async {

    await depot.retirerPointsPosesSauf(collecteId, instances);
    pointsPoses = [for (final p in pointsPoses) if (instances.contains(p.instanceId)) p];
    notifyListeners();
  }

  Future<void> effacerJournal() => source.effacerJournal(collecteId);

  // -------------------------------------------------------------------------
  // Ce qui part vers SIIPI, et l'export local
  // -------------------------------------------------------------------------

  /// La trace telle qu'elle part avec la collecte (`ECARTS_CONTRAT.md` § 8) ;
  /// nulle s'il n'y a pas eu de trace.
  Future<Map<String, dynamic>?> exporter() async {
    final ligne = await depot.trace(collecteId);
    if (ligne == null) return null;
    final pauses = await depot.pauses(collecteId);
    final consommee = _consommation(ligne.batterieDebut, ligne.batterieFin, ligne.enChargeVue);
    return {
      if (questionTrajet != null) 'question': questionTrajet,
      'reglage': reglage.versJson(),
      'commencee_le': ligne.commenceeLe,
      if (ligne.arreteeLe != null) 'arretee_le': ligne.arreteeLe,
      'pauses': [for (final p in pauses) p.versEnvoi()],
      'batterie': {
        if (ligne.batterieDebut != null) 'debut_pct': ligne.batterieDebut,
        if (ligne.batterieFin != null) 'fin_pct': ligne.batterieFin,
        'consommee_pct': ?consommee,
        'en_charge_vue': ligne.enChargeVue,
      },
      'points': [for (final p in points) p.versEnvoi()],
      'troncons': [
        for (final t in troncons)
          if (!t.ouvert)
            t.versEnvoi()
          // Le dernier tronçon part fermé sur le dernier rang, à l'heure de
          // l'arrêt (ECARTS_CONTRAT.md § 8).
          else if (dernierRang >= t.rangDebut)
            t.copier(rangFin: dernierRang, fermeLe: ligne.arreteeLe).versEnvoi()
          // Coupé juste avant l'arrêt, il n'a aucun point : ce n'est pas un
          // tronçon, sauf s'il porte un point posé ou des réponses (gardé
          // alors, fermé, sans `rang_fin`).
          else if (t.reponses != null || pointsPoses.any((p) => p.tronconId == t.id))
            t.copier(fermeLe: ligne.arreteeLe).versEnvoi(),
      ],
      'points_poses': [for (final p in pointsPoses) p.versEnvoi()],
    };
  }

  /// La consommation de batterie de la tournée, en points de pourcentage ;
  /// nulle si elle n'est pas mesurable (niveau illisible, téléphone en charge).
  Future<int?> batterieConsommee() async {
    final l = await depot.trace(collecteId);
    if (l == null) return null;
    final b = l.batterieFin == null ? await batterie.lire() : null;
    return _consommation(l.batterieDebut, l.batterieFin ?? b?.pourcentage, l.enChargeVue || (b?.enCharge ?? false));
  }

  /// Nulle quand elle n'est pas mesurable : niveau illisible, charge vue, ou
  /// niveau qui a monté (une charge passée entre deux lectures, que rien
  /// n'a vue) — jamais une consommation négative ou sous-estimée présentée
  /// comme mesurée.
  static int? _consommation(int? debut, int? fin, bool chargeVue) {
    if (debut == null || fin == null || chargeVue || fin > debut) return null;
    return debut - fin;
  }

  @override
  void dispose() {
    _ferme = true;
    _abonnement?.cancel();
    _abonnementEvenements?.cancel();
    super.dispose();
  }
}
