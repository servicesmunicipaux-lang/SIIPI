/// La définition JSON d'un formulaire de terrain (format `siipi-formulaire/1`),
/// telle que SIIPI la produit (`docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md`).
///
/// L'application ne lit jamais le XLSForm : seulement cette définition, figée
/// à la publication. Un format inconnu est refusé, jamais deviné.
library;

const String formatDefinition = 'siipi-formulaire/1';

class FormatInconnu implements Exception {
  FormatInconnu(this.format);
  final Object? format;
  @override
  String toString() =>
      'Format de formulaire « $format » inconnu de cette version de l\'application '
      '(attendu : $formatDefinition). Mettez l\'application à jour.';
}

/// `{ "fr": texte|null, "ar": texte|null }`.
class Libelle {
  const Libelle({this.fr, this.ar});

  final String? fr;
  final String? ar;

  static Libelle? lire(Object? json) {
    if (json == null) return null;
    if (json is String) return Libelle(fr: json);
    final m = json as Map<String, dynamic>;
    final fr = _nonVide(m['fr']);
    final ar = _nonVide(m['ar']);
    if (fr == null && ar == null) return null;
    return Libelle(fr: fr, ar: ar);
  }

  /// La langue de l'agent si elle est présente, sinon l'autre (§ 1).
  String dans(String langue) =>
      (langue == 'ar' ? (ar ?? fr) : (fr ?? ar)) ?? '';
}

String? _nonVide(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty ? null : s;
}

class Neutralisation {
  const Neutralisation({this.motifFr, this.motifAr, this.pointOuvert});
  final String? motifFr;
  final String? motifAr;
  final String? pointOuvert;
}

/// Types de nœuds de la définition (§ 2).
abstract final class TypeNoeud {
  static const groupe = 'groupe';
  static const repetition = 'repetition';
  static const texte = 'text';
  static const entier = 'integer';
  static const decimal = 'decimal';
  static const date = 'date';
  static const dateHeure = 'datetime';
  static const note = 'note';
  static const calcul = 'calculate';
  static const choixUnique = 'select_one';
  static const choixMultiple = 'select_multiple';
  static const choixFichier = 'select_one_from_file';
  static const image = 'image';
  static const audio = 'audio';
  static const geopoint = 'geopoint';
  static const geotrace = 'geotrace';
  static const debut = 'start';
  static const fin = 'end';
  static const jour = 'today';

  /// Remplis par l'application, jamais affichés.
  static const metadonnees = {debut, fin, jour};

  /// Les métadonnées qui désigneraient une personne : toujours neutralisées
  /// par le serveur ; l'application les ignore même si la marque manquait.
  static const metadonneesInterdites = {
    'start-geopoint',
    'username',
    'deviceid',
    'phonenumber',
    'audit',
  };
}

class NoeudFormulaire {
  NoeudFormulaire({
    required this.type,
    required this.nom,
    required this.ligne,
    this.role,
    this.libelle,
    this.indice,
    this.requis = false,
    this.messageRequis,
    this.relevant,
    this.contrainte,
    this.messageContrainte,
    this.calcul,
    this.filtreChoix,
    this.defaut,
    this.parametres = const {},
    this.liste,
    this.listeSiipi,
    this.fichier,
    this.neutralise,
    this.enfants = const [],
  });

  final String type;
  final String nom;
  final int ligne;
  final String? role;
  final Libelle? libelle;
  final Libelle? indice;
  final bool requis;
  final Libelle? messageRequis;
  final String? relevant;
  final String? contrainte;
  final Libelle? messageContrainte;
  final String? calcul;
  final String? filtreChoix;
  final String? defaut;
  final Map<String, String> parametres;
  final String? liste;
  final String? listeSiipi;
  final String? fichier;
  final Neutralisation? neutralise;
  final List<NoeudFormulaire> enfants;

  /// Le parent, posé à la lecture : la pertinence d'un groupe s'hérite.
  NoeudFormulaire? parent;

  bool get estGroupe => type == TypeNoeud.groupe;
  bool get estRepetition => type == TypeNoeud.repetition;
  bool get estConteneur => estGroupe || estRepetition;
  bool get estMetadonnee => TypeNoeud.metadonnees.contains(type);

  /// Neutralisé lui-même, ou dans un groupe neutralisé, ou métadonnée qui
  /// désignerait une personne (§ 8) : jamais affiché, collecté ni envoyé.
  bool get estNeutralise {
    if (neutralise != null) return true;
    if (TypeNoeud.metadonneesInterdites.contains(type)) return true;
    return parent?.estNeutralise ?? false;
  }

