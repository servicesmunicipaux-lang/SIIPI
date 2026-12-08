// Le tableau de bord des assimilés (jalon G, lot G7b, migration 108).
//
//   GET /assimiles/tableau?communeId&periode=AAAA-MM|AAAA
//
// Une lecture, rien d'autre : les chiffres vivent dans la base (app.etablissements_assimiles,
// app.conventionnement_par_categorie, app.levees_prevues_realisees, app.tonnage_estime_convention,
// app.gisement_assimiles, app.etat_manquements, app.manquements_par_mois, app.etat_levees). La route les lit dans
// UN instantané (withLectureCoherente) : lus en requêtes séparées, une levée validée entre deux
// d'entre elles entrait dans un chiffre et pas dans l'autre. Elle n'additionne rien qu'en SQL,
// ne remplace jamais une absence par 0, et ne lit jamais la colonne héritée
// conventions_commerciales.tonnage_estime (051), sans rapport avec le tonnage estimé.
//
// Aucun classement d'établissements, aucune sanction, aucun montant : les assiettes et les
// impayés attendent le lot G6 (`assiettes: null`, l'écran le dit).
import { Router } from 'express';
import { z } from 'zod';
import type pg from 'pg';
import { withLectureCoherente } from '../db.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { asyncHandler, ApiError } from '../middleware/errorHandler.js';
import { communeRequise } from '../perimetre.js';

export const tableauAssimilesRouter = Router();

export const periodeTableauSchema = z
  .string()
  .regex(/^\d{4}(-(0[1-9]|1[0-2]))?$/, 'Période attendue : AAAA-MM (un mois) ou AAAA (une année).')
  // L'an 0000, que le motif accepte, PostgreSQL le refuse au cast de la date (22008 : il
  // n'y a pas d'année zéro) : la réponse était une erreur du serveur (500). Les bornes du
  // métier, comme les dates de /periode-transitoire et les années que l'écran propose. Une
  // borne haute est inutile : une période qui commence après aujourd'hui est déjà refusée.
  .refine((p) => p.slice(0, 4) >= '2000', 'Période attendue à partir de 2000 : AAAA-MM (un mois) ou AAAA (une année).');

/** Les bornes d'une période « AAAA-MM » ou « AAAA », en texte (aucune conversion de date côté Node). */
function bornes(periode: string): { debut: string; fin: string } {
  if (periode.length === 4) return { debut: `${periode}-01-01`, fin: `${periode}-12-31` };
  const [a, m] = periode.split('-').map(Number);
  const dernier = new Date(Date.UTC(a, m, 0)).getUTCDate();
  return { debut: `${periode}-01`, fin: `${periode}-${String(dernier).padStart(2, '0')}` };
}

type Ligne = Record<string, unknown>;

/** Les `numeric` de PostgreSQL arrivent en chaîne : en nombre, et `null` reste `null`. */
function nombres<T extends Ligne>(ligne: T, colonnes: string[]): T {
  const copie: Ligne = { ...ligne };
  for (const c of colonnes) if (c in copie) copie[c] = copie[c] == null ? null : Number(copie[c]);
  return copie as T;
}

async function lire(client: pg.PoolClient, sql: string, valeurs: unknown[]): Promise<Ligne[]> {
  return (await client.query(sql, valeurs)).rows as Ligne[];
}

const NOMBRES_GISEMENT = [
  'valeur_echelle', 'kg_jour', 'kg_jour_min', 'kg_jour_max', 'ratio_q1', 'ratio_mediane', 'ratio_q3',
  'proxy_kg_jour', 'proxy_t_periode', 'menager_kg', 'part_pct', 'population', 'production_kg_hab_j',
];

