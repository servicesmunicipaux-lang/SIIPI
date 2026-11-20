// Les formulaires de terrain (jalon F, F1, migration 105).
//
//   GET  /formulaires-terrain?communeId=…                 la liste (la commune : les siens, les types, les nationaux affectés ; la FNCT sans commune : les nationaux)
//   GET  /formulaires-terrain/en-service?communeId=…      les versions publiées en service dans une commune (ce que le téléphone téléchargera)
//   POST /formulaires-terrain/controle                     le contrôle d'un fichier, sans rien enregistrer (aperçu des erreurs)
//   POST /formulaires-terrain?communeId=…                 un formulaire nouveau, sa version 1 en brouillon
//   GET  /formulaires-terrain/versions/{id}                une version et sa définition (la lecture que fera l'application)
//   GET  /formulaires-terrain/versions/{id}/fichier        le fichier d'origine, pour le rouvrir dans Kobo
//   POST /formulaires-terrain/versions/{id}/publication    brouillon → publiée (la précédente publiée est retirée)
//   POST /formulaires-terrain/versions/{id}/retrait        → retirée, avec un motif
//   GET  /formulaires-terrain/{id}                         un formulaire, ses versions, ses affectations
//   PUT  /formulaires-terrain/{id}                         titres ; « type » (FNCT, national)
//   POST /formulaires-terrain/{id}/versions                une nouvelle version (téléversement)
//   PUT  /formulaires-terrain/{id}/affectation             toutes les communes ou une liste (FNCT, national, publié)
//   POST /formulaires-terrain/{id}/copie?communeId=…      la copie d'un formulaire type (commune) ou de tout formulaire (FNCT, en national)
//
// LES LITTÉRAUX AVANT « /:id » (CLAUDE.md § 5).
//
// QUI ÉCRIT. La FNCT écrit les formulaires nationaux ; le directeur, ceux de sa
// commune. La FNCT lit ceux d'une commune sans les modifier : la commune décide.
// La base le tient (politiques de la migration 105) ; la route le dit en mots.
//
// LE CONTRÔLE N'EST JAMAIS REPRIS DE L'ÉCRAN : à l'enregistrement, le fichier est
// relu et contrôlé de nouveau.

import { Router, type Request } from 'express';
import { z } from 'zod';
import type { PoolClient } from 'pg';
import { query, queryOne, withTransaction } from '../db.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { asyncHandler, ApiError } from '../middleware/errorHandler.js';
import { communeDemandee, communeRequise } from '../perimetre.js';
import { cheminAbsolu, empreinte, ecrire, lire } from '../services/fichiers.js';
import { lireXlsForm, type OptionsLecture, type ResultatXlsForm } from '../services/xlsform.js';

export const formulairesTerrainRouter = Router();

const OCTET_NUL = 'Un texte ne peut pas contenir de caractère nul (\\u0000).';
const sansOctetNul = (t: string) => !t.includes('\u0000');
const TAILLE_MAX = 8 * 1024 * 1024;

export const fichierFormulaireSchema = z
  .object({
    nomFichier: z.string().trim().min(1).max(255).refine(sansOctetNul, OCTET_NUL),
    contenu: z
      .string()
      .min(1, 'Le fichier est vide.')
      .max(11_200_000, 'Fichier trop volumineux (8 Mo au plus).')
      .regex(/^[A-Za-z0-9+/=\s]+$/, 'Contenu attendu en base64.'),
    // De rechange, quand la feuille settings n'a ni form_id ni form_title (le formulaire de
    // la FNCT n'en porte pas) : sinon tirés du nom du fichier. Au téléversement d'un formulaire
    // nouveau, un code donné l'emporte sur form_id, et l'écart est dit.
    code: z
      .string()
      .trim()
      .regex(/^[A-Za-z_][A-Za-z0-9_.-]{0,99}$/, 'Code : lettres, chiffres, _ . -, sans espace (100 caractères au plus).')
      .optional(),
    titreFr: z.string().trim().min(1).max(200).refine(sansOctetNul, OCTET_NUL).optional(),
    titreAr: z.string().trim().min(1).max(200).refine(sansOctetNul, OCTET_NUL).optional(),
  })
  .strict();

