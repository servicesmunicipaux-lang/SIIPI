# Jalon F — bilan de F1 à F8

**Date :** 19/11/2026, mis à jour le 26/11/2026 (F1b, F6, F8 développés ; application éprouvée contre l'API réelle) · **Branche :** `jalon-f/developpement` (non poussée, non fusionnée) · **Pièces :**
`docs/specs_metier/SPEC_F_releve_terrain.md` (feuille de route, tableau « État des sous-jalons »),
`docs/specs_metier/DECISIONS_2026-11-12.md`, `docs/specs_metier/jalon_f/F0_CADRAGE.md` (ses « Propositions » sont la
base de travail retenue par Karim Larguech).

Ce bilan dit ce qui est fait, sous-jalon par sous-jalon, et où en est chaque **critère de sortie** : *tenu*,
*partiellement tenu*, ou *à faire par une personne*. Un critère qui demande un téléphone, une tournée réelle, Kobo ou
une décision écrite n'est jamais compté tenu ici : aucun agent de développement n'a eu de téléphone, de SDK Android, de
compte Kobo ni de commune de recette.

## 1. Les contrôles du 26/11/2026

Chiffres lus dans la sortie des commandes, ce jour :

| Contrôle | Résultat |
|---|---|
| `npm test` (contrat d'API et toutes les campagnes, lanceur de la pile d'essai), 26/11/2026 | code de sortie 0 ; contrat « 473 routes servies, 473 routes documentées » ; les 95 campagnes enchaînées jusqu'à la dernière (`editeur-complet` : « 87 tests réussis, aucun échec ») ; aucun contrôle en échec (✗) dans le journal |
| Campagnes présentes (`ls backend/tests/*.sh \| grep -vc executer`) | 95 (91 le 19/11/2026) |
| Campagnes enchaînées par `npm test` (§ 7 de `CLAUDE.md`) | 95 — égales |
| `flutter analyze` (dans `mobile/`) | « No issues found! » |
| `flutter test` (dans `mobile/`) | 218 tests réussis, 1 sauté (`test/integration/api_reelle_test.dart`, qui ne tourne qu'avec `SIIPI_API`), « All tests passed! » (205 le 19/11/2026) |

## 2. Par sous-jalon

| Sous-jalon | Ce qui est fait | Critère de sortie | État du critère |
|---|---|---|---|
| **F0 — Cadrage** | `F0_CADRAGE.md` (propositions sur les sept points ouverts, sous-ensemble XLSForm, conventions, modèle de données, durées), registre des licences ; le 16/11/2026, le formulaire de la FNCT devient le formulaire de référence, pris tel quel | Spécification validée par la FNCT ; formulaire de référence ouvert sans erreur dans Kobo | **À faire par une personne** : validation écrite de la FNCT ; ouverture dans Kobo (il demande ses fichiers joints `engins.csv` et `personnel.csv`, que le dépôt ne porte pas — le second nomme des agents) |
| **F1 — Formulaires dans SIIPI** | v0.15.100 : migration 108, versions brouillon → publiée → retirée, contrôle XLSForm qui cite feuille, ligne et raison, définition JSON `siipi-formulaire/1` (`DEFINITION_FORMULAIRE.md`), affectations, bibliothèque des types, écran *Formulaires de terrain*, campagne `formulaires-terrain`. Ce qui désigne une personne est **neutralisé**, pas refusé | Formulaire de référence téléversé, publié, affecté à une commune ; un type non supporté refusé avec la ligne fautive | **Tenu** par la campagne `formulaires-terrain`. Deux écarts restent à valider (affectation d'un formulaire communal ; réglages de la trace en deux `calculate` réservés plutôt que `parameters`) |
| **F1b — Éditeur simple** | v0.15.102 (23/11/2026) : migration 112 (origine `editeur`, brouillon de l'éditeur réenregistrable), écriture XLSForm (`xlsformEcriture.ts`) relue par le contrôle de F1, cinq routes (`/editeur/controle`, `/editeur`, `/{id}/editeur`, `/versions/{id}/definition`, `/versions/{id}/export`), écran *Éditeur* dans *Formulaires de terrain* (types courants, blocs trajet, tronçon, point, listes `siipi_engins`, `siipi_circuits`, `siipi_points`, jamais `siipi_personnel`), export zip (XLSForm et fichiers joints), départ d'un formulaire type, campagne `editeur-formulaires` | Formulaire créé et publié dans SIIPI, exporté et rouvert dans Kobo | **Tenu en partie** par la campagne `editeur-formulaires` : relevé de circuit créé et publié dans SIIPI, exporté, retéléversé par la route de F1 (même définition) ; le classeur exporté converti sans erreur ni avertissement par pyxform 4.5.0 (sans ODK Validate). **À faire par une personne** : la réouverture dans Kobo |
| **F2 — API terrain et zone de dépôt** | v0.15.101 (20/11/2026) : migration 110, rôle `agent_terrain` (hors de `app.can_read_commune()`, compte relu en base à chaque requête), neuf routes `/terrain/…` (contrat `API_TERRAIN.md`, repris sans écart de route de celui que l'application supposait), collecte entière en une transaction, identifiants du téléphone, médias par morceaux de 1 Mo avec reprise, empreinte vérifiée, métadonnées retirées, sept tables `terrain_*`, déposant illisible par l'API | Collecte envoyée par un outil de test reçue une seule fois ; un agent d'une autre commune ne lit rien | **Tenu** par la campagne `api-terrain` (collecte du formulaire de la FNCT envoyée par curl, renvoyée, puis renvoyée modifiée : reçue une fois ; l'agent de l'autre commune ne lit rien). Rôle construit dans la variante du cadrage (point ouvert 5, à trancher). Le 26/11/2026, le code de l'application a parlé à l'API réelle (`mobile/test/integration/api_reelle_test.dart`, sur le poste, sans téléphone) : collecte reçue une fois malgré deux accusés perdus |
| **F3 — Socle mobile** | `mobile/` (Flutter, Android) : connexion (jeton au Keystore, nom de l'agent jamais gardé), téléchargement des formulaires publiés et des listes `siipi_` (jamais `siipi_personnel`), moteur XLSForm, base locale SQLite, états, file d'envoi idempotente (UUID du téléphone, rien purgé avant l'accusé), photo, FR et AR. L'écran de collecte : fenêtre de carte fixe, questions dessous | Mode avion, formulaire de référence rempli avec une photo ; réseau rétabli, tout arrive sans action | **Partiellement tenu** : éprouvé contre un faux serveur (`test/integration/critere_sortie_f3_test.dart`), puis le 26/11/2026 contre l'API réelle (`test/integration/api_reelle_test.dart`, lancé avec `SIIPI_API`, sauté sans : formulaire de la FNCT et listes téléchargés, collecte avec photo envoyée par la file réelle, renvoi sans ligne de plus). **Développé, non essayé sur téléphone ; APK à construire après installation du SDK Android.** Le mode avion réel attend un APK |
| **F4 — Trace et carte** | Service de premier plan `ServiceTrace.kt` (GPS seul, notification dans la langue de l'agent, relancé par Android), échantillonnage au temps et à la distance, seuil de précision, tronçons et coupures corrigées point par point, export GPX, journal de trace rattrapé à la réouverture ; la carte vivante dans la fenêtre fixe. **La trace appartient à la collecte et à son engin, jamais au compte** | Tournée réelle de deux heures écran éteint, trois tronçons, comparée à OsmAnd | **À faire par une personne** : **développé, non essayé sur téléphone ; APK à construire après installation du SDK Android.** Pas de trace dans une commune réelle avant la réponse INPDP (point ouvert 3, cadrage § 1.4) |
| **F5 — Objets libres** | Note, son (120 s), photo, vidéo pris sans quitter la collecte, position et tronçon, marqueur sur la carte, fiche des objets, retrait en brouillon | Pendant une trace, les quatre arrivent dans SIIPI à la bonne position | **Partiellement tenu** : prise et rattachement éprouvés (`test/integration/critere_sortie_f5_test.dart`, faux serveur) ; photo libre et note envoyées à l'API réelle (`test/integration/api_reelle_test.dart`) ; leur rattachement dans SIIPI éprouvé par la campagne `validation-releves`. Son et vidéo pendant une vraie trace : à faire sur téléphone. **Développé, non essayé sur téléphone ; APK à construire après installation du SDK Android** |
| **F6 — Validation dans SIIPI** | v0.15.103 (23/11/2026) : migration 113, écran *Relevés de terrain* (pôle Terrain), valider, rejeter avec motif, corriger à côté de la donnée reçue (`terrain_corrections`), rattacher, décider d'un élément proposé — fonctions `app.releve_*` réservées au directeur, la FNCT lit ; intégration par le même service que l'import GPX/KML (`services/poseReleve.ts`), un itinéraire prévu jamais remplacé ; export GPX, KML, GeoJSON ; aucun agrégat par agent, auteur d'une collecte pour le seul directeur, lecture journalisée | Une collecte de circuit mixte devient un circuit, ses tronçons et ses arrêts, sans fichier | **Tenu** par la campagne `validation-releves` (collecte mixte envoyée par l'API terrain, intégrée en circuit, tronçons par type et arrêts). La correspondance des types de point du formulaire de la FNCT reste à valider par un chef de dépôt (cadrage § 2.2) ; l'auteur lisible par le directeur suit la variante B du point ouvert 1, à confirmer |
| **F7 — Essai terrain** | Dossier `docs/recette/jalon_f/` : plan d'essai, fiche de l'agent FR et AR, requêtes de mesure, gabarit du compte rendu | Aucune collecte perdue ni saisie deux fois ; l'administrateur intègre les circuits sans aide | **À faire par une personne** ; F2 et F6 sont développés ; il manque un APK, une commune de recette et la réponse INPDP |
| **F8 — Éditeur complet** | F8.1 et F8.2 développés (v0.15.104) : menus de contraintes, calculs et cascades, éditeur d'expression en texte, import d'un XLSForm dans l'éditeur ; F8.3 non fait (attend F7) | Formulaire avec contraintes, calculs, cascades construit dans SIIPI, même comportement dans l'application | **Développé, critère tenu hors téléphone** : côté SIIPI par la campagne `editeur-complet` ; côté application par `mobile/test/moteur/moteur_logique_f8_test.dart`, lancé le 26/11/2026 avec le SDK Flutter du poste (Dart 3.14.0) — 11 tests réussis (61 dans `test/moteur`) ; le moteur éprouvé sur la définition que SIIPI garde, pas encore sur un téléphone. Corrections de la relecture : migration 116 |

## 3. L'écran de collecte — contrôle de la consigne du 16/11/2026

Consigne de Karim Larguech, d'après son prototype Figma Make « Application de collecte terrain » (non consultable par
les agents de développement) : une **fenêtre de carte épinglée** en haut — la fenêtre est fixe, elle ne défile jamais
avec l'écran —, la **carte y est dynamique** (elle suit la position en direct, se déplace, se zoome, se met à jour à
chaque point de trace, tronçon, point posé ou objet libre, et montre en permanence position courante, trajet, tronçons,
points posés et objets libres), et les **questions dynamiques** dessous, dans un panneau qui défile seul et se recompose
(pertinence, groupes, répétitions) sans masquer ni recharger la carte ; les actions de terrain par-dessus la carte ;
portrait, FR et AR, petit écran.

**Contrôlé dans le code et les tests, le 19/11/2026, puis de nouveau le 26/11/2026 (`ecran_collecte.dart` : fenêtre
de 38 % bornée entre 96 et 320 points hors du défilement, carte tenue par une `GlobalKey`, panneau `Expanded` ; les
trois tests d'écran passent) : la consigne est suivie.**

- `mobile/lib/ecrans/ecran_collecte.dart` : une colonne, la carte dans un `SizedBox` de hauteur tenue **hors du
  défilement** (38 % de la hauteur, bornée entre 96 et 320 points), puis le panneau des questions en `Expanded`, seul à
  défiler. La carte porte une `GlobalKey` : le panneau se recompose sans la recréer.
- `mobile/lib/widgets/carte_terrain.dart` : la carte écoute elle-même la position, l'enregistreur de trace et les objets
  libres ; elle suit la position tant que l'agent ne la déplace pas, « Recentrer » reprend le suivi. Les actions
  (lancer la trace, pause / reprendre, couper ici, poser un point, objet libre) sont par-dessus, du côté du début de
  ligne ; le bandeau d'état en bas de la fenêtre.
- Éprouvé par `flutter test`, sur 320 × 568 et 320 × 330 points, en FR et en AR : `test/ecrans/ecran_collecte_test.dart`
  (la fenêtre reste en place pendant le défilement ; les questions se recomposent sans reconstruire ni déplacer la
  carte ; la carte suit chaque position), `carte_trace_test.dart` (actions par-dessus la carte du bon côté ; trajet
  redessiné sans recréer la carte pendant que le panneau défile ; écran très court sans débordement),
  `objets_libres_ecran_test.dart` (objet pris, marqueur sur la carte, fenêtre et panneau immobiles).
- En F3, avant la trace, la zone de carte était déjà là (fond OpenStreetMap et position courante), les questions dessous.
- **Pas vérifié sans téléphone** : le rendu réel (tuiles, clavier ouvert, petits écrans des agents). Les valeurs du
  prototype (hauteur de la fenêtre, forme des actions, couleurs) sont **à compléter par Karim Larguech** dans
  `MAQUETTE_MOBILE.md` § 3. Le principe est écrit dans `mobile/README.md` § 1 et `MAQUETTE_MOBILE.md` § 1.

## 4. Points ouverts de `DECISIONS_2026-11-12.md` § 3 — toujours à trancher

Aucun n'a reçu d'entrée datée. Tout ce qui en dépend est construit dans la variante proposée par le cadrage F0, et les
lignes rouges tiennent : aucune trace ni aucun point rattaché à une personne nommée, aucune jointure du compte déposant
aux points de trace, aucun agrégat ni export par auteur, aucun nom d'agent servi au téléphone, heure en instant avec
décalage et jour métier de Tunis.

| # | Point | Variante construite en attendant |
|---|---|---|
| 1 | La trace et la personne | La trace appartient à la collecte (session) et à son engin, jamais au compte ; métadonnées `username`, `deviceid`, `phonenumber`, `audit`, `start-geopoint` neutralisées |
| 2 | Les noms d'agents sur le téléphone | `siipi_personnel` réservée, **jamais servie** ; groupe « Personnel » et « Nom et Prénom » du formulaire de la FNCT neutralisés |
| 3 | Déclaration INPDP (loi organique n° 2004-63) | Sans réponse : aucune trace dans une commune réelle ; F4 et F7 ne peuvent pas se clore |
| 4 | L'heure | Instant avec décalage (`timestamptz`), jour métier de Tunis — pas « tout en UTC » |
| 5 | Le cinquième rôle « agent de terrain » | Construit en F2 (v0.15.101) dans la variante du cadrage § 1.3 : `agent_terrain`, rattaché à une commune, hors de `app.can_read_commune()`, n'ouvre que `/terrain/…` — à confirmer par écrit |
| 6 | Le sort des amendements A-1 à A-8 | Non repris, non abandonnés |
| 7 | La numérotation (« F0 » désigne deux objets) | Le registre des décisions lève l'ambiguïté en attendant |

S'y ajoutent les trois points de la feuille de route : commune de recette, téléphones des agents (de service ou
personnels), usages du rôle ; et les deux écarts de F1 à valider (§ 2).

## 5. Ce qui reste à faire par une personne

1. Installer le SDK Android, construire l'APK, l'essayer sur téléphone (liste de `mobile/README.md` § 6).
2. Trancher par écrit les sept points du § 4, d'abord 1, 2, 3 et 5 (F2 est construit dans leurs variantes) ; obtenir la réponse INPDP.
3. Valider le cadrage F0 (FNCT) et ouvrir le formulaire de référence dans Kobo.
4. Compléter `MAQUETTE_MOBILE.md` § 3 à partir du prototype Figma Make.
5. Choisir la commune de recette et les téléphones ; mener l'essai F7 avec son dossier.
6. Fusionner sur GitHub (la branche n'a pas été poussée).
