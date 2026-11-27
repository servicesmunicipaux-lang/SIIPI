/// La base locale du téléphone (SQLite), seul lieu où vit une collecte avant
/// son accusé de réception par SIIPI (`SPEC_F`, « Une seule base, trois lieux
/// de stockage »).
///
/// Elle ne porte aucun nom de personne : ni celui de l'agent connecté (la
/// réponse de connexion en contient un, il n'est pas gardé), ni aucune liste
/// nominative (`siipi_personnel` n'est jamais servie).
library;

import 'package:sqflite/sqflite.dart';

/// 1 : F3 (collectes, médias). 2 : F4 (trace, tronçons, points posés).
/// 3 : F5 (objets libres). 4 : tronçon de prise des objets libres.
/// 5 : le refus d'un média par SIIPI (`refus`), qui ne se renvoie plus.
/// 6 : l'état « prête » (envoi au choix de l'agent, application 0.6.0).
const int versionSchema = 6;

/// États d'une collecte (F3.5). L'ordre est celui du cycle de vie.
///
/// Depuis l'application 0.6.0, l'envoi est au choix de l'agent : « Terminer »
/// garde la collecte sur le téléphone, **prête** ; elle n'entre dans la file
/// d'envoi (`terminee`) que quand l'agent choisit « Envoyer ». `terminee`
/// garde son nom en base, et non « envoi demandé » : une base d'avant la 0.6.0
/// porte des collectes `terminee` que l'agent avait terminées quand terminer
/// valait envoyer, et elles doivent continuer à partir sans rien réécrire.
abstract final class EtatCollecte {
  static const brouillon = 'brouillon';

  /// Terminée, enregistrée sur le téléphone, non envoyée : rien ne la pousse.
  /// Elle se modifie (elle redevient brouillon) ou s'envoie, au choix.
  static const prete = 'prete';

  /// Envoi demandé : la file la pousse dès que le réseau le permet.
  static const terminee = 'terminee';
  static const enCoursEnvoi = 'en_cours_envoi';
  static const envoyee = 'envoyee';
  static const recue = 'recue';

  static const tous = [brouillon, prete, terminee, enCoursEnvoi, envoyee, recue];

  /// Ce que la file d'envoi doit encore pousser ou faire accuser. Une
  /// collecte prête n'y est jamais : rien ne part sans le choix de l'agent.
  static const aEnvoyer = [terminee, enCoursEnvoi, envoyee];
}

abstract final class EtatMedia {
  static const enAttente = 'en_attente';
  static const enCours = 'en_cours';
  static const envoye = 'envoye';
}

Future<Database> ouvrirBaseLocale(DatabaseFactory fabrique, String chemin) {
  return fabrique.openDatabase(
    chemin,
    options: OpenDatabaseOptions(
      version: versionSchema,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await _creer(db);
        await _creerTrace(db);
        await _creerObjetsLibres(db);
      },
      // Un téléphone passé de F3 à F4, ou de F4 à F5, garde ses collectes :
      // seules les tables nouvelles s'ajoutent.
      onUpgrade: (db, ancienne, _) async {
        if (ancienne < 2) await _creerTrace(db);
        if (ancienne < 3) {
          await _creerObjetsLibres(db);
        } else if (ancienne < 4) {
          // Les objets déjà pris en version 3 n'ont pas de tronçon de prise :
          // la colonne reste vide, et une coupure corrigée les laisse là où
          // ils sont à rang égal (la règle d'avant), sans rien deviner.
          await db.execute('ALTER TABLE objets_libres ADD COLUMN troncon_prise TEXT');
        }
        if (ancienne < 5) {
          // Le motif d'un média que SIIPI a refusé ; vide pour tous les autres.
          await _ajouterColonne(db, 'medias', 'refus', 'TEXT');
          await _ajouterColonne(db, 'objets_libres', 'refus', 'TEXT');
        }
        if (ancienne < 6) await _admettreEtatPrete(db);
      },
    ),
  );
}

