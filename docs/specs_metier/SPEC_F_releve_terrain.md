# SIIPI — Jalon F : application de collecte de terrain, feuille de route

Version du 12 novembre 2026 · Karim Larguech (FNCT)

> Copie de référence pour le développement dans Claude Code. Toute décision nouvelle est reportée ici.

## Objet et décisions prises

Le jalon F livre une application mobile de collecte de terrain reliée à SIIPI, découpée en dix sous-jalons, de F0 (cadrage) à F8 (éditeur complet de formulaires). Ce document en fixe l'architecture, les sous-jalons, leurs livrables et leurs critères de sortie. Il sert de base à `docs/specs_metier/SPEC_F_releve_terrain.md`.

La feuille de route SIIPI demandait quatre décisions avant toute spécification. Avec celles prises depuis, cinq sont arrêtées et deux restent à prendre en F0.

| Décision                   | État                    | Contenu                                                                                                                                                                                                                                                                           |
|----------------------------|-------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Forme de l'application     | Prise                   | Application mobile native. Une trace GPS écran éteint n'est pas fiable dans un navigateur, ce qui écarte la PWA. Flutter, prévu au cahier des charges, est le choix par défaut. Android seulement.                                                                                |
| Formulaire                 | Prise                   | Le formulaire est un XLSForm conçu dans Kobo ou dans l'éditeur de SIIPI, stocké dans SIIPI, puis téléchargé par l'application. Les données vont dans SIIPI, jamais sur le serveur Kobo.                                                                                           |
| Hors-ligne                 | Prise dans son principe | Collecte complète sans connexion, envoi différé. Les règles détaillées sont fixées en F0 et construites en F3.                                                                                                                                                                    |
| Rôle « agent de terrain »  | À prendre en F0         | Le cahier des charges avait supprimé ce rôle. L'application en a besoin : un compte, rattaché à une commune, limité à la collecte.                                                                                                                                                |
| Premier périmètre          | À confirmer en F0       | Proposition : le relevé d'un circuit de collecte (engin, équipe, trajet découpé par type, points).                                                                                                                                                                                |
| Développement              | Prise                   | Le développement est assuré par Claude. Karim Larguech passe les commandes, en concertation avec Nacer.                                                                                                                                                                           |
| Conception des formulaires | Prise                   | Le super administrateur conçoit des formulaires pour toutes les communes ; chaque commune conçoit ses propres formulaires. Un formulaire conçu par une commune peut être amélioré par le super administrateur et partagé comme formulaire type, accessible à toutes les communes. |

SIIPI aura sa propre application web de conception de formulaires, comme Kobo, ODK ou Survey123, en deux temps. Un éditeur simple arrive tôt, en F1b, pour les formulaires courants ; l'éditeur complet vient en F8, après l'essai terrain. Les deux produisent le même format que le XLSForm téléversé, et Kobo reste utilisable en parallèle.

Les besoins exprimés qui dépassent ce que fait Kobo sont au cœur du jalon :

- la carte affichée pendant la collecte ;

- le trajet enregistré automatiquement à intervalle choisi, découpable en tronçons, avec des données par tronçon ;

- la vitesse et la précision enregistrées à chaque point, comme dans OsmAnd ;

- les notes, sons, vidéos et images pris à tout moment, sans être liés à une question ;

- les listes préremplies depuis SIIPI, avec saisie manuelle possible sur le terrain.

## Architecture

L'application ne parle qu'à l'API de SIIPI, et une collecte n'entre dans les tables métier qu'après validation par la commune.

```mermaid
flowchart LR
  K["Kobo<br/>Édition du XLSForm"] --> API
  subgraph S["Serveur SIIPI"]
    API["API terrain<br/>Formulaires, listes, envois"] --> ZD["Zone de dépôt<br/>Données brutes reçues"]
    ZD -- après validation --> TM["Tables métier<br/>Circuits et points validés"]
  end
  subgraph M["Application mobile"]
    ST["Saisie et trace<br/>Formulaire, GPS"] --> BL["Base locale<br/>Tout, hors ligne"] --> FE["File d'envoi<br/>Dès le réseau"]
  end
  API -- téléchargement --> ST
  FE -- envoi --> API
```

architecture de la collecte · Kobo, serveur SIIPI, application mobile

Le formulaire descend de Kobo vers SIIPI puis vers le téléphone ; les relevés remontent du téléphone vers la zone de dépôt, puis vers les tables métier.

### Liaison avec SIIPI

L'application utilise l'API existante de SIIPI : REST, jeton JWT, cloisonnement par commune. Un groupe de routes « terrain » s'y ajoute. L'application n'accède jamais à la base de données, et Kobo ne reçoit aucune donnée collectée.

### Une seule base, trois lieux de stockage

