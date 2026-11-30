// ---------------------------------------------------------------------------
// Jalon F, F6 — une collecte de terrain telle que la commune la contrôle.
//
// UNE SEULE LECTURE. La fiche (F6.2), l'export (F6.7) et l'intégration (F6.4)
// lisent la collecte par la même fonction : la donnée brute de la zone de
// dépôt, et par-dessus, les corrections de la commune (F6.3), qui ne la
// modifient jamais. Si chacun appliquait les corrections à sa façon, la carte
// montrerait un point à un endroit et le circuit intégré l'aurait à un autre.
//
// CE QUI N'Y EST JAMAIS : le déposant. Il reste sur terrain_sessions, illisible
// par l'API ; le directeur lit l'auteur d'une collecte par une route à part,
// journalisée (DECISIONS_2026-11-12.md § 3, point ouvert 1).
//
// LA PLATEFORME PROPOSE (règle d'or 1.5). Le type d'un point ou d'un tronçon
// est lu dans les réponses quand le formulaire le dit ; sinon il est « non
// renseigné », jamais deviné. L'élément le plus proche d'un objet libre est
// une PROPOSITION : seule la commune rattache.
// ---------------------------------------------------------------------------

import type pg from 'pg';
import type { TypePoint } from './kml.js';
import { enginDecritDe, type Definition, type Libelle, type Noeud } from './xlsform.js';

export const TYPES_POINT: TypePoint[] = [
  'porte_a_porte', 'point_de_collecte', 'debut_collecte', 'fin_collecte', 'point_noir',
  'centre_transfert', 'hors_conteneur', 'parc_municipal', 'autre',
];
export const MODES_COLLECTE = ['porte_a_porte', 'conteneurs', 'mixte'] as const;
export type ModeCollecte = (typeof MODES_COLLECTE)[number];

// Les choix de la liste des types de point du formulaire de la FNCT (zr6co26),
// lus selon la correspondance proposée au cadrage F0 § 2.2 — à valider par un
// chef de dépôt (point_de_signalisation → autre, faute de type existant). Les
// noms des types de SIIPI sont reconnus tels quels, et « point_collecte »
// (l'éditeur de F1b) comme « point_de_collecte ».
const CHOIX_TYPE_POINT: Record<string, TypePoint> = {
  ...Object.fromEntries(TYPES_POINT.map((t) => [t, t])),
  point_collecte: 'point_de_collecte',
  parc: 'parc_municipal',
  point_de_d_part: 'debut_collecte',
  fin_de_collecte: 'fin_collecte',
  centre_de_transfert: 'centre_transfert',
  d_chets_hors_conteneur: 'hors_conteneur',
  conteneur: 'point_de_collecte',
  poubelle: 'point_de_collecte',
  conteneur_priv: 'point_de_collecte',
  demi_f_t: 'point_de_collecte',
  point_de_signalisation: 'autre',
};

// Le cadrage F0 § 2.2 : ces choix sont un point de collecte AVEC SON CONTENANT.
// Le type de SIIPI ne dit pas le contenant ; il est gardé à côté, dans les
// attributs de l'arrêt intégré, tel que l'agent l'a choisi.
export const CONTENANTS = ['conteneur', 'poubelle', 'conteneur_priv', 'demi_f_t'] as const;

/**
 * Un avis de la fiche ou de l'intégration : un code et ses valeurs, que l'écran
 * dit en français ou en arabe (relevesTerrain.avisCodes.<code>). Un texte qui
 * n'a pas de code (un avis de la zone de dépôt que la lecture ne reconnaît pas)
 * passe sous le code « texte », tel quel : rien ne se traduit à moitié.
 */
export interface Avis {
  code: string;
  valeurs: Record<string, string | number>;
}
export const avis = (code: string, valeurs: Record<string, string | number> = {}): Avis => ({ code, valeurs });

// Les avis que la zone de dépôt (F2, terrain.routes.ts) écrit en français dans
// terrain_sessions.avis, reconnus pour être dits dans la langue de l'écran. Un
// avis qui change de texte là-bas sans changer ici tombe sous « texte » : il
// reste lisible, en français.
const AVIS_DEPOT: [RegExp, string, string[]][] = [
  [/^(.+) \((.+)\) est antérieur à 2020 : /, 'horloge_anterieure', ['champ', 'valeur']],
  [/^(.+) \((.+)\) est postérieur de plus de 10 minutes à la réception : /, 'horloge_posterieure', ['champ', 'valeur']],
  [/^termine_le est antérieur à commence_le : /, 'fin_avant_debut', []],
  [/^La version du formulaire a été retirée depuis : /, 'version_retiree', []],
  [/^L’engin « (.+) » \(question (.+)\) n’est pas de la commune /, 'engin_hors_commune', ['valeur', 'question']],
  [/^Le circuit « (.+) » \(question (.+)\) n’est pas de la commune /, 'circuit_hors_commune', ['valeur', 'question']],
  [/^L’engin est décrit \(type « (.+) », matricule (\d+)\), pas choisi dans une liste : /, 'engin_decrit', ['type', 'matricule']],
  [/^Le voyage « (.+) » n’est pas un numéro de 1 à 20 : /, 'voyage_invalide', ['valeur']],
  [/^(\d+) points? de la trace hors de Tunisie : /, 'trace_hors_tunisie', ['n']],
];

