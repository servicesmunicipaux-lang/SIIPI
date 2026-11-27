// Le critère de sortie de F3 (SPEC_F § F3), éprouvé contre un faux serveur :
// « Téléphone en mode avion : l'agent remplit le formulaire de référence
// (hors trajet), avec une photo. Réseau rétabli : la collecte et la photo
// arrivent dans la zone de dépôt sans aucune action. »
//
// Depuis l'application 0.6.0, l'envoi est au choix de l'agent : « Terminer »
// garde la collecte prête sur le téléphone, et seul « Envoyer » la met dans
// la file. Une fois envoyée — même en mode avion —, plus aucune action
// n'est demandée : elle arrive au retour du réseau.
//
// Ce qui reste à éprouver sur un vrai téléphone est écrit dans
// mobile/README.md (§ « À essayer sur un téléphone »).
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';

import '../outils/banc.dart';

/// Remplit le formulaire de référence comme un agent, sans trajet : bloc
/// commune, circuit, engin saisi sur le terrain avec sa photo, un point.
Future<ControleurCollecte> remplirReference(Banc b, {required List<int> photo}) async {
  final versions = await b.depot.formulaires();
  final c = await ControleurCollecte.nouvelle(
    depot: b.depot,
    versionId: versions.single.versionId,
    dossierMedias: b.dossierMedias,
    nouvelId: Banc.nouvelId,
  );
  await c.repondre('gouvernorat', '11');
  await c.repondre('commune', '1111');
  await c.repondre('Nom_de_circuit', 'Circuit TEST-A');
  await c.repondre('Type_de_circuit', 'porte___porte');
  await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
  await c.repondre('Type_d_engin', 'benne');
  await c.repondre('Etat', 'option_1');
  await c.repondre('chiffres_matricule', '12345');
  await c.ajouterPhoto('Photo_001', photo);
  final i = await c.ajouterInstance('group_yr3lt49');
  await c.repondre('Localisation', '36.8065 10.1815 12.0 4.0', index: i);
  await c.repondre('Point', 'point_de_collecte', index: i);
  return c;
}

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter(tailleMorceau: 64 * 1024);
    await b.connecterEtSynchroniser();
  });

  tearDown(() => b.demonter());

  test('mode avion, formulaire de référence et photo, envoi choisi ; réseau rétabli : tout arrive sans autre action', () async {
    // Mode avion, la file tourne déjà, comme sur le téléphone.
    b.reseau.poser(EtatReseau.horsLigne);
    b.file.demarrer();

    final photo = photoFictive(300 * 1024); // 5 morceaux de 64 Ko
    final c = await remplirReference(b, photo: photo);
    expect(await c.terminer(), isEmpty);
    // Terminée, la collecte est prête : rien ne part sans le choix de l'agent.
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.prete);
    b.reseau.poser(const EtatReseau(connecte: true, wifi: true));
    await b.file.declencher();
    expect(b.serveur.collectes, isEmpty, reason: "réseau présent, mais l'agent n'a pas choisi d'envoyer");
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.prete);

    // L'agent choisit « Envoyer » en mode avion.
    b.reseau.poser(EtatReseau.horsLigne);
    expect(await c.envoyer(), isTrue);
    // Le passage lancé par le changement de réseau peut être encore en cours :
    // on attend celui qui voit la collecte demandée.
    b.file.declencher();
    await Banc.attendre(() async => b.file.etat.value == EtatFile.horsReseau);
    expect(b.serveur.collectes, isEmpty);
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.terminee);

    // Réseau rétabli : aucune autre action de l'agent, la file réagit seule.
    b.reseau.poser(const EtatReseau(connecte: true, wifi: false));
    await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);

    final recue = b.serveur.collectes[c.collecteId]!;
    expect(recue['formulaire_version_id'], 'version-ref-1');
    expect(recue['reponses']['Nom_de_circuit'], 'Circuit TEST-A');
    expect(recue['reponses']['calculation'], '02-12345');
    expect(recue['reponses']['nom_commune'], 'Tunis Ville');
    expect(recue['commence_le'], matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}[+-]\d{2}:\d{2}$')));
    final points = recue['repetitions']['group_yr3lt49'] as List;
    expect(points.single['reponses']['calculation_point'], 'PT-1');

    // La photo, octet pour octet.
    final declaration = (recue['medias'] as List).single as Map<String, dynamic>;
    expect(declaration['question'], 'Photo_001');
    final m = b.serveur.medias[declaration['id']]!;
    expect(m.complet, isTrue);
    expect(sha256.convert(m.octets.toBytes()).toString(), sha256.convert(photo).toString());
    expect(recue['reponses']['Photo_001'], '${declaration['id']}.jpg');

    // Les données avant les médias ; une seule collecte, aucun doublon.
    final premierMedia = b.serveur.journal.indexWhere((l) => l.startsWith('POST /terrain/medias'));
    final premiereCollecte = b.serveur.journal.indexOf('POST /terrain/collectes');
    expect(premiereCollecte, greaterThanOrEqualTo(0));
    expect(premiereCollecte, lessThan(premierMedia));
    expect(b.serveur.postsCollecte, 1);
    expect(b.serveur.collectes.length, 1);

    // Rien de ce qui désigne une personne n'est parti.
    final texte = jsonEncode(recue);
    for (final interdit in ['Nom_et_Pr_nom', 'personnel', 'username', 'deviceid', 'phonenumber', 'nb_chauffeurs', 'Nom Fictif']) {
      expect(texte.contains(interdit), isFalse, reason: interdit);
    }
    // Reçue, mais gardée : la purge attend 7 jours après l'accusé.
    expect(await b.depot.medias(c.collecteId), hasLength(1));
  });

  test('coupure au milieu de la photo : reprise là où le serveur en était', () async {
    final photo = photoFictive(330 * 1024, graine: 3);
    final c = await remplirReference(b, photo: photo);
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    b.serveur.couperAuMorceau = 3;

    await b.file.declencher();
    expect(b.file.etat.value, EtatFile.nouvelEssai);
    final enCours = await b.depot.medias(c.collecteId);
    expect(enCours.single.octetsEnvoyes, 2 * 64 * 1024);
    expect(enCours.single.etat, EtatMedia.enCours);

    await b.file.declencher();
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
    final m = b.serveur.medias.values.single;
    expect(sha256.convert(m.octets.toBytes()).toString(), sha256.convert(photo).toString());
    expect(b.serveur.postsCollecte, 1, reason: 'la collecte n\'est pas renvoyée pour une photo');
  });

  test('accusé perdu : la collecte rejouée n\'existe qu\'une fois', () async {
    final c = await remplirReference(b, photo: photoFictive(10 * 1024));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    b.serveur.perdreReponseCollecte = true;

    await b.file.declencher();
    expect(b.file.etat.value, EtatFile.nouvelEssai);
    expect(b.serveur.collectes.length, 1);
    expect((await b.depot.collecte(c.collecteId))!.donneesEnvoyeesLe, isNull);

    await b.file.declencher();
    expect(b.serveur.postsCollecte, 2);
    expect(b.serveur.collectes.length, 1);
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
  });

  test('« Wi-Fi seulement » : les données partent en données mobiles, la photo attend le Wi-Fi', () async {
    await b.depot.poserParametre('wifi_seulement', '1');
    b.reseau.poser(const EtatReseau(connecte: true, wifi: false));
    final c = await remplirReference(b, photo: photoFictive(70 * 1024));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);

    await b.file.declencher();
    expect(b.file.etat.value, EtatFile.attenteWifi);
    expect(b.serveur.collectes.containsKey(c.collecteId), isTrue);
    expect(b.serveur.medias, isEmpty);
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.enCoursEnvoi);

    b.file.demarrer();
    b.reseau.poser(const EtatReseau(connecte: true, wifi: true));
    await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);
  });

  test('jeton expiré : la file attend la reconnexion et ne perd rien', () async {
    final c = await remplirReference(b, photo: photoFictive(1024));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    b.serveur.jetonsValides.clear();

    await b.file.declencher();
    expect(b.file.etat.value, EtatFile.reconnexionRequise);
    expect(await b.session.jetonValide(), isNull);
    expect((await b.depot.collecte(c.collecteId))!.etat, isNot(EtatCollecte.recue));

    await b.file.declencher();
    expect(b.file.etat.value, EtatFile.reconnexionRequise);

    await b.session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
    await b.file.declencher();
    expect((await b.depot.collecte(c.collecteId))!.etat, EtatCollecte.recue);
    expect(b.serveur.collectes.length, 1);
  });

  test('une collecte refusée par le serveur reste sur le téléphone, avec le motif, et se rouvre', () async {
    final c = await remplirReference(b, photo: photoFictive(1024));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    // Le serveur refuse un format qu'il ne connaît pas.
    final ligne = await b.depot.collecte(c.collecteId);
    await b.db.update('collectes', {'envoi': jsonEncode({...ligne!.envoi!, 'format': 'autre/9'})},
        where: 'id = ?', whereArgs: [c.collecteId]);

    final bilan = await b.file.declencher();
    expect(bilan.refus, hasLength(1));
    final apres = (await b.depot.collecte(c.collecteId))!;
    expect(apres.etat, EtatCollecte.terminee);
    expect(apres.derniereErreur, contains('Format de collecte inconnu'));
    await c.rouvrir();
    expect(c.modifiable, isTrue);
  });

  test('une collecte qui a commencé à partir ne se rouvre ni ne se modifie', () async {
    final c = await remplirReference(b, photo: photoFictive(1024));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    await b.file.declencher();
    await expectLater(c.rouvrir(), throwsA(isA<CollecteInterdite>()));
    await expectLater(b.depot.enregistrerReponses(c.collecteId, c.moteur.reponses), throwsA(isA<CollecteInterdite>()));
  });
}
