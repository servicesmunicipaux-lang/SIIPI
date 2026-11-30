/// Une collecte en cours de saisie : le moteur, et l'écriture immédiate de
/// chaque réponse dans la base locale (F3.4).
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:path/path.dart' as p;

import '../appareil/capture_objets.dart';
import '../appareil/photo.dart';
import '../appareil/position.dart';
import '../commun/horodatage.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../donnees/depot_objets.dart';
import '../moteur/definition.dart';
import '../moteur/moteur_formulaire.dart';
import '../objets/objet_libre.dart';
import '../trace/decoupage.dart';
import '../trace/enregistreur_trace.dart';
import '../trace/reglage_trace.dart';
import '../trace/registre_traces.dart';

const String formatCollecte = 'siipi-collecte/1';

/// La photo en cours de prise (collecte, question, instance), gardée avant
/// d'ouvrir l'appareil photo : si Android tue l'application pendant la prise
/// de vue, la photo retrouvée au redémarrage sait où aller.
const String clePhotoEnAttente = 'photo_en_attente';

/// L'objet libre en cours de prise (photo, vidéo, son : identifiant, nature,
/// instant, position, tronçon, rang, collecte, chemin), gardé avant d'ouvrir
/// l'appareil photo ou le micro, pour la même raison que [clePhotoEnAttente].
const String cleObjetEnAttente = 'objet_libre_en_attente';

/// Ce que le démarrage a retrouvé d'une prise interrompue par Android.
class PrisesRetrouvees {
  const PrisesRetrouvees({required this.photoQuestion, this.objet});

  /// La photo d'une question a rejoint sa question.
  final bool photoQuestion;

  /// L'objet libre rattaché à sa collecte ; nul s'il n'y en avait pas, ou
  /// s'il n'a pas pu l'être (son fichier est alors effacé).
  final ObjetLibre? objet;
}

/// La position de la carte au-delà de laquelle un point n'est pas posé : le
/// GPS perdu depuis plus longtemps, le point tomberait où l'agent n'est plus.
/// Valeur de départ, à mesurer sur les téléphones relevés.
const Duration agePositionMax = Duration(seconds: 30);

/// L'engin de la collecte, vu par la trace : une session sans engin ne trace
/// pas (cadrage F0 § 1.4, variante B du point ouvert 1).
enum EtatEngin {
  /// Un engin de la liste servie (`siipi_engins`) est choisi.
  designe,

  /// « Autre » avec sa précision : l'engin est proposé, la trace permise.
  propose,

  /// L'engin est DÉCRIT (décision du 30/11/2026) : le formulaire porte une
  /// question du type d'engin et une du matricule (`definition.enginDecrit`),
  /// pertinentes, le type est choisi (« Autre » compris) et le matricule saisi
  /// en chiffres. Aucune liste n'est montrée : l'engin part proposé, la
  /// commune le rattache à un engin de son registre (Relevés de terrain) —
  /// jamais d'office. C'est la branche « Collecte depuis le terrain » du
  /// formulaire de la FNCT (version 1).
  decrit,

  /// Aucun engin : la liste est pertinente et rien n'y est choisi, la
  /// description est incomplète, ou rien n'est pertinent du tout.
  manquant,

  /// Le formulaire n'a aucune question sur la liste des engins.
  aucuneQuestion,
}

class ControleurCollecte extends ChangeNotifier {
  ControleurCollecte._({
    required this.depot,
    required this.collecteId,
    required this.versionId,
    required this.moteur,
    required this.dossierMedias,
    required this.nouvelId,
    required this.etat,
    this.questionCourante,
  });

  final Depot depot;
  final String collecteId;
  final String versionId;
  final MoteurFormulaire moteur;
  final String dossierMedias;
  final String Function() nouvelId;
  String etat;

  /// Où l'agent en était : une collecte interrompue se reprend là.
  String? questionCourante;

  /// Plafonds des médias ; des champs, pour que les tests les éprouvent sans
  /// écrire 200 Mo sur le disque.
  int plafondPhotoOctets = plafondPhoto;
  int plafondCollecteOctets = plafondMediasCollecte;

  DefinitionFormulaire get definition => moteur.definition;
  bool get modifiable => etat == EtatCollecte.brouillon;

  /// La trace de la collecte (F4) : nulle tant que l'écran ne l'a pas
  /// branchée, ou si le formulaire n'a ni trajet ni points.
  EnregistreurTrace? trace;

  /// Branche la trace, prise au registre (un seul enregistreur par
  /// collecte, qui survit à l'écran).
  Future<void> brancherTrace(RegistreTraces registre) async {
    if (trace != null || (definition.trace == null && definition.point == null)) return;
    final e = await registre.ouvrir(depot: depot, collecteId: collecteId, nouvelId: nouvelId);
    trace = e;
    e.addListener(_traceChangee);
    moteur.trajetEnregistre = e.pointsFiables.isNotEmpty;
    notifyListeners();
  }

  /// Le panneau ne se recompose pas à chaque point de trace (la carte, elle,
  /// écoute la trace) : seulement quand le trajet devient « enregistré ».
  void _traceChangee() {
    final avant = moteur.trajetEnregistre;
    moteur.trajetEnregistre = trace?.pointsFiables.isNotEmpty ?? false;
    if (avant != moteur.trajetEnregistre) notifyListeners();
  }

