# Jalon F — la maquette de l'application mobile

**Date :** 19/11/2026 · **Statut :** principe posé par Karim Larguech (16/11/2026), **à compléter par lui à partir de son
prototype** Figma Make « Application de collecte terrain », que les agents de développement n'ont pas pu consulter.
Rien ici n'invente ce que montre le prototype : ce document écrit la consigne, ce que F3 en a construit, et laisse la place
au reste.

## 1. Le principe de l'écran de collecte

> Une fenêtre de **carte épinglée** en haut de l'écran de collecte, et les **questions** dessous.

| Partie | Ce qu'elle fait | Ce qu'elle ne fait jamais |
|---|---|---|
| **La fenêtre de la carte** | Reste en place, en haut, pendant tout le défilement des questions | Défiler avec les questions ; disparaître sous elles |
| **La carte, dans la fenêtre** | Vit : suit la position en direct, se déplace, se zoome, se met à jour à chaque point de trace, tronçon, point posé ou objet libre ; reste visible en permanence (position courante, trajet en cours, tronçons, points posés, objets libres) | Se recharger ou se reconstruire quand une réponse change |
| **Le panneau des questions** | Défile seul, sous la carte ; se recompose selon les réponses (pertinence, groupes, répétitions) | Masquer la carte |
| **Les actions de terrain** | Poser un point, couper ici, pause, objet libre : accessibles **par-dessus la carte** | Être perdues au fond du panneau |

La mise en page s'éprouve **en portrait**, **en français et en arabe** (droite à gauche : les actions passent du côté de la
fin de ligne, à gauche), **sur petit écran**.

## 2. Ce que F3 a construit

- `mobile/lib/ecrans/ecran_collecte.dart` : une colonne — la fenêtre de la carte (`SizedBox` de hauteur tenue, hors du
  défilement), un trait, puis le panneau des questions (`Expanded`, seul à défiler).
- **Hauteur de la fenêtre** : 38 % de la hauteur disponible, bornée entre 96 et 320 points. Clavier ouvert sur un petit
  écran, la fenêtre rapetisse sans disparaître. *Valeurs de départ, à remplacer par celles du prototype.*
- `mobile/lib/widgets/carte_terrain.dart` : fond OpenStreetMap (attribution affichée, aucune tuile préchargée), position
  courante, suivi de la position tant que l'agent ne déplace pas la carte à la main, bouton « Recentrer » ; un
  emplacement `actionsTerrain` pour les boutons de F4 et F5. La carte a son propre état : le panneau se recompose à chaque
  réponse sans la reconstruire.
- `mobile/lib/widgets/questions.dart` : le panneau ; les listes longues (plus de 6 choix) s'ouvrent dans une feuille avec
  recherche.
- **Éprouvé** (`mobile/test/ecrans/ecran_collecte_test.dart`, sur 320 × 568 points, en FR et en AR) : la fenêtre ne bouge
  pas quand le panneau défile ; une réponse qui fait apparaître un bloc ne recrée pas la carte et ne la déplace pas ; la
  carte reçoit chaque position ; le bouton de la carte est du côté de la fin de ligne ; aucun débordement.
- **Pas encore là en F3** : trajet, tronçons, points posés sur la carte, objets libres, et les boutons d'action.

## 2 bis. Ce que F4 a ajouté (la carte vivante dans la fenêtre fixe)

- **La fenêtre ne bouge pas, la carte vit dedans.** `CarteTerrain` écoute elle-même l'enregistreur de trace : chaque
  point gardé redessine le trajet (un trait par tronçon), sans passer par le panneau des questions et sans recréer la
  carte. Elle suit la position courante tant que l'agent ne l'a pas déplacée à la main ; « Recentrer » reprend le suivi.
- **Par-dessus la carte, du côté du début de ligne** (à gauche en FR, à droite en AR) : « Lancer la trace », puis
  « Pause » / « Reprendre » et « Couper ici » ; « Poser un point » ; « Recentrer » de l'autre côté. Un bandeau d'état
  (en cours, en pause, nombre de points, distance) en bas de la fenêtre, sans chevaucher les boutons.
- **Points posés** : un marqueur par instance du groupe répété des points ; poser un point ajoute l'instance, y écrit
  le geopoint de la position courante et amène ses questions à l'écran dans le panneau — la fenêtre ne bouge pas.
- **Feuille du trajet** (bouton dans la fenêtre) : état, intervalle en secondes ou en mètres, batterie consommée,
  tronçons avec leurs questions et la correction des coupures point par point, export GPX. Elle s'ouvre par-dessus
  l'écran et se referme : la carte et le panneau restent dessous, tels quels.
- **Écran très court** (clavier ouvert) : la fenêtre descend à 96 points ; boutons et bandeau y tiennent sans se
  chevaucher.
- **Éprouvé** (`mobile/test/ecrans/carte_trace_test.dart`, 320 × 568 et 320 × 330 points, FR et AR) : actions par-dessus
  la carte du bon côté ; trajet redessiné à chaque point sans recréer la carte ; fenêtre immobile pendant que le panneau
  défile et que la trace continue ; point posé visible sur la carte et ses questions à l'écran ; couper ici, correction
  de la coupure et export GPX depuis la feuille.
- **Pas encore là en F4** : objets libres et leur bouton (F5, § 2 ter).

## 2 ter. Ce que F5 a ajouté (les objets libres)