export const modificationFormulaireSchema = z
  .object({
    titreFr: z.string().trim().min(1).max(200).refine(sansOctetNul, OCTET_NUL).optional(),
    titreAr: z.string().trim().max(200).refine(sansOctetNul, OCTET_NUL).nullable().optional(),
    estType: z.boolean().optional(),
  })
  .strict();

export const retraitVersionSchema = z
  .object({ motif: z.string().trim().min(3, 'Un retrait se motive (3 caractères au moins).').max(500).refine(sansOctetNul, OCTET_NUL) })
  .strict();

export const affectationSchema = z
  .object({
    toutes: z.boolean(),
    communes: z.array(z.string().trim().min(1).max(100).refine(sansOctetNul, OCTET_NUL)).max(400).default([]),
  })
  .strict()
  .superRefine((d, ctx) => {
    if (d.toutes && d.communes.length > 0) {
      ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['communes'], message: 'Toutes les communes, ou une liste : pas les deux.' });
    }
  });

export const copieFormulaireSchema = z
  .object({
    versionId: z.string().uuid().optional(),
    code: z
      .string()
      .trim()
      .regex(/^[A-Za-z_][A-Za-z0-9_.-]{0,99}$/, 'Code : lettres, chiffres, _ . -, sans espace (100 caractères au plus).')
      .optional(),
    titreFr: z.string().trim().min(1).max(200).refine(sansOctetNul, OCTET_NUL).optional(),
  })
  .strict();

const uuid = z.string().uuid();
const idDe = (req: Request, nom = 'id') => {
  const r = uuid.safeParse(req.params[nom]);
  if (!r.success) throw new ApiError(404, 'Formulaire introuvable.');
  return r.data;
};

const roles = [requireAuth, requireRole('admin_commune', 'super_admin_fnct')];
const estFnct = (req: Request) => req.user?.role === 'super_admin_fnct';

const COMMUNE_DECIDE = 'Ce formulaire est celui d’une commune : elle seule le modifie, le publie ou le retire ; la FNCT le lit, et peut le copier en formulaire national.';
const NATIONAL_FNCT = 'Ce formulaire est national : la FNCT seule le modifie, le publie ou le retire ; la commune peut le copier si c’est un formulaire type.';

/** Qui peut écrire sur un formulaire : dit en mots avant que la base ne refuse. */
function exigerEcriture(req: Request, communeDuFormulaire: string | null) {
  if (communeDuFormulaire === null && !estFnct(req)) throw new ApiError(403, NATIONAL_FNCT);
  if (communeDuFormulaire !== null && estFnct(req)) throw new ApiError(403, COMMUNE_DECIDE);
}

// ---------------------------------------------------------------------------
// Le fichier
// ---------------------------------------------------------------------------
type FichierLu = { octets: Buffer; sha256: string; chemin: string; resultat: ResultatXlsForm };

function lireFichier(contenu: string, options: OptionsLecture = {}): FichierLu {
  const octets = Buffer.from(contenu, 'base64');
  if (octets.length === 0) throw new ApiError(400, 'Le fichier est vide.');
  if (octets.length > TAILLE_MAX) throw new ApiError(413, 'Fichier trop volumineux : un formulaire pèse 8 Mo au plus.');
  const sha256 = empreinte(octets);
  return { octets, sha256, chemin: `_formulaires_terrain/${sha256.slice(0, 2)}/${sha256}.xlsx`, resultat: lireXlsForm(octets, options) };
}

const optionsDe = (d: z.infer<typeof fichierFormulaireSchema>): OptionsLecture => ({
  nomFichier: d.nomFichier, code: d.code, titre: { fr: d.titreFr ?? null, ar: d.titreAr ?? null },
});

/** Le refus d'un fichier hors du sous-ensemble : 422, avec chaque erreur et chaque avis. */
function refuserFichier(res: import('express').Response, r: ResultatXlsForm) {
  const premiere = r.erreurs[0];
  res.status(422).json({
    error: `Formulaire refusé (${r.erreurs.length} erreur${r.erreurs.length > 1 ? 's' : ''}) : ${premiere.feuille === 'classeur' ? '' : `feuille ${premiere.feuille}, `}${premiere.message}`,
    erreurs: r.erreurs,
    avis: r.avis,
  });
}

