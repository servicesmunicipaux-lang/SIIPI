// Base locale, reprise d'une collecte, purge, synchronisation descendante et
// session hors réseau.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/reseau/client_terrain.dart';
import 'package:siipi_terrain/synchro/session.dart';

import '../outils/banc.dart';
import '../outils/faux_serveur.dart';

void main() {
  late Banc b;
  late HorlogeFixe h;

  setUp(() async {
    // Au milliseconde près : c'est la précision des instants écrits en base.
    h = HorlogeFixe(DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch));
    b = await Banc.monter(horloge: h);
  });

  tearDown(() => b.demonter());

  group('connexion', () {
    test('refuse de mauvais identifiants, sans rien garder', () async {
      await expectLater(b.session.connecter('agent.test@exemple.invalid', 'faux'),
          throwsA(isA<ErreurAuthentification>()));
      expect(await b.session.ouverte(), isFalse);
      expect(await b.session.jetonValide(), isNull);
    });

    test('ne garde ni le nom ni l\'adresse de l\'agent', () async {
      await b.connecterEtSynchroniser();
      final tout = await b.db.query('parametres');
      final texte = tout.map((l) => '${l['cle']}=${l['valeur']}').join('\n');
      expect(texte.contains('Nom Fictif'), isFalse);
      expect(texte.contains('agent.test'), isFalse);
      expect(texte, contains('commune_id=commune-test'));
    });

    test('l\'échéance du jeton se lit dans sa charge', () {
      final j = jetonFictif(const Duration(hours: 8));
      final e = echeanceJeton(j)!;
      expect(e.difference(DateTime.now().toUtc()).inMinutes, closeTo(480, 2));
      expect(echeanceJeton('pas-un-jeton'), isNull);
      expect(echeanceJeton('a.b.c'), isNull);
    });

    test('un jeton qui expire dans moins d\'une minute ne sert plus', () async {
      b.serveur.validiteJeton = const Duration(seconds: 30);
      await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
      expect(await b.session.jetonValide(), isNull);
    });
  });

  group('client HTTP', () {
    test('un refus porte le message de SIIPI, une coupure est une erreur de réseau', () async {
      await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
      final jeton = (await b.session.jetonValide())!;
      await expectLater(
          b.client.etatCollecte(jeton, 'inconnue'),
          throwsA(isA<ErreurRefus>()
              .having((e) => e.statut, 'statut', 404)
              .having((e) => e.message, 'message', 'Collecte introuvable.')));
      final injoignable = ClientTerrainHttp('http://127.0.0.1:1', delai: const Duration(seconds: 2));
      await expectLater(injoignable.formulaires(jeton), throwsA(isA<ErreurReseau>()));
    });
  });

  group('hors réseau', () {
    test('sept jours de saisie après la dernière synchronisation, pas un de plus', () async {
      expect(await b.session.peutCommencerCollecte(), isFalse, reason: 'jamais synchronisé');
      await b.connecterEtSynchroniser();
      expect(await b.session.peutCommencerCollecte(), isTrue);
      h.avancer(const Duration(days: 7));
      expect(await b.session.peutCommencerCollecte(), isTrue);
      h.avancer(const Duration(minutes: 1));
      expect(await b.session.peutCommencerCollecte(), isFalse);
    });

    test('la déconnexion est refusée tant qu\'une collecte attend son envoi', () async {
      await b.connecterEtSynchroniser();
      final c = await ControleurCollecte.nouvelle(
          depot: b.depot,
          versionId: (await b.depot.formulaires()).single.versionId,
          dossierMedias: b.dossierMedias,
          nouvelId: Banc.nouvelId);
      await c.repondre('Nom_de_circuit', 'TEST');
      expect(await c.terminer(), isEmpty);
      await expectLater(b.session.deconnecter(), throwsA(isA<ConnexionRefusee>()));
      expect(await b.session.ouverte(), isTrue);
    });
  });

  group('synchronisation descendante', () {
    test('ne retélécharge que ce qui a changé', () async {
      await b.connecterEtSynchroniser();
      expect(b.serveur.requetesDefinition, 1);
      expect(b.serveur.requetesListe, 1);
      final bilan = await b.synchro.synchroniser();
      expect(bilan.formulairesInchanges, 1);
      expect(bilan.listesInchangees, 1);
      expect(b.serveur.requetesDefinition, 1);
      expect(b.serveur.requetesListe, 1);

      b.serveur.versionsListes['siipi_engins'] = 'v2';
      b.serveur.listes['siipi_engins'] = [enginsFictifs.first];
      final bilan2 = await b.synchro.synchroniser();
      expect(bilan2.listesTelechargees, 1);
      expect(b.serveur.requetesListe, 2);
      expect((await b.depot.sourceListes()).lignes('siipi_engins'), hasLength(1));
      expect((await b.depot.sourceListes()).commune(), {'id': 'commune-test', 'code_municipalite': '1111'});
    });

    test('une définition gardée avant la 0.7.0 (sans engin_decrit) se retélécharge une fois, en place', () async {
      await b.connecterEtSynchroniser();
      final versionId = (await b.depot.formulaires()).single.versionId;
      // La définition telle qu'une application 0.6.x l'a gardée : sans le champ.
      final ancienne = jsonDecode((await b.db.query('formulaires')).single['definition'] as String)
          as Map<String, dynamic>
        ..remove('engin_decrit');
      await b.db.update('formulaires', {'definition': jsonEncode(ancienne)},
          where: 'version_id = ?', whereArgs: [versionId]);
      expect((await b.depot.definition(versionId)).enginDecrit, isNull);
      // Une collecte commencée sous cette version tient à sa ligne.
      await ControleurCollecte.nouvelle(
          depot: b.depot, versionId: versionId, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);

      final bilan = await b.synchro.synchroniser();
      expect(bilan.formulairesTelecharges, 1);
      expect(b.serveur.requetesDefinition, 2);
      expect((await b.depot.definition(versionId)).enginDecrit, isNotNull);
      expect(await b.db.query('collectes'), hasLength(1));

      final bilan2 = await b.synchro.synchroniser();
      expect(bilan2.formulairesInchanges, 1);
      expect(b.serveur.requetesDefinition, 2);
    });

    test('un format de définition inconnu est refusé, jamais gardé', () async {
      b.serveur.definition['format'] = 'siipi-formulaire/2';
      await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
      final bilan = await b.synchro.synchroniser();
      expect(bilan.refus.single, contains('siipi-formulaire/2'));
      expect(await b.depot.formulaires(), isEmpty);
    });

    test('sans jeton valide, la synchronisation demande la reconnexion', () async {
      await expectLater(b.synchro.synchroniser(), throwsA(isA<ErreurAuthentification>()));
    });
  });

  group('collecte et base locale', () {
    setUp(() => b.connecterEtSynchroniser());

    Future<ControleurCollecte> nouvelle() async => ControleurCollecte.nouvelle(
        depot: b.depot,
        versionId: (await b.depot.formulaires()).single.versionId,
        dossierMedias: b.dossierMedias,
        nouvelId: Banc.nouvelId);

    test('chaque saisie est écrite tout de suite ; une collecte interrompue se reprend là', () async {
      final c = await nouvelle();
      await c.repondre('gouvernorat', '11');
      await c.repondre('Nom_de_circuit', 'Circuit TEST-B');
      final i = await c.ajouterInstance('group_yr3lt49');
      await c.repondre('Point', 'parc', index: i);
      // L'application est tuée ici : rien n'est gardé en mémoire.
      final reprise = await ControleurCollecte.reprendre(
          depot: b.depot, collecteId: c.collecteId, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      expect(reprise.etat, EtatCollecte.brouillon);
      expect(reprise.questionCourante, 'Point');
      expect(reprise.moteur.valeur('Nom_de_circuit'), 'Circuit TEST-B');
      expect(reprise.moteur.valeur('nom_gouvernorat'), 'Tunis');
      expect(reprise.moteur.instances('group_yr3lt49').single.id, c.moteur.instances('group_yr3lt49').single.id);
      expect(reprise.moteur.valeur('Point', index: 0), 'parc');
      expect(reprise.moteur.valeur('start'), c.moteur.valeur('start'));
    });

    test('une collecte incomplète ne se termine pas', () async {
      final c = await nouvelle();
      final i = await c.ajouterInstance('group_yr3lt49');
      await c.repondre('Point', 'conteneur', index: i);
      final anomalies = await c.terminer();
      expect(anomalies.map((a) => a.question), contains('Type'));
      expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.brouillon);
    });

    test('une photo reprise ne laisse pas l\'ancienne partir', () async {
      final c = await nouvelle();
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.ajouterPhoto('Photo_001', photoFictive(2000));
      final premiere = (await b.depot.medias(c.collecteId)).single;
      await c.ajouterPhoto('Photo_001', photoFictive(3000, graine: 9));
      expect(await b.depot.medias(c.collecteId), hasLength(2));
      expect(await c.terminer(), isEmpty);
      final restants = await b.depot.medias(c.collecteId);
      expect(restants, hasLength(1));
      expect(restants.single.taille, 3000);
      expect(File(premiere.chemin).existsSync(), isFalse);
      expect(File(restants.single.chemin).existsSync(), isTrue);
    });

    test('une photo ne s\'attache qu\'à une question image non neutralisée', () async {
      final c = await nouvelle();
      await expectLater(c.ajouterPhoto('Photo_002', [1, 2, 3]), throwsA(isA<CollecteInterdite>()));
      await expectLater(c.ajouterPhoto('Nom_de_circuit', [1, 2, 3]), throwsA(isA<CollecteInterdite>()));
    });

    test('rien ne se purge avant l\'accusé, ni avant sept jours après lui', () async {
      final c = await nouvelle();
      await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      await c.ajouterPhoto('Photo_001', photoFictive(5000));
      expect(await c.terminer(), isEmpty);
      final chemin = (await b.depot.medias(c.collecteId)).single.chemin;

      expect(await b.depot.purger(), 0, reason: 'terminée, jamais envoyée');

      expect(await c.envoyer(), isTrue);
      await b.file.declencher();
      expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
      h.avancer(const Duration(days: 6, hours: 23));
      expect(await b.depot.purger(), 0);
      expect(File(chemin).existsSync(), isTrue);
      h.avancer(const Duration(hours: 2));
      expect(await b.depot.purger(), 1);
      expect(await b.depot.collecte(c.collecteId), isNull);
      expect(File(chemin).existsSync(), isFalse);
    });

    test('un brouillon, une collecte terminée ou envoyée ne se purgent jamais', () async {
      final brouillon = await nouvelle();
      final terminee = await nouvelle();
      expect(await terminee.terminer(), isEmpty);
      h.avancer(const Duration(days: 365));
      expect(await b.depot.purger(), 0);
      expect(await b.depot.collecte(brouillon.collecteId), isNotNull);
      expect(await b.depot.collecte(terminee.collecteId), isNotNull);
    });

    test('la base refuse un état inconnu', () async {
      final c = await nouvelle();
      await expectLater(
          b.db.update('collectes', {'etat': 'validee'}, where: 'id = ?', whereArgs: [c.collecteId]),
          throwsA(anything));
    });
  });
}