/**
 * Le libellé du choix `valeur` de la question du TYPE de l'engin décrit, tel que la
 * version du formulaire le porte (« Autre » pour OTHER) ; null si la définition ne
 * décrit pas d'engin ou ne connaît pas ce choix. Une définition gardée avant le
 * 30/11/2026 ne porte pas `engin_decrit` : il se repère sur ses nœuds, comme au
 * téléchargement (definitionServie).
 */
export function libelleTypeDecrit(definition: unknown, valeur: string): Libelle | null {
  const d = definition as Partial<Definition> | null;
  if (!d || typeof d !== 'object' || !Array.isArray(d.questions)) return null;
  const decrit = d.engin_decrit !== undefined ? d.engin_decrit : enginDecritDe(d.questions, d.troncon ?? null);
  if (!decrit) return null;
  const chercher = (l: Noeud[]): Noeud | null => {
    for (const n of l) {
      if (n.nom === decrit.type) return n;
      const e = n.enfants ? chercher(n.enfants) : null;
      if (e) return e;
    }
    return null;
  };
  const liste = chercher(d.questions)?.liste;
  return (liste && d.listes?.[liste]?.find((c) => c.nom === valeur)?.libelle) || null;
}

/** Un avis de la zone de dépôt, en code et valeurs. */
export function coderAvisDepot(texte: string): Avis {
  for (const [motif, code, noms] of AVIS_DEPOT) {
    const m = motif.exec(texte);
    if (m) return avis(code, Object.fromEntries(noms.map((n, i) => [n, n === 'n' ? Number(m[i + 1]) : m[i + 1]])));
  }
  return avis('texte', { texte });
}

type Requete = Pick<pg.PoolClient, 'query'>;

export interface Reponse {
  question: string;
  valeur: string;
  saisie_autre: boolean;
}

export interface PointTrace {
  numero: number;
  horodatage: string;
  lat: number;
  lng: number;
  altitude: number | null;
  precision_m: number | null;
  vitesse_kmh: number | null;
  cap: number | null;
  ecarte: boolean;
  motif_ecart: string | null;
}

export interface TronconEffectif {
  id: string;
  numero: number;
  rang_debut: number;
  rang_fin: number | null;
  rang_debut_recu: number;
  rang_fin_recu: number | null;
  ouvert_le: string;
  ferme_le: string | null;
  mode_collecte: ModeCollecte | null;
  /** D'où vient le type : la correction de la commune, la réponse du formulaire, ou rien. */
  mode_origine: 'correction' | 'reponse' | null;
  ecarte: boolean;
  corrections: string[];
  reponses: Reponse[];
}

export interface PointReleveEffectif {
  id: string;
  numero: number;
  troncon_id: string | null;
  rang_trace: number | null;
  horodatage: string | null;
  lat: number | null;
  lng: number | null;
  lat_recue: number | null;
  lng_recue: number | null;
  precision_m: number | null;
  source_position: string | null;
  type: TypePoint | null;
  type_origine: 'correction' | 'reponse' | null;
  /** Plusieurs types lus dans les réponses (choix multiple) : le premier est retenu, et c'est dit. */
  types_lus: TypePoint[];
  ecarte: boolean;
  corrections: string[];
  reponses: Reponse[];
}

export interface Rattachement {
  cible: 'troncon' | 'point_releve' | 'arret' | 'aucun';
  id: string | null;
  proposition_suivie: boolean;
  rattache_le: string;
}

export interface Proposition {
  cible: 'troncon' | 'point_releve' | 'arret';
  id: string;
  distance_m: number | null;
  ecart_s: number | null;
}

export interface MediaReleve {
  id: string;
  nature: 'photo' | 'son' | 'video' | 'note';
  libre: boolean;
  question: string | null;
  instance_id: string | null;
  troncon_id: string | null;
  rang_trace: number | null;
  horodatage: string;
  lat: number | null;
  lng: number | null;
  precision_m: number | null;
  duree_s: number | null;
  texte: string | null;
  type_mime: string | null;
  etat: string;
  motif_refus: string | null;
  fichier_id: string | null;
  rattachement: Rattachement | null;
  proposition: Proposition | null;
}

