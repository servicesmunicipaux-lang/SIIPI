/// Le moteur de formulaire : il tient les réponses d'une collecte et calcule,
/// à chaque saisie, ce qui s'affiche, ce qui se calcule, quels choix restent,
/// et ce qui empêche de terminer.
///
/// Il ne connaît ni l'écran ni la base : il prend une définition, des listes
/// locales et une horloge, et rend des réponses. C'est ce qui le rend
/// éprouvable sans téléphone (`test/moteur/`).
library;

import '../commun/horodatage.dart';
import 'definition.dart';
import 'expression/erreurs.dart';
import 'expression/evaluateur.dart';
import 'reponses.dart';

/// Les listes servies par SIIPI, telles que la dernière synchronisation les a
/// laissées sur le téléphone, et les valeurs de la commune de l'agent.
abstract interface class SourceListes {
  /// Les lignes d'une liste `siipi_…`, ou `null` si elle n'a jamais été
  /// téléchargée (ce qui n'est pas une liste vide).
  List<Map<String, String>>? lignes(String listeSiipi);

  /// Les valeurs de la commune de l'agent, pour les colonnes `commune:…`.
  Map<String, String> commune();
}

class SourceListesMemoire implements SourceListes {
  SourceListesMemoire({Map<String, List<Map<String, String>>>? listes, Map<String, String>? commune})
      : _listes = listes ?? {},
        _commune = commune ?? {};

  final Map<String, List<Map<String, String>>> _listes;
  final Map<String, String> _commune;

  @override
  List<Map<String, String>>? lignes(String listeSiipi) => _listes[listeSiipi];

  @override
  Map<String, String> commune() => _commune;
}

/// Le choix `autre` qu'ajoute l'application en fin de chaque liste servie
/// (`DEFINITION_FORMULAIRE.md` § 4).
const String choixAutre = 'autre';

/// La clé sous laquelle se garde, et part, ce que l'agent a écrit après
/// avoir choisi `autre` (`DEFINITION_FORMULAIRE.md` § 4 : « autre » ouvre une
/// saisie hors liste). `@` n'est jamais dans un nom XLSForm : la clé ne peut
/// pas heurter une question. Écrite dans `mobile/ECARTS_CONTRAT.md` § 2.
String cleAutre(String question) => '$question@autre';

/// Ce qui empêche une réponse d'être acceptée.
class Anomalie {
  const Anomalie({
    required this.question,
    required this.code,
    this.index,
    required this.nature,
    this.messageFormulaire,
    this.detail,
    this.troncon,
  });

  final String question;
  final int? index;

  /// Le rang du tronçon dont la question est à renseigner
  /// ([CodeAnomalie.tronconARenseigner]) ; nul sinon.
  final int? troncon;
  final CodeAnomalie code;
  final NatureAnomalie nature;

  /// Le message écrit par l'auteur du formulaire (`required_message`,
  /// `constraint_message`), déjà dans la langue de l'agent ; sinon l'écran
  /// dit le [code] avec les fichiers ARB.
  final String? messageFormulaire;

  /// L'erreur d'une expression illisible, pour le journal.
  final String? detail;

  @override
  String toString() => '$question${index == null ? '' : '#$index'} : ${messageFormulaire ?? code.name}';
}

enum NatureAnomalie { requise, contrainte, format, expression }

/// Ce que l'écran dit quand le formulaire n'a pas de message à lui.
enum CodeAnomalie {
  requise,
  entier,
  nombre,
  contrainte,
  contrainteIllisible,
  precisionAutre,
  trajetAbsent,

  /// Une question du groupe `troncon` d'un tronçon n'est pas acceptée (F4.7).
  tronconARenseigner,

  /// Le trajet a été enregistré, et l'engin n'est plus choisi : une trace
  /// appartient à la collecte et à son engin (cadrage F0 § 1.4).
  enginAbsent,

  /// Le trajet a été enregistré avec l'engin décrit (type et matricule,
  /// décision du 30/11/2026), et sa description n'est plus complète.
  enginDecritIncomplet,
}

