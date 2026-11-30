import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'textes_ar.dart';
import 'textes_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of Textes
/// returned by `Textes.of(context)`.
///
/// Applications need to include `Textes.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'genere/textes.dart';
///
/// return MaterialApp(
///   localizationsDelegates: Textes.localizationsDelegates,
///   supportedLocales: Textes.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the Textes.supportedLocales
/// property.
abstract class Textes {
  Textes(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static Textes of(BuildContext context) {
    return Localizations.of<Textes>(context, Textes)!;
  }

  static const LocalizationsDelegate<Textes> delegate = _TextesDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('fr'),
  ];

  /// No description provided for @titreApplication.
  ///
  /// In fr, this message translates to:
  /// **'SIIPI Terrain'**
  String get titreApplication;

  /// No description provided for @connexionTitre.
  ///
  /// In fr, this message translates to:
  /// **'Connexion'**
  String get connexionTitre;

  /// No description provided for @connexionExplication.
  ///
  /// In fr, this message translates to:
  /// **'Connectez-vous une fois avec réseau. Vous pourrez ensuite collecter sans réseau pendant 7 jours après la dernière synchronisation.'**
  String get connexionExplication;

  /// No description provided for @adresseServeur.
  ///
  /// In fr, this message translates to:
  /// **'Adresse de SIIPI'**
  String get adresseServeur;

  /// No description provided for @identifiant.
  ///
  /// In fr, this message translates to:
  /// **'Identifiant'**
  String get identifiant;

  /// No description provided for @motDePasse.
  ///
  /// In fr, this message translates to:
  /// **'Mot de passe'**
  String get motDePasse;

  /// No description provided for @seConnecter.
  ///
  /// In fr, this message translates to:
  /// **'Se connecter'**
  String get seConnecter;

  /// No description provided for @connexionEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Connexion…'**
  String get connexionEnCours;

  /// No description provided for @erreurReseau.
  ///
  /// In fr, this message translates to:
  /// **'Réseau indisponible : {detail}'**
  String erreurReseau(String detail);

  /// No description provided for @erreurConnexion.
  ///
  /// In fr, this message translates to:
  /// **'Connexion refusée : {detail}'**
  String erreurConnexion(String detail);

  /// No description provided for @accueilFormulaires.
  ///
  /// In fr, this message translates to:
  /// **'Formulaires'**
  String get accueilFormulaires;

  /// No description provided for @accueilCollectes.
  ///
  /// In fr, this message translates to:
  /// **'Mes collectes sur ce téléphone'**
  String get accueilCollectes;

  /// No description provided for @aucunFormulaire.
  ///
  /// In fr, this message translates to:
  /// **'Aucun formulaire sur ce téléphone. Synchronisez avec réseau.'**
  String get aucunFormulaire;

  /// No description provided for @aucuneCollecte.
  ///
  /// In fr, this message translates to:
  /// **'Aucune collecte sur ce téléphone.'**
  String get aucuneCollecte;

  /// No description provided for @synchroniser.
  ///
  /// In fr, this message translates to:
  /// **'Synchroniser'**
  String get synchroniser;

  /// No description provided for @synchroEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisation…'**
  String get synchroEnCours;

  /// No description provided for @synchroFaite.
  ///
  /// In fr, this message translates to:
  /// **'Synchronisé : {formulaires} formulaire(s) et {listes} liste(s) mis à jour.'**
  String synchroFaite(int formulaires, int listes);

  /// No description provided for @derniereSynchro.
  ///
  /// In fr, this message translates to:
  /// **'Dernière synchronisation : {date}'**
  String derniereSynchro(String date);

  /// No description provided for @jamaisSynchronise.
  ///
  /// In fr, this message translates to:
  /// **'Jamais synchronisé'**
  String get jamaisSynchronise;

  /// No description provided for @saisieBloquee.
  ///
  /// In fr, this message translates to:
  /// **'Plus de 7 jours sans synchronisation : synchronisez avant une nouvelle collecte. Vos collectes en cours restent là.'**
  String get saisieBloquee;

  /// No description provided for @nouvelleCollecte.
  ///
  /// In fr, this message translates to:
  /// **'Nouvelle collecte'**
  String get nouvelleCollecte;

  /// No description provided for @versionNumero.
  ///
  /// In fr, this message translates to:
  /// **'version {numero}'**
  String versionNumero(int numero);

  /// No description provided for @etatBrouillon.
  ///
  /// In fr, this message translates to:
  /// **'Brouillon'**
  String get etatBrouillon;

  /// No description provided for @etatTerminee.
  ///
  /// In fr, this message translates to:
  /// **'Envoi demandé'**
  String get etatTerminee;

  /// No description provided for @etatEnCoursEnvoi.
  ///
  /// In fr, this message translates to:
  /// **'En cours d\'envoi'**
  String get etatEnCoursEnvoi;

  /// No description provided for @etatEnvoyee.
  ///
  /// In fr, this message translates to:
  /// **'Envoyée'**
  String get etatEnvoyee;

  /// No description provided for @etatRecue.
  ///
  /// In fr, this message translates to:
  /// **'Reçue par SIIPI'**
  String get etatRecue;

  /// No description provided for @fileAJour.
  ///
  /// In fr, this message translates to:
  /// **'Tout est envoyé.'**
  String get fileAJour;

  /// No description provided for @fileEnvoi.
  ///
  /// In fr, this message translates to:
  /// **'Envoi en cours…'**
  String get fileEnvoi;

  /// No description provided for @fileHorsReseau.
  ///
  /// In fr, this message translates to:
  /// **'Hors réseau : l\'envoi partira tout seul au retour du réseau.'**
  String get fileHorsReseau;

