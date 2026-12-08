// L'API terrain (jalon F, F2 ; migration 111). Le contrat que suit l'application
// mobile : docs/specs_metier/jalon_f/API_TERRAIN.md.
//
//   GET  /terrain/contexte                      la commune de l'agent (colonnes commune:… des fichiers externes), les plafonds
//   GET  /terrain/formulaires                   les versions publiées en service dans sa commune
//   GET  /terrain/formulaires/versions/{id}     la définition d'une version en service (format siipi-formulaire/1)
//   POST /terrain/formulaires/import            un XLSForm (.xlsx, .xls) importé depuis l'application : contrôle de F1, en service aussitôt dans la commune
//   GET  /terrain/listes                        les listes servies et leur version
//   GET  /terrain/listes/{nom}                  une liste (siipi_engins, siipi_circuits, siipi_points) ; siipi_personnel : non servie
//   POST /terrain/collectes                     une collecte entière, en une transaction ; rejouée : « déjà reçue »
//   GET  /terrain/collectes/{id}/etat           l'accusé de réception : la collecte et tous ses médias, empreintes vérifiées
//   POST /terrain/medias                        déclarer un média de la collecte (idempotent) : où reprendre
//   PUT  /terrain/medias/{id}/contenu           un morceau d'au plus 1 Mo (Content-Range), à partir de octets_recus
//
// LES LITTÉRAUX AVANT « /:id » (CLAUDE.md § 5).
//
// QUI. Le seul rôle agent_terrain, relu en base à chaque requête (app.terrain_commune :
// actif, non retiré, toujours agent de terrain) : un téléphone perdu cesse d'agir dès
// que le directeur désactive le compte. L'agent ne lit aucune table de SIIPI : ce qui
// descend passe par les fonctions app.terrain_*, pour sa seule commune.
//
// LA TRACE ET LA PERSONNE (DECISIONS_2026-11-12.md § 3, points ouverts 1 et 2, non
// tranchés). Aucun champ d'une collecte ne désigne une personne (schémas stricts : une
// clé inconnue est refusée) ; le déposant est posé par la base, sur la session seule.
// Aucune réponse de cette API ne rend un déposant, ni ne joint un compte à des positions.
//
// LA PLATEFORME CONSTATE. Un horodatage hors des bornes, un engin inconnu de la commune,
// des points hors de Tunisie sont gardés tels quels et dits (avis), jamais corrigés.

import { createHash, randomUUID } from 'node:crypto';
import { mkdir, open, readFile, rm, stat, truncate } from 'node:fs/promises';
import { dirname } from 'node:path';
import { Router, type NextFunction, type Request, type Response } from 'express';
import { z } from 'zod';
import type { PoolClient } from 'pg';
import { query, queryOne, withTransaction } from '../db.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { asyncHandler, ApiError } from '../middleware/errorHandler.js';
import {
  cheminAbsolu,
  cheminRelatif,
  ecrire,
  empreinte,
  nettoyerMediaTerrain,
  reconnaitreMediaTerrain,
  type TypeMediaTerrain,
} from '../services/fichiers.js';
import { CORRESPONDANCES_FICHIERS, enginDecritDe, type Definition, type EnginDecrit, type Noeud } from '../services/xlsform.js';
import { conserverFichierFormulaire, corpsRefusFormulaire, lireFichierFormulaire } from '../services/fichierFormulaire.js';

export const terrainRouter = Router();

// ---------------------------------------------------------------------------
// Les plafonds (cadrage F0 § 6, valeurs de départ, à mesurer en F3 et F4)
// ---------------------------------------------------------------------------
const MO = 1024 * 1024;
export const LIMITES_TERRAIN = {
  morceau_octets: MO,
  photo_octets: 8 * MO,
  son_octets: 8 * MO,
  video_octets: 50 * MO,
  collecte_octets: 200 * MO,
  son_secondes: 120,
  video_secondes: 30,
  note_caracteres: 2000,
  // Le corps JSON d'une collecte (POST /terrain/collectes) : une trace de huit
  // heures à la seconde fait 30 000 points, environ 7 Mo ; 200 000 points (le
  // plafond du schéma), un peu moins de 60 Mo. Le lecteur général de l'API
  // s'arrête à 12 Mo : un lecteur dédié est monté pour ce chemin (app.ts).
  corps_collecte_octets: 64 * MO,
} as const;
const PLAFOND_NATURE: Record<'photo' | 'son' | 'video', number> = {
  photo: LIMITES_TERRAIN.photo_octets,
  son: LIMITES_TERRAIN.son_octets,
  video: LIMITES_TERRAIN.video_octets,
};
const TYPES_NATURE: Record<'photo' | 'son' | 'video', readonly TypeMediaTerrain[]> = {
  photo: ['image/jpeg', 'image/png'],
  son: ['audio/mp4'],
  video: ['video/mp4', 'video/3gpp', 'video/webm'],
};
/**
 * La définition telle que SIIPI la lit et la sert au téléphone. Une version
 * publiée ne se modifie pas, mais ce que SIIPI en lit est l'affaire du serveur :
 * - les colonnes d'un fichier externe se servent d'après la correspondance du
 *   jour, pas d'après celle figée à la publication : sans cela, les versions
 *   publiées avant la migration 118 filtreraient encore les engins sur leur type
 *   SIIPI, et aucune benne tasseuse n'apparaîtrait (la fonction était écrite
 *   depuis cd9c421 sans être appelée) ;
 * - l'engin décrit (décision du 30/11/2026) est repéré sur une définition
 *   publiée avant lui, qui ne porte pas le champ : sans cela, la branche
 *   « Collecte depuis le terrain » d'une version 1 du formulaire de la FNCT,
 *   copiée par une commune avant cette date, resterait sans trajet. Le repérage
 *   ne lit que les nœuds (`enginDecritDe`), la même règle qu'au téléversement.
 */
export function definitionServie(definition: unknown): unknown {
  const d = definition as (Partial<Definition> & { fichiers?: Array<{ fichier: string; colonnes: Record<string, string> }> }) | null;
  if (!d || typeof d !== 'object') return definition;
  const decrit: EnginDecrit | null = 'engin_decrit' in d ? d.engin_decrit ?? null : enginDecritDe(d.questions ?? [], d.troncon ?? null);
  return {
    ...d,
    ...(Array.isArray(d.fichiers)
      ? {
          fichiers: d.fichiers.map((f) => {
            const c = CORRESPONDANCES_FICHIERS[f.fichier.replace(/\.csv$/i, '')];
            return c ? { ...f, colonnes: { ...c.colonnes } } : f;
          }),
        }
      : {}),
    engin_decrit: decrit,
  };
}

export const LISTES_SERVIES = ['siipi_engins', 'siipi_circuits', 'siipi_points'] as const;
const LISTE_RESERVEE = 'siipi_personnel';

// ---------------------------------------------------------------------------
// Les schémas (exportés pour le contrat OpenAPI)
// ---------------------------------------------------------------------------
const OCTET_NUL = 'Un texte ne peut pas contenir de caractère nul (\\u0000).';
const sansOctetNul = (t: string) => !t.includes('\u0000');
// Un instant AVEC son décalage (point ouvert 4, variante C du cadrage § 5.4) :
// « 2026-11-19T08:40:12.123+01:00 », ou « Z ». Sans décalage, l'heure serait
// ambiguë : elle est refusée, jamais devinée.
const RE_INSTANT = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?(Z|[+-](\d{2}):(\d{2}))$/;
const bissextile = (a: number) => (a % 4 === 0 && a % 100 !== 0) || a % 400 === 0;
/**
 * Un instant que PostgreSQL lira tel qu'il est écrit. Date.parse admet le
 * 30 février ou l'an 0 ; la base les refuse (22008), et ce refus était rendu en
 * 500 — que le téléphone lit « réessayer plus tard » : l'envoi bouclait sans
 * fin. Le calendrier est donc contrôlé ici, avant toute écriture.
 */
export function instantLisible(t: string): boolean {
  const m = RE_INSTANT.exec(t);
  if (!m) return false;
  const [annee, mois, jour, heure, minute, seconde] = m.slice(1, 7).map(Number);
  if (annee < 1 || mois < 1 || mois > 12 || heure > 23 || minute > 59 || seconde > 59) return false;
  const joursDuMois = [31, bissextile(annee) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mois - 1];
  if (jour < 1 || jour > joursDuMois) return false;
  if (m[9] !== undefined && (Number(m[9]) > 15 || Number(m[10]) > 59)) return false;
  return !Number.isNaN(Date.parse(t));
}
const instant = z
  .string()
  .regex(RE_INSTANT, 'Instant attendu avec son décalage (2026-11-19T08:40:12.123+01:00).')
  .refine(instantLisible, 'Instant illisible : cette date ou cette heure n’existe pas au calendrier (30 février, mois 13, an 0, décalage au-delà de 15 h…). Vérifiez l’horloge du téléphone.');
