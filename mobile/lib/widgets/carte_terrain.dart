/// La carte épinglée de l'écran de collecte.
///
/// Consigne de Karim Larguech (16/11/2026, prototype « Application de collecte
/// terrain ») : la **fenêtre** est fixe — elle ne défile jamais avec les
/// questions —, la **carte** y est vivante — elle suit la position en direct,
/// se déplace, se zoome, et se met à jour à chaque point de trace, coupure,
/// point posé ou objet libre. Elle vit dans son propre état : une réponse
/// saisie dessous ne la reconstruit ni ne la recharge (`docs/specs_metier/jalon_f/
/// MAQUETTE_MOBILE.md`).
///
/// F4 y ajoute le trajet (un trait par tronçon, les points écartés pour leur
/// précision en gris, hors du trait), les points posés, les points de collecte
/// de SIIPI en fond, et les actions de terrain par-dessus la carte. F5 y ajoute
/// les objets libres, à leur position, que la carte écoute elle-même : un
/// objet pris redessine la carte, jamais le panneau des questions.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../appareil/position.dart';
import '../donnees/depot_trace.dart';
import '../l10n/genere/textes.dart';
import '../objets/objet_libre.dart';
import '../trace/decoupage.dart';
import '../trace/enregistreur_trace.dart';
import 'objets_libres.dart' show iconeObjet;

/// Tuiles d'OpenStreetMap, consultées au fil de l'affichage, jamais
/// préchargées (`REGISTRE_LICENCES.md` § 5, option C) ; aucune tuile Google.
/// Les tuiles déjà vues restent dans un cache borné ([MapCachingProvider]
/// de flutter_map, posé par `main.dart`), qui suit les en-têtes de fraîcheur
/// du serveur.
const String adresseTuilesOsm = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String identifiantApplication = 'tn.org.fnct.siipi_terrain';

/// Le centre de la Tunisie, quand aucune position n'est encore connue.
const LatLng centreTunisie = LatLng(34.0, 9.5);

class CarteTerrain extends StatefulWidget {
  const CarteTerrain({
    super.key,
    required this.position,
    this.fondDeCarte = true,
    this.cacheTuiles,
    this.trace,
    this.reperes = const [],
    this.actionsTerrain = const [],
    this.objetsLibres,
  });

  final SourcePosition position;
  final bool fondDeCarte;
  final MapCachingProvider? cacheTuiles;

  /// La trace de la collecte : la carte l'écoute elle-même, et se redessine à
  /// chaque point sans que le panneau des questions se recompose.
  final EnregistreurTrace? trace;

  /// Les points de collecte de SIIPI (`siipi_points`), en fond (F4.5).
  final List<LatLng> reperes;

  /// Les boutons de terrain posés par-dessus la carte, en bas, côté début de
  /// ligne (F4 : lancer, pause, couper ici, poser un point ; F5 : objet libre).
  final List<Widget> actionsTerrain;

  /// Les objets libres de la collecte (F5), montrés à leur position ; un
  /// objet sans position n'est pas sur la carte (il est dans la fiche).
  final ValueListenable<List<ObjetLibre>>? objetsLibres;

  @override
  State<CarteTerrain> createState() => EtatCarteTerrain();
}

class EtatCarteTerrain extends State<CarteTerrain> {
  final MapController _controleur = MapController();
  StreamSubscription<PositionMesuree>? _abonnement;
  PositionMesuree? _position;
  bool _carteChargee = false;

  /// La carte suit la position tant que l'agent ne l'a pas déplacée à la
  /// main ; « Recentrer » la remet en suivi.
  bool suivi = true;

  /// Nombre de mises à jour de position reçues : la carte vit.
  int misesAJour = 0;

  /// Nombre de fois où la trace a redessiné la carte.
  int misesAJourTrace = 0;

  /// Nombre de fois où les objets libres ont redessiné la carte.
  int misesAJourObjets = 0;

  PositionMesuree? get position => _position;

  @override
  void initState() {
    super.initState();
    widget.trace?.addListener(_traceChangee);
    widget.objetsLibres?.addListener(_objetsChanges);
    _demarrer();
  }

  @override
  void didUpdateWidget(CarteTerrain oldWidget) {
    final ancien = oldWidget;
    super.didUpdateWidget(oldWidget);
    if (!identical(ancien.trace, widget.trace)) {
      ancien.trace?.removeListener(_traceChangee);
      widget.trace?.addListener(_traceChangee);
    }
    if (!identical(ancien.objetsLibres, widget.objetsLibres)) {
      ancien.objetsLibres?.removeListener(_objetsChanges);
      widget.objetsLibres?.addListener(_objetsChanges);
    }
  }

  void _objetsChanges() {
    if (mounted) setState(() => misesAJourObjets++);
  }

  int? _rangSurligne;

