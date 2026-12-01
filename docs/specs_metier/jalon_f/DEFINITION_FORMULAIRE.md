# Jalon F — la définition JSON d'un formulaire de terrain (format `siipi-formulaire/1`)

**Statut :** contrat en vigueur depuis la v0.15.100 (F1). **Producteur :** `backend/src/services/xlsform.ts` (`lireXlsForm`), seul
endroit où un XLSForm devient une définition. **L'éditeur de SIIPI (F1b, v0.15.102) n'est pas un second producteur** : l'arbre qu'il construit
est écrit en XLSForm (`backend/src/services/xlsformEcriture.ts`), puis relu par `lireXlsForm` ; la définition gardée est celle que ce contrôle
produit, et le classeur écrit devient le fichier d'origine de la version (export Kobo : `GET /formulaires-terrain/versions/{id}/export`). **Lecteurs :** l'application mobile (F3), l'éditeur de formulaires (F1b, F8), l'aperçu du portail
(`web/src/composants/terrain/ApercuFormulaire.tsx`). Toute évolution de ce format change ce document **et** le producteur dans le même commit ;
un changement incompatible change le numéro de format (`siipi-formulaire/2`), et l'application refuse un format qu'elle ne connaît pas.

La définition est gardée avec sa version (`formulaires_terrain_versions.definition`, migration 108), figée dès la publication. Elle se lit par
`GET /formulaires-terrain/versions/{id}` (champ `definition`). Le fichier d'origine reste disponible par `GET /formulaires-terrain/versions/{id}/fichier`,
pour être rouvert dans Kobo ; l'application ne le lit jamais.

Le contenu admis est le sous-ensemble arrêté au cadrage (`F0_CADRAGE.md` § 3) et ses conventions (§ 4), lus depuis le 16/11/2026 de façon à
**accepter tel quel le formulaire de la FNCT** (`formulaire_reference/collecte_donnees_primaires_fnct.xlsx`, export Kobo ; du 26/11 au
30/11/2026, sa version 2, qui ajoutait `engin_terrain` à la branche « Collecte depuis le terrain » ; depuis le 30/11/2026, de nouveau
sa version 1, où cette branche **décrit** l'engin, § 5.1 — la version 2 est dans `formulaire_reference/archives/`). Ce qui en sort est
**refusé au téléversement**, avec la feuille, la ligne et la raison : une définition enregistrée ne contient donc jamais un type, une colonne ou
une fonction que l'application n'aurait pas à lire. Ce qui désigne une personne n'est pas refusé : il est **neutralisé** (§ 8) — présent dans
la définition, marqué, jamais affiché, collecté ni envoyé.

## 0. Le classeur lu : `.xlsx` ou `.xls` (décision du 30/11/2026, partie 2)

Un XLSForm se dépose en `.xlsx` (Office Open XML, tel que Kobo l'exporte) **ou en `.xls`** (Excel 97-2003, tel qu'un tableur l'enregistre
souvent sur un téléphone ou un ancien poste), au portail comme depuis l'application de terrain (`POST /terrain/formulaires/import`,
`API_TERRAIN.md` § 4bis). Le format se reconnaît **dans les octets**, jamais au nom du fichier : `PK` (archive zip) pour un `.xlsx`,
`D0 CF 11 E0 A1 B1 1A E1` (conteneur CFB/OLE2) pour un `.xls`.

| | `.xlsx` | `.xls` |
|---|---|---|
| Lecteur | `backend/src/services/xlsx.ts` (zip, `fast-xml-parser`) | `backend/src/services/xls.ts` (CFB, puis flux BIFF8 « Workbook »), écrit pour SIIPI, sans dépendance |
| Ce qui est lu | Toutes les feuilles, par leur nom ; textes, nombres, booléens, dernière valeur calculée d'une formule | Les feuilles de calcul (`BOUNDSHEET`) ; textes (table `SST` et ses `CONTINUE`, `LABELSST`, `LABEL`), nombres (`NUMBER`, `RK`, `MULRK`), booléens et erreurs (`BOOLERR`), formules par leur dernière valeur (`FORMULA`, et `STRING` pour un texte) |
| Rendu | Une structure de feuilles commune — nom, rangées numérotées comme dans le tableur, cellules en texte — que `lireXlsForm` lit sans savoir d'où elle vient. Un booléen se lit « oui » ou « non », une erreur se lit vide, un nombre s'écrit sous sa forme la plus courte (« 1 », « 0.5 ») | Idem |
| Refusé, en le nommant | Archive illisible ; pas de classeur dedans | Classeur protégé par un mot de passe (`FILEPASS`, ou `.xlsx` chiffré, qui est lui aussi un conteneur CFB) ; Excel 5.0/95 et plus ancien ; conteneur rompu (secteur hors du fichier, chaîne en boucle, flux tronqué) ; document Word ou PowerPoint ; plus de 255 feuilles déclarées, ou deux feuilles déclarées au même endroit du flux |
| Coût | — | **Linéaire en la taille du fichier** : chaque feuille ne se lit que jusqu'au début de la suivante dans le flux, et seules `survey`, `choices` et `settings` sont lues. Sans ces bornes, un fichier de 8 Mo qui déclare des milliers de feuilles pointant au même endroit bloquait l'API (relecture du 30/11/2026) |

