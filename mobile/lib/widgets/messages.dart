/// Les codes du moteur, de la base locale et de la session, dits dans la
/// langue de l'agent. Ces couches ne connaissent pas l'écran : elles rendent
/// un code, jamais une phrase en dur, et c'est ici seulement qu'il devient du
/// texte, tiré des fichiers ARB (fr et ar).
library;

import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../moteur/moteur_formulaire.dart';
import '../synchro/session.dart';
import '../trace/decoupage.dart';
import '../trace/enregistreur_trace.dart';

String texteAnomalie(Textes t, Anomalie a) =>
    a.messageFormulaire ??
    switch (a.code) {
      CodeAnomalie.requise => t.anomalieRequise,
      CodeAnomalie.entier => t.anomalieEntier,
      CodeAnomalie.nombre => t.anomalieNombre,
      CodeAnomalie.contrainte => t.anomalieContrainte,
      CodeAnomalie.contrainteIllisible => t.anomalieContrainteIllisible,
      CodeAnomalie.precisionAutre => t.anomaliePrecisionAutre,
      CodeAnomalie.trajetAbsent => t.anomalieTrajetAbsent,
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

String texteTraceInterdite(Textes t, TraceInterdite e) => switch (e.motif) {
      MotifTraceInterdite.sansTrajet => t.interditTraceSansTrajet,
      MotifTraceInterdite.formulaireSansEngin => t.interditTraceFormulaireSansEngin,
      MotifTraceInterdite.sansEngin => t.interditTraceSansEngin,
      MotifTraceInterdite.autreCollecte => t.interditTraceAutreCollecte,
      MotifTraceInterdite.positionRefusee => t.interditTracePosition,
      MotifTraceInterdite.sansPoints => t.interditTraceSansPoints,
      MotifTraceInterdite.etat => t.interditTraceEtat,
    };

String texteCoupure(Textes t, CoupureImpossible e) => switch (e.motif) {
      MotifCoupure.aucunTronconOuvert => t.coupureAucunTroncon,
      MotifCoupure.tronconVide => t.coupureTronconVide,
      MotifCoupure.horsBornes => t.coupureHorsBornes,
      MotifCoupure.pasUneCoupure => t.coupurePasUneCoupure,
    };

/// Le message d'un refus des gestes de terrain, quel qu'il soit ; `null` si
/// l'erreur n'en est pas un (elle remonte alors telle quelle).
String? texteRefusTerrain(Textes t, Object e) => switch (e) {
      TraceInterdite() => texteTraceInterdite(t, e),
      CoupureImpossible() => texteCoupure(t, e),
      CollecteInterdite() => texteInterdiction(t, e),
      _ => null,
    };
