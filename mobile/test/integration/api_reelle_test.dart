// L'application éprouvée contre l'API réelle de SIIPI (jalon F) : pas le faux
// serveur des autres essais, mais `/terrain/…` tel que le sert l'API, avec sa
// zone de dépôt en base.
//
// L'essai ne tourne que si l'environnement le demande ; sans lui il est sauté,
// et `flutter test` reste vert sur un poste sans API :
//
//   SIIPI_API      adresse de l'API (http://localhost:4000)
//   SIIPI_EMAIL    le compte d'un agent de terrain d'une commune de TEST
//   SIIPI_MDP      son mot de passe
//   SIIPI_ENGIN    l'engin de la commune de test (type « tracteur »)
//   SIIPI_PSQL     la commande qui interroge la base, sans la requête
//                  (« docker compose -f …/docker-compose.yml exec -T db psql
//                  -U siipi_admin -d siipi_national -tA ») : la requête suit
//                  après `-c`
//
// La commune de test, son directeur, son agent, son engin et le formulaire de
// la FNCT (téléversé tel quel et publié dans la commune de test) sont posés
// puis effacés par un script hors de l'application, comme les campagnes de
// l'API (comptes temporaires, commune « test… ») ; l'essai n'écrit rien
// ailleurs.
//
// Ce qui reste simulé : le GPS (la source de trace du banc émet les points),
// l'appareil photo (des octets JPEG bâtis ici) et le réseau du téléphone. Tout
// le reste est la pièce réelle de l'application : session, synchronisation
// descendante, moteur de formulaire, enregistreur de trace, objets libres,
// base locale SQLite et file d'envoi.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/objets/objet_libre.dart';
import 'package:siipi_terrain/reseau/client_terrain.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';
import 'package:siipi_terrain/synchro/session.dart';
import 'package:siipi_terrain/synchro/synchro_descendante.dart';
import 'package:siipi_terrain/trace/registre_traces.dart';
import 'package:siipi_terrain/trace/source_trace.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../outils/banc.dart' show Banc, textesEssai;

final _env = Platform.environment;
final String? _adresse = _env['SIIPI_API'];

