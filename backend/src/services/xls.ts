// Lecture d'un classeur Excel 97-2003 (.xls), sans bibliothèque supplémentaire
// (décision du 30/11/2026, partie 2 : un agent de terrain importe un XLSForm depuis
// son téléphone, et le tableur qu'il a sous la main l'enregistre souvent en .xls).
//
// UN .xls EST UN FLUX BIFF8 DANS UN CONTENEUR CFB (OLE2) : le conteneur est un petit
// système de fichiers (secteurs, table d'allocation, répertoire) ; le flux
// « Workbook » est une suite d'enregistrements [type, longueur, données]. On ne lit
// que ce qu'un XLSForm porte : les feuilles (BOUNDSHEET), leurs cellules de texte
// (SST + LABELSST, LABEL), de nombre (NUMBER, RK, MULRK), de booléen (BOOLERR) et
// les formules par leur dernière valeur calculée (FORMULA, STRING). SIIPI ne
// recalcule rien, comme pour le .xlsx.
//
// LA MÊME STRUCTURE QUE `xlsx.ts` : des feuilles nommées, des rangées numérotées
// comme dans le tableur, des cellules en texte et le marqueur « numérique ». Un
// booléen se lit « oui » ou « non », une erreur se lit vide, un nombre s'écrit sous
// sa forme la plus courte (« 1 », « 0.5 »), comme Excel l'écrit dans un .xlsx.
// `lireXlsForm` lit ainsi un .xls sans savoir d'où viennent ses feuilles.
//
// UN FICHIER SE MÉFIE DE LUI-MÊME : chaque chaîne de secteurs est bornée et
// protégée contre les boucles, chaque lecture contre le débordement ; les lignes
// et les colonnes sont plafonnées comme dans `xlsx.ts`. Un classeur chiffré
// (FILEPASS, ou un .xlsx protégé par mot de passe, qui est lui aussi un conteneur
// CFB) est refusé en le nommant : SIIPI ne demande jamais un mot de passe.

export class ErreurXls extends Error {}

const SIGNATURE_CFB = Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
const FIN_DE_CHAINE = 0xfffffffe;
const SECTEUR_LIBRE = 0xffffffff;
const MAX_LIGNES = 20_000;
const MAX_COLONNES = 200;
// Un XLSForm a trois feuilles ; un classeur ordinaire, quelques dizaines. Au-delà,
// le fichier n'est pas un formulaire, et chaque feuille déclarée coûte une lecture.
const MAX_FEUILLES = 255;
// Un XLSForm tient en quelques centaines de Ko ; le plafond des routes est de 8 Mo.
const MAX_FLUX = 16 * 1024 * 1024;

/** Les octets commencent par la signature d'un conteneur CFB (OLE2) : D0 CF 11 E0 A1 B1 1A E1. */
export const estCfb = (octets: Buffer) => octets.length >= 8 && octets.subarray(0, 8).equals(SIGNATURE_CFB);

const illisible = (detail: string) =>
  new ErreurXls(`Classeur Excel 97-2003 (.xls) illisible : ${detail}. Ouvrez-le dans le tableur et enregistrez-le de nouveau (.xls ou .xlsx).`);

// ---------------------------------------------------------------------------
// Le conteneur CFB
// ---------------------------------------------------------------------------
type Entree = { nom: string; type: number; debut: number; taille: number };

