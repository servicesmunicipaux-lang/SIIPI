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
recréée** et sans que la fenêtre bouge, pendant que le panneau des questions défile ou se recompose. En F5, le bouton
des objets libres rejoint les actions de terrain par-dessus la carte ; un objet pris (note, son, photo, vidéo) apparaît
sur la carte à sa position — la carte écoute les objets elle-même —, sans recréer la carte, sans bouger la fenêtre ni le
panneau. Les feuilles du choix, du son et de la fiche des objets s'ouvrent **sous** la fenêtre de la carte, qui reste
visible et vivante au-dessus.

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
  objets/objet_libre.dart  F5, Dart pur : les objets libres (nature, plafonds, prise, format d'envoi)
  donnees/depot_objets.dart  les objets libres dans la base locale (brouillon seulement)
  appareil/              reseau.dart, position.dart (canal Android), photo.dart (image_picker),
                         capture_objets.dart (F5 : vidéo par image_picker, son par le canal Android)
  ecrans/, widgets/      connexion, accueil, collecte (carte + panneau), paramètres
  l10n/                  app_fr.arb, app_ar.arb → genere/ (flutter gen-l10n)
android/app/src/main/kotlin/…/MainActivity.kt   le canal : ConnectivityManager, LocationManager, batterie,
                                                 son des objets libres (MediaRecorder, F5)
android/app/src/main/kotlin/…/ServiceTrace.kt   le service de premier plan de la trace (F4.1)
```

Chaque pièce qui touche l'appareil ou le réseau est derrière une interface (`ClientTerrain`, `SurveillanceReseau`,
`SourcePosition`, `CapturePhoto`, `CaptureVideo`, `EnregistreurSon`, `CoffreJeton`, `Horloge`) : les tests la remplacent par une simulation.

## 3. Ce que fait F3

| | |
|---|---|
| **F3.1 Connexion** | Une fois avec réseau. Jeton dans le Keystore (`flutter_secure_storage`), jamais dans la base. Nom et adresse de l'agent **jamais gardés**. Saisie possible **7 jours** après la dernière synchronisation ; au-delà, aucune collecte nouvelle, rien n'est effacé. Envoi : jeton valide (8 h), sinon « reconnectez-vous » (option A du cadrage § 7). |
| **F3.2 Téléchargement** | Formulaires publiés et listes `siipi_` avec leur version ; seul ce qui a changé est retéléchargé ; une définition d'un autre format est refusée. `siipi_personnel` n'est jamais demandée. |
| **F3.3 Moteur** | Types `text`, `integer`, `decimal`, `date`, `datetime`, `note`, `calculate`, `select_one`, `select_multiple`, `select_one_from_file`, `image`, `geopoint` (et `geotrace`, `audio` affichés pour F4/F5), groupes, groupes répétés, `relevant`, `constraint` et son message, `required`, `calculation`, `choice_filter` (colonnes nues de la liste), `default` (littéral ou expression), métadonnées `start`, `end`, `today`. Fonctions : `selected`, `if`, `concat`, `coalesce`, `sum`, `count`, `regex`, `position`, `once`, `now`, `pulldata` (listes locales), `jr:choice-name`, `not`, `true`, `false`. **Ce qui est neutralisé n'est ni affiché, ni collecté, ni envoyé.** |
| **F3.4 Base locale** | SQLite : chaque réponse est écrite tout de suite ; une collecte interrompue se reprend à sa dernière question. |
| **F3.5 États** | Brouillon, prête (non envoyée), envoi demandé, en cours d'envoi, envoyée, reçue par SIIPI — affichés en mot et en icône. Depuis la 0.6.0, « Terminer » enregistre la collecte **prête, non envoyée** : rien ne part sans le choix de l'agent. L'accueil la range dans « Prêtes à envoyer (N) » avec **Envoyer**, **Modifier** (elle redevient brouillon, trace et photos comprises) et **Voir**, et « Envoyer tout » ; il rappelle les collectes prêtes qui attendent depuis plus de 7 jours, sans jamais les envoyer. Une collecte se modifie tant que rien n'est parti ; ensuite elle ne se modifie plus sur le téléphone (la commune la corrige dans SIIPI, *Relevés de terrain*). |
| **F3.6 File d'envoi** | Elle ne prend que les collectes dont l'agent a demandé l'envoi (« Envoyer », « Envoyer tout »), jamais une collecte prête. Au retour du réseau (canal Android), au retour au premier plan, et toutes les 2 min : **données d'abord**, puis médias, puis accusé de réception. UUID tirés sur le téléphone : un envoi rejoué ne crée rien en double. Un refus du serveur reste sur la collecte avec son motif. **Rien n'est purgé avant l'accusé** (collecte et médias), puis 7 jours après. |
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

## 3 ter. Ce que fait F5 — les objets libres

| | |
|---|---|
| **F5.1 Bouton permanent** | « Objet libre » est avec les actions de terrain, **par-dessus la carte**, sur tout écran de collecte en brouillon — trace ou pas, formulaire avec ou sans trajet. Il ouvre, sous la fenêtre de la carte : note écrite, son, photo, vidéo. L'agent ne quitte pas la collecte : la trace continue (service de premier plan), la carte reste au-dessus. |
| **F5.2 Rattachement** | Fixé **au moment où l'agent appuie** (`ControleurCollecte.ouvrirPrise`) : instant avec décalage, position de la carte si elle a moins de 30 s (sinon l'objet est gardé **sans position** et l'agent le lit — jamais placé où il n'est plus, jamais 0), la collecte, et pendant une trace le **tronçon ouvert** et le nombre de points déjà gardés (`rang_trace`), après rattrapage du journal, comme un point posé. Un son commencé avant « Couper ici » reste dans le tronçon où il a commencé. Une coupure corrigée après coup réattribue les objets libres par la règle des points posés (`tronconApresCorrection`), dans la même écriture que le découpage ; à rang égal à la coupure, le **tronçon ouvert à la prise** (`troncon_prise`, gardé sur le téléphone) tranche, si bien qu'une coupure déplacée puis ramenée rend l'état d'origine. Aucun objet n'est lié à une question ; SIIPI le rattachera à un élément du circuit (F6.6). Aucun compte, aucun nom, aucun identifiant de téléphone. |
| **F5.3 Plafonds** (cadrage § 6, valeurs de départ) | Note : 2 000 caractères **affichés** (graphèmes, comme le compteur du champ : une lettre arabe et sa voyelle comptent pour un), non vide ; refusée, elle est rendue à l'agent avec son texte. Photo : 2048 px au plus grand côté, 8 Mo. Son : **120 s et 8 Mo, tenus par le `MediaRecorder` lui-même** (il s'arrête seul) et contrôlés de nouveau à la garde. Vidéo : **30 s donnés à l'appareil photo** et **mesurés dans le fichier** (`MediaMetadataRetriever`, des fabricants ignorent la durée demandée), 50 Mo contrôlés à la garde ; type d'après l'extension (`.mp4`, `.3gp`, `.webm`), toute autre refusée ; la définition 720p **n'est pas imposable** par cette voie (`ECARTS_CONTRAT.md` § 9). Tous les médias d'une collecte, questions et objets libres ensemble : 200 Mo. Un fichier refusé est **effacé du téléphone** et l'agent lit pourquoi, dans sa langue ; une erreur de l'appareil (appareil photo ou micro occupé, refusé, en échec) aussi, jamais un objet perdu sans un mot. |
| **Prise interrompue** | Avant d'ouvrir l'appareil photo ou le micro, la prise est notée (`objet_libre_en_attente` : identifiant, nature, instant, position, tronçon, rang, collecte, chemin). Si Android tue l'application pendant la prise, le démarrage rattache ce qu'il retrouve (photo ou vidéo d'`image_picker`, son arrêté et gardé par `MainActivity.onDestroy`) à sa collecte si elle est encore un brouillon, sinon l'efface. Le retour d'Android pendant un son vaut « Annuler » : le micro ne tourne jamais sans rien à l'écran. |
| **F5.4 Affichage** | Sur la carte, un marqueur par objet à sa position (la carte écoute `ControleurCollecte.objetsLibres` elle-même) ; dans la **fiche des objets** (en-tête de l'écran, avec leur nombre) : nature, heure de Tunis, tronçon, durée, « sans position » ; un appui montre l'objet sur la carte ; un objet pris par erreur se retire tant que la collecte est un brouillon (il n'a jamais quitté le téléphone). |
| **Envoi** | Par la file existante : les objets partent avec les données de la collecte (clé `objets_libres`, notes comprises), leurs fichiers sont déclarés avec les médias (`libre: true`) et envoyés par morceaux de 1 Mo, avec reprise ; l'accusé de réception les couvre, la purge les attend (`ECARTS_CONTRAT.md` § 9). |
| **Base locale** | Version 3 du schéma : table `objets_libres` ajoutée sans toucher aux collectes d'un téléphone en F4 ; version 4 : colonne `troncon_prise` (vide pour les objets d'avant, qui gardent leur tronçon à rang égal) ; un objet ne s'ajoute ni ne se retire qu'à une collecte en brouillon (contrôlé dans la transaction). |

Éprouvé par `test/objets/objets_libres_test.dart` (refus et plafonds, position périmée, rattachement au tronçon et
correction des coupures, retrait, envoi avec coupure et empreinte abîmée, purge, passage du schéma 2 au 3 puis 3 au 4, prises interrompues, compte des caractères, types et durée des vidéos),
`test/objets/duree_video_test.dart` (la durée lue par le canal),
`test/integration/critere_sortie_f5_test.dart` (le critère de sortie contre le faux serveur) et
`test/ecrans/objets_libres_ecran_test.dart` (l'écran, FR et AR, 320 × 568 points).

## 3 quater. Importer un formulaire depuis le téléphone (décision du 30/11/2026, partie 2)

| | |
|---|---|
| **Bouton** | « Importer un formulaire » sur l'accueil, sous le titre « Formulaires », avec son aide (FR/AR, droite à gauche en arabe). |
| **Sélecteur** | Le sélecteur de documents **du système** (`ACTION_OPEN_DOCUMENT`, canal de `MainActivity.kt`, `lib/appareil/selecteur_classeur.dart`) : Android ne donne que le fichier choisi, **sans autorisation de lire le stockage**. Types proposés : `.xlsx`, `.xls` (et `application/octet-stream`, le type d'un fichier reçu par une messagerie) ; l'application vérifie l'extension, SIIPI reconnaît le format dans les octets. Lecture hors du fil principal, arrêtée au-delà de 8 Mo. **Aucun paquet ajouté** : `file_picker` tire `dbus` (MPL-2.0) par `file_picker_linux`, écarté comme `connectivity_plus` (`REGISTRE_LICENCES.md` § 7.2 et § 7.3). |
| **Envoi** | `POST /terrain/formulaires/import` (`API_TERRAIN.md` § 4bis) : le nom du fichier et son contenu, rien d'autre. Logique dans `lib/synchro/import_formulaire.dart` (Dart pur, éprouvée sans écran). |
| **Refus** | Les erreurs du contrôle de SIIPI, **ligne par ligne**, dans un écran à part (`lib/ecrans/ecran_refus_import.dart`) : le lieu (le classeur, la feuille, la ligne, la colonne) dans la langue de l'agent, le message de SIIPI tel quel — il est rédigé en français, et l'écran arabe le dit. Un autre refus (code d'un formulaire du directeur ou de la FNCT) est dit en une ligne. Rien n'est gardé. |
| **Accepté** | Le formulaire est en service pour la commune de l'agent : la **synchronisation** suit aussitôt, et il apparaît dans « Formulaires » ; le même fichier déjà en service le dit, sans rien ajouter. |
| **Hors réseau** | Un message clair ; **rien n'est mis en file** — l'agent recommence avec du réseau. Jeton expiré : l'écran de reconnexion. |

Éprouvé par `test/synchro/import_formulaire_test.dart` (extension, taille, hors réseau sans file, jeton expiré, refus avec ses
erreurs, autre refus, `.xls` accepté puis rejoué, corps limité au fichier) et `test/ecrans/import_formulaire_ecran_test.dart` (le bouton,
le refus ligne par ligne, le succès, le hors-réseau, un fichier illisible ; FR et AR). **Le sélecteur du système n'est éprouvé que sur un
téléphone** (§ 6).

## 4. Contrôles

```bash
export PATH="/c/flutter/bin:$PATH"
cd mobile
flutter pub get
flutter analyze        # zéro erreur, zéro avertissement, zéro remarque
flutter test           # moteur, base locale (sqflite_common_ffi), file d'envoi contre un faux serveur, écrans
```

Les tests du moteur lisent la définition du formulaire de référence telle que SIIPI l'a produite
(`test/donnees/collecte_donnees_primaires.definition.json`, version 1 du formulaire type, lue en base le 19/11/2026 ; les
essais de F3 à F5 l'éprouvent telle quelle ; `engin_decrit` et la correspondance de la migration 117 y sont reportés le
30/11/2026, relus par le contrôle de F1). Redevenue le formulaire de référence le 30/11/2026, sa branche « Collecte depuis le
terrain » **décrit** l'engin (type et chiffres du matricule, sans liste) : `test/trace/engin_decrit_test.dart`. La version 2
(26/11/2026, `engin_terrain`, retirée le 30/11/2026) est dans `test/donnees/collecte_donnees_primaires_v2.definition.json`,
éprouvée par `test/trace/formulaire_v2_test.dart` (une collecte commencée sous elle se termine) ; l'essai contre l'API réelle
téléverse la version 1.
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
   vérifier que rien ne part ; toucher **« Envoyer »** sur la collecte prête, depuis l'accueil, encore en mode avion ;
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
13. **Le critère de sortie de F5, en vrai** : pendant une trace, prendre une note, un son, une photo et une vidéo sans
    quitter la collecte, puis vérifier dans la zone de dépôt qu'ils sont arrivés à leur position sur le tracé. Bloqué,
    comme le n° 1, tant que les routes `/terrain/…` de F2 n'existent pas.
14. **Le son** (`MainActivity.kt`, `MediaRecorder`, jamais compilé ici) : autorisation du micro, arrêt automatique à
    120 s et à 8 Mo, fichier `.m4a` lisible, aucune position dans ses métadonnées ; écran éteint pendant
    l'enregistrement ; activité détruite pendant un son (le fichier est gardé par `onDestroy` et rattaché au démarrage
    suivant : vérifier qu'il est lisible, un processus tué sans `onDestroy` laisserait un MPEG-4 inachevé) ; retour
    d'Android pendant un son.
15. **La vidéo** : appareil photo de `image_picker`, durée bornée à 30 s par l'appareil (tous les fabricants ne
    respectent pas `EXTRA_DURATION_LIMIT` : la durée lue par `MediaMetadataRetriever` doit refuser une vidéo de 45 s), poids réel de 30 s (720p ou plus : la définition n'est pas imposée),
    conteneur (`.mp4`, `.3gp` ou `.webm` ; tout autre est refusé), métadonnées de lieu éventuelles écrites par l'appareil photo (aucun nettoyage sur le
    téléphone ; préalable du cadrage § 6 « Métadonnées », côté serveur).
16. **La trace pendant la prise** : la trace continue quand l'appareil photo est au premier plan ; retour à l'écran de
    collecte sans perdre la saisie en cours.
17. **L'import d'un formulaire** (décision du 30/11/2026) : le sélecteur de documents du système ne propose que des
    classeurs (et les fichiers « octet-stream » reçus par une messagerie) ; un `.xls` et un `.xlsx` choisis dans les
    Téléchargements, sur une carte SD et dans un nuage (Drive) ; aucun dialogue d'autorisation de stockage ; un fichier
    de plus de 8 Mo refusé sans être chargé en mémoire ; le formulaire importé apparaît après la synchronisation.
