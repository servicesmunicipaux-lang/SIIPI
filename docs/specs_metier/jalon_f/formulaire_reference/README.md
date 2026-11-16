# Formulaire de référence « relevé de circuit » — jalon F, F0.2

État : **proposition, à valider par la FNCT.** Rien ici n'est une décision. Établi le 13/11/2026, corrigé le 16/11/2026 après relecture (défauts D1 à D12).

Ce formulaire **suit** `../F0_CADRAGE.md` : le cadrage propose, le formulaire illustre. Si la FNCT retient autre chose, il se régénère. Les sept points ouverts de `DEC` § 3 ne sont pas tranchés ici ; les lignes rouges de `SPEC_v0.16.md` tiennent (aucun nom d'agent, aucune trace rattachée à une personne).

Renvois : `v3:N` = ligne N de la feuille `survey` de `test_v3.xlsx` (formulaire Kobo d'origine, hors dépôt) ;
`ref:N` = ligne N de la feuille `survey` de `releve_circuit_reference.xlsx` (ligne 1 = en-têtes) ; `choices:N` = ligne N de sa feuille `choices` ;
`SPEC_F` = `../../SPEC_F_releve_terrain.md` ; `DEC` = `../../DECISIONS_2026-11-12.md` ; `CADRAGE` = `../F0_CADRAGE.md` ;
`028`, `031`, `032`, `087` = migrations de `backend/migrations/` portant ce numéro.

## 1. Ce qu'est ce dossier

| Fichier | Contenu |
|---|---|
| `releve_circuit_reference.xlsx` | XLSForm (feuilles `survey`, `choices`, `settings`) : 47 lignes de questions, 36 choix, 9 listes ; version `2026111601` |
| `siipi_engins.csv` | Exemple : trois engins **fictifs** (`X001` à `X003`) et la ligne `autre`. Colonnes `name, label, immatriculation, type, classe_collecte, capacite_m3` (`CADRAGE` § 4.2) |
| `siipi_circuits.csv` | Exemple : trois circuits **fictifs** (`Y001` à `Y003`) et la ligne `autre`. Colonnes `name, label, code, mode_collecte, poste, voyages_par_jour, vehicule_id` (`CADRAGE` § 4.2) |

Les deux CSV : UTF-8 sans BOM, virgule, fins de ligne LF, sans colonne `id_commune`. Leurs valeurs sont fictives mais admises par la base :
`type` parmi `vehicules_type_valide` (`032:99-113`) ; `classe_collecte` parmi les codes de `classes_engins` et compatible avec le type,
volume dans la plage de la classe (`087:53-71`) ; `mode_collecte` parmi `028:55` ; `poste` parmi `031:65` ; `voyages_par_jour` de 1 à 6 (`028:59`).

Il n'y a **plus** de `siipi_personnel.csv` : la liste est réservée mais non servie tant que le point ouvert 2 n'est pas tranché (`CADRAGE` § 1.5).

Le formulaire sert au critère de sortie de F0 : « le formulaire de référence s'ouvre sans erreur dans Kobo » (`SPEC_F:211`).
Ce contrôle revient à une personne (§ 9). Aucun code applicatif, aucune migration.

## 2. Structure

| Bloc | Lignes | Contenu |
|---|---|---|
| Métadonnées | `ref:2-4` | `start`, `end`, `today` |
| `circuit` (groupe) | `ref:5-25` | Circuit choisi dans `siipi_circuits.csv`, ou `autre` et son nom ; engin ; trois effectifs |
| `bloc_engin` (groupe) | `ref:8-21` | Classe de collecte, engin choisi dans `siipi_engins.csv` (filtré par classe), immatriculation lue par `pulldata` |
| `engin_hors_liste` (groupe) | `ref:15-20` | Affiché si `${engin} = 'autre'` : chiffres du matricule, photo (la classe est déjà prise en `ref:9`) |
| Équipe | `ref:22-24` | `nb_chauffeurs` (au plus 1), `nb_agents`, `nb_autres` : des effectifs, aucun nom |
| `trajet` (`geotrace`) | `ref:26` | À la racine, `default` et `parameters` vides |
| Réglages de la trace | `ref:27-28` | `trajet_intervalle_s` = 5 ; `trajet_distance_m` vide (option B de `CADRAGE` § 4.3) |
| `troncon` (groupe) | `ref:29-32` | Type de collecte du tronçon, observation |
| `point` (répété) | `ref:33-48` | Position, identifiant `PT-n`, type de point (choix unique), contenant, matériau, capacité, état, déchets, signalisation, photo, son |

## 3. Correspondance ancien nom → nouveau nom

### Questions et groupes

| Ancien (`v3`) | Nouveau (`ref`) | Remarque |
|---|---|---|
| `group_fe49x53` « Circuit » (20) | `circuit` (5) | |
| `Nom_de_circuit` (21) | `circuit_releve` (6) et `nom_circuit_autre` (7) | Texte libre → choix dans `siipi_circuits.csv` (`CADRAGE` § 2.1) ; le texte ne reste que pour `autre`. Libellés « Circuit relevé » et « Nom du circuit hors liste » (ancien : « Nom de circuit ») |
| `Type_de_circuit` (23) | — | Retiré : le mode de collecte est porté par `siipi_circuits.csv` (`mode_collecte`) et, sur le terrain, par le tronçon (`ref:30`) |
| `group_kc7qe91`, `group_uk74x76`, `group_kp8ox73` (25, 26, 49) | `bloc_engin` (8) | Les deux blocs « Engins » n'en font qu'un. `engin` est déjà le nom de la question : pyxform refuse un groupe du même nom |
| `type_engin` (27) et `Type_d_engin` (50) | `classe_engin` (9) | Liste `classe_collecte` : les six classes de `classes_engins` (`087:53-71`) au lieu de « benne », « tracteur ». Libellé « Classe de collecte de l'engin » (ancien : « Type d'engin ») ; `randomize=false` retiré (sans effet) |
| `Autre` (51) | — | Retiré : la classe couvre aussi l'engin hors liste. Son libellé était devenu « Autre type d'engin, à préciser » dans la version du 13/11 |
| `id_engin` (28) | inchangé (10) | |
| `matricule_engin` (29) | inchangé (11) | `pulldata('engins', 'matricule', …)` → `pulldata('siipi_engins', 'immatriculation', 'name', ${engin})` |
| `nom_type_engin` (30) | `nom_classe_engin` (12) | Porte sur `${classe_engin}` |
| `engin` (31) | inchangé (13) | `engins.csv` → `siipi_engins.csv` ; filtre `classe_collecte=${classe_engin} or name='autre'` |
| `note_engin` (32) | inchangé (14) | `relevant` : `${engin} != '' and ${engin} != 'autre'` (la note ne s'affiche plus vide avant le choix). Libellé « Engin : ${id_engin}, matricule ${matricule_engin} » |
| `group_mb2qr63` « Collecte depuis le terrain » (48) | `engin_hors_liste` (15) | `relevant` : `${engin} = 'autre'` au lieu de l'aiguillage. Libellé « Engin hors liste » |
| `Etat` (52) | — | Retiré : `CADRAGE` § 2.1 ne demande pour l'engin hors liste que classe, immatriculation, photo |
| `chiffres_matricule` (53) | inchangé (16) | Type `integer` → `text` : « 0123 » ne perd plus son zéro ; contrainte `regex(., '^\d{4,6}$')` inchangée ; message ajouté (FR, AR). Libellé « Saisir les 4 à 6 chiffres du matricule (sans le code) » (ancien : « Veuillez saisir… ( sans code) ») |
| `calculation` (54) | `matricule_saisi` (17) | Espace initial de la formule retiré |
| `_calculation` (55) | `note_matricule_saisi` (18) | Libellé « Matricule : ${matricule_saisi} » (ancien : `${calculation}`) |
| `Photo_001` (56) | `photo_engin` (19) | Libellé « Photo de l'engin » |
| `personnel_grp` et ses questions, `nb_chauffeurs`, `nb_agents` (34-45) | `nb_chauffeurs`, `nb_agents`, `nb_autres` (22-24) | Le bloc nominatif est retiré (§ 4). Trois `integer` ; `nb_chauffeurs` garde la contrainte « un seul chauffeur » (`. <= 1`) et son message FR/AR |
| `trajet` (65) | `trajet` (26) | Réglages sortis de `default` (§ 5). Libellé « Trajet » (ancien : « trajet ») |
| — | `trajet_intervalle_s`, `trajet_distance_m` (27, 28) | Ajoutés (`CADRAGE` § 4.3, option B) |
| — | `troncon`, `type_collecte_troncon`, `observation_troncon` (29-31) | Ajoutés (`SPEC_F:204`) |
| `group_yr3lt49` « Points » (66) | `point` (33) | |
| `Localisation` (67) | `localisation` (34) | |
| `calculation_point` (68) | `id_point` (35) | |
| `ID_calculation_point` (69) | `note_id_point` (36) | Libellé « ID : ${id_point} » (ancien : « ID: ») |
| `Point` (70) | `type_point` (37), `type_point_autre` (38), `contenant` (39) | `select_multiple` → `select_one` sur les neuf types de `028:135-145` ; « Autre » demande une précision ; le contenant (conteneur, poubelle, conteneur privé, demi-fût) devient une question à part, affichée pour un point de collecte. Libellé « Type de point » (ancien : « Point ») |
| `Type` (71) | `materiau_conteneur` (40) | `select_multiple` → `select_one`. `relevant` : `${contenant} = 'conteneur'`. Libellé « Type de conteneur » |
| `Capacit` (72) | `capacite` (41) | `select_multiple` → `select_one`. `relevant` sur le contenant. Libellé « Capacité » |
| `_tat` (73) | `etat_point` (42) | `select_multiple` → `select_one` (un état ne peut être « bon » et « mauvais » à la fois). Contrainte retirée (§ 4). Libellé « État » (ancien : « Etat ») |
| `Point_and_shoot_Use_mera_to_take_a_photo` (74) | `photo_etat` (43) | Libellé « Photo de l'état » ; ses `selected()` restent valides sur un `select_one` |
| `Type_001` (75) | `type_dechets` (44) | `relevant` : `${type_point} = 'hors_conteneur'`. Libellé « Type de déchets » |
| `Type_signalisation` (76) | `type_signalisation` (45) | `relevant` : `${type_point} = 'autre'` (§ 6). Libellé « Type de signalisation (si le point est une signalisation) » |
| `Enter_a_date_and_time_001` (77) | — | Retiré : l'heure est prise par l'application (`CADRAGE` § 2.2, § 5.4) |
| `photo` (78) | `photo_point` (46) | |
| `Audio` (79) | `audio_point` (47) | Libellé « Enregistrement audio » |

`Enter_a_date_and_time` (22), la date du relevé, est retirée pour la même raison que la date du point.

### Listes de choix

| Ancienne | Nouvelle | Choix |
|---|---|---|
| `df9wa69` | `type_collecte` | `porte___porte` → `porte_a_porte` ; `apport_volontaire` → `conteneurs`. Libellés : « porte à porte » → « Porte à porte », « apport volontaire » → « Conteneurs ». Sert à `type_collecte_troncon` seul |
| `type_engin`, `mi5oe36` | `classe_collecte` | Les six codes de `classes_engins`, libellés FR et AR repris de `087:53-71` |
| `fonction_pers` | — | Retirée avec le bloc nominatif |
| `cn02c27`, `ee9wp18` | `etat` | `option_1` → `bon`, `option_2` → `mauvais` ; libellé « Bon␠ » sans son espace final |
| `zr6co26` (douze choix) | `type_point` (neuf) et `contenant` (quatre) | Correspondance de `CADRAGE` § 2.2 : `parc` → `parc_municipal` ; `point_de_d_part` → `debut_collecte` ; `fin_de_collecte` → `fin_collecte` ; `centre_de_transfert` → `centre_transfert` ; `d_chets_hors_conteneur` → `hors_conteneur` ; `point_noir`, `point_de_collecte` inchangés (libellés : « point noir » → « Point noir », « Parc » → « Parc municipal », « Déchets hors conteneur » → « Dépôt hors conteneur ») ; `conteneur`, `poubelle`, `conteneur_priv`, `demi_f_t` → `point_de_collecte` et le contenant `conteneur`, `poubelle`, `conteneur_prive`, `demi_fut` ; `point_de_signalisation` → `autre` (à valider par un chef de dépôt). `porte_a_porte` et `autre` viennent de `028` |
| `qs3ho94` | `materiau_conteneur` | Libellé « Metallique » → « Métallique » |
| `ez9nj84` | `capacite` | — |
| `jk5lz05` | `type_dechets` | `d_chets_m_nagers_et_assimil_s` → `dechets_menagers_assimiles` ; `d_chets_de_construction` → `dechets_de_construction` (double espace du libellé retiré) ; `d_chet_vert` → `dechet_vert` |
| `gr9gx84` | `type_signalisation` | `c_der_le_passage` → `ceder_le_passage` |

## 4. Ce qui a été retiré, et pourquoi

| Retiré | Renvoi | Raison |
|---|---|---|
| Groupe « Commune » : `gouvernorat`, `commune`, leurs calculs et leurs notes | `v3:10-19` | Le compte de l'agent est rattaché à une commune (`SPEC_F:185`) |
| Listes `gouv` (24 lignes) et `commune` (350 lignes), colonne `gouv_id` | `choices` | Sans objet ; aucun nom de gouvernorat hors de la base (`CLAUDE.md`, v0.15.41) |
| `id_commune=${commune}` dans les `choice_filter`, colonne `id_commune` des CSV | `v3:31, 36-38` | SIIPI ne remplit la liste que pour la commune de l'agent (`SPEC_F:203`) |
| `username`, `deviceid`, `phonenumber`, `audit`, `start-geopoint` | `v3:4, 6-9` | Désignent une personne, un téléphone ou sa position. Lignes rouges gardées tant que les points ouverts 1 et 2 (`DEC:33-34`) ne sont pas tranchés |
| Aiguillage `Comment_souhaitez_vous_aliment` et sa liste `kq21v59` | `v3:24, 25, 48` | Remplacé par le choix `autre` de chaque liste `siipi_` (`CADRAGE` § 4.3) |
| Bloc nominatif `personnel_grp` (fonction, chauffeur, agent, autre, leurs calculs), liste `fonction_pers`, fichier `siipi_personnel.csv` | `v3:34-45` | Point ouvert 2 (`DEC:34`) : aucun nom d'agent saisi, chargé ou envoyé. Remplacé par trois effectifs (`CADRAGE` § 1.5, option A). Si la FNCT retient l'option C, le bloc revient avec `siipi_personnel` |
| Groupe « Personnel » saisi sur le terrain : `Nom_et_Pr_nom`, `Fonction`, `Autre_001`, `Photo_002`, liste `se9ab69` | `v3:58-63` | Un nom saisi et la photo d'une personne : point ouvert 2, `CLAUDE.md` § 2 |
| `Type_de_circuit` | `v3:23` | Porté par `siipi_circuits.csv` et par le tronçon |
| `Etat` de l'engin hors liste | `v3:52` | Hors du contenu proposé par `CADRAGE` § 2.1 |
| `Autre` (type d'engin à préciser) et `randomize=false` | `v3:50, 51` | La classe remplace le type ; `randomize=false` est sans effet |
| Contrainte `selected(., 'bon')` sur l'état | `v3:73` | Elle interdit « mauvais », que la photo de `v3:74` prévoit. Sans message. À confirmer par un chef de dépôt |
| Les deux dates saisies et leur `relevant = false()` | `v3:22, 77` | L'heure est prise par l'application (`CADRAGE` § 5.4) |
| Feuille `settings` : `style = theme-grid no-text-transform` | `settings:2` | Propre au rendu web de Kobo |
| Colonne `file` | `survey` | Vide partout |
| Réglages `unset capture=location interval=5` dans `default` | `v3:65` | `default` n'est pas le lieu des réglages ; `unset` n'est pas un réglage connu |

Ajouts, hors renommage : `nom_circuit_autre`, `nb_autres`, `trajet_intervalle_s`, `trajet_distance_m`, le groupe `troncon`, `type_point_autre`, `contenant`, la ligne `autre` des deux CSV, les messages de contrainte arabes, les libellés arabes.

## 5. Éléments hors sous-ensemble : sort proposé, à décider en F0.3

| Élément | Sort dans ce formulaire | À décider en F0.3 |
|---|---|---|
| `start`, `end`, `today` (`ref:2-4`) | **Gardés.** Seuls types hors du sous-ensemble de `SPEC_F:93-101` | Les supporter (proposition de `CADRAGE` § 3.2), ou les retirer |
| `username`, `deviceid`, `phonenumber`, `audit`, `start-geopoint` | Retirés | Les refuser au téléversement, avec leur message (`CADRAGE` § 3.2) |
| `false()` | Retiré, avec les deux dates | `CADRAGE` § 3.6 propose de supporter `not()`, `true()`, `false()` |
| `settings.style` | Retiré | L'ignorer avec un avis (`CADRAGE` § 3.7) |
| `or_other` | Absent de `test_v3.xlsx` ; `OTHER` devient `autre` | Le refuser (`CADRAGE` § 3.1) |
| Réglages de la trace | pyxform 4.5.0 **refuse** `interval` et `capture` dans `parameters` d'un `geotrace` (§ 8). `parameters` est vide ; l'intervalle (5 s, valeur de `v3:65`) est porté par `trajet_intervalle_s` ; `trajet_distance_m` est un calcul vide (jamais 0 : le réglage par distance n'est pas employé) | La convention « colonne `parameters` » (`SPEC_F:206`) ne tient pas telle quelle : option B de `CADRAGE` § 4.3, à valider |
| Opérateurs `.`, `..`, `${}`, `and`, `or`, `=`, `!=`, `<=` | Employés | Nommés dans `CADRAGE` § 3.6 |

## 6. Écarts restants et questions

| Sujet | Ce formulaire | Question |
|---|---|---|
| Type de collecte du tronçon | `porte_a_porte`, `conteneurs` | `028:55` admet aussi `mixte`, valeur d'un circuit ; `CADRAGE` § 2.1 propose les deux premières pour un tronçon. `mixte` reste admis dans `siipi_circuits.csv` (`Y003`) |
| Choix `autre` de `type_point` | Choix ordinaire | Réservé dans une liste `siipi_` seulement (`CADRAGE` § 4.1) : ici, il ne crée aucun élément proposé |
| Type de signalisation | Affiché pour un point `autre` | `028:135-145` n'a pas de type « signalisation » : la question s'affiche pour tout point `autre`. À valider par un chef de dépôt (`CADRAGE` § 2.2) |
| Format du matricule | Liste : « 000 TU 0001 » ; saisie : `02-` + 4 à 6 chiffres (`ref:16-17`) | Deux formats pour une même donnée, hérités de `test_v3.xlsx` |
| Ligne `autre` | Dans les fichiers d'exemple ; filtre `… or name='autre'` (`ref:13`) | SIIPI la pose en fin de liste servie (`CADRAGE` § 4.3) |
| Effectifs | `nb_chauffeurs` borné à 1 ; aucun minimum, aucun champ obligatoire | Hérité de la règle « un seul chauffeur » de `test_v3.xlsx` |
| `siipi_points` | Non employée : absente de `test_v3.xlsx` | — |
| `bloc_engin`, `circuit_releve`, `classe_engin` | Noms ordinaires | Aucun n'est réservé (`CADRAGE` § 4.1) |

## 7. Arabe

Les libellés arabes ont été écrits sans relecture par un arabophone : **tous sont à relire**, sauf les libellés des six classes, repris tels quels de `087:53-71`. Vocabulaire retenu : « النفايات » (déchets), « الآلية » (engin), « الرقم المنجمي » (matricule), « المسار » (circuit), « خط السير » (trajet), « المقطع » (tronçon).

Aucune cellule arabe n'est vide : aucun choix ne s'affiche plus « - » en arabe. Les cinq traductions proposées par la relecture pour les cellules vides du 13/11, **à relire par un arabophone** :

| Cellule du 13/11 | Proposée | Sort dans ce formulaire |
|---|---|---|
| `type_collecte` / `apport_volontaire` « Apport volontaire » | « الجلب الطوعي » | Sans emploi : le choix devient `conteneurs`, « الحاويات » (`choices:3`) |
| `type_engin` / `benne` « Benne » | « شاحنة قلابة » | Sans emploi : la liste devient celle des classes, libellés arabes de `087` (`choices:4-9`) |
| `nature_point` / `poubelle` « Poubelle » | « سلة مهملات » | Employée : `contenant` / `poubelle` (`choices:22`) |
| `nature_point` / `point_de_signalisation` « Point de signalisation » | « نقطة إشارة مرورية » | Le choix devient `autre` ; l'expression est reprise dans le libellé de `type_signalisation` (`ref:45`) |
| `type_signalisation` / `ceder_le_passage` « Céder le passage » | « أعطِ الأولوية » | Employée (`choices:37`) |

Les `label` des deux CSV sont en une seule langue (français).

## 8. Contrôles faits

Le 16/11/2026, par script, sur le fichier relu depuis le disque. Les scripts sont hors du dépôt.

**Relecture de structure — 43 contrôles, aucun échec.** Extrait de la sortie (lignes recopiées telles quelles) :

```
OK    chaque ${nom} reference existe []
OK    begin et end equilibres []
OK    noms uniques dans tout le formulaire {}
OK    chaque liste citee existe dans choices []
OK    aucune liste de choices sans emploi []
OK    siipi_engins.csv : colonnes du pulldata de survey:11 immatriculation, name
OK    siipi_engins.csv : colonnes du choice_filter de survey:13 ['classe_collecte', 'name']
OK    chaque valeur de choix citee dans une condition existe 15 citations ; []
OK    aucune question nominative, aucun renvoi a siipi_personnel, fichier absent []
OK    aucune date saisie []
     lignes : survey 47, choices 36, listes 9
RESULTAT : aucun echec
```

Les contrôles portent aussi sur : trois feuilles ; colonnes dans le sous-ensemble ; deux langues ; aucun type ni fonction hors du sous-ensemble, sauf `start`, `end`, `today` ; noms uniques dans leur portée ; aucun nom automatique ; aucun reste de `gouvernorat`, `commune`, `id_commune`, `OTHER`, `false()`, `unset` ; `troncon`, `point`, `trajet` à leur place ; CSV en UTF-8 sans BOM, sans CR, de largeur constante, `name` uniques ; chaque filtre à valeur fixe rend une ligne ; `settings` complet ; un libellé français partout ; un message dans les deux langues pour chaque contrainte.

**Alignement sur les migrations**, relues dans le dépôt — 21 contrôles, aucun échec. Extrait (détails de fin de ligne coupés pour les listes longues) :

```
OK    type_point = 028:135-145, memes noms, meme ordre
OK    type_collecte inclus dans 028:55 ['porte_a_porte', 'conteneurs'] parmi ['porte_a_porte', 'conteneurs', 'mixte']
OK    classe_collecte = codes de classes_engins (087)
OK    libelles FR/AR des classes = ceux de 087
OK    siipi_engins X001 : type benne_tasseuse dans 032, classe benne_tasseuse existante et compatible, 12 m3 dans la plage
OK    siipi_engins X002 : type camion dans 032, classe benne_basculante existante et compatible, 6 m3 dans la plage
OK    siipi_engins X003 : type remorque dans 032, classe tracteur_remorque_agricole existante et compatible, 4 m3 dans la plage
OK    siipi_circuits Y001 : mode (028:55), poste (031), voyages 1-6, engin present
OK    siipi_circuits Y002 : mode (028:55), poste (031), voyages 1-6, engin present
OK    siipi_circuits Y003 : mode (028:55), poste (031), voyages 1-6, engin present
OK    aucun choix sans libelle arabe (D3) []
RESULTAT : aucun echec
```

**Conversion pyxform 4.5.0** (`convert(validate=False, pretty_print=True)`), sortie exacte :

```
pyxform 4.5.0
conversion reussie ; XForm de 34117 caracteres ; 0 avertissement(s)
```

Le XForm produit ne porte aucun `<value>-</value>`.

Essai, sur une copie, de l'intervalle dans `parameters` du `geotrace` (`capture=location interval=5`), sortie exacte :

```
ERREUR PyXFormError : [row : 26] On the 'survey' sheet, the 'parameters' value is invalid. The accepted parameter keys for this question type are 'allow-mock-accuracy, incremental, reference-geometry'. The following are invalid parameter key(s): 'capture, interval'.
```

**Non fait :**

- ODK Validate : Java est absent du poste ;
- l'ouverture dans Kobo, dont la version de pyxform peut différer de la 4.5.0 ;
- la saisie d'un relevé dans KoboCollect ou dans le formulaire web ;
- la relecture de l'arabe.

`test_v3.xlsx` n'a pas été modifié.

## 9. Ouvrir le formulaire dans Kobo (à faire par une personne)

1. Dans KoboToolbox : **Nouveau** → **Téléverser un XLSForm** → `releve_circuit_reference.xlsx`.
2. Noter tout message d'erreur ou d'avertissement, tel qu'affiché.
3. Dans le projet : **Paramètres** → **Médias** → joindre **`siipi_engins.csv` et `siipi_circuits.csv`**, sans les renommer. Sans eux, les deux listes restent vides.
4. **Déployer**, puis ouvrir l'aperçu ou **Collecter des données**.
5. Vérifier, en français puis en arabe (sens de lecture compris) :
   - le circuit propose « Circuit fictif 1 » à « 3 » et « Autre » ; « Autre » demande le nom du circuit ;
   - la note de l'engin ne s'affiche pas avant le choix d'un engin ;
   - classe « Camion à benne tasseuse » → la liste propose `X001` et « Autre » ; `X001` affiche l'immatriculation « 000 TU 0001 » ;
   - « Autre » ouvre « Engin hors liste » ; 3 chiffres sont refusés avec le message, « 0123 » est accepté et garde son zéro ;
   - « Nombre de chauffeurs » à 2 est refusé avec « Un seul chauffeur est autorisé par circuit. » ;
   - le trajet s'ouvre ; un point « Point de collecte » demande le contenant ; le contenant « Conteneur » demande le type de conteneur, la capacité et l'état, chacun à choix unique ;
   - aucun choix ne s'affiche « - » en arabe.
6. Rouvrir le formulaire dans l'éditeur de Kobo et l'enregistrer sans rien changer : il doit rester valide (`SPEC_F:111`).
7. Reporter le résultat.
