// Client HTTP vers l'API SIIPI.
//
// Les types des réponses sont générés depuis le contrat OpenAPI servi par
// l'API (npm run types:api) : un champ renommé côté serveur casse la
// compilation du front-end au lieu de produire une page blanche à l'exécution.

import type { paths } from './api-types';

// Toutes les requêtes passent par /api, sur l'origine de la page : le serveur
// de développement (vite.config.ts) et le reverse proxy de production y font
// tous deux suivre vers l'API. Le navigateur n'a donc jamais à franchir une
// frontière d'origine — ce qui supprime CORS en développement et évite les
// blocages de requêtes vers un autre port de localhost.
const BASE = import.meta.env.VITE_API_URL || '/api';
const CLE_JETON = 'siipi.jeton';

export class ErreurApi extends Error {
  constructor(
    public readonly statut: number,
    message: string
  ) {
    super(message);
    this.name = 'ErreurApi';
  }
}

export function lireJeton(): string | null {
  try {
    return window.localStorage.getItem(CLE_JETON);
  } catch {
    return null;
  }
}

export function ecrireJeton(jeton: string | null): void {
  try {
    if (jeton) window.localStorage.setItem(CLE_JETON, jeton);
    else window.localStorage.removeItem(CLE_JETON);
  } catch {
    // Sans stockage, la session ne survit pas au rechargement.
  }
}

// UNE SESSION EXPIRÉE SE FERME. Le jeton vaut huit heures (JWT_EXPIRES_IN).
// Il n'était vérifié qu'au chargement de la page : un portail laissé ouvert la
// nuit continuait d'envoyer un jeton périmé, et chaque écran affichait « Token
// invalide ou expiré » avec un bouton « Réessayer » qui ne pouvait pas réussir.
// Désormais, la première réponse 401 à une requête qui portait un jeton
// referme la session et le signale : l'application revient à l'écran de
// connexion, qui dit pourquoi.
export const EVENEMENT_SESSION_EXPIREE = 'siipi:session-expiree';

function constaterSession(reponse: Response, jeton: string | null, chemin: string) {
  // Une connexion refusée (mot de passe erroné) n'est pas une session expirée.
  if (reponse.status !== 401 || !jeton || chemin.startsWith('/auth/login')) return;
  ecrireJeton(null);
  window.dispatchEvent(new Event(EVENEMENT_SESSION_EXPIREE));
}

/**
 * Le message d'un refus de l'API. « Requête invalide. » seul ne dit pas quoi corriger :
 * le refus de zod nomme le champ et la règle (« Remplissage (%) : 1 décimale au plus. »)
 * dans `details`, qu'aucun écran ne lisait. Chaque précision est reprise une fois, quel
 * que soit le nombre de lignes d'un lot qui la portent.
 */
function messageDeRefus(corps: unknown, defaut: string): string {
  const c = corps as { error?: unknown; details?: { formErrors?: unknown; fieldErrors?: unknown } } | null;
  const message = typeof c?.error === 'string' && c.error !== '' ? c.error : defaut;
  const d = c?.details;
  const formes = Array.isArray(d?.formErrors) ? d.formErrors : [];
  const champs = d?.fieldErrors && typeof d.fieldErrors === 'object' ? Object.values(d.fieldErrors as Record<string, unknown>).flat() : [];
  const precisions = [
    ...new Set([...formes, ...champs].filter((x): x is string => typeof x === 'string' && x.trim() !== '' && !MESSAGE_ZOD_PAR_DEFAUT.test(x))),
  ];
  return precisions.length > 0 ? `${message} ${precisions.join(' ')}` : message;
}

// Les messages par défaut de zod, en anglais (« Required », « Expected number, received
// string »…) : ils ne disent rien à un directeur francophone ou arabophone. Seules les
// précisions écrites par le projet, en français, s'ajoutent au refus.
const MESSAGE_ZOD_PAR_DEFAUT =
  /^(Required|Expected .*|Invalid\b.*|Unrecognized key\(s\) in object.*|(String|Number|Array|Set|BigInt|Date) must .*|Too (small|big).*|Unknown error.*)$/;

async function requete<T>(chemin: string, options: RequestInit = {}): Promise<T> {
  const jeton = lireJeton();
  const entetes: Record<string, string> = {
    'Content-Type': 'application/json',
    ...(options.headers as Record<string, string> | undefined),
  };
  if (jeton) entetes.Authorization = `Bearer ${jeton}`;

  let reponse: Response;
  try {
    reponse = await fetch(`${BASE}${chemin}`, { ...options, headers: entetes });
  } catch {
    throw new ErreurApi(0, "Le serveur est injoignable. Vérifiez que l'API est démarrée.");
  }

  if (!reponse.ok) {
    constaterSession(reponse, jeton, chemin);
    let message = `Erreur ${reponse.status}`;
    try {
      message = messageDeRefus(await reponse.json(), message);
    } catch {
      /* réponse non JSON */
    }
    throw new ErreurApi(reponse.status, message);
  }

  if (reponse.status === 204) return undefined as T;
  return (await reponse.json()) as T;
}

type Reponse<C extends keyof paths, M extends keyof paths[C]> = paths[C][M] extends {
  responses: { 200: { content: { 'application/json': infer R } } };
}
  ? R
  : never;

/**
 * Comme ci-dessus, pour une route qui CRÉE : sa réponse porte 201, non 200.
 * Deux aides plutôt qu'une seule qui accepterait les deux : un dépôt qui se
 * mettrait à répondre 200 serait un changement de contrat, et il doit casser
 * la compilation plutôt que passer inaperçu.
 */
type ReponseCreee<C extends keyof paths, M extends keyof paths[C]> = paths[C][M] extends {
  responses: { 201: { content: { 'application/json': infer R } } };
}
  ? R
  : never;

/**
 * Le CORPS attendu par une route, tel que le contrat le décrit.
 *
 * Les entrées de ce client prennent historiquement un `Record<string, unknown>`
 * : le contrat protège alors ce qui revient de l'API, mais rien de ce qu'on lui
 * envoie. Un champ mal orthographié part sans bruit, l'API l'ignore, et la
 * donnée manque en base sans qu'aucune erreur n'apparaisse nulle part.
 *
 * À employer pour les nouvelles entrées, et à étendre aux anciennes au fil des
 * passages.
 *
 * « requestBody » PLUTÔT QUE « requestBody? » : aucune route de ce contrat ne
 * pose `required: true` sur son corps — l'OpenAPI 3.1 généré ne le porte pas,
 * et openapi-typescript en déduit un `requestBody?:` optionnel pour toutes,
 * y compris celles qui l'exigent réellement en pratique (POST /fichiers en
 * tête). Matcher sur la version optionnelle est donc la seule qui extrait
 * quelque chose ; matcher sur la version obligatoire rendrait `never` pour
 * chaque route et romprait le typage en silence à la moindre régénération.
 */
type Corps<C extends keyof paths, M extends keyof paths[C]> = paths[C][M] extends {
  requestBody?: { content: { 'application/json': infer B } };
}
  ? B
  : never;

export type Utilisateur = Reponse<'/auth/me', 'get'>;
export type ParametresCommune = Reponse<'/communes/{id}/parametres', 'get'>;
export type ChangementPreferences = Corps<'/comptes/moi/preferences', 'put'>;
// --- Découpage validé et versionné (Jalon 7) ---------------------------------
export type VersionDecoupage = Reponse<'/decoupage/versions', 'get'>[number];
export type VersionDecoupageDetail = Reponse<'/decoupage/versions/{id}', 'get'>;
export type PropositionDecoupage = Corps<'/decoupage/propositions', 'post'>;
// --- Indicateurs (5 axes), déclarations, DMA (Jalon 8 ; refonte, lot 1) ------
export type KpiCommune = Reponse<'/kpi/5-axes', 'get'>;
export type ResultatIndicateur = KpiCommune['indicateurs'][number];
// Refonte, lot 3 : les séries, ce qui manque, le repère du gouvernorat.
export type IndicateurCatalogue = Reponse<'/kpi/indicateurs', 'get'>['indicateurs'][number];
export type PointSerie = Reponse<'/kpi/serie', 'get'>[number];
export type PointSeriesCommune = Reponse<'/kpi/series', 'get'>[number];
export type PointReference = Reponse<'/kpi/reference-gouvernorat', 'get'>[number];
export type ManqueIndicateur = Reponse<'/kpi/manques', 'get'>[number];
// Refonte, lot 5 : « Ma commune dans SIIPI ».
export type CompletudeCommune = Reponse<'/kpi/completude', 'get'>;
// La couche WaPla (lot W3) : bilans de planification, à part de SIIPI.
export type BilanWapla = Reponse<'/wapla/bilans/{id}', 'get'>;
export type ResumeBilanWapla = Reponse<'/wapla/bilans', 'get'>[number];
export type EntreeBilanWapla = BilanWapla['entrees'][number];
export type AmorceWapla = Reponse<'/wapla/amorce', 'get'>;
export type EntreeAmorceWapla = AmorceWapla['entrees'][number];
export type LigneBilanWapla = Reponse<'/wapla/bilans/{id}/export', 'get'>[number];
export type ScenarioWapla = Reponse<'/wapla/scenarios/{id}', 'get'>;
export type ResumeScenarioWapla = Reponse<'/wapla/bilans/{id}/scenarios', 'get'>[number];
export type AgregatsWapla = Reponse<'/wapla/agregats', 'get'>;
export type DistrictsFnct = Reponse<'/kpi/districts', 'get'>;
export type ElementCompletude = CompletudeCommune['elements'][number];
export type DependanceIndicateur = Reponse<'/kpi/dependances', 'get'>[number];
export type SaisieDeclarations = Corps<'/kpi/declarations/{communeId}/{annee}', 'put'>;
export type DeclarationsKpi = Reponse<'/kpi/declarations/{communeId}/{annee}', 'get'>;
export type NiveauKpi = 'commune' | 'gouvernorat' | 'district' | 'national';
// --- Registres et lieux : les sources automatisées des KPI -------------------
export type Lieu = Reponse<'/poi', 'get'>[number];
export type SaisieLieu = Corps<'/poi', 'post'>;
export type LieuPublic = Reponse<'/citoyen/lieux', 'get'>[number];
export type NomRegistre = 'carburant' | 'fins-de-poste' | 'epi' | 'incidents' | 'commerces' | 'conventions';
/** Les registres qui se saisissent ici : les établissements ont leurs routes (/etablissements, jalon G). */
// Les établissements (G2a) et les conventions (G4a) ne s'écrivent plus par le registre générique.
export type NomRegistreSaisi = Exclude<NomRegistre, 'commerces' | 'conventions'>;
export type LigneGouvernorat = Reponse<'/observatoire/gouvernorats', 'get'>[number];
// Refonte, lot 4 : le déploiement mois par mois, la répartition d'un indicateur, la carte.
export type LigneActivite = Reponse<'/observatoire/activite', 'get'>[number];
export type LigneRepartition = Reponse<'/kpi/repartition', 'get'>[number];
export type ContoursGouvernorats = Reponse<'/observatoire/contours-gouvernorats', 'get'>;
export type CarteCommunes = Reponse<'/observatoire/carte-communes', 'get'>;
export type NiveauActivite = 'national' | 'gouvernorat' | 'district';
export type StatutCommune = Reponse<'/observatoire/deploiement', 'get'>[number];

// --- Espace citoyen --------------------------------------------------------
export type AdresseCitoyen = Reponse<'/citoyen/adresse', 'get'>;
export type HoraireCollecte = Reponse<'/citoyen/horaires', 'get'>[number];
export type AnnonceCollecte = Reponse<'/citoyen/annonces', 'get'>[number];
export type PointCarte = Reponse<'/citoyen/carte', 'get'>[number];
export type NotificationCitoyen = Reponse<'/citoyen/notifications', 'get'>[number];
export type PreferenceNotification = Reponse<'/citoyen/preferences', 'get'>[number];
export type EtatCourriel = Reponse<'/courriel/etat', 'get'>;
export type EssaiCourriel = Reponse<'/courriel/essai', 'post'>;
export type TransmissionProvisoire = Pick<Reponse<'/comptes/{id}/mot-de-passe', 'post'>, 'courriel' | 'motDePasseProvisoire'>;
export type CollecteurAgree = Reponse<'/enlevements/collecteurs', 'get'>[number];

// --- Espace communal -------------------------------------------------------
export type Circuit = Reponse<'/circuits', 'get'>[number];
export type Compte = Reponse<'/comptes', 'get'>[number];
export type Vehicule = Reponse<'/trucks', 'get'>[number];
export type EtatDuParc = Reponse<'/trucks/etat', 'get'>;
export type ClasseEngin = Reponse<'/trucks/classes', 'get'>[number];
export type DensiteReference = Reponse<'/volumetrie/densites', 'get'>[number];
export type TonnageEstimeCircuit = Reponse<'/volumetrie/tonnage', 'get'>[number];
// Lot C : le coût de collecte, et les références du guide sur lesquelles il s'appuie à défaut du réel.
export type CoutCollecte = Reponse<'/cout-collecte', 'get'>;
export type CoutCollecteCircuit = CoutCollecte['circuits'][number];
export type CoutCollecteEngin = CoutCollecte['engins'][number];
export type ReferenceCoutEngin = Reponse<'/cout-collecte/references', 'get'>[number];
// Lot G7b : le tableau de bord des assimilés — une lecture de la base, rien n'y est calculé à l'écran.
export type TableauAssimiles = Reponse<'/assimiles/tableau', 'get'>;
export type LigneLeveesAssimiles = TableauAssimiles['levees'][number];
export type CategorieGisement = TableauAssimiles['gisement']['categories'][number];
export type GisementCommune = NonNullable<TableauAssimiles['gisement']['commune']>;
export type TonnageConventionAssimiles = TableauAssimiles['tonnage']['conventions'][number];
export type DensiteEmployee = TableauAssimiles['tonnage']['densites'][number];
export type Agent = Reponse<'/personnel', 'get'>[number];
// --- Lot 16.3 : carnet de bord, carburant, consommation ----------------------
export type SortieCarnet = Reponse<'/exploitation/carnets', 'get'>[number];
export type Consommation = Reponse<'/exploitation/consommation', 'get'>;
export type QuotaCarburant = Reponse<'/exploitation/quotas', 'get'>[number];
export type DocumentEmis = Reponse<'/documents', 'get'>[number];
export type GabaritDocument = Reponse<'/documents/gabarits', 'get'>[number];
export type TrouDocument = Reponse<'/documents/trous', 'get'>[number];
// --- Lot 16.4 : dossier de déclassement --------------------------------------
export type ConstatDeclassement = Reponse<'/declassement/constat', 'get'>;
export type ConstatEngin = ConstatDeclassement['engins'][number];
export type Immobilisation = Reponse<'/declassement/immobilisations', 'get'>[number];
export type LigneDossierDeclassement = Reponse<'/declassement/dossiers', 'get'>[number];
export type DossierDeclassement = Reponse<'/declassement/dossiers/{id}', 'get'>;
export type LigneEffectif = Reponse<'/personnel/effectif', 'get'>[number];
export type EquipeDuJour = Reponse<'/personnel/equipes', 'get'>[number];
export type FichierDepose = ReponseCreee<'/fichiers', 'post'>;
export type CoutService = Reponse<'/personnel/cout', 'get'>[number];
export type LignePresence = Reponse<'/personnel/presences', 'get'>[number];
export type Publication = Reponse<'/communication', 'get'>[number];
export type Destinataires = Reponse<'/communication/apercu', 'get'>;
export type SondageQuestion = Reponse<'/communication/{id}/questions', 'get'>[number];
export type LigneDepouillement = Reponse<'/communication/{id}/depouillement', 'get'>[number];
export type EnvoiNotification = Reponse<'/communication/envois', 'get'>[number];
export type FichierLimites = Reponse<'/decoupage/lire-fichier', 'post'>;
export type IndicateursCommunication = Reponse<'/communication/indicateurs', 'get'>;
export type Pesee = Reponse<'/pesees', 'get'>[number];
export type PeseeAttendue = Reponse<'/pesees/attendues', 'get'>[number];
export type TonnageCircuit = Reponse<'/pesees/tonnages', 'get'>[number];
export type TonnageMensuel = Reponse<'/pesees/mensuel', 'get'>[number];
export type RedevanceMensuelle = Reponse<'/pesees/redevance', 'get'>[number];
export type ProductionSpecifique = Reponse<'/pesees/production-specifique', 'get'>[number];
// --- Lot 17.5 : rejeu du coût complet d'un bureau d'études ------------------
export type EtudeCoutComplet = Reponse<'/cout-complet/etudes', 'get'>[number];
export type EtudeCoutCompletDetail = Reponse<'/cout-complet/etudes/{id}', 'get'>;
export type ParametreNational = Reponse<'/parametres-nationaux', 'get'>[number];
export type ValeurParametreNational = ParametreNational['historique'][number];
export type Incoherence = Reponse<'/communes/{id}/coherence', 'get'>[number];
// --- Jalon D, lot D4 : la bibliothèque nationale des données ---
export type BibliothequeCatalogue = Reponse<'/bibliotheque', 'get'>;
export type BibliothequeDetail = Reponse<'/bibliotheque/{element}', 'get'>;
// Le connecteur GPS (lot 17.4).
export type ConfigurationGps = Reponse<'/gps/configuration', 'get'>;
export type SaisieConfigurationGps = Corps<'/gps/configuration', 'put'>;
export type ResultatGps = Reponse<'/gps/configuration/essai', 'post'>;
export type BoitierGps = Reponse<'/gps/boitiers', 'get'>[number];
export type PositionsSignaleesGps = Reponse<'/gps/non-rattachees', 'get'>;
export type TracesGps = Reponse<'/gps/traces', 'get'>;
export type EtatExploitation = Reponse<'/supervision/etat', 'get'>;
// --- Jalon D, lot D2 : l'accueil du portail communal ---
export type AccueilCommune = Reponse<'/communes/{id}/accueil', 'get'>;
// --- Lot 18.1 : registre des acteurs informels, derrière le cadre national ---
export type RegistreActeursInformels = Reponse<'/acteurs-informels', 'get'>;
export type ActeurInformel = RegistreActeursInformels['acteurs'][number];
export type CartesPrecollecteur = Reponse<'/cartes-precollecteur', 'get'>;
export type DemandeCarte = CartesPrecollecteur['demandes'][number];
export type DemarcheFormalisation = Reponse<'/acteurs-informels/{id}/demarches', 'get'>[number];
export type CadreSecteurInformel = Reponse<'/observatoire/cadre-secteur-informel', 'get'>;
export type ReglesInformel = Reponse<'/regles-informel', 'get'>;
// --- Lot I3 : la période transitoire du secteur informel ---
export type PeriodeTransitoire = Reponse<'/periode-transitoire', 'get'>;
export type SituationActeur = PeriodeTransitoire['acteurs'][number];
export type AccompagnementActeur = Reponse<'/periode-transitoire/acteurs/{id}', 'get'>;
export type ConversionInformel = Reponse<'/periode-transitoire/conversion', 'get'>;
export type SecteurInformelNational = Reponse<'/periode-transitoire/national', 'get'>;
export type ElementListeNationale = ReglesInformel['listes'][number]['elements'][number];
// --- Jalon F, F1 : les formulaires de terrain ---
export type FormulaireTerrain = Reponse<'/formulaires-terrain/{id}', 'put'>;
export type FormulaireTerrainDetail = Reponse<'/formulaires-terrain/{id}', 'get'>;
export type VersionFormulaireTerrain = FormulaireTerrainDetail['versions_liste'][number];
export type VersionFormulaireAvecDefinition = Reponse<'/formulaires-terrain/versions/{id}', 'get'>;
export type ControleFormulaireTerrain = Reponse<'/formulaires-terrain/controle', 'post'>;
export type ConstatFormulaireTerrain = ControleFormulaireTerrain['erreurs'][number];
export type FormulaireEnService = Reponse<'/formulaires-terrain/en-service', 'get'>[number];
export type VersionFormulaireCreee = ReponseCreee<'/formulaires-terrain', 'post'>;

