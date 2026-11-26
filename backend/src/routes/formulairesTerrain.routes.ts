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
//   POST /formulaires-terrain/editeur/controle             F1b : le contrôle d'une définition éditée, sans rien enregistrer
//   POST /formulaires-terrain/editeur?communeId=…          F1b : un formulaire nouveau conçu dans l'éditeur, sa version 1 en brouillon
//   GET  /formulaires-terrain/versions/{id}/export         F1b : l'export XLSForm (zip : le classeur et ses fichiers joints), pour Kobo
//   PUT  /formulaires-terrain/versions/{id}/definition     F1b : réenregistrer un brouillon de l'éditeur
//   POST /formulaires-terrain/{id}/editeur                 F1b : une nouvelle version conçue dans l'éditeur
//   POST /formulaires-terrain/editeur/expression           F8.1 : une logique choisie par les menus (ou une expression écrite), écrite et contrôlée
//   POST /formulaires-terrain/editeur/lecture              F8.1 : la logique de chaque expression d'une définition, telle que les menus la disent
//   POST /formulaires-terrain/editeur/import?communeId=…  F8.2 : un XLSForm ouvert dans l'éditeur (l'import inscrit, son fichier gardé, rangé par son empreinte)
//   GET  /formulaires-terrain/versions/{id}/editeur        F8.2 : une version ouverte dans l'éditeur, avec la preuve qu'elle s'y enregistre sans perte
//
// L'ÉDITEUR (F1b) N'A PAS DE CONTRÔLE À LUI : la définition qu'il envoie est écrite
// en XLSForm (services/xlsformEcriture.ts) puis relue par le contrôle de F1 ; la
// définition gardée est celle que ce contrôle produit, et le classeur écrit est le
// fichier d'origine de la version.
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
import { lireXlsForm, type Definition, type Neutralisation, type OptionsLecture, type ResultatXlsForm } from '../services/xlsform.js';
import {
  archiveExport,
  controlerDefinition,
  ouvrirDansEditeur,
  type DefinitionSaisie,
  type NoeudSaisi,
  type ResultatEdition,
} from '../services/xlsformEcriture.js';
import { ecrireLogique, lireLogique, lireLogiques, contexteDe, verifierLogique, verifierTexte, type Colonne } from '../services/logiqueFormulaire.js';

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

// ---------------------------------------------------------------------------
// F1b — la définition telle que l'éditeur l'envoie
// ---------------------------------------------------------------------------
// Le schéma ne tient que la FORME (des textes bornés, des noms sans espace là où
// un nom entre dans une ligne de type XLSForm) : le fond — types lus, noms
// réservés, listes, expressions — est jugé par le contrôle de F1, avec ses
// messages, sur le classeur écrit. Un type hors du sous-ensemble passe donc ce
// schéma et est refusé par le contrôle, exactement comme dans un fichier.
const texteEdite = (max: number) => z.string().max(max).refine(sansOctetNul, OCTET_NUL);
export const libelleEditeSchema = z.object({ fr: texteEdite(2000).nullable(), ar: texteEdite(2000).nullable() }).strict();
const NOM_EDITE = /^[A-Za-z_][A-Za-z0-9_.-]{0,99}$/;
export const noeudEditeSchema = z
  .object({
    type: z.string().regex(/^[a-z][a-z_-]{0,39}$/, 'Type : un mot du sous-ensemble (text, integer, select_one…, groupe, repetition).'),
    nom: z.string().min(1, 'Chaque question porte un nom.').max(100).refine(sansOctetNul, OCTET_NUL),
    libelle: libelleEditeSchema.nullable().optional(),
    indice: libelleEditeSchema.nullable().optional(),
    requis: z.boolean().optional(),
    message_requis: libelleEditeSchema.nullable().optional(),
    relevant: texteEdite(2000).nullable().optional(),
    contrainte: texteEdite(2000).nullable().optional(),
    message_contrainte: libelleEditeSchema.nullable().optional(),
    calcul: texteEdite(2000).nullable().optional(),
    filtre_choix: texteEdite(2000).nullable().optional(),
    defaut: texteEdite(2000).nullable().optional(),
    parametres: z.record(z.string().regex(/^[A-Za-z_-]{1,40}$/), z.string().regex(/^[^\s=]{1,40}$/)).optional(),
    liste: z.string().regex(NOM_EDITE, 'Liste : un nom sans espace.').nullable().optional(),
    liste_siipi: z.string().regex(/^siipi_[a-z_]{1,40}$/).nullable().optional(),
    fichier: z.string().regex(/^[A-Za-z0-9_.-]{1,100}$/, 'Fichier : un nom sans espace (siipi_engins.csv).').nullable().optional(),
    // Les enfants d'un groupe ou d'une répétition : relus nœud par nœud (lireNoeudsEdites),
    // le contrat ne décrivant pas un schéma récursif.
    enfants: z.array(z.unknown()).max(2000).optional(),
  });
export const definitionEditeeSchema = z
  .object({
    formulaire: z.object({
      id: z.string().trim().regex(NOM_EDITE, 'Code : lettres, chiffres, _ . -, sans espace (100 caractères au plus).'),
      titre: libelleEditeSchema,
      // La version entre telle quelle dans la feuille settings : ni espace ni retour à la ligne.
      version: z.string().regex(/^[A-Za-z0-9._-]{1,50}$/, 'Version : lettres, chiffres, _ . -, sans espace (50 caractères au plus).').nullable().optional(),
      langue_defaut: z.enum(['fr', 'ar']).optional(),
    }),
    questions: z.array(z.unknown()).max(2000),
    listes: z
      .record(
        z.string().regex(NOM_EDITE, 'Liste : un nom sans espace.'),
        z.array(z.object({ nom: z.string().min(1).max(100).refine(sansOctetNul, OCTET_NUL), libelle: libelleEditeSchema, colonnes: z.record(z.string().regex(/^[A-Za-z_][A-Za-z0-9_]{0,39}$/), texteEdite(200)).optional() })).max(2000)
      )
      .optional(),
    trace: z.object({ reglage_kobo: texteEdite(200).nullable().optional() }).nullable().optional(),
  });
