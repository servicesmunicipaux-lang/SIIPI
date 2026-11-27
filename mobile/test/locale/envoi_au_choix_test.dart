// L'envoi au choix de l'agent (application 0.6.0, demande validée le
// 26/11/2026) : « Terminer » garde la collecte sur le téléphone, prête ; elle
// ne part que si l'agent choisit « Envoyer » ; une collecte prête se modifie,
// trace et photos comprises ; une collecte partie ne se modifie plus ; et
// l'accueil rappelle celles qui attendent depuis plus de 7 jours, sans rien
// envoyer. Contre la base locale réelle (SQLite sur le poste) et le faux
// serveur. On commence par ce qui ne part pas.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/donnees/depot_objets.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/objets/objet_libre.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';
import 'package:siipi_terrain/synchro/session.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../outils/banc.dart';
import '../trace/enregistreur_test.dart' show collecteAvecEngin, positionRecente, rouler;

void main() {
  late Banc b;
  late HorlogeFixe h;

  setUp(() async {
    h = HorlogeFixe(DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch));
    b = await Banc.monter(horloge: h);
    await b.connecterEtSynchroniser();
  });

  tearDown(() => b.demonter());

  Future<ControleurCollecte> nouvelle() async => ControleurCollecte.nouvelle(
      depot: b.depot,
      versionId: (await b.depot.formulaires()).single.versionId,
      dossierMedias: b.dossierMedias,
      nouvelId: Banc.nouvelId);

  Future<ControleurCollecte> prete(String circuit) async {
    final c = await nouvelle();
    await c.repondre('Nom_de_circuit', circuit);
    expect(await c.terminer(), isEmpty);
    return c;
  }

  Future<String> etat(String id) async => (await b.depot.collecte(id))!.etat;

  String circuitRecu(String id) => (b.serveur.collectes[id]!['reponses'] as Map)['Nom_de_circuit'] as String;

  group('rien ne part tout seul', () {
    test('après « Terminer », la collecte est prête, et ni la file, ni le réseau, ni le temps ne l\'envoient', () async {
      final c = await prete('Circuit TEST-P');
      expect(c.etat, EtatCollecte.prete);
      final locale = (await b.depot.collecte(c.collecteId))!;
      expect(locale.etat, EtatCollecte.prete);
      expect(locale.envoi, isNotNull, reason: 'l\'envoi est figé à la fin, prêt à partir');
      expect(locale.termineeLe, isNotNull);

      // La file tourne comme sur le téléphone : passages, retours du réseau.
      b.file.demarrer();
      await b.file.declencher();
      b.reseau.poser(EtatReseau.horsLigne);
      b.reseau.poser(const EtatReseau(connecte: true, wifi: true));
      await b.file.declencher();
      await b.file.declencher();
      expect(b.serveur.collectes, isEmpty);
      expect(b.serveur.postsCollecte, 0);
      expect(await etat(c.collecteId), EtatCollecte.prete);
      expect(b.file.etat.value, EtatFile.aJour, reason: 'la file est vide : une collecte prête n\'y entre pas');

      // Huit jours plus tard, toujours rien : un rappel n'est pas un envoi.
      h.avancer(const Duration(days: 8));
      await b.file.declencher();
      expect(b.serveur.collectes, isEmpty);
      expect(await etat(c.collecteId), EtatCollecte.prete);
      expect(await b.depot.purger(), 0, reason: 'une collecte prête ne se purge jamais');
    });

    test('une collecte prête appartient à sa commune : elle retient la déconnexion et le changement de commune',
        () async {
      await prete('Circuit TEST-P');
      await expectLater(
          b.session.deconnecter(),
          throwsA(isA<ConnexionRefusee>()
              .having((e) => e.motif, 'motif', MotifRefusConnexion.envoisEnAttente)
              .having((e) => e.nombre, 'nombre', 1)));
      expect(await b.session.ouverte(), isTrue);
      expect(etatsDeLaCommune, contains(EtatCollecte.prete));
    });

    test('« Envoyer » ne prend qu\'une collecte prête ; un brouillon ne s\'envoie pas', () async {
      final brouillon = await nouvelle();
      expect(await b.depot.demanderEnvoi(brouillon.collecteId), isFalse);
      expect(await brouillon.envoyer(), isFalse);
      expect(await etat(brouillon.collecteId), EtatCollecte.brouillon);
      await b.file.declencher();
      expect(b.serveur.collectes, isEmpty);
    });

    test('la base admet l\'état « prete » et refuse toujours un état inconnu', () async {
      final c = await nouvelle();
      await b.db.update('collectes', {'etat': EtatCollecte.prete}, where: 'id = ?', whereArgs: [c.collecteId]);
      await expectLater(
          b.db.update('collectes', {'etat': 'pret'}, where: 'id = ?', whereArgs: [c.collecteId]), throwsA(anything));
    });
  });

  group('envoyer', () {
    test('« Envoyer » met la collecte dans la file, qui la pousse jusqu\'à l\'accusé', () async {
      final c = await prete('Circuit TEST-E');
      expect(await c.envoyer(), isTrue);
      expect(c.etat, EtatCollecte.terminee);
      expect(await c.envoyer(), isFalse, reason: 'déjà demandée');
      await b.file.declencher();
      expect(await etat(c.collecteId), EtatCollecte.recue);
      expect(circuitRecu(c.collecteId), 'Circuit TEST-E');
      expect(b.serveur.postsCollecte, 1);
    });

    test('envoyer une seule collecte laisse les autres prêtes ; « Envoyer tout » les prend toutes', () async {
      final a = await prete('Circuit A');
      final bb = await prete('Circuit B');
      final cc = await prete('Circuit C');
      final brouillon = await nouvelle();

      expect(await b.depot.demanderEnvoi(a.collecteId), isTrue);
      await b.file.declencher();
      expect(b.serveur.collectes.keys, [a.collecteId]);
      expect(await etat(bb.collecteId), EtatCollecte.prete);
      expect(await etat(cc.collecteId), EtatCollecte.prete);

      expect(await b.depot.demanderEnvoiDeTout(), 2);
      expect(await b.depot.demanderEnvoiDeTout(), 0, reason: 'plus rien de prêt');
      await b.file.declencher();
      expect(b.serveur.collectes.keys.toSet(), {a.collecteId, bb.collecteId, cc.collecteId});
      for (final id in [a.collecteId, bb.collecteId, cc.collecteId]) {
        expect(await etat(id), EtatCollecte.recue);
      }
      expect(await etat(brouillon.collecteId), EtatCollecte.brouillon, reason: 'un brouillon n\'est jamais pris');
      expect(b.serveur.postsCollecte, 3);
    });
  });

  group('modifier', () {
    test('une collecte prête se modifie, trace et photos comprises, puis part dans sa version corrigée', () async {
      final c = await collecteAvecEngin(b);
      await c.demarrerTrace();
      await rouler(b, c.trace!, 3);
      final photo = (await c.prendrePhotoLibre(
          CapturePhotoSimulee(photoFictive(6000, graine: 5)), await c.ouvrirPrise(NatureObjet.photo, position: positionRecente(36.8, 10.18))))!;
      await c.repondre('gouvernorat', '11');
      await c.repondre('commune', '1111');
      await c.repondre('Nom_de_circuit', 'Circuit v1');
      await c.repondre('Type_de_circuit', 'porte___porte');
      expect(await c.terminer(), isEmpty);
      final points = (await b.depot.pointsTrace(c.collecteId)).length;
      expect(points, greaterThan(0));

      // « Modifier » sur l'accueil : la collecte redevient brouillon et
      // s'ouvre ; rien n'est perdu.
      await b.depot.rouvrirCollecte(c.collecteId);
      final rouverte = (await b.depot.collecte(c.collecteId))!;
      expect(rouverte.etat, EtatCollecte.brouillon);
      expect(rouverte.envoi, isNull, reason: 'l\'envoi figé ne vaut plus : il sera refait à la fin');
      final c2 = await ControleurCollecte.reprendre(
          depot: b.depot, collecteId: c.collecteId, dossierMedias: b.dossierMedias, nouvelId: Banc.nouvelId);
      await c2.brancherTrace(b.traces);
      expect(c2.modifiable, isTrue);
      expect(c2.moteur.valeur('Nom_de_circuit'), 'Circuit v1');
      expect((await b.depot.pointsTrace(c.collecteId)).length, points, reason: 'la trace est gardée');
      final objets = await b.depot.objetsLibres(c.collecteId);
      expect(objets.map((o) => o.id), [photo.id], reason: 'la photo est gardée');
      expect(File(objets.single.chemin!).existsSync(), isTrue);

      await c2.repondre('Nom_de_circuit', 'Circuit v2');
      expect(await c2.terminer(), isEmpty);
      expect(c2.etat, EtatCollecte.prete);
      await b.file.declencher();
      expect(b.serveur.collectes, isEmpty, reason: 'corrigée, elle est prête de nouveau, pas envoyée');

      expect(await c2.envoyer(), isTrue);
      await b.file.declencher();
      expect(await etat(c.collecteId), EtatCollecte.recue);
      expect(circuitRecu(c.collecteId), 'Circuit v2');
      expect(b.serveur.postsCollecte, 1, reason: 'seule la version corrigée est partie');
      final recue = b.serveur.collectes[c.collecteId]!;
      expect(((recue['trace'] as Map)['points'] as List), hasLength(points));
      expect((recue['objets_libres'] as List).single['id'], photo.id);
      expect(b.serveur.medias[photo.id]!.complet, isTrue);
    });

    test('une collecte en cours d\'envoi ne se modifie plus ; partie ou reçue non plus', () async {
      final c = await prete('Circuit TEST-M');
      expect(await c.envoyer(), isTrue);
      Object? pendant;
      b.serveur.pendantReceptionCollecte = (_) async {
        b.serveur.pendantReceptionCollecte = null;
        expect(await etat(c.collecteId), EtatCollecte.enCoursEnvoi);
        try {
          await b.depot.rouvrirCollecte(c.collecteId);
        } on Object catch (e) {
          pendant = e;
        }
      };
      await b.file.declencher();
      expect(pendant, isA<CollecteInterdite>().having((e) => e.motif, 'motif', MotifInterdiction.dejaPartie));
      expect(await etat(c.collecteId), EtatCollecte.recue);
      await expectLater(c.rouvrir(), throwsA(isA<CollecteInterdite>()));
      await expectLater(b.depot.rouvrirCollecte(c.collecteId), throwsA(isA<CollecteInterdite>()));
      await expectLater(b.depot.enregistrerReponses(c.collecteId, c.moteur.reponses), throwsA(isA<CollecteInterdite>()));
      expect(circuitRecu(c.collecteId), 'Circuit TEST-M');
    });

    test('des données parties dont l\'accusé manque ne se rouvrent pas non plus', () async {
      final c = await prete('Circuit TEST-N');
      expect(await c.envoyer(), isTrue);
      b.serveur.perdreReponseCollecte = true;
      await b.file.declencher();
      // L'accusé perdu : le téléphone ne sait pas si SIIPI l'a ; elle se
      // reprend telle quelle, jamais modifiée.
      expect(await etat(c.collecteId), EtatCollecte.enCoursEnvoi);
      await expectLater(b.depot.rouvrirCollecte(c.collecteId), throwsA(isA<CollecteInterdite>()));
    });

    test('une collecte refusée par SIIPI se rouvre, se corrige, et ne repart que si l\'agent l\'envoie', () async {
      b.serveur.circuitRefuse = 'REFUS';
      final c = await prete('REFUS');
      expect(await c.envoyer(), isTrue);
      await b.file.declencher();
      expect(await etat(c.collecteId), EtatCollecte.terminee);
      expect(b.file.etat.value, EtatFile.refusees);

      await c.rouvrir();
      await c.repondre('Nom_de_circuit', 'Circuit corrigé');
      expect(await c.terminer(), isEmpty);
      await b.file.declencher();
      expect(b.serveur.postsCollecte, 1, reason: 'corrigée, elle attend le choix de l\'agent');
      expect(await c.envoyer(), isTrue);
      await b.file.declencher();
      expect(circuitRecu(c.collecteId), 'Circuit corrigé');
      expect(await etat(c.collecteId), EtatCollecte.recue);
    });
  });

  group('rappel', () {
    test('l\'accueil compte les collectes prêtes depuis plus de 7 jours ; rien ne part', () async {
      final ancienne = await prete('Circuit ancien');
      h.avancer(const Duration(days: 3));
      final recente = await prete('Circuit récent');
      expect(await b.depot.pretesEnAttente(depuisPlusDe: saisieHorsReseau), 0);

      h.avancer(const Duration(days: 4, minutes: 1));
      expect(await b.depot.pretesEnAttente(depuisPlusDe: saisieHorsReseau), 1, reason: 'la plus ancienne seulement');
      h.avancer(const Duration(days: 3));
      expect(await b.depot.pretesEnAttente(depuisPlusDe: saisieHorsReseau), 2);
      expect(await etat(ancienne.collecteId), EtatCollecte.prete);
      expect(await etat(recente.collecteId), EtatCollecte.prete);
      expect(b.serveur.collectes, isEmpty);

      // Envoyée, une collecte sort du rappel.
      await b.depot.demanderEnvoi(ancienne.collecteId);
      expect(await b.depot.pretesEnAttente(depuisPlusDe: saisieHorsReseau), 1);
    });
  });

  group('base locale', () {
    test('un téléphone en version 5 garde ses collectes : une « terminee » d\'avant part toujours, « prete » est admis',
        () async {
      final chemin = p.join(b.dossier.path, 'version5.db');
      // La base telle que la créait la version 5 : la table des collectes avec
      // son ancienne contrainte, et des lignes qui la nomment.
      final neuve = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
      await neuve.close();
      final v5 = await databaseFactoryFfi.openDatabase(chemin);
      await v5.execute('DROP TABLE collectes');
      await v5.execute('''
        CREATE TABLE collectes (
          id                 TEXT PRIMARY KEY,
          version_id         TEXT NOT NULL REFERENCES formulaires(version_id),
          etat               TEXT NOT NULL CHECK (etat IN ('brouillon','terminee','en_cours_envoi','envoyee','recue')),
          reponses           TEXT NOT NULL,
          envoi              TEXT,
          question_courante  TEXT,
          cree_le            TEXT NOT NULL,
          modifie_le         TEXT NOT NULL,
          terminee_le        TEXT,
          donnees_envoyees_le TEXT,
          envoyee_le         TEXT,
          recue_le           TEXT,
          tentatives         INTEGER NOT NULL DEFAULT 0,
          derniere_erreur    TEXT
        )''');
      await v5.execute('CREATE INDEX collectes_etat ON collectes(etat)');
      await v5.insert('formulaires', {
        'version_id': 'v-1', 'formulaire_id': 'f-1', 'code': 'TEST', 'numero': 1,
        'definition': '{}', 'telecharge_le': '2026-11-20T08:00:00.000+01:00',
      });
      final reponses = jsonEncode({'racine': <String, Object?>{}});
      for (final (id, e) in [('c-terminee', 'terminee'), ('c-brouillon', 'brouillon'), ('c-recue', 'recue')]) {
        await v5.insert('collectes', {
          'id': id, 'version_id': 'v-1', 'etat': e, 'reponses': reponses, 'envoi': e == 'brouillon' ? null : '{"id":"$id"}',
          'cree_le': '2026-11-20T08:00:00.000+01:00', 'modifie_le': '2026-11-20T09:00:00.000+01:00',
          'terminee_le': e == 'brouillon' ? null : '2026-11-20T09:00:00.000+01:00', 'tentatives': 2,
        });
      }
      await v5.insert('medias', {
        'id': 'm-1', 'collecte_id': 'c-terminee', 'question': 'Photo_001', 'nature': 'photo', 'type_mime': 'image/jpeg',
        'chemin': '/inexistant/m-1.jpg', 'taille': 10, 'sha256': 'x', 'etat': 'en_attente',
        'cree_le': '2026-11-20T08:30:00.000+01:00', 'horodatage': '2026-11-20T08:30:00.000+01:00',
      });
      await v5.insert('traces', {
        'collecte_id': 'c-terminee', 'etat': 'arretee', 'reglage': '{}', 'commencee_le': '2026-11-20T08:00:00.000+01:00',
      });
      await v5.setVersion(5);
      final avant = await v5.query('collectes', orderBy: 'id');
      await v5.close();

      final db = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
      expect(await db.getVersion(), versionSchema);
      expect(await db.query('collectes', orderBy: 'id'), avant, reason: 'chaque ligne gardée telle quelle, état compris');
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty, reason: 'médias et traces gardent leur collecte');
      expect(await db.query('medias'), hasLength(1));
      expect(await db.query('traces'), hasLength(1));
      final index = await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'collectes'");
      expect(index.map((l) => l['name']), contains('collectes_etat'));
      final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE name = 'collectes_avant_6'");
      expect(tables, isEmpty, reason: 'la copie de travail ne reste pas');

      final depot = Depot(db);
      // Terminée sous l'ancienne règle (terminer valait envoyer) : elle reste
      // dans la file, l'agent n'a rien à refaire.
      expect((await depot.collectes(etats: EtatCollecte.aEnvoyer)).map((c) => c.id), ['c-terminee']);
      // La nouvelle contrainte admet « prete », refuse toujours l'inconnu, et
      // les clés étrangères tiennent toujours.
      await db.update('collectes', {'etat': EtatCollecte.prete}, where: 'id = ?', whereArgs: ['c-brouillon']);
      await expectLater(db.update('collectes', {'etat': 'validee'}, where: 'id = ?', whereArgs: ['c-recue']), throwsA(anything));
      await expectLater(
          db.insert('medias', {
            'id': 'm-orphelin', 'collecte_id': 'aucune', 'question': 'q', 'nature': 'photo', 'type_mime': 'image/jpeg',
            'chemin': '/x', 'taille': 1, 'sha256': 'x', 'etat': 'en_attente', 'cree_le': 'x', 'horodatage': 'x',
          }),
          throwsA(anything));
      await db.close();

      // Rouverte une seconde fois, la base ne change plus.
      final encore = await ouvrirBaseLocale(databaseFactoryFfi, chemin);
      expect(await encore.query('collectes'), hasLength(3));
      await encore.close();
    });
  });
}
