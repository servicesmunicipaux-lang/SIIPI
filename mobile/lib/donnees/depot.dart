/// Les lectures et écritures de la base locale, en un seul endroit.
///
/// Trois règles y vivent, parce qu'elles ne doivent dépendre d'aucun écran :
/// rien ne part sans le choix de l'agent (une collecte terminée est « prête »,
/// elle n'entre dans la file d'envoi que par [Depot.demanderEnvoi]) ; une
/// collecte qui a commencé à partir ne se modifie plus ; et rien ne se purge
/// avant l'accusé de réception de SIIPI (collecte **et** médias).
library;

import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../commun/horodatage.dart';
import '../moteur/definition.dart';
import '../moteur/moteur_formulaire.dart';
import '../moteur/reponses.dart';
import 'base_locale.dart';

/// Durée de garde d'une collecte reçue, avant la purge du téléphone (cadrage
/// F0 § 6 : 7 jours après l'accusé de réception de la collecte et de ses
/// médias ; valeur de départ, à fixer avec la DSI).
const Duration gardeApresAccuse = Duration(days: 7);

/// Le nom du fichier GPX exporté d'une collecte : le jour et l'identifiant
/// entier de la collecte, jamais un nom d'agent. L'identifiant entier, et non
/// un préfixe : la purge retrouve l'export de cette collecte-là et d'aucune
/// autre.
String nomExportGpx(String jour, String collecteId) => 'trajet-$jour-$collecteId.gpx';

bool estExportGpx(String nomFichier, String collecteId) =>
    nomFichier.startsWith('trajet-') && nomFichier.endsWith('-$collecteId.gpx');

/// Pourquoi une collecte ne peut pas être faite, modifiée ou complétée. Un
/// code, pas une phrase : l'écran le dit dans la langue de l'agent (ARB).
enum MotifInterdiction {
  formulaireAbsent,
  collecteAbsente,
  nonModifiable,
  nonTerminable,
  dejaPartie,
  pasUnePhoto,
  photoTropLourde,
  collecteTropLourde,
}

class CollecteInterdite implements Exception {
  CollecteInterdite(this.motif, [this.detail]);
  final MotifInterdiction motif;

  /// Pour le journal seulement (identifiant, nom de question) ; jamais montré.
  final String? detail;
  @override
  String toString() => detail == null ? motif.name : '${motif.name} ($detail)';
}

/// Plafonds des médias (cadrage F0 § 6) : 8 Mo par photo, comme le plafond
/// général des fichiers de SIIPI ; 200 Mo de médias par collecte. Valeurs de
/// départ, à mesurer sur les téléphones relevés.
const int plafondPhoto = 8 * 1024 * 1024;
const int plafondMediasCollecte = 200 * 1024 * 1024;

/// Les seules listes que l'application garde. `siipi_personnel` est
/// réservée et n'est jamais servie : servie par erreur, elle ne serait pas
/// gardée (aucun nom de personne sur le téléphone).
const Set<String> listesAttendues = {'siipi_engins', 'siipi_circuits', 'siipi_points'};

class FormulaireLocal {
  const FormulaireLocal({
    required this.versionId,
    required this.formulaireId,
    required this.code,
    required this.numero,
    required this.titre,
    required this.enService,
  });

  final String versionId;
  final String formulaireId;
  final String code;
  final int numero;
  final Libelle titre;
  final bool enService;
}

class CollecteLocale {
  const CollecteLocale({
    required this.id,
    required this.versionId,
    required this.etat,
    required this.reponses,
    required this.creeLe,
    required this.modifieLe,
    this.envoi,
    this.questionCourante,
    this.termineeLe,
    this.donneesEnvoyeesLe,
    this.envoyeeLe,
    this.recueLe,
    this.tentatives = 0,
    this.derniereErreur,
  });

  final String id;
  final String versionId;
  final String etat;
  final Reponses reponses;
  final Map<String, dynamic>? envoi;
  final String? questionCourante;
  final String creeLe;
  final String modifieLe;
  final String? termineeLe;
  final String? donneesEnvoyeesLe;
  final String? envoyeeLe;
  final String? recueLe;
  final int tentatives;
  final String? derniereErreur;