Les collectes sont enregistrées dans la base PostgreSQL/PostGIS de SIIPI, dans des tables séparées, et non dans une base intermédiaire. Une seconde base obligerait à synchroniser deux bases et à dupliquer les droits d'accès, sans rien protéger de plus.

| Lieu                              | Ce qu'il contient                                                                                                         | Qui y écrit                                |
|-----------------------------------|---------------------------------------------------------------------------------------------------------------------------|--------------------------------------------|
| Base locale du téléphone (SQLite) | Formulaires et listes téléchargés ; collectes en cours et en attente d'envoi                                              | L'application                              |
| Zone de dépôt, dans la base SIIPI | Les collectes telles qu'elles arrivent : réponses, points GPS avec vitesse et précision, tronçons, points relevés, médias | L'API terrain                              |
| Tables métier, dans la base SIIPI | Circuits, itinéraires, arrêts, registre des engins et du personnel                                                        | Le service d'intégration, après validation |

La zone de dépôt garde la donnée brute intacte. Un relevé raté ou incomplet ne peut donc pas abîmer un circuit existant, et une intégration peut être refaite.

### Synchronisation

La synchronisation a deux sens, de nature différente.

- **Descendante, de SIIPI vers le téléphone.** Formulaires et listes sont en lecture seule sur le téléphone. Chacun porte un numéro de version ; l'application ne retélécharge que ce qui a changé.

- **Montante, du téléphone vers SIIPI.** Chaque collecte reçoit sur le téléphone un identifiant unique et attend dans une file d'envoi. Si l'envoi est coupé puis rejoué, SIIPI reconnaît l'identifiant et ne crée pas de doublon.

- **Médias.** Ils partent après les données, par morceaux, avec reprise après coupure.

- **Conflits.** Il n'y en a presque pas : le terrain ajoute des relevés et ne modifie pas les données de SIIPI. Un engin ou un agent absent des listes arrive comme élément « proposé ».

- **Repères.** Chaque collecte garde la version du formulaire utilisée, et toutes les heures sont enregistrées en UTC.

## Le formulaire XLSForm

Le formulaire est un XLSForm standard : l'application en lit un sous-ensemble arrêté en F0, et trois besoins sont traités en dehors de XLSForm.

### Sous-ensemble proposé

- **Types de questions :** text, `integer`, `datetime`, note, `calculate`, `select_one`, `select_multiple`, `select_one_from_file`, image, audio, `geopoint`, `geotrace`.

- **Structure :** groupes, groupes imbriqués, groupes répétés.

- **Colonnes :** required, relevant, constraint et son message, `calculation`, `choice_filter`, default, parameters, traductions français et arabe.

- **Fonctions :** selected, if, concat, `coalesce`, sum, regex, position, once, now, `pulldata`, `jr:choice-name`.

### Ce que XLSForm ne couvre pas

1.  **Le trajet découpé.** `geotrace` donne une seule ligne. Le besoin est un trajet continu, coupé en tronçons, chacun avec son type de collecte, et la vitesse à chaque point.

2.  **Les objets libres.** Dans XLSForm, une photo ou un son est toujours la réponse à une question.

3.  **Les listes vivantes.** `select_one_from_file` lit un fichier CSV joint au formulaire, figé au moment du téléversement.

Ces trois besoins sont traités par l'application et par des conventions de nommage, fixées en F0. Le formulaire reste un XLSForm valide, que Kobo ouvre et modifie sans erreur.

## Vue d'ensemble des sous-jalons

Dix sous-jalons se suivent en deux couloirs : le serveur et le portail SIIPI d'un côté, l'application mobile de l'autre. F1 et F2 avancent en parallèle, puis l'application se construit de F3 à F5.

```mermaid
flowchart LR
  F0["F0 Cadrage"] --> F1["F1 XLSForm"]
  F0 --> F2["F2 API, dépôt"]
  F1 --> F1b["F1b Éditeur simple"] --> F8["F8 Éditeur complet"]
  F1 --> F3["F3 Socle mobile"]
  F2 --> F3 --> F4["F4 Trace GPS"] --> F5["F5 Objets libres"] --> F7["F7 Essai terrain"]
  F4 --> F6["F6 Validation"] --> F7 --> F8
```

enchaînement des sous-jalons · F0 à F8, deux couloirs

Une flèche signifie « doit être terminé avant ». F4 est mis en avant parce que l'enregistrement de la trace écran éteint est la partie la plus incertaine, et que la validation (F6) comme l'essai terrain (F7) en dépendent.

