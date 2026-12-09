// Aucune date reçue par l'API ne se contrôle hors de src/dates.ts (JC-017).
//
// PostgreSQL refuse l'an 0000 et un jour qui n'existe pas : une date qu'une route laissait aller
// jusqu'à lui finissait en erreur 500, au lieu d'un refus qui dise quoi écrire. La forme, le
// calendrier et les bornes d'une date vivent dans src/dates.ts. Ce contrôle refuse, dans les routes :
//   - un motif de date écrit à la main (« \d{4} ») : il oublierait le calendrier ou la borne ;
//   - une date lue brute dans req.query, sans passer par un schéma (.parse) ;
//   - un champ de date ou d'heure déclaré en texte libre (z.string() sans motif) ;
//   - une année reçue en nombre sans borne basse (.min).
// Dans le contrat, qui décrit aussi ce que les routes rendent (« jour: z.string() » y est une
// réponse), seul le motif écrit à la main est refusé : un paramètre se décrit par le schéma de sa route.
//
// Lancé par `npm run lint`, après le typage.

import { readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = fileURLToPath(new URL('..', import.meta.url));
const dossierRoutes = join(racine, 'src', 'routes');
const routes = [
  ...readdirSync(dossierRoutes).filter((nom) => nom.endsWith('.ts')).map((nom) => join(dossierRoutes, nom)),
  join(racine, 'src', 'wapla', 'routes.ts'),
];
// Le contrat vit en plusieurs fichiers depuis le jalon F (openapi/relevesTerrain.ts) : tous sont lus.
const dossierContrat = join(racine, 'src', 'openapi');
const contrat = readdirSync(dossierContrat).filter((nom) => nom.endsWith('.ts')).map((nom) => join(dossierContrat, nom));

const NOMS_DE_DATE = 'jour|date|depuis|jusqua|debut|fin|mois|annee|periode|exercice';
const MOTIF_ECRIT = /\\d\{4\}/;
const LECTURE_BRUTE = new RegExp(`req\\.query\\.(${NOMS_DE_DATE})\\b`);
const TEXTE_LIBRE = /\b(date\w*|\w+Le|jour|mois|depuis|jusqua|debut|fin|heure\w*)\s*:\s*z\.string\(\)(?!\s*\.(regex|datetime|uuid)\()/;
const ANNEE_SANS_BORNE = /\b(annee|exercice)\s*:\s*z\.(coerce\.)?number\(\)(?![^,;]*\.min\()/;

const REGLES = {
  motif: ['motif de date écrit à la main', (code) => MOTIF_ECRIT.test(code)],
  lecture: [
    'date lue brute dans req.query',
    // Un nom de fichier d'export peut reprendre la valeur telle quelle : elle n'atteint pas la base.
    (code) => LECTURE_BRUTE.test(code) && !code.includes('.parse(') && !code.includes('exportable('),
  ],
  texte: ['date ou heure en texte libre', (code) => TEXTE_LIBRE.test(code)],
  annee: ['année reçue sans borne basse', (code) => ANNEE_SANS_BORNE.test(code)],
};

// Un commentaire « // » se retire, pas le « // » d'une adresse (https://…).
const sansCommentaire = (ligne) => ligne.replace(/(^|[^:'"`])\/\/.*$/, '$1');

const trouves = [];
function examiner(chemin, regles) {
  readFileSync(chemin, 'utf8')
    .split('\n')
    .forEach((ligne, i) => {
      const code = sansCommentaire(ligne).trim();
      if (code.startsWith('*') || code.startsWith('/*')) return;
      for (const [nom, enfreint] of regles) if (enfreint(code)) trouves.push(`${relative(racine, chemin)}:${i + 1} — ${nom}`);
    });
}

for (const chemin of routes) examiner(chemin, Object.values(REGLES));
for (const chemin of contrat) examiner(chemin, [REGLES.motif]);

if (trouves.length) {
  console.error(`[dates] Date contrôlée hors de src/dates.ts :\n  ${trouves.join('\n  ')}`);
  console.error('  Prenez jourIso, moisIso, periodeIso, anneeIso, horodatageIso ou heureIso dans src/dates.ts, avec la borne du');
  console.error('  champ ; un paramètre de requête passe par un schéma (.parse), jamais tel quel jusqu’à PostgreSQL.');
  process.exit(1);
}
console.log(`[dates] ${routes.length} fichiers de routes et ${contrat.length} du contrat : aucune date contrôlée hors de src/dates.ts.`);
