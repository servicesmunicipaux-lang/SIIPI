/**
 * Les dates reçues par l'API : un seul endroit pour leur forme, leur calendrier et leurs bornes.
 *
 * PostgreSQL refuse l'an 0000 (il n'y a pas d'année zéro) et un jour qui n'existe pas (le 30 février).
 * Une date qu'une route laissait aller jusqu'à lui finissait en erreur 500 — une fausse panne, au lieu
 * d'un refus qui dise quoi écrire (JC-017). Une route ne lit donc jamais une date brute dans
 * `req.query` et n'écrit pas son propre motif : elle prend l'un de ces schémas, avec la borne de son
 * champ. `scripts/verifier-dates.mjs`, lancé par `npm run lint`, y veille.
 *
 * Deux bornes basses (décision du 08/12/2026) : 2000 pour l'activité et les filtres de lecture, 1900
 * pour ce qui décrit un passé plus ancien (la mise en circulation d'un engin, le recrutement d'un agent,
 * la date d'un rapport, un texte légal…). Là où la base tient déjà un plancher — 2000 pour les
 * paramètres nationaux, les densités, la date d'étude d'une déclaration ODD, la résorption d'un point
 * noir —, la route prend 2000 aussi : le schéma dit plus tôt, avec un message, ce que la base refuserait,
 * jamais autre chose. La borne haute est 2100 partout.
 */
import { z } from 'zod';

export const DEPUIS_2000 = 2000;
export const DEPUIS_1900 = 1900;
const JUSQUA = 2100;

const MOTIF_JOUR = /^\d{4}-\d{2}-\d{2}$/;
const MOTIF_MOIS = /^\d{4}-(0[1-9]|1[0-2])$/;
const MOTIF_PERIODE = /^\d{4}(-(0[1-9]|1[0-2]))?$/;
const MOTIF_ANNEE = /^\d{4}$/;
const MOTIF_HEURE = /^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$/;

const refus = (ctx: z.RefinementCtx, message: string) => ctx.addIssue({ code: z.ZodIssueCode.custom, message });

/**
 * Vrai si le texte est un jour AAAA-MM-JJ du calendrier : le 29 février d'une année bissextile, oui ;
 * le 30 février, non. L'an 0000 « existe » pour JavaScript : c'est la borne qui l'écarte.
 */