export interface ElementPropose {
  id: string;
  nature: 'engin' | 'circuit' | 'point';
  liste_siipi: string;
  question: string;
  instance_id: string | null;
  valeur: string;
  issue: 'en_attente' | 'accepte' | 'rapproche' | 'rejete';
  registre_id: string | null;
  rapproche_de: string | null;
  motif: string | null;
  decide_le: string | null;
  /**
   * L'engin décrit par l'agent (type et chiffres du matricule, décision du
   * 30/11/2026) ; null pour un élément saisi après « autre » ou un identifiant
   * inconnu.
   */
  engin_decrit: { type: string; type_libelle: Libelle | null; matricule: string } | null;
  /**
   * Ce que SIIPI propose pour un engin décrit : les engins de la commune dont
   * l'immatriculation se termine par ces chiffres (app.engins_candidats_decrits).
   * Tous, aucun choisi ; vide s'il n'y en a pas, ou pour un autre élément.
   */
  candidats: CandidatEngin[];
}

export interface CandidatEngin {
  id: string;
  immatriculation: string;
  type: string;
  type_formulaire: string | null;
  etat: string;
  /** Vrai : la catégorie de l'engin est le type décrit ; faux : une autre ; null : l'engin n'en a pas. */
  type_concorde: boolean | null;
}

export interface Session {
  id: string;
  commune_id: string;
  formulaire_id: string;
  formulaire_version_id: string;
  formulaire_titre_fr: string;
  formulaire_titre_ar: string | null;
  formulaire_numero: number;
  version_retiree: boolean;
  engin_id: string | null;
  engin_immatriculation: string | null;
  engin_propose: boolean;
  circuit_id: string | null;
  circuit_nom: string | null;
  circuit_propose: boolean;
  voyage: number | null;
  commence_le: string;
  termine_le: string;
  jour_tunis: string;
  recu_le: string;
  etat: 'recue' | 'validee' | 'rejetee' | 'integree';
  trace_question: string | null;
  trace_reglage: unknown;
  trace_commencee_le: string | null;
  trace_arretee_le: string | null;
  trace_pauses: unknown;
  trace_batterie: unknown;
  avis: Avis[];
}

export interface Releve {
  session: Session;
  reponses: Reponse[];
  trace: PointTrace[];
  troncons: TronconEffectif[];
  points: PointReleveEffectif[];
  medias: MediaReleve[];
  elements: ElementPropose[];
  renvois_differents: { recu_le: string; empreinte_envoi: string }[];
  decisions: {
    etat_avant: string;
    etat: string;
    motif: string | null;
    circuit_id: string | null;
    circuit_nom: string | null;
    bilan: unknown;
    decide_le: string;
  }[];
  /** Les arrêts du circuit de la collecte (désigné, ou d'intégration), candidats au rattachement. */
  arrets: { id: string; voyage: number; ordre: number; type: string; lat: number; lng: number; heure_observee: string | null }[];
}

const num = (v: unknown): number | null => (v === null || v === undefined ? null : Number(v));
const iso = (v: unknown): string | null => (v === null || v === undefined ? null : v instanceof Date ? v.toISOString() : String(v));

/** Les types de point lus dans des réponses (un choix multiple sépare ses valeurs par des espaces). */
export function typesLus(reponses: Reponse[]): TypePoint[] {
  const vus: TypePoint[] = [];
  for (const r of reponses) {
    if (r.saisie_autre) continue;
    for (const jeton of r.valeur.split(/\s+/)) {
      const t = CHOIX_TYPE_POINT[jeton];
      if (t && !vus.includes(t)) vus.push(t);
    }
  }
  return vus;
}

/** Le type de collecte d'un tronçon lu dans ses réponses : le premier choix qui en nomme un. */
export function modeLu(reponses: Reponse[]): ModeCollecte | null {
  for (const r of reponses) {
    if (r.saisie_autre) continue;
    for (const jeton of r.valeur.split(/\s+/)) {
      if ((MODES_COLLECTE as readonly string[]).includes(jeton)) return jeton as ModeCollecte;
    }
  }
  return null;
}

/** Distance sur la sphère (m) : assez juste pour comparer des candidats à quelques centaines de mètres. */
export function distanceM(a: { lat: number; lng: number }, b: { lat: number; lng: number }): number {
  const r = 6_371_008.8;
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLng = (b.lng - a.lng) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLng / 2) ** 2;
  return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
}