/**
 * Le fichier d'origine, écrit une fois sur le volume, rangé par son empreinte :
 * le même fichier téléversé deux fois (ou copié) n'occupe qu'une place, et une
 * écriture qui échoue en cours de route se refait à l'identique.
 */
async function conserver(f: FichierLu) {
  try {
    await ecrire(f.chemin, f.octets);
  } catch {
    throw new ApiError(
      503,
      'Le fichier d’origine n’a pas pu être écrit sur le volume de stockage : rien n’a été enregistré. Vérifier que le volume est monté et accessible en écriture.'
    );
  }
}

const COLONNES_VERSION = `v.id, v.formulaire_id, v.commune_id, v.numero, v.etat, v.origine, v.version_xlsform, v.fichier_nom, v.fichier_sha256,
  v.fichier_taille, v.copie_de_version_id, v.avis, v.created_at, v.publie_le, v.retire_le, v.motif_retrait`;

async function inscrireVersion(
  client: PoolClient,
  formulaireId: string,
  f: { nom: string; chemin: string; sha256: string; taille: number },
  r: { definition: unknown; avis: unknown; version: string | null },
  origine: 'televersement' | 'copie',
  copieDe: string | null
) {
  // Deux téléversements du même formulaire se suivent : le second prend le numéro suivant.
  await client.query(`SELECT pg_advisory_xact_lock(hashtext('formulaire_terrain:' || $1))`, [formulaireId]);
  const numero = (await client.query<{ n: number }>(
    'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [formulaireId]
  )).rows[0].n;
  const v = await client.query(
    `INSERT INTO formulaires_terrain_versions
       (formulaire_id, numero, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille,
        copie_de_version_id, televerse_par)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, app.current_user_id())
     RETURNING id, numero, etat`,
    [formulaireId, numero, origine, JSON.stringify(r.definition), JSON.stringify(r.avis), r.version, f.nom, f.chemin, f.sha256, f.taille, copieDe]
  );
  await client.query('UPDATE formulaires_terrain SET updated_at = now() WHERE id = $1', [formulaireId]);
  return v.rows[0] as { id: string; numero: number; etat: string };
}

// Ce que la base refuse et qu'il faut dire en mots.
function traduireErreur(err: unknown): never {
  if (err instanceof ApiError) throw err;
  const e = err as { code?: string; constraint?: string; message?: string };
  const m = e.message ?? '';
  for (const prefixe of ['VERSION_FIGEE: ', 'AFFECTATION_REFUSEE: ', 'AFFECTATION_FIGEE: ', 'TYPE_REFUSE: ', 'MOTIF_REQUIS: ']) {
    if (m.startsWith(prefixe)) {
      const texte = m.slice(prefixe.length);
      throw new ApiError(prefixe === 'MOTIF_REQUIS: ' ? 400 : 409, texte.charAt(0).toUpperCase() + texte.slice(1));
    }
  }
  if (m.startsWith('VERSION_INTROUVABLE')) throw new ApiError(404, 'Version introuvable.');
  if (e.code === '42501') throw new ApiError(404, 'Formulaire introuvable.');
  if (e.code === '23505' && e.constraint === 'uq_formulaires_terrain_code') {
    throw new ApiError(409, 'Un formulaire de ce code existe déjà dans ce périmètre : téléversez une nouvelle version de ce formulaire, ou changez form_id (ou le code de la copie).');
  }
  if (e.code === '23503' && /commune/.test(e.constraint ?? '')) throw new ApiError(404, 'Commune introuvable.');
  throw err;
}

