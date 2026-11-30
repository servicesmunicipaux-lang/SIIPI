// Les formulaires types de la bibliothèque nationale (jalon F, F1.7) : chargés
// avec le référentiel, sur toute base, production comprise — ce sont des
// références nationales, comme les communes.
//
// Le premier est « Collecte des données primaires » : LE FORMULAIRE DE LA FNCT,
// tel que Kobo l'exporte, adopté le 16/11/2026 comme formulaire de référence
// (docs/specs_metier/jalon_f/formulaire_reference/). SIIPI le lit tel quel, et
// neutralise ce qui désigne une personne (DECISIONS_2026-11-12 § 3, non tranché).
// Du 26/11 au 30/11/2026, ce fut sa VERSION 2, qui ajoutait engin_terrain (un
// engin de engins.csv) à la branche « Collecte depuis le terrain ». Depuis la
// décision de Karim Larguech du 30/11/2026, c'est de nouveau la VERSION 1 : dans
// cette branche, l'application n'affiche aucune liste d'engin ; le type choisi et
// les chiffres du matricule DÉCRIVENT l'engin (definition.engin_decrit), le trajet
// part, et la commune rattache l'engin décrit dans « Relevés de terrain ». La
// version 2 reste dans le dépôt (formulaire_reference/archives/) et, sur une base
// qui la porte publiée, devient une version retirée, avec son motif — jamais
// effacée ; la version 1 y revient comme version suivante, publiée.
// Il passe par le même contrôle que tout téléversement : un formulaire type que
// SIIPI refuserait à une commune ne se charge pas non plus ici.
// Sa feuille settings ne porte ni form_id ni form_title : le code et les titres
// viennent d'ici.
//
// REJOUABLE. Le fichier de la version publiée ne crée rien ; un autre fichier —
// nouveau, ou celui d'une version retirée qui revient — devient la version
// suivante, publiée, et la précédente est retirée (« Remplacée par la version n »).
// Une version retirée ne se republie pas : elle reste ce qu'elle a été.
// Le fichier d'origine est écrit sur le volume, rangé par son empreinte, comme
// par la route de téléversement.
//
// UN ANCIEN TYPE SE RETIRE, IL NE S'EFFACE PAS. Le formulaire « releve_circuit »
// écrit en F0 a été le formulaire type jusqu'au 16/11/2026 : sur une base qui le
// porte, sa version publiée est retirée avec son motif et il cesse d'être « type ».
// Ses versions restent lisibles, comme toute version retirée.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import type pg from 'pg';
import { empreinte, ecrire } from '../src/services/fichiers.js';
import { lireXlsForm } from '../src/services/xlsform.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const FORMULAIRES_TYPES = [
  {
    fichier: 'collecte_donnees_primaires_fnct.xlsx',
    code: 'collecte_donnees_primaires',
    titreFr: 'Collecte des données primaires',
    titreAr: 'جمع المعطيات الأولية',
    // Le motif du retrait de la version précédente, quand CE fichier la remplace.
    // Il est lié à l'empreinte du fichier qui remplace : un fichier changé plus
    // tard n'hériterait pas d'un motif qui ne serait plus le sien.
    remplacements: [
      {
        sha256: 'b784cecb7f76fd1376551f3ebc33379cf90729f97b89e03aeaf1ee56dd905814',
        motif: 'décision du 26/11/2026 : la version 2 du formulaire de la FNCT ajoute, dans la branche « Collecte depuis le terrain », l’engin de la liste (engin_terrain) ; sans lui, aucune trace ne pouvait y partir.',
      },
      {
        sha256: '534bba4fa428dc3b9cb0ff1346e7f18d11a6d49236579b9e6ea34cb2ef921847',
        motif: 'décision du 30/11/2026 : la version 1 du formulaire de la FNCT redevient le formulaire de référence ; dans la branche « Collecte depuis le terrain », aucune liste d’engin n’est affichée, le type et les chiffres du matricule décrivent l’engin, que la commune rattache (Relevés de terrain).',
      },
    ],
  },
];

const ANCIENS_TYPES = [
  {
    code: 'releve_circuit',
    motif: 'Remplacé le 16/11/2026 par le formulaire de la FNCT « Collecte des données primaires » (collecte_donnees_primaires), adopté comme formulaire de référence.',
  },
];

