# Jalon F — F0, cadrage

**Date :** 13/11/2026 · **Statut :** proposition, à valider par la FNCT. Ce document ne porte aucune décision.

**Pièces :** `docs/specs_metier/SPEC_F_releve_terrain.md` (feuille de route du 12/11/2026, abrégée `SPEC_F`), `docs/specs_metier/DECISIONS_2026-11-12.md` (`DEC`), `docs/specs_metier/SPEC_v0.16.md` § 1 (lignes rouges), `docs/specs_metier/SPEC_F_releve_terrain_v1_2026-11-02.md` (`v1`, archivée), `CLAUDE.md` § 1, § 2 et § 10.

**Comment le lire.** Chaque valeur est une « Proposition ». Les sept points ouverts de `DEC:31-39` ne sont pas tranchés ici : chacun reçoit ses options, leurs conséquences et une valeur proposée qui tient les lignes rouges. Tant qu'une entrée datée ne les tranche pas, les lignes rouges tiennent (`DEC:29`). Les renvois `survey:N` désignent le formulaire Kobo `test_v3.xlsx`, remis le 12/11/2026 et **hors du dépôt**. Les 104 migrations et les 90 campagnes ont été comptées le 13/11/2026.

**Écart de citation.** La ligne rouge 3 de `SPEC_v0.16.md:25-28` ne nomme que les balayeurs. Les formules « ni sur aucun agent », « jamais à une personne nommée », « pas d'agrégat par auteur », « aucun nom d'agent saisi, chargé ou envoyé » sont des règles de `v1:36-39`, que `DEC:29` et `DEC:33-34` maintiennent. Ce document les traite toutes comme en vigueur.

---

## 1. F0.1 — Le rôle « agent de terrain »

Proposition de nom technique : `agent_terrain`.

### 1.1 Ce qu'il fait, ce qu'il ne lit jamais

| Il peut | Il ne lit jamais |
|---|---|
| Télécharger les formulaires publiés pour sa commune | Les autres comptes (déjà tenu : `backend/migrations/027_rls_multi_communes.sql:82-90`) |
| Télécharger les listes `siipi_` de sa commune | Les registres métier de sa commune : personnel, pesées, coûts, réclamations, conventions, documents scellés, journaux |
| Envoyer une collecte et ses médias | Toute donnée d'une autre commune |
| Lire l'état de **ses** envois (reçu, validé, rejeté, intégré) | Les collectes des autres agents, et tout agrégat par auteur |
| Changer son mot de passe | Les référentiels sans rapport avec la collecte (paramètres nationaux, densités, WaPla) |

Il n'ouvre pas le portail web : `web/src/App.tsx:50-57` ne rend aucun espace pour un rôle inconnu. Proposition : un écran d'une phrase, « Ce compte sert à l'application de terrain ».

### 1.2 Création et révocation

- **Création.** Par le directeur de la commune, route existante `POST /comptes` (`backend/src/routes/comptes.routes.ts:108-111`). Le déclencheur `app.controler_attribution_role()` (`backend/migrations/030_comptes_et_acces.sql:53-89`) refuse trois choses — le rôle `super_admin_fnct`, un compte sans commune, la modification d'un compte national depuis une commune — et aucune ne vise un rôle communal nouveau : il n'est pas à modifier.
- **Révocation.** Aujourd'hui `is_active` n'est lu qu'à la connexion (`backend/src/routes/auth.routes.ts:66`, `backend/migrations/067_nature_instance.sql:147-159`). `requireAuth` ne vérifie que la signature (`backend/src/middleware/auth.ts:31-44`), comme `attachRequestContext` (`backend/src/middleware/requestContext.ts:32-53`). Un compte désactivé garde son jeton jusqu'à son expiration : 8 h par défaut, valeur que l'exploitant peut changer (`JWT_EXPIRES_IN`, `backend/src/config.ts:33`).

### 1.3 Point ouvert 5 — le cinquième rôle

La migration 010 a supprimé `field_agent` (`backend/migrations/010_realign_rbac_kpi_pilots_cdc.sql:21-25`, `:30`). Le rôle revient sur ce choix, ce que `SPEC_F:18` reconnaît.

| Sujet | Options | Conséquence | Proposition |
|---|---|---|---|
| Cloisonnement | A. Ajouter le rôle à `app.can_read_commune()` · B. Le laisser dehors | A ouvre d'un coup toutes les tables communales (`backend/migrations/020_prestataires_passages_incidents.sql:108-113`). B les laisse fermées ; les tables de F reçoivent leurs propres politiques | **B** |
| Politiques ouvertes par `app.is_authenticated()` | A. Les laisser · B. Les relire une à une | Des politiques `SELECT` s'ouvrent à tout compte connecté (`backend/migrations/013_rls_cloisonnement.sql:87-89`), dont les collecteurs actifs de toutes les communes (`backend/migrations/023_flux_occasionnels.sql:269-274`). Leur nombre n'est pas donné ici : plusieurs ont été remplacées depuis, il se recompte en F2.1 sur `pg_policies`. Sous l'option A de la ligne précédente seulement, deux prédicats négatifs laisseraient passer le rôle (`backend/migrations/093_periode_transitoire.sql:116`, `:199` : ils suivent `app.can_read_commune()`) | **B**, en F2.1 : fermer, ou assumer par écrit, ligne par ligne |
| Révocation | A. Attendre l'expiration · B. Relire `is_active` à chaque requête du groupe « terrain » | A laisse la durée du jeton (8 h par défaut) à un téléphone perdu. B coûte une lecture par requête, sur ce seul groupe | **B** |
| Courriel | A. Obligatoire (`comptes.routes.ts:101`) · B. Facultatif pour ce rôle | A exige une adresse par agent. B rend le mot de passe provisoire au directeur, comme déjà quand l'envoi échoue (`comptes.routes.ts:137-141`). Son coût : `users.email` est `NOT NULL UNIQUE` (`backend/migrations/002_users.sql:6`) et la connexion se fait par l'adresse (`app.find_user_for_login(p_email)`, `067:147-159`) ; il faut donc un identifiant de connexion de remplacement, une migration et un autre schéma de création | **B**, à confirmer par la DSI ; sans sa réponse, A |
| Routes sans `requireRole` | A. Les laisser · B. Les lister | Des routes reposent sur la seule authentification (nombre non mesuré : il se compte en F2.1, routeur par routeur) ; `GET /circuits` rend `chauffeur_nom` sans filtre de rôle (`backend/src/routes/circuits.routes.ts:40-43`, `:59-68`) | **B**, liste nominative en F2.1 |