  /// No description provided for @fileAttenteWifi.
  ///
  /// In fr, this message translates to:
  /// **'Données envoyées ; les médias attendent le Wi-Fi.'**
  String get fileAttenteWifi;

  /// No description provided for @fileReconnexion.
  ///
  /// In fr, this message translates to:
  /// **'Connexion expirée : reconnectez-vous pour envoyer. Rien n\'est perdu.'**
  String get fileReconnexion;

  /// No description provided for @fileNouvelEssai.
  ///
  /// In fr, this message translates to:
  /// **'SIIPI injoignable : nouvel essai automatique.'**
  String get fileNouvelEssai;

  /// No description provided for @reconnecter.
  ///
  /// In fr, this message translates to:
  /// **'Se reconnecter'**
  String get reconnecter;

  /// No description provided for @collecteDu.
  ///
  /// In fr, this message translates to:
  /// **'Commencée le {date}'**
  String collecteDu(String date);

  /// No description provided for @derniereErreur.
  ///
  /// In fr, this message translates to:
  /// **'Refus de SIIPI : {motif}'**
  String derniereErreur(String motif);

  /// No description provided for @terminer.
  ///
  /// In fr, this message translates to:
  /// **'Terminer'**
  String get terminer;

  /// No description provided for @rouvrir.
  ///
  /// In fr, this message translates to:
  /// **'Rouvrir'**
  String get rouvrir;

  /// No description provided for @enregistreAuFurEtAMesure.
  ///
  /// In fr, this message translates to:
  /// **'Chaque réponse est enregistrée sur le téléphone.'**
  String get enregistreAuFurEtAMesure;

  /// No description provided for @anomaliesTitre.
  ///
  /// In fr, this message translates to:
  /// **'La collecte ne peut pas être terminée'**
  String get anomaliesTitre;

  /// No description provided for @anomaliesExplication.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} réponse(s) à revoir :'**
  String anomaliesExplication(int nombre);

  /// No description provided for @compris.
  ///
  /// In fr, this message translates to:
  /// **'Compris'**
  String get compris;

  /// No description provided for @collecteTerminee.
  ///
  /// In fr, this message translates to:
  /// **'Collecte enregistrée sur le téléphone, prête à envoyer. Elle ne part que si vous choisissez « Envoyer ».'**
  String get collecteTerminee;

  /// No description provided for @collecteNonModifiable.
  ///
  /// In fr, this message translates to:
  /// **'Cette collecte n\'est plus modifiable.'**
  String get collecteNonModifiable;

  /// No description provided for @collectePreteAChoisir.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrée sur le téléphone, non envoyée : modifiez-la ou envoyez-la.'**
  String get collectePreteAChoisir;

  /// No description provided for @collectePlusPrete.
  ///
  /// In fr, this message translates to:
  /// **'Cette collecte n\'est plus prête à envoyer : elle est déjà dans la file d\'envoi, ou partie.'**
  String get collectePlusPrete;

  /// No description provided for @choisir.
  ///
  /// In fr, this message translates to:
  /// **'Choisir…'**
  String get choisir;

  /// No description provided for @rechercher.
  ///
  /// In fr, this message translates to:
  /// **'Rechercher'**
  String get rechercher;

  /// No description provided for @aucunChoix.
  ///
  /// In fr, this message translates to:
  /// **'Aucun choix ne correspond aux réponses précédentes.'**
  String get aucunChoix;

  /// No description provided for @listeAbsente.
  ///
  /// In fr, this message translates to:
  /// **'La liste {liste} n\'est pas sur le téléphone : synchronisez.'**
  String listeAbsente(String liste);

  /// No description provided for @effacerReponse.
  ///
  /// In fr, this message translates to:
  /// **'Effacer la réponse'**
  String get effacerReponse;

  /// No description provided for @prendrePhoto.
  ///
  /// In fr, this message translates to:
  /// **'Prendre une photo'**
  String get prendrePhoto;

  /// No description provided for @reprendrePhoto.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre la photo'**
  String get reprendrePhoto;

  /// No description provided for @photoEnregistree.
  ///
  /// In fr, this message translates to:
  /// **'Photo enregistrée'**
  String get photoEnregistree;

  /// No description provided for @prendrePosition.
  ///
  /// In fr, this message translates to:
  /// **'Poser ma position'**
  String get prendrePosition;

  /// No description provided for @positionIndisponible.
  ///
  /// In fr, this message translates to:
  /// **'Position indisponible : activez la localisation.'**
  String get positionIndisponible;

  /// No description provided for @precisionMetres.
  ///
  /// In fr, this message translates to:
  /// **'précision {metres} m'**
  String precisionMetres(String metres);

  /// No description provided for @sonEnF5.
  ///
  /// In fr, this message translates to:
  /// **'L\'enregistrement sonore arrive avec les médias (sous-jalon F5).'**
  String get sonEnF5;

  /// No description provided for @ajouterInstance.
  ///
  /// In fr, this message translates to:
  /// **'Ajouter : {groupe}'**
  String ajouterInstance(String groupe);

  /// No description provided for @instanceNumero.
  ///
  /// In fr, this message translates to:
  /// **'{groupe} n° {numero}'**
  String instanceNumero(String groupe, int numero);

  /// No description provided for @retirerInstance.
  ///
  /// In fr, this message translates to:
  /// **'Retirer'**
  String get retirerInstance;

  /// No description provided for @confirmerRetrait.
  ///
  /// In fr, this message translates to:
  /// **'Retirer cette saisie ? Ses réponses ne partiront pas.'**
  String get confirmerRetrait;