class MoteurFormulaire {
  MoteurFormulaire({
    required this.definition,
    required this.listes,
    Horloge? horloge,
    this.langue = 'fr',
    Reponses? reponses,
    required this.nouvelId,
  })  : horloge = horloge ?? const HorlogeSysteme(),
        reponses = reponses ?? Reponses();

  final DefinitionFormulaire definition;
  final SourceListes listes;
  final Horloge horloge;
  String langue;
  final Reponses reponses;
  /// Tire l'identifiant d'une instance de répétition (UUID sur le téléphone).
  final String Function() nouvelId;

  /// Le libellé du choix `autre`, que l'écran pose depuis les fichiers ARB
  /// dans la langue de l'agent ; le moteur, sans écran, n'en écrit aucun.
  String libelleAutre = choixAutre;

  final Map<String, bool> _pertinence = {};

  /// Les expressions que le téléphone n'a pas su évaluer, pour l'écran et le
  /// journal : un formulaire publié a été contrôlé par SIIPI, c'est donc un
  /// écart à rapporter, jamais à taire.
  final Map<String, String> erreursExpressions = {};

  /// Les listes `siipi_…` employées et absentes du téléphone.
  final Set<String> listesManquantes = {};

  /// Le trajet (`geotrace` réservé) n'a pas de valeur dans les réponses : il
  /// vit dans la trace de la collecte (F4). Le contrôleur dit ici s'il a au
  /// moins un point fiable, pour qu'un trajet requis se contrôle comme une
  /// réponse requise.
  bool trajetEnregistre = false;

  // -------------------------------------------------------------------------
  // Valeurs
  // -------------------------------------------------------------------------

  String _cle(NoeudFormulaire n, int? index) =>
      n.repetition == null ? n.nom : '${n.nom}#$index';

  Map<String, String>? _porteur(NoeudFormulaire n, int? index) {
    final r = n.repetition;
    if (r == null) return reponses.racine;
    final inst = reponses.instances(r.nom);
    if (index == null || index < 0 || index >= inst.length) return null;
    return inst[index].valeurs;
  }

  /// La valeur enregistrée, pertinente ou non.
  String valeur(String nom, {int? index}) {
    final n = _noeud(nom);
    return _porteur(n, index)?[n.nom] ?? '';
  }

  /// La valeur telle que les expressions la voient : vide si la question
  /// n'est pas pertinente ou est neutralisée.
  String _valeurVue(NoeudFormulaire n, int? index) {
    if (n.estNeutralise) return '';
    if (!pertinent(n, index: index)) return '';
    return _porteur(n, index)?[n.nom] ?? '';
  }

  NoeudFormulaire _noeud(String nom) {
    final n = definition.parNom[nom];
    if (n == null) {
      throw ArgumentError('Question « $nom » absente du formulaire');
    }
    return n;
  }

  void _ecrire(NoeudFormulaire n, int? index, String? v) {
    final porteur = _porteur(n, index);
    if (porteur == null) return;
    if (v == null || v.isEmpty) {
      porteur.remove(n.nom);
    } else {
      porteur[n.nom] = v;
    }
  }

  /// La saisie de l'agent. Un élément neutralisé ne reçoit jamais rien.
  void repondre(String nom, String? v, {int? index}) {
    final n = _noeud(nom);
    if (n.estNeutralise || !n.porteValeur || n.type == TypeNoeud.calcul) {
      return;
    }
    _ecrire(n, index, v?.trim().isEmpty ?? true ? null : v);
    // La précision d'« autre » ne survit pas à un autre choix : elle
    // partirait sinon avec un engin de la liste.
    if (n.type == TypeNoeud.choixFichier && v != choixAutre) {
      _porteur(n, index)?.remove(cleAutre(n.nom));
    }
    recalculer();
  }

  /// Ce que l'agent a écrit après avoir choisi `autre`.
  String precisionAutre(String nom, {int? index}) => _porteurPrecision(_noeud(nom), index);

