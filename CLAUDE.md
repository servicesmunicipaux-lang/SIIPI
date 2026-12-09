# CLAUDE.md — mémoire de travail du projet SIIPI

Ce fichier est lu au début de chaque session. Il contient ce qu'il faut savoir
**avant** de toucher au code : les commandes, les conventions, et les cinq
règles qu'on ne discute pas.

> **Système d'Information Intelligent pour la Propreté Intercommunale**
> Fédération Nationale des Communes Tunisiennes — 350 communes.
> Propriété intellectuelle : FNCT. Hébergement : Tunisie. Données personnelles :
> voir « Références légales » au §2.

**Décisions tranchées :** `docs/specs_metier/DECISIONS_2026-10-16.md` (mobile, SMS et courriel, OTP, modèles 16.2, mutualisation D-1 à D-7) et `docs/specs_metier/DECISIONS_2026-10-20.md` (versions fantômes, bases d'essai, SMTP, chantier P de mise en production, populations, noms arabes, matrice des densités 17.2, connecteur GPS 17.4 — avec l'ordre de travail) et `docs/specs_metier/DECISIONS_2026-11-04.md` (jalon G, indicateurs ODD et radar, WaCT et WABI reportés) et `docs/specs_metier/DECISIONS_2026-11-12.md` (jalon F : la feuille de route du 12 novembre remplace la spécification du 2 novembre ; sept points à trancher en F0). Elles priment sur les valeurs par défaut et les questions ouvertes des spécifications.

**Où reprendre :** `FEUILLE_DE_ROUTE.md` § 0 donne l'ordre des jalons (S0, puis v0.16 → v0.19), ce qui
est prêt et ce qui bloque. Les pièces métier sont dans `docs/specs_metier/` (lire `SPEC_v0.16.md`).

