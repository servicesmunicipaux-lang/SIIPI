/// Le découpage de la trace en tronçons (F4.7) et le rattachement des points
/// posés (F4.8).
///
/// Fonctions pures. Un tronçon couvre les rangs `rangDebut` à `rangFin` de la
/// trace (bornes comprises) ; le dernier est ouvert (`rangFin` nul) tant que
/// la trace continue. « Couper ici » ferme le tronçon ouvert sur le dernier
/// point gardé et en ouvre un nouveau au point suivant. Le découpage se
/// corrige après coup en déplaçant une coupure, point par point ; une
/// coupure déplacée réattribue les points posés qu'elle traverse.
library;

import '../objets/objet_libre.dart';
import 'geodesie.dart';
import 'point_trace.dart';

class Troncon {
  const Troncon({
    required this.id,
    required this.rang,
    required this.rangDebut,
    required this.ouvertLe,
    this.rangFin,
    this.fermeLe,
    this.reponses,
  });

  /// UUID tiré sur le téléphone (cadrage F0 § 5).
  final String id;

  /// 1, 2, 3… dans l'ordre de la trace.
  final int rang;
  final int rangDebut;
  final int? rangFin;
  final String ouvertLe;
  final String? fermeLe;

  /// Les réponses du groupe `troncon`, posées après la coupure ; nul tant
  /// que l'agent ne les a pas données (jamais un objet vide à leur place).
  final Map<String, String>? reponses;

  bool get ouvert => rangFin == null;

  Troncon copier({int? rangDebut, int? rangFin, bool fermer = false, String? fermeLe, Map<String, String>? reponses}) =>
      Troncon(
        id: id,
        rang: rang,
        rangDebut: rangDebut ?? this.rangDebut,
        rangFin: rangFin ?? this.rangFin,
        ouvertLe: ouvertLe,
        fermeLe: fermeLe ?? this.fermeLe,
        reponses: reponses ?? this.reponses,
      );

  /// Le rang du dernier point, la trace s'arrêtant à [dernierRang].
  int fin(int dernierRang) => rangFin ?? dernierRang;

  bool contient(int rangTrace, int dernierRang) => rangTrace >= rangDebut && rangTrace <= fin(dernierRang);

  Map<String, dynamic> versEnvoi() => {
        'id': id,
        'rang': rang,
        'rang_debut': rangDebut,
        if (rangFin != null) 'rang_fin': rangFin,
        'ouvert_le': ouvertLe,
        if (fermeLe != null) 'ferme_le': fermeLe,
        if (reponses != null) 'reponses': reponses,
      };
}

/// Un point posé sur la carte : une instance de la répétition des points
/// (`definition.point`), rattachée au tronçon où il a été posé.
class PointPose {
  const PointPose({
    required this.instanceId,
    required this.rangTrace,
    required this.horodatage,
    required this.latitude,
    required this.longitude,
    this.tronconId,
    this.precisionM,
  });

  final String instanceId;

  /// Nul quand aucune trace n'est en cours : le point reste un point relevé,
  /// sans tronçon.
  final String? tronconId;

  /// Le nombre de points de trace gardés au moment de la pose : le point se
  /// situe juste après ce rang. 0 avant le premier point.
  final int rangTrace;
  final String horodatage;
  final double latitude;
  final double longitude;
  final double? precisionM;

  PointPose dans(String? troncon) => PointPose(
        instanceId: instanceId,
        rangTrace: rangTrace,
        horodatage: horodatage,
        latitude: latitude,
        longitude: longitude,
        tronconId: troncon,
        precisionM: precisionM,
      );

  Map<String, dynamic> versEnvoi() => {
        'instance_id': instanceId,
        if (tronconId != null) 'troncon_id': tronconId,
        'rang_trace': rangTrace,
        'horodatage': horodatage,
        'latitude': latitude,
        'longitude': longitude,
        if (precisionM != null) 'precision_m': precisionM,
      };
}

enum MotifCoupure {
  /// Aucune trace en cours, donc aucun tronçon ouvert.
  aucunTronconOuvert,

  /// Le tronçon ouvert n'a encore aucun point : il n'y a rien à fermer.
  tronconVide,

  /// La coupure laisserait un tronçon sans aucun point.
  horsBornes,

  /// Il n'y a pas de coupure à cet endroit.
  pasUneCoupure,
}

class CoupureImpossible implements Exception {
  const CoupureImpossible(this.motif);
  final MotifCoupure motif;
  @override
  String toString() => 'CoupureImpossible(${motif.name})';
}

/// Le premier tronçon, ouvert au premier point à venir.
Troncon premierTroncon({required String id, required int prochainRang, required String instant}) =>
    Troncon(id: id, rang: 1, rangDebut: prochainRang, ouvertLe: instant);

/// « Couper ici » : ferme le tronçon ouvert sur [dernierRang] et ouvre le
/// suivant. Rend la liste nouvelle ; la précédente n'est pas modifiée.
List<Troncon> couper(
  List<Troncon> troncons, {
  required int dernierRang,
  required String nouvelId,
  required String instant,
}) {
  if (troncons.isEmpty || !troncons.last.ouvert) {
    throw const CoupureImpossible(MotifCoupure.aucunTronconOuvert);
  }
  final ouvert = troncons.last;
  if (dernierRang < ouvert.rangDebut) throw const CoupureImpossible(MotifCoupure.tronconVide);
  return [
    ...troncons.take(troncons.length - 1),
    ouvert.copier(rangFin: dernierRang, fermeLe: instant),
    Troncon(id: nouvelId, rang: ouvert.rang + 1, rangDebut: dernierRang + 1, ouvertLe: instant),
  ];
}