**La même définition, quel que soit le format.** Le formulaire de la FNCT (version 1) et une feuille d'essai, enregistrés en `.xlsx` et en
`.xls` par LibreOffice 25.2, donnent à `lireXlsForm` les mêmes cellules, la même définition, les mêmes erreurs et les mêmes avis : c'est le
témoin `backend/tests/outils/comparer_xls.ts`, rejoué par la campagne `import-terrain`. Le fichier d'origine est gardé tel quel, rangé par son
empreinte sous l'extension de son format (`_formulaires_terrain/xx/<sha256>.xls`), et rendu avec son type (`application/vnd.ms-excel`).

## 1. Racine

```json
{
  "format": "siipi-formulaire/1",
  "formulaire": { "id": "releve_circuit", "titre": { "fr": "Relevé de circuit", "ar": null }, "version": "2026111601",
                  "langue_defaut": "fr", "langues": ["fr", "ar"] },
  "questions": [ /* nœuds, dans l'ordre de la feuille survey */ ],
  "listes": { "type_point": [ /* choix */ ] },
  "listes_siipi": [ { "nom": "siipi_engins", "colonnes": ["name", "label", "immatriculation", "type", "type_formulaire", "classe_collecte", "capacite_m3"], "questions": ["engin", "matricule_engin"] } ],
  "fichiers": [ { "fichier": "engins.csv", "liste_siipi": "siipi_engins",
                  "colonnes": { "name": "name", "label": "label", "matricule": "immatriculation", "id_commune": "commune:code_municipalite", "type_engin": "type" },
                  "questions": ["engin", "matricule_engin"] } ],
  "trace": { "question": "trajet", "intervalle_s": 5, "distance_m": null, "intervalle_origine": "formulaire",
             "reglage_kobo": "unset capture=location interval=5" },
  "troncon": null,
  "point": "group_yr3lt49",
  "engin_decrit": { "type": "Type_d_engin", "matricule": "chiffres_matricule", "groupe": "group_kp8ox73" },
  "neutralises": [ { "nom": "username", "ligne": 6, "type": "username", "motif_fr": "…", "motif_ar": "…", "point_ouvert": "DECISIONS_2026-11-12.md § 3, points ouverts 1 et 2" } ]
}
```