  @override
  void dispose() {
    // L'enregistreur n'est pas fermé : il appartient au registre, et la trace
    // continue quand l'agent quitte l'écran.
    trace?.removeListener(_traceChangee);
    objetsLibres.dispose();
    super.dispose();
  }

  Iterable<NoeudFormulaire> get _questionsEngin => definition.tousLesNoeuds.where((n) =>
      !n.estNeutralise &&
      n.repetition == null &&
      n.type == TypeNoeud.choixFichier &&
      (n.listeSiipi == 'siipi_engins' ||
          (n.fichier != null && definition.fichierPour(fichier: n.fichier)?.listeSiipi == 'siipi_engins')));

  /// Les deux questions qui décrivent l'engin (`definition.enginDecrit`),
  /// quand le formulaire en porte et qu'elles sont posées à cet endroit de la
  /// collecte (leur branche choisie) ; nul sinon.
  ({NoeudFormulaire type, NoeudFormulaire matricule})? get _descriptionPosee {
    final d = definition.enginDecrit;
    if (d == null) return null;
    final type = definition.parNom[d.type];
    final matricule = definition.parNom[d.matricule];
    if (type == null || matricule == null || type.estNeutralise || matricule.estNeutralise) return null;
    if (!moteur.pertinent(type) || !moteur.pertinent(matricule)) return null;
    return (type: type, matricule: matricule);
  }

  /// Ce qui manque à l'engin décrit pour que le trajet parte ; nul s'il est
  /// complet, ou si la description n'est pas posée. Le serveur applique la
  /// même règle (`API_TERRAIN.md` § 2.2).
  MotifTraceInterdite? get _manqueDescription {
    final d = _descriptionPosee;
    if (d == null) return null;
    final type = moteur.valeur(d.type.nom).trim();
    final matricule = chiffresLatins(moteur.valeur(d.matricule.nom).trim());
    if (type.isEmpty && matricule.isEmpty) return MotifTraceInterdite.enginDecritSansTypeNiMatricule;
    if (type.isEmpty) return MotifTraceInterdite.enginDecritSansType;
    if (matricule.isEmpty) return MotifTraceInterdite.enginDecritSansMatricule;
    if (!_chiffresMatricule.hasMatch(matricule)) return MotifTraceInterdite.enginDecritMatriculeIllisible;
    // « Saisi » au sens du formulaire : sa contrainte tient (la version 1 de la
    // FNCT exige 4 à 6 chiffres). Sans elle, le trajet partirait au premier
    // chiffre tapé, et la commune recevrait à rattacher tous les engins dont
    // l'immatriculation finit par ce chiffre. Le serveur ne lit pas les
    // contraintes XLSForm : c'est au téléphone de la tenir.
    if (!moteur.respecteContrainte(d.matricule, matricule)) return MotifTraceInterdite.enginDecritMatriculeHorsContrainte;
    return null;
  }

  static final RegExp _chiffresMatricule = RegExp(r'^[0-9]{1,12}$');

  /// Les chiffres arabes orientaux (٠ à ٩) ramenés aux chiffres latins : un
  /// clavier arabe les écrit, le registre les lit en latin.
  static String chiffresLatins(String t) =>
      t.replaceAllMapped(RegExp('[٠-٩]'), (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0x0660 + 0x30));

  EtatEngin get enginPourTrace {
    final questions = _questionsEngin.toList();
    if (questions.isEmpty && definition.enginDecrit == null) return EtatEngin.aucuneQuestion;
    // Un engin choisi dans une liste l'emporte toujours sur sa description.
    for (final n in questions.where((n) => moteur.pertinent(n))) {
      final v = moteur.valeur(n.nom);
      if (v == choixAutre && moteur.precisionAutre(n.nom).trim().isNotEmpty) return EtatEngin.propose;
      if (v.isNotEmpty && v != choixAutre) return EtatEngin.designe;
    }
    if (_descriptionPosee != null && _manqueDescription == null) return EtatEngin.decrit;
    return EtatEngin.manquant;
  }

  /// Pourquoi le trajet ne part pas, quand l'engin manque : ce qui manque à
  /// sa description si elle est posée, sinon l'engin à choisir.
  MotifTraceInterdite get _motifEnginManquant => _manqueDescription ?? MotifTraceInterdite.sansEngin;

  /// Lance le trajet, ou le reprend (pause, collecte rouverte).
  Future<void> demarrerTrace({ReglageEnregistrement? reglage}) async {
    _verifierModifiable();
    final e = trace;
    if (definition.trace == null || e == null) throw const TraceInterdite(MotifTraceInterdite.sansTrajet);
    switch (enginPourTrace) {
      case EtatEngin.aucuneQuestion:
        throw const TraceInterdite(MotifTraceInterdite.formulaireSansEngin);
      case EtatEngin.manquant:
        throw TraceInterdite(_motifEnginManquant);
      case EtatEngin.designe:
      case EtatEngin.propose:
      case EtatEngin.decrit:
        break;
    }
    if (e.etat == null) {
      await e.demarrer(choisi: reglage);
    } else {
      await e.reprendre();
    }
  }

  Future<void> mettreTraceEnPause() async {
    _verifierModifiable();
    await trace?.mettreEnPause();
  }