// F8.2 : le XLSForm importé dans l'éditeur, que la version nomme comme son point de départ.
// Par l'identifiant de l'import que SIIPI a gardé (POST /editeur/import, migration 113) :
// un nom et une empreinte envoyés par l'écran se seraient dits de n'importe quel fichier
// du volume, celui d'une autre commune compris.
export const importeSchema = z
  .object({
    id: z.string().uuid('L’identifiant de l’import, celui que rend POST /formulaires-terrain/editeur/import.'),
  })
  .strict();
export const editeurSchema = z
  .object({
    definition: definitionEditeeSchema,
    // F1b.8 : la version d'un formulaire type dont le formulaire nouveau est parti.
    depuisVersionId: z.string().uuid().optional(),
    importe: importeSchema.optional(),
  })
  .strict();
export const editeurVersionSchema = z.object({ definition: definitionEditeeSchema }).strict();
export const editeurNouvelleVersionSchema = z
  .object({
    definition: definitionEditeeSchema,
    // F8.2 : la version de ce formulaire que l'éditeur a ouverte.
    editeDepuisVersionId: z.string().uuid().optional(),
    importe: importeSchema.optional(),
  })
  .strict()
  .refine((d) => !(d.editeDepuisVersionId && d.importe), {
    message: 'Une version part d’une version ouverte dans l’éditeur, ou d’un fichier importé : pas des deux.',
    path: ['importe'],
  });

