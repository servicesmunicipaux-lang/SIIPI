# Jalon F, F7 — Plan de l'essai terrain

> Préparé le 19/11/2026. **L'essai n'a pas eu lieu** : une commune, de vrais agents, de vrais circuits ne se simulent
> pas. Ce dossier prépare tout ce qui peut l'être ; il se complète le jour où la commune est choisie.
> Source : `docs/specs_metier/SPEC_F_releve_terrain.md` § F7 (abrégée `SPEC_F`), cadrage
> `docs/specs_metier/jalon_f/F0_CADRAGE.md` (abrégé `CADRAGE`), `docs/specs_metier/DECISIONS_2026-11-12.md` (`DEC`),
> `mobile/README.md` (`README_MOBILE`), `mobile/ECARTS_CONTRAT.md` (`ECARTS`).

Pièces du dossier :

| Pièce | Pour qui |
|---|---|
| Ce document | Karim Larguech, Nacer, le directeur de la commune : préparer, conduire, mesurer, clore |
| [`FICHE_AGENT_FR_AR.md`](FICHE_AGENT_FR_AR.md) | L'agent, imprimée en A4 recto, français et arabe |
| [`COMPTE_RENDU_ESSAI_F7.md`](COMPTE_RENDU_ESSAI_F7.md) | Gabarit du compte rendu, à remplir à la fin de l'essai |
| [`requetes_mesures_f7.sql`](requetes_mesures_f7.sql) | Les mesures de F7.4, en lecture seule |
| [`../JOURNAL_DES_CORRECTIONS.md`](../JOURNAL_DES_CORRECTIONS.md) | Tout défaut trouvé, avec sa portée (§ 6 ci-dessous) |

**Critère de sortie** (`SPEC_F` § F7) : aucune collecte perdue, aucune donnée saisie deux fois, et l'administrateur de la
commune intègre les circuits relevés sans aide.

---

## 1. Ce qui manque avant de pouvoir commencer

État au 19/11/2026. Chaque ligne est un **préalable** : tant qu'il n'est pas levé, l'essai ne commence pas, ou il commence
en sachant qu'il ne vaudra pas critère de sortie (dit dans la colonne de droite).

