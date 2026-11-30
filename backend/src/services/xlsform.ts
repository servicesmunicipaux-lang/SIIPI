// Lecture d'un XLSForm (jalon F, F1.2 et F1.3) : le contrôle du sous-ensemble
// arrêté au cadrage (docs/specs_metier/jalon_f/F0_CADRAGE.md, §§ 3 et 4) et la
// conversion en une définition JSON, seule forme que lit l'application de terrain.
// Le format de cette définition est un contrat, écrit dans
// docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md : toute évolution d'ici s'y
// reporte, et inversement.
//
// UNE FONCTION PURE : des octets en entrée, des refus, des avis et une définition
// en sortie. Rien n'est lu en base, rien n'est écrit : le contrôle s'appelle tel
// quel pour l'aperçu des erreurs (« contrôler sans enregistrer »), puis de nouveau
// à l'enregistrement — l'aperçu n'est jamais repris de l'écran.
//
// UN REFUS CITE LA FEUILLE ET LA LIGNE, avec le message du cadrage : ce qu'il faut
// faire, pas seulement ce qui ne va pas. Tous les refus sont rendus d'un coup,
// pour qu'une seule relecture du classeur suffise.
//
// LE FORMULAIRE DE LA FNCT EST ACCEPTÉ TEL QUEL (16/11/2026, formulaire_reference/
// collecte_donnees_primaires_fnct.xlsx) : c'est ce code qui s'adapte à lui, jamais
// l'inverse. Ce qui y désigne une personne est NEUTRALISÉ (gardé, marqué, jamais
// affiché, collecté ni envoyé), pas refusé — et tout autre formulaire reçoit la
// même lecture. Les lignes rouges de DECISIONS_2026-11-12 § 3 tiennent ainsi sans
// qu'un formulaire de référence ait à être réécrit.
//
// LE CLASSEUR EST LU PAR `xlsx.ts` (.xlsx) OU PAR `xls.ts` (.xls, Excel 97-2003 ;
// décision du 30/11/2026, partie 2), qui rendent la même structure de feuilles. Le
// format se reconnaît à la signature des octets (PK pour un .xlsx, D0 CF 11 E0 pour
// un .xls), jamais au nom du fichier.

import { ErreurXls, estCfb, lireFeuillesXls } from './xls.js';
import { ErreurXlsx, estXlsx, lireFeuillesXlsx } from './xlsx.js';

export const FORMAT_DEFINITION = 'siipi-formulaire/1';

export type Feuille = 'classeur' | 'survey' | 'choices' | 'settings';
export type Constat = { feuille: Feuille; ligne: number | null; colonne: string | null; message: string };
export type Libelle = { fr: string | null; ar: string | null };

export type TypeQuestion =
  | 'text' | 'integer' | 'decimal' | 'date' | 'datetime' | 'note' | 'calculate'
  | 'select_one' | 'select_multiple' | 'select_one_from_file'
  | 'image' | 'audio' | 'geopoint' | 'geotrace'
  | 'start' | 'end' | 'today'
  // Lus, gardés, jamais remplis : toujours neutralisés (voir `neutralise`).
  | 'start-geopoint' | 'username' | 'deviceid' | 'phonenumber' | 'audit';

/**
 * Un élément NEUTRALISÉ : gardé dans la définition, à sa place, mais jamais
 * affiché par l'application, jamais collecté, jamais envoyé. C'est la lecture du
 * formulaire de la FNCT (16/11/2026) : il porte des éléments qui désignent une
 * personne (métadonnées du téléphone, noms d'agents) ; le refuser obligerait à
 * réécrire un formulaire de référence, le garder tel quel servirait des noms au
 * téléphone. Le point ouvert reste nommé : s'il est tranché autrement, la marque
 * se lève sans que le fichier ait changé.
 */
export type Neutralisation = { motif_fr: string; motif_ar: string; point_ouvert: string };

export type Noeud = {
  type: TypeQuestion | 'groupe' | 'repetition';
  nom: string;
  ligne: number;
  role: 'troncon' | 'point' | 'trajet' | 'trajet_intervalle_s' | 'trajet_distance_m' | null;
  libelle: Libelle | null;
  indice: Libelle | null;
  requis: boolean;
  message_requis: Libelle | null;
  relevant: string | null;
  contrainte: string | null;
  message_contrainte: Libelle | null;
  calcul: string | null;
  filtre_choix: string | null;
  defaut: string | null;
  parametres: Record<string, string>;
  liste: string | null;
  liste_siipi: string | null;
  /** Le fichier nommé par le formulaire (select_one_from_file engins.csv), tel qu'écrit. */
  fichier: string | null;
  neutralise: Neutralisation | null;
  enfants?: Noeud[];
};

export type Choix = { nom: string; libelle: Libelle; colonnes: Record<string, string> };

/**
 * Un fichier externe du formulaire et la liste SIIPI qui le sert : chaque colonne
 * du fichier, telle que le formulaire l'emploie, et sa source dans SIIPI.
 */
export type FichierExterne = { fichier: string; liste_siipi: string; colonnes: Record<string, string>; questions: string[] };

export type Definition = {
  format: typeof FORMAT_DEFINITION;
  formulaire: { id: string; titre: Libelle; version: string | null; langue_defaut: 'fr' | 'ar'; langues: Array<'fr' | 'ar'> };
  questions: Noeud[];
  listes: Record<string, Choix[]>;
  listes_siipi: Array<{ nom: string; colonnes: string[]; questions: string[] }>;
  fichiers: FichierExterne[];
  trace: {
    question: string; intervalle_s: number; distance_m: number | null; intervalle_origine: 'formulaire' | 'defaut';
    reglage_kobo: string | null;
  } | null;
  troncon: string | null;
  point: string | null;
  /**
   * L'engin DÉCRIT par le formulaire (décision du 30/11/2026) : une question de
   * choix du type d'engin et une question du matricule, dans le même groupe. Sans
   * engin choisi dans une liste servie, une trace part avec l'engin ainsi décrit :
   * il est PROPOSÉ, jamais désigné d'office ; la commune le rattache (F6).
   * `null` si le formulaire ne le décrit pas. Voir `enginDecritDe`.
   */
  engin_decrit: EnginDecrit | null;
  neutralises: Array<{ nom: string; ligne: number; type: string } & Neutralisation>;
};

/** Les deux questions qui décrivent l'engin, et le groupe qui les porte (null : la racine). */
export type EnginDecrit = { type: string; matricule: string; groupe: string | null };

export type ResultatXlsForm = {
  valide: boolean;
  erreurs: Constat[];
  avis: Constat[];
  definition: Definition | null;
  resume: { questions: number; groupes: number; repetitions: number; listes: number; neutralises: number; langues: Array<'fr' | 'ar'> } | null;
  /**
   * Les éléments neutralisés, par nom, avec leur motif et leur point ouvert — rendus
   * même quand le formulaire est refusé : l'éditeur refuse une expression qui en lit un
   * (F8.1), et une erreur ailleurs dans le formulaire ne doit pas lui ôter ce savoir.
   */
  neutralisations: Record<string, Neutralisation>;
};

/**
 * Ce que la route ou le seed sait du fichier hors de son contenu. Ce ne sont que
 * des valeurs DE RECHANGE : un form_id ou un form_title écrit dans settings
 * l'emporte toujours.
 */
export type OptionsLecture = { nomFichier?: string; code?: string; titre?: { fr?: string | null; ar?: string | null } };

// ---------------------------------------------------------------------------
// Le sous-ensemble (cadrage § 3) et les conventions (cadrage § 4)
// ---------------------------------------------------------------------------
const TYPES_SIMPLES: ReadonlySet<string> = new Set([
  'text', 'integer', 'decimal', 'date', 'datetime', 'note', 'calculate', 'image', 'audio', 'geopoint', 'geotrace',
]);
const METADONNEES_LUES: ReadonlySet<string> = new Set(['start', 'end', 'today']);
const TYPES_SANS_LIBELLE: ReadonlySet<string> = new Set(['calculate', 'start', 'end', 'today']);

export const FONCTIONS_LUES = [
  'selected', 'if', 'concat', 'coalesce', 'sum', 'regex', 'position', 'once', 'now', 'pulldata', 'jr:choice-name', 'not', 'true', 'false',
] as const;
const FONCTIONS: ReadonlySet<string> = new Set(FONCTIONS_LUES);

/** Les listes que SIIPI sert pour la commune de l'agent, et leurs colonnes (cadrage § 4.2). */
export const LISTES_SIIPI: Readonly<Record<string, readonly string[]>> = {
  siipi_engins: ['name', 'label', 'immatriculation', 'type', 'type_formulaire', 'classe_collecte', 'capacite_m3'],
  siipi_circuits: ['name', 'label', 'code', 'mode_collecte', 'poste', 'voyages_par_jour', 'vehicule_id'],
  siipi_points: ['name', 'label', 'circuit_id', 'voyage', 'ordre', 'type', 'lat', 'lng'],
};
/** Réservée, jamais servie tant que le point ouvert 2 n'est pas tranché (cadrage § 1.5). */
const LISTE_NON_SERVIE = 'siipi_personnel';
const NOMS_LISTES_SIIPI = Object.keys(LISTES_SIIPI).join(', ');

/**
 * Les fichiers externes qu'un formulaire peut nommer (select_one_from_file x.csv,
 * pulldata('x', …)), et la liste SIIPI qui les sert, colonne par colonne. Les
 * listes siipi_ se servent telles quelles ; `engins` est le fichier du formulaire
 * de la FNCT (Kobo), servi depuis siipi_engins avec SES noms de colonnes.
 * Une source « commune:… » est une valeur de la commune de l'agent, la même sur
 * chaque ligne (id_commune : le code municipal, celui des choix `commune` du
 * formulaire de la FNCT). Un fichier absent de cette table est refusé, nommé.
 */
