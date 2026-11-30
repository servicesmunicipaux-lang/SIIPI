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

## 7. Dépendances de l'application mobile (F3, 19/11/2026)

Licences lues sur pub.dev le 19/11/2026 (page du paquet et étiquette `license:` de `https://pub.dev/api/packages/<nom>/score`), **avant** l'ajout au
`mobile/pubspec.yaml`. Aucune n'est copyleft. Le cadre lui-même (Flutter 3.50.0, Dart 3.14.0, et `material_ui`, la bibliothèque Material que
Flutter 3.50 sert en paquet, éditeur flutter.dev) suit la ligne Flutter du § 4 (BSD à 3 clauses). L'application affiche ces notices dans
*Paramètres → Licences* (règle 4 du § 6, par `showLicensePage`, qui reprend les fichiers LICENSE de chaque paquet).

### 7.1 Dépendances directes

| Paquet | Version | Licence lue | Usage | Adresse |
|---|---|---|---|---|
| `material_ui` | ^1.1.0 | BSD-3-Clause | Composants Material (Flutter 3.50) | pub.dev/packages/material_ui |
| `cupertino_ui` | ^1.1.0 | BSD-3-Clause | Traductions Cupertino exigées par les champs de texte (Flutter 3.50) ; déjà transitive par `material_ui` | pub.dev/packages/cupertino_ui |
| `flutter_localizations` | SDK | BSD-3-Clause (Flutter) | Français, arabe, droite à gauche | — |
| `intl` | 0.20.x | BSD-3-Clause | Fichiers ARB, dates | pub.dev/packages/intl |
| `sqflite` | 2.4.x | BSD-2-Clause | Base locale SQLite | pub.dev/packages/sqflite |
| `path` | 1.9.x | BSD-3-Clause | Chemins des fichiers | pub.dev/packages/path |
| `path_provider` | 2.1.x | BSD-3-Clause | Dossier privé de l'application (photos) | pub.dev/packages/path_provider |
| `http` | 1.6.x | BSD-3-Clause | Appels à l'API de SIIPI | pub.dev/packages/http |
| `uuid` | 4.6.x | MIT | Identifiants tirés sur le téléphone | pub.dev/packages/uuid |
| `crypto` | 3.0.x | BSD-3-Clause | Empreinte SHA-256 des médias (contrôle du transport) | pub.dev/packages/crypto |
| `flutter_secure_storage` | 11.2.x | BSD-3-Clause | Jeton gardé dans le Keystore Android, hors de la base | pub.dev/packages/flutter_secure_storage |
| `flutter_map` | 8.3.x | BSD-3-Clause | Carte épinglée de l'écran de collecte | pub.dev/packages/flutter_map |
| `latlong2` | 0.10.x | Apache-2.0 | Coordonnées de `flutter_map` | pub.dev/packages/latlong2 |
| `image_picker` | 1.2.x | Apache-2.0 et BSD-3-Clause | Photo d'une question `image` ; photo et vidéo des objets libres (F5) | pub.dev/packages/image_picker |
| `sqflite_common_ffi` (tests seulement) | 2.4.x | BSD-2-Clause | Base locale éprouvée sur le poste, sans téléphone | pub.dev/packages/sqflite_common_ffi |
| `flutter_lints` (tests seulement) | 6.0.x | BSD-3-Clause | Règles d'analyse | pub.dev/packages/flutter_lints |

### 7.2 Écartés à la lecture des transitives

`connectivity_plus` (BSD-3-Clause) et `geolocator` (MIT) ont été lus puis **retirés avant tout usage** : leurs implantations pour Linux
tirent quatre paquets sous **MPL-2.0** (copyleft au niveau du fichier) — `nm` (par `connectivity_plus`), `dbus`, `geoclue` et `gsettings`
(par `geolocator_linux`). L'application n'est construite que pour Android, mais ces paquets entreraient au `pubspec.lock` et dans les
sources livrées. À leur place, un petit canal de plateforme écrit pour SIIPI (`mobile/android/app/src/main/kotlin/…/MainActivity.kt`) :
`ConnectivityManager` d'Android pour l'état du réseau et le Wi-Fi, `LocationManager` d'Android pour la position. Effet de bord voulu : la
position ne passe pas par les services Google Play (propriétaires, § 4, dernière ligne).

### 7.3 Points à suivre

