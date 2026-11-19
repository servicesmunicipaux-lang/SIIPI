# SIIPI Terrain — l'application de collecte de terrain (jalon F)

Application Android (Flutter) de la FNCT : l'agent se connecte une fois avec réseau, télécharge les formulaires de sa
commune, collecte hors ligne, et ses collectes partent seules vers la zone de dépôt de SIIPI quand le réseau revient.

Pièces de référence : `docs/specs_metier/SPEC_F_releve_terrain.md` (F3), `docs/specs_metier/jalon_f/F0_CADRAGE.md`
(§ 5, § 6), `docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md` (le format lu), `mobile/ECARTS_CONTRAT.md` (l'API
supposée, `API_TERRAIN.md` n'existant pas encore), `docs/specs_metier/jalon_f/MAQUETTE_MOBILE.md` (l'écran de collecte),
`docs/specs_metier/jalon_f/REGISTRE_LICENCES.md` § 7 (dépendances et licences).

## 1. L'écran de collecte : carte épinglée, questions dynamiques

Consigne de Karim Larguech (16/11/2026) : en haut, une **fenêtre de carte fixe** — elle ne défile jamais avec l'écran —,
dans laquelle la **carte est vivante** (elle suit la position en direct, se déplace, se zoome, se met à jour à chaque
point de trace, tronçon, point posé ou objet libre) ; dessous, les **questions dynamiques**, dans un panneau qui défile
seul et se recompose selon les réponses (pertinence, groupes, répétitions) **sans jamais masquer ni recharger la carte**.
Les actions de terrain (poser un point, couper ici, pause, objet libre) sont **par-dessus la carte**. Mise en page
éprouvée en portrait, en FR et en AR (droite à gauche), sur petit écran.

En F3, la fenêtre est en place avec le fond OpenStreetMap et la position courante ; trajet, tronçons, points posés,
objets libres et actions de terrain arrivent en F4 et F5 (emplacement `actionsTerrain` de `CarteTerrain`).

## 2. Architecture

```
lib/
  moteur/                le moteur de formulaire, sans écran ni base (Dart pur)
    expression/          l'évaluateur XPath restreint, écrit pour l'application :
                         lexique.dart (jetons), analyseur.dart (arbre), evaluateur.dart (XPath 1.0 + fonctions)
    definition.dart      la définition JSON `siipi-formulaire/1` ; un autre format est refusé
    reponses.dart        les réponses (texte, comme ODK), répétitions avec leur UUID
    moteur_formulaire.dart  pertinence, calculs (jusqu'au point fixe), défauts, filtres de choix,
                         listes servies (engins.csv ← siipi_engins), requis, contraintes, export
  donnees/               base_locale.dart (schéma SQLite), depot.dart (lectures, écritures, purge)
  reseau/                client_terrain.dart : le SEUL endroit qui parle à SIIPI
  synchro/               session.dart (connexion, jeton, 7 jours hors réseau),
                         synchro_descendante.dart (formulaires et listes, seulement ce qui a changé),
                         file_envoi.dart (envoi automatique, données avant médias, morceaux, reprise, Wi-Fi)
  collecte/              controleur_collecte.dart : une collecte en saisie, écrite à chaque réponse
  appareil/              reseau.dart, position.dart (canal Android), photo.dart (image_picker)
  ecrans/, widgets/      connexion, accueil, collecte (carte + panneau), paramètres
  l10n/                  app_fr.arb, app_ar.arb → genere/ (flutter gen-l10n)
android/app/src/main/kotlin/…/MainActivity.kt   le canal : ConnectivityManager, LocationManager
```

Chaque pièce qui touche l'appareil ou le réseau est derrière une interface (`ClientTerrain`, `SurveillanceReseau`,
`SourcePosition`, `CapturePhoto`, `CoffreJeton`, `Horloge`) : les tests la remplacent par une simulation.

## 3. Ce que fait F3

| | |
|---|---|
| **F3.1 Connexion** | Une fois avec réseau. Jeton dans le Keystore (`flutter_secure_storage`), jamais dans la base. Nom et adresse de l'agent **jamais gardés**. Saisie possible **7 jours** après la dernière synchronisation ; au-delà, aucune collecte nouvelle, rien n'est effacé. Envoi : jeton valide (8 h), sinon « reconnectez-vous » (option A du cadrage § 7). |
| **F3.2 Téléchargement** | Formulaires publiés et listes `siipi_` avec leur version ; seul ce qui a changé est retéléchargé ; une définition d'un autre format est refusée. `siipi_personnel` n'est jamais demandée. |
| **F3.3 Moteur** | Types `text`, `integer`, `decimal`, `date`, `datetime`, `note`, `calculate`, `select_one`, `select_multiple`, `select_one_from_file`, `image`, `geopoint` (et `geotrace`, `audio` affichés pour F4/F5), groupes, groupes répétés, `relevant`, `constraint` et son message, `required`, `calculation`, `choice_filter` (colonnes nues de la liste), `default` (littéral ou expression), métadonnées `start`, `end`, `today`. Fonctions : `selected`, `if`, `concat`, `coalesce`, `sum`, `count`, `regex`, `position`, `once`, `now`, `pulldata` (listes locales), `jr:choice-name`, `not`, `true`, `false`. **Ce qui est neutralisé n'est ni affiché, ni collecté, ni envoyé.** |
| **F3.4 Base locale** | SQLite : chaque réponse est écrite tout de suite ; une collecte interrompue se reprend à sa dernière question. |
| **F3.5 États** | Brouillon, terminée, en cours d'envoi, envoyée, reçue par SIIPI — affichés en mot et en icône. Une collecte terminée se rouvre tant que rien n'est parti ; ensuite elle ne se modifie plus. |
| **F3.6 File d'envoi** | Au retour du réseau (canal Android), au retour au premier plan, et toutes les 2 min : **données d'abord**, puis médias, puis accusé de réception. UUID tirés sur le téléphone : un envoi rejoué ne crée rien en double. Un refus du serveur reste sur la collecte avec son motif. **Rien n'est purgé avant l'accusé** (collecte et médias), puis 7 jours après. |
| **F3.7 Médias** | Photo (appareil photo, 2048 px au plus, JPEG) gardée dans le dossier privé, empreinte SHA-256, envoi par morceaux de 1 Mo avec reprise là où le serveur en était, option « Wi-Fi seulement ». |
| **F3.8 Langues** | Français et arabe (ARB), droite à gauche, langue au choix ou celle du téléphone. |