/** Distance d'une position à une suite de sommets (m), au plus proche segment. */
function distanceALigne(p: { lat: number; lng: number }, ligne: { lat: number; lng: number }[]): number | null {
  if (ligne.length === 0) return null;
  if (ligne.length === 1) return distanceM(p, ligne[0]);
  // Projection locale équirectangulaire : à l'échelle d'une rue, l'écart est négligeable.
  const kx = 111_320 * Math.cos((p.lat * Math.PI) / 180);
  const ky = 110_540;
  let min = Infinity;
  for (let i = 0; i < ligne.length - 1; i++) {
    const ax = (ligne[i].lng - p.lng) * kx, ay = (ligne[i].lat - p.lat) * ky;
    const bx = (ligne[i + 1].lng - p.lng) * kx, by = (ligne[i + 1].lat - p.lat) * ky;
    const dx = bx - ax, dy = by - ay;
    const l2 = dx * dx + dy * dy;
    const t = l2 === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / l2));
    min = Math.min(min, Math.hypot(ax + t * dx, ay + t * dy));
  }
  return min;
}

/** Les points de la trace d'un tronçon, bornes en vigueur comprises, sans les points écartés. */
export function sommetsTroncon(t: TronconEffectif, trace: PointTrace[]): PointTrace[] {
  const fin = t.rang_fin ?? Infinity;
  return trace.filter((p) => !p.ecarte && p.numero >= t.rang_debut && p.numero <= fin);
}

/**
 * L'élément de la collecte le plus proche d'un objet libre : par la position
 * d'abord (point relevé, arrêt, tronçon), puis, sans position, par l'heure (le
 * tronçon ouvert à cet instant, ou le point relevé le plus proche dans le
 * temps). Rien de proche : aucune proposition, jamais un choix au hasard.
 */
export function proposer(m: MediaReleve, r: Pick<Releve, 'trace' | 'troncons' | 'points' | 'arrets'>): Proposition | null {
  const t0 = Date.parse(m.horodatage);
  const ecart = (h: string | null) => (h ? Math.round(Math.abs(Date.parse(h) - t0) / 1000) : null);
  const candidats: Proposition[] = [];
  if (m.lat !== null && m.lng !== null) {
    const ici = { lat: m.lat, lng: m.lng };
    for (const p of r.points) {
      if (p.ecarte || p.lat === null || p.lng === null) continue;
      candidats.push({ cible: 'point_releve', id: p.id, distance_m: distanceM(ici, { lat: p.lat, lng: p.lng }), ecart_s: ecart(p.horodatage) });
    }
    for (const a of r.arrets) {
      candidats.push({ cible: 'arret', id: a.id, distance_m: distanceM(ici, a), ecart_s: null });
    }
    for (const t of r.troncons) {
      if (t.ecarte) continue;
      const d = distanceALigne(ici, sommetsTroncon(t, r.trace));
      if (d !== null) candidats.push({ cible: 'troncon', id: t.id, distance_m: d, ecart_s: null });
    }
    // Un point ou un arrêt à moins de 25 m l'emporte sur le tronçon qui le porte :
    // une photo prise devant un bac désigne le bac, pas la rue.
    const ponctuels = candidats.filter((c) => c.cible !== 'troncon' && (c.distance_m ?? Infinity) <= 25);
    const parmi = ponctuels.length ? ponctuels : candidats.filter((c) => (c.distance_m ?? Infinity) <= 100);
    parmi.sort((a, b) => (a.distance_m! - b.distance_m!) || ((a.ecart_s ?? Infinity) - (b.ecart_s ?? Infinity)));
    if (parmi[0]) return { ...parmi[0], distance_m: Math.round(parmi[0].distance_m! * 10) / 10 };
    return null;
  }
  // Sans position : le tronçon que le téléphone avait en cours, sinon celui ouvert à cet instant.
  if (m.troncon_id && r.troncons.some((t) => t.id === m.troncon_id && !t.ecarte)) {
    return { cible: 'troncon', id: m.troncon_id, distance_m: null, ecart_s: null };
  }
  const ouvert = r.troncons.find(
    (t) => !t.ecarte && Date.parse(t.ouvert_le) <= t0 && (t.ferme_le === null || Date.parse(t.ferme_le) >= t0)
  );
  if (ouvert) return { cible: 'troncon', id: ouvert.id, distance_m: null, ecart_s: null };
  const parTemps = r.points
    .filter((p) => !p.ecarte && p.horodatage)
    .map((p) => ({ p, e: ecart(p.horodatage)! }))
    .filter((x) => x.e <= 600)
    .sort((a, b) => a.e - b.e)[0];
  return parTemps ? { cible: 'point_releve', id: parTemps.p.id, distance_m: null, ecart_s: parTemps.e } : null;
}

/**
 * La collecte, brute et corrigée. `null` si elle n'est pas lisible par
 * l'appelant (hors de son périmètre : introuvable).
 */
