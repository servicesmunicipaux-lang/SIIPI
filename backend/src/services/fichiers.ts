// Stockage des fichiers déposés : reconnaissance du type, nettoyage, écriture.
//
// TROIS PRINCIPES, ET CHACUN A SA RAISON.
//
// 1. LE TYPE EST CELUI DES OCTETS. Ce que le client annonce — extension,
//    en-tête déclaré — n'est pas une information, c'est une affirmation. Un
//    exécutable renommé « photo.jpg » l'annoncerait tout aussi bien. Seule la
//    signature binaire est examinée, et un fichier dont la signature n'est pas
//    reconnue est refusé, jamais « stocké au cas où ».
//
// 2. LES MÉTADONNÉES DE PHOTO NE SURVIVENT PAS AU DÉPÔT. Un téléphone écrit
//    dans chaque photo la position GPS, l'heure, le modèle de l'appareil et
//    parfois le nom de son propriétaire. Un citoyen qui signale un dépôt
//    sauvage devant chez lui transmettrait ainsi, sans le savoir, les
//    coordonnées de son domicile — et la commune les conserverait des années.
//    La loi organique n° 2004-63 appelle cela une collecte sans finalité ni
//    consentement ; c'en est une.
//
//    La position n'est pas jetée pour autant : elle est RENDUE À L'APPELANT,
//    qui peut la proposer à la personne (« utiliser la position de la photo ? »)
//    et ne l'enregistrer que si elle accepte. La différence entre les deux
//    gestes est exactement la différence entre une donnée fournie et une
//    donnée prélevée.
//
// 3. LE NOM DU FICHIER NE CONSTRUIT JAMAIS UN CHEMIN. Le nom d'origine est
//    conservé pour le proposer au téléchargement, et c'est tout. Le chemin est
//    bâti à partir de l'identifiant tiré par la base — un « ../../etc/passwd »
//    déposé comme nom de fichier n'a aucune conséquence.

import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, join, resolve, sep } from 'node:path';

export type TypeFichier =
  | 'image/jpeg'
  | 'image/png'
  | 'image/webp'
  | 'image/svg+xml'
  | 'application/pdf'
  | 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
  | 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
  | 'application/vnd.openxmlformats-officedocument.presentationml.presentation'
  // Le son et la vidéo : des médias de terrain seulement (jalon F, usage
  // « terrain », migration 111) ; reconnaitreType ne les reconnaît jamais.
  | 'audio/mp4'
  | 'video/mp4'
  | 'video/3gpp'
  | 'video/webm';

/** Plafond appliqué au fichier DÉCODÉ, pour un usage sans plafond particulier. */
export const TAILLE_MAX_OCTETS = 8 * 1024 * 1024;

/**
 * Un rapport ou une étude (C3.2) pèse davantage qu'une photo de téléphone —
 * une présentation avec des images intégrées franchit vite les huit mégaoctets
 * du plafond général. La base porte la même valeur (contrainte
 * `fichiers_taille_plausible`, migration 043).
 */
const TAILLE_MAX_RAPPORT_OCTETS = 50 * 1024 * 1024;

/**
 * Un logo de commune s'affiche en tête d'un portail : au-delà d'un mégaoctet,
 * c'est une photo, pas un logo, et chaque ouverture du portail la recharge. La
 * base porte la même valeur (migration 083).
 */
const TAILLE_MAX_LOGO_OCTETS = 1024 * 1024;

/** Le plafond applicable, selon l'usage déclaré au dépôt. */
export function tailleMaxPour(usage?: string | null): number {
  // Un média de terrain va jusqu'à 50 Mo (une vidéo de 30 s, cadrage F0 § 6) ;
  // la photo et le son restent à 8 Mo, tenus par terrain_medias (migration 111).
  if (usage === 'rapport_etude' || usage === 'terrain') return TAILLE_MAX_RAPPORT_OCTETS;
  if (usage === 'logo_commune') return TAILLE_MAX_LOGO_OCTETS;
  return TAILLE_MAX_OCTETS;
}

const EXTENSIONS: Record<TypeFichier, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'image/svg+xml': 'svg',
  'application/pdf': 'pdf',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation': 'pptx',
  'audio/mp4': 'm4a',
  'video/mp4': 'mp4',
  'video/3gpp': '3gp',
  'video/webm': 'webm',
};

