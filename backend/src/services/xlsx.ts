// Lecture d'un classeur Excel (.xlsx), sans bibliothèque supplémentaire (jalon G,
// lot G2b) : un .xlsx est une archive zip de fichiers XML, que `zip.ts` ouvre et
// `fast-xml-parser` lit.
//
// ON NE LIT QUE CE QU'UNE LISTE PORTE : la première feuille, ses cellules en
// texte, en nombre ou en booléen. Une formule rend sa dernière valeur calculée,
// telle qu'Excel l'a enregistrée ; SIIPI ne recalcule rien. Une date reste le
// nombre qu'Excel garde ; deviner qu'un nombre est une date d'après son format
// d'affichage serait une conversion silencieuse. Seul l'import qui DÉCLARE une
// colonne de dates (les levées Kobo, G5a) convertit ce numéro, explicitement, et
// il lui faut savoir depuis quand le classeur compte ses jours : `calendrier1904`.
//
// UN CLASSEUR SE MÉFIE DE LUI-MÊME, comme toute archive : `zip.ts` plafonne le
// nombre d'entrées et la taille décompressée, et l'on plafonne ici les lignes et
// les colonnes avant d'allouer quoi que ce soit.

import { XMLParser } from 'fast-xml-parser';
import { ErreurZip, estZip, lireZip } from './zip.js';

export class ErreurXlsx extends Error {}

const MAX_LIGNES = 20_000;
const MAX_COLONNES = 200;

const lecteur = new XMLParser({
  ignoreAttributes: false,
  attributeNamePrefix: '@',
  // Certains générateurs (OpenXML SDK, exports .NET) préfixent chaque balise
  // (« x:row ») : le préfixe n'a pas de sens ici, on le retire.
  removeNSPrefix: true,
  parseTagValue: false,
  parseAttributeValue: false,
  trimValues: false,
  // Une feuille d'une seule ligne, une ligne d'une seule cellule restent des listes.
  isArray: (nom) => ['sheet', 'Relationship', 'si', 'r', 'row', 'c'].includes(nom),
});

type Noeud = Record<string, unknown>;

/** Le texte d'un nœud XML, qu'il soit une chaîne, `{ '#text': … }` ou absent. */
function texte(n: unknown): string {
  if (n == null) return '';
  if (typeof n === 'string' || typeof n === 'number' || typeof n === 'boolean') return String(n);
  const o = n as Noeud;
  return o['#text'] != null ? String(o['#text']) : '';
}

/** Une chaîne partagée : `<t>` simple, ou suite de `<r><t>` (texte mis en forme). Les annotations phonétiques sont ignorées. */
function chainePartagee(si: Noeud): string {
  if (si.t != null) return texte(si.t);
  return ((si.r as Noeud[] | undefined) ?? []).map((r) => texte(r.t)).join('');
}

/** « C12 » → 2 (colonne C, comptée depuis 0). */
function indiceColonne(reference: string): number {
  const lettres = /^([A-Z]+)/.exec(reference)?.[1];
  if (!lettres) return -1;
  let n = 0;
  for (const l of lettres) n = n * 26 + (l.charCodeAt(0) - 64);
  return n - 1;
}

function entree(entrees: Map<string, Buffer>, nom: string): string | null {
  const b = entrees.get(nom.replace(/^\/+/, ''));
  return b ? b.toString('utf-8') : null;
}

export const estXlsx = (octets: Buffer) => estZip(octets);

type Rangee = { cellules: string[]; ligne: number; numeriques: boolean[] };
type Classeur = {
  feuilles: Array<{ nom: string; chemin: string }>;
  entrees: Map<string, Buffer>;
  partagees: string[];
  calendrier1904: boolean;
};