  /// Pose un point à la position donnée (F4.8) : une instance nouvelle de la
  /// répétition des points, son `geopoint` rempli, rattachée au tronçon
  /// ouvert. Rend l'indice de l'instance.
  Future<int> poserPoint(PositionMesuree position) async {
    _verifierModifiable();
    final rep = definition.point;
    if (rep == null) throw const TraceInterdite(MotifTraceInterdite.sansPoints);
    if (moteur.horloge.maintenant().difference(position.horodatage) > agePositionMax) {
      throw const TraceInterdite(MotifTraceInterdite.positionPerimee);
    }
    final index = await ajouterInstance(rep);
    final geo = _premierGeopoint(definition.parNom[rep]!);
    if (geo != null) await repondre(geo.nom, position.enReponse(), index: index);
    await trace?.enregistrerPointPose(
      instanceId: moteur.instances(rep)[index].id,
      latitude: position.latitude,
      longitude: position.longitude,
      instant: position.horodatage,
      precisionM: position.precision,
    );
    return index;
  }

  /// La première question `geopoint` de la répétition des points.
  NoeudFormulaire? questionPositionDuPoint() {
    final rep = definition.point;
    return rep == null ? null : _premierGeopoint(definition.parNom[rep]!);
  }

  static NoeudFormulaire? _premierGeopoint(NoeudFormulaire n) {
    for (final e in n.enfants) {
      if (e.estNeutralise) continue;
      if (e.type == TypeNoeud.geopoint) return e;
      if (e.estGroupe) {
        final g = _premierGeopoint(e);
        if (g != null) return g;
      }
    }
    return null;
  }

  /// « Couper ici » (F4.7) : ferme le tronçon, et pose les questions du
  /// groupe `troncon` s'il existe. Rend le tronçon fermé.
  Future<Troncon> couperIci() async {
    _verifierModifiable();
    final e = trace;
    if (e == null) throw const CoupureImpossible(MotifCoupure.aucunTronconOuvert);
    final ferme = await e.couperIci();
    if (definition.troncon != null) await ouvrirSaisieTroncon(ferme.id);
    return ferme;
  }

  /// Corrige une coupure après coup (F4.7).
  Future<void> corrigerCoupure(int k, int nouveauRangFin) async {
    _verifierModifiable();
    await trace?.corrigerCoupure(k, nouveauRangFin);
    // Les objets libres traversés ont changé de tronçon avec la coupure.
    await chargerObjetsLibres();
  }

  /// Les questions du groupe `troncon` d'un tronçon passent dans la racine
  /// des réponses, le temps que l'agent les donne ou les corrige.
  Future<void> ouvrirSaisieTroncon(String tronconId) async {
    _verifierModifiable();
    final e = trace;
    final groupe = definition.troncon;
    if (e == null || groupe == null) return;
    // Déjà en saisie (la feuille fermée d'un glissement, puis rouverte) : ses
    // réponses sont dans la racine, pas encore sur le tronçon. Les y reposer
    // depuis le tronçon les effacerait, photos comprises.
    if (e.tronconEnSaisie == tronconId) {
      notifyListeners();
      return;
    }
    if (e.tronconEnSaisie != null) await enregistrerTroncon();
    final t = e.troncons.where((x) => x.id == tronconId).firstOrNull;
    if (t == null) return;
    moteur.poserGroupe(groupe, t.reponses ?? const {});
    await e.marquerEnSaisie(tronconId);
    notifyListeners();
    await _enregistrer(groupe);
  }

  /// Les réponses du groupe `troncon` partent sur leur tronçon.
  Future<void> enregistrerTroncon() async {
    final e = trace;
    final groupe = definition.troncon;
    final id = e?.tronconEnSaisie;
    if (e == null || groupe == null || id == null) return;
    final valeurs = moteur.extraireGroupe(groupe);
    await e.poserReponsesTroncon(id, valeurs);
    await e.marquerEnSaisie(null);
    notifyListeners();
    await _enregistrer(null);
  }

  /// Le tronçon dont les questions restent à poser avant de terminer : le
  /// dernier, qui n'a pas eu de « Couper ici », s'il a des points et aucune
  /// réponse. Nul sinon, ou si le formulaire n'a pas de groupe `troncon`.
  Troncon? tronconAPoserAvantFin() {
    final e = trace;
    if (e == null || e.etat == null || definition.troncon == null || e.troncons.isEmpty) return null;
    final dernier = e.troncons.last;
    if (dernier.reponses != null || e.tronconEnSaisie == dernier.id) return null;
    if (dernier.ouvert && dernier.rangDebut > e.dernierRang) return null;
    return dernier;
  }

  /// Ce que la trace empêche : l'engin effacé après le départ, une réponse
  /// d'un tronçon qui ne passe pas (requise, contrainte…), contrôlée sur les
  /// réponses enregistrées de chaque tronçon.
  List<Anomalie> _anomaliesTrace() {
    final e = trace;
    if (e == null || e.etat == null) return const [];
    final resultat = <Anomalie>[];
    final engin = enginPourTrace;
    if (engin == EtatEngin.manquant || engin == EtatEngin.aucuneQuestion) {
      final description = _descriptionPosee;
      final manque = _manqueDescription;
      resultat.add(manque != null && description != null
          // L'engin décrit, incomplet : l'anomalie mène à la question qui manque.
          ? Anomalie(
              question: manque == MotifTraceInterdite.enginDecritSansType ||
                      manque == MotifTraceInterdite.enginDecritSansTypeNiMatricule
                  ? description.type.nom
                  : description.matricule.nom,
              code: CodeAnomalie.enginDecritIncomplet,
              nature: NatureAnomalie.requise,
            )
          : Anomalie(
              question: _questionsEngin.firstOrNull?.nom ?? definition.trace?.question ?? '',
              code: CodeAnomalie.enginAbsent,
              nature: NatureAnomalie.requise,
            ));
    }
    final groupe = definition.troncon;
    if (groupe == null) return resultat;
    for (final t in e.troncons) {
      // Un dernier tronçon vide (coupé juste avant la fin) ne part pas.
      if (t.ouvert && t.rangDebut > e.dernierRang && t.reponses == null) continue;
      for (final a in moteur.anomaliesGroupeAvec(groupe, t.reponses ?? const {})) {
        resultat.add(Anomalie(
          question: a.question,
          code: CodeAnomalie.tronconARenseigner,
          nature: a.nature,
          troncon: t.rang,
          detail: a.code.name,
        ));
      }
    }
    return resultat;
  }