const identite = (liste: string) => Object.fromEntries(LISTES_SIIPI[liste].map((c) => [c, c]));
export const CORRESPONDANCES_FICHIERS: Readonly<Record<string, { liste: string; colonnes: Record<string, string> }>> = {
  siipi_engins: { liste: 'siipi_engins', colonnes: identite('siipi_engins') },
  siipi_circuits: { liste: 'siipi_circuits', colonnes: identite('siipi_circuits') },
  siipi_points: { liste: 'siipi_points', colonnes: identite('siipi_points') },
  engins: {
    liste: 'siipi_engins',
    colonnes: { name: 'name', label: 'label', matricule: 'immatriculation', id_commune: 'commune:code_municipalite', type_engin: 'type_formulaire' },
  },
};
const NOMS_FICHIERS = Object.keys(CORRESPONDANCES_FICHIERS).map((f) => `${f}.csv`).join(', ');

// Les points ouverts de DECISIONS_2026-11-12.md § 3 qu'une neutralisation laisse ouverts.
const PO1 = 'DECISIONS_2026-11-12.md § 3, point ouvert 1 (la trace et la personne)';
const PO2 = 'DECISIONS_2026-11-12.md § 3, point ouvert 2 (les noms d’agents)';
const PO12 = 'DECISIONS_2026-11-12.md § 3, points ouverts 1 et 2';

/** Les fichiers qui portent des noms d'agents : jamais servis, la question qui les nomme est neutralisée. */
const FICHIERS_PERSONNES: ReadonlySet<string> = new Set(['personnel', LISTE_NON_SERVIE]);

const NOMS_AGENTS: Neutralisation = {
  motif_fr: 'Il désigne des agents par leur nom : aucun nom d’agent n’est saisi, servi au téléphone ni envoyé tant que la FNCT n’a pas tranché.',
  motif_ar: 'يحدّد الأعوان بأسمائهم: لا يُدخَل أيّ اسم عون ولا يُرسَل إلى الهاتف ولا منه في انتظار قرار الجامعة.',
  point_ouvert: PO2,
};
const METADONNEES_NEUTRALISEES: Readonly<Record<string, Neutralisation>> = {
  'start-geopoint': {
    motif_fr: 'La position est prise par le trajet et par chaque point, jamais au démarrage, au nom de l’agent.',
    motif_ar: 'يُؤخذ الموقع من المسار ومن كل نقطة، لا عند فتح الاستمارة باسم العون.',
    point_ouvert: PO1,
  },
  username: {
    motif_fr: 'Il désignerait la personne qui saisit.',
    motif_ar: 'يحدّد هوية الشخص الذي يُدخل البيانات.',
    point_ouvert: PO12,
  },
  deviceid: {
    motif_fr: 'Il désignerait le téléphone, donc la personne qui le porte.',
    motif_ar: 'يحدّد الهاتف، أي الشخص الذي يحمله.',
    point_ouvert: PO12,
  },
  phonenumber: {
    motif_fr: 'Il désignerait le téléphone et son titulaire.',
    motif_ar: 'يحدّد الهاتف وصاحبه.',
    point_ouvert: PO12,
  },
  audit: {
    motif_fr: 'Il enregistrerait la position de l’agent à chaque question.',
    motif_ar: 'يسجّل موقع العون عند كل سؤال.',
    point_ouvert: PO1,
  },
};

/** Sans accents, en minuscules : « Prénom » et « prenom » se lisent pareil. */
const normaliser = (t: string) => t.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
/** Un groupe du personnel : son nom ou son libellé dit « personnel ». */
const estGroupePersonnel = (nom: string, libelleFr: string | null) =>
  /(^|[^a-z])personnel([^a-z]|$)/.test(normaliser(nom)) || /(^|[^a-z])personnel([^a-z]|$)/.test(normaliser(libelleFr ?? ''));