/** Les flux du conteneur, par nom (en minuscules), lus en entier. */
function ouvrirCfb(octets: Buffer): Map<string, () => Buffer> {
  if (octets.length < 512) throw illisible('le fichier est tronqué');
  const decalageSecteur = octets.readUInt16LE(0x1e);
  const decalageMini = octets.readUInt16LE(0x20);
  if (decalageSecteur !== 9 && decalageSecteur !== 12) throw illisible('taille de secteur inconnue');
  if (decalageMini !== 6) throw illisible('taille de mini-secteur inconnue');
  const tailleSecteur = 1 << decalageSecteur;
  const tailleMini = 1 << decalageMini;
  const nbSecteursFat = octets.readUInt32LE(0x2c);
  const premierRepertoire = octets.readUInt32LE(0x30);
  const seuilMini = octets.readUInt32LE(0x38);
  const premierMiniFat = octets.readUInt32LE(0x3c);
  const premierDifat = octets.readUInt32LE(0x44);
  const nbDifat = octets.readUInt32LE(0x48);
  const nbSecteurs = Math.floor((octets.length - tailleSecteur) / tailleSecteur) + (octets.length % tailleSecteur ? 1 : 0);
  if (nbSecteursFat === 0 || nbSecteursFat > nbSecteurs + 1) throw illisible('table d’allocation incohérente');

  const secteur = (n: number): Buffer => {
    const debut = (n + 1) * tailleSecteur;
    if (n >= nbSecteurs || debut >= octets.length) throw illisible(`secteur ${n} hors du fichier`);
    const fin = Math.min(debut + tailleSecteur, octets.length);
    // Un dernier secteur tronqué est complété de zéros, comme le font les lecteurs usuels.
    return fin - debut === tailleSecteur ? octets.subarray(debut, fin) : Buffer.concat([octets.subarray(debut, fin), Buffer.alloc(tailleSecteur - (fin - debut))]);
  };

  // Les secteurs de la table d'allocation : 109 dans l'en-tête, la suite dans la DIFAT.
  const secteursFat: number[] = [];
  for (let i = 0; i < 109 && secteursFat.length < nbSecteursFat; i++) secteursFat.push(octets.readUInt32LE(0x4c + 4 * i));
  let d = premierDifat;
  const vusDifat = new Set<number>();
  for (let k = 0; k < nbDifat && secteursFat.length < nbSecteursFat; k++) {
    if (d === FIN_DE_CHAINE || d === SECTEUR_LIBRE || vusDifat.has(d)) throw illisible('chaîne DIFAT rompue');
    vusDifat.add(d);
    const s = secteur(d);
    const parSecteur = tailleSecteur / 4 - 1;
    for (let i = 0; i < parSecteur && secteursFat.length < nbSecteursFat; i++) secteursFat.push(s.readUInt32LE(4 * i));
    d = s.readUInt32LE(4 * parSecteur);
  }
  if (secteursFat.length < nbSecteursFat) throw illisible('table d’allocation incomplète');
  const fat = new Uint32Array(secteursFat.length * (tailleSecteur / 4));
  secteursFat.forEach((n, i) => {
    const s = secteur(n);
    for (let j = 0; j < tailleSecteur / 4; j++) fat[i * (tailleSecteur / 4) + j] = s.readUInt32LE(4 * j);
  });

  /** Une chaîne de secteurs, protégée contre les boucles et bornée. */
  const chaine = (premier: number, table: Uint32Array, limite: number): number[] => {
    const l: number[] = [];
    const vus = new Set<number>();
    for (let n = premier; n !== FIN_DE_CHAINE; n = table[n]) {
      if (n === SECTEUR_LIBRE || n >= table.length || vus.has(n)) throw illisible('chaîne de secteurs rompue');
      vus.add(n);
      l.push(n);
      if (l.length > limite) throw illisible('flux trop long');
    }
    return l;
  };
  const limiteSecteurs = Math.ceil(MAX_FLUX / tailleSecteur) + 1;
  const lireChaine = (premier: number, taille?: number) => {
    const b = Buffer.concat(chaine(premier, fat, limiteSecteurs).map(secteur));
    if (taille !== undefined && taille > b.length) throw illisible('flux plus court que sa taille déclarée');
    return taille === undefined ? b : b.subarray(0, taille);
  };

  // Le répertoire : des entrées de 128 octets.
  const repertoire = lireChaine(premierRepertoire);
  const entrees: Entree[] = [];
  for (let o = 0; o + 128 <= repertoire.length; o += 128) {
    const longueurNom = repertoire.readUInt16LE(o + 64);
    const type = repertoire[o + 66];
    if (type === 0) continue;
    const nom = repertoire.subarray(o, o + Math.max(0, Math.min(64, longueurNom) - 2)).toString('utf16le');
    // Les tailles au-delà de 4 Go (mot haut) n'ont pas de sens ici.
    const taille = repertoire.readUInt32LE(o + 120);
    if (repertoire.readUInt32LE(o + 124) !== 0 && decalageSecteur === 12) throw illisible('flux de plus de 4 Go');
    entrees.push({ nom, type, debut: repertoire.readUInt32LE(o + 116), taille });
  }
  const racine = entrees.find((e) => e.type === 5);
  if (!racine) throw illisible('répertoire sans racine');

  // Les petits flux vivent dans le mini-flux de la racine, découpé en mini-secteurs de 64 octets.
  let miniFlux: Buffer | null = null;
  let miniFat: Uint32Array | null = null;
  const lirePetit = (e: Entree): Buffer => {
    if (!miniFlux || !miniFat) {
      miniFlux = racine.debut === FIN_DE_CHAINE ? Buffer.alloc(0) : lireChaine(racine.debut, Math.min(racine.taille, MAX_FLUX));
      const mf = premierMiniFat === FIN_DE_CHAINE ? Buffer.alloc(0) : lireChaine(premierMiniFat);
      miniFat = new Uint32Array(mf.length / 4);
      for (let i = 0; i < miniFat.length; i++) miniFat[i] = mf.readUInt32LE(4 * i);
    }
    const flux = miniFlux as Buffer;
    const morceaux = chaine(e.debut, miniFat as Uint32Array, Math.ceil(MAX_FLUX / tailleMini) + 1).map((n) => {
      const debut = n * tailleMini;
      if (debut + tailleMini > flux.length) throw illisible('mini-secteur hors du mini-flux');
      return flux.subarray(debut, debut + tailleMini);
    });
    const b = Buffer.concat(morceaux);
    if (e.taille > b.length) throw illisible('flux plus court que sa taille déclarée');
    return b.subarray(0, e.taille);
  };

  const flux = new Map<string, () => Buffer>();
  for (const e of entrees) {
    if (e.type !== 2) continue;
    if (e.taille > MAX_FLUX) throw illisible(`le flux « ${e.nom} » dépasse ${MAX_FLUX / 1024 / 1024} Mo`);
    flux.set(e.nom.toLowerCase(), () => (e.taille < seuilMini ? lirePetit(e) : lireChaine(e.debut, e.taille)));
  }
  return flux;
}