// ---------------------------------------------------------------------------
// Lectures
// ---------------------------------------------------------------------------
const LISTE_SQL = `
  SELECT f.id, f.commune_id, c.name AS commune_nom, f.code, f.titre_fr, f.titre_ar, f.est_type, f.copie_de_version_id,
         src.code AS copie_de_code, src_v.numero AS copie_de_numero,
         f.created_at, f.updated_at,
         (SELECT count(*)::int FROM formulaires_terrain_versions v WHERE v.formulaire_id = f.id) AS versions,
         (SELECT jsonb_build_object('id', v.id, 'numero', v.numero, 'etat', v.etat)
            FROM formulaires_terrain_versions v WHERE v.formulaire_id = f.id ORDER BY v.numero DESC LIMIT 1) AS derniere_version,
         (SELECT jsonb_build_object('id', v.id, 'numero', v.numero, 'publie_le', v.publie_le)
            FROM formulaires_terrain_versions v WHERE v.formulaire_id = f.id AND v.etat = 'publie') AS version_publiee,
         (SELECT EXISTS (SELECT 1 FROM formulaires_terrain_affectations a WHERE a.formulaire_id = f.id AND a.retire_le IS NULL AND a.commune_id IS NULL)) AS affecte_a_toutes,
         (SELECT count(*)::int FROM formulaires_terrain_affectations a WHERE a.formulaire_id = f.id AND a.retire_le IS NULL AND a.commune_id IS NOT NULL) AS communes_affectees,
         -- Affecté sans version publiée : le téléphone ne recevrait rien. L'écran le dit,
         -- au lieu de montrer « affecté à toutes » comme si le formulaire était en service.
         (EXISTS (SELECT 1 FROM formulaires_terrain_affectations a WHERE a.formulaire_id = f.id AND a.retire_le IS NULL)
          AND NOT EXISTS (SELECT 1 FROM formulaires_terrain_versions v WHERE v.formulaire_id = f.id AND v.etat = 'publie')) AS affecte_sans_version
    FROM formulaires_terrain f
    LEFT JOIN communes c ON c.id = f.commune_id
    LEFT JOIN formulaires_terrain_versions src_v ON src_v.id = f.copie_de_version_id
    LEFT JOIN formulaires_terrain src ON src.id = src_v.formulaire_id`;

/**
 * Une commune hors du périmètre de l'appelant est introuvable (CLAUDE.md § 5),
 * même quand la liste ne montrerait que des formulaires nationaux : sinon elle
 * révélerait ceux affectés à une autre commune. La FNCT lit toutes les communes.
 */
async function exigerCommuneLisible(req: Request, communeId: string) {
  if (/[\u0000-\u001f]/.test(communeId)) throw new ApiError(404, 'Commune introuvable.');
  if (estFnct(req)) return;
  const ok = await queryOne<{ ok: boolean }>('SELECT $1 = ANY(app.mes_communes()) AS ok', [communeId]);
  if (!ok?.ok) throw new ApiError(404, 'Commune introuvable.');
}

formulairesTerrainRouter.get(
  '/',
  ...roles,
  asyncHandler(async (req, res) => {
    const communeId = communeDemandee(req);
    if (communeId) await exigerCommuneLisible(req, communeId);
    if (!communeId) {
      // La FNCT sans commune : la bibliothèque nationale.
      return res.json(await query(`${LISTE_SQL} WHERE f.commune_id IS NULL ORDER BY f.est_type DESC, f.titre_fr, f.code`));
    }
    // Une commune : les siens, puis les nationaux qu'elle peut lire (types, ou affectés à elle ou à toutes).
    res.json(
      await query(
        `${LISTE_SQL}
          WHERE f.commune_id = $1
             OR (f.commune_id IS NULL AND (f.est_type OR EXISTS (
                   SELECT 1 FROM formulaires_terrain_affectations a
                    WHERE a.formulaire_id = f.id AND a.retire_le IS NULL AND (a.commune_id IS NULL OR a.commune_id = $1))))
          ORDER BY (f.commune_id IS NULL), f.est_type DESC, f.titre_fr, f.code`,
        [communeId]
      )
    );
  })
);

formulairesTerrainRouter.get(
  '/en-service',
  ...roles,
  asyncHandler(async (req, res) => {
    const communeId = communeRequise(req);
    await exigerCommuneLisible(req, communeId);
    res.json(await query('SELECT * FROM app.formulaires_terrain_en_service($1)', [communeId]));
  })
);