- **Tuiles OpenStreetMap** : la carte affiche les tuiles au fil de la consultation, avec l'attribution « © contributeurs OpenStreetMap »
  et l'identifiant de l'application (option C du § 5) ; **aucun préchargement**. F4.6 reste suspendu à la réponse de la DSI.
- **Chiffrement de la base locale** (cadrage § 6) : non fait en F3. Le jeton est dans le Keystore (`flutter_secure_storage`), la base
  SQLite est dans le dossier privé de l'application, non chiffrée ; le composant de chiffrement entrera ici avant d'être ajouté.
  L'écart est écrit, à trancher, dans `mobile/ECARTS_CONTRAT.md` § 7.
- **F5 (objets libres, 19/11/2026) : aucune dépendance nouvelle.** La photo et la vidéo passent par `image_picker`, déjà inscrit
  (`pickVideo`, même paquet, même licence) ; le **son** est enregistré par le `MediaRecorder` d'Android, par le canal de
  `MainActivity.kt`, comme la position et le réseau au § 7.2 — aucun paquet d'enregistrement sonore n'est ajouté. Imposer la
  définition 720p de la vidéo demanderait une capture écrite dans l'application ou le paquet `camera` : sa licence et celles de
  ses transitives seraient à lire et à inscrire ici **avant** tout ajout (`mobile/ECARTS_CONTRAT.md` § 9).
- **Import d'un formulaire depuis l'application (décision du 30/11/2026, partie 2) : aucune dépendance nouvelle.** `file_picker`
  (13.4.1, lu sur pub.dev le 30/11/2026) a été écarté avant tout ajout : son implantation Linux, `file_picker_linux` 2.0.5, dépend de
  `dbus` (>=0.7.13 <0.9.0), sous MPL-2.0 (§ 7.2). Le sélecteur de documents **du système** (`ACTION_OPEN_DOCUMENT`) est ouvert par le
  canal de `MainActivity.kt`, comme la position, le réseau et le son : il ne demande aucune autorisation de stockage.
- **SDK Android et Gradle** : non installés sur le poste de développement au 19/11/2026 ; leurs conditions seront lues à l'installation
  (§ 4, ligne « SDK Android »), aucune licence n'est acceptée pour le compte de la FNCT par Claude.

### 7.4 Dépendances transitives (`mobile/pubspec.lock`, 19/11/2026)

Relevées paquet par paquet sur pub.dev. Toutes permissives : BSD (2 ou 3 clauses), MIT, Apache-2.0, ISC. Aucune GPL, AGPL, LGPL ni MPL.