// ---------------------------------------------------------------------------
// Le flux BIFF8
// ---------------------------------------------------------------------------
type Enregistrement = { type: number; donnees: Buffer; position: number };

const BOF = 0x0809;
const EOF = 0x000a;
const BOUNDSHEET = 0x0085;
const SST = 0x00fc;
const CONTINUE = 0x003c;
const LABELSST = 0x00fd;
const LABEL = 0x0204;
const RSTRING = 0x00d6;
const NUMBER = 0x0203;
const RK = 0x027e;
const MULRK = 0x00bd;
const BOOLERR = 0x0205;
const FORMULA = 0x0006;
const STRING = 0x0207;
const DATEMODE = 0x0022;
const FILEPASS = 0x002f;

function enregistrements(flux: Buffer): Enregistrement[] {
  const l: Enregistrement[] = [];
  let o = 0;
  while (o + 4 <= flux.length) {
    const type = flux.readUInt16LE(o);
    const longueur = flux.readUInt16LE(o + 2);
    // Un flux se termine souvent par du remplissage : un type nul y met fin.
    if (type === 0 && longueur === 0) break;
    if (o + 4 + longueur > flux.length) throw illisible('enregistrement tronqué');
    l.push({ type, donnees: flux.subarray(o + 4, o + 4 + longueur), position: o });
    o += 4 + longueur;
  }
  return l;
}