| Champ | Type | Sens |
|---|---|---|
| `format` | texte | Toujours `siipi-formulaire/1` pour ce document. |
| `formulaire.id` | texte | Le `form_id` de la feuille `settings`. **Sans `form_id`** (le formulaire de la FNCT n'en a pas, ni de `settings` autre que `style`) : le code donné au téléversement (`code`), ou, pour une nouvelle version, le code du formulaire ; à défaut, le nom du fichier sans extension, ramené à un identifiant (`collecte_donnees_primaires_fnct`) — avec un avis qui dit d'où il vient. Un `code` donné à la création l'emporte sur `form_id` (avis). Le code SIIPI du formulaire peut en différer (copie). |
| `formulaire.titre` | libellé | `form_title`, en français ; `form_title::العربية (ar)` s'il existe. **Sans `form_title`** : le titre donné au téléversement (`titreFr`, `titreAr`), sinon le nom du fichier (avis). |
| `formulaire.version` | texte ou `null` | La valeur `version` de `settings`, telle quelle. Le numéro de version de SIIPI est à part (`numero`). |
| `formulaire.langue_defaut` | `fr` ou `ar` | `default_language` lu ; à défaut, `fr`. |
| `formulaire.langues` | liste | Les langues réellement présentes dans les libellés (`fr`, `ar`). Sans `ar` : avis « Aucun libellé arabe ». |
| `questions` | liste de nœuds | L'arbre des questions et des groupes (§ 2). |
| `listes` | objet | Les listes de choix de la feuille `choices` **employées** par une question (§ 3). Une liste déclarée et jamais employée est laissée (avis). |
| `listes_siipi` | liste | Les listes servies par SIIPI qu'emploie le formulaire (§ 4), par des éléments non neutralisés. |
| `fichiers` | liste | Chaque fichier externe du formulaire (`engins.csv`, `siipi_engins.csv`…), la liste SIIPI qui le sert et la source de chacune de ses colonnes (§ 4). |
| `trace` | objet ou `null` | Les réglages du trajet (§ 5) ; `null` sans question `trajet`. |
| `troncon` | texte ou `null` | Le nom du groupe des questions de tronçon (`troncon`) s'il existe. |
| `point` | texte ou `null` | Le nom du groupe répété des points : `point`, ou la répétition repérée par son `geopoint` (§ 5). |
| `engin_decrit` | objet ou `null` | L'engin **décrit** par le formulaire (décision du 30/11/2026, § 5.1) : la question du type d'engin, celle du matricule, et leur groupe (`null` : la racine). `null` si le formulaire ne le décrit pas. Ajouté sans changer le numéro de format : une définition qui ne le porte pas est complétée par l'API au service (`definitionServie`), et l'application lit son absence comme `null`. |
| `neutralises` | liste | Chaque élément neutralisé : `nom`, `ligne`, `type`, `motif_fr`, `motif_ar`, `point_ouvert` (§ 8). |

Un **libellé** est toujours un objet `{ "fr": texte|null, "ar": texte|null }`. Un champ facultatif absent vaut `null` (jamais une chaîne vide).
L'application affiche la langue de l'agent si elle est présente, sinon l'autre.

## 2. Nœuds

Chaque ligne de la feuille `survey` (hors `end_group`, `end_repeat`) donne un nœud :

| Champ | Type | Source XLSForm |
|---|---|---|
| `type` | texte | Voir la liste ci-dessous. `begin_group` → `groupe`, `begin_repeat` → `repetition`. |
| `nom` | texte | `name` ; unique dans tout le formulaire. |
| `ligne` | entier | La ligne du tableur (1 = en-têtes), pour relier un constat ou une collecte au fichier. |
| `role` | texte ou `null` | Le rôle réservé par SIIPI : `troncon`, `point`, `trajet`, `trajet_intervalle_s`, `trajet_distance_m` (§ 5). |
| `libelle` | libellé ou `null` | `label`, `label::Français (fr)`, `label::العربية (ar)`. Une colonne `label` sans langue est lue comme français. |
| `indice` | libellé ou `null` | `hint` et ses traductions. |
| `requis` | booléen | `required` (`yes`, `true`, `true()`, `oui`, `1` → vrai). |
| `message_requis` | libellé ou `null` | `required_message`. |
| `relevant` | texte ou `null` | Expression XPath, **en texte, non évaluée par SIIPI** (§ 6). |
| `contrainte` | texte ou `null` | `constraint`, en texte (§ 6). Sans `constraint_message` : avis. |
| `message_contrainte` | libellé ou `null` | `constraint_message`. |
| `calcul` | texte ou `null` | `calculation`, en texte (§ 6). |
| `filtre_choix` | texte ou `null` | `choice_filter`, en texte. Il nomme **en nu une colonne de la liste filtrée** (sémantique ODK) : une colonne de la feuille `choices` (`gouv_id`) ou du fichier externe (`id_commune`, `type_engin` de `engins.csv`), même quand une question porte le même nom ; `${nom}` désigne une question. |
| `defaut` | texte ou `null` | `default`, tel quel — sauf sur `trajet`, où le réglage écrit par Kobo (`unset capture=location interval=5`) est lu dans `trace` et `defaut` vaut `null`. |
| `parametres` | objet | `parameters` lu en `clé → valeur` : seuls `max-pixels` (image) et `randomize=false` (choix, sans effet) sont admis. |
| `liste` | texte ou `null` | Pour `select_one` / `select_multiple` : le nom de la liste dans `listes`. |
| `liste_siipi` | texte ou `null` | Pour `select_one_from_file` : la liste SIIPI qui sert le fichier (`siipi_engins` pour `engins.csv`) ; `null` si l'élément est neutralisé. |
| `fichier` | texte ou `null` | Pour `select_one_from_file` : le fichier tel que le formulaire le nomme (`engins.csv`, `personnel.csv`). |
| `neutralise` | objet ou `null` | `{ "motif_fr", "motif_ar", "point_ouvert" }` : l'élément est neutralisé (§ 8). `null` sinon. |
| `enfants` | liste de nœuds | Seulement pour `groupe` et `repetition`. |

**Types** (`type`) : `text`, `integer`, `decimal`, `date`, `datetime`, `note`, `calculate`, `select_one`, `select_multiple`,
`select_one_from_file`, `image`, `audio`, `geopoint`, `geotrace`, `groupe`, `repetition`, et les métadonnées `start`, `end`, `today`
— remplies par l'application sans question : début et fin de la session (instants avec décalage), jour de Tunis. Les métadonnées
`start-geopoint`, `username`, `deviceid`, `phonenumber`, `audit` figurent avec ce type, **toujours neutralisées** (§ 8).

**Structure.** Un groupe peut en contenir d'autres ; une répétition ne contient jamais une autre répétition. Le groupe `troncon` est hors de toute
répétition ; la répétition `point` est hors de `troncon` (l'application rattache le point au tronçon en cours) ; la question `trajet` est à la
racine.

**Refusés au téléversement** (le message est celui du cadrage § 3) : `video` (la vidéo est un objet libre, F5), `or_other`, `geoshape`,
`time`, `range`, `rank`, `barcode`, `file`, `acknowledge` et tout autre type ; les colonnes `appearance`, `read_only`, `repeat_count`,
`trigger`, `media::…`, `file` remplie et toute colonne inconnue remplie ; `randomize=true`, `seed` ; les réglages de trace dans `parameters` ;
dans `settings`, `public_key`, `submission_url`, `auto_send`, `auto_delete`. `style` est ignoré (avis). `start-geopoint`, `username`,
`deviceid`, `phonenumber`, `audit` ne sont plus refusés depuis le 16/11/2026 : ils sont neutralisés (§ 8).

## 3. Listes de choix

```json
"listes": {
  "type_point": [
    { "nom": "point_noir", "libelle": { "fr": "Point noir", "ar": "نقطة سوداء" }, "colonnes": {} }
  ]
}
```

`nom` est le `name` du choix (sans espace, unique dans sa liste) ; `libelle` exige le français ; `colonnes` porte les autres colonnes remplies de
la ligne (colonnes de filtre, par exemple `gouv_id`), que `filtre_choix` peut nommer. Une liste dont le nom commence par `siipi_` ne se déclare
pas dans `choices` : ses lignes sont refusées.

## 4. Listes servies par SIIPI (`listes_siipi`)

Une question `select_one_from_file siipi_x.csv`, ou un appel `pulldata('siipi_x', 'colonne', 'colonne', valeur)`, emploie une liste que SIIPI
sert pour la commune de l'agent et met à jour à chaque synchronisation (F2, F3). Seules trois listes sont servies ; leurs colonnes sont
fixées par le cadrage § 4.2 :

| Liste | Colonnes |
|---|---|
| `siipi_engins` | `name`, `label`, `immatriculation`, `type`, `type_formulaire` (catégorie du formulaire, migration 117), `classe_collecte`, `capacite_m3` (engins en service ; jamais de nom de chauffeur) |
| `siipi_circuits` | `name`, `label`, `code`, `mode_collecte`, `poste`, `voyages_par_jour`, `vehicule_id` |
| `siipi_points` | `name`, `label`, `circuit_id`, `voyage`, `ordre`, `type`, `lat`, `lng` |

`siipi_personnel` est **réservée et non servie** tant que le point ouvert 2 (`DECISIONS_2026-11-12.md` § 3) n'est pas tranché : la question
qui l'emploie est **neutralisée** (§ 8), le formulaire n'est pas refusé. Tout autre nom `siipi_…` est refusé ; un `pulldata` sur une colonne
absente du tableau est refusé.

Chaque entrée de `listes_siipi` dit la liste, ses colonnes, et les questions qui la choisissent (par `select_one_from_file` ou `pulldata`).
L'application ajoute en fin de chaque liste servie le choix `autre` (« Autre », « أخرى »), qui ouvre la saisie hors liste ; `pulldata` rend une
chaîne vide pour `autre`.

### 4.1 Les fichiers externes et leur correspondance (`fichiers`)

Un formulaire Kobo nomme ses fichiers joints (`select_one_from_file engins.csv`, `pulldata('engins', …)`). SIIPI les sert **depuis une liste
SIIPI de la commune de l'agent, avec les colonnes que le formulaire emploie**, par une table de correspondance tenue dans le code
(`CORRESPONDANCES_FICHIERS`, `backend/src/services/xlsform.ts`) :

| Fichier du formulaire | Liste SIIPI | Colonnes du fichier ← source dans SIIPI |
|---|---|---|
| `siipi_engins.csv`, `siipi_circuits.csv`, `siipi_points.csv` | la liste du même nom | chaque colonne du tableau ci-dessus, telle quelle |
| `engins.csv` (formulaire de la FNCT : la question `engin` de la branche « Télécharger depuis la plateforme » ; `engin_terrain` dans la version 2, retirée le 30/11/2026) | `siipi_engins` | `name` ← `name` ; `label` ← `label` ; `matricule` ← `immatriculation` ; `id_commune` ← `commune:code_municipalite` (le code municipal de la commune de l'agent, le même sur chaque ligne : celui des choix `commune` du formulaire) ; `type_engin` ← `type_formulaire` (la catégorie du formulaire : `benne`, `tracteur`, sinon vide — `app.type_formulaire_engin`, migrations 117 et 118) |

Chaque entrée de `fichiers` porte `fichier` (tel qu'écrit), `liste_siipi`, `colonnes` (colonne du fichier → source ; une source `commune:…` est
une valeur de la commune) et `questions`. Un `pulldata` ou un `choice_filter` ne peut nommer qu'une colonne du fichier. **Un fichier absent de
la table est refusé, nommé** (« le fichier vehicules.csv ne correspond à aucune liste servie par SIIPI »). **`personnel.csv` n'est jamais
servi** : il porte des noms d'agents ; la question qui le nomme est neutralisée (§ 8). Le service lui-même (le CSV envoyé au téléphone)
viendra en F2–F3 ; il suivra cette table. Les choix `benne` et `tracteur` de la liste `type_engin` du formulaire de la FNCT ne sont
pas des valeurs de `vehicules.type` (`benne_tasseuse`…) : depuis la migration 117, `type_engin` est servi depuis `type_formulaire`, la
catégorie du formulaire, et le filtre `type_engin=${type_engin}` retient une benne tasseuse. **L'API sert la correspondance du jour**,
pas celle figée à la publication (`definitionServie`, `terrain.routes.ts`).

## 5. La trace (`trace`) et les noms réservés

| Nom | Doit être | Effet |
|---|---|---|
| `trajet` | une question `geotrace`, à la racine, une seule | Le trajet de la session, enregistré par l'application (F4). |
| `trajet_intervalle_s` | un `calculate` dont le calcul est un entier de 1 à 60 | Intervalle par défaut, en secondes. |
| `trajet_distance_m` | un `calculate` vide (`''`) ou un nombre de 5 à 100 | Distance minimale entre deux points, en mètres. |
| `troncon` | un `begin_group`, hors répétition | Ses questions sont posées à chaque tronçon. |
| `point` | un `begin_repeat`, hors de `troncon` | Ses questions sont posées à chaque point posé sur la carte. |
| `siipi_…` | jamais un nom de question | Réservé aux listes. |

**La répétition des points repérée.** Sans répétition nommée `point`, la première répétition non neutralisée, hors de `troncon`, qui
contient un `geopoint` (directement ou dans un groupe) est lue comme la répétition des points relevés : son `role` vaut `point`, son nom va
dans `definition.point`, et un avis le dit. C'est le cas du formulaire de la FNCT (`group_yr3lt49`, « Points », ligne 67 de la version 2,
66 de la version 1).

`trace` vaut `{ "question": "trajet", "intervalle_s": n, "distance_m": n|null, "intervalle_origine": "formulaire"|"defaut", "reglage_kobo": texte|null }` :
sans réglage, l'intervalle est 5 s (`defaut`, avec un avis). **Le réglage écrit par Kobo dans `default`** du `trajet`
(`unset capture=location interval=5`, formulaire de la FNCT ligne 66 de la version 2, 65 de la version 1) est lu : `interval=n` (1 à 60) donne l'intervalle (`formulaire`, avis
« lu comme un réglage »), le texte est gardé dans `reglage_kobo`, et `defaut` du nœud vaut `null` ; il n'est jamais refusé. Un intervalle
absent ou hors bornes laisse 5 s, avec un avis ; `trajet_intervalle_s`, s'il existe aussi, l'emporte (avis). Les réglages sont des
`calculate` (ou le `default` de Kobo) et non la colonne `parameters`
(option B du cadrage § 4.3) : **écart à la spécification, à valider** par Nacer et Karim Larguech (point toujours ouvert ; F1 a
construit cette variante) — pyxform refuse `capture` et `interval` sur un `geotrace`.
**Une seule trace par formulaire :** tout `geotrace` qui ne s'appelle pas `trajet` est refusé, même dans `point` ; une seconde
trace n'appartiendrait ni à la session ni à un engin (`DECISIONS_2026-11-12.md` § 3, non tranché).
Une valeur `default` qui porte une fonction ou un `${…}` est contrôlée comme une expression (même liste de fonctions).
L'agent peut changer l'intervalle sur le téléphone (F4). Un nom réservé employé pour autre chose est refusé.

### 5.1 L'engin décrit (`engin_decrit`, décision du 30/11/2026)

Une trace appartient à la collecte et à son engin (`DECISIONS_2026-11-12.md` § 3, point ouvert 1). Un engin est **désigné** (choisi
dans une liste servie, `siipi_engins` ou `engins.csv`), **proposé** (« autre » précisé), ou, depuis la décision du 30/11/2026,
**décrit** : le formulaire pose le type de l'engin et les chiffres de son matricule, sans liste. C'est la branche « Collecte depuis le
terrain » du formulaire de la FNCT (version 1) : `Type_d_engin` (liste `mi5oe36` : benne, tracteur, « Autre » `OTHER`) et
`chiffres_matricule` (« 4 à 6 chiffres du matricule »), dans le groupe `group_kp8ox73`.

**La règle de repérage**, la même pour tout formulaire (`enginDecritDe`, `xlsform.ts`) : le premier groupe — ou la racine —, hors de
toute répétition et hors du groupe `troncon`, qui porte **directement**, non neutralisées :

- une question **`select_one`** (une liste de la feuille `choices`, jamais un fichier servi) dont le **nom**, ramené sans accents, sans
  casse ni séparateurs, est `typedengin`, `typeengin`, `typedengins`, `typeengins` ou `typedelengin` (`Type_d_engin`, `type_engin`…) ;
- une question **`text` ou `integer`** dont le nom ramené est `matricule`, `chiffresmatricule`, `chiffresdumatricule`, `matriculeengin`,
  `matriculedelengin`, `immatriculation`, `chiffresimmatriculation` ou `chiffresdelimmatriculation`.

Le repérage se fait par les **noms**, que Kobo écrit d'après le libellé et que l'éditeur de SIIPI propose : un libellé seul (« Type »,
« Matricule ») nommerait aussi bien un type de point ou le matricule d'un agent, et aucune colonne XLSForm ne dit « cette question
décrit l'engin » (une colonne ajoutée serait refusée par Kobo à la réouverture du fichier). Dans une répétition, l'engin changerait
d'une instance à l'autre : il n'y est jamais repéré. Le contrôle le dit par un avis (« Lignes 50 et 53 : … décrivent l'engin »).
Un formulaire sans description garde `engin_decrit = null` et le comportement d'avant.