  /// No description provided for @annuler.
  ///
  /// In fr, this message translates to:
  /// **'Annuler'**
  String get annuler;

  /// No description provided for @confirmer.
  ///
  /// In fr, this message translates to:
  /// **'Confirmer'**
  String get confirmer;

  /// No description provided for @choisirDate.
  ///
  /// In fr, this message translates to:
  /// **'Choisir la date'**
  String get choisirDate;

  /// No description provided for @choisirHeure.
  ///
  /// In fr, this message translates to:
  /// **'Choisir l\'heure'**
  String get choisirHeure;

  /// No description provided for @expressionIllisible.
  ///
  /// In fr, this message translates to:
  /// **'Une règle du formulaire n\'a pas pu être lue sur le téléphone : signalez-le à la commune.'**
  String get expressionIllisible;

  /// No description provided for @carteRecentrer.
  ///
  /// In fr, this message translates to:
  /// **'Recentrer sur ma position'**
  String get carteRecentrer;

  /// No description provided for @carteAttribution.
  ///
  /// In fr, this message translates to:
  /// **'© contributeurs OpenStreetMap'**
  String get carteAttribution;

  /// No description provided for @cartePositionAttente.
  ///
  /// In fr, this message translates to:
  /// **'En attente de la position…'**
  String get cartePositionAttente;

  /// No description provided for @parametres.
  ///
  /// In fr, this message translates to:
  /// **'Paramètres'**
  String get parametres;

  /// No description provided for @langue.
  ///
  /// In fr, this message translates to:
  /// **'Langue'**
  String get langue;

  /// No description provided for @langueSysteme.
  ///
  /// In fr, this message translates to:
  /// **'Celle du téléphone'**
  String get langueSysteme;

  /// No description provided for @wifiSeulement.
  ///
  /// In fr, this message translates to:
  /// **'Médias en Wi-Fi seulement'**
  String get wifiSeulement;

  /// No description provided for @wifiSeulementExplication.
  ///
  /// In fr, this message translates to:
  /// **'Les données partent sur tout réseau ; photos et sons attendent le Wi-Fi.'**
  String get wifiSeulementExplication;

  /// No description provided for @licences.
  ///
  /// In fr, this message translates to:
  /// **'Licences des composants'**
  String get licences;

  /// No description provided for @seDeconnecter.
  ///
  /// In fr, this message translates to:
  /// **'Se déconnecter'**
  String get seDeconnecter;

  /// No description provided for @aPropos.
  ///
  /// In fr, this message translates to:
  /// **'SIIPI Terrain {version} — FNCT'**
  String aPropos(String version);

  /// No description provided for @requise.
  ///
  /// In fr, this message translates to:
  /// **'requise'**
  String get requise;

  /// No description provided for @fileRefusees.
  ///
  /// In fr, this message translates to:
  /// **'Une collecte a été refusée par SIIPI : ouvrez-la, corrigez-la d\'après le motif, terminez-la de nouveau et envoyez-la.'**
  String get fileRefusees;

  /// No description provided for @anomalieRequise.
  ///
  /// In fr, this message translates to:
  /// **'Réponse requise'**
  String get anomalieRequise;

  /// No description provided for @anomalieEntier.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez un nombre entier'**
  String get anomalieEntier;

  /// No description provided for @anomalieNombre.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez un nombre'**
  String get anomalieNombre;

  /// No description provided for @anomalieContrainte.
  ///
  /// In fr, this message translates to:
  /// **'Valeur refusée'**
  String get anomalieContrainte;

  /// No description provided for @anomalieContrainteIllisible.
  ///
  /// In fr, this message translates to:
  /// **'La règle de cette question n\'a pas pu être lue sur le téléphone : signalez-le à la commune.'**
  String get anomalieContrainteIllisible;

  /// No description provided for @anomaliePrecisionAutre.
  ///
  /// In fr, this message translates to:
  /// **'Vous avez choisi « Autre » : écrivez ce que vous avez vu.'**
  String get anomaliePrecisionAutre;

  /// No description provided for @choixAutre.
  ///
  /// In fr, this message translates to:
  /// **'Autre'**
  String get choixAutre;

  /// No description provided for @precisezAutre.
  ///
  /// In fr, this message translates to:
  /// **'Précisez (hors liste)'**
  String get precisezAutre;

  /// No description provided for @interditFormulaireAbsent.
  ///
  /// In fr, this message translates to:
  /// **'Ce formulaire n\'est plus sur le téléphone : synchronisez.'**
  String get interditFormulaireAbsent;

  /// No description provided for @interditCollecteAbsente.
  ///
  /// In fr, this message translates to:
  /// **'Cette collecte n\'est plus sur le téléphone.'**
  String get interditCollecteAbsente;

  /// No description provided for @interditNonModifiable.
  ///
  /// In fr, this message translates to:
  /// **'Cette collecte n\'est plus un brouillon : elle ne se modifie plus.'**
  String get interditNonModifiable;

  /// No description provided for @interditNonTerminable.
  ///
  /// In fr, this message translates to:
  /// **'Seul un brouillon se termine.'**
  String get interditNonTerminable;

  /// No description provided for @interditDejaPartie.
  ///
  /// In fr, this message translates to:
  /// **'Cette collecte a commencé à partir vers SIIPI : elle ne se modifie plus sur le téléphone. La commune la corrige dans SIIPI (Relevés de terrain).'**
  String get interditDejaPartie;

  /// No description provided for @interditPasUnePhoto.
  ///
  /// In fr, this message translates to:
  /// **'Cette question ne reçoit pas de photo.'**
  String get interditPasUnePhoto;

