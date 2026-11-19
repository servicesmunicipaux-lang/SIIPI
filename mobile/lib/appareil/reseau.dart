/// L'état du réseau du téléphone : connecté ou non, en Wi-Fi ou non.
///
/// Lu par un canal de plateforme écrit pour SIIPI (`MainActivity.kt`, le
/// `ConnectivityManager` d'Android) plutôt que par `connectivity_plus`, dont
/// l'implantation Linux tire un paquet sous MPL-2.0 (`REGISTRE_LICENCES.md`
/// § 7.2).
library;

import 'dart:async';

import 'package:flutter/services.dart';

class EtatReseau {
  const EtatReseau({required this.connecte, required this.wifi});
  final bool connecte;
  final bool wifi;

  static const horsLigne = EtatReseau(connecte: false, wifi: false);

  @override
  bool operator ==(Object other) =>
      other is EtatReseau && other.connecte == connecte && other.wifi == wifi;

  @override
  int get hashCode => Object.hash(connecte, wifi);
}

abstract interface class SurveillanceReseau {
  Future<EtatReseau> etat();
  Stream<EtatReseau> get changements;
}

/// Pour les tests, et le mode avion simulé.
class ReseauSimule implements SurveillanceReseau {
  ReseauSimule([EtatReseau initial = EtatReseau.horsLigne]) : _etat = initial;

  EtatReseau _etat;
  final _flux = StreamController<EtatReseau>.broadcast();

  void poser(EtatReseau e) {
    _etat = e;
    _flux.add(e);
  }

  @override
  Future<EtatReseau> etat() async => _etat;

  @override
  Stream<EtatReseau> get changements => _flux.stream;

  Future<void> fermer() => _flux.close();
}

class ReseauAndroid implements SurveillanceReseau {
  static const _methodes = MethodChannel('tn.org.fnct.siipi_terrain/appareil');
  static const _evenements = EventChannel('tn.org.fnct.siipi_terrain/reseau');

  static EtatReseau _lire(Object? brut) {
    final m = (brut as Map?) ?? const {};
    return EtatReseau(connecte: m['connecte'] == true, wifi: m['wifi'] == true);
  }

  @override
  Future<EtatReseau> etat() async {
    try {
      return _lire(await _methodes.invokeMethod<Object?>('etatReseau'));
    } on PlatformException {
      return EtatReseau.horsLigne;
    } on MissingPluginException {
      return EtatReseau.horsLigne;
    }
  }

  @override
  Stream<EtatReseau> get changements =>
      _evenements.receiveBroadcastStream().map(_lire).handleError((Object _) {});
}