/**
 * Un lecteur de chaînes qui traverse les enregistrements CONTINUE : dans la table
 * des chaînes (SST), une chaîne coupée par la fin d'un enregistrement reprend dans
 * le suivant, précédée d'un octet d'options qui dit si la suite est sur un ou deux
 * octets par caractère.
 */
class Lecteur {
  private i = 0;
  private o = 0;
  constructor(private readonly morceaux: Buffer[]) {}

  private courant(): Buffer {
    while (this.i < this.morceaux.length && this.o >= this.morceaux[this.i].length) {
      this.i++;
      this.o = 0;
    }
    if (this.i >= this.morceaux.length) throw illisible('table des chaînes tronquée');
    return this.morceaux[this.i];
  }

  octets(n: number): Buffer {
    const parts: Buffer[] = [];
    let reste = n;
    while (reste > 0) {
      const b = this.courant();
      const pris = Math.min(reste, b.length - this.o);
      parts.push(b.subarray(this.o, this.o + pris));
      this.o += pris;
      reste -= pris;
    }
    return parts.length === 1 ? parts[0] : Buffer.concat(parts);
  }
  u8 = () => this.octets(1)[0];
  u16 = () => this.octets(2).readUInt16LE(0);
  u32 = () => this.octets(4).readUInt32LE(0);

  /** Les caractères d'une chaîne, qui peuvent changer de largeur à chaque CONTINUE. */
  caracteres(nb: number, deuxOctets: boolean): string {
    let s = '';
    let large = deuxOctets;
    let reste = nb;
    while (reste > 0) {
      if (this.i >= this.morceaux.length) throw illisible('table des chaînes tronquée');
      let b = this.morceaux[this.i];
      if (this.o >= b.length) {
        // Les caractères reprennent dans l'enregistrement suivant (CONTINUE), qui
        // commence par son octet d'options : la suite peut changer de largeur.
        this.i++;
        this.o = 0;
        if (this.i >= this.morceaux.length || this.morceaux[this.i].length === 0) throw illisible('table des chaînes tronquée');
        b = this.morceaux[this.i];
        large = (b[0] & 0x01) !== 0;
        this.o = 1;
      }
      const largeur = large ? 2 : 1;
      const dispo = Math.floor((b.length - this.o) / largeur);
      if (dispo === 0) throw illisible('caractère coupé entre deux enregistrements');
      const pris = Math.min(reste, dispo);
      const morceau = b.subarray(this.o, this.o + pris * largeur);
      s += large ? morceau.toString('utf16le') : morceau.toString('latin1');
      this.o += pris * largeur;
      reste -= pris;
    }
    return s;
  }

  /** Une XLUnicodeRichExtendedString (table des chaînes, LABEL, STRING) : longueur sur 1 ou 2 octets. */
  chaine(longueurSur2 = true): string {
    const nb = longueurSur2 ? this.u16() : this.u8();
    const options = this.u8();
    const riche = (options & 0x08) !== 0;
    const etendue = (options & 0x04) !== 0;
    const nbRuns = riche ? this.u16() : 0;
    const tailleExt = etendue ? this.u32() : 0;
    const s = this.caracteres(nb, (options & 0x01) !== 0);
    // Les mises en forme et les annotations phonétiques ne portent pas de texte : on les saute.
    if (nbRuns) this.octets(4 * nbRuns);
    if (tailleExt) this.octets(tailleExt);
    return s;
  }
}

/** Un nombre RK : un entier ou un double tronqué, éventuellement divisé par 100. */
function lireRk(rk: number): number {
  const centiemes = (rk & 0x01) !== 0;
  let v: number;
  if ((rk & 0x02) !== 0) {
    v = rk >> 2; // entier signé sur 30 bits
  } else {
    const b = Buffer.alloc(8);
    b.writeUInt32LE((rk & 0xfffffffc) >>> 0, 4);
    v = b.readDoubleLE(0);
  }
  return centiemes ? v / 100 : v;
}

