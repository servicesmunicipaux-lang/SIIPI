/// Les distances sur la sphère, pour l'intervalle en mètres et la longueur
/// d'un tronçon. Un téléphone donne quelques mètres de précision : la formule
/// de haversine sur une sphère de rayon moyen suffit largement (l'écart avec
/// l'ellipsoïde reste sous 0,5 %).
library;

import 'dart:math' as math;

/// Le rayon moyen de la Terre (UGGI), en mètres.
const double rayonTerreM = 6371008.8;

double _radians(double degres) => degres * math.pi / 180;

/// La distance entre deux positions, en mètres.
double distanceMetres(double lat1, double lng1, double lat2, double lng2) {
  final dLat = _radians(lat2 - lat1);
  final dLng = _radians(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(_radians(lat1)) * math.cos(_radians(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * rayonTerreM * math.asin(math.min(1, math.sqrt(a)));
}
