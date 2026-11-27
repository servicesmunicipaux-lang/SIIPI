/// L'écran de collecte : la carte épinglée en haut, les questions dessous.
///
/// La fenêtre de la carte a une hauteur fixe et sort du défilement : seul le
/// panneau des questions défile. Le panneau se recompose à chaque réponse
/// (`ListenableBuilder` sur le contrôleur) ; la carte n'est pas sous ce
/// constructeur : une réponse ne la reconstruit pas, ne la recharge pas, ne
/// la déplace pas. Voir `docs/specs_metier/jalon_f/MAQUETTE_MOBILE.md`.
///
/// F4 : les actions de terrain (lancer, pause, couper ici, poser un point)
/// sont par-dessus la carte ; la carte écoute la trace elle-même ; la feuille
/// du trajet et celle des questions d'un tronçon s'ouvrent par-dessus
/// l'écran, sans toucher à la fenêtre de la carte.
///
/// F5 : le bouton des objets libres (note, son, photo, vidéo) est avec les
/// actions de terrain ; ses feuilles s'ouvrent sous la fenêtre de la carte,
/// l'objet pris apparaît sur la carte à sa position (la carte écoute les
/// objets elle-même), et la fiche des objets de la collecte est dans l'en-tête.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../appareil/position.dart';
import '../application/services.dart';
import '../collecte/controleur_collecte.dart';
import '../commun/horodatage.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../donnees/depot_trace.dart';
import '../l10n/genere/textes.dart';
import '../objets/objet_libre.dart';
import '../trace/decoupage.dart';
import '../trace/enregistreur_trace.dart';
import '../trace/gpx.dart';
import '../widgets/carte_terrain.dart';
import '../widgets/etat_collecte.dart';
import '../widgets/feuille_trajet.dart';
import '../widgets/messages.dart';
import '../widgets/objets_libres.dart';
import '../widgets/questions.dart';

/// La part de la hauteur disponible donnée à la carte, et ses bornes : sur
/// un petit écran clavier ouvert, la carte rapetisse sans disparaître.
const double partCarte = 0.38;
const double carteMin = 96;
const double carteMax = 320;

double hauteurCarte(double disponible) =>
    (disponible * partCarte).clamp(carteMin, carteMax).toDouble();

class EcranCollecte extends StatefulWidget {
  const EcranCollecte({super.key, required this.services, required this.controleur});

  final Services services;
  final ControleurCollecte controleur;

  @override
  State<EcranCollecte> createState() => EtatEcranCollecte();
}

class EtatEcranCollecte extends State<EcranCollecte> {
  final GlobalKey<EtatCarteTerrain> _cleCarte = GlobalKey();
  final ScrollController _defilement = ScrollController();
  bool _afficherRequis = false;

  /// La question où l'agent s'était arrêté (F3.4), et la clé qui la repère
  /// dans le panneau le temps d'y aller.
  final GlobalKey _cleReprise = GlobalKey(debugLabel: 'reprise');
  String? _questionReprise;
  int? _indexReprise;

  ControleurCollecte get _c => widget.controleur;

  /// Les points de collecte de SIIPI, en fond de carte (F4.5).
  List<LatLng> _reperes = const [];

  @override
  void initState() {
    super.initState();
    _brancherTrace();
    final nom = _c.questionCourante;
    final n = nom == null ? null : _c.definition.parNom[nom];
    if (n != null) {
      _questionReprise = n.nom;
      // Dans une répétition, la dernière instance : c'est celle que l'agent
      // remplissait.
      final rep = n.repetition;
      if (rep != null) {
        final nb = _c.moteur.instances(rep.nom).length;
        _indexReprise = nb == 0 ? null : nb - 1;
        if (nb == 0) _questionReprise = rep.nom;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => _allerALaReprise());
    }
  }