/**
 * Les noms d'entrées d'une archive ZIP, lus dans son répertoire central —
 * jamais en décompressant les données, qui n'intéressent personne ici.
 *
 * POURQUOI PAS UNE DÉPENDANCE. Un docx, un xlsx et un pptx sont tous les trois
 * des ZIP : seul le nom d'une entrée précise (« word/document.xml »,
 * « xl/workbook.xml », « ppt/presentation.xml ») les distingue l'un de
 * l'autre et d'une archive quelconque. Le répertoire central tient dans
 * quelques centaines d'octets même pour un gros fichier : le lire à la main
 * évite une dépendance entière pour un renseignement aussi étroit.
 */
function nomsZip(o: Buffer): string[] {
  // Le répertoire central se retrouve depuis la fin : on cherche la signature
  // « End Of Central Directory » (PK\x05\x06) dans les deux derniers kilooctets
  // — au-delà, ce n'est plus un commentaire d'archive plausible.
  const debut = Math.max(0, o.length - 66_000);
  let finEocd = -1;
  for (let i = o.length - 22; i >= debut; i--) {
    if (o.readUInt32LE(i) === 0x06054b50) { finEocd = i; break; }
  }
  if (finEocd === -1) return [];

  const nbEntrees = o.readUInt16LE(finEocd + 10);
  let offset = o.readUInt32LE(finEocd + 16);
  const noms: string[] = [];
  for (let i = 0; i < nbEntrees; i++) {
    if (offset + 46 > o.length || o.readUInt32LE(offset) !== 0x02014b50) break;
    const tailleNom = o.readUInt16LE(offset + 28);
    const tailleExtra = o.readUInt16LE(offset + 30);
    const tailleCommentaire = o.readUInt16LE(offset + 32);
    noms.push(o.subarray(offset + 46, offset + 46 + tailleNom).toString('utf8'));
    offset += 46 + tailleNom + tailleExtra + tailleCommentaire;
  }
  return noms;
}

/**
 * Le type réel, d'après les premiers octets.
 *
 * Renvoie null pour tout ce qui n'est pas explicitement reconnu — y compris un
 * SVG, qui est un document exécutable déguisé en image et n'a rien à faire
 * dans un stockage servi aux navigateurs, et y compris une archive ZIP
 * quelconque, qui n'est ni un document Office ni rien d'accepté ici.
 */
export function reconnaitreType(o: Buffer): TypeFichier | null {
  if (o.length < 12) return null;
  // JPEG : SOI, puis un marqueur.
  if (o[0] === 0xff && o[1] === 0xd8 && o[2] === 0xff) return 'image/jpeg';
  // PNG : signature de huit octets, dont deux sauts de ligne qui détectent un
  // transfert texte ayant corrompu le fichier.
  if (o.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])))
    return 'image/png';
  // WebP : conteneur RIFF, puis le type de contenu.
  if (o.subarray(0, 4).toString('latin1') === 'RIFF' && o.subarray(8, 12).toString('latin1') === 'WEBP')
    return 'image/webp';
  if (o.subarray(0, 5).toString('latin1') === '%PDF-') return 'application/pdf';
  // ZIP local-file signature : docx, xlsx et pptx en sont, une archive
  // quelconque aussi. Seul le contenu du répertoire central les distingue.
  if (o.readUInt32LE(0) === 0x04034b50) {
    const noms = nomsZip(o);
    if (noms.includes('word/document.xml'))
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    if (noms.includes('xl/workbook.xml'))
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    if (noms.includes('ppt/presentation.xml'))
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    return null;
  }
  return null;
}

/**
 * Un SVG, pour le seul usage « logo_commune » (migration 083) : reconnaître
 * n'est pas accepter — voir svgStatique. reconnaitreType ne le reconnaît
 * jamais : pour tout autre usage, un SVG reste un format refusé.
 */
