// La logique avancée de l'éditeur de formulaires (jalon F, F8.1) : contraintes,
// calculs et filtres de choix en cascade, choisis par des menus, sans écrire de
// formule.
//
// UN MENU N'EST QU'UNE FAÇON D'ÉCRIRE UNE EXPRESSION XLSFORM. Ce que l'agent
// choisit (une « logique ») est écrit ici en texte XPath, celui qu'un auteur
// aurait tapé dans Kobo, et c'est CE TEXTE que garde la définition — jamais la
// logique. Le format `siipi-formulaire/1` ne change pas, le téléphone n'apprend
// rien de nouveau, et un formulaire construit par les menus s'exporte, se rouvre
// dans Kobo et revient dans SIIPI à l'identique. Le contrôle reste celui de F1
// (`lireXlsForm`) : un menu ne peut pas produire ce que le téléversement refuserait.
//
// LA LECTURE INVERSE (`lireLogique`) reconnaît une expression que les menus savent
// dire, même écrite dans Kobo avec d'autres espaces (gouv_id=${gouvernorat}). Elle
// ne réécrit RIEN : l'expression gardée reste le texte de son auteur tant qu'on ne
// change pas le menu. Une expression que les menus ne savent pas dire rend null et
// s'ouvre dans l'éditeur d'expression en texte, contrôlé par le serveur.
//
// AUCUNE FONCTION HORS DU SOUS-ENSEMBLE (cadrage F0 § 3.6). « Nombre de
// répétitions » ne s'écrit pas count(), que le cadrage laisse à une décision
// écrite : il s'écrit sum() sur un compteur (une question calculate qui vaut 1,
// posée dans la répétition), la façon de faire de Kobo, lue par toutes les
// applications.
//
// UNE FONCTION PURE : ni base, ni réseau. La route (formulairesTerrain.routes.ts)
// place l'expression dans la définition et la fait relire par le contrôle de F1.

import { CORRESPONDANCES_FICHIERS } from './xlsform.js';
import type { DefinitionSaisie, NoeudSaisi } from './xlsformEcriture.js';

export type Operateur = '=' | '!=' | '>' | '<' | '>=' | '<=';
export type Valeur = { question: string } | { texte: string } | { nombre: string };

/** Ce que choisit l'auteur dans les menus. Chaque genre ne vit que dans une colonne. */
export type Logique =
  // --- contrainte (la réponse se lit « . »)
  | { genre: 'bornes'; min: string | null; max: string | null }
  | { genre: 'comparaison'; operateur: Operateur; question: string }
  | { genre: 'chiffres'; min: number; max: number }
  // --- calcul
  | { genre: 'copie'; question: string }
  | { genre: 'libelle_choix'; question: string }
  | { genre: 'somme'; questions: string[] }
  | { genre: 'somme_repetition'; question: string }
  | { genre: 'nombre_repetitions'; repetition: string; compteur: string }
  | { genre: 'concatenation'; parties: Array<{ question: string } | { texte: string }> }
  | { genre: 'condition'; question: string; operateur: Operateur | 'coche'; valeur: Valeur; alors: Valeur; sinon: Valeur }
  | { genre: 'valeur_liste'; fichier: string; colonne: string; cle: string; question: string }
  // --- filtre de choix
  | { genre: 'cascade'; conditions: Array<{ colonne: string; valeur: { question: string } | { texte: string } }> };

export type Colonne = 'contrainte' | 'calcul' | 'filtre_choix';
export const GENRES: Readonly<Record<Colonne, ReadonlyArray<Logique['genre']>>> = {
  contrainte: ['bornes', 'comparaison', 'chiffres'],
  calcul: ['copie', 'libelle_choix', 'somme', 'somme_repetition', 'nombre_repetitions', 'concatenation', 'condition', 'valeur_liste'],
  filtre_choix: ['cascade'],
};