  /// No description provided for @interditPhotoTropLourde.
  ///
  /// In fr, this message translates to:
  /// **'Photo refusée : elle dépasse 8 Mo. Reprenez-la.'**
  String get interditPhotoTropLourde;

  /// No description provided for @interditCollecteTropLourde.
  ///
  /// In fr, this message translates to:
  /// **'Photo refusée : les médias de cette collecte dépasseraient 200 Mo.'**
  String get interditCollecteTropLourde;

  /// No description provided for @refusSansCommune.
  ///
  /// In fr, this message translates to:
  /// **'Ce compte n\'est rattaché à aucune commune : l\'application de terrain travaille pour une commune.'**
  String get refusSansCommune;

  /// No description provided for @refusCollectesAutreCommune.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} collecte(s) d\'une autre commune sont encore sur ce téléphone. Reconnectez le compte de cette commune, terminez-les et laissez-les partir d\'abord.'**
  String refusCollectesAutreCommune(int nombre);

  /// No description provided for @refusEnvoisEnAttente.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} collecte(s) prête(s) ou en attente d\'envoi : envoyez-les et laissez-les partir avant de vous déconnecter.'**
  String refusEnvoisEnAttente(int nombre);

  /// No description provided for @trajetDepuisCarte.
  ///
  /// In fr, this message translates to:
  /// **'Le trajet s\'enregistre depuis la carte (bouton ▶) ; il n\'est pas saisi ici.'**
  String get trajetDepuisCarte;

  /// No description provided for @traceLancer.
  ///
  /// In fr, this message translates to:
  /// **'Lancer le trajet'**
  String get traceLancer;

  /// No description provided for @tracePause.
  ///
  /// In fr, this message translates to:
  /// **'Mettre le trajet en pause'**
  String get tracePause;

  /// No description provided for @traceReprendre.
  ///
  /// In fr, this message translates to:
  /// **'Reprendre le trajet'**
  String get traceReprendre;

  /// No description provided for @traceCouper.
  ///
  /// In fr, this message translates to:
  /// **'Couper ici (tronçon suivant)'**
  String get traceCouper;

  /// No description provided for @poserPoint.
  ///
  /// In fr, this message translates to:
  /// **'Poser un point ici'**
  String get poserPoint;

  /// No description provided for @pointPose.
  ///
  /// In fr, this message translates to:
  /// **'Point posé : complétez ses questions ci-dessous.'**
  String get pointPose;

  /// No description provided for @traceTitre.
  ///
  /// In fr, this message translates to:
  /// **'Trajet'**
  String get traceTitre;

  /// No description provided for @traceEtatEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Trajet en cours'**
  String get traceEtatEnCours;

  /// No description provided for @traceEtatPause.
  ///
  /// In fr, this message translates to:
  /// **'Trajet en pause'**
  String get traceEtatPause;

  /// No description provided for @traceEtatArrete.
  ///
  /// In fr, this message translates to:
  /// **'Trajet arrêté'**
  String get traceEtatArrete;

  /// No description provided for @traceAucun.
  ///
  /// In fr, this message translates to:
  /// **'Trajet pas encore lancé'**
  String get traceAucun;

  /// No description provided for @traceResume.
  ///
  /// In fr, this message translates to:
  /// **'{points} pts · {distance} km'**
  String traceResume(int points, String distance);

  /// No description provided for @tracePrecision.
  ///
  /// In fr, this message translates to:
  /// **'± {metres} m'**
  String tracePrecision(String metres);

  /// No description provided for @traceVitesse.
  ///
  /// In fr, this message translates to:
  /// **'{vitesse} km/h'**
  String traceVitesse(String vitesse);

  /// No description provided for @traceTroncon.
  ///
  /// In fr, this message translates to:
  /// **'Tronçon {numero}'**
  String traceTroncon(int numero);

  /// No description provided for @traceEcartes.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} point(s) écarté(s) du tracé (précision au-delà de 15 m ou inconnue) : gardés dans les données.'**
  String traceEcartes(int nombre);

  /// No description provided for @traceIntervalle.
  ///
  /// In fr, this message translates to:
  /// **'Intervalle d\'enregistrement'**
  String get traceIntervalle;

  /// No description provided for @traceModeSecondes.
  ///
  /// In fr, this message translates to:
  /// **'Secondes'**
  String get traceModeSecondes;

  /// No description provided for @traceModeMetres.
  ///
  /// In fr, this message translates to:
  /// **'Mètres'**
  String get traceModeMetres;

  /// No description provided for @traceValeurSecondes.
  ///
  /// In fr, this message translates to:
  /// **'Un point toutes les {valeur} s'**
  String traceValeurSecondes(int valeur);

  /// No description provided for @traceValeurMetres.
  ///
  /// In fr, this message translates to:
  /// **'Un point tous les {valeur} m'**
  String traceValeurMetres(int valeur);

  /// No description provided for @traceOrigineFormulaire.
  ///
  /// In fr, this message translates to:
  /// **'Valeur du formulaire'**
  String get traceOrigineFormulaire;

  /// No description provided for @traceOrigineAgent.
  ///
  /// In fr, this message translates to:
  /// **'Valeur choisie sur le téléphone'**
  String get traceOrigineAgent;

  /// No description provided for @traceBatterie.
  ///
  /// In fr, this message translates to:
  /// **'Batterie consommée depuis le départ : {pourcentage} %'**
  String traceBatterie(int pourcentage);

  /// No description provided for @traceBatterieNonMesuree.
  ///
  /// In fr, this message translates to:
  /// **'Batterie consommée : non mesurée (téléphone mis en charge, ou niveau illisible).'**
  String get traceBatterieNonMesuree;

