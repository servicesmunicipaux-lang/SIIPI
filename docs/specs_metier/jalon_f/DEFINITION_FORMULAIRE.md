# Jalon F — la définition JSON d'un formulaire de terrain (format `siipi-formulaire/1`)

**Statut :** contrat en vigueur depuis la v0.15.97 (F1). **Producteur :** `backend/src/services/xlsform.ts` (`lireXlsForm`), seul
endroit où un XLSForm devient une définition. **Lecteurs :** l'application mobile (F3), l'éditeur de formulaires (F1b, F8), l'aperçu du portail
(`web/src/composants/terrain/ApercuFormulaire.tsx`). Toute évolution de ce format change ce document **et** le producteur dans le même commit ;
un changement incompatible change le numéro de format (`siipi-formulaire/2`), et l'application refuse un format qu'elle ne connaît pas.

La définition est gardée avec sa version (`formulaires_terrain_versions.definition`, migration 105), figée dès la publication. Elle se lit par
`GET /formulaires-terrain/versions/{id}` (champ `definition`). Le fichier d'origine reste disponible par `GET /formulaires-terrain/versions/{id}/fichier`,
pour être rouvert dans Kobo ; l'application ne le lit jamais.

Le contenu admis est le sous-ensemble arrêté au cadrage (`F0_CADRAGE.md` § 3) et ses conventions (§ 4). Ce qui en sort est **refusé au
téléversement**, avec la feuille, la ligne et la raison : une définition enregistrée ne contient donc jamais un type, une colonne ou une fonction
que l'application n'aurait pas à lire.

## 1. Racine

```json
{
  "format": "siipi-formulaire/1",
  "formulaire": { "id": "releve_circuit", "titre": { "fr": "Relevé de circuit", "ar": null }, "version": "2026111601",
                  "langue_defaut": "fr", "langues": ["fr", "ar"] },
  "questions": [ /* nœuds, dans l'ordre de la feuille survey */ ],
  "listes": { "type_point": [ /* choix */ ] },
  "listes_siipi": [ { "nom": "siipi_engins", "colonnes": ["name", "label", "immatriculation", "type", "classe_collecte", "capacite_m3"], "questions": ["engin"] } ],
  "trace": { "question": "trajet", "intervalle_s": 5, "distance_m": null, "intervalle_origine": "formulaire" },
  "troncon": "troncon",
  "point": "point"
}
```

| Champ | Type | Sens |
|---|---|---|
| `format` | texte | Toujours `siipi-formulaire/1` pour ce document. |
| `formulaire.id` | texte | Le `form_id` de la feuille `settings` (exigé). Le code SIIPI du formulaire peut en différer (copie). |
| `formulaire.titre` | libellé | `form_title` (exigé), en français ; `form_title::العربية (ar)` s'il existe. |
| `formulaire.version` | texte ou `null` | La valeur `version` de `settings`, telle quelle. Le numéro de version de SIIPI est à part (`numero`). |
| `formulaire.langue_defaut` | `fr` ou `ar` | `default_language` lu ; à défaut, `fr`. |
| `formulaire.langues` | liste | Les langues réellement présentes dans les libellés (`fr`, `ar`). Sans `ar` : avis « Aucun libellé arabe ». |
| `questions` | liste de nœuds | L'arbre des questions et des groupes (§ 2). |
| `listes` | objet | Les listes de choix de la feuille `choices` **employées** par une question (§ 3). Une liste déclarée et jamais employée est laissée (avis). |
| `listes_siipi` | liste | Les listes servies par SIIPI qu'emploie le formulaire (§ 4). |
| `trace` | objet ou `null` | Les réglages du trajet (§ 5) ; `null` sans question `trajet`. |
| `troncon` | texte ou `null` | Le nom du groupe des questions de tronçon (`troncon`) s'il existe. |
| `point` | texte ou `null` | Le nom du groupe répété des points (`point`) s'il existe. |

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
| `filtre_choix` | texte ou `null` | `choice_filter`, en texte ; il peut nommer toute colonne de la liste (`classe_collecte`, `name`). |
| `defaut` | texte ou `null` | `default`, tel quel. |
| `parametres` | objet | `parameters` lu en `clé → valeur` : seuls `max-pixels` (image) et `randomize=false` (choix, sans effet) sont admis. |
| `liste` | texte ou `null` | Pour `select_one` / `select_multiple` : le nom de la liste dans `listes`. |
| `liste_siipi` | texte ou `null` | Pour `select_one_from_file` : le nom de la liste servie (`siipi_engins`…), sans `.csv`. |
| `enfants` | liste de nœuds | Seulement pour `groupe` et `repetition`. |

**Types** (`type`) : `text`, `integer`, `decimal`, `date`, `datetime`, `note`, `calculate`, `select_one`, `select_multiple`,
`select_one_from_file`, `image`, `audio`, `geopoint`, `geotrace`, `groupe`, `repetition`, et les métadonnées `start`, `end`, `today`
— remplies par l'application sans question : début et fin de la session (instants avec décalage), jour de Tunis.

