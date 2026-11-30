// Le lecteur .xls devant un fichier abîmé (décision du 30/11/2026, partie 2) :
// chaque cas doit donner un REFUS NOMMÉ de lireXlsForm (feuille « classeur »),
// jamais une exception non rattrapée ni une boucle sans fin. Ne lit que le
// fichier de départ ; rien en base.
//
//   npx tsx tests/outils/xls_abimes.ts <fichier.xls>
//
// Écrit une ligne JSON par cas : { cas, valide, message }.
//
// Puis trois flux BIFF fabriqués (sans conteneur, lus par lireClasseurBiff), pour
// le coût de la lecture : un fichier de 8 Mo ne doit jamais faire relire tout son
// flux par chacune de ses feuilles. Une ligne JSON par cas : { cas, refus, feuilles, ms }.

import { readFileSync } from 'node:fs';
import { lireXlsForm } from '../../src/services/xlsform.js';
import { lireClasseurBiff } from '../../src/services/xls.js';

const sain = readFileSync(process.argv[2]);
const cas: Array<[string, Buffer]> = [
  ['tronque_en_tete', sain.subarray(0, 300)],
  ['tronque_moitie', sain.subarray(0, Math.floor(sain.length / 2))],
  ['signature_seule', Buffer.concat([sain.subarray(0, 8), Buffer.alloc(1024, 0xff)])],
  ['secteurs_brouilles', (() => {
    const b = Buffer.from(sain);
    // Le corps est brouillé, l'en-tête gardé : la table d'allocation pointe dans le vide.
    for (let i = 512; i < b.length; i += 7) b[i] = (b[i] * 31 + 17) & 0xff;
    return b;
  })()],
  ['fat_en_boucle', (() => {
    const b = Buffer.from(sain);
    // Le premier secteur de la table d'allocation se désigne lui-même : une chaîne en boucle.
    const premierFat = b.readUInt32LE(0x4c);
    const decalage = (premierFat + 1) * 512;
    for (let i = 0; i < 128; i++) b.writeUInt32LE(i, decalage + 4 * i);
    return b;
  })()],
];
for (const [nom, octets] of cas) {
  const debut = Date.now();
  let ligne: Record<string, unknown>;
  try {
    const r = lireXlsForm(octets, { nomFichier: 'abime.xls' });
    ligne = { cas: nom, valide: r.valide, feuille: r.erreurs[0]?.feuille ?? null, message: r.erreurs[0]?.message ?? null };
  } catch (e) {
    ligne = { cas: nom, exception: String(e) };
  }
  console.log(JSON.stringify({ ...ligne, ms: Date.now() - debut }));
}

// ---------------------------------------------------------------------------
// Les flux fabriqués
// ---------------------------------------------------------------------------
const enregistrement = (type: number, donnees: Buffer = Buffer.alloc(0)) => {
  const b = Buffer.alloc(4 + donnees.length);
  b.writeUInt16LE(type, 0);
  b.writeUInt16LE(donnees.length, 2);
  donnees.copy(b, 4);
  return b;
};
const BOF = () => enregistrement(0x0809, Buffer.from([0x00, 0x06, 0x10, 0x00, 0, 0, 0, 0]));
const EOF = () => enregistrement(0x000a);
// BOUNDSHEET : position (4 octets), visibilité, type 0 (feuille de calcul), nom court.
const declaration = (position: number, nom: string) => {
  const d = Buffer.alloc(8 + nom.length);
  d.writeUInt32LE(position, 0);
  d[6] = nom.length;
  d.write(nom, 8, 'latin1');
  return enregistrement(0x0085, d);
};
/** Le classeur : son en-tête, n déclarations de feuille (positions données par `position(k)`), sa fin. */
function classeur(n: number, position: (k: number, tailleEnTete: number) => number, suite: (tailleEnTete: number) => Buffer[]) {
  const tailleEnTete = BOF().length + n * declaration(0, 'f0000').length + EOF().length;
  const tete = [BOF(), ...Array.from({ length: n }, (_, k) => declaration(position(k, tailleEnTete), `f${String(k).padStart(4, '0')}`)), EOF()];
  return Buffer.concat([...tete, ...suite(tailleEnTete)]);
}
// Un enregistrement d'un type que la lecture ignore, sans données : 4 octets.
const remplissage = (n: number) => Buffer.concat(Array.from({ length: n }, () => enregistrement(0x00ff)));
const taille = BOF().length;
const fabriques: Array<[string, Buffer]> = [
  // Plus de 255 feuilles déclarées.
  ['feuilles_innombrables', classeur(300, (k, t) => t + k * taille, () => Array.from({ length: 300 }, BOF))],
  // Deux feuilles (ici, dix mille) déclarées au même endroit : chacune relirait le même flux.
  ['feuilles_superposees', classeur(10_000, (_, t) => t, () => [BOF(), remplissage(1_500_000)])],
  // 255 feuilles réelles, puis 1,5 million d'enregistrements sans fin de feuille :
  // chaque feuille s'arrête au début de la suivante, la lecture reste linéaire.
  ['feuilles_sans_fin', classeur(255, (k, t) => t + k * taille, () => [...Array.from({ length: 255 }, BOF), remplissage(1_500_000)])],
];
for (const [nom, flux] of fabriques) {
  const debut = Date.now();
  let ligne: Record<string, unknown>;
  try {
    ligne = { cas: nom, refus: null, feuilles: lireClasseurBiff(flux).length, octets: flux.length };
  } catch (e) {
    ligne = { cas: nom, refus: e instanceof Error ? e.message : String(e), feuilles: null, octets: flux.length };
  }
  console.log(JSON.stringify({ ...ligne, ms: Date.now() - debut }));
}
