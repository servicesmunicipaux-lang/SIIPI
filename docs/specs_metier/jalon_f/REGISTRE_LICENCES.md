# Jalon F — Registre des licences (livrable F0.7)

État : **proposition**, à valider par Karim Larguech. Aucune décision n'est écrite ici.
Abréviations : `ANA` = `docs/specs_metier/sources/terrain/ANALYSE_EXISTANT.md` ; `SPEC_F` = `docs/specs_metier/SPEC_F_releve_terrain.md` ; `v1` = `SPEC_F_releve_terrain_v1_2026-11-02.md` ; `FDR` = `FEUILLE_DE_ROUTE.md`.

## 1. La méthode : trois niveaux

`FDR:997-1001` fixe ce qu'on a le droit de tirer d'une application existante.

| Niveau | Permis | Exclu |
|---|---|---|
| 1. Boîte noire | « Tout : c'est de l'observation d'usage et de formats » (`FDR:999`) | — |
| 2. Code ouvert | « Lire, comprendre, **réimplémenter l'idée** ; tenir un registre des licences » (`FDR:1000`) | « Copier du code ou des ressources dans SIIPI sans décision écrite : une licence « copyleft » imposerait ses conditions à tout SIIPI » (`FDR:1000`) |
| 3. Code fermé | Ce qui s'observe au niveau 1 ; documentation et API publiées (`FDR:1001`) | Décompiler un paquet pour en reprendre le code, le contenu ou les ressources (`FDR:1001`) |

Le livrable d'une étude est une fiche d'analyse, « jamais un plan de copie » (`FDR:1003-1005`).

## 2. OsmAnd : étudié, pas copié

Le code d'OsmAnd est sous GPL-3.0 seule (`ANA:138`). Il est lu au niveau 2, pour son comportement : enregistrement de trajet, tenue en arrière-plan, suivi en direct pris comme contre-exemple (`ANA:121`). Aucune ligne de code, aucune illustration, aucune icône, aucune mise en page, aucune voix d'OsmAnd n'entre dans SIIPI (`ANA:138-140`).
## 3. Ce que le registre tenait déjà (`ANA:134-143`), repris sans changement

| Composant | Licence | Permis | Exclu | Vérifié |
|---|---|---|---|---|
| OpenTracks (code) | Apache 2.0 | Code réutilisable, avec licence, NOTICE et mention des modifications | Toute reprise sans décision écrite | Oui, dans LICENSE (`ANA:136`) |
| Google My Tracks | Apache 2.0 | Passer par OpenTracks | — | Source secondaire, archive introuvable (`ANA:137`) |
| OsmAnd (code) | GPL-3.0 seule | Idées seulement | Tout code ; code d'interface en magasin sans autorisation écrite | Oui (`ANA:138`) |
| OsmAnd (illustrations, mises en page, icônes) | CC BY-NC-ND 4.0, une partie propriétaire | Rien | Toute reprise | Oui (`ANA:139`) |
| OsmAnd (voix) | Propriétaire | Rien | Toute reprise | Oui (`ANA:140`) |
| Données OpenStreetMap | ODbL | Usage avec attribution « © contributeurs OpenStreetMap » | Diffuser une base dérivée hors ODbL | Oui (`ANA:141`) |
| GPS Waypoints, Geo Tracker, My Track (Daniel Qin) | Propriétaires | Niveau 1 | Décompilation, ressources | Oui (`ANA:142`) |
| GPX 1.1, KML 2.2/2.3 | Normes ouvertes | Lire et écrire | — | Oui (`ANA:143`) |

## 4. Ce que la nouvelle application emploiera

« Connue » : licence tenue pour sûre, non relue à la source pendant F0. La relecture se fait à l'adresse donnée avant l'ajout de la dépendance.