| # | Préalable | État au 19/11/2026 | Sans lui |
|---|---|---|---|
| P1 | **F2 — API terrain et zone de dépôt** (routes `/terrain/…`, tables `terrain_*`) | À faire (tableau « État des sous-jalons » de `SPEC_F`) ; l'application parle à un contrat **supposé** (`ECARTS` § 1) | Aucune collecte n'arrive : pas d'essai |
| P2 | **F6 — Validation dans SIIPI** (liste, fiche, intégration en circuit) | À faire | Le troisième terme du critère (« l'administrateur intègre sans aide ») ne s'éprouve pas |
| P3 | **Rôle « agent de terrain »** (point ouvert 5, `CADRAGE` § 1.3) | Non tranché ; F2.1 le crée dans la variante proposée | Pas de compte d'agent à créer |
| P4 | **Déclaration INPDP** (point ouvert 3, loi organique n° 2004-63) | Sans réponse au dépôt | `CADRAGE` § 1.4 : **aucune trace dans une commune réelle avant la réponse écrite du juriste** ; un essai hors tournée ne vaut pas critère de sortie |
| P5 | **La trace et la personne** (point ouvert 1) et **les noms d'agents** (point ouvert 2) | Non tranchés | L'essai se fait dans la variante du cadrage (trace à la collecte et à son engin ; aucun nom d'agent) — c'est ce que l'application fait déjà ; rien à changer pour l'essai |
| P6 | **Commune de recette** (point 8 du `CADRAGE` § 7 ; `SPEC_F`, « Points à trancher en F0 ») | **Ouvert** : aucune pièce au dépôt. Qui tranche : Nacer | Pas d'essai |
| P7 | **Téléphones des agents** (point 9) | Ouvert. Proposition : téléphones de service, rattachés au dépôt, trois modèles au moins | Le risque principal de F4 (trace tuée écran éteint) n'est pas éprouvé sur les vrais appareils |
| P8 | **APK construite** | Le SDK Android n'est pas installé sur le poste de développement ; ses licences sont à accepter par une personne de la FNCT ; la signature de production n'est pas configurée (`README_MOBILE` § 5) | Pas d'application sur les téléphones |
| P9 | **Essais sur téléphone laissés par F3, F4, F5** (§ 8 ci-dessous) | Aucun fait : l'application n'a jamais tourné sur un vrai téléphone | Un défaut de canal Android (jamais compilé ici) se découvrirait pendant l'essai, avec de vrais agents |
| P10 | **Fond de carte hors ligne** (F4.6, demandé par F7.1) | **Non fait, conditionné** aux tuiles servies par la FNCT (`REGISTRE_LICENCES.md` § 5) | Dans la zone sans réseau, la carte n'affiche que les tuiles déjà vues ; la trace, les points et les objets s'enregistrent quand même. À constater, pas à contourner par un préchargement |

**Ordre proposé :** P8 et P9 d'abord (un téléphone, sur un banc d'essai, contre une pile de développement), dès que P1
existe ; puis P6, P7 et P4 ; P2 avant la fin de l'essai.

---

## 2. Préparation (F7.1)

### 2.1 Choix de la commune — ouvert

Le choix revient à Nacer. Ce qui aide à choisir, sans rien trancher :

- **des circuits déjà connus** dans SIIPI (`circuits.trace` renseignée) : sans eux, la mesure « écart aux tracés connus »
  (§ 4.4) n'a rien à quoi comparer ;
- au moins un **circuit mixte** (porte-à-porte puis points de regroupement, par exemple) et une **zone sans réseau**
  sur un circuit (F7.3) ;
- des engins au parc de la commune dans SIIPI (la liste `engins.csv` en vient) ;
- un directeur qui accepte d'intégrer lui-même les circuits relevés, sans aide (critère de sortie).

Dar Chaâbane El Fehri a des circuits connus (jeu réel) ; c'est aussi la commune pressentie pour R1. **Un essai F7 et une
recette R1 dans la même commune et sur la même base** se gênent : les campagnes ne tournent jamais sur la base d'une
recette (`CLAUDE.md` § 9), et les deux recettes y écriraient en même temps. À décider avec la commune.

**Base :** l'instance où la commune travaille (production, `docs/exploitation/`), jamais la base des campagnes. Aucune
campagne de tests ne tourne sur elle pendant l'essai.

### 2.2 Les comptes d'agents

- Créés par le **directeur de la commune**, écran *Comptes* (route `POST /comptes`), avec le rôle « agent de terrain »
  livré par F2.1. Un compte par agent ; **pas de compte partagé** : la révocation doit pouvoir viser un téléphone perdu.
- Courriel obligatoire ou facultatif : selon la décision du point 5 (DSI). Sans courriel, le mot de passe provisoire est
  rendu au directeur, qui le remet à l'agent de la main à la main.
- **Aucune donnée personnelle dans ce dossier ni au journal** : dans le compte rendu, les agents sont `A1`, `A2`, `A3`…,
  les téléphones `T1`, `T2`, `T3` (avec leur **modèle**, jamais leur numéro de série, IMEI ou numéro d'appel). La table
  de correspondance `A1` → personne reste au dépôt de la commune, sur papier, et n'entre dans aucun fichier de la FNCT.
- La liste `siipi_personnel` n'est **pas servie** (point ouvert 2) : l'équipe n'est pas saisie sur le téléphone.

### 2.3 Le formulaire de référence publié

C'est le formulaire de la FNCT, **pris tel quel** le 16/11/2026, dans sa **version 1** — redevenue la référence le 30/11/2026 (décision de
Karim Larguech, `DECISIONS_2026-11-12.md` § 4), après la version 2 du 26/11/2026 :
formulaire type « Collecte des données primaires » / « جمع المعطيات
الأولية », code `collecte_donnees_primaires`, chargé par le seed
(`docs/specs_metier/jalon_f/formulaire_reference/collecte_donnees_primaires_fnct.xlsx`, empreinte dans le `README.md` du
même dossier) ; dans sa branche « Collecte depuis le terrain », il ne montre aucune liste d'engin : le type et les chiffres
du matricule **décrivent** l'engin. Il n'est **pas modifié pour l'essai**.

1. Écran *Formulaires de terrain* (observatoire de la FNCT) : copier le formulaire type en formulaire national, le
   **publier**, l'affecter à la commune de l'essai (ou, côté commune, le copier et le publier dans la commune).
2. Vérifier l'**aperçu** : 21 éléments neutralisés (désignent une personne ; jamais affichés, collectés ni envoyés), 0
   erreur.
3. Vérifier **avant le jour 1**, sur un téléphone synchronisé, que la liste `engins.csv` propose bien les engins de la
   commune. Deux constats du `README.md` du formulaire (§ 4) peuvent la vider :
   - les choix `benne` / `tracteur` de la liste `type_engin` ne sont pas les types de SIIPI : si le filtre
     `id_commune=${commune} and type_engin=${type_engin}` ne retient aucun engin, **c'est un défaut à consigner**
     (JC), pas à contourner en modifiant le formulaire ;
   - l'agent doit choisir **sa** commune : une autre commune vide la liste.
4. **Branches.** Le trajet ne s'enregistre qu'avec un engin désigné, proposé ou **décrit** (`ECARTS` § 8, variante B du
   point ouvert 1). La branche « Télécharger depuis la plateforme » désigne l'engin dans la liste ; la branche « Collecte
   depuis le terrain » le **décrit** (décision du 30/11/2026) : le trajet part dès que le type d'engin est choisi (« Autre »
   suffit) et les chiffres du matricule saisis. **Les deux branches peuvent être suivies.** Pour la branche terrain,
   observer : l'application ne montre aucune liste d'engin ; le refus nomme ce qui manque ; dans « Relevés de terrain », la
   commune retrouve l'engin parmi ceux que SIIPI propose (immatriculation terminée par les chiffres saisis) et le rapproche —
   compter les collectes où **aucun** candidat n'est proposé (chiffres mal saisis, engin absent du registre) et celles où il y
   en a **plusieurs**.