| Sous-jalon                        | Ce qu'il livre                                                                                   | Dépend de                  |
|-----------------------------------|--------------------------------------------------------------------------------------------------|----------------------------|
| F0 — Cadrage                      | La spécification écrite, le rôle d'agent de terrain, les conventions du formulaire               | Rien                       |
| F1 — Formulaires dans SIIPI       | Téléversement, contrôle, versions et affectation des XLSForm ; bibliothèque de formulaires types | F0                         |
| F1b — Éditeur simple              | Une application web dans SIIPI pour concevoir les formulaires courants                           | F1                         |
| F2 — API terrain et zone de dépôt | Les routes de l'application et les tables où arrivent les collectes                              | F0                         |
| F3 — Socle mobile                 | Connexion, formulaire hors ligne, base locale, file d'envoi                                      | F1, F2                     |
| F4 — Trace et carte               | Trajet automatique, carte en direct, découpage en tronçons, vitesse et précision                 | F3                         |
| F5 — Objets libres                | Notes, sons, vidéos et images pris à tout moment                                                 | F3, de préférence après F4 |
| F6 — Validation dans SIIPI        | Écran de contrôle, rattachement des objets libres, intégration dans les circuits, exports        | F2, F4                     |
| F7 — Essai terrain                | Une commune, de vrais agents, de vrais circuits                                                  | F3 à F6                    |
| F8 — Éditeur complet              | La logique avancée dans l'éditeur, pour ne plus dépendre de Kobo                                 | F1b, après F7              |

Aucune durée n'est indiquée : elle sera estimée en F0, le développement étant assuré par Claude sous le pilotage de Karim Larguech.

## Méthode de travail

Le jalon F se déroule dans Claude Code, sur le dépôt GitHub de SIIPI, un sous-jalon à la fois, et aucun code n'est écrit avant validation des étapes. Ce document est versé au dépôt sous `docs/specs_metier/SPEC_F_releve_terrain.md` ; cette copie fait foi pendant le développement.

1.  **Présentation.** Au début de chaque sous-jalon, Claude présente les étapes à réaliser : ce qui sera créé ou modifié, dans quel ordre, et comment ce sera vérifié.

2.  **Validation.** Karim Larguech valide, corrige ou refuse, en concertation avec Nacer.

3.  **Codage.** Claude code sur une branche propre au sous-jalon, avec sa campagne de tests.

4.  **Vérification.** Les tests du sous-jalon et les campagnes existantes passent, et le critère de sortie est contrôlé. Pour F3 à F5, la version est aussi essayée sur téléphone.

5.  **Fusion.** La branche est fusionnée sur GitHub.

6.  **Mise à jour.** L'état du sous-jalon est reporté dans ce document et dans la feuille de route SIIPI, puis Claude présente le sous-jalon suivant.

## État des sous-jalons

Tenu à jour par Claude Code à la fin de chaque sous-jalon (étape 6 de la méthode de travail).

