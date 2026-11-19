/// Les lectures et écritures des objets libres dans la base locale (F5).
///
/// La règle qui y vit : un objet libre ne s'ajoute ni ne se retire que tant
/// que sa collecte est un brouillon. Terminée, la collecte est figée pour
/// l'envoi ; ce qui n'y était pas n'y entre plus.
library;

import 'dart:io';

import '../commun/horodatage.dart';
import '../objets/objet_libre.dart';
import 'base_locale.dart';
import 'depot.dart';

extension DepotObjets on Depot {
  Map<String, Object?> _ligne(ObjetLibre o, String creeLe) => {
        'id': o.id,
        'collecte_id': o.collecteId,
        'nature': o.nature.name,
        'horodatage': o.horodatage,
        'latitude': o.position?.latitude,
        'longitude': o.position?.longitude,
        'altitude': o.position?.altitude,
        'precision_m': o.position?.precisionM,
        'troncon_id': o.tronconId,
        'rang_trace': o.rangTrace,
        'troncon_prise': o.tronconPrise,
        'texte': o.texte,
        'type_mime': o.typeMime,
        'chemin': o.chemin,
        'taille': o.taille,
        'sha256': o.sha256,
        'duree_s': o.dureeS,
        'octets_envoyes': 0,
        'etat': EtatMedia.enAttente,
        'cree_le': creeLe,
      };

  static ObjetLibre _depuisLigne(Map<String, Object?> l) {
    final lat = (l['latitude'] as num?)?.toDouble();
    final lng = (l['longitude'] as num?)?.toDouble();
    return ObjetLibre(
      id: l['id'] as String,
      collecteId: l['collecte_id'] as String,
      nature: NatureObjet.lire(l['nature'])!,
      horodatage: l['horodatage'] as String,
      position: lat == null || lng == null
          ? null
          : PositionObjet(
              latitude: lat,
              longitude: lng,
              altitude: (l['altitude'] as num?)?.toDouble(),
              precisionM: (l['precision_m'] as num?)?.toDouble(),
            ),
      tronconId: l['troncon_id'] as String?,
      rangTrace: l['rang_trace'] as int?,
      tronconPrise: l['troncon_prise'] as String?,
      texte: l['texte'] as String?,
      typeMime: l['type_mime'] as String?,
      chemin: l['chemin'] as String?,
      taille: l['taille'] as int?,
      sha256: l['sha256'] as String?,
      dureeS: (l['duree_s'] as num?)?.toDouble(),
      octetsEnvoyes: (l['octets_envoyes'] as int?) ?? 0,
      etat: l['etat'] as String,
    );
  }

  /// Garde un objet libre ; refusé si la collecte n'est plus un brouillon.
  Future<void> ajouterObjetLibre(ObjetLibre o) async {
    await db.transaction((t) async {
      final c = await t.query('collectes', columns: ['etat'], where: 'id = ?', whereArgs: [o.collecteId]);
      if (c.isEmpty || c.first['etat'] != EtatCollecte.brouillon) {
        throw const ObjetRefuse(MotifObjetRefuse.collecteFigee);
      }
      await t.insert('objets_libres', _ligne(o, instantAvecDecalage(horloge.maintenant())));
    });
  }

  Future<List<ObjetLibre>> objetsLibres(String collecteId) async =>
      (await db.query('objets_libres', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'horodatage, cree_le'))
          .map(_depuisLigne)
          .toList();

  /// Retire un objet pris par erreur, tant que sa collecte est un brouillon :
  /// il n'a jamais quitté le téléphone, ce n'est pas une donnée collectée qui
  /// s'efface. Rend `false` si la collecte est figée ou l'objet inconnu.
  Future<bool> retirerObjetLibre(String collecteId, String id) async {
    String? chemin;
    final retire = await db.transaction((t) async {
      final c = await t.query('collectes', columns: ['etat'], where: 'id = ?', whereArgs: [collecteId]);
      if (c.isEmpty || c.first['etat'] != EtatCollecte.brouillon) return false;
      final o = await t.query('objets_libres',
          columns: ['chemin'], where: 'id = ? AND collecte_id = ?', whereArgs: [id, collecteId]);
      if (o.isEmpty) return false;
      chemin = o.first['chemin'] as String?;
      await t.delete('objets_libres', where: 'id = ?', whereArgs: [id]);
      return true;
    });
    final c = chemin;
    if (retire && c != null) {
      final f = File(c);
      if (await f.exists()) await f.delete();
    }
    return retire;
  }

  /// Les octets des fichiers des objets libres de la collecte. Le plafond de
  /// la collecte (cadrage F0 § 6) les compte avec les médias des questions.
  Future<int> octetsObjetsLibres(String collecteId) async {
    final r = await db.rawQuery(
        'SELECT COALESCE(SUM(taille), 0) AS total FROM objets_libres WHERE collecte_id = ?', [collecteId]);
    // Une somme vide vaut 0 octet : c'est une taille de fichiers, pas un
    // indicateur ; « aucun fichier » pèse vraiment 0.
    return (r.first['total'] as num).toInt();
  }

}