| Paquet | Version | Licence lue |
|---|---|---|
| `archive` | 4.7.1 | mit |
| `args` | 2.7.0 | bsd-3-clause |
| `async` | 2.13.1 | bsd-3-clause |
| `boolean_selector` | 2.1.2 | bsd-3-clause |
| `characters` | 1.4.1 | bsd-3-clause |
| `clock` | 1.1.3 | apache-2.0 |
| `code_assets` | 2.2.0 | bsd-3-clause |
| `collection` | 1.19.1 | bsd-3-clause |
| `cross_file` | 0.3.5+5 | bsd-3-clause |
| `cupertino_ui` | 1.1.7 | bsd-3-clause |
| `dart_earcut` | 1.2.0 | isc et mit |
| `dart_polylabel2` | 1.0.0 | isc et bsd-3-clause |
| `fake_async` | 1.3.3 | apache-2.0 |
| `ffi` | 2.2.0 | bsd-3-clause |
| `ffi_leak_tracker` | 0.1.2 | bsd-3-clause |
| `file` | 7.0.1 | bsd-3-clause |
| `file_selector_linux` | 0.9.4+1 | bsd-3-clause |
| `file_selector_macos` | 0.9.5+2 | bsd-3-clause |
| `file_selector_platform_interface` | 2.7.0 | bsd-3-clause |
| `file_selector_windows` | 0.9.3+6 | bsd-3-clause |
| `fixnum` | 1.1.1 | bsd-3-clause |
| `flutter_plugin_android_lifecycle` | 2.0.35 | bsd-3-clause |
| `flutter_secure_storage_darwin` | 0.4.3 | bsd-3-clause |
| `flutter_secure_storage_linux` | 3.0.3 | bsd-3-clause |
| `flutter_secure_storage_platform_interface` | 2.1.1 | bsd-3-clause |
| `flutter_secure_storage_web` | 2.1.1 | bsd-3-clause |
| `flutter_secure_storage_windows` | 4.2.2 | bsd-3-clause |
| `flutter_web_plugins` | 0.0.0 | SDK Flutter |
| `glob` | 2.2.0 | bsd-3-clause |
| `hooks` | 2.2.0 | bsd-3-clause |
| `http_parser` | 4.1.2 | bsd-3-clause |
| `image_picker_android` | 0.8.13+25 | apache-2.0 et bsd-3-clause |
| `image_picker_for_web` | 3.1.1 | bsd-3-clause |
| `image_picker_ios` | 0.8.13+15 | apache-2.0 et bsd-3-clause |
| `image_picker_linux` | 0.2.2 | bsd-3-clause |
| `image_picker_macos` | 0.2.2+1 | bsd-3-clause |
| `image_picker_platform_interface` | 2.11.2 | bsd-3-clause |
| `image_picker_windows` | 0.2.2 | bsd-3-clause |
| `jni` | 1.2.0 | bsd-3-clause |
| `jni_flutter` | 1.1.0 | bsd-3-clause |
| `jni_util` | 1.0.0 | bsd-3-clause |
| `leak_tracker` | 11.0.2 | bsd-3-clause |
| `leak_tracker_flutter_testing` | 3.0.10 | bsd-3-clause |
| `leak_tracker_testing` | 3.0.2 | bsd-3-clause |
| `lints` | 6.1.0 | bsd-3-clause |
| `listen` | 1.0.1 | bsd-3-clause |
| `logging` | 1.3.0 | bsd-3-clause |
| `matcher` | 0.12.20 | bsd-3-clause |
| `material_color_utilities` | 0.13.0 | apache-2.0 |
| `meta` | 1.19.0 | bsd-3-clause |
| `mgrs_dart` | 3.0.0 | mit |
| `mime` | 2.1.0 | bsd-3-clause |
| `native_toolchain_c` | 0.19.6 | bsd-3-clause |
| `objective_c` | 9.6.4 | bsd-3-clause |
| `package_config` | 3.0.0 | bsd-3-clause |
| `path_provider_android` | 2.3.1 | bsd-3-clause |
| `path_provider_foundation` | 2.6.0 | bsd-3-clause |
| `path_provider_linux` | 2.2.2 | bsd-3-clause |
| `path_provider_platform_interface` | 2.1.3 | bsd-3-clause |
| `path_provider_windows` | 2.3.0 | bsd-3-clause |
| `platform` | 3.2.0 | bsd-3-clause |
| `plugin_platform_interface` | 2.1.8 | bsd-3-clause |
| `posix` | 6.5.4 | mit |
| `process` | 5.0.6 | bsd-3-clause |
| `proj4dart` | 3.0.0 | mit |
| `pub_semver` | 2.2.1 | bsd-3-clause |
| `record_use` | 1.1.1 | bsd-3-clause |
| `simple_sparse_list` | 0.1.4 | bsd-3-clause |
| `sky_engine` | 0.0.0 | SDK Flutter |
| `source_span` | 1.10.2 | bsd-3-clause |
| `sqflite_android` | 2.4.6 | bsd-2-clause |
| `sqflite_common` | 2.5.17 | bsd-2-clause |
| `sqflite_darwin` | 2.4.6 | bsd-2-clause |
| `sqflite_platform_interface` | 2.4.4 | bsd-2-clause |
| `sqlite3` | 3.9.1 | mit |
| `stack_trace` | 1.12.2 | bsd-3-clause |
| `stream_channel` | 2.1.4 | bsd-3-clause |
| `string_scanner` | 1.4.1 | bsd-3-clause |
| `synchronized` | 3.6.1+1 | mit |
| `term_glyph` | 1.2.2 | bsd-3-clause |
| `test_api` | 0.7.14 | bsd-3-clause |
| `typed_data` | 1.4.0 | bsd-3-clause |
| `unicode` | 1.1.9 | bsd-3-clause |
| `vector_math` | 2.4.3 | bsd-3-clause |
| `vm_service` | 15.4.0 | bsd-3-clause |
| `web` | 1.1.2 | bsd-3-clause |
| `win32` | 6.4.0 | bsd-3-clause |
| `wkt_parser` | 2.0.0 | mit |
| `xdg_directories` | 1.1.0 | bsd-3-clause |
| `yaml` | 3.1.4 | mit |
