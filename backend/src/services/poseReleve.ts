// ---------------------------------------------------------------------------
// Poser un relevé dans un circuit : ses arrêts et son itinéraire.
//
// UN SEUL ENDROIT. L'import d'un fichier (GPX, KML, KMZ, GeoJSON, CSV :
// POST /circuits/{id}/import-kml) et l'intégration d'un relevé de terrain
// validé par la commune (jalon F, F6.4 : POST /releves-terrain/{id}/integration)
// posent les arrêts et le tracé d'un circuit de la même façon. Deux logiques
// auraient fini par diverger — l'ordre en mode complément, la provenance du
// tracé, la remise à zéro de ce qui a été remplacé —, et un circuit n'aurait
// pas dit la même chose selon le chemin par lequel il était arrivé.
//
// Ce qui diffère d'un chemin à l'autre est un PARAMÈTRE, pas une branche
// cachée : la provenance des arrêts (`import_kml`, `releve_terrain`), celle du
// tracé, et la règle qui protège un itinéraire prévu.
// ---------------------------------------------------------------------------

import type pg from 'pg';
import type { TypePoint } from './kml.js';

export interface ArretAPoser {
  voyage: number;
  ordre: number;
  nom: string | null;
  type: TypePoint;
  lat: number;
  lng: number;
  precisionM: number | null;
  /** Heure locale « HH:MM:SS », telle que relevée. */
  heureObservee: string | null;
  observation: string | null;
  /** Les attributs de l'arrêt (points_collecte.attributs) ; absents : un objet vide. */
  attributs?: object;
}

export interface PoseReleve {
  circuitId: string;
  communeId: string;
  /** Le compte qui pose : il signe la suppression logique des arrêts remplacés. */
  auteur: string;
  /** Arrêts à poser ; vide : aucun arrêt touché. */
  arrets: ArretAPoser[];
  /** Provenance des arrêts posés. */
  sourceArrets: 'import_kml' | 'releve_terrain';
  /** Remplacer les arrêts existants (suppression logique), ou les compléter à la suite. */
  remplacer: boolean;
  /** Tracé à poser, [lng, lat][] par segment ; vide : aucun tracé touché. */
  lignes: [number, number][][];
  traceSource: 'kmz_prevu' | 'gps_observe' | 'releve_terrain' | null;
  /** Le nom du fichier, ou la désignation du relevé, gardé comme provenance. */
  fichier: string;
  /**
   * Un itinéraire PRÉVU (dessiné, saisi) ne se remplace pas par un trajet relevé
   * (cadrage F0 § 5.2, constat E4). Vrai pour un relevé de terrain ; l'import
   * d'un fichier garde son comportement : déposé comme itinéraire, il le pose.
   */
  garderItinerairePrevu: boolean;
  /**
   * En complément, un tracé déjà en place (relevé ou importé) n'est pas
   * remplacé par le seul nouveau relevé : les tronçons s'ajoutent à la suite,
   * et le tracé ne dirait plus que la dernière collecte. Vrai pour une
   * intégration qui complète ; l'import d'un fichier garde son comportement.
   */
  garderTraceExistante: boolean;
}

export interface ResultatPose {
  remplaces: number;
  crees: number;
  /** Le tracé a été posé ; faux s'il n'y en avait pas, ou si l'itinéraire prévu a été gardé. */
  tracePosee: boolean;
  /** L'itinéraire prévu du circuit a été gardé (sa provenance), sinon null. */
  itinerairePrevuGarde: string | null;
  /** Le tracé déjà en place a été gardé (complément), sa provenance ; sinon null. */
  traceExistanteGardee: string | null;
}

/** Provenances d'un tracé qui disent un itinéraire PRÉVU, jamais remplacé par un relevé. */
export const ITINERAIRES_PREVUS = ['kmz_prevu', 'saisie'];

export async function poserReleve(client: pg.PoolClient, p: PoseReleve): Promise<ResultatPose> {
  let remplaces = 0;
  const poseArrets = p.arrets.length > 0;
  if (p.remplacer && poseArrets) {
    const r = await client.query(
      `UPDATE points_collecte SET deleted_at = now(), deleted_by = $1
        WHERE circuit_id = $2 AND deleted_at IS NULL`,
      [p.auteur, p.circuitId]
    );
    remplaces = r.rowCount ?? 0;
  }

  // En mode complément, les nouveaux points prennent la suite.
  const depart = p.remplacer
    ? 0
    : Number(
        (
          await client.query(
            `SELECT COALESCE(max(ordre), 0) AS m FROM points_collecte
              WHERE circuit_id = $1 AND deleted_at IS NULL`,
            [p.circuitId]
          )
        ).rows[0].m
      );

  for (const a of p.arrets) {
    await client.query(
      `INSERT INTO points_collecte
         (circuit_id, commune_id, voyage, ordre, nom, type, geom, precision_m,
          heure_observee, observation, source, attributs)
       VALUES ($1,$2,$3,$4,$5,$6, ST_SetSRID(ST_MakePoint($7,$8),4326), $9, $10::time, $11, $12, $13::jsonb)`,
      [
        p.circuitId,
        p.communeId,
        a.voyage,
        depart + a.ordre,
        a.nom,
        a.type,
        a.lng,
        a.lat,
        a.precisionM,
        a.heureObservee,
        a.observation,
        p.sourceArrets,
        JSON.stringify(a.attributs ?? {}),
      ]
    );
  }

  // Le tracé ne porte aucune logique métier : c'est un fond de plan. Sa
  // provenance est conservée pour qu'on ne confonde jamais un itinéraire
  // dessiné avec un trajet relevé au GPS.
  const lignes = p.lignes.filter((l) => l.length >= 2);
  let tracePosee = false;
  let itinerairePrevuGarde: string | null = null;
  let traceExistanteGardee: string | null = null;
  if (lignes.length > 0) {
    const actuelle = (
      await client.query<{ trace_source: string | null; a_trace: boolean }>(
        'SELECT trace_source, trace IS NOT NULL AS a_trace FROM circuits WHERE id = $1',
        [p.circuitId]
      )
    ).rows[0];
    if (p.garderItinerairePrevu && actuelle?.a_trace && ITINERAIRES_PREVUS.includes(actuelle.trace_source ?? '')) {
      itinerairePrevuGarde = actuelle.trace_source;
    } else if (p.garderTraceExistante && actuelle?.a_trace) {
      traceExistanteGardee = actuelle.trace_source ?? 'inconnue';
    } else {
      const wkt = `MULTILINESTRING(${lignes.map((l) => `(${l.map(([x, y]) => `${x} ${y}`).join(',')})`).join(',')})`;
      await client.query(
        `UPDATE circuits
            SET trace = ST_Multi(ST_SetSRID(ST_GeomFromText($1), 4326)),
                trace_source = $2,
                trace_importee_le = now(),
                trace_fichier = $3,
                updated_at = now()
          WHERE id = $4`,
        [wkt, p.traceSource, p.fichier, p.circuitId]
      );
      tracePosee = true;
    }
  }
  if (poseArrets) {
    // « Arrêts importés le 3 mai depuis GPSWpts.kml » vaut mieux que deux
    // cases vides identiques six mois plus tard.
    await client.query(
      `UPDATE circuits SET points_importes_le = now(), points_fichier = $1, updated_at = now()
        WHERE id = $2`,
      [p.fichier, p.circuitId]
    );
  }

  return { remplaces, crees: p.arrets.length, tracePosee, itinerairePrevuGarde, traceExistanteGardee };
}