/// Ajoute une colonne à une table qui existe et ne l'a pas encore : une
/// table créée par une version plus récente (objets_libres, créée en 3 avec
/// toutes ses colonnes) n'est pas modifiée deux fois.
Future<void> _ajouterColonne(Database db, String table, String colonne, String type) async {
  final colonnes = await db.rawQuery('PRAGMA table_info($table)');
  if (colonnes.isEmpty || colonnes.any((c) => c['name'] == colonne)) return;
  await db.execute('ALTER TABLE $table ADD COLUMN $colonne $type');
}

/// La table des collectes, telle que la crée la version courante du schéma ;
/// la migration 6 la recrée à l'identique. La contrainte sur `etat` se lit
/// dans [EtatCollecte.tous] : un état ajouté là ne peut pas être oublié ici.
/// terminee_le : le moment où l'agent l'a terminée (prête), qui date aussi le
/// rappel des collectes prêtes qui attendent.
final String _tableCollectes = '''
    CREATE TABLE collectes (
      id                 TEXT PRIMARY KEY,
      version_id         TEXT NOT NULL REFERENCES formulaires(version_id),
      etat               TEXT NOT NULL CHECK (etat IN (${EtatCollecte.tous.map((e) => "'$e'").join(',')})),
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
    )''';

const String _colonnesCollectes = 'id, version_id, etat, reponses, envoi, question_courante, cree_le, '
    'modifie_le, terminee_le, donnees_envoyees_le, envoyee_le, recue_le, tentatives, derniere_erreur';

/// Migration 6 : SQLite ne sait pas modifier une contrainte CHECK, la table
/// des collectes est donc recréée avec « prete » admis, lignes copiées telles
/// quelles. Aucun état n'est réécrit : une collecte `terminee` d'avant la
/// 0.6.0 avait été terminée quand terminer valait envoyer, elle reste dans la
/// file et part comme prévu ; la faire « prête » retiendrait sur le téléphone
/// ce que l'agent avait déjà envoyé.
///
/// Les clés étrangères restent actives (le PRAGMA foreign_keys ne change pas
/// dans une transaction, et la migration en est une) : elles sont seulement
/// différées jusqu'à la fin de la transaction. Supprimer l'ancienne table
/// laisse un moment les médias, traces et objets sans collecte ; la copie dans
/// la nouvelle table, du même nom, les leur rend avant le contrôle final, qui
/// échoue — et annule toute la migration — si une seule ligne restait orpheline.
Future<void> _admettreEtatPrete(Database db) async {
  // Seule une table dont la contrainte refuse « prete » est recréée : une
  // table sans contrainte sur l'état n'a rien à gagner à l'être.
  final sql = (await db.rawQuery("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'collectes'"))
      .map((l) => l['sql'] as String?)
      .firstOrNull;
  if (sql == null || !sql.contains('CHECK') || sql.contains("'${EtatCollecte.prete}'")) return;
  await db.execute('PRAGMA defer_foreign_keys = ON');
  await db.execute('CREATE TABLE collectes_avant_6 AS SELECT $_colonnesCollectes FROM collectes');
  await db.execute('DROP TABLE collectes');
  await db.execute(_tableCollectes);
  await db.execute('INSERT INTO collectes ($_colonnesCollectes) SELECT $_colonnesCollectes FROM collectes_avant_6');
  await db.execute('DROP TABLE collectes_avant_6');
  await db.execute('CREATE INDEX collectes_etat ON collectes(etat)');
}