/** Un nœud à poser avec l'expression : le compteur d'une répétition, dans cette répétition. */
export type Auxiliaire = { repetition: string; noeud: NoeudSaisi };

// ---------------------------------------------------------------------------
// L'écriture
// ---------------------------------------------------------------------------
const renvoi = (nom: string) => `\${${nom}}`;
function valeurEcrite(v: Valeur): string {
  if ('question' in v) return renvoi(v.question);
  if ('texte' in v) return `'${v.texte}'`;
  return v.nombre;
}

/** La logique, écrite en XLSForm : l'expression, et ce qu'il faut poser avec elle. */
export function ecrireLogique(l: Logique): { expression: string; auxiliaires: Auxiliaire[] } {
  const seule = (expression: string) => ({ expression, auxiliaires: [] as Auxiliaire[] });
  switch (l.genre) {
    case 'bornes':
      return seule([l.min !== null ? `. >= ${l.min}` : null, l.max !== null ? `. <= ${l.max}` : null].filter(Boolean).join(' and '));
    case 'comparaison':
      return seule(`. ${l.operateur} ${renvoi(l.question)}`);
    case 'chiffres':
      return seule(`regex(., '^\\d{${l.min === l.max ? l.min : `${l.min},${l.max}`}}$')`);
    case 'copie':
      return seule(renvoi(l.question));
    case 'libelle_choix':
      return seule(`jr:choice-name(${renvoi(l.question)}, '${renvoi(l.question)}')`);
    case 'somme':
      // coalesce : une réponse laissée vide compte zéro. Sans lui, '' + 3 ne vaut rien
      // dans ODK, et la somme disparaîtrait au premier champ vide.
      return seule(l.questions.map((q) => `coalesce(${renvoi(q)}, 0)`).join(' + '));
    case 'somme_repetition':
      return seule(`sum(${renvoi(l.question)})`);
    case 'nombre_repetitions':
      return {
        expression: `sum(${renvoi(l.compteur)})`,
        auxiliaires: [{ repetition: l.repetition, noeud: { type: 'calculate', nom: l.compteur, calcul: '1' } }],
      };
    case 'concatenation':
      return seule(`concat(${l.parties.map((p) => ('question' in p ? renvoi(p.question) : `'${p.texte}'`)).join(', ')})`);
    case 'condition': {
      const test = l.operateur === 'coche'
        ? `selected(${renvoi(l.question)}, ${valeurEcrite(l.valeur)})`
        : `${renvoi(l.question)} ${l.operateur} ${valeurEcrite(l.valeur)}`;
      return seule(`if(${test}, ${valeurEcrite(l.alors)}, ${valeurEcrite(l.sinon)})`);
    }
    case 'valeur_liste':
      return seule(`pulldata('${l.fichier}', '${l.colonne}', '${l.cle}', ${renvoi(l.question)})`);
    case 'cascade':
      return seule(l.conditions.map((c) => `${c.colonne} = ${valeurEcrite(c.valeur)}`).join(' and '));
  }
}

// ---------------------------------------------------------------------------
// La lecture inverse : une forme canonique, puis des motifs
// ---------------------------------------------------------------------------
// L'expression est découpée en jetons (comme le contrôle de F1), puis réécrite
// jeton par jeton, séparés d'une espace : « gouv_id=${gouvernorat} » et
// « gouv_id = ${gouvernorat} » ont la même forme canonique. Les motifs portent
// sur cette forme, jamais sur le texte brut.
type Jeton = { t: 'chaine' | 'renvoi' | 'nombre' | 'nom' | 'op'; v: string; guillemet?: string };