/// Une photo JPEG minimale que l'API reconnaît à ses octets (SOI, JFIF, EXIF
/// portant un modèle d'appareil, table de quantification, balayage, EOI),
/// assez grosse pour partir en plusieurs morceaux.
List<int> jpegEssai(int taille, {int graine = 1}) {
  List<int> segment(int marqueur, List<int> contenu) {
    final n = contenu.length + 2;
    return [0xff, marqueur, n >> 8, n & 0xff, ...contenu];
  }

  final alea = Random(graine);
  return [
    0xff, 0xd8,
    ...segment(0xe0, [...ascii.encode('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0]),
    ...segment(0xe1, [...ascii.encode('Exif'), 0, 0, ...ascii.encode('TEST-PHONE')]),
    ...segment(0xdb, List.filled(65, 0)),
    ...segment(0xda, List.filled(10, 0)),
    // Aucun 0xFF dans les données : il y passerait pour un marqueur.
    for (var i = 0; i < taille; i++) alea.nextInt(0xff),
    0xff, 0xd9,
  ];
}

/// Le client réel, qui perd UNE fois l'accusé de l'envoi d'une collecte et
/// celui du dernier morceau du premier média : SIIPI a reçu, le téléphone ne
/// le sait pas, et la file d'envoi renvoie. C'est le cas qui doit ne rien
/// doubler.
class ClientAccusesPerdus implements ClientTerrain {
  ClientAccusesPerdus(this.reel);
  final ClientTerrain reel;
  bool _collectePerdue = false;
  bool _morceauPerdu = false;
  int envoisCollecte = 0;
  bool get accusesPerdus => _collectePerdue && _morceauPerdu;
  int declarations = 0;
  final List<Map<String, dynamic>> corpsEnvoyes = [];

  @override
  Future<Connexion> connecter(String identifiant, String motDePasse) => reel.connecter(identifiant, motDePasse);
  @override
  Future<ContexteTerrain> contexte(String jeton) => reel.contexte(jeton);
  @override
  Future<List<FormulaireDisponible>> formulaires(String jeton) => reel.formulaires(jeton);
  @override
  Future<Map<String, dynamic>> definition(String jeton, String versionId) => reel.definition(jeton, versionId);
  @override
  Future<List<ListeDisponible>> listes(String jeton) => reel.listes(jeton);
  @override
  Future<ListeTelechargee> liste(String jeton, String nom) => reel.liste(jeton, nom);
  @override
  Future<EtatDistant> etatCollecte(String jeton, String collecteId) => reel.etatCollecte(jeton, collecteId);
  @override
  Future<FormulaireImporte> importerFormulaire(String jeton, String nomFichier, List<int> octets) =>
      reel.importerFormulaire(jeton, nomFichier, octets);

  @override
  Future<AccuseCollecte> envoyerCollecte(String jeton, Map<String, dynamic> collecte) async {
    envoisCollecte++;
    corpsEnvoyes.add(jsonDecode(jsonEncode(collecte)) as Map<String, dynamic>);
    final accuse = await reel.envoyerCollecte(jeton, collecte);
    if (!_collectePerdue) {
      _collectePerdue = true;
      throw ErreurReseau('ESSAI : accusé de la collecte perdu');
    }
    return accuse;
  }

  @override
  Future<int> declarerMedia(String jeton, Map<String, dynamic> declaration) {
    declarations++;
    return reel.declarerMedia(jeton, declaration);
  }

  @override
  Future<int> envoyerMorceau(String jeton, String mediaId, int debut, List<int> octets, int total) async {
    final recus = await reel.envoyerMorceau(jeton, mediaId, debut, octets, total);
    if (!_morceauPerdu && recus == total) {
      _morceauPerdu = true;
      throw ErreurReseau('ESSAI : accusé du dernier morceau perdu');
    }
    return recus;
  }
}

/// Une requête à la base, par la commande de `SIIPI_PSQL` ; rend la sortie,
/// lignes « a|b|c ».
Future<String> sql(String requete) async {
  final morceaux = _env['SIIPI_PSQL']!.split(' ').where((m) => m.isNotEmpty).toList();
  final r = await Process.run(morceaux.first, [...morceaux.skip(1), '-c', requete],
      stdoutEncoding: utf8, stderrEncoding: utf8);
  if (r.exitCode != 0) throw StateError('requête refusée : ${r.stderr}');
  return (r.stdout as String).trim();
}

Future<int> compter(String requete) async => int.parse(await sql(requete));

void main() {
  test('collecte complète envoyée à SIIPI par la file réelle, renvoyée sans doublon', () async {
    for (final v in ['SIIPI_EMAIL', 'SIIPI_MDP', 'SIIPI_ENGIN', 'SIIPI_PSQL']) {
      expect(_env[v], isNotNull, reason: '$v manque : l\'essai contre l\'API ne peut pas se bâtir');
    }
    final engin = _env['SIIPI_ENGIN']!;

    sqfliteFfiInit();
    final dossier = await Directory.systemTemp.createTemp('siipi_api_reelle_');
    final db = await ouvrirBaseLocale(databaseFactoryFfi, p.join(dossier.path, 'terrain.db'));
    final depot = Depot(db);
    final reel = ClientTerrainHttp(_adresse!, delai: const Duration(seconds: 30));
    final client = ClientAccusesPerdus(reel);
    final session = Session(depot: depot, coffre: CoffreJetonMemoire(), client: client);
    final reseau = ReseauSimule(const EtatReseau(connecte: true, wifi: true));
    final synchro = SynchroDescendante(depot: depot, client: client, session: session);
    // Des morceaux de 64 Ko : la photo de la question part en plusieurs.
    final file = FileEnvoi(
        depot: depot, client: client, session: session, reseau: reseau,
        tailleMorceau: 64 * 1024, relance: const Duration(hours: 1));
    final source = SourceTraceSimulee();
    final traces = RegistreTraces(
        source: source,
        batterie: BatterieSimulee(const NiveauBatterie(pourcentage: 80, enCharge: false)),
        textes: textesEssai);
    final dossierMedias = p.join(dossier.path, 'medias');
    addTearDown(() async {
      await file.arreter();
      await db.close();
      await reseau.fermer();
      await dossier.delete(recursive: true);
    });

    // 1. Connexion et descente : le formulaire de la FNCT, les listes.
    await session.connecter(_env['SIIPI_EMAIL']!, _env['SIIPI_MDP']!);
    await synchro.synchroniser();
    final formulaires = await depot.formulaires();
    expect(formulaires, hasLength(1), reason: 'le seul formulaire publié dans la commune de test');
    final listes = await depot.sourceListes();
    final jeton = (await session.jetonValide())!;
    final contexte = await reel.contexte(jeton);
    final codeCommune = contexte.commune['code_municipalite']!;
    expect((await reel.listes(jeton)).map((l) => l.nom), isNot(contains('siipi_personnel')));

    final c = await ControleurCollecte.nouvelle(
      depot: depot,
      versionId: formulaires.single.versionId,
      dossierMedias: dossierMedias,
      nouvelId: Banc.nouvelId,
    );
    expect(listes, isNotNull);
    // Rien de ce que le cadrage neutralise n'est posé à l'agent.
    final neutralises = {
      for (final n in c.definition.parNom.values)
        if (n.estNeutralise) n.nom,
    };
    expect(neutralises, containsAll(['username', 'deviceid', 'phonenumber', 'audit', 'start-geopoint', 'Nom_et_Pr_nom']));

    // 2. Le formulaire, rempli par le moteur de l'application. L'agent d'une
    // commune réelle choisit sa commune dans la liste du formulaire ; la
    // commune de test n'y est pas, sa réponse est son code, celui que SIIPI
    // sert dans le contexte et dans la colonne `id_commune` des engins.
    await c.repondre('gouvernorat', '11');
    await c.repondre('commune', codeCommune);
    await c.repondre('Nom_de_circuit', 'Circuit TEST de l\'essai mobile');
    await c.repondre('Type_de_circuit', 'porte___porte');
    await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
    await c.repondre('type_engin', 'tracteur');
    final choixEngin = c.moteur.choix(c.definition.parNom['engin']!).map((x) => x.nom);
    expect(choixEngin, contains(engin), reason: 'l\'engin servi par SIIPI passe le filtre du formulaire');
    await c.repondre('engin', engin);
    await c.brancherTrace(traces);

    // 3. La trace : huit points, un tronçon coupé au quatrième, un point
    // relevé avec sa photo, un objet libre (photo) et une note.
    await c.demarrerTrace();
    final e = c.trace!;
    final depart = DateTime.now().toUtc();
    Future<void> rouler(int debut, int n) async {
      for (var i = debut; i < debut + n; i++) {
        source.emettre(
          latitude: 36.8 + i * 30 / 111195,
          longitude: 10.18,
          instant: depart.add(Duration(seconds: 5 * i)),
          precision: 4,
          vitesseMs: 5,
        );
        await Future<void>.delayed(Duration.zero);
        await e.rattraper();
      }
    }

    PositionMesuree ici() {
      final d = e.dernierPoint!;
      return PositionMesuree(latitude: d.latitude, longitude: d.longitude, precision: 4, horodatage: DateTime.now().toUtc());
    }

    await rouler(0, 4);
    final troncon = await c.couperIci();
    await rouler(4, 2);
    final idx = await c.poserPoint(ici());
    await c.repondre('Point', 'point_de_collecte', index: idx);
    await c.prendrePhoto(CapturePhotoSimulee(jpegEssai(150 * 1024, graine: 2)), 'photo', index: idx);
    final photoLibre = (await c.prendrePhotoLibre(
        CapturePhotoSimulee(jpegEssai(20 * 1024, graine: 3)), await c.ouvrirPrise(NatureObjet.photo, position: ici())))!;
    final note = await c.garderNote(await c.ouvrirPrise(NatureObjet.note, position: ici()), 'Dépôt sauvage TEST');
    await rouler(6, 2);
    expect(await c.terminer(), isEmpty, reason: 'la collecte se termine sans anomalie');

    // 4. Terminée, la collecte reste prête sur le téléphone : la file ne la
    // pousse pas tant que l'agent n'a pas choisi « Envoyer » (0.6.0).
    file.demarrer();
    await file.declencher();
    expect(client.envoisCollecte, 0, reason: "rien ne part sans le choix de l'agent");
    expect((await depot.collecte(c.collecteId))!.etat, EtatCollecte.prete);
    expect(await c.envoyer(), isTrue, reason: "l'agent choisit « Envoyer »");

    // 5. La file d'envoi réelle : l'accusé de la collecte puis celui du
    // dernier morceau se perdent ; la file renvoie jusqu'à l'accusé de SIIPI.
    for (var i = 0; i < 10 && (await depot.collecte(c.collecteId))!.etat != EtatCollecte.recue; i++) {
      await file.declencher();
    }
    final locale = (await depot.collecte(c.collecteId))!;
    expect(locale.etat, EtatCollecte.recue, reason: 'accusé de SIIPI : ${locale.derniereErreur}');
    expect(client.envoisCollecte, greaterThanOrEqualTo(2), reason: 'l\'accusé perdu a fait renvoyer la collecte');
    expect(client.accusesPerdus, isTrue, reason: 'les deux accusés ont bien été perdus une fois');
    final corps = client.corpsEnvoyes.first;
    expect(jsonEncode(client.corpsEnvoyes.last), jsonEncode(corps), reason: 'le renvoi est le même envoi');
    for (final n in neutralises) {
      expect(jsonEncode(corps['reponses'] ?? const {}), isNot(contains('"$n"')),
          reason: 'l\'élément neutralisé « $n » ne part jamais');
    }

    // 6. Dans la base : tout est dans la zone de dépôt, une seule fois.
    final id = c.collecteId;
    final points = (corps['trace'] as Map)['points'] as List;
    Future<Map<String, int>> releve() async => {
          'sessions': await compter("SELECT count(*) FROM terrain_sessions WHERE id = '$id'"),
          'points_trace': await compter("SELECT count(*) FROM terrain_points_trace WHERE session_id = '$id'"),
          'troncons': await compter("SELECT count(*) FROM terrain_troncons WHERE session_id = '$id'"),
          'points_releves': await compter("SELECT count(*) FROM terrain_points_releves WHERE session_id = '$id'"),
          'medias': await compter("SELECT count(*) FROM terrain_medias WHERE session_id = '$id'"),
          'medias_recus': await compter("SELECT count(*) FROM terrain_medias WHERE session_id = '$id' AND etat = 'recu'"),
          'reponses': await compter("SELECT count(*) FROM terrain_reponses WHERE session_id = '$id'"),
          'fichiers': await compter(
              "SELECT count(*) FROM fichiers f JOIN terrain_medias m ON m.fichier_id = f.id WHERE m.session_id = '$id'"),
          'renvois_differents': await compter("SELECT count(*) FROM terrain_renvois_differents WHERE session_id = '$id'"),
        };
    final avant = await releve();
    expect(avant['sessions'], 1);
    expect(avant['points_trace'], points.length);
    expect(points.length, 8);
    expect(avant['troncons'], 2, reason: 'le tronçon coupé et le suivant');
    expect(avant['points_releves'], 1);
    expect(avant['medias'], 3, reason: 'la photo du point, la photo libre, la note');
    expect(avant['medias_recus'], 3);
    expect(avant['fichiers'], 2, reason: 'deux photos, un fichier chacune ; la note n\'en a pas');
    expect(avant['renvois_differents'], 0);
    expect(avant['reponses'], greaterThan(0));
    expect(await sql("SELECT engin_id || '|' || commune_id FROM terrain_sessions WHERE id = '$id'"),
        '$engin|${_env['SIIPI_COMMUNE'] ?? contexte.commune['id']}');
    expect(await sql("SELECT id FROM terrain_troncons WHERE session_id = '$id' AND rang = 1"), troncon.id);
    expect(
        await sql("SELECT nature || '|' || libre::int FROM terrain_medias WHERE id = '${photoLibre.id}'"), 'photo|1');
    expect(await sql("SELECT texte FROM terrain_medias WHERE id = '${note.id}'"), 'Dépôt sauvage TEST');
    expect(
        await compter("SELECT count(*) FROM terrain_medias WHERE session_id = '$id' AND NOT libre "
            "AND question = 'photo' AND instance_id IS NOT NULL"),
        1,
        reason: 'la photo du point relevé, rattachée à son instance');
    final noms = neutralises.map((n) => "'$n'").join(',');
    expect(await compter("SELECT count(*) FROM terrain_reponses WHERE session_id = '$id' AND question IN ($noms)"), 0,
        reason: 'aucun élément neutralisé en base');

    // 7. Renvoyée de nouveau (un téléphone qui n'aurait pas eu l'accusé) :
    // « déjà reçue », même contenu, médias complets ; rien ne bouge en base.
    final accuse = await reel.envoyerCollecte(jeton, corps);
    expect(accuse.dejaRecue, isTrue);
    expect(accuse.contenuDifferent, isFalse);
    for (final m in (corps['medias'] as List).cast<Map<String, dynamic>>()) {
      expect(await reel.declarerMedia(jeton, m), m['taille'], reason: 'le média ${m['id']} est déjà entier');
    }
    expect((await reel.etatCollecte(jeton, id)).recue, isTrue);
    expect(await releve(), avant, reason: 'aucun doublon après le renvoi');
    expect(Uuid.isValidUUID(fromString: id), isTrue);
  }, skip: _adresse == null ? 'SIIPI_API absent : essai contre l\'API réelle non demandé' : null,
      timeout: const Timeout(Duration(minutes: 3)));

  // La version 1 du formulaire de la FNCT, redevenue la référence le 30/11/2026
  // (décision de Karim Larguech) : dans la branche « Collecte depuis le
  // terrain », aucune liste d'engin ; le type et les chiffres du matricule
  // DÉCRIVENT l'engin, le trajet part et SIIPI le reçoit sans engin désigné.
  // L'engin décrit devient un élément proposé : SIIPI propose l'engin de la
  // commune dont l'immatriculation se termine par ces chiffres, et rien n'est
  // rattaché d'office.
  test('branche « Collecte depuis le terrain » (version 1) : engin décrit, trajet reçu, engin proposé et jamais rattaché d\'office', () async {
    for (final v in ['SIIPI_EMAIL', 'SIIPI_MDP', 'SIIPI_ENGIN', 'SIIPI_PSQL']) {
      expect(_env[v], isNotNull, reason: '$v manque : l\'essai contre l\'API ne peut pas se bâtir');
    }
    final engin = _env['SIIPI_ENGIN']!;

    sqfliteFfiInit();
    final dossier = await Directory.systemTemp.createTemp('siipi_api_reelle_v2_');
    final db = await ouvrirBaseLocale(databaseFactoryFfi, p.join(dossier.path, 'terrain.db'));
    final depot = Depot(db);
    final client = ClientTerrainHttp(_adresse!, delai: const Duration(seconds: 30));
    final session = Session(depot: depot, coffre: CoffreJetonMemoire(), client: client);
    final reseau = ReseauSimule(const EtatReseau(connecte: true, wifi: true));
    final synchro = SynchroDescendante(depot: depot, client: client, session: session);
    final file = FileEnvoi(
        depot: depot, client: client, session: session, reseau: reseau, relance: const Duration(hours: 1));
    final source = SourceTraceSimulee();
    final traces = RegistreTraces(
        source: source,
        batterie: BatterieSimulee(const NiveauBatterie(pourcentage: 80, enCharge: false)),
        textes: textesEssai);
    addTearDown(() async {
      await file.arreter();
      await db.close();
      await reseau.fermer();
      await dossier.delete(recursive: true);
    });

    await session.connecter(_env['SIIPI_EMAIL']!, _env['SIIPI_MDP']!);
    await synchro.synchroniser();
    final formulaires = await depot.formulaires();
    expect(formulaires, hasLength(1));
    final c = await ControleurCollecte.nouvelle(
      depot: depot,
      versionId: formulaires.single.versionId,
      dossierMedias: p.join(dossier.path, 'medias'),
      nouvelId: Banc.nouvelId,
    );
    expect(c.definition.parNom['engin_terrain'], isNull, reason: 'la version servie est la version 1 du formulaire de la FNCT');
    expect(c.definition.enginDecrit?.matricule, 'chiffres_matricule', reason: 'SIIPI sert la description de l\'engin');
    await c.brancherTrace(traces);
    // Les quatre derniers chiffres de l'immatriculation de l'engin de test.
    final chiffres = (await sql("SELECT right(regexp_replace(registration, '[^0-9]', '', 'g'), 4) FROM vehicules WHERE id = '$engin'"));
    expect(chiffres, matches(RegExp(r'^\d{4}$')), reason: 'l\'engin de test porte au moins quatre chiffres');

    await c.repondre('Nom_de_circuit', 'Circuit TEST branche terrain');
    await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
    await c.repondre('Type_d_engin', 'tracteur');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: 'un type sans matricule ne décrit pas l\'engin');
    await c.repondre('chiffres_matricule', chiffres);
    expect(c.enginPourTrace, EtatEngin.decrit);
    await c.demarrerTrace();
    final e = c.trace!;
    final depart = DateTime.now().toUtc();
    for (var i = 0; i < 4; i++) {
      source.emettre(
        latitude: 36.81 + i * 30 / 111195,
        longitude: 10.19,
        instant: depart.add(Duration(seconds: 5 * i)),
        precision: 4,
        vitesseMs: 5,
      );
      await Future<void>.delayed(Duration.zero);
      await e.rattraper();
    }
    expect(await c.terminer(), isEmpty, reason: 'la collecte de la branche terrain se termine');

    // Depuis la 0.6.0, « Terminer » laisse la collecte prête sur le téléphone :
    // elle ne part que lorsque l'agent choisit « Envoyer ».
    file.demarrer();
    await file.declencher();
    expect((await depot.collecte(c.collecteId))!.etat, EtatCollecte.prete);
    expect(await c.envoyer(), isTrue, reason: "l'agent choisit « Envoyer »");
    for (var i = 0; i < 10 && (await depot.collecte(c.collecteId))!.etat != EtatCollecte.recue; i++) {
      await file.declencher();
    }
    final locale = (await depot.collecte(c.collecteId))!;
    expect(locale.etat, EtatCollecte.recue, reason: 'accusé de SIIPI : ${locale.derniereErreur}');
    final id = c.collecteId;
    expect(await sql("SELECT coalesce(engin_id, 'aucun') || '|' || engin_propose FROM terrain_sessions WHERE id = '$id'"), 'aucun|true',
        reason: 'l\'engin décrit est proposé, jamais désigné d\'office');
    expect(await compter("SELECT count(*) FROM terrain_points_trace WHERE session_id = '$id'"), 4);
    expect(
        await sql("SELECT engin_type_decrit || '|' || engin_matricule_decrit || '|' || issue FROM terrain_elements_proposes "
            "WHERE session_id = '$id' AND nature = 'engin'"),
        'tracteur|$chiffres|en_attente');
    expect(
        await compter("SELECT count(*) FROM app.engins_candidats_decrits((SELECT id FROM terrain_elements_proposes "
            "WHERE session_id = '$id' AND nature = 'engin')) WHERE id = '$engin'"),
        1,
        reason: 'SIIPI propose l\'engin de test parmi les candidats');
  }, skip: _adresse == null ? 'SIIPI_API absent : essai contre l\'API réelle non demandé' : null,
      timeout: const Timeout(Duration(minutes: 3)));
}