`engin_decrit` vaut `{ "type": nom, "matricule": nom, "groupe": nom|null }`. Une définition publiée avant le 30/11/2026 ne porte pas le
champ : l'API le repère sur ses nœuds quand elle la sert au téléphone et quand elle reçoit une collecte (`definitionServie`).

**Ce qu'en font l'application et SIIPI** (`API_TERRAIN.md` § 2.2) : un engin choisi dans une liste l'emporte toujours ; sinon, quand les
deux questions sont posées (leur branche choisie), le trajet part dès que le type est choisi (« Autre » suffit, sans précision) **et**
le matricule saisi en chiffres (1 à 12 ; les chiffres arabes orientaux sont lus en chiffres latins) ; ce qui manque est nommé (FR/AR).
SIIPI reçoit la collecte sans engin, l'engin décrit devient un élément proposé, et **la commune le rattache** dans « Relevés de
terrain » : SIIPI lui propose les engins dont l'immatriculation se termine par ces chiffres, aucun choisi d'office.

## 6. Expressions

`relevant`, `constraint`, `calculation`, `choice_filter` restent du **texte XPath** tel qu'écrit dans le classeur (`${nom}` compris) : SIIPI
ne les réécrit ni ne les évalue. Au téléversement, il vérifie seulement :

- les **fonctions** : `selected`, `if`, `concat`, `coalesce`, `sum`, `regex`, `position`, `once`, `now`, `pulldata`, `jr:choice-name`, `not`,
  `true`, `false`. Toute autre fonction (dont `count`, `count-selected`, `string-length`, `today()`, `round`, `int`) est refusée ; un ajout
  passe par une décision écrite ;