| Sous-jalon | État | Branche | Date de fusion |
|---|---|---|---|
| F0 — Cadrage | Rédigé, à valider par la FNCT (`jalon_f/F0_CADRAGE.md`) | `jalon-f/f0` | |
| F1 — Formulaires dans SIIPI | Développé (v0.15.100), non fusionné — intégré après le jalon G sur `jalon-f/integration`, à fusionner sur GitHub. Deux points restent ouverts, construits dans la variante du cadrage F0 et à trancher par Nacer et Karim Larguech : qui affecte un formulaire conçu par une commune (F1.1 contre F1.5 ; construit : il reste dans sa commune, la base refuse son affectation) ; les réglages de la trace en deux `calculate` réservés plutôt que dans `parameters` (cadrage § 4.3) | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F1b — Éditeur simple | Développé (v0.15.102), non fusionné — intégré après le jalon G sur `jalon-f/integration`, à fusionner sur GitHub. Critère tenu par la campagne `editeur-formulaires` jusqu'au retéléversement du fichier exporté par la route de F1 ; la réouverture dans Kobo reste à faire par une personne. La liste `siipi_personnel` n'est pas proposée par l'éditeur (point ouvert 2) ; les réglages du trajet restent deux `calculate` réservés (cadrage § 4.3, à valider) | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F2 — API terrain et zone de dépôt | Développé (v0.15.101), non fusionné — intégré après le jalon G sur `jalon-f/integration`, à fusionner sur GitHub. Contrat : `jalon_f/API_TERRAIN.md` (repris du contrat supposé par l'application, sans écart de route). Rôle `agent_terrain` construit dans la variante du cadrage (point ouvert 5, à trancher) ; points ouverts 1 à 4 tenus dans leurs variantes | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F3 — Socle mobile | Développé, non essayé sur téléphone ; APK à construire après installation du SDK Android (`mobile/`, critère éprouvé contre un faux serveur ; le 26/11/2026, contre l'API réelle par `test/integration/api_reelle_test.dart`) | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F4 — Trace et carte | Développé, non essayé sur téléphone ; APK à construire après installation du SDK Android ; tournée réelle suspendue à la réponse INPDP (point ouvert 3) | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F5 — Objets libres | Développé, non essayé sur téléphone ; APK à construire après installation du SDK Android. L'envoi d'une photo libre et d'une note à l'API réelle est éprouvé par `mobile/test/integration/api_reelle_test.dart` (lancé avec `SIIPI_API`, sauté sans) ; leur rattachement dans SIIPI par la campagne `validation-releves` | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F6 — Validation dans SIIPI | Développé (v0.15.103), non fusionné — intégré après le jalon G sur `jalon-f/integration`, à fusionner sur GitHub. Critère tenu par la campagne `validation-releves` (une collecte mixte envoyée par l'API terrain devient un circuit, ses tronçons par type et ses arrêts). L'auteur d'une collecte se lit dans sa fiche par le seul directeur, lecture journalisée (point ouvert 1, variante B) ; aucun agent proposé (point ouvert 2) ; la correspondance des types de point du formulaire de la FNCT reste à valider par un chef de dépôt (cadrage § 2.2) | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F7 — Essai terrain | Préparé (dossier `docs/recette/jalon_f`), essai à faire par une personne : F2 et F6 sont développés ; il manque un APK, une commune de recette et la réponse INPDP | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |
| F8 — Éditeur complet | Développé (v0.15.104), non fusionné — intégré après le jalon G sur `jalon-f/integration`, à fusionner sur GitHub. F8.1 et F8.2 faits, corrections de la relecture comprises (migration 116). Critère tenu en deux moitiés : côté SIIPI par la campagne `editeur-complet` (un formulaire avec contraintes, calculs et listes en cascade construit par les menus, publié, exporté, retéléversé : même définition ; le formulaire de référence importé dans l'éditeur et enregistré sans modification : définition identique) ; côté application par `mobile/test/moteur/moteur_logique_f8_test.dart`, **lancé le 26/11/2026 avec le SDK Flutter du poste (Dart 3.14.0, `flutter test --no-pub`) : 11 tests réussis**, et les 61 tests de `mobile/test/moteur` réussis — le moteur de l'application, pas un téléphone ; la campagne vérifie que la définition éprouvée est celle que SIIPI garde. « Nombre de répétitions » s'écrit `sum()` d'un compteur, `count()` restant à une décision écrite (cadrage § 3.6). F8.3 n'est pas fait : il dépend de l'essai F7 | `jalon-f/developpement`, intégrée par `jalon-f/integration` | |

Bilan au 19/11/2026, critère de sortie par sous-jalon et points ouverts : `jalon_f/BILAN_F1_F8.md`.

## F0 — Cadrage et spécification

F0 produit la spécification écrite du jalon ; aucun code n'est écrit avant sa validation. Il ne dépend de rien et conditionne tous les autres sous-jalons.

**Contenu**

- **F0.1 — Rôle « agent de terrain ».** Définir le compte : rattaché à une commune, limité au téléchargement des formulaires et des listes et à l'envoi de collectes. Dire qui le crée (l'administrateur de la commune) et ce qu'il ne voit pas.

- **F0.2 — Premier périmètre.** Confirmer le relevé de circuit comme premier formulaire, et en établir le formulaire de référence.

- **F0.3 — Sous-ensemble XLSForm.** Arrêter la liste des types, colonnes et fonctions supportés, et le message affiché pour chaque élément refusé.

- **F0.4 — Conventions de nommage.** Fixer les noms réservés qui relient le formulaire à SIIPI (voir le tableau ci-dessous).

- **F0.5 — Modèle de données.** Décrire les objets d'une collecte : session, réponses, trace, tronçons, points, objets libres, éléments proposés.

- **F0.6 — Règles du hors-ligne.** Fixer la durée de validité d'une connexion sans réseau, la taille maximale des médias, le comportement quand un formulaire change pendant une collecte.

- **F0.7 — Registre des licences.** Consigner que le code d'OsmAnd (GPL) est étudié pour son comportement et n'est pas copié, selon la méthode de la feuille de route.

**Conventions proposées, à valider en F0.4**

| Besoin                  | Convention dans le XLSForm                                                                                               | Effet dans l'application                                                                           |
|-------------------------|--------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------|
| Liste fournie par SIIPI | Liste de choix ou fichier dont le nom commence par `siipi_` (`siipi_engins`, `siipi_personnel`, `siipi_circuits`, `siipi_points`) | La liste est remplie par SIIPI pour la commune de l'agent et mise à jour à chaque synchronisation  |
| Formulaire du tronçon   | Groupe nommé `troncon`                                                                                                     | Ses questions sont posées à chaque découpage du trajet                                             |
| Formulaire du point     | Groupe répété nommé `point`                                                                                                | Ses questions sont posées à chaque point posé sur la carte ; la position est prise automatiquement |
| Réglages de la trace    | Question `geotrace` nommée `trajet`, colonne `parameters`                                                                      | L'intervalle d'enregistrement par défaut vient du formulaire ; l'agent peut le changer             |
| Saisie hors liste       | Choix `autre` dans une liste `siipi_`                                                                                       | La saisie manuelle crée un élément « proposé » dans SIIPI                                          |