/** Le fichier d'origine d'une version (XLSForm), pour le rouvrir dans Kobo. */
export function telechargerFormulaireOrigine(versionId: string): Promise<void> {
  return telecharger(`/formulaires-terrain/versions/${encodeURIComponent(versionId)}/fichier`, 'formulaire.xlsx');
}
// --- Jalon F, F1b : l'éditeur simple ---
export type ControleEditionFormulaire = Reponse<'/formulaires-terrain/editeur/controle', 'post'>;
export type ConstatEditionFormulaire = ControleEditionFormulaire['erreurs'][number];
export type SaisieEditeurFormulaire = Corps<'/formulaires-terrain/editeur', 'post'>;
export type DefinitionEditee = SaisieEditeurFormulaire['definition'];
// --- Jalon F, F8 : la logique avancée et l'import dans l'éditeur ---
export type DemandeExpressionEditeur = Corps<'/formulaires-terrain/editeur/expression', 'post'>;
export type LogiqueEditeur = NonNullable<DemandeExpressionEditeur['logique']>;
export type ColonneLogique = DemandeExpressionEditeur['colonne'];
export type ExpressionEditeur = Reponse<'/formulaires-terrain/editeur/expression', 'post'>;
export type OuvertureEditeur = Reponse<'/formulaires-terrain/versions/{id}/editeur', 'get'>;
export type ImportEditeur = Reponse<'/formulaires-terrain/editeur/import', 'post'>;
export type NouvelleVersionEditeur = Corps<'/formulaires-terrain/{id}/editeur', 'post'>;

/** L'export XLSForm d'une version (zip : le classeur et ses fichiers joints), pour Kobo (F1b.7). */
export function telechargerExportFormulaire(versionId: string): Promise<void> {
  return telecharger(`/formulaires-terrain/versions/${encodeURIComponent(versionId)}/export`, 'formulaire_xlsform.zip');
}

// --- Jalon F, F6 : les relevés de terrain dans le portail ---
export type PageRelevesTerrain = Reponse<'/releves-terrain', 'get'>;
export type LigneReleveTerrain = PageRelevesTerrain['collectes'][number];
export type AvisReleveTerrain = FicheReleveTerrain['session']['avis'][number];
/** Les tronçons d'un circuit et leur type, nés d'un relevé de terrain intégré (F6.4). */
export type TronconCircuit = Reponse<'/circuits/{id}/troncons', 'get'>[number];
export type FicheReleveTerrain = Reponse<'/releves-terrain/{id}', 'get'>;
export type IntegrationReleveTerrain = Reponse<'/releves-terrain/{id}/integration', 'post'>;
/** Une collecte en GPX, KML ou GeoJSON (F6.7) : la collecte corrigée, comme un circuit. */
export function telechargerReleveTerrain(id: string, format: FormatFichierCircuit): Promise<void> {
  return telecharger(`/releves-terrain/${encodeURIComponent(id)}/fichier?format=${format}`, `releve.${format}`);
}

// --- Jalon G, lot G1 : les listes des assimilés, les grilles tarifaires ---
export type ListesAssimiles = Reponse<'/listes-assimiles', 'get'>;
export type ElementListeAssimiles = ListesAssimiles['listes'][number]['elements'][number];
export type GrilleTarifaire = Reponse<'/grilles-tarifaires/{id}', 'get'>;
export type SaisieGrilleTarifaire = Corps<'/grilles-tarifaires', 'post'>;
export type ModificationGrilleTarifaire = Corps<'/grilles-tarifaires/{id}', 'put'>;
export type Etablissement = Reponse<'/etablissements/{id}', 'get'>;
export type EtablissementEnregistre = Etablissement & {
  doublons_probables: { id: string; nom: string; statut: Etablissement['statut']; distance_m: number | null; meme_nom: boolean }[];
};
export type SaisieEtablissement = Corps<'/etablissements', 'post'>;
export type StatutEtablissement = Etablissement['statut'];
export type IdentiteEtablissement = Reponse<'/etablissements/{id}/identite', 'get'>;
export type SaisieIdentiteEtablissement = Corps<'/etablissements/{id}/identite', 'put'>;
// --- Jalon G, lot G2b : l'import des établissements (liste TCL, open data) ---
export type ColonnesImportEtablissements = Reponse<'/etablissements/import/colonnes', 'post'>;
export type FichierImportEtablissements = Corps<'/etablissements/import/colonnes', 'post'>;
export type SaisieImportEtablissements = Corps<'/etablissements/import', 'post'>;
export type ApercuImportEtablissements = Reponse<'/etablissements/import', 'post'>;
export type LigneImportEtablissements = ApercuImportEtablissements['lignes'][number];
export type ChampImportEtablissements = ColonnesImportEtablissements['champs'][number]['cle'];
export type ImportEtablissementsJournal = Reponse<'/etablissements/imports', 'get'>[number];
export type CorrespondanceActivite = Reponse<'/etablissements/correspondances-activites', 'get'>[number];
// --- Jalon G, lot G4a : les conventions de propreté ---
export type Convention = Reponse<'/conventions/{id}', 'get'>;
export type ConventionResume = Reponse<'/conventions', 'get'>[number];
export type EtatConvention = ConventionResume['etat'];
export type SaisieConvention = Corps<'/conventions', 'post'>;
export type ModificationConvention = Corps<'/conventions/{id}', 'put'>;
export type LigneConventionSaisie = SaisieConvention['lignes'] extends (infer L)[] | undefined ? L : never;
// --- Jalon G, lot G4b : les avenants et le renouvellement ---
export type AvenantConvention = Reponse<'/conventions/avenants/{id}', 'get'>;
export type SaisieAvenant = Corps<'/conventions/{id}/avenants', 'post'>;
export type ModificationAvenant = Corps<'/conventions/avenants/{id}', 'put'>;
export type Renouvellement = ReponseCreee<'/conventions/{id}/renouveler', 'post'>;
// --- Jalon G, lot G5a : les dessertes et les levées ---
export type Desserte = Reponse<'/dessertes', 'get'>[number];
export type EtatDesserte = Desserte['etat'];
export type SaisieDesserte = Corps<'/dessertes', 'post'>;
export type ClotureDesserte = Corps<'/dessertes/{id}', 'put'>;
export type FeuilleLevees = Reponse<'/levees/feuille', 'get'>;
export type LigneFeuilleLevees = FeuilleLevees['lignes'][number];
export type LotLevees = Corps<'/levees', 'post'>;
export type LeveesEnregistrees = ReponseCreee<'/levees', 'post'>;
export type Levee = Reponse<'/levees', 'get'>[number];
export type StatutLevee = Levee['statut'];
export type SourceLevee = Levee['source'];
export type ColonnesImportLevees = Reponse<'/levees/import/colonnes', 'post'>;
export type FichierImportLevees = Corps<'/levees/import/colonnes', 'post'>;
export type SaisieImportLevees = Corps<'/levees/import', 'post'>;
export type ApercuImportLevees = Reponse<'/levees/import', 'post'>;
export type LigneImportLevees = ApercuImportLevees['lignes'][number];
export type ChampImportLevees = ColonnesImportLevees['champs'][number]['cle'];
export type ImportLeveesJournal = Reponse<'/levees/imports', 'get'>[number];
// --- Jalon G, lot G5b : les campagnes de pesée et les densités des assimilés ---
export type CampagnePesee = Reponse<'/campagnes-pesee', 'get'>[number];
export type CampagnePeseeDetail = Reponse<'/campagnes-pesee/{id}', 'get'>;
export type StatutCampagnePesee = CampagnePesee['statut'];
export type ObjetCampagnePesee = CampagnePesee['objet'];
export type ResultatCampagne = CampagnePeseeDetail['resultats'][number];
export type IndicateurCampagne = ResultatCampagne['indicateur'];
export type EcarteCampagne = CampagnePeseeDetail['ecartes'][number];
export type MesureCampagne = CampagnePeseeDetail['mesures'][number];
export type SaisieCampagnePesee = Corps<'/campagnes-pesee', 'post'>;
export type ModificationCampagnePesee = Corps<'/campagnes-pesee/{id}', 'put'>;
export type PeseeCampagne = Reponse<'/campagnes-pesee/{id}/pesees', 'get'>[number];
export type LotPeseesCampagne = Corps<'/campagnes-pesee/{id}/pesees', 'post'>;
export type SaisiePeseeCampagne = LotPeseesCampagne['pesees'][number];
export type PeseesCampagneEnregistrees = ReponseCreee<'/campagnes-pesee/{id}/pesees', 'post'>;
export type MenageEchantillon = Reponse<'/campagnes-pesee/{id}/menages', 'get'>[number];
export type SaisieMenage = Corps<'/campagnes-pesee/{id}/menages', 'post'>;
export type TrancheRevenu = SaisieMenage['trancheRevenu'];
export type ColonnesImportPesees = Reponse<'/campagnes-pesee/{id}/import/colonnes', 'post'>;
export type FichierImportPesees = Corps<'/campagnes-pesee/{id}/import/colonnes', 'post'>;
export type SaisieImportPesees = Corps<'/campagnes-pesee/{id}/import', 'post'>;
export type ApercuImportPesees = Reponse<'/campagnes-pesee/{id}/import', 'post'>;
export type LigneImportPesees = ApercuImportPesees['lignes'][number];
export type ChampImportPesees = ColonnesImportPesees['champs'][number]['cle'];
export type ImportPeseesJournal = Reponse<'/campagnes-pesee/{id}/imports', 'get'>[number];
export type DensiteAssimiles = Reponse<'/densites-assimiles', 'get'>[number];
export type SaisieDensiteAssimiles = Corps<'/densites-assimiles', 'post'>;
export type TonnageEstimeConvention = Convention['tonnage_estime'][number];
// --- Jalon G, lot G7a : les manquements des établissements ---
export type ConstatAssimile = Reponse<'/constats-assimiles', 'get'>[number];
export type ConstatAssimileDetail = Reponse<'/constats-assimiles/{id}', 'get'>;
export type TypeConstat = ConstatAssimile['type'];
export type StatutConstat = ConstatAssimile['statut'];
export type SanctionConstat = ConstatAssimileDetail['sanctions'][number];
export type NatureSanction = SanctionConstat['nature'];
export type GesteHistoriqueConstat = ConstatAssimileDetail['historique'][number];
export type SaisieConstat = Corps<'/constats-assimiles', 'post'>;
export type SaisieSanction = Corps<'/constats-assimiles/{id}/sanctions', 'post'>;
export type LeveeConstat = Corps<'/constats-assimiles/{id}/lever', 'post'>;
export type MotifConstat = Corps<'/constats-assimiles/{id}/classer', 'post'>;
export type FermetureEtablissement = Reponse<'/etablissements/{id}/fermetures', 'get'>[number];
export type FermeturesApresGeste = Reponse<'/etablissements/{id}/fermetures/{fid}/retirer', 'post'>;
export type CorrectionReferentiel = Reponse<'/observatoire/corrections-referentiel', 'get'>[number];
export type EtatConservation = Reponse<'/fichiers/conservation', 'get'>;
export type DemandeRestauration = ReponseCreee<'/fichiers/{id}/restauration', 'post'>;
export type ControleTerrain = Reponse<'/circuits/controles', 'get'>[number];
export type PerformancePrestataire = Reponse<'/circuits/performance', 'get'>[number];
export type LigneConfrontation = Reponse<'/passages/confrontation', 'get'>[number];
export type IncidentPrestataire = Reponse<'/passages/incidents', 'get'>[number];
export type Reclamation = Reponse<'/tickets', 'get'>[number];
export type PointSuggere = Reponse<'/points-suggeres', 'get'>[number];
export type PublicationDocument = Reponse<'/communication/{id}/documents', 'get'>[number];
export type RapportEtude = Reponse<'/rapports-etudes', 'get'>[number];
export type VersionRapport = Reponse<'/rapports-etudes/{id}/versions', 'get'>[number];
export type FractionReference = Reponse<'/references/fractions', 'get'>[number];
export type Pcgd = Reponse<'/references/pcgd', 'get'>[number];
export type Caracterisation = Reponse<'/references/caracterisations', 'get'>[number];
export type CaracterisationRetenue = Reponse<'/references/caracterisation-retenue', 'get'>;
export type Contact = Reponse<'/contacts', 'get'>[number];
export type ApercuImportCsv = Reponse<'/contacts/import', 'post'>;
export type EcheanceEntretien = Reponse<'/maintenance/echeances', 'get'>[number];
export type InterventionMaintenance = Reponse<'/maintenance/interventions', 'get'>[number];
export type PlanEntretien = Reponse<'/maintenance/plans', 'get'>[number];

// --- Champs libres, étiquettes, actions sur les points (Jalon 6) -------------
export type ChampPoint = Reponse<'/points/champs', 'get'>[number];
export type EtiquettePoint = Reponse<'/points/etiquettes', 'get'>[number];
export type ActionPlanifiee = Reponse<'/points/actions', 'get'>[number];
export type ActionDetaillee = Reponse<'/points/actions/{id}', 'get'>;
export type PointDeCommune = Reponse<'/circuits/points', 'get'>[number];
/** Filtres de la liste des points : ceux de l'écran, repris tels quels par l'export. */
export interface FiltresPoints {
  circuitId?: string;
  type?: string;
  etiquettes?: string[];
  champId?: string;
  operateur?: 'egal' | 'contient' | 'renseigne' | 'vide';
  valeur?: string;
  actionId?: string;
}
export function cheminPoints(communeId: string, f: FiltresPoints = {}): string {
  const q = new URLSearchParams({ communeId });
  if (f.circuitId) q.set('circuitId', f.circuitId);
  if (f.type) q.set('type', f.type);
  if (f.etiquettes?.length) q.set('etiquettes', f.etiquettes.join(','));
  // Une colonne choisie sans valeur ne filtre pas encore (« est égal à… »
  // attend sa valeur) ; « renseigné » et « vide » se suffisent à eux-mêmes.
  const sansValeur = f.valeur === undefined || f.valeur.trim() === '';
  const complet = f.operateur === 'renseigne' || f.operateur === 'vide' || !sansValeur;
  if (f.champId && complet) {
    q.set('champId', f.champId);
    if (f.operateur) q.set('operateur', f.operateur);
    if (!sansValeur && f.operateur !== 'renseigne' && f.operateur !== 'vide') q.set('valeur', f.valeur!);
  }
  if (f.actionId) q.set('actionId', f.actionId);
  return `/circuits/points?${q.toString()}`;
}

