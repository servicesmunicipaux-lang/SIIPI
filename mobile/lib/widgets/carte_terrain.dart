/// La carte épinglée de l'écran de collecte.
///
/// Consigne de Karim Larguech (16/11/2026, prototype « Application de collecte
/// terrain ») : la **fenêtre** est fixe — elle ne défile jamais avec les
/// questions —, la **carte** y est vivante — elle suit la position en direct,
/// se déplace, se zoome. Elle vit dans son propre état : une réponse saisie
/// dessous ne la reconstruit ni ne la recharge (`docs/specs_metier/jalon_f/
/// MAQUETTE_MOBILE.md`).
///
/// En F3, elle montre le fond et la position courante. Le trajet, les
/// tronçons, les points posés et les objets libres s'y ajoutent en F4 et F5,
/// comme les actions de terrain, dans l'emplacement [actionsTerrain].
library;

import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../appareil/position.dart';
import '../l10n/genere/textes.dart';

/// Tuiles d'OpenStreetMap, consultées au fil de l'affichage, jamais
/// préchargées (`REGISTRE_LICENCES.md` § 5, option C) ; aucune tuile Google.
const String adresseTuilesOsm = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const String identifiantApplication = 'tn.org.fnct.siipi_terrain';

/// Le centre de la Tunisie, quand aucune position n'est encore connue.
const LatLng centreTunisie = LatLng(34.0, 9.5);

class CarteTerrain extends StatefulWidget {
  const CarteTerrain({
    super.key,
    required this.position,
    this.fondDeCarte = true,
    this.actionsTerrain = const [],
  });

  final SourcePosition position;
  final bool fondDeCarte;

  /// Les boutons de terrain posés par-dessus la carte (F4 : poser un point,
  /// couper ici, pause ; F5 : objet libre).
  final List<Widget> actionsTerrain;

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

  PositionMesuree? get position => _position;

  @override
  void initState() {
    super.initState();
    _demarrer();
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

  void recentrer() {
    setState(() => suivi = true);
    final p = _position;
    if (p != null && _carteChargee) {
      _controleur.move(LatLng(p.latitude, p.longitude), 17);
    }
  }

  @override
  void dispose() {
    _abonnement?.cancel();
    _controleur.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final p = _position;
    final rtl = Directionality.of(context) == TextDirection.rtl;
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
                ),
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
          if (p == null)
            PositionedDirectional(
              start: 8,
              top: 8,
              child: Material(
                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(t.cartePositionAttente, style: Theme.of(context).textTheme.bodySmall),
                ),
              ),
            ),
          PositionedDirectional(
            end: 8,
            top: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  key: const Key('carte-recentrer'),
                  heroTag: null,
                  tooltip: t.carteRecentrer,
                  onPressed: recentrer,
                  child: Icon(suivi ? Icons.my_location : Icons.location_searching),
                ),
                for (final a in widget.actionsTerrain)
                  Padding(padding: const EdgeInsets.only(top: 8), child: a),
              ],
            ),
          ),
        ],
      ),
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
