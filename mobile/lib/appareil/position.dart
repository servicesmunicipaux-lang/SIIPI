/// La position du téléphone, pour la carte et pour un point relevé.
///
/// Lue par le `LocationManager` d'Android (canal `MainActivity.kt`), sans les
/// services Google Play (`REGISTRE_LICENCES.md` § 7.2). Une position n'est
/// rattachée qu'à la collecte en cours, jamais à l'agent ; elle n'est gardée
/// que si l'agent la pose comme réponse (un `geopoint`). La trace continue
/// arrive en F4.
library;

import 'dart:async';

import 'package:flutter/services.dart';

class PositionMesuree {
  const PositionMesuree({
    required this.latitude,
    required this.longitude,
    required this.horodatage,
    this.altitude,
    this.precision,
    this.vitesse,
    this.cap,
  });

  final double latitude;
  final double longitude;

  /// Absentes quand le capteur ne les donne pas : jamais 0 à leur place.
  final double? altitude;
  final double? precision;
  final double? vitesse;
  final double? cap;
  final DateTime horodatage;

  /// La réponse d'un `geopoint`, au format ODK : « lat lng alt précision ».
  /// ODK écrit 0 pour une altitude ou une précision inconnue ; SIIPI ne le
  /// fait pas : les termes absents sont omis.
  String enReponse() {
    final termes = ['$latitude', '$longitude'];
    if (altitude != null) {
      termes.add('$altitude');
      if (precision != null) termes.add('$precision');
    }
    return termes.join(' ');
  }

  static PositionMesuree? lire(Object? brut) {
    final m = brut as Map?;
    if (m == null || m['latitude'] == null || m['longitude'] == null) return null;
    double? d(Object? v) => v is num ? v.toDouble() : null;
    return PositionMesuree(
      latitude: d(m['latitude'])!,
      longitude: d(m['longitude'])!,
      altitude: d(m['altitude']),
      precision: d(m['precision']),
      vitesse: d(m['vitesse']),
      cap: d(m['cap']),
      horodatage: m['horodatage'] is num
          ? DateTime.fromMillisecondsSinceEpoch((m['horodatage'] as num).toInt(), isUtc: true)
          : DateTime.now().toUtc(),
    );
  }
}

enum AutorisationPosition { accordee, refusee, desactivee }

abstract interface class SourcePosition {
  Future<AutorisationPosition> demanderAutorisation();
  Future<PositionMesuree?> derniere();
  Stream<PositionMesuree> get positions;
}

class PositionSimulee implements SourcePosition {
  PositionSimulee({this.autorisation = AutorisationPosition.accordee, PositionMesuree? initiale})
      : _derniere = initiale;

  AutorisationPosition autorisation;
  PositionMesuree? _derniere;
  final _flux = StreamController<PositionMesuree>.broadcast();

  void poser(PositionMesuree p) {
    _derniere = p;
    _flux.add(p);
  }

  @override
  Future<AutorisationPosition> demanderAutorisation() async => autorisation;

  @override
  Future<PositionMesuree?> derniere() async => _derniere;

  @override
  Stream<PositionMesuree> get positions => _flux.stream;
}

class PositionAndroid implements SourcePosition {
  static const _methodes = MethodChannel('tn.org.fnct.siipi_terrain/appareil');
  static const _evenements = EventChannel('tn.org.fnct.siipi_terrain/positions');

  @override
  Future<AutorisationPosition> demanderAutorisation() async {
    try {
      final r = await _methodes.invokeMethod<String>('autorisationPosition');
      return switch (r) {
        'accordee' => AutorisationPosition.accordee,
        'desactivee' => AutorisationPosition.desactivee,
        _ => AutorisationPosition.refusee,
      };
    } on PlatformException {
      return AutorisationPosition.refusee;
    } on MissingPluginException {
      return AutorisationPosition.refusee;
    }
  }

  @override
  Future<PositionMesuree?> derniere() async {
    try {
      return PositionMesuree.lire(await _methodes.invokeMethod<Object?>('dernierePosition'));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Stream<PositionMesuree> get positions => _evenements
      .receiveBroadcastStream()
      .map(PositionMesuree.lire)
      .where((p) => p != null)
      .cast<PositionMesuree>()
      .handleError((Object _) {});
}