const uuid = z.string().uuid();
const nomQuestion = z.string().min(1).max(200).refine(sansOctetNul, OCTET_NUL);
const valeurReponse = z.string().max(20000).refine(sansOctetNul, OCTET_NUL);
const reponses = z.record(nomQuestion, valeurReponse);
const latitude = z.number().min(-90).max(90);
const longitude = z.number().min(-180).max(180);
const reel = z.number().finite();

export const declarationMediaSchema = z
  .object({
    id: uuid,
    collecte_id: uuid,
    question: nomQuestion.nullable(),
    instance_id: uuid.nullish(),
    nature: z.enum(['photo', 'son', 'video']),
    type_mime: z.enum(['image/jpeg', 'image/png', 'audio/mp4', 'video/mp4', 'video/3gpp', 'video/webm']),
    taille: z.number().int().positive().max(LIMITES_TERRAIN.video_octets),
    sha256: z.string().regex(/^[0-9a-f]{64}$/, 'Empreinte SHA-256 attendue, en hexadécimal minuscule.'),
    horodatage: instant,
    libre: z.boolean(),
  })
  .strict();

// Les rangs sont bornés par la taille de ce qu'ils numérotent (les .max des
// tableaux) : au-delà, la base (INTEGER) les refusait en 500.
const PLAFOND_POINTS = 200_000;
const PLAFOND_ELEMENTS = 5000;
const pointTrace = z
  .object({
    rang: z.number().int().min(1).max(PLAFOND_POINTS),
    horodatage: instant,
    latitude,
    longitude,
    altitude: reel.nullish(),
    precision_m: z.number().min(0).nullish(),
    vitesse_kmh: z.number().min(0).nullish(),
    cap: z.number().min(0).max(360).nullish(),
    ecarte: z.boolean(),
    motif_ecart: z.string().max(60).refine(sansOctetNul, OCTET_NUL).nullish(),
  })
  .strict();

const troncon = z
  .object({
    id: uuid,
    rang: z.number().int().min(1).max(PLAFOND_ELEMENTS),
    rang_debut: z.number().int().min(1).max(PLAFOND_POINTS + 1),
    rang_fin: z.number().int().min(1).max(PLAFOND_POINTS).nullish(),
    ouvert_le: instant,
    ferme_le: instant.nullish(),
    reponses: reponses.nullish(),
  })
  .strict();

const pointPose = z
  .object({
    instance_id: uuid,
    troncon_id: uuid.nullish(),
    rang_trace: z.number().int().min(0).max(PLAFOND_POINTS),
    horodatage: instant,
    latitude,
    longitude,
    precision_m: z.number().min(0).nullish(),
  })
  .strict();

const traceSchema = z
  .object({
    question: nomQuestion.nullish(),
    reglage: z
      .object({
        mode: z.enum(['secondes', 'metres']),
        intervalle_s: z.number().int().min(1).max(3600).nullish(),
        distance_m: z.number().int().min(1).max(10000).nullish(),
        seuil_precision_m: z.number().min(0).nullish(),
        origine: z.enum(['formulaire', 'defaut', 'agent']),
      })
      .strict(),
    commencee_le: instant,
    arretee_le: instant.nullish(),
    pauses: z.array(z.object({ debut: instant, fin: instant.nullish() }).strict()).max(2000).default([]),
    batterie: z
      .object({
        debut_pct: z.number().min(0).max(100).nullish(),
        fin_pct: z.number().min(0).max(100).nullish(),
        consommee_pct: z.number().min(0).max(100).nullish(),
        en_charge_vue: z.boolean(),
      })
      .strict(),
    points: z.array(pointTrace).max(PLAFOND_POINTS),
    troncons: z.array(troncon).max(PLAFOND_ELEMENTS).default([]),
    points_poses: z.array(pointPose).max(PLAFOND_ELEMENTS).default([]),
  })
  .strict();

const objetLibre = z
  .object({
    id: uuid,
    nature: z.enum(['note', 'son', 'photo', 'video']),
    horodatage: instant,
    latitude: latitude.nullish(),
    longitude: longitude.nullish(),
    altitude: reel.nullish(),
    precision_m: z.number().min(0).nullish(),
    troncon_id: uuid.nullish(),
    rang_trace: z.number().int().min(0).max(PLAFOND_POINTS).nullish(),
    texte: z.string().max(40_000).refine(sansOctetNul, OCTET_NUL).nullish(),
    type_mime: declarationMediaSchema.shape.type_mime.nullish(),
    taille: z.number().int().positive().max(LIMITES_TERRAIN.video_octets).nullish(),
    sha256: declarationMediaSchema.shape.sha256.nullish(),
    // NUMERIC(7,2) en base ; un son ou une vidéo seulement (contrôlé dans preparer).
    duree_s: z.number().min(0).max(99_999).nullish(),
  })
  .strict();

const instanceRepetition = z.object({ id: uuid, rang: z.number().int().min(1).max(PLAFOND_ELEMENTS), reponses }).strict();

export const collecteSchema = z
  .object({
    format: z.literal('siipi-collecte/1'),
    id: uuid,
    formulaire_version_id: uuid,
    commence_le: instant,
    termine_le: instant,
    reponses,
    repetitions: z.record(nomQuestion, z.array(instanceRepetition).max(PLAFOND_ELEMENTS)).default({}),
    medias: z.array(declarationMediaSchema).max(1000).default([]),
    trace: traceSchema.nullish(),
    objets_libres: z.array(objetLibre).max(2000).optional(),
  })
  .strict();

// L'import d'un formulaire depuis l'application (décision du 30/11/2026, partie 2) : le
// nom du fichier, tel que le sélecteur du téléphone le donne, et son contenu. Ni code ni
// titre de rechange : ils viennent du fichier (settings, sinon son nom), comme au portail.
export const importFormulaireTerrainSchema = z
  .object({
    nomFichier: z.string().trim().min(1).max(255).refine(sansOctetNul, OCTET_NUL),
    contenu: z
      .string()
      .min(1, 'Le fichier est vide.')
      .max(11_200_000, 'Fichier trop volumineux (8 Mo au plus).')
      .regex(/^[A-Za-z0-9+/=\s]+$/, 'Contenu attendu en base64.'),
  })
  .strict();

type Collecte = z.infer<typeof collecteSchema>;
type Declaration = z.infer<typeof declarationMediaSchema>;

// ---------------------------------------------------------------------------
// L'agent, relu en base à chaque requête (F2.1)
// ---------------------------------------------------------------------------
async function agentActif(_req: Request, res: Response, next: NextFunction) {
  try {
    const l = await queryOne<{ commune: string | null }>('SELECT app.terrain_commune() AS commune');
    if (!l?.commune) {
      res.status(401).json({
        error: 'Compte de terrain désactivé, retiré ou changé de rôle : reconnectez-vous ; si le refus persiste, voyez le directeur de votre commune.',
      });
      return;
    }
    res.locals.commune = l.commune;
    next();
  } catch (e) {
    next(e);
  }
}
terrainRouter.use(requireAuth, requireRole('agent_terrain'), agentActif);

const communeDe = (res: Response) => res.locals.commune as string;
const idDe = (req: Request, message: string) => {
  const r = uuid.safeParse(req.params.id);
  if (!r.success) throw new ApiError(404, message);
  return r.data;
};

// ---------------------------------------------------------------------------
// Ce qui descend (F2.2)
// ---------------------------------------------------------------------------
terrainRouter.get(
  '/contexte',
  asyncHandler(async (_req, res) => {
    const c = await queryOne<{ id: string; code_municipalite: number | null; nom: string; nom_ar: string | null }>(
      'SELECT id, code_municipalite, nom, nom_ar FROM app.terrain_contexte()'
    );
    if (!c) throw new ApiError(401, 'Compte de terrain sans commune : voyez le directeur de votre commune.');
    res.json({ commune: c, listes_servies: LISTES_SERVIES, limites: LIMITES_TERRAIN });
  })
);

terrainRouter.get(
  '/formulaires',
  asyncHandler(async (_req, res) => {
    const lignes = await query<{ version_id: string; formulaire_id: string; code: string; numero: number; titre_fr: string; titre_ar: string | null }>(
      'SELECT version_id, formulaire_id, code, numero, titre_fr, titre_ar FROM app.terrain_formulaires() ORDER BY titre_fr, code'
    );
    res.json({
      formulaires: lignes.map((l) => ({
        version_id: l.version_id,
        formulaire_id: l.formulaire_id,
        code: l.code,
        numero: l.numero,
        titre: { fr: l.titre_fr, ar: l.titre_ar },
      })),
    });
  })
);

terrainRouter.get(
  '/formulaires/versions/:id',
  asyncHandler(async (req, res) => {
    const id = idDe(req, 'Formulaire introuvable pour votre commune.');
    const l = await queryOne<{ definition: unknown }>('SELECT app.terrain_definition($1) AS definition', [id]);
    if (!l?.definition) {
      throw new ApiError(404, 'Formulaire introuvable pour votre commune : il n’est pas (ou plus) en service. Synchronisez la liste des formulaires.');
    }
    res.json({ version_id: id, definition: definitionServie(l.definition) });
  })
);