**Consigne de reprise (30/09/2026, nuit).** La recette terrain est différée : elle reste
l'objectif de clôture d'une version mais ne bloque plus l'ouverture des jalons
suivants. Les lots 17.1, 17.3 et 17.5 peuvent avancer en parallèle de R1 ; 17.2 et
17.4 restent suspendus à leurs préalables externes. Ordre : S0, S1 (jumeau
numérique), jalon 11. **S0 est fait (v0.15.2, v0.15.3 ; la carte du conseiller SIG en v0.15.43). S1 est fait (v0.15.4), 16.1 aussi (v0.15.5), et la mécanique de
16.2 (v0.15.6, numérotation scellée), et ses gabarits imprimables depuis la v0.15.46, « modèle provisoire »
jusqu'à leur validation par un chef de dépôt (décision du 16/10/2026). 16.3 est fait (v0.15.7 : carnet de bord, bons de carburant, quota, L/100 km), 16.4
aussi (v0.15.8 : dossier de déclassement, seuil de 80 % affiché, rapport de rendement, circuit
d'autorisation). Le jalon 11 est développé ; ses gabarits attendent la validation du chef de dépôt pendant la recette.
Au jalon 12, 17.3 est fait (v0.15.9 : paramètres nationaux datés, redevance ANGeD au taux de la
date de la pesée), 17.1 aussi (v0.15.10 : population permanente et de saison, production
théorique), 17.5 aussi (v0.15.11 : rejeu du coût complet d'un bureau d'études, écarts E1 à E8 ;
le fichier réel de M'hamdia reste hors du dépôt public). Restent 17.2 et 17.4, suspendus.
Au jalon 13, 18.1 est fait (v0.15.13 : registre communal des acteurs informels, derrière le
paramètre national `cadre_secteur_informel_actif`, inactif ; v0.15.14 : l'écran n'apparaît pas tant
que le cadre n'est pas en vigueur) ; 18.2 et 18.3 attendaient l'article 13 : ils se développent sans
l'attendre depuis le 28/10/2026 (v0.15.83 à v0.15.85). v0.15.15 : en production, le mot de passe public
des comptes de démonstration n'ouvre aucun compte (`src/motDePassePublic.ts`). v0.15.16 : la recette R1
est préparée (`docs/recette/`, commande `recette:etat`) ; elle attend la commune. v0.15.17 : les
campagnes n'empruntent plus de compte de démonstration pour écrire dans Dar Chaabane (JC-001).
v0.15.18 : `fichiers` ne saute plus sa partie citoyen en silence (JC-003). v0.15.19 : audit de
tous les blocs conditionnels des campagnes, 4 sautaient des contrôles, corrigés (JC-004) ; outil
`scripts/skills/audit-blocs.py`. Le jalon 14 (mutualisation) est spécifié, pas ouvert :
`docs/specs_metier/SPEC_v0.19_mutualisation.md`, à valider par la FNCT (D-1 à D-7). v0.15.21 :
D-FNCT-1 tranchée — le citoyen trouve sa commune par sa position, ou par gouvernorat puis commune.
v0.15.22 : D-FNCT-3 tranchée — Zarzouna rattachée à Bizerte (retirée, jamais effacée), El Hchachna
créée ; une commune retirée disparaît de toute l'API par la politique de lecture de `communes`.
v0.15.23 : D-FNCT-4 tranchée — à 36 mois, une photo est compressée, l'original part dans l'archive
froide (volume `siipi_archive_froide`, gardé sans limite) ; la FNCT en demande la restauration.
v0.15.24 : D-FNCT-5 tranchée — la base retient sa nature (développement, formation, production ;
`src/instance.ts`, migration 067) ; comptes de démonstration refusés en production ; un mot de passe
provisoire n'ouvre que son remplacement. Une campagne ne démarre jamais une API de production ou de
formation sur la base des tests : elle la rendrait définitivement telle (`tests/outils/instance_essai.sh`).
v0.15.25 : refonte, lot 1 — barème, note, classement et fiche d'évaluation retirés (migration 068) ; la commune
déclare (`declarations_indicateurs`), la valeur vaut dès son enregistrement, la FNCT la commente.
v0.15.26 : refonte, lot 2a — porteur d'un projet, PCGD et caractérisation des déchets (migration 069) ;
`app.caracterisation_retenue()` rend la source la plus précise, avec son origine, ou rien ; premiers
formulaires du registre `web/src/composants/ajout/`. v0.15.27 : refonte, lot 2b — catalogue « + Ajouter »
(en-tête du portail, bouton flottant sur téléphone) ; les formulaires de création vivent dans le registre,
un par type, et chaque écran ouvre le même (`npm run lint` le vérifie). v0.15.28 : refonte, lot 3a — les
indicateurs dans le temps (migration 070) : un seul calcul pour toute période (`app.mesures_kpi` devient une
enveloppe), `app.serie_indicateur` (un mois sans donnée est un trou), `app.manques_indicateur` (les dépendances
sont une donnée du catalogue), repère du gouvernorat dès 5 communes. v0.15.29 : refonte, lot 3b — l'écran
Indicateurs en cartes (petite courbe de 12 mois, migration 071 : `app.series_commune`) et panneau (graphique
Recharts, tableau exportable, formule FR/AR, repère) ; « il manque » ouvre sur place le formulaire du registre,
la déclaration ou le paramètre de la commune. v0.15.30 : refonte, lot 4a — le tableau national (migration 072) :
une saisie est le fait de la commune elle-même (`app._saisies_communales`, jamais la FNCT), déploiement mois par
mois (`/observatoire/activite`), tonnages estimé / déclaré / mesuré / pesé jamais additionnés, répartition d'un
indicateur avec « N communes sur M » et sans rang, contours des gouvernorats. v0.15.31 : lot 4b — la synthèse nationale s'ouvre sur le suivi du déploiement ; « Répartition » donne la carte des gouvernorats, le graphique alphabétique et le détail par commune, triable. v0.15.32 : lot 5 — « Ma commune dans SIIPI » (migration 073, `app.completude_commune`) : chaque donnée de référence et chaque registre du mois, présent ou à ajouter, avec son formulaire et les indicateurs qu'il débloque ; ni total, ni pourcentage, ni liste « toutes communes ». Le choix du formulaire qui complète une donnée vit dans un seul composant (`web/src/composants/kpi/LigneACompleter.tsx`). La refonte est close. v0.15.33 : WaPla, lot W1a — le moteur réécrit en mode fidèle (`backend/src/wapla/moteur.ts`, fonction pure, sans base) : il reproduit l'outil UNIDO défauts compris, vecteurs de l'annexe retrouvés, aucun écart avec le témoin `tests/wapla_attendus.py` sur 213 jeux ; réutilisation confirmée par l'UNIDO le 13/10/2026. v0.15.34 : W1b — le mode corrigé, par défaut (D1 à D10 corrigés ; D7 tranché le 14/10/2026 : méthane sans les résidus, curseur de dégradation séparé) ; masse conservée, chaque écart avec le mode fidèle expliqué par un défaut nommé, témoin d'accord dans douze réglages. v0.15.35 : W2a — le schéma `wapla` (migration 074) : les références tunisiennes (climat par gouvernorat, tenues par la FNCT, datées, retirées jamais effacées) et l'amorce `wapla.amorce_commune` (ce que SIIPI propose pour chaque entrée, avec sa provenance, ou ce qui manque ; droits de l'appelant). SIIPI ne dépend jamais de `wapla` : pg_depend, et le schéma supprimé le temps d'une transaction, les chiffres de SIIPI ne bougent pas. v0.15.36 : W2b — les bilans WaPla (migration 075) : un par commune et par exercice, nés de l'amorce, complétés par la commune, calculés par le moteur corrigé dans l'API, le résultat gardé avec sa version ; niveau de fiabilité (clés traitées avant le calcul ; une clé par défaut → illustratif, que la FNCT ne voit pas ; seuil de la FNCT sur 17 entrées comptées) ; une saisie rend le résultat caduc. Pas de journal d'audit de SIIPI sur la couche : une saisie WaPla ne compte pas comme activité dans SIIPI. v0.15.37 : W3 — l'écran « Bilan de planification (WaPla) » du pôle Pilotage (`web/src/composants/wapla/`) : ouverture d'un exercice depuis l'amorce, entrées de planification avec leur provenance et ce que SIIPI ne tient pas, calcul, niveau de fiabilité et son bandeau, diagramme de Sankey, GES (potentiel engagé), uPOPs, coûts, export Excel/CSV (`GET /wapla/bilans/{id}/export` : méthode, toutes les entrées et leur provenance, résultats). v0.15.38 : W4a — les scénarios (migration 076) : copie d'un bilan calculé, hypothèses de la commune, comparaison au statu quo (décharge, brûlage, GES, uPOPs, écart de coût de ce que le scénario ajoute), figement tenu par la base (`src/wapla/comparaison.ts`, fonction pure). v0.15.39 : W4b — les écrans des scénarios (`ScenarioWapla.tsx`) : création depuis un bilan calculé, hypothèses (dont les coûts d'un procédé ajouté), tableau côte à côte avec le statu quo et écart signé, figement. v0.15.40 : W5 — les agrégats nationaux (migration 077, `GET /wapla/agregats`, FNCT seule) : par gouvernorat et par district, les seuls bilans calculés et étayés d'une commune réelle (`wapla.bilans_agregeables` tient la règle), « N sur M communes », null et jamais 0 sans bilan étayé, aucun rang ni ligne par commune, ordre alphabétique. W0 est acté le 20/10/2026 en validation par lecture croisée, pas en rejeu contre exécution : le moteur et un port Python indépendant (`tests/wapla_attendus.py`), tous deux écrits d'après `server.r`, concordent sur 213 jeux ; des vecteurs officiels, s'ils apparaissent, entreront dans la campagne `wapla-moteur` (format : `docs/specs_metier/sources/wapla/W0_fiche_rejeu.md`). Le climat WaPla est une référence par gouvernorat, saisie par la FNCT à partir des normales OMM 1991-2020 de la NOAA, stationnaire ou estimée depuis la station la plus proche, en surcharge facultative par la commune ; son chargement est en place depuis la v0.15.59 (`npm run seed:normales-climat`) ; depuis la v0.15.60, les 27 feuilles NOAA, leur manifeste et la correspondance sont dans `backend/seed/data/`, et le chargement entre dans l'ordre de référence. v0.15.41 : D-FNCT-2 tranchée — les cinq districts du décret n° 2023-589 du 21 septembre 2023 (migration 078, dans les tables de 050 : `districts_fnct`, `gouvernorats_district`), avec leur source ; la FNCT les redéfinit dans *Paramètres nationaux*, en citant sa source, sans laisser de gouvernorat sans district. Aucun nom de gouvernorat dans le code (campagne `districts`, `web/scripts/verifier-gouvernorats.mjs`). v0.15.42 : D-FNCT-4 reconfirmée le 16/10/2026 — originaux gardés sans limite dans l'archive froide ; `purge-media` travaille sur une base, une API (port 4005), un volume et une archive jetables, et y laisse partir le passage mensuel pour de bon. v0.15.43 : la carte du conseiller SIG (S0) — un seul sélecteur de fonds pour toutes les cartes (`composants/carte/FondsDeCarte.tsx` : plan OpenStreetMap, satellite Esri, jamais de tuiles Google), l'écran *Carte des communes* de l'observatoire (`GET /observatoire/carte-communes` : superficie sur l'ellipsoïde, population avec sa provenance, null jamais 0) ; les écarts entre le fichier du conseiller et le référentiel sont constatés dans `docs/specs_metier/sources/sig/`, rien n'est corrigé. v0.15.44 : B5.5.4 — les indicateurs de communication (migration 079, `app.indicateurs_communication`, `GET /communication/indicateurs`, onglet *Indicateurs* de l'écran Communication) : volumes, délai de décision sur un point proposé, taux de livraison, de lecture, de portée, de validation et de participation ; que des totaux, un taux sans dénominateur est null. v0.15.45 : C2.2 — l'import des fichiers de limites (`POST /decoupage/lire-fichier`, `services/fichierGeo.ts`, `services/zip.ts`) : Shapefile en zip, KML, KMZ, GeoJSON, ramenés en WGS 84 par PostGIS ; une projection inconnue est refusée en la nommant, jamais devinée ; rien n'est enregistré par la lecture. v0.15.46 : 16.2 — les gabarits des quatre documents scellés (`src/documents/gabarits.ts`, contrat du contenu vérifié à l'émission ; `impression.ts`, page A4 bilingue, bandeau « modèle provisoire », empreinte du contenu), `GET /documents/gabarits`, `GET /documents/{id}/impression`, écran *Documents* (registre, impression, annulation, trous) et formulaire unique `ajout/FormulaireDocument.tsx` ; noms arabes des gouvernorats en base (migration 080). v0.15.47 : le courriel (décision du 16/10/2026, « courriel d'abord ») — un serveur SMTP désigné par l'exploitant (`SMTP_*`, `services/courriel.ts`), rien ne part sans lui et c'est dit ; le mot de passe provisoire part à son titulaire et sort alors de la réponse ; les notifications partent par courriel aux seuls citoyens qui l'ont demandé, type par type (migration 081 : une préférence absente vaut « désactivé »), consignées sur le canal `email`, comptées à part du push ; état et essai pour la FNCT (`GET /courriel/etat`, `POST /courriel/essai`, jamais le mot de passe du serveur). v0.15.48 : JC-005 corrigée — la campagne `citoyen` ne touche plus qu'à son citoyen d'essai ; un citoyen témoin domicilié et l'empreinte de tous les autres prouvent en partant qu'elle les a laissés tels quels. v0.15.49 : JC-006 corrigée — un corps illisible reçoit 400, 413 ou 415 avec ce qu'il faut corriger, jamais 500 ; le journal des requêtes passe avant les lecteurs de corps (campagne `corps-illisibles`). v0.15.50 : JC-009 corrigée — la campagne `citoyen` travaille dans sa commune de test avec un directeur temporaire, et prouve, pendant qu'elle a ses lignes en base puis en partant, qu'aucune annonce, aucun secteur, aucun circuit, aucune version de découpage ni aucun signalement n'a bougé ailleurs ; elle laissait une fausse « version 1 » dans l'historique du découpage de Houmt Souk. v0.15.51 : JC-010 corrigée — `suppression` et `decoupage` font leurs corrections de la FNCT dans des communes de test ; `tests/outils/communes_reelles.sh` prouve que secteurs, versions et limites des communes réelles n'ont pas bougé ; inventaire des versions fantômes : seule la pile d'essai en portait. v0.15.52 : JC-012 corrigée, JC-011 en partie (lot A) — `cloisonnement`, `audit`, `notifications`, `notifications-citoyen` et `kpi-sources` travaillent dans leurs communes de test avec des comptes temporaires (`tests/outils/comptes_temporaires.sh`) ; `tests/outils/base_reelle.sh` prouve qu'aucune ligne d'une commune réelle n'a bougé (66 tables, fiches des communes). v0.15.53 : JC-011, lot B — douze autres campagnes quittent « le premier directeur de la base » ; `tests/outils/communes_essai.sh` pose les communes de test et efface tout ce qu'elles portent ; v0.15.54 : JC-011 corrigée (lot B2) — les douze dernières campagnes n'empruntent plus de compte ; la garde du lanceur (`tests/executer.sh`) refuse toute campagne qui choisit « le premier » compte d'un rôle. v0.15.55 : JC-014 corrigée — huit campagnes qui écrivaient avec des comptes de démonstration nommés (La Marsa, Sfax, Houmt Souk, Midoun) ou par une requête sur plusieurs lignes (Ajim, Houmt Souk) travaillent dans des communes de test ; la garde recolle une requête écrite sur plusieurs lignes. v0.15.56 : JC-013 corrigée — les six campagnes qui touchent une table nationale (paramètres nationaux et des indicateurs, réglages WaPla, districts) la rendent ligne entière, date et auteur compris (`tests/outils/tables_nationales.sh`). v0.15.57 : JC-015 corrigée — `module2` à `module6` éprouvent une copie du jeu de Dar Chaabane dans une commune de test (`tests/outils/copie_dar_chaabane.sh`) ; Dar Chaabane n'est que lue, son journal d'audit ne reçoit aucune ligne. v0.15.58 : les normales climatiques par gouvernorat (WaPla) — `npm run seed:normales-inm` charge les normales INM 1981-2010 (open data, licence OTL) dans `wapla.facteurs_reference`, versionnées par date d'effet, après avoir vérifié que le fichier couvre exactement les gouvernorats du référentiel ; un bilan sans climat n'est jamais « étayé » (campagne `normales-climat`). Le fichier officiel reste à déposer dans `backend/seed/data/`. v0.15.59 : la source devient les normales OMM 1991-2020 de la NOAA (27 stations) — `npm run seed:normales-climat` (qui remplace `seed:normales-inm`) lit les feuilles NOAA, contrôle leur empreinte contre un manifeste et la correspondance station → gouvernorat ; chaque normale porte sa période, sa méthode, ses stations, sa distance et son label stationnaire ou estimée (migration 082), et l'écran du bilan le dit (FR, AR) ; la distance d'une normale estimée est calculée au chargement (haversine, station → centre du gouvernorat), jamais recopiée. W0 acté en validation par lecture croisée. v0.15.60 : les normales réelles sont chargées — 27 feuilles NOAA (manifeste SHA-256, adresses NCEI), la correspondance des 24 gouvernorats (20 stationnaires ; Ariana, Ben Arous, Manouba estimées depuis Tunis-Carthage, Sousse depuis Monastir) ; `seed:normales-climat` dans l'ordre de référence ; la campagne `normales-climat` les recalcule par un témoin indépendant. v0.15.61 : jalon D (« prête à présenter », `docs/specs_metier/SPEC_D_pret_a_presenter.md`), lot D1 — le logo des communes (migration 083, table `logos_communes`, usage de fichier `logo_commune`) : la commune le dépose depuis son portail, la FNCT en secours depuis l'annuaire (un seul « Modifier » par commune : contacts, limites, logo ; v0.15.62 : l'annuaire et la carte des communes sont une seule entrée « Annuaire et carte », un clic sur la carte mène au portail, et « Modifier » gagne les coordonnées de la commune) ; il s'affiche en tête du portail (`composants/communal/BandeauCommune.tsx`, emblème aux initiales sans logo) ; un SVG n'est accepté que statique, refusé et jamais réécrit s'il porte un script ou un lien extérieur (`svgStatique`) ; le logo remplacé reste dans l'historique. v0.15.63 : D2 — l'accueil du portail (`GET /communes/{id}/accueil`, `composants/communal/Accueil.tsx`) : ce qui va bien (objectifs atteints, indicateurs calculés, registres du mois), ce qui demande une action (« À vérifier », indicateurs non renseignés avec « Ce qui manque », entretiens), le constat du jour ; une commune qui n'a rien saisi voit « Ma commune dans SIIPI », jamais un tableau de zéros ; ni total ni pourcentage (campagne `accueil`). v0.15.64 : D3a — l'écran Indicateurs reprend la hiérarchie d'un écran de chiffres (la valeur d'abord, la source en pastille avec icône et mot, une absence discrète, une tendance sans jugement) ; le kit `web/src/composants/ui/` (`ChiffreCle`, `Pastille`) est celui de D3b et D3c : la couleur ne porte jamais seule le sens. v0.15.65 : D3b — la synthèse nationale s'ouvre sur ses chiffres-clés, puis une carte du déploiement (`national/CarteDeploiement.tsx` : la part des communes qui saisissent ce mois-ci, gris = aucune pour l'instant, jamais classées) ; sans commune active, les réclamations sont « non renseignées », pas « 0 ». v0.15.66 : D3c — l'accueil du portail s'ouvre sur une bande de chiffres à retenir (des effectifs d'éléments, jamais un score), et regroupe les avis identiques de « À vérifier » (66 lignes devenues 7 avis) ; la carte d'entretiens n'apparaît que s'il y en a de dus. v0.15.67 : les avis de « À vérifier » sont rendus aussi en arabe par l'API (`services/avisAr.ts`, sans toucher aux fonctions SQL) ; **tout nouvel avis ajouté à une fonction `app.incoherences_*` doit recevoir son modèle arabe**, sans quoi la campagne `avis-ar` échoue. v0.15.68 : D4 — la bibliothèque nationale des données (migration 084 `app.bibliotheque_lignes()`, `GET /bibliotheque`, écran `national/BibliothequeDonnees.tsx`) : neuf éléments (PCGD, études et rapports, coût complet, caractérisation, population, pesées, circuits, points, réclamations), « N communes sur M », par territoire puis par commune ; **lecture seule, FNCT seule, aucun accès aux fichiers, aucun classement** ; un élément absent se dit en mots, jamais un zéro posé à sa place (campagne `bibliotheque`). v0.15.69 : chantier P, lot P1 — le lanceur des campagnes refuse une base ou une API qui n'est pas de développement (production ou formation ; nature illisible ou API injoignable : refus aussi ; code 5), avant toute campagne et sans dérogation (campagne `refus-production`). v0.15.70 : P2 — le service `sauvegarde` (`backend/exploitation/sauvegarde/`, `docker-compose.prod.yml`) : chaque nuit à 02:30 (Tunis), base et fichiers ensemble avec un manifeste (lignes de chaque table dans l'instantané du dump, empreinte de chaque fichier), chiffrés pour deux clés publiques `age` — jamais en clair, le serveur ne sait pas déchiffrer ; un échec écrit `dernier_echec.json` et ne touche jamais `derniere_reussite.json` ; rotation 7 dates, 4 dimanches, 12 premiers du mois ; copie hors serveur par rclone, jamais en miroir ; archive froide envoyée original par original, une fois, jamais effacée (campagne `sauvegarde`). v0.15.71 : P3 — `restaurer.sh` (même image) : jamais par-dessus une base ou des fichiers, clé privée lue depuis son support, nature de la base gardée, rôle `siipi_app` recréé ; vérification contre le manifeste (chaque table, chaque fichier), rapport des écarts, et rien laissé à moitié en cas d'échec ; la base des campagnes est restaurée à part sans écart (campagne `restauration`). Les empreintes et les comptes passent par des fichiers, jamais par des arguments (la sauvegarde échouait au-delà de quelques centaines de fichiers). v0.15.72 : P4 — le service `frontal` (Caddy 2.11, image `web/Dockerfile`, configuration `backend/exploitation/frontal/Caddyfile`) : front à `/`, API à `/api`, une seule origine, certificat par `SIIPI_TLS` (Let's Encrypt, DSI ou `internal`), HTTP → HTTPS, HSTS ; seuls 80 et 443 sont publiés (`scripts/skills/ports-production.sh`) ; **derrière le proxy, `TRUST_PROXY=1`**, sinon la limite des tentatives de connexion serait celle de tout le pays — `true` est refusé (campagne `proxy-https`). Le compose de production passe enfin `SIIPI_SECRET_IDENTITES` à l'API. v0.15.73 : P5 — le service `surveillance` (`backend/exploitation/surveillance/`), à part de l'API : toutes les 5 minutes l'API, le site, le certificat, la sauvegarde, sa copie, le disque ; **alerte par courriel au changement d'état seulement** (en panne, puis rétabli) ; `GET /supervision/etat` et l'écran « État de l'exploitation » (FNCT) lisent son constat, **dit périmé** au-delà de trois intervalles (campagne `supervision`). v0.15.74 : P6, le chantier P est clos — `backend/exploitation/deploiement/` : `verifier_env.sh` (le `.env` lu, jamais exécuté), `installer.sh` (**base neuve seulement**, fixée « production » avant tout chargement, **référentiels seuls**, images étiquetées par version), `mettre_a_jour.sh` (maintenance, sauvegarde, **copie de la base dans PostgreSQL**, **retour arrière automatique** avant la réouverture), `revenir.sh` (la base remplacée est renommée, jamais effacée) ; `essai_bout_en_bout.sh` les joue sur une pile jetable, hors de `npm test` ; procédures dans `docs/exploitation/`. **Le seed ne charge que le référentiel sur une base de production** (campagne `installation-garde`). v0.15.75 : 17.4a — le connecteur GPS générique (migration 085, `services/gps.ts`, `/gps/…`) : **paramétré, pas programmé** (correspondance des champs JSON) ; pull à la cadence ou webhook **signé HMAC** ; le jeton **chiffré par l'API** (`SIIPI_SECRET_GPS`), jamais relu ; **engins seulement** ; une position sans engin, hors de Tunisie ou à **l'horodatage illisible** est signalée, jamais tracée ni datée « maintenant » ; une trace ne touche ni circuit ni point relevé (campagne `gps`). v0.15.76 : 17.4b — l'écran « Intégration GPS » (`composants/communal/IntegrationGps.tsx`, pôle Flotte ; FNCT en lecture seule) : l'état d'abord, le jeton en écriture seule, « Essayer » qui montre un horodatage illisible avec la valeur reçue, le format attendu et son exemple, le secret du webhook montré une fois, les boîtiers (`ajout/FormulaireBoitierGps.tsx`), les positions signalées, la carte. v0.15.77 : les noms arabes (D-NOMS-AR-1, migration 086) — 12 corrigés, 24 gardés, 8 en attente d'une source officielle (`docs/specs_metier/sources/sig/NOMS_ARABES_A_VALIDER.md`) ; **une correction de nom garde l'ancien** (`corrections_referentiel`, nature `nom_arabe`, et le journal d'audit) ; le seed porte les nouveaux noms (campagne `noms-arabes`). v0.15.78 : lot T — la typologie des engins (migration 087) : le guide TADAEEM est la référence métier (`docs/specs_metier/sources/GUIDE_TADAEEM_LECTURE.md` ; ses formules ne se citent pas en commentaire de code) ; `classes_engins`, national, en lecture seule ; `vehicules.classe_collecte` et `volume_provenance` ; **une classe n'est jamais déduite du type**, l'écran la propose ; pour un attelage, classe et volume sur la remorque, et `app.engin_de_travail()` **ne choisit jamais entre deux remorques** ; un volume hors plage est un avis, pas un refus (campagne `typologie-engins`). v0.15.79 : 17.2 — le moteur volumétrique (migration 088) : `densites_reference`, matrice nationale datée et sourcée (FNCT ; une valeur ne se réécrit pas) ; `app.tonnage_estime()` n'estime **que les voyages non pesés**, benne pleine, en fourchette, avec la densité du jour ; **le pesé est rendu à côté, jamais additionné** ; ce qui manque se dit (campagne `volumetrie`, témoin `tests/volumetrie_attendus.py`). v0.15.80 : lot K — les indicateurs du guide (migration 089) : taux de collecte **mesuré seulement si tous les voyages sont pesés**, **estimé seulement si aucun ne l'est**, jamais mêlés ; remplissage et collecte estimée en **fourchette** (`indicateurs_kpi.fourchette`, borne haute dans `detail.valeur_max`, jamais de point milieu ni de repère) ; couverture et points noirs mesurés, sinon déclarés ; un point noir résorbé reste daté (`resorbe_le`). **Les calculs de 070 vivent sous `app._mesures_kpi_periode_base`, `app._mesures_kpi_auto_periode_base` et `app._source_tenue_base`** : une réécriture vise le `_base` (campagne `indicateurs-guide`). v0.15.81 : lot C — le coût de collecte (migration 090, `GET /cout-collecte`, écran *Coût de collecte* du pôle Pilotage) : par engin (avec sa remorque attelée) puis par circuit, **le réel d'abord** (pleins, interventions : une seule suffit, jamais remplacée par le ratio), le ratio ou le prix du guide à défaut, **dit tel** ; `vehicules.acquis_par_don` (non amorti) ; durée max(10 ans, âge) ; **aucun taux de charges, aucun forfait de frais généraux, aucun ratio de lubrifiants** ; frais indirects seulement d'une étude 17.5 ; `prix_gasoil` paramètre national daté, sans valeur posée ; total seulement si rien ne manque, coût à la tonne seulement sur un circuit entièrement pesé (campagne `cout-collecte`). v0.15.82 : la préparation de R1 (décisions R1-a à R1-d du 26/10/2026, `docs/recette/R1_DAR_CHAABANE.md`) — **instance de production neuve**, Dar Chaâbane ou une commune qui part de zéro ; `POST /personnel/import` (Nom, Prénom, Fonction, Statut ; **un fichier qui porte un salaire, un CIN, une donnée de santé, une adresse, un téléphone ou une case de huit chiffres est refusé en entier**, `services/importPersonnel.ts`) ; l'effectif et la masse salariale se saisissent (*Personnel* → *Coût du service*), et `PUT /personnel/effectifs` garde un champ absent ; `charger:dar-chaabane:prod` ne crée **aucun agent fictif** en production et y refuse les exemples (`seed/gardeProduction.ts`) ; `recette:etat` dit le geste de chaque registre vide (campagne `preparation-recette`). v0.15.83 : lot I1 — 18.2 et 18.3 se développent sans attendre l'article 13 (décision du 28/10/2026) ; **toute règle légale du projet est un paramètre national daté, jamais du code** (migration 091) : durées du secteur informel (entières, provisoires), **date de départ de la période transitoire sans valeur** (`app.periode_transitoire` ne calcule aucune échéance sans elle), pièces exigées et étapes d'accompagnement en listes datées (`elements_listes_nationales`, `app.liste_nationale(liste, date)` : un élément se **ferme** quand le texte change, se **retire** s'il était faux) ; l'interrupteur reste éteint en production (campagne `informel-parametres`). v0.15.84 : lot I2 — la carte de pré-collecteur (migration 092, `/cartes-precollecteur`, section *Cartes* de l'écran *Acteurs informels*) : **elle naît d'un accord, jamais d'une saisie** (`app.accorder_carte` vérifie et émet, dans une transaction, le document scellé `carte_precollecteur`, `CP-…` ; la route générique `POST /documents` ne l'émet pas) ; pièces = **liste du jour de la demande**, validité = **durée du jour de la décision** (sans elle, pas de carte) ; un renouvellement commence le lendemain de la carte en cours ; **aucun nom scellé** — un champ de gabarit `imprimeSeulement` s'ajoute à l'impression, pour le seul directeur, lecture journalisée ; aucune colonne de paiement (campagne `carte-precollecteur`). v0.15.85 : lot I3 — la période transitoire (migration 093, `/periode-transitoire`, sections de l'écran *Acteurs informels*, entrée *Secteur informel* de l'observatoire) : étapes d'accompagnement sur la **liste nationale du jour de l'étape** ; **SIIPI n'agrée pas** — il enregistre l'agrément délivré, et signale son échéance (60 jours) et l'écart avec la durée en vigueur ; **sans date de départ, aucun état ni aucun avis de période** (les avis d'agrément n'en dépendent pas) ; « à régulariser » est un avertissement, **jamais un blocage** ; bilan de la conversion **déclaré, jamais additionné au pesé** (redevance au taux du jour de la livraison, voyages au voyage pesé du même mois) ; la vue nationale n'affiche **aucun compte de 1 à 4 acteurs**, ses tonnes **par mois clos de commune non masquée** seulement (jamais le mois en cours), aucun rang, et le bilan d'une commune lu par la FNCT masque un mois de moins de 5 acteurs — la FNCT lit par ailleurs, commune par commune, la situation pseudonyme de chaque acteur, comme le registre de 18.1 ; une situation rejouée à une date applique les règles de cette date aux faits datés d'avant, tels qu'inscrits aujourd'hui (campagne `periode-transitoire`, témoin `periode_transitoire_attendus.py`). 18.2 et 18.3 sont faits. v0.15.86 : `PATCH /trucks/{id}/position` prend le périmètre de la seule RLS de `vehicules` (rattachements compris, 404 hors périmètre ; le contrôle sur le rattachement principal ne refusait que des comptes légitimes), refuse une position hors de Tunisie et des valeurs hors bornes ; **les champs télématiques ignorés par l'audit n'y sont plus jamais écrits**, même quand la ligne est journalisée pour un autre champ (migration 094, campagne `position-engins`). v0.15.87 : le même retrait sur les réclamations et les secteurs — **aucune route ne compare plus `req.user.communeId` au périmètre d'une ligne**, la RLS le tient ; un prestataire sous contrat avec une seconde commune y est affectable (`app.prestataires_de_commune`, migration 095), et **un contrat échu ne donne plus rien** (réclamations, secteurs et leurs engins passent par `app.mes_communes()`) ; `app.mes_communes()` borne un rattachement au **jour de Tunis** (campagne `rattachements-secondaires`, éprouvée sous UTC−12 et UTC+14). v0.15.88 : **un contrat échu ne donne plus ses circuits** — circuits, points, constats, déclarations, confrontation, performance, et l'auteur d'un incident ou d'un fichier ne le garde que dans son périmètre ; **un incident est de la commune de son circuit** (migration 096, campagne `circuits-fin-de-contrat`). v0.15.89 : le lot « Indicateurs ODD et radar » (décisions du 04/11/2026, § 3 ; migration 097) — famille `odd` (axe 3, « Indicateurs ODD », jamais « WaCT ») ; `ODD_11_6_1_A` calculé : le pesé (tous les voyages pesés, comme `TAUX_COLLECTE`, qui ne change pas) sur le gisement ménager **plus le gisement assimilé**, estimé par le **paramètre national daté `part_assimiles_proxy`** (30 %, jamais facturé) — **toujours « estimé »** avant le jalon G ; `ODD_12_3_1_B` en **approximation** (production × part organique de la caractérisation retenue), qu'**une déclaration de l'année remplace** (la règle vit dans `app._mesures_odd_auto_periode`) ; trois ODD déclarables ; **`indicateurs_kpi.exige_source`** : la base refuse une déclaration ODD sans **source** ni **date d'étude** passée (`declarations_indicateurs.source`, `date_reference`) ; chaque terme garde sa provenance dans `detail` ; **radar de complétude par commune** (`completude` de `/kpi/5-axes` : renseignés parmi applicables, un « sans objet » sort du compte), sans chiffre global ni comparaison ni radar national (campagne `indicateurs-odd`, témoin `odd_attendus.py`). v0.15.90 : jalon G, lot G1 (migration 098) — trois **listes nationales datées** s'ajoutent à celles de 091 (`elements_listes_nationales`) : catégories d'activité (avec leurs **unités d'échelle WaCT**, liste de départ provisoire), flux assimilés (marqueur **dangereux**), base légale (date de publication au JORT, depuis 1956 ; **un texte peut s'inscrire sans date d'application** : il est « en attente », jamais en vigueur, et sa date se fixe **une fois, avec sa pièce**) ; aucun flux ni texte légal n'est inventé ; les **grilles tarifaires** (`grilles_tarifaires`, `lignes_grille`, `criteres_majoration`) : un projet se modifie, **une grille ne s'applique qu'approuvée** (`app.approuver_grille` : date passée, après l'arrêté, catégories en vigueur à la date d'effet, aucun chevauchement avec une autre grille approuvée ; **verrou de la grille puis de la commune**, et les lignes verrouillent la grille ; **la version lue** — le xmin de la grille, prise à l'ouverture du formulaire ou du panneau — accompagne le remplacement, l'approbation et le retrait, refusés en 409 si elle a changé), puis elle est **figée** — seule sa date de fin se fixe, une fois ; les lignes d'un projet se remplacent par `app.retirer_lignes_projet` ; le directeur écrit, la FNCT lit, un prestataire ne voit rien ; **aucun montant n'est calculé** (G6) (campagne `grilles-tarifaires`). v0.15.91 : jalon G, lot G2a — les établissements (migration 099, sur `commerces`) : catégorie de la **liste nationale du jour** et son unité d'échelle, **matricule fiscal unique dans la commune**, secteur, position en Tunisie, source figée ; **un établissement n'est jamais supprimé** (actif, fermé avec sa date et un motif, à vérifier ; réouverture avec motif ; `actif` devient une colonne calculée, et **un établissement « à vérifier » sort de M2-2 comme un fermé** ; une catégorie fermée ensuite reste la sienne ; la source n'a **aucune valeur par défaut**, « antérieur » est refusé à l'inscription) ; **doublons probables montrés, jamais fusionnés** (même nom normalisé ou moins de 5 m) ; l'identification sans matricule (`identites_commerces` : responsable, téléphone, **empreinte du CIN, jamais le CIN**) est fermée sans hébergement accrédité ni récépissé INPDP, lue par le seul directeur et consignée ; `/etablissements` : le directeur écrit, la FNCT lit, `/registres/commerces` en lecture seule (campagne `etablissements`). v0.15.92 : décision de la FNCT du 10/11/2026 — **« à vérifier » porte sur l'identité, pas sur la convention** : M2-2 compte un établissement « à vérifier » **sous convention** (cible : les actifs plus ces conventionnés ; un « à vérifier » sans convention reste hors de la cible, un fermé n'y est jamais), et son détail le dit (`sous_convention`, `dont_a_verifier` : « N sous convention, dont M à vérifier ») ; migration 100, sans donnée changée (campagne `kpi-sources`). v0.15.93 : **la cible de M2-2 est bornée à la période** (migration 101, JC-016) — une période ne connaît que les établissements **inscrits au plus tard à sa fin** (`created_at`, jour de Tunis) ; avant la première inscription, M2-2 n'a aucune ligne et la source `commerces` n'est pas tenue : « non renseigné », jamais « 0 mesuré », même sous une convention datée d'avant ; la fermeture n'est pas rejouée dans le passé (la table ne garde que le dernier statut) (campagne `kpi-sources`, éprouvée sur l'année en cours et sur 2022). v0.15.94 : jalon G, lot G2b — **l'import des établissements, liste TCL ou open data, tel que la commune le tient** (migration 102, `services/xlsx.ts`, `services/importEtablissements.ts`, `routes/importEtablissements.routes.ts`, monté **avant** le routeur des établissements) : CSV ou **.xlsx** (première feuille) ; **correspondance des colonnes proposée** (le modèle **gardé par commune et par type de fichier**, sinon les en-têtes usuels), corrigée par le directeur ; **aperçu recalculé à la validation, jamais repris de l'écran** ; même matricule → **rattaché, cases vides seulement** (différences montrées, jamais écrasées) ; même raison sociale ou < 5 m → **créé « à vérifier », le doublon nommé** ; ligne déjà importée du même fichier → inchangée, **liste corrigée : lignes sans matricule retrouvées** (raison sociale, activité, adresse ou < 5 m) ; **« aucune colonne » gardé dans le modèle** ; titre au-dessus des en-têtes reconnu, **numéro de ligne du tableur** gardé ; **validation rapprochée de nouveau sous verrou de la commune** ; **activité sans catégorie jamais devinée** (`correspondances_activites`, par commune) ; position sans précision écartée sauf précision déclarée ; **open data sans licence ni producteur refusé** ; journal `imports_etablissements` figé (campagne `import-etablissements`). v0.15.95 : jalon G, lot G4a — **les conventions de propreté** (migration 103, `routes/conventions.routes.ts`, écran *Conventions*) : brouillon → instruite → signée → résiliée, **« active » et « expirée » calculées d'après les dates** ; chaque geste est une **fonction de la base sous verrou, avec la version lue** ; l'instruction exige une **grille approuvée en vigueur au début et son tarif pour la catégorie**, des flux de la liste nationale **jamais dangereux**, aucun chevauchement ; **la signature émet le document scellé `convention_proprete` (CV-…)**, qui recopie la **base légale du jour** et ne s'annule pas (on résilie) ; **aucun montant** (G6) ; **la base légale est pré-remplie** (loi 96-41, Code de la fiscalité locale, LO 2018-29, DL 4/2026 sans date d'application), **l'abrogation est une donnée** (`abroge_par_code`, le code du texte abrogeant ; un texte réinscrit reste lié) ; M2-2 compte une convention **dès sa signature**, sur sa période effective (vue `conventions_comptees`) ; `/registres/conventions` en lecture seule (campagne `conventions`, outil `tests/outils/convention_signee.sh`). v0.15.96 : jalon G, lot G4b — **les avenants et le renouvellement** (migration 104) : **un avenant est une pièce de la convention signée** (`avenants_convention`), numéroté 1, 2, 3… **à sa signature, sans trou** ; il **ne change que les déchets couverts**, dont il donne la **liste complète** (lignes de `lignes_convention` à `avenant_id`), jamais l'établissement, les dates ni le tarif ; brouillon → instruit → signé, **sous verrou de la convention puis de l'avenant, avec la version lue**, date d'effet **après le dernier avenant signé** ; document scellé **`avenant_convention` (AV-…)**, qui ne s'annule pas (un nouvel avenant le corrige) ; **les termes à une date sont ceux du dernier avenant signé qui a pris effet, sinon d'origine, et rien hors de la période effective** (`app.termes_convention`, une seule définition) ; un conteneur retiré n'entre dans aucune ligne ni aucun document ; pas d'avenant sur une convention expirée ou en cours de renouvellement ; **le renouvellement est une convention nouvelle** (`convention_precedente_id`, un seul par convention, précédente signée et non résiliée) qui commence le lendemain de la fin, reprend les termes en vigueur à la fin **et nomme ce qu'elle ne reprend pas**, et s'instruit avec la grille de son début ; « à renouveler » (fin < 60 jours) est une pastille, pas une alerte ; M2-2 inchangé (campagne `avenants`). v0.15.97 : jalon G, lot G5a — **les dessertes et les levées** (migration 105, `routes/dessertes.routes.ts`, `routes/levees.routes.ts`, écran *Levées* du pôle Terrain, onglet *Levées* du prestataire) : **la desserte est datée** (établissement → point d'arrêt d'un circuit, une seule à la fois), **« desservi » se calcule**, sa **période effective** (`app.fin_desserte`) s'arrête au retrait du point ou du circuit et à la fin du circuit — **calculée, jamais réécrite** : la desserte est « à clôturer », la commune la clôt ; **toute levée naît par `app.enregistrer_levees`** : la commune saisit (validée d'emblée), le prestataire propose, l'export Kobo s'importe en propositions, la commune valide ou écarte avec motif, une levée validée **s'annule, ne s'efface jamais** ; **ce qu'une levée doit être tient en une fonction, `app._examiner_levee`** (desserte du jour, convention signée en vigueur, flux de ses termes ce jour-là, voyage du circuit ; convention, conteneur, desserte et point **déduits**, flux et voyage **jamais devinés**) ; **une levée par établissement, flux, jour et voyage** ; une clé rejouée avec le même contenu est « déjà reçue » ; **le prestataire ne lit jamais la table des levées** : sa feuille (`app.feuille_levees`), sans convention ni tarif, et **ce qui n'est pas sur sa feuille lui est introuvable** ; une levée que des changements ultérieurs mettent hors de ses règles est **« à revoir »** (`app.levee_a_revoir`), jamais corrigée ; l'import Kobo reconnaît l'établissement au **matricule ou à l'identifiant, jamais au nom**, refuse une **date et heure sans fuseau** et une date JJ/MM que la colonne ne prouve pas, lit le numéro de série Excel selon le **calendrier du classeur** ; la lecture des fichiers et la correspondance des colonnes vivent dans `services/tableur.ts` (campagnes `levees`, `import-levees`). v0.15.98 : jalon G, lot G5b — **les campagnes de pesée et les densités des assimilés** (migration 106, `routes/campagnesPesee.routes.ts`, écran *Campagnes de pesée* du pôle Terrain) : **une campagne générique**, d'établissements ou de ménages, brouillon → ouverte → close, **sans lien avec un circuit ni un engin** ; **une pesée** vise un établissement ou un ménage, et **fige la catégorie, l'unité et la valeur d'échelle du jour de sa saisie**, comparées à la clôture à **l'instantané pris à l'ouverture** (un import tardif ne masque pas un changement) ; **une pesée au-delà de 2 000 kg/m³ est refusée** (remplissage en %, pas en fraction) ; une clé rejouée n'est « déjà reçue » que **contenu entier égal** ; **les pesées d'un même jour s'additionnent** (une seule durée par jour) ; **le calcul est celui de la base, à la clôture, figé** (`app.calculer_campagne`) : kg/jour/unité d'échelle, poids d'une levée par volume de contenant, kg/m³, quartiles (`percentile_cont`), **seuil national daté `seuil_echantillon_pesee`** (10) figé, **chaque écarté avec sa raison** ; **ménages : un code posé par la base (M-001…), ni nom, ni adresse, ni secteur, ni texte libre ; la première pesée de chacun jamais comptée ; une tranche de moins de 5 ménages masquée ; la FNCT ne lit jamais un ménage**, mais ses effectifs, comptés par la base (`app.effectifs_campagne`), jamais un « 0 » posé par la RLS ; **les densités (kg/m³) sont à part de la grille**, de la commune ou du pays (FNCT), **ne se réécrivent pas**, se retirent avec motif, **la commune adopte celle de sa campagne au seuil atteint**, SIIPI n'en pose aucune ; **le tonnage estimé d'une convention** (volume des termes × densité, fourchette, tous flux confondus) **n'existe que si rien ne manque**, jamais facturé ni additionné à une pesée ; import Kobo des pesées (durée en jours OU en heures, nombre ambigu refusé) (campagne `campagnes-pesee`, témoin `pesees_attendus.py`). v0.15.99 : jalon G, lot G7a — **les manquements des établissements** (migration 107, `routes/constatsAssimiles.routes.ts`, écran *Manquements* du pôle Terrain) : un constat est **au nom de la commune** — aucune colonne d'auteur, **l'auteur de chaque geste n'est que dans le journal d'audit**, jamais rendu par une route ni affiché ; saisie au plus **`delai_saisie_constat_assimile` jours après les faits** (paramètre national daté, 30), sans valeur : refus ; un établissement fermé ne reçoit qu'un constat **daté d'avant sa fermeture**, et **les périodes de fermeture sont gardées datées** (`fermetures_commerces`, corrigées ou retirées avec motif et version, jamais effacées) ; constaté → levé → classé, annulé avec motif, **un historique de chaque geste que rien ne réécrit** ; photos (dix au plus, images, jamais publiques ni lues par un prestataire, jamais retirées une fois jointes) ; **une seule sanction valide**, par sa référence et sa date, **aucun montant** — elle s'annule avec motif, puis une nouvelle s'enregistre ; un champ libre qui porte huit chiffres ou plus est refusé (campagne `constats-assimiles`). v0.15.100 : jalon G, lot G7b — **le tableau de bord des assimilés** (migration 108, fonctions seulement : G7b lit, il n'écrit rien ; `routes/tableauAssimiles.routes.ts`, `GET /assimiles/tableau`, écran *Assimilés* du pôle Pilotage) : **lu dans une seule transaction `REPEATABLE READ READ ONLY`** (`withLectureCoherente` de `db.ts`), la date de référence est **le jour de Tunis donné par la base**, fin bornée à aujourd'hui **dans chaque fonction** ; recensés = actifs + à vérifier + fermés depuis (**périodes de fermeture datées**) ; **le compte de M2-2 réparti par catégorie** (`app.conventionnement_par_categorie`, même cible, la somme redonne M2-2), deux mots distincts (« conventionnés au JJ/MM », « sous convention pendant la période ») ; **levées prévues en septièmes entiers**, l'écart du mois au prorata **sans jugement**, le **verdict sur les seules semaines complètes** (`app._jours_levees`, une seule définition pour le tableau et l'avis), **le registre des levées jugé par mois et par semaine** (une levée de la commune, tout statut, datée au plus tard de la fin du mois, ou du lundi de la semaine jugée ; sinon réalisées « non renseignées » et aucun avis : un mois rend dans l'année ce qu'il rend seul ; `app._registre_levees_tenu`, `app.etat_levees`), le tableau des levées **compté jusqu'à la veille** (`levees_jusqu_au`, quand le tonnage compte jusqu'à aujourd'hui) ; tonnage estimé total **seulement si rien ne manque**, « aucune levée validée » jamais 0 t ; **gisement WaCT par catégorie, l'option nommée sur chaque ligne** (option 3 : ratio de la dernière campagne close au seuil **pour cette catégorie et cette unité**, un non compté dit ; option 2 : attend G3, **aucun ratio national inventé** ; option 1 : le proxy, **même expression que l'ODD 11.6.1, qui ne change pas**, avec ses termes réels, indépendant des pesées et du recensement, **jamais ajouté à une somme partielle**) ; manquements sans constat saisi « non renseignés » ; **quatre alertes** (`app.incoherences_assimiles`, domaines `conventions` et `levees`) — desservi sans convention (trois textes), sous la fréquence sur 4 semaines complètes, à instruire sans grille ou instruite dont la grille ne s'applique plus, expirée sans renouvellement toujours desservie ; « à renouveler » reste une pastille ; **`DOMAINES_ALERTE` est la seule liste des domaines** (contrat et préférences, treize domaines masquables) (campagne `tableau-assimiles`, témoin `tableau_assimiles_attendus.py`). v0.15.101 : jalon F, F1 — les formulaires de terrain dans SIIPI (migration 109) : un XLSForm se **téléverse**, se **contrôle sans rien enregistrer** (`POST /formulaires-terrain/controle` : chaque refus cite la feuille, la ligne et le message du cadrage F0 § 3) et se **convertit en une définition JSON**, seule forme que lit l'application, dont le format est un contrat (`docs/specs_metier/jalon_f/DEFINITION_FORMULAIRE.md`, `services/xlsform.ts`, lu par `services/xlsx.ts`) ; **versions numérotées** brouillon → publiée → retirée, **une version publiée ne se modifie plus** (déclencheur), une seule en service par formulaire ; fichier d'origine gardé sur le volume, **rangé par son empreinte** (`_formulaires_terrain/…`, la table `fichiers` exige une commune) ; un formulaire **national** (FNCT) s'affecte à toutes les communes ou à une liste, un formulaire **communal reste dans sa commune** et la FNCT le lit sans le modifier ; **bibliothèque des formulaires types** (« Collecte des données primaires », chargé par le seed avec le référentiel), copiés en formulaires à part ; `siipi_personnel` **réservée, jamais servie** ; écran *Formulaires de terrain* (pôle Terrain, et observatoire) avec l'aperçu tel que l'agent le verra (campagne `formulaires-terrain`). Le 16/11/2026, **le formulaire de la FNCT devient le formulaire de référence et le formulaire type, sans être modifié** (`docs/specs_metier/jalon_f/formulaire_reference/collecte_donnees_primaires_fnct.xlsx`, code `collecte_donnees_primaires` ; l'ancien type `releve_circuit` est retiré, jamais effacé) ; **le 26/11/2026, une décision écrite de Karim Larguech le modifie une fois : sa version 2 ajoute, dans la branche « Collecte depuis le terrain », `engin_terrain` (un engin de `engins.csv` filtré par `type_engin=${Type_d_engin}`)** — sans elle, cette branche ne désignait aucun engin et aucune trace ne pouvait y partir (point ouvert 1, variante B) ; la version 2 est le formulaire de référence et le formulaire type, la version 1 est gardée dans `formulaire_reference/archives/`, et le seed retire la version 1 d'une base qui la porte, avec son motif (v0.15.106) : SIIPI le lit tel quel — `settings` sans form_id (code donné ou nom du fichier), `choice_filter` sur une colonne de la liste, réglage du geotrace dans `default`, répétition des points repérée par son geopoint, **`engins.csv` servi depuis `siipi_engins`** (correspondance écrite dans `definition.fichiers`) ; **ce qui désigne une personne est NEUTRALISÉ, pas refusé** — métadonnées username, deviceid, phonenumber, audit, start-geopoint, `personnel_grp`, `personnel.csv` (jamais servi), « Nom et Prénom » et ce qui en dépend : gardé dans la définition, marqué (`neutralise`), jamais affiché, collecté ni envoyé, avec un avis qui nomme le point ouvert ; même lecture pour tout autre formulaire (`DEFINITION_FORMULAIRE.md` § 8). v0.15.102 : jalon F, F2 — l'API terrain et la zone de dépôt (migration 111, `routes/terrain.routes.ts`, contrat `docs/specs_metier/jalon_f/API_TERRAIN.md`, repris sans écart de route de celui que l'application supposait) : le rôle **`agent_terrain`**, créé par le directeur de sa commune, **hors de `app.can_read_commune()`**, et **`app.is_authenticated()` ne le compte plus** (les politiques « tout compte connecté » lui sont fermées) ; son jeton n'ouvre que `/terrain/…` et son mot de passe, **son compte est relu en base à chaque requête** (`app.terrain_commune()`) ; il télécharge les formulaires en service et les listes `siipi_engins`, `siipi_circuits`, `siipi_points` de sa commune (versionnées par empreinte, **aucun nom de chauffeur**), **jamais `siipi_personnel`** ; une collecte entière entre **en une transaction** dans sept tables `terrain_*` (FORCE RLS, comptées par aucun indicateur), **identifiants du téléphone, un renvoi « déjà reçu » ne crée rien** ; les médias par morceaux de 1 Mo avec reprise, **empreinte du téléphone vérifiée**, type lu dans les octets, **EXIF et métadonnées MP4/WebM retirés**, puis `fichiers` (usage `terrain`, **sans déposant**) ; **le déposant n'est porté que par la session, illisible par l'API, et aucune vue ni fonction ne le joint aux points de trace** ; une trace sans engin est refusée ; positions hors du journal d'audit (campagne `api-terrain`). Relecture (migration 112) : **une ligne du journal d'audit écrite par un agent de terrain n'a pas de compte, et `depose_par` n'y entre jamais** ; un compte déposant ne s'efface pas (RESTRICT) ; un renvoi au contenu différent est consigné (`terrain_renvois_differents`) ; le corps d'une collecte a son lecteur de 64 Mo. v0.15.103 : jalon F, F1b — l'éditeur simple de formulaires (migration 113, `services/xlsformEcriture.ts`, `composants/terrain/EditeurFormulaire.tsx`) : **l'éditeur n'a ni format ni contrôle à lui** — l'arbre qu'il construit est écrit en XLSForm par l'API puis **relu par le contrôle de F1** (`lireXlsForm`), la définition gardée est celle de ce contrôle et le classeur écrit est le fichier d'origine de la version ; types courants, groupes et groupes répétés, obligatoire et « afficher si » par des menus, **blocs trajet, tronçon, point et listes `siipi_engins`, `siipi_circuits`, `siipi_points` — jamais `siipi_personnel`** ; origine `editeur`, **un brouillon de l'éditeur se réenregistre** (définition et classeur ensemble), un brouillon téléversé ou copié garde son fichier ; **export XLSForm** (`GET /formulaires-terrain/versions/{id}/export`, zip : le classeur — à l'octet près le fichier d'origine d'une version de l'éditeur — et les CSV joints aux colonnes servies, sans ligne, jamais `personnel.csv`) ; départ d'un formulaire type (`depuisVersionId`, règles de la copie) ; la réouverture dans Kobo reste à faire par une personne (campagne `editeur-formulaires` : l'export retéléversé par la route de F1 redonne la même définition). v0.15.104 : jalon F, F6 — la validation des relevés de terrain (migration 114, `routes/relevesTerrain.routes.ts`, `services/releveTerrain.ts`, écran *Relevés de terrain* du pôle Terrain) : **la commune décide, la plateforme propose** — valider, rejeter (motif), intégrer, corriger, rattacher, décider d'un élément proposé sont des **fonctions de la base réservées au directeur** (`app.releve_*`), la FNCT lit sans décider ; **la donnée reçue ne change jamais**, une correction s'écrit à côté (`terrain_corrections`, la dernière vaut, `retour_brut` revient au reçu) ; **l'intégration passe par le même service que l'import GPX/KML** (`services/poseReleve.ts`, factorisé depuis `/circuits/{id}/import-kml`), provenance `releve_terrain`, **un itinéraire prévu n'est jamais remplacé** (le trajet relevé entre alors en tronçon) ; les tronçons et leur type entrent dans `troncons_circuits` ; l'intégration attend la décision sur tout élément proposé ; SIIPI propose le rattachement d'un objet libre au plus proche (position, sinon heure), la commune confirme ou choisit ; export GPX, KML, GeoJSON (tronçons typés) ; **aucune colonne, aucun filtre, aucun agrégat par agent**, l'auteur d'UNE collecte pour le seul directeur, **lecture journalisée** (`app.releve_auteur`, `access_log.terrain_session_ids`) ; validation, rejet, intégration au journal d'audit, jamais une position corrigée (campagne `validation-releves`). v0.15.105 : jalon F, F8 — l'éditeur complet de formulaires (migration 116, `services/logiqueFormulaire.ts`, `composants/terrain/LogiqueAvancee.tsx`) : **un menu n'est qu'une façon d'écrire une expression XLSForm** — contraintes (avec leur message FR/AR), calculs (somme, assemblage, condition, nombre de répétitions, valeur d'une liste par `pulldata`), listes en cascade — écrite par l'API, gardée en texte dans la définition et relue par le contrôle de F1 (`POST /formulaires-terrain/editeur/expression`) ; **« nombre de répétitions » est `sum()` d'un compteur, jamais `count()`** (cadrage § 3.6) ; un menu sans objet dans le formulaire est refusé en mots ; l'éditeur d'expression en texte reste ouvert, contrôlé par le serveur, et une expression que les menus ne disent pas reste du texte ; **tout XLSForm accepté par F1 s'ouvre dans l'éditeur** (`/editeur/import`, `/versions/{id}/editeur`) avec la preuve qu'il s'enregistre sans perte, **un écart nommé, jamais corrigé** ; une version de l'éditeur dit d'où elle part (version du même formulaire ou fichier importé), **provenance figée** ; F8.3 attend l'essai F7 (campagne `editeur-complet` ; le moteur Flutter éprouvé sur la même définition par `mobile/test/moteur/moteur_logique_f8_test.dart`, à lancer avec le SDK). v0.15.107 (application de terrain 0.7.0) : **l'engin décrit** (décision écrite de Karim Larguech du 30/11/2026, `DECISIONS_2026-11-12.md` § 4, point ouvert 1) — **la version 1 du formulaire de la FNCT redevient le formulaire de référence et le formulaire type** (la version 2 archivée dans `formulaire_reference/archives/`, retirée par le seed avec son motif, jamais effacée ; « déjà chargé » ne vaut que pour la version **publiée**, et **le seed ne remplace que la version publiée qu'il connaît** — une version retirée ou publiée par la FNCT au portail reste telle quelle) ; dans sa branche « Collecte depuis le terrain », **l'application n'affiche aucune liste d'engin** : le type d'engin choisi (« Autre » compris) et les chiffres du matricule **décrivent** l'engin, et le trajet part ; la définition le dit dans **`engin_decrit`** (`xlsform.ts`, `enginDecritDe` : un `select_one` nommé comme un type d'engin et un `text`/`integer` nommé comme un matricule, dans un même groupe, hors répétition, non neutralisés — règle de `DEFINITION_FORMULAIRE.md` § 5.1, **générique**), complété par l'API sur une définition publiée avant (`definitionServie`, qui applique enfin la correspondance du jour de la migration 118) ; la collecte est reçue **sans engin** (`engin_id` NULL, `engin_propose` vrai) et l'engin décrit devient un **élément proposé** portant type et chiffres (migration 119 : les deux ou rien) ; une description incomplète est refusée **en nommant ce qui manque**, une trace sans engin ni désigné ni décrit reste refusée ; dans « Relevés de terrain », **SIIPI propose les engins de la commune dont l'immatriculation se termine par ces chiffres** (`app.engins_candidats_decrits` : tous, aucun choisi, le type dit sans écarter personne), **le directeur rapproche ou rejette** par les décisions de F6 — **rien n'est rattaché d'office** (campagnes `api-terrain`, `validation-releves`, `formulaires-terrain` ; `mobile/test/trace/engin_decrit_test.dart`). Même version, même décision (§ 5) : **un formulaire XLSForm s'importe depuis l'application** — bouton « Importer un formulaire » de l'accueil, sélecteur de documents du système (aucune permission de stockage, aucun paquet ajouté), `.xlsx` **et `.xls`** (Excel 97-2003, `services/xls.ts`, sans dépendance ; le format se lit dans les octets, jamais à l'extension, et le portail l'accepte aussi) ; `POST /terrain/formulaires/import` applique **le contrôle de F1 (`lireXlsForm`), sans rien de plus ni de moins** : refus en 422 avec chaque erreur (feuille, ligne, colonne) affichée dans l'application en FR/AR, accepté **publié aussitôt pour la commune de l'agent** (formulaire communal, origine `import_application`, migration 120), même fichier « déjà en service » (la réponse nomme le formulaire trouvé), **le code d'un formulaire conçu dans SIIPI par la commune ou d'un formulaire de la FNCT en service refusé en 409** (l'agent change `form_id`), un formulaire né de l'application et en service remplacé par une nouvelle version (qui lui donne son titre), et **un formulaire né de l'application retiré par la commune n'est remis en service par aucun import** (409, migration 121), sans réseau rien n'est mis en file ; **aucun auteur sur la version ni sur sa publication** : le déposant n'est porté qu'une fois, dans `terrain_imports_formulaires`, où l'API n'a aucun privilège, et le journal d'audit n'a pas de compte ; le directeur le voit « importé depuis l'application » dans *Formulaires de terrain* et le retire ; neutralisation de F1 inchangée, `siipi_personnel` jamais servie (campagne `import-terrain`). Relecture : le lecteur `.xls` est **linéaire** (chaque feuille s'arrête à la suivante, 255 feuilles au plus, deux au même endroit refusées) ; le téléphone **retélécharge une fois** une définition gardée sans `engin_decrit`, et ne lance le trajet qu'avec un matricule **conforme à la contrainte de sa question** (4 à 6 chiffres en version 1) ; *Relevés de terrain* dit le type décrit par **le libellé de son choix** (« Autre », jamais « OTHER »). Juste avant (cd9c421, migration 118) : **`siipi_engins` sert la catégorie du formulaire** (`type_formulaire` : benne, tracteur) dans `type_engin`, que filtre la liste « Engin » de la branche « Télécharger depuis la plateforme » — elle ne servait que le type SIIPI, et seuls les tracteurs passaient le filtre ; `app.type_formulaire_engin` (119) en est la seule définition. v0.15.108 : JC-017 corrigée — `GET /cout-collecte` refuse une période d'avant 2000 (400, « Période attendue à partir de 2000… »), jamais 500 sur l'an 0000 ; le contrat reprend le schéma de la route (campagne `cout-collecte`). v0.15.109 : JC-017 close — **toute date reçue passe par `src/dates.ts`** (`jourIso`, `moisIso`, `periodeIso`, `anneeIso`, `horodatageIso`, `heureIso`, avec la borne du champ : 2000 pour l'activité et les filtres, 1900 pour un passé plus ancien, le plancher de la base là où elle en tient un ; `instantTerrain`, l'instant d'un relevé de terrain, y est venu tel quel) ; **aucune route ne lit une date brute dans `req.query`** (un paramètre vide vaut « absent », `facultatif`) ; `scripts/verifier-dates.mjs`, lancé par `npm run lint` du backend, le vérifie dans les routes et dans tous les fichiers du contrat ; la feuille de présence s'ouvre sur le jour de Tunis (campagne `dates-impossibles`). v0.15.110 : JC-018 corrigée — **« aujourd'hui » est le jour de Tunis partout** : la session PostgreSQL et l'horloge du serveur sont en UTC, donc **`app.jour_tunis()` en SQL, jamais `CURRENT_DATE` ni `now()::date`**, `jourTunis()` (`src/dates.ts`) dans l'API, `aujourdhuiTunis()` (`composants/kpi/temps.ts`) à l'écran ; migration 122 (14 fonctions reprises telles qu'en vigueur, 8 valeurs par défaut) ; les lints le vérifient (`scripts/verifier-dates.mjs`, `web/scripts/verifier-jour.mjs`) (campagne `jour-de-tunis`, qui règle sa session sur UTC−12 ou UTC+14).**

---

## 1. Les cinq règles d'or

Elles priment sur toute élégance technique. Un correctif qui en viole une est un
défaut, pas un correctif.

### 1.1 Une donnée manquante n'est pas un zéro

Un indicateur dont la source n'est pas tenue **ne s'affiche pas**. Il n'affiche
pas `0`, il n'affiche pas `—` en prétendant calculer : il dit *non renseigné*.

> Un tableau de bord qui montre « 0 accident » alors que personne ne tient le
> registre des accidents est plus dangereux qu'un tableau vide : il sera lu
> comme vrai, et opposé un jour à un prestataire ou à un conseil municipal.

Concrètement : `app.mesures_kpi_auto()` ne rend **aucune ligne** quand le
registre qui la nourrit est vide. Ne jamais remplacer cette absence par un
`COALESCE(..., 0)`.

### 1.2 Le cloisonnement vit dans la base, jamais seulement dans l'écran

Chaque table métier porte `commune_id`, `ENABLE` **et** `FORCE ROW LEVEL
SECURITY`, et des politiques qui s'appuient sur `app.can_read_commune()` /
`app.can_write_commune()`. Une route qui oublierait de filtrer ne verra
malgré tout que les lignes autorisées.

**« Sa commune » a deux sens** et c'est la source de trois défauts passés :
`users.commune_id` est le rattachement **principal** ; `app.mes_communes()` est
le **périmètre réel**, rattachements multi-communes compris. Tout contrôle
d'accès se réfère au second.

### 1.3 L'heure est celle de Tunis (UTC+1)

Les colonnes `DATE` sont transmises **en texte**, sans conversion (voir
`backend/src/db.ts`). Par défaut le pilote en ferait un objet `Date` à minuit
heure serveur, que `JSON.stringify` convertirait en UTC : le 1er septembre
deviendrait `2026-08-31T23:00:00Z`, et un contrôle du lundi s'afficherait le
dimanche. **Le bug est invisible sur un serveur en UTC — donc invisible en
développement.**

**La session PostgreSQL et l'horloge du serveur sont en UTC.** « Aujourd'hui » se prend donc par
`app.jour_tunis()` en SQL — jamais `CURRENT_DATE` ni `now()::date` —, par `jourTunis()` (`src/dates.ts`)
dans l'API et par `aujourdhuiTunis()` (`composants/kpi/temps.ts`) à l'écran : sinon, de minuit à 1 h,
c'est la veille (JC-018). Les lints du backend et du web le vérifient.

### 1.4 Rien ne s'efface

Suppression **logique** partout : `deleted_at` + `deleted_by`, via
`app.supprimer(table, id)` — seule voie offerte à l'API, et sa liste blanche
dit ce qui est supprimable. Une affectation se **clôt** (`date_fin`), elle ne
disparaît pas : la tournée de la semaine dernière garde l'équipe qui l'a faite.

**Une seule exception, assumée : le jeu de démonstration** (jumeau numérique,
migration 055). `app.retirer_jeu_demo()` efface vraiment la commune de
démonstration et tout ce qu'elle contient. La suppression logique protège un
historique réel ; une pesée simulée n'est l'historique de rien, et la garder
« supprimée » laisserait du faux en base. L'exception est tenue par la base :
la fonction est réservée à la FNCT et refuse toute commune réelle.

### 1.5 La plateforme constate, elle ne corrige pas

Quand deux registres se contredisent, on **montre l'écart** avec ce qu'il y a à
faire — jamais une réconciliation silencieuse. C'est l'objet de
`app.incoherences_commune()`. Une plateforme qui « nettoierait » ces écarts
ferait disparaître le seul signal disponible sur la qualité des données de la
commune.

---

## 2. Ce qu'on ne stocke jamais

Protection des données personnelles (voir « Références légales » ci-dessous).
La base **n'a pas** ces colonnes, et c'est vérifié par les campagnes de tests
avant toute autre chose :

| Interdit | Pourquoi |
|---|---|
| Salaire individuel, prime, indemnité | Le coût existe au niveau du **service** et de l'**année** (`effectifs_service`) |
| CIN, numéro de pièce d'identité | Aucune finalité dans un outil de propreté. Seule exception, encadrée : l'**empreinte** HMAC du CIN d'un pré-collecteur, pour le dédoublonnage (lot 16.1) — le CIN lui-même n'est jamais écrit |
| Donnée de santé, diagnostic, motif médical | Le vocabulaire des absences ne comporte volontairement **aucun** terme médical |
| Adresse personnelle d'un agent | — |

**Donnée de test :** toute donnée personnelle fournie en test (CIN, téléphone,
salaire, nom d'agent) est remplacée par une valeur **fictive de même format et
de même longueur**.

**Courriels :** un courriel peut porter un mot de passe provisoire. Son corps n'est jamais journalisé ni
gardé en base ; le journal garde le titre et l'issue. Les adresses des citoyens ne sortent que vers le
service d'envoi (`app.courriels_publication`, `app.courriel_citoyen`), jamais par une route.

**Photos :** les métadonnées EXIF sont retirées au dépôt. La position GPS qu'elles
contiennent est **rendue à l'appelant** pour qu'il la propose — jamais conservée
à l'insu de la personne qui a pris la photo.

### Références légales

Le texte qui régit les données à caractère personnel est la **loi organique n° 2004-63
du 27 juillet 2004**, appliquée par l'**INPDP** (Instance nationale de protection des
données personnelles). Jusqu'à confirmation par un juriste de la FNCT :

- dans tout document neuf, citer la **loi 2004-63** pour la minimisation, la
  finalité, l'information des personnes et la déclaration des traitements ;
- les anciennes références légales qui subsistent dans des commentaires, des
  migrations ou le contrat OpenAPI sont **retirées au lot S0** (voir
  `FEUILLE_DE_ROUTE.md` § 0) ; avant de toucher à une migration déjà appliquée,
  vérifier si le migrateur en contrôle l'empreinte ;
- la règle « toute donnée personnelle fournie en test est remplacée par une
  valeur fictive de même format et de même longueur » reste **inchangée**.

---

## 3. Commandes

### Poste de travail (Windows, Docker Desktop)

| Script | Ce qu'il fait |
|---|---|
| `DEMARRER.bat` | **Le seul guide de démarrage** (expliqué par `DEMARRAGE.md`) : conteneurs, migrations, jeux dans l'ordre de référence, contrôle de `/health`. Rejouable |
| `RELANCER.bat` | Redémarrage simple |
| `MIGRER.bat` | **Le passage obligé après toute modification** : migrations, seeds, régénération des types du front, typage, puis `npm test` — le contrat d'API et **toutes** les campagnes inscrites dans `backend/package.json` |
| `TESTS.bat` | Les campagnes seules |
| `VERIFIER.bat` | Diagnostic en lecture seule |
| `CHARGER_DJERBA.bat` / `RECHARGER_DAR_CHAABANE.bat` | Rechargement des jeux réels |
| `POUSSER.bat` | Envoi vers GitHub (les identifiants restent chez l'utilisateur) |

### Dans les conteneurs

```bash
docker compose exec -T api npm run migrate            # migrations en attente
docker compose exec -T api npm run verifier:contrat   # toute route servie est documentée
docker compose exec -T api npm test                   # verifier:contrat + toutes les campagnes (60 au 16/10/2026)
docker compose exec -T api npm run test:module4       # une seule campagne
docker compose exec -T api npm run recette:etat -- <commune>   # une commune peut-elle commencer sa recette ? (lecture seule)
docker compose run  --rm web npx tsc --noEmit         # typage du front
```

### Régénérer les types du front

```bash
docker compose run --rm web npx openapi-typescript http://api:4000/openapi.json -o src/lib/api-types.ts
```

> `npm run types:api` vise `localhost:4000`, ce qui est faux dans un conteneur :
> `localhost` y désigne **ce conteneur**. Les services s'adressent par leur nom.

---

## 4. Pile technique

| Couche | Choix | Note |
|---|---|---|
| Base | PostgreSQL 16 + PostGIS 3.4 | 81 migrations au 16/10/2026, rejouées sur base neuve à chaque livraison |
| API | Node 22 + Express + TypeScript (ESM) | zod pour la validation |
| Contrat | OpenAPI 3.1 **généré depuis les schémas zod d'exécution** | la documentation ne peut pas décrire autre chose que ce qui est contrôlé |
| Front | React 19 + Vite + Tailwind v4 + Leaflet + Recharts | PWA (`manifest.webmanifest`, `sw.js`) |
| Langues | i18next — FR / AR avec RTL | |
| Déploiement | Docker Compose | volume `siipi_fichiers` pour les octets déposés |

---

## 5. Conventions de code

### Le code parle français

Noms de variables, de fonctions, de composants, commentaires, messages
d'erreur : **en français**. C'est la langue des personnes qui maintiendront ce
code à la FNCT. `communeDemandee`, `cheminRelatif`, `incoherences_commune`,
`PhotoDeposee` — pas `getCommune`, `relPath`, `FileImage`.

Exceptions : ce qu'impose une bibliothèque (`useEffect`, `className`), et les
identifiants du cahier des charges (`B5.1.3`, `M3.1`).

### Les commentaires disent *pourquoi*, jamais *quoi*

```ts
// ✗ Incrémente le compteur
// ✓ Le champ est remis à zéro : sans cela, rechoisir le même fichier après un
//   échec ne déclencherait aucun événement, et l'écran paraîtrait figé.
```

Un commentaire qui paraphrase le code est du bruit. Un commentaire qui explique
la décision — surtout le contre-exemple qu'elle évite — vaut une heure de
débogage six mois plus tard.

### TypeScript

`strict`, `noUnusedLocals`, `noUnusedParameters`. **Ne jamais faire taire le
compilateur avec `!` sur un objet d'authentification** : c'est ainsi que
`req.user!.id` (qui n'existe pas ; le champ est `sub`) a vécu neuf fois dans le
code, écrivant `NULL` dans toutes les colonnes d'imputation.

### Bilinguisme et RTL — non négociable

- Toute chaîne visible passe par `t('...')`, et la clé existe **dans `fr.json`
  et dans `ar.json`**. Une clé absente d'une des deux langues est un défaut.
- Propriétés **logiques** en Tailwind : `ms-`/`me-`/`ps-`/`pe-`/`start-`/`end-`,
  jamais `ml-`/`mr-`/`left-`/`right-`.
- Toute mise en page se vérifie dans les deux sens.

### Navigation

Tout espace de travail à plusieurs écrans — portail communal **et** observatoire
national de la FNCT — navigue par `BarreLaterale` (pôles métier, rétractable,
tiroir sur téléphone, tiroir à droite en arabe). Pas de barre d'onglets
horizontale : sur téléphone, elle cache la majorité de ses onglets sans le dire.
Un nouvel écran se déclare dans le tableau `ENTREES` de l'espace concerné, avec
son pôle et ses deux libellés (FR et AR).

### Base de données

- Une migration est **numérotée, jamais modifiée après application** : on en
  ajoute une nouvelle. Depuis la v0.15.2, **le migrateur le vérifie** : il garde
  l'empreinte SHA-256 de chaque migration appliquée (`schema_migrations.empreinte`,
  fins de ligne ramenées à LF) et **s'arrête** si un fichier ne lui correspond
  plus. Un changement de texte dans une migration ancienne (un `COMMENT ON`, par
  exemple) se porte donc par une migration nouvelle — sinon il n'atteindrait que
  les bases créées après lui (voir `053_references_legales.sql`).
- Idempotente : `IF NOT EXISTS`, `CREATE OR REPLACE`, `DROP ... IF EXISTS`.
- `CREATE OR REPLACE FUNCTION` ne peut pas changer un type de retour :
  `DROP FUNCTION IF EXISTS app.f(args);` d'abord — et **le `GRANT` qui suit
  devient alors indispensable**.
- Chaque table, chaque colonne non évidente porte un `COMMENT ON`. C'est la
  seule documentation que lira l'administrateur dans dix ans.
- Les contraintes portent les règles métier : un refus sans motif, une
  validation sans point créé, une décision sans date sont refusés **en base** —
  pas seulement dans l'écran.
- **`INSERT … ON CONFLICT … DO UPDATE` sur une table RLS exige une politique
  `UPDATE`**, même quand aucun conflit ne survient : PostgreSQL contrôle toutes
  les clauses au moment de planifier la requête. Le tout premier upsert échoue
  donc déjà (`42501`) si la politique manque (leçon de la v0.4.0, `push_souscriptions`).
- **Une colonne `GENERATED` n'est pas encore calculée dans un déclencheur
  `BEFORE`** : `NEW.colonne` y vaut `NULL`. La comparer là fausse toute logique
  qui s'appuie dessus — au lot 16.2, toute annulation passait pour une réécriture
  de `numero_affiche`. Comparer dans un déclencheur `AFTER`, ou exclure la
  colonne générée de la comparaison.

### Routes Express

- Les chemins littéraux se déclarent **avant** `/:id`. Ce piège s'est présenté
  cinq fois : `/personnel/effectif` pris pour un identifiant.
- Erreurs : `ApiError(statut, message en français, actionnable)`. Le message dit
  quoi faire, pas seulement ce qui ne va pas.
- Un enregistrement hors périmètre est **introuvable** (404), jamais « refusé » :
  un refus renseignerait sur son existence.
- **Une date reçue se lit par `src/dates.ts`**, avec la borne de son champ — jamais un motif écrit à la
  main, jamais `req.query.jour` tel quel. PostgreSQL refuse l'an 0000 et le 30 février : laissés passer, ils
  répondaient 500 (JC-017). `npm run lint` le vérifie (`scripts/verifier-dates.mjs`).

---

## 6. Charte fonctionnelle

### Gouvernance

| Rôle | Périmètre |
|---|---|
| `super_admin_fnct` | Les 350 communes. Ne décide pas à la place d'une commune (ni acceptation de réclamation, ni validation de point) |
| `admin_commune` | Sa commune, ou l'ensemble de ses rattachements (`app.mes_communes()`) |
| `gestionnaire_prestataire` | Ses zones sous contrat. Traite une réclamation transférée, **ne peut pas la refuser** |
| `citoyen` | Ses propres données, ses propres signalements |

### Le fil rouge

**La commune décide, la plateforme instruit.** Elle prépare, mesure, signale et
propose — elle ne tranche pas à la place de l'agent. Un rang de tournée déduit
est *signalé comme déduit*. Un doublon probable est *mesuré*, pas supprimé.

**Une donnée de référence nationale se paramètre à la maille officielle la plus petite disponible, pas à la
maille opérationnelle la plus fine.** Le climat de WaPla se tient par gouvernorat (24 lignes, maille de l'INM),
saisi une fois par la FNCT ; la commune peut le surcharger, rien ne l'y oblige. Le demander à chacune des 350
communes aurait changé une décision technique en fardeau pour toutes (décision du 20/10/2026).

### Documents administratifs

Les documents légaux (ordre de mission, bon de sortie carburant, fiche de
déclassement, bon de travail) suivent la forme attendue par l'administration
tunisienne : en-tête de la commune, références réglementaires, numérotation
continue, signatures. Ils sont **bilingues** et imprimables en A4.

**Les gabarits** (`backend/src/documents/gabarits.ts`, lot 16.2) disent, pour chaque type, ses champs, ses
libellés FR/AR, ses signatures et son statut — « provisoire » jusqu'à la validation d'un chef de dépôt, qui
se fait en changeant ce statut dans le code. Le gabarit est le contrat du contenu : l'émission refuse un champ
absent ou inconnu, et l'impression (`impression.ts`) laisse une case vide vide.

**La numérotation est scellée par la base** (migration 057) : un document ne s'émet que
par `app.emettre_document()` (numéro attribué sous verrou, dans la même transaction),
ne s'annule que par `app.annuler_document()` (motif obligatoire, numéro conservé), et ne
se modifie ni ne s'efface. L'application n'a aucun droit d'écriture directe sur le
registre. Un nouveau type de document s'ajoute à la liste de `documents_emis` — jamais par
une table à part, qui aurait sa propre numérotation à prouver.

---

## 7. Protocole de validation — avant toute livraison

### Le critère d'acceptation

**Avant de commiter, l'unique critère d'acceptation technique est le passage
sans erreur de :**

1. **`npm run verifier:contrat`** — toute route servie est documentée ;
2. **toutes les campagnes `backend/tests/*.sh`** — pas « celles qui concernent
   la tâche ». Elles étaient 60 au 16/10/2026 (S0 a ajouté `assainissement`,
   S1 `simulation-3mois`, 16.1 `barbechas`, 16.2 `documents`, 16.3 `exploitation`,
   16.4 `declassement`, 17.3 `parametres-nationaux`, 17.1 `parametres-communaux`,
   17.5 `cout-complet`, 18.1 `acteurs-informels`, v0.15.15 `mot-de-passe-public`,
   v0.15.16 `recette-etat`, v0.15.23 `purge-media`, v0.15.26 `references`, v0.15.28 `series-indicateurs`, v0.15.30 `tableau-national`, v0.15.32 `completude`, v0.15.33 `wapla-moteur`, v0.15.35 `wapla`, v0.15.36 `wapla-bilans`, v0.15.38 `wapla-scenarios`, v0.15.40 `wapla-agregats`, v0.15.41 `districts`, v0.15.43 `carte-communes`, v0.15.44 `communication-indicateurs`, v0.15.45 `import-geo`, v0.15.47 `courriel`, v0.15.49 `corps-illisibles`, v0.15.58 `normales-climat`, v0.15.61 `logos-communes`, v0.15.63 `accueil`, v0.15.67 `avis-ar`, v0.15.68 `bibliotheque`, v0.15.69 `refus-production`, v0.15.70 `sauvegarde`, v0.15.71 `restauration`, v0.15.72 `proxy-https`, v0.15.73 `supervision`, v0.15.74 `installation-garde`, v0.15.75 `gps`, v0.15.77 `noms-arabes`, v0.15.78 `typologie-engins`, v0.15.79 `volumetrie`, v0.15.80 `indicateurs-guide`, v0.15.81 `cout-collecte`, v0.15.82 `preparation-recette`, v0.15.83 `informel-parametres`, v0.15.84 `carte-precollecteur`, v0.15.85 `periode-transitoire`, v0.15.86 `position-engins`, v0.15.87 `rattachements-secondaires`, v0.15.88 `circuits-fin-de-contrat`, v0.15.89 `indicateurs-odd`, v0.15.90 `grilles-tarifaires`, v0.15.91 `etablissements`, v0.15.94 `import-etablissements`, v0.15.95 `conventions`, v0.15.96 `avenants`, v0.15.97 `levees`, `import-levees`, v0.15.98 `campagnes-pesee`, v0.15.99 `constats-assimiles`, v0.15.100 `tableau-assimiles`, v0.15.101 `formulaires-terrain`, v0.15.102 `api-terrain`, v0.15.103 `editeur-formulaires`, v0.15.104 `validation-releves`, v0.15.105 `editeur-complet`, v0.15.107 `import-terrain`, v0.15.109 `dates-impossibles`, v0.15.110 `jour-de-tunis`).

Les deux se lancent d'une seule commande, qui les enchaîne dans cet ordre :

```bash
docker compose exec -T api npm test
```

Le dossier `backend/tests/` contenait **61 fichiers `.sh`** au 16/10/2026 : 60
campagnes et `executer.sh`, le lanceur, qui n'est pas une campagne. Ces chiffres
ne sont pas des valeurs à retenir mais à **recalculer** — un critère d'acceptation qui se
dessèche sans bruit est pire qu'aucun :

```bash
ls backend/tests/*.sh | grep -vc executer                       # campagnes présentes
grep -o '"test": "[^"]*"' backend/package.json | grep -o 'executer.sh [a-z0-9-]*' | sort -u | wc -l   # campagnes enchaînées par npm test
```

Les deux nombres doivent être **égaux**. S'ils diffèrent, une campagne existe
sans être exécutée : la tâche n'est pas terminée. *(La seconde commande ne lit
que la chaîne `test` depuis la v0.15.2 : l'ancienne comptait aussi les scripts
`test:<campagne>`, si bien qu'une campagne retirée de la chaîne mais gardée en
script à part restait comptée.)*

**Aucun contrôle sous condition d'une donnée qu'on espère trouver.** Un `if [ -n "$X" ]`
autour d'un `chk` se saute en silence quand la donnée manque, et la campagne se compte réussie :
c'est ainsi que B5.1.3 n'était éprouvé par aucune campagne (JC-003, JC-004). L'objet à éprouver
se **bâtit** (commune de test, engin, secteur, citoyen d'essai) ; si la campagne ne peut pas le
bâtir, le contrôle **échoue**. `python3 scripts/skills/audit-blocs.py backend <journal de npm test>`
nomme tout contrôle sous condition qui n'a pas tourné.

**Une campagne ne se déclare jamais « sans objet ».** Jusqu'à la v0.15.2,
`suggestions` s'arrêtait en SUCCÈS quand elle ne trouvait pas de compte citoyen :
`npm test` la comptait réussie alors qu'aucun de ses contrôles n'avait tourné — et
ce silence cachait un défaut réel (migration 054). Une campagne bâtit ses propres
données ; si elle ne le peut pas, elle **échoue**.

**Ordre de chargement de référence** (celui d'une installation réelle, et celui
dans lequel les campagnes sont écrites) : `migrate`, `seed`, `import:decoupage`,
`seed:dar-chaabane`, `seed:parc`, `seed:personnel`, `seed:communication`,
`seed:normales-climat` (les normales NOAA 1991-2020 des 24 gouvernorats, depuis la v0.15.60).

**Aucun nombre de tests ne s'écrit** dans un message de commit, un rapport ou
un CHANGELOG sans avoir été lu dans la sortie d'une commande. Un chiffre
recopié d'un prompt ou d'un souvenir (« 240/240 ») n'a jamais été mesuré.

### Ce que le critère ne couvre pas

Les campagnes interrogent l'API et la base ; elles ne voient ni le front ni la
rejouabilité des migrations. Ces deux contrôles restent des **préconditions** :

1. **Chaîne de migrations rejouée sur une base neuve** (000 → la dernière), puis
   la nouvelle migration **rejouée une seconde fois** pour prouver son
   idempotence.
2. **`npm run lint`** côté backend **et** côté web. Le front n'est pas typé par
   Vite : il se transpile sans vérifier, et c'est ainsi qu'un composant a planté
   au rendu sur une propriété jamais déclarée. Typage de référence : TypeScript
   **5.8.x** (la 5.9 signale à tort une erreur dans `AbonnementPush.tsx`).
   Côté backend, `npm run lint` enchaîne `scripts/verifier-dates.mjs` : aucune date reçue ne se contrôle hors
   de `src/dates.ts` (JC-017), aucun « aujourd'hui » ne se prend hors de Tunis (JC-018). Côté web, il enchaîne
   aussi `scripts/verifier-jour.mjs` : aucun « aujourd'hui » pris en UTC dans les écrans.
   Côté web, `npm run lint` enchaîne `scripts/verifier-gouvernorats.mjs` (aucun nom de
   gouvernorat dans le code : le découpage vit dans la base, D-FNCT-2), `scripts/verifier-fonds-de-carte.mjs`
   (les adresses de tuiles ne vivent que dans `FondsDeCarte.tsx`, aucune tuile Google) et `scripts/verifier-ajout.mjs` : l'appel d'API qui
   crée un objet (liste : `src/composants/ajout/appels-creation.json`) ne vit que dans
   UN formulaire du registre `src/composants/ajout/`. Un écran qui veut ajouter un
   objet ouvre ce formulaire (`useAjoutEnLigne`), il n'en écrit pas un second.

### Après le critère

3. **Relecture de la taille ET du contenu des fichiers livrés.** Cinq livraisons
   ont rapporté un succès en posant une version périmée sur le disque. Une
   comparaison de taille ne suffit pas sur un fichier accentué : chercher une
   phrase que seule la nouvelle version contient.
4. **Version.** Les deux `package.json` et leurs `package-lock.json` portent la
   version de la **dernière entrée du `CHANGELOG.md`**. On ne la monte qu'en
   clôturant un lot, dans le même commit que l'entrée du CHANGELOG — jamais
   avant, jamais après. Un décalage entre le commit annoncé et les fichiers est
   un défaut (constaté : v0.15.0 annoncée, fichiers restés à 0.14.0).

### Écrire une campagne de tests

Elle commence par ce que la plateforme **refuse** : un module se juge d'abord à
ce qu'il n'a pas laissé entrer. Elle bâtit ses propres données (`TEST-…`) et les
nettoie — travailler sur le jeu de Dar Chaabane l'abîme à chaque passage.
Enregistrement dans `backend/package.json` et dans `MIGRER.bat`.

**Une campagne ne laisse jamais une donnée réelle modifiée.** Si elle doit écrire
sur une donnée existante, elle la **restaure** en partant et vérifie qu'elle l'a
fait (JC-007 : `decoupage` effaçait le contour officiel de Midoun). Si elle a
besoin d'une base propre, ou d'une base qu'elle va transformer, elle en crée une
**jetable** (`tests/outils/instance_essai.sh` : `mot-de-passe-public` aurait sinon
rendu la base des campagnes définitivement « production » ; `purge-media` y lance
la tâche de conservation, qui ne doit jamais toucher une photo réelle).

**Une correction de la FNCT se fait dans une commune de test.** Poser ou retirer un secteur, redessiner
une limite : la base fige l'état présent en « version 1 » du découpage, puis inscrit la correction en version
suivante. Faite dans une commune réelle, même effacée ensuite, elle laisse dans son historique des versions qui
n'ont jamais eu lieu (JC-009, JC-010). Une campagne qui fait ce geste le fait dans sa commune de test, et le
prouve avec `tests/outils/communes_reelles.sh` — pendant qu'elle a ses lignes en base, puis en partant.

**Aucune ligne d'une commune réelle ne bouge pendant une campagne.** Une campagne bâtit ses communes
de test et ses comptes (`tests/outils/comptes_temporaires.sh` : tout rôle, effacés en partant) et prouve avec
`tests/outils/base_reelle.sh`, pendant qu'elle a ses lignes en base puis en partant, que les tables des communes
réelles et leurs fiches n'ont pas bougé, dates comprises (JC-012). « Le premier directeur de la base » n'est
jamais un compte de campagne : sur une base réelle, c'est le plus ancien directeur réel (JC-011). Le lanceur
refuse une campagne qui choisit un compte par `FROM users WHERE role = '…' … LIMIT 1` (code 4), même écrit sur
plusieurs lignes. Un compte de démonstration **nommé** ne sert qu'à un refus ou à une lecture : écrire avec lui,
même en effaçant ses lignes, laisse la commune « active » au journal d'audit (JC-014).

**Une table nationale se rend ligne entière.** Une table sans commune (paramètres nationaux, paramètres des
indicateurs, réglages WaPla, districts) n'a pas de copie de test : la campagne qui la modifie la garde avant son
premier geste et la rend en partant, date et auteur compris, avec `tests/outils/tables_nationales.sh`. Rendre la
valeur par l'API ne suffit pas : la date devient celle des campagnes, et l'auteur, un compte temporaire effacé
(JC-013).

**Le jeu réel s'éprouve sur sa copie.** Une campagne qui doit éprouver les données réelles d'une
commune (`module2` à `module6`, sur Dar Chaabane) les copie dans une commune de test
(`tests/outils/copie_dar_chaabane.sh`) et n'écrit que dans la copie, avec un directeur temporaire
(`tests/outils/directeur_temporaire.sh`). Écrire dans la commune réelle, même en effaçant ses lignes,
laisse au journal d'audit les écritures d'un directeur, et la commune paraît « active » (JC-015). La
campagne le prouve : le journal d'audit de la commune ne reçoit aucune ligne, pendant puis en partant.
Elle ne rattache aucun compte à la commune réelle (JC-001). Les fichiers sourcés vivent sous `tests/outils/`, que le recomptage
ci-dessus (`tests/*.sh`) ne voit pas : ils ne sont pas des campagnes.

**Témoin indépendant.** Quand une campagne vérifie un calcul, ses valeurs attendues viennent
d'un script qui ne lit que le fichier d'entrée et la méthode, jamais le code testé :
`jumeau_attendus.py` (S1), `volumetrie_attendus.py` (17.2), `indicateurs_guide_attendus.py` (K), `cout_collecte_attendus.py` (C), `periode_transitoire_attendus.py` (I3), `odd_attendus.py` (ODD), `pesees_attendus.py` (G5b, sur le jeu fictif `tests/donnees/campagne-pesee-fictive.json`), `tableau_assimiles_attendus.py` (G7b, sur le jeu fictif `tests/donnees/tableau-assimiles-fictif.json`, en dates relatives au jour de Tunis que lui passe la campagne), `cout_complet_attendus.py` (17.5, sur un jeu fictif de même structure
que le fichier réel, `tests/donnees/cout-complet-fictif.json`).

**Exception assumée : `simulation-3mois`.** Elle ne bâtit pas de lignes `TEST-…` :
elle charge le jeu du jumeau numérique (`backend/seed/data/jumeau_3mois.json`,
produit une fois pour toutes par `scripts/jumeau/generer.py`) dans sa commune de
démonstration fictive (`est_demo`), et la **retire** en partant. Ses lignes portent
`provenance = 'simule'` ; la base refuse une ligne simulée dans une commune réelle.
Ses valeurs attendues sont calculées par `backend/tests/jumeau_attendus.py`, qui ne
lit que le fichier du jeu et la définition des indicateurs — jamais le code testé.
Le jeu change ? On relance `generer.py` et on versionne le fichier : l'application
ne génère rien. Voir `FEUILLE_DE_ROUTE.md` § 6bis.

---

## 8. Repères du dépôt

```
backend/
  migrations/      081 fichiers numérotés au 16/10/2026 — l'ordre fait foi, l'empreinte aussi
  src/routes/      une route par domaine ; les littéraux avant /:id
  src/services/    kml.ts (relevés terrain), fichierGeo.ts (Shapefile, KML, GeoJSON de limites),
                   zip.ts (le seul lecteur d'archives), fichiers.ts (stockage, EXIF),
                   conservationMedias.ts (photos de 36 mois, archive froide)
                   gps.ts et secretsGps.ts (le connecteur GPS : lecture, pull, webhook signé, secrets chiffrés)
  exploitation/    frontal/Caddyfile — le frontal HTTPS (P4)
                   surveillance/ — la supervision, à part de l'API (P5)
                   deploiement/ — installer, mettre à jour, revenir (P6 ; docs/exploitation/)
                   sauvegarde/ — l'image du service de sauvegarde (P2, P3) : sauvegarder.sh, rotation.sh, entree.sh, restaurer.sh
  src/wapla/       la couche WaPla : moteur.ts, fiabilite.ts, comparaison.ts (fonctions pures), routes.ts (/wapla) ; hors de
                   src/wapla, seuls app.ts et le contrat l'importent, et jamais le moteur
  src/openapi/     document.ts — le contrat, généré depuis les schémas zod
  seed/            jeux réels : Dar Chaabane, Djerba (Houmt Souk, Midoun, Ajim)
  tests/           60 campagnes au 16/10/2026, lancées par tests/executer.sh
web/
  src/composants/  communal/ · national/ · prestataire/ · kpi/ · registres/
                   ajout/ — le registre des formulaires de création et le catalogue « + Ajouter »
                   carte/ — FondsDeCarte.tsx, le seul endroit des fonds de carte (OSM, Esri)
  src/lib/api.ts   client HTTP ; api-types.ts est GÉNÉRÉ, ne pas l'écrire à la main
  src/locales/     fr.json · ar.json — les deux, toujours
scripts/skills/    outils de vérification interne (voir scripts/skills/README.md)
```

**Documents de référence :** `FEUILLE_DE_ROUTE.md` (les 96 fonctionnalités du
cahier des charges et leur état), `CHANGELOG.md` (l'avancement par jalon).

---

## 9. Terrain

Deux communes ont servi de terrain réel : **Dar Chaabane El Fehri** (circuits,
parc, effectif, pesées) et **Djerba** — Houmt Souk, Midoun, Ajim (relevés GPS,
prestataires). Aucune commune n'utilise encore la plateforme dans son travail
quotidien.

**Cinq défauts n'ont été révélés par aucune campagne automatisée.** Ils
n'apparaissaient qu'en usage réel. C'est l'argument, s'il en fallait un, pour
une recette terrain avant chaque jalon — et pour consigner chaque défaut trouvé
dans le journal des corrections (`docs/recette/JOURNAL_DES_CORRECTIONS.md`) avec
sa **portée**, pas seulement sa cause.

**Aucune campagne ne tourne sur une base de production ou de formation** : le lanceur le refuse (v0.15.69).
**Pendant une recette, aucune campagne ne tourne sur sa base** : les campagnes créent des communes
et des comptes de test, et rendent des tables nationales qu'elles ont modifiées. `module2` à `module6`
n'écrivent plus dans Dar Chaabane, elles éprouvent sa copie (JC-015), mais une recette ne partage pas sa
base avec des essais. Les campagnes se lancent sur une pile d'essai séparée.

---

## 10. Jalon F — un sous-jalon à la fois, et rien avant la validation écrite

Le jalon F (application de collecte de terrain) suit `docs/specs_metier/SPEC_F_releve_terrain.md`
(feuille de route du 12 novembre 2026, sous-jalons F0 à F8) et `docs/specs_metier/DECISIONS_2026-11-12.md`.
Karim Larguech passe les commandes, en concertation avec Nacer. **Pour chaque sous-jalon, dans cet ordre :**

1. **Présenter les étapes à réaliser** — ce qui sera créé ou modifié, dans quel ordre, comment ce
   sera vérifié — **et attendre la validation écrite de Karim Larguech.** Aucun code, aucune
   migration, aucune branche de code avant elle. Un « ok » sur autre chose n'est pas une validation
   des étapes ; une correction demandée se présente de nouveau.
2. **Ensuite seulement, coder sur une branche `jalon-f/<sous-jalon>`** (`jalon-f/f0`, `jalon-f/f1`,
   `jalon-f/f1b`, …), une branche par sous-jalon, avec sa campagne de tests.
3. **Faire passer les tests** : le protocole du § 7 en entier (`npm test`, les préconditions, la
   relecture), et le critère de sortie du sous-jalon écrit dans la spécification.
4. **Fusionner sur GitHub.**
5. **Mettre à jour le tableau « État des sous-jalons »** de la spécification (état, branche, date de
   fusion) et la ligne F de `FEUILLE_DE_ROUTE.md`, puis présenter le sous-jalon suivant.

**Les points ouverts de `DECISIONS_2026-11-12.md` § 3 ne se tranchent pas en codant.** Tant qu'une
entrée datée ne les a pas tranchés, les lignes rouges de `SPEC_v0.16.md` tiennent : pas de GPS
individuel, aucune trace rattachée à une personne nommée, aucun agrégat par auteur de relevé.
La spécification du 2 novembre est archivée (`SPEC_F_releve_terrain_v1_2026-11-02.md`) : ses constats
sur le dépôt (§ 1) restent à lire avant F2 et F6.
