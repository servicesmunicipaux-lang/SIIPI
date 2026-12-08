# Jalon F — l'API terrain (contrat de l'application mobile)

**Statut :** contrat en vigueur depuis la v0.15.102 (F2), corrigé après relecture (migration `112_terrain_depot_relecture.sql`).
**Producteur :** `backend/src/routes/terrain.routes.ts`, zone de dépôt des migrations `111_terrain_depot.sql` et `112_terrain_depot_relecture.sql`. **Lecteur :** l'application Flutter (`mobile/lib/reseau/client_terrain.dart`, seul fichier qui parle à
SIIPI). Les schémas d'exécution (zod) sont ceux du contrat OpenAPI servi par l'API (`GET /openapi.json`, étiquette « API terrain ») ; ce
document en donne la lecture, les exemples et les règles que le schéma ne dit pas. Toute évolution change ce document, le producteur et
l'application dans le même commit ; un changement incompatible change le numéro de format (`siipi-collecte/2`).

**Pièces :** `SPEC_F_releve_terrain.md` § F2, cadrage `F0_CADRAGE.md` §§ 1, 4, 5, 6, `DEFINITION_FORMULAIRE.md` (la définition servie),
`DECISIONS_2026-11-12.md` § 3 (points ouverts). Le contrat reprend celui que l'application avait supposé (`mobile/ECARTS_CONTRAT.md`) ; les
écarts restants y sont tenus.

## 0. Règles communes

| Règle | Contenu |
|---|---|
| Adresse | La racine de l'API (`https://siipi.example/api`), saisie à la connexion. |
| Connexion | `POST /auth/login` `{ "email", "password" }` → `{ "token", "user": { "role", "communeId", … } }`. Jeton `Bearer`, 8 h par défaut (`JWT_EXPIRES_IN`). `user.fullName` est rendu : l'application ne le lit ni ne le garde. |
| Rôle | **`agent_terrain` seulement.** Un autre rôle reçoit `403` sur `/terrain/…`. Un jeton d'agent de terrain n'ouvre **que** `/terrain/…`, `GET /auth/me`, `POST /comptes/moi/mot-de-passe`, `PUT /comptes/moi/preferences`, `GET /instance`, `GET /health` ; toute autre route répond `403 { "code": "COMPTE_TERRAIN" }`. |
| Révocation | Le compte est **relu en base à chaque requête** du groupe `/terrain` (actif, non retiré, toujours agent de terrain) : un compte désactivé, retiré ou changé de rôle reçoit `401` dès la requête suivante, sans attendre l'expiration du jeton. |
| Mot de passe provisoire | Le jeton n'ouvre que `POST /comptes/moi/mot-de-passe` (`403 MOT_DE_PASSE_A_CHANGER` ailleurs), comme pour tout compte. |
| Erreurs | Corps `{ "error": "message en français, qui dit quoi faire" }`. `401` : se reconnecter. `408`, `429`, `5xx`, coupure, réponse `2xx` illisible : réessayer plus tard. Autre `4xx` : refus, à garder avec son motif, jamais purgé. |
| Heure | Tout instant porte son décalage : `2026-11-19T08:40:12.123+01:00` (ou `Z`). Un instant sans décalage est refusé (`400`), jamais deviné ; un instant qui n'existe pas au calendrier (30 février, mois 13, an 0, heure 24, décalage au-delà de 15 h) aussi (`400 « Instant illisible »`), avant toute écriture — jamais un `5xx` que le téléphone rejouerait sans fin. Le jour métier est calculé **par la base, à Tunis** (point ouvert 4, variante C). |
| Envoi au choix de l'agent (téléphone, application 0.6.0) | **Rien ne change dans l'API.** Sur le téléphone, « Terminer » garde la collecte « prête, non envoyée » ; elle n'appelle `POST /terrain/collectes` qu'après le choix « Envoyer » de l'agent. Une collecte dont l'envoi a commencé (données parties) ne se modifie plus sur le téléphone : la commune la corrige dans SIIPI (*Relevés de terrain*), qui garde le reçu. Une collecte refusée (`4xx`) se rouvre, se corrige et s'envoie de nouveau, sous le même identifiant. |
| Personnes | Aucune réponse de l'API terrain ne désigne une personne. Aucun champ envoyé ne peut en désigner une : les schémas sont **stricts** (une clé inconnue est refusée, `400`). |

## 1. Ce qui descend