/** Le classeur ouvert : ses feuilles dans l'ordre du classeur, chacune avec le chemin que sa relation nomme. */
function ouvrirClasseur(octets: Buffer): Classeur {
  let fichiers;
  try {
    fichiers = lireZip(octets);
  } catch (err) {
    throw new ErreurXlsx(err instanceof ErreurZip ? `Classeur illisible : ${err.message}` : 'Classeur illisible.');
  }
  const entrees = new Map(fichiers.map((f) => [f.nom.replace(/^\/+/, ''), f.donnees]));

  const classeur = entree(entrees, 'xl/workbook.xml');
  if (!classeur) throw new ErreurXlsx("Ce fichier n'est pas un classeur Excel (.xlsx) : enregistrez-le au format Excel ou en CSV.");
  const racine = (lecteur.parse(classeur) as Noeud).workbook as Noeud | undefined;
  const feuillesXml = racine?.sheets as Noeud | undefined;
  // Excel ancien pour Mac compte depuis 1904 : le même numéro y tombe quatre ans et un jour plus tard.
  const date1904 = String(((racine?.workbookPr as Noeud | undefined) ?? {})['@date1904'] ?? '').toLowerCase();
  const calendrier1904 = date1904 === '1' || date1904 === 'true';
  const liste = (feuillesXml?.sheet as Noeud[] | undefined) ?? [];
  if (liste.length === 0) throw new ErreurXlsx('Le classeur ne contient aucune feuille.');

  // Une feuille se trouve par la relation que le classeur nomme, pas par son
  // numéro : une feuille supprimée puis recréée s'appelle « sheet3.xml ».
  let cheminTextes = 'xl/sharedStrings.xml';
  const relations = entree(entrees, 'xl/_rels/workbook.xml.rels');
  const versChemin = (cible: string) => (cible.startsWith('/') ? cible.slice(1) : `xl/${cible.replace(/^\.\//, '')}`);
  const liens = relations
    ? ((((lecteur.parse(relations) as Noeud).Relationships as Noeud | undefined)?.Relationship as Noeud[] | undefined) ?? [])
    : [];
  // Les textes partagés se trouvent eux aussi par leur relation, pas par leur nom habituel.
  const textes = liens.find((r) => String(r['@Type'] ?? '').endsWith('/sharedStrings'));
  if (textes?.['@Target']) cheminTextes = versChemin(String(textes['@Target']));

  const feuilles = liste.map((f, i) => {
    // « r:id » devient « id » une fois les préfixes retirés.
    const idRelation = String(f['@id'] ?? f['@r:id'] ?? '');
    const liee = idRelation ? liens.find((r) => r['@Id'] === idRelation) : undefined;
    return { nom: String(f['@name'] ?? ''), chemin: liee?.['@Target'] ? versChemin(String(liee['@Target'])) : `xl/worksheets/sheet${i + 1}.xml` };
  });

  const partagees: string[] = [];
  const sst = entree(entrees, cheminTextes) ?? entree(entrees, 'xl/sharedStrings.xml');
  if (sst) {
    for (const si of (((lecteur.parse(sst) as Noeud).sst as Noeud | undefined)?.si as Noeud[] | undefined) ?? []) partagees.push(chainePartagee(si));
  }
  return { feuilles, entrees, partagees, calendrier1904 };
}

function lireRangees(c: Classeur, chemin: string): Rangee[] {
  const feuille = entree(c.entrees, chemin);
  if (feuille == null) throw new ErreurXlsx('Une feuille du classeur est introuvable.');
  const lignesXml = ((((lecteur.parse(feuille) as Noeud).worksheet as Noeud | undefined)?.sheetData as Noeud | undefined)?.row as
    | Noeud[]
    | undefined) ?? [];
  if (lignesXml.length > MAX_LIGNES) throw new ErreurXlsx(`La feuille compte ${lignesXml.length} lignes : ${MAX_LIGNES} au plus.`);

  const rangees: Rangee[] = [];
  let numero = 0;
  for (const ligne of lignesXml) {
    // Le numéro du tableur (« r »), qui compte les lignes vides qu'Excel n'écrit pas.
    numero = Number(ligne['@r']) > numero ? Number(ligne['@r']) : numero + 1;
    const valeurs: string[] = [];
    // Une cellule numérique d'Excel n'a jamais de séparateur de milliers : « 2.375 »
    // y vaut 2,375 sans ambiguïté, alors que le même texte, dans un CSV, ne se lit pas.
    const numeriques: boolean[] = [];
    let suivante = 0;
    for (const cel of (ligne.c as Noeud[] | undefined) ?? []) {
      const ref = String(cel['@r'] ?? '');
      const i = ref ? indiceColonne(ref) : suivante;
      suivante = i + 1;
      if (i < 0 || i >= MAX_COLONNES) continue;
      const type = String(cel['@t'] ?? 'n');
      let v: string;
      if (type === 's') v = c.partagees[Number(texte(cel.v))] ?? '';
      else if (type === 'inlineStr') v = chainePartagee((cel.is as Noeud | undefined) ?? {});
      else if (type === 'b') v = texte(cel.v) === '1' ? 'oui' : 'non';
      else if (type === 'e') v = '';
      else v = texte(cel.v);
      while (valeurs.length < i) valeurs.push('');
      valeurs[i] = v;
      numeriques[i] = type === 'n' && v.trim() !== '';
    }
    if (valeurs.some((v) => v.trim() !== '')) rangees.push({ cellules: valeurs, ligne: numero, numeriques });
  }
  return rangees;
}

/**
 * Les rangées de la première feuille, en texte. `feuille` nomme la feuille lue ;
 * `autresFeuilles` dit combien ont été laissées, pour que l'écran le dise.
 */
export function lireXlsx(octets: Buffer): { rangees: Rangee[]; feuille: string; autresFeuilles: number; calendrier1904: boolean } {
  const c = ouvrirClasseur(octets);
  const premiere = c.feuilles[0];
  return {
    rangees: lireRangees(c, premiere.chemin),
    feuille: premiere.nom,
    autresFeuilles: c.feuilles.length - 1,
    calendrier1904: c.calendrier1904,
  };
}

/**
 * Toutes les feuilles, par leur nom (jalon F, F1 : un XLSForm porte ses questions,
 * ses choix et ses réglages sur trois feuilles nommées). Une case booléenne se lit
 * « oui » ou « non », comme dans `lireXlsx`.
 */
export function lireFeuillesXlsx(octets: Buffer): Array<{ nom: string; rangees: Rangee[] }> {
  const c = ouvrirClasseur(octets);
  return c.feuilles.map((f) => ({ nom: f.nom, rangees: lireRangees(c, f.chemin) }));
}