  /// No description provided for @traceTroncons.
  ///
  /// In fr, this message translates to:
  /// **'Tronçons'**
  String get traceTroncons;

  /// No description provided for @traceTronconDetail.
  ///
  /// In fr, this message translates to:
  /// **'{points} pts · {distance} km'**
  String traceTronconDetail(int points, String distance);

  /// No description provided for @traceCoupurePlusTot.
  ///
  /// In fr, this message translates to:
  /// **'Finir le tronçon {numero} un point plus tôt'**
  String traceCoupurePlusTot(int numero);

  /// No description provided for @traceCoupurePlusTard.
  ///
  /// In fr, this message translates to:
  /// **'Finir le tronçon {numero} un point plus tard'**
  String traceCoupurePlusTard(int numero);

  /// No description provided for @traceQuestionsTroncon.
  ///
  /// In fr, this message translates to:
  /// **'Tronçon {numero} : ses questions'**
  String traceQuestionsTroncon(int numero);

  /// No description provided for @traceARenseigner.
  ///
  /// In fr, this message translates to:
  /// **'à renseigner'**
  String get traceARenseigner;

  /// No description provided for @traceRenseigne.
  ///
  /// In fr, this message translates to:
  /// **'renseigné'**
  String get traceRenseigne;

  /// No description provided for @traceEnregistrerTroncon.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrer le tronçon'**
  String get traceEnregistrerTroncon;

  /// No description provided for @traceExporterGpx.
  ///
  /// In fr, this message translates to:
  /// **'Exporter le trajet (GPX)'**
  String get traceExporterGpx;

  /// No description provided for @traceGpxExporte.
  ///
  /// In fr, this message translates to:
  /// **'Trajet exporté sur le téléphone : {chemin}'**
  String traceGpxExporte(String chemin);

  /// No description provided for @traceFondHorsLigne.
  ///
  /// In fr, this message translates to:
  /// **'Fond de carte hors ligne : pas encore. Les tuiles déjà vues restent en cache sur le téléphone ; le téléchargement à l\'avance attend des tuiles servies par la FNCT (F4.6).'**
  String get traceFondHorsLigne;

  /// No description provided for @traceNotifTitre.
  ///
  /// In fr, this message translates to:
  /// **'SIIPI Terrain — trajet'**
  String get traceNotifTitre;

  /// No description provided for @traceNotifEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Le trajet s\'enregistre, écran éteint compris.'**
  String get traceNotifEnCours;

  /// No description provided for @traceNotifPause.
  ///
  /// In fr, this message translates to:
  /// **'Trajet en pause.'**
  String get traceNotifPause;

  /// No description provided for @traceRelance.
  ///
  /// In fr, this message translates to:
  /// **'Le trajet a repris après un arrêt de l\'application : aucun point déjà enregistré n\'est perdu.'**
  String get traceRelance;

  /// No description provided for @traceNotifGpsCoupe.
  ///
  /// In fr, this message translates to:
  /// **'Position coupée : le trajet ne s\'enregistre plus. Réactivez la localisation.'**
  String get traceNotifGpsCoupe;

  /// No description provided for @traceGpsCoupe.
  ///
  /// In fr, this message translates to:
  /// **'Position coupée : aucun point ne s\'enregistre'**
  String get traceGpsCoupe;

  /// No description provided for @traceOrigineDefaut.
  ///
  /// In fr, this message translates to:
  /// **'Valeur par défaut de SIIPI (le formulaire n\'en donne pas)'**
  String get traceOrigineDefaut;

  /// No description provided for @traceCoupureCurseur.
  ///
  /// In fr, this message translates to:
  /// **'Fin du tronçon {numero} : point {rang}'**
  String traceCoupureCurseur(int numero, int rang);

  /// No description provided for @traceCoupureSurCarte.
  ///
  /// In fr, this message translates to:
  /// **'La coupure que vous déplacez est marquée sur la carte, au-dessus.'**
  String get traceCoupureSurCarte;

  /// No description provided for @gpxPoint.
  ///
  /// In fr, this message translates to:
  /// **'Point {numero}'**
  String gpxPoint(int numero);

  /// No description provided for @gpxDescription.
  ///
  /// In fr, this message translates to:
  /// **'{traces} points tracés, {ecartes} écartés pour leur précision (gardés dans SIIPI)'**
  String gpxDescription(int traces, int ecartes);

  /// No description provided for @interditTraceSansTrajet.
  ///
  /// In fr, this message translates to:
  /// **'Ce formulaire n\'a pas de trajet.'**
  String get interditTraceSansTrajet;

  /// No description provided for @interditTraceSansEngin.
  ///
  /// In fr, this message translates to:
  /// **'Choisissez d\'abord l\'engin : un trajet appartient à la collecte et à son engin.'**
  String get interditTraceSansEngin;

  /// No description provided for @interditTraceFormulaireSansEngin.
  ///
  /// In fr, this message translates to:
  /// **'Ce formulaire ne désigne aucun engin : le trajet ne s\'enregistre pas.'**
  String get interditTraceFormulaireSansEngin;

  /// No description provided for @interditTraceEnginDecritSansType.
  ///
  /// In fr, this message translates to:
  /// **'Choisissez d\'abord le type d\'engin (« Autre » convient) : avec les chiffres du matricule, il décrit l\'engin du trajet.'**
  String get interditTraceEnginDecritSansType;