formulairesTerrainRouter.post(
  '/controle',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = fichierFormulaireSchema.parse(req.body);
    const f = lireFichier(d.contenu, optionsDe(d));
    res.json({
      fichier: d.nomFichier,
      valide: f.resultat.valide,
      erreurs: f.resultat.erreurs,
      avis: f.resultat.avis,
      resume: f.resultat.resume,
      definition: f.resultat.definition,
    });
  })
);

// ---------------------------------------------------------------------------
// Un formulaire nouveau
// ---------------------------------------------------------------------------
formulairesTerrainRouter.post(
  '/',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = fichierFormulaireSchema.parse(req.body);
    // La FNCT conçoit des formulaires nationaux ; une commune, les siens.
    let communeId: string | null = null;
    if (estFnct(req)) {
      if (typeof req.query.communeId === 'string' && req.query.communeId !== '') {
        throw new ApiError(403, 'La FNCT téléverse des formulaires nationaux, qu’elle affecte ensuite ; une commune téléverse les siens. Retirez communeId.');
      }
    } else {
      communeId = communeRequise(req);
      const ok = await queryOne<{ ok: boolean }>('SELECT app.peut_emettre_document($1) AS ok', [communeId]);
      if (!ok?.ok) throw new ApiError(404, 'Commune introuvable.');
    }
    const f = lireFichier(d.contenu, optionsDe(d));
    if (!f.resultat.valide || !f.resultat.definition) return refuserFichier(res, f.resultat);
    const lue = f.resultat.definition;
    const avis = [...f.resultat.avis];
    // Un code donné l'emporte sur form_id : la définition porte le code du formulaire (le
    // téléphone range un formulaire par cet identifiant), et l'écart avec le fichier est dit.
    const def = d.code && d.code !== lue.formulaire.id ? { ...lue, formulaire: { ...lue.formulaire, id: d.code } } : lue;
    if (def !== lue) {
      avis.push({
        feuille: 'settings', ligne: null, colonne: 'form_id',
        message: `Le form_id du fichier (${lue.formulaire.id}) n’est pas le code donné (${d.code}) : la définition porte le code donné.`,
      });
    }
    await conserver(f);
    try {
      const sortie = await withTransaction(async (client) => {
        const form = await client.query<{ id: string }>(
          `INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, cree_par)
           VALUES ($1, $2, $3, $4, app.current_user_id()) RETURNING id`,
          [communeId, def.formulaire.id, d.titreFr ?? def.formulaire.titre.fr, d.titreAr ?? def.formulaire.titre.ar]
        );
        const version = await inscrireVersion(
          client, form.rows[0].id,
          { nom: d.nomFichier, chemin: f.chemin, sha256: f.sha256, taille: f.octets.length },
          { definition: def, avis, version: def.formulaire.version },
          'televersement', null
        );
        return { formulaireId: form.rows[0].id, version };
      });
      res.status(201).json({ ...sortie, avis, resume: f.resultat.resume });
    } catch (err) {
      traduireErreur(err);
    }
  })
);

// ---------------------------------------------------------------------------
// Les versions — littéraux avant « /:id »
// ---------------------------------------------------------------------------
async function versionLisible(id: string) {
  const v = await queryOne<{ id: string; formulaire_id: string; commune_id: string | null; etat: string; fichier_chemin: string; fichier_nom: string; definition: unknown }>(
    `SELECT ${COLONNES_VERSION}, v.fichier_chemin, v.definition, f.code, f.titre_fr, f.titre_ar
       FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id
      WHERE v.id = $1`,
    [id]
  );
  if (!v) throw new ApiError(404, 'Version introuvable.');
  return v;
}

formulairesTerrainRouter.get(
  '/versions/:id',
  ...roles,
  asyncHandler(async (req, res) => {
    const { fichier_chemin: _chemin, ...v } = await versionLisible(idDe(req));
    res.json(v);
  })
);