// ---------------------------------------------------------------------------
// F8.1 — la logique avancée choisie par les menus
// ---------------------------------------------------------------------------
// Un texte d'une logique entre entre apostrophes dans l'expression : il n'en porte
// pas (l'apostrophe typographique ’ convient), ni de « ${ » qui ferait un renvoi.
const texteLogique = z
  .string()
  .max(200)
  .refine((t) => !/['"]/.test(t) && !t.includes('${') && sansOctetNul(t), 'Un texte n’a ni apostrophe droite ni guillemet (employez ’), ni « ${ ».');
const nomQuestion = z.string().regex(/^[A-Za-z_][A-Za-z0-9_.-]{0,99}$/, 'Une question se désigne par son nom, sans espace.');
// 15 caractères au plus : le téléphone garde un nombre en double précision, qui arrondit
// au-delà de 15 chiffres — une borne de 35 chiffres n'y serait plus celle écrite.
const nombreLogique = z.string().max(15, 'Un nombre a 15 caractères au plus.').regex(/^-?\d+(\.\d+)?$/, 'Un nombre : 12, 0.5, -3.');
const operateurSchema = z.enum(['=', '!=', '>', '<', '>=', '<=']);
const valeurQuestionOuTexte = z.union([z.object({ question: nomQuestion }).strict(), z.object({ texte: texteLogique }).strict()]);
const valeurSchema = z.union([
  z.object({ question: nomQuestion }).strict(),
  z.object({ texte: texteLogique }).strict(),
  z.object({ nombre: nombreLogique }).strict(),
]);
const nomColonne = z.string().regex(/^[A-Za-z_][A-Za-z0-9_]{0,39}$/, 'Une colonne : lettres, chiffres, _.');
export const logiqueSchema = z.discriminatedUnion('genre', [
  z.object({ genre: z.literal('bornes'), min: nombreLogique.nullable(), max: nombreLogique.nullable() }).strict(),
  z.object({ genre: z.literal('comparaison'), operateur: operateurSchema, question: nomQuestion }).strict(),
  z.object({ genre: z.literal('chiffres'), min: z.number().int(), max: z.number().int() }).strict(),
  z.object({ genre: z.literal('copie'), question: nomQuestion }).strict(),
  z.object({ genre: z.literal('libelle_choix'), question: nomQuestion }).strict(),
  z.object({ genre: z.literal('somme'), questions: z.array(nomQuestion).max(20) }).strict(),
  z.object({ genre: z.literal('somme_repetition'), question: nomQuestion }).strict(),
  z.object({ genre: z.literal('nombre_repetitions'), repetition: nomQuestion, compteur: nomQuestion }).strict(),
  z.object({ genre: z.literal('concatenation'), parties: z.array(valeurQuestionOuTexte).max(10) }).strict(),
  z.object({
    genre: z.literal('condition'), question: nomQuestion, operateur: z.enum(['=', '!=', '>', '<', '>=', '<=', 'coche']),
    valeur: valeurSchema, alors: valeurSchema, sinon: valeurSchema,
  }).strict(),
  z.object({ genre: z.literal('valeur_liste'), fichier: nomColonne, colonne: nomColonne, cle: nomColonne, question: nomQuestion }).strict(),
  z.object({
    genre: z.literal('cascade'),
    conditions: z.array(z.object({ colonne: nomColonne, valeur: valeurQuestionOuTexte }).strict()).max(5),
  }).strict(),
]).superRefine((l, ctx) => {
  // « a coché » se compare à la valeur d'un choix, écrite en texte : la lecture inverse ne
  // relit que cette forme, et le menu se perdrait à la réouverture du formulaire.
  if (l.genre === 'condition' && l.operateur === 'coche' && !('texte' in l.valeur)) {
    ctx.addIssue({ code: z.ZodIssueCode.custom, path: ['valeur'], message: '« a coché » se compare à la valeur d’un choix, écrite en texte ({texte}).' });
  }
});
export const expressionEditeurSchema = z
  .object({
    definition: definitionEditeeSchema,
    question: z.string().min(1).max(100).refine(sansOctetNul, OCTET_NUL),
    colonne: z.enum(['contrainte', 'calcul', 'filtre_choix']),
    // Le menu, ou le texte de l'éditeur d'expression (utilisateurs avancés) : l'un ou l'autre.
    logique: logiqueSchema.optional(),
    expression: z.string().max(2000).refine(sansOctetNul, OCTET_NUL).optional(),
    message_contrainte: libelleEditeSchema.nullable().optional(),
  })
  .strict()
  .refine((d) => (d.logique === undefined) !== (d.expression === undefined), {
    message: 'Envoyez une logique (les menus) ou une expression (le texte) : l’une ou l’autre.',
    path: ['logique'],
  });
export const lectureEditeurSchema = z.object({ definition: definitionEditeeSchema }).strict();

const MAX_NOEUDS = 2000;
/** Les nœuds envoyés, relus un à un : un refus nomme la question fautive. */
function lireNoeudsEdites(brut: unknown[], compteur = { n: 0 }, profondeur = 0): NoeudSaisi[] {
  if (profondeur > 10) throw new ApiError(400, 'Définition refusée : plus de dix niveaux de groupes imbriqués.');
  return brut.map((b, i) => {
    if (++compteur.n > MAX_NOEUDS) throw new ApiError(400, `Définition refusée : ${MAX_NOEUDS} questions au plus.`);
    const r = noeudEditeSchema.safeParse(b);
    if (!r.success) {
      const nom = typeof (b as { nom?: unknown })?.nom === 'string' ? (b as { nom: string }).nom : `n° ${i + 1}`;
      const p = r.error.issues[0];
      throw new ApiError(400, `Question ${nom} : ${p.path.join('.') || 'nœud'} — ${p.message}`);
    }
    const { enfants, ...reste } = r.data;
    // Des enfants sous une question qui n'est ni un groupe ni une répétition ne seraient
    // écrits nulle part : ces questions disparaîtraient sans un mot.
    if (enfants !== undefined && reste.type !== 'groupe' && reste.type !== 'repetition') {
      throw new ApiError(400, `Question ${reste.nom} : seuls un groupe ou une répétition contiennent des questions (type ${reste.type}). Sortez ses questions du nœud, ou faites-en un groupe.`);
    }
    return { ...reste, ...(enfants ? { enfants: lireNoeudsEdites(enfants, compteur, profondeur + 1) } : {}) } as NoeudSaisi;
  });
}

/**
 * La version XLSForm d'une définition éditée qui n'en porte pas : l'instant de Tunis à
 * la seconde, suivi du numéro de la version (AAAAMMJJhhmmss_v<numéro>). Kobo et ODK
 * distinguent les versions d'un formulaire par ce champ : à la minute, trois versions
 * enregistrées dans la même minute portaient la même valeur.
 */
function versionDuJour(numero: number): string {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Africa/Tunis', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
    })
      .formatToParts(new Date())
      .map((x) => [x.type, x.value])
  );
  return `${p.year}${p.month}${p.day}${p.hour}${p.minute}${p.second}_v${numero}`;
}

/**
 * La définition envoyée, mise en forme ; `numero` est celui que la version recevra (sa
 * version XLSForm le porte) ; `code` impose l'identifiant (une version d'un formulaire existant).
 */
function saisieDe(d: z.infer<typeof definitionEditeeSchema>, numero: number, code?: string): DefinitionSaisie {
  return {
    formulaire: {
      id: code ?? d.formulaire.id,
      titre: { fr: d.formulaire.titre.fr?.trim() || null, ar: d.formulaire.titre.ar?.trim() || null },
      version: d.formulaire.version?.trim() || versionDuJour(numero),
      langue_defaut: d.formulaire.langue_defaut ?? 'fr',
    },
    questions: lireNoeudsEdites(d.questions),
    listes: d.listes ?? {},
    trace: d.trace ?? null,
  };
}

/**
 * Une version XLSForm déjà portée par une autre version du même formulaire : Kobo et ODK
 * ne distingueraient pas les deux. Lu sous le verrou du formulaire.
 */
async function exigerVersionNeuve(client: PoolClient, formulaireId: string, version: string | null, sauf: string | null) {
  if (!version) return;
  const autre = (await client.query<{ numero: number }>(
    'SELECT numero FROM formulaires_terrain_versions WHERE formulaire_id = $1 AND version_xlsform = $2 AND ($3::uuid IS NULL OR id <> $3::uuid) LIMIT 1',
    [formulaireId, version, sauf]
  )).rows[0];
  if (autre) {
    throw new ApiError(409, `La version XLSForm « ${version} » est déjà celle de la version ${autre.numero} de ce formulaire : Kobo ne distinguerait pas les deux. Changez-la, ou laissez-la vide (SIIPI la date).`);
  }
}

/**
 * Le brouillon qu'un double envoi (deux clics, une requête rejouée) recréerait : la dernière
 * version du formulaire, brouillon de l'éditeur, à la même définition — version XLSForm
 * mise à part quand l'éditeur n'en a pas donné (SIIPI la date, elle diffère à chaque envoi).
 */
const SQL_DOUBLON = `SELECT id, numero, etat FROM formulaires_terrain_versions
  WHERE formulaire_id = $1 AND etat = 'brouillon' AND origine = 'editeur'
    AND numero = (SELECT max(numero) FROM formulaires_terrain_versions WHERE formulaire_id = $1)
    AND CASE WHEN $3::boolean THEN (definition #- '{formulaire,version}') = ($2::jsonb #- '{formulaire,version}') ELSE definition = $2::jsonb END`;

/** Le refus d'une définition éditée : 422, chaque erreur avec l'élément qu'elle vise. */
function refuserEdition(res: import('express').Response, r: ResultatEdition) {
  const premiere = r.erreurs[0];
  res.status(422).json({
    error: `Formulaire refusé (${r.erreurs.length} erreur${r.erreurs.length > 1 ? 's' : ''}) : ${premiere.element ? `${premiere.element} — ` : ''}${premiere.message}`,
    erreurs: r.erreurs,
    avis: r.avis,
  });
}

const uuid = z.string().uuid();
const idDe =(req: Request, nom = 'id') => {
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
async function conserver(f: Pick<FichierLu, 'chemin' | 'octets'>) {
  try {
    await ecrire(f.chemin, f.octets);
  } catch {
    throw new ApiError(
      503,
      'Le fichier d’origine n’a pas pu être écrit sur le volume de stockage : rien n’a été enregistré. Vérifier que le volume est monté et accessible en écriture.'
    );
  }
}

/** Le classeur écrit d'après une définition éditée, rangé comme un fichier téléversé. */
function classeurEdite(octets: Buffer) {
  const sha256 = empreinte(octets);
  return { octets, sha256, chemin: `_formulaires_terrain/${sha256.slice(0, 2)}/${sha256}.xlsx`, taille: octets.length };
}

const COLONNES_VERSION = `v.id, v.formulaire_id, v.commune_id, v.numero, v.etat, v.origine, v.version_xlsform, v.fichier_nom, v.fichier_sha256,
  v.fichier_taille, v.copie_de_version_id, v.avis, v.created_at, v.publie_le, v.retire_le, v.motif_retrait,
  v.edite_depuis_version_id, (SELECT e.numero FROM formulaires_terrain_versions e WHERE e.id = v.edite_depuis_version_id) AS edite_depuis_numero,
  v.importe_fichier_nom, v.importe_fichier_sha256, v.importe_id`;

async function inscrireVersion(
  client: PoolClient,
  formulaireId: string,
  f: { nom: string; chemin: string; sha256: string; taille: number },
  r: { definition: unknown; avis: unknown; version: string | null },
  origine: 'televersement' | 'copie' | 'editeur',
  copieDe: string | null,
  // F8.2 : d'où part une version de l'éditeur (la version ouverte, ou le fichier importé).
  provenance: { editeDepuis?: string | null; importe?: { id: string; nom: string; sha256: string; chemin: string } | null } = {}
) {
  // Deux téléversements du même formulaire se suivent : le second prend le numéro suivant.
  await client.query(`SELECT pg_advisory_xact_lock(hashtext('formulaire_terrain:' || $1))`, [formulaireId]);
  const numero = (await client.query<{ n: number }>(
    'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [formulaireId]
  )).rows[0].n;
  const v = await client.query(
    `INSERT INTO formulaires_terrain_versions
       (formulaire_id, numero, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille,
        copie_de_version_id, televerse_par, edite_depuis_version_id, importe_fichier_nom, importe_fichier_sha256, importe_fichier_chemin, importe_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, app.current_user_id(), $12, $13, $14, $15, $16)
     RETURNING id, numero, etat`,
    [formulaireId, numero, origine, JSON.stringify(r.definition), JSON.stringify(r.avis), r.version, f.nom, f.chemin, f.sha256, f.taille, copieDe,
     provenance.editeDepuis ?? null, provenance.importe?.nom ?? null, provenance.importe?.sha256 ?? null, provenance.importe?.chemin ?? null,
     provenance.importe?.id ?? null]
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
// F1b — l'éditeur : contrôler, puis créer (littéraux avant « /:id »)
// ---------------------------------------------------------------------------
formulairesTerrainRouter.post(
  '/editeur/controle',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = editeurSchema.parse(req.body);
    const r = controlerDefinition(saisieDe(d.definition, 1));
    res.json({ valide: r.valide, erreurs: r.erreurs, avis: r.avis, resume: r.resume, definition: r.definition });
  })
);

// F8.1 : une logique choisie par les menus — ou, pour un utilisateur avancé, une
// expression écrite en texte — écrite en XLSForm, posée dans la définition envoyée,
// puis contrôlée par le contrôle de F1 sur le formulaire entier. Rien n'est
// enregistré : l'écran reçoit l'expression à poser, et la logique que les menus en
// relisent (null : elle ne se dit qu'en texte).
formulairesTerrainRouter.post(
  '/editeur/expression',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = expressionEditeurSchema.parse(req.body);
    const saisie = saisieDe(d.definition, 1);
    const colonne: Colonne = d.colonne;
    const cible = contexteDe(saisie).noeuds.get(d.question);
    if (!cible) throw new ApiError(400, `La question ${d.question} n’est pas dans la définition envoyée. Enregistrez son nom, puis recommencez.`);
    let expression: string;
    let auxiliaires: Array<{ repetition: string; noeud: NoeudSaisi }> = [];
    // Le menu et le texte passent les MÊMES refus : le texte n'est pas une porte de côté.
    if (d.logique) {
      const fautes = verifierLogique(colonne, d.question, d.logique, saisie);
      if (fautes.length) throw new ApiError(400, `Logique refusée pour ${d.question} : ${fautes.join(' ')}`);
      ({ expression, auxiliaires } = ecrireLogique(d.logique));
    } else {
      expression = (d.expression ?? '').trim();
      const fautes = expression ? verifierTexte(colonne, d.question, expression, saisie) : [];
      if (fautes.length) throw new ApiError(400, `Expression refusée pour ${d.question} : ${fautes.join(' ')}`);
    }
    // Le message, en français ET en arabe : un agent arabophone lirait sinon le message de
    // repli. Celui envoyé, ou, s'il ne l'est pas, celui que la question porte déjà.
    const message = d.message_contrainte !== undefined ? d.message_contrainte : cible.noeud.message_contrainte ?? null;
    if (colonne === 'contrainte' && expression && !(message?.fr?.trim() && message?.ar?.trim())) {
      throw new ApiError(400, 'Une contrainte se dit à l’agent quand sa réponse est refusée : donnez son message en français et en arabe.');
    }
    // Le compteur d'une répétition n'est posé que s'il n'y est pas déjà.
    const presents = new Set(contexteDe(saisie).noeuds.keys());
    auxiliaires = auxiliaires.filter((a) => !presents.has(a.noeud.nom));
    const placer = (l: NoeudSaisi[]): NoeudSaisi[] =>
      l.map((q) => {
        const enfants = q.enfants
          ? [...placer(q.enfants), ...auxiliaires.filter((a) => a.repetition === q.nom).map((a) => a.noeud)]
          : undefined;
        const ici = q.nom === d.question
          ? {
              ...q,
              [colonne]: expression || null,
              ...(colonne === 'contrainte' && d.message_contrainte !== undefined ? { message_contrainte: d.message_contrainte } : {}),
            }
          : q;
        return enfants ? { ...ici, enfants } : ici;
      });
    const essai: DefinitionSaisie = { ...saisie, questions: placer(saisie.questions) };
    const r = controlerDefinition(essai);
    if (expression) exigerSansNeutralise(d.question, expression, r.neutralisations);
    const vises = new Set([d.question, ...auxiliaires.map((a) => a.noeud.nom)]);
    const erreurs = r.erreurs.filter((e) => e.element !== null && vises.has(e.element));
    res.json({
      question: d.question,
      colonne,
      expression: expression || null,
      logique: expression ? lireLogique(colonne, expression, contexteDe(essai)) : null,
      auxiliaires,
      valide: erreurs.length === 0,
      erreurs,
      avis: r.avis.filter((e) => e.element !== null && vises.has(e.element)),
      autres_erreurs: r.erreurs.length - erreurs.length,
    });
  })
);