export async function chargerReleve(client: Requete, id: string): Promise<Releve | null> {
  const s = (
    await client.query(
      `SELECT s.id, s.commune_id, s.formulaire_id, s.formulaire_version_id, f.titre_fr AS formulaire_titre_fr,
              f.titre_ar AS formulaire_titre_ar, v.numero AS formulaire_numero, s.version_retiree,
              s.engin_id, ve.registration AS engin_immatriculation, s.engin_propose,
              s.circuit_id, ci.nom AS circuit_nom, s.circuit_propose, s.voyage,
              s.commence_le, s.termine_le, s.jour_tunis, s.recu_le, s.etat, s.trace_question, s.trace_reglage,
              s.trace_commencee_le, s.trace_arretee_le, s.trace_pauses, s.trace_batterie, s.avis
         FROM terrain_sessions s
         JOIN formulaires_terrain f ON f.id = s.formulaire_id
         JOIN formulaires_terrain_versions v ON v.id = s.formulaire_version_id
         LEFT JOIN vehicules ve ON ve.id = s.engin_id
         LEFT JOIN circuits ci ON ci.id = s.circuit_id
        WHERE s.id = $1`,
      [id]
    )
  ).rows[0];
  if (!s) return null;
  // La définition de la version : les libellés des choix (le type d'un engin décrit).
  const definition = (await client.query('SELECT definition FROM formulaires_terrain_versions WHERE id = $1', [s.formulaire_version_id]))
    .rows[0]?.definition ?? null;
  // Le type d'un engin décrit se dit par le libellé de son choix, jamais par son nom
  // brut (« OTHER » pour « Autre ») : l'avis porte les deux langues, l'écran choisit.
  const avisCode = (texte: string): Avis => {
    const a = coderAvisDepot(texte);
    if (a.code !== 'engin_decrit') return a;
    const l = libelleTypeDecrit(definition, String(a.valeurs.type));
    return l ? avis(a.code, { ...a.valeurs, ...(l.fr ? { type_fr: l.fr } : {}), ...(l.ar ? { type_ar: l.ar } : {}) }) : a;
  };

  const [reponses, trace, troncons, points, medias, elements, renvois, decisions, corrections, rattachements] = await Promise.all([
    client.query(
      `SELECT porteur, troncon_id, instance_id, question, valeur, saisie_autre FROM terrain_reponses
        WHERE session_id = $1 ORDER BY porteur, rang_instance NULLS FIRST, question, saisie_autre`,
      [id]
    ),
    client.query(
      `SELECT rang, horodatage, latitude, longitude, altitude, precision_m, vitesse_kmh, cap, ecarte, motif_ecart
         FROM terrain_points_trace WHERE session_id = $1 ORDER BY rang`,
      [id]
    ),
    client.query(`SELECT id, rang, rang_debut, rang_fin, ouvert_le, ferme_le FROM terrain_troncons WHERE session_id = $1 ORDER BY rang`, [id]),
    client.query(
      `SELECT id, rang, troncon_id, rang_trace, horodatage, latitude, longitude, precision_m, source_position
         FROM terrain_points_releves WHERE session_id = $1 ORDER BY rang`,
      [id]
    ),
    client.query(
      `SELECT id, nature, libre, question, instance_id, troncon_id, rang_trace, horodatage, latitude, longitude, precision_m,
              duree_s, texte, type_mime, etat, motif_refus, fichier_id
         FROM terrain_medias WHERE session_id = $1 ORDER BY horodatage, id`,
      [id]
    ),
    client.query(
      `SELECT id, nature, liste_siipi, question, instance_id, valeur, issue, registre_id, rapproche_de, motif, decide_le,
              engin_type_decrit, engin_matricule_decrit
         FROM terrain_elements_proposes WHERE session_id = $1 ORDER BY nature, question, id`,
      [id]
    ),
    client.query(`SELECT recu_le, empreinte_envoi FROM terrain_renvois_differents WHERE session_id = $1 ORDER BY recu_le`, [id]),
    client.query(
      `SELECT d.etat_avant, d.etat, d.motif, d.circuit_id, c.nom AS circuit_nom, d.bilan, d.decide_le
         FROM terrain_decisions d LEFT JOIN circuits c ON c.id = d.circuit_id
        WHERE d.session_id = $1 ORDER BY d.decide_le, d.id`,
      [id]
    ),
    client.query(`SELECT * FROM terrain_corrections WHERE session_id = $1 ORDER BY ordre`, [id]),
    client.query(`SELECT * FROM terrain_rattachements WHERE session_id = $1 ORDER BY ordre`, [id]),
  ]);

  // La dernière correction de chaque nature, par objet.
  const derniere = new Map<string, any>();
  for (const k of corrections.rows) derniere.set(`${k.nature}:${k.point_releve_id ?? k.troncon_id}`, k);
  const correction = (nature: string, objet: string) => {
    const k = derniere.get(`${nature}:${objet}`);
    return k && !k.retour_brut ? k : null;
  };
  const corrige = (objet: string, natures: string[]) => natures.filter((n) => derniere.has(`${n}:${objet}`) && correction(n, objet));

  const lignesReponses = reponses.rows as any[];
  const reponsesDe = (f: (r: any) => boolean): Reponse[] =>
    lignesReponses.filter(f).map((r) => ({ question: r.question, valeur: r.valeur, saisie_autre: r.saisie_autre }));

  const traceLue: PointTrace[] = trace.rows.map((p: any) => ({
    numero: p.rang, horodatage: iso(p.horodatage)!, lat: p.latitude, lng: p.longitude, altitude: num(p.altitude),
    precision_m: num(p.precision_m), vitesse_kmh: num(p.vitesse_kmh), cap: num(p.cap), ecarte: p.ecarte, motif_ecart: p.motif_ecart,
  }));

  const tronconsLus: TronconEffectif[] = troncons.rows.map((t: any) => {
    const rep = reponsesDe((r) => r.porteur === 'troncon' && r.troncon_id === t.id);
    const bornes = correction('bornes_troncon', t.id);
    const type = correction('type_troncon', t.id);
    const ecart = correction('ecarter_troncon', t.id);
    const lu = modeLu(rep);
    return {
      id: t.id, numero: t.rang,
      rang_debut: bornes ? bornes.rang_debut : t.rang_debut,
      rang_fin: bornes ? bornes.rang_fin : t.rang_fin,
      rang_debut_recu: t.rang_debut, rang_fin_recu: t.rang_fin,
      ouvert_le: iso(t.ouvert_le)!, ferme_le: iso(t.ferme_le),
      mode_collecte: type ? type.mode_collecte : lu,
      mode_origine: type ? 'correction' : lu ? 'reponse' : null,
      ecarte: ecart ? ecart.ecarte : false,
      corrections: corrige(t.id, ['bornes_troncon', 'type_troncon', 'ecarter_troncon']),
      reponses: rep,
    };
  });

  const pointsLus: PointReleveEffectif[] = points.rows.map((p: any) => {
    const rep = reponsesDe((r) => r.porteur === 'instance' && r.instance_id === p.id);
    const pos = correction('position_point', p.id);
    const type = correction('type_point', p.id);
    const ecart = correction('ecarter_point', p.id);
    const lus = typesLus(rep);
    return {
      id: p.id, numero: p.rang, troncon_id: p.troncon_id, rang_trace: p.rang_trace, horodatage: iso(p.horodatage),
      lat: pos ? pos.latitude : num(p.latitude), lng: pos ? pos.longitude : num(p.longitude),
      lat_recue: num(p.latitude), lng_recue: num(p.longitude),
      precision_m: pos ? null : num(p.precision_m), source_position: pos ? 'correction' : p.source_position,
      type: type ? type.type_point : lus[0] ?? null,
      type_origine: type ? 'correction' : lus.length ? 'reponse' : null,
      types_lus: lus,
      ecarte: ecart ? ecart.ecarte : false,
      corrections: corrige(p.id, ['position_point', 'type_point', 'ecarter_point']),
      reponses: rep,
    };
  });

  // Les arrêts candidats : ceux du circuit désigné par la collecte, et du circuit où elle a été intégrée.
  const circuits = [s.circuit_id, ...decisions.rows.map((d: any) => d.circuit_id)].filter((c): c is string => !!c);
  const arrets = circuits.length
    ? (
        await client.query(
          `SELECT id, voyage, ordre, type, ST_Y(geom)::float8 AS lat, ST_X(geom)::float8 AS lng, heure_observee::text AS heure_observee
             FROM points_collecte WHERE circuit_id = ANY($1::uuid[]) AND deleted_at IS NULL ORDER BY voyage, ordre`,
          [[...new Set(circuits)]]
        )
      ).rows
    : [];

  const dernierRattachement = new Map<string, any>();
  for (const r of rattachements.rows) dernierRattachement.set(r.media_id, r);

  const base = { trace: traceLue, troncons: tronconsLus, points: pointsLus, arrets };
  const mediasLus: MediaReleve[] = medias.rows.map((m: any) => {
    const r = dernierRattachement.get(m.id);
    const media: MediaReleve = {
      id: m.id, nature: m.nature, libre: m.libre, question: m.question, instance_id: m.instance_id, troncon_id: m.troncon_id,
      rang_trace: m.rang_trace, horodatage: iso(m.horodatage)!, lat: num(m.latitude), lng: num(m.longitude),
      precision_m: num(m.precision_m), duree_s: num(m.duree_s), texte: m.texte, type_mime: m.type_mime, etat: m.etat,
      motif_refus: m.motif_refus, fichier_id: m.fichier_id,
      rattachement: r
        ? { cible: r.cible, id: r.troncon_id ?? r.point_releve_id ?? r.point_collecte_id ?? null, proposition_suivie: r.proposition_suivie, rattache_le: iso(r.rattache_le)! }
        : null,
      proposition: null,
    };
    if (media.libre) media.proposition = proposer(media, base);
    return media;
  });

  return {
    session: {
      ...s,
      commence_le: iso(s.commence_le)!, termine_le: iso(s.termine_le)!, recu_le: iso(s.recu_le)!,
      trace_commencee_le: iso(s.trace_commencee_le), trace_arretee_le: iso(s.trace_arretee_le),
      avis: (Array.isArray(s.avis) ? s.avis : []).map((a: unknown) => avisCode(String(a))),
    },
    reponses: reponsesDe((r) => r.porteur === 'session'),
    trace: traceLue,
    troncons: tronconsLus,
    points: pointsLus,
    medias: mediasLus,
    elements: await Promise.all(
      elements.rows.map(async ({ engin_type_decrit, engin_matricule_decrit, ...e }: any): Promise<ElementPropose> => ({
        ...e,
        decide_le: iso(e.decide_le),
        engin_decrit: engin_matricule_decrit
          ? { type: engin_type_decrit, type_libelle: libelleTypeDecrit(definition, engin_type_decrit), matricule: engin_matricule_decrit }
          : null,
        // Proposés tant que la commune n'a pas décidé, et rappelés ensuite :
        // la fiche montre ce qui lui était proposé à côté de ce qu'elle a fait.
        candidats: engin_matricule_decrit
          ? (await client.query<CandidatEngin>('SELECT * FROM app.engins_candidats_decrits($1)', [e.id])).rows
          : [],
      }))
    ),
    renvois_differents: renvois.rows.map((r: any) => ({ recu_le: iso(r.recu_le)!, empreinte_envoi: r.empreinte_envoi })),
    decisions: decisions.rows.map((d: any) => ({ ...d, decide_le: iso(d.decide_le)! })),
    arrets,
  };
}