| Composant | Ce que c'est | Licence | Permis | Exclu | Obligation pour SIIPI | Vérifié |
|---|---|---|---|---|---|---|
| Flutter | Cadre de l'application (`SPEC_F:15`) | BSD à 3 clauses | Usage, modification, diffusion | Employer le nom des auteurs pour promouvoir | Garder la notice ; écran des licences dans l'application. Le moteur embarque des composants tiers sous d'autres licences : leurs notices, reprises par cet écran, sont à relire à la source | Connue pour le cadre ; github.com/flutter/flutter/blob/master/LICENSE |
| Dart (SDK) | Langage de Flutter | BSD à 3 clauses | Idem | Idem | Idem | Connue ; github.com/dart-lang/sdk/blob/main/LICENSE |
| Paquets Dart (base locale, carte, localisation, appareil photo) | Non choisis | Une par paquet | — | — | Chacun entre ici avant d'être ajouté | À vérifier à la source : pub.dev, page de chaque paquet |
| SDK Android et outils de construction (Gradle, outils de ligne de commande) | Ce qui construit le paquet Android | Non relues | — | — | Dire en F3 ce qui est employé et sous quelles conditions | À vérifier à la source |
| Chiffrement de la base locale (`F0_CADRAGE.md` § 6) | Non choisi ; SQLite du domaine public ne chiffre pas | Celle du composant retenu | — | — | Entre ici avant d'être ajouté | À vérifier à la source |
| SQLite | Base locale (`SPEC_F:69`, `:311`) | Domaine public | Tout | — | Aucune ; le paquet Dart qui l'enveloppe a sa propre licence | Connue ; sqlite.org/copyright.html |
| XLSForm (format) | Tableur qui décrit un formulaire (`SPEC_F:16`) | Spécification publiée | Lire et écrire le format | Reprendre le texte de la spécification sans en lire la licence | Citer la source du sous-ensemble retenu | À vérifier à la source : xlsform.org |
| XForm ODK (format) | Format XML produit depuis un XLSForm | Spécification publiée | Idem | Idem | Idem | À vérifier à la source : getodk.github.io/xforms-spec |
| pyxform | Convertisseur XLSForm → XForm, si F1.3 s'en sert (`SPEC_F:223`) | BSD à 2 clauses | Usage côté serveur | — | Garder la notice | À vérifier à la source : github.com/XLSForm/pyxform/blob/master/LICENSE |
| KoboToolbox (service) | Éditeur où naît le XLSForm (`SPEC_F:16`) | Conditions d'usage du serveur | Concevoir un formulaire, l'exporter | Y déposer une donnée collectée (`SPEC_F:61`) | Lire les conditions du serveur employé | À vérifier à la source : kobotoolbox.org/legal |
| KoboToolbox (code : kpi, formbuilder) | Code du service | AGPL-3.0 | Niveau 2 : idées seulement | Tout code dans l'éditeur de F1b et F8 | L'éditeur SIIPI s'écrit sans ce code | Connue, à relire : github.com/kobotoolbox/kpi/blob/main/LICENSE |
| ODK Collect, Enketo | Applications de saisie de référence | Apache 2.0 | Niveau 2 ; code seulement par décision écrite | Reprise sans décision | — | À vérifier à la source : github.com/getodk/collect, github.com/enketo |
| Tuiles des serveurs d'OpenStreetMap | Fond de carte en ligne | Politique d'usage des tuiles | Affichage au fil de la consultation, avec attribution | Préchargement en masse (`v1:316-317`, `v1:423`) | Voir § 5 | À vérifier à la source : operations.osmfoundation.org/policies/tiles |
| Service de localisation Android | Position du téléphone | Selon le paquet ; les services Google Play sont propriétaires | — | — | Dire en F4 lequel est employé | À vérifier à la source |

## 5. Point à régler : F4.6 contre la politique des tuiles

F4.6 écrit : « Le fond OpenStreetMap de la commune est téléchargé à l'avance » (`SPEC_F:341`). La spécification archivée constatait que la politique d'OpenStreetMap interdit le préchargement en masse et qu'il faut « des tuiles servies par la FNCT », donc une réponse de la DSI (`v1:316-317`, `v1:386`, `v1:423`). Cette condition n'est pas reprise dans `SPEC_F`.

| Option | Conséquence |
|---|---|
| A. Télécharger depuis les serveurs d'OSM | Contraire à la politique d'usage, sous réserve de sa relecture à la source. Proposition : l'écarter. |
| B. Tuiles produites depuis les données ODbL et servies par la FNCT | Conforme ; demande un hébergement à la DSI ; attribution et ODbL à respecter |
| C. Cache borné des tuiles déjà vues | Conforme sous réserve de relecture de la politique ; aucune garantie hors ligne |

**Proposition.** F4.6 ne s'ouvre qu'avec la réponse de la DSI sur l'option B ; d'ici là, option C. Les données restent celles d'OpenStreetMap ; seul le serveur change.

## 6. Règle de tenue

**Proposition.**

1. Toute dépendance nouvelle de l'application ou de l'éditeur entre dans ce registre **avant** d'être ajoutée : nom, version, licence lue à la source, adresse, date de lecture.
2. Une licence copyleft (GPL, AGPL) n'entre dans le code que par **décision écrite**, datée, dans un fichier `DECISIONS_*.md`. Sans elle : idées seulement.
3. Une ligne « à vérifier à la source » bloque l'ajout de la dépendance, pas son étude.
4. L'application affiche les notices des licences qu'elle embarque.
5. `ANA` § 4 reste la source pour les applications étudiées ; ce registre le reprend et ne le contredit pas. `ANA:123` et `ANA:130` renvoient à des décisions 1 et 2 « ouvertes » : à dater, la forme native étant dite prise (`SPEC_F:15`).
6. Ce que SIIPI retient d'un code lu au niveau 2 s'écrit en français, dans la spécification, puis se réécrit sans le code source sous les yeux. Cette règle n'est ni dans `FDR:997-1005` ni dans `ANA`.