**Heure.** Tout instant est écrit avec son décalage (`2026-11-19T08:40:12.123+01:00`) ; le jour métier est celui de
Tunis (UTC+1). Point ouvert 4 non tranché : c'est la variante C du cadrage.

**Lignes rouges tenues** (DECISIONS_2026-11-12.md § 3, non tranché) : aucune position attachée à une personne, aucun nom
d'agent sur le téléphone, aucune liste nominative demandée ; la position n'est gardée que si l'agent la pose comme
réponse d'un `geopoint`.

## 4. Contrôles

```bash
export PATH="/c/flutter/bin:$PATH"
cd mobile
flutter pub get
flutter analyze        # zéro erreur, zéro avertissement, zéro remarque
flutter test           # moteur, base locale (sqflite_common_ffi), file d'envoi contre un faux serveur, écrans
```

Les tests du moteur lisent la définition du formulaire de référence telle que SIIPI l'a produite
(`test/donnees/collecte_donnees_primaires.definition.json`, version 1 du formulaire type, lue en base le 19/11/2026).
`test/integration/critere_sortie_f3_test.dart` éprouve le critère de sortie contre un faux serveur
(`test/outils/faux_serveur.dart`) : mode avion, formulaire de référence rempli avec une photo, réseau rétabli, la collecte
et la photo arrivent seules ; plus la coupure au milieu d'une photo, l'accusé perdu, le Wi-Fi seulement, le jeton expiré,
le refus du serveur.

## 5. Construire l'APK (une fois le SDK Android installé)

Le SDK Android n'est pas installé sur le poste de développement ; ses licences sont à accepter par une personne de la FNCT
(`flutter doctor --android-licenses`), pas par l'agent de développement.

```bash
export PATH="/c/flutter/bin:$PATH"
export JAVA_HOME="/c/Program Files/Eclipse Adoptium/jdk-17.0.21.9-hotspot"
flutter doctor                     # SDK Android, outils de ligne de commande, licences
cd mobile
flutter build apk --debug --dart-define=SIIPI_API=http://<adresse-du-poste>:4000
# version de production (HTTPS seulement, signature à fournir par la FNCT : android/key.properties, jamais au dépôt)
flutter build apk --release --dart-define=SIIPI_API=https://<serveur>/api
```

L'APK sort dans `build/app/outputs/flutter-apk/`. La version de mise au point admet le HTTP en clair
(`android/app/src/debug/AndroidManifest.xml`) pour l'API de développement ; la version de production non. La signature
de production n'est pas configurée (la version « release » est signée avec la clé de mise au point, comme le modèle
Flutter) : à remplacer avant toute diffusion.

## 6. À essayer sur un téléphone (rien de ceci n'est vérifié sans lui)

1. **Le critère de sortie de F3, en vrai** : mode avion, remplir le formulaire de référence avec une photo, terminer ;
   couper le mode avion **sans toucher à l'application** ; vérifier dans la zone de dépôt que la collecte et la photo sont
   arrivées. **Bloqué tant que les routes `/terrain/…` de F2 n'existent pas** (`ECARTS_CONTRAT.md` § 1).
2. **Le canal Android** (`MainActivity.kt`, jamais compilé ici) : état du réseau et du Wi-Fi au passage du mode avion,
   demande d'autorisation de position, position courante (GPS seul, sans services Google Play), premier point en
   intérieur.
3. **L'écran de collecte** : la fenêtre de carte reste fixe pendant le défilement, sur un petit téléphone, en portrait,
   en FR et en AR, clavier ouvert ; tuiles OpenStreetMap affichées avec l'attribution.
4. **La photo** : appareil photo de `image_picker`, taille et poids réels d'une photo à 2048 px, rotation, retour de
   l'appareil photo quand Android a tué l'application en arrière-plan (`retrieveLostData`, traité au démarrage,
   éprouvé seulement avec une capture simulée).
5. **La file d'envoi** application en arrière-plan : en F3, elle ne tourne que l'application ouverte (premier plan ou
   récemment quittée) ; l'envoi écran éteint relève de F4 (service déclaré). C'est un écart au critère de sortie de
   F3, écrit à trancher dans `ECARTS_CONTRAT.md` § 6.
6. **Le Keystore** (`flutter_secure_storage`) après redémarrage du téléphone, et la reprise d'une collecte après que
   l'application a été tuée.
7. **Les durées du cadrage § 6** (7 jours hors réseau, 1 Mo par morceau, 2048 px) mesurées sur les téléphones relevés.