  /// Les médias que la collecte envoie, ceux des tronçons compris.
  Set<String> _mediasRetenus() => {
        ...moteur.mediasRetenus(),
        for (final t in trace?.troncons ?? const <Troncon>[]) ...?t.reponses?.values,
      };

  static Future<ControleurCollecte> nouvelle({
    required Depot depot,
    required String versionId,
    required String dossierMedias,
    required String Function() nouvelId,
    Horloge? horloge,
    String langue = 'fr',
  }) async {
    final definition = await depot.definition(versionId);
    final moteur = MoteurFormulaire(
      definition: definition,
      listes: await depot.sourceListes(),
      horloge: horloge ?? depot.horloge,
      langue: langue,
      nouvelId: nouvelId,
    )..demarrer();
    final id = nouvelId();
    await depot.creerCollecte(id, versionId, moteur.reponses);
    return ControleurCollecte._(
      depot: depot,
      collecteId: id,
      versionId: versionId,
      moteur: moteur,
      dossierMedias: dossierMedias,
      nouvelId: nouvelId,
      etat: EtatCollecte.brouillon,
    );
  }

  static Future<ControleurCollecte> reprendre({
    required Depot depot,
    required String collecteId,
    required String dossierMedias,
    required String Function() nouvelId,
    Horloge? horloge,
    String langue = 'fr',
  }) async {
    final c = await depot.collecte(collecteId);
    if (c == null) throw CollecteInterdite(MotifInterdiction.collecteAbsente, collecteId);
    final moteur = MoteurFormulaire(
      definition: await depot.definition(c.versionId),
      listes: await depot.sourceListes(),
      horloge: horloge ?? depot.horloge,
      langue: langue,
      reponses: c.reponses,
      nouvelId: nouvelId,
    );
    if (c.etat == EtatCollecte.brouillon) {
      moteur.demarrer();
    } else {
      moteur.recalculer();
    }
    final repris = ControleurCollecte._(
      depot: depot,
      collecteId: c.id,
      versionId: c.versionId,
      moteur: moteur,
      dossierMedias: dossierMedias,
      nouvelId: nouvelId,
      etat: c.etat,
      questionCourante: c.questionCourante,
    );
    await repris.chargerObjetsLibres();
    return repris;
  }

  /// La langue de l'agent, et le libellé d'« autre » tiré des fichiers ARB.
  void changerLangue(String langue, {String? libelleAutre}) {
    moteur.langue = langue;
    if (libelleAutre != null) moteur.libelleAutre = libelleAutre;
    notifyListeners();
  }

  Future<void> _enregistrer(String? question) async {
    questionCourante = question ?? questionCourante;
    await depot.enregistrerReponses(collecteId, moteur.reponses, questionCourante: questionCourante);
  }

  void _verifierModifiable() {
    if (!modifiable) throw CollecteInterdite(MotifInterdiction.nonModifiable, collecteId);
  }

  Future<void> repondre(String nom, String? valeur, {int? index}) async {
    _verifierModifiable();
    moteur.repondre(nom, valeur, index: index);
    notifyListeners();
    await _enregistrer(nom);
  }

  /// La saisie hors liste qui suit le choix `autre`.
  Future<void> preciserAutre(String nom, String? valeur, {int? index}) async {
    _verifierModifiable();
    moteur.preciserAutre(nom, valeur, index: index);
    notifyListeners();
    await _enregistrer(nom);
  }

  Future<int> ajouterInstance(String repetition) async {
    _verifierModifiable();
    final i = moteur.ajouterInstance(repetition);
    notifyListeners();
    await _enregistrer(repetition);
    return i;
  }

  Future<void> retirerInstance(String repetition, int index) async {
    _verifierModifiable();
    moteur.retirerInstance(repetition, index);
    notifyListeners();
    await _enregistrer(repetition);
    if (repetition == definition.point) {
      await trace?.retirerPointsPosesSauf({for (final i in moteur.instances(repetition)) i.id});
    }
  }