// --- Découpage communal ----------------------------------------------------
export interface FrontiereCommune {
  id: string;
  name: string;
  nameAr: string | null;
  gouvernorat: string;
  codeMunicipalite: number | null;
  population: number;
  areaKm2: number | null;
  isPilot: boolean;
  source: 'officiel' | 'osm' | 'corrige_fnct' | null;
}

export interface CollectionFrontieres {
  type: 'FeatureCollection';
  features: Array<{
    type: 'Feature';
    properties: FrontiereCommune;
    geometry: { type: 'Polygon' | 'MultiPolygon'; coordinates: unknown };
  }>;
}

// --- Espace prestataire ----------------------------------------------------
export type DeclarationPassage = Reponse<'/passages', 'get'>[number];
export type Contrat = Reponse<'/passages/mes-contrats', 'get'>[number];

export interface SaisiePassage {
  circuitId: string;
  datePassage?: string;
  statut: 'effectue' | 'partiel' | 'impossible';
  modeSaisie?: 'terrain' | 'bureau';
  lat?: number;
  lng?: number;
  positionSource?: 'appareil' | 'saisie' | 'absente';
  remarque?: string;
  voyage?: number;
}

export type EtatControle = 'fait' | 'partiel' | 'non_fait';

export interface SaisieCircuit {
  communeId: string;
  nom: string;
  code?: string;
  prestataireId?: string | null;
  joursPassage: number[];
  typeDechet?: string;
  // AAAA-MM-JJ. Absente, la base retient aujourd'hui.
  dateDebut?: string;
  dateFin?: string | null;
  modeCollecte?: 'porte_a_porte' | 'conteneurs' | 'mixte';
  voyagesParJour?: number;
  dureePrevueMinutes?: number;
  longueurDeclareeKm?: number;
  tailleEquipe?: number;
}

export interface PointCollecte {
  id: string;
  circuit_id: string;
  voyage: number;
  ordre: number;
  nom: string | null;
  type: string;
  lat: number;
  lng: number;
  precision_m: number | null;
  heure_observee: string | null;
  heure_estimee: string | null;
  observation: string | null;
  source: 'import_kml' | 'saisie';
  /** Pour un point noir : le jour de sa résorption (lot K). Vide : toujours là. */
  resorbe_le?: string | null;
}

export interface ApercuImport {
  fichier: string;
  /** Ce qui a été demandé : l'itinéraire, les arrêts, ou tout. */
  cible: 'auto' | 'trace' | 'points';
  /** Ce qui sera réellement posé, une fois la demande croisée au contenu. */
  poseraPoints: boolean;
  poseraTrace: boolean;
  famille: 'waypoints' | 'trace_gps' | 'itineraire_dessine' | 'gpx' | 'geojson' | 'csv' | 'multicouche' | 'inconnu';
  nomReleve: string | null;
  /** Les couches d'un KML/KMZ — plusieurs pour un export ArcGIS, à choisir. */
  couches?: {
    chemin: string;
    nom: string;
    points: number;
    lignes: number;
    surfaces: number;
    attributs: { nom: string; valeurs: string[]; plusDeValeurs: boolean }[];
  }[];
  nbPoints: number;
  nbVoyages: number;
  nbSommetsTrace: number;
  statistiques: Record<string, string>;
  avertissements: string[];
  points: {
    voyage: number;
    ordre: number;
    nom: string | null;
    type: string;
    lat: number;
    lng: number;
    precisionM: number | null;
    heureObservee: string | null;
  }[];
  ecrit: boolean;
  crees?: number;
  remplaces?: number;
}
export type DemandeEnlevement = Reponse<'/enlevements', 'get'>[number];
export type TypeDechetOccasionnel = 'vert' | 'ddc' | 'encombrant' | 'metal' | 'autre';

export interface SaisieDemande {
  typeDechet: TypeDechetOccasionnel;
  volumeM3?: number | null;
  description?: string | null;
  adresse?: string | null;
  lat?: number | null;
  lng?: number | null;
  acces?: 'rue' | 'cour' | 'etage' | 'difficile' | null;
  dateSouhaitee?: string | null;
}
export type Commune = {
  id: string;
  name: string;
  name_ar?: string | null;
  // « gouvernorat », comme la colonne que l'API renvoie : le type disait
  // « governorate », qui restait toujours vide sans que le compilateur le voie.
  gouvernorat?: string | null;
  /** Le nom arabe du gouvernorat (GET /communes/:id). */
  gouvernorat_ar?: string | null;
  /** Les coordonnées de la commune (GET /communes/:id). */
  phone?: string | null;
  fax?: string | null;
  email?: string | null;
  address?: string | null;
  responsible_officer?: string | null;
  responsible_phone?: string | null;
  /** Commune de démonstration fictive (jumeau numérique, lot S1). */
  est_demo?: boolean;
};

/** Un logo de la commune, dans son historique (jalon D, D1). */
export interface LogoHistorique {
  id: string;
  fichier_id: string;
  nom_original: string;
  type_mime: string;
  taille_octets: number;
  depose_le: string;
  retire_le: string | null;
  en_vigueur: boolean;
}

/** Le jeu de démonstration (jumeau numérique, lot S1) : GET /demo. */
export interface EtatDemo {
  communeId: string;
  chargee: boolean;
  periode: { debut: string; fin: string };
  compteurs: Record<string, number>;
}

export interface SaisieAdresse {
  communeId: string;
  adresse: string;
  lat?: number;
  lng?: number;
}

export interface SaisieSignalement {
  communeId: string;
  category: string;
  title: string;
  description?: string;
  lat?: number;
  lng?: number;
  photoUrl?: string;
}

/**
 * Les octets d'un fichier déposé, en objet-URL affichable.
 *
 * POURQUOI PASSER PAR UN FETCH plutôt que de poser l'adresse dans un
 * `<img src>`. La lecture d'un fichier exige un jeton, et une balise `img`
 * n'en transmet aucun. La parade courante — glisser le jeton dans l'URL —
 * l'inscrirait dans les journaux du serveur, dans l'historique du navigateur
 * et dans l'en-tête « Referer » de toute page visitée ensuite. Un jeton qui
 * ouvre l'ensemble du portail municipal n'a rien à faire dans une adresse.
 *
 * L'objet-URL rendu ici DOIT être libéré par l'appelant (URL.revokeObjectURL)
 * quand il ne sert plus : sans cela, une liste de réclamations parcourue
 * pendant une heure retient en mémoire toutes les photos affichées.
 */
export async function lireOctetsFichier(chemin: string): Promise<string> {
  const jeton = lireJeton();
  const reponse = await fetch(`${BASE}${chemin}`, {
    headers: jeton ? { Authorization: `Bearer ${jeton}` } : {},
  });
  if (!reponse.ok) {
    constaterSession(reponse, jeton, chemin);
    throw new ErreurApi(
      reponse.status,
      reponse.status === 404
        ? "Ce fichier est introuvable, ou hors de votre périmètre."
        : `Erreur ${reponse.status}`
    );
  }
  return URL.createObjectURL(await reponse.blob());
}

/**
 * Le logo en vigueur d'une commune, en objet-URL (à libérer par l'appelant), ou
 * null si elle n'en a pas : l'écran affiche alors l'emblème aux initiales.
 */
export async function lireLogoCommune(communeId: string): Promise<string | null> {
  try {
    return await lireOctetsFichier(`/communes/${encodeURIComponent(communeId)}/logo`);
  } catch (e) {
    if (e instanceof ErreurApi && e.statut === 404) return null;
    throw e;
  }
}

/**
 * Télécharge une liste en fichier (Jalon 4). C'est la MÊME route que l'écran,
 * avec `format` : le fichier contient exactement les lignes affichées, avec les
 * mêmes filtres et le même cloisonnement.
 */
export async function telechargerExport(chemin: string, format: 'csv' | 'xlsx', langue: string): Promise<void> {
  const separateur = chemin.includes('?') ? '&' : '?';
  await telecharger(
    `${chemin}${separateur}format=${format}&langue=${langue.startsWith('ar') ? 'ar' : 'fr'}`,
    `export.${format}`
  );
}

/** Le fichier géographique d'un circuit — tracé et arrêts — en GPX, KML ou GeoJSON. */
export type FormatFichierCircuit = 'gpx' | 'kml' | 'geojson';
export function telechargerCircuit(circuitId: string, format: FormatFichierCircuit): Promise<void> {
  return telecharger(`/circuits/${circuitId}/fichier?format=${format}`, `circuit.${format}`);
}

/** Enregistre sur le poste le fichier que renvoie une route authentifiée. */
async function telecharger(chemin: string, nomParDefaut: string): Promise<void> {
  const jeton = lireJeton();
  const reponse = await fetch(`${BASE}${chemin}`, { headers: jeton ? { Authorization: `Bearer ${jeton}` } : {} });
  if (!reponse.ok) {
    constaterSession(reponse, jeton, chemin);
    let message = `Erreur ${reponse.status}`;
    try {
      message = messageDeRefus(await reponse.json(), message);
    } catch {
      /* réponse non JSON */
    }
    throw new ErreurApi(reponse.status, message);
  }
  const nom = /filename="([^"]+)"/.exec(reponse.headers.get('Content-Disposition') ?? '')?.[1] ?? nomParDefaut;
  const url = URL.createObjectURL(await reponse.blob());
  const lien = document.createElement('a');
  lien.href = url;
  lien.download = nom;
  document.body.appendChild(lien);
  lien.click();
  lien.remove();
  // Révoqué après coup : certains navigateurs lisent l'URL après le clic.
  window.setTimeout(() => URL.revokeObjectURL(url), 10_000);
}

/** Un fichier choisi à l'écran, prêt à être posté : nom et contenu en base64. */
export function lireFichierLocal(f: File): Promise<{ nomFichier: string; contenu: string }> {
  return new Promise((resoudre, rejeter) => {
    const lecteur = new FileReader();
    lecteur.onerror = () => rejeter(new ErreurApi(0, 'Le fichier n’a pas pu être lu.'));
    lecteur.onload = () => {
      const brut = String(lecteur.result ?? '');
      // FileReader rend « data:<type>;base64,<contenu> ». Le type annoncé est
      // laissé de côté : c'est l'API qui décide, d'après les octets.
      resoudre({ nomFichier: f.name, contenu: brut.slice(brut.indexOf(',') + 1) });
    };
    lecteur.readAsDataURL(f);
  });
}

/** Les paramètres d'une série — les mêmes pour la série, son export et le repère. */
export function parametresSerie(communeId: string, code: string, debut: string, fin: string, pas: 'mois' | 'annee') {
  return new URLSearchParams({ communeId, code, debut, fin, pas }).toString();
}