/** Un nombre écrit comme Excel l'écrit dans un .xlsx : sa forme la plus courte. */
function texteNombre(v: number): string {
  if (!Number.isFinite(v)) return '';
  if (Object.is(v, -0)) return '0';
  return String(v);
}

type Rangee = { cellules: string[]; ligne: number; numeriques: boolean[] };
export type FeuilleXls = { nom: string; rangees: Rangee[] };

/**
 * Les feuilles de calcul d'un .xls, par leur nom, dans l'ordre du classeur — la
 * structure que rend `lireFeuillesXlsx`. Les feuilles de graphique et de macros
 * sont laissées. `seulement` (noms en minuscules, sans espaces autour) borne la
 * lecture aux feuilles nommées : les autres sont rendues vides.
 *
 * LA LECTURE EST LINÉAIRE EN LA TAILLE DU FICHIER. Chaque feuille ne se lit que
 * jusqu'au début de la feuille qui la suit dans le flux, deux feuilles ne
 * partagent jamais leur position, et leur nombre est plafonné : sans cela, un
 * fichier de 8 Mo qui déclare des centaines de milliers de feuilles pointant vers
 * le même en-tête, suivi d'enregistrements sans fin de feuille, ferait relire tout
 * le flux par chaque feuille, et bloquerait l'API — pour toutes les communes —
 * pendant des minutes.
 */
export function lireFeuillesXls(octets: Buffer, seulement?: readonly string[]): FeuilleXls[] {
  if (!estCfb(octets)) throw new ErreurXls('Ce fichier n’est pas un classeur Excel 97-2003 (.xls).');
  let flux: Map<string, () => Buffer>;
  try {
    flux = ouvrirCfb(octets);
  } catch (e) {
    if (e instanceof ErreurXls) throw e;
    throw illisible('conteneur rompu');
  }
  // Un .xlsx protégé par mot de passe est un conteneur CFB qui porte le paquet chiffré.
  if (flux.has('encryptedpackage') || flux.has('encryptioninfo')) {
    throw new ErreurXls('Classeur protégé par un mot de passe : SIIPI ne lit pas un fichier chiffré. Retirez la protection dans le tableur (Fichier → Informations → Protéger le classeur), puis enregistrez-le de nouveau.');
  }
  const lireWorkbook = flux.get('workbook');
  if (!lireWorkbook) {
    if (flux.has('book')) {
      throw new ErreurXls('Classeur Excel 5.0/95 : ce format n’est pas lu. Ouvrez-le dans le tableur et enregistrez-le en .xlsx (ou en Excel 97-2003).');
    }
    throw new ErreurXls('Ce fichier n’est pas un classeur Excel : son conteneur ne porte aucun classeur (document Word ou PowerPoint ?).');
  }
  let workbook: Buffer;
  try {
    workbook = lireWorkbook();
  } catch (e) {
    if (e instanceof ErreurXls) throw e;
    throw illisible('classeur rompu');
  }
  return lireClasseurBiff(workbook, seulement);
}

/**
 * Le flux « Workbook » d'un .xls (BIFF8), déjà sorti de son conteneur : ses
 * feuilles, comme `lireFeuillesXls`. Exportée pour que la campagne éprouve la
 * lecture sur un flux fabriqué (tests/outils/xls_abimes.ts), sans conteneur.
 */
