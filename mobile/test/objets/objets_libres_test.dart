// Les objets libres (F5) contre la base locale réelle (SQLite sur le poste) :
// d'abord ce qui est refusé (plafonds, collecte figée), puis le rattachement à
// la collecte, au tronçon en cours et à la position, et enfin l'envoi par la
// file existante (données, puis fichiers par morceaux) vers le faux serveur.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:siipi_terrain/appareil/capture_objets.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/donnees/depot_objets.dart';
import 'package:siipi_terrain/l10n/genere/textes.dart';
import 'package:siipi_terrain/objets/objet_libre.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';
import 'package:siipi_terrain/trace/decoupage.dart';
import 'package:siipi_terrain/widgets/messages.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../outils/banc.dart';
import '../trace/enregistreur_test.dart' show collecteAvecEngin, positionRecente, rouler;

/// Des plafonds minuscules : les refus s'éprouvent sans écrire 50 Mo.
const plafondsEssai = PlafondsObjets(
  noteCaracteres: 20,
  photoOctets: 4000,
  sonOctets: 3000,
  sonDuree: Duration(seconds: 120),
  videoOctets: 6000,
  videoDuree: Duration(seconds: 30),
);

/// Un fichier rendu par un appareil simulé, hors du dossier des médias.
Future<FichierCapture> fichierAppareil(Banc b, String nom, int taille, String type, {Duration? duree}) async {
  final d = Directory(p.join(b.dossier.path, 'appareil'));
  await d.create(recursive: true);
  final f = File(p.join(d.path, nom));
  await f.writeAsBytes(photoFictive(taille), flush: true);
  return FichierCapture(chemin: f.path, typeMime: type, duree: duree);
}