// ---------------------------------------------------------------------------
// L'intégration (F6.4) : ce que la collecte posera dans le circuit.
// ---------------------------------------------------------------------------

export interface PlanIntegration {
  arrets: {
    voyage: number;
    ordre: number;
    nom: string | null;
    /** null : non renseigné. L'intégration est alors refusée, jamais devinée. */
    type: TypePoint | null;
    lat: number;
    lng: number;
    precisionM: number | null;
    heureObservee: string | null;
    observation: string | null;
    /** Le contenant choisi (cadrage § 2.2) et les réponses du point, gardés dans points_collecte.attributs. */
    attributs: AttributsArret;
    point_releve_id: string;
  }[];
  troncons: {
    terrain_troncon_id: string;
    numero: number;
    mode_collecte: ModeCollecte | null;
    sommets: [number, number][];
    debut: string | null;
    fin: string | null;
  }[];
  /**
   * L'itinéraire : la trace gardée, d'un seul tenant, coupée seulement là où la
   * commune a écarté un tronçon. Faite des seuls sommets des tronçons, elle
   * laissait un trou entre deux tronçons contigus (le pas du rang 6 au rang 7).
   */
  lignes: [number, number][][];
  /** Le type de collecte que porteraient les tronçons : un seul, mixte, ou aucun. */
  mode_releve: ModeCollecte | null;
  /** Les points qui entreraient sans type : l'intégration les refuse tant que la commune ne les a pas typés. */
  points_sans_type: number[];
  avis: Avis[];
}