  /// No description provided for @interditTraceEnginDecritSansMatricule.
  ///
  /// In fr, this message translates to:
  /// **'Saisissez d\'abord les chiffres du matricule : avec le type d\'engin, ils décrivent l\'engin du trajet.'**
  String get interditTraceEnginDecritSansMatricule;

  /// No description provided for @interditTraceEnginDecritSansTypeNiMatricule.
  ///
  /// In fr, this message translates to:
  /// **'Choisissez d\'abord le type d\'engin et saisissez les chiffres du matricule : ils décrivent l\'engin du trajet.'**
  String get interditTraceEnginDecritSansTypeNiMatricule;

  /// No description provided for @interditTraceEnginDecritMatriculeIllisible.
  ///
  /// In fr, this message translates to:
  /// **'Le matricule s\'écrit en chiffres seulement (sans le code) : corrigez-le pour lancer le trajet.'**
  String get interditTraceEnginDecritMatriculeIllisible;

  /// No description provided for @interditTraceEnginDecritMatriculeHorsContrainte.
  ///
  /// In fr, this message translates to:
  /// **'Le matricule ne respecte pas la règle du formulaire (voyez sa question) : complétez-le pour lancer le trajet.'**
  String get interditTraceEnginDecritMatriculeHorsContrainte;

  /// No description provided for @interditTraceAutreCollecte.
  ///
  /// In fr, this message translates to:
  /// **'Un trajet est déjà en cours pour une autre collecte : arrêtez-le d\'abord.'**
  String get interditTraceAutreCollecte;

  /// No description provided for @interditTracePosition.
  ///
  /// In fr, this message translates to:
  /// **'Position refusée ou désactivée : autorisez-la pour enregistrer le trajet.'**
  String get interditTracePosition;

  /// No description provided for @interditTraceSansPoints.
  ///
  /// In fr, this message translates to:
  /// **'Ce formulaire n\'a pas de points à poser.'**
  String get interditTraceSansPoints;

  /// No description provided for @interditTraceEtat.
  ///
  /// In fr, this message translates to:
  /// **'Ce geste ne va pas avec l\'état du trajet.'**
  String get interditTraceEtat;

  /// No description provided for @interditTraceGpsDesactive.
  ///
  /// In fr, this message translates to:
  /// **'La localisation est désactivée : activez-la pour enregistrer le trajet.'**
  String get interditTraceGpsDesactive;

  /// No description provided for @interditTracePositionPerimee.
  ///
  /// In fr, this message translates to:
  /// **'Position trop ancienne (plus de 30 s) : attendez que la carte retrouve votre position pour poser le point.'**
  String get interditTracePositionPerimee;

  /// No description provided for @coupureAucunTroncon.
  ///
  /// In fr, this message translates to:
  /// **'Lancez le trajet avant de couper.'**
  String get coupureAucunTroncon;

  /// No description provided for @coupureTronconVide.
  ///
  /// In fr, this message translates to:
  /// **'Le tronçon en cours n\'a encore aucun point.'**
  String get coupureTronconVide;

  /// No description provided for @coupureHorsBornes.
  ///
  /// In fr, this message translates to:
  /// **'Chaque tronçon garde au moins un point.'**
  String get coupureHorsBornes;

  /// No description provided for @coupurePasUneCoupure.
  ///
  /// In fr, this message translates to:
  /// **'Il n\'y a pas de coupure à cet endroit.'**
  String get coupurePasUneCoupure;

  /// No description provided for @positionPasEncore.
  ///
  /// In fr, this message translates to:
  /// **'Position pas encore connue : attendez qu\'elle s\'affiche sur la carte.'**
  String get positionPasEncore;

  /// No description provided for @terminerArreteTrajet.
  ///
  /// In fr, this message translates to:
  /// **'Terminer arrête le trajet.'**
  String get terminerArreteTrajet;

  /// No description provided for @anomalieTrajetAbsent.
  ///
  /// In fr, this message translates to:
  /// **'Le trajet est requis : lancez-le et laissez-le enregistrer au moins un point fiable.'**
  String get anomalieTrajetAbsent;

  /// No description provided for @anomalieTronconARenseigner.
  ///
  /// In fr, this message translates to:
  /// **'à renseigner pour le tronçon {numero}'**
  String anomalieTronconARenseigner(int numero);

  /// No description provided for @anomalieEnginAbsent.
  ///
  /// In fr, this message translates to:
  /// **'L\'engin n\'est plus choisi : un trajet appartient à la collecte et à son engin. Choisissez-le de nouveau.'**
  String get anomalieEnginAbsent;

  /// No description provided for @anomalieEnginDecritIncomplet.
  ///
  /// In fr, this message translates to:
  /// **'Le type d\'engin et les chiffres du matricule décrivent l\'engin du trajet : renseignez-les de nouveau.'**
  String get anomalieEnginDecritIncomplet;

  /// No description provided for @fermer.
  ///
  /// In fr, this message translates to:
  /// **'Fermer'**
  String get fermer;

  /// No description provided for @objetLibre.
  ///
  /// In fr, this message translates to:
  /// **'Objet libre : note, son, photo, vidéo'**
  String get objetLibre;

  /// No description provided for @objetNote.
  ///
  /// In fr, this message translates to:
  /// **'Note écrite'**
  String get objetNote;

  /// No description provided for @objetSon.
  ///
  /// In fr, this message translates to:
  /// **'Son'**
  String get objetSon;

  /// No description provided for @objetPhoto.
  ///
  /// In fr, this message translates to:
  /// **'Photo'**
  String get objetPhoto;

  /// No description provided for @objetVideo.
  ///
  /// In fr, this message translates to:
  /// **'Vidéo'**
  String get objetVideo;