  void _traceChangee() {
    if (!mounted) return;
    setState(() => misesAJourTrace++);
    // La coupure que l'agent déplace dans la feuille du trajet : la carte va
    // la montrer, et cesse de suivre la position le temps du geste.
    final e = widget.trace;
    final rang = e?.rangSurligne;
    if (rang == _rangSurligne) return;
    _rangSurligne = rang;
    final p = rang == null ? null : e!.pointDuRang(rang);
    if (p != null && _carteChargee) {
      if (suivi) setState(() => suivi = false);
      _controleur.move(LatLng(p.latitude, p.longitude), _controleur.camera.zoom < 15 ? 17.0 : _controleur.camera.zoom);
    }
  }

  Future<void> _demarrer() async {
    final autorisation = await widget.position.demanderAutorisation();
    if (!mounted || autorisation != AutorisationPosition.accordee) return;
    final derniere = await widget.position.derniere();
    if (!mounted) return;
    if (derniere != null) _recevoir(derniere);
    _abonnement = widget.position.positions.listen(_recevoir);
  }

  void _recevoir(PositionMesuree p) {
    setState(() {
      _position = p;
      misesAJour++;
    });
    if (suivi && _carteChargee) {
      final zoom = _controleur.camera.zoom < 15 ? 17.0 : _controleur.camera.zoom;
      _controleur.move(LatLng(p.latitude, p.longitude), zoom);
    }
  }

  /// Montre un point de la carte (un objet libre choisi dans la fiche) : la
  /// carte cesse de suivre la position, « Recentrer » la reprend.
  void montrer(double latitude, double longitude) {
    setState(() => suivi = false);
    if (_carteChargee) {
      _controleur.move(LatLng(latitude, longitude), _controleur.camera.zoom < 15 ? 17.0 : _controleur.camera.zoom);
    }
  }

  void recentrer() {
    setState(() => suivi = true);
    final p = _position;
    if (p != null && _carteChargee) {
      _controleur.move(LatLng(p.latitude, p.longitude), 17);
    }
  }

  @override
  void dispose() {
    widget.trace?.removeListener(_traceChangee);
    widget.objetsLibres?.removeListener(_objetsChanges);
    _abonnement?.cancel();
    _controleur.dispose();
    super.dispose();
  }

