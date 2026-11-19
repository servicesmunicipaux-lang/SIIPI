# SIIPI Terrain — écarts au contrat, et contrat supposé de l'API terrain

**Date :** 19/11/2026 · **Sous-jalon :** F3 (socle mobile) · **Statut :** à reprendre par F2.

Ce fichier dit où l'application s'écarte des contrats du jalon F, ou ce qu'elle a dû supposer faute de contrat. Le serveur
n'a pas été modifié pour l'application (consigne de F3) ; c'est F2 qui tranche, et seul `lib/reseau/client_terrain.dart`
change si le contrat retenu diffère.

## 1. `API_TERRAIN.md` absent au dépôt

`docs/specs_metier/jalon_f/API_TERRAIN.md`, que F3 devait suivre, **n'existait pas** quand F3 a été écrit (branche
`jalon-f/developpement`, 19/11/2026), et aucune route `/terrain/…` n'existe dans `backend/src/routes/`. L'application suit
donc le contrat **supposé** ci-dessous, tiré de `SPEC_F` (F2.2 à F2.4), du cadrage F0 (§ 5, § 6) et des usages de l'API
(`ApiError` → corps `{ "error": … }`, jeton `Bearer`). Il est éprouvé contre un faux serveur
(`test/outils/faux_serveur.dart`), **pas contre SIIPI**.

| Route | Corps envoyé | Réponse attendue |
|---|---|---|
| `POST /auth/login` (existante) | `{ email, password }` | `{ token, user: { communeId, role, … } }` — `fullName` n'est ni lu ni gardé |
| `GET /terrain/contexte` | — | `{ commune: { id, code_municipalite } }` — pour les colonnes `commune:…` des fichiers externes (`DEFINITION_FORMULAIRE.md` § 4.1) |
| `GET /terrain/formulaires` | — | `{ formulaires: [ { version_id, formulaire_id, code, numero, titre: {fr, ar} } ] }` — versions **publiées et affectées** à la commune |
| `GET /terrain/formulaires/versions/{version_id}` | — | `{ definition }` (format `siipi-formulaire/1`) |
| `GET /terrain/listes` | — | `{ listes: [ { nom, version } ] }` — `siipi_engins`, `siipi_circuits`, `siipi_points` ; **jamais `siipi_personnel`** |
| `GET /terrain/listes/{nom}` | — | `{ nom, version, lignes: [ {colonne: valeur} ] }` |
| `POST /terrain/collectes` | collecte (§ 2) | `201 { deja_recue: false }`, ou `200 { deja_recue: true }` si l'UUID est connu (rien n'est créé) |
| `POST /terrain/medias` | déclaration (§ 3) | `{ octets_recus }` — idempotente ; c'est là que reprend l'envoi |
| `PUT /terrain/medias/{id}/contenu` | octets, `Content-Range: bytes début-fin/total`, `application/octet-stream` | `{ octets_recus }` ; un morceau qui ne commence pas à `octets_recus` est ignoré |
| `GET /terrain/collectes/{id}/etat` | — | `{ recue: bool, medias_manquants: [id] }` — `recue` = collecte **et** tous ses médias, empreintes vérifiées : c'est l'**accusé de réception** qui ouvre la purge du téléphone |

Erreurs lues : `401` → reconnexion ; `408`, `429`, `5xx`, coupure → nouvel essai plus tard ; autre `4xx` → refus, gardé
avec son motif sur la collecte, jamais purgé.

**Version d'une liste.** Le téléphone ne retélécharge une liste que si sa `version` a changé ; le serveur choisit ce
qu'elle est (horodatage de la dernière modification, empreinte du contenu…). Une version de formulaire publiée ne change
pas (F1) : son identifiant suffit.

## 2. La collecte envoyée (`siipi-collecte/1`, proposé)

```json
{
  "format": "siipi-collecte/1",
  "id": "uuid tiré sur le téléphone",
  "formulaire_version_id": "…",
  "commence_le": "2026-11-19T08:40:12.123+01:00",
  "termine_le": "2026-11-19T09:02:47.004+01:00",
  "reponses": { "Nom_de_circuit": "…", "start": "…", "today": "2026-11-19", "Photo_001": "<uuid du média>.jpg" },
  "repetitions": { "group_yr3lt49": [ { "id": "uuid", "rang": 1, "reponses": { "Localisation": "36.8 10.18 12.0 4.0" } } ] },
  "medias": [ { "id": "uuid", "collecte_id": "…", "question": "Photo_001", "instance_id": null, "nature": "photo",
                "type_mime": "image/jpeg", "taille": 307200, "sha256": "…", "horodatage": "…+01:00" } ]
}
```

