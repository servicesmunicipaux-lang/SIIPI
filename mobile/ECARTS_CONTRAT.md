# SIIPI Terrain — écarts au contrat, et contrat supposé de l'API terrain

**Date :** 19/11/2026, repris le 20/11/2026 (F2, v0.15.101) · **Sous-jalons :** F3 (socle mobile), F4 (trace, § 8), F5 (objets libres, § 9) · **Statut :** le contrat est désormais `docs/specs_metier/jalon_f/API_TERRAIN.md` ; ce fichier ne tient plus que les écarts.

Ce fichier dit où l'application s'écarte des contrats du jalon F, ou ce qu'elle a dû supposer faute de contrat. Le serveur
n'a pas été modifié pour l'application (consigne de F3) ; c'est F2 qui tranche, et seul `lib/reseau/client_terrain.dart`
change si le contrat retenu diffère.

## 1. Le contrat : `API_TERRAIN.md` (F2) — aucun écart de route

**20/11/2026 (F2, v0.15.101).** L'API terrain existe (`backend/src/routes/terrain.routes.ts`, migration 110) et son contrat
définitif est `docs/specs_metier/jalon_f/API_TERRAIN.md`. Il **reprend le contrat supposé ci-dessous** : mêmes chemins, mêmes
corps, mêmes réponses, même idempotence, mêmes morceaux de 1 Mo, mêmes versions de listes. **Aucun écart de route ni de corps :
`lib/reseau/client_terrain.dart` n'a pas changé.** La campagne `api-terrain` l'éprouve contre SIIPI par curl ; l'application
elle-même est éprouvée contre SIIPI depuis le 26/11/2026 (`test/integration/api_reelle_test.dart`, lancé à part, voir § 1 bis) ; sur un téléphone, avec l'APK, c'est F7. Ce que l'API ajoute ou
précise, sans rien changer pour l'application :

- **Rôle.** `/terrain/…` n'est ouvert qu'au rôle `agent_terrain` (403 pour tout autre) ; un compte d'agent n'ouvre que
  `/terrain/…`, `/auth/me` et son mot de passe. Un compte désactivé reçoit `401` dès la requête suivante (relu en base).
- **Empreinte écartée.** Le serveur vérifie l'empreinte **au dernier morceau**, pas à `GET …/etat` : un média abîmé rend alors
  `{ "octets_recus": 0, "empreinte_ecartee": true }`. L'application, qui voit « le serveur n'a pas avancé », le traite comme
  une coupure ; au passage suivant, la déclaration rend 0 et le média repart entier — le résultat que supposait le faux serveur.
- **Média refusé.** Des octets qui ne sont pas le type déclaré (une « vidéo » sans piste vidéo, un « son » qui en porte une)
  reçoivent `422` au dernier morceau : refus gardé avec son motif sur la collecte, comme tout `4xx` ; l'accusé le nomme
  (`medias_manquants`, `medias_refuses`) et la collecte n'est jamais purgée.
- **Clés en plus**, que l'application ignore : `avis`, `medias_attendus` (réception) ; `listes_servies`, `limites`, `nom`,
  `nom_ar` (contexte) ; `etat`, `recue_le` (accusé) ; `version_id` (définition). `contenu_different` et `medias_refuses` sont
  lus depuis la relecture de F2 (ci-dessous).

**Relecture de F2 (v0.15.101, migration 111).** Deux réponses de l'API sont désormais lues par l'application
(`lib/reseau/client_terrain.dart`, `lib/synchro/file_envoi.dart`) :

- **`contenu_different`.** Un renvoi « déjà reçu » au contenu différent (l'accusé du premier envoi perdu, la collecte
  modifiée depuis) n'est plus lu comme un succès : c'est un **refus** (`ErreurRefus 409`, avec le `message` de SIIPI), la
  collecte reste « terminée » avec son motif, jamais marquée envoyée ni purgée ; SIIPI consigne l'écart de son côté. Sur ce
  téléphone, une collecte en cours d'envoi ne se rouvre pas : le cas ne naît pas de l'application elle-même, mais la file
  ne le prend plus pour un succès.
