/// L'import d'un formulaire depuis l'application (décision écrite de Karim
/// Larguech du 30/11/2026, partie 2).
///
/// L'agent choisit un XLSForm (.xlsx ou .xls) dans les fichiers du téléphone ;
/// SIIPI lui applique le MÊME contrôle que le portail. Refusé : ses erreurs,
/// ligne par ligne, s'affichent. Accepté : il est en service aussitôt dans la
/// commune de l'agent, et la synchronisation l'apporte sur le téléphone.
///
/// RIEN N'EST MIS EN FILE : sans réseau, l'import ne part pas, et c'est dit. Un
/// formulaire importé plus tard, sans que l'agent le voie, pourrait le surprendre
/// au milieu d'une tournée ; l'agent recommence avec du réseau.
library;

import '../appareil/reseau.dart';
import '../appareil/selecteur_classeur.dart';
import '../reseau/client_terrain.dart';
import 'session.dart';
import 'synchro_descendante.dart';

enum IssueImport {
  /// Inscrit et mis en service dans la commune.
  importe,

  /// Le même fichier est déjà en service : rien n'a été créé.
  dejaEnService,

  /// Refusé par le contrôle de SIIPI : [ResultatImport.erreurs].
  refuse,

  /// Refusé par SIIPI pour une autre raison (code déjà pris…) : [ResultatImport.message].
  refusServeur,

  /// Ni .xlsx ni .xls.
  extensionRefusee,

  /// Plus de 8 Mo.
  tropGros,

  /// Pas de réseau, ou SIIPI injoignable : rien n'est gardé.
  horsReseau,

  /// Le jeton a expiré : l'agent se reconnecte, puis recommence.
  reconnexion,
}

class ResultatImport {
  const ResultatImport(this.issue, {this.formulaire, this.erreurs = const [], this.message, this.synchronise = false});
  final IssueImport issue;
  final FormulaireImporte? formulaire;
  final List<ConstatFormulaire> erreurs;
  final String? message;

  /// La synchronisation qui suit un import a réussi : le formulaire est sur le
  /// téléphone. Faux : il viendra à la prochaine synchronisation.
  final bool synchronise;
}

/// Le nom porte une extension de classeur Excel. SIIPI reconnaît le format
/// dans les octets ; l'extension ne sert ici qu'à ne pas envoyer une photo ou
/// un PDF choisis par mégarde.
bool estNomDeClasseur(String nom) {
  final n = nom.toLowerCase().trim();
  return n.endsWith('.xlsx') || n.endsWith('.xls');
}

class ImportFormulaire {
  ImportFormulaire({required this.client, required this.session, required this.reseau, required this.synchro});
  final ClientTerrain client;
  final Session session;
  final SurveillanceReseau reseau;
  final SynchroDescendante synchro;

  Future<ResultatImport> importer(ClasseurChoisi fichier) async {
    if (!estNomDeClasseur(fichier.nom)) return const ResultatImport(IssueImport.extensionRefusee);
    if (fichier.octets.length > octetsMaxClasseur) return const ResultatImport(IssueImport.tropGros);
    if (!(await reseau.etat()).connecte) return const ResultatImport(IssueImport.horsReseau);
    final jeton = await session.jetonValide();
    if (jeton == null) return const ResultatImport(IssueImport.reconnexion);

    final FormulaireImporte f;
    try {
      f = await client.importerFormulaire(jeton, fichier.nom, fichier.octets);
    } on ErreurFormulaireRefuse catch (e) {
      return ResultatImport(IssueImport.refuse, erreurs: e.erreurs, message: e.message);
    } on ErreurAuthentification {
      await session.jetonRefuse();
      return const ResultatImport(IssueImport.reconnexion);
    } on ErreurReseau catch (e) {
      return ResultatImport(IssueImport.horsReseau, message: e.message);
    } on ErreurRefus catch (e) {
      return ResultatImport(IssueImport.refusServeur, message: e.message);
    }

    // Le formulaire est en service chez SIIPI : la synchronisation l'apporte. Si
    // elle échoue, il viendra à la suivante ; l'import, lui, a réussi.
    var synchronise = false;
    try {
      await synchro.synchroniser();
      synchronise = true;
    } on ErreurAuthentification {
      await session.jetonRefuse();
    } on ErreurReseau {
      // Réessayée à la prochaine synchronisation.
    } on ErreurRefus {
      // Idem : le refus d'une liste ne défait pas l'import.
    }
    return ResultatImport(f.dejaEnService ? IssueImport.dejaEnService : IssueImport.importe,
        formulaire: f, synchronise: synchronise);
  }
}
