/// L'export local de la trace au format GPX 1.1 (F4).
///
/// Un segment (`trkseg`) par tronçon, les points écartés pour leur précision
/// hors du tracé (comptés dans la description), les points posés en
/// `wpt`. Aucun nom de personne, aucun identifiant de compte ni de
/// téléphone : le fichier nomme la collecte, pas l'agent.
///
/// Les heures GPX sont en UTC (`xsd:dateTime` terminé par `Z`) : c'est le
/// même instant que l'horodatage avec décalage de la base, converti, jamais
/// une heure locale étiquetée « Z » (le piège des waypoints, cadrage F0
/// § 5.4).
library;

import 'decoupage.dart';
import 'point_trace.dart';

String _echapper(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _heureUtc(String horodatage) => DateTime.parse(horodatage).toUtc().toIso8601String();

String _coord(double v) => v.toStringAsFixed(7);

String _trkpt(PointTrace p) {
  final b = StringBuffer('      <trkpt lat="${_coord(p.latitude)}" lon="${_coord(p.longitude)}">');
  if (p.altitude != null) b.write('<ele>${p.altitude!.toStringAsFixed(1)}</ele>');
  b.write('<time>${_heureUtc(p.horodatage)}</time>');
  b.write('</trkpt>\n');
  return b.toString();
}

/// [nomTrace] : le titre du formulaire et le jour, jamais un nom d'agent.
/// [nomPoint] et [description] viennent des fichiers ARB, dans la langue de
/// l'agent : le fichier ne porte aucun texte en dur.
String versGpx({
  required String nomTrace,
  required List<PointTrace> points,
  required List<Troncon> troncons,
  required List<PointPose> pointsPoses,
  required String Function(int numero) nomPoint,
  required String Function(int traces, int ecartes) description,
  String createur = 'SIIPI Terrain (FNCT)',
}) {
  final dernierRang = points.isEmpty ? 0 : points.last.rang;
  final ecartes = points.where((p) => p.ecarte).length;
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8"?>\n')
    ..write('<gpx version="1.1" creator="${_echapper(createur)}" xmlns="http://www.topografix.com/GPX/1/1">\n')
    ..write('  <metadata><name>${_echapper(nomTrace)}</name>')
    ..write('<desc>${_echapper(description(points.length - ecartes, ecartes))}</desc>')
    ..write('</metadata>\n');
  var numero = 0;
  for (final p in pointsPoses) {
    numero++;
    b.write('  <wpt lat="${_coord(p.latitude)}" lon="${_coord(p.longitude)}">'
        '<time>${_heureUtc(p.horodatage)}</time><name>${_echapper(nomPoint(numero))}</name></wpt>\n');
  }
  b.write('  <trk><name>${_echapper(nomTrace)}</name>\n');
  // Sans tronçon (trace d'avant le découpage), un seul segment.
  final segments = troncons.isEmpty
      ? [points]
      : [for (final t in troncons) pointsDuTroncon(points, t, dernierRang).toList()];
  for (final s in segments) {
    final retenus = s.where((p) => !p.ecarte).toList();
    if (retenus.isEmpty) continue;
    b.write('    <trkseg>\n');
    for (final p in retenus) {
      b.write(_trkpt(p));
    }
    b.write('    </trkseg>\n');
  }
  b.write('  </trk>\n</gpx>\n');
  return b.toString();
}