  /// Écrit la précision d'`autre` ; sans effet si `autre` n'est pas choisi.
  void preciserAutre(String nom, String? v, {int? index}) {
    final n = _noeud(nom);
    if (n.estNeutralise || n.type != TypeNoeud.choixFichier) return;
    final porteur = _porteur(n, index);
    if (porteur == null || porteur[n.nom] != choixAutre) return;
    if (v == null || v.trim().isEmpty) {
      porteur.remove(cleAutre(n.nom));
    } else {
      porteur[cleAutre(n.nom)] = v;
    }
  }

  // -------------------------------------------------------------------------
  // Démarrage, répétitions, fin
  // -------------------------------------------------------------------------

  /// Une collecte neuve : métadonnées et valeurs par défaut de la racine.
  /// Sur une collecte reprise, ne remplace rien de ce qui est déjà saisi.
  void demarrer() {
    final debut = horloge.maintenant();
    for (final n in definition.tousLesNoeuds) {
      if (n.estNeutralise || n.repetition != null) continue;
      if (n.type == TypeNoeud.debut && !reponses.racine.containsKey(n.nom)) {
        reponses.racine[n.nom] = instantAvecDecalage(debut);
      }
      if (n.type == TypeNoeud.jour && !reponses.racine.containsKey(n.nom)) {
        reponses.racine[n.nom] = jourTunis(debut);
      }
    }
    _appliquerDefauts(null, null);
    recalculer();
  }

  /// La fin de la saisie : la métadonnée `end`.
  void terminer() {
    for (final n in definition.tousLesNoeuds) {
      if (n.type == TypeNoeud.fin && !n.estNeutralise && n.repetition == null) {
        reponses.racine[n.nom] = instantAvecDecalage(horloge.maintenant());
      }
    }
    recalculer();
  }

  List<InstanceRepetition> instances(String repetition) =>
      reponses.instances(repetition);

  /// Ajoute une instance à un groupe répété, avec ses valeurs par défaut.
  int ajouterInstance(String repetition) {
    final r = _noeud(repetition);
    if (!r.estRepetition) throw ArgumentError('$repetition n\'est pas une répétition');
    final liste = reponses.instances(repetition);
    liste.add(InstanceRepetition(id: nouvelId()));
    final index = liste.length - 1;
    _appliquerDefauts(r, index);
    recalculer();
    return index;
  }

  void retirerInstance(String repetition, int index) {
    final liste = reponses.instances(repetition);
    if (index < 0 || index >= liste.length) return;
    liste.removeAt(index);
    recalculer();
  }

  static final RegExp _estExpression = RegExp(r'\$\{|[A-Za-z][\w:-]*\s*\(');

  void _appliquerDefauts(NoeudFormulaire? repetition, int? index) {
    for (final n in definition.tousLesNoeuds) {
      if (n.defaut == null || n.estNeutralise || !n.porteValeur) continue;
      if (n.type == TypeNoeud.calcul) continue;
      if (n.repetition != repetition) continue;
      final porteur = _porteur(n, index);
      if (porteur == null || porteur.containsKey(n.nom)) continue;
      String v;
      if (_estExpression.hasMatch(n.defaut!)) {
        v = _evaluerTexte(n.defaut!, n, index, cle: 'defaut:${n.nom}');
      } else {
        v = n.defaut!;
      }
      if (v.isNotEmpty) porteur[n.nom] = v;
    }
  }

  // -------------------------------------------------------------------------
  // Pertinence et calculs
  // -------------------------------------------------------------------------

  bool pertinent(NoeudFormulaire n, {int? index}) =>
      _pertinence[_cle(n, index)] ?? true;

