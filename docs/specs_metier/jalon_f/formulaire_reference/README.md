# Formulaire de référence — « Collecte des données primaires » (formulaire de la FNCT)

**Adopté le 16/11/2026.** Karim Larguech a remis le formulaire de la FNCT avec cette consigne : « voici le xls type donc ne développe pas un
formulaire ». Il est donc pris **tel quel** : c'est SIIPI qui le lit, pas le formulaire qui s'adapte à SIIPI. Il remplace
`releve_circuit_reference.xlsx`, écrit en F0 d'après le cadrage, et ses deux CSV d'exemple, retirés du dépôt.

**Version 2, décision du 26/11/2026** (Karim Larguech, validée par écrit). La version 2 est la version 1 plus **une ligne**, dans la branche
« Collecte depuis le terrain » (groupe `group_kp8ox73` « Engins »), juste après `Type_d_engin` et sa question « Autre » : type
`select_one_from_file engins.csv`, name `engin_terrain`, label « Engin », required `false`, choice_filter `type_engin=${Type_d_engin}`.
**Pourquoi :** dans cette branche, la version 1 ne demande qu'un type d'engin, jamais un engin de la liste ; or une trace exige un engin
désigné ou proposé (point ouvert 1, variante B du cadrage § 1.4) : l'agent ne pouvait jamais y enregistrer de trajet (constaté sur émulateur
le 26/11/2026). C'est la seule modification ; le reste du fichier est celui de la FNCT. Depuis cette décision, la version 2 est le formulaire
de référence **et** le formulaire type, jusqu'au 30/11/2026.

**Retour à la version 1, décision du 30/11/2026** (Karim Larguech, par écrit ; `DEC` § 4). Dans la branche « Collecte depuis le
terrain », l'application n'affiche **aucune liste d'engin** : le type d'engin choisi (`Type_d_engin`, « Autre » compris) et les chiffres du
matricule (`chiffres_matricule`) **décrivent** l'engin, et le trajet part. SIIPI le lit dans la version 1 telle que la FNCT l'a remise
(`definition.engin_decrit`, `DEFINITION` § 5.1) ; la commune rattache l'engin décrit dans « Relevés de terrain », jamais d'office. La
version 1 redevient le formulaire de référence **et** le formulaire type ; la version 2 est archivée.

| Fichier | Contenu |
|---|---|
| `collecte_donnees_primaires_fnct.xlsx` | **Version 1** (16/11/2026), redevenue le formulaire de référence le 30/11/2026 : le XLSForm de la FNCT tel que Kobo l'exporte. SHA-256 `534bba4fa428dc3b9cb0ff1346e7f18d11a6d49236579b9e6ea34cb2ef921847` |
| `archives/collecte_donnees_primaires_fnct_v1.xlsx` | La même version 1, gardée à la place où elle était archivée du 26 au 30/11/2026. SHA-256 `534bba4f…` |
| `archives/collecte_donnees_primaires_fnct_v2.xlsx` | Version 2 (26/11/2026), la version 1 plus `engin_terrain` ; référence du 26 au 30/11/2026, gardée — rien ne s'efface. SHA-256 `b784cecb7f76fd1376551f3ebc33379cf90729f97b89e03aeaf1ee56dd905814` |

La version 1, octet pour octet, est chargée par le seed comme **formulaire type « Collecte des données primaires » / « جمع المعطيات
الأولية »**, code `collecte_donnees_primaires` (`backend/seed/data/formulaires_types/`, `backend/seed/formulairesTypes.ts`), et téléversée
par la campagne `formulaires-terrain` (`backend/tests/donnees/`), qui vérifie son empreinte (celle du fichier de la campagne et celle du
fichier du seed), l'absence d'`engin_terrain` et l'engin décrit. Sur une base qui porte la version 2 publiée, le seed inscrit la version 1
comme version suivante, publiée, et **retire la version 2 avec son motif** (la décision du 30/11/2026), jamais effacée — comme il avait
retiré la version 1 le 26/11/2026 ; aucune migration n'est nécessaire. Il ne porte aucune donnée personnelle : des gouvernorats, des
communes et des listes de choix.

Les numéros de ligne qui suivent sont ceux de la **version 1** (dans la version 2, ils valent un de plus à partir de `survey:52`).

Renvois : `survey:N` = ligne N de la feuille `survey` (ligne 1 = en-têtes) ; `DEC` = `../../DECISIONS_2026-11-12.md` ;
`CADRAGE` = `../F0_CADRAGE.md` ; `DEFINITION` = `../DEFINITION_FORMULAIRE.md`.

