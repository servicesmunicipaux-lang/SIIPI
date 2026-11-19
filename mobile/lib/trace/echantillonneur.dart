/// Le tri des mesures (F4.2, F4.4) : lesquelles entrent dans la trace, et
/// lesquelles y entrent marquées « écartées ».
///
/// Fonction pure, sans appareil ni base : la même décision pour une mesure
/// reçue en direct et pour une mesure relue dans le journal du service après
/// un arrêt de l'application. C'est ce qui permet de rattraper le journal
/// sans rien garder en double ni rien perdre.
library;

import 'geodesie.dart';
import 'point_trace.dart';
import 'reglage_trace.dart';

class Decision {
  const Decision({required this.ecarte, this.motif});
  final bool ecarte;
  final String? motif;
}

/// Tolérance sur l'intervalle en secondes : le récepteur ne livre pas ses
/// mesures à la milliseconde, et un point arrivé 4,9 s après le précédent
/// pour un intervalle de 5 s ne doit pas être perdu (on garderait alors un
/// point toutes les 10 s).
const Duration toleranceIntervalle = Duration(milliseconds: 300);

class Echantillonneur {
  const Echantillonneur(this.reglage, {this.seuil = seuilPrecisionM});

  final ReglageEnregistrement reglage;
  final double seuil;

  /// Rend `null` si la mesure n'entre pas dans la trace.
  ///
  /// [dernier] est le dernier point gardé ; [dernierFiable] le dernier point
  /// gardé non écarté.
  Decision? examiner(PositionTrace p, {PointTrace? dernier, PointTrace? dernierFiable}) {
    if (dernier != null) {
      // Une mesure qui n'est pas postérieure à la dernière gardée (horloge du
      // récepteur revenue en arrière, mesure rejouée) ne s'insère pas : la
      // trace reste dans l'ordre du temps.
      if (!p.instant.isAfter(dernier.instant)) return null;
      switch (reglage.mode) {
        case ModeIntervalle.secondes:
          final ecart = p.instant.difference(dernier.instant);
          if (ecart < Duration(seconds: reglage.intervalleS) - toleranceIntervalle) return null;
        case ModeIntervalle.metres:
          // Loin du dernier point gardé ET du dernier point fiable : sinon un
          // téléphone immobile, à la précision mauvaise, remplirait la trace
          // d'une mesure par seconde, chacune « loin » de la précédente.
          if (_distance(p, dernier) < reglage.distanceM) return null;
          if (dernierFiable != null && _distance(p, dernierFiable) < reglage.distanceM) return null;
      }
    }
    final precision = p.precisionM;
    if (precision == null) return const Decision(ecarte: true, motif: MotifEcart.precisionInconnue);
    if (precision > seuil) return const Decision(ecarte: true, motif: MotifEcart.precision);
    return const Decision(ecarte: false);
  }

  static double _distance(PositionTrace p, PointTrace q) =>
      distanceMetres(p.latitude, p.longitude, q.latitude, q.longitude);
}