5. Constat connu, à observer et non à corriger : la contrainte `selected(., 'bon')` sur l'état du conteneur refuse
   « mauvais » sans message (l'agent lit « Valeur refusée »). Compter combien de fois elle gêne.

### 2.4 Le fond de carte

- Fond **OpenStreetMap** avec attribution, cache borné (100 Mo) des seules tuiles déjà vues ; **aucun préchargement**
  (`README_MOBILE` F4.5, F4.6).
- Le fond **téléchargé à l'avance** que demande F7.1 n'existe pas (P10). Pendant l'essai : noter dans la zone sans réseau
  ce que l'agent voit (fond gris, tuiles vues la veille), et si cela le gêne pour poser ses points.

### 2.5 Le matériel

| Pour | Quoi |
|---|---|
| Chaque engin suivi | Un téléphone de service chargé, un support de tableau de bord, un câble d'alimentation **non branché** pendant la mesure d'autonomie (sinon la consommation n'est pas mesurée : `en_charge_vue`) |
| L'observateur | La [fiche de l'agent](FICHE_AGENT_FR_AR.md) imprimée, le carnet d'essai (§ 3.3), un chronomètre, un second téléphone avec OsmAnd pour la trace témoin (`README_MOBILE` § 6, n° 8) |
| Le directeur | Un poste avec le portail SIIPI pour la validation et l'intégration (F6) |

---

## 3. Déroulé

### 3.1 Jour 0 — préparation sur place (F7.1, F7.2)

1. Installer l'APK sur chaque téléphone ; noter la version de l'APK et le modèle (`T1`…).
2. Autoriser : position « toujours » (ou « pendant l'utilisation » plus la notification du service), notifications
   (Android 13 et plus), micro, appareil photo. Retirer l'application des économiseurs de batterie du fabricant ; noter
   le réglage qu'il a fallu changer (c'est une mesure en soi : il faudra l'écrire dans la notice de diffusion).
3. Chaque agent se connecte **une fois avec réseau**, synchronise, et lit « Dernière synchronisation ».
4. **Prise en main (F7.2), 30 minutes au plus**, avec la fiche : une collecte d'essai dans la cour du dépôt — lancer le
   trajet, poser deux points, couper ici, prendre une note et une photo en objet libre, terminer, voir « Reçue par
   SIIPI ». Cette collecte est **rejetée** par le directeur dans SIIPI (F6) ; elle n'entre pas dans les mesures.
5. **Relever les tracés connus** des circuits de l'essai, avant toute intégration : requête Q0 de
   `requetes_mesures_f7.sql` (exporte `circuits.trace` en GeoJSON). L'import actuel **remplace** l'itinéraire d'un
   circuit (`CADRAGE` § 5.2, constat E4) ; sans cette copie, la comparaison du § 4.4 serait faite contre le tracé relevé
   lui-même.

### 3.2 Jours 1 à N — relevés réels (F7.3)

Sans assistance : l'observateur suit, il ne touche pas au téléphone et ne répond pas à la place de l'écran. Une question
qu'il a fallu poser est un constat (§ 6).

À couvrir sur l'ensemble des jours :

| Situation | Au moins | Ce qu'on regarde |
|---|---|---|
| Tournée complète, écran éteint, téléphone **non branché** | 1 de deux heures (critère de F4) | Trous de trace, autonomie |
| Circuit mixte, coupé en tronçons | 1 | « Couper ici » au bon endroit, tronçons par type dans SIIPI |
| Passage en zone sans réseau | 1 | Rien à faire pour l'agent ; la collecte part seule au retour du réseau |
| Application balayée des récentes pendant la tournée | 1, à la demande de l'observateur, à un moment noté | Le service continue, le journal est rattrapé, pas de doublon |
| Objet libre de chaque nature (note, son, photo, vidéo) | 1 chacun | Arrivés à leur position, sur le bon tronçon |
| Téléphone redémarré, collecte en brouillon | 1 | La collecte se reprend à sa dernière question |
| Trace témoin OsmAnd en même temps | Sur la tournée de deux heures | Longueur, forme, trous |

### 3.3 Le carnet d'essai (tenu par l'observateur, sur papier)

Une ligne par collecte **terminée sur le téléphone** : jour, téléphone (`T1`), engin (identifiant au parc), circuit,
heure de début (à la minute), heure de « Terminer », nombre de points posés, objets libres pris, état lu sur le téléphone
en fin de journée (Brouillon · Terminée · Envoyée · Reçue par SIIPI). **Aucun nom d'agent.** Ce carnet est la seule
référence indépendante de SIIPI pour compter les collectes perdues (§ 4.3).

Pour un échantillon de points (vingt par agent et par jour suffisent), l'observateur chronomètre **de l'appui sur
« Poser un point ici » jusqu'à la dernière réponse du point** (§ 4.1).

### 3.4 Fin de chaque jour

1. Téléphones au Wi-Fi du dépôt : la file d'envoi se vide ; l'observateur note ce qui reste « Envoyée » sans passer à
   « Reçue par SIIPI ».
2. Requêtes Q1 à Q6 ; rapprocher Q1 du carnet.
3. Le directeur ouvre les collectes du jour dans SIIPI (F6) : la mesure « sans aide » commence ici.

### 3.5 Fin de l'essai

Le directeur valide et **intègre** les circuits relevés seul ; l'observateur note chaque hésitation, chaque question,
chaque recours à ce dossier. Puis : requête Q7 (écart aux tracés connus), compte rendu, journal.

---

## 4. Ce qui est mesuré (F7.4) et comment le relever

Les requêtes sont dans [`requetes_mesures_f7.sql`](requetes_mesures_f7.sql). Elles **ne modifient rien** : chacune
tourne dans une transaction en lecture seule, terminée par `ROLLBACK`. Sur l'instance de production :

```bash
docker compose --env-file .env -p siipi -f docker-compose.prod.yml exec -T db \
  psql -U siipi_admin -d siipi_national -v ON_ERROR_STOP=1 \
       -v commune=<identifiant de la commune> -v debut=2026-12-01 -v fin=2026-12-05 \
       -f - < docs/recette/jalon_f/requetes_mesures_f7.sql
```

Le fichier a été éprouvé le 19/11/2026 sur une base jetable bâtie d'après ces hypothèses (une collecte avec trajet, un
point écarté, un trou de 65 s, deux points posés à 1 m et 5 s, un son jamais arrivé, une seconde collecte du même engin
commencée 30 s après) : chaque requête rend la ligne attendue. Il ne l'a pas été contre F2, qui n'existe pas encore.

**Elles sont écrites sur le modèle proposé du cadrage** (`CADRAGE` § 5.1 : `terrain_sessions`, `terrain_points_trace`,
`terrain_troncons`, `terrain_points_releves`, `terrain_medias`) et sur le format envoyé par l'application (`ECARTS`
§§ 2, 8, 9) : F2 n'existait pas quand ce dossier a été écrit. **Avant le jour 1**, lancer la requête de contrôle du
schéma (en tête du fichier) et ajuster les noms de colonnes aux migrations de F2 ; chaque hypothèse est marquée
`-- HYPOTHÈSE` dans le fichier.