**Livrables.** `SPEC_F_releve_terrain.md`, le formulaire de référence, la liste des conventions, le registre des licences.

**Critère de sortie.** La spécification est validée par la FNCT, et le formulaire de référence s'ouvre sans erreur dans Kobo.

## F1 — Les formulaires dans SIIPI

F1 permet de téléverser un XLSForm dans SIIPI, de le contrôler et de le mettre à disposition des communes. Il dépend de F0.

**Contenu**

- **F1.1 — Téléversement.** Un écran « Formulaires de terrain » dans le portail, ouvert au super administrateur, pour toutes les communes, et à l'administrateur de chaque commune, pour ses propres formulaires.

- **F1.2 — Contrôle.** SIIPI lit le fichier, vérifie sa structure et refuse ce qui sort du sous-ensemble, en citant la ligne et la raison.

- **F1.3 — Conversion.** Le XLSForm est converti en une définition JSON, seule forme que l'application lit. Le fichier d'origine est conservé pour être réouvert dans Kobo.

- **F1.4 — Versions.** Chaque téléversement crée une version numérotée. Les états sont : brouillon, publié, retiré. Une version publiée n'est plus modifiable.

- **F1.5 — Affectation.** Le super administrateur affecte un formulaire publié à toutes les communes ou à une liste de communes ; le formulaire conçu par une commune reste dans cette commune.

- **F1.6 — Aperçu.** Le portail affiche le formulaire tel que l'agent le verra, pour le vérifier avant publication.

<!-- -->

- **F1.7 — Formulaires types.** SIIPI garde une bibliothèque de formulaires types, enregistrés une fois et réutilisables par toutes les communes. Un formulaire type se publie tel quel, ou se copie pour être adapté ; la copie devient un formulaire à part, avec ses propres versions.

| Formulaire type                   | Objet                           | État                                  |
|-----------------------------------|---------------------------------|---------------------------------------|
| Collecte des données primaires    | Le formulaire actuel            | Premier formulaire type : le formulaire de la FNCT, adopté tel quel le 16/11/2026 (`jalon_f/formulaire_reference/`) ; du 26 au 30/11/2026, sa version 2, qui ajoutait l'engin de la liste (`engin_terrain`) à la branche « Collecte depuis le terrain » ; depuis le 30/11/2026 (décision de Karim Larguech, `DECISIONS_2026-11-12.md` § 4), de nouveau sa version 1 : cette branche n'affiche aucune liste d'engin, le type et les chiffres du matricule **décrivent** l'engin (`engin_decrit`, `DEFINITION_FORMULAIRE.md` § 5.1), le trajet part, et la commune rattache l'engin décrit dans « Relevés de terrain » (F6), jamais d'office (migration 118) |
| Collecte des circuits de commerce | Relevé des circuits de commerce | À établir                             |
| Formulaire citoyen                | À définir                       | Plus tard                             |

Les formulaires types sont accessibles à toutes les communes. Un formulaire conçu par une commune peut être repris par le super administrateur, amélioré, puis partagé comme formulaire type.

**Livrables.** Tables des formulaires et de leurs versions, service de contrôle et de conversion, écran du portail, campagne de tests.

**Critère de sortie.** Le formulaire de référence est téléversé, publié et affecté à une commune ; un formulaire contenant un type non supporté est refusé avec un message qui nomme la ligne fautive.

## F1b — Éditeur simple de formulaires dans SIIPI

F1b ajoute au portail une application web de conception de formulaires, pour créer les formulaires courants sans passer par Kobo. Il dépend de F1 et avance en parallèle de l'application mobile ; il ne bloque ni F3 ni l'essai terrain.

**Contenu**

- **F1b.1 — Éditeur visuel.** Ajouter, ordonner, dupliquer et supprimer des questions ; libellés en français et en arabe.

- **F1b.2 — Types courants.** Texte, nombre, date et heure, choix unique, choix multiple, photo, son, position, note.

- **F1b.3 — Blocs propres à SIIPI.** Trajet, tronçon, point, et listes `siipi_` (engins, personnel, circuits, points), posés comme des blocs prêts à l'emploi.

- **F1b.4 — Logique simple.** Question obligatoire, et condition d'affichage selon la réponse à une autre question, choisies par des menus.

- **F1b.5 — Structure.** Groupes et groupes répétés.

- **F1b.6 — Même format.** L'éditeur enregistre la même définition que le téléversement ; versions, publication, affectation et aperçu sont ceux de F1.

