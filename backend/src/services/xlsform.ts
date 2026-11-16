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
// LE CLASSEUR EST LU PAR `xlsx.ts`, le seul lecteur de classeurs de SIIPI.

import { ErreurXlsx, estXlsx, lireFeuillesXlsx } from './xlsx.js';

export const FORMAT_DEFINITION = 'siipi-formulaire/1';

export type Feuille = 'classeur' | 'survey' | 'choices' | 'settings';
export type Constat = { feuille: Feuille; ligne: number | null; colonne: string | null; message: string };
export type Libelle = { fr: string | null; ar: string | null };

export type TypeQuestion =
  | 'text' | 'integer' | 'decimal' | 'date' | 'datetime' | 'note' | 'calculate'
  | 'select_one' | 'select_multiple' | 'select_one_from_file'
  | 'image' | 'audio' | 'geopoint' | 'geotrace'
  | 'start' | 'end' | 'today';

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
  enfants?: Noeud[];
};

export type Choix = { nom: string; libelle: Libelle; colonnes: Record<string, string> };

export type Definition = {
  format: typeof FORMAT_DEFINITION;
  formulaire: { id: string; titre: Libelle; version: string | null; langue_defaut: 'fr' | 'ar'; langues: Array<'fr' | 'ar'> };
  questions: Noeud[];
  listes: Record<string, Choix[]>;
  listes_siipi: Array<{ nom: string; colonnes: string[]; questions: string[] }>;
  trace: { question: string; intervalle_s: number; distance_m: number | null; intervalle_origine: 'formulaire' | 'defaut' } | null;
  troncon: string | null;
  point: string | null;
};

export type ResultatXlsForm = {
  valide: boolean;
  erreurs: Constat[];
  avis: Constat[];
  definition: Definition | null;
  resume: { questions: number; groupes: number; repetitions: number; listes: number; langues: Array<'fr' | 'ar'> } | null;
};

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
  siipi_engins: ['name', 'label', 'immatriculation', 'type', 'classe_collecte', 'capacite_m3'],
  siipi_circuits: ['name', 'label', 'code', 'mode_collecte', 'poste', 'voyages_par_jour', 'vehicule_id'],
  siipi_points: ['name', 'label', 'circuit_id', 'voyage', 'ordre', 'type', 'lat', 'lng'],
};
/** Réservée, jamais servie tant que le point ouvert 2 n'est pas tranché (cadrage § 1.5). */
const LISTE_NON_SERVIE = 'siipi_personnel';
const NOMS_LISTES_SIIPI = Object.keys(LISTES_SIIPI).join(', ');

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

/** Les ${nom} d'un texte, y compris dans une chaîne ou un libellé : pyxform les remplace partout. */
function renvoisDe(texte: string): string[] {
  return [...texte.matchAll(/\$\{([^}]*)\}/g)].map((m) => m[1].trim());
}

type Expression = { ligne: number; colonne: string; texte: string; avecColonnesDeListe: boolean };

