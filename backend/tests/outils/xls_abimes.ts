// Le lecteur .xls devant un fichier abîmé (décision du 30/11/2026, partie 2) :
// chaque cas doit donner un REFUS NOMMÉ de lireXlsForm (feuille « classeur »),
// jamais une exception non rattrapée ni une boucle sans fin. Ne lit que le
// fichier de départ ; rien en base.
//
//   npx tsx tests/outils/xls_abimes.ts <fichier.xls>
//
// Écrit une ligne JSON par cas : { cas, valide, message }.

import { readFileSync } from 'node:fs';
import { lireXlsForm } from '../../src/services/xlsform.js';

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