  /// Recalcule pertinences et calculs jusqu'à ce que plus rien ne bouge : un
  /// calcul peut rendre pertinente une question dont dépend un autre calcul.
  void recalculer() {
    erreursExpressions.clear();
    listesManquantes.clear();
    for (var passe = 0; passe < 25; passe++) {
      var change = false;
      void visiter(List<NoeudFormulaire> noeuds, int? index) {
        for (final n in noeuds) {
          if (n.estNeutralise) continue;
          if (n.estRepetition) {
            final ok = _calculerPertinence(n, null);
            change |= _poserPertinence(n, null, ok);
            final nb = reponses.instances(n.nom).length;
            for (var i = 0; i < nb; i++) {
              visiter(n.enfants, i);
            }
            continue;
          }
          final ok = _calculerPertinence(n, index);
          change |= _poserPertinence(n, index, ok);
          if (n.type == TypeNoeud.calcul) {
            final avant = _porteur(n, index)?[n.nom] ?? '';
            final apres = ok ? _calculer(n, index) : '';
            if (avant != apres) {
              _ecrire(n, index, apres);
              change = true;
            }
          }
          if (n.estGroupe) visiter(n.enfants, index);
        }
      }

      visiter(definition.questions, null);
      if (!change) return;
    }
  }

  bool _poserPertinence(NoeudFormulaire n, int? index, bool ok) {
    final cle = _cle(n, index);
    final avant = _pertinence[cle];
    _pertinence[cle] = ok;
    return avant != ok;
  }

  bool _calculerPertinence(NoeudFormulaire n, int? index) {
    final p = n.parent;
    if (p != null) {
      // Les enfants d'une répétition héritent de la pertinence de la
      // répétition, posée à la racine.
      final indexParent = p.estRepetition ? null : index;
      if (!(_pertinence[_cle(p, indexParent)] ?? true)) return false;
    }
    if (n.relevant == null) return true;
    try {
      return evaluerBooleen(n.relevant!, _Contexte(this, n, index));
    } on ErreurExpression catch (e) {
      erreursExpressions['relevant:${_cle(n, index)}'] = e.toString();
      // Une condition illisible montre la question plutôt que de la cacher :
      // cacher ferait passer une réponse requise pour « sans objet ».
      return true;
    }
  }

  String _calculer(NoeudFormulaire n, int? index) {
    final v = _evaluer(n.calcul!, n, index, cle: 'calcul:${_cle(n, index)}');
    if (v == null) return '';
    // Un calcul qui ne donne pas de nombre ne donne rien : jamais « NaN »
    // enregistré comme une valeur.
    if (v is Nombre && (v.valeur.isNaN || v.valeur.isInfinite)) return '';
    if (v is Booleen) return v.valeur ? 'true' : 'false';
    return enTexte(v);
  }

  ValeurX? _evaluer(String expr, NoeudFormulaire n, int? index,
      {required String cle, Map<String, String>? ligne}) {
    try {
      return evaluer(expr, _Contexte(this, n, index, ligne: ligne));
    } on ErreurExpression catch (e) {
      erreursExpressions[cle] = e.toString();
      return null;
    }
  }

  /// La contrainte de [n] appliquée à [valeur] (« . ») plutôt qu'à sa réponse
  /// gardée : vrai sans contrainte, faux si elle n'est pas respectée ou ne se
  /// lit pas. Sert à l'engin décrit, dont le matricule se lit en chiffres
  /// latins (un clavier arabe écrit ١٢٣٤).
  bool respecteContrainte(NoeudFormulaire n, String valeur, {int? index}) {
    if (n.contrainte == null) return true;
    try {
      return enBooleen(evaluer(n.contrainte!, _Contexte(this, n, index, valeurPosee: valeur)));
    } on ErreurExpression {
      return false;
    }
  }

  String _evaluerTexte(String expr, NoeudFormulaire n, int? index, {required String cle}) {
    final v = _evaluer(expr, n, index, cle: cle);
    if (v == null) return '';
    if (v is Nombre && v.valeur.isNaN) return '';
    return enTexte(v);
  }

  // -------------------------------------------------------------------------
  // Affichage
  // -------------------------------------------------------------------------

  /// Ce que l'agent voit : pertinent, non neutralisé, ni calcul ni
  /// métadonnée.
  bool visible(NoeudFormulaire n, {int? index}) {
    if (n.estNeutralise || n.estMetadonnee || n.type == TypeNoeud.calcul) {
      return false;
    }
    if (n.estRepetition) return pertinent(n);
    return pertinent(n, index: index);
  }

