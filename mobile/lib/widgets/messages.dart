/// Les codes du moteur, de la base locale et de la session, dits dans la
/// langue de l'agent. Ces couches ne connaissent pas l'écran : elles rendent
/// un code, jamais une phrase en dur, et c'est ici seulement qu'il devient du
/// texte, tiré des fichiers ARB (fr et ar).
library;

import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../moteur/moteur_formulaire.dart';
import '../synchro/session.dart';

String texteAnomalie(Textes t, Anomalie a) =>
    a.messageFormulaire ??
    switch (a.code) {
      CodeAnomalie.requise => t.anomalieRequise,
      CodeAnomalie.entier => t.anomalieEntier,
      CodeAnomalie.nombre => t.anomalieNombre,
      CodeAnomalie.contrainte => t.anomalieContrainte,
      CodeAnomalie.contrainteIllisible => t.anomalieContrainteIllisible,
      CodeAnomalie.precisionAutre => t.anomaliePrecisionAutre,
    };

String texteInterdiction(Textes t, CollecteInterdite e) => switch (e.motif) {
      MotifInterdiction.formulaireAbsent => t.interditFormulaireAbsent,
      MotifInterdiction.collecteAbsente => t.interditCollecteAbsente,
      MotifInterdiction.nonModifiable => t.interditNonModifiable,
      MotifInterdiction.nonTerminable => t.interditNonTerminable,
      MotifInterdiction.dejaPartie => t.interditDejaPartie,
      MotifInterdiction.pasUnePhoto => t.interditPasUnePhoto,
      MotifInterdiction.photoTropLourde => t.interditPhotoTropLourde,
      MotifInterdiction.collecteTropLourde => t.interditCollecteTropLourde,
    };

String texteRefusConnexion(Textes t, ConnexionRefusee e) => switch (e.motif) {
      MotifRefusConnexion.sansCommune => t.refusSansCommune,
      MotifRefusConnexion.collectesAutreCommune => t.refusCollectesAutreCommune(e.nombre),
      MotifRefusConnexion.envoisEnAttente => t.refusEnvoisEnAttente(e.nombre),
    };