  /// Garde une photo dans le dossier privé de l'application, la rattache à
  /// la collecte et à sa question, et la pose comme réponse.
  Future<void> ajouterPhoto(String nom, List<int> octets, {int? index, String typeMime = 'image/jpeg'}) async {
    _verifierModifiable();
    final n = _questionPhoto(nom);
    if (octets.length > plafondPhotoOctets) {
      throw CollecteInterdite(MotifInterdiction.photoTropLourde, '$nom : ${octets.length} octets');
    }
    // Le total des médias que la collecte enverrait, la photo remplacée de
    // cette question exceptée.
    final retenus = moteur.mediasRetenus();
    final remplacee = moteur.valeur(nom, index: index);
    // Les objets libres comptent dans le plafond de la collecte (F5).
    var total = octets.length + await depot.octetsObjetsLibres(collecteId);
    for (final m in await depot.medias(collecteId)) {
      if (retenus.contains(m.nomFichier) && m.nomFichier != remplacee) total += m.taille;
    }
    if (total > plafondCollecteOctets) {
      throw CollecteInterdite(MotifInterdiction.collecteTropLourde, '$total octets');
    }
    final id = nouvelId();
    final media = MediaLocal(
      id: id,
      collecteId: collecteId,
      question: nom,
      instanceId: index == null || n.repetition == null
          ? null
          : moteur.instances(n.repetition!.nom)[index].id,
      nature: 'photo',
      typeMime: typeMime,
      chemin: '',
      taille: octets.length,
      sha256: sha256.convert(octets).toString(),
      octetsEnvoyes: 0,
      etat: EtatMedia.enAttente,
      horodatage: instantAvecDecalage(moteur.horloge.maintenant()),
    );
    await Directory(dossierMedias).create(recursive: true);
    final chemin = p.join(dossierMedias, media.nomFichier);
    await File(chemin).writeAsBytes(octets, flush: true);
    await depot.ajouterMedia(MediaLocal(
      id: media.id,
      collecteId: media.collecteId,
      question: media.question,
      instanceId: media.instanceId,
      nature: media.nature,
      typeMime: media.typeMime,
      chemin: chemin,
      taille: media.taille,
      sha256: media.sha256,
      octetsEnvoyes: 0,
      etat: EtatMedia.enAttente,
      horodatage: media.horodatage,
    ));
    await repondre(nom, media.nomFichier, index: index);
  }

  NoeudFormulaire _questionPhoto(String nom) {
    final n = definition.parNom[nom];
    if (n == null || n.type != TypeNoeud.image || n.estNeutralise) {
      throw CollecteInterdite(MotifInterdiction.pasUnePhoto, nom);
    }
    return n;
  }

  /// Ouvre l'appareil photo pour une question `image`, après avoir noté où
  /// la photo doit aller (voir [recupererPhotoPerdue]).
  Future<void> prendrePhoto(CapturePhoto photo, String nom, {int? index}) async {
    _verifierModifiable();
    final n = _questionPhoto(nom);
    await depot.poserParametre(
        clePhotoEnAttente, jsonEncode({'collecte': collecteId, 'question': nom, 'index': index}));
    try {
      final octets = await photo.prendre(pixelsMax: n.pixelsMax);
      if (octets == null) return;
      await ajouterPhoto(nom, octets, index: index);
    } finally {
      await depot.poserParametre(clePhotoEnAttente, null);
    }
  }

  /// Au démarrage : Android a pu tuer l'application pendant une prise — la
  /// photo d'une question, ou la photo, la vidéo ou le son d'un objet libre.
  /// Ce que l'appareil a rendu (`image_picker`, `retrieveLostData` ; le
  /// fichier du son, que `MainActivity` arrête et garde) rejoint la prise
  /// notée avant l'ouverture de l'appareil, si sa collecte est encore un
  /// brouillon et qu'il tient dans les plafonds ; sinon il est effacé du
  /// téléphone, jamais laissé orphelin.
  static Future<PrisesRetrouvees> recupererPrisesPerdues({
    required Depot depot,
    required CapturePhoto photo,
    required String dossierMedias,
    required String Function() nouvelId,
  }) async {
    final marquePhoto = await depot.parametre(clePhotoEnAttente);
    final marqueObjet = await depot.parametre(cleObjetEnAttente);
    // Toujours lue, même sans marque : la plateforme la garde sinon jusqu'à
    // la prise suivante.
    PrisePerdue? perdue;
    try {
      perdue = await photo.recupererPerdue();
    } on Object catch (e) {
      debugPrint('Prise perdue illisible : $e');
    }
    if (marquePhoto != null) await depot.poserParametre(clePhotoEnAttente, null);
    if (marqueObjet != null) await depot.poserParametre(cleObjetEnAttente, null);

    var photoQuestion = false;
    if (marquePhoto != null && perdue != null && !perdue.video) {
      try {
        final j = jsonDecode(marquePhoto) as Map<String, dynamic>;
        final c = await reprendre(
            depot: depot, collecteId: j['collecte'] as String, dossierMedias: dossierMedias, nouvelId: nouvelId);
        if (c.modifiable) {
          await c.ajouterPhoto(j['question'] as String, perdue.octets!, index: (j['index'] as num?)?.toInt());
          photoQuestion = true;
        }
      } on Object catch (e) {
        debugPrint('Photo retrouvée non rattachée : $e');
      }
      perdue = null;
    }

    ObjetLibre? objet;
    String? fichierEnTrop = perdue?.chemin;
    if (marqueObjet != null) {
      PriseObjet? prise;
      String? collecteId;
      try {
        final j = jsonDecode(marqueObjet) as Map<String, dynamic>;
        prise = PriseObjet.depuisMarque(j);
        collecteId = j['collecte'] as String?;
      } on Object catch (e) {
        debugPrint('Marque d\'objet libre illisible : $e');
      }
      // Le fichier que la prise a laissé : celui du son (écrit au chemin de
      // la prise), ou celui que l'appareil photo a rendu.
      FichierCapture? fichier;
      if (prise != null) {
        switch (prise.nature) {
          case NatureObjet.son:
            final c = prise.chemin;
            if (c != null && await File(c).exists()) fichier = FichierCapture(chemin: c, typeMime: 'audio/mp4');
          case NatureObjet.video:
            if (perdue != null && perdue.video) {
              fichier = FichierCapture(chemin: perdue.chemin!, typeMime: typeMimeVideo(perdue.chemin!) ?? '');
              fichierEnTrop = null;
            }
          case NatureObjet.photo:
            if (perdue != null && !perdue.video && prise.chemin != null) {
              await Directory(dossierMedias).create(recursive: true);
              await File(prise.chemin!).writeAsBytes(perdue.octets!, flush: true);
              fichier = FichierCapture(chemin: prise.chemin!, typeMime: 'image/jpeg');
            }
          case NatureObjet.note:
            break;
        }
      }
      if (fichier != null && prise != null && collecteId != null) {
        try {
          final c = await reprendre(depot: depot, collecteId: collecteId, dossierMedias: dossierMedias, nouvelId: nouvelId);
          // `garderFichier` refuse une collecte figée et efface le fichier
          // refusé.
          objet = await c.garderFichier(prise, fichier);
        } on Object catch (e) {
          debugPrint('Objet libre retrouvé non rattaché : $e');
        }
        final f = File(fichier.chemin);
        if (objet == null && await f.exists()) await f.delete();
      }
    }
    // Une vidéo rendue sans marque qui l'attende n'a nulle part où aller.
    if (fichierEnTrop != null && await File(fichierEnTrop).exists()) await File(fichierEnTrop).delete();
    return PrisesRetrouvees(photoQuestion: photoQuestion, objet: objet);
  }

