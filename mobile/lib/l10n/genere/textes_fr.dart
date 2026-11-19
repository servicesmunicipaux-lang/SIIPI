// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'textes.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class TextesFr extends Textes {
  TextesFr([String locale = 'fr']) : super(locale);

  @override
  String get titreApplication => 'SIIPI Terrain';

  @override
  String get connexionTitre => 'Connexion';

  @override
  String get connexionExplication =>
      'Connectez-vous une fois avec réseau. Vous pourrez ensuite collecter sans réseau pendant 7 jours après la dernière synchronisation.';

  @override
  String get adresseServeur => 'Adresse de SIIPI';

  @override
  String get identifiant => 'Identifiant';

  @override
  String get motDePasse => 'Mot de passe';

  @override
  String get seConnecter => 'Se connecter';

  @override
  String get connexionEnCours => 'Connexion…';

  @override
  String erreurReseau(String detail) {
    return 'Réseau indisponible : $detail';
  }

  @override
  String erreurConnexion(String detail) {
    return 'Connexion refusée : $detail';
  }

  @override
  String get accueilFormulaires => 'Formulaires';

  @override
  String get accueilCollectes => 'Mes collectes sur ce téléphone';

  @override
  String get aucunFormulaire =>
      'Aucun formulaire sur ce téléphone. Synchronisez avec réseau.';

  @override
  String get aucuneCollecte => 'Aucune collecte sur ce téléphone.';

  @override
  String get synchroniser => 'Synchroniser';

  @override
  String get synchroEnCours => 'Synchronisation…';

  @override
  String synchroFaite(int formulaires, int listes) {
    return 'Synchronisé : $formulaires formulaire(s) et $listes liste(s) mis à jour.';
  }

  @override
  String derniereSynchro(String date) {
    return 'Dernière synchronisation : $date';
  }

  @override
  String get jamaisSynchronise => 'Jamais synchronisé';

  @override
  String get saisieBloquee =>
      'Plus de 7 jours sans synchronisation : synchronisez avant une nouvelle collecte. Vos collectes en cours restent là.';

  @override
  String get nouvelleCollecte => 'Nouvelle collecte';

  @override
  String versionNumero(int numero) {
    return 'version $numero';
  }

  @override
  String get etatBrouillon => 'Brouillon';

  @override
  String get etatTerminee => 'Terminée';

  @override
  String get etatEnCoursEnvoi => 'En cours d\'envoi';

  @override
  String get etatEnvoyee => 'Envoyée';

  @override
  String get etatRecue => 'Reçue par SIIPI';

  @override
  String get fileAJour => 'Tout est envoyé.';

  @override
  String get fileEnvoi => 'Envoi en cours…';

  @override
  String get fileHorsReseau =>
      'Hors réseau : l\'envoi partira tout seul au retour du réseau.';

  @override
  String get fileAttenteWifi =>
      'Données envoyées ; les médias attendent le Wi-Fi.';

  @override
  String get fileReconnexion =>
      'Connexion expirée : reconnectez-vous pour envoyer. Rien n\'est perdu.';

  @override
  String get fileNouvelEssai => 'SIIPI injoignable : nouvel essai automatique.';

  @override
  String get reconnecter => 'Se reconnecter';

  @override
  String collecteDu(String date) {
    return 'Commencée le $date';
  }

  @override
  String derniereErreur(String motif) {
    return 'Refus de SIIPI : $motif';
  }

  @override
  String get terminer => 'Terminer';

  @override
  String get rouvrir => 'Rouvrir';

  @override
  String get enregistreAuFurEtAMesure =>
      'Chaque réponse est enregistrée sur le téléphone.';

  @override
  String get anomaliesTitre => 'La collecte ne peut pas être terminée';

  @override
  String anomaliesExplication(int nombre) {
    return '$nombre réponse(s) à revoir :';
  }

  @override
  String get compris => 'Compris';

  @override
  String get collecteTerminee =>
      'Collecte terminée : elle partira dès que le réseau le permettra.';

  @override
  String get collecteNonModifiable => 'Cette collecte n\'est plus modifiable.';

  @override
  String get choisir => 'Choisir…';

  @override
  String get rechercher => 'Rechercher';

  @override
  String get aucunChoix =>
      'Aucun choix ne correspond aux réponses précédentes.';

  @override
  String listeAbsente(String liste) {
    return 'La liste $liste n\'est pas sur le téléphone : synchronisez.';
  }

  @override
  String get effacerReponse => 'Effacer la réponse';

  @override
  String get prendrePhoto => 'Prendre une photo';

  @override
  String get reprendrePhoto => 'Reprendre la photo';

  @override
  String get photoEnregistree => 'Photo enregistrée';

  @override
  String get prendrePosition => 'Poser ma position';

  @override
  String get positionIndisponible =>
      'Position indisponible : activez la localisation.';

  @override
  String precisionMetres(String metres) {
    return 'précision $metres m';
  }

  @override
  String get trajetEnF4 =>
      'Le trajet s\'enregistrera automatiquement sur la carte (sous-jalon F4). Il n\'est pas saisi ici.';

  @override
  String get sonEnF5 =>
      'L\'enregistrement sonore arrive avec les médias (sous-jalon F5).';

  @override
  String ajouterInstance(String groupe) {
    return 'Ajouter : $groupe';
  }

  @override
  String instanceNumero(String groupe, int numero) {
    return '$groupe n° $numero';
  }

  @override
  String get retirerInstance => 'Retirer';

  @override
  String get confirmerRetrait =>
      'Retirer cette saisie ? Ses réponses ne partiront pas.';

  @override
  String get annuler => 'Annuler';

  @override
  String get confirmer => 'Confirmer';

  @override
  String get choisirDate => 'Choisir la date';

  @override
  String get choisirHeure => 'Choisir l\'heure';

  @override
  String get expressionIllisible =>
      'Une règle du formulaire n\'a pas pu être lue sur le téléphone : signalez-le à la commune.';

  @override
  String get carteRecentrer => 'Recentrer sur ma position';

  @override
  String get carteAttribution => '© contributeurs OpenStreetMap';

  @override
  String get cartePositionAttente => 'En attente de la position…';

  @override
  String get parametres => 'Paramètres';

  @override
  String get langue => 'Langue';

  @override
  String get langueSysteme => 'Celle du téléphone';

  @override
  String get wifiSeulement => 'Médias en Wi-Fi seulement';

  @override
  String get wifiSeulementExplication =>
      'Les données partent sur tout réseau ; photos et sons attendent le Wi-Fi.';

  @override
  String get licences => 'Licences des composants';

  @override
  String get seDeconnecter => 'Se déconnecter';

  @override
  String aPropos(String version) {
    return 'SIIPI Terrain $version — FNCT';
  }

  @override
  String get requise => 'requise';

  @override
  String get fileRefusees =>
      'Une collecte a été refusée par SIIPI : ouvrez-la, corrigez-la d\'après le motif et terminez-la de nouveau.';

  @override
  String get anomalieRequise => 'Réponse requise';

  @override
  String get anomalieEntier => 'Saisissez un nombre entier';

  @override
  String get anomalieNombre => 'Saisissez un nombre';

  @override
  String get anomalieContrainte => 'Valeur refusée';

  @override
  String get anomalieContrainteIllisible =>
      'La règle de cette question n\'a pas pu être lue sur le téléphone : signalez-le à la commune.';

  @override
  String get anomaliePrecisionAutre =>
      'Vous avez choisi « Autre » : écrivez ce que vous avez vu.';

  @override
  String get choixAutre => 'Autre';

  @override
  String get precisezAutre => 'Précisez (hors liste)';

  @override
  String get interditFormulaireAbsent =>
      'Ce formulaire n\'est plus sur le téléphone : synchronisez.';

  @override
  String get interditCollecteAbsente =>
      'Cette collecte n\'est plus sur le téléphone.';

  @override
  String get interditNonModifiable =>
      'Cette collecte n\'est plus un brouillon : elle ne se modifie plus.';

  @override
  String get interditNonTerminable => 'Seul un brouillon se termine.';

  @override
  String get interditDejaPartie =>
      'Cette collecte a commencé à partir vers SIIPI : elle ne se rouvre plus.';

  @override
  String get interditPasUnePhoto => 'Cette question ne reçoit pas de photo.';

  @override
  String get interditPhotoTropLourde =>
      'Photo refusée : elle dépasse 8 Mo. Reprenez-la.';

  @override
  String get interditCollecteTropLourde =>
      'Photo refusée : les médias de cette collecte dépasseraient 200 Mo.';

  @override
  String get refusSansCommune =>
      'Ce compte n\'est rattaché à aucune commune : l\'application de terrain travaille pour une commune.';

  @override
  String refusCollectesAutreCommune(int nombre) {
    return '$nombre collecte(s) d\'une autre commune sont encore sur ce téléphone. Reconnectez le compte de cette commune, terminez-les et laissez-les partir d\'abord.';
  }

  @override
  String refusEnvoisEnAttente(int nombre) {
    return '$nombre collecte(s) attendent leur envoi : laissez-les partir avant de vous déconnecter.';
  }
}