## 1. Ce qu'il contient

Trois feuilles : `survey` (79 lignes de questions ; 80 dans la version 2), `choices` (418 choix, 15 listes), `settings` (le seul réglage `style`).

| Bloc | Lignes | Contenu |
|---|---|---|
| Métadonnées | `survey:2-9` | `start`, `end`, `today` ; `start-geopoint`, `username`, `deviceid`, `phonenumber`, `audit` |
| « Commune » | `survey:10-19` | Gouvernorat puis commune (listes `gouv` et `commune`, filtrées par `gouv_id`), leurs identifiants et noms calculés |
| « Circuit » | `survey:20-47` | Nom du circuit, date (cachée), type de circuit, aiguillage « Comment souhaitez-vous alimenter les données ? » |
| … « Télécharger depuis la plateforme » | `survey:25-46` | Engin choisi dans `engins.csv` (filtré par commune et type), son matricule par `pulldata('engins', …)` ; la répétition `personnel_grp` : fonction, chauffeur, agent ou autre choisis dans `personnel.csv`, leurs noms par `pulldata('personnel', …)` ; `nb_chauffeurs`, `nb_agents` (« un seul chauffeur ») |
| « Collecte depuis le terrain » | `survey:48-64` | Engin : type (`Type_d_engin`, et « Autre »), état, chiffres du matricule (`survey:53`), photo — **l'engin décrit** (`survey:50` et `53`, décision du 30/11/2026), aucune liste ; groupe « Personnel » (Nom et Prénom, fonction, photo) |
| `trajet` | `survey:65` | `geotrace`, à la racine ; son réglage écrit par Kobo dans `default` : `unset capture=location interval=5` |
| « Points » (`group_yr3lt49`) | `survey:66-80` | Répétition : position (`geopoint`), identifiant `PT-n`, type de point (choix multiple), type, capacité, état de conteneur, photo, déchets hors conteneur, signalisation, date (cachée), photo, son |

## 2. Comment SIIPI le lit

Le contrôle (`backend/src/services/xlsform.ts`) l'accepte : **0 erreur, 18 avis, 21 éléments neutralisés, 42 questions** (le 30/11/2026 ;
le 16/11/2026, 17 avis : le dix-huitième dit l'engin décrit, `survey:50` et `53` ; avant l'adaptation, elle recevait 22 erreurs et 5 avis ;
la version 2 le 27/11/2026, 17 avis, 43 questions). Ce qu'il lit et que le cadrage du 13/11 refusait (`CADRAGE`, note du
16/11/2026 aux §§ 3 et 4) :

| Usage du formulaire | Lecture de SIIPI | Où c'est écrit |
|---|---|---|
| `settings` sans `form_id` ni `form_title` | L'identifiant et le titre viennent du code et des titres donnés au téléversement (le seed donne `collecte_donnees_primaires` et les deux titres), sinon du nom du fichier ; un avis le dit | `DEFINITION` § 1 |
| `choice_filter` `gouv_id=${gouvernorat}` (`survey:15`), `id_commune=${commune} and type_engin=${type_engin}` (`survey:31`), `type_engin=${Type_d_engin}` (`survey:52` de la version 2, retirée) | Un nom nu est une colonne de la liste filtrée (sémantique ODK), même quand une question porte le même nom | `DEFINITION` § 2 |
| `engins.csv`, `pulldata('engins', 'matricule', 'name', ${engin})` (`survey:29, 31, 52`) | Servi depuis `siipi_engins` de la commune de l'agent : `name`, `label`, `matricule` ← `immatriculation`, `id_commune` ← code municipal de la commune, `type_engin` ← `type` ; la correspondance est dans `definition.fichiers` | `DEFINITION` § 4.1 |
| `default` du `trajet` : `unset capture=location interval=5` (`survey:65`) | Lu comme réglage du trajet : un point toutes les 5 s (`trace.reglage_kobo`), sorti de `defaut`, jamais refusé | `DEFINITION` § 5 |
| Répétition des points nommée `group_yr3lt49`, pas `point` (`survey:66`) | Repérée parce qu'elle contient un `geopoint` ; `definition.point` vaut `group_yr3lt49` (avis) | `DEFINITION` § 5 |
| `style`, contraintes sans message (`survey:53, 73`), aucun libellé arabe | Des avis : le style n'est pas appliqué, l'agent lira « Valeur refusée », le formulaire s'affiche en français | `CADRAGE` § 3 |

## 3. Ce qui est neutralisé, et pourquoi