  // -------------------------------------------------------------------------
  // Objets libres (F5)
  // -------------------------------------------------------------------------

  /// Les objets libres de la collecte. La carte les écoute elle-même : un
  /// objet pris ne recompose pas le panneau des questions.
  final ValueNotifier<List<ObjetLibre>> objetsLibres = ValueNotifier(const []);

  /// Plafonds des objets libres ; un champ, pour que les tests les éprouvent
  /// sans écrire 50 Mo sur le disque. Le plafond de la collecte entière est
  /// [plafondCollecteOctets], commun aux questions et aux objets libres.
  PlafondsObjets plafondsObjets = const PlafondsObjets();

  /// Ce dont un son ou une vidéo peut dépasser sa durée plafond : l'appareil
  /// s'arrête lui-même au plafond, et sa mesure déborde de quelques
  /// millisecondes. Au-delà, l'objet est refusé.
  static const Duration toleranceDuree = Duration(seconds: 1);

  Future<void> chargerObjetsLibres() async {
    objetsLibres.value = List.unmodifiable(await depot.objetsLibres(collecteId));
  }

  /// Ouvre la prise d'un objet libre : son identifiant, son instant, sa
  /// position et sa place dans la trace sont ceux du moment où l'agent a
  /// appuyé — pas de la fin d'un son de deux minutes, pendant lequel il a pu
  /// marcher ou couper le tronçon. Une position de plus de 30 s n'est pas
  /// prise : l'objet est gardé sans position, jamais placé où l'agent n'est
  /// plus.
  Future<PriseObjet> ouvrirPrise(NatureObjet nature, {PositionMesuree? position}) async {
    _verifierObjetPossible();
    final instant = moteur.horloge.maintenant();
    final recente = position != null && instant.difference(position.horodatage) <= agePositionMax;
    final situation = await trace?.situer();
    final id = nouvelId();
    return PriseObjet(
      id: id,
      nature: nature,
      horodatage: instantAvecDecalage(instant),
      position: recente
          ? PositionObjet(
              latitude: position.latitude,
              longitude: position.longitude,
              altitude: position.altitude,
              precisionM: position.precision,
            )
          : null,
      situation: situation,
      chemin: nature.aUnFichier ? p.join(dossierMedias, 'prise_$id${_extensionPrise(nature)}') : null,
    );
  }

  /// Des octets en mégaoctets, pour le message de l'agent ; jamais 0 pour un
  /// plafond de moins d'un mégaoctet (les tests en posent de tout petits).
  static int _mo(int octets) => octets < 1024 * 1024 ? 1 : octets ~/ (1024 * 1024);

  static String _extensionPrise(NatureObjet n) => switch (n) {
        NatureObjet.son => '.m4a',
        NatureObjet.photo => '.jpg',
        NatureObjet.video => '.mp4',
        NatureObjet.note => '',
      };

  void _verifierObjetPossible() {
    if (!modifiable) throw const ObjetRefuse(MotifObjetRefuse.collecteFigee);
  }

  /// Une note écrite : non vide, 2 000 caractères au plus.
  Future<ObjetLibre> garderNote(PriseObjet prise, String texte) async {
    _verifierObjetPossible();
    final propre = texte.trim();
    if (propre.isEmpty) throw const ObjetRefuse(MotifObjetRefuse.noteVide);
    // Comptée en caractères affichés (graphèmes), comme le compteur du champ
    // de saisie : compter les points de code refuserait une note arabe
    // voyellée (harakat) ou ornée d'émojis que l'écran disait conforme.
    final longueur = propre.characters.length;
    if (longueur > plafondsObjets.noteCaracteres) {
      throw ObjetRefuse(MotifObjetRefuse.noteTropLongue, '$longueur caractères', plafondsObjets.noteCaracteres);
    }
    return _garder(prise, texte: propre);
  }

