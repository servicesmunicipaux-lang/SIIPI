# Décisions — 12 novembre 2026

Suite des registres du 16 et du 20 octobre et du 4 novembre. Claude Code applique ces décisions telles quelles ; elles priment sur les valeurs par défaut des spécifications. Une décision ne se modifie que par une nouvelle entrée datée.

**Origine.** Décision rapportée par Karim Larguech (FNCT) dans la session Claude Code du 12 novembre 2026 : « Nacer est d'accord : archive l'ancienne spec et remplace ». Ce registre consigne cet accord, ce qu'il emporte, et ce qu'il ne tranche pas. Il n'ajoute aucune décision que personne n'a prise.

## 1. Jalon F — la feuille de route du 12 novembre remplace la spécification du 2 novembre

- `SPEC_F_releve_terrain.md` est désormais la **feuille de route du jalon F du 12 novembre 2026** (Karim Larguech) : une application mobile de collecte de terrain, en dix sous-jalons, de F0 (cadrage) à F8 (éditeur complet de formulaires).
- La spécification du 2 novembre 2026 est **archivée, non effacée** : `SPEC_F_releve_terrain_v1_2026-11-02.md`. Elle garde ses constats (E1 à E6, § 1), ses instructions de décision (§ 2) et ses amendements (§ 8), qui restent une lecture exacte du dépôt à la v0.15.85. `sources/terrain/ANALYSE_EXISTANT.md` (analyse de l'existant et registre des licences) reste en place.
- **La pause du 4 novembre est levée** (`DECISIONS_2026-11-04.md`, ordre de travail) : le jalon F est rouvert. La collecte par KoboToolbox et l'import Kobo du jalon G (G3) ne changent pas.
- **Méthode** : un sous-jalon à la fois ; Claude présente les étapes, attend la validation écrite de Karim Larguech (en concertation avec Nacer), puis code sur une branche `jalon-f/<sous-jalon>` (`CLAUDE.md`, § 10).

## 2. Ce que le remplacement emporte

Lecture des deux documents côte à côte. Chaque ligne « remplacée » l'est par le texte de la feuille de route du 12 novembre ; le détail se fixe en F0.

| Décision du 02/11/2026 | Devient |
|---|---|
| **F-1 — forme** : PWA, « aucune enveloppe ni application native n'est construite » ; la trace d'un véhicule ne vient jamais du téléphone | **Remplacée** : application mobile native, Android seulement, Flutter par défaut ; la trace est enregistrée par l'application (F4) |
| **F-2 — qui écrit** : rôle `chef_equipe`, qui propose seulement et ne porte aucune trace | **Remplacée dans son principe** : un rôle « agent de terrain », rattaché à une commune, limité à la collecte ; sa définition est l'objet de F0.1. Le principe « rien n'entre dans les tables métier avant validation par la commune » est gardé (zone de dépôt, F6) |
| **F-3 — premier périmètre** : le relevé de circuit | **Gardée**, à confirmer en F0.2 |
| **F-4 — hors-ligne** : ajout seulement, identifiant créé sur l'appareil, un envoi rejoué ne crée rien | **Gardée dans son principe** ; règles détaillées en F0.6 |
| Lots F1, F1b à F1f, F2, F3, F4 (PWA) | **Ne sont plus au programme sous cette forme.** Leur contenu (constat du jour, carnet et pleins, constats sur un point, porte-à-porte par tronçon, mode inventaire, réclamations sur la carte) n'est repris par la nouvelle feuille de route que s'il y figure |
| Lot F0 du 02/11 (service worker, import qui ne remplace que l'importé) | **Reste livré** (v0.15.89). Le « F0 — Cadrage » de la nouvelle feuille de route est un autre objet, qui porte le même nom |

## 3. Ce que l'accord ne tranche pas — à trancher par écrit en F0

L'accord porte sur le remplacement du document. Il ne dit rien des points suivants, où la feuille de route du 12 novembre rencontre une ligne rouge ou une règle d'or. **Tant qu'ils ne sont pas tranchés par une entrée datée, les lignes rouges de `SPEC_v0.16.md` et les règles de `CLAUDE.md` tiennent, et aucun code du jalon F ne les contredit.**

| # | Point | Ce qui se heurte |
|---|---|---|
| 1 | **La trace et la personne.** L'application enregistre la trace, écran éteint, sous le compte d'un agent | Ligne rouge : « pas de GPS individuel, ni sur un balayeur ni sur aucun agent ; une trace appartient à un véhicule et à un circuit, jamais à une personne nommée ». À fixer : à quoi la trace est rattachée (engin et circuit, pas le compte), sur quel téléphone (de service ou personnel), ce que le journal d'audit en garde. **Tranché le 30/11/2026 pour l'engin de la branche « Collecte depuis le terrain » (§ 4)** : l'engin décrit par son type et son matricule, proposé, rattaché par la commune |
| 2 | **Les noms d'agents sur le téléphone.** La liste `siipi_personnel` est téléchargée et l'équipe est saisie dans le formulaire | Règle du 02/11 : « aucun nom d'agent saisi, chargé ou envoyé par l'application » ; `GET /circuits` sans nom de chauffeur pour le terrain. À fixer : la règle est-elle levée, pour quels champs, avec quelle durée de garde sur l'appareil |
| 3 | **Déclaration INPDP** (loi organique n° 2004-63) pour la géolocalisation d'engins conduits par des agents identifiables | Demandée au juriste de la FNCT avant toute trace (spécification du 02/11, § 3.6 et § 6) : toujours sans réponse au dépôt |
| 4 | **L'heure.** La feuille de route écrit « toutes les heures sont enregistrées en UTC » | Règle d'or 1.3 : l'heure est celle de Tunis ; la spécification du 02/11 retenait un horodatage avec décalage, la date métier étant la date d'observation |
| 5 | **Le cinquième rôle.** « Agent de terrain » s'ajoute à la matrice à quatre rôles | Coût relevé le 02/11 : contrainte `users_role_check`, politiques qui emploient `is_authenticated`, révocation relue à chaque requête, un courriel par compte |
| 6 | **Le sort des amendements A-1 à A-8** (photo facultative, constats sur un point, saisie automatique, jamais de type par défaut, auteur porté une fois par relevé) | Non repris dans la feuille de route du 12 novembre : gardés, ou abandonnés |
| 7 | **La numérotation.** « F0 » désigne deux objets (§ 2) | Renommer les sous-jalons, ou s'en tenir à ce registre pour lever l'ambiguïté |

Les trois « points à trancher en F0 » de la feuille de route elle-même (commune de recette, téléphones des agents, usages du rôle) s'y ajoutent.

## 4. Entrée du 30 novembre 2026 — point ouvert 1, l'engin de la branche « Collecte depuis le terrain » (tranché le 30/11/2026)

**Origine.** Décision écrite de Karim Larguech dans la session Claude Code du 30 novembre 2026 : dans la branche « Collecte depuis le
terrain », l'application n'affiche aucune liste d'engin, et le trajet démarre lorsque le type d'engin est choisi et le matricule
saisi. Elle remplace la version 2 du formulaire de la FNCT (26/11/2026), qui ajoutait à cette branche une liste d'engin
(`engin_terrain`).

| Décision | Ce qu'elle emporte |
|---|---|
| **Aucune liste d'engin** dans la branche « Collecte depuis le terrain » du formulaire de la FNCT | Le formulaire de référence et le formulaire type **redeviennent la version 1** (`formulaire_reference/collecte_donnees_primaires_fnct.xlsx`, SHA-256 `534bba4f…`) ; la version 2 est archivée (`formulaire_reference/archives/collecte_donnees_primaires_fnct_v2.xlsx`, `b784cecb…`) ; le seed retire une version 2 publiée avec le motif de cette décision, jamais effacée |
| **Le trajet part** dès que le **type d'engin** est choisi (`Type_d_engin` : benne, tracteur, « Autre » — « Autre » suffit) **et** les **chiffres du matricule** saisis (`chiffres_matricule`) | L'engin est **décrit** : `definition.engin_decrit` (`DEFINITION_FORMULAIRE.md` § 5.1, règle générique, pas propre au formulaire de la FNCT) ; l'application refuse le trajet en nommant ce qui manque (type, matricule, chiffres) |
| L'engin décrit est **proposé, jamais désigné d'office** | SIIPI reçoit la collecte sans engin (`engin_id` NULL, `engin_propose` vrai) ; la description devient un **élément proposé** de nature engin, qui porte le type et les chiffres (migration 119). Une trace sans engin ni désigné, ni proposé, ni décrit reste refusée |
| Dans « Relevés de terrain » (F6), **SIIPI propose** l'engin de la commune dont l'immatriculation se termine par ces chiffres ; **le directeur confirme ou choisit** | `app.engins_candidats_decrits` : tous les engins qui conviennent, **aucun choisi** ; le type dit s'il concorde, sans écarter personne ; la décision passe par les gestes existants de F6 (rapprocher, accepter en entrant l'engin au registre, rejeter). **Rien n'est rattaché d'office** |
| La branche « Télécharger depuis la plateforme » **garde sa liste** `engin` | Inchangée, avec la catégorie du formulaire servie dans `type_engin` (`type_formulaire`, migration 118) |

La ligne rouge tient : la trace appartient à la collecte et à son engin (désigné, ou décrit puis rattaché par la commune), jamais à
une personne. Les autres questions du point ouvert 1 (le téléphone, ce que garde le journal) ne sont pas tranchées par cette entrée.
La même décision porte un second point, l'import d'un formulaire depuis l'application ; il est consigné au § 5, avec sa mise en œuvre.

## 5. Entrée du 30 novembre 2026 — importer un formulaire depuis l'application (décision écrite de Karim Larguech, partie 2)

La décision du 30/11/2026 a deux parties ; la première (la branche « Collecte depuis le terrain » sans liste d'engin, l'engin proposé
d'après son type et son matricule, le formulaire de référence revenu à sa version 1) s'inscrit au § 4. La seconde :

**Un formulaire XLSForm peut être importé depuis l'application par l'agent de terrain.** Bouton « Importer un formulaire » sur l'accueil,
sélecteur de fichiers du téléphone, formats `.xlsx` **et** `.xls` (Excel 97-2003). SIIPI applique le **même contrôle que le portail**
(`lireXlsForm`, F1) ; un refus affiche les erreurs ligne par ligne dans l'application (FR/AR) ; accepté, le formulaire est **mis en service
aussitôt pour la commune de l'agent** (formulaire communal), puis synchronisé. Le directeur le voit dans « Formulaires de terrain », marqué
« importé depuis l'application », et peut le retirer.

Les lignes rouges tiennent : aucune personne nommée (la neutralisation de F1 est inchangée), `siipi_personnel` jamais servie, l'auteur de
l'import porté seulement comme le déposant d'une session — jamais affiché, jamais agrégé.

**Ce qui l'applique** : migrations `120_import_formulaire_application.sql` et `121_import_formulaire_retrait.sql` (origine `import_application`, `terrain_imports_formulaires`,
`app.terrain_importer_formulaire`), `POST /terrain/formulaires/import` (`jalon_f/API_TERRAIN.md` § 4bis), lecteur `.xls`
(`backend/src/services/xls.ts`, `jalon_f/DEFINITION_FORMULAIRE.md` § 0), écran *Formulaires de terrain* du portail, application mobile
(`mobile/README.md` § 3 quater), campagne `import-terrain`.

**Trois règles que la décision ne dit pas, posées pour qu'elle ne heurte ni le directeur ni la FNCT — à confirmer :**

1. L'agent ne remplace jamais un formulaire conçu dans SIIPI par la commune (portail, éditeur, copie), ni un formulaire national en service
   dans sa commune : même code, refus en mots (`409`), il change `form_id`. Un formulaire né de l'application et en service reçoit, lui,
   une nouvelle version publiée, qui remplace la précédente et lui donne son titre.
2. Sans réseau, l'import n'est pas mis en file sur le téléphone : l'agent le recommence avec du réseau.
3. **Le retrait du directeur tient** (relecture du 30/11/2026, migration `121_import_formulaire_retrait.sql`) : un formulaire né de
   l'application que la commune a retiré n'est remis en service par aucun import, même du même fichier (`409`, en mots). Sans cette règle,
   le premier agent qui réimportait le fichier, ou le rejouait, annulait le retrait pour tous les téléphones de la commune.