  /// La répétition qui contient ce nœud (une seule au plus, § 2).
  NoeudFormulaire? get repetition {
    var p = parent;
    while (p != null) {
      if (p.estRepetition) return p;
      p = p.parent;
    }
    return null;
  }

  /// Ce nœud reçoit-il une valeur saisie ou calculée ?
  bool get porteValeur =>
      !estConteneur && type != TypeNoeud.note && type != TypeNoeud.geotrace;

  /// Plus grand côté d'une photo, `max-pixels` (cadrage § 6 : 2048 par défaut).
  int get pixelsMax => int.tryParse(parametres['max-pixels'] ?? '') ?? 2048;

  static NoeudFormulaire lire(Map<String, dynamic> j) {
    final enfants = ((j['enfants'] as List?) ?? const [])
        .map((e) => NoeudFormulaire.lire(e as Map<String, dynamic>))
        .toList();
    final n = j['neutralise'] as Map<String, dynamic>?;
    final noeud = NoeudFormulaire(
      type: j['type'] as String,
      nom: j['nom'] as String,
      ligne: (j['ligne'] as num?)?.toInt() ?? 0,
      role: j['role'] as String?,
      libelle: Libelle.lire(j['libelle']),
      indice: Libelle.lire(j['indice']),
      requis: j['requis'] == true,
      messageRequis: Libelle.lire(j['message_requis']),
      relevant: _nonVide(j['relevant']),
      contrainte: _nonVide(j['contrainte']),
      messageContrainte: Libelle.lire(j['message_contrainte']),
      calcul: _nonVide(j['calcul']),
      filtreChoix: _nonVide(j['filtre_choix']),
      defaut: _nonVide(j['defaut']),
      parametres: ((j['parametres'] as Map?) ?? const {})
          .map((k, v) => MapEntry(k.toString(), v.toString())),
      liste: j['liste'] as String?,
      listeSiipi: j['liste_siipi'] as String?,
      fichier: j['fichier'] as String?,
      neutralise: n == null
          ? null
          : Neutralisation(
              motifFr: n['motif_fr'] as String?,
              motifAr: n['motif_ar'] as String?,
              pointOuvert: n['point_ouvert'] as String?,
            ),
      enfants: enfants,
    );
    for (final e in enfants) {
      e.parent = noeud;
    }
    return noeud;
  }
}

class Choix {
  const Choix({required this.nom, required this.libelle, this.colonnes = const {}});

  final String nom;
  final Libelle libelle;
  final Map<String, String> colonnes;