### 1.4 Point ouvert 1 — la trace et la personne

| Sujet | Options | Proposition |
|---|---|---|
| Rattachement de la trace | A. Au compte · B. À la session, elle-même rattachée à un **engin** et à un **circuit** | **B.** Aucun point de trace ne porte de compte. Une session sans engin ne trace pas : le balayage et la marche à pied restent hors périmètre (`SPEC_v0.16.md:25-28`). Un engin proposé (choix `autre`) autorise la trace : elle reste à la session, et l'engin reste « proposé » (§ 5.3) |
| Auteur | A. Sur chaque point · B. Une fois par session (`v1:412`) | **B.** `depose_par` sert à trois choses : la RLS (« ses envois »), la fiche d'une collecte, l'audit de la validation. Aucun filtre, aucun tri, aucun export, aucun compte par auteur. La session relie pourtant le compte aux positions par une jointure : règle de base proposée, aucune vue, aucune fonction ni aucune route ne joint `depose_par` à `terrain_points_trace`, et la campagne de F2 l'éprouve |
| Liste des collectes (F6.1) | A. « Par agent » (`SPEC_F:379`) · B. Par engin, circuit, date, formulaire, état | **B.** La colonne « agent » sort de la liste |
| Sort du lien auteur–session | A. Gardé, lu comme aujourd'hui · B. Effacé après un délai · C. Gardé, lecture restreinte et journalisée | **C.** B déroge à la règle d'or 1.4 (« Rien ne s'efface ») et ôterait à `depose_par` deux de ses usages (la RLS « ses envois », l'audit de la validation) : elle demande une entrée datée. Durée de B : non proposée, à fixer par le juriste |
| Téléphone | A. Personnel · B. De service, rattaché au dépôt | **B.** Un téléphone personnel suit la personne hors service |
| Journal d'audit | A. Auditer toute la zone de dépôt · B. Auditer les gestes, pas les positions | **B.** Sinon une position resterait 5 ans au journal (`backend/migrations/014_journal_audit.sql:46-51`). Précédent : les champs télématiques exclus (`backend/migrations/094_audit_sans_position.sql:62-75`) |

Le point ouvert 3 (INPDP, `DEC:35`) reste sans réponse au dépôt. Proposition : aucune trace n'est prise dans une commune réelle avant la réponse écrite du juriste. Conséquence : F4, dont le critère exige « une tournée réelle d'au moins deux heures » (`SPEC_F:353`), et F7 ne peuvent pas se clore sans cette réponse ; d'ici là, un essai de trace se fait hors tournée et ne vaut pas critère de sortie.

### 1.5 Point ouvert 2 — les noms d'agents sur le téléphone

Le formulaire Kobo charge `personnel.csv` (survey:36-38) et fait saisir « Nom et Prénom » (survey:59). La table `personnel` est nominative (`backend/migrations/028_module2_circuits_points_collecte.sql:180-185`) et le prestataire lui-même ne la lit pas (`028:267-271`).

| Option | Conséquence |
|---|---|
| A. Aucun nom : l'équipe se saisit en **effectif par fonction** | Tient `v1:39`. L'équipe nominative reste posée par le directeur, dans le portail |
| B. Liste réduite à `id` et `fonction` | Ne nomme personne, mais l'agent ne peut pas choisir une ligne qu'il ne reconnaît pas |
| C. Règle levée : `id`, `nom_complet`, `fonction` | Demande une entrée datée, l'avis du juriste et une durée de garde sur l'appareil |

**Proposition : A.** `siipi_personnel` est une convention réservée mais **non servie** tant que le point n'est pas tranché ; la route répond « liste non servie : décision en attente », jamais une liste vide qui se lirait comme « aucun agent ». La question « Nom et Prénom » et sa photo (survey:59, 62) sortent du formulaire de référence, comme le bloc nominatif (survey:34-43), remplacé par trois effectifs : `nb_chauffeurs`, `nb_agents`, `nb_autres`. **Si la FNCT lève la règle « aucun nom d'agent » (option C), le bloc nominatif de `test_v3.xlsx` revient dans le formulaire, avec `siipi_personnel`.**

### 1.6 Si le rôle est retenu (point 5), objets à modifier en F2.1

1. Migration nouvelle : `users_role_check` à cinq valeurs et son `COMMENT ON` (modèle : `010:28-43` ; la 010 ne se modifie pas).
2. `UserRole` : `backend/src/middleware/auth.ts:7`.
3. Contrat : `backend/src/openapi/document.ts:270`, puis régénération de `web/src/lib/api-types.ts`.
4. `ROLES_COMMUNAUX` : `comptes.routes.ts:47`, donc `:103` et `:241`.
5. `web/src/composants/communal/Comptes.tsx:19`, libellés dans `fr.json` et `ar.json`.
6. `web/src/App.tsx:50-57`.
7. Les politiques ouvertes par `app.is_authenticated()`, recomptées sur `pg_policies` ; les routes sans `requireRole`.
8. Relecture de `is_active` sur le groupe « terrain ».
9. Campagne nouvelle, qui commence par les refus, inscrite dans `backend/package.json` (chaîne `test`, `package.json:44`).

Sous la proposition B du § 1.3, `app.can_read_commune()` et `app.can_write_commune()` (`020:101-113`) ne changeraient pas.

---

## 2. F0.2 — Le premier périmètre : le relevé de circuit

Proposition : confirmer le relevé de circuit (`SPEC_F:19`, `DEC:22`). *(16/11/2026 : le formulaire décrit ci-dessous est remplacé par le formulaire de la FNCT, pris tel quel, `formulaire_reference/collecte_donnees_primaires_fnct.xlsx` ; voir les notes des §§ 3 et 4.)* Le formulaire de référence était dans `docs/specs_metier/jalon_f/formulaire_reference/` : `releve_circuit_reference.xlsx`, ses CSV d'exemple (`siipi_engins.csv`, `siipi_circuits.csv`) et un `README.md`. **Il suit ce cadrage, pas l'inverse** : le cadrage propose, le formulaire illustre ; si la FNCT retient autre chose, le formulaire se régénère. pyxform 4.5.0 le convertit ; ce contrôle se refait après chaque régénération, et l'ouverture dans Kobo reste à une personne (§ 8).