- **F1b.7 — Export XLSForm.** Un formulaire créé dans SIIPI s'exporte en XLSForm, pour être complété dans Kobo quand il faut une logique avancée.

<!-- -->

- **F1b.8 — Départ d'un formulaire type.** Un nouveau formulaire peut partir d'une copie d'un formulaire type, puis être modifié dans l'éditeur et enregistré à son tour comme formulaire type.

**Livrables.** Écran d'édition dans le portail, export XLSForm, campagne de tests.

**Critère de sortie.** Un formulaire de relevé de circuit, avec trajet, tronçon, points et listes d'engins et de personnel, est créé et publié entièrement dans SIIPI, puis exporté et rouvert dans Kobo sans erreur.

## F2 — API terrain et zone de dépôt

F2 ouvre le canal entre l'application et SIIPI, et crée l'endroit où les collectes arrivent. Il dépend de F0 et peut avancer en parallèle de F1.

**Contenu**

- **F2.1 — Connexion de l'agent.** Le rôle « agent de terrain » est créé, avec le cloisonnement par commune déjà en place dans SIIPI.

- **F2.2 — Routes descendantes.** Liste des formulaires publiés pour la commune, téléchargement d'une définition, téléchargement des listes `siipi_`, chacune avec son numéro de version.

- **F2.3 — Routes montantes.** Envoi d'une collecte, envoi d'un média par morceaux, consultation de l'état d'un envoi.

- **F2.4 — Envoi sans doublon.** Chaque collecte porte un identifiant créé sur le téléphone. Un envoi rejoué après une coupure est reconnu et ne crée rien en double.

- **F2.5 — Zone de dépôt.** Tables séparées des tables métier, dans la même base : sessions, réponses, points de trace, tronçons, points relevés, médias, éléments proposés.

- **F2.6 — Stockage des médias.** Les fichiers suivent les règles de stockage de fichiers déjà définies pour SIIPI.

- **F2.7 — Contrat d'API.** Les nouvelles routes entrent dans le contrat OpenAPI généré depuis le code.

**Livrables.** Migrations de la zone de dépôt, routes du groupe « terrain », campagne de tests rejouable.

**Critère de sortie.** Une collecte complète envoyée par un outil de test arrive dans la zone de dépôt ; renvoyée deux fois, elle n'existe qu'une fois ; un agent d'une autre commune ne peut ni la lire ni télécharger ses listes.

## F3 — Socle de l'application mobile

F3 livre une application Android qui se connecte, télécharge un formulaire, le fait remplir hors ligne et envoie la collecte. Il dépend de F1 et de F2 ; la trace et la carte n'y sont pas encore.

**Contenu**

- **F3.1 — Connexion.** L'agent se connecte une fois avec réseau ; l'application reste utilisable ensuite sans réseau pendant la durée fixée en F0.

- **F3.2 — Téléchargement.** Liste des formulaires de la commune, téléchargement des définitions et des listes `siipi_`, mise à jour de ce qui a changé seulement.

- **F3.3 — Moteur de formulaire.** Affichage des questions du sous-ensemble, conditions d'affichage, contraintes, calculs, filtres de choix, groupes répétés.

- **F3.4 — Base locale.** Toute saisie est enregistrée sur le téléphone au fur et à mesure (SQLite). Une collecte interrompue se reprend là où elle s'est arrêtée.

- **F3.5 — États d'une collecte.** Brouillon, terminée, en cours d'envoi, envoyée, reçue par SIIPI. L'agent voit l'état de chacune.

- **F3.6 — File d'envoi.** Les collectes terminées partent dès qu'une connexion revient, sans action de l'agent. Les données partent avant les médias.
  *Changé le 26/11/2026 (application 0.6.0, validé par écrit par Karim Larguech) : « Terminer » garde la collecte sur le téléphone, « prête, non envoyée » ; elle n'entre dans la file que quand l'agent choisit « Envoyer » (ou « Envoyer tout »), et se modifie tant qu'elle n'est pas partie.*

- **F3.7 — Envoi des médias.** Par morceaux, avec reprise après coupure, et une option « Wi-Fi seulement ».

- **F3.8 — Bilinguisme.** Interface en français et en arabe, avec écriture de droite à gauche.

**Livrables.** Application Android installable, base locale, moteur de formulaire avec ses tests, file d'envoi.

**Critère de sortie.** Téléphone en mode avion : l'agent remplit le formulaire de référence (hors trajet), avec une photo. Réseau rétabli : la collecte et la photo arrivent dans la zone de dépôt sans aucune action.

## F4 — Trace et carte

F4 est le cœur du jalon : le trajet enregistré automatiquement, affiché sur la carte, découpé en tronçons. Il dépend de F3 et c'est le sous-jalon le plus risqué.