/** Une question qui fait saisir le nom d'une personne. */
const estNomDePersonne = (nom: string, libelleFr: string | null) => {
  const l = normaliser(libelleFr ?? '');
  return /(^|_)nom_?et_?pr/.test(normaliser(nom))
    || /\bnoms?\b[^.?]{0,20}\bprenoms?\b/.test(l)
    || /\bnom (du|de l'|de l’|de la|des) (chauffeur|conducteur|agent|personnel|ouvrier|employe)/.test(l);
};

// ---------------------------------------------------------------------------
// L'engin décrit (décision du 30/11/2026, DEFINITION_FORMULAIRE.md § 5.1)
// ---------------------------------------------------------------------------
// Le repérage se fait par les NOMS des questions, ramenés sans accents, sans
// casse ni séparateurs : ce sont les noms que Kobo écrit d'après le libellé
// (Type_d_engin, chiffres_matricule) et que l'éditeur de SIIPI propose. Un
// libellé ne suffit pas : « Type » ou « Matricule » seuls nommeraient aussi bien
// un type de point ou le matricule d'un agent. Aucune colonne XLSForm ne dit
// « cette question décrit l'engin », et une colonne de plus serait refusée par
// Kobo à la réouverture du fichier.
const NOMS_TYPE_ENGIN: ReadonlySet<string> = new Set(['typedengin', 'typeengin', 'typedengins', 'typeengins', 'typedelengin']);
const NOMS_MATRICULE: ReadonlySet<string> = new Set([
  'matricule', 'chiffresmatricule', 'chiffresdumatricule', 'matriculeengin', 'matriculedelengin',
  'immatriculation', 'chiffresimmatriculation', 'chiffresdelimmatriculation',
]);
const nomRamene = (nom: string) => normaliser(nom).replace(/[^a-z0-9]/g, '');

/**
 * Le premier groupe (ou la racine), hors de toute répétition et hors du tronçon,
 * qui porte DIRECTEMENT, non neutralisées, une question `select_one` (une liste de
 * la feuille choices, jamais un fichier servi) nommée comme un type d'engin et une
 * question `text` ou `integer` nommée comme un matricule. Dans une répétition,
 * l'engin changerait d'une instance à l'autre ; une trace n'a qu'un engin.
 *
 * Fonction pure, exportée : l'API l'applique aussi aux définitions publiées avant
 * le 30/11/2026, qui ne portent pas le champ (le repérage ne lit que les nœuds).
 */
export function enginDecritDe(questions: Noeud[], troncon: string | null = null): EnginDecrit | null {
  const chercher = (liste: Noeud[], groupe: string | null): EnginDecrit | null => {
    const type = liste.find((q) => !q.neutralise && q.type === 'select_one' && NOMS_TYPE_ENGIN.has(nomRamene(q.nom)));
    const matricule = liste.find((q) => !q.neutralise && (q.type === 'text' || q.type === 'integer') && NOMS_MATRICULE.has(nomRamene(q.nom)));
    if (type && matricule) return { type: type.nom, matricule: matricule.nom, groupe };
    for (const q of liste) {
      if (q.type !== 'groupe' || q.neutralise || q.role === 'troncon' || (troncon !== null && q.nom === troncon)) continue;
      const trouve = chercher(q.enfants ?? [], q.nom);
      if (trouve) return trouve;
    }
    return null;
  };
  return chercher(questions, null);
}

/** « test_v3.xlsx » → « test_v3 » ; un identifiant XLSForm tiré d'un nom de fichier. */
function identifiantDeFichier(nomFichier: string): string | null {
  const base = (nomFichier.split(/[\\/]/).pop() ?? '').replace(/\.[A-Za-z0-9]{1,5}$/, '');
  let id = normaliser(base).replace(/[^a-z0-9_.-]+/g, '_').replace(/^_+|_+$/g, '');
  if (!id) return null;
  if (!/^[a-z_]/.test(id)) id = `f_${id}`;
  return id.slice(0, 100);
}

const COLONNES_SURVEY: ReadonlySet<string> = new Set([
  'type', 'name', 'label', 'hint', 'required', 'required_message', 'relevant', 'constraint', 'constraint_message',
  'calculation', 'choice_filter', 'default', 'parameters',
]);
const COLONNES_TRADUITES: ReadonlySet<string> = new Set(['label', 'hint', 'required_message', 'constraint_message']);
const COLONNES_EXPRESSION = ['relevant', 'constraint', 'calculation', 'choice_filter'] as const;
const REGLAGES_INTERDITS: ReadonlySet<string> = new Set(['public_key', 'submission_url', 'auto_send', 'auto_delete']);
const REGLAGES_LUS: ReadonlySet<string> = new Set(['form_title', 'form_id', 'version', 'default_language']);

const NOM_VALIDE = /^[A-Za-z_][A-Za-z0-9_.-]*$/;
const MAX_LIGNES_SURVEY = 2000;
const MAX_CHOIX = 10_000;

// ---------------------------------------------------------------------------
// Petits outils
// ---------------------------------------------------------------------------
type Colonne = { indice: number; base: string; langue: 'fr' | 'ar' | null; autreLangue: string | null; entete: string };

/** « label::Français (fr) » → label, fr ; « label » → label, sans langue ; « label::English (en) » → autre langue. */
function lireEntete(entete: string, indice: number): Colonne {
  const brut = entete.trim();
  const [base, ...reste] = brut.split('::');
  const suffixe = reste.join('::').trim();
  const baseNorm = base.trim().toLowerCase().replace(/\s+/g, '_');
  if (!suffixe) return { indice, base: baseNorm, langue: null, autreLangue: null, entete: brut };
  const code = /\(([A-Za-z-]{2,8})\)\s*$/.exec(suffixe)?.[1]?.toLowerCase();
  const nom = suffixe.toLowerCase();
  const langue: 'fr' | 'ar' | null =
    code === 'fr' || /^fran[cç]ais|^french/.test(nom) ? 'fr' : code === 'ar' || /^arab|^العربية/.test(nom) ? 'ar' : null;
  return { indice, base: baseNorm, langue, autreLangue: langue ? null : suffixe, entete: brut };
}

function vrai(valeur: string): boolean | null {
  const v = valeur.trim().toLowerCase();
  if (['yes', 'true', 'true()', 'oui', '1'].includes(v)) return true;
  if (['', 'no', 'false', 'false()', 'non', '0'].includes(v)) return false;
  return null;
}

function libelleOuNull(l: Libelle): Libelle | null {
  return l.fr || l.ar ? l : null;
}

/** « max-pixels=2048 randomize=false » → { 'max-pixels': '2048', randomize: 'false' } ; null si illisible. */
function lireParametres(texte: string): Record<string, string> | null {
  const sortie: Record<string, string> = {};
  for (const morceau of texte.split(/[\s;,]+/).filter(Boolean)) {
    const i = morceau.indexOf('=');
    if (i <= 0) return null;
    sortie[morceau.slice(0, i).trim()] = morceau.slice(i + 1).trim();
  }
  return sortie;
}

// ---------------------------------------------------------------------------
// Les expressions : lues, jamais évaluées. Elles restent du texte XPath dans la
// définition ; on n'y vérifie que ce que le cadrage arrête — les fonctions, les
// renvois ${nom}, pulldata — pour que l'application n'ait jamais à refuser un
// formulaire que SIIPI a accepté.
// ---------------------------------------------------------------------------
type Jeton =
  | { t: 'chaine'; v: string }
  | { t: 'renvoi'; v: string }
  | { t: 'nombre'; v: string }
  | { t: 'nom'; v: string }
  | { t: 'op'; v: string };

function decouper(texte: string): { jetons: Jeton[]; probleme: string | null } {
  const jetons: Jeton[] = [];
  let i = 0;
  while (i < texte.length) {
    const c = texte[i];
    if (/\s/.test(c)) { i++; continue; }
    if (c === "'" || c === '"') {
      const fin = texte.indexOf(c, i + 1);
      if (fin < 0) return { jetons, probleme: 'une chaîne n’est pas fermée (apostrophe ou guillemet manquant)' };
      jetons.push({ t: 'chaine', v: texte.slice(i + 1, fin) });
      i = fin + 1;
      continue;
    }
    if (c === '$' && texte[i + 1] === '{') {
      const fin = texte.indexOf('}', i);
      if (fin < 0) return { jetons, probleme: 'un renvoi ${…} n’est pas fermé' };
      jetons.push({ t: 'renvoi', v: texte.slice(i + 2, fin).trim() });
      i = fin + 1;
      continue;
    }
    const nombre = /^\d+(\.\d+)?/.exec(texte.slice(i));
    if (nombre) { jetons.push({ t: 'nombre', v: nombre[0] }); i += nombre[0].length; continue; }
    const nom = /^[A-Za-z_][A-Za-z0-9_]*(?:[:-][A-Za-z_][A-Za-z0-9_]*)*/.exec(texte.slice(i));
    if (nom) { jetons.push({ t: 'nom', v: nom[0] }); i += nom[0].length; continue; }
    const op = /^(\.\.|\.|!=|<=|>=|=|<|>|\+|-|\*|\(|\)|,)/.exec(texte.slice(i));
    if (op) { jetons.push({ t: 'op', v: op[0] }); i += op[0].length; continue; }
    return { jetons, probleme: `le caractère « ${c} » n’est pas lu (désignez une question par \${nom}, sans chemin)` };
  }
  return { jetons, probleme: null };
}

/**
 * La grammaire d'une expression découpée : celle de l'analyseur du téléphone
 * (mobile/lib/moteur/expression/analyseur.dart), règle pour règle. Précédences de
 * XPath 1.0, de la plus faible à la plus forte : or, and, = !=, < <= > >=, + -,
 * * div mod, moins unaire ; and, or, div, mod ne sont des opérateurs qu'en position
 * d'opérateur. Rend le problème en mots, ou null.
 *
 * Sans elle, le contrôle ne comptait que les jetons et les parenthèses : « ${a} + »,
 * « ${a} ${b} » ou « if(,1,2) » passaient, et c'est le téléphone qui les refusait,
 * au milieu d'une collecte. Un formulaire que SIIPI accepte, l'application le lit.
 */
function problemeDeGrammaire(jetons: Jeton[]): string | null {
  class Faute extends Error {}
  let i = 0;
  const estOp = (v: string) => jetons[i]?.t === 'op' && jetons[i].v === v;
  const estNomOperateur = (v: string) => jetons[i]?.t === 'nom' && jetons[i].v === v;
  const montrer = (j: Jeton) => (j.t === 'chaine' ? `'${j.v}'` : j.t === 'renvoi' ? `\${${j.v}}` : j.v);
  const inattendu = (): never => {
    const j = jetons[i];
    if (!j) throw new Faute('l’expression s’arrête là où une valeur est attendue (après un opérateur, une virgule ou une parenthèse ouvrante)');
    throw new Faute(`« ${montrer(j)} » est inattendu à cet endroit (une valeur, un opérateur ou une virgule manque avant lui)`);
  };
  const attendre = (v: string) => {
    if (!estOp(v)) {
      if (!jetons[i]) throw new Faute(`« ${v} » est attendu à la fin de l’expression`);
      throw new Faute(`« ${v} » est attendu, « ${montrer(jetons[i])} » est trouvé`);
    }
    i++;
  };
  const primaire = (): void => {
    const j = jetons[i];
    if (!j) return inattendu();
    if (j.t === 'nombre' || j.t === 'chaine' || j.t === 'renvoi') { i++; return; }
    if (j.t === 'op' && (j.v === '.' || j.v === '..')) { i++; return; }
    if (j.t === 'op' && j.v === '(') { i++; ou(); attendre(')'); return; }
    if (j.t === 'nom') {
      i++;
      if (estOp('(')) {
        i++;
        if (!estOp(')')) {
          ou();
          while (estOp(',')) { i++; ou(); }
        }
        attendre(')');
      }
      return;
    }
    inattendu();
  };
  const unaire = (): void => {
    if (estOp('-')) { i++; unaire(); return; }
    primaire();
  };
  const niveau = (suivant: () => void, ops: string[], noms: string[] = []) => (): void => {
    suivant();
    while (ops.some(estOp) || noms.some(estNomOperateur)) { i++; suivant(); }
  };
  const multiplication = niveau(unaire, ['*'], ['div', 'mod']);
  const addition = niveau(multiplication, ['+', '-']);
  const relation = niveau(addition, ['<', '<=', '>', '>=']);
  const egalite = niveau(relation, ['=', '!=']);
  const et = niveau(egalite, [], ['and']);
  function ou(): void { niveau(et, [], ['or'])(); }
  try {
    if (jetons.length === 0) return 'l’expression est vide';
    ou();
    if (i < jetons.length) inattendu();
    return null;
  } catch (e) {
    if (e instanceof Faute) return e.message;
    throw e;
  }
}

/** Les ${nom} d'un texte, y compris dans une chaîne ou un libellé : pyxform les remplace partout. */
function renvoisDe(texte: string): string[] {
  return [...texte.matchAll(/\$\{([^}]*)\}/g)].map((m) => m[1].trim());
}

type Expression = { ligne: number; colonne: string; texte: string; avecColonnesDeListe: boolean; noeud: Noeud };