Future<void> _creer(Database db) async {
  final lot = db.batch();
  // Une ligne par version de formulaire téléchargée. Une version retirée de
  // la liste du serveur reste ici tant qu'une collecte la nomme : la collecte
  // se termine avec sa version (cadrage F0 § 6).
  lot.execute('''
    CREATE TABLE formulaires (
      version_id     TEXT PRIMARY KEY,
      formulaire_id  TEXT NOT NULL,
      code           TEXT NOT NULL,
      numero         INTEGER NOT NULL,
      titre_fr       TEXT,
      titre_ar       TEXT,
      definition     TEXT NOT NULL,
      en_service     INTEGER NOT NULL DEFAULT 1,
      telecharge_le  TEXT NOT NULL
    )''');
  // Les listes siipi_ de la commune, avec la version que le serveur leur
  // donne : on ne retélécharge que ce qui a changé (F3.2).
  lot.execute('''
    CREATE TABLE listes (
      nom            TEXT PRIMARY KEY,
      version        TEXT NOT NULL,
      lignes         TEXT NOT NULL,
      telecharge_le  TEXT NOT NULL
    )''');
  lot.execute('''
    CREATE TABLE parametres (
      cle    TEXT PRIMARY KEY,
      valeur TEXT
    )''');
  // reponses : le JSON du moteur, réécrit à chaque saisie (F3.4).
  // envoi : ce qui part vers SIIPI, figé au moment où la collecte est
  // terminée ; une collecte rouverte le perd, une collecte envoyée ne se
  // rouvre plus.
  // question_courante : où reprendre une collecte interrompue.
  lot.execute(_tableCollectes);
  // Un média appartient à une collecte et à une question ; sa propre
  // empreinte contrôle le transport (cadrage F0 § 6, « Empreintes »).
  // octets_envoyes : la reprise après coupure (F3.7).
  lot.execute('''
    CREATE TABLE medias (
      id              TEXT PRIMARY KEY,
      collecte_id     TEXT NOT NULL REFERENCES collectes(id),
      question        TEXT NOT NULL,
      instance_id     TEXT,
      nature          TEXT NOT NULL CHECK (nature IN ('photo','son')),
      type_mime       TEXT NOT NULL,
      chemin          TEXT NOT NULL,
      taille          INTEGER NOT NULL,
      sha256          TEXT NOT NULL,
      octets_envoyes  INTEGER NOT NULL DEFAULT 0,
      etat            TEXT NOT NULL CHECK (etat IN ('en_attente','en_cours','envoye')),
      refus           TEXT,
      cree_le         TEXT NOT NULL,
      horodatage      TEXT NOT NULL
    )''');
  lot.execute('CREATE INDEX medias_collecte ON medias(collecte_id)');
  lot.execute('CREATE INDEX collectes_etat ON collectes(etat)');
  await lot.commit(noResult: true);
}

/// Les tables de la trace (F4). Aucune ne porte de compte ni de nom : une
/// trace appartient à la collecte (la session) et à son engin, qui est une
/// réponse de la collecte (`DECISIONS_2026-11-12.md` § 3, point ouvert 1,
/// variante B du cadrage F0 § 1.4).
Future<void> _creerTrace(Database db) async {
  final lot = db.batch();
  // Une trace par collecte. etat : en_cours, en_pause, arretee.
  // reglage : le JSON du réglage (mode, intervalle, distance, origine).
  // batterie_* : le niveau lu au départ et à l'arrêt, et si le téléphone a été
  // vu en charge entre les deux (la consommation n'est alors pas mesurable).
  // troncon_en_saisie : le tronçon dont les questions sont posées en ce
  // moment (leurs réponses vivent dans la racine des réponses jusqu'à leur
  // enregistrement sur le tronçon).
  lot.execute('''
    CREATE TABLE traces (
      collecte_id        TEXT PRIMARY KEY REFERENCES collectes(id),
      etat               TEXT NOT NULL CHECK (etat IN ('en_cours','en_pause','arretee')),
      reglage            TEXT NOT NULL,
      commencee_le       TEXT NOT NULL,
      arretee_le         TEXT,
      batterie_debut     INTEGER,
      batterie_fin       INTEGER,
      en_charge_vue      INTEGER NOT NULL DEFAULT 0,
      troncon_en_saisie  TEXT
    )''');
  // Chaque point gardé, écrit dès sa réception (F4.9). seq : le numéro du
  // service, qui repère une mesure déjà gardée quand son journal est relu.
  // ecarte : précision au-delà du seuil (ou inconnue) — gardé, jamais effacé,
  // hors du tracé affiché (F4.4).
  lot.execute('''
    CREATE TABLE points_trace (
      collecte_id  TEXT NOT NULL REFERENCES traces(collecte_id),
      rang         INTEGER NOT NULL,
      seq          INTEGER NOT NULL,
      horodatage   TEXT NOT NULL,
      latitude     REAL NOT NULL,
      longitude    REAL NOT NULL,
      altitude     REAL,
      precision_m  REAL,
      vitesse_kmh  REAL,
      cap          REAL,
      ecarte       INTEGER NOT NULL DEFAULT 0 CHECK (ecarte IN (0, 1)),
      motif_ecart  TEXT,
      PRIMARY KEY (collecte_id, rang),
      UNIQUE (collecte_id, seq)
    )''');
  // Les tronçons : rangs de début et de fin dans la trace (fin nulle pour le
  // tronçon ouvert), et les réponses du groupe `troncon` (nulles tant que
  // l'agent ne les a pas données).
  lot.execute('''
    CREATE TABLE troncons (
      id           TEXT PRIMARY KEY,
      collecte_id  TEXT NOT NULL REFERENCES traces(collecte_id),
      rang         INTEGER NOT NULL,
      rang_debut   INTEGER NOT NULL,
      rang_fin     INTEGER,
      ouvert_le    TEXT NOT NULL,
      ferme_le     TEXT,
      reponses     TEXT,
      UNIQUE (collecte_id, rang)
    )''');
  // Les points posés sur la carte : une instance de la répétition des
  // points, rattachée à son tronçon (nul hors trace).
  lot.execute('''
    CREATE TABLE points_poses (
      instance_id  TEXT PRIMARY KEY,
      collecte_id  TEXT NOT NULL REFERENCES collectes(id),
      troncon_id   TEXT REFERENCES troncons(id),
      rang_trace   INTEGER NOT NULL,
      horodatage   TEXT NOT NULL,
      latitude     REAL NOT NULL,
      longitude    REAL NOT NULL,
      precision_m  REAL
    )''');
  lot.execute('''
    CREATE TABLE pauses_trace (
      collecte_id  TEXT NOT NULL REFERENCES traces(collecte_id),
      debut        TEXT NOT NULL,
      fin          TEXT,
      PRIMARY KEY (collecte_id, debut)
    )''');
  lot.execute('CREATE INDEX troncons_collecte ON troncons(collecte_id)');
  lot.execute('CREATE INDEX points_poses_collecte ON points_poses(collecte_id)');
  await lot.commit(noResult: true);
}

