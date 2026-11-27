// Les chemins que la relecture de F3 a trouvés sans preuve : une collecte
// rouverte pendant un envoi, un refus puis sa correction, un média dont
// l'empreinte ne correspond pas, une erreur imprévue au milieu de la file,
// le changement de commune, une synchronisation qui rencontre une définition
// refusée ou une liste inattendue, les plafonds des photos, la photo retrouvée
// après qu'Android a tué l'application, et l'heure de Tunis.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';
import 'package:siipi_terrain/synchro/session.dart';

import '../outils/banc.dart';

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter();
  });

  tearDown(() => b.demonter());

  Future<ControleurCollecte> nouvelle() async => ControleurCollecte.nouvelle(
      depot: b.depot,
      versionId: (await b.depot.formulaires()).single.versionId,
      dossierMedias: b.dossierMedias,
      nouvelId: Banc.nouvelId);

  Future<ControleurCollecte> reprendre(String id) => ControleurCollecte.reprendre(
      depot: b.depot, collecteId: id, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);

  Future<ControleurCollecte> terminee(String circuit) async {
    final c = await nouvelle();
    await c.repondre('Nom_de_circuit', circuit);
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    return c;
  }

  String circuitRecu(String id) => (b.serveur.collectes[id]!['reponses'] as Map)['Nom_de_circuit'] as String;

  group('file d\'envoi', () {
    setUp(() => b.connecterEtSynchroniser());

    test('une collecte rouverte pendant l\'envoi d\'une autre n\'est jamais perdue', () async {
      final ids = {(await terminee('A-v1')).collecteId, (await terminee('B-v1')).collecteId};
      String? rouverte;
      b.serveur.pendantReceptionCollecte = (j) async {
        b.serveur.pendantReceptionCollecte = null;
        // L'agent rouvre l'autre collecte et la corrige, sans la terminer.
        rouverte = ids.firstWhere((id) => id != j['id']);
        final c = await reprendre(rouverte!);
        await c.rouvrir();
        await c.repondre('Nom_de_circuit', 'corrigé-v2');
      };
      await b.file.declencher();
      expect(rouverte, isNotNull);
      expect(b.serveur.collectes.containsKey(rouverte), isFalse, reason: 'l\'ancienne version n\'est pas partie');
      final locale = (await b.depot.collecte(rouverte!))!;
      expect(locale.etat, EtatCollecte.brouillon);
      expect(locale.donneesEnvoyeesLe, isNull, reason: 'jamais marquée « données envoyées »');

      // Terminée de nouveau, la version corrigée part.
      final c = await reprendre(rouverte!);
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);
      await b.file.declencher();
      expect(circuitRecu(rouverte!), 'corrigé-v2');
      expect((await b.depot.collecte(rouverte!))!.etat, EtatCollecte.recue);
    });

    test('une collecte rouverte et terminée de nouveau pendant l\'envoi part dans sa version corrigée', () async {
      final ids = {(await terminee('A-v1')).collecteId, (await terminee('B-v1')).collecteId};
      String? corrigee;
      b.serveur.pendantReceptionCollecte = (j) async {
        b.serveur.pendantReceptionCollecte = null;
        corrigee = ids.firstWhere((id) => id != j['id']);
        final c = await reprendre(corrigee!);
        await c.rouvrir();
        await c.repondre('Nom_de_circuit', 'corrigé-v2');
        expect(await c.terminer(), isEmpty);
        expect(await c.envoyer(), isTrue);
      };
      await b.file.declencher();
      expect(circuitRecu(corrigee!), 'corrigé-v2', reason: 'l\'envoi relit la collecte après l\'avoir prise');
      expect(b.serveur.postsCollecte, 2);
    });

    test('une collecte refusée ne repart pas telle quelle ; corrigée, elle repart', () async {
      b.serveur.circuitRefuse = 'REFUS';
      final c = await terminee('REFUS');
      final bilan = await b.file.declencher();
      expect(bilan.refus, hasLength(1));
      expect(b.file.etat.value, EtatFile.refusees);
      var locale = (await b.depot.collecte(c.collecteId))!;
      expect(locale.etat, EtatCollecte.terminee);
      expect(locale.derniereErreur, contains('Circuit inconnu'));
      expect(b.serveur.postsCollecte, 1);

      await b.file.declencher();
      await b.file.declencher();
      expect(b.serveur.postsCollecte, 1, reason: 'aucun renvoi sans correction');
      expect(await b.depot.purger(), 0, reason: 'une collecte refusée ne se purge jamais');

      await c.rouvrir();
      locale = (await b.depot.collecte(c.collecteId))!;
      expect(locale.derniereErreur, isNull);
      expect(locale.tentatives, 0);
      await c.repondre('Nom_de_circuit', 'Circuit TEST-C');
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);
      await b.file.declencher();
      expect(b.serveur.postsCollecte, 2);
      expect(circuitRecu(c.collecteId), 'Circuit TEST-C');
      expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
      expect(b.file.etat.value, EtatFile.aJour);
    });

    test('un média dont l\'empreinte ne correspond pas repart (reprendreMedias), puis l\'accusé', () async {
      final c = await nouvelle();
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.ajouterPhoto('Photo_001', photoFictive(200000));
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);
      final media = (await b.depot.medias(c.collecteId)).single;
      b.serveur.abimerProchainMorceau = true;

      await b.file.declencher();
      final apres = (await b.depot.collecte(c.collecteId))!;
      expect(apres.etat, EtatCollecte.enCoursEnvoi, reason: 'SIIPI a dit le média manquant');
      expect((await b.depot.medias(c.collecteId)).single.etat, EtatMedia.enAttente);
      expect(await b.depot.purger(), 0);

      await b.file.declencher();
      expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
      final recu = b.serveur.medias[media.id]!;
      expect(recu.complet, isTrue);
      expect(recu.declaration['sha256'], media.sha256);
    });

    test('un refus de l\'accusé n\'arrête pas les autres collectes', () async {
      final c1 = await terminee('C1');
      final c2 = await terminee('C2');
      b.serveur.etatsRefuses.add(c1.collecteId);
      final bilan = await b.file.declencher();
      expect(bilan.refus.single, contains(c1.collecteId));
      expect((await b.depot.collecte(c2.collecteId))!.etat, EtatCollecte.recue);
      final l1 = (await b.depot.collecte(c1.collecteId))!;
      expect(l1.etat, EtatCollecte.envoyee);
      expect(l1.derniereErreur, contains('404'));
      expect(b.file.etat.value, isNot(EtatFile.envoi));

      b.serveur.etatsRefuses.clear();
      await b.file.declencher();
      final recue = (await b.depot.collecte(c1.collecteId))!;
      expect(recue.etat, EtatCollecte.recue);
      expect(recue.derniereErreur, isNull);
    });

    test('une réponse 2xx illisible (portail captif) est une erreur de réseau, jamais une file figée', () async {
      final c = await terminee('C3');
      b.serveur.portailCaptif = true;
      final bilan = await b.file.declencher();
      expect(bilan.etat, EtatFile.nouvelEssai);
      expect(b.file.etat.value, EtatFile.nouvelEssai);
      expect(b.serveur.collectes, isEmpty);

      b.serveur.portailCaptif = false;
      await b.file.declencher();
      expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue,
          reason: 'la collecte prise par l\'envoi interrompu repart');
    });
  });

  group('changement de commune', () {
    test('refusé tant qu\'une collecte de l\'autre commune est sur le téléphone, brouillon compris', () async {
      await b.connecterEtSynchroniser();
      final c = await nouvelle();
      await c.repondre('Nom_de_circuit', 'brouillon de la commune A');
      await b.session.deconnecter();
      b.serveur.communeId = 'commune-autre';
      await expectLater(
          b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test'),
          throwsA(isA<ConnexionRefusee>()
              .having((e) => e.motif, 'motif', MotifRefusConnexion.collectesAutreCommune)
              .having((e) => e.nombre, 'nombre', 1)));
      expect(await b.depot.collecte(c.collecteId), isNotNull);
    });

    test('accepté sans collecte : listes, formulaires et synchronisation de l\'ancienne sont oubliés', () async {
      await b.connecterEtSynchroniser();
      expect(await b.db.query('listes'), isNotEmpty);
      b.serveur.communeId = 'commune-autre';
      await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
      expect(await b.db.query('listes'), isEmpty);
      expect(await b.db.query('formulaires'), isEmpty);
      expect(await b.session.derniereSynchro(), isNull);
      expect(await b.session.peutCommencerCollecte(), isFalse);
      await b.synchro.synchroniser();
      expect((await b.depot.sourceListes()).commune()['id'], 'commune-autre');
    });
  });

  group('synchronisation descendante', () {
    test('une définition refusée n\'arrête pas la synchronisation, qui avance', () async {
      b.serveur.definitionRefusee = true;
      await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
      final bilan = await b.synchro.synchroniser();
      expect(bilan.refus.single, contains('403'));
      expect(await b.session.derniereSynchro(), isNotNull);
      expect(bilan.listesTelechargees, 1, reason: 'les listes ont été mises à jour malgré le refus');
    });

    test('une liste inattendue n\'est pas gardée ; une liste retirée quitte le téléphone', () async {
      b.serveur.listes['siipi_personnel'] = [
        {'name': 'p-1', 'label': 'Nom Fictif'},
      ];
      await b.connecterEtSynchroniser();
      final noms = {for (final l in await b.db.query('listes')) l['nom']};
      expect(noms, {'siipi_engins'});
      expect(b.serveur.requetesListe, 1, reason: 'siipi_personnel n\'est même pas demandée');
      expect(jsonEncode(await b.db.query('listes')), isNot(contains('Nom Fictif')));

      b.serveur.listes.remove('siipi_engins');
      await b.synchro.synchroniser();
      expect(await b.db.query('listes'), isEmpty);
      expect((await b.depot.sourceListes()).lignes('siipi_engins'), isNull);
    });
  });

  group('photos', () {
    setUp(() => b.connecterEtSynchroniser());

    Future<ControleurCollecte> avecPhoto() async {
      final c = await nouvelle();
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      return c;
    }

    test('au-delà des plafonds, la photo est refusée et rien n\'est gardé', () async {
      final c = await avecPhoto();
      c.plafondPhotoOctets = 1000;
      await expectLater(c.ajouterPhoto('Photo_001', photoFictive(2000)),
          throwsA(isA<CollecteInterdite>().having((e) => e.motif, 'motif', MotifInterdiction.photoTropLourde)));
      c.plafondPhotoOctets = 10000;
      c.plafondCollecteOctets = 2500;
      await expectLater(c.ajouterPhoto('Photo_001', photoFictive(3000)),
          throwsA(isA<CollecteInterdite>().having((e) => e.motif, 'motif', MotifInterdiction.collecteTropLourde)));
      expect(await b.depot.medias(c.collecteId), isEmpty);
      expect(c.moteur.valeur('Photo_001'), '');

      // La photo remplacée ne compte pas dans le total.
      c.plafondCollecteOctets = 3500;
      await c.ajouterPhoto('Photo_001', photoFictive(3000));
      await c.ajouterPhoto('Photo_001', photoFictive(3200, graine: 3));
      expect(c.moteur.valeur('Photo_001'), isNotEmpty);
    });

    test('une photo retrouvée après qu\'Android a tué l\'application rejoint sa question', () async {
      final c = await avecPhoto();
      // L'appareil photo est ouvert : la marque est posée, puis l'application
      // meurt avant le retour (rien après `prendre` ne s'exécute).
      await b.depot.poserParametre(
          clePhotoEnAttente, jsonEncode({'collecte': c.collecteId, 'question': 'Photo_001', 'index': null}));
      final appareil = CapturePhotoSimulee(null, perdue: photoFictive(2500));
      final ok = await ControleurCollecte.recupererPrisesPerdues(
          depot: b.depot, photo: appareil, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      expect(ok.photoQuestion, isTrue);
      expect(await b.depot.parametre(clePhotoEnAttente), isNull);
      final reprise = await reprendre(c.collecteId);
      final media = (await b.depot.medias(c.collecteId)).single;
      expect(media.taille, 2500);
      expect(reprise.moteur.valeur('Photo_001'), media.nomFichier);
    });

    test('une photo retrouvée pour une collecte qui n\'est plus un brouillon n\'est pas rattachée', () async {
      final c = await avecPhoto();
      expect(await c.terminer(), isEmpty);
      expect(await c.envoyer(), isTrue);
      await b.depot.poserParametre(
          clePhotoEnAttente, jsonEncode({'collecte': c.collecteId, 'question': 'Photo_001', 'index': null}));
      final ok = await ControleurCollecte.recupererPrisesPerdues(
          depot: b.depot,
          photo: CapturePhotoSimulee(null, perdue: photoFictive(2500)),
          dossierMedias: b.dossierMedias,
          nouvelId: Banc.nouvelId);
      expect(ok.photoQuestion, isFalse);
      expect(await b.depot.medias(c.collecteId), isEmpty);
      expect(await b.depot.parametre(clePhotoEnAttente), isNull);
    });

    test('la prise ordinaire pose puis retire la marque', () async {
      final c = await avecPhoto();
      await c.prendrePhoto(CapturePhotoSimulee(photoFictive(1500)), 'Photo_001');
      expect(await b.depot.parametre(clePhotoEnAttente), isNull);
      expect((await b.depot.medias(c.collecteId)).single.taille, 1500);
    });
  });

  group('heure de Tunis', () {
    test('un instant s\'écrit à l\'heure de Tunis, et une heure de Tunis donne son instant', () {
      expect(instantTunis(DateTime.utc(2026, 11, 19, 23, 30)), '2026-11-20T00:30:00.000+01:00');
      expect(instantDepuisHeureTunis(2026, 11, 20, 0, 30), DateTime.utc(2026, 11, 19, 23, 30));
      final champs = champsTunis(DateTime.utc(2026, 11, 19, 23, 30));
      expect([champs.day, champs.hour], [20, 0]);
      expect(DateTime.parse(instantTunis(DateTime.utc(2026, 3, 1, 12))).toUtc(), DateTime.utc(2026, 3, 1, 12));
    });
  });
}
