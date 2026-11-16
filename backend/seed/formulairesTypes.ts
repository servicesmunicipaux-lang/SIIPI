// Les formulaires types de la bibliothèque nationale (jalon F, F1.7) : chargés
// avec le référentiel, sur toute base, production comprise — ce sont des
// références nationales, comme les communes.
//
// Le premier est « Collecte des données primaires », le formulaire de référence
// du relevé de circuit (docs/specs_metier/jalon_f/formulaire_reference/). Il
// passe par le même contrôle que tout téléversement : un formulaire type que
// SIIPI refuserait à une commune ne se charge pas non plus ici.
//
// REJOUABLE. Le même fichier ne crée rien ; un fichier changé devient la version
// suivante, publiée, et la précédente est retirée (« Remplacée par la version n »).
// Le fichier d'origine est écrit sur le volume, rangé par son empreinte, comme
// par la route de téléversement.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import type pg from 'pg';
import { empreinte, ecrire } from '../src/services/fichiers.js';
import { lireXlsForm } from '../src/services/xlsform.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const FORMULAIRES_TYPES = [
  { fichier: 'releve_circuit_reference.xlsx', titreFr: 'Collecte des données primaires', titreAr: 'جمع المعطيات الأولية' },
];

export async function seedFormulairesTypes(client: pg.PoolClient): Promise<void> {
  for (const t of FORMULAIRES_TYPES) {
    const octets = fs.readFileSync(path.resolve(__dirname, 'data', 'formulaires_types', t.fichier));
    const r = lireXlsForm(octets);
    if (!r.valide || !r.definition) {
      throw new Error(`Formulaire type ${t.fichier} refusé par le contrôle : ${r.erreurs.map((e) => e.message).join(' | ')}`);
    }
    const sha = empreinte(octets);
    const chemin = `_formulaires_terrain/${sha.slice(0, 2)}/${sha}.xlsx`;
    const code = r.definition.formulaire.id;
    let form = (await client.query<{ id: string }>(
      'SELECT id FROM formulaires_terrain WHERE commune_id IS NULL AND code = $1 AND deleted_at IS NULL', [code]
    )).rows[0];
    if (form && (await client.query('SELECT 1 FROM formulaires_terrain_versions WHERE formulaire_id = $1 AND fichier_sha256 = $2', [form.id, sha])).rowCount) {
      console.log(`[seed] Formulaire type ${code} : déjà chargé.`);
      continue;
    }
    await ecrire(chemin, octets);
    if (!form) {
      form = (await client.query<{ id: string }>(
        `INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar, est_type) VALUES (NULL, $1, $2, $3, true) RETURNING id`,
        [code, t.titreFr, t.titreAr]
      )).rows[0];
    }
    const numero = (await client.query<{ n: number }>(
      'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [form.id]
    )).rows[0].n;
    await client.query(
      `UPDATE formulaires_terrain_versions SET etat = 'retire', retire_le = now(), motif_retrait = $2
        WHERE formulaire_id = $1 AND etat = 'publie'`,
      [form.id, `Remplacée par la version ${numero}.`]
    );
    await client.query(
      `INSERT INTO formulaires_terrain_versions
         (formulaire_id, numero, etat, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, publie_le)
       VALUES ($1, $2, 'publie', 'televersement', $3, $4, $5, $6, $7, $8, $9, now())`,
      [form.id, numero, JSON.stringify(r.definition), JSON.stringify(r.avis), r.definition.formulaire.version, t.fichier, chemin, sha, octets.length]
    );
    console.log(`[seed] Formulaire type ${code} : version ${numero} chargée et publiée.`);
  }
}