  /// Un trait par tronçon, des seuls points fiables ; chaque trait rejoint le
  /// premier point fiable du tronçon suivant, pour que le trajet reste
  /// continu à l'écran.
  List<Polyline> _traits(EnregistreurTrace e, ColorScheme couleurs) {
    final fin = e.dernierRang;
    final troncons = e.troncons.isEmpty
        ? [Troncon(id: '', rang: 1, rangDebut: 1, ouvertLe: '')]
        : e.troncons;
    final segments = [
      for (final t in troncons)
        [for (final p in pointsDuTroncon(e.points, t, fin)) if (!p.ecarte) LatLng(p.latitude, p.longitude)],
    ];
    final traits = <Polyline>[];
    for (var i = 0; i < segments.length; i++) {
      final s = [...segments[i]];
      final suivant = segments.skip(i + 1).where((x) => x.isNotEmpty).firstOrNull;
      if (s.isNotEmpty && suivant != null) s.add(suivant.first);
      if (s.length < 2) continue;
      traits.add(Polyline(
        points: s,
        strokeWidth: 4,
        color: i.isEven ? couleurs.primary : couleurs.tertiary,
      ));
    }
    return traits;
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final p = _position;
    final e = widget.trace;
    final theme = Theme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final objets = [
      for (final o in widget.objetsLibres?.value ?? const <ObjetLibre>[])
        if (o.position != null) o,
    ];
    final ecartes = e == null ? const <LatLng>[] : [
      for (final x in e.points)
        if (x.ecarte) LatLng(x.latitude, x.longitude),
    ];
    return ClipRect(
      child: Stack(
        children: [
          FlutterMap(
            mapController: _controleur,
            options: MapOptions(
              initialCenter: p == null ? centreTunisie : LatLng(p.latitude, p.longitude),
              initialZoom: p == null ? 6 : 17,
              minZoom: 3,
              maxZoom: 19,
              onMapReady: () {
                _carteChargee = true;
                final q = _position;
                if (q != null && suivi) _controleur.move(LatLng(q.latitude, q.longitude), 17);
              },
              onPositionChanged: (camera, geste) {
                if (geste && suivi) setState(() => suivi = false);
              },
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              if (widget.fondDeCarte)
                TileLayer(
                  urlTemplate: adresseTuilesOsm,
                  userAgentPackageName: identifiantApplication,
                  maxNativeZoom: 19,
                  tileProvider: NetworkTileProvider(cachingProvider: widget.cacheTuiles),
                ),
              if (widget.reperes.isNotEmpty)
                CircleLayer(circles: [
                  for (final r in widget.reperes)
                    CircleMarker(point: r, radius: 3, color: theme.colorScheme.outline.withValues(alpha: 0.6)),
                ]),
              if (e != null) PolylineLayer(polylines: _traits(e, theme.colorScheme)),
              if (ecartes.isNotEmpty)
                CircleLayer(circles: [
                  for (final x in ecartes)
                    CircleMarker(
                      point: x,
                      radius: 3,
                      color: Colors.grey.withValues(alpha: 0.5),
                      borderColor: Colors.grey.shade700,
                      borderStrokeWidth: 1,
                    ),
                ]),
              if (e != null && e.pointsPoses.isNotEmpty)
                MarkerLayer(markers: [
                  for (final x in e.pointsPoses)
                    Marker(
                      key: ValueKey('point-pose-${x.instanceId}'),
                      point: LatLng(x.latitude, x.longitude),
                      width: 30,
                      height: 30,
                      alignment: Alignment.topCenter,
                      child: Icon(Icons.place, color: theme.colorScheme.error, size: 30),
                    ),
                ]),
              if (objets.isNotEmpty)
                MarkerLayer(markers: [
                  for (final o in objets)
                    Marker(
                      key: ValueKey('objet-libre-${o.id}'),
                      point: LatLng(o.position!.latitude, o.position!.longitude),
                      width: 26,
                      height: 26,
                      child: _MarqueurObjet(nature: o.nature),
                    ),
                ]),
              if (e != null && e.rangSurligne != null && e.pointDuRang(e.rangSurligne!) != null)
                MarkerLayer(markers: [
                  Marker(
                    key: const Key('coupure-surlignee'),
                    point: LatLng(e.pointDuRang(e.rangSurligne!)!.latitude, e.pointDuRang(e.rangSurligne!)!.longitude),
                    width: 26,
                    height: 26,
                    child: Icon(Icons.content_cut, color: theme.colorScheme.error, size: 26),
                  ),
                ]),
              if (p != null)
                MarkerLayer(markers: [
                  Marker(
                    point: LatLng(p.latitude, p.longitude),
                    width: 28,
                    height: 28,
                    child: const _MarqueurPosition(),
                  ),
                ]),
              if (widget.fondDeCarte)
                SimpleAttributionWidget(
                  source: Text(t.carteAttribution),
                  alignment: rtl ? Alignment.bottomLeft : Alignment.bottomRight,
                ),
            ],
          ),
          // L'état du trajet, ou l'attente de la position, en haut côté début
          // de ligne ; il laisse la place du bouton « Recentrer ».
          PositionedDirectional(
            start: 8,
            end: 56,
            top: 8,
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: e != null && e.etat != null
                  ? BandeauTrace(trace: e)
                  : (p == null ? _Etiquette(texte: t.cartePositionAttente) : const SizedBox.shrink()),
            ),
          ),
          PositionedDirectional(
            end: 8,
            top: 8,
            child: FloatingActionButton.small(
              key: const Key('carte-recentrer'),
              heroTag: null,
              tooltip: t.carteRecentrer,
              onPressed: recentrer,
              child: Icon(suivi ? Icons.my_location : Icons.location_searching),
            ),
          ),
          if (widget.actionsTerrain.isNotEmpty)
            PositionedDirectional(
              start: 8,
              bottom: 8,
              child: Row(
                key: const Key('actions-terrain'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < widget.actionsTerrain.length; i++)
                    Padding(
                      padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 8),
                      child: widget.actionsTerrain[i],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Etiquette extends StatelessWidget {
  const _Etiquette({required this.texte, this.cle});
  final String texte;
  final Key? cle;

  @override
  Widget build(BuildContext context) => Material(
        key: cle,
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(texte,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
        ),
      );
}

String _km(double metres) => (metres / 1000).toStringAsFixed(2);

/// L'état du trajet en une ligne : état, points, distance, tronçon en cours,
/// précision et vitesse du dernier point (une mesure absente ne s'affiche
/// pas, elle ne vaut pas 0).
class BandeauTrace extends StatelessWidget {
  const BandeauTrace({super.key, required this.trace});
  final EnregistreurTrace trace;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final e = trace;
    final dernier = e.dernierPoint;
    final morceaux = <String>[
      // Une panne du GPS passe avant tout : « en cours » serait faux.
      if (e.gpsEnPanne && e.etat == EtatTrace.enCours) t.traceGpsCoupe,
      switch (e.etat) {
        EtatTrace.enCours => t.traceEtatEnCours,
        EtatTrace.enPause => t.traceEtatPause,
        _ => t.traceEtatArrete,
      },
      t.traceResume(e.pointsFiables.length, _km(e.longueurTotaleM)),
      if (e.troncons.length > 1) t.traceTroncon(e.troncons.last.rang),
      if (dernier?.precisionM != null) t.tracePrecision(dernier!.precisionM!.toStringAsFixed(0)),
      if (dernier?.vitesseKmh != null) t.traceVitesse(dernier!.vitesseKmh!.toStringAsFixed(0)),
    ];
    return _Etiquette(cle: const Key('bandeau-trace'), texte: morceaux.join(' · '));
  }
}

class _MarqueurObjet extends StatelessWidget {
  const _MarqueurObjet({required this.nature});
  final NatureObjet nature;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.secondaryContainer,
        shape: BoxShape.circle,
        border: Border.all(color: c.secondary, width: 2),
        boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black26)],
      ),
      child: Icon(iconeObjet(nature), size: 15, color: c.onSecondaryContainer),
    );
  }
}

class _MarqueurPosition extends StatelessWidget {
  const _MarqueurPosition();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.blue.shade600,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
      ),
    );
  }
}