export function lireClasseurBiff(flux: Buffer, seulement?: readonly string[]): FeuilleXls[] {
  let liste: Enregistrement[];
  try {
    liste = enregistrements(flux);
  } catch (e) {
    if (e instanceof ErreurXls) throw e;
    throw illisible('classeur rompu');
  }
  if (liste.length === 0 || liste[0].type !== BOF) throw illisible('le classeur ne commence pas par son en-tête');
  const version = liste[0].donnees.length >= 2 ? liste[0].donnees.readUInt16LE(0) : 0;
  if (version !== 0x0600) {
    throw new ErreurXls('Classeur Excel antérieur à 97 : ce format n’est pas lu. Ouvrez-le dans le tableur et enregistrez-le en .xlsx (ou en Excel 97-2003).');
  }

  // --- Le classeur : feuilles, table des chaînes, calendrier ---------------
  const feuilles: Array<{ nom: string; position: number }> = [];
  const partagees: string[] = [];
  let i = 1;
  for (; i < liste.length && liste[i].type !== EOF; i++) {
    const r = liste[i];
    if (r.type === FILEPASS) {
      throw new ErreurXls('Classeur protégé par un mot de passe : SIIPI ne lit pas un fichier chiffré. Retirez la protection dans le tableur, puis enregistrez-le de nouveau.');
    }
    if (r.type === BOUNDSHEET) {
      if (r.donnees.length < 8) throw illisible('feuille mal déclarée');
      // Type de feuille : 0 = feuille de calcul ; 2 = graphique ; 1 = macros ; 6 = VBA.
      if (r.donnees[5] !== 0) continue;
      const nom = new Lecteur([r.donnees.subarray(6)]).chaine(false);
      const position = r.donnees.readUInt32LE(0);
      if (feuilles.length >= MAX_FEUILLES) {
        throw new ErreurXls(`Le classeur déclare plus de ${MAX_FEUILLES} feuilles : un XLSForm n'en porte que trois (survey, choices, settings). Enregistrez le formulaire seul dans un classeur.`);
      }
      if (feuilles.some((f) => f.position === position)) throw illisible(`deux feuilles déclarées au même endroit (« ${nom} »)`);
      feuilles.push({ nom, position });
    } else if (r.type === SST) {
      const morceaux = [r.donnees];
      while (i + 1 < liste.length && liste[i + 1].type === CONTINUE) morceaux.push(liste[++i].donnees);
      const lecteur = new Lecteur(morceaux);
      lecteur.u32(); // nombre total de cellules qui renvoient à la table
      const uniques = lecteur.u32();
      if (uniques > 1_000_000) throw illisible('table des chaînes démesurée');
      for (let k = 0; k < uniques; k++) partagees.push(lecteur.chaine());
    } else if (r.type === DATEMODE) {
      // Le calendrier de 1904 ne sert qu'aux dates, qu'un XLSForm ne lit pas comme telles.
    }
  }
  if (feuilles.length === 0) throw new ErreurXls('Le classeur ne contient aucune feuille.');

  // --- Chaque feuille, par la position de son en-tête dans le flux ---------
  // L'index des seules positions déclarées : une table de tout le flux coûterait
  // autant que le flux lui-même.
  const positions = new Set(feuilles.map((f) => f.position));
  const indexParPosition = new Map<number, number>();
  liste.forEach((r, k) => {
    if (positions.has(r.position)) indexParPosition.set(r.position, k);
  });
  const debuts = feuilles.map((f) => {
    const debut = indexParPosition.get(f.position);
    if (debut === undefined || debut === 0 || liste[debut].type !== BOF) throw illisible(`la feuille « ${f.nom} » est introuvable`);
    return debut;
  });
  // La borne de chaque feuille : le début de la feuille suivante dans le flux.
  const ordonnes = [...debuts].sort((a, b) => a - b);
  const finDe = (debut: number) => ordonnes.find((d) => d > debut) ?? liste.length;
  return feuilles.map((f, n) => {
    const debut = debuts[n];
    if (seulement && !seulement.includes(f.nom.trim().toLowerCase())) return { nom: f.nom, rangees: [] };
    const fin = finDe(debut);
    const cellules = new Map<number, Map<number, { v: string; n: boolean }>>();
    const poser = (rangee: number, colonne: number, v: string, numerique: boolean) => {
      if (colonne >= MAX_COLONNES) return;
      let l = cellules.get(rangee);
      if (!l) {
        if (cellules.size >= MAX_LIGNES) throw new ErreurXls(`La feuille « ${f.nom} » compte plus de ${MAX_LIGNES} lignes : ${MAX_LIGNES} au plus.`);
        l = new Map();
        cellules.set(rangee, l);
      }
      l.set(colonne, { v, n: numerique && v.trim() !== '' });
    };
    let formuleEnAttente: { rangee: number; colonne: number } | null = null;
    for (let k = debut + 1; k < fin && liste[k].type !== EOF; k++) {
      const { type, donnees: b } = liste[k];
      if (type === BOF) {
        // Un objet incorporé (graphique dans la feuille) a son propre BOF … EOF : on le saute.
        let profondeur = 1;
        while (profondeur > 0 && ++k < fin) {
          if (liste[k].type === BOF) profondeur++;
          else if (liste[k].type === EOF) profondeur--;
        }
        continue;
      }
      if (b.length < 6 && type !== STRING && type !== CONTINUE) continue;
      switch (type) {
        case LABELSST:
          if (b.length >= 10) poser(b.readUInt16LE(0), b.readUInt16LE(2), partagees[b.readUInt32LE(6)] ?? '', false);
          break;
        case LABEL:
        case RSTRING:
          poser(b.readUInt16LE(0), b.readUInt16LE(2), new Lecteur([b.subarray(6)]).chaine(), false);
          break;
        case NUMBER:
          if (b.length >= 14) poser(b.readUInt16LE(0), b.readUInt16LE(2), texteNombre(b.readDoubleLE(6)), true);
          break;
        case RK:
          if (b.length >= 10) poser(b.readUInt16LE(0), b.readUInt16LE(2), texteNombre(lireRk(b.readUInt32LE(6))), true);
          break;
        case MULRK: {
          const rangee = b.readUInt16LE(0);
          const premiere = b.readUInt16LE(2);
          const nb = Math.floor((b.length - 6) / 6);
          for (let c = 0; c < nb; c++) poser(rangee, premiere + c, texteNombre(lireRk(b.readUInt32LE(4 + 6 * c + 2))), true);
          break;
        }
        case BOOLERR:
          if (b.length >= 8) poser(b.readUInt16LE(0), b.readUInt16LE(2), b[7] === 1 ? '' : b[6] ? 'oui' : 'non', false);
          break;
        case FORMULA: {
          if (b.length < 14) break;
          const rangee = b.readUInt16LE(0);
          const colonne = b.readUInt16LE(2);
          if (b.readUInt16LE(12) === 0xffff) {
            const nature = b[6];
            if (nature === 0) formuleEnAttente = { rangee, colonne }; // le texte suit, dans STRING
            else if (nature === 1) poser(rangee, colonne, b[8] ? 'oui' : 'non', false);
            else poser(rangee, colonne, '', false); // erreur, ou chaîne vide
          } else {
            poser(rangee, colonne, texteNombre(b.readDoubleLE(6)), true);
          }
          break;
        }
        case STRING:
          if (formuleEnAttente) {
            const morceaux = [b];
            while (k + 1 < fin && liste[k + 1].type === CONTINUE) morceaux.push(liste[++k].donnees);
            poser(formuleEnAttente.rangee, formuleEnAttente.colonne, new Lecteur(morceaux).chaine(), false);
            formuleEnAttente = null;
          }
          break;
        default:
          break;
      }
    }
    const rangees: Rangee[] = [...cellules.keys()]
      .sort((a, b) => a - b)
      .map((r) => {
        const l = cellules.get(r)!;
        const max = Math.max(...l.keys());
        const valeurs: string[] = [];
        const numeriques: boolean[] = [];
        for (let c = 0; c <= max; c++) {
          valeurs.push(l.get(c)?.v ?? '');
          numeriques[c] = l.get(c)?.n ?? false;
        }
        return { cellules: valeurs, ligne: r + 1, numeriques };
      })
      .filter((r) => r.cellules.some((v) => v.trim() !== ''));
    return { nom: f.nom, rangees };
  });
}
