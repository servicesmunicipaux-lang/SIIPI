// Le témoin de la lecture .xls (décision du 30/11/2026, partie 2) : le même
// formulaire, enregistré en .xlsx et en Excel 97-2003 (.xls, par LibreOffice),
// doit donner à lireXlsForm la MÊME définition, les mêmes erreurs et les mêmes
// avis. Ne lit que les deux fichiers ; rien en base.
//
//   npx tsx tests/outils/comparer_xls.ts <fichier.xlsx> <fichier.xls> [nomFichier]
//
// Écrit une ligne JSON : { egal, xlsx: {valide, questions, …}, xls: {…}, ecarts }.

import { readFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { lireFeuillesXls } from '../../src/services/xls.js';
import { lireFeuillesXlsx } from '../../src/services/xlsx.js';
import { lireXlsForm } from '../../src/services/xlsform.js';

const [cheminXlsx, cheminXls, nom = 'formulaire.xlsx'] = process.argv.slice(2);
const xlsx = readFileSync(cheminXlsx);
const xls = readFileSync(cheminXls);
// Le même nom de fichier pour les deux : sans form_id, le code en est tiré.
const a = lireXlsForm(xlsx, { nomFichier: nom });
const b = lireXlsForm(xls, { nomFichier: nom });

// Les cellules, feuille par feuille : l'écart, s'il y en a, est nommé à la cellule.
const ecarts: string[] = [];
const fa = lireFeuillesXlsx(xlsx);
const fb = lireFeuillesXls(xls);
if (fa.map((f) => f.nom).join('|') !== fb.map((f) => f.nom).join('|')) ecarts.push(`feuilles : ${fa.map((f) => f.nom)} / ${fb.map((f) => f.nom)}`);
for (const f of fa) {
  const g = fb.find((x) => x.nom === f.nom);
  if (!g) continue;
  const lignes = new Map(g.rangees.map((r) => [r.ligne, r]));
  for (const r of f.rangees) {
    const s = lignes.get(r.ligne);
    if (!s) {
      ecarts.push(`${f.nom}:${r.ligne} absente du .xls`);
      continue;
    }
    const n = Math.max(r.cellules.length, s.cellules.length);
    for (let c = 0; c < n; c++) {
      if ((r.cellules[c] ?? '') !== (s.cellules[c] ?? '')) ecarts.push(`${f.nom}:${r.ligne}:${c} ${JSON.stringify(r.cellules[c])} / ${JSON.stringify(s.cellules[c])}`);
    }
  }
  if (g.rangees.length !== f.rangees.length) ecarts.push(`${f.nom} : ${f.rangees.length} lignes / ${g.rangees.length}`);
}

const resume = (r: ReturnType<typeof lireXlsForm>) => ({
  valide: r.valide, erreurs: r.erreurs.length, avis: r.avis.length, questions: r.resume?.questions ?? null,
  neutralises: r.resume?.neutralises ?? null, code: r.definition?.formulaire.id ?? null,
});
const egal = isDeepStrictEqual(a.definition, b.definition) && isDeepStrictEqual(a.erreurs, b.erreurs) && isDeepStrictEqual(a.avis, b.avis);
console.log(JSON.stringify({ egal, cellules_egales: ecarts.length === 0, xlsx: resume(a), xls: resume(b), ecarts: ecarts.slice(0, 20) }));
