// Aucune date reçue par l'API ne se contrôle hors de src/dates.ts (JC-017), et aucun « aujourd'hui »
// ne se prend ailleurs qu'à Tunis (JC-018).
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
// L'horloge du serveur et la session PostgreSQL sont en UTC : entre minuit et 1 h, heure de Tunis,
// leur « aujourd'hui » est la veille (règle 1.3). Dans tout src/, ce contrôle refuse donc
// CURRENT_DATE et now()::date dans le SQL (app.jour_tunis() à la place), et un jour, un mois ou une
// année pris tel quel sur l'horloge (jourTunis() de src/dates.ts à la place). Dans les migrations à
// partir de la 122, qui a remplacé les anciennes, le jour de la session est refusé aussi.
//
// Lancé par `npm run lint`, après le typage.

import { readFileSync, readdirSync, statSync } from 'node:fs';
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
const modules = (dossier) =>
  readdirSync(dossier).flatMap((nom) => {
    const chemin = join(dossier, nom);
    if (statSync(chemin).isDirectory()) return modules(chemin);
    return nom.endsWith('.ts') ? [chemin] : [];
  });
const toutSrc = modules(join(racine, 'src')).filter((chemin) => chemin !== join(racine, 'src', 'dates.ts'));
const dossierMigrations = join(racine, 'migrations');
const migrationsRecentes = readdirSync(dossierMigrations)
  .filter((nom) => /^\d{3}_.*\.sql$/.test(nom) && Number(nom.slice(0, 3)) >= 122)
  .map((nom) => join(dossierMigrations, nom));

const NOMS_DE_DATE = 'jour|date|depuis|jusqua|debut|fin|mois|annee|periode|exercice';
const MOTIF_ECRIT = /\\d\{4\}/;
const LECTURE_BRUTE = new RegExp(`req\\.query\\.(${NOMS_DE_DATE})\\b`);
const TEXTE_LIBRE = /\b(date\w*|\w+Le|jour|mois|depuis|jusqua|debut|fin|heure\w*)\s*:\s*z\.string\(\)(?!\s*\.(regex|datetime|uuid)\()/;
const ANNEE_SANS_BORNE = /\b(annee|exercice)\s*:\s*z\.(coerce\.)?number\(\)(?![^,;]*\.min\()/;
const JOUR_DE_SESSION = /\bCURRENT_DATE\b|\bcurrent_date\b|\bnow\(\)\s*::\s*date\b/i;
// Le jour de Tunis s'écrit new Date(Date.now() + 3_600_000) : tout autre jour tiré de l'horloge est celui de Greenwich.
const JOUR_DE_L_HORLOGE =
  /new Date\(\)\.(toISOString\(\)\.slice\(0, ?(4|7|10)\)|get(UTC)?(FullYear|Month|Date)\(\))|new Date\(Date\.now\(\)(?!\s*\+\s*3_?600_?000)[^)]*\)\.(toISOString|get(UTC)?(FullYear|Month|Date))\(/;

const REGLES = {
  motif: ['motif de date écrit à la main', (code) => MOTIF_ECRIT.test(code)],
  lecture: [
    'date lue brute dans req.query',
    // Un nom de fichier d'export peut reprendre la valeur telle quelle : elle n'atteint pas la base.
    (code) => LECTURE_BRUTE.test(code) && !code.includes('.parse(') && !code.includes('exportable('),
  ],
  texte: ['date ou heure en texte libre', (code) => TEXTE_LIBRE.test(code)],
  annee: ['année reçue sans borne basse', (code) => ANNEE_SANS_BORNE.test(code)],
  session: ['jour de la session (UTC) dans le SQL : app.jour_tunis()', (code) => JOUR_DE_SESSION.test(code)],
  horloge: ['jour ou année de l’horloge (UTC) : jourTunis()', (code) => JOUR_DE_L_HORLOGE.test(code)],
};

// Un commentaire « // » se retire, pas le « // » d'une adresse (https://…).
const sansCommentaire = (ligne) => ligne.replace(/(^|[^:'"`])\/\/.*$/, '$1');
const sansCommentaireSql = (ligne) => ligne.replace(/--.*$/, '');

const trouves = [];
function examiner(chemin, regles, retirer = sansCommentaire) {
  readFileSync(chemin, 'utf8')
    .split('\n')
    .forEach((ligne, i) => {
      const code = retirer(ligne).trim();
      if (code.startsWith('*') || code.startsWith('/*')) return;
      for (const [nom, enfreint] of regles) if (enfreint(code)) trouves.push(`${relative(racine, chemin)}:${i + 1} — ${nom}`);
    });
}

for (const chemin of routes) examiner(chemin, [REGLES.motif, REGLES.lecture, REGLES.texte, REGLES.annee]);
for (const chemin of contrat) examiner(chemin, [REGLES.motif]);
for (const chemin of toutSrc) examiner(chemin, [REGLES.session, REGLES.horloge]);
for (const chemin of migrationsRecentes) examiner(chemin, [REGLES.session], sansCommentaireSql);

if (trouves.length) {
  console.error(`[dates] Date contrôlée hors de src/dates.ts, ou jour pris hors de Tunis :\n  ${trouves.join('\n  ')}`);
  console.error('  Prenez jourIso, moisIso, periodeIso, anneeIso, horodatageIso ou heureIso dans src/dates.ts, avec la borne du');
  console.error('  champ ; un paramètre de requête passe par un schéma (.parse), jamais tel quel jusqu’à PostgreSQL ;');
  console.error('  « aujourd’hui » est jourTunis() en TypeScript, app.jour_tunis() en SQL.');
  process.exit(1);
}
console.log(
  `[dates] ${routes.length} fichiers de routes, ${contrat.length} du contrat, ${toutSrc.length} modules et ${migrationsRecentes.length} migration(s) récente(s) : ` +
    'aucune date contrôlée hors de src/dates.ts, aucun jour pris hors de Tunis.',
);