  /// Le panneau est construit à la demande : une question loin en bas
  /// n'existe pas encore. On descend page par page jusqu'à la voir, puis on
  /// l'amène à l'écran ; si elle n'est plus affichée (devenue sans objet),
  /// on revient en haut.
  Future<void> _allerALaReprise() async {
    var trouvee = false;
    for (var essai = 0; essai < 80 && mounted; essai++) {
      final ctx = _cleReprise.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: 0.1);
        trouvee = true;
        break;
      }
      if (!_defilement.hasClients) break;
      final pos = _defilement.position;
      if (pos.pixels >= pos.maxScrollExtent) break;
      _defilement.jumpTo(math.min(pos.pixels + pos.viewportDimension * 0.8, pos.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    if (!trouvee && _defilement.hasClients) _defilement.jumpTo(0);
    setState(() {
      _questionReprise = null;
      _indexReprise = null;
    });
  }

  Future<void> _brancherTrace() async {
    await _c.brancherTrace(widget.services.traces);
    final reperes = <LatLng>[];
    final lignes = (await widget.services.depot.sourceListes()).lignes('siipi_points') ?? const [];
    for (final l in lignes) {
      final lat = double.tryParse(l['lat'] ?? '');
      final lng = double.tryParse(l['lng'] ?? '');
      if (lat != null && lng != null) reperes.add(LatLng(lat, lng));
    }
    if (!mounted) return;
    _poserTextesNotification();
    setState(() => _reperes = reperes);
    if ((_c.trace?.relances ?? 0) > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(Textes.of(context).traceRelance)));
    }
  }

  /// La langue de l'écran est celle de l'agent : la notification la suit,
  /// et un service qui trace repart avec ses textes.
  void _poserTextesNotification() {
    unawaited(widget.services.traces.poserTextes(textesNotification(Textes.of(context))));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.changerLangue(Localizations.localeOf(context).languageCode, libelleAutre: Textes.of(context).choixAutre);
    _poserTextesNotification();
  }

  /// Un geste de terrain : un refus se dit à l'agent, dans sa langue.
  Future<void> _geste(Future<void> Function() f) async {
    try {
      await f();
    } on Object catch (e) {
      if (!mounted) return;
      final texte = texteRefusTerrain(Textes.of(context), e);
      if (texte == null) rethrow;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
    }
  }

  Future<void> lancerTrace() => _geste(() async {
        final e = _c.trace;
        if (e != null && e.etat == EtatTrace.enCours) return;
        final autorisation = await widget.services.position.demanderAutorisation();
        if (autorisation != AutorisationPosition.accordee) {
          throw const TraceInterdite(MotifTraceInterdite.positionRefusee);
        }
        await _c.demarrerTrace();
      });

  Future<void> pauseTrace() => _geste(_c.mettreTraceEnPause);

  Future<void> couperIci() => _geste(() async {
        final ferme = await _c.couperIci();
        if (_c.definition.troncon != null && mounted) await _feuilleTroncon(ferme);
      });

  /// Pose un point à la position courante de la carte, puis amène ses
  /// questions à l'écran, dans le panneau.
  Future<void> poserPoint() => _geste(() async {
        final t = Textes.of(context);
        final messager = ScaffoldMessenger.of(context);
        // Une position trop ancienne (GPS perdu) est refusée par le
        // contrôleur : le point n'est jamais posé où l'agent n'est plus.
        final position = _cleCarte.currentState?.position;
        if (position == null) {
          messager.showSnackBar(SnackBar(content: Text(t.positionPasEncore)));
          return;
        }
        final index = await _c.poserPoint(position);
        if (!mounted) return;
        messager.showSnackBar(SnackBar(content: Text(t.pointPose)));
        final geo = _c.questionPositionDuPoint();
        setState(() {
          _questionReprise = geo?.nom ?? _c.definition.point;
          _indexReprise = geo == null ? null : index;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _allerALaReprise());
      });

  /// Un objet libre (F5) : la nature choisie, l'objet est pris sans quitter
  /// la collecte — la trace continue, la carte reste au-dessus. Sa position
  /// est celle de la carte au moment du choix ; sans position récente, il est
  /// gardé sans position et l'agent le lit.
  Future<void> prendreObjetLibre() async {
    final nature = await showModalBottomSheet<NatureObjet>(
      context: context,
      showDragHandle: true,
      barrierColor: Colors.transparent,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: _hauteurSousLaCarte(ctx)),
        child: const SingleChildScrollView(child: FeuilleChoixObjet()),
      ),
    );
    if (nature == null || !mounted) return;
    await _geste(() async {
      final t = Textes.of(context);
      final messager = ScaffoldMessenger.of(context);
      final s = widget.services;
      final prise = await _c.ouvrirPrise(nature, position: _cleCarte.currentState?.position);
      if (!mounted) return;
      final ObjetLibre? o;
      try {
        o = switch (nature) {
          NatureObjet.note => await _prendreNote(prise),
          NatureObjet.photo => await _c.prendrePhotoLibre(s.photo, prise),
          NatureObjet.video => await _c.prendreVideoLibre(s.video, prise),
          NatureObjet.son => await _prendreSon(prise),
        };
      } on PlatformException catch (e) {
        // Appareil photo refusé ou occupé, micro occupé, arrêt du son en
        // échec : dit à l'agent, jamais un objet perdu sans un mot.
        throw ObjetRefuse(MotifObjetRefuse.appareilIndisponible, e.code);
      } on FileSystemException catch (e) {
        throw ObjetRefuse(MotifObjetRefuse.appareilIndisponible, e.message);
      }
      if (o == null) return;
      messager.showSnackBar(SnackBar(content: Text(o.position == null ? t.objetGardeSansPosition : t.objetGarde)));
    });
  }

  /// La note : refusée (vide, trop longue), elle est rendue à l'agent avec
  /// son texte, qu'il corrige au lieu de le retaper.
  Future<ObjetLibre?> _prendreNote(PriseObjet prise) async {
    String? texte;
    while (mounted) {
      final saisi = await showDialog<String>(
        context: context,
        builder: (_) => DialogueNote(maxCaracteres: _c.plafondsObjets.noteCaracteres, texteInitial: texte),
      );
      if (saisi == null) return null;
      try {
        return await _c.garderNote(prise, saisi);
      } on ObjetRefuse catch (e) {
        if (e.motif != MotifObjetRefuse.noteVide && e.motif != MotifObjetRefuse.noteTropLongue) rethrow;
        if (!mounted) return null;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texteObjetRefuse(Textes.of(context), e))));
        texte = saisi;
      }
    }
    return null;
  }

  /// Le son, dans sa feuille sous la carte. La feuille rend l'objet gardé,
  /// `null` si l'agent a annulé, ou l'erreur levée : toute autre chose qu'un
  /// objet est une erreur, levée ici pour être dite, jamais ignorée.
  Future<ObjetLibre?> _prendreSon(PriseObjet prise) async {
    final r = await showModalBottomSheet<Object?>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      barrierColor: Colors.transparent,
      builder: (_) => FeuilleSon(controleur: _c, son: widget.services.son, prise: prise),
    );
    if (r == null || r is ObjetLibre) return r as ObjetLibre?;
    throw r;
  }

  /// La fiche des objets libres de la collecte (F5.4), sous la carte : un
  /// appui montre l'objet sur la carte, au-dessus.
  Future<void> _ouvrirFicheObjets() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      barrierColor: Colors.transparent,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: _hauteurSousLaCarte(ctx)),
        child: FicheObjetsLibres(
          controleur: _c,
          montrer: (o) => _cleCarte.currentState?.montrer(o.position!.latitude, o.position!.longitude),
        ),
      ),
    );
  }

  /// La hauteur laissée à une feuille pour que la fenêtre de la carte reste
  /// visible au-dessus d'elle ; sur un écran trop court, la feuille prend
  /// la place qu'il lui faut.
  double _hauteurSousLaCarte(BuildContext ctx) {
    final ecran = MediaQuery.of(ctx).size.height;
    final boite = _cleCarte.currentContext?.findRenderObject();
    if (boite is! RenderBox || !boite.hasSize) return ecran * 0.85;
    final bas = boite.localToGlobal(Offset(0, boite.size.height)).dy;
    final reste = ecran - bas;
    return reste < ecran * 0.4 ? ecran * 0.85 : reste;
  }

  Future<void> _ouvrirTrajet() async {
    final e = _c.trace;
    if (e == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // La carte reste visible et vivante au-dessus : elle montre la coupure
      // que l'agent déplace.
      barrierColor: Colors.transparent,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: _hauteurSousLaCarte(ctx)),
        child: FeuilleTrajet(
          controleur: _c,
          exporterGpx: _exporterGpx,
          questionsTroncon: (t) => _geste(() async {
            await _c.ouvrirSaisieTroncon(t.id);
            if (mounted) await _feuilleTroncon(t);
          }),
        ),
      ),
    );
    // La feuille fermée, la carte ne met plus rien en avant.
    e.surligner(null);
  }

  /// Écrit la trace en GPX dans le dossier des exports du téléphone.
  Future<void> _exporterGpx() async {
    final e = _c.trace;
    if (e == null) return;
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    final langue = Localizations.localeOf(context).languageCode;
    final instant = e.points.isEmpty ? widget.services.horloge.maintenant() : e.points.first.instant;
    final jour = jourTunis(instant);
    final gpx = versGpx(
      nomTrace: '${_c.definition.titre.dans(langue)} — $jour',
      points: e.points,
      troncons: e.troncons,
      pointsPoses: e.pointsPoses,
      nomPoint: t.gpxPoint,
      description: t.gpxDescription,
    );
    final dossier = Directory(widget.services.dossierExports);
    await dossier.create(recursive: true);
    // Effacé par la purge avec sa collecte (`Depot.purger`).
    final chemin = p.join(dossier.path, nomExportGpx(jour, _c.collecteId));
    await File(chemin).writeAsString(gpx, flush: true);
    messager.showSnackBar(SnackBar(content: Text(t.traceGpxExporte(chemin))));
  }

  /// Les questions du groupe `troncon` pour le tronçon [troncon], dans une
  /// feuille ; elles s'enregistrent sur lui.
  Future<void> _feuilleTroncon(Troncon troncon) async {
    final groupe = _c.definition.troncon;
    if (groupe == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.75,
        child: _FeuilleTroncon(ecran: widget, controleur: _c, troncon: troncon, groupe: groupe),
      ),
    );
  }

  @override
  void dispose() {
    _defilement.dispose();
    super.dispose();
  }

  Future<void> _rouvrir(BuildContext context) async {
    try {
      await _c.rouvrir();
    } on CollecteInterdite catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texteInterdiction(Textes.of(context), e))));
      }
    }
  }

  /// « Envoyer » depuis l'écran : le même message que sur l'accueil, pour
  /// que l'agent lise que la collecte attend le réseau et n'est pas encore
  /// partie ; et, si elle n'était plus prête (envoyée depuis l'accueil
  /// entre-temps), il le lit aussi au lieu d'un geste sans réponse.
  Future<void> _envoyer(BuildContext context) async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    if (await _c.envoyer()) {
      messager.showSnackBar(SnackBar(content: Text(t.envoiDemande(1))));
      widget.services.file.declencher();
    } else {
      messager.showSnackBar(SnackBar(content: Text(t.collectePlusPrete)));
    }
  }

  Future<void> _terminer() async {
    final t = Textes.of(context);
    if (_c.trace?.actif ?? false) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(t.terminerArreteTrajet),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.annuler)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.confirmer)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    // Le dernier tronçon n'a pas eu de « Couper ici » : ses questions sont
    // posées avant que l'envoi soit figé (F4.7).
    final dernier = _c.tronconAPoserAvantFin();
    if (dernier != null) {
      await _c.ouvrirSaisieTroncon(dernier.id);
      if (!mounted) return;
      await _feuilleTroncon(dernier);
      if (!mounted) return;
    }
    final anomalies = await _c.terminer();
    if (!mounted) return;
    if (anomalies.isEmpty) {
      // Rien ne part tout seul : la collecte est « prête », l'agent choisit
      // de l'envoyer depuis l'accueil (application 0.6.0).
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.collecteTerminee)));
      Navigator.of(context).pop();
      return;
    }
    setState(() => _afficherRequis = true);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.anomaliesTitre),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.anomaliesExplication(anomalies.length)),
              const SizedBox(height: 8),
              for (final a in anomalies.take(12))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('• ${_libelle(a.question)}${a.index == null ? '' : ' (${a.index! + 1})'} : ${texteAnomalie(t, a)}'),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.compris))],
      ),
    );
  }

  String _libelle(String nom) {
    final n = _c.definition.parNom[nom];
    final l = n == null ? '' : _c.moteur.texte(n.libelle, n);
    return l.isEmpty ? nom : l;
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final langue = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(_c.definition.titre.dans(langue), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            key: const Key('ouvrir-objets'),
            tooltip: t.objetsTitre,
            icon: ValueListenableBuilder<List<ObjetLibre>>(
              valueListenable: _c.objetsLibres,
              builder: (_, objets, _) => Badge(
                isLabelVisible: objets.isNotEmpty,
                label: Text('${objets.length}'),
                child: const Icon(Icons.collections_bookmark_outlined),
              ),
            ),
            onPressed: _ouvrirFicheObjets,
          ),
          if (_c.trace != null)
            IconButton(
              key: const Key('ouvrir-trajet'),
              tooltip: t.traceTitre,
              icon: const Icon(Icons.route),
              onPressed: _ouvrirTrajet,
            ),
          ListenableBuilder(
            listenable: _c,
            builder: (_, _) => Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: PastilleEtat(etat: _c.etat),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, contraintes) => Column(
            children: [
              // La fenêtre fixe : hors du défilement, hauteur tenue.
              SizedBox(
                key: const Key('fenetre-carte'),
                height: hauteurCarte(contraintes.maxHeight),
                child: CarteTerrain(
                  key: _cleCarte,
                  position: widget.services.position,
                  fondDeCarte: widget.services.fondDeCarte,
                  cacheTuiles: widget.services.cacheTuiles,
                  trace: _c.trace,
                  reperes: _reperes,
                  actionsTerrain: [BoutonsTerrain(ecran: this)],
                  objetsLibres: _c.objetsLibres,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: PanneauQuestions(
                  controleur: _c,
                  position: widget.services.position,
                  photo: widget.services.photo,
                  afficherRequis: _afficherRequis,
                  defilement: _defilement,
                  questionReprise: _questionReprise,
                  indexReprise: _indexReprise,
                  cleReprise: _cleReprise,
                  masquer: {?_c.definition.troncon},
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _c,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  // Une collecte prête se modifie encore : lui dire « n'est
                  // plus modifiable » à côté du bouton « Modifier » ferait
                  // croire à l'agent qu'il est trop tard pour la corriger.
                  _c.modifiable
                      ? t.enregistreAuFurEtAMesure
                      : _c.etat == EtatCollecte.prete
                          ? t.collectePreteAChoisir
                          : t.collecteNonModifiable,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (_c.etat == EtatCollecte.brouillon)
                FilledButton.icon(
                  key: const Key('terminer'),
                  icon: const Icon(Icons.check),
                  label: Text(t.terminer),
                  onPressed: _terminer,
                )
              else if (_c.etat == EtatCollecte.prete) ...[
                OutlinedButton(
                  key: const Key('modifier'),
                  onPressed: () => _rouvrir(context),
                  child: Text(t.modifier),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const Key('envoyer'),
                  icon: const Icon(Icons.send),
                  label: Text(t.envoyer),
                  onPressed: () => _envoyer(context),
                ),
              ] else if (_c.etat == EtatCollecte.terminee)
                OutlinedButton(
                  onPressed: () => _rouvrir(context),
                  child: Text(t.rouvrir),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Les actions de terrain, par-dessus la carte : lancer, mettre en pause ou
/// reprendre le trajet, couper ici, poser un point. Elles écoutent la
/// collecte et la trace ; la carte, dessous, n'est pas reconstruite pour
/// autant.
class BoutonsTerrain extends StatelessWidget {
  const BoutonsTerrain({super.key, required this.ecran});
  final EtatEcranCollecte ecran;

  @override
  Widget build(BuildContext context) {
    final c = ecran._c;
    final e = c.trace;
    return ListenableBuilder(
      listenable: Listenable.merge([c, ?e]),
      builder: (context, _) {
        final t = Textes.of(context);
        if (!c.modifiable) return const SizedBox.shrink();
        Widget bouton(String cle, IconData icone, String aide, VoidCallback action) => FloatingActionButton.small(
              key: Key(cle),
              heroTag: null,
              tooltip: aide,
              onPressed: action,
              child: Icon(icone),
            );
        final boutons = <Widget>[
          if (c.definition.trace != null && e != null)
            switch (e.etat) {
              EtatTrace.enCours => bouton('trace-pause', Icons.pause, t.tracePause, ecran.pauseTrace),
              EtatTrace.enPause => bouton('trace-reprendre', Icons.play_arrow, t.traceReprendre, ecran.lancerTrace),
              _ => bouton('trace-lancer', Icons.play_arrow, t.traceLancer, ecran.lancerTrace),
            },
          if (e != null && e.actif) bouton('trace-couper', Icons.content_cut, t.traceCouper, ecran.couperIci),
          if (c.definition.point != null)
            bouton('poser-point', Icons.add_location_alt, t.poserPoint, ecran.poserPoint),
          // F5.1 : toujours là pendant la collecte, trace ou pas.
          bouton('objet-libre', Icons.add_comment, t.objetLibre, ecran.prendreObjetLibre),
        ];
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < boutons.length; i++)
              Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 8), child: boutons[i]),
          ],
        );
      },
    );
  }
}

/// Les questions du groupe `troncon` pour un tronçon fermé (F4.7).
class _FeuilleTroncon extends StatefulWidget {
  const _FeuilleTroncon({required this.ecran, required this.controleur, required this.troncon, required this.groupe});
  final EcranCollecte ecran;
  final ControleurCollecte controleur;
  final Troncon troncon;
  final String groupe;

  @override
  State<_FeuilleTroncon> createState() => _EtatFeuilleTroncon();
}

class _EtatFeuilleTroncon extends State<_FeuilleTroncon> {
  bool _afficherRequis = false;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final c = widget.controleur;
    final noeud = c.definition.parNom[widget.groupe]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
          child: Text(t.traceQuestionsTroncon(widget.troncon.rang), style: Theme.of(context).textTheme.titleMedium),
        ),
        Expanded(
          child: PanneauQuestions(
            key: const Key('questions-troncon'),
            controleur: c,
            position: widget.ecran.services.position,
            photo: widget.ecran.services.photo,
            afficherRequis: _afficherRequis,
            racines: [noeud],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              key: const Key('enregistrer-troncon'),
              icon: const Icon(Icons.check),
              label: Text(t.traceEnregistrerTroncon),
              onPressed: () async {
                if (c.moteur.anomaliesGroupe(widget.groupe).isNotEmpty) {
                  setState(() => _afficherRequis = true);
                  return;
                }
                await c.enregistrerTroncon();
                if (context.mounted) Navigator.of(context).pop();
              },
            ),
          ),
        ),
      ],
    );
  }
}