### 2.1 Ce que le formulaire de référence contient

| Bloc | Contenu | Source dans SIIPI |
|---|---|---|
| Circuit | Choix dans `siipi_circuits`, ou `autre` et un texte | `circuits` |
| Engin | Choix dans `siipi_engins` (`immatriculation`, `type`, `classe_collecte`, `capacite_m3`), ou `autre` : classe, immatriculation, photo | `vehicules`, `classes_engins` (`backend/migrations/087_typologie_engins.sql:53-71`) |
| Équipe | Trois effectifs : `nb_chauffeurs`, `nb_agents`, `nb_autres` (proposition du § 1.5) | aucune liste nominative |
| `trajet` | Question `geotrace`, à la racine, comme aujourd'hui (survey:65) ; ses réglages dans les calculs `trajet_intervalle_s` et `trajet_distance_m` (§ 4.3) | — |
| `troncon` | Type de collecte : `porte_a_porte`, `conteneurs` | `backend/migrations/028_module2_circuits_points_collecte.sql:54-55` |
| `point` (répété) | Nature du point en `select_one`, contenant, capacité, état, photo, son | types de `028:135-145` |

### 2.2 Ce qui sort du formulaire Kobo actuel

| Élément | Renvoi | Raison |
|---|---|---|
| Gouvernorat et commune (374 lignes de choix) | survey:11-18 | La commune est celle du compte. Aucun nom de gouvernorat hors de la base (`CLAUDE.md`, v0.15.41) |
| `username`, `deviceid`, `phonenumber`, `audit`, `start-geopoint` | survey:2-9 | Identifient une personne ou un appareil ; `audit` trace la saisie question par question |
| Aiguillage « Comment souhaitez-vous alimenter les données ? » | survey:24, 25, 48 | Remplacé par le choix `autre` dans chaque liste `siipi_` |
| Listes nominatives du personnel, « Nom et Prénom », photo d'une personne | survey:34-43, 59, 62 | Point ouvert 2 ; `CLAUDE.md` § 2 |
| Dates saisies, cachées par `relevant = false()` | survey:22, 77 | L'heure est prise par l'application (§ 5.4) |
| Contrainte qui impose « bon » | survey:73 | Contredit la photo prévue pour « mauvais » (survey:74) |
| `Point` en choix multiple | survey:70 | Un arrêt a un seul type (`028:135-145`) |
| Types d'engin « benne », « tracteur » | liste `type_engin` | Remplacés par les six classes ; une classe n'est jamais déduite du type |
| Noms automatiques (`group_fe49x53`, `_tat`, `Capacit`) | survey:20, 72, 73 | Illisibles à l'export et à la validation |

Correspondance proposée des douze choix de la liste `zr6co26` : `parc` → `parc_municipal` ; `point_de_d_part` → `debut_collecte` ; `fin_de_collecte` → `fin_collecte` ; `centre_de_transfert` → `centre_transfert` ; `d_chets_hors_conteneur` → `hors_conteneur` ; `point_noir`, `point_de_collecte` inchangés ; `conteneur`, `poubelle`, `conteneur_priv`, `demi_f_t` → `point_de_collecte` avec un contenant ; `point_de_signalisation` → `autre`, faute de type existant. Cette dernière ligne est à valider par un chef de dépôt.

---

## 3. F0.3 — Le sous-ensemble XLSForm

> **Note du 16/11/2026 — la proposition change : le formulaire de la FNCT est la référence.** Karim Larguech a remis le formulaire de la FNCT (`test_v3.xlsx`, export Kobo) avec la consigne « voici le xls type donc ne développe pas un formulaire ». Il est adopté tel quel (`formulaire_reference/collecte_donnees_primaires_fnct.xlsx`) et remplace `releve_circuit_reference.xlsx` ; c'est donc SIIPI qui le lit, et plusieurs refus de cette section deviennent des **lectures** ou des **neutralisations** :
> - **Lus, plus refusés :** une feuille `settings` sans `form_id` ni `form_title` (§ 3.7 : identifiant et titre tirés du code et des titres donnés au téléversement, sinon du nom du fichier, avec un avis) ; le réglage `unset capture=location interval=5` dans `default` d'un `geotrace` (§ 3.5 : lu comme réglage du trajet, avec un avis) ; un fichier externe qui correspond à une liste SIIPI (`engins.csv` → `siipi_engins`, § 3.6 et § 4.3) ; un `choice_filter` qui nomme en nu une colonne de la liste filtrée (§ 3.4).
> - **Neutralisés, plus refusés :** `start-geopoint`, `username`, `deviceid`, `phonenumber`, `audit` (§ 3.2) ; `siipi_personnel` et `personnel.csv`, un groupe « personnel », une question qui fait saisir un nom, `pulldata('personnel', …)` et tout ce qui en dépend. Un élément neutralisé reste dans la définition, marqué, et n'est jamais affiché, collecté ni envoyé ; chaque neutralisation est dite par un avis qui nomme la ligne et le point ouvert. Les points ouverts 1 et 2 (`DEC:33-34`) **ne sont pas tranchés** : la neutralisation tient leurs lignes rouges sans exiger que le formulaire soit réécrit.
> - **Restent refusés**, avec la ligne : les types non supportés (`geoshape`…), `video`, `or_other`, les fonctions hors liste, un fichier qui ne correspond à aucune liste SIIPI, les réglages de trace dans `parameters`, les réglages qui enverraient les données ailleurs.
>
> Le contrat de la définition est `DEFINITION_FORMULAIRE.md` (§ 4.1 fichiers externes, § 5 trajet et répétition des points, § 8 neutralisation) ; le formulaire, `formulaire_reference/README.md`. Les tableaux ci-dessous restent la proposition du 13/11, lue avec cette note.
>
> **Note du 26/11/2026 — la version 2 du formulaire de la FNCT** (décision de Karim Larguech, validée par écrit). Pris tel quel le 16/11, le formulaire reçoit **une** modification : dans la branche « Collecte depuis le terrain » (groupe `group_kp8ox73` « Engins »), juste après `Type_d_engin` et sa question « Autre », la question `engin_terrain` (`select_one_from_file engins.csv`, « Engin », facultative, `choice_filter` `type_engin=${Type_d_engin}`). Raison : dans cette branche, la version 1 ne demande qu'un type d'engin, jamais un engin de la liste ; or une trace exige un engin désigné ou proposé (point ouvert 1, variante B du § 1.4) : l'agent ne pouvait jamais y enregistrer de trajet (constaté sur émulateur le 26/11/2026). La version 2 devient le formulaire de référence et le formulaire type (`formulaire_reference/collecte_donnees_primaires_fnct.xlsx`) ; la version 1 est gardée (`formulaire_reference/archives/collecte_donnees_primaires_fnct_v1.xlsx`). Aucune règle de cette section ne change : la question nouvelle est un fichier externe qui correspond à `siipi_engins` (§ 3.6, § 4.3) et un `choice_filter` sur une colonne de la liste (§ 3.4).