  /// No description provided for @objetChoisir.
  ///
  /// In fr, this message translates to:
  /// **'Prendre un objet libre, sans quitter la collecte'**
  String get objetChoisir;

  /// No description provided for @objetNoteAide.
  ///
  /// In fr, this message translates to:
  /// **'Ce que vous avez vu'**
  String get objetNoteAide;

  /// No description provided for @objetGarder.
  ///
  /// In fr, this message translates to:
  /// **'Garder'**
  String get objetGarder;

  /// No description provided for @objetSonEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrement : {secondes} s sur {max} s'**
  String objetSonEnCours(int secondes, int max);

  /// No description provided for @objetSonArreter.
  ///
  /// In fr, this message translates to:
  /// **'Arrêter et garder'**
  String get objetSonArreter;

  /// No description provided for @objetGarde.
  ///
  /// In fr, this message translates to:
  /// **'Objet gardé, à sa position sur la carte.'**
  String get objetGarde;

  /// No description provided for @objetGardeSansPosition.
  ///
  /// In fr, this message translates to:
  /// **'Objet gardé sans position : la carte n\'avait pas de position de moins de 30 s.'**
  String get objetGardeSansPosition;

  /// No description provided for @objetRefusCollecteFigee.
  ///
  /// In fr, this message translates to:
  /// **'La collecte est terminée : rouvrez-la pour prendre un objet.'**
  String get objetRefusCollecteFigee;

  /// No description provided for @objetRefusNoteVide.
  ///
  /// In fr, this message translates to:
  /// **'La note est vide.'**
  String get objetRefusNoteVide;

  /// No description provided for @objetRefusNoteTropLongue.
  ///
  /// In fr, this message translates to:
  /// **'Note trop longue : {max} caractères au plus.'**
  String objetRefusNoteTropLongue(int max);

  /// No description provided for @objetRefusTropLourd.
  ///
  /// In fr, this message translates to:
  /// **'Fichier trop lourd : {max} Mo au plus. Reprenez-le plus court.'**
  String objetRefusTropLourd(int max);

  /// No description provided for @objetRefusTropLong.
  ///
  /// In fr, this message translates to:
  /// **'Trop long : {max} s au plus. Reprenez-le plus court.'**
  String objetRefusTropLong(int max);

  /// No description provided for @objetRefusCollecteTropLourde.
  ///
  /// In fr, this message translates to:
  /// **'Les médias de cette collecte dépasseraient {max} Mo : retirez-en un, ou terminez la collecte et commencez-en une autre.'**
  String objetRefusCollecteTropLourde(int max);

  /// No description provided for @objetRefusFichierIllisible.
  ///
  /// In fr, this message translates to:
  /// **'L\'appareil n\'a rien rendu de lisible : reprenez l\'objet.'**
  String get objetRefusFichierIllisible;

  /// No description provided for @objetRefusMicro.
  ///
  /// In fr, this message translates to:
  /// **'Micro refusé : autorisez-le dans les réglages du téléphone pour enregistrer un son.'**
  String get objetRefusMicro;

  /// No description provided for @objetRefusAppareil.
  ///
  /// In fr, this message translates to:
  /// **'L\'appareil n\'a pas pu prendre l\'objet (appareil photo ou micro occupé, refusé ou en échec) : réessayez.'**
  String get objetRefusAppareil;

  /// No description provided for @objetsTitre.
  ///
  /// In fr, this message translates to:
  /// **'Objets libres de la collecte'**
  String get objetsTitre;

  /// No description provided for @objetsAucun.
  ///
  /// In fr, this message translates to:
  /// **'Aucun objet libre pour cette collecte.'**
  String get objetsAucun;

  /// No description provided for @objetTroncon.
  ///
  /// In fr, this message translates to:
  /// **'tronçon {numero}'**
  String objetTroncon(int numero);

  /// No description provided for @objetSansPosition.
  ///
  /// In fr, this message translates to:
  /// **'sans position'**
  String get objetSansPosition;

  /// No description provided for @objetDuree.
  ///
  /// In fr, this message translates to:
  /// **'{secondes} s'**
  String objetDuree(int secondes);

  /// No description provided for @objetRetirer.
  ///
  /// In fr, this message translates to:
  /// **'Retirer'**
  String get objetRetirer;

  /// No description provided for @objetRetirerConfirmer.
  ///
  /// In fr, this message translates to:
  /// **'Retirer cet objet ? Il n\'a pas quitté le téléphone : il ne partira pas.'**
  String get objetRetirerConfirmer;

  /// No description provided for @objetsRattachementApres.
  ///
  /// In fr, this message translates to:
  /// **'Ces objets ne répondent à aucune question : SIIPI les rattachera ensuite à un élément du circuit.'**
  String get objetsRattachementApres;

  /// No description provided for @etatPrete.
  ///
  /// In fr, this message translates to:
  /// **'Prête, non envoyée'**
  String get etatPrete;

  /// No description provided for @accueilPretes.
  ///
  /// In fr, this message translates to:
  /// **'Prêtes à envoyer ({nombre})'**
  String accueilPretes(int nombre);

  /// No description provided for @accueilPretesExplication.
  ///
  /// In fr, this message translates to:
  /// **'Enregistrées sur ce téléphone. Rien ne part vers SIIPI tant que vous ne choisissez pas « Envoyer ».'**
  String get accueilPretesExplication;

  /// No description provided for @envoyer.
  ///
  /// In fr, this message translates to:
  /// **'Envoyer'**
  String get envoyer;

  /// No description provided for @envoyerTout.
  ///
  /// In fr, this message translates to:
  /// **'Envoyer tout'**
  String get envoyerTout;