/**
 * Une expression qui lirait un élément neutralisé (le nom d'un agent, l'identifiant du
 * téléphone, pulldata sur la liste du personnel) — ou posée sur un élément neutralisé —
 * est refusée en 400, avec le point ouvert. Le contrôle de F1 neutraliserait le calcul
 * en silence : rien ne fuirait, mais l'éditeur laisserait bâtir sur des noms d'agents,
 * ce que DECISIONS_2026-11-12.md § 3 laisse à une décision écrite. Les neutralisations
 * sont celles du contrôle du formulaire, rendues même s'il est refusé ailleurs.
 */
function exigerSansNeutralise(cible: string, expression: string, neutralisations: Record<string, Neutralisation>) {
  const dire = (quoi: string, m: Neutralisation): never => {
    throw new ApiError(400, `${quoi} : ${m.motif_fr} Aucune contrainte, aucun calcul ni aucun filtre ne s’appuie sur un élément neutralisé tant que la FNCT n’a pas tranché (${m.point_ouvert}, non tranché).`);
  };
  for (const nom of [...expression.matchAll(/\$\{([^}]*)\}/g)].map((x) => x[1].trim())) {
    if (nom !== cible && Object.hasOwn(neutralisations, nom)) dire(`L’expression de ${cible} lit ${nom}, neutralisé`, neutralisations[nom]);
  }
  if (Object.hasOwn(neutralisations, cible)) dire(`${cible} est neutralisé, ou le deviendrait avec cette expression`, neutralisations[cible]);
}