  /// Un libellé, avec les `${nom}` remplacés par les valeurs.
  String texte(Libelle? libelle, NoeudFormulaire n, {int? index}) {
    if (libelle == null) return '';
    final brut = libelle.dans(langue);
    return brut.replaceAllMapped(RegExp(r'\$\{\s*([^}]+?)\s*\}'), (m) {
      try {
        final v = _Contexte(this, n, index).reference(m.group(1)!);
        return v is Ensemble ? v.valeurs.where((s) => s.isNotEmpty).join(', ') : enTexte(v);
      } on ErreurExpression {
        return '';
      }
    });
  }

  /// Les lignes d'un fichier externe, colonnes du fichier remplies depuis la
  /// liste SIIPI et la commune (§ 4.1).
  List<Map<String, String>>? lignesFichier(FichierExterne f) {
    final source = listes.lignes(f.listeSiipi);
    if (source == null) {
      listesManquantes.add(f.listeSiipi);
      return null;
    }
    final commune = listes.commune();
    return [
      for (final ligne in source)
        {
          for (final e in f.colonnes.entries)
            e.key: e.value.startsWith('commune:')
                ? commune[e.value.substring('commune:'.length)] ?? ''
                : ligne[e.value] ?? '',
        },
    ];
  }

  /// Les choix proposés, filtrés par `choice_filter` ; pour une liste servie
  /// par SIIPI, `autre` en dernier, jamais filtré.
  List<Choix> choix(NoeudFormulaire n, {int? index}) {
    List<Choix> tous;
    var servie = false;
    if (n.type == TypeNoeud.choixFichier) {
      final f = n.fichier == null ? null : definition.fichierPour(fichier: n.fichier);
      final lignes = f == null ? null : lignesFichier(f);
      if (lignes == null) return const [];
      servie = true;
      tous = [
        for (final l in lignes)
          Choix(
            nom: l['name'] ?? '',
            libelle: Libelle(fr: l['label'] ?? l['name'], ar: l['label_ar']),
            colonnes: l,
          ),
      ];
    } else {
      tous = definition.listes[n.liste] ?? const [];
    }
    var retenus = tous;
    if (n.filtreChoix != null) {
      retenus = [
        for (final c in tous)
          if (_garder(n, index, c)) c,
      ];
    }
    if (servie) {
      retenus = [...retenus, Choix(nom: choixAutre, libelle: Libelle(fr: libelleAutre, ar: libelleAutre))];
    }
    return retenus;
  }

  bool _garder(NoeudFormulaire n, int? index, Choix c) {
    final ligne = {'name': c.nom, 'label': c.libelle.fr ?? '', ...c.colonnes};
    final v = _evaluer(n.filtreChoix!, n, index,
        cle: 'filtre:${_cle(n, index)}', ligne: ligne);
    return v != null && enBooleen(v);
  }

  String libelleChoix(NoeudFormulaire n, String valeur, {int? index}) {
    if (valeur == choixAutre && n.type == TypeNoeud.choixFichier) {
      final precision = _porteurPrecision(n, index);
      return precision.isEmpty ? libelleAutre : '$libelleAutre : $precision';
    }
    for (final c in choix(n, index: index)) {
      if (c.nom == valeur) return c.libelle.dans(langue);
    }
    return valeur;
  }

  String _porteurPrecision(NoeudFormulaire n, int? index) => _porteur(n, index)?[cleAutre(n.nom)] ?? '';

  // -------------------------------------------------------------------------
  // Validation
  // -------------------------------------------------------------------------

  static final RegExp _entier = RegExp(r'^-?\d+$');