  static Choix lire(Map<String, dynamic> j) => Choix(
        nom: j['nom'].toString(),
        libelle: Libelle.lire(j['libelle']) ?? Libelle(fr: j['nom'].toString()),
        colonnes: ((j['colonnes'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
      );
}

/// Un fichier externe du formulaire et la liste SIIPI qui le sert (§ 4.1).
class FichierExterne {
  const FichierExterne({
    required this.fichier,
    required this.listeSiipi,
    required this.colonnes,
  });

  /// Tel que le formulaire le nomme : `engins.csv`.
  final String fichier;
  final String listeSiipi;

  /// Colonne du fichier → source : une colonne de la liste SIIPI, ou
  /// `commune:<champ>`, une valeur de la commune de l'agent.
  final Map<String, String> colonnes;

  /// Le nom employé par `pulldata` : le fichier sans `.csv`.
  String get nomPulldata =>
      fichier.toLowerCase().endsWith('.csv')
          ? fichier.substring(0, fichier.length - 4)
          : fichier;

  static FichierExterne lire(Map<String, dynamic> j) => FichierExterne(
        fichier: j['fichier'] as String,
        listeSiipi: j['liste_siipi'] as String,
        colonnes: ((j['colonnes'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), v.toString())),
      );
}

class ReglageTrace {
  const ReglageTrace({
    required this.question,
    required this.intervalleS,
    this.distanceM,
    this.intervalleParDefaut = false,
  });
  final String question;
  final int intervalleS;
  final num? distanceM;

  /// Vrai quand l'intervalle est la valeur par défaut de SIIPI (5 s), le
  /// formulaire n'en donnant aucun (`intervalle_origine` = `defaut`,
  /// `DEFINITION_FORMULAIRE.md` § 5) ; il part alors avec cette origine.
  final bool intervalleParDefaut;
}

/// L'engin DÉCRIT par le formulaire (décision du 30/11/2026,
/// `DEFINITION_FORMULAIRE.md` § 5.1) : la question du type d'engin et celle du
/// matricule. Sans engin choisi dans une liste, le trajet part avec l'engin
/// ainsi décrit : il est proposé à la commune, jamais désigné d'office.
class EnginDecrit {
  const EnginDecrit({required this.type, required this.matricule, this.groupe});

  final String type;
  final String matricule;

  /// Le groupe qui porte les deux questions ; nul : la racine.
  final String? groupe;

  static EnginDecrit? lire(Object? j) {
    if (j is! Map) return null;
    final type = j['type'];
    final matricule = j['matricule'];
    if (type is! String || matricule is! String) return null;
    return EnginDecrit(type: type, matricule: matricule, groupe: j['groupe'] as String?);
  }
}

class DefinitionFormulaire {
  DefinitionFormulaire({
    required this.id,
    required this.titre,
    required this.langueDefaut,
    required this.langues,
    required this.questions,
    required this.listes,
    required this.fichiers,
    required this.listesSiipi,
    this.trace,
    this.troncon,
    this.point,
    this.enginDecrit,
  }) {
    void indexer(List<NoeudFormulaire> noeuds) {
      for (final n in noeuds) {
        parNom[n.nom] = n;
        indexer(n.enfants);
      }
    }

    indexer(questions);
  }

  final String id;
  final Libelle titre;
  final String langueDefaut;
  final List<String> langues;
  final List<NoeudFormulaire> questions;
  final Map<String, List<Choix>> listes;
  final List<FichierExterne> fichiers;
  final List<String> listesSiipi;
  final ReglageTrace? trace;
  final String? troncon;
  final String? point;
  final EnginDecrit? enginDecrit;

  final Map<String, NoeudFormulaire> parNom = {};

  Iterable<NoeudFormulaire> get tousLesNoeuds sync* {
    Iterable<NoeudFormulaire> parcourir(List<NoeudFormulaire> l) sync* {
      for (final n in l) {
        yield n;
        yield* parcourir(n.enfants);
      }
    }

    yield* parcourir(questions);
  }

  FichierExterne? fichierPour({String? fichier, String? nomPulldata}) {
    for (final f in fichiers) {
      if (fichier != null && f.fichier == fichier) return f;
      if (nomPulldata != null &&
          (f.nomPulldata == nomPulldata || f.listeSiipi == nomPulldata)) {
        return f;
      }
    }
    return null;
  }

  static DefinitionFormulaire lire(Map<String, dynamic> j) {
    if (j['format'] != formatDefinition) throw FormatInconnu(j['format']);
    final f = j['formulaire'] as Map<String, dynamic>;
    final trace = j['trace'] as Map<String, dynamic>?;
    return DefinitionFormulaire(
      id: f['id'] as String,
      titre: Libelle.lire(f['titre']) ?? Libelle(fr: f['id'] as String),
      langueDefaut: (f['langue_defaut'] as String?) ?? 'fr',
      langues: ((f['langues'] as List?) ?? const ['fr']).cast<String>(),
      questions: ((j['questions'] as List?) ?? const [])
          .map((e) => NoeudFormulaire.lire(e as Map<String, dynamic>))
          .toList(),
      listes: ((j['listes'] as Map?) ?? const {}).map((k, v) => MapEntry(
          k.toString(),
          (v as List).map((c) => Choix.lire(c as Map<String, dynamic>)).toList())),
      fichiers: ((j['fichiers'] as List?) ?? const [])
          .map((e) => FichierExterne.lire(e as Map<String, dynamic>))
          .toList(),
      listesSiipi: ((j['listes_siipi'] as List?) ?? const [])
          .map((e) => (e as Map<String, dynamic>)['nom'] as String)
          .toList(),
      trace: trace == null
          ? null
          : ReglageTrace(
              question: trace['question'] as String,
              intervalleS: (trace['intervalle_s'] as num?)?.toInt() ?? 5,
              distanceM: trace['distance_m'] as num?,
              // Un intervalle absent est celui de SIIPI, même sans le champ.
              intervalleParDefaut: trace['intervalle_origine'] == 'defaut' || trace['intervalle_s'] == null,
            ),
      troncon: j['troncon'] as String?,
      point: j['point'] as String?,
      // Absent d'une définition antérieure au 30/11/2026 servie telle quelle :
      // aucun engin décrit, le comportement d'avant.
      enginDecrit: EnginDecrit.lire(j['engin_decrit']),
    );
  }
}