function decouper(texte: string): Jeton[] | null {
  const jetons: Jeton[] = [];
  let i = 0;
  while (i < texte.length) {
    const c = texte[i];
    if (/\s/.test(c)) { i++; continue; }
    if (c === "'" || c === '"') {
      const fin = texte.indexOf(c, i + 1);
      if (fin < 0) return null;
      jetons.push({ t: 'chaine', v: texte.slice(i + 1, fin), guillemet: c });
      i = fin + 1;
      continue;
    }
    if (c === '$' && texte[i + 1] === '{') {
      const fin = texte.indexOf('}', i);
      if (fin < 0) return null;
      jetons.push({ t: 'renvoi', v: texte.slice(i + 2, fin).trim() });
      i = fin + 1;
      continue;
    }
    const reste = texte.slice(i);
    const nombre = /^\d+(\.\d+)?/.exec(reste);
    if (nombre) { jetons.push({ t: 'nombre', v: nombre[0] }); i += nombre[0].length; continue; }
    const nom = /^[A-Za-z_][A-Za-z0-9_]*(?:[:-][A-Za-z_][A-Za-z0-9_]*)*/.exec(reste);
    if (nom) { jetons.push({ t: 'nom', v: nom[0] }); i += nom[0].length; continue; }
    const op = /^(\.\.|\.|!=|<=|>=|=|<|>|\+|-|\*|\(|\)|,)/.exec(reste);
    if (op) { jetons.push({ t: 'op', v: op[0] }); i += op[0].length; continue; }
    return null;
  }
  return jetons;
}

/** La forme canonique d'une expression ; null si elle ne se découpe pas. */
export function formeCanonique(texte: string): string | null {
  const j = decouper(texte);
  if (!j) return null;
  return j
    .map((x) => {
      if (x.t === 'renvoi') return renvoi(x.v);
      if (x.t === 'chaine') return x.v.includes("'") ? `"${x.v}"` : `'${x.v}'`;
      return x.v;
    })
    .join(' ');
}

const NOM = '[A-Za-z_][A-Za-z0-9_.-]*';
const REN = `\\$\\{(${NOM})\\}`;
const STR = "'([^']*)'";
const NUM = '((?:- )?\\d+(?:\\.\\d+)?)';
const OP = '(=|!=|>=|<=|>|<)';
const VAL = `(?:${REN}|${STR}|${NUM})`;
const ancre = (motif: string) => new RegExp(`^${motif}$`);

function valeurLue(m: RegExpExecArray, a: number): Valeur {
  if (m[a] !== undefined) return { question: m[a] };
  if (m[a + 1] !== undefined) return { texte: m[a + 1] };
  return { nombre: m[a + 2].replace(' ', '') };
}

/** Ce que sait le lecteur du formulaire : pour reconnaître un compteur de répétition. */
export type Contexte = { noeuds: Map<string, { noeud: NoeudSaisi; repetition: string | null; parent: string | null }> };

export function contexteDe(def: Pick<DefinitionSaisie, 'questions'>): Contexte {
  const noeuds: Contexte['noeuds'] = new Map();
  const parcourir = (l: NoeudSaisi[], repetition: string | null, parent: string | null) => {
    for (const q of l) {
      noeuds.set(q.nom, { noeud: q, repetition, parent });
      if (q.enfants) parcourir(q.enfants, q.type === 'repetition' ? q.nom : repetition, q.nom);
    }
  };
  parcourir(def.questions, null, null);
  return { noeuds };
}

/**
 * La logique d'une expression, si les menus savent la dire ; null sinon (elle reste
 * du texte). Garantie : l'écriture de la logique rendue a la même forme canonique
 * que l'expression lue — rouvrir le menu ne change pas ce que le formulaire fait.
 */
export function lireLogique(colonne: Colonne, texte: string | null | undefined, ctx: Contexte): Logique | null {
  if (!texte || !texte.trim()) return null;
  const c = formeCanonique(texte);
  if (c === null) return null;
  const l = reconnaitre(colonne, c, ctx);
  if (!l) return null;
  return formeCanonique(ecrireLogique(l).expression) === c ? l : null;
}