### 1.1 `GET /terrain/contexte`

La commune de l'agent, pour les colonnes `commune:…` des fichiers externes (`engins.csv` : `id_commune` ← `code_municipalite`,
`DEFINITION_FORMULAIRE.md` § 4.1), et les plafonds en vigueur.

```json
{
  "commune": { "id": "nabeul_dar_chaabane_el_fehri", "code_municipalite": 1111, "nom": "Dar Chaâbane El Fehri", "nom_ar": "دار شعبان الفهري" },
  "listes_servies": ["siipi_engins", "siipi_circuits", "siipi_points"],
  "limites": { "morceau_octets": 1048576, "photo_octets": 8388608, "son_octets": 8388608, "video_octets": 52428800,
               "collecte_octets": 209715200, "son_secondes": 120, "video_secondes": 30, "note_caracteres": 2000,
               "corps_collecte_octets": 67108864 }
}
```

`collecte_octets` borne les médias d'une collecte (200 Mo) ; `corps_collecte_octets`, le corps JSON de `POST /terrain/collectes` (64 Mo :
une trace de 200 000 points, le plafond du schéma, en tient un peu moins de 60).

`code_municipalite` est `null` quand la commune n'en a pas : jamais `0`.

### 1.2 `GET /terrain/formulaires`

Les versions **publiées en service** dans la commune de l'agent : celles de la commune et les nationales qui lui sont affectées (ou à toutes).

```json
{ "formulaires": [ { "version_id": "6f1c…", "formulaire_id": "a3e0…", "code": "collecte_donnees_primaires", "numero": 1,
                     "titre": { "fr": "Collecte des données primaires", "ar": null } } ] }
```