// ---------------------------------------------------------------------------
// Un formulaire importé depuis l'application (décision du 30/11/2026, partie 2)
// ---------------------------------------------------------------------------
// LE MÊME CONTRÔLE QUE LE PORTAIL : le fichier (.xlsx ou .xls, reconnu dans ses
// octets) passe lireXlsForm ; un refus rend chaque erreur avec sa feuille et sa
// ligne, et RIEN n'est gardé — ni ligne, ni fichier. Accepté, il devient un
// formulaire COMMUNAL de la commune de l'agent, publié aussitôt
// (app.terrain_importer_formulaire, migrations 120 et 121) : le directeur le voit, marqué
// « importé depuis l'application », et peut le retirer. Ce qui désigne une personne
// est neutralisé par F1, comme au portail ; siipi_personnel n'est jamais servie.
//
// LE DÉPOSANT n'est porté que par la base (terrain_imports_formulaires), jamais par la
// version ni par sa publication, et aucune réponse ne le rend.
const IMPORT_TRADUCTIONS: Record<string, number> = { 'IMPORT_REFUSE: ': 409, 'TERRAIN_REFUSE: ': 401 };

terrainRouter.post(
  '/formulaires/import',
  asyncHandler(async (req, res) => {
    const d = importFormulaireTerrainSchema.parse(req.body);
    const f = lireFichierFormulaire(d.contenu, { nomFichier: d.nomFichier });
    if (!f.resultat.valide || !f.resultat.definition) {
      res.status(422).json(corpsRefusFormulaire(f.resultat));
      return;
    }
    const def = f.resultat.definition;
    type Inscrit = {
      formulaire_id: string; version_id: string; numero: number; publie_le: string; deja_en_service: boolean;
      code: string; titre_fr: string; titre_ar: string | null;
    };
    let r: Inscrit;
    try {
      r = await withTransaction(async (client) => {
        const l = (await client.query<Inscrit>(
          `SELECT formulaire_id, version_id, numero, publie_le, deja_en_service, code, titre_fr, titre_ar
             FROM app.terrain_importer_formulaire($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
          [def.formulaire.id, def.formulaire.titre.fr ?? def.formulaire.id, def.formulaire.titre.ar, JSON.stringify(def),
           JSON.stringify(f.resultat.avis), def.formulaire.version, d.nomFichier, f.chemin, f.sha256, f.octets.length]
        )).rows[0];
        // Le fichier s'écrit en dernier, dans la transaction : un refus de la base ne
        // laisse aucun fichier sans ligne. Déjà en service : il est déjà sur le volume.
        if (!l.deja_en_service) await conserverFichierFormulaire(f);
        return l;
      });
    } catch (e) {
      if (e instanceof ApiError) throw e;
      const m = (e as { message?: string }).message ?? '';
      for (const [prefixe, statut] of Object.entries(IMPORT_TRADUCTIONS)) {
        if (m.startsWith(prefixe)) throw new ApiError(statut, m.slice(prefixe.length).replace(/^./, (c) => c.toUpperCase()));
      }
      if ((e as { code?: string }).code === '23505') {
        throw new ApiError(409, 'Un formulaire de ce code vient d’être importé dans votre commune : synchronisez les formulaires, puis importez de nouveau si besoin.');
      }
      throw e;
    }
    res.status(r.deja_en_service ? 200 : 201).json({
      deja_en_service: r.deja_en_service,
      formulaire: {
        formulaire_id: r.formulaire_id,
        version_id: r.version_id,
        // Le formulaire trouvé ou inscrit, tel que la base le nomme : le même
        // fichier déjà en service peut l'être sous un autre code (un fichier
        // renommé, sans form_id), et c'est sous celui-là que l'agent le trouvera.
        code: r.code,
        numero: r.numero,
        titre: { fr: r.titre_fr, ar: r.titre_ar },
      },
      format: f.format,
      avis: f.resultat.avis,
      resume: f.resultat.resume,
    });
  })
);

async function lireListe(nom: string) {
  try {
    return await queryOne<{ version: string; lignes: Array<Record<string, string | null>> }>(
      'SELECT version, lignes FROM app.terrain_liste($1)', [nom]
    );
  } catch (e) {
    const m = (e as { message?: string }).message ?? '';
    if (m.startsWith('LISTE_NON_SERVIE: ')) throw new ApiError(403, m.slice('LISTE_NON_SERVIE: '.length).replace(/^./, (c) => c.toUpperCase()));
    throw e;
  }
}

terrainRouter.get(
  '/listes',
  asyncHandler(async (_req, res) => {
    const listes = [];
    for (const nom of LISTES_SERVIES) {
      const l = await lireListe(nom);
      if (l) listes.push({ nom, version: l.version, lignes: l.lignes.length });
    }
    res.json({ listes });
  })
);

terrainRouter.get(
  '/listes/:nom',
  asyncHandler(async (req, res) => {
    const nom = req.params.nom;
    if (nom !== LISTE_RESERVEE && !(LISTES_SERVIES as readonly string[]).includes(nom)) {
      throw new ApiError(404, `Liste inconnue. Listes servies : ${LISTES_SERVIES.join(', ')}.`);
    }
    const l = await lireListe(nom);
    if (!l) throw new ApiError(404, `Liste inconnue. Listes servies : ${LISTES_SERVIES.join(', ')}.`);
    // La version est aussi l'ETag : un téléphone qui l'envoie (If-None-Match)
    // reçoit 304 sans la liste quand rien n'a changé.
    res.setHeader('ETag', `"${l.version}"`);
    res.setHeader('Cache-Control', 'private, no-cache');
    res.json({ nom, version: l.version, lignes: l.lignes });
  })
);

// ---------------------------------------------------------------------------
// La collecte (F2.3, F2.4, F2.5)
// ---------------------------------------------------------------------------

/** Ce que la définition dit de chaque élément, à plat. */
type Element = { noeud: Noeud; repetition: string | null; dansTroncon: boolean };
function aPlat(def: Definition): Map<string, Element> {
  const m = new Map<string, Element>();
  const visiter = (noeuds: Noeud[], repetition: string | null, dansTroncon: boolean) => {
    for (const n of noeuds) {
      m.set(n.nom, { noeud: n, repetition, dansTroncon });
      if (n.enfants) {
        visiter(n.enfants, n.type === 'repetition' ? n.nom : repetition, dansTroncon || (def.troncon !== null && n.nom === def.troncon));
      }
    }
  };
  visiter(def.questions ?? [], null, false);
  return m;
}

const SANS_VALEUR = new Set(['groupe', 'repetition', 'note']);
const NATURE_LISTE: Record<string, 'engin' | 'circuit' | 'point'> = {
  siipi_engins: 'engin',
  siipi_circuits: 'circuit',
  siipi_points: 'point',
};
const AUTRE = 'autre';
const SUFFIXE_AUTRE = '@autre';

class Refus extends Error {}
const refuser = (message: string): never => {
  throw new Refus(message);
};

/** Contrôle des réponses d'un porteur (racine, tronçon, instance) contre la définition. */
function controlerReponses(
  valeurs: Record<string, string>,
  elements: Map<string, Element>,
  ou: { repetition: string | null; troncon: boolean },
  lieu: string
) {
  for (const [cle, valeur] of Object.entries(valeurs)) {
    const autre = cle.endsWith(SUFFIXE_AUTRE);
    const nom = autre ? cle.slice(0, -SUFFIXE_AUTRE.length) : cle;
    const e = elements.get(nom);
    if (!e) refuser(`${lieu} : la réponse « ${cle} » ne désigne aucune question de la version. Une collecte se termine avec la version sous laquelle elle a commencé.`);
    const { noeud } = e!;
    if (noeud.neutralise) {
      refuser(`${lieu} : « ${nom} » est un élément neutralisé (${noeud.neutralise.point_ouvert}, non tranché) : il n’est jamais collecté ni envoyé. Retirez cette réponse.`);
    }
    if (SANS_VALEUR.has(noeud.type)) refuser(`${lieu} : « ${nom} » est un ${noeud.type === 'note' ? 'texte affiché' : noeud.type}, sans réponse.`);
    if (e!.repetition !== ou.repetition || e!.dansTroncon !== ou.troncon) {
      refuser(`${lieu} : la question « ${nom} » n’appartient pas à cet endroit du formulaire (${e!.repetition ? `répétition ${e!.repetition}` : e!.dansTroncon ? 'groupe du tronçon' : 'racine'}).`);
    }
    if (autre) {
      if (noeud.type !== 'select_one_from_file') refuser(`${lieu} : « ${cle} » : la précision « autre » ne suit qu’un choix dans une liste servie par SIIPI.`);
      if (valeurs[nom] !== AUTRE) refuser(`${lieu} : « ${cle} » précise un choix « autre » que la réponse « ${nom} » n’a pas.`);
      if (!valeur.trim() || valeur.length > 2000) refuser(`${lieu} : « ${cle} » : écrivez ce qui a été vu (2 000 caractères au plus).`);
    }
  }
}

/** Les chiffres arabes orientaux (٠ à ٩) ramenés aux chiffres latins, comme le téléphone. */
const chiffresLatins = (t: string) => t.replace(/[٠-٩]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0x0660 + 0x30));
const CHIFFRES_MATRICULE = /^[0-9]{1,12}$/;

/**
 * L'engin décrit par les réponses de la racine (décision du 30/11/2026) : la même
 * règle que le téléphone (`controleur_collecte.dart`) — un type choisi, « Autre »
 * compris, et les chiffres du matricule. `manque` dit ce qui manque à une
 * description commencée ; null si elle est complète ou si rien n'est décrit.
 */
function descriptionDe(reponses: Record<string, string>, d: EnginDecrit) {
  const type = (reponses[d.type] ?? '').trim();
  const brut = (reponses[d.matricule] ?? '').trim();
  const matricule = chiffresLatins(brut);
  let manque: string | null = null;
  if (type && !matricule) manque = `le type d’engin est choisi (« ${d.type} »), mais les chiffres du matricule (« ${d.matricule} ») manquent : saisissez-les`;
  else if (!type && matricule) manque = `les chiffres du matricule sont saisis (« ${d.matricule} »), mais le type d’engin (« ${d.type} ») manque : choisissez-le (« Autre » convient)`;
  else if (type && !CHIFFRES_MATRICULE.test(matricule)) manque = `le matricule « ${brut.slice(0, 40)} » (« ${d.matricule} ») ne s’écrit pas en chiffres seulement (1 à 12, sans le code) : corrigez-le`;
  return { type, matricule, complete: Boolean(type) && CHIFFRES_MATRICULE.test(matricule), manque };
}

/** Les caractères affichés (graphèmes), l'unité du compteur du téléphone. */
const graphemes = (t: string) => [...new Intl.Segmenter('fr', { granularity: 'grapheme' }).segment(t)].length;

/** « lat lng alt précision » (geopoint ODK) ; null si illisible. */
function lireGeopoint(v: string | undefined): { lat: number; lng: number; alt: number | null; precision: number | null } | null {
  if (!v) return null;
  const p = v.trim().split(/\s+/).map(Number);
  if (p.length < 2 || !p.slice(0, 2).every(Number.isFinite)) return null;
  const [lat, lng] = p;
  if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  return { lat, lng, alt: Number.isFinite(p[2]) ? p[2] : null, precision: Number.isFinite(p[3]) && p[3] >= 0 ? p[3] : null };
}

const EN_TUNISIE = (lat: number, lng: number) => lat >= 30 && lat <= 37.6 && lng >= 7.4 && lng <= 11.7;

type Lignes = Array<Record<string, unknown>>;
type Preparation = {
  session: Record<string, unknown>;
  troncons: Lignes;
  points: Lignes;
  releves: Lignes;
  reponses: Lignes;
  medias: Lignes;
  proposes: Lignes;
  avis: string[];
};

/** Tout le contrôle, avant la moindre écriture : une collecte entre entière ou pas du tout. */
async function preparer(c: Collecte, def: Definition, versionRetiree: boolean, formulaireId: string, empreinteEnvoi: string): Promise<Preparation> {
  const elements = aPlat(def);
  const avis: string[] = [];
  const recuLe = Date.now();

  // L'heure : gardée telle que le téléphone l'envoie, signalée si elle est hors des bornes.
  for (const [nom, t] of [['commence_le', c.commence_le], ['termine_le', c.termine_le]] as const) {
    const ms = Date.parse(t);
    if (ms < Date.UTC(2020, 0, 1)) avis.push(`${nom} (${t}) est antérieur à 2020 : l’horloge du téléphone est à vérifier. Gardé tel quel.`);
    if (ms > recuLe + 10 * 60 * 1000) avis.push(`${nom} (${t}) est postérieur de plus de 10 minutes à la réception : l’horloge du téléphone est à vérifier. Gardé tel quel.`);
  }
  if (Date.parse(c.termine_le) < Date.parse(c.commence_le)) avis.push('termine_le est antérieur à commence_le : l’horloge du téléphone a changé pendant la collecte. Gardé tel quel.');
  if (versionRetiree) avis.push('La version du formulaire a été retirée depuis : la collecte, commencée sous elle, est acceptée et marquée.');

  // Les réponses de la racine et des répétitions.
  controlerReponses(c.reponses, elements, { repetition: null, troncon: false }, 'Réponses');
  const instances = new Map<string, { repetition: string; rang: number; reponses: Record<string, string> }>();
  for (const [rep, liste] of Object.entries(c.repetitions)) {
    const e = elements.get(rep);
    if (!e || e.noeud.type !== 'repetition') refuser(`Répétitions : « ${rep} » n’est pas un groupe répété de la version.`);
    if (e!.noeud.neutralise) refuser(`Répétitions : « ${rep} » est neutralisé (${e!.noeud.neutralise!.point_ouvert}, non tranché) : il n’est jamais envoyé.`);
    const rangs = new Set<number>();
    for (const inst of liste) {
      if (instances.has(inst.id)) refuser(`Répétitions : l’instance ${inst.id} est envoyée deux fois.`);
      if (rangs.has(inst.rang)) refuser(`Répétitions : deux instances de « ${rep} » ont le rang ${inst.rang}.`);
      rangs.add(inst.rang);
      controlerReponses(inst.reponses, elements, { repetition: rep, troncon: false }, `Répétition ${rep}, instance ${inst.rang}`);
      instances.set(inst.id, { repetition: rep, rang: inst.rang, reponses: inst.reponses });
    }
  }

  // L'engin et le circuit de la session : la première question de la racine qui
  // choisit dans la liste servie (variante B du cadrage § 1.4 : la trace leur appartient).
  const designe = async (liste: 'siipi_engins' | 'siipi_circuits'): Promise<{ id: string | null; propose: boolean }> => {
    for (const { noeud, repetition, dansTroncon } of elements.values()) {
      if (noeud.type !== 'select_one_from_file' || noeud.liste_siipi !== liste || noeud.neutralise || repetition || dansTroncon) continue;
      const v = c.reponses[noeud.nom];
      if (!v) continue;
      if (v === AUTRE) return { id: null, propose: Boolean(c.reponses[noeud.nom + SUFFIXE_AUTRE]) };
      const nature = liste === 'siipi_engins' ? 'engin' : 'circuit';
      const connu = await queryOne<{ ok: boolean }>('SELECT app.terrain_reference_connue($1, $2) AS ok', [nature, v]);
      if (connu?.ok) return { id: v, propose: false };
      // Désigné, mais inconnu de la commune (retiré du registre ou transféré
      // depuis la synchronisation du téléphone) : l'agent a bien désigné un
      // engin. La collecte n'est pas refusée pour un motif de registre (cadrage
      // § 6) : l'identifiant est gardé comme élément proposé, que la commune
      // rapprochera ou rejettera (F6), et c'est dit.
      inconnus.push({ nature, liste_siipi: liste, question: noeud.nom, instance_id: null, valeur: v });
      avis.push(`${nature === 'engin' ? 'L’engin' : 'Le circuit'} « ${v} » (question ${noeud.nom}) n’est pas de la commune (retiré du registre ou transféré depuis la synchronisation ?) : la réponse est gardée et proposée à la commune, la collecte n’y est pas rattachée.`);
      return { id: null, propose: true };
    }
    return { id: null, propose: false };
  };
  const inconnus: Lignes = [];
  const proposesDecrits: Lignes = [];
  const engin = await designe('siipi_engins');
  const circuit = await designe('siipi_circuits');

  // L'engin DÉCRIT (décision du 30/11/2026) : sans engin choisi dans une liste,
  // le type et les chiffres du matricule le décrivent. Il est PROPOSÉ, jamais
  // désigné d'office : un élément proposé de nature engin, que la commune
  // rattache à un engin de son registre (F6). Ce qui manque n'est dit que si la
  // collecte porte une trace, la seule qui exige un engin.
  const decrit = def.engin_decrit ?? null;
  const description = decrit ? descriptionDe(c.reponses, decrit) : null;
  if (!engin.id && !engin.propose && decrit && description?.complete) {
    engin.propose = true;
    proposesDecrits.push({
      nature: 'engin', liste_siipi: 'siipi_engins', question: decrit.matricule, instance_id: null,
      valeur: `${description.type} · ${description.matricule}`,
      engin_type_decrit: description.type, engin_matricule_decrit: description.matricule,
    });
    avis.push(`L’engin est décrit (type « ${description.type} », matricule ${description.matricule}), pas choisi dans une liste : il est proposé à la commune, qui le rattache à un engin de son registre ; la collecte n’y est pas rattachée d’office.`);
  }
  // Le voyage : la réponse de la question « voyage » de la racine, seule
  // convention de nommage de la définition (API_TERRAIN.md § 2.5). Présente
  // mais illisible, elle est gardée telle quelle et signalée.
  const reponseVoyage = c.reponses.voyage;
  const voyage = /^\d{1,2}$/.test(reponseVoyage ?? '') && Number(reponseVoyage) >= 1 && Number(reponseVoyage) <= 20 ? Number(reponseVoyage) : null;
  if (reponseVoyage && voyage === null) {
    avis.push(`Le voyage « ${reponseVoyage} » n’est pas un numéro de 1 à 20 : la réponse est gardée, la session n’a pas de voyage.`);
  }

  // La trace.
  const t = c.trace ?? null;
  const troncons: Lignes = [];
  const points: Lignes = [];
  const idsTroncons = new Set<string>();
  const nPoints = t?.points.length ?? 0;
  if (t) {
    if (!engin.id && !engin.propose) {
      // Une description commencée : le refus nomme ce qui lui manque.
      if (description?.manque) refuser(`Une trace appartient à un engin : ${description.manque}, puis terminez de nouveau la collecte (décision du 30/11/2026).`);
      refuser(`Une trace appartient à un engin : la collecte porte une trace sans engin désigné dans la liste ni proposé (« autre »)${decrit ? `, ni décrit (type d’engin « ${decrit.type} » et chiffres du matricule « ${decrit.matricule} »)` : ''}. Choisissez ${decrit ? 'ou décrivez ' : ''}l’engin, puis terminez de nouveau la collecte (cadrage F0 § 1.4, variante B).`);
    }
    let horsTunisie = 0;
    t.points.forEach((p, i) => {
      if (p.rang !== i + 1) refuser(`Trace : les points sont numérotés par rang à partir de 1, dans l’ordre, sans trou ; le point n° ${i + 1} porte le rang ${p.rang}.`);
      if (!EN_TUNISIE(p.latitude, p.longitude)) horsTunisie++;
      points.push({
        rang: p.rang, horodatage: p.horodatage, latitude: p.latitude, longitude: p.longitude, altitude: p.altitude ?? null,
        precision_m: p.precision_m ?? null, vitesse_kmh: p.vitesse_kmh ?? null, cap: p.cap ?? null, ecarte: p.ecarte, motif_ecart: p.motif_ecart ?? null,
      });
    });
    if (horsTunisie > 0) avis.push(`${horsTunisie} point${horsTunisie > 1 ? 's' : ''} de la trace hors de Tunisie : gardé${horsTunisie > 1 ? 's' : ''} tel${horsTunisie > 1 ? 's' : ''} quel${horsTunisie > 1 ? 's' : ''}, à vérifier.`);
    const rangsTroncons = new Set<number>();
    for (const tr of t.troncons) {
      if (idsTroncons.has(tr.id)) refuser(`Trace : le tronçon ${tr.id} est envoyé deux fois.`);
      if (rangsTroncons.has(tr.rang)) refuser(`Trace : deux tronçons ont le rang ${tr.rang}.`);
      if (tr.rang_debut > nPoints + 1 || (tr.rang_fin != null && (tr.rang_fin > nPoints || tr.rang_fin < tr.rang_debut))) {
        refuser(`Trace : le tronçon ${tr.rang} couvre des rangs (${tr.rang_debut} à ${tr.rang_fin ?? '…'}) hors de la trace (${nPoints} points).`);
      }
      idsTroncons.add(tr.id);
      rangsTroncons.add(tr.rang);
      if (tr.reponses) controlerReponses(tr.reponses, elements, { repetition: null, troncon: true }, `Tronçon ${tr.rang}`);
      troncons.push({ id: tr.id, rang: tr.rang, rang_debut: tr.rang_debut, rang_fin: tr.rang_fin ?? null, ouvert_le: tr.ouvert_le, ferme_le: tr.ferme_le ?? null });
    }
  }

  // Les points relevés : les instances de la répétition des points.
  const poses = new Map<string, z.infer<typeof pointPose>>();
  for (const p of t?.points_poses ?? []) {
    const inst = instances.get(p.instance_id);
    if (!inst || inst.repetition !== def.point) refuser(`Trace : le point posé ${p.instance_id} ne renvoie à aucune instance de la répétition des points.`);
    if (p.troncon_id && !idsTroncons.has(p.troncon_id)) refuser(`Trace : le point posé ${p.instance_id} renvoie à un tronçon absent de la trace.`);
    if (p.rang_trace > nPoints) refuser(`Trace : le point posé ${p.instance_id} est situé après la fin de la trace (rang ${p.rang_trace}).`);
    // Le second aurait écrasé le premier sans rien dire.
    if (poses.has(p.instance_id)) refuser(`Trace : le point ${p.instance_id} est posé deux fois sur la carte ; une instance n’a qu’une position.`);
    poses.set(p.instance_id, p);
  }
  const releves: Lignes = [];
  const geopointDuPoint = def.point
    ? [...elements.values()].find((e) => e.repetition === def.point && e.noeud.type === 'geopoint' && !e.noeud.neutralise)?.noeud.nom ?? null
    : null;
  for (const [id, inst] of instances) {
    if (inst.repetition !== def.point) continue;
    const pose = poses.get(id);
    const geo = pose ? null : lireGeopoint(geopointDuPoint ? inst.reponses[geopointDuPoint] : undefined);
    releves.push({
      id, troncon_id: pose?.troncon_id ?? null, repetition: inst.repetition, rang: inst.rang, rang_trace: pose?.rang_trace ?? null,
      horodatage: pose?.horodatage ?? null,
      latitude: pose?.latitude ?? geo?.lat ?? null, longitude: pose?.longitude ?? geo?.lng ?? null,
      altitude: geo?.alt ?? null, precision_m: pose?.precision_m ?? geo?.precision ?? null,
      source_position: pose ? 'pose_sur_carte' : geo ? 'reponse_geopoint' : null,
    });
  }

  // Les réponses, une ligne chacune.
  const lignesReponses: Lignes = [];
  const ajouter = (valeurs: Record<string, string>, porteur: Record<string, unknown>) => {
    for (const [cle, valeur] of Object.entries(valeurs)) {
      if (valeur === '') continue; // une réponse vide n'est pas une réponse (règle d'or 1.1)
      const autre = cle.endsWith(SUFFIXE_AUTRE);
      lignesReponses.push({ ...porteur, question: autre ? cle.slice(0, -SUFFIXE_AUTRE.length) : cle, saisie_autre: autre, valeur });
    }
  };
  ajouter(c.reponses, { porteur: 'session', troncon_id: null, repetition: null, instance_id: null, rang_instance: null });
  for (const [id, inst] of instances) {
    ajouter(inst.reponses, { porteur: 'instance', troncon_id: null, repetition: inst.repetition, instance_id: id, rang_instance: inst.rang });
  }
  for (const tr of t?.troncons ?? []) {
    if (tr.reponses) ajouter(tr.reponses, { porteur: 'troncon', troncon_id: tr.id, repetition: null, instance_id: null, rang_instance: null });
  }

  // Les éléments proposés : ce qui a été écrit après le choix « autre » d'une liste servie.
  const proposes: Lignes = [];
  const proposer = (valeurs: Record<string, string>, instanceId: string | null) => {
    for (const [cle, valeur] of Object.entries(valeurs)) {
      if (!cle.endsWith(SUFFIXE_AUTRE)) continue;
      const nom = cle.slice(0, -SUFFIXE_AUTRE.length);
      const liste = elements.get(nom)?.noeud.liste_siipi ?? '';
      const nature = NATURE_LISTE[liste];
      if (nature) proposes.push({ nature, liste_siipi: liste, question: nom, instance_id: instanceId, valeur: valeur.trim() });
    }
  };
  proposer(c.reponses, null);
  for (const [id, inst] of instances) proposer(inst.reponses, id);
  proposes.push(...inconnus, ...proposesDecrits);

  // Les médias : les déclarations et les objets libres, contrôlés ensemble.
  const objets = new Map((c.objets_libres ?? []).map((o) => [o.id, o]));
  if (objets.size !== (c.objets_libres ?? []).length) refuser('Objets libres : un identifiant est envoyé deux fois.');
  const declarations = new Map<string, Declaration>();
  const reponduesParMedia = new Set<string>();
  let total = 0;
  for (const m of c.medias) {
    if (declarations.has(m.id)) refuser(`Médias : le média ${m.id} est déclaré deux fois.`);
    if (m.collecte_id !== c.id) refuser(`Médias : le média ${m.id} est déclaré pour une autre collecte.`);
    if (!TYPES_NATURE[m.nature].includes(m.type_mime)) refuser(`Médias : un média « ${m.nature} » ne peut pas être de type ${m.type_mime}.`);
    if (m.taille > PLAFOND_NATURE[m.nature]) refuser(`Médias : le média ${m.id} (${m.nature}) dépasse ${PLAFOND_NATURE[m.nature] / MO} Mo.`);
    if (m.libre) {
      const o = objets.get(m.id);
      if (!o || o.nature !== m.nature || o.sha256 !== m.sha256 || o.taille !== m.taille || o.type_mime !== m.type_mime) {
        refuser(`Médias : le fichier libre ${m.id} n’est pas annoncé, à l’identique, par un objet libre de la collecte.`);
      }
      if (m.question != null || m.instance_id != null) refuser(`Médias : le fichier libre ${m.id} ne répond à aucune question.`);
    } else {
      const e = m.question ? elements.get(m.question) : undefined;
      if (!e || !['image', 'audio'].includes(e.noeud.type) || e.noeud.neutralise) {
        refuser(`Médias : le média ${m.id} répond à « ${m.question ?? '—'} », qui n’est pas une question photo ou son de la version.`);
      }
      if ((e!.noeud.type === 'image') !== (m.nature === 'photo')) refuser(`Médias : la question « ${m.question} » attend ${e!.noeud.type === 'image' ? 'une photo' : 'un son'}.`);
      if (e!.repetition) {
        const inst = m.instance_id ? instances.get(m.instance_id) : undefined;
        if (!inst || inst.repetition !== e!.repetition) refuser(`Médias : le média ${m.id} répond à « ${m.question} » sans désigner son instance de « ${e!.repetition} ».`);
      } else if (m.instance_id) {
        refuser(`Médias : le média ${m.id} répond à « ${m.question} », qui n’est pas dans un groupe répété.`);
      }
      const cle = `${m.question}|${m.instance_id ?? ''}`;
      if (reponduesParMedia.has(cle)) {
        refuser(`Médias : deux médias répondent à « ${m.question} »${m.instance_id ? ` dans l’instance ${m.instance_id}` : ''} ; une question a une seule réponse.`);
      }
      reponduesParMedia.add(cle);
    }
    total += m.taille;
    declarations.set(m.id, m);
  }
  if (total > LIMITES_TERRAIN.collecte_octets) refuser(`Médias : ${Math.ceil(total / MO)} Mo pour la collecte, au-delà des 200 Mo admis.`);

  const medias: Lignes = [];
  for (const o of objets.values()) {
    if ((o.latitude == null) !== (o.longitude == null)) refuser(`Objet libre ${o.id} : une position porte sa latitude et sa longitude, ou aucune des deux.`);
    if (o.troncon_id && !idsTroncons.has(o.troncon_id)) refuser(`Objet libre ${o.id} : il renvoie à un tronçon absent de la trace.`);
    if (o.rang_trace != null && o.rang_trace > nPoints) refuser(`Objet libre ${o.id} : il est situé après la fin de la trace.`);
    if (o.duree_s != null && (o.nature === 'note' || o.nature === 'photo')) {
      refuser(`Objet libre ${o.id} : ${o.nature === 'note' ? 'une note' : 'une photo'} n’a pas de durée (duree_s) ; seuls un son et une vidéo en portent une.`);
    }
    const commun = {
      id: o.id, libre: true, question: null, instance_id: null, troncon_id: o.troncon_id ?? null, rang_trace: o.rang_trace ?? null,
      horodatage: o.horodatage, latitude: o.latitude ?? null, longitude: o.longitude ?? null, altitude: o.altitude ?? null,
      precision_m: o.precision_m ?? null,
    };
    if (o.nature === 'note') {
      if (!o.texte?.trim()) refuser(`Objet libre ${o.id} : une note porte un texte.`);
      if (graphemes(o.texte!) > LIMITES_TERRAIN.note_caracteres) refuser(`Objet libre ${o.id} : une note tient en 2 000 caractères.`);
      if (o.type_mime != null || o.taille != null || o.sha256 != null || declarations.has(o.id)) refuser(`Objet libre ${o.id} : une note porte un texte et aucun fichier.`);
      medias.push({ ...commun, nature: 'note', duree_s: null, texte: o.texte, type_mime: null, taille_declaree: null, sha256_telephone: null, etat: 'recu' });
      continue;
    }
    const d = declarations.get(o.id);
    if (!d || !d.libre) refuser(`Objet libre ${o.id} : son fichier n’est pas déclaré dans les médias de la collecte.`);
    const plafondDuree = o.nature === 'son' ? LIMITES_TERRAIN.son_secondes : o.nature === 'video' ? LIMITES_TERRAIN.video_secondes : null;
    if (plafondDuree !== null && o.duree_s != null && o.duree_s > plafondDuree + 1) {
      refuser(`Objet libre ${o.id} : ${o.nature === 'son' ? 'un son' : 'une vidéo'} dure ${plafondDuree} s au plus (${o.duree_s} s reçues).`);
    }
    medias.push({
      ...commun, nature: o.nature, duree_s: o.duree_s ?? null, texte: null, type_mime: d!.type_mime, taille_declaree: d!.taille,
      sha256_telephone: d!.sha256, etat: 'attendu',
    });
  }
  for (const d of declarations.values()) {
    if (d.libre) continue;
    medias.push({
      id: d.id, libre: false, nature: d.nature, question: d.question, instance_id: d.instance_id ?? null, troncon_id: null, rang_trace: null,
      horodatage: d.horodatage, latitude: null, longitude: null, altitude: null, precision_m: null, duree_s: null, texte: null,
      type_mime: d.type_mime, taille_declaree: d.taille, sha256_telephone: d.sha256, etat: 'attendu',
    });
  }

  return {
    session: {
      id: c.id, formulaire_id: formulaireId, formulaire_version_id: c.formulaire_version_id, version_retiree: versionRetiree,
      engin_id: engin.id, engin_propose: engin.propose, circuit_id: circuit.id, circuit_propose: circuit.propose, voyage,
      commence_le: c.commence_le, termine_le: c.termine_le,
      trace_question: t?.question ?? null, trace_reglage: t ? JSON.stringify(t.reglage) : null,
      trace_commencee_le: t?.commencee_le ?? null, trace_arretee_le: t?.arretee_le ?? null,
      trace_pauses: t ? JSON.stringify(t.pauses) : null, trace_batterie: t ? JSON.stringify(t.batterie) : null,
      avis: JSON.stringify(avis), empreinte_envoi: empreinteEnvoi,
    },
    troncons, points, releves, reponses: lignesReponses, medias, proposes, avis,
  };
}

async function inscrire(client: PoolClient, p: Preparation, commune: string) {
  const s = p.session;
  await client.query(
    `INSERT INTO terrain_sessions (id, formulaire_id, formulaire_version_id, version_retiree, engin_id, engin_propose, circuit_id,
                                   circuit_propose, voyage, commence_le, termine_le, jour_tunis, trace_question, trace_reglage,
                                   trace_commencee_le, trace_arretee_le, trace_pauses, trace_batterie, avis, empreinte_envoi)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, ($10::timestamptz AT TIME ZONE 'Africa/Tunis')::date, $12, $13, $14, $15, $16, $17, $18, $19)`,
    [s.id, s.formulaire_id, s.formulaire_version_id, s.version_retiree, s.engin_id, s.engin_propose, s.circuit_id, s.circuit_propose,
     s.voyage, s.commence_le, s.termine_le, s.trace_question, s.trace_reglage, s.trace_commencee_le, s.trace_arretee_le,
     s.trace_pauses, s.trace_batterie, s.avis, s.empreinte_envoi]
  );
  const lot = async (sql: string, lignes: Lignes) => {
    // Par paquets : une trace de huit heures à la seconde fait 30 000 points.
    for (let i = 0; i < lignes.length; i += 5000) {
      await client.query(sql, [s.id, commune, JSON.stringify(lignes.slice(i, i + 5000))]);
    }
  };
  await lot(
    `INSERT INTO terrain_troncons (id, session_id, commune_id, rang, rang_debut, rang_fin, ouvert_le, ferme_le)
     SELECT x.id, $1, $2, x.rang, x.rang_debut, x.rang_fin, x.ouvert_le, x.ferme_le
       FROM jsonb_to_recordset($3::jsonb) AS x(id uuid, rang int, rang_debut int, rang_fin int, ouvert_le timestamptz, ferme_le timestamptz)`,
    p.troncons
  );
  await lot(
    `INSERT INTO terrain_points_trace (session_id, commune_id, rang, horodatage, latitude, longitude, altitude, precision_m, vitesse_kmh, cap, ecarte, motif_ecart)
     SELECT $1, $2, x.rang, x.horodatage, x.latitude, x.longitude, x.altitude, x.precision_m, x.vitesse_kmh, x.cap, x.ecarte, x.motif_ecart
       FROM jsonb_to_recordset($3::jsonb) AS x(rang int, horodatage timestamptz, latitude float8, longitude float8, altitude float8,
                                               precision_m float8, vitesse_kmh float8, cap float8, ecarte boolean, motif_ecart text)`,
    p.points
  );
  await lot(
    `INSERT INTO terrain_points_releves (id, session_id, commune_id, troncon_id, repetition, rang, rang_trace, horodatage, latitude, longitude,
                                         altitude, precision_m, source_position)
     SELECT x.id, $1, $2, x.troncon_id, x.repetition, x.rang, x.rang_trace, x.horodatage, x.latitude, x.longitude, x.altitude, x.precision_m, x.source_position
       FROM jsonb_to_recordset($3::jsonb) AS x(id uuid, troncon_id uuid, repetition text, rang int, rang_trace int, horodatage timestamptz,
                                               latitude float8, longitude float8, altitude float8, precision_m float8, source_position text)`,
    p.releves
  );
  await lot(
    `INSERT INTO terrain_reponses (session_id, commune_id, porteur, troncon_id, repetition, instance_id, rang_instance, question, saisie_autre, valeur)
     SELECT $1, $2, x.porteur, x.troncon_id, x.repetition, x.instance_id, x.rang_instance, x.question, x.saisie_autre, x.valeur
       FROM jsonb_to_recordset($3::jsonb) AS x(porteur text, troncon_id uuid, repetition text, instance_id uuid, rang_instance int,
                                               question text, saisie_autre boolean, valeur text)`,
    p.reponses
  );
  await lot(
    `INSERT INTO terrain_medias (id, session_id, commune_id, nature, libre, question, instance_id, troncon_id, rang_trace, horodatage, latitude,
                                 longitude, altitude, precision_m, duree_s, texte, type_mime, taille_declaree, sha256_telephone, etat)
     SELECT x.id, $1, $2, x.nature, x.libre, x.question, x.instance_id, x.troncon_id, x.rang_trace, x.horodatage, x.latitude, x.longitude,
            x.altitude, x.precision_m, x.duree_s, x.texte, x.type_mime, x.taille_declaree, x.sha256_telephone, x.etat
       FROM jsonb_to_recordset($3::jsonb) AS x(id uuid, nature text, libre boolean, question text, instance_id uuid, troncon_id uuid,
                                               rang_trace int, horodatage timestamptz, latitude float8, longitude float8, altitude float8,
                                               precision_m float8, duree_s numeric, texte text, type_mime text, taille_declaree int,
                                               sha256_telephone text, etat text)`,
    p.medias
  );
  await lot(
    `INSERT INTO terrain_elements_proposes (session_id, commune_id, nature, liste_siipi, question, instance_id, valeur,
                                            engin_type_decrit, engin_matricule_decrit)
     SELECT $1, $2, x.nature, x.liste_siipi, x.question, x.instance_id, x.valeur, x.engin_type_decrit, x.engin_matricule_decrit
       FROM jsonb_to_recordset($3::jsonb) AS x(nature text, liste_siipi text, question text, instance_id uuid, valeur text,
                                               engin_type_decrit text, engin_matricule_decrit text)`,
    p.proposes
  );
}

const RENVOI_DIFFERENT =
  'SIIPI a déjà reçu cette collecte sous une autre forme (l’accusé du premier envoi s’était perdu) : les modifications faites depuis ne sont pas parties. ' +
  'L’écart est consigné chez SIIPI ; gardez la collecte sur le téléphone et voyez le directeur de votre commune.';

/**
 * « Déjà reçue » : rien n'est réécrit. Un contenu différent n'est pas appliqué,
 * mais il est consigné (terrain_renvois_differents, migration 112) — dit au
 * seul téléphone, il ne laissait aucune trace chez SIIPI (règle d'or 1.5).
 */
async function dejaRecue(res: Response, id: string, empreinteEnvoi: string) {
  const s = await queryOne<{ empreinte_envoi: string }>('SELECT empreinte_envoi FROM terrain_sessions WHERE id = $1', [id]);
  const different = s ? s.empreinte_envoi !== empreinteEnvoi : false;
  if (different) {
    await query(
      'INSERT INTO terrain_renvois_differents (session_id, commune_id, empreinte_envoi) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING',
      [id, communeDe(res), empreinteEnvoi]
    );
    res.status(200).json({ deja_recue: true, contenu_different: true, message: RENVOI_DIFFERENT });
    return;
  }
  res.status(200).json({ deja_recue: true, contenu_different: false });
}

terrainRouter.post(
  '/collectes',
  asyncHandler(async (req, res) => {
    const brut = req.body as { format?: unknown } | undefined;
    if (!brut || typeof brut !== 'object' || brut.format !== 'siipi-collecte/1') {
      throw new ApiError(400, 'Format de collecte inconnu : seul « siipi-collecte/1 » est lu. Mettez l’application à jour.');
    }
    const c = collecteSchema.parse(req.body);
    const empreinteEnvoi = createHash('sha256').update(JSON.stringify(req.body)).digest('hex');

    const existe = await queryOne<{ e: string | null }>('SELECT app.terrain_session_existe($1) AS e', [c.id]);
    if (existe?.e === 'a_moi') return dejaRecue(res, c.id, empreinteEnvoi);
    if (existe?.e === 'autre') throw new ApiError(409, 'Cet identifiant de collecte est déjà employé : l’application doit tirer un nouvel identifiant.');

    const version = await queryOne<{ formulaire_id: string; etat: string; definition: Definition }>(
      'SELECT formulaire_id, etat, definition FROM app.terrain_version_admise($1)', [c.formulaire_version_id]
    );
    if (!version) {
      throw new ApiError(422, 'Formulaire inconnu de votre commune : cette version n’a jamais été publiée pour elle. Synchronisez les formulaires ; la collecte reste sur le téléphone.');
    }

    let p: Preparation;
    try {
      p = await preparer(c, definitionServie(version.definition) as Definition, version.etat === 'retire', version.formulaire_id, empreinteEnvoi);
    } catch (e) {
      if (e instanceof Refus) throw new ApiError(422, `Collecte refusée, rien n’est enregistré. ${e.message}`);
      throw e;
    }

    const commune = communeDe(res);
    try {
      await withTransaction(async (client) => {
        // Deux envois simultanés de la même collecte (une coupure, puis le nouvel
        // essai) : le second attend le premier, puis le trouve.
        await client.query(`SELECT pg_advisory_xact_lock(hashtext('terrain_session:' || $1))`, [c.id]);
        const deja = await client.query<{ e: string | null }>('SELECT app.terrain_session_existe($1) AS e', [c.id]);
        if (deja.rows[0]?.e) throw new DejaRecue();
        await inscrire(client, p, commune);
      });
    } catch (e) {
      if (e instanceof DejaRecue || (e as { constraint?: string }).constraint === 'terrain_sessions_pkey') {
        const qui = await queryOne<{ e: string | null }>('SELECT app.terrain_session_existe($1) AS e', [c.id]);
        if (qui?.e === 'a_moi') return dejaRecue(res, c.id, empreinteEnvoi);
        throw new ApiError(409, 'Cet identifiant de collecte est déjà employé : l’application doit tirer un nouvel identifiant.');
      }
      if ((e as { code?: string }).code === '23505') {
        throw new ApiError(409, 'Un identifiant de la collecte (tronçon, instance, média) est déjà employé par une autre collecte : l’application doit tirer de nouveaux identifiants.');
      }
      throw e;
    }
    res.status(201).json({ deja_recue: false, avis: p.avis, medias_attendus: p.medias.filter((m) => m.etat === 'attendu').map((m) => m.id) });
  })
);
class DejaRecue extends Error {}

terrainRouter.get(
  '/collectes/:id/etat',
  asyncHandler(async (req, res) => {
    const id = idDe(req, 'Collecte introuvable.');
    const s = await queryOne<{ etat: string; recu_le: string }>('SELECT etat, recu_le FROM terrain_sessions WHERE id = $1', [id]);
    if (!s) throw new ApiError(404, 'Collecte introuvable : elle n’a pas été reçue (renvoyez-la), ou elle n’est pas la vôtre.');
    const medias = await query<{ id: string; etat: string; motif_refus: string | null }>(
      `SELECT id, etat, motif_refus FROM terrain_medias WHERE session_id = $1 AND nature <> 'note' ORDER BY id`, [id]
    );
    const manquants = medias.filter((m) => m.etat !== 'recu');
    res.json({
      recue: manquants.length === 0,
      medias_manquants: manquants.map((m) => m.id),
      medias_refuses: manquants.filter((m) => m.etat === 'refuse').map((m) => ({ id: m.id, motif: m.motif_refus })),
      etat: s.etat,
      recue_le: s.recu_le,
    });
  })
);

// ---------------------------------------------------------------------------
// Les médias, par morceaux (F2.3, F2.6)
// ---------------------------------------------------------------------------
type MediaLu = {
  id: string; session_id: string; commune_id: string; nature: string; libre: boolean; question: string | null; instance_id: string | null;
  type_mime: TypeMediaTerrain; taille_declaree: number; sha256_telephone: string; octets_recus: number; etat: string; motif_refus: string | null;
};
const COLONNES_MEDIA = `id, session_id, commune_id, nature, libre, question, instance_id, type_mime, taille_declaree, sha256_telephone,
  octets_recus, etat, motif_refus`;

const MEDIA_INTROUVABLE = 'Média introuvable : envoyez d’abord la collecte qui le déclare, puis déclarez le média (POST /terrain/medias).';

terrainRouter.post(
  '/medias',
  asyncHandler(async (req, res) => {
    const d = declarationMediaSchema.parse(req.body);
    const s = await queryOne<{ e: string | null }>('SELECT app.terrain_session_existe($1) AS e', [d.collecte_id]);
    if (s?.e !== 'a_moi') throw new ApiError(404, 'Collecte introuvable : envoyez la collecte avant ses médias.');
    const m = await queryOne<MediaLu>(`SELECT ${COLONNES_MEDIA} FROM terrain_medias WHERE id = $1`, [d.id]);
    if (!m || m.session_id !== d.collecte_id) {
      throw new ApiError(422, 'Ce média n’est pas déclaré par sa collecte : seuls les médias annoncés dans la collecte s’envoient.');
    }
    if (m.nature === 'note') throw new ApiError(422, 'Une note n’a pas de fichier : elle est arrivée avec sa collecte.');
    if (m.nature !== d.nature || m.libre !== d.libre || m.type_mime !== d.type_mime || m.taille_declaree !== d.taille || m.sha256_telephone !== d.sha256
        || (m.question ?? null) !== (d.question ?? null) || (m.instance_id ?? null) !== (d.instance_id ?? null)) {
      throw new ApiError(422, 'Ce média n’est pas celui que la collecte a déclaré (nature, type, taille, empreinte ou question différents).');
    }
    if (m.etat === 'refuse') throw new ApiError(422, `Média refusé : ${m.motif_refus}.`);
    res.json({ octets_recus: m.etat === 'recu' ? m.taille_declaree : m.octets_recus, recu: m.etat === 'recu' });
  })
);

const cheminPartiel = (id: string) => `_terrain_envois/${id.slice(0, 2)}/${id}.part`;
const RE_PLAGE = /^bytes (\d+)-(\d+)\/(\d+)$/;

/** La taille d'un fichier partiel ; 0 s'il n'existe pas. */
async function tailleSurDisque(absolu: string) {
  try {
    return (await stat(absolu)).size;
  } catch {
    return 0;
  }
}

terrainRouter.put(
  '/medias/:id/contenu',
  asyncHandler(async (req, res) => {
    const id = idDe(req, MEDIA_INTROUVABLE);
    if (!Buffer.isBuffer(req.body)) {
      throw new ApiError(415, 'Envoyez les octets du morceau tels quels, avec Content-Type: application/octet-stream.');
    }
    const morceau = req.body as Buffer;
    const plage = RE_PLAGE.exec(String(req.headers['content-range'] ?? ''));
    if (!plage) throw new ApiError(400, 'En-tête Content-Range attendu : « bytes début-fin/total » (fin comprise).');
    const [debut, fin, total] = [Number(plage[1]), Number(plage[2]), Number(plage[3])];
    if (morceau.length === 0 || fin < debut || fin - debut + 1 !== morceau.length) {
      throw new ApiError(400, `Content-Range (${debut}-${fin}) ne correspond pas aux ${morceau.length} octets reçus.`);
    }

    const resultat = await withTransaction(async (client) => {
      const m = (await client.query<MediaLu>(`SELECT ${COLONNES_MEDIA} FROM terrain_medias WHERE id = $1 FOR UPDATE`, [id])).rows[0];
      if (!m || m.nature === 'note') throw new ApiError(404, MEDIA_INTROUVABLE);
      if (m.etat === 'recu') return { statut: 200, corps: { octets_recus: m.taille_declaree, recu: true } };
      if (m.etat === 'refuse') throw new ApiError(422, `Média refusé : ${m.motif_refus}.`);
      if (total !== m.taille_declaree) throw new ApiError(422, `Content-Range annonce ${total} octets ; le média en déclare ${m.taille_declaree}.`);
      if (fin >= total) throw new ApiError(400, `Content-Range (${debut}-${fin}) dépasse la fin du média (${total} octets).`);
      // Un morceau qui ne commence pas là où le serveur en est est ignoré : le
      // téléphone reprend à octets_recus, qui fait foi.
      if (debut !== m.octets_recus) return { statut: 200, corps: { octets_recus: m.octets_recus, recu: false } };

      const partiel = cheminAbsolu(cheminPartiel(id));
      await mkdir(dirname(partiel), { recursive: true });
      // Le disque peut être en avance sur la base (une écriture dont la
      // transaction n'a pas abouti) : il est ramené à ce que la base a compté.
      // En retard (volume remplacé), l'envoi repart de zéro.
      const surDisque = await tailleSurDisque(partiel);
      if (surDisque < m.octets_recus) {
        await client.query('UPDATE terrain_medias SET octets_recus = 0 WHERE id = $1', [id]);
        await rm(partiel, { force: true });
        return { statut: 200, corps: { octets_recus: 0, recu: false } };
      }
      if (surDisque > m.octets_recus) await truncate(partiel, m.octets_recus);
      const f = await open(partiel, 'a');
      try {
        await f.write(morceau);
      } finally {
        await f.close();
      }
      const recus = m.octets_recus + morceau.length;
      await client.query('UPDATE terrain_medias SET octets_recus = $2 WHERE id = $1', [id, recus]);
      if (recus < m.taille_declaree) return { statut: 200, corps: { octets_recus: recus, recu: false } };

      // Complet : l'empreinte du téléphone, puis le type, puis le nettoyage.
      const octets = await readFile(partiel);
      if (empreinte(octets) !== m.sha256_telephone) {
        // Abîmé en route : écarté, l'envoi repart de zéro (constaté, daté).
        await client.query('UPDATE terrain_medias SET octets_recus = 0, empreinte_ecartee_le = now() WHERE id = $1', [id]);
        await rm(partiel, { force: true });
        return { statut: 200, corps: { octets_recus: 0, recu: false, empreinte_ecartee: true } };
      }
      const r = reconnaitreMediaTerrain(octets, m.type_mime);
      if ('refus' in r) {
        await client.query(`UPDATE terrain_medias SET etat = 'refuse', motif_refus = $2 WHERE id = $1`, [id, r.refus]);
        await rm(partiel, { force: true });
        return { statut: 422, corps: { error: `Média refusé : ${r.refus}. Il ne sera pas reçu ; la collecte est gardée sans lui.` } };
      }
      const propre = nettoyerMediaTerrain(octets, r.type);
      const fichierId = randomUUID();
      const relatif = cheminRelatif(m.commune_id, fichierId, r.type);
      try {
        await ecrire(relatif, propre);
      } catch {
        throw new ApiError(503, 'Le média n’a pas pu être écrit sur le volume de stockage : renvoyez-le plus tard.');
      }
      const extension = relatif.slice(relatif.lastIndexOf('.') + 1);
      await client.query('SELECT app.terrain_inscrire_fichier($1, $2, $3, $4, $5, $6, $7)', [
        id, fichierId, `terrain-${m.nature}-${id}.${extension}`, r.type, propre.length, empreinte(propre), relatif,
      ]);
      return { statut: 200, corps: { octets_recus: recus, recu: true }, aRetirer: partiel };
    });
    if ('aRetirer' in resultat && resultat.aRetirer) await rm(resultat.aRetirer, { force: true });
    res.status(resultat.statut).json(resultat.corps);
  })
);

// Les morceaux arrivent bruts (application/octet-stream), d'au plus 1 Mo. Monté
// dans app.ts avant les lecteurs JSON ; un morceau trop gros reçoit un message
// qui dit la taille admise, pas celui des fichiers déposés par /fichiers.
export function lecteurMorceaux(lecteur: (req: Request, res: Response, next: NextFunction) => void) {
  return (req: Request, res: Response, next: NextFunction) =>
    lecteur(req, res, (err?: unknown) => {
      const e = err as { type?: string } | undefined;
      if (e?.type === 'entity.too.large') {
        res.status(413).json({ error: `Morceau trop gros : ${LIMITES_TERRAIN.morceau_octets} octets (1 Mo) au plus par envoi. Découpez le média.` });
        return;
      }
      next(err);
    });
}


// Le corps d'une collecte peut dépasser les 12 Mo du lecteur général : une
// longue trace (200 000 points au plus) approche 60 Mo. Monté dans app.ts sur
// ce seul chemin, avant le lecteur général ; au-delà du plafond, le message dit
// ce plafond, pas celui des fichiers déposés par /fichiers (qui laissait le
// téléphone garder un refus définitif sous un motif faux).
export function lecteurCollecte(lecteur: (req: Request, res: Response, next: NextFunction) => void) {
  return (req: Request, res: Response, next: NextFunction) =>
    lecteur(req, res, (err?: unknown) => {
      const e = err as { type?: string } | undefined;
      if (e?.type === 'entity.too.large') {
        res.status(413).json({
          error: `Collecte trop volumineuse : ${LIMITES_TERRAIN.corps_collecte_octets / MO} Mo au plus par envoi. La collecte reste sur le téléphone : signalez-la au directeur de votre commune, et arrêtez désormais la trace à la fin de chaque tournée.`,
        });
        return;
      }
      next(err);
    });
}