// F8.1 : à l'ouverture de l'éditeur, la logique de chaque expression, telle que les menus la disent.
formulairesTerrainRouter.post(
  '/editeur/lecture',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = lectureEditeurSchema.parse(req.body);
    res.json({ logiques: lireLogiques(saisieDe(d.definition, 1)) });
  })
);

/**
 * La commune où l'appelant conçoit : la FNCT, le national (sans communeId) ; le
 * directeur, sa commune (comme au téléversement). Hors périmètre : introuvable.
 */
async function communeDeConception(req: Request, refusFnct: string): Promise<string | null> {
  if (estFnct(req)) {
    if (typeof req.query.communeId === 'string' && req.query.communeId !== '') throw new ApiError(403, refusFnct);
    return null;
  }
  const communeId = communeRequise(req);
  const ok = await queryOne<{ ok: boolean }>('SELECT app.peut_emettre_document($1) AS ok', [communeId]);
  if (!ok?.ok) throw new ApiError(404, 'Commune introuvable.');
  return communeId;
}

// F8.2 : un XLSForm (Kobo, ou un export de SIIPI) ouvert dans l'éditeur. Le fichier passe
// le contrôle de F1 ; il est inscrit (imports_editeur, migration 113 : la commune, le nom
// tel que déposé, l'empreinte, l'auteur) et gardé sur le volume, rangé par son empreinte,
// dans la même transaction — un fichier sur le volume a toujours sa ligne. La version que
// l'on enregistrera depuis l'éditeur nomme cet import par son identifiant ; aucune version
// n'est créée ici. La définition est réécrite et relue : ce qui ne s'enregistrerait pas à
// l'identique est nommé.
formulairesTerrainRouter.post(
  '/editeur/import',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = fichierFormulaireSchema.parse(req.body);
    const communeId = await communeDeConception(req, 'La FNCT importe pour ses formulaires nationaux ; une commune, pour les siens. Retirez communeId.');
    const f = lireFichier(d.contenu, optionsDe(d));
    if (!f.resultat.valide || !f.resultat.definition) return refuserFichier(res, f.resultat);
    const lue = f.resultat.definition;
    const def = d.code && d.code !== lue.formulaire.id ? { ...lue, formulaire: { ...lue.formulaire, id: d.code } } : lue;
    const id = await withTransaction(async (client) => {
      const r = await client.query<{ id: string }>(
        `INSERT INTO imports_editeur (commune_id, nom, sha256, chemin, taille, cree_par)
         VALUES ($1, $2, $3, $4, $5, app.current_user_id()) RETURNING id`,
        [communeId, d.nomFichier, f.sha256, f.chemin, f.octets.length]
      );
      // Dans la transaction, après la ligne : un fichier sur le volume a toujours la sienne.
      await conserver(f);
      return r.rows[0].id;
    }).catch(traduireErreur);
    const o = ouvrirDansEditeur(def);
    res.json({
      fichier: { id, nom: d.nomFichier, sha256: f.sha256 },
      avis: f.resultat.avis,
      resume: f.resultat.resume,
      definition: o.definition,
      sansPerte: o.sansPerte,
      ecarts: o.ecarts,
      logiques: lireLogiques(o.definition),
    });
  })
);