tableauAssimilesRouter.get(
  '/tableau',
  requireAuth,
  requireRole('admin_commune', 'super_admin_fnct'),
  asyncHandler(async (req, res) => {
    // Un identifiant à caractère de contrôle (l'octet nul) n'atteint pas PostgreSQL : il
    // ne désigne aucune commune, 404 comme une commune hors du périmètre.
    const communeId = communeRequise(req);
    const periodeDemandee = req.query.periode === undefined ? undefined : periodeTableauSchema.parse(req.query.periode);

    const tableau = await withLectureCoherente(async (client) => {
      // Le jour de Tunis vient de la base, dans l'instantané : l'horloge du serveur de
      // l'API n'intervient pas, et tout ce qui suit le voit tel quel.
      const { jour } = (await client.query<{ jour: string }>('SELECT app.jour_tunis() AS jour')).rows[0];
      // Pour la FNCT, can_read_commune vaut pour toute chaîne : sans le second terme, elle
      // lirait le tableau « non renseigné » d'une commune qui n'existe pas, ou retirée
      // (la politique de lecture de `communes` les écarte toutes deux).
      const lisible = (
        await client.query<{ ok: boolean }>(
          'SELECT app.can_read_commune($1) AND EXISTS (SELECT 1 FROM communes WHERE id = $1) AS ok',
          [communeId]
        )
      ).rows[0];
      if (!lisible?.ok) throw new ApiError(404, 'Commune introuvable.');
      const periode = periodeDemandee ?? jour.slice(0, 7);
      const { debut, fin } = bornes(periode);
      if (debut > jour) throw new ApiError(400, "La période commence après aujourd'hui : choisissez le mois en cours ou une période passée.");
      const dateReference = fin < jour ? fin : jour;
      const p = [communeId, debut, fin];

      const etablissements = (await lire(client, 'SELECT * FROM app.etablissements_assimiles($1, $2::date, $3::date)', p))[0] ?? null;
      const conventionnement = (await lire(client, 'SELECT * FROM app.conventionnement_par_categorie($1, $2::date, $3::date)', p)).map(
        (l) => nombres(l, ['taux'])
      );
      const levees = (await lire(client, 'SELECT * FROM app.levees_prevues_realisees($1, $2::date, $3::date)', p)).map((l) =>
        nombres(l, ['prevues', 'ecart', 'prevues_semaines'])
      );
      // Le drapeau de la période, et le jour où il est jugé : sans registre tenu, les lignes
      // portent leurs prévues et des réalisées null, et le drapeau le dit aussi quand il n'y a
      // aucune ligne. Chaque mois se juge en plus à sa propre fin (dans la base) : un mois
      // d'avant la première levée reste null sous un drapeau « tenu ».
      const etatLevees = (await lire(client, 'SELECT * FROM app.etat_levees($1, $2::date, $3::date)', p))[0];

      // Le tonnage estimé de chaque convention qui a au moins un jour dans la période
      // effective, puis le total — seulement si aucune levée ne manque de volume ni de
      // densité, et s'il y a des levées : une somme d'estimations incomplètes se lirait
      // comme le tonnage de la commune.
      // Les conventions signées qui ont au moins un jour effectif dans [début, date de
      // référence] : une seule condition, pour le tonnage et pour le compte rendu à l'écran.
      const CONVENTIONS_EN_VIGUEUR = `
          SELECT c.id AS convention_id, d.numero_affiche AS numero, c.commerce_id, co.nom AS etablissement
            FROM conventions_commerciales c
            JOIN commerces co ON co.id = c.commerce_id
            LEFT JOIN documents_emis d ON d.id = c.document_id
           WHERE c.commune_id = $1 AND c.deleted_at IS NULL AND c.nature = 'convention' AND c.statut IN ('signee', 'resiliee')
             AND (c.date_resiliation IS NULL OR c.date_resiliation > c.date_debut)
             AND c.date_debut <= $3::date
             AND (CASE WHEN c.date_resiliation IS NOT NULL THEN LEAST(c.date_fin, c.date_resiliation - 1) ELSE c.date_fin END) >= $2::date`;
      const TONNAGE = `
        WITH cv AS (${CONVENTIONS_EN_VIGUEUR})
        SELECT cv.*, t.levees, t.sans_volume, t.sans_densite, t.kg_min, t.kg_max, t.densites
          FROM cv CROSS JOIN LATERAL app.tonnage_estime_convention(cv.convention_id, $2::date, $3::date) t
         ORDER BY cv.etablissement, cv.convention_id`;
      // Le tableau des levées est vide la veille d'une convention, le 1er du mois ou pour une
      // convention qui commence aujourd'hui (il s'arrête à la veille) : ce compte permet à
      // l'écran de ne pas en conclure « aucune convention en vigueur ».
      const conventionsEnVigueur = (
        await lire(client, `SELECT count(*)::int AS n FROM (${CONVENTIONS_EN_VIGUEUR}) cv`, [communeId, debut, dateReference])
      )[0].n as number;
      const conventionsTonnage = (await lire(client, TONNAGE, [communeId, debut, dateReference])).map((l) => nombres(l, ['kg_min', 'kg_max']));
      const total = (
        await lire(
          client,
          `WITH t AS (${TONNAGE})
           SELECT sum(t.levees)::int AS levees_total, sum(t.sans_volume)::int AS sans_volume, sum(t.sans_densite)::int AS sans_densite,
                  CASE WHEN sum(t.levees) IS NULL OR sum(t.levees) = 0 THEN 'aucune_levee'
                       WHEN sum(t.sans_volume) + sum(t.sans_densite) > 0 THEN 'donnees_manquantes' END AS raison,
                  CASE WHEN sum(t.levees) > 0 AND sum(t.sans_volume) + sum(t.sans_densite) = 0
                       THEN sum(t.kg_min) FILTER (WHERE t.levees > 0) END AS total_kg_min,
                  CASE WHEN sum(t.levees) > 0 AND sum(t.sans_volume) + sum(t.sans_densite) = 0
                       THEN sum(t.kg_max) FILTER (WHERE t.levees > 0) END AS total_kg_max,
                  (SELECT COALESCE(jsonb_agg(x.d ORDER BY x.d ->> 'portee', x.d ->> 'date_effet', x.d ->> 'id'), '[]'::jsonb)
                     FROM (SELECT DISTINCT ON (e ->> 'id') e AS d FROM t, jsonb_array_elements(t.densites) e ORDER BY e ->> 'id') x) AS densites
             FROM t`,
          [communeId, debut, dateReference]
        )
      )[0];

      const gisement = (await lire(client, 'SELECT * FROM app.gisement_assimiles($1, $2::date, $3::date)', p)).map((l) =>
        nombres(l, NOMBRES_GISEMENT)
      );
      const unites = gisement.filter((g) => g.niveau === 'unite');
      const categories = gisement
        .filter((g) => g.niveau === 'categorie')
        .map((c) => ({
          categorie: c.categorie,
          libelle_fr: c.libelle_fr,
          libelle_ar: c.libelle_ar,
          option: c.option,
          partielle: c.partielle,
          etablissements: c.etablissements,
          comptes: c.comptes,
          kg_jour: c.kg_jour,
          kg_jour_min: c.kg_jour_min,
          kg_jour_max: c.kg_jour_max,
          non_comptes_sans_echelle: c.non_comptes_sans_echelle,
          non_comptes_autre_unite: c.non_comptes_autre_unite,
          a_verifier_non_comptes: c.a_verifier_non_comptes,
          unites: unites
            .filter((u) => u.categorie === c.categorie)
            .map((u) => ({
              unite_echelle: u.unite_echelle,
              comptes: u.comptes,
              valeur_echelle: u.valeur_echelle,
              kg_jour: u.kg_jour,
              kg_jour_min: u.kg_jour_min,
              kg_jour_max: u.kg_jour_max,
              ratio: { n: u.campagne_n, q1: u.ratio_q1, mediane: u.ratio_mediane, q3: u.ratio_q3 },
              campagne: { id: u.campagne_id, intitule: u.campagne_intitule, close_le: u.campagne_close_le },
            })),
        }));
      const c = gisement.find((g) => g.niveau === 'commune') ?? null;
      const commune = c && {
        option: c.option,
        etablissements: c.etablissements,
        comptes: c.comptes,
        kg_jour: c.kg_jour,
        kg_jour_min: c.kg_jour_min,
        kg_jour_max: c.kg_jour_max,
        non_comptes_sans_echelle: c.non_comptes_sans_echelle,
        non_comptes_autre_unite: c.non_comptes_autre_unite,
        a_verifier_non_comptes: c.a_verifier_non_comptes,
        proxy:
          c.proxy_kg_jour == null
            ? null
            : {
                kg_jour: c.proxy_kg_jour,
                t_periode: c.proxy_t_periode,
                jours: c.proxy_jours,
                menager_kg: c.menager_kg,
                part_pct: c.part_pct,
                population: c.population,
                population_provenance: c.population_provenance,
                population_saisonniere: c.population_saisonniere,
                jours_en_saison: c.jours_en_saison,
                production_kg_hab_j: c.production_kg_hab_j,
                production_source: c.production_source,
              },
      };

      const etat = (await lire(client, 'SELECT * FROM app.etat_manquements($1, $2::date, $3::date)', p))[0];
      const manquements = etat?.registre_tenu ? await lire(client, 'SELECT * FROM app.manquements_par_mois($1, $2::date, $3::date)', p) : null;

      return {
        periode,
        debut,
        fin,
        date_reference: dateReference,
        etablissements,
        conventionnement,
        levees,
        // Sans ligne d'état (hors de la garde), « non tenu » : jamais un registre supposé.
        levees_registre_tenu: etatLevees?.registre_tenu === true,
        // Le dernier jour compté par le tableau des levées : la veille pour la période en
        // cours, quand date_reference (le tonnage) est aujourd'hui. Sans lui, l'écran ne
        // pouvait pas dire pourquoi une levée du jour, comptée au tonnage, manque aux
        // réalisées, ni dater le « registre non tenu ». Une DATE, transmise en texte.
        levees_jusqu_au: (etatLevees?.date_reference as string | undefined) ?? null,
        conventions_en_vigueur: conventionsEnVigueur,
        tonnage: {
          conventions: conventionsTonnage,
          levees_total: total?.levees_total ?? null,
          sans_volume: total?.sans_volume ?? null,
          sans_densite: total?.sans_densite ?? null,
          raison: total?.raison ?? null,
          total_kg_min: total?.total_kg_min == null ? null : Number(total.total_kg_min),
          total_kg_max: total?.total_kg_max == null ? null : Number(total.total_kg_max),
          densites: total?.densites ?? [],
        },
        gisement: { categories, commune },
        manquements,
        manquements_annules: etat?.registre_tenu ? etat.annules : null,
        assiettes: null,
      };
    });
    res.json(tableau);
  })
);