  static CollecteLocale depuisLigne(Map<String, Object?> l) => CollecteLocale(
        id: l['id'] as String,
        versionId: l['version_id'] as String,
        etat: l['etat'] as String,
        reponses: Reponses.depuisJson(jsonDecode(l['reponses'] as String) as Map<String, dynamic>),
        envoi: l['envoi'] == null ? null : jsonDecode(l['envoi'] as String) as Map<String, dynamic>,
        questionCourante: l['question_courante'] as String?,
        creeLe: l['cree_le'] as String,
        modifieLe: l['modifie_le'] as String,
        termineeLe: l['terminee_le'] as String?,
        donneesEnvoyeesLe: l['donnees_envoyees_le'] as String?,
        envoyeeLe: l['envoyee_le'] as String?,
        recueLe: l['recue_le'] as String?,
        tentatives: (l['tentatives'] as int?) ?? 0,
        derniereErreur: l['derniere_erreur'] as String?,
      );
}

class MediaLocal {
  const MediaLocal({
    required this.id,
    required this.collecteId,
    required this.question,
    required this.nature,
    required this.typeMime,
    required this.chemin,
    required this.taille,
    required this.sha256,
    required this.octetsEnvoyes,
    required this.etat,
    required this.horodatage,
    this.instanceId,
    this.libre = false,
    this.refus,
  });

  final String id;
  final String collecteId;

  /// Le motif du refus de SIIPI (ses octets ne sont pas ce qu'ils disent) :
  /// le média ne se renvoie plus, et sa collecte reste sur le téléphone.
  final String? refus;

  /// La question dont il est la réponse ; nulle pour un objet libre (F5).
  final String? question;

  /// Un objet libre (F5) : il n'est la réponse d'aucune question.
  final bool libre;
  final String? instanceId;
  final String nature;
  final String typeMime;
  final String chemin;
  final int taille;
  final String sha256;
  final int octetsEnvoyes;
  final String etat;
  final String horodatage;

  /// Le nom porté par la réponse de la question : `<id>.<extension>`.
  String get nomFichier => '$id${_extension(typeMime)}';

  static MediaLocal depuisLigne(Map<String, Object?> l) => MediaLocal(
        id: l['id'] as String,
        collecteId: l['collecte_id'] as String,
        question: l['question'] as String?,
        instanceId: l['instance_id'] as String?,
        nature: l['nature'] as String,
        typeMime: l['type_mime'] as String,
        chemin: l['chemin'] as String,
        taille: l['taille'] as int,
        sha256: l['sha256'] as String,
        octetsEnvoyes: l['octets_envoyes'] as int,
        etat: l['etat'] as String,
        horodatage: l['horodatage'] as String,
        refus: l['refus'] as String?,
      );

  Map<String, dynamic> versDeclaration() => {
        'id': id,
        'collecte_id': collecteId,
        'question': question,
        'instance_id': instanceId,
        'nature': nature,
        'type_mime': typeMime,
        'taille': taille,
        'sha256': sha256,
        'horodatage': horodatage,
        'libre': libre,
      };
}

String _extension(String typeMime) => switch (typeMime) {
      'image/jpeg' => '.jpg',
      'image/png' => '.png',
      'audio/mp4' || 'audio/aac' => '.m4a',
      _ => '',
    };

class Depot {
  Depot(this.db, {Horloge? horloge}) : horloge = horloge ?? const HorlogeSysteme();

  final Database db;
  final Horloge horloge;

  /// Le dossier où l'agent exporte ses trajets en GPX (lisible par câble
  /// USB) ; la purge y efface l'export d'une collecte avec elle. Nul :
  /// aucun export à effacer.
  String? dossierExports;

  String get _maintenant => instantAvecDecalage(horloge.maintenant());

  // -------------------------------------------------------------------------
  // Paramètres
  // -------------------------------------------------------------------------

  Future<String?> parametre(String cle) async {
    final l = await db.query('parametres', where: 'cle = ?', whereArgs: [cle]);
    return l.isEmpty ? null : l.first['valeur'] as String?;
  }