**Contenu**

- **F4.1 — Enregistrement en arrière-plan.** La trace continue écran éteint et application en arrière-plan, par un service Android déclaré, avec une notification permanente.

- **F4.2 — Intervalle au choix.** L'agent choisit l'intervalle, en secondes ou en mètres ; la valeur par défaut vient du formulaire.

- **F4.3 — Mesures par point.** Chaque point garde latitude, longitude, altitude, précision estimée, vitesse, cap et heure en UTC.

- **F4.4 — Filtrage.** Les points dont la précision est mauvaise sont marqués et écartés du tracé affiché, mais conservés dans les données brutes.

- **F4.5 — Carte en direct.** Le tracé, les points relevés et la position courante s'affichent au fur et à mesure. Les données existantes de SIIPI (points de collecte, circuits) peuvent être affichées en fond.

- **F4.6 — Fond de carte hors ligne.** Le fond OpenStreetMap de la commune est téléchargé à l'avance.

- **F4.7 — Découpage.** Un bouton « couper ici » ferme le tronçon en cours, pose les questions du groupe `troncon` et ouvre le tronçon suivant. Le découpage se corrige après coup sur la carte.

- **F4.8 — Points relevés.** Un appui pose un point à la position courante et ouvre le groupe `point`. Chaque point est rattaché à son tronçon.

- **F4.9 — Pause et reprise.** L'agent peut suspendre la trace ; un arrêt involontaire de l'application ne perd pas la trace déjà enregistrée.

- **F4.10 — Consommation.** La batterie consommée sur une tournée entière est mesurée et consignée.

**Livrables.** Module de trace, carte, découpage, export local GPX pour contrôle.

**Critère de sortie.** Sur une tournée réelle d'au moins deux heures, écran éteint, la trace est continue ; elle est découpée en trois tronçons au moins ; comparée à une trace OsmAnd prise en même temps, elle ne s'en écarte pas plus que la précision annoncée par les deux appareils.

## F5 — Médias et notes libres

F5 permet de prendre une note, un son, une vidéo ou une image à tout moment, sans passer par une question. Il dépend de F3 et gagne à suivre F4, pour rattacher chaque média à la trace.

**Contenu**

- **F5.1 — Bouton permanent.** Un bouton visible sur tous les écrans de collecte ouvre : note écrite, enregistrement sonore, photo, vidéo.

- **F5.2 — Rattachement.** Chaque média porte sa position, son heure, la collecte et le tronçon en cours. Il n'est lié à aucune question au moment de la prise ; il peut être rattaché ensuite à un élément du circuit collecté (voir F6.6).

- **F5.3 — Limites.** Taille des photos, durée des vidéos et des sons sont plafonnées selon F0, pour tenir sur le téléphone et dans l'envoi.

- **F5.4 — Affichage.** Les médias apparaissent sur la carte à leur position, et dans la fiche de la collecte.

**Livrables.** Module de médias, extension de la file d'envoi, extension de la zone de dépôt.

**Critère de sortie.** Pendant une trace, l'agent prend une note, un son, une photo et une vidéo sans quitter la collecte ; les quatre arrivent dans SIIPI à la bonne position sur le tracé.

## F6 — Validation et intégration dans SIIPI

F6 donne à l'administrateur de la commune l'écran où il contrôle les collectes reçues et les fait entrer dans les données de SIIPI. Il dépend de F2 pour démarrer et de F4 pour traiter les trajets.

**Contenu**

- **F6.1 — Liste des collectes reçues.** Par agent, date, formulaire et état : reçue, validée, rejetée, intégrée.

- **F6.2 — Fiche d'une collecte.** Carte du trajet avec ses tronçons colorés par type, points relevés, objets libres, réponses, vitesse le long du tracé.

- **F6.3 — Correction.** L'administrateur peut déplacer un point, corriger un découpage, écarter un tronçon, sans modifier la donnée brute d'origine.

- **F6.4 — Intégration.** Une collecte validée crée ou met à jour un circuit, son itinéraire et ses arrêts, par le même service que l'import GPX et KML actuel.

- **F6.5 — Éléments proposés.** Un engin ou un agent saisi à la main sur le terrain est accepté (il entre au registre), rapproché d'un élément existant, ou rejeté.

- **F6.6 — Identification des objets libres.** Une note, un son, une photo ou une vidéo pris librement peut être rattaché après coup à un élément du circuit collecté : un tronçon, un point relevé ou un arrêt. SIIPI propose l'élément le plus proche d'après la position et l'heure ; l'administrateur confirme ou choisit.

- **F6.7 — Export.** Une collecte s'exporte en GPX, KML et GeoJSON, comme un circuit aujourd'hui.

- **F6.8 — Traçabilité.** Validation, rejet et intégration sont inscrits au journal d'audit.

