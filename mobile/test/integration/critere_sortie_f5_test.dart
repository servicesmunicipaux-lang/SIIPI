// Le critère de sortie de F5 (SPEC_F § F5), éprouvé contre un faux serveur :
// « Pendant une trace, l'agent prend une note, un son, une photo et une vidéo
// sans quitter la collecte ; les quatre arrivent dans SIIPI à la bonne
// position sur le tracé. »
//
// La prise sur un vrai téléphone (micro, appareil photo, retour à l'écran de
// collecte, trace qui continue pendant ce temps) reste à essayer :
// mobile/README.md, « À essayer sur un téléphone ».
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/appareil/capture_objets.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/objets/objet_libre.dart';
import 'package:siipi_terrain/trace/geodesie.dart';

import '../outils/banc.dart';
import '../trace/enregistreur_test.dart' show collecteAvecEngin, rouler;

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter(tailleMorceau: 2048);
    await b.connecterEtSynchroniser();
  });

  tearDown(() => b.demonter());

  test('pendant une trace : note, son, photo et vidéo arrivent dans SIIPI à leur position sur le tracé', () async {
    b.file.demarrer();
    final c = await collecteAvecEngin(b);
    await c.demarrerTrace();
    final e = c.trace!;

    /// La position de la carte : le dernier point de la trace, à l'instant.
    PositionMesuree ici() {
      final d = e.dernierPoint!;
      return PositionMesuree(
          latitude: d.latitude, longitude: d.longitude, precision: 4, horodatage: DateTime.now().toUtc());
    }

    await rouler(b, e, 3);
    final note = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: ici()), 'Dépôt sauvage TEST');

    await rouler(b, e, 3, depuis: 3);
    final son = EnregistreurSonSimule(octets: photoFictive(9000, graine: 1), duree: const Duration(seconds: 12));
    final priseSon = await c.ouvrirPrise(NatureObjet.son, position: ici());
    await c.commencerSon(son, priseSon);
    // La trace continue pendant le son.
    await rouler(b, e, 2, depuis: 6);
    final sonGarde = (await c.terminerSon(son, priseSon))!;

    final ferme = await c.couperIci();
    await rouler(b, e, 3, depuis: 8);
    final photo = (await c.prendrePhotoLibre(
        CapturePhotoSimulee(photoFictive(7000, graine: 2)), await c.ouvrirPrise(NatureObjet.photo, position: ici())))!;

    await rouler(b, e, 2, depuis: 11);
    final video = (await c.prendreVideoLibre(CaptureVideoSimulee(octets: photoFictive(12000, graine: 4), dossier: b.dossier),
        await c.ouvrirPrise(NatureObjet.video, position: ici())))!;
    await rouler(b, e, 2, depuis: 13);
    expect(await b.depot.trace(c.collecteId).then((t) => t!.etat), EtatTrace.enCours,
        reason: 'la trace n\'a jamais quitté son état : l\'agent n\'a pas quitté la collecte');

    await c.repondre('gouvernorat', '11');
    await c.repondre('commune', '1111');
    await c.repondre('Nom_de_circuit', 'Circuit TEST-F5');
    await c.repondre('Type_de_circuit', 'porte___porte');
    expect(await c.terminer(), isEmpty);
    // Ce que fait l'écran à « Envoyer » (application 0.6.0 : l'envoi est au
    // choix de l'agent).
    expect(await c.envoyer(), isTrue);
    b.file.declencher();
    await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);

    final recue = b.serveur.collectes[c.collecteId]!;
    final trace = recue['trace'] as Map<String, dynamic>;
    final points = {for (final x in (trace['points'] as List).cast<Map<String, dynamic>>()) x['rang']: x};
    final troncons = (trace['troncons'] as List).cast<Map<String, dynamic>>();
    final objets = {for (final o in (recue['objets_libres'] as List).cast<Map<String, dynamic>>()) o['id']: o};
    expect(objets.keys, unorderedEquals([note.id, sonGarde.id, photo.id, video.id]));

    final attendus = {
      note.id: (nature: 'note', rang: 3, troncon: ferme.id),
      sonGarde.id: (nature: 'son', rang: 6, troncon: ferme.id),
      photo.id: (nature: 'photo', rang: 11, troncon: troncons[1]['id']),
      video.id: (nature: 'video', rang: 13, troncon: troncons[1]['id']),
    };
    for (final MapEntry(key: id, value: a) in attendus.entries) {
      final o = objets[id]!;
      expect(o['nature'], a.nature);
      expect(o['rang_trace'], a.rang, reason: '${a.nature} : situé après le point ${a.rang}');
      expect(o['troncon_id'], a.troncon, reason: '${a.nature} : le tronçon en cours quand l\'agent a appuyé');
      // « À la bonne position sur le tracé » : au point de trace où il a été
      // pris, à moins d'un mètre.
      final pt = points[a.rang]!;
      final ecart = distanceMetres(o['latitude'] as double, o['longitude'] as double,
          (pt['latitude'] as num).toDouble(), (pt['longitude'] as num).toDouble());
      expect(ecart, lessThan(1), reason: '${a.nature} à sa position sur le tracé');
      expect(o['horodatage'], matches(RegExp(r'[+-]\d{2}:\d{2}$')), reason: 'un instant avec son décalage');
    }

    // Les trois fichiers sont arrivés entiers, empreintes vérifiées ; la note
    // est dans les données.
    expect(objets[note.id]!['texte'], 'Dépôt sauvage TEST');
    for (final o in [sonGarde, photo, video]) {
      final m = b.serveur.medias[o.id]!;
      expect(m.complet, isTrue);
      expect(m.declaration['libre'], isTrue);
      expect(sha256.convert(m.octets.toBytes()).toString(), objets[o.id]!['sha256']);
    }
    expect(objets[sonGarde.id]!['duree_s'], 12);
    expect(objets[sonGarde.id]!['type_mime'], 'audio/mp4');
    expect(objets[video.id]!['type_mime'], 'video/mp4');
  });
}