formulairesTerrainRouter.get(
  '/versions/:id/fichier',
  ...roles,
  asyncHandler(async (req, res) => {
    const v = await versionLisible(idDe(req));
    let octets: Buffer;
    try {
      cheminAbsolu(v.fichier_chemin);
      octets = await lire(v.fichier_chemin);
    } catch {
      throw new ApiError(
        503,
        'Le fichier d’origine est absent du volume de stockage. Restaurez-le depuis la sauvegarde (son empreinte est gardée avec la version).'
      );
    }
    const nom = v.fichier_nom.replace(/[^\p{L}\p{N}._ -]/gu, '_');
    res.setHeader('Content-Type', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    res.setHeader('Content-Disposition', `attachment; filename="${nom.replace(/"/g, '')}"; filename*=UTF-8''${encodeURIComponent(v.fichier_nom)}`);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.send(octets);
  })
);

formulairesTerrainRouter.post(
  '/versions/:id/publication',
  ...roles,
  asyncHandler(async (req, res) => {
    const v = await versionLisible(idDe(req));
    exigerEcriture(req, v.commune_id);
    try {
      const r = await withTransaction(async (client) => (await client.query('SELECT * FROM app.publier_version_formulaire($1)', [v.id])).rows[0]);
      res.json({ id: r.id, numero: r.numero, etat: r.etat, publie_le: r.publie_le });
    } catch (err) {
      traduireErreur(err);
    }
  })
);

formulairesTerrainRouter.post(
  '/versions/:id/retrait',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = retraitVersionSchema.parse(req.body);
    const v = await versionLisible(idDe(req));
    exigerEcriture(req, v.commune_id);
    try {
      const r = await withTransaction(async (client) => (await client.query('SELECT * FROM app.retirer_version_formulaire($1, $2)', [v.id, d.motif])).rows[0]);
      res.json({ id: r.id, numero: r.numero, etat: r.etat, retire_le: r.retire_le, motif_retrait: r.motif_retrait });
    } catch (err) {
      traduireErreur(err);
    }
  })
);

// ---------------------------------------------------------------------------
// Un formulaire
// ---------------------------------------------------------------------------
async function formulaireLisible(id: string) {
  const f = await queryOne<{ id: string; commune_id: string | null; est_type: boolean; code: string; titre_fr: string; titre_ar: string | null; version_publiee: unknown }>(
    `${LISTE_SQL} WHERE f.id = $1`,
    [id]
  );
  if (!f) throw new ApiError(404, 'Formulaire introuvable.');
  return f;
}

formulairesTerrainRouter.get(
  '/:id',
  ...roles,
  asyncHandler(async (req, res) => {
    const f = await formulaireLisible(idDe(req));
    const versions = await query(`SELECT ${COLONNES_VERSION} FROM formulaires_terrain_versions v WHERE v.formulaire_id = $1 ORDER BY v.numero DESC`, [f.id]);
    const affectations = await query(
      `SELECT a.id, a.commune_id, c.name AS commune_nom, a.affecte_le, a.retire_le
         FROM formulaires_terrain_affectations a LEFT JOIN communes c ON c.id = a.commune_id
        WHERE a.formulaire_id = $1 ORDER BY a.retire_le IS NULL DESC, a.affecte_le DESC`,
      [f.id]
    );
    res.json({ ...f, versions_liste: versions, affectations });
  })
);

formulairesTerrainRouter.put(
  '/:id',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = modificationFormulaireSchema.parse(req.body);
    const f = await formulaireLisible(idDe(req));
    exigerEcriture(req, f.commune_id);
    if (d.estType !== undefined && f.commune_id !== null) {
      throw new ApiError(409, 'Un formulaire type est national. La FNCT copie d’abord ce formulaire en formulaire national, puis le marque « type ».');
    }
    // Un type sans version publiée : chaque commune le verrait sans pouvoir ni le lire
    // ni le copier. La base le refuse aussi (migration 106).
    if (d.estType === true && !f.est_type && !f.version_publiee) {
      throw new ApiError(409, 'Publiez une version de ce formulaire avant d’en faire un formulaire type.');
    }
    try {
      await withTransaction((client) =>
        client.query(
          `UPDATE formulaires_terrain
              SET titre_fr = COALESCE($2, titre_fr),
                  titre_ar = CASE WHEN $3::boolean THEN $4 ELSE titre_ar END,
                  est_type = COALESCE($5, est_type),
                  updated_at = now()
            WHERE id = $1`,
          [f.id, d.titreFr ?? null, d.titreAr !== undefined, d.titreAr ?? null, d.estType ?? null]
        )
      );
    } catch (err) {
      traduireErreur(err);
    }
    res.json(await formulaireLisible(f.id));
  })
);