// ---------------------------------------------------------------------------
// La lecture
// ---------------------------------------------------------------------------
export function lireXlsForm(octets: Buffer, options: OptionsLecture = {}): ResultatXlsForm {
  const erreurs: Constat[] = [];
  const avis: Constat[] = [];
  const refuser = (feuille: Feuille, ligne: number | null, message: string, colonne: string | null = null) =>
    erreurs.push({ feuille, ligne, colonne, message });
  const signaler = (feuille: Feuille, ligne: number | null, message: string, colonne: string | null = null) =>
    avis.push({ feuille, ligne, colonne, message });
  // Les nœuds lus jusqu'ici : un refus rend aussi ce qui était déjà neutralisé.
  let noeudsLus: Noeud[] = [];
  const neutralisationsDe = () => Object.fromEntries(noeudsLus.filter((q) => q.neutralise).map((q) => [q.nom, q.neutralise!]));
  const echec = (): ResultatXlsForm => ({ valide: false, erreurs, avis, definition: null, resume: null, neutralisations: neutralisationsDe() });

  const enXls = estCfb(octets);
  if (!enXls && !estXlsx(octets)) {
    refuser('classeur', null, 'Ce fichier n’est pas un classeur Excel (.xlsx ou .xls). Un formulaire se téléverse au format XLSForm, tel que Kobo l’exporte (.xlsx), ou enregistré par le tableur en Excel 97-2003 (.xls).');
    return echec();
  }
  let feuilles;
  try {
    feuilles = enXls ? lireFeuillesXls(octets, ['survey', 'choices', 'settings']) : lireFeuillesXlsx(octets);
  } catch (err) {
    refuser('classeur', null, err instanceof ErreurXlsx || err instanceof ErreurXls ? err.message : 'Classeur illisible.');
    return echec();
  }
  const feuille = (nom: string) => feuilles.find((f) => f.nom.trim().toLowerCase() === nom);
  const survey = feuille('survey');
  const choices = feuille('choices');
  const settings = feuille('settings');
  if (!survey) {
    refuser('classeur', null, 'Le classeur n’a pas de feuille survey. Un XLSForm porte ses questions sur une feuille nommée survey.');
    return echec();
  }
  for (const f of feuilles) {
    if (!['survey', 'choices', 'settings'].includes(f.nom.trim().toLowerCase()) && f.rangees.length > 0) {
      signaler('classeur', null, `La feuille « ${f.nom} » n’est pas lue : seules survey, choices et settings le sont.`);
    }
  }

  // --- Réglages --------------------------------------------------------------
  let formId = '';
  let titre: Libelle = { fr: null, ar: null };
  let versionXls: string | null = null;
  let langueDefaut: 'fr' | 'ar' = 'fr';
  let ligneReglages: number | null = null;
  if (settings && settings.rangees.length >= 2) {
    ligneReglages = settings.rangees[1].ligne;
    const entetes = settings.rangees[0].cellules.map((e, i) => lireEntete(e, i));
    const valeurs = settings.rangees[1];
    // Une colonne répétée : la dernière l'emporterait en silence, et le form_id lu
    // ne serait peut-être pas celui que l'auteur croit avoir écrit.
    const vues = new Set<string>();
    for (const c of entetes) {
      if (!c.base) continue;
      const cle = `${c.base}::${c.langue ?? c.autreLangue ?? ''}`;
      if (vues.has(cle)) refuser('settings', null, `Feuille settings : la colonne ${c.entete} figure deux fois. Gardez-en une.`, c.base);
      vues.add(cle);
    }
    for (const c of entetes) {
      const v = (valeurs.cellules[c.indice] ?? '').trim();
      if (!c.base) continue;
      if (REGLAGES_INTERDITS.has(c.base)) {
        if (v) refuser('settings', valeurs.ligne, `Feuille settings : ${c.base} enverrait les données ailleurs que dans SIIPI. Retirez-le.`, c.base);
        continue;
      }
      if (c.base === 'form_title') {
        if (c.langue === 'ar') titre.ar = v || null;
        else titre.fr = v || titre.fr;
      } else if (c.base === 'form_id') formId = v;
      else if (c.base === 'version') versionXls = v || null;
      else if (c.base === 'default_language') {
        const l = lireEntete(`x::${v}`, 0).langue;
        if (v && !l) signaler('settings', valeurs.ligne, `Feuille settings : la langue par défaut « ${v} » n’est pas lue ; le français est pris.`, c.base);
        langueDefaut = l ?? 'fr';
      } else if (c.base === 'style') {
        if (v) signaler('settings', valeurs.ligne, 'Le style est propre à Kobo : l’application ne l’applique pas.', c.base);
      } else if (!REGLAGES_LUS.has(c.base) && v) {
        signaler('settings', valeurs.ligne, `Feuille settings : ${c.base} n’est pas lu ; il est ignoré.`, c.base);
      }
    }
    if (formId && (!NOM_VALIDE.test(formId) || formId.length > 100)) {
      refuser('settings', valeurs.ligne, `Feuille settings : form_id « ${formId} » n’est pas un identifiant (lettres, chiffres, _ . -, 100 caractères au plus, sans espace).`, 'form_id');
    }
    if (versionXls && versionXls.length > 50) refuser('settings', valeurs.ligne, 'Feuille settings : version compte 50 caractères au plus.', 'version');
  }
  // Sans form_id ni form_title, le formulaire reste un XLSForm valide : Kobo les tire
  // du nom du formulaire, et le formulaire de la FNCT n'en porte pas. SIIPI prend le
  // code donné au téléversement, sinon le nom du fichier ; le titre donné, sinon ce
  // nom. Les deux sont dits, pour qu'on sache d'où ils viennent.
  if (!formId) {
    const tire = options.code && NOM_VALIDE.test(options.code) ? options.code : identifiantDeFichier(options.nomFichier ?? '');
    if (!tire) {
      refuser('settings', ligneReglages, 'Feuille settings : ajoutez form_id, ou donnez un code au téléversement : le nom du fichier ne donne aucun identifiant.', 'form_id');
    } else {
      formId = tire;
      signaler('settings', ligneReglages,
        `Feuille settings : pas de form_id ; l’identifiant « ${formId} » est tiré ${options.code ? 'du code donné au téléversement' : 'du nom du fichier'}. Ajoutez form_id pour le fixer.`, 'form_id');
    }
  }
  if (!titre.fr) {
    const tire = options.titre?.fr?.trim() || (options.nomFichier ? (options.nomFichier.split(/[\\/]/).pop() ?? '').replace(/\.[A-Za-z0-9]{1,5}$/, '').replace(/[_]+/g, ' ').trim() : '') || formId;
    if (tire) {
      titre = { fr: tire, ar: titre.ar ?? (options.titre?.ar?.trim() || null) };
      signaler('settings', ligneReglages,
        `Feuille settings : pas de form_title ; le titre « ${tire} » est tiré ${options.titre?.fr ? 'du titre donné au téléversement' : 'du nom du fichier'}. Ajoutez form_title pour le fixer.`, 'form_title');
    }
  } else if (!titre.ar && options.titre?.ar?.trim()) {
    titre = { ...titre, ar: options.titre.ar.trim() };
  }

  // --- Choix -----------------------------------------------------------------
  const listes: Record<string, Choix[]> = {};
  const lignesListes = new Map<string, number>();
  const languesVues = new Set<'fr' | 'ar'>();
  let labelSansLangue = false;
  if (choices && choices.rangees.length > 0) {
    const entetes = choices.rangees[0].cellules.map((e, i) => lireEntete(e, i));
    const iListe = entetes.find((c) => c.base === 'list_name' || c.base === 'list name');
    const iNom = entetes.find((c) => c.base === 'name');
    if (!iListe || !iNom) {
      refuser('choices', choices.rangees[0].ligne, 'Feuille choices : les colonnes list_name et name sont exigées.');
    } else {
      if (choices.rangees.length - 1 > MAX_CHOIX) refuser('choices', null, `Feuille choices : ${MAX_CHOIX} choix au plus.`);
      for (const r of choices.rangees.slice(1, MAX_CHOIX + 1)) {
        const cel = (c: Colonne) => (r.cellules[c.indice] ?? '').trim();
        const liste = cel(iListe);
        const nom = cel(iNom);
        if (!liste && !nom) continue;
        if (!liste || !nom) { refuser('choices', r.ligne, `Ligne ${r.ligne} : list_name et name sont exigés pour chaque choix.`); continue; }
        if (/^siipi_/.test(liste)) {
          refuser('choices', r.ligne, `Ligne ${r.ligne} : les choix de la liste ${liste} sont fournis par SIIPI. Retirez ces lignes de la feuille choices.`);
          continue;
        }
        if (/\s/.test(nom)) refuser('choices', r.ligne, `Ligne ${r.ligne} : le choix « ${nom} » contient une espace. Un nom de choix s’écrit sans espace (porte_a_porte).`, 'name');
        const libelle: Libelle = { fr: null, ar: null };
        const colonnes: Record<string, string> = {};
        for (const c of entetes) {
          if (c === iListe || c === iNom) continue;
          const v = cel(c);
          if (c.base === 'label') {
            if (c.langue === 'ar') { libelle.ar = v || null; languesVues.add('ar'); }
            else if (c.langue === 'fr') { libelle.fr = v || null; languesVues.add('fr'); }
            else if (!c.autreLangue) { libelle.fr = libelle.fr ?? (v || null); labelSansLangue = true; }
          } else if (c.base.startsWith('media') || c.base === 'image' || c.base === 'audio' || c.base === 'video') {
            if (v) refuser('choices', r.ligne, `Ligne ${r.ligne} : la colonne ${c.entete} n’est pas lue par l’application. Videz-la pour cette ligne.`, c.entete);
          } else if (c.base && v) colonnes[c.base] = v;
        }
        if (!libelle.fr) refuser('choices', r.ligne, `Ligne ${r.ligne} : le choix ${nom} n’a pas de libellé français. Remplissez label.`, 'label');
        const deja = (listes[liste] ??= []);
        if (deja.some((x) => x.nom === nom)) refuser('choices', r.ligne, `Ligne ${r.ligne} : le choix ${nom} figure deux fois dans la liste ${liste}.`, 'name');
        else deja.push({ nom, libelle, colonnes });
        if (!lignesListes.has(liste)) lignesListes.set(liste, r.ligne);
      }
    }
  }

  // --- Questions -------------------------------------------------------------
  const entetes = (survey.rangees[0]?.cellules ?? []).map((e, i) => lireEntete(e, i));
  const colType = entetes.find((c) => c.base === 'type');
  const colNom = entetes.find((c) => c.base === 'name');
  if (!colType || !colNom) {
    refuser('survey', survey.rangees[0]?.ligne ?? 1, 'Feuille survey : les colonnes type et name sont exigées.');
    return echec();
  }
  if (survey.rangees.length - 1 > MAX_LIGNES_SURVEY) {
    refuser('survey', null, `Feuille survey : ${MAX_LIGNES_SURVEY} lignes au plus.`);
    return echec();
  }
  const colonnesLangueAutre = new Set<string>();
  for (const c of entetes) {
    if (c.base === 'label' && c.langue) languesVues.add(c.langue);
    if (c.base === 'label' && !c.langue && !c.autreLangue) labelSansLangue = true;
    if (c.autreLangue && COLONNES_TRADUITES.has(c.base)) colonnesLangueAutre.add(c.entete);
  }
  for (const e of colonnesLangueAutre) signaler('survey', null, `La colonne ${e} n’est pas lue : seuls le français et l’arabe le sont.`, e);

  const racine: Noeud[] = [];
  type Ouvert = { noeud: Noeud; nature: 'groupe' | 'repetition' };
  const pile: Ouvert[] = [];
  const noms = new Map<string, number>();
  const expressions: Expression[] = [];
  const libellesARenvois: Array<{ ligne: number; colonne: string; texte: string; noeud: Noeud }> = [];
  const listesEmployees = new Map<string, number>();
  const tousLesNoeuds: Noeud[] = [];
  noeudsLus = tousLesNoeuds;
  const reserves = { troncon: null as Noeud | null, point: null as Noeud | null, trajet: null as Noeud | null };
  const reglagesTrace: { intervalle: Noeud | null; distance: Noeud | null } = { intervalle: null, distance: null };
  let reglageKobo: { ligne: number; texte: string } | null = null;

  const enfantsCourants = () => (pile.length ? pile[pile.length - 1].noeud.enfants! : racine);
  const dansRepetition = () => pile.some((o) => o.nature === 'repetition');

  for (const r of survey.rangees.slice(1)) {
    const n = r.ligne;
    const lire = (c: Colonne | undefined) => (c ? (r.cellules[c.indice] ?? '').trim() : '');
    const typeBrut = lire(colType).replace(/\s+/g, ' ');
    const nom = lire(colNom);
    if (!typeBrut) {
      if (nom) refuser('survey', n, `Ligne ${n} : la colonne type est vide. Donnez un type à la question ${nom}, ou retirez la ligne.`, 'type');
      continue;
    }
    const [motType, ...arguments_] = typeBrut.split(' ');
    let type = motType.toLowerCase();
    let argument = arguments_.join(' ').trim();
    // « begin group », « end repeat » : l'écriture avec une espace est admise par XLSForm.
    if ((type === 'begin' || type === 'end') && /^(group|repeat)\b/i.test(argument)) {
      type = `${type}_${argument.split(' ')[0].toLowerCase()}`;
      argument = argument.split(' ').slice(1).join(' ');
    }
    if (type === 'select' && /^(one|multiple)\b/i.test(argument)) {
      type = `select_${argument.split(' ')[0].toLowerCase()}`;
      argument = argument.split(' ').slice(1).join(' ');
    }

    // Les colonnes hors du sous-ensemble, remplies sur cette ligne.
    for (const c of entetes) {
      const v = (r.cellules[c.indice] ?? '').trim();
      if (!v || c.base === 'type' || c.base === 'name') continue;
      if (c.base === 'file') {
        refuser('survey', n, `Ligne ${n} : la colonne file n’est pas lue. Videz-la.`, c.entete);
      } else if (!COLONNES_SURVEY.has(c.base)) {
        refuser('survey', n, `Ligne ${n} : la colonne ${c.entete} n’est pas lue par l’application. Videz-la pour cette ligne.`, c.entete);
      }
    }

    // --- Fermetures de groupe
    if (type === 'end_group' || type === 'end_repeat') {
      const attendue = type === 'end_group' ? 'groupe' : 'repetition';
      const ouvert = pile.pop();
      if (!ouvert) {
        refuser('survey', n, `Ligne ${n} : aucun groupe n’est ouvert à cet endroit : la ligne ${type} ferme un groupe déjà fermé. Retirez-la.`, 'type');
      } else if (ouvert.nature !== attendue) {
        refuser('survey', ouvert.noeud.ligne,
          `Ligne ${ouvert.noeud.ligne} : le groupe ${ouvert.noeud.nom} n’est pas fermé. Ajoutez la ligne ${ouvert.nature === 'groupe' ? 'end_group' : 'end_repeat'} qui lui correspond (la ligne ${n} porte ${type}).`, 'type');
      }
      continue;
    }

    // --- Ce qui est refusé, avec le message du cadrage
    if (type === 'video') {
      refuser('survey', n, `Ligne ${n} : le type video n’est pas lu. Retirez la question : l’agent prend une vidéo à tout moment par le bouton des médias.`, 'type');
      continue;
    }
    // Les métadonnées qui désignent une personne, son téléphone ou sa position
    // (start-geopoint, username, deviceid, phonenumber, audit) sont NEUTRALISÉES,
    // pas refusées : le formulaire de la FNCT les porte (survey:4-9). Elles restent
    // dans la définition, marquées ; l'application ne les remplit jamais.
    const metaNeutralisee = Object.hasOwn(METADONNEES_NEUTRALISEES, type) ? METADONNEES_NEUTRALISEES[type] : null;
    if ((type === 'select_one' || type === 'select_multiple') && /\bor_other\b/.test(argument)) {
      refuser('survey', n, `Ligne ${n} : or_other n’est pas lu. Ajoutez le choix autre à la liste, puis une question text affichée quand ce choix est pris.`, 'type');
      continue;
    }
    const estGroupe = type === 'begin_group' || type === 'begin_repeat';
    const estSelect = type === 'select_one' || type === 'select_multiple' || type === 'select_one_from_file';
    if (!metaNeutralisee && !estGroupe && !estSelect && !TYPES_SIMPLES.has(type) && !METADONNEES_LUES.has(type)) {
      refuser('survey', n, `Ligne ${n} : le type ${motType} n’est pas lu par l’application. Remplacez-le par un type de la liste des types supportés, ou retirez la question.`, 'type');
      continue;
    }

    // --- Le nom
    // Un groupe refusé pour son nom s'ouvre quand même, hors de l'arbre : sans cela,
    // son end_group fermerait le groupe parent, et les lignes suivantes recevraient
    // des erreurs fausses (« ferme un groupe déjà fermé »).
    const ouvrirGroupeRefuse = () => {
      if (!estGroupe) return;
      const fantome: Noeud = {
        type: type === 'begin_group' ? 'groupe' : 'repetition', nom: nom || `(ligne ${n})`, ligne: n, role: null,
        libelle: null, indice: null, requis: false, message_requis: null, relevant: null, contrainte: null, message_contrainte: null,
        calcul: null, filtre_choix: null, defaut: null, parametres: {}, liste: null, liste_siipi: null, fichier: null, neutralise: null, enfants: [],
      };
      pile.push({ noeud: fantome, nature: type === 'begin_group' ? 'groupe' : 'repetition' });
    };
    if (!nom) {
      refuser('survey', n, `Ligne ${n} : la question n’a pas de nom. Remplissez la colonne name.`, 'name');
      ouvrirGroupeRefuse();
      continue;
    }
    if (!NOM_VALIDE.test(nom)) {
      refuser('survey', n, `Ligne ${n} : le nom « ${nom} » n’est pas lu. Un nom commence par une lettre et ne porte que des lettres, des chiffres, _ . ou -, sans espace ni accent.`, 'name');
      ouvrirGroupeRefuse();
      continue;
    }
    if (noms.has(nom)) {
      refuser('survey', n, `Ligne ${n} : le nom ${nom} est déjà employé ligne ${noms.get(nom)}. Chaque question porte un nom unique.`, 'name');
      ouvrirGroupeRefuse();
      continue;
    }
    noms.set(nom, n);

    // --- Les colonnes de la ligne
    const traduit = (base: string): Libelle => {
      const l: Libelle = { fr: null, ar: null };
      for (const c of entetes) {
        if (c.base !== base || c.autreLangue) continue;
        const v = (r.cellules[c.indice] ?? '').trim();
        if (!v) continue;
        if (c.langue === 'ar') l.ar = v;
        else if (c.langue === 'fr') l.fr = v;
        else l.fr = l.fr ?? v;
      }
      return l;
    };
    const colonne = (base: string) => lire(entetes.find((c) => c.base === base));
    const libelle = traduit('label');
    const indice = traduit('hint');
    const messageRequis = traduit('required_message');
    const messageContrainte = traduit('constraint_message');
    const requisBrut = colonne('required');
    const requis = vrai(requisBrut);
    if (requis === null) refuser('survey', n, `Ligne ${n} : la colonne required attend yes ou no (« ${requisBrut} » n’est pas lu).`, 'required');
    const parametresBruts = colonne('parameters');
    const parametres = parametresBruts ? lireParametres(parametresBruts) : {};
    if (parametres === null) refuser('survey', n, `Ligne ${n} : la colonne parameters s’écrit clé=valeur (max-pixels=2048).`, 'parameters');
    const defaut = colonne('default');
    const contrainte = colonne('constraint');
    const calcul = colonne('calculation');

    // --- La neutralisation (lignes rouges, DECISIONS_2026-11-12 § 3 non tranché)
    // Héritée d'un groupe neutralisé ; propre à la ligne quand elle désigne une
    // personne. Le groupe dit sa neutralisation une fois, pour tout ce qu'il contient.
    const ancetreNeutralise = [...pile].reverse().find((o) => o.noeud.neutralise)?.noeud ?? null;
    let neutralisation: Neutralisation | null = ancetreNeutralise?.neutralise ?? null;
    const neutraliserIci = (motif: Neutralisation, raison: string) => {
      if (neutralisation) return;
      neutralisation = motif;
      signaler('survey', n,
        `Ligne ${n} : ${raison}${estGroupe ? ', avec tout ce qu’il contient' : ''} — neutralisation : ${motif.motif_fr} Gardé dans la définition, marqué, jamais affiché, collecté ni envoyé (${motif.point_ouvert}, non tranché).`,
        'type');
    };
    if (metaNeutralisee) neutraliserIci(metaNeutralisee, `la métadonnée ${type}`);
    if (estGroupe && estGroupePersonnel(nom, libelle.fr)) neutraliserIci(NOMS_AGENTS, `le groupe ${nom}`);
    if (!estGroupe && TYPES_SIMPLES.has(type) && type !== 'calculate' && type !== 'note' && estNomDePersonne(nom, libelle.fr)) {
      neutraliserIci(NOMS_AGENTS, `la question ${nom}`);
    }

    let liste: string | null = null;
    let listeSiipi: string | null = null;
    let fichierNomme: string | null = null;
    if (estSelect) {
      if (!argument) {
        refuser('survey', n, `Ligne ${n} : ${type} doit nommer sa liste (${type === 'select_one_from_file' ? 'select_one_from_file siipi_engins.csv' : `${type} nom_de_liste`}).`, 'type');
      } else if (type === 'select_one_from_file') {
        const fichier = argument.split(' ')[0];
        const base = fichier.replace(/\.(csv|xml|geojson)$/i, '');
        fichierNomme = fichier;
        if (FICHIERS_PERSONNES.has(base)) {
          // personnel.csv (Kobo) ou siipi_personnel : des noms d'agents. Jamais servi ; la
          // question reste, neutralisée, et le formulaire n'est pas refusé.
          neutraliserIci(NOMS_AGENTS, `la question ${nom} (liste ${fichier}, jamais servie)`);
        } else if (!/\.csv$/i.test(fichier)) {
          refuser('survey', n, `Ligne ${n} : une liste fournie par SIIPI se lit d’un fichier .csv (${base}.csv).`, 'type');
        } else if (!Object.hasOwn(CORRESPONDANCES_FICHIERS, base)) {
          refuser('survey', n,
            /^siipi_/.test(base)
              ? `Ligne ${n} : la liste ${base} n’existe pas dans SIIPI. Listes fournies : ${NOMS_LISTES_SIIPI}.`
              : `Ligne ${n} : le fichier ${fichier} ne correspond à aucune liste servie par SIIPI : l’application ne l’aurait pas. Fichiers servis : ${NOMS_FICHIERS}.`,
            'type');
        } else {
          listeSiipi = CORRESPONDANCES_FICHIERS[base].liste;
        }
      } else {
        const l = argument.split(' ')[0];
        if (/^siipi_/.test(l)) {
          refuser('survey', n, `Ligne ${n} : une liste fournie par SIIPI se choisit par select_one_from_file ${l}.csv. Corrigez le type.`, 'type');
        } else {
          liste = l;
          if (!listesEmployees.has(l)) listesEmployees.set(l, n);
        }
      }
    }

    // --- Les noms réservés (cadrage § 4.1)
    const reserve = (message: string) => refuser('survey', n, `Ligne ${n} : ${nom} est un nom réservé par SIIPI. Renommez la question.${message ? ` ${message}` : ''}`, 'name');
    let role: Noeud['role'] = null;
    if (nom === 'troncon') {
      if (type !== 'begin_group') reserve('troncon nomme le groupe des questions de chaque tronçon (begin_group).');
      else if (dansRepetition()) refuser('survey', n, `Ligne ${n} : le groupe troncon se pose hors de tout groupe répété.`, 'type');
      else role = 'troncon';
    } else if (nom === 'point') {
      if (type !== 'begin_repeat') reserve('point nomme le groupe répété des points (begin_repeat).');
      else if (pile.some((o) => o.noeud.nom === 'troncon')) refuser('survey', n, `Ligne ${n} : le groupe point se pose hors du groupe troncon : l’application rattache le point au tronçon en cours.`, 'type');
      else role = 'point';
    } else if (nom === 'trajet') {
      if (type !== 'geotrace') reserve('trajet nomme la question geotrace du trajet.');
      else if (pile.length > 0) refuser('survey', n, `Ligne ${n} : la question trajet se pose à la racine du formulaire, hors de tout groupe : un trajet par session.`, 'type');
      else role = 'trajet';
    } else if (nom === 'trajet_intervalle_s' || nom === 'trajet_distance_m') {
      if (type !== 'calculate') reserve(`${nom} est un réglage de la trace (question calculate).`);
      else role = nom;
    } else if (/^siipi_/.test(nom)) {
      reserve('');
    } else if (type === 'geotrace') {
      // Une seconde trace n'appartiendrait ni à la session ni à un engin : elle ouvrirait
      // une trace sans rattachement, ligne rouge tant que DECISIONS_2026-11-12 § 3 n'est pas tranché.
      refuser('survey', n, `Ligne ${n} : une seule trace par formulaire, la question trajet. Retirez la question ${nom}.`, 'type');
    }

    // --- Ce que le cadrage refuse ou signale sur les colonnes
    if (parametres) {
      for (const [cle, valeur] of Object.entries(parametres)) {
        if (type === 'geotrace') {
          refuser('survey', n, `Ligne ${n} : les réglages du trajet ne se mettent pas dans parameters. Videz parameters : l’intervalle se donne par les questions calculate trajet_intervalle_s et trajet_distance_m.`, 'parameters');
          break;
        }
        if (cle === 'max-pixels' && type === 'image') {
          if (!/^\d{2,5}$/.test(valeur)) refuser('survey', n, `Ligne ${n} : max-pixels attend un nombre de pixels (2048).`, 'parameters');
        } else if (cle === 'randomize' && estSelect) {
          if (valeur.toLowerCase() !== 'false') refuser('survey', n, `Ligne ${n} : l’ordre aléatoire des choix n’est pas lu. Retirez randomize.`, 'parameters');
        } else if (cle === 'seed' && estSelect) {
          refuser('survey', n, `Ligne ${n} : l’ordre aléatoire des choix n’est pas lu. Retirez randomize.`, 'parameters');
        } else {
          refuser('survey', n, `Ligne ${n} : le paramètre ${cle} n’est pas lu. Retirez-le.`, 'parameters');
        }
      }
    }
    // Kobo écrit le réglage du geotrace dans default (« unset capture=location interval=5 ») :
    // c'est un réglage du trajet, pas une valeur par défaut. Il est lu (intervalle), jamais
    // refusé, et sort de `defaut` : l'application ne le prendrait pas pour une géométrie.
    let defautRetenu: string | null = defaut || null;
    if (defaut && role === 'trajet' && /\b(capture|interval|distance)\s*=/i.test(defaut)) {
      reglageKobo = { ligne: n, texte: defaut };
      defautRetenu = null;
    }
    if (defaut && (nom === 'type_point' || liste === 'type_point') && pile.some((o) => o.noeud.nom === 'point')) {
      refuser('survey', n, `Ligne ${n} : la question du type de point n’a pas de valeur par défaut : l’agent choisit le type de chaque point. Videz default.`, 'default');
    }
    if (!neutralisation && contrainte && !messageContrainte.fr && !messageContrainte.ar) {
      signaler('survey', n, `Ligne ${n} : la contrainte n’a pas de message. Ajoutez constraint_message : l’agent verra sinon « Valeur refusée ».`, 'constraint');
    }
    // Une métadonnée neutralisée n'a pas de libellé, et n'en a pas besoin : rien n'est affiché.
    if (!metaNeutralisee && !TYPES_SANS_LIBELLE.has(type) && !libelle.fr && !libelle.ar && type !== 'begin_group') {
      refuser('survey', n, `Ligne ${n} : la question ${nom} n’a pas de libellé. Remplissez label.`, 'label');
    } else if (libelle.fr === null && libelle.ar) {
      refuser('survey', n, `Ligne ${n} : la question ${nom} n’a pas de libellé français. Remplissez label en français.`, 'label');
    }
    if (type === 'calculate' && !calcul) {
      refuser('survey', n, `Ligne ${n} : la question calculate ${nom} n’a pas de calcul. Remplissez calculation.`, 'calculation');
    }

    const noeud: Noeud = {
      type: type === 'begin_group' ? 'groupe' : type === 'begin_repeat' ? 'repetition' : (type as TypeQuestion),
      nom,
      ligne: n,
      role,
      libelle: libelleOuNull(libelle),
      indice: libelleOuNull(indice),
      requis: requis ?? false,
      message_requis: libelleOuNull(messageRequis),
      relevant: colonne('relevant') || null,
      contrainte: contrainte || null,
      message_contrainte: libelleOuNull(messageContrainte),
      calcul: calcul || null,
      filtre_choix: colonne('choice_filter') || null,
      defaut: defautRetenu,
      parametres: parametres ?? {},
      liste,
      liste_siipi: neutralisation ? null : listeSiipi,
      fichier: fichierNomme,
      neutralise: neutralisation,
    };
    tousLesNoeuds.push(noeud);
    if (role === 'troncon') reserves.troncon = noeud;
    if (role === 'point') reserves.point = noeud;
    if (role === 'trajet') reserves.trajet = noeud;
    if (role === 'trajet_intervalle_s') reglagesTrace.intervalle = noeud;
    if (role === 'trajet_distance_m') reglagesTrace.distance = noeud;

    // --- Les expressions, vérifiées une fois tous les noms connus (et les neutralisations établies)
    for (const base of COLONNES_EXPRESSION) {
      const texte = colonne(base);
      if (texte) expressions.push({ ligne: n, colonne: base, texte, avecColonnesDeListe: base === 'choice_filter', noeud });
    }
    // Une valeur par défaut calculée (une fonction, un renvoi) passe par le même contrôle que
    // les expressions : sinon today() ou count(${x}), refusés partout ailleurs, entreraient là.
    // Le nom de fonction collé à sa parenthèse : un texte par défaut comme « Rue (principale) »
    // n'est pas pris pour un appel de fonction.
    if (defautRetenu && (defautRetenu.includes('${') || /[A-Za-z_][\w:-]*\(/.test(defautRetenu))) {
      expressions.push({ ligne: n, colonne: 'default', texte: defautRetenu, avecColonnesDeListe: false, noeud });
    }
    for (const l of [libelle, indice, messageRequis, messageContrainte]) {
      for (const t of [l.fr, l.ar]) if (t && t.includes('${')) libellesARenvois.push({ ligne: n, colonne: 'label', texte: t, noeud });
    }

    if (estGroupe) {
      if (type === 'begin_repeat' && dansRepetition()) {
        refuser('survey', n, `Ligne ${n} : un groupe répété ne peut pas en contenir un autre. Sortez le groupe ${nom} du groupe répété.`, 'type');
      }
      noeud.enfants = [];
      enfantsCourants().push(noeud);
      pile.push({ noeud, nature: type === 'begin_group' ? 'groupe' : 'repetition' });
    } else {
      enfantsCourants().push(noeud);
    }
  }
  for (const ouvert of pile) {
    refuser('survey', ouvert.noeud.ligne,
      `Ligne ${ouvert.noeud.ligne} : le groupe ${ouvert.noeud.nom} n’est pas fermé. Ajoutez la ligne end_group ou end_repeat qui lui correspond.`, 'type');
  }

  // --- Les listes de choix employées et déclarées
  for (const [l, ligne] of listesEmployees) {
    if (!listes[l]) refuser('survey', ligne, `Ligne ${ligne} : la liste ${l} n’existe pas dans la feuille choices. Ajoutez ses choix, ou corrigez le nom.`, 'type');
  }
  for (const [l, ligne] of lignesListes) {
    if (!listesEmployees.has(l)) signaler('choices', ligne, `La liste ${l} n’est employée par aucune question : elle est ignorée.`);
  }

  // --- Les neutralisations qui suivent
  // pulldata('personnel', …) lit des noms d'agents : la question qui l'appelle est
  // neutralisée. Puis ce qui dépend d'un élément neutralisé (un calcul, une
  // condition, un libellé qui le nomme) l'est à son tour : nb_chauffeurs compte les
  // chauffeurs nommés dans personnel_grp, il n'a plus de sens sans eux.
  const nomVersNoeud = new Map(tousLesNoeuds.map((q) => [q.nom, q]));
  const neutraliserArbre = (q: Noeud, motif: Neutralisation) => {
    q.neutralise = q.neutralise ?? motif;
    q.liste_siipi = null;
    for (const e of q.enfants ?? []) neutraliserArbre(e, motif);
  };
  const neutraliserApres = (q: Noeud, motif: Neutralisation, raison: string) => {
    if (q.neutralise) return;
    neutraliserArbre(q, motif);
    signaler('survey', q.ligne,
      `Ligne ${q.ligne} : ${q.enfants ? 'le groupe' : 'la question'} ${q.nom}${q.enfants ? ', avec tout ce qu’il contient' : ''} — neutralisation : ${raison} Gardé dans la définition, marqué, jamais affiché, collecté ni envoyé (${motif.point_ouvert}, non tranché).`,
      'type');
  };
  for (const e of expressions) {
    for (const m of e.texte.matchAll(/pulldata\s*\(\s*['"]([^'"]*)['"]/g)) {
      if (FICHIERS_PERSONNES.has(m[1])) neutraliserApres(e.noeud, NOMS_AGENTS, `${NOMS_AGENTS.motif_fr} (pulldata sur ${m[1]}, jamais servi)`);
    }
  }
  const textesDe = (q: Noeud) => [
    q.relevant, q.contrainte, q.calcul, q.filtre_choix, q.defaut,
    ...[q.libelle, q.indice, q.message_requis, q.message_contrainte].flatMap((l) => [l?.fr ?? null, l?.ar ?? null]),
  ].filter((t): t is string => !!t);
  for (let change = true; change;) {
    change = false;
    for (const q of tousLesNoeuds) {
      if (q.neutralise) continue;
      const source = textesDe(q).flatMap(renvoisDe).map((v) => nomVersNoeud.get(v)).find((s) => s?.neutralise);
      if (source?.neutralise) {
        const motif: Neutralisation = {
          motif_fr: `Il dépend de ${source.nom}, neutralisé.`,
          motif_ar: `يعتمد على ${source.nom} المُحيَّد.`,
          point_ouvert: source.neutralise.point_ouvert,
        };
        neutraliserApres(q, motif, motif.motif_fr);
        change = true;
      }
    }
  }

  // --- Les expressions et les renvois (des éléments non neutralisés : les autres ne sont jamais évalués)
  const colonnesFiltrables = new Set<string>(['name', 'label']);
  for (const choixDeListe of Object.values(listes)) for (const c of choixDeListe) for (const k of Object.keys(c.colonnes)) colonnesFiltrables.add(k);
  for (const cols of Object.values(LISTES_SIIPI)) for (const k of cols) colonnesFiltrables.add(k);
  // choice_filter nomme en nu une colonne de la liste filtrée (sémantique ODK) : id_commune,
  // type_engin du fichier engins.csv, même quand une question porte le même nom.
  for (const f of Object.values(CORRESPONDANCES_FICHIERS)) for (const k of Object.keys(f.colonnes)) colonnesFiltrables.add(k);

  const pulldataEmployes = new Map<string, string[]>();
  const verifierRenvoi = (ligne: number, colonne: string, v: string) => {
    if (!noms.has(v)) refuser('survey', ligne, `Ligne ${ligne} : \${${v}} ne désigne aucune question du formulaire. Corrigez le nom.`, colonne);
  };
  for (const e of expressions) {
    if (e.noeud.neutralise) continue;
    const { jetons, probleme } = decouper(e.texte);
    if (probleme) {
      refuser('survey', e.ligne, `Ligne ${e.ligne}, colonne ${e.colonne} : ${probleme}.`, e.colonne);
      continue;
    }
    const erreursAvant = erreurs.length;
    let profondeur = 0;
    for (let i = 0; i < jetons.length; i++) {
      const j = jetons[i];
      if (j.t === 'op' && j.v === '(') profondeur++;
      if (j.t === 'op' && j.v === ')') profondeur--;
      if (profondeur < 0) break;
      if (j.t === 'renvoi') verifierRenvoi(e.ligne, e.colonne, j.v);
      if (j.t === 'chaine') for (const v of renvoisDe(j.v)) verifierRenvoi(e.ligne, e.colonne, v);
      if (j.t !== 'nom') continue;
      const suivant = jetons[i + 1];
      if (suivant?.t === 'op' && suivant.v === '(') {
        if (!FONCTIONS.has(j.v)) {
          refuser('survey', e.ligne,
            `Ligne ${e.ligne}, colonne ${e.colonne} : la fonction ${j.v} n’est pas lue. Fonctions lues : ${FONCTIONS_LUES.join(', ')}.`, e.colonne);
        } else if (j.v === 'pulldata') {
          // pulldata('engins', 'colonne rendue', 'colonne cherchée', valeur) : un fichier de la
          // table des correspondances, sur ses colonnes.
          const args = jetons.slice(i + 2, i + 7);
          const fichier = args[0]?.t === 'chaine' ? args[0].v : null;
          const correspondance = fichier && Object.hasOwn(CORRESPONDANCES_FICHIERS, fichier) ? CORRESPONDANCES_FICHIERS[fichier] : null;
          if (!fichier || !correspondance) {
            refuser('survey', e.ligne,
              fichier && /^siipi_/.test(fichier)
                ? `Ligne ${e.ligne} : la liste ${fichier} n’existe pas dans SIIPI. Listes fournies : ${NOMS_LISTES_SIIPI}.`
                : `Ligne ${e.ligne} : pulldata ne lit que les fichiers servis par SIIPI ; ${fichier ?? 'ce fichier'} ne correspond à aucune liste SIIPI. Fichiers servis : ${NOMS_FICHIERS}.`,
              e.colonne);
          } else {
            const colonnesServies = Object.keys(correspondance.colonnes);
            for (const k of [2, 4]) {
              const col = args[k]?.t === 'chaine' ? args[k].v : null;
              if (col !== null && !colonnesServies.includes(col)) {
                refuser('survey', e.ligne,
                  `Ligne ${e.ligne} : ${fichier.startsWith('siipi_') ? `la liste ${fichier}` : `le fichier ${fichier}`} n’a pas de colonne ${col}. Colonnes servies : ${colonnesServies.join(', ')}.`, e.colonne);
              }
            }
            pulldataEmployes.set(fichier, [...new Set([...(pulldataEmployes.get(fichier) ?? []), e.noeud.nom])]);
          }
        }
        continue;
      }
      if (['and', 'or', 'div', 'mod'].includes(j.v)) continue;
      if (e.avecColonnesDeListe && colonnesFiltrables.has(j.v)) continue;
      refuser('survey', e.ligne,
        `Ligne ${e.ligne}, colonne ${e.colonne} : « ${j.v} » n’est pas lu. Désignez une question par \${nom}, ou écrivez une valeur entre apostrophes ('${j.v}').`, e.colonne);
    }
    if (profondeur !== 0) refuser('survey', e.ligne, `Ligne ${e.ligne}, colonne ${e.colonne} : les parenthèses ne sont pas équilibrées.`, e.colonne);
    else if (erreurs.length === erreursAvant) {
      // La grammaire après les jetons : un jeton refusé est déjà dit, en mots plus précis.
      const probleme = problemeDeGrammaire(jetons);
      if (probleme) refuser('survey', e.ligne, `Ligne ${e.ligne}, colonne ${e.colonne} : l’expression ne se lit pas — ${probleme}.`, e.colonne);
    }
  }
  for (const l of libellesARenvois) if (!l.noeud.neutralise) for (const v of renvoisDe(l.texte)) verifierRenvoi(l.ligne, l.colonne, v);

  // --- La répétition des points
  // Le formulaire de la FNCT nomme sa répétition des points group_yr3lt49, pas point.
  // Une répétition qui contient une position (geopoint), hors de troncon, est lue
  // comme la répétition des points relevés : la première, dite.
  if (!reserves.point) {
    const contientPosition = (q: Noeud): boolean => (q.enfants ?? []).some((e) => !e.neutralise && (e.type === 'geopoint' || (e.type === 'groupe' && contientPosition(e))));
    const chercher = (liste: Noeud[]): Noeud | null => {
      for (const q of liste) {
        if (q.neutralise || q.role === 'troncon') continue;
        if (q.type === 'repetition' && contientPosition(q)) return q;
        const trouve = q.type === 'groupe' ? chercher(q.enfants ?? []) : null;
        if (trouve) return trouve;
      }
      return null;
    };
    const repetition = chercher(racine);
    if (repetition) {
      repetition.role = 'point';
      reserves.point = repetition;
      signaler('survey', repetition.ligne,
        `Ligne ${repetition.ligne} : la répétition ${repetition.nom} contient une position (geopoint) : elle est lue comme la répétition des points relevés (convention point).`, 'name');
    }
  }

  // --- L'engin décrit (décision du 30/11/2026) : dit, pour que l'auteur sache
  // qu'une trace peut partir sans engin choisi dans une liste.
  const enginDecrit = enginDecritDe(racine, reserves.troncon?.nom ?? null);
  if (enginDecrit) {
    const ligneDe = (nom: string) => tousLesNoeuds.find((q) => q.nom === nom)?.ligne ?? null;
    signaler('survey', ligneDe(enginDecrit.type),
      `Lignes ${ligneDe(enginDecrit.type)} et ${ligneDe(enginDecrit.matricule)} : ${enginDecrit.type} (type d’engin) et ${enginDecrit.matricule} (matricule)${enginDecrit.groupe ? `, dans le groupe ${enginDecrit.groupe},` : ''} décrivent l’engin : sans engin choisi dans une liste, le trajet part avec l’engin décrit, proposé à la commune, qui le rattache à un engin de son registre (Relevés de terrain). Il n’est jamais rattaché d’office.`, 'name');
  }

  // --- Les réglages de la trace (cadrage § 4.3, option B ; ou le réglage écrit par Kobo dans default)
  const nombreDe = (q: Noeud | null) => {
    const brut = (q?.calcul ?? '').trim().replace(/^'(.*)'$/, '$1').replace(/^"(.*)"$/, '$1').trim();
    return brut === '' ? null : Number(brut);
  };
  let trace: Definition['trace'] = null;
  let intervalle = nombreDe(reglagesTrace.intervalle);
  const distance = nombreDe(reglagesTrace.distance);
  if (reglagesTrace.intervalle && (intervalle === null || !Number.isInteger(intervalle) || intervalle < 1 || intervalle > 60)) {
    refuser('survey', reglagesTrace.intervalle.ligne,
      `Ligne ${reglagesTrace.intervalle.ligne} : trajet_intervalle_s vaut un nombre entier de secondes, de 1 à 60.`, 'calculation');
  }
  if (reglagesTrace.distance && distance !== null && (!Number.isFinite(distance) || distance < 5 || distance > 100)) {
    refuser('survey', reglagesTrace.distance.ligne,
      `Ligne ${reglagesTrace.distance.ligne} : trajet_distance_m vaut un nombre de mètres, de 5 à 100, ou reste vide ('').`, 'calculation');
  }
  let origine: 'formulaire' | 'defaut' = reglagesTrace.intervalle && intervalle !== null ? 'formulaire' : 'defaut';
  if (reglageKobo) {
    const lu = /\binterval\s*=\s*(\d+(?:\.\d+)?)/i.exec(reglageKobo.texte);
    const secondes = lu ? Number(lu[1]) : null;
    if (reglagesTrace.intervalle) {
      signaler('survey', reglageKobo.ligne,
        `Ligne ${reglageKobo.ligne} : le réglage du trajet écrit dans default (« ${reglageKobo.texte} ») est lu, mais trajet_intervalle_s l’emporte.`, 'default');
    } else if (secondes !== null && Number.isInteger(secondes) && secondes >= 1 && secondes <= 60) {
      intervalle = secondes;
      origine = 'formulaire';
      signaler('survey', reglageKobo.ligne,
        `Ligne ${reglageKobo.ligne} : le réglage du trajet écrit par Kobo dans default (« ${reglageKobo.texte} ») est lu comme un réglage, pas comme une valeur par défaut : un point toutes les ${secondes} secondes.`, 'default');
    } else {
      signaler('survey', reglageKobo.ligne,
        `Ligne ${reglageKobo.ligne} : le réglage du trajet écrit dans default (« ${reglageKobo.texte} ») ne donne pas d’intervalle de 1 à 60 secondes : la trace prendra un point toutes les 5 secondes.`, 'default');
    }
  }
  if (reserves.trajet) {
    trace = {
      question: 'trajet',
      intervalle_s: intervalle !== null && Number.isInteger(intervalle) ? intervalle : 5,
      distance_m: distance !== null && Number.isFinite(distance) ? distance : null,
      intervalle_origine: origine,
      reglage_kobo: reglageKobo?.texte ?? null,
    };
    if (!reglagesTrace.intervalle && !reglageKobo) signaler('survey', reserves.trajet.ligne, 'Le trajet n’a pas de réglage trajet_intervalle_s : la trace prendra un point toutes les 5 secondes.');
  } else if (reglagesTrace.intervalle || reglagesTrace.distance) {
    signaler('survey', (reglagesTrace.intervalle ?? reglagesTrace.distance)!.ligne, 'Réglages de la trace sans question trajet : ils sont sans effet.');
  }

  // --- Les langues
  if (labelSansLangue && !languesVues.has('fr')) languesVues.add('fr');
  if (!languesVues.has('ar')) signaler('survey', null, 'Aucun libellé arabe : le formulaire s’affichera en français.');
  else {
    // Les questions visibles sans traduction arabe, dites une fois chacune.
    const parcourir = (liste: Noeud[]) => {
      for (const q of liste) {
        if (!q.neutralise && q.libelle?.fr && !q.libelle.ar && !TYPES_SANS_LIBELLE.has(q.type)) {
          signaler('survey', q.ligne, `Ligne ${q.ligne} : la question ${q.nom} n’a pas de libellé arabe : elle s’affichera en français.`, 'label');
        }
        if (q.enfants) parcourir(q.enfants);
      }
    };
    parcourir(racine);
  }

  if (erreurs.length > 0) return echec();

  // --- Les fichiers et les listes SIIPI réellement employés (par des éléments non neutralisés)
  const fichiers = new Map<string, FichierExterne>();
  const fichierDe = (base: string, nomEcrit: string) => {
    const c = CORRESPONDANCES_FICHIERS[base];
    if (!fichiers.has(base)) fichiers.set(base, { fichier: nomEcrit, liste_siipi: c.liste, colonnes: { ...c.colonnes }, questions: [] });
    return fichiers.get(base)!;
  };
  for (const q of tousLesNoeuds) {
    if (q.neutralise || q.type !== 'select_one_from_file' || !q.fichier || !q.liste_siipi) continue;
    fichierDe(q.fichier.replace(/\.csv$/i, ''), q.fichier).questions.push(q.nom);
  }
  for (const [base, questions] of pulldataEmployes) {
    const f = fichierDe(base, `${base}.csv`);
    for (const q of questions) if (!f.questions.includes(q)) f.questions.push(q);
  }
  const listesSiipi = new Map<string, string[]>();
  for (const f of fichiers.values()) listesSiipi.set(f.liste_siipi, [...new Set([...(listesSiipi.get(f.liste_siipi) ?? []), ...f.questions])]);

  const compter = (liste: Noeud[], t: Noeud['type'] | 'question'): number =>
    liste.reduce((s, q) => s + (q.neutralise ? 0 : (t === 'question' ? (q.enfants ? 0 : 1) : q.type === t ? 1 : 0) + (q.enfants ? compter(q.enfants, t) : 0)), 0);
  const neutralises = tousLesNoeuds.filter((q) => q.neutralise).map((q) => ({ nom: q.nom, ligne: q.ligne, type: q.type, ...q.neutralise! }));
  const langues = (['fr', 'ar'] as const).filter((l) => languesVues.has(l));
  const listesRetenues = Object.fromEntries(Object.entries(listes).filter(([l]) => listesEmployees.has(l)));
  const definition: Definition = {
    format: FORMAT_DEFINITION,
    formulaire: { id: formId, titre, version: versionXls, langue_defaut: langueDefaut, langues: [...langues] },
    questions: racine,
    listes: listesRetenues,
    listes_siipi: [...listesSiipi.entries()].map(([nom, questions]) => ({ nom, colonnes: [...LISTES_SIIPI[nom]], questions })),
    fichiers: [...fichiers.values()],
    trace,
    troncon: reserves.troncon ? reserves.troncon.nom : null,
    point: reserves.point ? reserves.point.nom : null,
    engin_decrit: enginDecrit,
    neutralises,
  };
  return {
    valide: true,
    erreurs,
    avis,
    definition,
    neutralisations: neutralisationsDe(),
    resume: {
      questions: compter(racine, 'question'),
      groupes: compter(racine, 'groupe'),
      repetitions: compter(racine, 'repetition'),
      listes: Object.keys(listesRetenues).length + definition.listes_siipi.length,
      neutralises: neutralises.length,
      langues: [...langues],
    },
  };
}