- **`medias_refuses`.** Un média refusé (`422` à sa déclaration ou à son dernier morceau, ou nommé par l'accusé) est
  **marqué refusé** sur le téléphone (colonne `refus`, base locale en version 5) et **n'est plus déclaré** : le redemander
  toutes les deux minutes n'y changeait rien. Sa collecte reste sur le téléphone, « refusée par SIIPI » (jamais purgée : elle
  n'aura pas d'accusé), et la file n'en fait plus un « nouvel essai ».

## 1 bis. L'application contre l'API réelle (26/11/2026)

`test/integration/api_reelle_test.dart` éprouve les pièces réelles de l'application (session, synchronisation
descendante, moteur de formulaire, enregistreur de trace, objets libres, base SQLite, file d'envoi) contre `/terrain/…`
tel que le sert l'API, et lit la zone de dépôt en base. Seuls le GPS, l'appareil photo et le réseau du téléphone sont
simulés. Il est **sauté sans `SIIPI_API`** : `flutter test` reste vert sans API. Il attend dans l'environnement
`SIIPI_API`, `SIIPI_EMAIL` et `SIIPI_MDP` (un agent de terrain d'une commune « test… »), `SIIPI_ENGIN` (un engin
« tracteur » de cette commune) et `SIIPI_PSQL` (la commande psql, la requête suit après `-c`). La commune de test, son
directeur, son agent, son engin et le formulaire de la FNCT (téléversé tel quel et publié) se posent puis s'effacent
hors de l'application, comme dans les campagnes ; l'essai ne tourne jamais sur une base de production ou de recette.

Parcours : connexion, formulaire et listes téléchargés (`siipi_personnel` jamais listée), formulaire rempli sans aucun
élément neutralisé, engin choisi dans la liste servie par SIIPI à travers le `choice_filter` du formulaire, trace de
huit points coupée en deux tronçons, un point relevé avec sa photo, une photo libre et une note ; envoi par la file
réelle, l'accusé de la collecte et celui du dernier morceau d'une photo **perdus une fois** ; en base, une session,
huit points de trace, deux tronçons, un point relevé, trois médias reçus, deux fichiers, aucune réponse neutralisée ;
renvoi du même envoi : « déjà reçue », même contenu, médias déjà entiers, **aucune ligne de plus**. Aucun défaut de
l'application ni de l'API n'est apparu. Une commune de test n'étant pas dans la liste `commune` du formulaire de la
FNCT, sa réponse est son code, celui que SIIPI sert dans le contexte ; l'agent d'une commune réelle la choisit dans la
liste.

Le contrat supposé reste écrit ci-dessous, pour l'histoire de F3 à F5 ; en cas de doute, `API_TERRAIN.md` fait foi.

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
avec son motif sur la collecte, jamais purgé. Une réponse `2xx` qui n'a pas la forme attendue (portail captif d'un Wi-Fi
public, proxy) est traitée comme une coupure : nouvel essai plus tard.

