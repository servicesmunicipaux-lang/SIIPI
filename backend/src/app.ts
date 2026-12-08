import { createRequire } from 'node:module';
import path from 'node:path';

import express, { type Router } from 'express';
import cors from 'cors';
import helmet from 'helmet';
import morgan from 'morgan';
import rateLimit from 'express-rate-limit';

import { config } from './config.js';
import { etatDeLaBase } from './etatBase.js';
import { natureDemandee, natureInstance } from './instance.js';
import { referencesRouter } from './routes/references.routes.js';
import { errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import { attachRequestContext } from './middleware/requestContext.js';

import { authRouter } from './routes/auth.routes.js';
import { communesRouter } from './routes/communes.routes.js';
import { logosCommunesRouter } from './routes/logosCommunes.routes.js';
import { accueilRouter } from './routes/accueil.routes.js';
import { bibliothequeRouter } from './routes/bibliotheque.routes.js';
import { trucksRouter } from './routes/trucks.routes.js';
import { volumetrieRouter } from './routes/volumetrie.routes.js';
import { coutCollecteRouter } from './routes/coutCollecte.routes.js';
import { containersRouter } from './routes/containers.routes.js';
import { ticketsRouter } from './routes/tickets.routes.js';
import { weighbridgeRouter } from './routes/weighbridge.routes.js';
import { citizensRouter } from './routes/citizens.routes.js';
import { barbechasRouter } from './routes/barbechas.routes.js';
import { kpiRouter } from './routes/kpi.routes.js';
import { zonesRouter } from './routes/zones.routes.js';
import { observatoireRouter } from './routes/observatoire.routes.js';
import { circuitsRouter } from './routes/circuits.routes.js';
import { pointsRouter } from './routes/pointsCollecte.routes.js';
import { comptesRouter } from './routes/comptes.routes.js';
import { personnelRouter } from './routes/personnel.routes.js';
import { communicationRouter } from './routes/communication.routes.js';
import { peseesRouter } from './routes/pesees.routes.js';
import { publicationsCitoyenRouter } from './routes/publicationsCitoyen.routes.js';
import { passagesRouter } from './routes/passages.routes.js';
import { fichiersRouter } from './routes/fichiers.routes.js';
import { rapportsEtudesRouter } from './routes/rapportsEtudes.routes.js';
import { contactsRouter } from './routes/contacts.routes.js';
import { maintenanceRouter } from './routes/maintenance.routes.js';
import { attributsPointsRouter } from './routes/attributsPoints.routes.js';
import { decoupageRouter } from './routes/decoupage.routes.js';
import { kpi5AxesRouter } from './routes/kpi5Axes.routes.js';
import { poiRouter, registresRouter } from './routes/sourcesKpi.routes.js';
import {
  pointsSuggeresRouter,
  pointsSuggeresCitoyenRouter,
} from './routes/pointsSuggeres.routes.js';
import { citoyenRouter } from './routes/citoyen.routes.js';
import { enlevementsRouter } from './routes/enlevements.routes.js';
import { demoRouter } from './routes/demo.routes.js';
import { documentsRouter } from './routes/documents.routes.js';
import { exploitationRouter } from './routes/exploitation.routes.js';
import { declassementRouter } from './routes/declassement.routes.js';
import { parametresNationauxRouter } from './routes/parametresNationaux.routes.js';
import { coutCompletRouter } from './routes/coutComplet.routes.js';
import { acteursInformelsRouter } from './routes/acteursInformels.routes.js';
import { reglesInformelRouter } from './routes/reglesInformel.routes.js';
import { cartesPrecollecteurRouter } from './routes/cartesPrecollecteur.routes.js';
import { periodeTransitoireRouter } from './routes/periodeTransitoire.routes.js';
import { listesAssimilesRouter } from './routes/listesAssimiles.routes.js';
import { grillesTarifairesRouter } from './routes/grillesTarifaires.routes.js';
import { etablissementsRouter } from './routes/etablissements.routes.js';
import { importEtablissementsRouter } from './routes/importEtablissements.routes.js';
import { conventionsRouter } from './routes/conventions.routes.js';
import { dessertesRouter } from './routes/dessertes.routes.js';
import { leveesRouter } from './routes/levees.routes.js';
import { campagnesPeseeRouter, densitesAssimilesRouter } from './routes/campagnesPesee.routes.js';
import { constatsAssimilesRouter } from './routes/constatsAssimiles.routes.js';
import { tableauAssimilesRouter } from './routes/tableauAssimiles.routes.js';
import { formulairesTerrainRouter } from './routes/formulairesTerrain.routes.js';
import { lecteurCollecte, lecteurMorceaux, LIMITES_TERRAIN, terrainRouter } from './routes/terrain.routes.js';
import { relevesTerrainRouter } from './routes/relevesTerrain.routes.js';
// La couche WaPla : app.ts monte ses routes, et c'est tout ce que SIIPI en connaît.
import { waplaRouter } from './wapla/routes.js';
import { courrielRouter } from './routes/courriel.routes.js';
import { supervisionRouter } from './routes/supervision.routes.js';
import { gpsRouter } from './routes/gps.routes.js';
import { genererDocumentOpenApi } from './openapi/document.js';


/** Emplacement des fichiers de Swagger UI installés avec les dépendances. */
function swaggerUiPath(): string {
  const require = createRequire(import.meta.url);
  return path.dirname(require.resolve('swagger-ui-dist/package.json'));
}

// Page de documentation, servie localement (aucun appel à un CDN, aucune
// ressource externe : elle reste consultable sur un réseau fermé).
//
// Le script d'initialisation est servi comme un fichier à part plutôt
// qu'écrit dans la page : la politique de sécurité de contenu appliquée par
// helmet interdit les scripts en ligne, et la relâcher pour la documentation
// l'aurait relâchée pour toute l'application.
const PAGE_DOCUMENTATION = `<!doctype html>
<html lang="fr">
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>API SIIPI &mdash; documentation</title>
    <link rel="stylesheet" href="/docs/assets/swagger-ui.css" />
    <style>body { margin: 0; } .topbar { display: none; }</style>
  </head>
  <body>
    <div id="swagger"></div>
    <script src="/docs/assets/swagger-ui-bundle.js"></script>
    <script src="/docs/init.js"></script>
  </body>
</html>`;

const SCRIPT_DOCUMENTATION = `window.ui = SwaggerUIBundle({
  url: '/openapi.json',
  dom_id: '#swagger',
  deepLinking: true,
  persistAuthorization: true,
  docExpansion: 'list',
  defaultModelsExpandDepth: 0,
  tryItOutEnabled: true,
});`;

export const app = express();
// Avant tout le reste : la limite des tentatives de connexion et le journal des
// requêtes lisent l'adresse de l'appelant, qui n'est la bonne derrière Caddy que
// si l'on fait confiance à CE proxy-là (config.trustProxy, lot P4).
app.set('trust proxy', config.trustProxy);

// helmet applique une politique de sécurité de contenu stricte. La page de
// documentation charge ses propres scripts depuis /docs/assets : on l'autorise
// explicitement, sans relâcher la politique pour le reste de l'API.
app.use(
  helmet({
    contentSecurityPolicy: {
      directives: {
        ...helmet.contentSecurityPolicy.getDefaultDirectives(),
        'script-src': ["'self'"],
        'img-src': ["'self'", 'data:'],
      },
    },
  })
);
app.use(cors({ origin: config.corsOrigin, credentials: true }));
// Le journal des requêtes AVANT les lecteurs de corps (JC-006) : placé après,
// il ne voyait jamais une requête dont le corps était illisible ou trop gros —
// l'erreur partait avant lui, et l'exploitant ne lisait que le « 500 » de
// l'ancien gestionnaire d'erreurs, sans la requête qui l'avait causé.
app.use(morgan(config.isProduction ? 'combined' : 'dev'));
// 70 Mo sur /fichiers, et seulement là : un rapport ou une étude (usage
// rapport_etude) va jusqu'à 50 Mo une fois DÉCODÉ, et l'encodage base64
// l'alourdit d'un tiers — 50 Mo deviennent 67 Mo sur le fil. Élargir la
// limite GÉNÉRALE à cette taille aurait laissé n'importe quelle route
// accepter un corps de 70 Mo ; la limiter à ce seul chemin garde le reste de
// l'API à son plafond habituel. Express saute un corps déjà lu par un
// analyseur précédent — celui-ci fait donc écran avant le suivant, sans le
// dédoubler.
// Le webhook GPS (lot 17.4a) lit son corps BRUT, avant les lecteurs JSON : la
// signature porte sur les octets reçus, et un corps déjà converti en objet ne se
// re-signe pas à l'identique. 1 Mo : quelques milliers de positions.
app.use('/gps/webhook', express.raw({ type: () => true, limit: '1mb' }));
app.use('/fichiers', express.json({ limit: '70mb' }));
// Les médias de terrain (jalon F, F2.3) arrivent par morceaux bruts d'au plus
// 1 Mo (cadrage F0 § 6), avec leur Content-Range : ni base64 ni JSON, et un
// morceau perdu se renvoie seul. La déclaration (POST /terrain/medias) reste en JSON.
app.use(
  '/terrain/medias',
  lecteurMorceaux(express.raw({ type: 'application/octet-stream', limit: 1024 * 1024 }) as never)
);
// Une collecte entière (F2.3) : sa trace dépasse vite les 12 Mo du lecteur
// général (200 000 points au plus). Plafond dédié, à ce seul chemin, publié
// dans /terrain/contexte (limites.corps_collecte_octets).
app.use(
  '/terrain/collectes',
  lecteurCollecte(express.json({ limit: LIMITES_TERRAIN.corps_collecte_octets }) as never)
);
// 12 Mo pour tout le reste : le plafond d'un fichier ordinaire est de 8 Mo
// une fois DÉCODÉ, et l'encodage base64 l'alourdit d'un tiers — 8 Mo
// deviennent 10,7 Mo sur le fil. Une limite calée sur les 8 Mo aurait refusé,
// sans explication utilisable, toute photo un peu grande : Express répond 413
// avant que la route n'ait pu dire laquelle des deux tailles pose problème.
app.use(express.json({ limit: '12mb' }));

// Identifie l'appelant et installe le contexte lu par les politiques de
// cloisonnement de la base (RLS). Doit précéder toutes les routes.
app.use(attachRequestContext);

// Anti-bruteforce sur les routes d'authentification/inscription (au-delà : back-off nécessaire)
// Ne limiter QUE les points d'entrée qui tentent de deviner un mot de passe.
// Attention : ce limiteur compte par adresse IP. Une commune entière derrière
// une seule sortie internet partage la même IP — l'appliquer à tout /auth
// verrouillait aussi GET /auth/me, que le front-end appelle à chaque
// chargement de page, et bloquait donc tout le service municipal au bout de
// 20 ouvertures de page.
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: config.authRateLimitMax,
  standardHeaders: true,
  legacyHeaders: false,
});
app.use('/auth/login', authLimiter);
app.use('/citizens/register', authLimiter);