/// Corrige la coupure entre le tronçon d'indice [k] et le suivant : le
/// tronçon [k] finit désormais au rang [nouveauRangFin]. Chacun garde au
/// moins un point ; le tronçon ouvert peut rester vide (il vient d'être
/// coupé).
List<Troncon> deplacerCoupure(
  List<Troncon> troncons,
  int k, {
  required int nouveauRangFin,
  required int dernierRang,
}) {
  if (k < 0 || k >= troncons.length - 1) throw const CoupureImpossible(MotifCoupure.pasUneCoupure);
  final a = troncons[k];
  final b = troncons[k + 1];
  if (nouveauRangFin < a.rangDebut) throw const CoupureImpossible(MotifCoupure.horsBornes);
  if (b.ouvert) {
    if (nouveauRangFin > dernierRang) throw const CoupureImpossible(MotifCoupure.horsBornes);
  } else if (nouveauRangFin + 1 > b.rangFin!) {
    throw const CoupureImpossible(MotifCoupure.horsBornes);
  }
  final copie = [...troncons];
  copie[k] = a.copier(rangFin: nouveauRangFin);
  copie[k + 1] = b.copier(rangDebut: nouveauRangFin + 1);
  return copie;
}

/// Après le déplacement de la coupure de [a] (qui finit désormais à
/// [nouveauRangFin]) et [b] : un point posé de l'un ou de l'autre va dans [a]
/// s'il est avant ce rang, dans [b] s'il est après. Un point posé juste
/// après le point [nouveauRangFin] (`rangTrace` égal) est sur la coupure
/// même : il garde son tronçon. Sans cette égalité, un point posé juste
/// après « Couper ici » passerait dans le tronçon précédent à la moindre
/// correction, même un aller-retour qui rétablit la coupure. Rend les
/// points changés.
List<PointPose> reattribuer(List<PointPose> points, Troncon a, Troncon b, int nouveauRangFin) {
  final changes = <PointPose>[];
  for (final p in points) {
    final cible = tronconApresCorrection(p.tronconId, p.rangTrace, a, b, nouveauRangFin);
    if (cible != null) changes.add(p.dans(cible));
  }
  return changes;
}

/// La règle de [reattribuer] pour une seule chose posée dans la trace (point
/// posé, objet libre) : le tronçon où elle doit aller, ou nul si elle ne
/// change pas.
String? tronconApresCorrection(String? actuel, int rangTrace, Troncon a, Troncon b, int nouveauRangFin) {
  if (actuel != a.id && actuel != b.id) return null;
  if (rangTrace == nouveauRangFin) return null;
  final cible = rangTrace < nouveauRangFin ? a.id : b.id;
  return cible == actuel ? null : cible;
}

/// Les objets libres (F5) suivent la même règle que les points posés : ils
/// restent avec la portion de trajet où ils ont été pris. À rang égal à la
/// nouvelle coupure, le rang ne dit pas de quel côté l'objet a été pris (juste
/// avant « Couper ici » ou juste après, sans point nouveau entre les deux) :
/// c'est le tronçon ouvert à la prise qui tranche, s'il est l'un des deux.
/// Ainsi, une coupure déplacée puis ramenée à sa place rend l'état d'origine,
/// et un son commencé avant « Couper ici » reste dans le tronçon où il a
/// commencé (F5.2). Sans tronçon de prise connu (objet pris avant la
/// version 4 de la base), l'objet garde son tronçon. Rend les objets changés.
List<ObjetLibre> reattribuerObjets(List<ObjetLibre> objets, Troncon a, Troncon b, int nouveauRangFin) => [
      for (final o in objets)
        if (o.rangTrace != null)
          if (_tronconObjetApresCorrection(o, a, b, nouveauRangFin) case final cible?) o.dans(cible),
    ];

String? _tronconObjetApresCorrection(ObjetLibre o, Troncon a, Troncon b, int nouveauRangFin) {
  if (o.tronconId != a.id && o.tronconId != b.id) return null;
  if (o.rangTrace == nouveauRangFin) {
    final prise = o.tronconPrise;
    if (prise != a.id && prise != b.id) return null;
    return prise == o.tronconId ? null : prise;
  }
  return tronconApresCorrection(o.tronconId, o.rangTrace!, a, b, nouveauRangFin);
}


/// Les points d'un tronçon, dans l'ordre.
Iterable<PointTrace> pointsDuTroncon(List<PointTrace> points, Troncon t, int dernierRang) =>
    points.where((p) => t.contient(p.rang, dernierRang));

/// La longueur d'une suite de points, en mètres ; les points écartés n'y
/// comptent pas.
double longueurM(Iterable<PointTrace> points) {
  var total = 0.0;
  PointTrace? precedent;
  for (final p in points) {
    if (p.ecarte) continue;
    if (precedent != null) {
      total += distanceMetres(precedent.latitude, precedent.longitude, p.latitude, p.longitude);
    }
    precedent = p;
  }
  return total;
}
