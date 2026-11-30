// Les unités des indicateurs se disent dans les deux langues, accordées au nombre (JC-017).
//
// `src/lib/uniteIndicateur.ts` nomme chaque unité du catalogue national
// (`indicateurs_kpi.unite`, écrite en français dans la base) par une clé de
// `unitesIndicateurs`. Une clé absente d'une langue ferait réapparaître le mot de
// la base — « 1 établissements » sur un écran arabe — sans qu'aucun typage ne le
// voie. Chaque unité porte sa forme générale (sans nombre) dans les deux langues ;
// un mot qui se compte porte en plus toutes ses formes dans sa langue : `_one` et
// `_other` en français, `_zero` à `_other` en arabe ; un symbole (« t », « TND/t »)
// n'en porte qu'une.
//
// Lancé par `npm run lint`, après le typage.

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = fileURLToPath(new URL('..', import.meta.url));
const table = readFileSync(join(racine, 'src', 'lib', 'uniteIndicateur.ts'), 'utf8');
const corps = /const CLES: Record<string, string> = \{([\s\S]*?)\n\};/.exec(table);
if (!corps) {
  console.error('[unités] La table CLES de src/lib/uniteIndicateur.ts est introuvable : ce contrôle ne sait plus la lire.');
  process.exit(1);
}
const cles = [...corps[1].matchAll(/:\s*'([A-Za-z]+)'/g)].map((m) => m[1]);
if (cles.length === 0) {
  console.error('[unités] La table CLES ne nomme aucune unité.');
  process.exit(1);
}

const lire = (langue) => JSON.parse(readFileSync(join(racine, 'src', 'locales', `${langue}.json`), 'utf8')).unitesIndicateurs ?? {};
const fr = lire('fr');
const ar = lire('ar');
const FORMES = { fr: ['one', 'other'], ar: ['zero', 'one', 'two', 'few', 'many', 'other'] };

const manques = [];
for (const cle of cles) {
  for (const [langue, d] of [['fr', fr], ['ar', ar]]) {
    if (typeof d[cle] !== 'string' || d[cle].trim() === '') manques.push(`${langue}.json : unitesIndicateurs.${cle}`);
  }
  // Un mot qui a des formes dans une langue les a toutes dans cette langue. « h »
  // est un symbole en français et un mot en arabe (ساعة، ساعتان، ساعات) : la règle
  // est propre à chaque langue.
  for (const [langue, d] of [['fr', fr], ['ar', ar]]) {
    if (!Object.keys(d).some((k) => k.startsWith(`${cle}_`))) continue;
    for (const forme of FORMES[langue]) {
      if (typeof d[`${cle}_${forme}`] !== 'string' || d[`${cle}_${forme}`].trim() === '') manques.push(`${langue}.json : unitesIndicateurs.${cle}_${forme}`);
    }
  }
}
// Une clé de traduction que la table ne nomme pas est une unité qu'aucun écran n'affichera.
const connues = new Set(cles);
for (const [langue, d] of [['fr', fr], ['ar', ar]]) {
  for (const k of Object.keys(d)) {
    if (!connues.has(k.replace(/_(zero|one|two|few|many|other)$/, ''))) manques.push(`${langue}.json : unitesIndicateurs.${k} n'est nommée par aucune unité de la table`);
  }
}

if (manques.length) {
  console.error(`[unités] Unités d'indicateurs incomplètes :\n  ${manques.join('\n  ')}`);
  process.exit(1);
}
console.log(`[unités] ${cles.length} unités d'indicateurs, chacune dans les deux langues avec ses formes du pluriel.`);