  /// Un fichier pris par l'appareil (son, photo, vidéo) : contrôlé contre ses
  /// plafonds **avant** d'être gardé ; refusé, il est effacé du téléphone.
  /// [source] est déplacé dans le dossier des médias de l'application.
  Future<ObjetLibre> garderFichier(PriseObjet prise, FichierCapture source) async {
    final f = File(source.chemin);
    String? destination;
    try {
      _verifierObjetPossible();
      final n = prise.nature;
      if (!n.aUnFichier || !await f.exists()) throw const ObjetRefuse(MotifObjetRefuse.fichierIllisible);
      // Un type inconnu, ou qui n'est pas celui de la nature, est refusé :
      // jamais un fichier gardé sans extension ni sous un type deviné.
      final extension = extensionObjet(source.typeMime);
      if (extension == null || !typeAccepte(n, source.typeMime)) {
        throw ObjetRefuse(MotifObjetRefuse.fichierIllisible, 'type ${source.typeMime}');
      }
      final taille = await f.length();
      if (taille == 0) throw const ObjetRefuse(MotifObjetRefuse.fichierIllisible);
      final octetsMax = plafondsObjets.octetsMax(n)!;
      if (taille > octetsMax) throw ObjetRefuse(MotifObjetRefuse.tropLourd, '$taille octets', _mo(octetsMax));
      final dureeMax = plafondsObjets.dureeMax(n);
      final duree = source.duree;
      if (dureeMax != null && duree != null && duree > dureeMax + toleranceDuree) {
        throw ObjetRefuse(MotifObjetRefuse.tropLong, '${duree.inMilliseconds} ms', dureeMax.inSeconds);
      }
      var total = taille + await depot.octetsObjetsLibres(collecteId);
      final retenus = _mediasRetenus();
      for (final m in await depot.medias(collecteId)) {
        if (retenus.contains(m.nomFichier)) total += m.taille;
      }
      if (total > plafondCollecteOctets) {
        throw ObjetRefuse(MotifObjetRefuse.collecteTropLourde, '$total octets', _mo(plafondCollecteOctets));
      }
      await Directory(dossierMedias).create(recursive: true);
      final cible = p.join(dossierMedias, '${prise.id}$extension');
      destination = cible;
      if (!p.equals(f.path, cible)) {
        try {
          await f.rename(cible);
        } on FileSystemException {
          // Un autre volume (le cache de l'appareil photo) : copie, puis
          // l'original part.
          await f.copy(cible);
          await f.delete();
        }
      }
      final empreinte = await sha256.bind(File(cible).openRead()).first;
      return await _garder(
        prise,
        typeMime: source.typeMime,
        chemin: cible,
        taille: taille,
        sha256: empreinte.toString(),
        dureeS: duree == null ? null : duree.inMilliseconds / 1000,
      );
    } on Object {
      // Refusé ou en échec, où que soit le fichier : à son chemin d'origine,
      // ou déjà déplacé dans le dossier des médias (la base a pu refuser la
      // garde après le déplacement). Rien ne reste orphelin sur le téléphone.
      if (await f.exists()) await f.delete();
      final d = destination;
      if (d != null && await File(d).exists()) await File(d).delete();
      rethrow;
    }
  }

  /// Note la prise avant d'ouvrir l'appareil photo ou le micro (voir
  /// [recupererPrisesPerdues]).
  Future<void> _marquerPrise(PriseObjet prise) =>
      depot.poserParametre(cleObjetEnAttente, jsonEncode(prise.versMarque(collecteId)));

  Future<void> _effacerMarque() => depot.poserParametre(cleObjetEnAttente, null);

  /// Une photo libre : l'appareil photo, 2048 pixels au plus grand côté.
  /// Rend `null` si l'agent a renoncé.
  Future<ObjetLibre?> prendrePhotoLibre(CapturePhoto photo, PriseObjet prise) async {
    _verifierObjetPossible();
    await _marquerPrise(prise);
    try {
      final octets = await photo.prendre(pixelsMax: plafondsObjets.photoPixels);
      if (octets == null) return null;
      if (octets.length > plafondsObjets.photoOctets) {
        throw ObjetRefuse(MotifObjetRefuse.tropLourd, '${octets.length} octets', _mo(plafondsObjets.photoOctets));
      }
      await Directory(dossierMedias).create(recursive: true);
      final chemin = prise.chemin!;
      await File(chemin).writeAsBytes(octets, flush: true);
      return await garderFichier(prise, FichierCapture(chemin: chemin, typeMime: 'image/jpeg'));
    } finally {
      await _effacerMarque();
    }
  }

  /// Une vidéo libre : l'appareil photo, borné à 30 s. Rend `null` si l'agent
  /// a renoncé.
  Future<ObjetLibre?> prendreVideoLibre(CaptureVideo video, PriseObjet prise) async {
    _verifierObjetPossible();
    await _marquerPrise(prise);
    try {
      final f = await video.prendre(dureeMax: plafondsObjets.videoDuree);
      if (f == null) return null;
      return await garderFichier(prise, f);
    } finally {
      await _effacerMarque();
    }
  }