// ---------------------------------------------------------------------------
// La lecture
// ---------------------------------------------------------------------------
export function lireXlsForm(octets: Buffer): ResultatXlsForm {
  const erreurs: Constat[] = [];
  const avis: Constat[] = [];
  const refuser = (feuille: Feuille, ligne: number | null, message: string, colonne: string | null = null) =>
    erreurs.push({ feuille, ligne, colonne, message });
  const signaler = (feuille: Feuille, ligne: number | null, message: string, colonne: string | null = null) =>
    avis.push({ feuille, ligne, colonne, message });
  const echec = (): ResultatXlsForm => ({ valide: false, erreurs, avis, definition: null, resume: null });

  if (octets.length >= 8 && octets.readUInt32BE(0) === 0xd0cf11e0) {
    refuser('classeur', null, 'Ancien format Excel (.xls) : ouvrez le formulaire dans le tableur et enregistrez-le en .xlsx.');
    return echec();
  }
  if (!estXlsx(octets)) {
    refuser('classeur', null, 'Ce fichier n’est pas un classeur Excel (.xlsx). Un formulaire se téléverse au format XLSForm (.xlsx), tel que Kobo l’exporte.');
    return echec();
  }
  let feuilles;
  try {
    feuilles = lireFeuillesXlsx(octets);
  } catch (err) {
    refuser('classeur', null, err instanceof ErreurXlsx ? err.message : 'Classeur illisible.');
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
  if (!settings || settings.rangees.length < 2) {
    refuser('settings', null, 'Feuille settings : ajoutez form_title et form_id.');
  } else {
    const entetes = settings.rangees[0].cellules.map((e, i) => lireEntete(e, i));
    const valeurs = settings.rangees[1];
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
    if (!titre.fr || !formId) refuser('settings', valeurs.ligne, 'Feuille settings : ajoutez form_title et form_id.');
    else if (!NOM_VALIDE.test(formId) || formId.length > 100) {
      refuser('settings', valeurs.ligne, `Feuille settings : form_id « ${formId} » n’est pas un identifiant (lettres, chiffres, _ . -, 100 caractères au plus, sans espace).`, 'form_id');
    }
    if (versionXls && versionXls.length > 50) refuser('settings', valeurs.ligne, 'Feuille settings : version compte 50 caractères au plus.', 'version');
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
  const libellesARenvois: Array<{ ligne: number; colonne: string; texte: string }> = [];
  const listesEmployees = new Map<string, number>();
  const siipiEmployees = new Map<string, string[]>();
  const reserves = { troncon: null as Noeud | null, point: null as Noeud | null, trajet: null as Noeud | null };
  const reglagesTrace: { intervalle: Noeud | null; distance: Noeud | null } = { intervalle: null, distance: null };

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
    if (type === 'start-geopoint') {
      refuser('survey', n, `Ligne ${n} : start-geopoint n’est pas lu. Retirez la ligne : la position est prise par le trajet et par chaque point.`, 'type');
      continue;
    }
    if (['username', 'deviceid', 'phonenumber'].includes(type)) {
      refuser('survey', n, `Ligne ${n} : ${type} n’est pas lu, il désignerait une personne ou son téléphone. Retirez la ligne.`, 'type');
      continue;
    }
    if (type === 'audit') {
      refuser('survey', n, `Ligne ${n} : audit n’est pas lu, il enregistrerait la position de l’agent à chaque question. Retirez la ligne.`, 'type');
      continue;
    }
    if ((type === 'select_one' || type === 'select_multiple') && /\bor_other\b/.test(argument)) {
      refuser('survey', n, `Ligne ${n} : or_other n’est pas lu. Ajoutez le choix autre à la liste, puis une question text affichée quand ce choix est pris.`, 'type');
      continue;
    }
    const estGroupe = type === 'begin_group' || type === 'begin_repeat';
    const estSelect = type === 'select_one' || type === 'select_multiple' || type === 'select_one_from_file';
    if (!estGroupe && !estSelect && !TYPES_SIMPLES.has(type) && !METADONNEES_LUES.has(type)) {
      refuser('survey', n, `Ligne ${n} : le type ${motType} n’est pas lu par l’application. Remplacez-le par un type de la liste des types supportés, ou retirez la question.`, 'type');
      continue;
    }

    // --- Le nom
    if (!nom) {
      refuser('survey', n, `Ligne ${n} : la question n’a pas de nom. Remplissez la colonne name.`, 'name');
      continue;
    }
    if (!NOM_VALIDE.test(nom)) {
      refuser('survey', n, `Ligne ${n} : le nom « ${nom} » n’est pas lu. Un nom commence par une lettre et ne porte que des lettres, des chiffres, _ . ou -, sans espace ni accent.`, 'name');
      continue;
    }
    if (noms.has(nom)) {
      refuser('survey', n, `Ligne ${n} : le nom ${nom} est déjà employé ligne ${noms.get(nom)}. Chaque question porte un nom unique.`, 'name');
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

    let liste: string | null = null;
    let listeSiipi: string | null = null;
    if (estSelect) {
      if (!argument) {
        refuser('survey', n, `Ligne ${n} : ${type} doit nommer sa liste (${type === 'select_one_from_file' ? 'select_one_from_file siipi_engins.csv' : `${type} nom_de_liste`}).`, 'type');
      } else if (type === 'select_one_from_file') {
        const fichier = argument.split(' ')[0];
        const base = fichier.replace(/\.(csv|xml|geojson)$/i, '');
        if (base === LISTE_NON_SERVIE) {
          refuser('survey', n, `Ligne ${n} : la liste ${LISTE_NON_SERVIE} n’est pas servie : aucun nom d’agent n’est envoyé au téléphone tant que la FNCT n’a pas tranché (point ouvert 2). Saisissez l’équipe en effectifs.`, 'type');
        } else if (!/\.csv$/i.test(fichier)) {
          refuser('survey', n, `Ligne ${n} : une liste fournie par SIIPI se lit d’un fichier .csv (${base}.csv).`, 'type');
        } else if (!/^siipi_/.test(base)) {
          refuser('survey', n, `Ligne ${n} : le fichier ${fichier} n’est pas fourni par SIIPI, l’application ne l’aurait pas. Listes fournies : ${NOMS_LISTES_SIIPI}.`, 'type');
        } else if (!LISTES_SIIPI[base]) {
          refuser('survey', n, `Ligne ${n} : la liste ${base} n’existe pas dans SIIPI. Listes fournies : ${NOMS_LISTES_SIIPI}.`, 'type');
        } else {
          listeSiipi = base;
          siipiEmployees.set(base, [...(siipiEmployees.get(base) ?? []), nom]);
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
    if (defaut && type === 'geotrace' && /capture|interval/i.test(defaut)) {
      refuser('survey', n, `Ligne ${n} : les réglages du trajet ne se mettent pas dans default. Videz default et suivez la convention du trajet.`, 'default');
    }
    if (defaut && (nom === 'type_point' || liste === 'type_point') && pile.some((o) => o.noeud.nom === 'point')) {
      refuser('survey', n, `Ligne ${n} : la question du type de point n’a pas de valeur par défaut : l’agent choisit le type de chaque point. Videz default.`, 'default');
    }
    if (contrainte && !messageContrainte.fr && !messageContrainte.ar) {
      signaler('survey', n, `Ligne ${n} : la contrainte n’a pas de message. Ajoutez constraint_message : l’agent verra sinon « Valeur refusée ».`, 'constraint');
    }
    if (!TYPES_SANS_LIBELLE.has(type) && !libelle.fr && !libelle.ar && type !== 'begin_group') {
      refuser('survey', n, `Ligne ${n} : la question ${nom} n’a pas de libellé. Remplissez label.`, 'label');
    } else if (libelle.fr === null && libelle.ar) {
      refuser('survey', n, `Ligne ${n} : la question ${nom} n’a pas de libellé français. Remplissez label en français.`, 'label');
    }
    if (type === 'calculate' && !calcul) {
      refuser('survey', n, `Ligne ${n} : la question calculate ${nom} n’a pas de calcul. Remplissez calculation.`, 'calculation');
    }

    // --- Les expressions, vérifiées une fois tous les noms connus
    for (const base of COLONNES_EXPRESSION) {
      const texte = colonne(base);
      if (texte) expressions.push({ ligne: n, colonne: base, texte, avecColonnesDeListe: base === 'choice_filter' });
    }
    if (defaut) for (const v of renvoisDe(defaut)) libellesARenvois.push({ ligne: n, colonne: 'default', texte: `\${${v}}` });
    for (const l of [libelle, indice, messageRequis, messageContrainte]) {
      for (const t of [l.fr, l.ar]) if (t && t.includes('${')) libellesARenvois.push({ ligne: n, colonne: 'label', texte: t });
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
      defaut: defaut || null,
      parametres: parametres ?? {},
      liste,
      liste_siipi: listeSiipi,
    };
    if (role === 'troncon') reserves.troncon = noeud;
    if (role === 'point') reserves.point = noeud;
    if (role === 'trajet') reserves.trajet = noeud;
    if (role === 'trajet_intervalle_s') reglagesTrace.intervalle = noeud;
    if (role === 'trajet_distance_m') reglagesTrace.distance = noeud;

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

  // --- Les expressions et les renvois
  const colonnesFiltrables = new Set<string>(['name', 'label']);
  for (const choixDeListe of Object.values(listes)) for (const c of choixDeListe) for (const k of Object.keys(c.colonnes)) colonnesFiltrables.add(k);
  for (const cols of Object.values(LISTES_SIIPI)) for (const k of cols) colonnesFiltrables.add(k);

  const verifierRenvoi = (ligne: number, colonne: string, v: string) => {
    if (!noms.has(v)) refuser('survey', ligne, `Ligne ${ligne} : \${${v}} ne désigne aucune question du formulaire. Corrigez le nom.`, colonne);
  };
  for (const e of expressions) {
    const { jetons, probleme } = decouper(e.texte);
    if (probleme) {
      refuser('survey', e.ligne, `Ligne ${e.ligne}, colonne ${e.colonne} : ${probleme}.`, e.colonne);
      continue;
    }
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
          // pulldata('siipi_engins', 'colonne rendue', 'colonne cherchée', valeur)
          const args = jetons.slice(i + 2, i + 7);
          const fichier = args[0]?.t === 'chaine' ? args[0].v : null;
          if (!fichier || !/^siipi_/.test(fichier) || fichier === LISTE_NON_SERVIE || !LISTES_SIIPI[fichier]) {
            refuser('survey', e.ligne,
              fichier === LISTE_NON_SERVIE
                ? `Ligne ${e.ligne} : la liste ${LISTE_NON_SERVIE} n’est pas servie (point ouvert 2). Retirez cet appel à pulldata.`
                : fichier && /^siipi_/.test(fichier)
                  ? `Ligne ${e.ligne} : la liste ${fichier} n’existe pas dans SIIPI. Listes fournies : ${NOMS_LISTES_SIIPI}.`
                  : `Ligne ${e.ligne} : pulldata ne lit que les listes fournies par SIIPI. Remplacez ${fichier ?? 'le fichier'} par une liste dont le nom commence par siipi_.`,
              e.colonne);
          } else {
            for (const k of [2, 4]) {
              const col = args[k]?.t === 'chaine' ? args[k].v : null;
              if (col !== null && !LISTES_SIIPI[fichier].includes(col)) {
                refuser('survey', e.ligne,
                  `Ligne ${e.ligne} : la liste ${fichier} n’a pas de colonne ${col}. Colonnes servies : ${LISTES_SIIPI[fichier].join(', ')}.`, e.colonne);
              }
            }
            siipiEmployees.set(fichier, siipiEmployees.get(fichier) ?? []);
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
  }
  for (const l of libellesARenvois) for (const v of renvoisDe(l.texte)) verifierRenvoi(l.ligne, l.colonne, v);

  // --- Les réglages de la trace (cadrage § 4.3, option B)
  const nombreDe = (q: Noeud | null) => {
    const brut = (q?.calcul ?? '').trim().replace(/^'(.*)'$/, '$1').replace(/^"(.*)"$/, '$1').trim();
    return brut === '' ? null : Number(brut);
  };
  let trace: Definition['trace'] = null;
  const intervalle = nombreDe(reglagesTrace.intervalle);
  const distance = nombreDe(reglagesTrace.distance);
  if (reglagesTrace.intervalle && (intervalle === null || !Number.isInteger(intervalle) || intervalle < 1 || intervalle > 60)) {
    refuser('survey', reglagesTrace.intervalle.ligne,
      `Ligne ${reglagesTrace.intervalle.ligne} : trajet_intervalle_s vaut un nombre entier de secondes, de 1 à 60.`, 'calculation');
  }
  if (reglagesTrace.distance && distance !== null && (!Number.isFinite(distance) || distance < 5 || distance > 100)) {
    refuser('survey', reglagesTrace.distance.ligne,
      `Ligne ${reglagesTrace.distance.ligne} : trajet_distance_m vaut un nombre de mètres, de 5 à 100, ou reste vide ('').`, 'calculation');
  }
  if (reserves.trajet) {
    trace = {
      question: 'trajet',
      intervalle_s: intervalle !== null && Number.isInteger(intervalle) ? intervalle : 5,
      distance_m: distance !== null && Number.isFinite(distance) ? distance : null,
      intervalle_origine: reglagesTrace.intervalle && intervalle !== null ? 'formulaire' : 'defaut',
    };
    if (!reglagesTrace.intervalle) signaler('survey', reserves.trajet.ligne, 'Le trajet n’a pas de réglage trajet_intervalle_s : la trace prendra un point toutes les 5 secondes.');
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
        if (q.libelle?.fr && !q.libelle.ar && !TYPES_SANS_LIBELLE.has(q.type)) {
          signaler('survey', q.ligne, `Ligne ${q.ligne} : la question ${q.nom} n’a pas de libellé arabe : elle s’affichera en français.`, 'label');
        }
        if (q.enfants) parcourir(q.enfants);
      }
    };
    parcourir(racine);
  }

  if (erreurs.length > 0) return echec();

  const compter = (liste: Noeud[], t: Noeud['type'] | 'question'): number =>
    liste.reduce((s, q) => s + (t === 'question' ? (q.enfants ? 0 : 1) : q.type === t ? 1 : 0) + (q.enfants ? compter(q.enfants, t) : 0), 0);
  const langues = (['fr', 'ar'] as const).filter((l) => languesVues.has(l));
  const listesRetenues = Object.fromEntries(Object.entries(listes).filter(([l]) => listesEmployees.has(l)));
  const definition: Definition = {
    format: FORMAT_DEFINITION,
    formulaire: { id: formId, titre, version: versionXls, langue_defaut: langueDefaut, langues: [...langues] },
    questions: racine,
    listes: listesRetenues,
    listes_siipi: [...siipiEmployees.entries()].map(([nom, questions]) => ({ nom, colonnes: [...LISTES_SIIPI[nom]], questions })),
    trace,
    troncon: reserves.troncon ? 'troncon' : null,
    point: reserves.point ? 'point' : null,
  };
  return {
    valide: true,
    erreurs,
    avis,
    definition,
    resume: {
      questions: compter(racine, 'question'),
      groupes: compter(racine, 'groupe'),
      repetitions: compter(racine, 'repetition'),
      listes: Object.keys(listesRetenues).length + definition.listes_siipi.length,
      langues: [...langues],
    },
  };
}