function reconnaitre(colonne: Colonne, c: string, ctx: Contexte): Logique | null {
  let m: RegExpExecArray | null;
  if (colonne === 'contrainte') {
    if ((m = ancre(`\\. >= ${NUM} and \\. <= ${NUM}`).exec(c))) return { genre: 'bornes', min: m[1].replace(' ', ''), max: m[2].replace(' ', '') };
    if ((m = ancre(`\\. >= ${NUM}`).exec(c))) return { genre: 'bornes', min: m[1].replace(' ', ''), max: null };
    if ((m = ancre(`\\. <= ${NUM}`).exec(c))) return { genre: 'bornes', min: null, max: m[1].replace(' ', '') };
    if ((m = ancre(`\\. ${OP} ${REN}`).exec(c))) return { genre: 'comparaison', operateur: m[1] as Operateur, question: m[2] };
    if ((m = ancre(`regex \\( \\. , '\\^\\\\d\\{(\\d+)(?:,(\\d+))?\\}\\$' \\)`).exec(c))) {
      const min = Number(m[1]);
      return { genre: 'chiffres', min, max: m[2] !== undefined ? Number(m[2]) : min };
    }
    return null;
  }
  if (colonne === 'filtre_choix') {
    const COND = `([A-Za-z_][A-Za-z0-9_]*) = (?:${REN}|${STR})`;
    if (!ancre(`${COND}(?: and ${COND})*`).test(c)) return null;
    const conditions = [...c.matchAll(new RegExp(COND, 'g'))].map((x) => ({
      colonne: x[1],
      valeur: x[2] !== undefined ? { question: x[2] } : { texte: x[3] },
    }));
    return { genre: 'cascade', conditions };
  }
  if ((m = ancre(REN).exec(c))) return { genre: 'copie', question: m[1] };
  if ((m = ancre(`jr:choice-name \\( ${REN} , '\\$\\{(${NOM})\\}' \\)`).exec(c)) && m[1] === m[2]) return { genre: 'libelle_choix', question: m[1] };
  if (ancre(`coalesce \\( ${REN} , 0 \\)(?: \\+ coalesce \\( ${REN} , 0 \\))+`).test(c)) {
    return { genre: 'somme', questions: [...c.matchAll(new RegExp(REN, 'g'))].map((x) => x[1]) };
  }
  if ((m = ancre(`sum \\( ${REN} \\)`).exec(c))) {
    const lu = ctx.noeuds.get(m[1]);
    // Un compteur : une question calculate qui vaut 1, posée dans une répétition.
    if (lu && lu.repetition && lu.noeud.type === 'calculate' && (lu.noeud.calcul ?? '').trim() === '1') {
      return { genre: 'nombre_repetitions', repetition: lu.repetition, compteur: m[1] };
    }
    return { genre: 'somme_repetition', question: m[1] };
  }
  if (ancre(`concat \\( (?:${REN}|${STR})(?: , (?:${REN}|${STR}))+ \\)`).test(c)) {
    const parties = [...c.matchAll(new RegExp(`${REN}|${STR}`, 'g'))].map((x) => (x[1] !== undefined ? { question: x[1] } : { texte: x[2] }));
    return { genre: 'concatenation', parties };
  }
  if ((m = ancre(`if \\( ${REN} ${OP} ${VAL} , ${VAL} , ${VAL} \\)`).exec(c))) {
    return { genre: 'condition', question: m[1], operateur: m[2] as Operateur, valeur: valeurLue(m, 3), alors: valeurLue(m, 6), sinon: valeurLue(m, 9) };
  }
  if ((m = ancre(`if \\( selected \\( ${REN} , ${STR} \\) , ${VAL} , ${VAL} \\)`).exec(c))) {
    return { genre: 'condition', question: m[1], operateur: 'coche', valeur: { texte: m[2] }, alors: valeurLue(m, 3), sinon: valeurLue(m, 6) };
  }
  if ((m = ancre(`pulldata \\( ${STR} , ${STR} , ${STR} , ${REN} \\)`).exec(c))) {
    return { genre: 'valeur_liste', fichier: m[1], colonne: m[2], cle: m[3], question: m[4] };
  }
  return null;
}