  /// No description provided for @modifier.
  ///
  /// In fr, this message translates to:
  /// **'Modifier'**
  String get modifier;

  /// No description provided for @voir.
  ///
  /// In fr, this message translates to:
  /// **'Voir'**
  String get voir;

  /// No description provided for @termineeLe.
  ///
  /// In fr, this message translates to:
  /// **'Terminée le {date}'**
  String termineeLe(String date);

  /// No description provided for @rappelPretes.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} collecte(s) prête(s) attendent depuis plus de 7 jours : envoyez-les, ou modifiez-les avant de les envoyer. Rien ne part tout seul.'**
  String rappelPretes(int nombre);

  /// No description provided for @envoiDemande.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} collecte(s) mise(s) dans la file d\'envoi : elles partent dès que le réseau le permet.'**
  String envoiDemande(int nombre);

  /// No description provided for @filePretesNonEnvoyees.
  ///
  /// In fr, this message translates to:
  /// **'Rien dans la file d\'envoi ; {nombre} collecte(s) prête(s), non envoyée(s).'**
  String filePretesNonEnvoyees(int nombre);

  /// No description provided for @importerFormulaire.
  ///
  /// In fr, this message translates to:
  /// **'Importer un formulaire'**
  String get importerFormulaire;

  /// No description provided for @importerFormulaireAide.
  ///
  /// In fr, this message translates to:
  /// **'Un XLSForm (.xlsx ou .xls) choisi dans les fichiers du téléphone. SIIPI le contrôle comme au portail ; s\'il passe, il est en service aussitôt pour votre commune.'**
  String get importerFormulaireAide;

  /// No description provided for @importEnCours.
  ///
  /// In fr, this message translates to:
  /// **'Import en cours…'**
  String get importEnCours;

  /// No description provided for @importReussi.
  ///
  /// In fr, this message translates to:
  /// **'Formulaire « {titre} » importé (version {numero}) : il est en service pour votre commune.'**
  String importReussi(String titre, int numero);

  /// No description provided for @importReussiSansSynchro.
  ///
  /// In fr, this message translates to:
  /// **'Formulaire « {titre} » importé (version {numero}) : il apparaîtra à la prochaine synchronisation.'**
  String importReussiSansSynchro(String titre, int numero);

  /// No description provided for @importDejaEnService.
  ///
  /// In fr, this message translates to:
  /// **'Ce fichier est déjà en service pour votre commune (« {titre} ») : rien n\'a été ajouté.'**
  String importDejaEnService(String titre);

  /// No description provided for @importHorsReseau.
  ///
  /// In fr, this message translates to:
  /// **'Pas de réseau : l\'import demande une connexion. Rien n\'est gardé en attente ; recommencez avec du réseau.'**
  String get importHorsReseau;

  /// No description provided for @importExtension.
  ///
  /// In fr, this message translates to:
  /// **'Choisissez un classeur Excel (.xlsx ou .xls).'**
  String get importExtension;

  /// No description provided for @importTropGros.
  ///
  /// In fr, this message translates to:
  /// **'Fichier trop volumineux : un formulaire pèse 8 Mo au plus.'**
  String get importTropGros;

  /// No description provided for @importLectureImpossible.
  ///
  /// In fr, this message translates to:
  /// **'Le fichier n\'a pas pu être lu sur le téléphone. Réessayez, ou copiez-le d\'abord dans la mémoire du téléphone.'**
  String get importLectureImpossible;

  /// No description provided for @importRefuseServeur.
  ///
  /// In fr, this message translates to:
  /// **'Import refusé par SIIPI : {message}'**
  String importRefuseServeur(String message);

  /// No description provided for @importRefuseTitre.
  ///
  /// In fr, this message translates to:
  /// **'Formulaire refusé'**
  String get importRefuseTitre;

  /// No description provided for @importRefuseExplication.
  ///
  /// In fr, this message translates to:
  /// **'SIIPI a refusé « {fichier} » : rien n\'est enregistré. Corrigez chaque point dans le tableur, puis importez de nouveau.'**
  String importRefuseExplication(String fichier);

  /// No description provided for @importNombreErreurs.
  ///
  /// In fr, this message translates to:
  /// **'{nombre} erreur(s)'**
  String importNombreErreurs(int nombre);

  /// No description provided for @importLieuClasseur.
  ///
  /// In fr, this message translates to:
  /// **'Le classeur'**
  String get importLieuClasseur;

  /// No description provided for @importLieuFeuille.
  ///
  /// In fr, this message translates to:
  /// **'Feuille {feuille}'**
  String importLieuFeuille(String feuille);

  /// No description provided for @importLieuLigne.
  ///
  /// In fr, this message translates to:
  /// **'Feuille {feuille}, ligne {ligne}'**
  String importLieuLigne(String feuille, int ligne);

  /// No description provided for @importLieuColonne.
  ///
  /// In fr, this message translates to:
  /// **'colonne {colonne}'**
  String importLieuColonne(String colonne);

  /// No description provided for @importMessagesEnFrancais.
  ///
  /// In fr, this message translates to:
  /// **'Les messages de SIIPI sont rédigés en français.'**
  String get importMessagesEnFrancais;
}

class _TextesDelegate extends LocalizationsDelegate<Textes> {
  const _TextesDelegate();

  @override
  Future<Textes> load(Locale locale) {
    return SynchronousFuture<Textes>(lookupTextes(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_TextesDelegate old) => false;
}

Textes lookupTextes(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return TextesAr();
    case 'fr':
      return TextesFr();
  }

  throw FlutterError(
    'Textes.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
