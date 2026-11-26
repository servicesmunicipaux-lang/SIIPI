// ---------------------------------------------------------------------------
// Comptes et accès — tenus par la commune, pas par un fichier de démarrage.
//
// Le cadre du service propreté sait qui entre et qui part ; un référentiel des
// accès tenu par des développeurs est faux le lendemain de la livraison. Ces
// routes lui donnent la main.
//
// Le mot de passe provisoire part par courriel à la personne (B1.2, v0.15.47)
// quand un serveur SMTP est désigné, et n'est alors PAS rendu à l'écran : le
// cadre n'a pas à le connaître. Un courriel n'est pas un coffre-fort, et c'est
// pourquoi un mot de passe provisoire n'ouvre que son propre remplacement
// (v0.15.24) : intercepté, il ne donne accès à rien d'autre qu'à ce geste, que
// la personne verra échouer. Sans serveur, ou si l'envoi échoue, il s'affiche
// une fois, comme avant, et le cadre le transmet de vive voix.
//
// Ce qu'elles ne font délibérément pas :
//   - permettre de LIRE un mot de passe existant. Aucun n'est stocké en clair,
//     et c'est voulu : on réinitialise, on ne consulte pas.
// ---------------------------------------------------------------------------

import { Router } from 'express';
import { z } from 'zod';
import bcrypt from 'bcryptjs';
import { MOT_DE_PASSE_PUBLIC, motDePasseProvisoire } from '../motDePassePublic.js';
import { query, queryOne } from '../db.js';
import { requireAuth, requireRole, signToken } from '../middleware/auth.js';
import { asyncHandler, ApiError } from '../middleware/errorHandler.js';
import { communeDemandee } from '../perimetre.js';
import { config } from '../config.js';
import { envoyerCourriel } from '../services/courriel.js';
import { completer, fusionner, preferencesSchema } from '../preferences.js';

export const comptesRouter = Router();

const COMPTE_SELECT = `
  SELECT u.id, u.email, u.full_name, u.role, u.commune_id, c.name AS commune_nom,
         u.phone, u.is_active, u.mot_de_passe_provisoire, u.derniere_connexion,
         u.created_at, a.full_name AS cree_par_nom
    FROM users u
    LEFT JOIN communes c ON c.id = u.commune_id
    LEFT JOIN users a    ON a.id = u.cree_par
`;

// Rôles qu'une commune peut attribuer. « super_admin_fnct » en est absent, et
// le déclencheur de la migration 030 le refuserait de toute façon : la règle
// est posée deux fois, dont une fois là où elle ne se contourne pas.
// « agent_terrain » (jalon F, F2.1) : un compte de l'application de terrain,
// rattaché à la commune qui le crée ; il ne lit rien des tables de SIIPI.
const ROLES_COMMUNAUX = ['admin_commune', 'gestionnaire_prestataire', 'citoyen', 'agent_terrain'] as const;

// --- Liste ------------------------------------------------------------------

comptesRouter.get(
  '/',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const communeId = communeDemandee(req);
    const lignes = communeId
      ? await query(
          `${COMPTE_SELECT} WHERE u.deleted_at IS NULL AND u.commune_id = $1 ORDER BY u.role, u.full_name`,
          [communeId]
        )
      : await query(`${COMPTE_SELECT} WHERE u.deleted_at IS NULL ORDER BY u.commune_id, u.role, u.full_name`);
    res.json(lignes);
  })
);

// --- Le courriel du mot de passe provisoire ------------------------------------

/**
 * Envoie le mot de passe provisoire à son titulaire. Rend ce que la réponse
 * HTTP dit au cadre : le statut de l'envoi, et le mot de passe SEULEMENT s'il
 * n'est pas parti — il faut bien que quelqu'un puisse le transmettre.
 */
async function transmettreProvisoire(
  adresse: string, nom: string, provisoire: string, nouveau: boolean
): Promise<{ courriel: { statut: 'envoye' | 'echec' | 'non_configure'; erreur?: string }; motDePasseProvisoire?: string }> {
  const portail = config.courriel.portail.replace(/\/$/, '');
  const texte = [
    `Bonjour ${nom},`,
    '',
    nouveau
      ? 'Un compte SIIPI vient d’être ouvert à votre nom par votre commune.'
      : 'Le mot de passe de votre compte SIIPI vient d’être réinitialisé par votre commune.',
    '',
    `Adresse de connexion : ${portail}`,
    `Identifiant : ${adresse}`,
    `Mot de passe provisoire : ${provisoire}`,
    '',
    'Ce mot de passe ne sert qu’à une chose : choisir le vôtre, à la première connexion.',
    'Si vous n’attendiez pas ce message, prévenez le service propreté de votre commune.',
  ].join('\n');
  const r = await envoyerCourriel(adresse, nouveau ? 'Votre compte SIIPI' : 'Votre nouveau mot de passe SIIPI', texte);
  return r.statut === 'envoye'
    ? { courriel: { statut: 'envoye' } }
    : { courriel: r, motDePasseProvisoire: provisoire };
}