/** Pour chaque question, la logique de chacune de ses expressions (null : du texte). */
export function lireLogiques(def: Pick<DefinitionSaisie, 'questions'>): Record<string, Partial<Record<Colonne, Logique | null>>> {
  const ctx = contexteDe(def);
  const sortie: Record<string, Partial<Record<Colonne, Logique | null>>> = {};
  for (const [nom, { noeud }] of ctx.noeuds) {
    const l: Partial<Record<Colonne, Logique | null>> = {};
    if (noeud.contrainte) l.contrainte = lireLogique('contrainte', noeud.contrainte, ctx);
    if (noeud.calcul) l.calcul = lireLogique('calcul', noeud.calcul, ctx);
    if (noeud.filtre_choix) l.filtre_choix = lireLogique('filtre_choix', noeud.filtre_choix, ctx);
    if (Object.keys(l).length) sortie[nom] = l;
  }
  return sortie;
}

// ---------------------------------------------------------------------------
// Ce que le contrôle de F1 ne sait pas : le sens d'un menu dans CE formulaire
// ---------------------------------------------------------------------------
// Le contrôle de F1 juge une expression seule (fonctions, renvois, fichiers). Un
// menu dit plus : « des bornes » sur une question de texte, une cascade sur une
// colonne que la liste n'a pas, une somme d'une question qui n'est pas un nombre
// seraient acceptées par F1 et ne feraient pas ce que l'auteur a choisi.
const NUMERIQUES = new Set(['integer', 'decimal', 'calculate']);
const SAISIES = new Set(['text', 'integer', 'decimal', 'date', 'datetime', 'select_one', 'select_multiple', 'select_one_from_file', 'geopoint']);
const CHOIX = new Set(['select_one', 'select_multiple', 'select_one_from_file']);
const ORDRES = new Set(['<', '>', '<=', '>=']);
/** Ce qui s'ordonne : un nombre (un calcul compte pour un nombre, comme dans une somme) ou une date. */
const familleOrdonnee = (type: string): 'nombre' | 'date' | null =>
  NUMERIQUES.has(type) ? 'nombre' : type === 'date' || type === 'datetime' ? 'date' : null;

/** Les colonnes d'une liste de choix ou d'un fichier servi, telles qu'un filtre les nomme. */
function colonnesDe(q: NoeudSaisi, def: Pick<DefinitionSaisie, 'listes'>): string[] {
  if (q.type === 'select_one_from_file') {
    const base = (q.fichier ?? (q.liste_siipi ? `${q.liste_siipi}.csv` : '')).replace(/\.csv$/i, '');
    return Object.keys(CORRESPONDANCES_FICHIERS[base]?.colonnes ?? {});
  }
  const choix = q.liste ? def.listes?.[q.liste] ?? [] : [];
  return ['name', ...new Set(choix.flatMap((c) => Object.keys(c.colonnes ?? {})))];
}

/**
 * Les refus d'un menu, en mots : la question qui reçoit l'expression, et la logique
 * choisie. Vide si la logique a un sens dans ce formulaire.
 */
/**
 * La colonne a-t-elle un sens sur cette question ? Un calcul sur une question
 * « Calcul », une contrainte sur une réponse saisie, un filtre sur une question à
 * choix. Pour les menus ET pour le texte : écrite à la main, une cascade sur une
 * question texte serait acceptée par F1 et ne filtrerait rien.
 */
export function verifierColonne(colonne: Colonne, cible: string, def: Pick<DefinitionSaisie, 'questions'>): string[] {
  const ici = contexteDe(def).noeuds.get(cible);
  if (!ici) return [`La question ${cible} n’existe pas dans le formulaire.`];
  const q = ici.noeud;
  if (colonne === 'calcul' && q.type !== 'calculate') return [`Un calcul se pose sur une question « Calcul » (calculate) ; ${cible} est une question ${q.type}.`];
  if (colonne === 'contrainte' && !SAISIES.has(q.type)) return [`Une contrainte porte sur une réponse saisie ; ${cible} (${q.type}) n’en reçoit pas.`];
  if (colonne === 'filtre_choix' && !CHOIX.has(q.type)) return [`Un filtre de choix porte sur une question à choix ; ${cible} est une question ${q.type}.`];
  return [];
}