Un élément neutralisé reste dans la définition, à sa place, marqué (`neutralise` : motif en français et en arabe, point ouvert) ; il n'est
**jamais affiché par l'application, jamais collecté, jamais envoyé**. Les lignes rouges de `DEC` § 3 tiennent tant que les points 1 et 2 ne
sont pas tranchés : aucune trace ni aucun point rattaché à une personne nommée, aucun nom d'agent servi au téléphone. Si la FNCT les tranche
autrement, la marque se lève sans que ce fichier change. Chaque neutralisation a son avis (`DEFINITION` § 8).

| Élément | Lignes | Raison | Point ouvert |
|---|---|---|---|
| `username`, `deviceid`, `phonenumber` | `survey:6-8` | Désignent la personne qui saisit, ou son téléphone | 1 et 2 |
| `audit` | `survey:9` | Enregistrerait la position de l'agent à chaque question | 1 |
| `start-geopoint` | `survey:4` | La position est prise par le trajet et par chaque point, jamais au nom de l'agent | 1 |
| `personnel_grp` et ses huit questions (fonction, chauffeur, agent, autre — dans `personnel.csv` —, `id_personnel`, `nom_personnel` par `pulldata('personnel', …)`, `est_chauffeur`, `est_agent`) | `survey:34-42` | Des agents choisis par leur nom ; **`personnel.csv` n'est jamais servi** | 2 |
| `nb_chauffeurs`, `nb_agents` | `survey:44-45` | Comptent les agents nommés de `personnel_grp` ; la contrainte « un seul chauffeur » (`survey:35`) s'y réfère | 2 |
| Groupe « Personnel » (`group_ps78j60`) : Nom et Prénom, fonction, autre, photo | `survey:58-62` | Un nom saisi et la photo d'une personne (`CLAUDE.md` § 2) | 2 |

Soit 21 éléments. Le reste du formulaire est lu et servi tel quel, y compris les listes `gouv` et `commune` (des noms de lieux, dans un
fichier de données : aucun nom de gouvernorat n'entre dans le code).

## 4. Constats, non corrigés

Le formulaire ne se modifie que par une décision écrite (la version 2 du 26/11/2026, puis le retour à la version 1 le 30/11/2026) ; ce qui suit est dit, pour
être réglé ailleurs ou par la FNCT.

- **Types d'engin.** Les choix `benne` et `tracteur` de la liste `type_engin` (`choices:380-381`) ne sont pas les types de SIIPI
  (`vehicules.type` : `benne_tasseuse`, `tracteur`, `camion`…). Réglé au service de la liste (migrations 117 et 118) : la colonne
  `type_engin` d'`engins.csv` porte la catégorie du formulaire (`app.type_formulaire_engin`), et le filtre de `survey:31` retient une
  benne tasseuse.
- **« Autre » comme type d'engin** (branche terrain). Aucun engin de SIIPI n'a la catégorie `OTHER` : avec les chiffres du matricule,
  « Autre » suffit à décrire l'engin et la trace part ; parmi les engins que SIIPI propose à la commune, aucun n'a alors le même type
  (« type non classé » ou « autre type »). La question texte « Autre » (`survey:51`) précise le type, elle n'est pas exigée.
- **Chiffres du matricule** (`survey:53`, `integer`, contrainte `regex(., '^\d{4,6}$')`) : un entier perd un zéro de tête (« 0123 »
  devient « 123 ») ; SIIPI propose alors les engins dont l'immatriculation se termine par « 123 », la commune juge.
- **Commune.** L'agent choisit son gouvernorat et sa commune (`survey:11-17`) ; `engins.csv` ne porte que la commune de son compte. S'il
  choisit une autre commune, la liste des engins est vide.
- **Dates cachées.** `survey:22` et `survey:77` (`relevant = false()`, `once(now())`) : l'application prend l'heure elle-même (`CADRAGE`
  § 5.4) ; ces questions restent sans effet.
- **Contrainte `selected(., 'bon')`** (`survey:73`) : elle refuse « mauvais », que la photo de `survey:74` prévoit. Sans message.
- **Noms automatiques** (`group_fe49x53`, `_tat`, `Capacit`) : gardés tels quels ; ce sont ceux qu'on lira à l'export.
- **Ouverture dans Kobo.** Le fichier vient de Kobo ; sa prévisualisation demande ses fichiers joints (`engins.csv`, `personnel.csv`),
  que le dépôt ne porte pas — `personnel.csv` nomme des agents. Le critère de F0 (« s'ouvre sans erreur dans Kobo ») reste à confirmer par
  une personne.
