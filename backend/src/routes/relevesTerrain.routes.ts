// ---------------------------------------------------------------------------
// Jalon F, F6 — les relevés de terrain dans le portail de la commune.
//
//   GET  /releves-terrain?communeId=…                  F6.1 les collectes reçues : date, formulaire, état (jamais par agent), paginées
//   POST /releves-terrain/medias/{id}/rattachement     F6.6 rattacher un objet libre
//   POST /releves-terrain/elements/{id}/decision       F6.5 accepter, rapprocher, rejeter un élément proposé
//   GET  /releves-terrain/{id}                         F6.2 la fiche : trajet, tronçons, points, objets libres, réponses
//   GET  /releves-terrain/{id}/auteur                  l'auteur de CETTE collecte : le seul directeur, lecture journalisée
//   GET  /releves-terrain/{id}/fichier?format=…        F6.7 l'export GPX, KML, GeoJSON
//   POST /releves-terrain/{id}/validation              valider
//   POST /releves-terrain/{id}/rejet                   rejeter, avec motif
//   POST /releves-terrain/{id}/corrections             F6.3 corriger à côté de la donnée brute
//   POST /releves-terrain/{id}/integration             F6.4 aperçu, puis intégration dans un circuit
//
// LA COMMUNE DÉCIDE (règle d'or 1.5). Chaque geste est une fonction de la base
// réservée au directeur de la commune (migration 113) ; la FNCT lit, elle ne
// décide pas. La validation, le rejet et l'intégration entrent au journal
// d'audit (F6.8).
//
// LES LIGNES ROUGES (DECISIONS_2026-11-12.md § 3, non tranché). Aucune
// colonne, aucun filtre, aucun tri, aucun export « par agent » : la liste ne
// connaît pas l'auteur. Le directeur lit l'auteur d'UNE collecte, dans sa fiche,
// et chaque lecture est journalisée (app.releve_auteur).
//
// Les chemins littéraux (medias, elements) sont déclarés avant /:id.
// ---------------------------------------------------------------------------

import { Router } from 'express';
import { z } from 'zod';
import { query, queryOne, withTransaction } from '../db.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { asyncHandler, ApiError } from '../middleware/errorHandler.js';
import { communeRequise } from '../perimetre.js';
import {
  avis,
  chargerReleve,
  planifierIntegration,
  MODES_COLLECTE,
  TYPES_POINT,
  type Avis,
  type Releve,
} from '../services/releveTerrain.js';
import { ITINERAIRES_PREVUS, poserReleve, type ArretAPoser } from '../services/poseReleve.js';
import {
  FORMATS_FICHIER,
  TYPES_MIME,
  nomFichier,
  versGeoJson,
  versGpx,
  versKml,
  type CircuitFichier,
  type PointFichier,
} from '../services/fichierCircuit.js';

export const relevesTerrainRouter = Router();

const ETATS = ['recue', 'validee', 'rejetee', 'integree'] as const;
const JOUR = /^\d{4}-\d{2}-\d{2}$/;
const uuid = z.string().uuid();