// Ce qui ne dit pas d'où part un formulaire : les métadonnées (start, end… que tout
// formulaire Kobo porte), les groupes et les répétitions (des contenants).
const NON_SIGNIFICATIFS = new Set(['start', 'end', 'today', 'deviceid', 'username', 'phonenumber', 'audit', 'start-geopoint', 'simserial', 'subscriberid', 'email', 'groupe', 'repetition']);

/**
 * L'import que nomme une version de l'éditeur (F8.2), par son identifiant : un import
 * de CE périmètre (la commune du formulaire, ou le national pour la FNCT ; introuvable
 * sinon, 404 — un autre périmètre ne se devine pas), son fichier relu sur le volume et
 * passé au contrôle de F1, et une définition qui en garde au moins la moitié des
 * questions (métadonnées, contenants et éléments neutralisés mis à part) — sans quoi
 * une version se dirait partie d'un fichier dont elle ne garde que « debut ».
 */
async function fichierImporte(importId: string, communeId: string | null, questions: NoeudSaisi[]) {
  const i = await queryOne<{ id: string; nom: string; sha256: string; chemin: string }>(
    'SELECT id, nom, sha256, chemin FROM imports_editeur WHERE id = $1 AND commune_id IS NOT DISTINCT FROM $2', [importId, communeId]
  );
  if (!i) throw new ApiError(404, 'Fichier importé introuvable dans ce périmètre : importez-le dans l’éditeur (POST /formulaires-terrain/editeur/import), puis enregistrez avec l’identifiant rendu.');
  let octets: Buffer;
  try {
    octets = await lire(i.chemin);
  } catch {
    throw new ApiError(409, 'Le fichier importé n’est plus sur le volume de stockage : restaurez-le depuis la sauvegarde, ou importez-le de nouveau.');
  }
  if (empreinte(octets) !== i.sha256) throw new ApiError(409, 'Le fichier importé a changé sur le volume : importez-le de nouveau dans l’éditeur.');
  const lu = lireXlsForm(octets, { nomFichier: i.nom });
  if (!lu.definition) throw new ApiError(409, 'Le fichier importé n’est pas un formulaire accepté par SIIPI : il ne peut pas être le départ d’une version.');
  type Lu = { nom: string; type: string; neutralise?: unknown; enfants?: Lu[] };
  const significatifs = (noeuds: Lu[]): string[] =>
    noeuds.flatMap((q) => [...(NON_SIGNIFICATIFS.has(q.type) || q.neutralise ? [] : [q.nom]), ...significatifs(q.enfants ?? [])]);
  const depart = significatifs(lu.definition.questions as Lu[]);
  const gardees = new Set(significatifs(questions as Lu[]));
  const partagees = depart.filter((n) => gardees.has(n)).length;
  if (depart.length === 0 || partagees * 2 < depart.length) {
    throw new ApiError(409, `La définition envoyée ne garde que ${partagees} des ${depart.length} questions du fichier importé (métadonnées, groupes et éléments neutralisés mis à part) : elle n’en est pas partie. Retirez importe, ou partez de ce fichier.`);
  }
  return { id: i.id, nom: i.nom, sha256: i.sha256, chemin: i.chemin };
}