- **Le bouton « Objet libre »** rejoint les actions de terrain, **par-dessus la carte**, du côté du début de ligne (à
  gauche en FR, à droite en AR), sur tout écran de collecte en brouillon, trace ou pas. Il ouvre, **sous la fenêtre de la
  carte**, le choix : note écrite, son, photo, vidéo.
- **Sans quitter la collecte** : la note est une boîte de dialogue (2 000 caractères, compteur), le son une feuille
  sous la carte (compteur sur 120 s, « Arrêter et garder », arrêt seul au plafond), la photo et la vidéo l'appareil
  photo du téléphone, qui rend la main à l'écran de collecte. La trace continue pendant ce temps.
- **La carte le montre aussitôt** : un marqueur par objet à sa position, de la nature de l'objet (note, micro, appareil
  photo, caméra). La carte écoute les objets elle-même : la fenêtre ne bouge pas, la carte n'est pas recréée, le
  panneau des questions garde sa position de défilement.
- **La fiche des objets** (en-tête, avec leur nombre) s'ouvre sous la carte : nature, heure, tronçon, durée, « sans
  position » ; un appui montre l'objet sur la carte au-dessus ; un objet pris par erreur se retire tant que la collecte
  est un brouillon.
- **Écran très court** (96 points de carte) : les quatre actions de terrain et « Recentrer » tiennent dans la fenêtre
  sans se chevaucher ; les boutons de la feuille du son passent l'un sous l'autre plutôt que de déborder.
- **Éprouvé** (`mobile/test/ecrans/objets_libres_ecran_test.dart` et `carte_trace_test.dart`, 320 × 568 et 320 × 330
  points, FR et AR) : bouton par-dessus la carte du bon côté ; choix, fiche et feuille du son sous la fenêtre ; note
  prise pendant que le panneau est défilé, marqueur sur la carte, carte non recréée, fenêtre et panneau immobiles ; son
  et photo pendant la trace, rattachés au tronçon, trace toujours en cours ; refus du micro dit dans la langue de
  l'agent.
- **La forme du bouton** (flottant parmi les actions, barre, menu) reste à aligner sur le prototype (§ 3).

## 2 quater. Contrôle du 19/11/2026 (clôture documentaire de F1 à F8)

La consigne du § 1 a été relue contre le code et les tests de `mobile/` : **elle est suivie**. La fenêtre de la carte est
hors du défilement (`ecran_collecte.dart`), la carte y vit (position, trajet, tronçons, points posés, objets libres,
`carte_terrain.dart`) sans être recréée quand le panneau se recompose, les actions de terrain sont par-dessus la carte ;
`flutter test` l'éprouve en portrait, en FR et en AR, sur 320 × 568 et 320 × 330 points. **Rien de cela n'a été vu sur un
téléphone** : l'APK reste à construire après installation du SDK Android. Bilan : `BILAN_F1_F8.md` § 3.

Relu de nouveau le 26/11/2026, après F6 et F8 : la mise en page de l'écran de collecte n'a pas changé, et
`flutter test` passe (`test/ecrans/ecran_collecte_test.dart`, `carte_trace_test.dart`, `objets_libres_ecran_test.dart`).

## 2 quinquies. L'envoi au choix de l'agent (application 0.6.0, 26/11/2026)

Demande de Karim Larguech, validée par écrit le 26/11/2026 : l'agent choisit s'il envoie une collecte à SIIPI.

- **« Terminer » n'envoie rien.** La collecte est enregistrée sur le téléphone, **« prête, non envoyée »** ; ni la file
  d'envoi, ni le retour du réseau, ni le temps ne la font partir.
- **L'accueil** porte, sous l'état de l'envoi, la section **« Prêtes à envoyer (N) »** et le bouton **« Envoyer tout »** ;
  chaque collecte prête a trois gestes : **Envoyer** (elle passe dans la file, qui la pousse dès que le réseau le permet),
  **Modifier** (elle redevient brouillon, trace, photos et objets libres compris, et s'ouvre), **Voir** (elle s'ouvre
  sans rien changer ; l'écran de collecte propose alors « Modifier » et « Envoyer »). L'état de l'envoi ne dit pas « tout
  est envoyé » quand des collectes prêtes attendent.
- **Le rappel** : l'accueil dit combien de collectes prêtes attendent depuis plus que la durée hors réseau (7 jours).
  Un rappel, **jamais un envoi automatique**.
- **Une collecte partie ne se modifie plus sur le téléphone** (envoi commencé, envoyée, reçue) : la commune la corrige
  dans SIIPI (*Relevés de terrain*). Une collecte refusée par SIIPI se rouvre comme avant, se corrige, se termine et
  s'envoie de nouveau.
- La déconnexion reste refusée tant qu'une collecte est prête ou attend son envoi.
- **Éprouvé** (`mobile/test/locale/envoi_au_choix_test.dart`, `mobile/test/ecrans/accueil_pretes_test.dart`, FR et AR).
  **Rien de cela n'a été vu sur un téléphone.**

## 3. À compléter par Karim Larguech, d'après le prototype

| Sujet | Valeur du prototype |
|---|---|
| Hauteur de la fenêtre de carte (part de l'écran, bornes) | |
| Place et forme des actions de terrain (poser un point, couper ici, pause, objet libre) | |
| Bouton des objets libres (F5.1) : flottant, barre, menu | |
| En-tête de l'écran : titre, état de la collecte, état de l'envoi | |
| Bas de l'écran : « Terminer », navigation entre groupes | |
| Couleurs, typographie, icônes | |
| Écrans d'accueil, de connexion, de paramètres | |
| Paysage : admis ou non | |
| Autre | |