// Une date bien formée mais impossible (2026-02-30) passait la forme, puis la
// base la refusait au transtypage : 500. Elle est refusée ici, en 400.
const estJourReel = (j: string) => {
  const d = new Date(`${j}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === j;
};
const jour = z
  .string()
  .regex(JOUR, 'Date attendue au format AAAA-MM-JJ.')
  .refine(estJourReel, 'Cette date n’existe pas : indiquez un jour réel, au format AAAA-MM-JJ.');

/** Le compte qui fait le geste ; sans lui, rien ne s'écrit (jamais un `!` : CLAUDE.md § 5). */
function compteDe(req: { user?: { sub?: string } }): string {
  const sub = req.user?.sub;
  if (!sub) throw new ApiError(401, 'Session absente ou expirée : reconnectez-vous.');
  return sub;
}

// Les refus de la base, dits à l'appelant : ce qu'il faut faire.
function traduire(e: unknown): never {
  const m = e instanceof Error ? e.message : '';
  const motif = m.replace(/^RELEVE_[A-Z]+: /, '');
  if (m.startsWith('RELEVE_INTROUVABLE')) throw new ApiError(404, 'Collecte introuvable.');
  if (m.startsWith('RELEVE_ETAT')) throw new ApiError(409, motif);
  if (m.startsWith('RELEVE_BORNES') || m.startsWith('RELEVE_OBJET') || m.startsWith('RELEVE_CIRCUIT') || m.startsWith('RELEVE_POSITION')) {
    throw new ApiError(422, motif);
  }
  if ((e as { code?: string })?.code === '22P02') throw new ApiError(404, 'Collecte introuvable.');
  throw e;
}

// --- F6.1 : la liste ---------------------------------------------------------

export const qRelevesSchema = z.object({
  communeId: z.string().optional(),
  etat: z.enum(ETATS).optional(),
  formulaireId: uuid.optional(),
  du: jour.optional(),
  au: jour.optional(),
  // La liste est paginée : au-delà d'une page, les plus anciennes ne
  // disparaissent pas en silence, la réponse dit le total et « tronque ».
  limite: z.coerce.number().int().min(1).max(500).default(200),
  decalage: z.coerce.number().int().min(0).max(1_000_000).default(0),
});

relevesTerrainRouter.get(
  '/',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const q = qRelevesSchema.parse(req.query);
    const commune = communeRequise(req);
    const filtres = [commune, q.etat ?? null, q.formulaireId ?? null, q.du ?? null, q.au ?? null];
    const FILTRE = `s.commune_id = $1
          AND ($2::text IS NULL OR s.etat = $2)
          AND ($3::uuid IS NULL OR s.formulaire_id = $3)
          AND ($4::date IS NULL OR s.jour_tunis >= $4::date)
          AND ($5::date IS NULL OR s.jour_tunis <= $5::date)`;
    const total = Number((await queryOne<{ n: string }>(`SELECT count(*) AS n FROM terrain_sessions s WHERE ${FILTRE}`, filtres))?.n ?? 0);
    const lignes = await query(
      `SELECT s.id, s.jour_tunis, s.commence_le, s.termine_le, s.recu_le, s.etat,
              s.formulaire_id, f.titre_fr AS formulaire_titre_fr, f.titre_ar AS formulaire_titre_ar, v.numero AS formulaire_numero,
              s.engin_id, ve.registration AS engin_immatriculation, s.engin_propose,
              s.circuit_id, ci.nom AS circuit_nom, s.circuit_propose, s.voyage,
              jsonb_array_length(s.avis) AS avis,
              (SELECT count(*) FROM terrain_points_trace p WHERE p.session_id = s.id)::int AS points_trace,
              (SELECT count(*) FROM terrain_troncons t WHERE t.session_id = s.id)::int AS troncons,
              (SELECT count(*) FROM terrain_points_releves r WHERE r.session_id = s.id)::int AS points_releves,
              (SELECT count(*) FROM terrain_medias m WHERE m.session_id = s.id AND m.libre)::int AS objets_libres,
              (SELECT count(*) FROM terrain_elements_proposes e WHERE e.session_id = s.id AND e.issue = 'en_attente')::int AS elements_en_attente,
              (SELECT count(*) FROM terrain_renvois_differents r WHERE r.session_id = s.id)::int AS renvois_differents
         FROM terrain_sessions s
         JOIN formulaires_terrain f ON f.id = s.formulaire_id
         JOIN formulaires_terrain_versions v ON v.id = s.formulaire_version_id
         LEFT JOIN vehicules ve ON ve.id = s.engin_id
         LEFT JOIN circuits ci ON ci.id = s.circuit_id
        WHERE ${FILTRE}
        ORDER BY s.jour_tunis DESC, s.commence_le DESC, s.id
        LIMIT $6 OFFSET $7`,
      [...filtres, q.limite, q.decalage]
    );
    res.json({ collectes: lignes, total, limite: q.limite, decalage: q.decalage, tronque: q.decalage + lignes.length < total });
  })
);

// --- F6.6 : rattacher un objet libre ----------------------------------------

export const rattachementSchema = z
  .object({
    cible: z.enum(['troncon', 'point_releve', 'arret', 'aucun']),
    id: uuid.nullable().optional(),
    propositionSuivie: z.boolean().default(false),
  })
  .strict()
  .refine((d) => (d.cible === 'aucun') === !d.id, { message: 'Un élément est désigné, sauf pour détacher (cible « aucun »).' });

relevesTerrainRouter.post(
  '/medias/:id/rattachement',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    const d = rattachementSchema.parse(req.body);
    uuid.parse(req.params.id);
    const r = await queryOne('SELECT * FROM app.releve_rattacher($1, $2, $3, $4)', [
      req.params.id, d.cible, d.id ?? null, d.propositionSuivie,
    ]).catch(traduire);
    res.status(201).json(r);
  })
);

// --- F6.5 : les éléments proposés -------------------------------------------

export const decisionElementSchema = z
  .object({
    issue: z.enum(['accepte', 'rapproche', 'rejete']),
    reference: z.string().min(1).max(200).optional(),
    motif: z.string().max(2000).optional(),
  })
  .strict()
  .refine((d) => d.issue === 'rejete' || !!d.reference, { message: 'Accepter ou rapprocher désigne l’élément du registre (reference).' })
  .refine((d) => d.issue !== 'rejete' || (d.motif ?? '').trim().length >= 3, { message: 'Un rejet porte son motif (3 caractères au moins).' });

relevesTerrainRouter.post(
  '/elements/:id/decision',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    const d = decisionElementSchema.parse(req.body);
    uuid.parse(req.params.id);
    const e = await queryOne('SELECT * FROM app.releve_decider_element($1, $2, $3, $4)', [
      req.params.id, d.issue, d.issue === 'rejete' ? null : d.reference, d.motif ?? null,
    ]).catch(traduire);
    res.json(e);
  })
);

// --- F6.2 : la fiche ----------------------------------------------------------

async function lire(id: string): Promise<Releve> {
  if (!uuid.safeParse(id).success) throw new ApiError(404, 'Collecte introuvable.');
  const r = await withTransaction((client) => chargerReleve(client, id));
  if (!r) throw new ApiError(404, 'Collecte introuvable.');
  return r;
}

relevesTerrainRouter.get(
  '/:id',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    res.json(await lire(req.params.id));
  })
);

relevesTerrainRouter.get(
  '/:id/auteur',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    if (!uuid.safeParse(req.params.id).success) throw new ApiError(404, 'Collecte introuvable.');
    const r = await queryOne<{ auteur: string | null }>('SELECT app.releve_auteur($1) AS auteur', [req.params.id]).catch(traduire);
    res.json({ auteur: r?.auteur ?? null, journalise: true });
  })
);

// --- F6.7 : l'export -----------------------------------------------------------

const fichierSchema = z.object({ format: z.enum(FORMATS_FICHIER).default('geojson') });

relevesTerrainRouter.get(
  '/:id/fichier',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const { format } = fichierSchema.parse(req.query);
    const r = await lire(req.params.id);
    const voyage = r.session.voyage !== null && r.session.voyage <= 6 ? r.session.voyage : 1;
    const plan = planifierIntegration(r, voyage);
    const c: CircuitFichier = {
      nom: `Relevé ${r.session.jour_tunis} — ${r.session.formulaire_titre_fr}`,
      code: `releve-${r.session.jour_tunis}-${r.session.id.slice(0, 8)}`,
      dateReference: r.session.jour_tunis,
      traceSource: 'releve_terrain',
      lignes: plan.lignes,
    };
    const arrets: PointFichier[] = plan.arrets.map((a) => ({
      voyage: a.voyage, ordre: a.ordre, nom: a.nom, type: a.type, lat: a.lat, lng: a.lng, precision_m: a.precisionM,
      heure_observee: a.heureObservee, heure_estimee: null, observation: null,
      champs: a.attributs.contenant ? { contenant: a.attributs.contenant } : {}, etiquettes: [],
    }));
    let contenu: string;
    if (format === 'gpx') contenu = versGpx(c, arrets);
    else if (format === 'kml') contenu = versKml(c, arrets);
    // Le GeoJSON garde aussi chaque tronçon et son type : c'est ce qu'un relevé
    // de terrain ajoute à un circuit.
    else contenu = versGeoJson(c, arrets, plan.troncons.map((t) => ({ numero: t.numero, mode_collecte: t.mode_collecte, sommets: t.sommets, debut: t.debut, fin: t.fin })));
    const nom = nomFichier(c, format);
    res.setHeader('Content-Type', `${TYPES_MIME[format]}; charset=utf-8`);
    res.setHeader('Content-Disposition', `attachment; filename="${nom.replace(/[^\x20-\x7e]/g, '_')}"; filename*=UTF-8''${encodeURIComponent(nom)}`);
    res.send(contenu);
  })
);

// --- Valider, rejeter ----------------------------------------------------------

export const rejetSchema = z.object({ motif: z.string().trim().min(3).max(2000) }).strict();

relevesTerrainRouter.post(
  '/:id/validation',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    if (!uuid.safeParse(req.params.id).success) throw new ApiError(404, 'Collecte introuvable.');
    const d = await queryOne('SELECT * FROM app.releve_decider($1, $2, NULL, NULL, NULL)', [req.params.id, 'validee']).catch(traduire);
    res.json(d);
  })
);

relevesTerrainRouter.post(
  '/:id/rejet',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    const { motif } = rejetSchema.parse(req.body);
    if (!uuid.safeParse(req.params.id).success) throw new ApiError(404, 'Collecte introuvable.');
    const d = await queryOne('SELECT * FROM app.releve_decider($1, $2, $3, NULL, NULL)', [req.params.id, 'rejetee', motif]).catch(traduire);
    res.json(d);
  })
);

// --- F6.3 : les corrections ------------------------------------------------------

export const correctionSchema = z.discriminatedUnion('nature', [
  z.object({ nature: z.literal('position_point'), objetId: uuid, retourBrut: z.boolean().default(false),
             latitude: z.number().min(-90).max(90).optional(), longitude: z.number().min(-180).max(180).optional(),
             motif: z.string().max(2000).optional() }).strict(),
  z.object({ nature: z.literal('type_point'), objetId: uuid, retourBrut: z.boolean().default(false),
             typePoint: z.enum(TYPES_POINT as [string, ...string[]]).optional(), motif: z.string().max(2000).optional() }).strict(),
  z.object({ nature: z.literal('ecarter_point'), objetId: uuid, retourBrut: z.boolean().default(false),
             ecarte: z.boolean().optional(), motif: z.string().max(2000).optional() }).strict(),
  z.object({ nature: z.literal('bornes_troncon'), objetId: uuid, retourBrut: z.boolean().default(false),
             rangDebut: z.number().int().min(1).max(200_000).optional(), rangFin: z.number().int().min(1).max(200_000).optional(),
             motif: z.string().max(2000).optional() }).strict(),
  z.object({ nature: z.literal('type_troncon'), objetId: uuid, retourBrut: z.boolean().default(false),
             modeCollecte: z.enum(MODES_COLLECTE).optional(), motif: z.string().max(2000).optional() }).strict(),
  z.object({ nature: z.literal('ecarter_troncon'), objetId: uuid, retourBrut: z.boolean().default(false),
             ecarte: z.boolean().optional(), motif: z.string().max(2000).optional() }).strict(),
]);

relevesTerrainRouter.post(
  '/:id/corrections',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    const d = correctionSchema.parse(req.body) as z.infer<typeof correctionSchema> & Record<string, unknown>;
    if (!uuid.safeParse(req.params.id).success) throw new ApiError(404, 'Collecte introuvable.');
    // La valeur de la nature est exigée, sauf pour revenir à la donnée reçue.
    const valeurs: Record<string, unknown> = {
      latitude: d.latitude, longitude: d.longitude, type_point: d.typePoint, ecarte: d.ecarte,
      rang_debut: d.rangDebut, rang_fin: d.rangFin, mode_collecte: d.modeCollecte,
    };
    const requis: Record<string, string[]> = {
      position_point: ['latitude', 'longitude'], type_point: ['type_point'], ecarter_point: ['ecarte'],
      bornes_troncon: ['rang_debut', 'rang_fin'], type_troncon: ['mode_collecte'], ecarter_troncon: ['ecarte'],
    };
    if (!d.retourBrut) {
      const manquent = requis[d.nature].filter((c) => valeurs[c] === undefined);
      if (manquent.length) throw new ApiError(400, `Correction « ${d.nature} » : indiquez ${manquent.join(' et ')}, ou revenez à la donnée reçue (retourBrut).`);
      if (d.nature === 'position_point' && !(Number(d.latitude) >= 30 && Number(d.latitude) <= 38 && Number(d.longitude) >= 7 && Number(d.longitude) <= 12)) {
        throw new ApiError(422, 'Un point ne se déplace qu’en Tunisie : vérifiez la latitude et la longitude.');
      }
    }
    const k = await queryOne('SELECT * FROM app.releve_corriger($1, $2, $3, $4, $5, $6)', [
      req.params.id, d.nature, d.objetId, d.retourBrut, JSON.stringify(valeurs), d.motif ?? null,
    ]).catch(traduire);
    res.status(201).json({ id: k.id, nature: k.nature, retour_brut: k.retour_brut, corrige_le: k.corrige_le });
  })
);

// --- F6.4 : l'intégration -----------------------------------------------------------

export const integrationSchema = z
  .object({
    valider: z.boolean().default(false),
    circuitId: uuid.optional(),
    nouveauCircuit: z
      .object({
        nom: z.string().trim().min(2).max(200),
        code: z.string().trim().max(40).optional(),
        modeCollecte: z.enum(MODES_COLLECTE).optional(),
      })
      .strict()
      .optional(),
    // Aucun défaut : remplacer les arrêts du circuit, ou les compléter à la
    // suite, est un choix de la commune. L'aperçu se demande sans lui (il dit
    // ce que donnerait chacun) ; l'intégration l'exige.
    remplacerArrets: z.boolean().optional(),
    voyage: z.number().int().min(1).max(6).optional(),
  })
  .strict()
  .refine((d) => !(d.circuitId && d.nouveauCircuit), { message: 'Un circuit existant OU un nouveau circuit, pas les deux.' });

relevesTerrainRouter.post(
  '/:id/integration',
  requireAuth,
  requireRole('admin_commune'),
  asyncHandler(async (req, res) => {
    const d = integrationSchema.parse(req.body);
    if (!uuid.safeParse(req.params.id).success) throw new ApiError(404, 'Collecte introuvable.');
    const id = req.params.id;
    const auteur = compteDe(req);

    const resultat = await withTransaction(async (client) => {
      // Le geste du directeur, sous verrou : deux intégrations simultanées ne
      // posent pas deux fois les mêmes arrêts.
      await client.query('SELECT id FROM app.releve_verrouiller($1)', [id]).catch(traduire);
      const r = (await chargerReleve(client, id))!;
      const s = r.session;
      if (!['recue', 'validee'].includes(s.etat)) {
        throw new ApiError(409, `Cette collecte est « ${s.etat} » : elle ne s’intègre plus.`);
      }

      // Le voyage : celui de la demande, sinon celui de la collecte (un arrêt en connaît 1 à 6).
      let voyage = d.voyage ?? s.voyage ?? 1;
      if (d.voyage === undefined && s.voyage !== null && s.voyage > 6) {
        if (d.valider) throw new ApiError(422, `La collecte porte le voyage ${s.voyage} ; un circuit en compte 6 au plus : indiquez le voyage (voyage).`);
        voyage = 1;
      }
      const plan = planifierIntegration(r, voyage);
      const lesAvis: Avis[] = [...plan.avis];

      // Le circuit : celui qu'on désigne, sinon celui de la collecte, sinon le
      // circuit proposé que la commune a accepté ou rapproché ; ou un nouveau.
      const circuitDecide = r.elements.find((e) => e.nature === 'circuit' && (e.issue === 'accepte' || e.issue === 'rapproche'));
      const cibleId = d.circuitId ?? (d.nouveauCircuit ? null : s.circuit_id ?? circuitDecide?.registre_id ?? circuitDecide?.rapproche_de ?? null);
      let circuit: { id: string; nom: string; mode_collecte: string; vehicule_id: string | null } | null = null;
      if (cibleId) {
        circuit = (
          await client.query(
            'SELECT id, nom, mode_collecte, vehicule_id FROM circuits WHERE id = $1 AND commune_id = $2 AND deleted_at IS NULL',
            [cibleId, s.commune_id]
          )
        ).rows[0] ?? null;
        if (!circuit) throw new ApiError(404, 'Circuit introuvable dans la commune de la collecte.');
        if (plan.mode_releve && circuit.mode_collecte !== plan.mode_releve) {
          lesAvis.push(avis('mode_circuit_different', { declare: circuit.mode_collecte, releve: plan.mode_releve }));
        }
      }
      const enginDecide = r.elements.find((e) => e.nature === 'engin' && (e.issue === 'accepte' || e.issue === 'rapproche'));
      const engin = s.engin_id ?? enginDecide?.registre_id ?? enginDecide?.rapproche_de ?? null;
      if (circuit && engin && circuit.vehicule_id && circuit.vehicule_id !== engin) {
        lesAvis.push(avis('engin_different'));
      }
      const modeNouveau = d.nouveauCircuit ? d.nouveauCircuit.modeCollecte ?? plan.mode_releve : null;

      // Ce que le circuit porte déjà, et ce que chaque choix en ferait : les
      // arrêts en place, les doublons probables (même type à moins de 10 m,
      // constatés, jamais fusionnés), le tracé gardé ou remplacé.
      const existant = circuit
        ? (
            await client.query<{ arrets: string; troncons: string; trace_source: string | null; a_trace: boolean }>(
              `SELECT (SELECT count(*) FROM points_collecte WHERE circuit_id = c.id AND deleted_at IS NULL) AS arrets,
                      (SELECT count(*) FROM troncons_circuits WHERE circuit_id = c.id AND deleted_at IS NULL) AS troncons,
                      c.trace_source, c.trace IS NOT NULL AS a_trace
                 FROM circuits c WHERE c.id = $1`,
              [circuit.id]
            )
          ).rows[0]
        : null;
      const doublons = circuit && plan.arrets.length
        ? (
            await client.query<{ ordre: number; arret_id: string; arret_voyage: number; arret_ordre: number; type: string; distance_m: string }>(
              `SELECT a.ordre, p.id AS arret_id, p.voyage AS arret_voyage, p.ordre AS arret_ordre, p.type,
                      round(ST_Distance(p.geom::geography, ST_SetSRID(ST_MakePoint(a.lng, a.lat), 4326)::geography)::numeric, 1) AS distance_m
                 FROM jsonb_to_recordset($2::jsonb) AS a(ordre int, type text, lat float8, lng float8)
                 JOIN points_collecte p ON p.circuit_id = $1 AND p.deleted_at IS NULL AND p.type = a.type
                  AND ST_DWithin(p.geom::geography, ST_SetSRID(ST_MakePoint(a.lng, a.lat), 4326)::geography, 10)
                ORDER BY a.ordre, distance_m, p.ordre`,
              [circuit.id, JSON.stringify(plan.arrets.filter((a) => a.type).map((a) => ({ ordre: a.ordre, type: a.type, lat: a.lat, lng: a.lng })))]
            )
          ).rows.map((x) => ({ ...x, distance_m: Number(x.distance_m) }))
        : [];
      const traceEnPlace = existant?.a_trace ? existant.trace_source ?? 'inconnue' : null;
      const itineraireSelon = (remplacer: boolean): 'pose' | 'remplace' | 'prevu_garde' | 'existant_garde' | 'aucun' =>
        plan.lignes.length === 0 ? 'aucun'
          : !traceEnPlace ? 'pose'
            : ITINERAIRES_PREVUS.includes(traceEnPlace) ? 'prevu_garde'
              : remplacer ? 'remplace' : 'existant_garde';

      const apercu = {
        collecte: id,
        etat: s.etat,
        circuit: circuit ? { id: circuit.id, nom: circuit.nom, cree: false } : d.nouveauCircuit ? { id: null, nom: d.nouveauCircuit.nom, cree: true } : null,
        mode_collecte_releve: plan.mode_releve,
        voyage,
        remplacer_arrets: d.remplacerArrets ?? null,
        arrets: plan.arrets.map(({ point_releve_id, ...a }) => ({ ...a, point_releve_id })),
        points_sans_type: plan.points_sans_type,
        troncons: plan.troncons.map((t) => ({ numero: t.numero, mode_collecte: t.mode_collecte, sommets: t.sommets.length, debut: t.debut, fin: t.fin })),
        sommets_itineraire: plan.lignes.reduce((n, l) => n + l.length, 0),
        circuit_actuel: {
          arrets: Number(existant?.arrets ?? 0),
          troncons: Number(existant?.troncons ?? 0),
          trace_source: traceEnPlace,
        },
        doublons_probables: doublons,
        selon_choix: {
          remplacer: { arrets_retires: Number(existant?.arrets ?? 0), troncons_retires: plan.troncons.length ? Number(existant?.troncons ?? 0) : 0, itineraire: itineraireSelon(true) },
          completer: { arrets_retires: 0, troncons_retires: 0, itineraire: itineraireSelon(false) },
        },
        elements_en_attente: r.elements.filter((e) => e.issue === 'en_attente').map((e) => ({ id: e.id, nature: e.nature, valeur: e.valeur })),
        avis: lesAvis,
      };
      if (!d.valider) return { ...apercu, ecrit: false };

      // Ce qui empêche d'écrire, dit avant toute écriture.
      if (s.etat !== 'validee') throw new ApiError(409, 'Validez d’abord la collecte : seule une collecte validée s’intègre.');
      if (apercu.elements_en_attente.length) {
        throw new ApiError(
          409,
          `Décidez d’abord des éléments proposés (accepter, rapprocher ou rejeter) : ${apercu.elements_en_attente.map((e) => `${e.nature} « ${e.valeur} »`).join(', ')}.`
        );
      }
      if (!circuit && !d.nouveauCircuit) {
        throw new ApiError(422, 'Cette collecte ne désigne aucun circuit : choisissez un circuit de la commune (circuitId) ou créez-en un (nouveauCircuit).');
      }
      if (d.nouveauCircuit && !modeNouveau) {
        throw new ApiError(422, 'Aucun tronçon ne dit le type de collecte : indiquez le mode du nouveau circuit (nouveauCircuit.modeCollecte).');
      }
      if (plan.arrets.length === 0 && plan.lignes.length === 0) {
        throw new ApiError(422, 'Cette collecte ne porte ni point relevé avec position ni trace gardée : rien à intégrer.');
      }
      if (plan.points_sans_type.length) {
        throw new ApiError(
          422,
          `Le type de ${plan.points_sans_type.length > 1 ? 'ces points' : 'ce point'} n’a pas été relevé : ${plan.points_sans_type.map((n) => `point ${n}`).join(', ')}. Choisissez-le dans la fiche (corriger le type), ou écartez le point : SIIPI ne le devine pas.`
        );
      }
      if (d.remplacerArrets === undefined) {
        throw new ApiError(
          400,
          `Choisissez ce que deviennent les ${apercu.circuit_actuel.arrets} arrêt(s) du circuit : les remplacer, ou les compléter à la suite (remplacerArrets).`
        );
      }
      const remplacer = d.remplacerArrets;
      // Le type de chaque arrêt est connu (refus ci-dessus) : aucun n'entre « autre » par défaut.
      const aPoser: ArretAPoser[] = plan.arrets.flatMap(({ point_releve_id: _p, type, ...a }) => (type ? [{ ...a, type }] : []));

      let cree = false;
      if (!circuit) {
        circuit = (
          await client.query(
            `INSERT INTO circuits (commune_id, nom, code, mode_collecte, vehicule_id)
             VALUES ($1, $2, $3, $4, $5) RETURNING id, nom, mode_collecte, vehicule_id`,
            [s.commune_id, d.nouveauCircuit!.nom, d.nouveauCircuit!.code || null, modeNouveau, engin]
          )
        ).rows[0];
        cree = true;
      }

      const pose = await poserReleve(client, {
        circuitId: circuit!.id,
        communeId: s.commune_id,
        auteur,
        arrets: aPoser,
        sourceArrets: 'releve_terrain',
        remplacer,
        lignes: plan.lignes,
        traceSource: 'releve_terrain',
        fichier: `Relevé de terrain du ${s.jour_tunis} (${s.formulaire_titre_fr})`,
        garderItinerairePrevu: true,
        garderTraceExistante: !remplacer,
      });
      if (pose.itinerairePrevuGarde) lesAvis.push(avis('itineraire_prevu_garde', { source: pose.itinerairePrevuGarde }));
      if (pose.traceExistanteGardee) lesAvis.push(avis('trace_existante_gardee', { source: pose.traceExistanteGardee }));

      // Les tronçons, avec leur type : ceux d'avant partent en suppression
      // logique quand on remplace, sinon les nouveaux prennent la suite.
      let tronconsRetires = 0;
      if (remplacer && plan.troncons.length) {
        const x = await client.query(
          'UPDATE troncons_circuits SET deleted_at = now(), deleted_by = $1 WHERE circuit_id = $2 AND deleted_at IS NULL',
          [auteur, circuit!.id]
        );
        tronconsRetires = x.rowCount ?? 0;
      }
      const suite = Number(
        (await client.query('SELECT COALESCE(max(rang), 0) AS m FROM troncons_circuits WHERE circuit_id = $1 AND deleted_at IS NULL', [circuit!.id]))
          .rows[0].m
      );
      for (const t of plan.troncons) {
        await client.query(
          `INSERT INTO troncons_circuits (circuit_id, commune_id, rang, mode_collecte, geom, longueur_m, debut, fin,
                                          terrain_session_id, terrain_troncon_id, created_by)
           SELECT $1, $2, $3, $4, g, round(ST_Length(g::geography)::numeric, 1), $6, $7, $8, $9, $10
             FROM (SELECT ST_SetSRID(ST_GeomFromText($5), 4326) AS g) x`,
          [
            circuit!.id, s.commune_id, suite + t.numero, t.mode_collecte,
            `LINESTRING(${t.sommets.map(([x, y]) => `${x} ${y}`).join(',')})`,
            t.debut, t.fin, id, t.terrain_troncon_id, auteur,
          ]
        );
      }

      const bilan = {
        circuit_cree: cree,
        arrets_crees: pose.crees,
        arrets_remplaces: pose.remplaces,
        troncons_crees: plan.troncons.length,
        troncons_retires: tronconsRetires,
        itineraire: pose.tracePosee
          ? (traceEnPlace ? 'remplace' : 'pose')
          : pose.itinerairePrevuGarde ? 'prevu_garde' : pose.traceExistanteGardee ? 'existant_garde' : 'aucun',
        voyage,
        avis: lesAvis,
      };
      await client.query('SELECT id FROM app.releve_decider($1, $2, NULL, $3, $4)', [id, 'integree', circuit!.id, JSON.stringify(bilan)]).catch(traduire);
      return { ...apercu, remplacer_arrets: remplacer, avis: lesAvis, circuit: { id: circuit!.id, nom: circuit!.nom, cree }, ecrit: true, bilan };
    });

    res.status(resultat.ecrit ? 201 : 200).json(resultat);
  })
);