export function estJourExistant(j: string): boolean {
  if (!MOTIF_JOUR.test(j)) return false;
  const d = new Date(`${j}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === j;
}

// zod poursuit après un motif refusé (le résultat est « sale », pas abandonné) : sans ces retours
// anticipés, « abc » recevait trois messages là où un seul dit quoi écrire.

/** Un jour AAAA-MM-JJ qui existe, du 1er janvier de `depuis` au 31 décembre 2100. */
export function jourIso(depuis: number) {
  const premier = `${depuis}-01-01`;
  const dernier = `${JUSQUA}-12-31`;
  return z
    .string()
    .regex(MOTIF_JOUR, 'Date attendue au format AAAA-MM-JJ.')
    .superRefine((j, ctx) => {
      if (!MOTIF_JOUR.test(j)) return;
      if (!estJourExistant(j)) refus(ctx, 'Cette date n’existe pas au calendrier : vérifiez le jour et le mois.');
      else if (j < premier || j > dernier) refus(ctx, `Date attendue entre le 01/01/${depuis} et le 31/12/${JUSQUA}.`);
    });
}

/** Un mois AAAA-MM, de janvier de `depuis` à décembre 2100. */
export function moisIso(depuis: number) {
  return z
    .string()
    .regex(MOTIF_MOIS, 'Mois attendu au format AAAA-MM.')
    .superRefine((m, ctx) => {
      if (!MOTIF_MOIS.test(m)) return;
      if (m < `${depuis}-01` || m > `${JUSQUA}-12`) refus(ctx, `Mois attendu entre ${depuis}-01 et ${JUSQUA}-12 (AAAA-MM).`);
    });
}

/** Une période : un mois AAAA-MM ou une année AAAA, de `depuis` à 2100. */
export function periodeIso(depuis: number) {
  return z
    .string()
    .regex(MOTIF_PERIODE, 'Période attendue : AAAA-MM (un mois) ou AAAA (une année).')
    .superRefine((p, ctx) => {
      if (!MOTIF_PERIODE.test(p)) return;
      const annee = Number(p.slice(0, 4));
      if (annee < depuis) refus(ctx, `Période attendue à partir de ${depuis} : AAAA-MM (un mois) ou AAAA (une année).`);
      else if (annee > JUSQUA) refus(ctx, `Période attendue jusqu’en ${JUSQUA} au plus : AAAA-MM (un mois) ou AAAA (une année).`);
    });
}

/** Une année AAAA reçue en texte (paramètre de requête), rendue en nombre, de `depuis` à 2100. */
export function anneeIso(depuis: number) {
  return z
    .string()
    .regex(MOTIF_ANNEE, 'Année attendue sur quatre chiffres (AAAA).')
    .superRefine((a, ctx) => {
      if (!MOTIF_ANNEE.test(a)) return;
      if (Number(a) < depuis || Number(a) > JUSQUA) refus(ctx, `Année attendue entre ${depuis} et ${JUSQUA}.`);
    })
    .transform(Number);
}

/**
 * Une date et une heure ISO 8601 avec leur fuseau (zod en contrôle la forme et le calendrier), dont le
 * jour écrit tombe entre `depuis` et 2100.
 */
export function horodatageIso(depuis: number) {
  return z
    .string()
    .datetime({ offset: true, message: 'Date et heure attendues au format ISO 8601, avec leur fuseau (AAAA-MM-JJTHH:MM:SS+01:00).' })
    .superRefine((h, ctx) => {
      const jour = h.slice(0, 10);
      if (!estJourExistant(jour)) return;
      if (jour < `${depuis}-01-01` || jour > `${JUSQUA}-12-31`) refus(ctx, `Date attendue entre le 01/01/${depuis} et le 31/12/${JUSQUA}.`);
    });
}

/**
 * Le jour de Tunis (UTC+1, sans heure d'été), AAAA-MM-JJ. L'horloge du serveur est en UTC :
 * `new Date().toISOString()` y donne la veille entre minuit et 1 h (règle 1.3, JC-018). En SQL,
 * c'est `app.jour_tunis()`, jamais `CURRENT_DATE` : la session PostgreSQL est en UTC elle aussi.
 */
export function jourTunis(): string {
  return new Date(Date.now() + 3_600_000).toISOString().slice(0, 10);
}

/** Une heure HH:MM ou HH:MM:SS, de 00:00 à 23:59:59. */
export const heureIso = z.string().regex(MOTIF_HEURE, 'Heure attendue au format HH:MM (de 00:00 à 23:59).');

// L'instant d'un relevé de l'application de terrain (jalon F, point ouvert 4, variante C du cadrage
// § 5.4), tel qu'elle l'envoie : AVEC son décalage (« 2026-11-19T08:40:12.123+01:00 », ou « Z »).
// Sans décalage, l'heure serait ambiguë : elle est refusée, jamais devinée. Venu tel quel de
// routes/terrain.routes.ts (v0.15.109) : ses bornes sont celles de PostgreSQL (l'an 1), pas 2000.
const MOTIF_INSTANT = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?(Z|[+-](\d{2}):(\d{2}))$/;
const bissextile = (a: number) => (a % 4 === 0 && a % 100 !== 0) || a % 400 === 0;
/**
 * Un instant que PostgreSQL lira tel qu'il est écrit. Date.parse admet le
 * 30 février ou l'an 0 ; la base les refuse (22008), et ce refus était rendu en
 * 500 — que le téléphone lit « réessayer plus tard » : l'envoi bouclait sans
 * fin. Le calendrier est donc contrôlé ici, avant toute écriture.
 */
export function instantLisible(t: string): boolean {
  const m = MOTIF_INSTANT.exec(t);
  if (!m) return false;
  const [annee, mois, jour, heure, minute, seconde] = m.slice(1, 7).map(Number);
  if (annee < 1 || mois < 1 || mois > 12 || heure > 23 || minute > 59 || seconde > 59) return false;
  const joursDuMois = [31, bissextile(annee) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mois - 1];
  if (jour < 1 || jour > joursDuMois) return false;
  if (m[9] !== undefined && (Number(m[9]) > 15 || Number(m[10]) > 59)) return false;
  return !Number.isNaN(Date.parse(t));
}
export const instantTerrain = z
  .string()
  .regex(MOTIF_INSTANT, 'Instant attendu avec son décalage (2026-11-19T08:40:12.123+01:00).')
  .refine(instantLisible, 'Instant illisible : cette date ou cette heure n’existe pas au calendrier (30 février, mois 13, an 0, décalage au-delà de 15 h…). Vérifiez l’horloge du téléphone.');

/**
 * Un paramètre de requête facultatif : laissé vide (`?jour=`), il vaut « absent ». Les écrans l'envoient
 * ainsi quand le champ n'est pas rempli ; le refuser aurait cassé un filtre qu'ils emploient.
 */
export function facultatif<T extends z.ZodTypeAny>(schema: T) {
  return z.preprocess((v) => (v === '' ? undefined : v), schema.optional());
}
