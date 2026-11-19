/// La base locale du téléphone (SQLite), seul lieu où vit une collecte avant
/// son accusé de réception par SIIPI (`SPEC_F`, « Une seule base, trois lieux
/// de stockage »).
///
/// Elle ne porte aucun nom de personne : ni celui de l'agent connecté (la
/// réponse de connexion en contient un, il n'est pas gardé), ni aucune liste
/// nominative (`siipi_personnel` n'est jamais servie).
library;

import 'package:sqflite/sqflite.dart';

const int versionSchema = 1;

/// États d'une collecte (F3.5). L'ordre est celui du cycle de vie.
abstract final class EtatCollecte {
  static const brouillon = 'brouillon';
  static const terminee = 'terminee';
  static const enCoursEnvoi = 'en_cours_envoi';
  static const envoyee = 'envoyee';
  static const recue = 'recue';

  static const tous = [brouillon, terminee, enCoursEnvoi, envoyee, recue];

  /// Ce que la file d'envoi doit encore pousser ou faire accuser.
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
      onCreate: (db, _) => _creer(db),
    ),
  );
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
  lot.execute('''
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
      cree_le         TEXT NOT NULL,
      horodatage      TEXT NOT NULL
    )''');
  lot.execute('CREATE INDEX medias_collecte ON medias(collecte_id)');
  lot.execute('CREATE INDEX collectes_etat ON collectes(etat)');
  await lot.commit(noResult: true);
}
