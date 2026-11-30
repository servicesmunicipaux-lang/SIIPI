# Jalon F, F7 — Compte rendu de l'essai terrain

> **Gabarit.** À copier sous le nom `COMPTE_RENDU_ESSAI_F7_<commune>_<AAAA-MM-JJ>.md` et à remplir à la fin de l'essai.
> Chaque chiffre vient d'une requête de [`requetes_mesures_f7.sql`](requetes_mesures_f7.sql) ou du carnet d'essai, et le
> dit. Une mesure qui n'a pas pu être prise s'écrit « non mesurée », avec la raison — jamais 0, jamais un tiret
> (règle d'or 1.1). **Aucune donnée personnelle** : agents `A1`, `A2`…, téléphones `T1`, `T2`… avec leur modèle.

## 1. Cadre

| | |
|---|---|
| Commune | |
| Décision qui l'a choisie (date, qui) | |
| Dates de l'essai (jour de Tunis) | du … au … |
| Instance SIIPI (production, formation) et version | |
| Version de l'APK SIIPI Terrain | |
| Formulaire | « Collecte des données primaires », version n° … publiée le … (empreinte du fichier : celle du `README.md` du formulaire de référence, ou l'écart constaté) |
| Réglage du trajet | 5 s (formulaire) · autre : … |
| Observateur(s) | Fonction seulement |
| Préalables du plan (§ 1) levés | P1 … P10 : levé le … / non levé (conséquence) |
| Réponse INPDP (point ouvert 3) | Date et référence, ou « sans réponse : l'essai ne vaut pas critère de sortie » |

## 2. Téléphones et agents

| Téléphone | Modèle | Version d'Android | Réglage d'économie de batterie changé | Agent(s) |
|---|---|---|---|---|
| T1 | | | | A1 |

## 3. Relevés réalisés (F7.3)

| Jour | Engin (identifiant au parc) | Circuit | Mixte | Zone sans réseau | Écran éteint | Durée | Collectes |
|---|---|---|---|---|---|---|---|
| | | | oui / non | oui / non | oui / non | | |

Situations du plan § 3.2 couvertes : tournée de deux heures ☐ · circuit mixte ☐ · zone sans réseau ☐ · application
balayée ☐ · note ☐ son ☐ photo ☐ vidéo ☐ · redémarrage en brouillon ☐ · trace témoin OsmAnd ☐

## 4. Mesures (F7.4)

### 4.1 Temps de saisie par point

| Source | Points | Médiane | 9ᵉ décile |
|---|---|---|---|
| Chronomètre (carnet) | | s | s |
| Q5, intervalle entre points posés (majorant) | | s | s |

### 4.2 Autonomie

| Collecte | Téléphone | Durée | Batterie consommée | % par heure | Remarque (non mesurée, mise en charge vue) | OsmAnd en même temps |
|---|---|---|---|---|---|---|
| | | h | % | | | % |

### 4.3 Collectes perdues ou en double

| | Nombre | Détail (Q1, Q2, Q3, carnet) |
|---|---|---|
| Collectes terminées sur les téléphones (carnet) | | |
| Collectes reçues dans SIIPI (Q1) | | |
| **Collectes perdues** (carnet sans ligne Q1) | | |
| Médias jamais arrivés (Q3) | | |
| **Collectes en double** (Q2a) | | |
| Points de trace en double (Q2b) | | |
| Points posés en double (Q2c) | | |
| Trous de trace de plus de 30 s hors pause (Q6) | | heures, et ce qui se passait (application balayée, tunnel…) |

### 4.4 Écart avec les tracés connus (Q7)

| Circuit | Origine du tracé connu (date, relevé ou dessiné) | Longueur relevée | Longueur connue | Hausdorff | Relevé à < 25 m | Connu couvert à < 25 m | Points écartés (> 15 m) |
|---|---|---|---|---|---|---|---|
| | | m | m | m | % | % | |

Comparaison à la trace OsmAnd (tournée de deux heures) : longueur, forme, trous.

### 4.5 Intégration par l'administrateur (F6)

| Collecte | Validée / rejetée | Intégrée en circuit | Questions posées, gestes faits à sa place | Durée |
|---|---|---|---|---|
| | | | | |

## 5. Critère de sortie

| Terme | Tenu | Preuve |
|---|---|---|
| Aucune collecte perdue | oui / non | § 4.3 |
| Aucune donnée saisie deux fois | oui / non | § 4.3 |
| L'administrateur intègre les circuits relevés sans aide | oui / non | § 4.5 |
| L'essai s'est fait après la réponse INPDP (cadrage § 1.4) | oui / non | § 1 |

F7 est **clos** seulement si les quatre lignes sont « oui ».

## 6. Essais sur téléphone (plan § 8)

| N° | Fait | Téléphone | Résultat | JC |
|---|---|---|---|---|
| 1 … 16 | oui / non | | | |

## 7. Défauts consignés (F7.5)

| JC | Gravité | Résumé | À corriger avant diffusion à d'autres communes |
|---|---|---|---|
| JC-0.. | | | oui / non |

**Liste des corrections à faire avant diffusion à d'autres communes** (livrable de `SPEC_F` § F7) : les JC « oui »
ci-dessus, dans l'ordre où elles se corrigent.

## 8. Ce que l'essai apprend aux points ouverts

Constats seulement, pour la décision ; l'essai ne tranche rien.

| Point ouvert (`DECISIONS_2026-11-12.md` § 3, cadrage § 7) | Ce qui a été observé |
|---|---|
| 1 — la trace et la personne | |
| 2 — les noms d'agents (l'équipe a-t-elle manqué sur le téléphone ?) | |
| 4 — l'heure | |
| 5 — le cinquième rôle (création des comptes, courriel) | |
| 9 — les téléphones | |
| Formulaire de la FNCT, version 1 (l'engin décrit, tranché le 30/11/2026) : branche « Collecte depuis le terrain », combien de collectes la commune a-t-elle rattachées à un engin proposé par SIIPI, combien à un autre, combien sans aucun candidat (chiffres mal saisis, engin absent du registre) ? | |
| Formulaire de la FNCT : liste `engins.csv` (types `benne` / `tracteur`), contrainte de l'état du conteneur | |
| Fond de carte hors ligne (F4.6) dans la zone sans réseau | |
| Demandes des agents ou de la commune pour l'éditeur (F8.3) | |

## 9. Suite

État à reporter dans le tableau « État des sous-jalons » de `SPEC_F` et à la ligne F de `FEUILLE_DE_ROUTE.md`.