/**
 * Les refus d'une expression écrite en texte (utilisateurs avancés), avant le
 * contrôle de F1 : la colonne sur cette question ; un calcul qui se lit lui-même
 * (un cycle) ; et, quand les menus savent dire l'expression, les refus du menu —
 * écrire « . > ${n1} » à la main sur n1 n'en fait pas une comparaison sensée.
 */
export function verifierTexte(colonne: Colonne, cible: string, expression: string, def: Pick<DefinitionSaisie, 'questions' | 'listes'>): string[] {
  const fautes = verifierColonne(colonne, cible, def);
  if (fautes.length || !expression.trim()) return fautes;
  const j = decouper(expression);
  if (colonne === 'calcul' && j?.some((x) => x.t === 'renvoi' && x.v === cible)) {
    return [`Un calcul ne se lit pas lui-même : \${${cible}} dans le calcul de ${cible} ferait un cycle.`];
  }
  const l = lireLogique(colonne, expression, contexteDe(def));
  return l ? verifierLogique(colonne, cible, l, def) : [];
}

export function verifierLogique(colonne: Colonne, cible: string, l: Logique, def: Pick<DefinitionSaisie, 'questions' | 'listes'>): string[] {
  const ctx = contexteDe(def);
  const fautes: string[] = [];
  const ici = ctx.noeuds.get(cible);
  if (!ici) return [`La question ${cible} n’existe pas dans le formulaire.`];
  const q = ici.noeud;
  if (!GENRES[colonne].includes(l.genre)) return [`Le menu « ${l.genre} » ne s’emploie pas dans ${colonne}.`];
  const colonneRefusee = verifierColonne(colonne, cible, def);
  if (colonneRefusee.length) return colonneRefusee;

  const autre = (nom: string, role: string) => {
    const x = ctx.noeuds.get(nom);
    if (!x) fautes.push(`${role} : la question ${nom} n’existe pas dans le formulaire.`);
    else if (nom === cible) fautes.push(`${role} : ${cible} ne se désigne pas elle-même.`);
    return x ?? null;
  };
  // Une question d'une répétition ne se lit, une à une, que depuis cette répétition.
  const lisibleDepuisCible = (nom: string, role: string) => {
    const x = autre(nom, role);
    if (x && x.repetition && x.repetition !== ici.repetition) {
      fautes.push(`${role} : ${nom} est dans la répétition ${x.repetition} ; hors d’elle, elle ne se lit que par une somme (« somme d’une répétition »).`);
    }
    return x;
  };
  const nombre = (v: string | null) => v === null || /^-?\d+(\.\d+)?$/.test(v);

  switch (l.genre) {
    case 'bornes':
      if (q.type !== 'integer' && q.type !== 'decimal') fautes.push(`Des bornes portent sur un nombre ; ${cible} est une question ${q.type}.`);
      if (l.min === null && l.max === null) fautes.push('Donnez un minimum, un maximum, ou les deux.');
      if (!nombre(l.min) || !nombre(l.max)) fautes.push('Les bornes sont des nombres (12, 0.5, -3).');
      else if (l.min !== null && l.max !== null && Number(l.min) > Number(l.max)) fautes.push(`Le minimum (${l.min}) dépasse le maximum (${l.max}).`);
      break;
    case 'comparaison': {
      const x = lisibleDepuisCible(l.question, 'Comparaison');
      const familles = (t: string) => (t === 'integer' || t === 'decimal' || t === 'calculate' ? 'nombre' : t === 'date' || t === 'datetime' ? t : null);
      if (familles(q.type) === null) fautes.push(`Une comparaison porte sur un nombre ou une date ; ${cible} est une question ${q.type}.`);
      else if (x && familles(x.noeud.type) !== familles(q.type)) fautes.push(`${cible} (${q.type}) ne se compare pas à ${l.question} (${x.noeud.type}).`);
      break;
    }
    case 'chiffres':
      // Sur un texte seulement : un entier perd son zéro de tête (012345 devient 12345,
      // cinq chiffres) et porte un signe moins, et l'expression refuserait une réponse juste.
      if (q.type !== 'text') fautes.push(`Un nombre de chiffres porte sur une question texte (un code comme 012345 garde son zéro) ; ${cible} est une question ${q.type}.`);
      if (!Number.isInteger(l.min) || !Number.isInteger(l.max) || l.min < 1 || l.max > 30 || l.min > l.max) fautes.push('Le nombre de chiffres va de 1 à 30, le minimum avant le maximum.');
      break;
    case 'copie':
    case 'libelle_choix': {
      const x = lisibleDepuisCible(l.question, l.genre === 'copie' ? 'Copie' : 'Libellé d’un choix');
      if (x && l.genre === 'libelle_choix' && x.noeud.type !== 'select_one' && x.noeud.type !== 'select_multiple') {
        fautes.push(`Le libellé d’un choix se lit sur une question à choix d’une liste du formulaire ; ${l.question} est une question ${x.noeud.type}.`);
      }
      break;
    }
    case 'somme':
      if (l.questions.length < 2) fautes.push('Une somme additionne au moins deux questions.');
      if (new Set(l.questions).size !== l.questions.length) fautes.push('Une question n’entre qu’une fois dans la somme.');
      for (const n of l.questions) {
        const x = lisibleDepuisCible(n, 'Somme');
        if (x && !NUMERIQUES.has(x.noeud.type)) fautes.push(`Somme : ${n} est une question ${x.noeud.type}, pas un nombre.`);
      }
      break;
    case 'somme_repetition': {
      const x = autre(l.question, 'Somme d’une répétition');
      if (x && !x.repetition) fautes.push(`Somme d’une répétition : ${l.question} n’est dans aucune répétition. Employez « somme ».`);
      else if (x && x.repetition === ici.repetition) fautes.push(`Somme d’une répétition : ${cible} est dans la même répétition que ${l.question} ; posez le calcul hors de ${x.repetition}.`);
      if (x && !NUMERIQUES.has(x.noeud.type)) fautes.push(`Somme d’une répétition : ${l.question} est une question ${x.noeud.type}, pas un nombre.`);
      break;
    }
    case 'nombre_repetitions': {
      const r = ctx.noeuds.get(l.repetition);
      if (!r || r.noeud.type !== 'repetition') fautes.push(`Nombre de répétitions : ${l.repetition} n’est pas une répétition du formulaire.`);
      else if (ici.repetition === l.repetition) fautes.push(`Nombre de répétitions : ${cible} est dans ${l.repetition} ; posez le calcul hors d’elle.`);
      if (!/^[A-Za-z_][A-Za-z0-9_]{0,99}$/.test(l.compteur)) fautes.push('Le compteur porte un nom sans espace (lettres, chiffres, _).');
      const c = ctx.noeuds.get(l.compteur);
      if (c && !(c.noeud.type === 'calculate' && c.repetition === l.repetition && (c.noeud.calcul ?? '').trim() === '1')) {
        fautes.push(`Le nom ${l.compteur} est déjà pris par une autre question : choisissez un autre nom de compteur.`);
      }
      break;
    }
    case 'concatenation':
      if (l.parties.length < 2 || l.parties.length > 10) fautes.push('Un assemblage de textes compte de 2 à 10 morceaux.');
      for (const p of l.parties) if ('question' in p) lisibleDepuisCible(p.question, 'Assemblage');
      break;
    case 'condition': {
      const x = lisibleDepuisCible(l.question, 'Condition');
      if (x && l.operateur === 'coche' && x.noeud.type !== 'select_multiple') fautes.push(`« a coché » se dit d’un choix multiple ; ${l.question} est une question ${x.noeud.type}.`);
      const valeurs = [l.valeur, l.alors, l.sinon].map((v) => ('question' in v ? lisibleDepuisCible(v.question, 'Condition') : null));
      // Plus grand, plus petit : entre deux nombres ou entre deux dates. « texte > 'abc' »
      // ne compare rien de sensé sur le téléphone (XPath y ramène les deux à des nombres).
      if (x && ORDRES.has(l.operateur)) {
        const v = l.valeur;
        const fq = familleOrdonnee(x.noeud.type);
        const fv = 'question' in v ? (valeurs[0] ? familleOrdonnee(valeurs[0].noeud.type) : fq) : 'nombre' in v ? 'nombre' : /^\d{4}-\d{2}-\d{2}$/.test(v.texte) ? 'date' : null;
        if (fq === null) fautes.push(`Condition : « ${l.operateur} » compare deux nombres ou deux dates ; ${l.question} est une question ${x.noeud.type}. Employez = ou ≠.`);
        else if (fv !== fq) fautes.push(`Condition : ${l.question} (${fq === 'nombre' ? 'un nombre' : 'une date'}) se compare à ${fq === 'nombre' ? 'un nombre' : 'une date (AAAA-MM-JJ)'} ou à une question du même genre.`);
      }
      break;
    }
    case 'valeur_liste': {
      const f = CORRESPONDANCES_FICHIERS[l.fichier];
      if (!f) {
        // La liste du personnel porte des noms d'agents : elle n'est jamais servie, et le dire
        // avec le point ouvert évite qu'on la croie seulement oubliée.
        const personnel = /^(siipi_)?personnel$/.test(l.fichier) ? ' : elle porte des noms d’agents (DECISIONS_2026-11-12.md § 3, point ouvert 2, non tranché)' : '';
        fautes.push(`La liste ${l.fichier} n’est pas servie par SIIPI${personnel}. Listes : ${Object.keys(CORRESPONDANCES_FICHIERS).join(', ')}.`);
        break;
      }
      for (const col of [l.colonne, l.cle]) if (!Object.hasOwn(f.colonnes, col)) fautes.push(`La liste ${l.fichier} n’a pas de colonne ${col}. Colonnes : ${Object.keys(f.colonnes).join(', ')}.`);
      const x = lisibleDepuisCible(l.question, 'Valeur d’une liste');
      if (x && x.noeud.type !== 'select_one_from_file') fautes.push(`La valeur d’une liste se lit d’après une question qui choisit dans cette liste ; ${l.question} est une question ${x.noeud.type}.`);
      else if (x) {
        const base = (x.noeud.fichier ?? `${x.noeud.liste_siipi ?? ''}.csv`).replace(/\.csv$/i, '');
        if (CORRESPONDANCES_FICHIERS[base]?.liste !== f.liste) fautes.push(`${l.question} choisit dans ${base}.csv, pas dans ${l.fichier}.`);
      }
      break;
    }
    case 'cascade': {
      if (l.conditions.length < 1 || l.conditions.length > 5) fautes.push('Un filtre compte de 1 à 5 conditions.');
      const colonnes = colonnesDe(q, def);
      for (const c of l.conditions) {
        if (!colonnes.includes(c.colonne)) {
          fautes.push(`La liste de ${cible} n’a pas de colonne ${c.colonne}. Colonnes : ${colonnes.join(', ')}${q.type === 'select_one_from_file' ? '' : ' (ajoutez une colonne aux choix de la liste)'}.`);
        }
        if ('question' in c.valeur) lisibleDepuisCible(c.valeur.question, 'Filtre');
      }
      break;
    }
  }
  return fautes;
}