> **Note du 30/11/2026 — retour à la version 1** (décision écrite de Karim Larguech, `DECISIONS_2026-11-12.md` § 4). Dans la branche « Collecte depuis le terrain », l'application n'affiche aucune liste d'engin : le type d'engin et les chiffres du matricule **décrivent** l'engin (`definition.engin_decrit`, `DEFINITION_FORMULAIRE.md` § 5.1), le trajet part, et la commune rattache l'engin décrit dans « Relevés de terrain » — jamais d'office. La version 1 redevient le formulaire de référence et le formulaire type ; la version 2 est archivée (`formulaire_reference/archives/collecte_donnees_primaires_fnct_v2.xlsx`). La variante B du § 1.4 devient : une trace exige un engin désigné, proposé **ou décrit**.

États : **S** supporté (proposé), **R** refusé (proposé), **D** à décider (avec la proposition). Tout refus cite la feuille et la ligne (F1.2, `SPEC_F:221`). Dans les messages, `{n}` est le numéro de ligne.

### 3.1 Types

| Élément | État | Message, ou proposition |
|---|---|---|
| `text`, `integer`, `datetime`, `note`, `calculate`, `select_one`, `select_multiple`, `select_one_from_file`, `image`, `audio`, `geopoint`, `geotrace` | S | — |
| `date`, `decimal` | D | Proposition : supporter. F1b.2 promet « nombre, date et heure » (`SPEC_F:255`) |
| `video` | D | Proposition : refuser comme question ; la vidéo est un objet libre (`SPEC_F:361`). « Ligne {n} : le type video n'est pas lu. Retirez la question : l'agent prend une vidéo à tout moment par le bouton des médias. » |
| `geoshape`, `time`, `range`, `rank`, `barcode`, `file`, `acknowledge`, autres | R | « Ligne {n} : le type {type} n'est pas lu par l'application. Remplacez-le par un type de la liste des types supportés, ou retirez la question. » |
| `select_one … or_other` | R | « Ligne {n} : or_other n'est pas lu. Ajoutez le choix autre à la liste, puis une question text affichée quand ce choix est pris. » |

### 3.2 Métadonnées (employées par le formulaire actuel, survey:2-9)

| Élément | État | Message, ou proposition |
|---|---|---|
| `start`, `end`, `today` | D | Proposition : supporter. L'application les remplit : début et fin de session, jour de Tunis |
| `start-geopoint` | D | Proposition, suspendue au point ouvert 1 : refuser. « Ligne {n} : start-geopoint n'est pas lu. Retirez la ligne : la position est prise par le trajet et par chaque point. » |
| `username`, `deviceid`, `phonenumber` | D | Proposition, suspendue aux points ouverts 1 et 2 : refuser. « Ligne {n} : {type} n'est pas lu, il désignerait une personne ou son téléphone. Retirez la ligne. » |
| `audit` | D | Proposition, suspendue au point ouvert 1 : refuser. « Ligne {n} : audit n'est pas lu, il enregistrerait la position de l'agent à chaque question. Retirez la ligne. » |

### 3.3 Structure

| Élément | État | Message |
|---|---|---|
| `begin_group`, groupes imbriqués, `begin_repeat` | S | — |
| Répétition dans une répétition | R | « Ligne {n} : un groupe répété ne peut pas en contenir un autre. Sortez le groupe {nom} du groupe répété. » |
| Groupe non fermé, ou fermé deux fois | R | « Ligne {n} : le groupe {nom} n'est pas fermé. Ajoutez la ligne end_group ou end_repeat qui lui correspond. » |

### 3.4 Colonnes

| Élément | État | Message, ou proposition |
|---|---|---|
| `type`, `name`, `label`, `required`, `relevant`, `constraint`, `constraint_message`, `calculation`, `choice_filter`, `default`, `parameters` | S | — |
| `label::Français (fr)`, `label::العربية (ar)` et leurs équivalents pour `constraint_message` | S | — |
| `label` seule, sans langue | D | Proposition : acceptée comme français, avec l'avis « Aucun libellé arabe : le formulaire s'affichera en français ». Le formulaire actuel n'a que `label` |
| `hint`, `required_message` | D | Proposition : supporter |
| Colonnes de filtre dans `choices` (`gouv_id`, survey:15) | S | Toute colonne de `choices` peut servir à `choice_filter` |
| `file` | D | Proposition : tolérée vide ; remplie → « Ligne {n} : la colonne file n'est pas lue. Videz-la. » |
| `appearance`, `read_only`, `repeat_count`, `trigger`, `media::…` | R | « Ligne {n} : la colonne {colonne} n'est pas lue par l'application. Videz-la pour cette ligne. » |
| Contrainte sans message (survey:53, 73) | D | Proposition : avis, pas refus : « Ligne {n} : la contrainte n'a pas de message. Ajoutez constraint_message : l'agent verra sinon "Valeur refusée". » |

### 3.5 Paramètres

| Élément | État | Message, ou proposition |
|---|---|---|
| `max-pixels` sur `image` (survey:56) | S | — |
| `randomize=false` (survey:50) | S | Sans effet |
| `randomize=true`, `seed` | R | « Ligne {n} : l'ordre aléatoire des choix n'est pas lu. Retirez randomize. » |
| Intervalle de la trace sur `trajet` | D | Voir § 4.3 |
| Réglages de trace dans `default` (`unset capture=location interval=5`, survey:65) | R | « Ligne {n} : les réglages du trajet ne se mettent pas dans default. Videz default et suivez la convention du trajet. » |