  /// Le son commence : le micro écrit au chemin de la prise, et s'arrête seul
  /// à 120 s ou à 8 Mo. La prise est notée avant : si Android détruit
  /// l'application pendant le son, `MainActivity` l'arrête et garde le
  /// fichier, que le démarrage rattache à sa collecte.
  Future<void> commencerSon(EnregistreurSon son, PriseObjet prise) async {
    _verifierObjetPossible();
    if (!await son.autorisation()) throw const ObjetRefuse(MotifObjetRefuse.microRefuse);
    await Directory(dossierMedias).create(recursive: true);
    await _marquerPrise(prise);
    try {
      await son.demarrer(
        chemin: prise.chemin!,
        dureeMax: plafondsObjets.sonDuree,
        octetsMax: plafondsObjets.sonOctets,
      );
    } on Object {
      await _effacerMarque();
      rethrow;
    }
  }

  /// Le son s'arrête et se garde. Rend `null` si rien n'a été enregistré.
  Future<ObjetLibre?> terminerSon(EnregistreurSon son, PriseObjet prise) async {
    try {
      final s = await son.arreter();
      if (s == null) return null;
      return await garderFichier(prise, FichierCapture(chemin: s.chemin, typeMime: 'audio/mp4', duree: s.duree));
    } finally {
      await _effacerMarque();
    }
  }

  /// L'agent renonce au son (« Annuler », retour, feuille fermée) : le micro
  /// s'arrête et le fichier est effacé.
  Future<void> abandonnerSon(EnregistreurSon son) async {
    try {
      await son.abandonner();
    } finally {
      await _effacerMarque();
    }
  }

  Future<ObjetLibre> _garder(
    PriseObjet prise, {
    String? texte,
    String? typeMime,
    String? chemin,
    int? taille,
    String? sha256,
    double? dureeS,
  }) async {
    final o = ObjetLibre(
      id: prise.id,
      collecteId: collecteId,
      nature: prise.nature,
      horodatage: prise.horodatage,
      position: prise.position,
      tronconId: prise.situation?.tronconId,
      tronconPrise: prise.situation?.tronconId,
      rangTrace: prise.situation?.rangTrace,
      texte: texte,
      typeMime: typeMime,
      chemin: chemin,
      taille: taille,
      sha256: sha256,
      dureeS: dureeS,
    );
    await depot.ajouterObjetLibre(o);
    await chargerObjetsLibres();
    return o;
  }

  /// Retire un objet pris par erreur, tant que la collecte est un brouillon.
  Future<void> retirerObjetLibre(String id) async {
    _verifierObjetPossible();
    await depot.retirerObjetLibre(collecteId, id);
    await chargerObjetsLibres();
  }

  /// Le numéro du tronçon d'un objet libre, pour la fiche ; nul hors trace.
  int? rangTronconObjet(ObjetLibre o) => trace?.troncons.where((t) => t.id == o.tronconId).firstOrNull?.rang;

  /// Le chemin local d'une photo donnée en réponse, pour l'afficher.
  Future<String?> cheminMedia(String nomFichier) async {
    for (final m in await depot.medias(collecteId)) {
      if (m.nomFichier == nomFichier) return m.chemin;
    }
    return null;
  }

  /// Termine la collecte si rien ne l'en empêche ; sinon rend les anomalies,
  /// et la collecte reste un brouillon.
  Future<List<Anomalie>> terminer() async {
    _verifierModifiable();
    final e = trace;
    if (e != null && e.tronconEnSaisie != null) await enregistrerTroncon();
    moteur.trajetEnregistre = e?.pointsFiables.isNotEmpty ?? false;
    final anomalies = [...moteur.valider(), ..._anomaliesTrace()];
    if (anomalies.isNotEmpty) return anomalies;
    // La trace s'arrête avec la collecte : son journal est rattrapé avant
    // que l'envoi soit figé.
    await e?.arreter();
    final traceEnvoi = await e?.exporter();
    moteur.terminer();
    final export = moteur.exporter();
    final collecte = await depot.collecte(collecteId);
    final envoi = <String, dynamic>{
      'format': formatCollecte,
      'id': collecteId,
      'formulaire_version_id': versionId,
      'commence_le': moteur.reponses.racine[_nomMeta(TypeNoeud.debut)] ?? collecte?.creeLe,
      'termine_le': moteur.reponses.racine[_nomMeta(TypeNoeud.fin)] ??
          instantAvecDecalage(moteur.horloge.maintenant()),
      ...export,
      'trace': ?traceEnvoi,
    };
    await depot.retirerMediasNonRetenus(collecteId, _mediasRetenus());
    await depot.terminerCollecte(collecteId, moteur.reponses, envoi);
    etat = EtatCollecte.prete;
    // Tout ce que le journal portait est dans la base et dans l'envoi.
    await e?.effacerJournal();
    notifyListeners();
    return const [];
  }

  String _nomMeta(String type) {
    for (final n in definition.tousLesNoeuds) {
      if (n.type == type && n.repetition == null) return n.nom;
    }
    return '__${type}__';
  }

  Future<void> rouvrir() async {
    await depot.rouvrirCollecte(collecteId);
    etat = EtatCollecte.brouillon;
    notifyListeners();
  }

  /// L'agent choisit d'envoyer la collecte prête : elle entre dans la file
  /// d'envoi. Rend `false` si elle n'était plus prête.
  Future<bool> envoyer() async {
    final ok = await depot.demanderEnvoi(collecteId);
    if (ok) {
      etat = EtatCollecte.terminee;
      notifyListeners();
    }
    return ok;
  }
}