formulairesTerrainRouter.post(
  '/editeur',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = editeurSchema.parse(req.body);
    // La FNCT conçoit des formulaires nationaux ; une commune, les siens (comme au téléversement).
    const communeId = await communeDeConception(req, 'La FNCT conçoit des formulaires nationaux, qu’elle affecte ensuite ; une commune conçoit les siens. Retirez communeId.');
    const saisie = saisieDe(d.definition, 1);
    // F1b.8 : parti d'un formulaire type — pour la commune comme pour la FNCT, la version
    // publiée d'un formulaire type de la bibliothèque nationale. La provenance n'est
    // inscrite (copie_de_version_id) que si la définition envoyée garde au moins une
    // question de cette version : sans ce lien, n'importe quel formulaire se dirait parti
    // de n'importe quel autre.
    if (d.depuisVersionId) {
      const src = await queryOne<{ etat: string; commune_id: string | null; est_type: boolean; definition: { questions: NoeudSaisi[] } }>(
        `SELECT v.etat, f.commune_id, f.est_type, v.definition FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id WHERE v.id = $1`,
        [d.depuisVersionId]
      );
      if (!src) throw new ApiError(404, 'Version de départ introuvable.');
      if (!(src.commune_id === null && src.est_type && src.etat === 'publie')) {
        throw new ApiError(403, 'Un formulaire part de la version publiée d’un formulaire type de la bibliothèque nationale ; celle-ci n’en est pas une. Retirez depuisVersionId, ou copiez ce formulaire.');
      }
      const nomsDe = (noeuds: NoeudSaisi[]): string[] => noeuds.flatMap((q) => [q.nom, ...nomsDe(q.enfants ?? [])]);
      const depart = new Set(nomsDe(src.definition.questions ?? []));
      if (!nomsDe(saisie.questions).some((n) => depart.has(n))) {
        throw new ApiError(409, 'La définition envoyée ne garde aucune question de la version de départ : elle n’en est pas partie. Retirez depuisVersionId, ou partez de cette version.');
      }
    }
    if (d.depuisVersionId && d.importe) {
      throw new ApiError(400, 'Un formulaire part d’un formulaire type ou d’un fichier importé : pas des deux. Retirez depuisVersionId ou importe.');
    }
    const r = controlerDefinition(saisie);
    if (!r.valide || !r.definition) return refuserEdition(res, r);
    const importe = d.importe ? await fichierImporte(d.importe.id, communeId, saisie.questions) : null;
    const def = r.definition;
    const c = classeurEdite(r.octets);
    try {
      const sortie = await withTransaction(async (client) => {
        const form = await client.query<{ id: string }>(
          `INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, copie_de_version_id, cree_par)
           VALUES ($1, $2, $3, $4, $5, app.current_user_id()) RETURNING id`,
          [communeId, def.formulaire.id, def.formulaire.titre.fr, def.formulaire.titre.ar, d.depuisVersionId ?? null]
        );
        const version = await inscrireVersion(
          client, form.rows[0].id,
          { nom: `${def.formulaire.id}.xlsx`, chemin: c.chemin, sha256: c.sha256, taille: c.taille },
          { definition: def, avis: r.avis, version: def.formulaire.version },
          'editeur', null, { importe }
        );
        // Le classeur s'écrit en dernier, dans la transaction : un code déjà pris (409) ou
        // un refus de la base ne laisse aucun fichier sans ligne sur le volume.
        await conserver(c);
        return { formulaireId: form.rows[0].id, version };
      });
      res.status(201).json({ ...sortie, avis: r.avis, resume: r.resume });
    } catch (err) {
      traduireErreur(err);
    }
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
        // En dernier, dans la transaction : un refus ne laisse aucun fichier sans ligne.
        await conserver(f);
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
  const v = await queryOne<{
    id: string; formulaire_id: string; commune_id: string | null; etat: string; origine: string; numero: number; code: string;
    fichier_chemin: string; fichier_nom: string; definition: unknown;
  }>(
    `SELECT ${COLONNES_VERSION}, v.fichier_chemin, v.definition, f.code, f.titre_fr, f.titre_ar
       FROM formulaires_terrain_versions v JOIN formulaires_terrain f ON f.id = v.formulaire_id
      WHERE v.id = $1`,
    [id]
  );
  if (!v) throw new ApiError(404, 'Version introuvable.');
  return v;
}

// F8.2 : une version, quelle que soit son origine, ouverte dans l'éditeur ; avec la preuve
// qu'elle s'y enregistrerait sans perte (ou les écarts, nommés) et la logique de ses expressions.
formulairesTerrainRouter.get(
  '/versions/:id/editeur',
  ...roles,
  asyncHandler(async (req, res) => {
    const v = await versionLisible(idDe(req));
    const o = ouvrirDansEditeur(v.definition as Definition);
    res.json({
      version: { id: v.id, formulaire_id: v.formulaire_id, numero: v.numero, etat: v.etat, origine: v.origine, code: v.code },
      definition: o.definition,
      sansPerte: o.sansPerte,
      ecarts: o.ecarts,
      logiques: lireLogiques(o.definition),
    });
  })
);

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

// F1b.7 : l'export XLSForm, écrit d'après la définition gardée (pour toute version,
// quelle que soit son origine), avec les fichiers joints que Kobo demande. Pour une
// version de l'éditeur, le classeur est son fichier d'origine, à l'octet près. Pour une
// version téléversée ou copiée, ce n'est qu'une RÉÉCRITURE : ce que la définition ne
// garde pas (autres langues, ordre des colonnes, feuilles de plus) n'y est pas ; le
// fichier d'origine se télécharge par /versions/{id}/fichier.
formulairesTerrainRouter.get(
  '/versions/:id/export',
  ...roles,
  asyncHandler(async (req, res) => {
    const v = await versionLisible(idDe(req));
    const { octets } = archiveExport(v.definition as Definition);
    const nom = `${v.code}_v${v.numero}_xlsform.zip`;
    res.setHeader('Content-Type', 'application/zip');
    res.setHeader('Content-Disposition', `attachment; filename="${nom.replace(/[^A-Za-z0-9._-]/g, '_')}"; filename*=UTF-8''${encodeURIComponent(nom)}`);
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.send(octets);
  })
);

// F1b : réenregistrer un brouillon de l'éditeur. Sa définition ET son classeur changent
// ensemble (migration 109) ; un brouillon téléversé ou copié garde son fichier, et
// l'éditeur en fait une version nouvelle.
formulairesTerrainRouter.put(
  '/versions/:id/definition',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = editeurVersionSchema.parse(req.body);
    const v = await versionLisible(idDe(req));
    exigerEcriture(req, v.commune_id);
    if (v.etat !== 'brouillon') {
      throw new ApiError(409, `La version ${v.numero} est ${v.etat === 'publie' ? 'publiée' : 'retirée'} : elle ne se modifie plus. Enregistrez une nouvelle version.`);
    }
    if (v.origine !== 'editeur') {
      throw new ApiError(409, `La version ${v.numero} vient ${v.origine === 'copie' ? 'd’une copie' : 'd’un téléversement'} : son fichier ne se réécrit pas. Enregistrez une nouvelle version.`);
    }
    // L'identifiant reste celui du formulaire : le téléphone range un formulaire par lui.
    const r = controlerDefinition(saisieDe(d.definition, v.numero, v.code));
    if (!r.valide || !r.definition) return refuserEdition(res, r);
    const c = classeurEdite(r.octets);
    try {
      const sortie = await withTransaction(async (client) => {
        await client.query(`SELECT pg_advisory_xact_lock(hashtext('formulaire_terrain:' || $1))`, [v.formulaire_id]);
        await exigerVersionNeuve(client, v.formulaire_id, r.definition!.formulaire.version, v.id);
        const maj = await client.query<{ id: string; numero: number; etat: string }>(
          `UPDATE formulaires_terrain_versions
              SET definition = $2, avis = $3, version_xlsform = $4, fichier_nom = $5, fichier_chemin = $6, fichier_sha256 = $7, fichier_taille = $8
            WHERE id = $1 AND etat = 'brouillon'
            RETURNING id, numero, etat`,
          [v.id, JSON.stringify(r.definition), JSON.stringify(r.avis), r.definition!.formulaire.version, `${v.code}.xlsx`, c.chemin, c.sha256, c.taille]
        );
        // Publiée ou retirée entre la lecture et l'écriture : rien n'est changé, et c'est dit.
        if (maj.rowCount === 0) throw new ApiError(409, `La version ${v.numero} n’est plus un brouillon : enregistrez une nouvelle version.`);
        await client.query('UPDATE formulaires_terrain SET updated_at = now() WHERE id = $1', [v.formulaire_id]);
        // En dernier, dans la transaction : un refus ne laisse aucun fichier sans ligne.
        await conserver(c);
        return maj.rows[0];
      });
      res.json({ formulaireId: v.formulaire_id, version: sortie, avis: r.avis, resume: r.resume });
    } catch (err) {
      traduireErreur(err);
    }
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
    try {
      const version = await withTransaction(async (client) => {
        const v = await inscrireVersion(
          client, form.id,
          { nom: d.nomFichier, chemin: f.chemin, sha256: f.sha256, taille: f.octets.length },
          { definition: def, avis, version: def.formulaire.version },
          'televersement', null
        );
        // En dernier, dans la transaction : un refus ne laisse aucun fichier sans ligne.
        await conserver(f);
        return v;
      });
      res.status(201).json({ formulaireId: form.id, version, avis, resume: f.resultat.resume });
    } catch (err) {
      traduireErreur(err);
    }
  })
);