### 3.6 Fonctions et syntaxe

| Élément | État | Message, ou proposition |
|---|---|---|
| `selected`, `if`, `concat`, `coalesce`, `sum`, `regex`, `position`, `once`, `now`, `pulldata`, `jr:choice-name` | S | Toutes employées par le formulaire actuel |
| `.`, `..`, `${nom}`, `and`, `or`, `=`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `div`, `mod` | S | — |
| `not()`, `true()`, `false()` (survey:14, 18, 22, 77) | D | Proposition : supporter. Aucune des trois n'est dans la liste de `SPEC_F:101` |
| `count`, `count-selected`, `string-length`, `today()`, `round`, `int` | D | Proposition : refuser en F0 ; tout ajout passe par une décision écrite (`SPEC_F:442`) |
| Toute autre fonction | R | « Ligne {n}, colonne {colonne} : la fonction {fonction} n'est pas lue. Fonctions lues : selected, if, concat, coalesce, sum, regex, position, once, now, pulldata, jr:choice-name, not, true, false. » |
| `pulldata` sur un fichier sans préfixe `siipi_` | R | « Ligne {n} : pulldata ne lit que les listes fournies par SIIPI. Remplacez {fichier} par une liste dont le nom commence par siipi_. » |
| Référence à une question inexistante | R | « Ligne {n} : ${nom} ne désigne aucune question du formulaire. Corrigez le nom. » |

### 3.7 Réglages (feuille `settings`)

| Élément | État | Message, ou proposition |
|---|---|---|
| `form_title`, `form_id`, `version`, `default_language` | S | Absents du formulaire actuel ; `form_title` et `form_id` sont exigés : « Feuille settings : ajoutez form_title et form_id. » |
| `style` (`theme-grid no-text-transform`, settings:2) | D | Proposition : ignoré, avec l'avis « Le style est propre à Kobo : l'application ne l'applique pas » |
| `public_key`, `submission_url`, `auto_send`, `auto_delete` | R | « Feuille settings : {reglage} enverrait les données ailleurs que dans SIIPI. Retirez-le. » |

---

## 4. F0.4 — Les conventions de nommage