- Les **réponses** sont celles d'ODK : du texte (choix multiple séparé par des espaces, `geopoint` « lat lng alt
  précision »). Seules partent les réponses **pertinentes, non vides, non neutralisées** ; les calculs et les métadonnées
  `start`, `end`, `today` en font partie. Une réponse absente n'a pas de clé (règle d'or 1.1).
- **Aucun élément neutralisé** (`DEFINITION_FORMULAIRE.md` § 8) n'est jamais dans l'envoi, ni aucun nom, identifiant de
  compte ou de téléphone.
- **L'heure** : instants avec décalage (variante C du cadrage § 5.4, point ouvert 4 non tranché) ; le jour métier
  (`today`) est celui de Tunis, calculé sur le téléphone comme UTC+1 ; le serveur le recalcule de son côté.
- **Écart avec le modèle du cadrage § 5.1.** L'application envoie les répétitions telles quelles ; c'est au serveur de
  ranger la répétition des points (`definition.point`) dans `terrain_points_releves` et le reste dans `terrain_reponses`.
  Engin, circuit et voyage ne sont pas des champs à part : ils sont des réponses (`engin`, `Nom_de_circuit`…), le
  formulaire de référence ne suivant pas les conventions `siipi_circuits` du cadrage. **Trajet et tronçons : rien en F3**.

## 3. Les médias

- Un média est **déclaré** puis envoyé par morceaux de **1 Mo** (cadrage § 6), **après** les données de sa collecte.
- L'empreinte SHA-256 est celle **du téléphone** (contrôle du transport, cadrage § 6 « Empreintes ») ; le serveur, qui
  retire les EXIF, garde aussi la sienne.
- **Wi-Fi seulement** : les données partent sur tout réseau ; les médias attendent le Wi-Fi si l'agent l'a choisi.
- En F3, seule la **photo** d'une question `image` est prise (2048 px au plus grand côté, `max-pixels`) ; `audio` est
  affiché, pas collecté : le son arrive en F5.

## 4. Points du contrat de la définition

| Point | Lecture de l'application |
|---|---|
| `count()` | **Évalué** (demandé pour F3) alors que `DEFINITION_FORMULAIRE.md` § 6 le **refuse** au téléversement. Sans effet tant que le serveur le refuse ; à aligner par une décision écrite. |
| `jr:choice-name(v, '${q}')` | Le second argument est lu comme le nom de la question, qu'il soit écrit `'${q}'`, `${q}` ou en chemin. |
| `sum()` d'une instance vide | `NaN` (XPath 1.0), donc un calcul vide : jamais un total partiel affiché comme complet. |
| Question non pertinente | Vue comme vide par les expressions, gardée sur le téléphone tant que la collecte est un brouillon, **jamais envoyée**. |
| Choix `autre` d'une liste servie | Ajouté en dernier, **jamais filtré** par `choice_filter`. |
| Filtre `type_engin=${type_engin}` du formulaire de la FNCT | Appliqué tel quel : un engin de type `benne_tasseuse` n'est jamais proposé (constat de `DEFINITION_FORMULAIRE.md` § 4.1, à régler au service de la liste ou par la FNCT). |
| `start-geopoint`, `username`, `deviceid`, `phonenumber`, `audit` | Ignorés par l'application **même si** la marque `neutralise` manquait. |

## 5. Session et jeton

- **Reconnexion** quand le jeton expire (8 h) : option A du cadrage § 7. La file d'envoi le dit (« Connexion expirée :
  reconnectez-vous ») et ne perd rien ; le critère « sans aucune action » de F3 ne tient donc que **dans la durée du
  jeton**. L'option B (jeton d'envoi à portée réduite) demande une décision et une route de F2.
- **Rôle** : l'application accepte tout compte rattaché à une commune ; le rôle `agent_terrain` (point ouvert 5) n'existe
  pas encore au serveur.
- **Saisie hors réseau** : 7 jours après la dernière synchronisation (valeur de départ du cadrage § 6).
- **Déconnexion** refusée tant qu'une collecte attend son envoi, et connexion d'une autre commune refusée dans ce cas.