export function estSvg(o: Buffer): boolean {
  const debut = o.subarray(0, 4096).toString('utf8').replace(/^\uFEFF/, '');
  // Une déclaration XML et des commentaires peuvent précéder la racine ; une
  // déclaration de type (DOCTYPE) aussi, mais svgStatique la refuse ensuite.
  // Le DOCTYPE peut porter un sous-ensemble interne entre crochets, plein de
  // « > » (<!DOCTYPE svg [<!ENTITY …>]>) : sans ce cas, le SVG à entités passait
  // pour « pas une image », refusé, mais sans que la raison soit dite.
  return /^\s*(<\?xml[^>]*\?>\s*)?(<!--[\s\S]*?-->\s*)*(<!DOCTYPE[^[>]*(\[[\s\S]*?\])?\s*>\s*)?(<!--[\s\S]*?-->\s*)*<svg[\s>]/i.test(debut);
}

/**
 * Ce qui fait d'un SVG autre chose qu'une image : la raison du refus, ou null
 * s'il est statique.
 *
 * REFUSÉ, PAS NETTOYÉ. Réécrire le fichier d'une commune pour en retirer un
 * script, ce serait corriger à sa place (règle 1.5), et un nettoyeur maison
 * laisse toujours passer la variante qu'il n'a pas prévue. On refuse donc tout
 * ce qui peut agir ou aller chercher ailleurs : un script, un gestionnaire
 * d'événement (onload=…), une adresse javascript:, un objet étranger (HTML,
 * iframe, objet intégré), une entité ou une déclaration de type (qui ouvre les
 * entités externes), un lien vers l'extérieur — seuls les renvois internes
 * (#…) et les images intégrées en base64 sont permis —, une animation qui
 * réécrit un lien, et une feuille de style qui importe ou charge une adresse.
 * Le SVG accepté est en plus servi sous une politique de sécurité fermée.
 */
export function svgStatique(o: Buffer): string | null {
  const texte = o.toString('utf8');
  if (texte.includes('\uFFFD')) return "le fichier n'est pas un texte UTF-8 lisible";
  const t = texte.toLowerCase();
  if (/<\s*script/.test(t)) return 'il contient un script';
  if (/[\s"'\/]on[a-z]+\s*=/.test(t)) return "il contient un gestionnaire d'événement (attribut on…)";
  if (/javascript\s*:|vbscript\s*:|data\s*:\s*text\/html/.test(t)) return 'il contient une adresse exécutable (javascript:)';
  if (/<\s*(foreignobject|iframe|embed|object|audio|video|canvas)/.test(t)) return 'il intègre un objet étranger (HTML, iframe, objet)';
  if (/<!doctype|<!entity/.test(t)) return 'il déclare un type ou des entités (DOCTYPE, ENTITY)';
  if (/<\s*(set|animate|animatetransform|animatemotion)[^>]*attributename\s*=\s*["']?(xlink:)?href/.test(t)) {
    return 'il anime un lien';
  }
  if (/@import|url\s*\(\s*["']?\s*(https?:|\/\/)/.test(t)) return 'sa feuille de style charge une adresse extérieure';
  // Chaque lien (href, xlink:href) : un renvoi interne, ou une image intégrée.
  for (const m of t.matchAll(/(?:xlink:)?href\s*=\s*(["'])(.*?)\1/g)) {
    const cible = m[2].trim();
    if (cible.startsWith('#')) continue;
    if (/^data:image\/(png|jpeg|jpg|gif|webp);base64,/.test(cible)) continue;
    return `il renvoie vers une adresse extérieure (« ${cible.slice(0, 60)} »)`;
  }
  return null;
}

export type PositionPhoto = { lat: number; lng: number };

// --- EXIF -------------------------------------------------------------------

/** Une valeur RATIONAL : deux entiers 32 bits, numérateur puis dénominateur. */
function rationnel(o: Buffer, pos: number, petitBoutiste: boolean): number {
  const num = petitBoutiste ? o.readUInt32LE(pos) : o.readUInt32BE(pos);
  const den = petitBoutiste ? o.readUInt32LE(pos + 4) : o.readUInt32BE(pos + 4);
  return den === 0 ? 0 : num / den;
}

/**
 * La position écrite par l'appareil, si elle y est.
 *
 * Lecture volontairement étroite : on cherche le pointeur vers le répertoire
 * GPS dans l'IFD0, puis quatre étiquettes. Tout le reste de l'EXIF est ignoré,
 * et la moindre incohérence fait renoncer — une photo sans position est le cas
 * normal, pas une anomalie à forcer.
 */
function lirePositionExif(exif: Buffer): PositionPhoto | null {
  try {
    // En-tête TIFF : l'ordre des octets, puis 42, puis l'offset de l'IFD0.
    const ordre = exif.subarray(0, 2).toString('latin1');
    if (ordre !== 'II' && ordre !== 'MM') return null;
    const pb = ordre === 'II';
    const u16 = (p: number) => (pb ? exif.readUInt16LE(p) : exif.readUInt16BE(p));
    const u32 = (p: number) => (pb ? exif.readUInt32LE(p) : exif.readUInt32BE(p));
    if (u16(2) !== 42) return null;

    const ifd0 = u32(4);
    if (ifd0 + 2 > exif.length) return null;

    let offsetGps = 0;
    const n0 = u16(ifd0);
    for (let i = 0; i < n0; i++) {
      const e = ifd0 + 2 + i * 12;
      if (e + 12 > exif.length) return null;
      if (u16(e) === 0x8825) { offsetGps = u32(e + 8); break; }  // GPSInfoIFDPointer
    }
    if (offsetGps === 0 || offsetGps + 2 > exif.length) return null;

    let lat: number | null = null, lng: number | null = null;
    let refLat = 'N', refLng = 'E';
    const nGps = u16(offsetGps);
    for (let i = 0; i < nGps; i++) {
      const e = offsetGps + 2 + i * 12;
      if (e + 12 > exif.length) return null;
      const etiquette = u16(e);
      const type = u16(e + 2);
      const nb = u32(e + 4);

      if ((etiquette === 0x0001 || etiquette === 0x0003) && type === 2) {
        // ASCII d'un ou deux octets : tient dans le champ lui-même.
        const c = exif.subarray(e + 8, e + 9).toString('latin1');
        if (etiquette === 0x0001) refLat = c; else refLng = c;
      }
      if ((etiquette === 0x0002 || etiquette === 0x0004) && type === 5 && nb === 3) {
        // Trois RATIONALs : degrés, minutes, secondes. 24 octets, donc
        // toujours à un offset, jamais dans le champ.
        const p = u32(e + 8);
        if (p + 24 > exif.length) return null;
        const d = rationnel(exif, p, pb);
        const m = rationnel(exif, p + 8, pb);
        const s = rationnel(exif, p + 16, pb);
        const valeur = d + m / 60 + s / 3600;
        if (etiquette === 0x0002) lat = valeur; else lng = valeur;
      }
    }
    if (lat === null || lng === null) return null;
    if (refLat === 'S') lat = -lat;
    if (refLng === 'W') lng = -lng;
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
    if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
    // Une photo « à zéro zéro » vient d'un appareil dont le GPS n'avait pas
    // encore accroché. C'est un point au large du Ghana, pas une position.
    if (lat === 0 && lng === 0) return null;
    return { lat, lng };
  } catch {
    return null;
  }
}

/**
 * Retire de l'image tout ce qui n'est pas l'image, et rend au passage la
 * position que l'appareil y avait écrite.
 *
 * JPEG : les segments APP1 à APP15 et les commentaires sautent — c'est là que
 * vivent EXIF, XMP et les blocs Photoshop. APP0 (JFIF) reste : il porte la
 * densité d'affichage, pas des données personnelles.
 *
 * PNG et WebP : seuls les blocs indispensables au rendu sont conservés.
 *
 * PDF et documents Office (docx/xlsx/pptx) : laissés intacts. Ce sont des
 * documents déposés par la commune, non des photos de téléphone, et réécrire
 * une archive ZIP à l'aveugle c'est risquer de la casser pour un bénéfice nul.
 */
export function nettoyer(octets: Buffer, type: TypeFichier): { octets: Buffer; position: PositionPhoto | null } {
  if (type === 'image/jpeg') return nettoyerJpeg(octets);
  if (type === 'image/png') return { octets: nettoyerPng(octets), position: null };
  if (type === 'image/webp') return { octets: nettoyerWebp(octets), position: null };
  return { octets, position: null };
}

function nettoyerJpeg(o: Buffer): { octets: Buffer; position: PositionPhoto | null } {
  const morceaux: Buffer[] = [Buffer.from([0xff, 0xd8])];
  let position: PositionPhoto | null = null;
  let i = 2;

  while (i + 4 <= o.length) {
    if (o[i] !== 0xff) break;            // flux inattendu : on s'arrête là
    const marqueur = o[i + 1];
    if (marqueur === 0xd9) break;         // EOI
    if (marqueur === 0xda) {              // SOS : les données d'image suivent
      morceaux.push(o.subarray(i));
      i = o.length;
      break;
    }
    const taille = o.readUInt16BE(i + 2);
    if (taille < 2 || i + 2 + taille > o.length) break;
    const segment = o.subarray(i, i + 2 + taille);

    // APP1 porteur d'EXIF : on y lit la position avant de le jeter.
    if (marqueur === 0xe1 && segment.subarray(4, 10).toString('latin1') === 'Exif\u0000\u0000') {
      position = position ?? lirePositionExif(segment.subarray(10));
    }
    const aJeter = (marqueur >= 0xe1 && marqueur <= 0xef) || marqueur === 0xfe;
    if (!aJeter) morceaux.push(segment);
    i += 2 + taille;
  }
  // Si l'on n'a jamais atteint SOS, le fichier est tronqué : on rend l'original
  // plutôt qu'une image amputée. Un fichier abîmé se constate, il ne se
  // fabrique pas.
  if (i < o.length) return { octets: o, position };
  return { octets: Buffer.concat(morceaux), position };
}

const PNG_BLOCS_GARDES = new Set(['IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS']);

function nettoyerPng(o: Buffer): Buffer {
  const morceaux: Buffer[] = [o.subarray(0, 8)];
  let i = 8;
  while (i + 8 <= o.length) {
    const taille = o.readUInt32BE(i);
    const nom = o.subarray(i + 4, i + 8).toString('latin1');
    const fin = i + 12 + taille;
    if (taille > o.length || fin > o.length) return o;   // fichier douteux : intact
    if (PNG_BLOCS_GARDES.has(nom)) morceaux.push(o.subarray(i, fin));
    i = fin;
    if (nom === 'IEND') break;
  }
  return Buffer.concat(morceaux);
}

const WEBP_BLOCS_JETES = new Set(['EXIF', 'XMP ']);

function nettoyerWebp(o: Buffer): Buffer {
  const morceaux: Buffer[] = [];
  let i = 12;
  while (i + 8 <= o.length) {
    const taille = o.readUInt32LE(i + 4);
    // Les blocs RIFF sont alignés sur deux octets.
    const fin = i + 8 + taille + (taille % 2);
    if (fin > o.length) return o;
    const nom = o.subarray(i, i + 4).toString('latin1');
    if (!WEBP_BLOCS_JETES.has(nom)) morceaux.push(o.subarray(i, Math.min(fin, o.length)));
    i = fin;
  }
  if (morceaux.length === 0) return o;
  const corps = Buffer.concat(morceaux);
  const entete = Buffer.alloc(12);
  o.copy(entete, 0, 0, 12);
  entete.writeUInt32LE(corps.length + 4, 4);   // taille RIFF = « WEBP » + blocs
  return Buffer.concat([entete, corps]);
}

// --- Médias de terrain (jalon F, F2.6) ----------------------------------------
//
// Une photo, un son ou une vidéo pris par l'application de terrain. Mêmes
// principes que pour tout fichier : le type est celui des octets, et les
// métadonnées ne survivent pas au dépôt (cadrage F0 § 6, « Métadonnées »). Un
// téléphone écrit la position dans l'EXIF d'une photo, et l'appareil photo
// d'Android l'écrit aussi dans la vidéo (boîte « ©xyz » de « udta », ou une clé
// de « meta »). La position d'un média de terrain est celle que l'application
// envoie avec lui, au moment où l'agent a appuyé : celle du fichier est retirée.
//
// SANS RÉÉCRIRE LE FICHIER. Retirer une boîte d'un MP4 décale tous les octets
// qui la suivent, et les tables d'offsets (« stco ») pointeraient à côté : la
// vidéo serait détruite. Une boîte de métadonnées devient donc une boîte
// « free » de même taille, au contenu remis à zéro — tout lecteur la saute.
// Dans un WebM, l'élément « Tags » devient un élément « Void » de même taille.

export type TypeMediaTerrain = 'image/jpeg' | 'image/png' | 'audio/mp4' | 'video/mp4' | 'video/3gpp' | 'video/webm';

type Boite = { type: string; debut: number; entete: number; fin: number };

/** Les boîtes ISO-BMFF (MP4, M4A, 3GP) entre deux offsets ; null si la structure est incohérente. */
function boites(o: Buffer, debut: number, fin: number): Boite[] | null {
  const lues: Boite[] = [];
  let i = debut;
  while (i < fin) {
    if (i + 8 > fin) return null;
    let taille = o.readUInt32BE(i);
    const type = o.subarray(i + 4, i + 8).toString('latin1');
    let entete = 8;
    if (taille === 1) {
      if (i + 16 > fin) return null;
      const grande = o.readBigUInt64BE(i + 8);
      if (grande > BigInt(Number.MAX_SAFE_INTEGER)) return null;
      taille = Number(grande);
      entete = 16;
    } else if (taille === 0) {
      taille = fin - i; // « jusqu'à la fin du conteneur »
    }
    if (taille < entete || i + taille > fin) return null;
    lues.push({ type, debut: i, entete, fin: i + taille });
    i += taille;
  }
  return lues;
}

const enfants = (o: Buffer, b: Boite) => boites(o, b.debut + b.entete, b.fin);

/** Les types de piste (« vide », « soun »…) d'un fichier ISO-BMFF ; null s'il n'en est pas un lisible. */
function pistesIsoBmff(o: Buffer): Set<string> | null {
  if (o.length < 16 || o.subarray(4, 8).toString('latin1') !== 'ftyp') return null;
  const racine = boites(o, 0, o.length);
  if (!racine) return null;
  const pistes = new Set<string>();
  for (const moov of racine.filter((b) => b.type === 'moov')) {
    for (const trak of (enfants(o, moov) ?? []).filter((b) => b.type === 'trak')) {
      for (const mdia of (enfants(o, trak) ?? []).filter((b) => b.type === 'mdia')) {
        for (const hdlr of (enfants(o, mdia) ?? []).filter((b) => b.type === 'hdlr')) {
          const p = hdlr.debut + hdlr.entete + 8; // version et drapeaux, pre_defined, puis le type
          if (p + 4 <= hdlr.fin) pistes.add(o.subarray(p, p + 4).toString('latin1'));
        }
      }
    }
  }
  return pistes;
}

const BOITES_DE_METADONNEES = new Set(['udta', 'meta', 'uuid']);

/** Les boîtes de métadonnées (racine, moov, trak) deviennent des boîtes « free » vides de même taille. */
function neutraliserIsoBmff(o: Buffer): void {
  const neutraliser = (liste: Boite[] | null) => {
    for (const b of liste ?? []) {
      if (BOITES_DE_METADONNEES.has(b.type)) {
        o.write('free', b.debut + 4, 'latin1');
        o.fill(0, b.debut + b.entete, b.fin);
      }
    }
  };
  const racine = boites(o, 0, o.length);
  neutraliser(racine);
  for (const moov of (racine ?? []).filter((b) => b.type === 'moov')) {
    const dansMoov = enfants(o, moov);
    neutraliser(dansMoov);
    for (const trak of (dansMoov ?? []).filter((b) => b.type === 'trak')) neutraliser(enfants(o, trak));
  }
}

/** Un entier de taille variable EBML (taille d'un élément) ; inconnue : tous ses bits à 1. */
function vintEbml(o: Buffer, i: number): { longueur: number; valeur: number; inconnue: boolean } | null {
  if (i >= o.length || o[i] === 0) return null;
  let longueur = 1;
  let masque = 0x80;
  while (!(o[i] & masque)) { masque >>= 1; longueur++; }
  if (longueur > 8 || i + longueur > o.length) return null;
  let valeur = o[i] & (masque - 1);
  let inconnue = valeur === masque - 1;
  for (let k = 1; k < longueur; k++) {
    valeur = valeur * 256 + o[i + k];
    if (o[i + k] !== 0xff) inconnue = false;
  }
  return { longueur, valeur, inconnue };
}

/** L'identifiant d'un élément EBML, marqueur de longueur compris (0x1A45DFA3…). */
function idEbml(o: Buffer, i: number): { longueur: number; id: number } | null {
  if (i >= o.length || o[i] === 0) return null;
  let longueur = 1;
  let masque = 0x80;
  while (!(o[i] & masque)) { masque >>= 1; longueur++; }
  if (longueur > 4 || i + longueur > o.length) return null;
  let id = 0;
  for (let k = 0; k < longueur; k++) id = id * 256 + o[i + k];
  return { longueur, id };
}

const EBML_ENTETE = 0x1a45dfa3;
const EBML_SEGMENT = 0x18538067;
const EBML_TAGS = 0x1254c367;
const EBML_TRACKS = 0x1654ae6b;
const EBML_TRACK_ENTRY = 0xae;
const EBML_TRACK_TYPE = 0x83;

/** Les enfants d'un élément EBML de taille connue, de debut à fin ; null si la lecture bute. */
function enfantsEbml(o: Buffer, debut: number, fin: number): Array<{ id: number; contenu: number; fin: number }> | null {
  const liste: Array<{ id: number; contenu: number; fin: number }> = [];
  let j = debut;
  while (j < fin) {
    const e = idEbml(o, j);
    const t = e && vintEbml(o, j + e.longueur);
    if (!e || !t || t.inconnue) return liste.length ? liste : null;
    const contenu = j + e.longueur + t.longueur;
    const finElement = contenu + t.valeur;
    if (finElement > fin) return null;
    liste.push({ id: e.id, contenu, fin: finElement });
    j = finElement;
  }
  return liste;
}

/**
 * Les types des pistes d'un WebM (TrackType : 1 vidéo, 2 son), lus dans
 * Segment/Tracks/TrackEntry ; null si l'en-tête ou les pistes sont illisibles.
 * Un WebM enregistré en direct a des grappes de taille inconnue, mais ses pistes
 * les précèdent : la lecture s'arrête à la première grappe, après elles.
 */
function pistesWebm(o: Buffer): Set<number> | null {
  if (o.length < 4 || o.readUInt32BE(0) !== EBML_ENTETE) return null;
  let i = 0;
  while (i < o.length) {
    const id = idEbml(o, i);
    const t = id && vintEbml(o, i + id.longueur);
    if (!id || !t) return null;
    const contenu = i + id.longueur + t.longueur;
    if (id.id !== EBML_SEGMENT) {
      if (t.inconnue) return null;
      i = contenu + t.valeur;
      continue;
    }
    const finSegment = t.inconnue ? o.length : Math.min(o.length, contenu + t.valeur);
    const pistes = (enfantsEbml(o, contenu, finSegment) ?? []).find((e) => e.id === EBML_TRACKS);
    if (!pistes) return null;
    const types = new Set<number>();
    for (const entree of (enfantsEbml(o, pistes.contenu, pistes.fin) ?? []).filter((e) => e.id === EBML_TRACK_ENTRY)) {
      const type = (enfantsEbml(o, entree.contenu, entree.fin) ?? []).find((e) => e.id === EBML_TRACK_TYPE);
      if (type && type.fin - type.contenu >= 1 && type.fin - type.contenu <= 8) types.add(o.readUIntBE(type.contenu, Math.min(6, type.fin - type.contenu)));
    }
    return types;
  }
  return null;
}

/**
 * Les « Tags » d'un WebM (titre, lieu, appareil…) deviennent un élément « Void »
 * de même taille. Un élément de taille inconnue (enregistrement en direct)
 * arrête la lecture : ce qui le suit n'est pas atteint, et reste tel quel.
 */
function neutraliserWebm(o: Buffer): void {
  let i = 0;
  while (i < o.length) {
    const id = idEbml(o, i);
    const t = id && vintEbml(o, i + id.longueur);
    if (!id || !t) return;
    const contenu = i + id.longueur + t.longueur;
    if (id.id !== EBML_SEGMENT) {
      if (t.inconnue) return;
      i = contenu + t.valeur;
      continue;
    }
    const finSegment = t.inconnue ? o.length : Math.min(o.length, contenu + t.valeur);
    let j = contenu;
    while (j < finSegment) {
      const e = idEbml(o, j);
      const te = e && vintEbml(o, j + e.longueur);
      if (!e || !te || te.inconnue) return;
      const fin = j + e.longueur + te.longueur + te.valeur;
      if (fin > finSegment) return;
      const total = fin - j;
      if (e.id === EBML_TAGS && total >= 9) {
        o[j] = 0xec; // Void
        o[j + 1] = 0x01; // taille sur 8 octets
        o.writeUIntBE(Math.floor((total - 9) / 2 ** 24), j + 2, 3);
        o.writeUIntBE((total - 9) % 2 ** 24, j + 5, 3);
        o.fill(0, j + 9, fin);
      }
      j = fin;
    }
    return;
  }
}

/**
 * Le type d'un média de terrain d'après ses octets, contrôlé contre le type
 * déclaré par le téléphone. Une vidéo doit porter une piste vidéo ; un son, une
 * piste son et aucune piste vidéo. Rend le refus en mots, jamais un type deviné.
 */
export function reconnaitreMediaTerrain(o: Buffer, declare: TypeMediaTerrain): { type: TypeMediaTerrain } | { refus: string } {
  if (declare === 'image/jpeg' || declare === 'image/png') {
    return reconnaitreType(o) === declare ? { type: declare } : { refus: `les octets reçus ne sont pas une image ${declare === 'image/jpeg' ? 'JPEG' : 'PNG'}` };
  }
  if (declare === 'video/webm') {
    // Comme le MP4 : une vidéo porte une piste vidéo (TrackType 1). Un WebM de
    // son seul, déclaré vidéo, est refusé.
    const pistes = pistesWebm(o);
    if (!pistes) return { refus: 'les octets reçus ne sont pas une vidéo WebM lisible' };
    if (!pistes.has(1)) return { refus: 'le fichier déclaré vidéo (WebM) ne porte aucune piste vidéo' };
    return { type: declare };
  }
  const pistes = pistesIsoBmff(o);
  if (!pistes) return { refus: 'les octets reçus ne sont pas un fichier MP4 lisible' };
  if (declare === 'audio/mp4') {
    if (!pistes.has('soun') || pistes.has('vide')) return { refus: 'le fichier déclaré son (audio/mp4) ne porte pas une seule piste son' };
    return { type: declare };
  }
  if (!pistes.has('vide')) return { refus: 'le fichier déclaré vidéo ne porte aucune piste vidéo' };
  return { type: declare };
}

/**
 * Un média de terrain sans ses métadonnées : l'EXIF d'une photo (et la
 * position qu'il portait, qui n'est pas gardée : celle du média est envoyée par
 * l'application), les boîtes de métadonnées d'un MP4, les « Tags » d'un WebM.
 * Travaille sur une copie.
 */
export function nettoyerMediaTerrain(octets: Buffer, type: TypeMediaTerrain): Buffer {
  if (type === 'image/jpeg' || type === 'image/png') return nettoyer(octets, type).octets;
  const copie = Buffer.from(octets);
  if (type === 'video/webm') neutraliserWebm(copie);
  else neutraliserIsoBmff(copie);
  return copie;
}

// --- Disque -----------------------------------------------------------------

export function empreinte(octets: Buffer): string {
  return createHash('sha256').update(octets).digest('hex');
}

/**
 * Le chemin sous lequel un fichier est rangé : commune, année, mois,
 * identifiant. Découpé ainsi pour trois raisons — un dossier de cent mille
 * entrées est pénible à parcourir, l'archivage d'une année se fait alors d'un
 * seul déplacement, et tout ce qui appartient à une commune se sauvegarde ou
 * s'efface sans requête.
 */
export function cheminRelatif(communeId: string, id: string, type: TypeFichier, le = new Date()): string {
  const annee = le.getUTCFullYear();
  const mois = String(le.getUTCMonth() + 1).padStart(2, '0');
  // La commune vient du référentiel, pas de l'utilisateur ; on la borne
  // néanmoins, parce qu'un jour quelqu'un appellera cette fonction autrement.
  const commune = communeId.replace(/[^a-z0-9_-]/gi, '_');
  return `${commune}/${annee}/${mois}/${id}.${EXTENSIONS[type]}`;
}

/** Racine de stockage, absolue et résolue une fois pour toutes. */
export function racine(): string {
  return resolve(process.env.SIIPI_FICHIERS_DIR ?? '/var/siipi/fichiers');
}

/**
 * Le chemin absolu d'un fichier, après vérification qu'il reste bien SOUS la
 * racine. La vérification est redondante — les chemins sont fabriqués par
 * `cheminRelatif` — et c'est précisément pourquoi elle est ici : le jour où un
 * chemin viendra d'ailleurs, elle sera déjà en place.
 */
export function cheminAbsolu(relatif: string): string {
  const base = racine();
  const complet = resolve(base, relatif);
  if (complet !== base && !complet.startsWith(base + sep)) {
    throw new Error(`Chemin de fichier hors de la racine de stockage : ${relatif}`);
  }
  return complet;
}

export async function ecrire(relatif: string, octets: Buffer): Promise<void> {
  const complet = cheminAbsolu(relatif);
  await mkdir(dirname(complet), { recursive: true });
  await writeFile(complet, octets, { mode: 0o640 });
}

export async function lire(relatif: string): Promise<Buffer> {
  return readFile(cheminAbsolu(relatif));
}

/** Utilisé au démarrage : mieux vaut découvrir un volume non monté à vide. */
export async function preparerRacine(): Promise<void> {
  await mkdir(join(racine()), { recursive: true });
}