> **Note du 16/11/2026 — le formulaire de la FNCT est la référence** (voir la note du § 3). Les conventions de cette section restent celles qu'un formulaire *nouveau* suit, mais le formulaire de la FNCT ne les suit pas et n'est pas réécrit ; SIIPI le lit ainsi :
> - **Fichiers externes (§ 4.2, § 4.3).** Un fichier sans préfixe `siipi_` n'est plus refusé s'il correspond à une liste SIIPI : `engins.csv` et `pulldata('engins', …)` sont servis depuis `siipi_engins`, avec les colonnes que le formulaire emploie (`name`, `label`, `matricule` ← `immatriculation`, `id_commune` ← code municipal de la commune de l'agent, `type_engin` ← `type`). La correspondance est écrite dans la définition (`fichiers`). Un fichier qui ne correspond à aucune liste reste refusé, nommé. `personnel.csv` n'est **jamais servi** : la question qui le nomme est neutralisée (point ouvert 2, non tranché).
> - **`point` (§ 4.1).** Une répétition qui contient un `geopoint` est reconnue comme la répétition des points relevés, quel que soit son nom (`group_yr3lt49`), avec un avis.
> - **Réglages de la trace (§ 4.3).** Le réglage écrit par Kobo dans `default` du `trajet` (`interval=5`) est lu, avec un avis ; les `calculate` réservés de l'option B restent lus et l'emportent s'ils existent. L'écart avec `SPEC_F:206` reste à valider.
> - **Ce qui sort du formulaire Kobo (§ 2.2)** n'en sort plus : le formulaire est pris tel quel. Les éléments que le § 2.2 retirait pour les lignes rouges (métadonnées, listes nominatives, « Nom et Prénom », photo d'une personne) sont neutralisés ; les autres (gouvernorat et commune, aiguillage, dates cachées, `Point` en choix multiple, types d'engin, noms automatiques) sont lus tels quels, et leurs écarts sont des constats (`formulaire_reference/README.md` § 4).

### 4.1 Noms réservés

| Nom | Où | Règle proposée |
|---|---|---|
| `siipi_…` | Nom de liste, de fichier, premier argument de `pulldata` | Quatre noms admis : `siipi_engins`, `siipi_circuits`, `siipi_points`, `siipi_personnel` (non servie, § 1.5). Tout autre `siipi_x` est refusé : « La liste {nom} n'existe pas dans SIIPI. Listes fournies : … » |
| `troncon` | `begin_group` | Un seul, hors de toute répétition |
| `point` | `begin_repeat` | Un seul, hors de `troncon` : l'application rattache le point au tronçon en cours |
| `trajet` | Question `geotrace` | Une seule, à la racine : un trajet par session, que les tronçons découpent |
| `autre` | Choix d'une liste `siipi_` | Ouvre la saisie hors liste |
| `trajet_intervalle_s`, `trajet_distance_m` | Questions `calculate` | Les réglages de la trace (§ 4.3) ; absents de `SPEC_F:199-207`, à valider |

Un nom réservé employé pour autre chose est refusé : « Ligne {n} : {nom} est un nom réservé par SIIPI. Renommez la question. » Le choix `autre` n'est réservé que dans une liste `siipi_` ; dans une autre liste (par exemple `type_point`, dont `autre` est une valeur de `028:135-145`), il reste un choix ordinaire, qui ne crée aucun élément proposé.

### 4.2 Colonnes de chaque liste `siipi_`

Toutes portent `name` (identifiant SIIPI) et `label`. La commune n'y figure pas : la liste servie est déjà celle de la commune du compte.

| Liste | Colonnes proposées | Exclu, et pourquoi |
|---|---|---|
| `siipi_engins` | `name`, `label` (immatriculation et classe), `immatriculation`, `type`, `classe_collecte`, `capacite_m3`. Engins `en_service` seulement (`backend/migrations/032_module3_parc_materiel.sql:71`) | `driver_name` (`backend/migrations/003_vehicules.sql:13`) : un nom de chauffeur. Position et champs télématiques |
| `siipi_circuits` | `name`, `label`, `code`, `mode_collecte`, `poste`, `voyages_par_jour`, `vehicule_id` | `chauffeur_nom` et `prestataire_nom`, ajoutés par la route (`circuits.routes.ts:21`, `:40-43`) |
| `siipi_points` | `name`, `label`, `circuit_id`, `voyage`, `ordre`, `type`, `lat`, `lng` | `observation` (`028:126`) et `attributs` (`backend/migrations/047_champs_libres_actions.sql:115`) : contenus libres, non contrôlés |
| `siipi_personnel` | Non servie (§ 1.5) | — |

Les fichiers Kobo actuels ne suivent aucun format commun : `engins.csv` est séparé par `;` avec BOM, `personnel.csv` par `,` sans BOM. Proposition : UTF-8 sans BOM, virgule, LF.

### 4.3 Comportements

- **`pulldata('siipi_engins', 'immatriculation', 'name', ${engin})`.** L'application lit la liste locale. Proposition : une colonne absente du tableau ci-dessus est refusée au téléversement. Pour le choix `autre`, `pulldata` rend une chaîne vide.
- **Choix `autre`.** Proposition : SIIPI ajoute la ligne `autre` (« Autre », « أخرى ») en fin de chaque liste servie. Le formulaire porte les questions de saisie manuelle, affichées par `relevant` quand le choix vaut `autre`. La saisie crée un élément « proposé » (§ 5). `OTHER` (survey:51, 61) devient `autre`.
- **Réglages de la trace.** `SPEC_F:206` les place dans la colonne `parameters`. pyxform 4.5.0 le refuse sur un `geotrace` : « The accepted parameter keys for this question type are 'allow-mock-accuracy, incremental, reference-geometry'. The following are invalid parameter key(s): 'capture, interval'. » Options : A. `parameters` ; B. deux `calculate` réservés, `trajet_intervalle_s` (secondes) et `trajet_distance_m` (mètres). **Proposition : B.** Avec A, le formulaire ne serait plus un XLSForm valide. **C'est un écart à la spécification, à valider** : la convention « colonne `parameters` » ne tient pas telle quelle.

### 4.4 Le formulaire reste un XLSForm valide

Preuve par construction, et par une conversion : pyxform 4.5.0 convertit le formulaire de référence (contrôle à refaire après chaque régénération). Ni ODK Validate ni Kobo n'ont été lancés.

| Convention | Ce qu'elle est pour Kobo |
|---|---|
| `select_one_from_file siipi_engins.csv` | Un type standard. Un fichier d'exemple de même en-tête, avec la ligne `autre`, est joint au formulaire dans Kobo |
| `troncon`, `point`, `trajet`, `autre` | Des noms ordinaires de groupe, de question, de choix |
| `pulldata('siipi_engins', …)` | L'appel standard sur le fichier joint |
| `trajet_intervalle_s`, `trajet_distance_m` | Deux `calculate` ordinaires, que Kobo calcule sans rien en faire |

Reste à établir par une personne : l'ouverture dans Kobo sans erreur, dont la version de pyxform peut différer de la 4.5.0, et l'aperçu avec les fichiers d'exemple (§ 8).

---

## 5. F0.5 — Le modèle de données d'une collecte

Proposition : tous les identifiants sont des UUID tirés sur le téléphone (`SPEC_F:81`, `:287`). Le dépôt n'a aucune clé d'idempotence générale ; le seul précédent est l'unicité naturelle de `traces_engins` (`backend/migrations/085_connecteur_gps.sql:142`). Proposition : la clé primaire de chaque objet **est** l'identifiant du téléphone, et un renvoi répond « déjà reçu » sans rien écrire.

### 5.1 Objets (noms de tables proposés)

| Objet | Attributs | Rattachement |
|---|---|---|
| `terrain_sessions` | `id`, `commune_id`, formulaire et version, `engin_id` ou engin proposé, `circuit_id` ou circuit proposé, `voyage`, `commence_le`, `termine_le`, `recu_le`, `jour_tunis`, `etat`, `depose_par` | Commune ; engin et circuit |
| `terrain_reponses` | `id`, `session_id`, objet porteur (session, tronçon ou point), `question`, `valeur` | Session |
| `terrain_points_trace` | `session_id`, `rang`, `horodatage`, position, altitude, `precision_m`, `vitesse_kmh`, `cap`, `ecarte` | Session ; jamais un compte |
| `terrain_troncons` | `id`, `session_id`, `rang`, rangs de début et de fin dans la trace, `mode_collecte` | Session |
| `terrain_points_releves` | `id`, `session_id`, `troncon_id`, `rang`, `horodatage`, position, `precision_m`, `type` | Tronçon |
| `terrain_medias` | `id`, `session_id`, `nature` (photo, son, vidéo, note), question ou « libre », tronçon, `horodatage`, position, empreinte calculée sur le téléphone, `fichier_id` | Session ; question, ou objet libre |
| `terrain_elements_proposes` | `id`, `session_id`, `nature` (engin, circuit ; une personne : suspendu au point ouvert 2), valeurs saisies, `issue` (en attente, accepté, rapproché, rejeté), `rapproche_de` | Session |

```mermaid
erDiagram
  terrain_sessions ||--o{ terrain_reponses : porte
  terrain_sessions ||--o{ terrain_points_trace : enregistre
  terrain_sessions ||--o{ terrain_troncons : "se découpe en"
  terrain_troncons ||--o{ terrain_points_releves : contient
  terrain_sessions ||--o{ terrain_medias : accompagne
  terrain_troncons |o--o{ terrain_medias : situe
  terrain_sessions ||--o{ terrain_elements_proposes : propose
  terrain_medias |o--|| fichiers : "octets dans"
  terrain_sessions }o--o| vehicules : engin
  terrain_sessions }o--o| circuits : circuit
```

### 5.2 Correspondance avec les tables métier

| Objet | Table métier visée, à l'intégration (F6) | Manque constaté |
|---|---|---|
| Session | `circuits` | — |
| Points de trace | `circuits.trace`, une seule géométrie par circuit (`backend/migrations/019_circuits_controle_terrain.sql:61`) | L'import actuel **écrase** l'itinéraire prévu (`backend/src/routes/pointsCollecte.routes.ts:604-621`) : constat E4 de `v1`, non corrigé. F6.4 en hériterait (`SPEC_F:385`) |
| Tronçons | Aucune : seul `circuits.mode_collecte` existe (`028:54-55`) | Table à créer en F6, ou tronçons gardés dans la zone de dépôt |
| Points relevés | `points_collecte` (`028:89-92`) | `source` n'a aucune valeur « terrain » (`backend/migrations/042_points_suggeres.sql:91-93`) ; un point exige un circuit |
| Médias | `fichiers` | Aucun usage « terrain » (`backend/migrations/083_logos_communes.sql:31-34`) ; aucun type audio ni vidéo (`083:36-46`) ; plafond de 8 Mo (`backend/src/services/fichiers.ts:45`) |
| Éléments proposés | `vehicules`, `circuits` | Aucun état « proposé » sur ces tables |

`traces_engins` n'est pas visée : sa provenance n'admet que `gps_fournisseur` et elle ne porte ni circuit ni voyage (`085:127-143`).

### 5.3 Ce qui n'entre jamais dans les tables métier avant validation

- Aucune ligne de la zone de dépôt, quelle qu'elle soit (`SPEC_F:39`).
- Un engin ou un circuit proposé : il n'entre au registre que par le geste du directeur (F6.5). Le circuit proposé est un ajout à `SPEC_F:85` et `:387`, qui ne nomment que l'engin et l'agent : à valider.
- Proposition, suspendue au point ouvert 2 : aucune personne proposée, le registre du personnel ne s'alimentant pas depuis un téléphone (§ 1.5). `SPEC_F:85` et `:387` prévoient au contraire un agent proposé.
- La donnée brute ne se modifie jamais : une correction de F6.3 s'écrit à côté (règle d'or 1.5).
- Un point de trace écarté pour sa précision reste en base, marqué (`SPEC_F:337`).
- Une valeur absente reste absente : ni vitesse `0`, ni précision `0` à sa place (règle d'or 1.1).

### 5.4 Point ouvert 4 — l'heure

`SPEC_F:87` écrit « en UTC » ; la règle d'or 1.3 veut l'heure de Tunis.

| Option | Conséquence |
|---|---|
| A. Texte UTC sans décalage | Répète le piège des waypoints, écrits « Z » en heure locale (`backend/src/services/kml.ts:27-36`) |
| B. Heure locale sans décalage | Ambiguë dès que le téléphone est mal réglé |
| C. Instant avec décalage (`2026-11-13T07:35:41+01:00`), stocké en `TIMESTAMPTZ` ; jour métier calculé par le serveur en `Africa/Tunis` | Un instant sans ambiguïté et un jour de Tunis ; les deux pièces sont satisfaites |

**Proposition : C.** Elle reprend A-5 de `v1:409`. Règles associées, reprises de `085:141` et `085:159-169` : un horodatage antérieur à 2020, ou postérieur de plus de **10 minutes** à la réception, n'est pas daté « maintenant » ; il est gardé avec sa valeur brute et signalé. `recu_le` est l'heure du serveur ; l'écart d'horloge est un avis, jamais une correction.

---

## 6. F0.6 — Les règles du hors-ligne

Chaque valeur est une proposition. Celles qui ne reprennent aucune règle existante — 7 jours hors réseau, 120 s de son, 30 s et 720p de vidéo, 2 000 caractères, 1 Mo par morceau, 200 Mo par collecte, bornes de l'intervalle, purge à 7 jours — sont des **valeurs de départ, à mesurer en F3 et F4** sur les téléphones relevés : leurs raisons ne mesurent rien. Les 2048 pixels reposent sur survey:56, hors dépôt.

| Règle | Proposition | Raison | Règle existante reprise |
|---|---|---|---|
| Jeton | 8 h par défaut (`JWT_EXPIRES_IN`), inchangé | Une seule durée dans toute l'API | `backend/src/config.ts:33` |
| Saisie sans réseau | 7 jours après la dernière synchronisation. Au-delà, aucune collecte **nouvelle** ; rien n'est effacé | Une semaine de travail ; au-delà les listes sont trop vieilles | Aucune : valeur nouvelle |
| Envoi | Demande un jeton valide, donc une reconnexion quand il a expiré. Contredit l'envoi « sans action de l'agent » (`SPEC_F:315`, `:323`) : à lever au § 7 | La révocation reste effective | `auth.routes.ts:66` |
| Photo | 2048 pixels au plus grand côté, JPEG, 8 Mo | Valeur du formulaire actuel (survey:56) | `fichiers.ts:45` |
| Son | 120 s, 8 Mo | Une observation dictée | Plafond général de 8 Mo |
| Vidéo | 30 s, 720p, 50 Mo | Montrer un dépôt, pas filmer une tournée | Plafond de `rapport_etude` (`083:48-51`) |
| Note | 2 000 caractères | Tient sur un écran | Aucune |
| Morceau d'envoi | 1 Mo décodé | Passe sous le corps général de 12 Mo (`backend/src/app.ts:161`) et se rejoue vite en 3G | Aucun envoi par morceaux n'existe |
| Médias d'une collecte | 200 Mo | Téléphone d'entrée de gamme | Aucune |
| Intervalle de trace | 5 s par défaut ; de 1 à 60 s, ou de 5 à 100 m | Valeur du formulaire actuel (survey:65) | — |
| Précision | Point marqué au-delà de 15 m | Seuil d'alerte de A-6 | `v1:410` |
| Purge du téléphone | 7 jours après l'accusé de réception de la collecte **et** de ses médias | Laisser l'agent vérifier ; ne pas garder | Principe de `v1:335-336` ; durée à fixer avec la DSI |

**Un formulaire change pendant une collecte.** Une collecte commencée se termine avec sa version (`SPEC_F:445`). Proposition : le serveur accepte sans limite de délai une collecte faite sous une version retirée, et la marque « version retirée ». Refuser ferait perdre une donnée de terrain pour une raison de calendrier.

**Téléphone perdu.**

- Le directeur désactive le compte ; avec la relecture de `is_active` (§ 1.3), l'effet est immédiat côté serveur.
- Proposition : base locale chiffrée, application verrouillée par le code de l'appareil.
- Les collectes non envoyées sont perdues. La liste des collectes le dit par l'absence, jamais par un « 0 point ».
- Le téléphone ne porte aucun nom d'agent si la proposition du § 1.5 est retenue.

**Empreintes.** `fichiers.sha256` porte sur les octets nettoyés de leurs EXIF (`fichiers.ts:381-383`, `backend/src/routes/fichiers.routes.ts:141`). L'empreinte du téléphone ne lui sera donc pas égale pour une photo. Proposition : deux empreintes — celle du téléphone, qui contrôle le transport, sur `terrain_medias` ; celle du fichier stocké, sur `fichiers`.

**Métadonnées.** La position lue dans l'EXIF est rendue, jamais gardée (`fichiers.routes.ts:164-165`). Aucun nettoyage n'existe pour le son et la vidéo, que F5 exige (`SPEC_F:361`, `:371`). Proposition : ce nettoyage est un préalable de F2.6 et de F5, à construire ; à défaut, « stocké tel quel » ne se fait que par une entrée datée, qui en écrit le constat.

---

## 7. Les points ouverts

| # | Point | Instruit au | Valeur proposée | Qui tranche |
|---|---|---|---|---|
| 1 | La trace et la personne (`DEC:33`) | § 1.4 | Trace rattachée à l'engin et au circuit ; auteur une fois par session, sans agrégat ni jointure aux positions, gardé en lecture restreinte et journalisée (l'effacer dérogerait à la règle d'or 1.4) ; téléphone de service ; positions hors de l'audit | Nacer, juriste |
| 2 | Les noms d'agents (`DEC:34`) | § 1.5 | Aucun nom ; effectif par fonction ; `siipi_personnel` non servie | Nacer, juriste |
| 3 | Déclaration INPDP (`DEC:35`) | § 1.4 | Aucune trace en commune réelle avant la réponse écrite ; F4 et F7 ne se closent pas sans elle | Juriste |
| 4 | L'heure (`DEC:36`) | § 5.4 | Instant avec décalage, `TIMESTAMPTZ`, jour de Tunis calculé par le serveur | Karim Larguech |
| 5 | Le cinquième rôle (`DEC:37`) | § 1.3 | `agent_terrain`, hors de `can_read_commune` ; `is_active` relu sur le groupe terrain ; courriel facultatif | Nacer ; DSI pour le courriel |
| 6 | Amendements A-1 à A-8 (`DEC:38`) | ci-dessous | Garder A-1, A-2 (principe), A-5, A-7, A-8 ; A-3 hors périmètre ; A-4 et A-6 à réécrire | Nacer, chef de dépôt pour A-1 et A-6 |
| 7 | La numérotation (`DEC:39`) | ci-dessous | S'en tenir au registre : « lot F0 du 02/11 » désigne l'ancien, « F0 — Cadrage » le nouveau | Karim Larguech |
| 8 | Commune de recette de F7 (`SPEC_F:451`) | — | Non instruit : aucune pièce au dépôt | Nacer |
| 9 | Téléphones des agents (`SPEC_F:453`) | § 1.4 | Téléphone de service ; modèles à relever sur place, trois au moins (`SPEC_F:441`) | Karim Larguech, chef de dépôt |
| 10 | Usages du rôle (`SPEC_F:455`) | § 1.1 | Le relevé de circuit seulement ; tout autre usage par une entrée datée | Nacer |

**Point 6, en détail.** A-4 décrivait un tronçon sans trace continue (`v1:408`) : il est incompatible avec le découpage de F4.7 ; reste tenable « aucun service réputé fait sans déclaration ». A-6 interdisait un type présélectionné (`v1:410`), alors que `default` est dans le sous-ensemble (`SPEC_F:99`). Proposition : `default` refusé sur la question de type du groupe `point`, admis ailleurs.

**Autres contradictions de la feuille de route, à lever par écrit :** la dépendance de F5 envers F4 (`SPEC_F:123` contre `:139`) ; qui affecte un formulaire conçu par une commune (`SPEC_F:219` contre `:227`) ; l'envoi « sans aucune action » (`SPEC_F:315`, `:323`) contre un jeton expiré quand le réseau revient — options : A. reconnexion assumée et critère de F3 réécrit, B. jeton d'envoi à portée réduite, `is_active` relu ; les réglages de la trace dans `parameters` (`SPEC_F:206`), que pyxform refuse (§ 4.3) ; Kobo relié à l'API dans le diagramme (`SPEC_F:43`) alors que le téléversement est manuel (`SPEC_F:219`) ; le fond de carte téléchargé à l'avance (`SPEC_F:341`) contre la politique des tuiles OpenStreetMap, instruit dans `docs/specs_metier/jalon_f/REGISTRE_LICENCES.md` § 5 ; ce registre (F0.7) ajoute Flutter, Dart et XLSForm, absents de `docs/specs_metier/sources/terrain/ANALYSE_EXISTANT.md:132-143`.

---

## 8. Critère de sortie de F0, et ce qui reste à une personne

Critère écrit : « La spécification est validée par la FNCT, et le formulaire de référence s'ouvre sans erreur dans Kobo » (`SPEC_F:211`).

| Reste à faire | Par qui |
|---|---|
| Trancher les points 1 à 10 du § 7, par une entrée datée au registre des décisions | Nacer, Karim Larguech, juriste, DSI, chef de dépôt |
| Ouvrir le formulaire de référence dans Kobo, joindre les fichiers d'exemple, le prévisualiser, noter toute erreur | Karim Larguech |
| Valider l'écart du § 4.3 (réglages de la trace dans deux calculs, non dans `parameters`) et dire si Kobo refuse lui aussi `capture` et `interval` | Karim Larguech |
| Valider la correspondance des types de point (§ 2.2) et les plafonds des médias (§ 6) | Chef de dépôt |
| Répondre sur la déclaration INPDP et sur le sort du lien auteur–session | Juriste |
| Fixer la durée de garde sur l'appareil et le courriel facultatif | DSI |
| Vérifier à la source les licences marquées « à vérifier » dans `REGISTRE_LICENCES.md` | Karim Larguech |
| Régénérer le formulaire de référence si une proposition des §§ 1.5 et 2 à 4 est changée, et refaire la conversion pyxform | Claude, après validation de ce document |
| Reporter l'état de F0 dans `SPEC_F` (tableau « État des sous-jalons ») et dans `FEUILLE_DE_ROUTE.md` | Claude, après la validation écrite |

Aucun code, aucune migration, aucune branche de code de F1 ou de F2 avant ces validations (`CLAUDE.md` § 10).