// F1b : une nouvelle version conçue dans l'éditeur (depuis une version téléversée,
// copiée, ou publiée : elles ne se réécrivent pas).
formulairesTerrainRouter.post(
  '/:id/editeur',
  ...roles,
  asyncHandler(async (req, res) => {
    const d = editeurNouvelleVersionSchema.parse(req.body);
    const form = await formulaireLisible(idDe(req));
    exigerEcriture(req, form.commune_id);
    // F8.2 : la version ouverte dans l'éditeur est une version de CE formulaire.
    if (d.editeDepuisVersionId) {
      const depart = await queryOne<{ id: string }>(
        'SELECT id FROM formulaires_terrain_versions WHERE id = $1 AND formulaire_id = $2', [d.editeDepuisVersionId, form.id]
      );
      if (!depart) throw new ApiError(404, 'Version de départ introuvable dans ce formulaire : une version s’édite depuis une version du même formulaire.');
    }
    const avisCode =
      d.definition.formulaire.id !== form.code
        ? [{ feuille: 'settings' as const, ligne: null, colonne: 'form_id', element: null,
             message: `Le code envoyé (${d.definition.formulaire.id}) n’est pas celui du formulaire (${form.code}) : la version porte le code du formulaire.` }]
        : [];
    // Le numéro que la version recevra : sa version XLSForm le porte. Il est relu sous le
    // verrou ; une autre version enregistrée entre-temps donne un 409, rien n'est inscrit.
    const prevu = (await queryOne<{ n: number }>(
      'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [form.id]
    ))?.n ?? 1;
    const r = controlerDefinition(saisieDe(d.definition, prevu, form.code));
    if (!r.valide || !r.definition) return refuserEdition(res, r);
    const importe = d.importe ? await fichierImporte(d.importe.id, form.commune_id, saisieDe(d.definition, prevu, form.code).questions) : null;
    const def = r.definition;
    const avis = [...r.avis, ...avisCode];
    const paramsDoublon = [form.id, JSON.stringify(def), !d.definition.formulaire.version];
    const dejaLa = (v: { id: string; numero: number; etat: string }) =>
      res.json({
        formulaireId: form.id, version: v, resume: r.resume,
        avis: [{ feuille: 'settings' as const, ligne: null, colonne: 'version', element: null,
                 message: `Cette définition est déjà celle du brouillon ${v.numero} : aucune version n’a été ajoutée.` }],
      });
    // Le double envoi : vu avant d'écrire le classeur, puis de nouveau sous le verrou (deux envois simultanés).
    const avant = await queryOne<{ id: string; numero: number; etat: string }>(SQL_DOUBLON, paramsDoublon);
    if (avant) return dejaLa(avant);
    const c = classeurEdite(r.octets);
    try {
      const sortie = await withTransaction(async (client) => {
        await client.query(`SELECT pg_advisory_xact_lock(hashtext('formulaire_terrain:' || $1))`, [form.id]);
        const existant = (await client.query<{ id: string; numero: number; etat: string }>(SQL_DOUBLON, paramsDoublon)).rows[0];
        if (existant) return { existant, version: null };
        const n = (await client.query<{ n: number }>(
          'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [form.id]
        )).rows[0].n;
        if (n !== prevu) {
          throw new ApiError(409, `Une autre version de ce formulaire vient d’être enregistrée (version ${n - 1}) : rouvrez le formulaire, puis enregistrez de nouveau.`);
        }
        await exigerVersionNeuve(client, form.id, def.formulaire.version, null);
        const version = await inscrireVersion(
          client, form.id,
          { nom: `${form.code}.xlsx`, chemin: c.chemin, sha256: c.sha256, taille: c.taille },
          { definition: def, avis, version: def.formulaire.version },
          'editeur', null, { editeDepuis: d.editeDepuisVersionId ?? null, importe }
        );
        // En dernier, dans la transaction : un 409 ne laisse aucun fichier sans ligne.
        await conserver(c);
        return { existant: null, version };
      });
      if (sortie.existant) return dejaLa(sortie.existant);
      res.status(201).json({ formulaireId: form.id, version: sortie.version, avis, resume: r.resume });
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
