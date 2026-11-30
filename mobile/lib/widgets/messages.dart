/// Les codes du moteur, de la base locale et de la session, dits dans la
/// langue de l'agent. Ces couches ne connaissent pas l'écran : elles rendent
/// un code, jamais une phrase en dur, et c'est ici seulement qu'il devient du
/// texte, tiré des fichiers ARB (fr et ar).
library;

import 'package:flutter/widgets.dart' show Locale;

import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../moteur/moteur_formulaire.dart';
import '../objets/objet_libre.dart';
import '../synchro/session.dart';
import '../trace/decoupage.dart';
import '../trace/enregistreur_trace.dart';
import '../trace/source_trace.dart';

String texteAnomalie(Textes t, Anomalie a) =>
    a.messageFormulaire ??
    switch (a.code) {
      CodeAnomalie.tronconARenseigner => t.anomalieTronconARenseigner(a.troncon ?? 0),
      CodeAnomalie.enginAbsent => t.anomalieEnginAbsent,
      CodeAnomalie.enginDecritIncomplet => t.anomalieEnginDecritIncomplet,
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
      MotifTraceInterdite.enginDecritSansType => t.interditTraceEnginDecritSansType,
      MotifTraceInterdite.enginDecritSansMatricule => t.interditTraceEnginDecritSansMatricule,
      MotifTraceInterdite.enginDecritSansTypeNiMatricule => t.interditTraceEnginDecritSansTypeNiMatricule,
      MotifTraceInterdite.enginDecritMatriculeIllisible => t.interditTraceEnginDecritMatriculeIllisible,
      MotifTraceInterdite.enginDecritMatriculeHorsContrainte => t.interditTraceEnginDecritMatriculeHorsContrainte,
      MotifTraceInterdite.autreCollecte => t.interditTraceAutreCollecte,
      MotifTraceInterdite.positionRefusee => t.interditTracePosition,
      MotifTraceInterdite.gpsDesactive => t.interditTraceGpsDesactive,
      MotifTraceInterdite.positionPerimee => t.interditTracePositionPerimee,
      MotifTraceInterdite.sansPoints => t.interditTraceSansPoints,
      MotifTraceInterdite.etat => t.interditTraceEtat,
    };

String texteCoupure(Textes t, CoupureImpossible e) => switch (e.motif) {
      MotifCoupure.aucunTronconOuvert => t.coupureAucunTroncon,
      MotifCoupure.tronconVide => t.coupureTronconVide,
      MotifCoupure.horsBornes => t.coupureHorsBornes,
      MotifCoupure.pasUneCoupure => t.coupurePasUneCoupure,
    };

String texteObjetRefuse(Textes t, ObjetRefuse e) => switch (e.motif) {
      MotifObjetRefuse.collecteFigee => t.objetRefusCollecteFigee,
      MotifObjetRefuse.noteVide => t.objetRefusNoteVide,
      MotifObjetRefuse.noteTropLongue => t.objetRefusNoteTropLongue(e.limite ?? 0),
      MotifObjetRefuse.tropLourd => t.objetRefusTropLourd(e.limite ?? 0),
      MotifObjetRefuse.tropLong => t.objetRefusTropLong(e.limite ?? 0),
      MotifObjetRefuse.collecteTropLourde => t.objetRefusCollecteTropLourde(e.limite ?? 0),
      MotifObjetRefuse.fichierIllisible => t.objetRefusFichierIllisible,
      MotifObjetRefuse.microRefuse => t.objetRefusMicro,
      MotifObjetRefuse.appareilIndisponible => t.objetRefusAppareil,
    };

/// Le message d'un refus des gestes de terrain, quel qu'il soit ; `null` si
/// l'erreur n'en est pas un (elle remonte alors telle quelle).
String? texteRefusTerrain(Textes t, Object e) => switch (e) {
      TraceInterdite() => texteTraceInterdite(t, e),
      CoupureImpossible() => texteCoupure(t, e),
      CollecteInterdite() => texteInterdiction(t, e),
      ObjetRefuse() => texteObjetRefuse(t, e),
      _ => null,
    };

/// Les textes de la notification permanente de la trace, dans la langue de
/// [t].
TextesNotification textesNotification(Textes t) => TextesNotification(
      titre: t.traceNotifTitre,
      enCours: t.traceNotifEnCours,
      enPause: t.traceNotifPause,
      gpsCoupe: t.traceNotifGpsCoupe,
    );

/// La langue des textes hors de l'écran (démarrage, notification) : celle
/// choisie par l'agent, sinon celle du téléphone si c'est l'arabe, sinon le
/// français — la même règle que l'application (`application.dart`).
Textes textesHorsEcran(String? langueChoisie, String langueTelephone) =>
    lookupTextes(Locale(langueChoisie ?? (langueTelephone == 'ar' ? 'ar' : 'fr')));