app.get('/health', async (_req, res) => {
  try {
    const etat = await etatDeLaBase();
    res.status(etat.status === 'ok' ? 200 : 503).json(etat);
  } catch {
    res.status(503).json({
      status: 'degraded',
      database: 'unreachable',
      message: 'Base de données injoignable : vérifiez que le conteneur « db » tourne (docker compose ps).',
    });
  }
});

// La nature de l'instance (D-FNCT-5), sans authentification : l'écran de
// connexion doit déjà porter le bandeau d'une base de formation — c'est là
// qu'on se trompe de serveur.
app.get('/instance', async (_req, res) => {
  const nature = await natureInstance().catch(() => natureDemandee());
  res.json({ nature, bandeauFormation: nature === 'formation' });
});

/**
 * Table de montage des routeurs métier.
 *
 * Elle est exportée pour que l'outil de vérification du contrat d'API
 * (npm run verifier:contrat) puisse énumérer les routes réellement servies et
 * les confronter à celles déclarées dans la documentation OpenAPI. Sans cette
 * table, la documentation pourrait se périmer sans que rien ne le signale.
 */
export const ROUTEURS: Array<[string, Router]> = [
  ['/auth', authRouter],
  ['/communes', communesRouter],
  ['/communes', logosCommunesRouter],
  ['/communes', accueilRouter],
  ['/bibliotheque', bibliothequeRouter],
  ['/trucks', trucksRouter],
  ['/containers', containersRouter],
  ['/tickets', ticketsRouter],
  ['/weighbridge', weighbridgeRouter],
  ['/citizens', citizensRouter],
  ['/barbechas', barbechasRouter],
  ['/kpi', kpiRouter],
  ['/zones', zonesRouter],
  ['/observatoire', observatoireRouter],
  ['/comptes', comptesRouter],
  ['/personnel', personnelRouter],
  ['/communication', communicationRouter],
  ['/pesees', peseesRouter],
  // Monté AVANT citoyenRouter, volontairement : si celui-ci sert un jour un
  // « /:quelquechose » à sa racine, il capturerait « /citoyen/publications ».
  // L'ordre de cette table est l'ordre d'essai d'Express ; ce qui n'est pas
  // reconnu ici retombe naturellement sur le routeur suivant.
  ['/citoyen', publicationsCitoyenRouter],
  ['/circuits', circuitsRouter],
  // Monté sur le même préfixe : les chemins /circuits/:id/points et
  // /circuits/:id/import-kml sont plus profonds que /circuits/:id et ne les
  // masquent pas.
  ['/circuits', pointsRouter],
  ['/passages', passagesRouter],
  ['/citoyen', citoyenRouter],
  ['/enlevements', enlevementsRouter],
  ['/fichiers', fichiersRouter],
  ['/rapports-etudes', rapportsEtudesRouter],
  ['/contacts', contactsRouter],
  ['/maintenance', maintenanceRouter],
  // Champs libres, étiquettes et actions planifiées (Jalon 6). La liste et
  // l'export des points restent sous /circuits/points.
  ['/points', attributsPointsRouter],
  // Propositions de découpage, validation FNCT et versions (Jalon 7, C2.5/C2.6).
  ['/decoupage', decoupageRouter],
  // Tableau de bord des indicateurs (5 axes) et préparation DMA (Jalon 8 ;
  // refonte, lot 1 : déclarations de la commune).
  // Même préfixe que les routes KPI d'origine : chemins distincts.
  ['/kpi', kpi5AxesRouter],
  // Les données de référence : PCGD, caractérisation des déchets (refonte, lot 2a).
  ['/references', referencesRouter],
  // Les registres qui automatisent les sources des KPI (lot « sources KPI »).
  ['/poi', poiRouter],
  ['/registres', registresRouter],
  ['/points-suggeres', pointsSuggeresRouter],
  // Monté sur le préfixe citoyen : la proposition et son suivi appartiennent
  // à l'espace du citoyen, l'instruction à celui de la commune. Deux publics,
  // deux chemins — ils ne voient pas les mêmes lignes.
  ['/citoyen', pointsSuggeresCitoyenRouter],
  // Le jumeau numérique (lot S1) : le mode démo de l'observatoire.
  ['/demo', demoRouter],
  // Les documents à numérotation scellée (lot 16.2).
  ['/documents', documentsRouter],
  // Carnet de bord, bons de carburant, quota, L/100 km (lot 16.3).
  ['/exploitation', exploitationRouter],
  // Le dossier de déclassement (lot 16.4).
  ['/declassement', declassementRouter],
  // Les paramètres nationaux historisés (lot 17.3).
  ['/parametres-nationaux', parametresNationauxRouter],
  // Le rejeu du coût complet d'un bureau d'études (lot 17.5).
  ['/cout-complet', coutCompletRouter],
  // Le registre des acteurs informels, derrière le cadre national (lot 18.1).
  ['/acteurs-informels', acteursInformelsRouter],
  ['/regles-informel', reglesInformelRouter],
  ['/cartes-precollecteur', cartesPrecollecteurRouter],
  ['/periode-transitoire', periodeTransitoireRouter],
  ['/listes-assimiles', listesAssimilesRouter],
  ['/grilles-tarifaires', grillesTarifairesRouter],
  // L'import (lot G2b) avant les établissements : ses chemins littéraux passent avant /:id.
  ['/etablissements', importEtablissementsRouter],
  ['/etablissements', etablissementsRouter],
  // Les conventions de propreté (lot G4a).
  ['/conventions', conventionsRouter],
  // Les dessertes et les levées des établissements (lot G5a).
  ['/dessertes', dessertesRouter],
  ['/levees', leveesRouter],
  // Les campagnes de pesée et les densités des assimilés (lot G5b).
  ['/campagnes-pesee', campagnesPeseeRouter],
  ['/densites-assimiles', densitesAssimilesRouter],
  // Les manquements des établissements (lot G7a).
  ['/constats-assimiles', constatsAssimilesRouter],
  // Le tableau de bord des assimilés, en lecture (lot G7b).
  ['/assimiles', tableauAssimilesRouter],
  // La couche WaPla, à part : elle lit SIIPI, SIIPI ne la lit jamais (SPEC_wapla § 2).
  ['/wapla', waplaRouter],
  // Le serveur de courriel : son état et un essai, pour la FNCT (v0.15.47).
  ['/courriel', courrielRouter],
  ['/supervision', supervisionRouter],
  ['/gps', gpsRouter],
  // Le moteur volumétrique : la matrice des densités, le tonnage estimé (lot 17.2).
  ['/volumetrie', volumetrieRouter],
  // Le coût de collecte, par circuit et par engin (lot C).
  ['/cout-collecte', coutCollecteRouter],
  // Les formulaires de terrain (jalon F, F1) : téléversement, contrôle, versions, affectation.
  ['/formulaires-terrain', formulairesTerrainRouter],
  // L'API terrain (jalon F, F2) : l'application de collecte, pour le seul rôle agent_terrain.
  ['/terrain', terrainRouter],
  // La validation des relevés de terrain par la commune (jalon F, F6).
  ['/releves-terrain', relevesTerrainRouter],
];

for (const [prefixe, routeur] of ROUTEURS) {
  app.use(prefixe, routeur);
}

/** Routes servies directement par l'application, hors routeurs métier. */
export const ROUTES_DIRECTES = ['GET /health', 'GET /instance', 'GET /openapi.json', 'GET /docs', 'GET /docs/init.js'];

// --- Contrat d'API (TDR §4.2) ----------------------------------------------
// Servi par la plateforme elle-même, sans dépendance à un service externe :
// la documentation reste consultable sur un réseau fermé ou un datacenter
// national sans accès internet.
const documentOpenApi = genererDocumentOpenApi();

app.get('/openapi.json', (_req, res) => {
  res.json(documentOpenApi);
});

app.get('/docs', (_req, res) => {
  res.type('html').send(PAGE_DOCUMENTATION);
});
app.get('/docs/init.js', (_req, res) => {
  res.type('application/javascript').send(SCRIPT_DOCUMENTATION);
});
app.use('/docs/assets', express.static(swaggerUiPath(), { maxAge: '1d', index: false }));

app.use(notFoundHandler);
app.use(errorHandler);