**Structure.** Un groupe peut en contenir d'autres ; une répétition ne contient jamais une autre répétition. Le groupe `troncon` est hors de toute
répétition ; la répétition `point` est hors de `troncon` (l'application rattache le point au tronçon en cours) ; la question `trajet` est à la
racine.

**Refusés au téléversement** (le message est celui du cadrage § 3) : `video` (la vidéo est un objet libre, F5), `start-geopoint`, `username`,
`deviceid`, `phonenumber`, `audit` (ils désigneraient une personne, son téléphone ou sa position), `or_other`, `geoshape`, `time`, `range`,
`rank`, `barcode`, `file`, `acknowledge` et tout autre type ; les colonnes `appearance`, `read_only`, `repeat_count`, `trigger`, `media::…`,
`file` remplie et toute colonne inconnue remplie ; `randomize=true`, `seed` ; les réglages de trace dans `parameters` ou `default` ; dans
`settings`, `public_key`, `submission_url`, `auto_send`, `auto_delete`. `style` est ignoré (avis).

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
| `siipi_engins` | `name`, `label`, `immatriculation`, `type`, `classe_collecte`, `capacite_m3` (engins en service ; jamais de nom de chauffeur) |
| `siipi_circuits` | `name`, `label`, `code`, `mode_collecte`, `poste`, `voyages_par_jour`, `vehicule_id` |
| `siipi_points` | `name`, `label`, `circuit_id`, `voyage`, `ordre`, `type`, `lat`, `lng` |

`siipi_personnel` est **réservée et non servie** tant que le point ouvert 2 (`DECISIONS_2026-11-12.md` § 3) n'est pas tranché : un formulaire
qui l'emploie est refusé. Tout autre nom `siipi_…` est refusé ; un `pulldata` sur une colonne absente du tableau est refusé.

Chaque entrée de `listes_siipi` dit la liste, ses colonnes, et les questions qui la choisissent. L'application ajoute en fin de chaque liste
servie le choix `autre` (« Autre », « أخرى »), qui ouvre la saisie hors liste ; `pulldata` rend une chaîne vide pour `autre`.

## 5. La trace (`trace`) et les noms réservés

| Nom | Doit être | Effet |
|---|---|---|
| `trajet` | une question `geotrace`, à la racine, une seule | Le trajet de la session, enregistré par l'application (F4). |
| `trajet_intervalle_s` | un `calculate` dont le calcul est un entier de 1 à 60 | Intervalle par défaut, en secondes. |
| `trajet_distance_m` | un `calculate` vide (`''`) ou un nombre de 5 à 100 | Distance minimale entre deux points, en mètres. |
| `troncon` | un `begin_group`, hors répétition | Ses questions sont posées à chaque tronçon. |
| `point` | un `begin_repeat`, hors de `troncon` | Ses questions sont posées à chaque point posé sur la carte. |
| `siipi_…` | jamais un nom de question | Réservé aux listes. |

`trace` vaut `{ "question": "trajet", "intervalle_s": n, "distance_m": n|null, "intervalle_origine": "formulaire"|"defaut" }` :
sans `trajet_intervalle_s`, l'intervalle est 5 s (`defaut`, avec un avis). Les réglages sont des `calculate` et non la colonne `parameters`
(option B du cadrage § 4.3) : **écart à la spécification, à valider** — pyxform refuse `capture` et `interval` sur un `geotrace`.
L'agent peut changer l'intervalle sur le téléphone (F4). Un nom réservé employé pour autre chose est refusé.

## 6. Expressions

`relevant`, `constraint`, `calculation`, `choice_filter` restent du **texte XPath** tel qu'écrit dans le classeur (`${nom}` compris) : SIIPI
ne les réécrit ni ne les évalue. Au téléversement, il vérifie seulement :

- les **fonctions** : `selected`, `if`, `concat`, `coalesce`, `sum`, `regex`, `position`, `once`, `now`, `pulldata`, `jr:choice-name`, `not`,
  `true`, `false`. Toute autre fonction (dont `count`, `count-selected`, `string-length`, `today()`, `round`, `int`) est refusée ; un ajout
  passe par une décision écrite ;
- les **opérateurs** : `.`, `..`, `${nom}`, `and`, `or`, `=`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `div`, `mod`, les parenthèses et les
  chaînes entre apostrophes ou guillemets ; un chemin XPath (`/`, `[`, `@`) est refusé : une question se désigne par `${nom}` ;
- chaque **`${nom}`** (dans une expression, une chaîne, un libellé ou `default`) désigne une question du formulaire ;
- `pulldata` lit une liste `siipi_` servie, sur des colonnes servies.

L'application (F3) évalue ces expressions ; l'aperçu du portail les montre sous la question, sans les évaluer.

## 7. Ce que la définition ne porte jamais

Aucun nom d'agent, aucune liste nominative, aucun identifiant de téléphone, aucune position : ce sont les collectes (F2) qui portent les
données, rattachées à une session, un engin et un circuit — jamais à une personne nommée (`DECISIONS_2026-11-12.md` § 3, points 1 et 2,
non tranchés).