formulairesTerrainRouter.post(
  '/:id/versions',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = fichierFormulaireSchema.parse(req.body);
    const form = await formulaireLisible(idDe(req));
    exigerEcriture(req, form.commune_id);
    // Sans form_id, la version prend le code du formulaire, pas le nom du fichier.
    const f = lireFichier(d.contenu, { nomFichier: d.nomFichier, code: form.code, titre: { fr: form.titre_fr, ar: form.titre_ar } });
    if (!f.resultat.valide || !f.resultat.definition) return refuserFichier(res, f.resultat);
    const def = f.resultat.definition;
    const avis = [...f.resultat.avis];
    if (def.formulaire.id !== form.code) {
      avis.push({
        feuille: 'settings', ligne: null, colonne: 'form_id',
        message: `Le form_id du fichier (${def.formulaire.id}) n’est pas le code du formulaire (${form.code}) : la version est rangée sous ce formulaire.`,
      });
    }
    await conserver(f);
    try {
      const version = await withTransaction((client) =>
        inscrireVersion(
          client, form.id,
          { nom: d.nomFichier, chemin: f.chemin, sha256: f.sha256, taille: f.octets.length },
          { definition: def, avis, version: def.formulaire.version },
          'televersement', null
        )
      );
      res.status(201).json({ formulaireId: form.id, version, avis, resume: f.resultat.resume });
    } catch (err) {
      traduireErreur(err);
    }
  })
);

formulairesTerrainRouter.put(
  '/:id/affectation',
  requireAuth,
  requireRole('super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const d = affectationSchema.parse(req.body);
    const f = await formulaireLisible(idDe(req));
    if (f.commune_id !== null) {
      throw new ApiError(409, 'Un formulaire conçu par une commune reste dans cette commune ; il ne s’affecte pas à d’autres. La FNCT peut le copier en formulaire national.');
    }
    const voulues = [...new Set(d.communes)];
    if (voulues.length > 0) {
      const connues = await query<{ id: string }>('SELECT id FROM communes WHERE id = ANY($1::text[]) AND est_demo IS NOT TRUE', [voulues]);
      const inconnues = voulues.filter((c) => !connues.some((k) => k.id === c));
      if (inconnues.length > 0) throw new ApiError(400, `Commune inconnue : ${inconnues.slice(0, 5).join(', ')}. Choisissez des communes du référentiel.`);
    }
    try {
      await withTransaction(async (client) => {
        await client.query(`SELECT pg_advisory_xact_lock(hashtext('formulaire_terrain:' || $1))`, [f.id]);
        const enCours = (await client.query<{ id: string; commune_id: string | null }>(
          'SELECT id, commune_id FROM formulaires_terrain_affectations WHERE formulaire_id = $1 AND retire_le IS NULL', [f.id]
        )).rows;
        const cible = new Set<string | null>(d.toutes ? [null] : voulues);
        // Ce qui n'est plus voulu se clôt ; ce qui l'est déjà reste tel quel, avec sa date.
        for (const a of enCours) {
          if (!cible.has(a.commune_id)) {
            await client.query('UPDATE formulaires_terrain_affectations SET retire_le = now(), retire_par = app.current_user_id() WHERE id = $1', [a.id]);
          }
        }
        for (const c of cible) {
          if (enCours.some((a) => a.commune_id === c)) continue;
          await client.query(
            'INSERT INTO formulaires_terrain_affectations (formulaire_id, commune_id, affecte_par) VALUES ($1, $2, app.current_user_id())',
            [f.id, c]
          );
        }
      });
    } catch (err) {
      traduireErreur(err);
    }
    const affectations = await query(
      `SELECT a.id, a.commune_id, c.name AS commune_nom, a.affecte_le, a.retire_le
         FROM formulaires_terrain_affectations a LEFT JOIN communes c ON c.id = a.commune_id
        WHERE a.formulaire_id = $1 AND a.retire_le IS NULL ORDER BY c.name NULLS FIRST`,
      [f.id]
    );
    res.json({ formulaireId: f.id, toutes: d.toutes, affectations });
  })
);