// --- Création ---------------------------------------------------------------

const creationSchema = z.object({
  email: z.string().email(),
  fullName: z.string().min(3),
  role: z.enum(ROLES_COMMUNAUX),
  communeId: z.string().optional(),
  phone: z.string().optional(),
});

comptesRouter.post(
  '/',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const d = creationSchema.parse(req.body);
    const commune = d.communeId ?? communeDemandee(req);
    if (!commune) throw new ApiError(400, 'Commune de rattachement requise.');

    const existant = await queryOne<{ id: string; deleted_at: string | null }>(
      'SELECT id, deleted_at FROM users WHERE lower(email) = lower($1)',
      [d.email]
    );
    if (existant) {
      // On ne réactive pas silencieusement un compte supprimé : la personne
      // qui revient dans le service mérite une décision explicite, pas un
      // effet de bord.
      throw new ApiError(409, 'Cette adresse électronique est déjà utilisée par un compte.');
    }

    const provisoire = motDePasseProvisoire();
    const cree = await queryOne<{ id: string }>(
      `INSERT INTO users (email, password_hash, full_name, role, commune_id, phone,
                          mot_de_passe_provisoire, cree_par)
       VALUES (lower($1), $2, $3, $4, $5, $6, true, $7)
       RETURNING id`,
      [d.email, await bcrypt.hash(provisoire, 12), d.fullName, d.role, commune, d.phone ?? null, req.user!.sub]
    );

    const compte = await queryOne(`${COMPTE_SELECT} WHERE u.id = $1`, [cree!.id]);
    // Le mot de passe part par courriel ; s'il n'est pas parti, il n'apparaît
    // QUE dans cette réponse : il n'est stocké nulle part en clair et ne pourra
    // pas être relu.
    res.status(201).json({ ...(compte as object), ...(await transmettreProvisoire(d.email.toLowerCase(), d.fullName, provisoire, true)) });
  })
);

// --- Changement de son propre mot de passe ----------------------------------
//
// DÉCLARÉE AVANT « /:id » — et c'est la raison d'être de ce commentaire.
// Express retient la première route qui correspond : « /:id/mot-de-passe »
// placée plus haut aurait capté « /moi/mot-de-passe » avec id = « moi », que
// PostgreSQL aurait ensuite refusé comme identifiant invalide. L'utilisateur
// aurait lu « erreur du serveur » en essayant de changer son mot de passe, et
// rien dans le message n'aurait indiqué l'ordre des routes.
//
// Ouverte à tous les rôles : c'est ce qui permet à un agent de remplacer le
// mot de passe provisoire que son cadre lui a dicté, sans repasser par lui.

const changementSchema = z.object({
  motDePasseActuel: z.string().min(1),
  nouveauMotDePasse: z.string().min(10, 'Dix caractères au minimum.'),
});

comptesRouter.post(
  '/moi/mot-de-passe',
  requireAuth,
  asyncHandler(async (req, res) => {
    const d = changementSchema.parse(req.body);
    const moi = await queryOne<{ password_hash: string }>(
      'SELECT password_hash FROM users WHERE id = $1 AND deleted_at IS NULL',
      [req.user!.sub]
    );
    if (!moi || !(await bcrypt.compare(d.motDePasseActuel, moi.password_hash))) {
      throw new ApiError(401, 'Mot de passe actuel incorrect.');
    }
    if (d.motDePasseActuel === d.nouveauMotDePasse) {
      throw new ApiError(400, 'Le nouveau mot de passe doit différer de l’actuel.');
    }
    // Le mot de passe des comptes de démonstration est écrit dans le dépôt :
    // le choisir rouvrirait le compte à quiconque a lu le code. Refusé partout,
    // pas seulement en production — on ne l'apprend pas en déployant.
    if (d.nouveauMotDePasse === MOT_DE_PASSE_PUBLIC) {
      throw new ApiError(400, 'Ce mot de passe est public (comptes de démonstration, publié avec le code) : choisissez-en un autre.');
    }
    await query(
      `UPDATE users SET password_hash = $1, mot_de_passe_provisoire = false, updated_at = now()
        WHERE id = $2`,
      [await bcrypt.hash(d.nouveauMotDePasse, 12), req.user!.sub]
    );
    // Un nouveau jeton, sans la marque « provisoire » : celui de la connexion la
    // porte encore, et le contexte de requête continuerait de tout refuser
    // (D-FNCT-5). L'ancien jeton reste borné au changement jusqu'à expiration.
    const qui = req.user;
    if (!qui) throw new ApiError(401, 'Authentification requise.');
    res.json({ token: signToken({ sub: qui.sub, role: qui.role, communeId: qui.communeId }) });
  })
);