- les **opérateurs** : `.`, `..`, `${nom}`, `and`, `or`, `=`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `div`, `mod`, les parenthèses et les
  chaînes entre apostrophes ou guillemets ; un chemin XPath (`/`, `[`, `@`) est refusé : une question se désigne par `${nom}` ;
- chaque **`${nom}`** (dans une expression, une chaîne, un libellé ou `default`) désigne une question du formulaire ;
- `pulldata` lit un fichier de la table des correspondances (§ 4.1), sur ses colonnes ; `pulldata('personnel', …)` neutralise la question (§ 8) ;
- un nom nu dans `choice_filter` est une colonne de la liste filtrée (§ 2).

Les expressions d'un élément neutralisé ne sont ni contrôlées ni évaluées.

L'application (F3) évalue ces expressions ; l'aperçu du portail les montre sous la question, sans les évaluer.

## 7. Ce que la définition ne porte jamais

Aucun nom d'agent, aucune liste nominative, aucun identifiant de téléphone, aucune position : ce sont les collectes (F2) qui portent les
données, rattachées à une session, un engin et un circuit — jamais à une personne nommée (`DECISIONS_2026-11-12.md` § 3, points 1 et 2,
non tranchés). Les questions neutralisées (§ 8) y figurent, avec leur libellé, mais aucune liste de personnes n'y est jointe et aucune ne
sera servie.