**Lignes rouges tenues par les requêtes** (`DEC` § 3, points 1 et 2 non tranchés) : aucune ne lit `depose_par`, aucune ne
joint un compte aux points de trace, aucune ne compte ni ne regroupe par auteur. Tout se regroupe par **jour de Tunis,
engin, circuit, collecte**. Une valeur absente reste absente (règle d'or 1.1) : une batterie non mesurée n'est pas `0 %`,
un circuit sans tracé connu n'a pas d'écart.

### 4.1 Temps de saisie par point

| Source | Mesure | Limite |
|---|---|---|
| Chronomètre de l'observateur (carnet, § 3.3) | Durée de l'appui sur « Poser un point ici » à la dernière réponse du point : médiane et 9ᵉ décile, par agent anonymisé (`A1`…) **dans le carnet seulement** | Échantillon |
| Q5 | Intervalle entre deux points posés successifs d'une même collecte : médiane, 9ᵉ décile | Comprend le trajet entre les points : c'est un majorant, pas le temps de saisie |

L'application ne date pas chaque réponse : la métadonnée `audit`, qui le ferait, est **neutralisée** (elle enregistrerait
la position de l'agent à chaque question, point ouvert 1). Le chronomètre est donc la mesure ; Q5 la recoupe.

### 4.2 Autonomie sur une tournée

Q4 : par collecte avec trajet, durée du trajet, batterie consommée (`trace.batterie` envoyée par l'application,
F4.10), consommation par heure, et le cas « non mesurée » (téléphone mis en charge, niveau illisible) **compté à part**.
À comparer à la trace OsmAnd prise en même temps (`README_MOBILE` § 6, n° 10). Une tournée de deux heures qui finit
au-dessous de 20 % est un constat à consigner.

### 4.3 Collectes perdues ou envoyées en double

| Quoi | Comment |
|---|---|
| **Perdues** | Carnet d'essai (§ 3.3) contre Q1 : chaque collecte terminée sur le téléphone doit avoir sa ligne dans SIIPI (rapprochement par jour, engin, heure de début à la minute). Une ligne du carnet sans ligne dans SIIPI est une **collecte perdue**. Q3 nomme aussi les médias déclarés jamais arrivés |
| **En double** | Q2 : deux collectes de la même commune, du même engin, commencées à moins de 60 s ; deux points de trace d'une collecte au même instant ; deux points posés d'une collecte à moins de 2 m et 10 s. Les identifiants étant tirés sur le téléphone, un renvoi ne crée rien : un doublon trouvé ici est donc **une seconde saisie** (l'agent a recommencé) ou un défaut du rattrapage du journal |
| **Trous de trace** | Q6 : intervalles de plus de 30 s entre deux points gardés hors pause (pour un réglage de 5 s), avec leur heure. À rapprocher de l'heure notée où l'application a été balayée |

Critère de sortie : **zéro** perdue, **zéro** en double. Un seul cas suffit à ne pas clore F7.

### 4.4 Écart avec les tracés déjà connus

Q7, pour chaque collecte rattachée à un circuit dont le tracé a été relevé au jour 0 (Q0) : longueur relevée et longueur
connue, distance de Hausdorff, part du tracé relevé à moins de 25 m du connu, part du connu couverte à moins de 25 m par
le relevé. Points écartés pour leur précision (au-delà de 15 m) **exclus** de la ligne, comptés à part. Calcul en mètres
en UTM 32 N (EPSG:32632), qui couvre la Tunisie.

Lecture : un écart n'est pas une erreur du téléphone. Le circuit connu peut être ancien, ou tracé à la main ; c'est
l'écart lui-même que la plateforme montre (règle d'or 1.5). Le compte rendu dit, circuit par circuit, d'où il vient.

### 4.5 « Sans aide »

Pas de requête : l'observateur note, pendant que le directeur valide et intègre, chaque question posée, chaque geste
fait à sa place, chaque recours à une documentation. Zéro est le critère.

---

## 5. Pendant l'essai : ce qu'on ne fait pas

- Aucune campagne de tests sur la base de la commune (`CLAUDE.md` § 9).
- Aucune modification du formulaire de référence pour « faire passer » un défaut.
- Aucune correction de donnée en base : une collecte fausse se rejette ou se corrige par F6.3, à côté de la donnée brute.
- Aucune capture d'écran qui montre un nom de personne ; aucun export GPX hors du téléphone tant que le point 3 (INPDP)
  n'a pas de réponse (`ECARTS` § 8).
- Aucune requête qui relie un compte à des positions, même « pour comprendre ».

---

## 6. Consigner les défauts (F7.5) — comment

Le journal est `docs/recette/JOURNAL_DES_CORRECTIONS.md`. Il ne se remplit **pas d'avance** : une entrée naît d'un constat.

1. **Sur le terrain**, l'observateur note dans le carnet, en quatre lignes (comme la fiche de R1) : date et heure,
   écran ou geste, ce qu'on voulait faire, ce qui s'est passé et le message affiché. Une question qu'il a fallu poser à
   l'observateur est un constat.
2. **Le soir**, chaque constat devient une entrée du journal, à la suite : identifiant continu (la dernière au
   19/11/2026 est JC-016 : la suivante sera **JC-017**), avec les champs du journal (« Comment consigner »). Pour F7 :
   - **Trouvé par** : « essai terrain F7 » ;
   - **Où** : l'application (*SIIPI Terrain*, version de l'APK, modèle du téléphone `T1`…, écran ou geste avec son
     libellé) ou l'écran du portail (F6), et la commune ;
   - **Portée** : obligatoire ; pour l'application, dire si le défaut touche tous les téléphones ou un modèle, toutes
     les collectes ou un cas (zone sans réseau, application tuée…), et si des données déjà reçues sont fausses ;
   - **Gravité** : bloquant si une collecte est perdue, doublée ou faussée, ou si l'agent ne peut pas finir ;
   - **Contrôle ajouté** : le test Flutter (`mobile/test/…`) ou la campagne (`backend/tests/…`) qui verrait le défaut
     revenir, ou pourquoi aucun ne le peut (canal Android, comportement d'un fabricant).
3. **Aucune donnée personnelle** : ni nom d'agent, ni numéro de téléphone, ni IMEI, ni capture qui en montre un. Un engin
   se désigne par son identifiant au parc, un agent par `A1`, un téléphone par `T1` et son modèle.
4. Les entrées sont écrites par Karim Larguech, ou par Claude à partir du carnet transcrit, et validées par un commit
   à part (« F7 : défauts de l'essai, jour N »).
5. À la fin, le compte rendu reprend la liste des JC ouvertes et les sépare en **à corriger avant diffusion à d'autres
   communes** et **à corriger ensuite** (livrable de `SPEC_F` § F7).

---

## 7. Points ouverts qui restent ouverts

L'essai se fait dans les variantes du cadrage ; il ne tranche rien. Restent écrits comme ouverts, après lui :
points 1 (trace et personne), 2 (noms d'agents), 3 (INPDP), 4 (heure : instant avec décalage, jour de Tunis — variante C),
5 (cinquième rôle), 8 (commune de recette, jusqu'à son choix), 9 (téléphones) de `CADRAGE` § 7. Ce que l'essai
**apprend** sur eux (par exemple : les agents ont-ils besoin de l'équipe sur le téléphone ?) entre au compte rendu,
§ « Ce que l'essai apprend aux points ouverts », pour la décision.

La branche « Collecte depuis le terrain » du formulaire de la FNCT, sans liste d'engin, **n'est plus un point ouvert** :
tranchée le 30/11/2026 par Karim Larguech (l'engin décrit, `DECISIONS_2026-11-12.md` § 4 ; `ECARTS` § 8), après la version 2
du 26/11/2026 (`engin_terrain`), retirée. L'essai observe seulement comment la commune rattache les engins décrits (§ 2.3,
point 4).

---

## 8. Les essais sur téléphone laissés par F3, F4 et F5

Recopiés de `README_MOBILE` § 6, rangés selon le moment où ils se font. **Aucun n'est fait** au 19/11/2026 : l'application
n'a tourné que dans les tests Flutter, contre de faux serveurs et des canaux simulés. Les essais « Avant » se font sur un
banc (un téléphone, une pile de développement, hors tournée) ; un échec y est un défaut à corriger **avant** d'emmener
l'application chez de vrais agents.

| N° | Sous-jalon | Essai | Quand | Bloqué par |
|---|---|---|---|---|
| 1 | F3 | Critère de sortie de F3 en vrai : mode avion, formulaire de référence rempli avec une photo, terminer, couper le mode avion sans toucher à l'application ; collecte et photo arrivées dans la zone de dépôt | Avant | F2 (P1) |
| 2 | F3 | Canal Android (`MainActivity.kt`, jamais compilé) : réseau et Wi-Fi au passage du mode avion, autorisation de position, position GPS seule sans services Google Play, premier point en intérieur | Avant | P8 |
| 3 | F3 | Écran de collecte : la **fenêtre de carte reste fixe** pendant le défilement des questions, **la carte reste vivante** dedans ; petit téléphone, portrait, FR et AR, clavier ouvert ; tuiles OSM avec attribution | Avant, puis observé pendant | P8 |
| 4 | F3 | Photo : appareil photo, taille et poids réels à 2048 px, rotation, retour quand Android a tué l'application (`retrieveLostData`) | Avant | P8 |
| 5 | F3 | File d'envoi application en arrière-plan (écart au critère de F3, `ECARTS` § 6) | Pendant | P1 |
| 6 | F3 | Keystore après redémarrage ; reprise d'une collecte après que l'application a été tuée | Avant | P8 |
| 7 | F3 | Durées du cadrage § 6 (7 jours hors réseau, morceaux de 1 Mo, 2048 px) mesurées sur les téléphones relevés | Pendant | P7 |
| 8 | F4 | Critère de sortie de F4 : tournée réelle de **deux heures écran éteint**, comparée à une trace OsmAnd prise en même temps | Pendant | P4 (une tournée réelle est une trace en commune réelle) |
| 9 | F4 | Service de trace (`ServiceTrace.kt`, jamais compilé) : notification permanente, autorisations (Android 13 et plus), survie écran éteint, application balayée puis tuée, rattrapage du journal, économiseurs de batterie | Avant (hors tournée), puis pendant | P8 |
| 10 | F4 | Réglages : 5 s et 10 m ; seuil de 15 m (part des points écartés en ville dense) ; batterie sur deux heures contre OsmAnd | Pendant | P4 |
| 11 | F4 | Carte en direct : fluidité du trait sur deux heures, tuiles du cache réaffichées sans réseau, couper ici et poser un point d'une main, FR et AR | Pendant | P4 |
| 12 | F4 | Export GPX ouvert dans OsmAnd ou JOSM : segments, points posés, heures | Avant (trace d'essai hors tournée) | P8 ; hors du téléphone seulement après P4 |
| 13 | F5 | Critère de sortie de F5 en vrai : pendant une trace, note, son, photo et vidéo sans quitter la collecte ; arrivés à leur position sur le tracé | Avant, puis pendant | P1 |
| 14 | F5 | Son (`MediaRecorder`, jamais compilé) : autorisation du micro, arrêt à 120 s et 8 Mo, `.m4a` lisible sans position, écran éteint, activité détruite pendant un son, retour d'Android | Avant | P8 |
| 15 | F5 | Vidéo : durée bornée à 30 s (une vidéo de 45 s doit être refusée par la durée lue dans le fichier), poids réel, conteneur, métadonnées de lieu écrites par l'appareil photo | Avant | P8 |
| 16 | F5 | La trace continue pendant que l'appareil photo est au premier plan ; retour à l'écran de collecte sans perdre la saisie | Avant, puis pendant | P8 |

Chaque essai fait se note au compte rendu (§ « Essais sur téléphone ») : fait ou non, téléphone, résultat, JC ouverte.
