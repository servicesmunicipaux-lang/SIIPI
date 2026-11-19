/// Une collecte en cours de saisie : le moteur, et l'écriture immédiate de
/// chaque réponse dans la base locale (F3.4).
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../commun/horodatage.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../moteur/definition.dart';
import '../moteur/moteur_formulaire.dart';

const String formatCollecte = 'siipi-collecte/1';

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

  DefinitionFormulaire get definition => moteur.definition;
  bool get modifiable => etat == EtatCollecte.brouillon;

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
    if (c == null) throw CollecteInterdite('Collecte $collecteId absente du téléphone.');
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
    return ControleurCollecte._(
      depot: depot,
      collecteId: c.id,
      versionId: c.versionId,
      moteur: moteur,
      dossierMedias: dossierMedias,
      nouvelId: nouvelId,
      etat: c.etat,
      questionCourante: c.questionCourante,
    );
  }

  void changerLangue(String langue) {
    moteur.langue = langue;
    notifyListeners();
  }

  Future<void> _enregistrer(String? question) async {
    questionCourante = question ?? questionCourante;
    await depot.enregistrerReponses(collecteId, moteur.reponses, questionCourante: questionCourante);
  }

  void _verifierModifiable() {
    if (!modifiable) {
      throw CollecteInterdite('Cette collecte n\'est plus un brouillon : elle ne se modifie plus.');
    }
  }

  Future<void> repondre(String nom, String? valeur, {int? index}) async {
    _verifierModifiable();
    moteur.repondre(nom, valeur, index: index);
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
  }

  /// Garde une photo dans le dossier privé de l'application, la rattache à
  /// la collecte et à sa question, et la pose comme réponse.
  Future<void> ajouterPhoto(String nom, List<int> octets, {int? index, String typeMime = 'image/jpeg'}) async {
    _verifierModifiable();
    final n = definition.parNom[nom];
    if (n == null || n.type != TypeNoeud.image || n.estNeutralise) {
      throw CollecteInterdite('La question $nom ne reçoit pas de photo.');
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
    final anomalies = moteur.valider();
    if (anomalies.isNotEmpty) return anomalies;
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
    };
    await depot.retirerMediasNonRetenus(collecteId, moteur.mediasRetenus());
    await depot.terminerCollecte(collecteId, moteur.reponses, envoi);
    etat = EtatCollecte.terminee;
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
}