**Livrables.** Écran « Relevés de terrain » du portail, service d'intégration, campagne de tests.

**Critère de sortie.** Une collecte de circuit mixte, prise sur le terrain, devient dans SIIPI un circuit avec ses tronçons par type et ses arrêts, sans aucun fichier exporté ni réimporté à la main.

## F7 — Essai terrain

F7 éprouve l'ensemble avec de vrais agents sur de vrais circuits, dans une commune de recette. Il dépend de F3, F4, F5 et F6.

**Contenu**

- **F7.1 — Préparation.** Choix de la commune, création des comptes d'agents, formulaire de référence publié, fond de carte téléchargé.

- **F7.2 — Prise en main.** Une séance courte avec les agents, et une fiche d'une page en français et en arabe.

- **F7.3 — Relevés réels.** Plusieurs circuits relevés sans assistance, dont au moins un circuit mixte et un passage en zone sans réseau.

- **F7.4 — Mesures.** Temps de saisie par point, autonomie sur une tournée, nombre de collectes perdues ou envoyées en double, écart avec les tracés déjà connus.

- **F7.5 — Consignation.** Tout défaut entre au journal des corrections, avec sa portée.

**Livrables.** Compte rendu d'essai, journal des corrections mis à jour, liste des corrections à faire avant diffusion à d'autres communes.

**Critère de sortie.** Aucune collecte perdue, aucune donnée saisie deux fois, et l'administrateur de la commune intègre les circuits relevés sans aide.

## F8 — Éditeur complet de formulaires

F8 complète l'éditeur simple (F1b) pour que SIIPI ne dépende plus de Kobo, même pour les formulaires complexes. Il dépend de F1b et vient après l'essai terrain, quand les besoins réels sont connus par l'usage.

**Contenu**

- **F8.1 — Logique avancée.** Contraintes, calculs et filtres de choix en cascade, saisis par des menus, sans écrire de formule.

- **F8.2 — Import dans l'éditeur.** Un XLSForm téléversé s'ouvre dans l'éditeur et s'y modifie.

- **F8.3 — Compléments issus de l'essai.** Types de questions et réglages demandés par les communes pendant F7.

  *Non fait (26/11/2026)* : il attend l'essai F7, qui n'a pas eu lieu. F8.1 et F8.2 sont développés (v0.15.104) ; la logique de l'éditeur
  est décrite dans `jalon_f/DEFINITION_FORMULAIRE.md` § 9.

**Livrables.** Éditeur complété, import XLSForm dans l'éditeur.

**Critère de sortie.** Un formulaire avec contraintes, calculs et listes en cascade est construit entièrement dans SIIPI, sans Kobo, et se comporte de la même façon dans l'application.

## Risques et points à trancher

Le risque principal est la trace en arrière-plan sur Android (F4) : certains téléphones arrêtent les applications pour économiser la batterie. Il se réduit par un essai précoce sur les téléphones réellement utilisés par les agents.

| Risque                                                                      | Sous-jalon | Parade                                                                                                                                                                  |
|-----------------------------------------------------------------------------|------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| La trace s'interrompt écran éteint sur certains téléphones                  | F4         | Prototype de trace dès le début de F3, essayé sur trois modèles de téléphones des communes                                                                              |
| Le moteur de formulaire grossit sans fin                                    | F1, F3     | Sous-ensemble fermé en F0 ; tout ajout passe par une décision écrite                                                                                                    |
| La précision attendue dépasse ce qu'un téléphone donne                      | F4         | Un téléphone seul donne quelques mètres ; la précision de chaque point est enregistrée et affichée, sans promesse au-delà                                               |
| Les vidéos saturent le téléphone ou l'envoi                                 | F5         | Plafonds fixés en F0, envoi par morceaux, option Wi-Fi seulement                                                                                                        |
| Un formulaire change pendant qu'un agent collecte                           | F1, F3     | Une collecte commencée se termine avec sa version ; la version est enregistrée avec chaque collecte                                                                     |
| Reprise de code sous licence GPL                                            | F4         | Registre des licences ; on étudie le comportement d'OsmAnd, on ne copie pas son code                                                                                    |
| Claude écrit l'application mais ne peut pas l'essayer sur un vrai téléphone | F3, F4     | Chaque version est installée et essayée sur téléphone par Karim Larguech, sur le terrain pour la trace ; les défauts constatés sont rapportés avant la version suivante |

**Points à trancher en F0**

- [ ] Quelle commune de recette pour F7 ?

- [ ] Quels téléphones les agents utilisent-ils réellement ?

- [ ] Le jalon F ouvre-t-il le rôle « agent de terrain » à d'autres usages (pleins de carburant, constats) ou seulement au relevé de circuit ? À voir avec Nacer.
