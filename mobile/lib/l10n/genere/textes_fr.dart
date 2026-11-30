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
  String get etatTerminee => 'Envoi demandé';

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
      'Collecte enregistrée sur le téléphone, prête à envoyer. Elle ne part que si vous choisissez « Envoyer ».';

  @override
  String get collecteNonModifiable => 'Cette collecte n\'est plus modifiable.';

  @override
  String get collectePreteAChoisir =>
      'Enregistrée sur le téléphone, non envoyée : modifiez-la ou envoyez-la.';

  @override
  String get collectePlusPrete =>
      'Cette collecte n\'est plus prête à envoyer : elle est déjà dans la file d\'envoi, ou partie.';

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
      'Une collecte a été refusée par SIIPI : ouvrez-la, corrigez-la d\'après le motif, terminez-la de nouveau et envoyez-la.';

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
      'Cette collecte a commencé à partir vers SIIPI : elle ne se modifie plus sur le téléphone. La commune la corrige dans SIIPI (Relevés de terrain).';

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
    return '$nombre collecte(s) prête(s) ou en attente d\'envoi : envoyez-les et laissez-les partir avant de vous déconnecter.';
  }

  @override
  String get trajetDepuisCarte =>
      'Le trajet s\'enregistre depuis la carte (bouton ▶) ; il n\'est pas saisi ici.';

  @override
  String get traceLancer => 'Lancer le trajet';

  @override
  String get tracePause => 'Mettre le trajet en pause';

  @override
  String get traceReprendre => 'Reprendre le trajet';

  @override
  String get traceCouper => 'Couper ici (tronçon suivant)';

  @override
  String get poserPoint => 'Poser un point ici';

  @override
  String get pointPose => 'Point posé : complétez ses questions ci-dessous.';

  @override
  String get traceTitre => 'Trajet';

  @override
  String get traceEtatEnCours => 'Trajet en cours';

  @override
  String get traceEtatPause => 'Trajet en pause';

  @override
  String get traceEtatArrete => 'Trajet arrêté';

  @override
  String get traceAucun => 'Trajet pas encore lancé';

  @override
  String traceResume(int points, String distance) {
    return '$points pts · $distance km';
  }

  @override
  String tracePrecision(String metres) {
    return '± $metres m';
  }

  @override
  String traceVitesse(String vitesse) {
    return '$vitesse km/h';
  }

  @override
  String traceTroncon(int numero) {
    return 'Tronçon $numero';
  }

  @override
  String traceEcartes(int nombre) {
    return '$nombre point(s) écarté(s) du tracé (précision au-delà de 15 m ou inconnue) : gardés dans les données.';
  }

  @override
  String get traceIntervalle => 'Intervalle d\'enregistrement';

  @override
  String get traceModeSecondes => 'Secondes';

  @override
  String get traceModeMetres => 'Mètres';

  @override
  String traceValeurSecondes(int valeur) {
    return 'Un point toutes les $valeur s';
  }

  @override
  String traceValeurMetres(int valeur) {
    return 'Un point tous les $valeur m';
  }

  @override
  String get traceOrigineFormulaire => 'Valeur du formulaire';

  @override
  String get traceOrigineAgent => 'Valeur choisie sur le téléphone';

  @override
  String traceBatterie(int pourcentage) {
    return 'Batterie consommée depuis le départ : $pourcentage %';
  }

  @override
  String get traceBatterieNonMesuree =>
      'Batterie consommée : non mesurée (téléphone mis en charge, ou niveau illisible).';

  @override
  String get traceTroncons => 'Tronçons';

  @override
  String traceTronconDetail(int points, String distance) {
    return '$points pts · $distance km';
  }

  @override
  String traceCoupurePlusTot(int numero) {
    return 'Finir le tronçon $numero un point plus tôt';
  }

  @override
  String traceCoupurePlusTard(int numero) {
    return 'Finir le tronçon $numero un point plus tard';
  }

  @override
  String traceQuestionsTroncon(int numero) {
    return 'Tronçon $numero : ses questions';
  }

  @override
  String get traceARenseigner => 'à renseigner';

  @override
  String get traceRenseigne => 'renseigné';

  @override
  String get traceEnregistrerTroncon => 'Enregistrer le tronçon';

  @override
  String get traceExporterGpx => 'Exporter le trajet (GPX)';

  @override
  String traceGpxExporte(String chemin) {
    return 'Trajet exporté sur le téléphone : $chemin';
  }

  @override
  String get traceFondHorsLigne =>
      'Fond de carte hors ligne : pas encore. Les tuiles déjà vues restent en cache sur le téléphone ; le téléchargement à l\'avance attend des tuiles servies par la FNCT (F4.6).';

  @override
  String get traceNotifTitre => 'SIIPI Terrain — trajet';

  @override
  String get traceNotifEnCours =>
      'Le trajet s\'enregistre, écran éteint compris.';

  @override
  String get traceNotifPause => 'Trajet en pause.';

  @override
  String get traceRelance =>
      'Le trajet a repris après un arrêt de l\'application : aucun point déjà enregistré n\'est perdu.';

  @override
  String get traceNotifGpsCoupe =>
      'Position coupée : le trajet ne s\'enregistre plus. Réactivez la localisation.';

  @override
  String get traceGpsCoupe => 'Position coupée : aucun point ne s\'enregistre';

  @override
  String get traceOrigineDefaut =>
      'Valeur par défaut de SIIPI (le formulaire n\'en donne pas)';

  @override
  String traceCoupureCurseur(int numero, int rang) {
    return 'Fin du tronçon $numero : point $rang';
  }

  @override
  String get traceCoupureSurCarte =>
      'La coupure que vous déplacez est marquée sur la carte, au-dessus.';

  @override
  String gpxPoint(int numero) {
    return 'Point $numero';
  }

  @override
  String gpxDescription(int traces, int ecartes) {
    return '$traces points tracés, $ecartes écartés pour leur précision (gardés dans SIIPI)';
  }

  @override
  String get interditTraceSansTrajet => 'Ce formulaire n\'a pas de trajet.';

  @override
  String get interditTraceSansEngin =>
      'Choisissez d\'abord l\'engin : un trajet appartient à la collecte et à son engin.';

  @override
  String get interditTraceFormulaireSansEngin =>
      'Ce formulaire ne désigne aucun engin : le trajet ne s\'enregistre pas.';

  @override
  String get interditTraceEnginDecritSansType =>
      'Choisissez d\'abord le type d\'engin (« Autre » convient) : avec les chiffres du matricule, il décrit l\'engin du trajet.';

  @override
  String get interditTraceEnginDecritSansMatricule =>
      'Saisissez d\'abord les chiffres du matricule : avec le type d\'engin, ils décrivent l\'engin du trajet.';

  @override
  String get interditTraceEnginDecritSansTypeNiMatricule =>
      'Choisissez d\'abord le type d\'engin et saisissez les chiffres du matricule : ils décrivent l\'engin du trajet.';

  @override
  String get interditTraceEnginDecritMatriculeIllisible =>
      'Le matricule s\'écrit en chiffres seulement (sans le code) : corrigez-le pour lancer le trajet.';

  @override
  String get interditTraceEnginDecritMatriculeHorsContrainte =>
      'Le matricule ne respecte pas la règle du formulaire (voyez sa question) : complétez-le pour lancer le trajet.';

  @override
  String get interditTraceAutreCollecte =>
      'Un trajet est déjà en cours pour une autre collecte : arrêtez-le d\'abord.';

  @override
  String get interditTracePosition =>
      'Position refusée ou désactivée : autorisez-la pour enregistrer le trajet.';

  @override
  String get interditTraceSansPoints =>
      'Ce formulaire n\'a pas de points à poser.';

  @override
  String get interditTraceEtat => 'Ce geste ne va pas avec l\'état du trajet.';

  @override
  String get interditTraceGpsDesactive =>
      'La localisation est désactivée : activez-la pour enregistrer le trajet.';

  @override
  String get interditTracePositionPerimee =>
      'Position trop ancienne (plus de 30 s) : attendez que la carte retrouve votre position pour poser le point.';

  @override
  String get coupureAucunTroncon => 'Lancez le trajet avant de couper.';

  @override
  String get coupureTronconVide =>
      'Le tronçon en cours n\'a encore aucun point.';

  @override
  String get coupureHorsBornes => 'Chaque tronçon garde au moins un point.';

  @override
  String get coupurePasUneCoupure => 'Il n\'y a pas de coupure à cet endroit.';

  @override
  String get positionPasEncore =>
      'Position pas encore connue : attendez qu\'elle s\'affiche sur la carte.';

  @override
  String get terminerArreteTrajet => 'Terminer arrête le trajet.';

  @override
  String get anomalieTrajetAbsent =>
      'Le trajet est requis : lancez-le et laissez-le enregistrer au moins un point fiable.';

  @override
  String anomalieTronconARenseigner(int numero) {
    return 'à renseigner pour le tronçon $numero';
  }

  @override
  String get anomalieEnginAbsent =>
      'L\'engin n\'est plus choisi : un trajet appartient à la collecte et à son engin. Choisissez-le de nouveau.';

  @override
  String get anomalieEnginDecritIncomplet =>
      'Le type d\'engin et les chiffres du matricule décrivent l\'engin du trajet : renseignez-les de nouveau.';

  @override
  String get fermer => 'Fermer';

  @override
  String get objetLibre => 'Objet libre : note, son, photo, vidéo';

  @override
  String get objetNote => 'Note écrite';

  @override
  String get objetSon => 'Son';

  @override
  String get objetPhoto => 'Photo';

  @override
  String get objetVideo => 'Vidéo';

  @override
  String get objetChoisir => 'Prendre un objet libre, sans quitter la collecte';

  @override
  String get objetNoteAide => 'Ce que vous avez vu';

  @override
  String get objetGarder => 'Garder';

  @override
  String objetSonEnCours(int secondes, int max) {
    return 'Enregistrement : $secondes s sur $max s';
  }

  @override
  String get objetSonArreter => 'Arrêter et garder';

  @override
  String get objetGarde => 'Objet gardé, à sa position sur la carte.';

  @override
  String get objetGardeSansPosition =>
      'Objet gardé sans position : la carte n\'avait pas de position de moins de 30 s.';

  @override
  String get objetRefusCollecteFigee =>
      'La collecte est terminée : rouvrez-la pour prendre un objet.';

  @override
  String get objetRefusNoteVide => 'La note est vide.';

  @override
  String objetRefusNoteTropLongue(int max) {
    return 'Note trop longue : $max caractères au plus.';
  }

  @override
  String objetRefusTropLourd(int max) {
    return 'Fichier trop lourd : $max Mo au plus. Reprenez-le plus court.';
  }

  @override
  String objetRefusTropLong(int max) {
    return 'Trop long : $max s au plus. Reprenez-le plus court.';
  }

  @override
  String objetRefusCollecteTropLourde(int max) {
    return 'Les médias de cette collecte dépasseraient $max Mo : retirez-en un, ou terminez la collecte et commencez-en une autre.';
  }

  @override
  String get objetRefusFichierIllisible =>
      'L\'appareil n\'a rien rendu de lisible : reprenez l\'objet.';

  @override
  String get objetRefusMicro =>
      'Micro refusé : autorisez-le dans les réglages du téléphone pour enregistrer un son.';

  @override
  String get objetRefusAppareil =>
      'L\'appareil n\'a pas pu prendre l\'objet (appareil photo ou micro occupé, refusé ou en échec) : réessayez.';

  @override
  String get objetsTitre => 'Objets libres de la collecte';

  @override
  String get objetsAucun => 'Aucun objet libre pour cette collecte.';

  @override
  String objetTroncon(int numero) {
    return 'tronçon $numero';
  }

  @override
  String get objetSansPosition => 'sans position';

  @override
  String objetDuree(int secondes) {
    return '$secondes s';
  }

  @override
  String get objetRetirer => 'Retirer';

  @override
  String get objetRetirerConfirmer =>
      'Retirer cet objet ? Il n\'a pas quitté le téléphone : il ne partira pas.';

  @override
  String get objetsRattachementApres =>
      'Ces objets ne répondent à aucune question : SIIPI les rattachera ensuite à un élément du circuit.';

  @override
  String get etatPrete => 'Prête, non envoyée';

  @override
  String accueilPretes(int nombre) {
    return 'Prêtes à envoyer ($nombre)';
  }

  @override
  String get accueilPretesExplication =>
      'Enregistrées sur ce téléphone. Rien ne part vers SIIPI tant que vous ne choisissez pas « Envoyer ».';

  @override
  String get envoyer => 'Envoyer';

  @override
  String get envoyerTout => 'Envoyer tout';

  @override
  String get modifier => 'Modifier';

  @override
  String get voir => 'Voir';

  @override
  String termineeLe(String date) {
    return 'Terminée le $date';
  }

  @override
  String rappelPretes(int nombre) {
    return '$nombre collecte(s) prête(s) attendent depuis plus de 7 jours : envoyez-les, ou modifiez-les avant de les envoyer. Rien ne part tout seul.';
  }

  @override
  String envoiDemande(int nombre) {
    return '$nombre collecte(s) mise(s) dans la file d\'envoi : elles partent dès que le réseau le permet.';
  }

  @override
  String filePretesNonEnvoyees(int nombre) {
    return 'Rien dans la file d\'envoi ; $nombre collecte(s) prête(s), non envoyée(s).';
  }

  @override
  String get importerFormulaire => 'Importer un formulaire';

  @override
  String get importerFormulaireAide =>
      'Un XLSForm (.xlsx ou .xls) choisi dans les fichiers du téléphone. SIIPI le contrôle comme au portail ; s\'il passe, il est en service aussitôt pour votre commune.';

  @override
  String get importEnCours => 'Import en cours…';

  @override
  String importReussi(String titre, int numero) {
    return 'Formulaire « $titre » importé (version $numero) : il est en service pour votre commune.';
  }

  @override
  String importReussiSansSynchro(String titre, int numero) {
    return 'Formulaire « $titre » importé (version $numero) : il apparaîtra à la prochaine synchronisation.';
  }

  @override
  String importDejaEnService(String titre) {
    return 'Ce fichier est déjà en service pour votre commune (« $titre ») : rien n\'a été ajouté.';
  }

  @override
  String get importHorsReseau =>
      'Pas de réseau : l\'import demande une connexion. Rien n\'est gardé en attente ; recommencez avec du réseau.';

  @override
  String get importExtension => 'Choisissez un classeur Excel (.xlsx ou .xls).';

  @override
  String get importTropGros =>
      'Fichier trop volumineux : un formulaire pèse 8 Mo au plus.';

  @override
  String get importLectureImpossible =>
      'Le fichier n\'a pas pu être lu sur le téléphone. Réessayez, ou copiez-le d\'abord dans la mémoire du téléphone.';

  @override
  String importRefuseServeur(String message) {
    return 'Import refusé par SIIPI : $message';
  }

  @override
  String get importRefuseTitre => 'Formulaire refusé';

  @override
  String importRefuseExplication(String fichier) {
    return 'SIIPI a refusé « $fichier » : rien n\'est enregistré. Corrigez chaque point dans le tableur, puis importez de nouveau.';
  }

  @override
  String importNombreErreurs(int nombre) {
    return '$nombre erreur(s)';
  }

  @override
  String get importLieuClasseur => 'Le classeur';

  @override
  String importLieuFeuille(String feuille) {
    return 'Feuille $feuille';
  }

  @override
  String importLieuLigne(String feuille, int ligne) {
    return 'Feuille $feuille, ligne $ligne';
  }

  @override
  String importLieuColonne(String colonne) {
    return 'colonne $colonne';
  }

  @override
  String get importMessagesEnFrancais =>
      'Les messages de SIIPI sont rédigés en français.';
}