export interface AttributsArret {
  contenant?: (typeof CONTENANTS)[number];
  /** Les réponses du point relevé, question → valeur (« question@autre » pour une saisie hors liste). */
  reponses_releve?: Record<string, string>;
}

/** L'heure de Tunis d'un instant, « HH:MM:SS » (règle d'or 1.3 : jamais l'heure du serveur). */
export function heureTunis(instant: string | null): string | null {
  if (!instant) return null;
  return new Intl.DateTimeFormat('fr-FR', { timeZone: 'Africa/Tunis', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23' })
    .format(new Date(instant));
}

/** Le contenant lu dans les réponses d'un point : le premier choix qui en nomme un. */
export function contenantLu(reponses: Reponse[]): (typeof CONTENANTS)[number] | null {
  for (const r of reponses) {
    if (r.saisie_autre) continue;
    for (const jeton of r.valeur.split(/\s+/)) {
      if ((CONTENANTS as readonly string[]).includes(jeton)) return jeton as (typeof CONTENANTS)[number];
    }
  }
  return null;
}

export function planifierIntegration(r: Releve, voyage: number): PlanIntegration {
  const lesAvis: Avis[] = [];
  const troncons: PlanIntegration['troncons'] = [];
  for (const t of r.troncons) {
    if (t.ecarte) {
      lesAvis.push(avis('troncon_ecarte', { numero: t.numero }));
      continue;
    }
    const sommets = sommetsTroncon(t, r.trace);
    if (sommets.length < 2) {
      lesAvis.push(avis('troncon_trop_court', { numero: t.numero }));
      continue;
    }
    if (!t.mode_collecte) lesAvis.push(avis('troncon_sans_type', { numero: t.numero }));
    troncons.push({
      terrain_troncon_id: t.id, numero: troncons.length + 1, mode_collecte: t.mode_collecte,
      sommets: sommets.map((p) => [p.lng, p.lat]), debut: sommets[0].horodatage, fin: sommets[sommets.length - 1].horodatage,
    });
  }

  // L'itinéraire, depuis la trace complète : un point écarté pour sa précision
  // est sauté (la ligne continue), un tronçon écarté par la commune coupe la
  // ligne (il n'entre pas dans le circuit).
  const dansEcarte = (n: number) => r.troncons.some((t) => t.ecarte && n >= t.rang_debut && n <= (t.rang_fin ?? Infinity));
  const lignes: [number, number][][] = [];
  let courante: [number, number][] = [];
  for (const p of r.trace) {
    if (dansEcarte(p.numero)) {
      if (courante.length) lignes.push(courante);
      courante = [];
      continue;
    }
    if (p.ecarte) continue;
    courante.push([p.lng, p.lat]);
  }
  if (courante.length) lignes.push(courante);
  const itineraire = lignes.filter((l) => l.length >= 2);
  if (r.troncons.length === 0 && itineraire.length) lesAvis.push(avis('trace_sans_troncon'));
  const ecartes = r.trace.filter((p) => p.ecarte).length;
  if (ecartes) lesAvis.push(avis('points_trace_ecartes', { n: ecartes }));

  const modes = [...new Set(troncons.map((t) => t.mode_collecte).filter((m): m is ModeCollecte => !!m))];
  const mode_releve = modes.length === 0 ? null : modes.length === 1 ? modes[0] : 'mixte';

  // Les arrêts : dans l'ordre de la trace (rang posé), sinon de l'heure, sinon du rang de saisie.
  const candidats = r.points.filter((p) => {
    if (p.ecarte) {
      lesAvis.push(avis('point_ecarte', { numero: p.numero }));
      return false;
    }
    if (p.lat === null || p.lng === null) {
      lesAvis.push(avis('point_sans_position', { numero: p.numero }));
      return false;
    }
    return true;
  });
  candidats.sort(
    (a, b) =>
      (a.rang_trace ?? Infinity) - (b.rang_trace ?? Infinity) ||
      (a.horodatage ? Date.parse(a.horodatage) : Infinity) - (b.horodatage ? Date.parse(b.horodatage) : Infinity) ||
      a.numero - b.numero
  );
  const points_sans_type: number[] = [];
  let avecReponses = 0;
  const arrets = candidats.map((p, i) => {
    if (!p.type) {
      points_sans_type.push(p.numero);
      lesAvis.push(avis('point_sans_type', { numero: p.numero }));
    } else if (p.type_origine === 'reponse' && p.types_lus.length > 1) {
      lesAvis.push(avis('point_plusieurs_types', { numero: p.numero, types: p.types_lus.join(', '), retenu: p.type }));
    }
    // Rien de ce que l'agent a relevé sur le point ne se perd à l'intégration :
    // le contenant (cadrage § 2.2) et toutes ses réponses vont dans les attributs.
    const attributs: AttributsArret = {};
    const contenant = contenantLu(p.reponses);
    if (contenant) attributs.contenant = contenant;
    if (p.reponses.length) {
      avecReponses++;
      attributs.reponses_releve = Object.fromEntries(
        p.reponses.map((x) => [x.saisie_autre ? `${x.question}@autre` : x.question, x.valeur])
      );
    }
    return {
      voyage, ordre: i + 1, nom: null, type: p.type, lat: p.lat!, lng: p.lng!, precisionM: p.precision_m,
      heureObservee: heureTunis(p.horodatage), observation: null, attributs, point_releve_id: p.id,
    };
  });
  if (avecReponses) lesAvis.push(avis('reponses_recopiees', { n: avecReponses }));
  return { arrets, troncons, lignes: itineraire, mode_releve, points_sans_type, avis: lesAvis };
}
