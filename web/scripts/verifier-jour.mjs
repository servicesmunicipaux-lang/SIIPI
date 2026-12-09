// Aucun « aujourd'hui » pris en UTC dans les écrans (JC-018, règle 1.3 de CLAUDE.md).
//
// toISOString() donne le jour de Greenwich : entre minuit et 1 h, heure de Tunis, c'est la veille —
// la date proposée d'un circuit, sa date la plus tardive permise, la feuille de présence ou l'écran
// des pesées s'ouvraient sur hier. Le jour de Tunis vient de aujourdhuiTunis()
// (src/composants/kpi/temps.ts), ou de new Date(Date.now() + 3_600_000). Un calcul sur une date déjà
// connue (« ${jour}T00:00:00Z », Date.UTC(…)) ne regarde pas l'horloge : il reste libre. Le fichier
// généré depuis le contrat (api-types.ts) n'est pas lu.
//
// Lancé par `npm run lint`, après le typage.

import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = fileURLToPath(new URL('..', import.meta.url));
const src = join(racine, 'src');
const exclus = new Set([join(src, 'lib', 'api-types.ts')]);
const JOUR_DE_L_HORLOGE =
  /new Date\(\)\.toISOString\(\)\.slice\(0, ?(4|7|10)\)|new Date\(Date\.now\(\)(?!\s*\+\s*3_?600_?000)[^)]*\)\.toISOString\(/;

// Un commentaire « // » se retire, pas le « // » d'une adresse (https://…).
const sansCommentaire = (ligne) => ligne.replace(/(^|[^:'"`])\/\/.*$/, '$1');

function fichiers(dossier) {
  return readdirSync(dossier).flatMap((nom) => {
    const chemin = join(dossier, nom);
    if (statSync(chemin).isDirectory()) return fichiers(chemin);
    return /\.(ts|tsx)$/.test(nom) && !exclus.has(chemin) ? [chemin] : [];
  });
}

const trouves = [];
const lus = fichiers(src);
for (const chemin of lus) {
  readFileSync(chemin, 'utf8')
    .split('\n')
    .forEach((ligne, i) => {
      const code = sansCommentaire(ligne).trim();
      if (code.startsWith('*') || code.startsWith('/*')) return;
      if (JOUR_DE_L_HORLOGE.test(code)) trouves.push(`${relative(racine, chemin)}:${i + 1}`);
    });
}

if (trouves.length) {
  console.error(`[jour] « Aujourd’hui » pris en UTC : ${trouves.join(', ')}.`);
  console.error('  Le jour est celui de Tunis : aujourdhuiTunis() de src/composants/kpi/temps.ts (règle 1.3, JC-018).');
  process.exit(1);
}
console.log(`[jour] ${lus.length} fichiers lus : aucun « aujourd’hui » pris en UTC.`);