Une version publiée ne change jamais (F1) : **son identifiant est sa version**. Un formulaire qui n'est plus nommé n'est plus en service
(une collecte commencée sous lui se termine et s'envoie quand même, § 2.4).

### 1.3 `GET /terrain/formulaires/versions/{version_id}`

```json
{ "version_id": "6f1c…", "definition": { "format": "siipi-formulaire/1", "formulaire": { … }, "questions": [ … ], … } }
```

La définition est celle de `DEFINITION_FORMULAIRE.md`. Une version qui n'est pas en service dans la commune de l'agent : `404`.
Elle est servie **telle que SIIPI la lit aujourd'hui** (`definitionServie`, `terrain.routes.ts`) : les colonnes des fichiers externes
d'après la correspondance du jour (`engins.csv` : `type_engin` ← `type_formulaire`, migration 118), et `engin_decrit` repéré sur une
définition publiée avant le 30/11/2026 qui ne le porte pas (`DEFINITION_FORMULAIRE.md` § 5.1). La version publiée, elle, ne change pas.

### 1.4 `GET /terrain/listes` et `GET /terrain/listes/{nom}`

```json
{ "listes": [ { "nom": "siipi_engins", "version": "9b1f0c2d4e5a6b7c", "lignes": 12 },
              { "nom": "siipi_circuits", "version": "…", "lignes": 5 },
              { "nom": "siipi_points", "version": "…", "lignes": 214 } ] }
```

```json
{ "nom": "siipi_engins", "version": "9b1f0c2d4e5a6b7c",
  "lignes": [ { "name": "veh_017", "label": "123 TU 4567 — Benne tasseuse", "immatriculation": "123 TU 4567", "type": "benne_tasseuse",
                "classe_collecte": "bom", "capacite_m3": "16" } ] }
```

| Liste | Colonnes (cadrage § 4.2) | Lignes |
|---|---|---|
| `siipi_engins` | `name`, `label`, `immatriculation`, `type`, `type_formulaire` (la catégorie du formulaire : benne, tracteur ; migration 118), `classe_collecte`, `capacite_m3` | engins **en service** de la commune |
| `siipi_circuits` | `name`, `label`, `code`, `mode_collecte`, `poste`, `voyages_par_jour`, `vehicule_id` | circuits actifs, en vigueur au jour de Tunis |
| `siipi_points` | `name`, `label`, `circuit_id`, `voyage`, `ordre`, `type`, `lat`, `lng` | points actifs de ces circuits |

- **Valeurs en texte**, comme dans un CSV ; une valeur absente est `null` (le téléphone la lit comme vide), jamais `0`.
- **Aucun nom de personne** : ni `driver_name`, ni `chauffeur_nom`, ni `prestataire_nom` ; ni `observation` ni `attributs` (contenus libres).
- Le choix `autre` n'est pas dans la liste : l'application l'ajoute en dernier (`DEFINITION_FORMULAIRE.md` § 4).
- **Version** : l'empreinte du contenu (16 caractères hexadécimaux). Elle ne change que si une ligne servie change ; le téléphone ne
  retélécharge une liste que si sa version a changé. Elle est aussi l'en-tête `ETag` : `If-None-Match: "<version>"` → `304` sans corps.
- **`siipi_personnel` n'est jamais servie** (point ouvert 2, non tranché) : `403 { "error": "La liste siipi_personnel n'est pas servie :
  décision en attente … " }`, jamais une liste vide qui se lirait « aucun agent ». Le téléphone ne la demande pas.
- Une autre liste : `404`. Un agent ne reçoit **que les listes de sa commune** : il n'y a pas de paramètre de commune.

## 2. La collecte (`POST /terrain/collectes`)

### 2.1 Le corps (`siipi-collecte/1`)

```json
{
  "format": "siipi-collecte/1",
  "id": "0c8e…  (UUID tiré sur le téléphone)",
  "formulaire_version_id": "6f1c…",
  "commence_le": "2026-11-19T08:40:12.123+01:00",
  "termine_le": "2026-11-19T09:02:47.004+01:00",
  "reponses": { "start": "…+01:00", "end": "…+01:00", "today": "2026-11-19", "Nom_de_circuit": "Centre",
                "engin": "veh_017" },
  "repetitions": { "group_yr3lt49": [ { "id": "UUID de l'instance", "rang": 1,
                                        "reponses": { "Localisation": "36.8 10.18 12.0 4.0", "Point": "point_noir", "photo": "<id média>.jpg" } } ] },
  "medias": [ { "id": "UUID", "collecte_id": "0c8e…", "question": "photo", "instance_id": "UUID de l'instance", "nature": "photo",
                "type_mime": "image/jpeg", "taille": 307200, "sha256": "…64 hex…", "horodatage": "…+01:00", "libre": false } ],
  "trace": { … § 2.2 … },
  "objets_libres": [ … § 2.3 … ]
}
```

| Clé | Règle |
|---|---|
| `format` | `siipi-collecte/1` ; autre chose : `400 « Format de collecte inconnu »`. |
| `id` | UUID du téléphone : **clé primaire de la session**. |
| `formulaire_version_id` | Une version **publiée un jour pour la commune de l'agent** (la sienne, ou nationale affectée, affectation close comprise). Retirée depuis : la collecte est **acceptée et marquée** (`version_retiree`, avis). Jamais publiée pour elle : `422`. |
| `reponses` | Texte ODK (choix multiple séparé par des espaces, `geopoint` « lat lng alt précision »). Chaque clé est une question de la version, à cet endroit du formulaire (racine, hors répétition et hors tronçon). Une réponse absente n'a pas de clé ; une valeur vide n'est pas gardée (règle d'or 1.1). |
| `<question>@autre` | Ce que l'agent a écrit après le choix `autre` d'une question `select_one_from_file` d'une liste servie. Exige que `<question>` vaille `autre`. Sur `siipi_engins`, `siipi_circuits`, `siipi_points` : un **élément proposé** (§ 2.5). |
| `repetitions` | Par groupe répété : ses instances (`id` UUID, `rang` dès 1, sans doublon), leurs réponses (questions de ce groupe). |
| `medias` | Les déclarations des médias (§ 3) : réponses des questions `image`/`audio` (`libre: false`, `question`, `instance_id` si la question est dans une répétition) et fichiers des objets libres (`libre: true`, `question: null`). |
| `trace`, `objets_libres` | Facultatives (§ 2.2, § 2.3). |
| Rangs | Bornés par ce qu'ils numérotent : points de trace et `rang_trace` jusqu'à 200 000 ; tronçons et instances de répétition jusqu'à 5 000. Au-delà : `400`. |

**Refusé (`422`, rien n'est enregistré)** : une réponse à une question inconnue de la version, à un groupe, à une note ; une réponse à un
**élément neutralisé** (`username`, `deviceid`, `phonenumber`, `audit`, `start-geopoint`, le groupe du personnel, « Nom et Prénom »…,
`DEFINITION_FORMULAIRE.md` § 8) ; une question à un autre endroit que le sien ; `@autre` sans le choix `autre` ou sur une question qui ne sert
pas une liste ; une **trace sans engin** désigné, proposé ni décrit ; un **engin décrit à moitié** (type sans matricule, matricule sans type, matricule qui ne s'écrit pas en chiffres), le message nommant ce qui manque ; des points de trace numérotés avec un trou ; un tronçon hors de la trace ; un point
posé qui ne renvoie à aucune instance de la répétition des points ; une note avec un fichier ; un fichier libre sans son objet, ou un objet
libre sans sa déclaration identique ; un média trop gros (photo et son 8 Mo, vidéo 50 Mo) ou de plus de 200 Mo pour la collecte ; un son de
plus de 120 s ou une vidéo de plus de 30 s (`duree_s`, quand elle est mesurée) ; une `duree_s` sur une note ou une photo ; un point posé deux
fois sur la carte (une instance n'a qu'une position) ; deux médias qui répondent à la même question dans la même instance (la base le refuse
aussi). Une **clé inconnue** (dont toute clé qui désignerait une personne : `agent`, `depose_par`…) : `400`, comme une `duree_s` au-delà de
99 999 s.

**Corps trop volumineux** : au-delà de 64 Mo (`limites.corps_collecte_octets`), `413` avec un message qui dit ce plafond — un lecteur dédié
à ce chemin, le lecteur général de l'API s'arrêtant à 12 Mo.

### 2.2 La trace (`trace`)

```json
"trace": {
  "question": "trajet",
  "reglage": { "mode": "secondes", "intervalle_s": 5, "distance_m": null, "seuil_precision_m": 15, "origine": "formulaire" },
  "commencee_le": "…+01:00", "arretee_le": "…+01:00",
  "pauses": [ { "debut": "…+01:00", "fin": "…+01:00" } ],
  "batterie": { "debut_pct": 92, "fin_pct": 71, "consommee_pct": 21, "en_charge_vue": false },
  "points": [ { "rang": 1, "horodatage": "…+01:00", "latitude": 36.8, "longitude": 10.18, "altitude": 12.0, "precision_m": 4.0,
                "vitesse_kmh": 18.0, "cap": 270.0, "ecarte": false } ],
  "troncons": [ { "id": "UUID", "rang": 1, "rang_debut": 1, "rang_fin": 241, "ouvert_le": "…", "ferme_le": "…", "reponses": { … } } ],
  "points_poses": [ { "instance_id": "UUID", "troncon_id": "UUID", "rang_trace": 37, "horodatage": "…", "latitude": 36.8,
                      "longitude": 10.18, "precision_m": 4.0 } ]
}
```

- **Une trace appartient à la session et à son engin, jamais au compte** (point ouvert 1, variante B du cadrage § 1.4). Sans engin désigné
  (réponse d'une question qui sert `siipi_engins`), ni proposé (`autre` précisé), ni **décrit** : `422`.
- **L'engin décrit** (décision du 30/11/2026, `DEFINITION_FORMULAIRE.md` § 5.1) : sans engin choisi dans une liste, les réponses aux deux
  questions de `definition.engin_decrit` — un type (« Autre » compris) **et** les chiffres du matricule (1 à 12 chiffres ; les chiffres
  arabes orientaux sont lus en chiffres latins) — suffisent. La session est reçue **sans engin** (`engin_id` NULL, `engin_propose`
  vrai), un **élément proposé** de nature `engin` porte le type et les chiffres (`engin_type_decrit`, `engin_matricule_decrit`, migration
  119 ; sa `valeur` : « type · chiffres »), et un avis le dit. Une description commencée mais incomplète (type sans matricule, matricule
  sans type, matricule qui n'est pas en chiffres) est refusée avec une trace (`422`, le message nomme ce qui manque) ; sans trace, les
  réponses sont gardées telles quelles. Le serveur ne lit pas les contraintes XLSForm : c'est le **téléphone** qui ne lance le trajet
  qu'une fois le matricule conforme à la contrainte de sa question (la version 1 de la FNCT : `regex(., '^\d{4,6}$')`, 4 à 6 chiffres),
  lue sur les chiffres latins. Un engin désigné ou proposé l'emporte toujours sur la description. Un engin **désigné mais inconnu de la commune**
  (retiré du registre ou transféré depuis la synchronisation du téléphone) n'est pas une absence d'engin : la collecte est reçue, l'identifiant
  est gardé comme **élément proposé** (§ 2.5) et un avis le dit — elle n'est jamais refusée pour un motif de registre (cadrage § 6).
- Points numérotés par `rang` **à partir de 1, dans l'ordre, sans trou**. Tous partent, y compris les points écartés (`ecarte: true`,
  `motif_ecart`) : ils sont gardés, marqués. Une valeur absente (altitude, précision, vitesse, cap) reste absente : jamais `0`.
- Tronçons : rangs de points (bornes comprises) ; un dernier tronçon sans point part sans `rang_fin`. Leurs `reponses` sont celles du groupe
  `troncon` de la définition.
- Points posés : chacun renvoie à une instance de la répétition des points (`definition.point`) ; sa position devient celle du point relevé.
- Des points hors de Tunisie sont **gardés et signalés** (avis), jamais retirés.

### 2.3 Les objets libres (`objets_libres`)

```json
"objets_libres": [
  { "id": "UUID", "nature": "note", "horodatage": "…+01:00", "latitude": 36.8011, "longitude": 10.18, "precision_m": 4.0,
    "troncon_id": "UUID", "rang_trace": 37, "texte": "Bac renversé devant l'école" },
  { "id": "UUID", "nature": "video", "horodatage": "…+01:00", "type_mime": "video/mp4", "taille": 9123456, "sha256": "…", "duree_s": 12.4 }
]
```

- `nature` : `note`, `son`, `photo`, `video`. Une note porte `texte` (2 000 **caractères affichés** au plus — graphèmes, l'unité du compteur
  du téléphone, quel que soit le nombre de diacritiques empilés sur chacun ; la base admet ce que l'API admet) et aucun fichier. `duree_s`
  n'appartient qu'à un son ou une vidéo. Les autres portent `type_mime`, `taille`, `sha256` et sont **aussi déclarés dans `medias`**, sous le même
  identifiant, à l'identique, avec `libre: true`.
- Types : photo `image/jpeg` (ou `image/png`), son `audio/mp4`, vidéo `video/mp4`, `video/3gpp`, `video/webm`.
- Position : `latitude` et `longitude` ensemble, ou aucune des deux. `troncon_id` et `rang_trace` seulement pendant une trace.

### 2.4 Réponses

| Cas | Réponse |
|---|---|
| Reçue | `201 { "deja_recue": false, "avis": ["…"], "medias_attendus": ["UUID", …] }` |
| Déjà reçue de cet agent (rejeu) | `200 { "deja_recue": true, "contenu_different": false }` — **rien n'est écrit**. |
| Déjà reçue, **sous un autre contenu** | `200 { "deja_recue": true, "contenu_different": true, "message": "…" }` — rien n'est réécrit (la donnée brute ne se modifie jamais), mais l'écart est **consigné chez SIIPI** (`terrain_renvois_differents` : la session, l'empreinte du corps renvoyé, l'heure ; une ligne par contenu différent), pour la commune (F6). Le téléphone le traite comme un **refus** : la collecte reste sur le téléphone avec le message, n'est ni marquée envoyée ni purgée. |
| Identifiant employé par une collecte qui n'est pas la sienne | `409` : tirer un nouvel identifiant. |
| Format inconnu, corps hors du schéma | `400` |
| Collecte refusée | `422 { "error": "Collecte refusée, rien n’est enregistré. <ce qu'il faut corriger>" }` |

**Idempotence.** La clé primaire de chaque objet est l'identifiant du téléphone (session, tronçon, instance, média). Un envoi rejoué après
une coupure — l'accusé perdu, la collecte enregistrée — répond « déjà reçue » ; s'il a changé entre-temps, « sous un autre contenu » (ci-dessus) ; deux envois simultanés de la même collecte se suivent (verrou),
le second trouve le premier. Une collecte **refusée** n'a rien laissé : corrigée sur le téléphone, elle repart **sous le même identifiant**.

**Avis** (gardés avec la session, rien n'est corrigé) : un horodatage antérieur à 2020 ou postérieur de plus de 10 minutes à la réception ;
`termine_le` avant `commence_le` ; une version retirée depuis ; un engin ou un circuit qui n'est pas de la commune (la réponse est gardée et
proposée à la commune, la session n'y est pas rattachée) ; une réponse `voyage` qui n'est pas un numéro de 1 à 20 ; des points hors de Tunisie.

### 2.5 Ce que la zone de dépôt garde

Sept tables, séparées des tables métier, dans la même base (cadrage § 5.1) : `terrain_sessions`, `terrain_reponses`,
`terrain_points_trace`, `terrain_troncons`, `terrain_points_releves`, `terrain_medias`, `terrain_elements_proposes`. **Rien n'y est compté
par aucun indicateur, rien n'en sort vers une table métier avant la validation par la commune (F6).**

- **Session** : version, engin désigné (`engin_id`) ou proposé, circuit désigné ou proposé, `voyage`, instants, **jour de Tunis**, réglage,
  pauses et batterie de la trace, avis. Le **déposant** (`depose_par`) est posé par la base, **une fois, sur la session seule** ; il n'est
  lisible par aucune requête de l'API (privilège de colonne retiré), il n'entre pas au journal d'audit, et aucune vue ni fonction ne le joint
  aux points de trace. Un compte qui a déposé une collecte **ne s'efface pas** physiquement (`ON DELETE RESTRICT`) : il se désactive ou se
  retire.
- **Voyage** : la réponse de la question nommée **`voyage`** à la racine du formulaire, seule convention de nommage que lit la réception (la
  définition ne désigne pas de question « voyage » ; un formulaire qui la nomme autrement n'a pas de voyage). Un numéro de 1 à 20 ; une autre
  valeur est gardée telle quelle dans les réponses et signalée (avis), la session restant sans voyage.
- **Points relevés** : une ligne par instance de la répétition des points ; position posée sur la carte, sinon celle de la réponse `geopoint`
  de l'instance, sinon aucune.
- **Éléments proposés** : chaque `@autre` d'une liste servie (`engin`, `circuit`, `point`), chaque engin ou circuit désigné mais inconnu
  de la commune (sa valeur est l'identifiant reçu), et l'**engin décrit** (son type et ses chiffres), en attente de la commune. Pour un
  engin décrit, « Relevés de terrain » (F6) montre les engins de la commune dont l'immatriculation se termine par ces chiffres
  (`app.engins_candidats_decrits` : tous, aucun choisi, le type dit sans écarter personne) ; **le directeur** rapproche, accepte en entrant
  l'engin au registre, ou rejette — **rien n'est rattaché d'office**. Aucune personne proposée.
- **Renvois différents** (`terrain_renvois_differents`, migration 112) : la session, l'empreinte du corps renvoyé, l'heure. Aucun compte.
- **Journal d'audit** : la réception d'une session y entre, et l'inscription du fichier d'un média ; **sans compte** — une ligne écrite par
  un agent de terrain n'a pas de `changed_by` (le rôle reste), et `depose_par` n'y entre jamais : le journal, que lit le directeur, ne rend
  pas le déposant par la session ni par le fichier d'un média. Aucune position (points, tronçons, réponses, médias n'y passent pas).
- **Lecture** : l'agent relit ses sessions et leurs médias (l'état de ses envois), jamais les points ni les réponses ; le directeur de la
  commune et la FNCT lisent la zone de dépôt de la commune ; ni prestataire, ni citoyen, ni un autre agent.

## 3. Les médias, par morceaux

Un média part **après** les données de sa collecte, en morceaux de **1 Mo** (1 048 576 octets), avec reprise.

### 3.1 `POST /terrain/medias` — déclarer, et savoir où reprendre

Corps : la déclaration telle que la collecte l'a envoyée (`id`, `collecte_id`, `question`, `instance_id`, `nature`, `type_mime`, `taille`,
`sha256`, `horodatage`, `libre`). Idempotent.

```json
{ "octets_recus": 1048576, "recu": false }
```

| Cas | Réponse |
|---|---|
| Collecte inconnue, ou d'un autre agent | `404 « envoyez la collecte avant ses médias »` |
| Média non déclaré par sa collecte, ou différent de sa déclaration | `422` |
| Média refusé (§ 3.3) | `422 « Média refusé : … »` |
| Déjà reçu | `200 { "octets_recus": <taille>, "recu": true }` |

### 3.2 `PUT /terrain/medias/{id}/contenu` — un morceau

En-têtes : `Content-Type: application/octet-stream`, `Content-Range: bytes <début>-<fin>/<total>` (fin comprise, `total` = la taille
déclarée). Corps : les octets, **1 Mo au plus**.

| Cas | Réponse |
|---|---|
| Morceau à `octets_recus` | `200 { "octets_recus": <nouveau total> }` |
| Morceau qui ne commence pas à `octets_recus` | **ignoré** : `200 { "octets_recus": <inchangé> }` — le téléphone reprend là |
| Dernier morceau, empreinte et type vérifiés | `200 { "octets_recus": <taille>, "recu": true }` |
| Dernier morceau, **empreinte différente** de `sha256` | octets **écartés** : `200 { "octets_recus": 0, "empreinte_ecartee": true }` ; le média repart de zéro (la date de l'écart est gardée) |
| Octets qui ne sont pas le type déclaré | `422 « Média refusé : … »` ; le média reste refusé, nommé dans l'état (§ 4) ; la collecte est gardée sans lui |
| Sans `Content-Range`, ou incohérent | `400` |
| Plus de 1 Mo | `413` |
| Autre `Content-Type` | `415` |
| `total` différent de la taille déclarée | `422` |
| Volume de stockage indisponible | `503` : renvoyer plus tard |

### 3.3 À l'arrivée du dernier morceau

1. **Empreinte du transport** : le SHA-256 des octets reçus est comparé à celui du téléphone (`sha256`, gardé sur `terrain_medias`).
2. **Type lu dans les octets**, jamais dans ce qui est annoncé : JPEG ou PNG pour une photo ; MP4 avec une **piste son et aucune piste vidéo**
   pour un son ; MP4/3GPP avec une **piste vidéo**, ou WebM avec une **piste vidéo** (`Tracks/TrackEntry/TrackType` = 1), pour une vidéo.
   Sinon : refusé.
3. **Métadonnées retirées** (cadrage § 6) : l'EXIF d'une photo (position, appareil) ; dans un MP4, les boîtes `udta`, `meta` et `uuid`
   (dont la position `©xyz` écrite par l'appareil photo d'Android) deviennent des boîtes `free` de même taille, au contenu remis à zéro — sans
   décaler les données de la vidéo ; dans un WebM, l'élément `Tags` devient un élément `Void`. La position d'un média est celle que
   l'application envoie avec lui.
4. **Stockage de SIIPI** (`fichiers`, usage `terrain`), **sans déposant** ; l'empreinte du fichier stocké (nettoyé) est sur `fichiers.sha256`.

## 4. L'accusé de réception (`GET /terrain/collectes/{id}/etat`)

```json
{ "recue": false, "medias_manquants": ["UUID"], "medias_refuses": [ { "id": "UUID", "motif": "le fichier déclaré son (audio/mp4) ne porte pas une seule piste son" } ],
  "etat": "recue", "recue_le": "2026-11-19T08:05:12.341Z" }
```

- `recue: true` = la collecte **et tous ses médias**, empreintes vérifiées et stockés : c'est l'accusé qui ouvre la purge du téléphone.
- `medias_manquants` : les médias pas encore reçus, refusés compris ; un média dont l'empreinte a été écartée y figure, et sa déclaration suivante
  rend `octets_recus: 0`.
- `medias_refuses` : ceux des manquants que SIIPI a refusés, avec leur motif. **Les renvoyer ne changerait rien** : le téléphone les marque
  refusés et ne les déclare plus ; la collecte n'est alors jamais `recue`, et reste sur le téléphone, avec son motif (jamais purgée).
- `etat` : `recue` à l'arrivée ; `validee`, `rejetee`, `integree` par la commune (F6).
- Collecte non reçue, ou d'un autre agent : `404`.

## 4bis. Importer un formulaire depuis l'application (`POST /terrain/formulaires/import`)

Décision écrite de Karim Larguech du 30/11/2026, partie 2 (`DECISIONS_2026-11-12.md` § 3, point ouvert 1, « tranché le 30/11/2026 ») ;
migration `120_import_formulaire_application.sql`.

L'agent de terrain choisit un XLSForm dans les fichiers de son téléphone (bouton « Importer un formulaire » de l'accueil, sélecteur de
documents du système) et l'envoie :

```json
{ "nomFichier": "collecte_terrain.xls", "contenu": "<le fichier, en base64>" }
```

| Règle | Contenu |
|---|---|
| Corps | **Strict** : `nomFichier` (1 à 255 caractères) et `contenu` (base64, 8 Mo de fichier au plus) ; toute autre clé (un code, un titre, un nom) : `400`. Le code et les titres viennent du fichier (`settings`, sinon le nom du fichier), comme au portail. |
| Format | `.xlsx` ou `.xls` (Excel 97-2003), **reconnu dans les octets** (`PK` ou `D0 CF 11 E0`), jamais à l'extension. Lecteur `.xls` : `backend/src/services/xls.ts` (`DEFINITION_FORMULAIRE.md` § 0). |
| Contrôle | **Le même que le portail** (`lireXlsForm`, F1). Refusé (fichier qui n'est pas un classeur, classeur chiffré ou abîmé, formulaire hors du sous-ensemble) : `422 { "error", "erreurs": [ { "feuille", "ligne", "colonne", "message" } ], "avis" }`, **rien n'est gardé** (ni ligne, ni fichier). L'application affiche chaque erreur, ligne par ligne. |
| Accepté | `201` : un formulaire **communal** de la commune de l'agent, **publié aussitôt** (`app.terrain_importer_formulaire`) ; il descend à la synchronisation suivante (`GET /terrain/formulaires`). |
| Même fichier | La même empreinte déjà en service dans la commune (même sous un autre nom) : `200 { "deja_en_service": true }`, la version en service, **rien de créé** ; `formulaire.code` et `formulaire.titre` sont ceux du formulaire **trouvé** (un fichier renommé, sans `form_id`, n'en donne pas le code). |
| Nouvelle version | Un formulaire **né de l'application** et en service reçoit une nouvelle version publiée ; la précédente est retirée (« Remplacée par la version n (importée depuis l'application) »), et le formulaire prend le titre du nouveau fichier. |
| Retiré | Un formulaire né de l'application que la commune a **retiré** (aucune version en service) : `409`, en mots — un import ne le remet jamais en service, même fichier ou non (migration 121) ; l'agent voit le directeur, ou change `form_id`. |
| Code protégé | Le code d'un formulaire conçu dans SIIPI par la commune (portail, éditeur, copie), ou d'un formulaire national en service dans la commune : `409`, en mots — l'agent ne remplace jamais le formulaire du directeur ni celui de la FNCT ; il change `form_id`. |
| Le directeur | Le voit dans *Formulaires de terrain*, marqué « Importé depuis l'application » (`importe_application`, origine `import_application`), et le **retire** comme tout formulaire de sa commune. |
| Personnes | Ce qui désigne une personne est **neutralisé** par F1 (`DEFINITION_FORMULAIRE.md` § 8) ; `siipi_personnel` n'est jamais servie. Le déposant n'est porté que par la base (`terrain_imports_formulaires.depose_par`, aucun privilège pour l'API) : ni la version, ni sa publication, ni le formulaire, ni le journal d'audit, ni aucune réponse ne le portent. |
| Hors réseau | Rien n'est mis en file sur le téléphone : l'import ne part qu'avec du réseau, et l'agent le recommence. |

```json
{ "deja_en_service": false,
  "formulaire": { "formulaire_id": "a3e0…", "version_id": "6f1c…", "code": "collecte_terrain", "numero": 1,
                  "titre": { "fr": "Collecte terrain", "ar": null } },
  "format": "xls", "avis": [ … ], "resume": { "questions": 42, "neutralises": 21, … } }
```

## 5. Points ouverts et écarts

Construits dans la variante du cadrage, **écrits comme ouverts** (`DECISIONS_2026-11-12.md` § 3) :

| # | Point | Ce que fait l'API |
|---|---|---|
| 1 | La trace et la personne | Trace rattachée à la session et à son engin (désigné, proposé, ou décrit puis rattaché par la commune — décision du 30/11/2026) ; déposant une fois, sur la session, illisible par l'API ; aucune jointure compte × points ; positions hors du journal |
| 2 | Les noms d'agents | `siipi_personnel` non servie (`403`) ; réponses aux éléments neutralisés refusées |
| 3 | Déclaration INPDP | Aucune trace en commune réelle avant la réponse écrite du juriste (cadrage § 1.4) : l'API ne le vérifie pas, c'est une consigne d'exploitation |
| 4 | L'heure | Instants avec décalage, `TIMESTAMPTZ`, jour de Tunis calculé par la base |
| 5 | Le cinquième rôle | `agent_terrain`, hors de `app.can_read_commune()` ; `app.is_authenticated()` ne le compte pas ; relu à chaque requête ; **courriel obligatoire** (option A, faute de réponse de la DSI) |

Restent hors de F2 : le jeton d'envoi qui survivrait aux 8 h (option B du cadrage § 7, `mobile/ECARTS_CONTRAT.md` § 5–6) ; l'écran de
validation et la sortie de la zone de dépôt (F6).