export const api = {
  connexion: (email: string, motDePasse: string) =>
    requete<{ token: string; user: Utilisateur }>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ email, password: motDePasse }),
    }),
  moi: () => requete<Utilisateur>('/auth/me'),
  changerPreferences: (saisie: ChangementPreferences) =>
    requete<Utilisateur['preferences']>('/comptes/moi/preferences', { method: 'PUT', body: JSON.stringify(saisie) }),
  parametresCommune: (communeId: string) =>
    requete<ParametresCommune>(`/communes/${encodeURIComponent(communeId)}/parametres`),
  changerParametresCommune: (communeId: string, saisie: Corps<'/communes/{id}/parametres', 'put'>) =>
    requete<ParametresCommune>(`/communes/${encodeURIComponent(communeId)}/parametres`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),
  // Lot 17.1 : corps complet, null efface.
  changerPopulationCommune: (communeId: string, saisie: Corps<'/communes/{id}/population', 'put'>) =>
    requete<ParametresCommune>(`/communes/${encodeURIComponent(communeId)}/population`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),
  gouvernorats: () => requete<LigneGouvernorat[]>('/observatoire/gouvernorats'),
  deploiement: () => requete<StatutCommune[]>('/observatoire/deploiement'),

  // --- Espace citoyen ------------------------------------------------------
  // La commune de démonstration n'est dans l'annuaire que demandée : le
  // sélecteur de la FNCT la demande, les écrans nationaux non.
  communes: (avecDemo = false) => requete<Commune[]>(avecDemo ? '/communes?avecDemo=1' : '/communes'),
  commune: (id: string) => requete<Commune>(`/communes/${encodeURIComponent(id)}`),
  /** Les coordonnées de la commune : seuls les champs changés sont envoyés (PATCH /communes/:id). */
  majCommune: (id: string, corps: Record<string, string>) =>
    requete<Commune>(`/communes/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(corps) }),

  // --- Le logo de la commune (jalon D, D1) ------------------------------------
  deposerLogoCommune: (communeId: string, saisie: { nomFichier: string; contenu: string }) =>
    requete<{ id: string; remplace: boolean }>(`/communes/${encodeURIComponent(communeId)}/logo`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerLogoCommune: (communeId: string) =>
    requete<void>(`/communes/${encodeURIComponent(communeId)}/logo/retrait`, { method: 'POST' }),
  historiqueLogos: (communeId: string) =>
    requete<LogoHistorique[]>(`/communes/${encodeURIComponent(communeId)}/logos`),
  // D-FNCT-1 : la position voyage dans le corps, jamais dans l'URL (journal d'accès).
  localiserCommune: (lat: number, lng: number) =>
    requete<
      | { trouvee: true; commune: { id: string; name: string; name_ar: string | null; gouvernorat: string | null } }
      | { trouvee: false; raison: 'hors_commune' | 'ambigue' }
    >('/communes/localiser', { method: 'POST', body: JSON.stringify({ lat, lng }) }),
  etatDemo: () => requete<EtatDemo>('/demo'),
  chargerDemo: () => requete<EtatDemo>('/demo/charger', { method: 'POST', body: JSON.stringify({}) }),
  retirerDemo: () =>
    requete<{ communeId: string; retiree: boolean; lignesEffacees: number }>('/demo/retirer', {
      method: 'POST',
      body: JSON.stringify({}),
    }),

  // --- Comptes et accès ----------------------------------------------------
  comptes: (communeId?: string) =>
    requete<Compte[]>(`/comptes${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`),
  creerCompte: (saisie: {
    email: string;
    fullName: string;
    role: string;
    communeId?: string;
    phone?: string;
  }) =>
    // Le mot de passe provisoire part par courriel ; s'il n'est pas parti, la
    // réponse le porte, et c'est la SEULE fois qu'il apparaît.
    requete<Compte & TransmissionProvisoire>('/comptes', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierCompte: (id: string, saisie: Record<string, unknown>) =>
    requete<Compte>(`/comptes/${id}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  reinitialiserMotDePasse: (id: string) =>
    requete<{ id: string; full_name: string } & TransmissionProvisoire>(
      `/comptes/${id}/mot-de-passe`,
      { method: 'POST', body: JSON.stringify({}) }
    ),
  // Rend un nouveau jeton : celui de la connexion, marqué « provisoire », n'ouvrait que ce changement (D-FNCT-5).
  changerMonMotDePasse: (saisie: { motDePasseActuel: string; nouveauMotDePasse: string }) =>
    requete<{ token: string }>('/comptes/moi/mot-de-passe', { method: 'POST', body: JSON.stringify(saisie) }),
  // Sans authentification : le bandeau d'une base de formation s'affiche dès l'écran de connexion.
  instance: () => requete<{ nature: 'developpement' | 'formation' | 'production'; bandeauFormation: boolean }>('/instance'),
  monAdresse: () => requete<AdresseCitoyen>('/citoyen/adresse'),
  enregistrerAdresse: (saisie: SaisieAdresse) =>
    requete<AdresseCitoyen>('/citoyen/adresse', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  horaires: () => requete<HoraireCollecte[]>('/citoyen/horaires'),
  annonces: (communeId: string) =>
    requete<AnnonceCollecte[]>(`/citoyen/annonces?communeId=${encodeURIComponent(communeId)}`),
  // La carte publique est la seule lecture ouverte sans compte : elle
  // fonctionne donc aussi avant la connexion, et c'est volontaire — on peut
  // regarder ce que devient un signalement avant de décider d'en déposer un.
  cartePublique: (communeId?: string) =>
    requete<PointCarte[]>(
      `/citoyen/carte${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`
    ),
  // Les marchés et cimetières de la commune et leur état de propreté —
  // jamais un abattoir : le serveur ne les renvoie pas.
  lieuxPublics: (communeId: string) => requete<LieuPublic[]>(`/citoyen/lieux?communeId=${encodeURIComponent(communeId)}`),
  signaler: (saisie: SaisieSignalement) =>
    requete<{ id: string; ticket_number: string }>('/tickets', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  mesSignalements: () => requete<any[]>('/tickets'),

  // --- Flux occasionnels : déchets verts, DDC, encombrants -------------
  collecteurs: (communeId: string, type?: string) =>
    requete<CollecteurAgree[]>(
      `/enlevements/collecteurs?communeId=${encodeURIComponent(communeId)}` +
        (type ? `&type=${encodeURIComponent(type)}` : '')
    ),
  mesDemandes: () => requete<DemandeEnlevement[]>('/enlevements'),
  demanderEnlevement: (saisie: SaisieDemande) =>
    requete<DemandeEnlevement>('/enlevements', { method: 'POST', body: JSON.stringify(saisie) }),

  // --- Espace communal -----------------------------------------------------
  // Comptes prestataires sous contrat avec cette commune, pour confier un
  // circuit. Une liste vide signifie « régie communale uniquement », ce qui
  // est le cas de la plupart des communes.
  prestataires: (communeId: string) =>
    requete<{ id: string; full_name: string; email: string }[]>(
      `/communes/${encodeURIComponent(communeId)}/prestataires`
    ),
  circuits: (communeId: string) =>
    requete<Circuit[]>(`/circuits?communeId=${encodeURIComponent(communeId)}`),
  creerCircuit: (saisie: SaisieCircuit) =>
    requete<Circuit>('/circuits', { method: 'POST', body: JSON.stringify(saisie) }),
  modifierCircuit: (id: string, saisie: Partial<SaisieCircuit>) =>
    requete<Circuit>(`/circuits/${id}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  supprimerCircuit: (id: string) => requete<void>(`/circuits/${id}`, { method: 'DELETE' }),

  // --- Points de collecte --------------------------------------------------
  pointsCollecte: (circuitId: string) =>
    requete<PointCollecte[]>(`/circuits/${circuitId}/points`),
  // Tous les arrêts d'une commune, tous circuits confondus : c'est la vue de
  // la carte communale, celle qui montre ce qui est desservi et ce qui ne
  // l'est pas.
  pointsCommune: (communeId: string) =>
    requete<(PointCollecte & { circuit_nom: string | null })[]>(
      `/circuits/points?communeId=${encodeURIComponent(communeId)}`
    ),
  ajouterPoint: (
    circuitId: string,
    saisie: { nom?: string; type?: string; lat: number; lng: number; voyage?: number; heureEstimee?: string }
  ) => requete<PointCollecte>(`/circuits/${circuitId}/points`, { method: 'POST', body: JSON.stringify(saisie) }),
  modifierPoint: (circuitId: string, pointId: string, saisie: Record<string, unknown>) =>
    requete<PointCollecte>(`/circuits/${circuitId}/points/${pointId}`, {
      method: 'PATCH',
      body: JSON.stringify(saisie),
    }),
  supprimerPoint: (circuitId: string, pointId: string) =>
    requete<void>(`/circuits/${circuitId}/points/${pointId}`, { method: 'DELETE' }),

  // Import d'un relevé. « valider » à false ne touche à rien : c'est l'aperçu.
  // Défaire un import. Les arrêts partent en suppression logique — un point
  // retiré aujourd'hui doit rester lisible dans un contrôle terrain d'il y a
  // trois semaines. Seule la provenance est réellement remise à zéro.
  supprimerTrace: (circuitId: string) =>
    requete<void>(`/circuits/${encodeURIComponent(circuitId)}/trace`, { method: 'DELETE' }),
  supprimerPoints: (circuitId: string) =>
    requete<{ retires: number }>(`/circuits/${encodeURIComponent(circuitId)}/points`, {
      method: 'DELETE',
    }),
  importerKml: (
    circuitId: string,
    saisie: {
      nomFichier: string;
      contenu: string;
      valider?: boolean;
      remplacer?: boolean;
      cible?: 'auto' | 'trace' | 'points';
      /** Couche d'un fichier à plusieurs couches (export ArcGIS). */
      couche?: string;
      filtre?: { attribut: string; valeur: string; operateur?: 'egal' | 'commence_par' };
      typePoints?: string;
    }
  ) =>
    requete<ApercuImport>(`/circuits/${circuitId}/import-kml`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),

  historiqueCircuit: (circuitId: string) =>
    requete<
      {
        operation: string;
        changed_at: string;
        changed_by_role: string | null;
        changed_fields: string[] | null;
        old_data: Record<string, unknown> | null;
        new_data: Record<string, unknown> | null;
      }[]
    >(`/circuits/${circuitId}/historique`),

  controles: (communeId: string, depuis?: string) =>
    requete<ControleTerrain[]>(
      `/circuits/controles?communeId=${encodeURIComponent(communeId)}` +
        (depuis ? `&depuis=${depuis}` : '')
    ),
  enregistrerControle: (saisie: {
    circuitId: string;
    dateControle?: string;
    etat: EtatControle;
    remarque?: string;
    photoUrl?: string;
  }) =>
    requete<ControleTerrain>('/circuits/controles', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),

  performance: (communeId: string, depuis: string, jusqua: string) =>
    requete<PerformancePrestataire[]>(
      `/circuits/performance?communeId=${encodeURIComponent(communeId)}&depuis=${depuis}&jusqua=${jusqua}`
    ),
  confrontation: (communeId: string, depuis: string, jusqua: string) =>
    requete<LigneConfrontation[]>(
      `/passages/confrontation?communeId=${encodeURIComponent(communeId)}&depuis=${depuis}&jusqua=${jusqua}`
    ),
  incidents: (communeId: string, statut?: string) =>
    requete<IncidentPrestataire[]>(
      `/passages/incidents?communeId=${encodeURIComponent(communeId)}` +
        (statut ? `&statut=${statut}` : '')
    ),
  repondreIncident: (id: string, statut: 'pris_en_compte' | 'clos', reponseCommune?: string) =>
    requete<IncidentPrestataire>(`/passages/incidents/${id}`, {
      method: 'PATCH',
      body: JSON.stringify({ statut, reponseCommune }),
    }),

  reclamations: (communeId: string) =>
    requete<Reclamation[]>(`/tickets?communeId=${encodeURIComponent(communeId)}`),
  accepterReclamation: (id: string) =>
    requete<Reclamation>(`/tickets/${id}/accept`, { method: 'PATCH' }),
  refuserReclamation: (id: string, reason: string) =>
    requete<Reclamation>(`/tickets/${id}/refuse`, {
      method: 'PATCH',
      body: JSON.stringify({ reason }),
    }),
  // La photo « après traitement » est facultative : il y a des traitements qui
  // ne se photographient pas. Quand elle est là, c'est l'API qui l'ouvre
  // ensuite au citoyen concerné — elle seule sait à quelle réclamation elle se
  // rattache, donc à qui l'ouvrir.
  traiterReclamation: (id: string, status: 'en_cours' | 'resolu', resolvedPhotoUrl?: string) =>
    requete<Reclamation>(`/tickets/${id}/treat`, {
      method: 'PATCH',
      body: JSON.stringify(resolvedPhotoUrl ? { status, resolvedPhotoUrl } : { status }),
    }),
  publierPhoto: (id: string, photoPublique: boolean) =>
    requete<unknown>(`/citoyen/signalements/${id}/photo`, {
      method: 'PATCH',
      body: JSON.stringify({ photoPublique }),
    }),

  // --- Points de collecte proposés par les citoyens (M3.1 / B5.5.2) --------
  //
  // Deux publics, deux chemins : le citoyen propose et suit les siennes, la
  // commune instruit celles de son périmètre. Ils ne voient jamais la même
  // liste.
  proposerPoint: (saisie: Corps<'/citoyen/points-suggeres', 'post'>) =>
    requete<PointSuggere>('/citoyen/points-suggeres', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  mesPointsSuggeres: () => requete<PointSuggere[]>('/citoyen/points-suggeres'),
  pointsSuggeres: (communeId: string, statut?: string) =>
    requete<PointSuggere[]>(
      `/points-suggeres?communeId=${encodeURIComponent(communeId)}` +
        (statut ? `&statut=${encodeURIComponent(statut)}` : '')
    ),
  validerPointSuggere: (
    id: string,
    saisie: { circuitId: string; voyage?: number; ordre?: number; nom?: string }
  ) =>
    requete<PointSuggere & { circuit: string; voyage: number; ordre: number; ordreDeduit: boolean }>(
      `/points-suggeres/${encodeURIComponent(id)}/valider`,
      { method: 'PATCH', body: JSON.stringify(saisie) }
    ),
  refuserPointSuggere: (id: string, motif: string) =>
    requete<PointSuggere>(`/points-suggeres/${encodeURIComponent(id)}/refuser`, {
      method: 'PATCH',
      body: JSON.stringify({ motif }),
    }),

  // --- Espace prestataire --------------------------------------------------
  // Aucune commune n'est passée en paramètre : un prestataire peut travailler
  // pour plusieurs communes, et c'est le cloisonnement en base qui décide de
  // ce qu'il voit. Filtrer ici sur sa commune principale lui cacherait ses
  // autres contrats.
  mesCircuits: () => requete<Circuit[]>('/circuits'),
  mesPassages: (depuis?: string) =>
    requete<DeclarationPassage[]>(`/passages${depuis ? `?depuis=${depuis}` : ''}`),
  declarerPassage: (saisie: SaisiePassage) =>
    requete<DeclarationPassage>('/passages', { method: 'POST', body: JSON.stringify(saisie) }),
  mesIncidents: () => requete<IncidentPrestataire[]>('/passages/incidents'),
  signalerIncident: (saisie: {
    communeId: string;
    circuitId?: string | null;
    type: string;
    description?: string;
  }) =>
    requete<IncidentPrestataire>('/passages/incidents', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  mesContrats: () => requete<Contrat[]>('/passages/mes-contrats'),
  maConfrontation: (depuis: string, jusqua: string) =>
    requete<LigneConfrontation[]>(`/passages/confrontation?depuis=${depuis}&jusqua=${jusqua}`),

  // --- Découpage communal --------------------------------------------------
  // La tolérance est exprimée en degrés et simplifie le tracé côté serveur.
  // 0 rend la limite exacte : à réserver à l'édition et aux exports, car les
  // 349 tracés pleine résolution pèsent une vingtaine de méga-octets.
  frontieres: (communes?: string[], tolerance = 0.001) =>
    requete<CollectionFrontieres>(
      `/communes/boundaries?tolerance=${tolerance}` +
        (communes?.length ? `&communes=${encodeURIComponent(communes.join(','))}` : '')
    ),
  conteneurs: (communeId: string) =>
    requete<any[]>(`/containers?communeId=${encodeURIComponent(communeId)}`),
  engins: (communeId: string) =>
    requete<Vehicule[]>(`/trucks?communeId=${encodeURIComponent(communeId)}`),
  // Écarts entre le registre des circuits et l'inventaire du parc.
  /** La bibliothèque des données : le catalogue des neuf éléments (FNCT, lecture seule). */
  bibliotheque: () => requete<BibliothequeCatalogue>('/bibliotheque'),
  etatExploitation: () => requete<EtatExploitation>('/supervision/etat'),
  /** Un élément de la bibliothèque : par territoire, puis commune par commune. */
  bibliothequeElement: (element: string) => requete<BibliothequeDetail>(`/bibliotheque/${encodeURIComponent(element)}`),
  // --- Lot 17.4 : le connecteur GPS ----------------------------------------
  //
  // Le jeton s'écrit, il ne se relit jamais ; le secret du webhook ne se lit qu'une
  // fois, dans la réponse qui le crée.
  configurationGps: (communeId: string) => requete<ConfigurationGps>(`/gps/configuration?communeId=${encodeURIComponent(communeId)}`),
  enregistrerConfigurationGps: (communeId: string, saisie: SaisieConfigurationGps) =>
    requete<ConfigurationGps>(`/gps/configuration?communeId=${encodeURIComponent(communeId)}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  essayerGps: (communeId: string, exemple?: unknown) =>
    requete<ResultatGps>(`/gps/configuration/essai?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(exemple === undefined ? {} : { exemple }),
    }),
  interrogerGps: (communeId: string) =>
    requete<ResultatGps>(`/gps/configuration/interroger?communeId=${encodeURIComponent(communeId)}`, { method: 'POST' }),
  secretWebhookGps: (communeId: string) =>
    requete<{ secret: string; webhook_chemin: string; avertissement: string }>(
      `/gps/configuration/secret-webhook?communeId=${encodeURIComponent(communeId)}`,
      { method: 'POST' }
    ),
  boitiersGps: (communeId: string) => requete<BoitierGps[]>(`/gps/boitiers?communeId=${encodeURIComponent(communeId)}`),
  rattacherBoitierGps: (communeId: string, saisie: Corps<'/gps/boitiers', 'post'>) =>
    requete<BoitierGps>(`/gps/boitiers?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  cloreBoitierGps: (id: string) =>
    requete<BoitierGps>(`/gps/boitiers/${encodeURIComponent(id)}/cloture`, { method: 'POST', body: '{}' }),
  positionsSignaleesGps: (communeId: string) =>
    requete<PositionsSignaleesGps>(`/gps/non-rattachees?communeId=${encodeURIComponent(communeId)}`),
  tracesGps: (communeId: string, vehiculeId?: string, jour?: string) =>
    requete<TracesGps>(
      `/gps/traces?communeId=${encodeURIComponent(communeId)}` +
        (vehiculeId ? `&vehiculeId=${encodeURIComponent(vehiculeId)}` : '') +
        (jour ? `&jour=${jour}` : '')
    ),
  /** L'accueil du portail : ce qui va bien, ce qui demande une action, le constat du jour. */
  accueil: (communeId: string) => requete<AccueilCommune>(`/communes/${encodeURIComponent(communeId)}/accueil`),
  coherence: (communeId: string) =>
    requete<Incoherence[]>(`/communes/${encodeURIComponent(communeId)}/coherence`),
  etatDuParc: (communeId: string) =>
    requete<EtatDuParc>(`/trucks/etat?communeId=${encodeURIComponent(communeId)}`),
  classesEngins: () => requete<ClasseEngin[]>('/trucks/classes'),
  creerEngin: (communeId: string, saisie: Record<string, unknown>) =>
    requete<Vehicule>(`/trucks?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierEngin: (id: string, saisie: Record<string, unknown>) =>
    requete<Vehicule>(`/trucks/${encodeURIComponent(id)}`, {
      method: 'PATCH',
      body: JSON.stringify(saisie),
    }),
  // À ne pas confondre avec « réformer » : réformé est un ÉTAT du parc, qui se
  // déclare. Ceci retire du registre la ligne saisie par erreur.
  retirerEngin: (id: string) =>
    requete<void>(`/trucks/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  // --- Module 4 : personnel -------------------------------------------------
  //
  // Aucune de ces routes ne rend un salaire individuel ni une donnée de santé :
  // la base n'en porte pas. Le coût existe au niveau du service et de l'année.
  // --- Lot 16.3 : carnet de bord, bons de carburant, quota, L/100 km ---------
  carnets: (communeId: string, mois: string) =>
    requete<SortieCarnet[]>(`/exploitation/carnets?communeId=${encodeURIComponent(communeId)}&mois=${mois}`),
  enregistrerSortie: (communeId: string, saisie: Corps<'/exploitation/carnets', 'post'>) =>
    requete<SortieCarnet>(`/exploitation/carnets?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  saisirRetour: (id: string, saisie: Corps<'/exploitation/carnets/{id}/retour', 'patch'>) =>
    requete<SortieCarnet>(`/exploitation/carnets/${id}/retour`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerSortie: (id: string) => requete<void>(`/exploitation/carnets/${id}`, { method: 'DELETE' }),
  consommation: (communeId: string, mois: string) =>
    requete<Consommation>(`/exploitation/consommation?communeId=${encodeURIComponent(communeId)}&mois=${mois}`),
  quotasCarburant: (communeId: string) =>
    requete<QuotaCarburant[]>(`/exploitation/quotas?communeId=${encodeURIComponent(communeId)}`),
  fixerQuota: (communeId: string, saisie: Corps<'/exploitation/quotas', 'post'>) =>
    requete<unknown>(`/exploitation/quotas?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  emettreBonCarburant: (communeId: string, saisie: Corps<'/exploitation/bons-carburant', 'post'>) =>
    requete<DocumentEmis>(`/exploitation/bons-carburant?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  bonsCarburant: (communeId: string) =>
    requete<DocumentEmis[]>(`/documents?communeId=${encodeURIComponent(communeId)}&type=bon_carburant`),
  annulerDocument: (id: string, motif: string) =>
    requete<DocumentEmis>(`/documents/${id}/annuler`, { method: 'POST', body: JSON.stringify({ motif }) }),
  // --- Lot 16.2 : les gabarits et le registre des documents -------------------
  gabaritsDocuments: () => requete<GabaritDocument[]>('/documents/gabarits'),
  documentsEmis: (communeId: string) => requete<DocumentEmis[]>(`/documents?communeId=${encodeURIComponent(communeId)}`),
  trousDocuments: (communeId: string) => requete<TrouDocument[]>(`/documents/trous?communeId=${encodeURIComponent(communeId)}`),
  emettreDocument: (communeId: string, corps: Corps<'/documents', 'post'>) =>
    requete<DocumentEmis>(`/documents?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(corps) }),
  // --- Lot 16.4 : dossier de déclassement -------------------------------------
  //
  // Les pièces se déposent d'abord par deposerFichier (usage « declassement »),
  // puis se joignent au dossier par leur identifiant.
  constatDeclassement: (communeId: string, annee: number) =>
    requete<ConstatDeclassement>(`/declassement/constat?communeId=${encodeURIComponent(communeId)}&annee=${annee}`),
  immobilisations: (communeId: string) =>
    requete<Immobilisation[]>(`/declassement/immobilisations?communeId=${encodeURIComponent(communeId)}`),
  inscrireImmobilisation: (communeId: string, saisie: Corps<'/declassement/immobilisations', 'post'>) =>
    requete<Immobilisation>(`/declassement/immobilisations?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  fermerImmobilisation: (id: string, fin: string) =>
    requete<Immobilisation>(`/declassement/immobilisations/${id}/fin`, { method: 'PATCH', body: JSON.stringify({ fin }) }),
  retirerImmobilisation: (id: string) => requete<void>(`/declassement/immobilisations/${id}`, { method: 'DELETE' }),
  dossiersDeclassement: (communeId: string) =>
    requete<LigneDossierDeclassement[]>(`/declassement/dossiers?communeId=${encodeURIComponent(communeId)}`),
  dossierDeclassement: (id: string) => requete<DossierDeclassement>(`/declassement/dossiers/${id}`),
  proposerDeclassement: (communeId: string, saisie: Corps<'/declassement/dossiers', 'post'>) =>
    requete<DossierDeclassement>(`/declassement/dossiers?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  corrigerDossierDeclassement: (id: string, saisie: Corps<'/declassement/dossiers/{id}', 'patch'>) =>
    requete<DossierDeclassement>(`/declassement/dossiers/${id}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  inscrireEtapeDeclassement: (id: string, saisie: Corps<'/declassement/dossiers/{id}/etapes', 'post'>) =>
    requete<DossierDeclassement>(`/declassement/dossiers/${id}/etapes`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerEtapeDeclassement: (id: string, etapeId: string) =>
    requete<DossierDeclassement>(`/declassement/dossiers/${id}/etapes/${etapeId}`, { method: 'DELETE' }),
  joindrePieceDeclassement: (id: string, saisie: Corps<'/declassement/dossiers/{id}/pieces', 'post'>) =>
    requete<DossierDeclassement>(`/declassement/dossiers/${id}/pieces`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerPieceDeclassement: (id: string, pieceId: string) =>
    requete<DossierDeclassement>(`/declassement/dossiers/${id}/pieces/${pieceId}`, { method: 'DELETE' }),
  changerUniteCompteur: (vehiculeId: string, unite: 'km' | 'heures') =>
    requete<unknown>(`/exploitation/engins/${encodeURIComponent(vehiculeId)}/unite-compteur`, {
      method: 'PUT',
      body: JSON.stringify({ unite }),
    }),
  personnel: (communeId: string) =>
    requete<Agent[]>(`/personnel?communeId=${encodeURIComponent(communeId)}`),
  effectif: (communeId: string) =>
    requete<LigneEffectif[]>(`/personnel/effectif?communeId=${encodeURIComponent(communeId)}`),
  equipesDuJour: (communeId: string, jour?: string) =>
    requete<EquipeDuJour[]>(
      `/personnel/equipes?communeId=${encodeURIComponent(communeId)}` +
        (jour ? `&jour=${encodeURIComponent(jour)}` : '')
    ),
  coutService: (communeId: string) =>
    requete<CoutService[]>(`/personnel/cout?communeId=${encodeURIComponent(communeId)}`),
  presences: (communeId: string, jour?: string) =>
    requete<LignePresence[]>(
      `/personnel/presences?communeId=${encodeURIComponent(communeId)}` +
        (jour ? `&jour=${encodeURIComponent(jour)}` : '')
    ),
  pointer: (lignes: Record<string, unknown> | Record<string, unknown>[]) =>
    requete<unknown>('/personnel/presences', { method: 'PUT', body: JSON.stringify(lignes) }),
  creerAgent: (communeId: string, saisie: Record<string, unknown>) =>
    requete<Agent>(`/personnel?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierAgent: (id: string, saisie: Record<string, unknown>) =>
    requete<Agent>(`/personnel/${encodeURIComponent(id)}`, {
      method: 'PATCH',
      body: JSON.stringify(saisie),
    }),
  affecterAgent: (id: string, saisie: Record<string, unknown>) =>
    requete<unknown>(`/personnel/${encodeURIComponent(id)}/affectations`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerAgent: (id: string) =>
    requete<void>(`/personnel/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  cloreAffectation: (id: string, affectationId: string, dateFin: string) =>
    requete<unknown>(
      `/personnel/${encodeURIComponent(id)}/affectations/${encodeURIComponent(affectationId)}`,
      { method: 'PATCH', body: JSON.stringify({ dateFin }) }
    ),
  declarerEffectif: (communeId: string, saisie: Record<string, unknown>) =>
    requete<unknown>(`/personnel/effectifs?communeId=${encodeURIComponent(communeId)}`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),

  // --- Fichiers déposés ------------------------------------------------------
  //
  // Le fichier voyage en base64, comme le relevé KML du module 2.
  deposerFichier: (communeId: string, saisie: Corps<'/fichiers', 'post'>) =>
    requete<FichierDepose>(`/fichiers?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerFichier: (id: string) =>
    requete<void>(`/fichiers/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  visibiliteFichier: (id: string, saisie: Record<string, unknown>) =>
    requete<unknown>(`/fichiers/${encodeURIComponent(id)}`, {
      method: 'PATCH',
      body: JSON.stringify(saisie),
    }),

  // --- Module 5 : communication ciblée ---------------------------------------
  //
  // Aucune de ces routes ne rend la liste des citoyens d'un périmètre : elles
  // en rendent le nombre. La différence entre les deux est celle entre un
  // outil de ciblage et un fichier de destinataires.
  publications: (communeId: string, type?: string) =>
    requete<Publication[]>(
      `/communication?communeId=${encodeURIComponent(communeId)}` +
        (type ? `&type=${encodeURIComponent(type)}` : '')
    ),
  // L'aperçu AVANT d'écrire quoi que ce soit : combien de foyers ce périmètre
  // touche, et surtout combien il rate faute d'adresse renseignée.
  apercuDestinataires: (
    communeId: string,
    p: { perimetreType: string; zoneIds?: string[]; circuitIds?: string[]; cibleTypes?: string[] }
  ) => {
    const q = new URLSearchParams({ communeId, perimetreType: p.perimetreType });
    if (p.zoneIds?.length) q.set('zoneIds', p.zoneIds.join(','));
    if (p.circuitIds?.length) q.set('circuitIds', p.circuitIds.join(','));
    if (p.cibleTypes?.length) q.set('cibleTypes', p.cibleTypes.join(','));
    return requete<Destinataires>(`/communication/apercu?${q.toString()}`);
  },
  /** Lit un Shapefile (zip), un KML, un KMZ ou un GeoJSON de limites : rend ses formes en WGS 84, sans rien enregistrer (C2.2). */
  lireFichierLimites: async (fichier: File) =>
    requete<FichierLimites>('/decoupage/lire-fichier', { method: 'POST', body: JSON.stringify(await lireFichierLocal(fichier)) }),
  envois: (communeId: string) =>
    requete<EnvoiNotification[]>(`/communication/envois?communeId=${encodeURIComponent(communeId)}`),
  indicateursCommunication: (communeId: string, debut: string, fin: string) =>
    requete<IndicateursCommunication>(`/communication/indicateurs?${new URLSearchParams({ communeId, debut, fin }).toString()}`),
  coherenceCommunication: (communeId: string) =>
    requete<Incoherence[]>(`/communication/coherence?communeId=${encodeURIComponent(communeId)}`),
  creerPublication: (communeId: string, saisie: Record<string, unknown>) =>
    requete<Publication>(`/communication?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierPublication: (id: string, saisie: Record<string, unknown>) =>
    requete<Publication>(`/communication/${encodeURIComponent(id)}`, {
      method: 'PATCH',
      body: JSON.stringify(saisie),
    }),
  publierPublication: (id: string, statut = 'publiee') =>
    requete<Publication>(`/communication/${encodeURIComponent(id)}/publier`, {
      method: 'POST',
      body: JSON.stringify({ statut }),
    }),
  envoyerPublication: (id: string, canal = 'push') =>
    requete<EnvoiNotification>(`/communication/${encodeURIComponent(id)}/envoyer`, {
      method: 'POST',
      body: JSON.stringify({ canal }),
    }),
  questionsSondage: (id: string) =>
    requete<SondageQuestion[]>(`/communication/${encodeURIComponent(id)}/questions`),
  enregistrerQuestions: (id: string, questions: Record<string, unknown>[]) =>
    requete<SondageQuestion[]>(`/communication/${encodeURIComponent(id)}/questions`, {
      method: 'PUT',
      body: JSON.stringify(questions),
    }),
  depouillement: (id: string) =>
    requete<LigneDepouillement[]>(`/communication/${encodeURIComponent(id)}/depouillement`),
  documentsProjet: (id: string) =>
    requete<PublicationDocument[]>(`/communication/${encodeURIComponent(id)}/documents`),
  ajouterDocumentProjet: (
    id: string,
    saisie: { nom: string; url: string; typeMime?: string | null; tailleOctets?: number | null }
  ) =>
    requete<PublicationDocument>(`/communication/${encodeURIComponent(id)}/documents`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),

  // --- Rubrique 4 : pesées et traçabilité, saisie communale -------------------
  //
  // Pas d'import ANGeD : l'interopérabilité avec leur plateforme n'est pas
  // possible aujourd'hui. Le registre est bâti pour les accueillir le jour venu.
  pesees: (communeId: string, p?: { depuis?: string; jusqua?: string; circuitId?: string }) => {
    const q = new URLSearchParams({ communeId });
    if (p?.depuis) q.set('depuis', p.depuis);
    if (p?.jusqua) q.set('jusqua', p.jusqua);
    if (p?.circuitId) q.set('circuitId', p.circuitId);
    return requete<Pesee[]>(`/pesees?${q.toString()}`);
  },
  // Les voyages ATTENDUS, avec la pesée en face quand elle existe : c'est ce
  // qui manque qu'il faut montrer, pas ce qui est déjà fait.
  peseesAttendues: (communeId: string, jour?: string) =>
    requete<PeseeAttendue[]>(
      `/pesees/attendues?communeId=${encodeURIComponent(communeId)}` +
        (jour ? `&jour=${encodeURIComponent(jour)}` : '')
    ),
  tonnages: (communeId: string, depuis?: string, jusqua?: string) => {
    const q = new URLSearchParams({ communeId });
    if (depuis) q.set('depuis', depuis);
    if (jusqua) q.set('jusqua', jusqua);
    return requete<TonnageCircuit[]>(`/pesees/tonnages?${q.toString()}`);
  },
  tonnageMensuel: (communeId: string, annee?: number) =>
    requete<TonnageMensuel[]>(
      `/pesees/mensuel?communeId=${encodeURIComponent(communeId)}` + (annee ? `&annee=${annee}` : '')
    ),
  // Lot 17.5 : le fichier « agrégats de PCGD » est posté tel quel (objet JSON) ;
  // l'API le lit, refuse toute donnée personnelle et rend l'étude avec son rejeu.
  etudesCoutComplet: (communeId: string) =>
    requete<EtudeCoutComplet[]>(`/cout-complet/etudes?communeId=${encodeURIComponent(communeId)}`),
  etudeCoutComplet: (id: string) => requete<EtudeCoutCompletDetail>(`/cout-complet/etudes/${id}`),
  chargerEtudeCoutComplet: (communeId: string, fichier: Record<string, unknown>) =>
    requete<EtudeCoutCompletDetail>(`/cout-complet/etudes?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify({ fichier }),
    }),
  retirerEtudeCoutComplet: (id: string) => requete<void>(`/cout-complet/etudes/${id}`, { method: 'DELETE' }),
  // Lot 17.1 : kg/hab/jour sur la population permanente et, en saison, présente.
  productionSpecifique: (communeId: string, annee?: number) =>
    requete<ProductionSpecifique[]>(
      `/pesees/production-specifique?communeId=${encodeURIComponent(communeId)}` + (annee ? `&annee=${annee}` : '')
    ),
  // Lot 17.3 : chaque pesée au taux de la redevance en vigueur à SA date.
  redevanceAnged: (communeId: string, annee?: number) =>
    requete<RedevanceMensuelle[]>(
      `/pesees/redevance?communeId=${encodeURIComponent(communeId)}` + (annee ? `&annee=${annee}` : '')
    ),
  // --- Lot 18.1 : registre des acteurs informels ------------------------------
  acteursInformels: (communeId: string) =>
    requete<RegistreActeursInformels>(`/acteurs-informels?communeId=${encodeURIComponent(communeId)}`),
  inscrireActeurInformel: (communeId: string, saisie: Corps<'/acteurs-informels', 'post'>) =>
    requete<ActeurInformel>(`/acteurs-informels?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  faitsActeurInformel: (id: string, saisie: Corps<'/acteurs-informels/{id}/faits', 'put'>) =>
    requete<ActeurInformel>(`/acteurs-informels/${id}/faits`, { method: 'PUT', body: JSON.stringify(saisie) }),
  demarchesActeur: (id: string) => requete<DemarcheFormalisation[]>(`/acteurs-informels/${id}/demarches`),
  inscrireDemarche: (id: string, saisie: Corps<'/acteurs-informels/{id}/demarches', 'post'>) =>
    requete<DemarcheFormalisation[]>(`/acteurs-informels/${id}/demarches`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerDemarche: (id: string, demarcheId: string) =>
    requete<void>(`/acteurs-informels/${id}/demarches/${demarcheId}`, { method: 'DELETE' }),
  // --- Lot I2 : la carte de pré-collecteur (écriture : directeur de la commune) --
  cartesPrecollecteur: (communeId: string) =>
    requete<CartesPrecollecteur>(`/cartes-precollecteur?communeId=${encodeURIComponent(communeId)}`),
  demanderCarte: (saisie: Corps<'/cartes-precollecteur/demandes', 'post'>) =>
    requete<DemandeCarte>('/cartes-precollecteur/demandes', { method: 'POST', body: JSON.stringify(saisie) }),
  retirerDemandeCarte: (id: string) => requete<void>(`/cartes-precollecteur/demandes/${id}`, { method: 'DELETE' }),
  ajouterPieceCarte: (id: string, saisie: Corps<'/cartes-precollecteur/demandes/{id}/pieces', 'post'>) =>
    requete<DemandeCarte>(`/cartes-precollecteur/demandes/${id}/pieces`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerPieceCarte: (id: string, pieceId: string) =>
    requete<DemandeCarte>(`/cartes-precollecteur/demandes/${id}/pieces/${pieceId}`, { method: 'DELETE' }),
  accorderCarte: (id: string, dateDecision: string) =>
    requete<DemandeCarte>(`/cartes-precollecteur/demandes/${id}/accord`, { method: 'POST', body: JSON.stringify({ dateDecision }) }),
  refuserCarte: (id: string, saisie: Corps<'/cartes-precollecteur/demandes/{id}/refus', 'post'>) =>
    requete<DemandeCarte>(`/cartes-precollecteur/demandes/${id}/refus`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerCarte: (id: string, saisie: Corps<'/cartes-precollecteur/demandes/{id}/retrait', 'post'>) =>
    requete<DemandeCarte>(`/cartes-precollecteur/demandes/${id}/retrait`, { method: 'POST', body: JSON.stringify(saisie) }),
  // --- Lot I3 : la période transitoire (écriture : directeur de la commune) --
  periodeTransitoire: (communeId: string) =>
    requete<PeriodeTransitoire>(`/periode-transitoire?communeId=${encodeURIComponent(communeId)}`),
  conversionInformel: (communeId: string, annee: number) =>
    requete<ConversionInformel>(`/periode-transitoire/conversion?communeId=${encodeURIComponent(communeId)}&annee=${annee}`),
  secteurInformelNational: () => requete<SecteurInformelNational>('/periode-transitoire/national'),
  // Avec une date, les étapes proposées sont celles de la liste en vigueur ce jour-là.
  accompagnementActeur: (id: string, date?: string) =>
    requete<AccompagnementActeur>(`/periode-transitoire/acteurs/${id}${date ? `?date=${date}` : ''}`),
  inscrireJalon: (id: string, saisie: Corps<'/periode-transitoire/acteurs/{id}/jalons', 'post'>) =>
    requete<AccompagnementActeur>(`/periode-transitoire/acteurs/${id}/jalons`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerJalon: (id: string, jalonId: string) =>
    requete<AccompagnementActeur>(`/periode-transitoire/acteurs/${id}/jalons/${jalonId}`, { method: 'DELETE' }),
  enregistrerAgrement: (id: string, saisie: Corps<'/periode-transitoire/acteurs/{id}/agrements', 'post'>) =>
    requete<AccompagnementActeur>(`/periode-transitoire/acteurs/${id}/agrements`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerAgrement: (id: string, agrementId: string) =>
    requete<AccompagnementActeur>(`/periode-transitoire/acteurs/${id}/agrements/${agrementId}`, { method: 'DELETE' }),
  cadreSecteurInformel: () => requete<CadreSecteurInformel>('/observatoire/cadre-secteur-informel'),
  // D-FNCT-3 : les corrections du référentiel des communes, avec leur source.
  correctionsReferentiel: () => requete<CorrectionReferentiel[]>('/observatoire/corrections-referentiel'),
  // Conservation des photos (D-FNCT-4) : réservé à la FNCT.
  etatConservation: () => requete<EtatConservation>('/fichiers/conservation'),
  demanderRestauration: (fichierId: string, motif: string) =>
    requete<DemandeRestauration>(`/fichiers/${encodeURIComponent(fichierId)}/restauration`, {
      method: 'POST',
      body: JSON.stringify({ motif }),
    }),
  changerCadreSecteurInformel: (saisie: Corps<'/observatoire/cadre-secteur-informel', 'put'>) =>
    requete<CadreSecteurInformel>('/observatoire/cadre-secteur-informel', { method: 'PUT', body: JSON.stringify(saisie) }),
  // --- Lot 17.3 : paramètres nationaux historisés (écriture : FNCT) ----------
  parametresNationaux: () => requete<ParametreNational[]>('/parametres-nationaux'),
  ajouterValeurParametre: (code: string, saisie: Corps<'/parametres-nationaux/{code}', 'post'>) =>
    requete<ValeurParametreNational>(`/parametres-nationaux/${encodeURIComponent(code)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerValeurParametre: (id: string, motif: string) =>
    requete<ValeurParametreNational>(`/parametres-nationaux/valeurs/${id}/retrait`, {
      method: 'POST',
      body: JSON.stringify({ motif }),
    }),
  // --- Lot I1 : les règles du secteur informel (écriture : FNCT) --------------
  reglesInformel: () => requete<ReglesInformel>('/regles-informel'),
  ajouterElementListe: (
    liste: ElementListeNationale['liste'],
    saisie: Corps<'/regles-informel/listes/{liste}', 'post'>
  ) =>
    requete<ElementListeNationale>(`/regles-informel/listes/${liste}`, { method: 'POST', body: JSON.stringify(saisie) }),
  fermerElementListe: (id: string, saisie: Corps<'/regles-informel/elements/{id}/fin', 'post'>) =>
    requete<ElementListeNationale>(`/regles-informel/elements/${id}/fin`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerElementListe: (id: string, motif: string) =>
    requete<ElementListeNationale>(`/regles-informel/elements/${id}/retrait`, {
      method: 'POST',
      body: JSON.stringify({ motif }),
    }),
  // --- Jalon G, lot G1 : les listes des assimilés (écriture : FNCT) ------------
  listesAssimiles: () => requete<ListesAssimiles>('/listes-assimiles'),
  ajouterElementAssimiles: (
    liste: ElementListeAssimiles['liste'],
    saisie: Corps<'/listes-assimiles/listes/{liste}', 'post'>
  ) =>
    requete<ElementListeAssimiles>(`/listes-assimiles/listes/${liste}`, { method: 'POST', body: JSON.stringify(saisie) }),
  fixerApplicationElement: (id: string, saisie: Corps<'/listes-assimiles/elements/{id}/application', 'post'>) =>
    requete<ElementListeAssimiles>(`/listes-assimiles/elements/${id}/application`, { method: 'POST', body: JSON.stringify(saisie) }),
  fermerElementAssimiles: (id: string, saisie: Corps<'/listes-assimiles/elements/{id}/fin', 'post'>) =>
    requete<ElementListeAssimiles>(`/listes-assimiles/elements/${id}/fin`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerElementAssimiles: (id: string, motif: string) =>
    requete<ElementListeAssimiles>(`/listes-assimiles/elements/${id}/retrait`, { method: 'POST', body: JSON.stringify({ motif }) }),
  // --- Jalon F, F1 : les formulaires de terrain --------------------------------
  formulairesTerrain: (communeId: string | null) =>
    requete<FormulaireTerrain[]>(`/formulaires-terrain${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`),
  formulairesEnService: (communeId: string) =>
    requete<FormulaireEnService[]>(`/formulaires-terrain/en-service?communeId=${encodeURIComponent(communeId)}`),
  formulaireTerrain: (id: string) => requete<FormulaireTerrainDetail>(`/formulaires-terrain/${encodeURIComponent(id)}`),
  versionFormulaireTerrain: (id: string) =>
    requete<VersionFormulaireAvecDefinition>(`/formulaires-terrain/versions/${encodeURIComponent(id)}`),
  controlerFormulaireTerrain: (saisie: Corps<'/formulaires-terrain/controle', 'post'>) =>
    requete<ControleFormulaireTerrain>('/formulaires-terrain/controle', { method: 'POST', body: JSON.stringify(saisie) }),
  televerserFormulaireTerrain: (communeId: string | null, saisie: Corps<'/formulaires-terrain', 'post'>) =>
    requete<VersionFormulaireCreee>(`/formulaires-terrain${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  televerserVersionFormulaireTerrain: (id: string, saisie: Corps<'/formulaires-terrain/{id}/versions', 'post'>) =>
    requete<VersionFormulaireCreee>(`/formulaires-terrain/${encodeURIComponent(id)}/versions`, { method: 'POST', body: JSON.stringify(saisie) }),
  publierVersionFormulaireTerrain: (id: string) =>
    requete<unknown>(`/formulaires-terrain/versions/${encodeURIComponent(id)}/publication`, { method: 'POST', body: '{}' }),
  retirerVersionFormulaireTerrain: (id: string, motif: string) =>
    requete<unknown>(`/formulaires-terrain/versions/${encodeURIComponent(id)}/retrait`, { method: 'POST', body: JSON.stringify({ motif }) }),
  modifierFormulaireTerrain: (id: string, saisie: Corps<'/formulaires-terrain/{id}', 'put'>) =>
    requete<FormulaireTerrain>(`/formulaires-terrain/${encodeURIComponent(id)}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  affecterFormulaireTerrain: (id: string, saisie: Corps<'/formulaires-terrain/{id}/affectation', 'put'>) =>
    requete<unknown>(`/formulaires-terrain/${encodeURIComponent(id)}/affectation`, { method: 'PUT', body: JSON.stringify(saisie) }),
  copierFormulaireTerrain: (id: string, communeId: string | null, saisie: Corps<'/formulaires-terrain/{id}/copie', 'post'>) =>
    requete<VersionFormulaireCreee>(
      `/formulaires-terrain/${encodeURIComponent(id)}/copie${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`,
      { method: 'POST', body: JSON.stringify(saisie) }
    ),
  // --- F1b : l'éditeur (la définition est relue par le contrôle de F1, côté serveur) ---
  controlerDefinitionFormulaire: (definition: DefinitionEditee) =>
    requete<ControleEditionFormulaire>('/formulaires-terrain/editeur/controle', { method: 'POST', body: JSON.stringify({ definition }) }),
  creerFormulaireEditeur: (communeId: string | null, saisie: SaisieEditeurFormulaire) =>
    requete<VersionFormulaireCreee>(`/formulaires-terrain/editeur${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  versionEditeurFormulaire: (id: string, saisie: NouvelleVersionEditeur) =>
    requete<VersionFormulaireCreee>(`/formulaires-terrain/${encodeURIComponent(id)}/editeur`, { method: 'POST', body: JSON.stringify(saisie) }),
  // --- F8 : une logique choisie par les menus (ou écrite), contrôlée par le serveur ; rien n'est enregistré ---
  expressionEditeur: (demande: DemandeExpressionEditeur) =>
    requete<ExpressionEditeur>('/formulaires-terrain/editeur/expression', { method: 'POST', body: JSON.stringify(demande) }),
  /** F8.2 : un XLSForm ouvert dans l'éditeur (seul le fichier est gardé ; aucune version n'est créée). */
  importerDansEditeur: (communeId: string | null, saisie: Corps<'/formulaires-terrain/editeur/import', 'post'>) =>
    requete<ImportEditeur>(`/formulaires-terrain/editeur/import${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  /** F8.2 : une version ouverte dans l'éditeur, avec la preuve qu'elle s'y enregistre sans perte. */
  versionDansEditeur: (versionId: string) => requete<OuvertureEditeur>(`/formulaires-terrain/versions/${encodeURIComponent(versionId)}/editeur`),
  reenregistrerBrouillonEditeur: (versionId: string, definition: DefinitionEditee) =>
    requete<VersionFormulaireCreee>(`/formulaires-terrain/versions/${encodeURIComponent(versionId)}/definition`, {
      method: 'PUT',
      body: JSON.stringify({ definition }),
    }),

  // --- Jalon F, F6 : les relevés de terrain (décisions : le directeur ; la FNCT lit) ---
  relevesTerrain: (communeId: string, filtre: { etat?: string; du?: string; au?: string; limite?: number; decalage?: number } = {}) => {
    const q = new URLSearchParams({ communeId });
    for (const [k, v] of Object.entries(filtre)) if (v !== undefined && v !== '') q.set(k, String(v));
    return requete<PageRelevesTerrain>(`/releves-terrain?${q.toString()}`);
  },
  tronconsCircuit: (circuitId: string) => requete<TronconCircuit[]>(`/circuits/${encodeURIComponent(circuitId)}/troncons`),
  releveTerrain: (id: string) => requete<FicheReleveTerrain>(`/releves-terrain/${encodeURIComponent(id)}`),
  auteurReleveTerrain: (id: string) => requete<{ auteur: string | null; journalise: true }>(`/releves-terrain/${encodeURIComponent(id)}/auteur`),
  validerReleveTerrain: (id: string) =>
    requete<unknown>(`/releves-terrain/${encodeURIComponent(id)}/validation`, { method: 'POST', body: '{}' }),
  rejeterReleveTerrain: (id: string, motif: string) =>
    requete<unknown>(`/releves-terrain/${encodeURIComponent(id)}/rejet`, { method: 'POST', body: JSON.stringify({ motif }) }),
  corrigerReleveTerrain: (id: string, saisie: Corps<'/releves-terrain/{id}/corrections', 'post'>) =>
    requete<unknown>(`/releves-terrain/${encodeURIComponent(id)}/corrections`, { method: 'POST', body: JSON.stringify(saisie) }),
  integrerReleveTerrain: (id: string, saisie: Corps<'/releves-terrain/{id}/integration', 'post'>) =>
    requete<IntegrationReleveTerrain>(`/releves-terrain/${encodeURIComponent(id)}/integration`, { method: 'POST', body: JSON.stringify(saisie) }),
  rattacherObjetLibre: (mediaId: string, saisie: Corps<'/releves-terrain/medias/{id}/rattachement', 'post'>) =>
    requete<unknown>(`/releves-terrain/medias/${encodeURIComponent(mediaId)}/rattachement`, { method: 'POST', body: JSON.stringify(saisie) }),
  deciderElementPropose: (elementId: string, saisie: Corps<'/releves-terrain/elements/{id}/decision', 'post'>) =>
    requete<unknown>(`/releves-terrain/elements/${encodeURIComponent(elementId)}/decision`, { method: 'POST', body: JSON.stringify(saisie) }),

  // --- Jalon G, lot G1 : les grilles tarifaires (écriture : le directeur) ---------
  grillesTarifaires: (communeId: string) =>
    requete<GrilleTarifaire[]>(`/grilles-tarifaires?communeId=${encodeURIComponent(communeId)}`),
  creerGrilleTarifaire: (communeId: string, saisie: SaisieGrilleTarifaire) =>
    requete<GrilleTarifaire>(`/grilles-tarifaires?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierGrilleTarifaire: (id: string, saisie: ModificationGrilleTarifaire) =>
    requete<GrilleTarifaire>(`/grilles-tarifaires/${id}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  approuverGrilleTarifaire: (id: string, saisie: Corps<'/grilles-tarifaires/{id}/approbation', 'post'>) =>
    requete<GrilleTarifaire>(`/grilles-tarifaires/${id}/approbation`, { method: 'POST', body: JSON.stringify(saisie) }),
  cloreGrilleTarifaire: (id: string, saisie: Corps<'/grilles-tarifaires/{id}/cloture', 'post'>) =>
    requete<GrilleTarifaire>(`/grilles-tarifaires/${id}/cloture`, { method: 'POST', body: JSON.stringify(saisie) }),
  // --- Jalon G, lot G2a : les établissements (écriture : le directeur) ----------
  etablissements: (communeId: string, filtres: { statut?: StatutEtablissement; categorieActivite?: string; q?: string } = {}) => {
    const p = new URLSearchParams({ communeId });
    for (const [k, v] of Object.entries(filtres)) if (v) p.set(k, v);
    return requete<Etablissement[]>(`/etablissements?${p.toString()}`);
  },
  etablissement: (id: string) => requete<Etablissement>(`/etablissements/${id}`),
  creerEtablissement: (communeId: string, saisie: SaisieEtablissement) =>
    requete<EtablissementEnregistre>(`/etablissements?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierEtablissement: (id: string, saisie: SaisieEtablissement) =>
    requete<EtablissementEnregistre>(`/etablissements/${id}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  changerStatutEtablissement: (id: string, saisie: Corps<'/etablissements/{id}/statut', 'post'>) =>
    requete<Etablissement>(`/etablissements/${id}/statut`, { method: 'POST', body: JSON.stringify(saisie) }),
  gardeIdentiteEtablissements: (communeId: string) =>
    requete<{ communeId: string; accredite: boolean; recepisse: boolean }>(
      `/etablissements/garde-identite?communeId=${encodeURIComponent(communeId)}`
    ),
  identiteEtablissement: (id: string) => requete<IdentiteEtablissement>(`/etablissements/${id}/identite`),
  enregistrerIdentiteEtablissement: (id: string, saisie: SaisieIdentiteEtablissement) =>
    requete<IdentiteEtablissement>(`/etablissements/${id}/identite`, { method: 'PUT', body: JSON.stringify(saisie) }),
  retirerIdentiteEtablissement: (id: string) => requete<void>(`/etablissements/${id}/identite`, { method: 'DELETE' }),
  conventions: (communeId: string, statut?: string) => {
    const p = new URLSearchParams({ communeId });
    if (statut) p.set('statut', statut);
    return requete<ConventionResume[]>(`/conventions?${p.toString()}`);
  },
  convention: (id: string) => requete<Convention>(`/conventions/${id}`),
  creerConvention: (communeId: string, saisie: SaisieConvention) =>
    requete<Convention>(`/conventions?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  modifierConvention: (id: string, saisie: ModificationConvention) =>
    requete<Convention>(`/conventions/${id}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  retirerConvention: (id: string, version: string) =>
    requete<void>(`/conventions/${id}?version=${encodeURIComponent(version)}`, { method: 'DELETE' }),
  instruireConvention: (id: string, version: string) =>
    requete<Convention>(`/conventions/${id}/instruire`, { method: 'POST', body: JSON.stringify({ version }) }),
  reprendreConvention: (id: string, version: string) =>
    requete<Convention>(`/conventions/${id}/reprendre`, { method: 'POST', body: JSON.stringify({ version }) }),
  signerConvention: (id: string, saisie: Corps<'/conventions/{id}/signer', 'post'>) =>
    requete<Convention>(`/conventions/${id}/signer`, { method: 'POST', body: JSON.stringify(saisie) }),
  resilierConvention: (id: string, saisie: Corps<'/conventions/{id}/resilier', 'post'>) =>
    requete<Convention>(`/conventions/${id}/resilier`, { method: 'POST', body: JSON.stringify(saisie) }),
  renouvelerConvention: (id: string, version: string) =>
    requete<Renouvellement>(`/conventions/${id}/renouveler`, { method: 'POST', body: JSON.stringify({ version }) }),
  avenant: (id: string) => requete<AvenantConvention>(`/conventions/avenants/${id}`),
  creerAvenant: (conventionId: string, saisie: SaisieAvenant) =>
    requete<AvenantConvention>(`/conventions/${conventionId}/avenants`, { method: 'POST', body: JSON.stringify(saisie) }),
  modifierAvenant: (id: string, saisie: ModificationAvenant) =>
    requete<AvenantConvention>(`/conventions/avenants/${id}`, { method: 'PUT', body: JSON.stringify(saisie) }),
  retirerAvenant: (id: string, version: string) =>
    requete<void>(`/conventions/avenants/${id}?version=${encodeURIComponent(version)}`, { method: 'DELETE' }),
  instruireAvenant: (id: string, version: string) =>
    requete<AvenantConvention>(`/conventions/avenants/${id}/instruire`, { method: 'POST', body: JSON.stringify({ version }) }),
  reprendreAvenant: (id: string, version: string) =>
    requete<AvenantConvention>(`/conventions/avenants/${id}/reprendre`, { method: 'POST', body: JSON.stringify({ version }) }),
  signerAvenant: (id: string, saisie: Corps<'/conventions/avenants/{id}/signer', 'post'>) =>
    requete<AvenantConvention>(`/conventions/avenants/${id}/signer`, { method: 'POST', body: JSON.stringify(saisie) }),
  colonnesImportEtablissements: (communeId: string, fichier: FichierImportEtablissements) =>
    requete<ColonnesImportEtablissements>(`/etablissements/import/colonnes?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(fichier),
    }),
  importerEtablissements: (communeId: string, saisie: SaisieImportEtablissements) =>
    requete<ApercuImportEtablissements>(`/etablissements/import?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  importsEtablissements: (communeId: string) =>
    requete<ImportEtablissementsJournal[]>(`/etablissements/imports?communeId=${encodeURIComponent(communeId)}`),
  // --- Jalon G, lot G5a : les dessertes (écriture : le directeur) ----------------
  dessertes: (communeId: string, filtres: { etat?: 'actives' | 'toutes'; commerceId?: string; circuitId?: string } = {}) => {
    const p = new URLSearchParams({ communeId });
    for (const [k, v] of Object.entries(filtres)) if (v) p.set(k, v);
    return requete<Desserte[]>(`/dessertes?${p.toString()}`);
  },
  creerDesserte: (communeId: string, saisie: SaisieDesserte) =>
    requete<Desserte>(`/dessertes?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  cloturerDesserte: (id: string, corps: ClotureDesserte) =>
    requete<Desserte>(`/dessertes/${id}`, { method: 'PUT', body: JSON.stringify(corps) }),
  retirerDesserte: (id: string, version: string) =>
    requete<void>(`/dessertes/${id}?version=${encodeURIComponent(version)}`, { method: 'DELETE' }),
  // --- Lot G5a : les levées (la feuille du jour : commune et prestataire du circuit) ---
  feuilleLevees: (circuitId: string, date: string) =>
    requete<FeuilleLevees>(`/levees/feuille?${new URLSearchParams({ circuitId, date }).toString()}`),
  enregistrerLevees: (lot: LotLevees) => requete<LeveesEnregistrees>('/levees', { method: 'POST', body: JSON.stringify(lot) }),
  leveesCommune: (
    communeId: string,
    filtres: { depuis?: string; jusqua?: string; statut?: StatutLevee; circuitId?: string; commerceId?: string } = {}
  ) => {
    const p = new URLSearchParams({ communeId });
    for (const [k, v] of Object.entries(filtres)) if (v) p.set(k, v);
    return requete<Levee[]>(`/levees?${p.toString()}`);
  },
  validerLevees: (ids: string[]) =>
    requete<Reponse<'/levees/valider', 'post'>>('/levees/valider', { method: 'POST', body: JSON.stringify({ ids }) }),
  ecarterLevees: (ids: string[], motif: string) =>
    requete<Reponse<'/levees/ecarter', 'post'>>('/levees/ecarter', { method: 'POST', body: JSON.stringify({ ids, motif }) }),
  annulerLevee: (id: string, motif: string) =>
    requete<Levee>(`/levees/${id}/annuler`, { method: 'POST', body: JSON.stringify({ motif }) }),
  colonnesImportLevees: (communeId: string, fichier: FichierImportLevees) =>
    requete<ColonnesImportLevees>(`/levees/import/colonnes?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(fichier),
    }),
  importerLevees: (communeId: string, saisie: SaisieImportLevees) =>
    requete<ApercuImportLevees>(`/levees/import?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  importsLevees: (communeId: string) =>
    requete<ImportLeveesJournal[]>(`/levees/imports?communeId=${encodeURIComponent(communeId)}`),
  // --- Jalon G, lot G5b : les campagnes de pesée (écriture : le directeur ; la FNCT lit) ---
  campagnesPesee: (communeId: string) => requete<CampagnePesee[]>(`/campagnes-pesee?communeId=${encodeURIComponent(communeId)}`),
  campagnePesee: (id: string) => requete<CampagnePeseeDetail>(`/campagnes-pesee/${id}`),
  creerCampagnePesee: (communeId: string, saisie: SaisieCampagnePesee) =>
    requete<CampagnePeseeDetail>(`/campagnes-pesee?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  modifierCampagnePesee: (id: string, corps: ModificationCampagnePesee) =>
    requete<CampagnePeseeDetail>(`/campagnes-pesee/${id}`, { method: 'PUT', body: JSON.stringify(corps) }),
  retirerCampagnePesee: (id: string, version: string) =>
    requete<void>(`/campagnes-pesee/${id}?version=${encodeURIComponent(version)}`, { method: 'DELETE' }),
  ouvrirCampagnePesee: (id: string, version: string) =>
    requete<CampagnePeseeDetail>(`/campagnes-pesee/${id}/ouvrir`, { method: 'POST', body: JSON.stringify({ version }) }),
  cloreCampagnePesee: (id: string, version: string) =>
    requete<CampagnePeseeDetail>(`/campagnes-pesee/${id}/clore`, { method: 'POST', body: JSON.stringify({ version }) }),
  peseesCampagne: (campagneId: string) => requete<PeseeCampagne[]>(`/campagnes-pesee/${campagneId}/pesees`),
  enregistrerPeseesCampagne: (campagneId: string, lot: LotPeseesCampagne) =>
    requete<PeseesCampagneEnregistrees>(`/campagnes-pesee/${campagneId}/pesees`, { method: 'POST', body: JSON.stringify(lot) }),
  annulerPeseeCampagne: (id: string, motif: string) =>
    requete<Reponse<'/campagnes-pesee/pesees/{id}/annuler', 'post'>>(`/campagnes-pesee/pesees/${id}/annuler`, {
      method: 'POST',
      body: JSON.stringify({ motif }),
    }),
  // Les ménages : le directeur seul. La FNCT reçoit 403 — l'écran ne les lui demande pas.
  menagesCampagne: (campagneId: string) => requete<MenageEchantillon[]>(`/campagnes-pesee/${campagneId}/menages`),
  ajouterMenage: (campagneId: string, saisie: SaisieMenage) =>
    requete<ReponseCreee<'/campagnes-pesee/{id}/menages', 'post'>>(`/campagnes-pesee/${campagneId}/menages`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  colonnesImportPesees: (campagneId: string, fichier: FichierImportPesees) =>
    requete<ColonnesImportPesees>(`/campagnes-pesee/${campagneId}/import/colonnes`, { method: 'POST', body: JSON.stringify(fichier) }),
  importerPesees: (campagneId: string, saisie: SaisieImportPesees) =>
    requete<ApercuImportPesees>(`/campagnes-pesee/${campagneId}/import`, { method: 'POST', body: JSON.stringify(saisie) }),
  importsPesees: (campagneId: string) => requete<ImportPeseesJournal[]>(`/campagnes-pesee/${campagneId}/imports`),
  adopterDensite: (campagneId: string, categorie: string) =>
    requete<DensiteAssimiles>(`/campagnes-pesee/${campagneId}/adopter`, { method: 'POST', body: JSON.stringify({ categorie }) }),
  densitesAssimiles: (communeId: string) => requete<DensiteAssimiles[]>(`/densites-assimiles?communeId=${encodeURIComponent(communeId)}`),
  creerDensiteAssimiles: (communeId: string, saisie: SaisieDensiteAssimiles) =>
    requete<DensiteAssimiles>(`/densites-assimiles?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  retirerDensiteAssimiles: (id: string, motif: string) =>
    requete<DensiteAssimiles>(`/densites-assimiles/${id}/retirer`, { method: 'POST', body: JSON.stringify({ motif }) }),
  // --- Jalon G, lot G7a : les manquements (écriture : le directeur ; la FNCT lit ; aucun auteur rendu) ---
  constatsAssimiles: (
    communeId: string,
    filtres: { type?: TypeConstat; statut?: StatutConstat; commerceId?: string; mois?: string } = {}
  ) => {
    const p = new URLSearchParams({ communeId });
    for (const [k, v] of Object.entries(filtres)) if (v) p.set(k, v);
    return requete<ConstatAssimile[]>(`/constats-assimiles?${p.toString()}`);
  },
  // Les périodes de fermeture d'un établissement (G7a) : retirées ou corrigées, jamais effacées.
  fermeturesEtablissement: (commerceId: string) => requete<FermetureEtablissement[]>(`/etablissements/${commerceId}/fermetures`),
  retirerFermeture: (commerceId: string, fermetureId: string, corps: Corps<'/etablissements/{id}/fermetures/{fid}/retirer', 'post'>) =>
    requete<FermeturesApresGeste>(`/etablissements/${commerceId}/fermetures/${fermetureId}/retirer`, { method: 'POST', body: JSON.stringify(corps) }),
  corrigerFermeture: (commerceId: string, fermetureId: string, corps: Corps<'/etablissements/{id}/fermetures/{fid}/corriger', 'post'>) =>
    requete<FermeturesApresGeste>(`/etablissements/${commerceId}/fermetures/${fermetureId}/corriger`, { method: 'POST', body: JSON.stringify(corps) }),
  constatAssimile: (id: string) => requete<ConstatAssimileDetail>(`/constats-assimiles/${id}`),
  creerConstatAssimile: (communeId: string, saisie: SaisieConstat) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  joindrePhotosConstat: (id: string, corps: Corps<'/constats-assimiles/{id}/photos', 'post'>) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${id}/photos`, { method: 'POST', body: JSON.stringify(corps) }),
  leverConstat: (id: string, corps: LeveeConstat) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${id}/lever`, { method: 'POST', body: JSON.stringify(corps) }),
  annulerLeveeConstat: (id: string, corps: MotifConstat) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${id}/annuler-levee`, { method: 'POST', body: JSON.stringify(corps) }),
  classerConstat: (id: string, corps: MotifConstat) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${id}/classer`, { method: 'POST', body: JSON.stringify(corps) }),
  annulerConstat: (id: string, corps: MotifConstat) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${id}/annuler`, { method: 'POST', body: JSON.stringify(corps) }),
  enregistrerSanction: (constatId: string, saisie: SaisieSanction) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/${constatId}/sanctions`, { method: 'POST', body: JSON.stringify(saisie) }),
  annulerSanction: (id: string, corps: Corps<'/constats-assimiles/sanctions/{id}/annuler', 'post'>) =>
    requete<ConstatAssimileDetail>(`/constats-assimiles/sanctions/${id}/annuler`, { method: 'POST', body: JSON.stringify(corps) }),
  correspondancesActivites: (communeId: string) =>
    requete<CorrespondanceActivite[]>(`/etablissements/correspondances-activites?communeId=${encodeURIComponent(communeId)}`),
  enregistrerCorrespondanceActivite: (communeId: string, saisie: Corps<'/etablissements/correspondances-activites', 'put'>) =>
    requete<CorrespondanceActivite>(`/etablissements/correspondances-activites?communeId=${encodeURIComponent(communeId)}`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),
  retirerGrilleTarifaire: (id: string, version: string) =>
    requete<void>(`/grilles-tarifaires/${id}?version=${encodeURIComponent(version)}`, { method: 'DELETE' }),
  // --- Lot 17.2 : la matrice des densités, le tonnage estimé -------------------
  densites: () => requete<DensiteReference[]>('/volumetrie/densites'),
  ajouterDensite: (saisie: Corps<'/volumetrie/densites', 'post'>) =>
    requete<DensiteReference>('/volumetrie/densites', { method: 'POST', body: JSON.stringify(saisie) }),
  retirerDensite: (id: string, motif: string) =>
    requete<DensiteReference>(`/volumetrie/densites/${id}/retrait`, { method: 'POST', body: JSON.stringify({ motif }) }),
  tonnageEstime: (communeId: string, mois: string) =>
    requete<TonnageEstimeCircuit[]>(`/volumetrie/tonnage?communeId=${encodeURIComponent(communeId)}&mois=${mois}`),
  // --- Lot C : le coût de collecte ---------------------------------------------
  coutCollecte: (communeId: string, periode: string) =>
    requete<CoutCollecte>(`/cout-collecte?communeId=${encodeURIComponent(communeId)}&periode=${periode}`),
  referencesCoutEngins: () => requete<ReferenceCoutEngin[]>('/cout-collecte/references'),
  // --- Lot G7b : le tableau de bord des assimilés ------------------------------
  tableauAssimiles: (communeId: string, periode: string) =>
    requete<TableauAssimiles>(`/assimiles/tableau?communeId=${encodeURIComponent(communeId)}&periode=${encodeURIComponent(periode)}`),
  coherencePesees: (communeId: string) =>
    requete<Incoherence[]>(`/pesees/coherence?communeId=${encodeURIComponent(communeId)}`),
  creerPesee: (communeId: string, saisie: Record<string, unknown>) =>
    requete<Pesee>(`/pesees?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierPesee: (id: string, saisie: Record<string, unknown>) =>
    requete<Pesee>(`/pesees/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  annulerPesee: (id: string) => requete<void>(`/pesees/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  zones: (communeId: string) => requete<any[]>(`/zones?communeId=${encodeURIComponent(communeId)}`),

  versionsDecoupage: (filtre: { communeId?: string; statut?: VersionDecoupage['statut'] } = {}) => {
    const q = new URLSearchParams();
    if (filtre.communeId) q.set('communeId', filtre.communeId);
    if (filtre.statut) q.set('statut', filtre.statut);
    return requete<VersionDecoupage[]>(`/decoupage/versions?${q.toString()}`);
  },
  versionDecoupage: (id: string) => requete<VersionDecoupageDetail>(`/decoupage/versions/${encodeURIComponent(id)}`),
  proposerDecoupage: (communeId: string, saisie: PropositionDecoupage) =>
    requete<VersionDecoupage>(`/decoupage/propositions?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  validerDecoupage: (id: string) =>
    requete<VersionDecoupage>(`/decoupage/versions/${encodeURIComponent(id)}/valider`, { method: 'POST' }),
  refuserDecoupage: (id: string, motif: string) =>
    requete<VersionDecoupage>(`/decoupage/versions/${encodeURIComponent(id)}/refuser`, {
      method: 'POST',
      body: JSON.stringify({ motif }),
    }),
  retirerDecoupage: (id: string) =>
    requete<VersionDecoupage>(`/decoupage/versions/${encodeURIComponent(id)}/retirer`, { method: 'POST' }),
  restaurerDecoupage: (id: string, note?: string) =>
    requete<VersionDecoupage>(`/decoupage/versions/${encodeURIComponent(id)}/restaurer`, {
      method: 'POST',
      body: JSON.stringify(note ? { note } : {}),
    }),

  // --- Indicateurs (5 axes) et préparation DMA (Jalon 8 ; refonte, lot 1) ---
  kpiCatalogue: () =>
    requete<{ indicateurs: Record<string, any>[]; parametres: Record<string, number> }>('/kpi/indicateurs'),
  kpiCommune: (communeId: string, annee: number) =>
    requete<KpiCommune>(`/kpi/5-axes?communeId=${encodeURIComponent(communeId)}&annee=${annee}`),
  catalogueIndicateurs: () => requete<{ indicateurs: IndicateurCatalogue[] }>('/kpi/indicateurs'),
  serieIndicateur: (communeId: string, code: string, debut: string, fin: string, pas: 'mois' | 'annee') =>
    requete<PointSerie[]>(`/kpi/serie?${parametresSerie(communeId, code, debut, fin, pas)}`),
  referenceGouvernorat: (communeId: string, code: string, debut: string, fin: string, pas: 'mois' | 'annee') =>
    requete<PointReference[]>(`/kpi/reference-gouvernorat?${parametresSerie(communeId, code, debut, fin, pas)}`),
  seriesCommune: (communeId: string, debut: string, fin: string) =>
    requete<PointSeriesCommune[]>(
      `/kpi/series?communeId=${encodeURIComponent(communeId)}&debut=${encodeURIComponent(debut)}&fin=${encodeURIComponent(fin)}`
    ),
  manquesIndicateur: (communeId: string, code: string, annee: number) =>
    requete<ManqueIndicateur[]>(
      `/kpi/manques?communeId=${encodeURIComponent(communeId)}&code=${encodeURIComponent(code)}&annee=${annee}`
    ),
  dependancesIndicateurs: () => requete<DependanceIndicateur[]>('/kpi/dependances'),
  bilansWapla: (communeId: string) =>
    requete<ResumeBilanWapla[]>(`/wapla/bilans?${new URLSearchParams({ communeId }).toString()}`),
  ouvrirBilanWapla: (communeId: string, exercice: number) =>
    requete<BilanWapla>(`/wapla/bilans?${new URLSearchParams({ communeId }).toString()}`, {
      method: 'POST',
      body: JSON.stringify({ exercice }),
    }),
  bilanWapla: (id: string) => requete<BilanWapla>(`/wapla/bilans/${encodeURIComponent(id)}`),
  saisirEntreeWapla: (id: string, cle: string, saisie: { valeur: number | boolean } | { defaut: true }) =>
    requete<BilanWapla>(`/wapla/bilans/${encodeURIComponent(id)}/entrees/${encodeURIComponent(cle)}`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),
  calculerBilanWapla: (id: string) =>
    requete<BilanWapla>(`/wapla/bilans/${encodeURIComponent(id)}/calcul`, { method: 'POST' }),
  retirerBilanWapla: (id: string) =>
    requete<void>(`/wapla/bilans/${encodeURIComponent(id)}/retrait`, { method: 'POST' }),
  // Toutes les entrées du moteur, facteurs techniques compris, avec leur provenance.
  lignesBilanWapla: (id: string) => requete<LigneBilanWapla[]>(`/wapla/bilans/${encodeURIComponent(id)}/export`),
  scenariosWapla: (bilanId: string) => requete<ResumeScenarioWapla[]>(`/wapla/bilans/${encodeURIComponent(bilanId)}/scenarios`),
  creerScenarioWapla: (bilanId: string, nom: string, description: string | null) =>
    requete<ScenarioWapla>(`/wapla/bilans/${encodeURIComponent(bilanId)}/scenarios`, {
      method: 'POST',
      body: JSON.stringify({ nom, description }),
    }),
  scenarioWapla: (id: string) => requete<ScenarioWapla>(`/wapla/scenarios/${encodeURIComponent(id)}`),
  hypotheseScenarioWapla: (id: string, cle: string, valeur: number | boolean) =>
    requete<ScenarioWapla>(`/wapla/scenarios/${encodeURIComponent(id)}/entrees/${encodeURIComponent(cle)}`, {
      method: 'PUT',
      body: JSON.stringify({ valeur }),
    }),
  calculerScenarioWapla: (id: string) => requete<ScenarioWapla>(`/wapla/scenarios/${encodeURIComponent(id)}/calcul`, { method: 'POST' }),
  figerScenarioWapla: (id: string) => requete<ScenarioWapla>(`/wapla/scenarios/${encodeURIComponent(id)}/figer`, { method: 'POST' }),
  retirerScenarioWapla: (id: string) => requete<void>(`/wapla/scenarios/${encodeURIComponent(id)}/retrait`, { method: 'POST' }),
  agregatsWapla: (exercice: number) =>
    requete<AgregatsWapla>(`/wapla/agregats?${new URLSearchParams({ exercice: String(exercice) }).toString()}`),
  amorceWapla: (communeId: string, exercice: number) =>
    requete<AmorceWapla>(`/wapla/amorce?${new URLSearchParams({ communeId, exercice: String(exercice) }).toString()}`),
  completudeCommune: (communeId: string) =>
    requete<CompletudeCommune>(`/kpi/completude?${new URLSearchParams({ communeId }).toString()}`),
  // Les valeurs que la commune déclare : elles valent dès qu'elles sont enregistrées (D3).
  declarationsKpi: (communeId: string, annee: number) =>
    requete<DeclarationsKpi>(`/kpi/declarations/${encodeURIComponent(communeId)}/${annee}`),
  enregistrerDeclarations: (communeId: string, annee: number, saisie: SaisieDeclarations) =>
    requete<{ enregistrees: number }>(`/kpi/declarations/${encodeURIComponent(communeId)}/${annee}`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),
  // La FNCT commente une déclaration ; une chaîne vide retire le commentaire.
  commenterDeclaration: (declarationId: string, commentaire: string) =>
    requete<Record<string, unknown>>(`/kpi/commentaires-fnct/${encodeURIComponent(declarationId)}`, {
      method: 'POST',
      body: JSON.stringify({ commentaire }),
    }),
  kpiNational: (annee: number, niveau: NiveauKpi) => requete<any[]>(`/kpi/national?annee=${annee}&niveau=${niveau}`),
  kpiDma: (annee: number, niveau: NiveauKpi) =>
    requete<{ en_vigueur: boolean; lignes: any[] }>(`/kpi/dma?annee=${annee}&niveau=${niveau}`),
  kpiAlertes: (annee: number) =>
    requete<{ commune_id: string; nom: string; gouvernorat: string; gravite: string; code: string; constat: string }[]>(
      `/kpi/alertes?annee=${annee}`
    ),
  kpiParametres: (valeurs: Record<string, number>) =>
    requete<Record<string, number>>('/kpi/parametres', { method: 'PUT', body: JSON.stringify(valeurs) }),
  activiteCommunes: (debut: string, fin: string, niveau: NiveauActivite) =>
    requete<LigneActivite[]>(`/observatoire/activite?${new URLSearchParams({ debut, fin, niveau }).toString()}`),
  repartitionIndicateur: (annee: number, code: string, niveau: NiveauKpi) =>
    requete<LigneRepartition[]>(`/kpi/repartition?${new URLSearchParams({ annee: String(annee), code, niveau }).toString()}`),
  contoursGouvernorats: () => requete<ContoursGouvernorats>('/observatoire/contours-gouvernorats'),
  carteCommunes: () => requete<CarteCommunes>('/observatoire/carte-communes'),
  kpiDistricts: () => requete<DistrictsFnct>('/kpi/districts'),
  enregistrerDistricts: (saisie: Corps<'/kpi/districts', 'put'>) =>
    requete<{ districts: number; rattaches: number }>('/kpi/districts', { method: 'PUT', body: JSON.stringify(saisie) }),
  kpiPrestataire: (annee: number) => requete<{ annee: number; lignes: any[] }>(`/kpi/prestataire?annee=${annee}`),

  // --- Lieux et registres (sources automatisées des KPI) ----------------------
  lieux: (communeId: string) => requete<Lieu[]>(`/poi?communeId=${encodeURIComponent(communeId)}`),
  creerLieu: (communeId: string, saisie: SaisieLieu) =>
    requete<Lieu>(`/poi?communeId=${encodeURIComponent(communeId)}`, { method: 'POST', body: JSON.stringify(saisie) }),
  modifierLieu: (id: string, saisie: Partial<SaisieLieu>) =>
    requete<Lieu>(`/poi/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerLieu: (id: string) => requete<void>(`/poi/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  nettoyagesLieu: (communeId: string, poiId: string) =>
    requete<ActionPlanifiee[]>(`/points/actions?communeId=${encodeURIComponent(communeId)}&poiId=${encodeURIComponent(poiId)}`),
  registre: (nom: NomRegistre, communeId: string) =>
    requete<Record<string, any>[]>(`/registres/${nom}?communeId=${encodeURIComponent(communeId)}`),
  ajouterAuRegistre: (nom: NomRegistreSaisi, communeId: string, saisie: Record<string, unknown>) =>
    requete<Record<string, any>>(`/registres/${nom}?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerDuRegistre: (nom: NomRegistreSaisi, id: string) =>
    requete<void>(`/registres/${nom}/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  enregistrerFrontiere: (communeId: string, geometry: unknown) =>
    requete<unknown>(`/communes/${communeId}/frontiere`, {
      method: 'PUT',
      body: JSON.stringify({ geometry }),
    }),

  creerAnnonce: (saisie: Record<string, unknown>) =>
    requete<AnnonceCollecte>('/citoyen/annonces', { method: 'POST', body: JSON.stringify(saisie) }),
  supprimerAnnonce: (id: string) => requete<void>(`/citoyen/annonces/${id}`, { method: 'DELETE' }),

  // --- Notifications push (Jalon 2, lot 1) ----------------------------------
  //
  // Le citoyen s'abonne lui-même : aucune commune n'a accès à ces routes, ni
  // à la liste des abonnés (migration 044).
  clePubliquePush: () => requete<{ clePublique: string | null }>('/citoyen/push/cle-publique'),
  sabonnerPush: (saisie: { endpoint: string; keys: { p256dh: string; auth: string }; userAgent?: string }) =>
    requete<{ ok: boolean }>('/citoyen/push/souscriptions', {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  desabonnerPush: (endpoint: string) =>
    requete<void>('/citoyen/push/souscriptions', {
      method: 'DELETE',
      body: JSON.stringify({ endpoint }),
    }),

  // --- Historique « Mes notifications » et préférences (M6) -------------------
  mesNotifications: (nonLues?: boolean) =>
    requete<NotificationCitoyen[]>(`/citoyen/notifications${nonLues ? '?nonLues=true' : ''}`),
  marquerNotificationLue: (id: string) =>
    requete<{ id: string; lu: boolean }>(`/citoyen/notifications/${encodeURIComponent(id)}/lu`, {
      method: 'PUT',
    }),
  toutMarquerLu: () => requete<{ maj: number }>('/citoyen/notifications/tout-lu', { method: 'PUT' }),
  mesPreferences: () => requete<PreferenceNotification[]>('/citoyen/preferences'),
  // Le serveur de courriel, pour la FNCT : son état (jamais le mot de passe) et un essai vers son propre compte.
  etatCourriel: () => requete<EtatCourriel>('/courriel/etat'),
  essaiCourriel: () => requete<EssaiCourriel>('/courriel/essai', { method: 'POST', body: JSON.stringify({}) }),
  enregistrerPreferences: (preferences: PreferenceNotification[]) =>
    requete<void>('/citoyen/preferences', {
      method: 'PUT',
      body: JSON.stringify({ preferences }),
    }),
  renvoyerNotificationTicket: (ticketId: string) =>
    requete<unknown>(`/tickets/${encodeURIComponent(ticketId)}/notification/renvoyer`, {
      method: 'PATCH',
    }),

  // --- Rapports et études (TDR §3.2.9) --------------------------------------
  //
  // La fiche seulement : le fichier est déposé d'abord par deposerFichier
  // (usage « rapport_etude »), et son URL est celle qu'on donne ici.
  rapportsEtudes: (communeId: string, categorie?: string) =>
    requete<RapportEtude[]>(
      `/rapports-etudes?communeId=${encodeURIComponent(communeId)}` +
        (categorie ? `&categorie=${encodeURIComponent(categorie)}` : '')
    ),
  enregistrerRapportEtude: (communeId: string, saisie: Corps<'/rapports-etudes', 'post'>) =>
    requete<RapportEtude>(`/rapports-etudes?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  retirerRapportEtude: (id: string) =>
    requete<void>(`/rapports-etudes/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  fractionsReference: () => requete<FractionReference[]>('/references/fractions'),
  pcgd: (communeId: string) => requete<Pcgd[]>(`/references/pcgd?communeId=${encodeURIComponent(communeId)}`),
  enregistrerPcgd: (communeId: string, saisie: Corps<'/references/pcgd', 'post'>) =>
    requete<{ id: string }>(`/references/pcgd?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierPcgd: (id: string, saisie: Corps<'/references/pcgd/{id}', 'patch'>) =>
    requete<{ id: string }>(`/references/pcgd/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  /** Sans commune : les moyennes nationales seules (la FNCT). */
  caracterisations: (communeId?: string | null) =>
    requete<Caracterisation[]>(`/references/caracterisations${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`),
  enregistrerCaracterisation: (communeId: string | null, saisie: Corps<'/references/caracterisations', 'post'>) =>
    requete<{ id: string }>(`/references/caracterisations${communeId ? `?communeId=${encodeURIComponent(communeId)}` : ''}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  caracterisationRetenue: (communeId: string) =>
    requete<CaracterisationRetenue>(`/references/caracterisation-retenue?communeId=${encodeURIComponent(communeId)}`),
  retirerReference: (table: 'pcgd' | 'caracterisations', id: string) =>
    requete<void>(`/references/${table}/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  versionsRapport: (id: string) =>
    requete<VersionRapport[]>(`/rapports-etudes/${encodeURIComponent(id)}/versions`),
  deposerVersionRapport: (id: string, saisie: Corps<'/rapports-etudes/{id}/versions', 'post'>) =>
    requete<VersionRapport>(`/rapports-etudes/${encodeURIComponent(id)}/versions`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),

  // --- Contacts (TDR §3.2.7) ------------------------------------------------
  contacts: (communeId: string, filtre?: { categorie?: string; q?: string }) => {
    const q = new URLSearchParams({ communeId });
    if (filtre?.categorie) q.set('categorie', filtre.categorie);
    if (filtre?.q) q.set('q', filtre.q);
    return requete<Contact[]>(`/contacts?${q.toString()}`);
  },
  creerContact: (communeId: string, saisie: Corps<'/contacts', 'post'>) =>
    requete<Contact>(`/contacts?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierContact: (id: string, saisie: Corps<'/contacts/{id}', 'patch'>) =>
    requete<Contact>(`/contacts/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerContact: (id: string) => requete<void>(`/contacts/${encodeURIComponent(id)}`, { method: 'DELETE' }),

  // --- Maintenance des engins (Jalon 5) --------------------------------------
  echeancesEntretien: (communeId: string) =>
    requete<EcheanceEntretien[]>(`/maintenance/echeances?communeId=${encodeURIComponent(communeId)}`),
  interventionsEngin: (communeId: string, vehiculeId: string) =>
    requete<InterventionMaintenance[]>(
      `/maintenance/interventions?communeId=${encodeURIComponent(communeId)}&vehiculeId=${encodeURIComponent(vehiculeId)}`
    ),
  saisirIntervention: (saisie: Corps<'/maintenance/interventions', 'post'>) =>
    requete<InterventionMaintenance>('/maintenance/interventions', { method: 'POST', body: JSON.stringify(saisie) }),
  retirerIntervention: (id: string) =>
    requete<void>(`/maintenance/interventions/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  plansEngin: (communeId: string, vehiculeId: string) =>
    requete<PlanEntretien[]>(
      `/maintenance/plans?communeId=${encodeURIComponent(communeId)}&vehiculeId=${encodeURIComponent(vehiculeId)}`
    ),
  poserPlan: (saisie: Corps<'/maintenance/plans', 'post'>) =>
    requete<PlanEntretien>('/maintenance/plans', { method: 'POST', body: JSON.stringify(saisie) }),
  retirerPlan: (id: string) => requete<void>(`/maintenance/plans/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  releverKilometrage: (vehiculeId: string, saisie: Corps<'/maintenance/engins/{id}/kilometrage', 'put'>) =>
    requete<unknown>(`/maintenance/engins/${encodeURIComponent(vehiculeId)}/kilometrage`, {
      method: 'PUT',
      body: JSON.stringify(saisie),
    }),

  // --- Imports CSV (Jalon 4, lot 2) : aperçu puis validation ------------------
  importerContacts: (communeId: string, saisie: Corps<'/contacts/import', 'post'>) =>
    requete<ApercuImportCsv>(`/contacts/import?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  importerParc: (communeId: string, saisie: Corps<'/trucks/import', 'post'>) =>
    requete<ApercuImportCsv>(`/trucks/import?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  // Préparation de R1 : le registre du personnel en quatre colonnes (Nom, Prénom, Fonction, Statut).
  importerPersonnel: (communeId: string, saisie: Corps<'/personnel/import', 'post'>) =>
    requete<ApercuImportCsv>(`/personnel/import?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  // --- Tableau des points : champs libres, étiquettes, actions (Jalon 6) -----
  pointsFiltres: (communeId: string, f: FiltresPoints) => requete<PointDeCommune[]>(cheminPoints(communeId, f)),
  champsPoints: (communeId: string) =>
    requete<ChampPoint[]>(`/points/champs?communeId=${encodeURIComponent(communeId)}`),
  creerChampPoint: (communeId: string, saisie: Corps<'/points/champs', 'post'>) =>
    requete<ChampPoint>(`/points/champs?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierChampPoint: (id: string, saisie: Corps<'/points/champs/{id}', 'patch'>) =>
    requete<ChampPoint>(`/points/champs/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerChampPoint: (id: string) =>
    requete<void>(`/points/champs/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  etiquettesPoints: (communeId: string) =>
    requete<EtiquettePoint[]>(`/points/etiquettes?communeId=${encodeURIComponent(communeId)}`),
  creerEtiquette: (communeId: string, saisie: Corps<'/points/etiquettes', 'post'>) =>
    requete<EtiquettePoint>(`/points/etiquettes?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierEtiquette: (id: string, saisie: Corps<'/points/etiquettes/{id}', 'patch'>) =>
    requete<EtiquettePoint>(`/points/etiquettes/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerEtiquette: (id: string) =>
    requete<void>(`/points/etiquettes/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  modifierPointsParLot: (saisie: Corps<'/points/lot', 'post'>) =>
    requete<{ modifies: number }>('/points/lot', { method: 'POST', body: JSON.stringify(saisie) }),
  modifierAttributsPoint: (id: string, saisie: Corps<'/points/{id}', 'patch'>) =>
    requete<{ id: string; attributs: Record<string, unknown>; etiquettes: string[] }>(
      `/points/${encodeURIComponent(id)}`,
      { method: 'PATCH', body: JSON.stringify(saisie) }
    ),
  actionsPoints: (communeId: string) =>
    requete<ActionPlanifiee[]>(`/points/actions?communeId=${encodeURIComponent(communeId)}`),
  actionPoints: (id: string) => requete<ActionDetaillee>(`/points/actions/${encodeURIComponent(id)}`),
  planifierAction: (communeId: string, saisie: Corps<'/points/actions', 'post'>) =>
    requete<ActionPlanifiee>(`/points/actions?communeId=${encodeURIComponent(communeId)}`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  modifierAction: (id: string, saisie: Corps<'/points/actions/{id}', 'patch'>) =>
    requete<ActionPlanifiee>(`/points/actions/${encodeURIComponent(id)}`, { method: 'PATCH', body: JSON.stringify(saisie) }),
  retirerAction: (id: string) => requete<void>(`/points/actions/${encodeURIComponent(id)}`, { method: 'DELETE' }),
  pointsAction: (id: string, saisie: Corps<'/points/actions/{id}/points', 'post'>) =>
    requete<ActionPlanifiee>(`/points/actions/${encodeURIComponent(id)}/points`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
  avancementAction: (id: string, saisie: Corps<'/points/actions/{id}/avancement', 'post'>) =>
    requete<ActionPlanifiee>(`/points/actions/${encodeURIComponent(id)}/avancement`, {
      method: 'POST',
      body: JSON.stringify(saisie),
    }),
};

/**
 * Imprime un document scellé (lot 16.2) : la page A4 bilingue que rend l'API.
 * Elle est chargée avec le jeton de la session, puis imprimée depuis un cadre
 * invisible de la page même : une fenêtre surgissante serait bloquée par le
 * navigateur (et l'est toujours dans certains postes administratifs).
 */
export async function imprimerDocument(id: string): Promise<void> {
  const jeton = lireJeton();
  const chemin = `/documents/${encodeURIComponent(id)}/impression`;
  const reponse = await fetch(`${BASE}${chemin}`, { headers: jeton ? { Authorization: `Bearer ${jeton}` } : {} });
  if (!reponse.ok) {
    constaterSession(reponse, jeton, chemin);
    let message = `Erreur ${reponse.status}`;
    try {
      message = messageDeRefus(await reponse.json(), message);
    } catch {
      /* réponse non JSON */
    }
    throw new ErreurApi(reponse.status, message);
  }
  const page = await reponse.text();
  document.getElementById('siipi-impression')?.remove();
  const cadre = document.createElement('iframe');
  cadre.id = 'siipi-impression';
  cadre.setAttribute('aria-hidden', 'true');
  cadre.style.cssText = 'position:fixed;width:0;height:0;border:0;right:0;bottom:0;';
  cadre.onload = () => {
    cadre.contentWindow?.focus();
    cadre.contentWindow?.print();
  };
  cadre.srcdoc = page;
  document.body.appendChild(cadre);
}