**Refus et renvoi.** Une collecte refusée (`4xx` sur `POST /terrain/collectes`) ne repart **pas telle quelle** : elle
reste « terminée » avec son motif, et la file dit « refusée par SIIPI ». Rouverte et terminée de nouveau, elle perd son
motif et repart, **sous le même UUID** (le serveur ne l'avait pas gardée). Un refus de `GET …/etat` (`404`, `403`) se
note sur sa collecte et ne bloque pas les autres.

**Empreinte des médias.** `recue: true` suppose que le serveur a **recalculé** l'empreinte de chaque média et l'a trouvée
égale au `sha256` déclaré dans la collecte. Un média complet dont l'empreinte ne correspond pas est **écarté** par le
serveur et nommé dans `medias_manquants` ; sa déclaration suivante rend `octets_recus: 0`, et il repart entier. C'est
ce que suppose le faux serveur des tests ; F2 le confirme, en vérifiant au dernier morceau (§ 1).

**Listes.** Le téléphone ne garde que `siipi_engins`, `siipi_circuits` et `siipi_points` (liste blanche) : une autre
liste servie, `siipi_personnel` comprise, n'est ni demandée ni gardée. Une liste que `GET /terrain/listes` ne nomme plus
quitte le téléphone.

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

- **« Autre »** (`DEFINITION_FORMULAIRE.md` § 4). Sur une question `select_one_from_file`, le choix `autre` ouvre une
  saisie hors liste, **obligatoire** quand `autre` est choisi (« écrivez ce que vous avez vu »). Ce que l'agent a écrit
  part sous la clé **`<question>@autre`**, à côté de la réponse `autre` (exemple : `"engin": "autre",
  "engin@autre": "Camion prêté par la commune voisine"`), à la racine ou dans l'instance de répétition. `@` n'est
  jamais dans un nom XLSForm : la clé ne heurte aucune question. **Résolu par F2 :** le serveur range cette valeur comme un
  élément proposé (`terrain_elements_proposes`, en attente de la commune) quand la question sert `siipi_engins`,
  `siipi_circuits` ou `siipi_points`. Un autre choix efface la précision.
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
  formulaire de référence ne suivant pas les conventions `siipi_circuits` du cadrage. **Trajet et tronçons : rien en F3** ;
  depuis F4, ils partent sous la clé `trace` (§ 8).

## 3. Les médias

- Un média est **déclaré** puis envoyé par morceaux de **1 Mo** (cadrage § 6), **après** les données de sa collecte.
- L'empreinte SHA-256 est celle **du téléphone** (contrôle du transport, cadrage § 6 « Empreintes ») ; le serveur, qui
  retire les EXIF, garde aussi la sienne.
- **Wi-Fi seulement** : les données partent sur tout réseau ; les médias attendent le Wi-Fi si l'agent l'a choisi.
- En F3, seule la **photo** d'une question `image` est prise (2048 px au plus grand côté, `max-pixels`) ; `audio` est
  affiché, pas collecté. F5 enregistre le son des **objets libres** (§ 9) ; la réponse d'une question `audio`
  reste affichée sans être collectée (à brancher sur le même enregistreur si un formulaire en a besoin).
- **Plafonds** (cadrage § 6, valeurs de départ) : une photo de plus de **8 Mo** est refusée à la prise, comme une photo
  qui porterait les médias de la collecte au-delà de **200 Mo** (la photo qu'elle remplace n'est pas comptée). L'agent
  le lit dans sa langue et reprend la photo.
- **Prise de vue interrompue.** Avant d'ouvrir l'appareil photo, l'application note la collecte, la question et
  l'instance ; si Android la tue pendant la prise de vue, la photo retrouvée au démarrage (`retrieveLostData`)
  rejoint cette question, si la collecte est encore un brouillon et que la photo tient dans les plafonds — sinon elle
  n'est pas gardée.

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
- **Rôle** : l'application accepte tout compte rattaché à une commune ; le serveur (F2) n'ouvre `/terrain/…` qu'au rôle
  `agent_terrain` (point ouvert 5, construit dans la variante du cadrage) : un autre compte voit sa synchronisation refusée (403).
- **Saisie hors réseau** : 7 jours après la dernière synchronisation (valeur de départ du cadrage § 6).
- **Déconnexion** refusée tant qu'une collecte attend son envoi.
- **Changement de commune.** La connexion d'un compte d'une autre commune est refusée tant qu'une collecte de la
  précédente est sur le téléphone, **brouillon compris** (terminé sous le jeton de la nouvelle commune, il partirait chez
  elle avec l'engin et le circuit de la première) ; seules les collectes déjà reçues par SIIPI ne comptent pas. Acceptée,
  elle efface les listes de l'ancienne commune, retire ses formulaires (ou les sort du service s'ils sont encore nommés
  par une collecte reçue) et oublie la dernière synchronisation : une synchronisation est due avant toute collecte.

## 6. Écart au critère de sortie de F3 : l'envoi « sans aucune action » suppose l'application vivante

Le critère de sortie de F3 dit qu'une collecte terminée hors réseau part **sans aucune action** de l'agent au retour du
réseau. L'application le tient **tant que son processus vit** : la file d'envoi écoute le réseau et se relance toutes
les 2 minutes, mais il n'y a **aucune tâche d'arrière-plan** (pas de WorkManager) ; la purge des collectes reçues attend
aussi l'application ouverte. Si Android ferme l'application (économie d'énergie, redémarrage du téléphone), la collecte
attend sur le téléphone, intacte, et part à la prochaine ouverture. S'y ajoute le jeton de 8 h (§ 5).

**À trancher** (avec F2 et la DSI) : soit le critère se lit « sans action **dans l'application ouverte** », soit F3
ajoute une tâche d'arrière-plan Android sous contrainte réseau (`workmanager`, licence à lire et à inscrire au registre
avant tout ajout), avec un jeton d'envoi qui survive aux 8 h (option B du cadrage § 7). Rien n'est perdu dans un cas
comme dans l'autre.

## 7. Écart au cadrage § 6 : la base locale n'est pas chiffrée

Le cadrage § 6 propose une base locale chiffrée. En F3, la base SQLite (`sqflite`) **n'est pas chiffrée** : seul le
jeton vit dans le Keystore d'Android (`flutter_secure_storage`). La base est dans le stockage privé de l'application
(inaccessible aux autres applications sans accès root), et elle ne porte **aucun nom de personne** (§ 2, liste blanche
du § 1) ; elle porte en revanche les réponses, les positions des points et les photos des collectes en attente.
`REGISTRE_LICENCES.md` § 7.3 le note déjà. **À trancher** : chiffrer la base avec une dépendance permissive (par exemple
`sqlcipher_flutter_libs`, dont la licence et celle de SQLCipher sont à lire et à inscrire au registre **avant** l'ajout),
ou accepter l'écart pour la recette, par une entrée datée.

## 8. La trace envoyée avec la collecte (F4, proposé)

Depuis F4, la collecte porte une clé `trace` quand un trajet a été enregistré (absente sinon). Elle appartient à la
collecte et à son engin (réponse `engin` de la collecte), **jamais au compte** : aucun identifiant de personne, de compte
ni de téléphone (DECISIONS_2026-11-12.md § 3, point ouvert 1 non tranché ; variante B du cadrage § 1.4).

```json
"trace": {
  "question": "<nom du geotrace du formulaire>",
  "reglage": { "mode": "secondes", "intervalle_s": 5, "distance_m": null, "seuil_precision_m": 15, "origine": "formulaire" },
  "commencee_le": "2026-11-19T08:40:12.123+01:00",
  "arretee_le": "2026-11-19T10:41:03.500+01:00",
  "pauses": [ { "debut": "…+01:00", "fin": "…+01:00" } ],
  "batterie": { "debut_pct": 92, "fin_pct": 71, "consommee_pct": 21, "en_charge_vue": false },
  "points": [ { "rang": 1, "horodatage": "…+01:00", "latitude": 36.8, "longitude": 10.18, "altitude": 12.0,
                "precision_m": 4.0, "vitesse_kmh": 18.0, "cap": 270.0, "ecarte": false } ],
  "troncons": [ { "id": "uuid", "rang": 1, "rang_debut": 1, "rang_fin": 241, "ouvert_le": "…", "ferme_le": "…",
                  "reponses": { "…": "…" } } ],
  "points_poses": [ { "instance_id": "uuid de l'instance de répétition", "troncon_id": "uuid", "rang_trace": 37,
                      "horodatage": "…", "latitude": 36.8, "longitude": 10.18, "precision_m": 4.0 } ]
}
```

- **Tous les points partent**, y compris ceux écartés pour leur précision (`ecarte: true`, `motif_ecart`) : ils sont
  marqués, jamais effacés ; c'est au serveur de ne pas les compter dans une longueur.
- Les **points** sont numérotés par `rang` à partir de **1**, dans l'ordre de la trace, sans trou.
- `reglage.origine` vaut `formulaire` (intervalle donné par le formulaire), `defaut` (le formulaire n'en donne pas :
  les 5 s de SIIPI, `intervalle_origine` = `defaut` de la définition, `DEFINITION_FORMULAIRE.md` § 5) ou `agent`
  (changé sur le téléphone).
- Les **tronçons** couvrent des rangs de points (bornes comprises) ; le dernier, ouvert à l'arrêt, part **fermé** :
  `rang_fin` = le dernier rang, `ferme_le` = `arretee_le`. Un dernier tronçon **sans aucun point** (coupé juste avant
  l'arrêt) ne part pas, sauf s'il porte un point posé ou des réponses : il part alors fermé, **sans** `rang_fin`. Leurs
  `reponses` sont celles du groupe `troncon` (`definition.troncon`), qui ne partent donc **pas** dans la racine des
  réponses ; chaque tronçon est contrôlé sur ses propres réponses avant que la collecte se termine (une question requise
  manquante est une anomalie `tronconARenseigner`), et les questions du dernier sont posées avant la fin.
- Une **pause** couvre aussi l'arrêt d'une trace reprise après la réouverture de sa collecte (`debut` = l'ancien
  `arretee_le`).
- Les **points posés** renvoient à leur instance dans `repetitions` (`instance_id`) ; leur geopoint y est aussi, comme
  réponse. Le rattachement au tronçon suit la dernière correction des coupures : un point posé avant le rang de la
  nouvelle coupure va dans le tronçon qui la précède, après dans le suivant ; posé sur la coupure même (`rang_trace` égal
  à la fin du tronçon), il garde son tronçon. Un point n'est posé que sur une position de la carte de moins de 30 s.
- `consommee_pct` est absente quand la consommation n'est pas mesurable : niveau illisible, téléphone mis en charge
  pendant la tournée (vu par le service, `ACTION_POWER_CONNECTED`, ou à une lecture), ou niveau final plus haut que le
  niveau de départ (une charge passée entre deux lectures).
- **Engin.** Une trace ne part pas sans engin (variante B du point ouvert 1) : un engin de `siipi_engins` choisi, ou
  « autre » précisé. Le contrôle est refait à « Terminer » (anomalie `enginAbsent`). **Conséquence pour le formulaire de
  la FNCT :** dans sa version 1, la branche « Collecte depuis le terrain » ne pose que `Type_d_engin` (un type, facultatif) ;
  aucun engin n'y est désigné, et le trajet ne s'y enregistre pas (constaté sur émulateur le 26/11/2026). **Tranché le
  26/11/2026 par Karim Larguech : la branche reçoit une question d'engin.** La version 2 du formulaire, formulaire de
  référence et formulaire type depuis, y pose `engin_terrain` (`engins.csv`, filtré par `type_engin=${Type_d_engin}`) ;
  l'application n'a pas changé. Éprouvé par `test/trace/formulaire_v2_test.dart` (faux serveur).
  **Remplacé le 30/11/2026 par une décision écrite de Karim Larguech : l'engin décrit** (application 0.7.0). La version 1
  redevient le formulaire de référence ; dans la branche « Collecte depuis le terrain », aucune liste d'engin : le type
  (« Autre » compris) et les chiffres du matricule **décrivent** l'engin (`definition.engin_decrit`), et le trajet part
  (`EtatEngin.decrit`). Un engin choisi dans une liste l'emporte toujours. Le refus nomme ce qui manque
  (`enginDecritSansType`, `enginDecritSansMatricule`, `enginDecritSansTypeNiMatricule`, `enginDecritMatriculeIllisible`),
  et « Terminer » le redit (anomalie `enginDecritIncomplet`, qui mène à la question). SIIPI reçoit la collecte sans engin,
  l'engin décrit est proposé à la commune, qui le rattache — jamais d'office (`API_TERRAIN.md` § 2.2). Éprouvé par
  `test/trace/engin_decrit_test.dart` (faux serveur) et par le second essai de `test/integration/api_reelle_test.dart`
  (API réelle : trace reçue sans engin, élément proposé, l'engin de test parmi les candidats).
- **Journal du service.** À côté des mesures, le journal porte des lignes d'événement sans numéro ni position
  (`{"collecte", "evenement": "gps_coupe" | "gps_retabli" | "ecoute_impossible" | "charge", "horodatage"}`) : la panne
  du GPS se voit dans le bandeau de la carte et dans la notification, même pour une application qui n'écoutait pas. Elles
  restent sur le téléphone (le journal est effacé à « Terminer ») ; seule `en_charge_vue` en part.
- **Correction des coupures (F4.7).** La feuille du trajet s'ouvre sous la fenêtre de la carte, qui reste visible : la
  coupure se déplace au curseur, ou point par point, et la carte montre le point où elle tombe. Elle n'est pas déplacée
  par un appui sur la trace elle-même : écart à la spécification (« sur la carte »), à revoir à la recette.
- **Export GPX.** Il est écrit dans le dossier de l'application visible par câble USB (`trajet-<jour>-<collecte>.gpx`) et
  effacé par la purge avec sa collecte ; tant que la déclaration INPDP (point ouvert 3) n'a pas de réponse, il ne survit
  pas à l'accusé de réception. Ses libellés (`Point n`, description) suivent la langue de l'agent.
- **Résolu par F2 :** les tables de la trace (`terrain_points_trace`, `terrain_troncons`, `terrain_points_releves`) et la
  route qui les reçoit existent ; le format ci-dessus est repris tel quel dans `API_TERRAIN.md` § 2.2.

## 9. Les objets libres envoyés avec la collecte (F5, proposé)

Depuis F5, la collecte porte une clé `objets_libres` quand l'agent en a pris (absente sinon) : notes, sons, photos et
vidéos pris pendant la collecte **sans passer par une question** (`SPEC_F` § F5, cadrage § 6). Ils appartiennent à la
collecte et, pendant une trace, au tronçon en cours ; **jamais au compte** : aucun identifiant de personne, de compte ni
de téléphone (DECISIONS_2026-11-12.md § 3, point ouvert 1 non tranché).

```json
"objets_libres": [
  { "id": "uuid", "nature": "note", "horodatage": "2026-11-19T08:52:10.004+01:00",
    "latitude": 36.8011, "longitude": 10.18, "precision_m": 4.0,
    "troncon_id": "uuid du tronçon", "rang_trace": 37, "texte": "Bac renversé devant l'école" },
  { "id": "uuid", "nature": "son", "horodatage": "…+01:00", "latitude": 36.802, "longitude": 10.18,
    "troncon_id": "…", "rang_trace": 52, "type_mime": "audio/mp4", "taille": 412345, "sha256": "…", "duree_s": 41.2 },
  { "id": "uuid", "nature": "video", "horodatage": "…+01:00", "type_mime": "video/mp4", "taille": 9123456, "sha256": "…" }
]
```

- **Nature** : `note`, `son`, `photo`, `video`. Une note porte `texte` (2 000 caractères au plus, non vide) et **aucun
  fichier**. **Unité : le caractère affiché** (graphème étendu Unicode), celle du compteur du champ de saisie : une
  lettre arabe et sa voyelle (harakat), ou un émoji composé, comptent pour un. Un serveur qui compterait en points de
  code (`char_length` de PostgreSQL) verrait jusqu'à plusieurs fois plus : il doit compter en graphèmes, ou accepter
  au moins quatre fois 2 000 points de code ; les trois autres portent `type_mime`, `taille`, `sha256` (empreinte du téléphone) et, pour un son,
  `duree_s` mesurée. La durée d'une vidéo est **lue dans le fichier** (`MediaMetadataRetriever`, canal de
  `MainActivity.kt`) et contrôlée contre les 30 s, car des fabricants ignorent la durée maximale demandée à l'appareil
  photo ; elle part dans `duree_s`. Quand elle est illisible, la clé est absente (jamais 0) et **aucune durée n'est
  contrôlée** : la vidéo n'est alors tenue que par sa taille (50 Mo). Une vidéo retrouvée après qu'Android a tué
  l'application, ou un son arrêté par la destruction de l'activité, partent sans `duree_s`.
- **Types** : `image/jpeg` (photo), `audio/mp4` (son, `.m4a`), `video/mp4`, `video/3gpp`, `video/webm` (vidéo),
  **d'après l'extension du fichier rendu par l'appareil** ; toute autre extension est refusée sur le téléphone
  (`fichierIllisible`), jamais déclarée sous un type deviné.
- **Fichiers** : chaque objet qui a un fichier est **aussi déclaré dans `medias`**, sous **le même identifiant**, avec
  `"question": null` et `"libre": true`, puis envoyé comme les autres médias (`POST /terrain/medias`, morceaux de 1 Mo,
  `PUT …/contenu`, reprise à `octets_recus`). `medias_manquants` de `GET …/etat` les couvre ; l'accusé `recue: true`
  suppose leurs empreintes vérifiées. Depuis F5, **toute** déclaration de média porte `libre` (`false` pour la réponse
  d'une question). Le faux serveur des tests refuse (422) une déclaration `libre` dont la collecte n'annonce pas
  l'objet, un objet à fichier sans déclaration de même empreinte et de même taille, une note qui aurait un fichier, et
  toute clé qui désignerait une personne.
- **Position** : celle de la carte **au moment où l'agent a appuyé**, si elle a moins de 30 s ; sinon `latitude` et
  `longitude` sont **absentes ensemble** (objet « sans position », dit à l'agent), jamais 0 ni une position inventée.
  `altitude` et `precision_m` sont absentes quand le récepteur ne les donne pas.
- **Instant** : celui où l'agent a appuyé, avec son décalage (variante C du cadrage § 5.4, point ouvert 4 non tranché),
  pas la fin d'un son ou d'une vidéo.
- **Tronçon** : `troncon_id` et `rang_trace` (le nombre de points de trace gardés au moment de la prise ; l'objet se
  situe juste après ce rang) **pendant une trace seulement**, absents sinon. Une coupure corrigée après coup les
  réattribue par la règle des points posés (§ 8). Ils servent à F6.6, qui propose l'élément du circuit le plus proche.
- **Envoi** : la clé est lue **au moment de l'envoi** dans la base locale, comme `medias` ; aucun objet ne s'ajoute à
  une collecte terminée (la base le refuse), si bien que l'envoi ne diffère pas de ce que l'agent a terminé. Une collecte
  rouverte peut en recevoir de nouveaux, et repart avec eux sous le même UUID (§ 1, « Refus et renvoi »).
- **Plafonds** (cadrage § 6, valeurs de départ) : photo 2048 px et 8 Mo ; son 120 s et 8 Mo, tenus par le
  `MediaRecorder` lui-même ; vidéo 30 s (donnés à l'appareil photo) et 50 Mo ; 200 Mo pour tous les médias de la
  collecte. Un fichier refusé est effacé du téléphone.
- **Écart : la vidéo n'est pas bornée à 720p.** L'appareil photo d'Android, lancé par `image_picker`
  (`ACTION_VIDEO_CAPTURE`), ne reçoit qu'une qualité « basse » ou « haute », et `image_picker` ne la transmet pas : la
  définition est celle que choisit l'appareil photo. Seules la durée (passée à l'appareil, que tous les fabricants ne
  respectent pas) et la taille (50 Mo, contrôlée après la prise) sont tenues. L'imposer demanderait une capture vidéo
  écrite dans l'application (CameraX) ou une dépendance nouvelle (`camera`, licence à lire et à inscrire au registre
  avant tout ajout) : **à trancher**, avec la mesure du poids réel de 30 s sur les téléphones relevés.
- **Écart : métadonnées des sons et des vidéos.** Le cadrage § 6 fait du nettoyage des métadonnées du son et de la vidéo
  un préalable de F5. Le son est écrit par l'application sans position (`MediaRecorder.setLocation` n'est jamais
  appelé) ; la vidéo est écrite par l'appareil photo du téléphone, qui peut y mettre la position. **Aucun nettoyage n'est
  fait sur le téléphone** : **le serveur le fait depuis F2.6** (boîtes `udta`, `meta`, `uuid` d'un MP4 neutralisées sans
  décaler la vidéo, `Tags` d'un WebM, EXIF d'une photo ; `API_TERRAIN.md` § 3.3). Reste un écart : dans un WebM enregistré
  en direct (élément de taille inconnue), ce qui suit cet élément n'est pas lu.
- **Résolu par F2 :** `terrain_medias` (question ou libre, tronçon, position, empreinte du téléphone) et la route qui lit
  `objets_libres` existent ; le format est repris tel quel dans `API_TERRAIN.md` § 2.3. Une note est comptée en graphèmes.
- **État du critère de sortie de F5** : vérifié **contre le faux serveur seulement**
  (`test/integration/critere_sortie_f5_test.dart`). Le serveur (F2) reçoit maintenant les quatre (campagne `api-terrain`, par curl) ;
  « les quatre arrivent dans SIIPI » depuis le téléphone reste **en attente de l'essai sur téléphone** (`mobile/README.md`, n° 13 à 15). F5 ne se marque pas « fait » dans `SPEC_F` avant eux.
