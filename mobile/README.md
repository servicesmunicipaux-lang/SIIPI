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

En F3, la fenêtre est en place avec le fond OpenStreetMap et la position courante. En F4, la carte y devient vivante :
elle écoute l'enregistreur de trace elle-même et redessine trajet, tronçons et points posés à chaque point, **sans être
recréée** et sans que la fenêtre bouge, pendant que le panneau des questions défile ou se recompose. Les objets libres
arrivent en F5.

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
  trace/                 F4, Dart pur sauf source_trace.dart : reglage_trace (intervalle, seuil de précision),
                         echantillonneur (tri des mesures), decoupage (tronçons, coupures, rattachement des points),
                         enregistreur_trace (départ, pause, reprise, rattrapage du journal), journal_trace,
                         registre_traces (un enregistreur par collecte), geodesie, gpx, source_trace (canal Android)
  donnees/depot_trace.dart  points, tronçons et état de la trace dans la base locale
  appareil/              reseau.dart, position.dart (canal Android), photo.dart (image_picker)
  ecrans/, widgets/      connexion, accueil, collecte (carte + panneau), paramètres
  l10n/                  app_fr.arb, app_ar.arb → genere/ (flutter gen-l10n)
android/app/src/main/kotlin/…/MainActivity.kt   le canal : ConnectivityManager, LocationManager, batterie
android/app/src/main/kotlin/…/ServiceTrace.kt   le service de premier plan de la trace (F4.1)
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
d'agent sur le téléphone, aucune liste nominative demandée ; hors trace, la position n'est gardée que si l'agent la pose
comme réponse d'un `geopoint`. La trace (F4) appartient à la collecte et à son engin, jamais au compte : ni le service,
ni la base locale, ni le GPX ne portent d'identité de personne (point ouvert 1, variante B du cadrage § 1.4).

## 3 bis. Ce que fait F4 — la trace et la carte

| | |
|---|---|
| **F4.1 Arrière-plan** | `ServiceTrace.kt` : service de premier plan déclaré (type `location`), notification permanente dans la langue de l'agent, relancé par Android s'il est tué (`START_STICKY`). Écrit sans paquet tiers (LocationManager, GPS seul). |
| **F4.2 Intervalle** | En secondes (1 à 60) ou en mètres (5 à 100), au choix de l'agent dans la feuille du trajet ; par défaut celui du formulaire (`definition.trace`, calculs `trajet_intervalle_s` / `trajet_distance_m`), sinon 5 s. L'origine du réglage est affichée. |
| **F4.3 Contenu d'un point** | Latitude, longitude, altitude, précision, vitesse, cap, instant avec son décalage. |
| **F4.4 Précision** | Au-delà de 15 m (seuil du cadrage § 6), le point est **marqué** écarté : hors du tracé affiché et du GPX, **gardé** en base et compté. |
| **F4.5 Carte en direct** | `flutter_map`, fond OpenStreetMap avec attribution ; cache **borné** (100 Mo) des seules tuiles déjà vues (`BuiltInMapCachingProvider` de flutter_map, aucune dépendance de plus), **aucun préchargement**. |
| **F4.6 Fond hors ligne** | **Non fait, conditionné** aux tuiles servies par la FNCT : un fond téléchargé à l'avance n'est pas permis par la politique d'usage des tuiles d'OpenStreetMap (`REGISTRE_LICENCES.md` § 5). La feuille du trajet le dit à l'agent. |
| **F4.7 Couper ici** | Ferme le tronçon ouvert, pose les questions du groupe `troncon` (feuille par-dessus l'écran), ouvre le suivant ; la coupure se corrige après coup, point par point, et réattribue les points posés qu'elle traverse. |
| **F4.8 Poser un point** | Ajoute une instance du groupe répété des points (repéré par son geopoint), y écrit la position courante, la rattache au tronçon en cours, amène ses questions à l'écran. |
| **Pause, reprise** | Le service cesse de mesurer en pause ; la reprise continue le même tronçon. |
| **F4.9 Arrêt involontaire** | Chaque point gardé est écrit en base **avant le suivant** ; le service écrit en plus chaque mesure dans son journal (`files/trace/<collecte>.jsonl`). Si l'application meurt, le service continue ; à la réouverture, le journal est rattrapé avec le même tri et les mêmes rangs, sans doublon (numéro de mesure). Une ligne coupée par l'arrêt est ignorée. |
| **F4.10 Batterie** | Niveau relevé au départ et à l'arrêt, consigné dans la session ; « non mesurée » si le téléphone ne le donne pas ou s'il a été mis en charge. |
| **Export GPX** | GPX 1.1 dans le dossier des exports de l'application : un `trkseg` par tronçon, les points posés en `wpt`, heures en UTC (le même instant, converti), aucun nom de personne ni identifiant de compte ou de téléphone. |

Éprouvé par `test/trace/pieces_pures_test.dart` (tri, intervalle en mètres, découpage et correction, GPX, journal),
`test/trace/enregistreur_test.dart` (départ, pause, reprise, reprise après arrêt simulé avec rattrapage du journal,
mesure arrivée après « Terminer ») et `test/ecrans/carte_trace_test.dart` (l'écran).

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
8. **Le critère de sortie de F4** : une tournée réelle de **deux heures écran éteint**, comparée à une trace OsmAnd
   prise en même temps (longueur, forme, trous, points écartés).
9. **Le service de trace** (`ServiceTrace.kt`, jamais compilé ici) : notification permanente, autorisations de position
   et de notification (Android 13 et plus), survie écran éteint, application balayée des récentes puis tuée par
   Android ; rattrapage du journal à la réouverture ; économiseurs de batterie des fabricants.
10. **Les réglages** : 5 s et 10 m sur une tournée réelle ; seuil de 15 m (part des points écartés en ville dense) ;
    batterie consommée en deux heures, comparée à OsmAnd.
11. **La carte en direct** : fluidité du trait sur deux heures de points, tuiles du cache réaffichées sans réseau dans
    une rue déjà vue, couper ici et poser un point d'une main, en FR et en AR.
12. **L'export GPX** ouvert dans OsmAnd ou JOSM : segments, points posés, heures.