  Anomalie? anomalie(NoeudFormulaire n, {int? index}) {
    if (!visible(n, index: index) || !n.porteValeur) return null;
    final v = _porteur(n, index)?[n.nom] ?? '';
    if (v.isEmpty) {
      if (!n.requis) return null;
      return Anomalie(
        question: n.nom,
        index: index,
        nature: NatureAnomalie.requise,
        code: CodeAnomalie.requise,
        messageFormulaire: n.messageRequis?.dans(langue),
      );
    }
    // « Autre » sans dire quoi : l'engin vu sur le terrain serait perdu.
    if (n.type == TypeNoeud.choixFichier && v == choixAutre && _porteurPrecision(n, index).trim().isEmpty) {
      return Anomalie(
          question: n.nom, index: index, nature: NatureAnomalie.requise, code: CodeAnomalie.precisionAutre);
    }
    if (n.type == TypeNoeud.entier && !_entier.hasMatch(v)) {
      return Anomalie(question: n.nom, index: index, nature: NatureAnomalie.format, code: CodeAnomalie.entier);
    }
    if (n.type == TypeNoeud.decimal && texteEnNombre(v).isNaN) {
      return Anomalie(question: n.nom, index: index, nature: NatureAnomalie.format, code: CodeAnomalie.nombre);
    }
    if (n.contrainte != null) {
      final cle = 'contrainte:${_cle(n, index)}';
      final r = _evaluer(n.contrainte!, n, index, cle: cle);
      if (r == null) {
        return Anomalie(
            question: n.nom,
            index: index,
            nature: NatureAnomalie.expression,
            code: CodeAnomalie.contrainteIllisible,
            detail: erreursExpressions[cle]);
      }
      if (!enBooleen(r)) {
        return Anomalie(
          question: n.nom,
          index: index,
          nature: NatureAnomalie.contrainte,
          code: CodeAnomalie.contrainte,
          messageFormulaire: n.messageContrainte?.dans(langue),
        );
      }
    }
    return null;
  }

  /// Toutes les anomalies : une collecte n'est « terminée » que sans aucune.
  List<Anomalie> valider() {
    final resultat = <Anomalie>[];
    void visiter(List<NoeudFormulaire> noeuds, int? index) {
      for (final n in noeuds) {
        if (n.estNeutralise) continue;
        if (n.estRepetition) {
          if (!pertinent(n)) continue;
          for (var i = 0; i < reponses.instances(n.nom).length; i++) {
            visiter(n.enfants, i);
          }
          continue;
        }
        // Le groupe `troncon` se contrôle tronçon par tronçon, à la coupure
        // ([anomaliesGroupe]) : dans la racine, il est vide entre deux.
        if (n.estGroupe && n.nom == definition.troncon) continue;
        if (n.estGroupe) {
          if (pertinent(n, index: index)) visiter(n.enfants, index);
          continue;
        }
        if (n.type == TypeNoeud.geotrace) {
          if (n.requis && !trajetEnregistre && pertinent(n, index: index)) {
            resultat.add(Anomalie(
              question: n.nom,
              index: index,
              nature: NatureAnomalie.requise,
              code: CodeAnomalie.trajetAbsent,
              messageFormulaire: n.messageRequis?.dans(langue),
            ));
          }
          continue;
        }
        final a = anomalie(n, index: index);
        if (a != null) resultat.add(a);
      }
    }

    visiter(definition.questions, null);
    return resultat;
  }

  // -------------------------------------------------------------------------
  // Le groupe `troncon` (F4.7)
  // -------------------------------------------------------------------------

  Iterable<NoeudFormulaire> _questionsDuGroupe(String groupe) sync* {
    Iterable<NoeudFormulaire> parcourir(List<NoeudFormulaire> l) sync* {
      for (final n in l) {
        if (n.estNeutralise) continue;
        if (n.estConteneur) {
          yield* parcourir(n.enfants);
        } else if (n.porteValeur) {
          yield n;
        }
      }
    }

    yield* parcourir(_noeud(groupe).enfants);
  }