Matcher refus(MotifObjetRefuse m) => throwsA(isA<ObjetRefuse>().having((e) => e.motif, 'motif', m));

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter(tailleMorceau: 1024);
    await b.connecterEtSynchroniser();
  });

  tearDown(() async => b.demonter());

  group('refus', () {
    test('note vide, note trop longue : rien n\'est gardé', () async {
      final c = await collecteAvecEngin(b)..plafondsObjets = plafondsEssai;
      final prise = await c.ouvrirPrise(NatureObjet.note, position: positionRecente(36.8, 10.18));
      await expectLater(c.garderNote(prise, '   '), refus(MotifObjetRefuse.noteVide));
      await expectLater(
          c.garderNote(prise, 'x' * 21),
          throwsA(isA<ObjetRefuse>()
              .having((e) => e.motif, 'motif', MotifObjetRefuse.noteTropLongue)
              .having((e) => e.limite, 'limite', 20)));
      // Les caractères arabes se comptent comme des caractères, pas en octets.
      expect((await c.garderNote(prise, 'ملاحظة ميدانية قصيرة')).texte, 'ملاحظة ميدانية قصيرة');
      expect(await b.depot.objetsLibres(c.collecteId), hasLength(1));
    });

    test('photo, son et vidéo au-delà de leur taille ou de leur durée : refusés, fichier effacé', () async {
      final c = await collecteAvecEngin(b)..plafondsObjets = plafondsEssai;

      // Photo trop lourde, refusée avant d'être écrite.
      final pp = await c.ouvrirPrise(NatureObjet.photo, position: positionRecente(36.8, 10.18));
      await expectLater(c.prendrePhotoLibre(CapturePhotoSimulee(photoFictive(4001)), pp), refus(MotifObjetRefuse.tropLourd));
      final photo = CapturePhotoSimulee(photoFictive(100));
      await c.prendrePhotoLibre(photo, await c.ouvrirPrise(NatureObjet.photo));
      expect(photo.dernierPixelsMax, 2048, reason: 'le plus grand côté borné comme le formulaire de la FNCT');

      // Son de 125 s (l'appareil n'aurait pas dû le laisser passer).
      final sLong = await fichierAppareil(b, 'long.m4a', 100, 'audio/mp4', duree: const Duration(seconds: 125));
      await expectLater(
          c.garderFichier(await c.ouvrirPrise(NatureObjet.son), sLong),
          throwsA(isA<ObjetRefuse>()
              .having((e) => e.motif, 'motif', MotifObjetRefuse.tropLong)
              .having((e) => e.limite, 'limite', 120)));
      expect(await File(sLong.chemin).exists(), isFalse, reason: 'le fichier refusé ne reste pas sur le téléphone');
      // Arrêté par l'appareil au plafond, sa mesure déborde de quelques
      // millisecondes : gardé.
      final sPile = await fichierAppareil(b, 'pile.m4a', 100, 'audio/mp4', duree: const Duration(milliseconds: 120040));
      expect((await c.garderFichier(await c.ouvrirPrise(NatureObjet.son), sPile)).dureeS, closeTo(120.04, 0.001));
      final sLourd = await fichierAppareil(b, 'lourd.m4a', 3001, 'audio/mp4', duree: const Duration(seconds: 3));
      await expectLater(c.garderFichier(await c.ouvrirPrise(NatureObjet.son), sLourd), refus(MotifObjetRefuse.tropLourd));

      // Vidéo : 30 s et 6 000 octets au plus ici.
      final video = CaptureVideoSimulee(octets: photoFictive(6001), dossier: Directory(b.dossier.path));
      await expectLater(c.prendreVideoLibre(video, await c.ouvrirPrise(NatureObjet.video)), refus(MotifObjetRefuse.tropLourd));
      expect(video.derniereDureeMax, const Duration(seconds: 30), reason: 'la durée est donnée à l\'appareil photo');
      video
        ..octets = photoFictive(100)
        ..duree = const Duration(seconds: 45);
      await expectLater(c.prendreVideoLibre(video, await c.ouvrirPrise(NatureObjet.video)), refus(MotifObjetRefuse.tropLong));

      // Un fichier vide ou absent n'est pas un objet.
      final vide = await fichierAppareil(b, 'vide.mp4', 0, 'video/mp4');
      await expectLater(c.garderFichier(await c.ouvrirPrise(NatureObjet.video), vide), refus(MotifObjetRefuse.fichierIllisible));

      final gardes = await b.depot.objetsLibres(c.collecteId);
      expect(gardes.map((o) => o.nature), [NatureObjet.photo, NatureObjet.son]);
      final restes = Directory(b.dossierMedias).listSync().whereType<File>().map((f) => p.basename(f.path)).toSet();
      expect(restes, {for (final o in gardes) p.basename(o.chemin!)}, reason: 'seuls les fichiers gardés restent');
    });

    test('les médias de la collecte, questions et objets libres ensemble, ne dépassent pas leur plafond', () async {
      final c = await collecteAvecEngin(b)
        ..plafondsObjets = plafondsEssai
        ..plafondCollecteOctets = 5000;
      await c.prendrePhotoLibre(CapturePhotoSimulee(photoFictive(3000)), await c.ouvrirPrise(NatureObjet.photo));
      await expectLater(c.prendrePhotoLibre(CapturePhotoSimulee(photoFictive(2500)), await c.ouvrirPrise(NatureObjet.photo)),
          refus(MotifObjetRefuse.collecteTropLourde));
      // Une photo de question compte aussi les objets libres.
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await expectLater(c.ajouterPhoto('Photo_001', photoFictive(2500)),
          throwsA(isA<CollecteInterdite>().having((e) => e.motif, 'motif', MotifInterdiction.collecteTropLourde)));
      // Une note ne pèse rien.
      await c.garderNote(await c.ouvrirPrise(NatureObjet.note), 'Dépôt TEST');
      expect(await b.depot.objetsLibres(c.collecteId), hasLength(2));
    });

    test('micro refusé : aucun son ne commence', () async {
      final c = await collecteAvecEngin(b);
      final son = EnregistreurSonSimule(octets: photoFictive(10), micro: false);
      await expectLater(c.commencerSon(son, await c.ouvrirPrise(NatureObjet.son)), refus(MotifObjetRefuse.microRefuse));
      expect(son.enCours, isFalse);
    });

    test('une collecte terminée est figée : aucun objet ne s\'y ajoute ni ne s\'en retire', () async {
      final c = await collecteAvecEngin(b);
      final note = await c.garderNote(await c.ouvrirPrise(NatureObjet.note), 'Avant la fin');
      final prise = await c.ouvrirPrise(NatureObjet.note);
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.repondre('gouvernorat', '11');
      await c.repondre('commune', '1111');
      await c.repondre('Nom_de_circuit', 'Circuit TEST-F5');
      await c.repondre('Type_de_circuit', 'porte___porte');
      await c.repondre('Type_d_engin', 'benne');
      await c.repondre('Etat', 'option_1');
      await c.repondre('chiffres_matricule', '12345');
      await c.ajouterPhoto('Photo_001', photoFictive(100));
      expect(await c.terminer(), isEmpty);
      await expectLater(c.ouvrirPrise(NatureObjet.note), refus(MotifObjetRefuse.collecteFigee));
      await expectLater(c.garderNote(prise, 'Après la fin'), refus(MotifObjetRefuse.collecteFigee));
      // Par la base aussi, quel que soit l'écran.
      await expectLater(
          b.depot.ajouterObjetLibre(ObjetLibre(
              id: Banc.nouvelId(), collecteId: c.collecteId, nature: NatureObjet.note, horodatage: 'x', texte: 'x')),
          refus(MotifObjetRefuse.collecteFigee));
      expect(await b.depot.retirerObjetLibre(c.collecteId, note.id), isFalse);
      expect(await b.depot.objetsLibres(c.collecteId), hasLength(1));
    });
  });

  group('rattachement', () {
    test('hors trace : l\'objet appartient à la collecte seule ; une position de plus de 30 s n\'est pas prise',
        () async {
      final c = await collecteAvecEngin(b);
      final avec = await c.garderNote(
          await c.ouvrirPrise(NatureObjet.note, position: positionRecente(36.81, 10.19, precision: 5)), 'Dépôt sauvage');
      expect(avec.collecteId, c.collecteId);
      expect(avec.tronconId, isNull);
      expect(avec.rangTrace, isNull);
      expect(avec.position!.latitude, 36.81);
      expect(avec.position!.precisionM, 5);
      expect(avec.horodatage, matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}[+-]\d{2}:\d{2}$')));

      final ancienne = PositionMesuree(
          latitude: 36.9, longitude: 10.2, horodatage: DateTime.now().toUtc().subtract(const Duration(seconds: 31)));
      final sans = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: ancienne), 'GPS perdu');
      expect(sans.position, isNull, reason: 'jamais placé où l\'agent n\'est plus');
      final ligne = (await b.db.query('objets_libres', where: 'id = ?', whereArgs: [sans.id])).single;
      expect(ligne['latitude'], isNull, reason: 'une position absente reste absente, jamais 0');
      expect(ligne['longitude'], isNull);
      expect(sans.versEnvoi().containsKey('latitude'), isFalse);
    });

    test('pendant une trace : le tronçon en cours au moment où l\'agent appuie, et la correction des coupures',
        () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      final e = c.trace!;
      await rouler(b, e, 5);
      final a = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: positionRecente(36.8013, 10.18)), 'A');
      expect(a.tronconId, e.troncons.single.id);
      expect(a.rangTrace, 5);

      // Prise ouverte avant « Couper ici », gardée après (un son de deux
      // minutes) : elle reste dans le tronçon où l'agent a appuyé.
      final son = EnregistreurSonSimule(octets: photoFictive(500), duree: const Duration(seconds: 40));
      final priseSon = await c.ouvrirPrise(NatureObjet.son, position: positionRecente(36.8013, 10.18));
      await c.commencerSon(son, priseSon);
      final ferme = await c.couperIci();
      final s = await c.terminerSon(son, priseSon);
      expect(s!.tronconId, ferme.id);
      expect(s.dureeS, 40);

      await rouler(b, e, 3, depuis: 5);
      final bb = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: positionRecente(36.8020, 10.18)), 'B');
      expect(bb.tronconId, e.troncons[1].id);
      expect(bb.rangTrace, 8);
      expect(c.objetsLibres.value.map((o) => o.texte ?? o.nature.name), ['A', 'son', 'B']);

      // La coupure recule au point 3 : A (pris après le point 5) passe dans
      // le tronçon 2, comme un point posé ; B y reste.
      await c.corrigerCoupure(0, 3);
      final apres = {for (final o in await b.depot.objetsLibres(c.collecteId)) o.texte ?? 'son': o.tronconId};
      expect(apres['A'], e.troncons[1].id);
      expect(apres['son'], e.troncons[1].id);
      expect(apres['B'], e.troncons[1].id);
      expect(c.objetsLibres.value.firstWhere((o) => o.texte == 'A').tronconId, e.troncons[1].id,
          reason: 'la carte et la fiche voient le rattachement nouveau');
      // Retour au point 5 : le découpage d'origine, donc l'état d'origine. A
      // et le son, pris au rang 5 avant « Couper ici », reviennent dans le
      // tronçon où ils ont été pris (F5.2) : à rang égal, c'est le tronçon de
      // la prise qui tranche.
      await c.corrigerCoupure(0, 5);
      final retour = {for (final o in await b.depot.objetsLibres(c.collecteId)) o.texte ?? 'son': o.tronconId};
      expect(retour, {'A': e.troncons[0].id, 'son': e.troncons[0].id, 'B': e.troncons[1].id});
      expect(c.objetsLibres.value.firstWhere((o) => o.texte == 'A').tronconId, e.troncons[0].id);

      // Un objet pris juste après « Couper ici », sans point nouveau, a le
      // même rang que la coupure : il reste dans le tronçon qui s'ouvrait.
      final ferme2 = await c.couperIci();
      final juste = await c.garderNote(await c.ouvrirPrise(NatureObjet.note), 'juste après');
      expect(juste.rangTrace, ferme2.rangFin);
      expect(juste.tronconId, e.troncons[2].id);
      await c.corrigerCoupure(1, ferme2.rangFin! - 1);
      await c.corrigerCoupure(1, ferme2.rangFin!);
      final final2 = {for (final o in await b.depot.objetsLibres(c.collecteId)) o.texte ?? 'son': o.tronconId};
      expect(final2['juste après'], e.troncons[2].id);
      // B, pris au rang 8 avant la seconde coupure, est passé dans le tronçon
      // 3 quand elle a reculé au rang 7, et revient dans le tronçon 2.
      expect(final2['B'], e.troncons[1].id);
      // La règle des points posés, elle, ne change pas.
      expect(tronconApresCorrection(e.troncons[1].id, 5, e.troncons[0], e.troncons[1], 6), e.troncons[0].id);
    });

    test('un objet pris par erreur se retire tant que la collecte est un brouillon, son fichier avec lui', () async {
      final c = await collecteAvecEngin(b);
      final o = await c.prendrePhotoLibre(CapturePhotoSimulee(photoFictive(200)), await c.ouvrirPrise(NatureObjet.photo));
      expect(await File(o!.chemin!).exists(), isTrue);
      await c.retirerObjetLibre(o.id);
      expect(await File(o.chemin!).exists(), isFalse);
      expect(c.objetsLibres.value, isEmpty);
    });
  });

  group('file d\'envoi', () {
    test('les objets partent avec leur collecte : données, puis fichiers par morceaux, reprise après coupure, accusé',
        () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 4);
      final note = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: positionRecente(36.8011, 10.18)), 'Bac renversé');
      final photo = await c.prendrePhotoLibre(
          CapturePhotoSimulee(photoFictive(5000, graine: 3)), await c.ouvrirPrise(NatureObjet.photo, position: positionRecente(36.8011, 10.18)));
      final video = await c.prendreVideoLibre(CaptureVideoSimulee(octets: photoFictive(3500, graine: 9), dossier: b.dossier),
          await c.ouvrirPrise(NatureObjet.video));
      // Le formulaire de la FNCT jusqu'au bout, pour pouvoir terminer.
      await c.repondre('gouvernorat', '11');
      await c.repondre('commune', '1111');
      await c.repondre('Nom_de_circuit', 'Circuit TEST-F5');
      await c.repondre('Type_de_circuit', 'porte___porte');
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);

      b.serveur.couperAuMorceau = 3; // la photo est coupée en route
      await b.file.declencher();
      expect(b.file.etat.value, EtatFile.nouvelEssai);
      await b.file.declencher();
      await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);

      final recue = b.serveur.collectes[c.collecteId]!;
      final objets = (recue['objets_libres'] as List).cast<Map<String, dynamic>>();
      expect(objets.map((o) => o['nature']), ['note', 'photo', 'video']);
      expect(objets[0]['texte'], 'Bac renversé');
      expect(objets[0].containsKey('sha256'), isFalse, reason: 'une note n\'a pas de fichier');
      expect(objets[0]['latitude'], 36.8011);
      expect(objets[0]['troncon_id'], c.trace!.troncons.single.id);
      expect(objets[0]['rang_trace'], 4);
      expect(objets[2].containsKey('latitude'), isFalse, reason: 'prise sans position : aucune clé, jamais 0');
      for (final o in objets) {
        expect(o.keys.toSet().intersection({'depose_par', 'agent', 'compte', 'nom', 'telephone'}), isEmpty);
      }
      // Les fichiers déclarés comme médias libres, arrivés entiers.
      for (final o in [photo!, video!]) {
        final m = b.serveur.medias[o.id]!;
        expect(m.declaration['libre'], isTrue);
        expect(m.declaration['question'], isNull);
        expect(m.complet, isTrue);
        expect(sha256.convert(m.octets.toBytes()).toString(), o.sha256);
      }
      expect(b.serveur.medias.containsKey(note.id), isFalse);
      // Données avant fichiers.
      final j = b.serveur.journal;
      expect(j.indexOf('POST /terrain/collectes'), lessThan(j.indexOf('POST /terrain/medias')));
    });

    test('un fichier d\'objet libre abîmé en route repart, et la purge attend son accusé', () async {
      final horloge = HorlogeFixe(DateTime.now());
      await b.demonter();
      b = await Banc.monter(tailleMorceau: 1024, horloge: horloge);
      await b.connecterEtSynchroniser();
      final c = await collecteAvecEngin(b);
      final son = EnregistreurSonSimule(octets: photoFictive(2500, graine: 5));
      final prise = await c.ouvrirPrise(NatureObjet.son, position: PositionMesuree(latitude: 36.8, longitude: 10.18, horodatage: horloge.maintenant()));
      await c.commencerSon(son, prise);
      final o = (await c.terminerSon(son, prise))!;
      await c.repondre('gouvernorat', '11');
      await c.repondre('commune', '1111');
      await c.repondre('Nom_de_circuit', 'Circuit TEST-F5');
      await c.repondre('Type_de_circuit', 'porte___porte');
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.repondre('Type_d_engin', 'benne');
      await c.repondre('Etat', 'option_1');
      await c.repondre('chiffres_matricule', '12345');
      await c.ajouterPhoto('Photo_001', photoFictive(100));
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);

      b.serveur.abimerProchainMorceau = true;
      await b.file.declencher();
      expect((await b.depot.collecte(c.collecteId))!.etat, isNot(EtatCollecte.recue),
          reason: 'empreinte fausse : pas d\'accusé');
      await b.file.declencher();
      await b.file.declencher();
      await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);
      expect(b.serveur.medias[o.id]!.complet, isTrue);

      expect(await b.depot.purger(), 0, reason: 'gardé 7 jours après l\'accusé');
      horloge.avancer(const Duration(days: 8));
      expect(await b.depot.purger(), 1);
      expect(await b.db.query('objets_libres'), isEmpty);
      expect(await File(o.chemin!).exists(), isFalse);
    });

  });

  group('relecture F5', () {
    Future<PrisesRetrouvees> redemarrer(CapturePhoto photo) => ControleurCollecte.recupererPrisesPerdues(
        depot: b.depot, photo: photo, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);

    test('la prise est notée avant d\'ouvrir l\'appareil photo, et retirée après', () async {
      final c = await collecteAvecEngin(b);
      final appareil = _PhotoQuiRegarde(b.depot, photoFictive(300));
      final o = await c.prendrePhotoLibre(appareil, await c.ouvrirPrise(NatureObjet.photo));
      expect(appareil.marquePendantLaPrise, contains(o!.id), reason: 'notée avant que l\'appareil ne s\'ouvre');
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
      // Renoncée, la prise n'est plus notée non plus.
      await c.prendreVideoLibre(CaptureVideoSimulee(), await c.ouvrirPrise(NatureObjet.video));
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
    });

    test('une photo libre retrouvée après qu\'Android a tué l\'application rejoint sa collecte, à sa prise', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 2);
      final prise = await c.ouvrirPrise(NatureObjet.photo, position: positionRecente(36.8013, 10.18));
      // L'appareil est ouvert, puis l'application meurt avant le retour.
      await b.depot.poserParametre(cleObjetEnAttente, jsonEncode(prise.versMarque(c.collecteId)));
      final r = await redemarrer(CapturePhotoSimulee(null, perdue: photoFictive(700)));
      expect(r.photoQuestion, isFalse);
      expect(r.objet!.id, prise.id);
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
      final garde = (await b.depot.objetsLibres(c.collecteId)).single;
      expect(garde.nature, NatureObjet.photo);
      expect(garde.taille, 700);
      expect(garde.horodatage, prise.horodatage, reason: 'l\'instant où l\'agent a appuyé');
      expect(garde.position!.latitude, 36.8013);
      expect(garde.tronconId, c.trace!.troncons.single.id);
      expect(garde.rangTrace, 2);
      expect(await File(garde.chemin!).exists(), isTrue);
    });

    test('une vidéo libre retrouvée rejoint sa collecte ; sans marque, elle est effacée', () async {
      final c = await collecteAvecEngin(b);
      final prise = await c.ouvrirPrise(NatureObjet.video);
      await b.depot.poserParametre(cleObjetEnAttente, jsonEncode(prise.versMarque(c.collecteId)));
      final r = await redemarrer(CapturePhotoSimulee(null, videoPerdue: photoFictive(900)));
      expect(r.objet!.typeMime, 'video/mp4');
      expect((await b.depot.objetsLibres(c.collecteId)).single.taille, 900);

      // Une vidéo rendue sans prise notée n'a nulle part où aller.
      final appareil = CapturePhotoSimulee(null, videoPerdue: photoFictive(50));
      final r2 = await redemarrer(_PhotoQuiDitOu(appareil));
      expect(r2.objet, isNull);
      expect(await File(_PhotoQuiDitOu.dernier!).exists(), isFalse);
    });

    test('un son en cours quand l\'activité est détruite rejoint sa collecte ; collecte figée : effacé', () async {
      final c = await collecteAvecEngin(b);
      final son = EnregistreurSonSimule(octets: photoFictive(400));
      final prise = await c.ouvrirPrise(NatureObjet.son);
      await c.commencerSon(son, prise);
      expect(await b.depot.parametre(cleObjetEnAttente), contains(prise.id));
      // MainActivity.onDestroy arrête le MediaRecorder et garde le fichier.
      await File(prise.chemin!).writeAsBytes(photoFictive(400), flush: true);
      final r = await redemarrer(CapturePhotoSimulee(null));
      expect(r.objet!.nature, NatureObjet.son);
      expect(r.objet!.dureeS, isNull, reason: 'durée non mesurée : absente, jamais 0');
      expect((await b.depot.objetsLibres(c.collecteId)).single.id, prise.id);

      // Même chose sur une collecte qui n'est plus un brouillon : le fichier
      // part, rien n'est gardé.
      final c2 = await collecteAvecEngin(b);
      final p2 = await c2.ouvrirPrise(NatureObjet.son);
      await c2.commencerSon(son, p2);
      await File(p2.chemin!).writeAsBytes(photoFictive(400), flush: true);
      await b.db.update('collectes', {'etat': EtatCollecte.terminee}, where: 'id = ?', whereArgs: [c2.collecteId]);
      expect((await redemarrer(CapturePhotoSimulee(null))).objet, isNull);
      expect(await File(p2.chemin!).exists(), isFalse);
      expect(await b.depot.objetsLibres(c2.collecteId), isEmpty);
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
    });

    test('un son terminé ou abandonné ne laisse aucune marque', () async {
      final c = await collecteAvecEngin(b);
      final son = EnregistreurSonSimule(octets: photoFictive(400));
      final p1 = await c.ouvrirPrise(NatureObjet.son);
      await c.commencerSon(son, p1);
      await c.abandonnerSon(son);
      expect(son.abandons, 1);
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
      final p2 = await c.ouvrirPrise(NatureObjet.son);
      await c.commencerSon(son, p2);
      await c.terminerSon(son, p2);
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
      // Le micro en échec au démarrage ne laisse pas de marque non plus.
      son.erreur = PlatformException(code: 'son_impossible');
      await expectLater(c.commencerSon(son, await c.ouvrirPrise(NatureObjet.son)), throwsA(isA<PlatformException>()));
      expect(await b.depot.parametre(cleObjetEnAttente), isNull);
    });

    test('une note se compte en caractères affichés : l\'arabe voyellé et les émojis passent comme à l\'écran', () async {
      final c = await collecteAvecEngin(b)..plafondsObjets = plafondsEssai;
      // 20 lettres, chacune avec sa voyelle (fatha) : 40 points de code,
      // 20 caractères à l'écran.
      final voyelle = 'بَ' * 20;
      expect(voyelle.runes.length, 40);
      expect((await c.garderNote(await c.ouvrirPrise(NatureObjet.note), voyelle)).texte, voyelle);
      final emojis = '👍🏽' * 20;
      expect((await c.garderNote(await c.ouvrirPrise(NatureObjet.note), emojis)).texte, emojis);
      await expectLater(c.garderNote(await c.ouvrirPrise(NatureObjet.note), 'بَ' * 21),
          refus(MotifObjetRefuse.noteTropLongue));
    });

    test('la garde refusée après le déplacement du fichier ne laisse aucun fichier', () async {
      final c = await collecteAvecEngin(b);
      // La collecte a été figée ailleurs (un autre écran) : la base refuse
      // la garde, après que le fichier a rejoint le dossier des médias.
      await b.db.update('collectes', {'etat': EtatCollecte.terminee}, where: 'id = ?', whereArgs: [c.collecteId]);
      final prise = await c.ouvrirPrise(NatureObjet.son);
      final f = await fichierAppareil(b, 'son.m4a', 300, 'audio/mp4', duree: const Duration(seconds: 3));
      await expectLater(c.garderFichier(prise, f), refus(MotifObjetRefuse.collecteFigee));
      expect(await File(f.chemin).exists(), isFalse);
      final medias = Directory(b.dossierMedias);
      final restes = await medias.exists() ? medias.listSync().map((e) => p.basename(e.path)) : const <String>[];
      expect(restes.where((n) => n.startsWith(prise.id)), isEmpty, reason: 'ni à l\'origine ni à destination');
    });

    test('le type d\'une vidéo suit son extension ; une extension inconnue est refusée', () async {
      final c = await collecteAvecEngin(b);
      for (final (ext, type) in [('.3gp', 'video/3gpp'), ('.webm', 'video/webm'), ('.MP4', 'video/mp4')]) {
        final o = await c.prendreVideoLibre(
            CaptureVideoSimulee(octets: photoFictive(100), dossier: b.dossier, extension: ext), await c.ouvrirPrise(NatureObjet.video));
        expect(o!.typeMime, type);
        expect(o.chemin, endsWith(extensionObjet(type)!));
      }
      final mkv = CaptureVideoSimulee(octets: photoFictive(100), dossier: b.dossier, extension: '.mkv');
      await expectLater(c.prendreVideoLibre(mkv, await c.ouvrirPrise(NatureObjet.video)), refus(MotifObjetRefuse.fichierIllisible));
      expect(b.dossier.listSync().where((e) => e.path.endsWith('.mkv')), isEmpty, reason: 'le fichier refusé est effacé');
      // Un type qui n'est pas celui de la nature est refusé aussi.
      final f = await fichierAppareil(b, 'faux.m4a', 100, 'audio/mp4');
      await expectLater(c.garderFichier(await c.ouvrirPrise(NatureObjet.video), f), refus(MotifObjetRefuse.fichierIllisible));
      expect(typeMimeVideo('/cache/x.mkv'), isNull);
      expect(extensionObjet('application/octet-stream'), isNull);
    });

    test('le plafond de la collecte est dit avec sa valeur, en français et en arabe', () async {
      final c = await collecteAvecEngin(b)..plafondCollecteOctets = 3 * 1024 * 1024;
      final f = await fichierAppareil(b, 'gros.m4a', 100, 'audio/mp4');
      final grosse = File(f.chemin);
      await grosse.writeAsBytes(List.filled(3 * 1024 * 1024 + 1, 1), flush: true);
      Object? e;
      try {
        await c.garderFichier(await c.ouvrirPrise(NatureObjet.photo),
            FichierCapture(chemin: f.chemin, typeMime: 'image/jpeg'));
      } on ObjetRefuse catch (x) {
        e = x;
      }
      // La photo tient dans son plafond (8 Mo), pas la collecte (3 Mo ici).
      final refuse = e! as ObjetRefuse;
      expect(refuse.motif, MotifObjetRefuse.collecteTropLourde);
      expect(refuse.limite, 3);
      expect(texteObjetRefuse(lookupTextes(const Locale('fr')), refuse), contains('3 Mo'));
      expect(texteObjetRefuse(lookupTextes(const Locale('ar')), refuse), contains('3'));
      expect(texteObjetRefuse(lookupTextes(const Locale('fr')), const ObjetRefuse(MotifObjetRefuse.collecteTropLourde, null, 200)),
          contains('200 Mo'));
    });

    test('la base passée de la version 3 à la 4 garde ses objets, et gagne le tronçon de prise', () async {
      final chemin = p.join(b.dossier.path, 'version3.db');
      final v3 = await databaseFactoryFfi.openDatabase(chemin,
          options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, _) async {
              await db.execute('CREATE TABLE collectes (id TEXT PRIMARY KEY)');
              await db.execute('CREATE TABLE objets_libres (id TEXT PRIMARY KEY, rang_trace INTEGER)');
              await db.insert('objets_libres', {'id': 'objet-F5', 'rang_trace': 4});
            },
          ));
      await v3.close();
      final v4 = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
      expect(await v4.getVersion(), versionSchema);
      expect(await v4.query('objets_libres'), [
        // Et, depuis la version 5, le motif d'un refus de SIIPI, vide.
        {'id': 'objet-F5', 'rang_trace': 4, 'troncon_prise': null, 'refus': null}
      ]);
      await v4.close();
    });
  });

  test('un téléphone en F4 garde ses collectes en passant à F5 : seule la table des objets s\'ajoute', () async {
    final chemin = p.join(b.dossier.path, 'version2.db');
    final v2 = await databaseFactoryFfi.openDatabase(chemin,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE collectes (id TEXT PRIMARY KEY)');
            await db.insert('collectes', {'id': 'collecte-F4'});
          },
        ));
    await v2.close();
    final v3 = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
    expect(await v3.getVersion(), versionSchema);
    expect(await v3.query('collectes'), [
      {'id': 'collecte-F4'}
    ]);
    expect(await v3.query('objets_libres'), isEmpty);
    await v3.close();
  });
}

/// Un appareil photo qui lit, pendant la prise, la marque posée par le
/// contrôleur : elle doit exister avant que l'appareil ne s'ouvre.
class _PhotoQuiRegarde implements CapturePhoto {
  _PhotoQuiRegarde(this.depot, this.octets);
  final Depot depot;
  final List<int> octets;
  String? marquePendantLaPrise;

  @override
  Future<List<int>?> prendre({required int pixelsMax}) async {
    marquePendantLaPrise = await depot.parametre(cleObjetEnAttente);
    return octets;
  }

  @override
  Future<PrisePerdue?> recupererPerdue() async => null;
}

/// Retient le chemin de la vidéo rendue, pour vérifier qu'elle est effacée.
class _PhotoQuiDitOu implements CapturePhoto {
  _PhotoQuiDitOu(this.dedans);
  final CapturePhotoSimulee dedans;
  static String? dernier;

  @override
  Future<List<int>?> prendre({required int pixelsMax}) => dedans.prendre(pixelsMax: pixelsMax);

  @override
  Future<PrisePerdue?> recupererPerdue() async {
    final r = await dedans.recupererPerdue();
    dernier = r?.chemin;
    return r;
  }
}