/// Les objets libres (F5) : note, son, photo, vidéo pris pendant la collecte
/// sans passer par une question. Une table à part de `medias` : un objet libre
/// n'a pas de question, une note n'a pas de fichier, et les médias d'une
/// question se retirent quand plus aucune réponse ne les nomme — un objet
/// libre, lui, ne dépend d'aucune réponse.
///
/// Aucune colonne de compte ni de nom : l'objet appartient à la collecte et,
/// pendant une trace, au tronçon en cours (`troncon_id`, et `rang_trace`, le
/// nombre de points de trace gardés à la prise, qui le replace quand une
/// coupure est corrigée ; `troncon_prise`, le tronçon ouvert à la prise, qui
/// ne change jamais et départage une coupure posée à son rang). Une position
/// absente reste absente (latitude et
/// longitude nulles ensemble), jamais 0.
Future<void> _creerObjetsLibres(Database db) async {
  final lot = db.batch();
  lot.execute('''
    CREATE TABLE objets_libres (
      id              TEXT PRIMARY KEY,
      collecte_id     TEXT NOT NULL REFERENCES collectes(id),
      nature          TEXT NOT NULL CHECK (nature IN ('note','son','photo','video')),
      horodatage      TEXT NOT NULL,
      latitude        REAL,
      longitude       REAL,
      altitude        REAL,
      precision_m     REAL,
      troncon_id      TEXT REFERENCES troncons(id),
      rang_trace      INTEGER,
      troncon_prise   TEXT,
      texte           TEXT,
      type_mime       TEXT,
      chemin          TEXT,
      taille          INTEGER,
      sha256          TEXT,
      duree_s         REAL,
      octets_envoyes  INTEGER NOT NULL DEFAULT 0,
      etat            TEXT NOT NULL CHECK (etat IN ('en_attente','en_cours','envoye')),
      refus           TEXT,
      cree_le         TEXT NOT NULL,
      CHECK ((latitude IS NULL) = (longitude IS NULL)),
      CHECK ((nature = 'note') = (texte IS NOT NULL)),
      CHECK ((nature = 'note') = (chemin IS NULL))
    )''');
  lot.execute('CREATE INDEX objets_libres_collecte ON objets_libres(collecte_id)');
  await lot.commit(noResult: true);
}