  /// Les réponses du groupe `troncon` posées pour un tronçon : elles quittent
  /// la racine (la racine reçoit celles du tronçon suivant) et partent avec
  /// leur tronçon. Seules les réponses pertinentes et non vides, comme à
  /// l'envoi.
  Map<String, String> extraireGroupe(String groupe) {
    final valeurs = <String, String>{};
    for (final n in _questionsDuGroupe(groupe)) {
      final v = reponses.racine[n.nom];
      if (v != null && v.isNotEmpty && pertinent(n)) {
        valeurs[n.nom] = v;
        final precision = reponses.racine[cleAutre(n.nom)];
        if (n.type == TypeNoeud.choixFichier && v == choixAutre && precision != null) {
          valeurs[cleAutre(n.nom)] = precision;
        }
      }
      reponses.racine.remove(n.nom);
      reponses.racine.remove(cleAutre(n.nom));
    }
    recalculer();
    return valeurs;
  }

  /// Remet dans la racine les réponses d'un tronçon, pour les corriger.
  void poserGroupe(String groupe, Map<String, String> valeurs) {
    for (final n in _questionsDuGroupe(groupe)) {
      reponses.racine.remove(n.nom);
      reponses.racine.remove(cleAutre(n.nom));
    }
    valeurs.forEach((k, v) => reponses.racine[k] = v);
    recalculer();
  }

  /// Les anomalies des seules questions du groupe.
  List<Anomalie> anomaliesGroupe(String groupe) => [
        for (final n in _questionsDuGroupe(groupe))
          ?anomalie(n),
      ];

  /// Les anomalies du groupe pour les réponses [valeurs] d'un tronçon déjà
  /// enregistré, sans toucher à ce que la racine porte : elle est rendue
  /// telle quelle après le contrôle.
  List<Anomalie> anomaliesGroupeAvec(String groupe, Map<String, String> valeurs) {
    final gardees = <String, String>{};
    for (final n in _questionsDuGroupe(groupe)) {
      for (final cle in [n.nom, cleAutre(n.nom)]) {
        final v = reponses.racine[cle];
        if (v != null) gardees[cle] = v;
      }
    }
    poserGroupe(groupe, valeurs);
    try {
      return anomaliesGroupe(groupe);
    } finally {
      poserGroupe(groupe, gardees);
    }
  }

  // -------------------------------------------------------------------------
  // Ce qui part vers SIIPI
  // -------------------------------------------------------------------------

  /// Les réponses envoyées : pertinentes, non neutralisées, non vides. Les
  /// calculs et les métadonnées en font partie, comme dans ODK.
  Map<String, dynamic> exporter() {
    final racine = <String, String>{};
    final repetitions = <String, List<Map<String, dynamic>>>{};
    void visiter(List<NoeudFormulaire> noeuds, int? index, Map<String, String> cible) {
      for (final n in noeuds) {
        if (n.estNeutralise) continue;
        // Le groupe `troncon` part tronçon par tronçon, avec la trace.
        if (n.nom == definition.troncon && n.estGroupe) continue;
        if (n.estRepetition) {
          if (!pertinent(n)) continue;
          final inst = reponses.instances(n.nom);
          repetitions[n.nom] = [
            for (var i = 0; i < inst.length; i++)
              () {
                final valeurs = <String, String>{};
                visiter(n.enfants, i, valeurs);
                return {'id': inst[i].id, 'rang': i + 1, 'reponses': valeurs};
              }(),
          ];
          continue;
        }
        if (!pertinent(n, index: index)) continue;
        if (n.estGroupe) {
          visiter(n.enfants, index, cible);
          continue;
        }
        if (!n.porteValeur) continue;
        final v = _porteur(n, index)?[n.nom];
        if (v != null && v.isNotEmpty) cible[n.nom] = v;
        if (n.type == TypeNoeud.choixFichier && v == choixAutre) {
          final precision = _porteurPrecision(n, index).trim();
          if (precision.isNotEmpty) cible[cleAutre(n.nom)] = precision;
        }
      }
    }

    visiter(definition.questions, null, racine);
    return {'reponses': racine, 'repetitions': repetitions};
  }