  Future<void> poserParametre(String cle, String? valeur) async {
    if (valeur == null) {
      await db.delete('parametres', where: 'cle = ?', whereArgs: [cle]);
      return;
    }
    await db.insert('parametres', {'cle': cle, 'valeur': valeur},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // -------------------------------------------------------------------------
  // Formulaires et listes
  // -------------------------------------------------------------------------

  /// Les versions gardées telles que le serveur les sert aujourd'hui, qu'il est
  /// inutile de retélécharger. Une définition gardée par une application
  /// antérieure à la 0.7.0 ne porte pas le champ `engin_decrit` : le serveur l'y
  /// pose depuis le 30/11/2026, même sur une version publiée avant (le repérage
  /// est le sien, `definitionServie`). Sans la retélécharger, une copie
  /// communale de la version 1 du formulaire de la FNCT, synchronisée avant la
  /// mise à jour, garderait sa branche « Collecte depuis le terrain » sans
  /// trajet : le type et le matricule ne décriraient aucun engin.
  Future<Set<String>> versionsConnues() async => {
        for (final l in await db.query('formulaires', columns: ['version_id', 'definition']))
          if ((jsonDecode(l['definition'] as String) as Map<String, dynamic>).containsKey('engin_decrit'))
            l['version_id'] as String,
      };

  Future<void> enregistrerFormulaire({
    required String versionId,
    required String formulaireId,
    required String code,
    required int numero,
    required Libelle titre,
    required Map<String, dynamic> definition,
  }) async {
    // Lue avant d'être gardée : une définition illisible ne doit jamais
    // arriver jusqu'à l'agent.
    DefinitionFormulaire.lire(definition);
    final ligne = {
      'version_id': versionId,
      'formulaire_id': formulaireId,
      'code': code,
      'numero': numero,
      'titre_fr': titre.fr,
      'titre_ar': titre.ar,
      'definition': jsonEncode(definition),
      'en_service': 1,
      'telecharge_le': _maintenant,
    };
    // Une version déjà gardée se met à jour EN PLACE (définition retéléchargée,
    // voir versionsConnues) : un remplacement l'effacerait d'abord, et les
    // collectes qui s'y réfèrent tiennent à leur ligne.
    await db.transaction((t) async {
      final n = await t.update('formulaires', ligne, where: 'version_id = ?', whereArgs: [versionId]);
      if (n == 0) await t.insert('formulaires', ligne);
    });
  }

  /// Ce que le serveur ne sert plus n'est plus proposé pour une collecte
  /// nouvelle ; la ligne reste, une collecte commencée s'y réfère.
  Future<void> mettreEnService(Set<String> enService) async {
    await db.transaction((t) async {
      for (final l in await t.query('formulaires', columns: ['version_id'])) {
        final id = l['version_id'] as String;
        await t.update('formulaires', {'en_service': enService.contains(id) ? 1 : 0},
            where: 'version_id = ?', whereArgs: [id]);
      }
    });
  }

  Future<List<FormulaireLocal>> formulaires({bool enServiceSeulement = true}) async {
    final l = await db.query('formulaires',
        where: enServiceSeulement ? 'en_service = 1' : null, orderBy: 'code, numero');
    return [
      for (final f in l)
        FormulaireLocal(
          versionId: f['version_id'] as String,
          formulaireId: f['formulaire_id'] as String,
          code: f['code'] as String,
          numero: f['numero'] as int,
          titre: Libelle(fr: f['titre_fr'] as String?, ar: f['titre_ar'] as String?),
          enService: f['en_service'] == 1,
        ),
    ];
  }

  Future<DefinitionFormulaire> definition(String versionId) async {
    final l = await db.query('formulaires',
        columns: ['definition'], where: 'version_id = ?', whereArgs: [versionId]);
    if (l.isEmpty) {
      throw CollecteInterdite(MotifInterdiction.formulaireAbsent, versionId);
    }
    return DefinitionFormulaire.lire(
        jsonDecode(l.first['definition'] as String) as Map<String, dynamic>);
  }

  Future<String?> versionListe(String nom) async {
    final l = await db.query('listes', columns: ['version'], where: 'nom = ?', whereArgs: [nom]);
    return l.isEmpty ? null : l.first['version'] as String;
  }

  Future<void> enregistrerListe(String nom, String version, List<Map<String, String>> lignes) =>
      db.insert(
        'listes',
        {'nom': nom, 'version': version, 'lignes': jsonEncode(lignes), 'telecharge_le': _maintenant},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Retire les listes que le serveur ne sert plus : une liste retirée ne doit
  /// plus proposer ses engins ou ses circuits.
  Future<void> retirerListesSauf(Set<String> servies) async {
    for (final l in await db.query('listes', columns: ['nom'])) {
      final nom = l['nom'] as String;
      if (!servies.contains(nom)) await db.delete('listes', where: 'nom = ?', whereArgs: [nom]);
    }
  }

  /// Au changement de commune : rien de l'ancienne ne reste proposé. Les
  /// listes partent ; un formulaire qu'aucune collecte ne nomme part, les
  /// autres sortent du service ; la commune et la dernière synchronisation
  /// sont oubliées (une synchronisation est due avant toute collecte).
  Future<void> oublierCommune() async {
    await db.transaction((t) async {
      await t.delete('listes');
      await t.delete('formulaires',
          where: 'version_id NOT IN (SELECT DISTINCT version_id FROM collectes)');
      await t.update('formulaires', {'en_service': 0});
      await t.delete('parametres', where: "cle IN ('commune', 'derniere_synchro')");
    });
  }

  /// Les listes du téléphone et la commune de l'agent, pour le moteur.
  Future<SourceListes> sourceListes() async {
    final listes = <String, List<Map<String, String>>>{};
    for (final l in await db.query('listes')) {
      if (!listesAttendues.contains(l['nom'])) continue;
      listes[l['nom'] as String] = [
        for (final ligne in jsonDecode(l['lignes'] as String) as List)
          (ligne as Map).map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
      ];
    }
    final commune = <String, String>{};
    final brut = await parametre('commune');
    if (brut != null) {
      (jsonDecode(brut) as Map).forEach((k, v) {
        if (v != null) commune[k.toString()] = v.toString();
      });
    }
    return SourceListesMemoire(listes: listes, commune: commune);
  }

  // -------------------------------------------------------------------------
  // Collectes
  // -------------------------------------------------------------------------

  Future<void> creerCollecte(String id, String versionId, Reponses reponses) => db.insert('collectes', {
        'id': id,
        'version_id': versionId,
        'etat': EtatCollecte.brouillon,
        'reponses': jsonEncode(reponses.versJson()),
        'cree_le': _maintenant,
        'modifie_le': _maintenant,
      });

  Future<CollecteLocale?> collecte(String id) async {
    final l = await db.query('collectes', where: 'id = ?', whereArgs: [id]);
    return l.isEmpty ? null : CollecteLocale.depuisLigne(l.first);
  }

  Future<List<CollecteLocale>> collectes({List<String>? etats}) async {
    final l = await db.query(
      'collectes',
      where: etats == null ? null : 'etat IN (${List.filled(etats.length, '?').join(',')})',
      whereArgs: etats,
      orderBy: 'cree_le DESC',
    );
    return l.map(CollecteLocale.depuisLigne).toList();
  }

  /// Chaque saisie s'écrit tout de suite (F3.4) ; seule une collecte en
  /// brouillon se modifie.
  Future<void> enregistrerReponses(String id, Reponses reponses, {String? questionCourante}) async {
    final n = await db.update(
      'collectes',
      {
        'reponses': jsonEncode(reponses.versJson()),
        'question_courante': questionCourante,
        'modifie_le': _maintenant,
      },
      where: 'id = ? AND etat = ?',
      whereArgs: [id, EtatCollecte.brouillon],
    );
    if (n == 0) throw CollecteInterdite(MotifInterdiction.nonModifiable, id);
  }

  /// La collecte terminée reste sur le téléphone, **prête** : rien ne la
  /// pousse vers SIIPI tant que l'agent n'a pas choisi de l'envoyer.
  Future<void> terminerCollecte(String id, Reponses reponses, Map<String, dynamic> envoi) async {
    final n = await db.update(
      'collectes',
      {
        'etat': EtatCollecte.prete,
        'reponses': jsonEncode(reponses.versJson()),
        'envoi': jsonEncode(envoi),
        'terminee_le': _maintenant,
        'modifie_le': _maintenant,
        // Une collecte terminée de nouveau est une version corrigée : le
        // refus de la précédente ne la concerne plus, elle repart.
        'derniere_erreur': null,
        'tentatives': 0,
      },
      where: 'id = ? AND etat = ?',
      whereArgs: [id, EtatCollecte.brouillon],
    );
    if (n == 0) throw CollecteInterdite(MotifInterdiction.nonTerminable, id);
  }

  /// L'agent choisit d'envoyer une collecte prête : elle entre dans la file
  /// d'envoi, qui la pousse dès que le réseau le permet. Une collecte qui
  /// n'est plus prête (rouverte, déjà demandée) n'est pas touchée.
  Future<bool> demanderEnvoi(String id) async {
    final n = await db.update(
      'collectes',
      {'etat': EtatCollecte.terminee, 'modifie_le': _maintenant},
      where: 'id = ? AND etat = ?',
      whereArgs: [id, EtatCollecte.prete],
    );
    return n == 1;
  }

  /// « Envoyer tout » : toutes les collectes prêtes, en une transaction.
  /// Rend leur nombre.
  Future<int> demanderEnvoiDeTout() => db.update(
        'collectes',
        {'etat': EtatCollecte.terminee, 'modifie_le': _maintenant},
        where: 'etat = ?',
        whereArgs: [EtatCollecte.prete],
      );

  /// Les collectes prêtes qui attendent depuis plus de [depuisPlusDe] (le
  /// rappel de l'accueil) : un rappel, jamais un envoi.
  Future<int> pretesEnAttente({required Duration depuisPlusDe}) async {
    final limite = horloge.maintenant().subtract(depuisPlusDe);
    var n = 0;
    for (final c in await collectes(etats: [EtatCollecte.prete])) {
      final terminee = c.termineeLe == null ? null : DateTime.tryParse(c.termineeLe!);
      if (terminee != null && terminee.isBefore(limite)) n++;
    }
    return n;
  }

  /// Une collecte prête se modifie : elle redevient brouillon, sa trace, ses
  /// photos et ses objets libres avec elle. Une collecte dont l'envoi est
  /// demandé se rouvre aussi tant qu'aucun octet n'est parti (refusée par
  /// SIIPI, ou en attente du réseau). Une collecte partie, elle, ne se modifie
  /// plus sur le téléphone : la commune la corrige dans SIIPI (Relevés de
  /// terrain), qui garde le reçu.
  Future<void> rouvrirCollecte(String id) async {
    final n = await db.update(
      'collectes',
      {
        'etat': EtatCollecte.brouillon,
        'envoi': null,
        'terminee_le': null,
        'modifie_le': _maintenant,
        'derniere_erreur': null,
        'tentatives': 0,
      },
      where: 'id = ? AND etat IN (?, ?) AND donnees_envoyees_le IS NULL',
      whereArgs: [id, EtatCollecte.prete, EtatCollecte.terminee],
    );
    if (n == 0) throw CollecteInterdite(MotifInterdiction.dejaPartie, id);
  }

  /// Prend la collecte pour l'envoyer ; rend `false` si elle n'est plus à
  /// envoyer (rouverte entre-temps par l'agent, ou déjà partie). Une collecte
  /// déjà « en cours d'envoi » dont les données ne sont pas parties (envoi
  /// interrompu) se reprend.
  Future<bool> marquerEnCoursEnvoi(String id) async {
    final n = await db.update(
      'collectes',
      {'etat': EtatCollecte.enCoursEnvoi},
      where: 'id = ? AND etat IN (?, ?) AND donnees_envoyees_le IS NULL',
      whereArgs: [id, EtatCollecte.terminee, EtatCollecte.enCoursEnvoi],
    );
    return n == 1;
  }

  /// Gardée par l'état : une collecte rouverte pendant l'envoi n'est jamais
  /// marquée « données envoyées » (elle ne repartirait plus).
  Future<bool> marquerDonneesEnvoyees(String id) async {
    final n = await db.update(
      'collectes',
      {'donnees_envoyees_le': _maintenant, 'derniere_erreur': null},
      where: 'id = ? AND etat = ?',
      whereArgs: [id, EtatCollecte.enCoursEnvoi],
    );
    return n == 1;
  }

  Future<void> marquerEnvoyee(String id) => db.update(
        'collectes',
        {'etat': EtatCollecte.envoyee, 'envoyee_le': _maintenant},
        where: 'id = ? AND etat IN (?, ?)',
        whereArgs: [id, EtatCollecte.terminee, EtatCollecte.enCoursEnvoi],
      );

  Future<void> marquerRecue(String id) => db.update(
        'collectes',
        {'etat': EtatCollecte.recue, 'recue_le': _maintenant, 'derniere_erreur': null},
        where: 'id = ? AND etat = ?',
        whereArgs: [id, EtatCollecte.envoyee],
      );

  /// Données refusées par le serveur : la collecte redevient « terminée »
  /// (envoi demandé), la file ne la repousse pas telle quelle, et l'agent
  /// peut la rouvrir, la corriger d'après le motif, la terminer et l'envoyer.
  Future<void> revenirTerminee(String id) => db.update(
        'collectes',
        {'etat': EtatCollecte.terminee},
        where: 'id = ? AND etat = ? AND donnees_envoyees_le IS NULL',
        whereArgs: [id, EtatCollecte.enCoursEnvoi],
      );

  /// SIIPI dit qu'il lui manque des médias que le téléphone croyait partis :
  /// ils repartent (le serveur dira d'où reprendre), la collecte aussi. Un
  /// média refusé ne repart pas : le renvoyer ne changerait rien.
  Future<void> reprendreMedias(String collecteId, List<String> mediaIds) async {
    await db.transaction((t) async {
      for (final id in mediaIds) {
        await t.update('medias', {'etat': EtatMedia.enAttente},
            where: 'id = ? AND collecte_id = ? AND refus IS NULL', whereArgs: [id, collecteId]);
        await t.update('objets_libres', {'etat': EtatMedia.enAttente},
            where: 'id = ? AND collecte_id = ? AND chemin IS NOT NULL AND refus IS NULL', whereArgs: [id, collecteId]);
      }
      await t.update('collectes', {'etat': EtatCollecte.enCoursEnvoi, 'envoyee_le': null},
          where: 'id = ? AND etat = ?', whereArgs: [collecteId, EtatCollecte.envoyee]);
    });
  }

  /// SIIPI a refusé ce média (422 : ses octets ne sont pas ce qu'ils disent,
  /// ou il n'est pas celui que la collecte a déclaré). Il ne se renvoie plus ;
  /// son fichier reste sur le téléphone avec sa collecte, jamais purgée.
  Future<void> refuserMedia(String id, String motif) async {
    final n = await db.update('medias', {'refus': motif}, where: 'id = ?', whereArgs: [id]);
    if (n == 0) await db.update('objets_libres', {'refus': motif}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> noterErreur(String id, String erreur) => db.rawUpdate(
        'UPDATE collectes SET tentatives = tentatives + 1, derniere_erreur = ? WHERE id = ?',
        [erreur, id],
      );

  // -------------------------------------------------------------------------
  // Médias
  // -------------------------------------------------------------------------

  Future<void> ajouterMedia(MediaLocal m) => db.insert('medias', {
        'id': m.id,
        'collecte_id': m.collecteId,
        'question': m.question,
        'instance_id': m.instanceId,
        'nature': m.nature,
        'type_mime': m.typeMime,
        'chemin': m.chemin,
        'taille': m.taille,
        'sha256': m.sha256,
        'octets_envoyes': 0,
        'etat': EtatMedia.enAttente,
        'cree_le': _maintenant,
        'horodatage': m.horodatage,
      });

  Future<List<MediaLocal>> medias(String collecteId) async =>
      (await db.query('medias', where: 'collecte_id = ?', whereArgs: [collecteId], orderBy: 'cree_le'))
          .map(MediaLocal.depuisLigne)
          .toList();

  /// Un média d'une question ou un objet libre (F5) : l'identifiant n'est que
  /// dans l'une des deux tables.
  Future<void> avancerMedia(String id, int octetsEnvoyes, {required int taille}) async {
    final valeurs = {
      'octets_envoyes': octetsEnvoyes,
      'etat': octetsEnvoyes >= taille ? EtatMedia.envoye : EtatMedia.enCours,
    };
    final n = await db.update('medias', valeurs, where: 'id = ?', whereArgs: [id]);
    if (n == 0) await db.update('objets_libres', valeurs, where: 'id = ?', whereArgs: [id]);
  }

  /// Tous les fichiers que la collecte envoie : ceux des questions, puis ceux
  /// des objets libres (F5), déclarés et envoyés de la même façon.
  Future<List<MediaLocal>> mediasAEnvoyer(String collecteId) async {
    final libres = (await db.query('objets_libres',
            where: 'collecte_id = ? AND chemin IS NOT NULL', whereArgs: [collecteId], orderBy: 'horodatage, cree_le'))
        .map((l) => MediaLocal(
              id: l['id'] as String,
              collecteId: collecteId,
              question: null,
              libre: true,
              nature: l['nature'] as String,
              typeMime: l['type_mime'] as String,
              chemin: l['chemin'] as String,
              taille: l['taille'] as int,
              sha256: l['sha256'] as String,
              octetsEnvoyes: l['octets_envoyes'] as int,
              etat: l['etat'] as String,
              horodatage: l['horodatage'] as String,
              refus: l['refus'] as String?,
            ));
    return [...await medias(collecteId), ...libres];
  }

  /// Retire les médias d'un brouillon qu'aucune réponse ne nomme plus (photo
  /// reprise, question devenue sans objet). Ils n'ont jamais quitté le
  /// téléphone : ce n'est pas une donnée collectée qui s'efface.
  Future<void> retirerMediasNonRetenus(String collecteId, Set<String> nomsRetenus) async {
    final c = await collecte(collecteId);
    if (c == null || c.donneesEnvoyeesLe != null) return;
    for (final m in await medias(collecteId)) {
      if (nomsRetenus.contains(m.nomFichier)) continue;
      await db.delete('medias', where: 'id = ?', whereArgs: [m.id]);
      await _effacerFichier(m.chemin);
    }
  }

  // -------------------------------------------------------------------------
  // Purge
  // -------------------------------------------------------------------------

  /// Ne purge que ce que SIIPI a accusé reçu, collecte et médias, depuis
  /// plus de [gardeApresAccuse]. Rend le nombre de collectes purgées.
  Future<int> purger() async {
    final limite = horloge.maintenant().subtract(gardeApresAccuse);
    var purgees = 0;
    for (final c in await collectes(etats: [EtatCollecte.recue])) {
      final recue = c.recueLe == null ? null : DateTime.tryParse(c.recueLe!);
      if (recue == null || recue.isAfter(limite)) continue;
      // Les objets libres comptent comme les médias : un fichier pas encore
      // parti retient toute la collecte.
      final ms = await mediasAEnvoyer(c.id);
      if (ms.any((m) => m.etat != EtatMedia.envoye)) continue;
      await db.transaction((t) async {
        await t.delete('medias', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('objets_libres', where: 'collecte_id = ?', whereArgs: [c.id]);
        // La trace part avec sa collecte, après le même accusé de réception.
        await t.delete('points_poses', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('points_trace', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('troncons', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('pauses_trace', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('traces', where: 'collecte_id = ?', whereArgs: [c.id]);
        await t.delete('collectes', where: 'id = ? AND etat = ?', whereArgs: [c.id, EtatCollecte.recue]);
      });
      for (final m in ms) {
        await _effacerFichier(m.chemin);
      }
      // Le GPX exporté porte les positions de la tournée hors de la base
      // privée : il ne survit pas à sa collecte (déclaration INPDP en
      // attente, cadrage F0, point ouvert 3).
      await _effacerExportsGpx(c.id);
      purgees++;
    }
    return purgees;
  }

  Future<void> _effacerExportsGpx(String collecteId) async {
    final d = dossierExports;
    if (d == null) return;
    final dossier = Directory(d);
    if (!await dossier.exists()) return;
    await for (final f in dossier.list()) {
      final nom = f.uri.pathSegments.isEmpty ? '' : f.uri.pathSegments.last;
      if (f is File && estExportGpx(nom, collecteId)) await f.delete();
    }
  }

  Future<void> _effacerFichier(String chemin) async {
    final f = File(chemin);
    if (await f.exists()) await f.delete();
  }
}