## 8. La neutralisation

Un élément **neutralisé** reste dans la définition, à sa place, avec `neutralise = { "motif_fr", "motif_ar", "point_ouvert" }`. Il n'est
**jamais affiché par l'application, jamais collecté, jamais envoyé** ; aucune expression qui lui appartient n'est évaluée ni contrôlée ; il
ne compte dans aucun résumé (`resume.neutralises` les compte à part). Le formulaire n'est pas refusé : il reste tel que son auteur l'a écrit,
et si la FNCT tranche autrement le point ouvert, la marque se lève sans que le fichier change. Chaque neutralisation produit un avis, qui
nomme la ligne, la raison et le point ouvert de `DECISIONS_2026-11-12.md` § 3. **Tout formulaire** reçoit cette lecture, pas seulement
celui de la FNCT.

| Ce qui est neutralisé | Pourquoi | Point ouvert |
|---|---|---|
| Les métadonnées `username`, `deviceid`, `phonenumber` | Elles désignent la personne qui saisit, ou son téléphone | 1 et 2 |
| `audit` | Il enregistrerait la position de l'agent à chaque question | 1 |
| `start-geopoint` | La position est prise par le trajet et par chaque point, jamais au nom de l'agent | 1 |
| Un groupe ou une répétition dont le nom ou le libellé dit « personnel » (`personnel_grp`, « Personnel »), avec tout ce qu'il contient | Il fait choisir ou saisir des agents | 2 |
| Une question qui fait saisir un nom de personne (« Nom et Prénom », « Nom du chauffeur ») | Un nom d'agent | 2 |
| `select_one_from_file personnel.csv` ou `siipi_personnel.csv` ; la question qui appelle `pulldata('personnel', …)` | Des noms d'agents, jamais servis au téléphone | 2 |
| Tout élément qui dépend d'un élément neutralisé (calcul, condition, contrainte, libellé ou valeur qui le nomme par `${…}`) : `nb_chauffeurs`, `nb_agents` | Sans l'élément dont il dépend, il n'a pas de sens | celui de l'élément |