  /// Les médias que la collecte envoie : les valeurs des questions `image` et
  /// `audio` pertinentes. Un média remplacé ou devenu sans objet n'y est pas.
  Set<String> mediasRetenus() {
    final export = exporter();
    final noms = <String>{};
    void lire(Map<String, String> valeurs) {
      valeurs.forEach((nom, v) {
        final n = definition.parNom[nom];
        if (n != null && (n.type == TypeNoeud.image || n.type == TypeNoeud.audio)) {
          noms.add(v);
        }
      });
    }

    lire((export['reponses'] as Map).cast<String, String>());
    for (final l in (export['repetitions'] as Map).values) {
      for (final i in l as List) {
        lire(((i as Map)['reponses'] as Map).cast<String, String>());
      }
    }
    return noms;
  }
}

class _Contexte implements ContexteEvaluation {
  _Contexte(this.moteur, this.noeud, this.index, {this.ligne, this.valeurPosee});

  final MoteurFormulaire moteur;
  final NoeudFormulaire noeud;
  final int? index;
  final Map<String, String>? ligne;

  /// La valeur de « . » quand elle n'est pas la réponse gardée
  /// ([MoteurFormulaire.respecteContrainte]).
  final String? valeurPosee;

  DefinitionFormulaire get _def => moteur.definition;

  @override
  ValeurX reference(String nom) {
    final cible = _def.parNom[nom];
    if (cible == null) {
      throw ErreurExpression('\${$nom} ne désigne aucune question du formulaire', nom);
    }
    if (cible.estNeutralise) return const Texte('');
    if (cible.estRepetition) {
      return Ensemble([for (final i in moteur.reponses.instances(cible.nom)) i.id]);
    }
    final rep = cible.repetition;
    if (rep == null) return Texte(moteur._valeurVue(cible, null));
    if (index != null && noeud.repetition == rep) {
      return Texte(moteur._valeurVue(cible, index));
    }
    final nb = moteur.reponses.instances(rep.nom).length;
    return Ensemble([for (var i = 0; i < nb; i++) moteur._valeurVue(cible, i)]);
  }

  @override
  String valeurCourante() => valeurPosee ?? moteur._porteur(noeud, index)?[noeud.nom] ?? '';

  @override
  int? positionRepetition() => noeud.repetition == null || index == null ? null : index! + 1;

  @override
  ValeurX colonne(String nom) {
    final l = ligne;
    if (l == null) {
      throw ErreurExpression(
          'le nom « $nom » n\'est lu que dans un filtre de choix ; une question se désigne par \${$nom}',
          nom);
    }
    return Texte(l[nom] ?? '');
  }

  @override
  String pulldata(String fichier, String colonneRendue, String colonneCle, String valeur) {
    final f = _def.fichierPour(nomPulldata: fichier);
    if (f == null) {
      throw ErreurExpression('pulldata : « $fichier » n\'est pas une liste servie par SIIPI', fichier);
    }
    if (valeur.isEmpty || valeur == choixAutre) return '';
    final lignes = moteur.lignesFichier(f);
    if (lignes == null) return '';
    for (final l in lignes) {
      if (l[colonneCle] == valeur) return l[colonneRendue] ?? '';
    }
    return '';
  }

  @override
  String nomChoix(String valeur, String question) {
    if (valeur.isEmpty) return '';
    final q = _def.parNom[question];
    if (q == null) {
      throw ErreurExpression('jr:choice-name : \${$question} ne désigne aucune question', question);
    }
    if (q.type == TypeNoeud.choixFichier) {
      if (valeur == choixAutre) return moteur.libelleAutre;
      final f = q.fichier == null ? null : _def.fichierPour(fichier: q.fichier);
      final lignes = f == null ? null : moteur.lignesFichier(f);
      for (final l in lignes ?? const <Map<String, String>>[]) {
        if (l['name'] == valeur) return l['label'] ?? valeur;
      }
      return '';
    }
    for (final c in _def.listes[q.liste] ?? const <Choix>[]) {
      if (c.nom == valeur) return c.libelle.dans(moteur.langue);
    }
    return '';
  }

  @override
  String maintenant() => instantAvecDecalage(moteur.horloge.maintenant());
}