export async function seedFormulairesTypes(client: pg.PoolClient): Promise<void> {
  for (const t of FORMULAIRES_TYPES) {
    const octets = fs.readFileSync(path.resolve(__dirname, 'data', 'formulaires_types', t.fichier));
    const r = lireXlsForm(octets, { nomFichier: t.fichier, code: t.code, titre: { fr: t.titreFr, ar: t.titreAr } });
    if (!r.valide || !r.definition) {
      throw new Error(`Formulaire type ${t.fichier} refusé par le contrôle : ${r.erreurs.map((e) => e.message).join(' | ')}`);
    }
    const sha = empreinte(octets);
    const chemin = `_formulaires_terrain/${sha.slice(0, 2)}/${sha}.xlsx`;
    const code = r.definition.formulaire.id;
    let form = (await client.query<{ id: string }>(
      'SELECT id FROM formulaires_terrain WHERE commune_id IS NULL AND code = $1 AND deleted_at IS NULL', [code]
    )).rows[0];
    // « Déjà chargé » : la version PUBLIÉE porte ce fichier. Une version retirée qui
    // le porte ne suffit pas : le 30/11/2026, la version 1 revient après la 2.
    if (form && (await client.query(
      `SELECT 1 FROM formulaires_terrain_versions WHERE formulaire_id = $1 AND fichier_sha256 = $2 AND etat = 'publie'`, [form.id, sha]
    )).rowCount) {
      console.log(`[seed] Formulaire type ${code} : déjà chargé.`);
    } else {
      await ecrire(chemin, octets);
      if (!form) {
        form = (await client.query<{ id: string }>(
          // Inscrit d'abord comme formulaire national ordinaire : la base refuse un « type »
          // sans version publiée (migration 109). Il devient type une fois sa version publiée.
          `INSERT INTO formulaires_terrain (commune_id, code, titre_fr, titre_ar) VALUES (NULL, $1, $2, $3) RETURNING id`,
          [code, t.titreFr, t.titreAr]
        )).rows[0];
      }
      const numero = (await client.query<{ n: number }>(
        'SELECT COALESCE(max(numero), 0) + 1 AS n FROM formulaires_terrain_versions WHERE formulaire_id = $1', [form.id]
      )).rows[0].n;
      await client.query(
        `UPDATE formulaires_terrain_versions SET etat = 'retire', retire_le = now(), motif_retrait = $2
          WHERE formulaire_id = $1 AND etat = 'publie'`,
        [form.id, ((m) => (m ? `Remplacée par la version ${numero} — ${m}` : `Remplacée par la version ${numero}.`))(
          t.remplacements.find((r) => r.sha256 === sha)?.motif
        )]
      );
      await client.query(
        `INSERT INTO formulaires_terrain_versions
           (formulaire_id, numero, etat, origine, definition, avis, version_xlsform, fichier_nom, fichier_chemin, fichier_sha256, fichier_taille, publie_le)
         VALUES ($1, $2, 'publie', 'televersement', $3, $4, $5, $6, $7, $8, $9, now())`,
        [form.id, numero, JSON.stringify(r.definition), JSON.stringify(r.avis), r.definition.formulaire.version, t.fichier, chemin, sha, octets.length]
      );
      console.log(`[seed] Formulaire type ${code} : version ${numero} chargée et publiée.`);
    }
    await client.query('UPDATE formulaires_terrain SET est_type = true WHERE id = $1 AND NOT est_type', [form.id]);
  }

  for (const ancien of ANCIENS_TYPES) {
    const f = (await client.query<{ id: string }>(
      'SELECT id FROM formulaires_terrain WHERE commune_id IS NULL AND code = $1 AND deleted_at IS NULL', [ancien.code]
    )).rows[0];
    if (!f) continue;
    const retirees = await client.query(
      `UPDATE formulaires_terrain_versions SET etat = 'retire', retire_le = now(), motif_retrait = $2
        WHERE formulaire_id = $1 AND etat = 'publie'`,
      [f.id, ancien.motif]
    );
    const detype = await client.query('UPDATE formulaires_terrain SET est_type = false, updated_at = now() WHERE id = $1 AND est_type', [f.id]);
    if (retirees.rowCount || detype.rowCount) console.log(`[seed] Ancien formulaire type ${ancien.code} : retiré (jamais effacé). ${ancien.motif}`);
  }
}
