/// Les points d'une trace : la mesure brute du récepteur, et le point gardé.
///
/// Une trace appartient à la session (la collecte) et à son engin, jamais à
/// un compte : aucun de ces objets ne porte d'identité de personne
/// (`DECISIONS_2026-11-12.md` § 3, point ouvert 1, variante B du cadrage
/// F0 § 1.4).
library;

import '../commun/horodatage.dart';

/// Une mesure telle que la rend le service de trace : numérotée par le
/// service (`seq`, croissant pour une collecte), qu'elle arrive en direct ou
/// relue dans son journal.
class PositionTrace {
  const PositionTrace({
    required this.collecteId,
    required this.seq,
    required this.latitude,
    required this.longitude,
    required this.instant,
    this.altitude,
    this.precisionM,
    this.vitesseMs,
    this.cap,
  });

  final String collecteId;
  final int seq;
  final double latitude;
  final double longitude;
  final DateTime instant;

  /// Absentes quand le capteur ne les donne pas : jamais 0 à leur place.
  final double? altitude;
  final double? precisionM;
  final double? vitesseMs;
  final double? cap;

  /// Lue d'une ligne du journal ou d'un événement du canal Android. Une
  /// mesure sans coordonnées, sans numéro ou sans heure est illisible : elle
  /// ne devient jamais un point daté « maintenant ».
  static PositionTrace? lire(Object? brut) {
    if (brut is! Map) return null;
    double? d(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    final lat = d(brut['latitude']);
    final lng = d(brut['longitude']);
    final seq = brut['seq'];
    final ms = brut['horodatage'];
    final collecte = brut['collecte'];
    if (lat == null || lng == null || seq is! num || ms is! num || collecte is! String) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return PositionTrace(
      collecteId: collecte,
      seq: seq.toInt(),
      latitude: lat,
      longitude: lng,
      instant: DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true),
      altitude: d(brut['altitude']),
      precisionM: d(brut['precision']),
      vitesseMs: d(brut['vitesse']),
      cap: d(brut['cap']),
    );
  }

  /// La forme d'une ligne du journal du service (`ServiceTrace.kt`).
  Map<String, Object?> versJson() => {
        'collecte': collecteId,
        'seq': seq,
        'latitude': latitude,
        'longitude': longitude,
        'altitude': altitude,
        'precision': precisionM,
        'vitesse': vitesseMs,
        'cap': cap,
        'horodatage': instant.millisecondsSinceEpoch,
      };
}

/// Pourquoi un point est écarté du tracé affiché (il reste dans les données).
abstract final class MotifEcart {
  /// Précision estimée au-delà du seuil.
  static const precision = 'precision';

  /// Le récepteur n'a pas donné de précision : le point ne peut pas être jugé
  /// fiable ; il n'est pas pour autant réputé précis (règle d'or 1.1).
  static const precisionInconnue = 'precision_inconnue';
}

/// Un point gardé dans la trace, numéroté par son rang (1, 2, 3…).
class PointTrace {
  const PointTrace({
    required this.rang,
    required this.seq,
    required this.horodatage,
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.precisionM,
    this.vitesseKmh,
    this.cap,
    this.ecarte = false,
    this.motifEcart,
  });

  final int rang;

  /// Le numéro du service : il repère une mesure déjà gardée quand le journal
  /// est relu. Il ne part pas vers SIIPI.
  final int seq;

  /// Un instant avec son décalage (point ouvert 4, variante C).
  final String horodatage;
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? precisionM;
  final double? vitesseKmh;
  final double? cap;
  final bool ecarte;
  final String? motifEcart;

  DateTime get instant => DateTime.parse(horodatage);

  static PointTrace depuisMesure(PositionTrace p, {required int rang, required bool ecarte, String? motif}) =>
      PointTrace(
        rang: rang,
        seq: p.seq,
        horodatage: instantAvecDecalage(p.instant.toLocal()),
        latitude: p.latitude,
        longitude: p.longitude,
        altitude: p.altitude,
        precisionM: p.precisionM,
        vitesseKmh: p.vitesseMs == null ? null : p.vitesseMs! * 3.6,
        cap: p.cap,
        ecarte: ecarte,
        motifEcart: motif,
      );

  static PointTrace depuisLigne(Map<String, Object?> l) => PointTrace(
        rang: l['rang'] as int,
        seq: l['seq'] as int,
        horodatage: l['horodatage'] as String,
        latitude: (l['latitude'] as num).toDouble(),
        longitude: (l['longitude'] as num).toDouble(),
        altitude: (l['altitude'] as num?)?.toDouble(),
        precisionM: (l['precision_m'] as num?)?.toDouble(),
        vitesseKmh: (l['vitesse_kmh'] as num?)?.toDouble(),
        cap: (l['cap'] as num?)?.toDouble(),
        ecarte: l['ecarte'] == 1,
        motifEcart: l['motif_ecart'] as String?,
      );

  /// Ce qui part vers SIIPI : une mesure absente n'a pas de clé.
  Map<String, dynamic> versEnvoi() => {
        'rang': rang,
        'horodatage': horodatage,
        'latitude': latitude,
        'longitude': longitude,
        if (altitude != null) 'altitude': altitude,
        if (precisionM != null) 'precision_m': precisionM,
        if (vitesseKmh != null) 'vitesse_kmh': vitesseKmh,
        if (cap != null) 'cap': cap,
        'ecarte': ecarte,
        if (motifEcart != null) 'motif_ecart': motifEcart,
      };
}