formulairesTerrainRouter.post(
  '/:id/copie',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = copieFormulaireSchema.parse(req.body ?? {});
    const source = await formulaireLisible(idDe(req));
    let communeId: string | null = null;
    if (estFnct(req)) {
      // La FNCT copie tout formulaire (celui d'une commune compris) en formulaire national.
      if (typeof req.query.communeId === 'string' && req.query.communeId !== '') {
        throw new ApiError(403, 'La FNCT copie un formulaire en formulaire national ; une commune copie un formulaire type dans la sienne. Retirez communeId.');
      }
    } else {
      // La commune d'abord : hors du périmètre (ou illisible), elle est introuvable,
      // quel que soit le formulaire désigné.
      communeId = communeRequise(req);
      const ok = await queryOne<{ ok: boolean }>('SELECT app.peut_emettre_document($1) AS ok', [communeId]);
      if (!ok?.ok) throw new ApiError(404, 'Commune introuvable.');
      if (!(source.commune_id === null && source.est_type)) {
        throw new ApiError(403, 'Une commune copie un formulaire type de la bibliothèque nationale ; ce formulaire n’en est pas un.');
      }
    }
    // La version copiée : celle demandée, sinon la publiée ; jamais un brouillon qu'on ne verrait pas.
    const v = await queryOne<{ id: string; definition: { formulaire: { id: string; titre: { fr: string; ar: string | null } } }; avis: unknown; version_xlsform: string | null;
                                fichier_nom: string; fichier_chemin: string; fichier_sha256: string; fichier_taille: number; etat: string }>(
      `SELECT v.id, v.definition, v.avis, v.version_xlsform, v.fichier_nom, v.fichier_chemin, v.fichier_sha256, v.fichier_taille, v.etat
         FROM formulaires_terrain_versions v
        WHERE v.formulaire_id = $1 AND ($2::uuid IS NULL AND v.etat = 'publie' OR v.id = $2::uuid)`,
      [source.id, d.versionId ?? null]
    );
    if (!v) {
      throw new ApiError(d.versionId ? 404 : 409, d.versionId ? 'Version introuvable.' : 'Ce formulaire n’a aucune version publiée : désignez la version à copier (versionId).');
    }
    // Le téléphone range un formulaire par l'identifiant de sa définition : celle de la
    // copie porte le code de la copie, et l'écart avec le fichier d'origine est dit.
    const code = d.code ?? source.code;
    const definition = { ...v.definition, formulaire: { ...v.definition.formulaire, id: code } };
    const avis = Array.isArray(v.avis) ? [...v.avis] : [];
    if (v.definition.formulaire.id !== code) {
      avis.push({
        feuille: 'settings', ligne: null, colonne: 'form_id',
        message: `Le form_id du fichier (${v.definition.formulaire.id}) n’est pas le code de la copie (${code}) : la définition porte le code de la copie. Corrigez form_id avant de téléverser une nouvelle version.`,
      });
    }
    try {
      const sortie = await withTransaction(async (client) => {
        const form = await client.query<{ id: string }>(
          `INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, copie_de_version_id, cree_par)
           VALUES ($1, $2, $3, $4, $5, app.current_user_id()) RETURNING id`,
          [communeId, code, d.titreFr ?? source.titre_fr, source.titre_ar, v.id]
        );
        const version = await inscrireVersion(
          client, form.rows[0].id,
          { nom: v.fichier_nom, chemin: v.fichier_chemin, sha256: v.fichier_sha256, taille: v.fichier_taille },
          { definition, avis, version: v.version_xlsform },
          'copie', v.id
        );
        return { formulaireId: form.rows[0].id, version };
      });
      res.status(201).json(sortie);
    } catch (err) {
      traduireErreur(err);
    }
  })
);