// --- Ses propres préférences (TDR §3.2.6) -----------------------------------
//
// Déclarées avant « /:id », pour la même raison que le mot de passe. Ouvertes
// à tous les rôles : chacun règle son affichage, personne ne règle celui des
// autres (la RLS de users, migration 030, laisse chacun écrire sa ligne).

comptesRouter.get(
  '/moi/preferences',
  requireAuth,
  asyncHandler(async (req, res) => {
    const moi = await queryOne<{ preferences: unknown }>(
      'SELECT preferences FROM users WHERE id = $1 AND deleted_at IS NULL',
      [req.user!.sub]
    );
    if (!moi) throw new ApiError(404, 'Compte introuvable.');
    res.json(completer(moi.preferences));
  })
);

comptesRouter.put(
  '/moi/preferences',
  requireAuth,
  asyncHandler(async (req, res) => {
    const changement = preferencesSchema.parse(req.body);
    const moi = await queryOne<{ preferences: unknown }>(
      'SELECT preferences FROM users WHERE id = $1 AND deleted_at IS NULL',
      [req.user!.sub]
    );
    if (!moi) throw new ApiError(404, 'Compte introuvable.');
    const nouvelles = fusionner(moi.preferences, changement);
    await query('UPDATE users SET preferences = $1::jsonb, updated_at = now() WHERE id = $2', [
      JSON.stringify(nouvelles),
      req.user!.sub,
    ]);
    res.json(completer(nouvelles));
  })
);


// --- Modification -----------------------------------------------------------

const modificationSchema = z.object({
  fullName: z.string().min(3).optional(),
  role: z.enum(ROLES_COMMUNAUX).optional(),
  phone: z.string().nullable().optional(),
  isActive: z.boolean().optional(),
});

comptesRouter.patch(
  '/:id',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const d = modificationSchema.parse(req.body);
    if (req.params.id === req.user!.sub && d.isActive === false) {
      // Se désactiver soi-même ferme la porte de l'intérieur : plus personne
      // pour rouvrir si c'est le seul administrateur de la commune.
      throw new ApiError(400, 'Vous ne pouvez pas désactiver votre propre compte.');
    }

    const champs: Record<string, unknown> = {};
    if (d.fullName !== undefined) champs.full_name = d.fullName;
    if (d.role !== undefined) champs.role = d.role;
    if (d.phone !== undefined) champs.phone = d.phone;
    if (d.isActive !== undefined) champs.is_active = d.isActive;
    if (Object.keys(champs).length === 0) throw new ApiError(400, 'Aucun champ à mettre à jour.');

    const colonnes = Object.keys(champs);
    const valeurs = Object.values(champs);
    const modifie = await queryOne<{ id: string }>(
      `UPDATE users SET ${colonnes.map((c, i) => `${c} = $${i + 1}`).join(', ')}, updated_at = now()
        WHERE id = $${valeurs.length + 1} AND deleted_at IS NULL RETURNING id`,
      [...valeurs, req.params.id]
    );
    if (!modifie) throw new ApiError(404, 'Compte introuvable.');
    res.json(await queryOne(`${COMPTE_SELECT} WHERE u.id = $1`, [req.params.id]));
  })
);

// --- Réinitialisation du mot de passe ---------------------------------------

comptesRouter.post(
  '/:id/mot-de-passe',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    const provisoire = motDePasseProvisoire();
    const modifie = await queryOne<{ id: string; full_name: string; email: string }>(
      `UPDATE users SET password_hash = $1, mot_de_passe_provisoire = true, updated_at = now()
        WHERE id = $2 AND deleted_at IS NULL RETURNING id, full_name, email`,
      [await bcrypt.hash(provisoire, 12), req.params.id]
    );
    if (!modifie) throw new ApiError(404, 'Compte introuvable.');
    res.json({
      id: modifie.id, full_name: modifie.full_name,
      ...(await transmettreProvisoire(modifie.email, modifie.full_name, provisoire, false)),
    });
  })
);

// --- Suppression logique ----------------------------------------------------

comptesRouter.delete(
  '/:id',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    if (req.params.id === req.user!.sub) {
      throw new ApiError(400, 'Vous ne pouvez pas supprimer votre propre compte.');
    }
    // Suppression logique : un compte effacé emporterait l'imputabilité de
    // tout ce qu'il a saisi, et le journal d'audit deviendrait illisible.
    const supprime = await queryOne<{ id: string }>(
      `UPDATE users SET deleted_at = now(), deleted_by = $1, is_active = false
        WHERE id = $2 AND deleted_at IS NULL RETURNING id`,
      [req.user!.sub, req.params.id]
    );
    if (!supprime) throw new ApiError(404, 'Compte introuvable.');
    res.status(204).end();
  })
);