Les types vraiment non supportés (`geoshape`…) restent **refusés**, avec la ligne, même dans un groupe neutralisé.

## 9. La logique de l'éditeur (F8)

L'éditeur de SIIPI (F1b, complété en F8) **n'ajoute rien au format** : une contrainte, un calcul ou un filtre de choix choisis par ses menus
sont écrits en expression XLSForm (`backend/src/services/logiqueFormulaire.ts`), le texte qu'un auteur aurait tapé dans Kobo, et c'est ce
texte que garde la définition, dans `contrainte`, `calcul` ou `filtre_choix`. Le téléphone n'apprend rien de nouveau, et le formulaire
s'exporte, se rouvre dans Kobo et revient dans SIIPI à l'identique. Le contrôle reste celui de F1 (§ 6) : un menu ne peut pas produire ce
que le téléversement refuserait (`POST /formulaires-terrain/editeur/expression` pose l'expression dans le formulaire entier et le fait relire).

| Menu | Colonne | Expression écrite |
|---|---|---|
| Entre un minimum et un maximum | contrainte | `. >= 0 and . <= 50` (une borne seule : `. >= 0`) |
| Comparée à une autre réponse | contrainte | `. >= ${bacs_pleins}` |
| Un nombre de chiffres | contrainte | `regex(., '^\d{6}$')` (`{4,8}` pour une plage) |
| La valeur d'une autre question | calcul | `${zone}` |
| Le libellé du choix d'une question | calcul | `jr:choice-name(${zone}, '${zone}')` |
| La somme de questions | calcul | `coalesce(${a}, 0) + coalesce(${b}, 0)` — une réponse vide compte zéro |
| La somme d'une question répétée | calcul | `sum(${volume_m3})` |
| Le nombre de répétitions | calcul | `sum(${compte_point})`, et un `calculate` `compte_point` qui vaut `1` posé **dans** la répétition |
| Un assemblage de textes | calcul | `concat(${zone}, ' / ', ${quartier})` |
| Une valeur sous condition | calcul | `if(${total} > 10, 'eleve', 'normal')` ; `if(selected(${q}, 'x'), …, …)` pour « a coché » |
| Une valeur d'une liste SIIPI | calcul | `pulldata('siipi_engins', 'immatriculation', 'name', ${engin})` |
| Les choix dont une colonne vaut… (cascade) | filtre_choix | `zone = ${zone}` (jusqu'à cinq conditions jointes par `and`) |

**« Nombre de répétitions » ne s'écrit pas `count()`**, que le cadrage (F0 § 3.6) laisse à une décision écrite : il s'écrit `sum()` sur un
compteur, la façon de faire de Kobo, que toutes les applications lisent.

**Une contrainte exige son message** à l'agent, **en français et en arabe** (`message_contrainte`), qu'elle vienne des menus ou du texte :
un message en une seule langue est refusé (400) — un agent arabophone lirait sinon le message de repli.

**Le menu a un sens dans ce formulaire, ou il est refusé** en mots (400), avant tout contrôle : des bornes sur un texte, une cascade sur une
colonne que la liste n'a pas (les colonnes sont nommées), une somme d'une question qui n'est pas un nombre, une liste que SIIPI ne sert pas,
une question d'une répétition lue hors d'elle (sauf par une somme), un calcul posé sur une question saisie, un nombre de chiffres ailleurs
que sur un texte (un entier perd son zéro de tête), « plus grand / plus petit que » entre autre chose que deux nombres ou deux dates, « a
coché » comparé à autre chose qu'un texte, un nombre de plus de 15 caractères (le téléphone l'arrondirait). Un texte d'un menu ne porte ni
apostrophe droite ni guillemet (l'apostrophe typographique ’ convient).

**Rien ne s'appuie sur un élément neutralisé** (§ 8) : une expression — menu ou texte — qui lit un élément neutralisé (le compte qui saisit,
un nom d'agent, `pulldata` sur la liste du personnel), ou posée sur l'un d'eux, est refusée (400) avec le point ouvert de
`DECISIONS_2026-11-12.md` § 3. Le contrôle de F1 l'aurait neutralisée en silence ; l'éditeur ne laisse pas bâtir dessus.

**L'éditeur d'expression en texte** reste ouvert aux utilisateurs avancés ; le texte est contrôlé par le même serveur, et **passe les mêmes
refus que les menus** : la colonne sur cette question (un filtre sur une question à choix, un calcul sur une question « Calcul »), un calcul
qui se lit lui-même, et, quand les menus savent dire l'expression, tous les refus du menu (`. > ${n1}` sur `n1` est une comparaison à
soi-même). **La grammaire est celle du téléphone** (§ 6) : le contrôle de F1 analyse chaque expression selon les règles de l'analyseur de
l'application (`mobile/lib/moteur/expression/analyseur.dart`, précédences de XPath 1.0) ; `${a} +`, `${a} ${b}` ou `if(,1,2)` sont
refusés au serveur, pas au milieu d'une collecte. **La lecture inverse**
(`POST /formulaires-terrain/editeur/lecture`) reconnaît une expression que les menus savent dire, même écrite dans Kobo avec d'autres
espaces (`zone=${zone}`), et ne réécrit rien : l'expression gardée reste le texte de son auteur tant qu'on ne change pas le menu. Une
expression que les menus ne savent pas dire reste du texte.

**L'import dans l'éditeur (F8.2).** Tout XLSForm accepté par F1 s'ouvre dans l'éditeur (`POST /formulaires-terrain/editeur/import` pour
un fichier, `GET /formulaires-terrain/versions/{id}/editeur` pour une version gardée). L'API réécrit la définition comme l'éditeur
l'enregistrerait, la fait relire par le contrôle de F1, et la compare à la définition lue (hors numéros de ligne) : `sansPerte`, et chaque
écart nommé — jamais corrigé en silence. Le formulaire de référence de la FNCT s'ouvre et s'enregistre sans modification à l'identique
(campagne `editeur-complet`). **Un import est inscrit** (`imports_editeur`, migration 116 : sa commune ou le national, le nom tel que
déposé, l'empreinte, l'auteur), et son fichier écrit sur le volume dans la même transaction. Une version enregistrée depuis l'éditeur dit
d'où elle part : `edite_depuis_version_id` (la version du même formulaire ouverte) ou **`importe_id`**, un import **de son périmètre**
(404 sinon), dont la base recopie et vérifie le nom, l'empreinte et le chemin (`importe_fichier_*`), et dont la définition garde au moins
la moitié des questions (métadonnées, groupes et éléments neutralisés mis à part) ; cette provenance ne change jamais, NULL compris, et la
version de départ ne s'efface pas (migrations 115 et 116). Un classeur n'est écrit sur le volume qu'avec la ligne qui le nomme, dans la
même transaction : un refus (un code déjà pris, 409) n'y laisse aucun fichier.
