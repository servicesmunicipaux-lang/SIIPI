// Les pièces pures de la trace (F4) : le tri des mesures (intervalle en
// secondes ou en mètres, précision), le découpage en tronçons et sa
// correction, la lecture du journal du service, l'export GPX. Sans appareil,
// sans base.
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/moteur/definition.dart';
import 'package:siipi_terrain/trace/decoupage.dart';
import 'package:siipi_terrain/trace/echantillonneur.dart';
import 'package:siipi_terrain/trace/geodesie.dart';
import 'package:siipi_terrain/trace/gpx.dart';
import 'package:siipi_terrain/trace/journal_trace.dart';
import 'package:siipi_terrain/trace/point_trace.dart';
import 'package:siipi_terrain/trace/reglage_trace.dart';

final t0 = DateTime.utc(2026, 11, 19, 7);

/// Une mesure : [metresNord] au nord d'un point de Tunis, [s] secondes après
/// 8 h (heure de Tunis).
PositionTrace mesure(int seq, double s, {double metresNord = 0, double? precision = 4, String collecte = 'c-1'}) =>
    PositionTrace(
      collecteId: collecte,
      seq: seq,
      latitude: 36.8 + metresNord / 111195,
      longitude: 10.18,
      instant: t0.add(Duration(milliseconds: (s * 1000).round())),
      precisionM: precision,
      altitude: 12,
    );

/// Le tri appliqué à une suite de mesures, comme le fait l'enregistreur.
List<PointTrace> trier(ReglageEnregistrement r, List<PositionTrace> mesures) {
  final e = Echantillonneur(r);
  final gardes = <PointTrace>[];
  for (final m in mesures) {
    final fiable = gardes.where((p) => !p.ecarte).lastOrNull;
    final d = e.examiner(m, dernier: gardes.lastOrNull, dernierFiable: fiable);
    if (d != null) gardes.add(PointTrace.depuisMesure(m, rang: gardes.length + 1, ecarte: d.ecarte, motif: d.motif));
  }
  return gardes;
}

const secondes5 = ReglageEnregistrement(mode: ModeIntervalle.secondes, intervalleS: 5, distanceM: 10);
const metres20 = ReglageEnregistrement(mode: ModeIntervalle.metres, intervalleS: 5, distanceM: 20);

void main() {
  group('réglage (F4.2)', () {
    test('le formulaire de la FNCT donne 5 s ; une distance du formulaire donne le mode mètres', () {
      final r = ReglageEnregistrement.depuisDefinition(const ReglageTrace(question: 'trajet', intervalleS: 5));
      expect(r.mode, ModeIntervalle.secondes);
      expect(r.intervalleS, 5);
      expect(r.origine, OrigineReglage.formulaire);
      final m = ReglageEnregistrement.depuisDefinition(
          const ReglageTrace(question: 'trajet', intervalleS: 5, distanceM: 25));
      expect(m.mode, ModeIntervalle.metres);
      expect(m.distanceM, 25);
      expect(ReglageEnregistrement.depuisDefinition(null).intervalleS, intervalleDefautS);
    });

    test('le choix de l\'agent est ramené dans les bornes du cadrage, et noté comme le sien', () {
      final r = secondes5.choisi(intervalleS: 600);
      expect(r.intervalleS, intervalleMaxS);
      expect(r.origine, OrigineReglage.agent);
      expect(secondes5.choisi(mode: ModeIntervalle.metres, distanceM: 1).distanceM, distanceMinM);
      expect(secondes5.choisi(intervalleS: 0).intervalleS, intervalleMinS);
      expect(metres20.versJson()['intervalle_s'], isNull, reason: 'le mode mètres ne prétend pas un intervalle en secondes');
      expect(metres20.versJson()['distance_m'], 20);
    });
  });

  group('tri des mesures (F4.2, F4.4)', () {
    test('intervalle en secondes : un point toutes les 5 s, avec une tolérance de quelques dixièmes', () {
      final gardes = trier(secondes5, [
        for (var i = 0; i <= 20; i++) mesure(i + 1, i.toDouble()), // une mesure par seconde
        mesure(22, 24.8), // 4,8 s après le point de 20 s : gardé (tolérance)
        mesure(23, 25.0), // 0,2 s après : non
      ]);
      expect(gardes.map((p) => p.instant.difference(t0).inMilliseconds), [0, 5000, 10000, 15000, 20000, 24800]);
      expect(gardes.map((p) => p.rang), [1, 2, 3, 4, 5, 6]);
    });

    test('intervalle en mètres : un point dès 20 m parcourus, rien à l\'arrêt', () {
      final gardes = trier(metres20, [
        for (var i = 0; i < 10; i++) mesure(i + 1, i.toDouble()), // immobile 10 s
        mesure(11, 10, metresNord: 15), // 15 m : non
        mesure(12, 11, metresNord: 21), // 21 m : oui
        mesure(13, 12, metresNord: 30), // 9 m du précédent : non
        mesure(14, 13, metresNord: 42), // 21 m : oui
      ]);
      expect(gardes.map((p) => p.seq), [1, 12, 14]);
      final d = distanceMetres(gardes[0].latitude, gardes[0].longitude, gardes[1].latitude, gardes[1].longitude);
      expect(d, closeTo(21, 0.5));
    });

    test('en mètres, un téléphone immobile à la précision mauvaise ne remplit pas la trace', () {
      final gardes = trier(metres20, [
        mesure(1, 0),
        for (var i = 1; i <= 30; i++) mesure(i + 1, i.toDouble(), metresNord: (i.isEven ? 1 : -1) * 3, precision: 40),
      ]);
      expect(gardes, hasLength(1));
    });

    test('précision au-delà de 15 m ou inconnue : point gardé, marqué écarté, avec son motif', () {
      final gardes = trier(secondes5, [
        mesure(1, 0),
        mesure(2, 5, precision: 15), // au seuil : fiable
        mesure(3, 10, precision: 15.1),
        mesure(4, 15, precision: null),
        mesure(5, 20),
      ]);
      expect(gardes.map((p) => p.ecarte), [false, false, true, true, false]);
      expect(gardes[2].motifEcart, MotifEcart.precision);
      expect(gardes[3].motifEcart, MotifEcart.precisionInconnue);
      expect(gardes[3].precisionM, isNull, reason: 'une précision absente reste absente, jamais 0');
      expect(gardes[3].versEnvoi().containsKey('precision_m'), isFalse);
    });

    test('une mesure qui n\'est pas postérieure à la dernière gardée n\'entre pas', () {
      final gardes = trier(secondes5, [mesure(1, 10), mesure(2, 0), mesure(3, 10), mesure(4, 15)]);
      expect(gardes.map((p) => p.seq), [1, 4]);
    });

    test('la vitesse est convertie en km/h ; absente, elle reste absente', () {
      final p = PointTrace.depuisMesure(
        PositionTrace(collecteId: 'c', seq: 1, latitude: 36.8, longitude: 10.1, instant: t0, vitesseMs: 10),
        rang: 1,
        ecarte: false,
      );
      expect(p.vitesseKmh, closeTo(36, 1e-9));
      expect(p.versEnvoi().containsKey('altitude'), isFalse);
      expect(DateTime.parse(p.horodatage).isAtSameMomentAs(t0), isTrue, reason: 'un instant avec son décalage');
      expect(p.horodatage, matches(RegExp(r'[+-]\d\d:\d\d$')));
    });
  });

  group('découpage (F4.7)', () {
    final premier = premierTroncon(id: 't1', prochainRang: 1, instant: '2026-11-19T08:00:00.000+01:00');

    test('couper ferme le tronçon ouvert sur le dernier point et ouvre le suivant', () {
      final l = couper([premier], dernierRang: 10, nouvelId: 't2', instant: 'x');
      expect(l, hasLength(2));
      expect(l[0].rangFin, 10);
      expect(l[0].ouvert, isFalse);
      expect(l[1].rangDebut, 11);
      expect(l[1].ouvert, isTrue);
      expect(l[1].rang, 2);
      expect(premier.ouvert, isTrue, reason: 'la liste d\'origine n\'est pas modifiée');
    });

    test('refus : rien à couper sans tronçon ouvert, ni dans un tronçon sans point', () {
      expect(() => couper(const [], dernierRang: 3, nouvelId: 'x', instant: 'x'),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.aucunTronconOuvert)));
      final l = couper([premier], dernierRang: 10, nouvelId: 't2', instant: 'x');
      expect(() => couper(l, dernierRang: 10, nouvelId: 't3', instant: 'x'),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.tronconVide)));
    });

    test('la coupure se corrige après coup, sans laisser un tronçon vide', () {
      var l = couper([premier], dernierRang: 10, nouvelId: 't2', instant: 'x');
      l = couper(l, dernierRang: 20, nouvelId: 't3', instant: 'x');
      final avancee = deplacerCoupure(l, 0, nouveauRangFin: 7, dernierRang: 25);
      expect([avancee[0].rangFin, avancee[1].rangDebut, avancee[1].rangFin], [7, 8, 20]);
      final reculee = deplacerCoupure(l, 1, nouveauRangFin: 25, dernierRang: 25);
      expect([reculee[1].rangFin, reculee[2].rangDebut], [25, 26], reason: 'le tronçon ouvert peut rester vide');
      expect(() => deplacerCoupure(l, 0, nouveauRangFin: 0, dernierRang: 25),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.horsBornes)));
      expect(() => deplacerCoupure(l, 0, nouveauRangFin: 20, dernierRang: 25),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.horsBornes)),
          reason: 'le tronçon 2 garderait zéro point');
      expect(() => deplacerCoupure(l, 2, nouveauRangFin: 22, dernierRang: 25),
          throwsA(isA<CoupureImpossible>().having((e) => e.motif, 'motif', MotifCoupure.pasUneCoupure)));
      expect(() => deplacerCoupure(l, 1, nouveauRangFin: 26, dernierRang: 25),
          throwsA(isA<CoupureImpossible>()), reason: 'au-delà du dernier point');
    });

    test('une coupure déplacée réattribue les points posés qu\'elle traverse', () {
      final l = couper([premier], dernierRang: 10, nouvelId: 't2', instant: 'x');
      PointPose pp(String id, int rang, String troncon) => PointPose(
          instanceId: id, rangTrace: rang, horodatage: 'x', latitude: 36.8, longitude: 10.1, tronconId: troncon);
      final points = [pp('a', 3, 't1'), pp('b', 9, 't1'), pp('c', 10, 't2'), pp('d', 12, 't2')];
      final avancee = deplacerCoupure(l, 0, nouveauRangFin: 8, dernierRang: 15);
      expect(reattribuer(points, avancee[0], avancee[1], 8).map((p) => '${p.instanceId}:${p.tronconId}'),
          ['b:t2'], reason: 'c était posé après la coupure, au rang 10 : il reste dans t2');
      final reculee = deplacerCoupure(l, 0, nouveauRangFin: 12, dernierRang: 15);
      expect(reattribuer(points, reculee[0], reculee[1], 12).map((p) => '${p.instanceId}:${p.tronconId}'),
          ['c:t1'], reason: 'd, posé juste après le point 12, est sur la coupure : il garde son tronçon');
    });

    test('un point posé juste après « Couper ici » ne change pas de tronçon sur un aller-retour', () {
      final l = couper([premier], dernierRang: 10, nouvelId: 't2', instant: 'x');
      // Posé après la coupure : rang_trace 10, dans t2.
      var points = [
        PointPose(instanceId: 'p', rangTrace: 10, horodatage: 'x', latitude: 36.8, longitude: 10.1, tronconId: 't2'),
      ];
      List<PointPose> appliquer(List<Troncon> tr, int fin) {
        final changes = {for (final p in reattribuer(points, tr[0], tr[1], fin)) p.instanceId: p};
        return [for (final p in points) changes[p.instanceId] ?? p];
      }

      // La coupure recule d'un point (le point 10 passe dans t2), puis est
      // rétablie : le point posé ne passe jamais dans t1.
      final reculee = deplacerCoupure(l, 0, nouveauRangFin: 9, dernierRang: 15);
      points = appliquer(reculee, 9);
      expect(points.single.tronconId, 't2');
      final retablie = deplacerCoupure(reculee, 0, nouveauRangFin: 10, dernierRang: 15);
      points = appliquer(retablie, 10);
      expect(points.single.tronconId, 't2', reason: 'sur la coupure rétablie : il garde son tronçon');
      // Une coupure qui passe vraiment après lui l'emmène dans t1.
      final avancee = deplacerCoupure(retablie, 0, nouveauRangFin: 12, dernierRang: 15);
      points = appliquer(avancee, 12);
      expect(points.single.tronconId, 't1');
    });

    test('longueur d\'un tronçon : les points écartés n\'y comptent pas', () {
      final pts = trier(secondes5, [
        mesure(1, 0),
        mesure(2, 5, metresNord: 100),
        mesure(3, 10, metresNord: 5000, precision: 80), // aberrant, écarté
        mesure(4, 15, metresNord: 200),
      ]);
      expect(longueurM(pts), closeTo(200, 1));
    });
  });

  group('journal du service (F4.9)', () {
    test('une ligne coupée par un arrêt brutal est ignorée ; ordre et unicité par numéro', () {
      final lignes = [
        '{"collecte":"c-1","seq":2,"latitude":36.8,"longitude":10.1,"horodatage":1000,"precision":4}',
        '{"collecte":"c-1","seq":1,"latitude":36.8,"longitude":10.1,"horodatage":500,"precision":null}',
        '{"collecte":"c-2","seq":3,"latitude":36.8,"longitude":10.1,"horodatage":1500}',
        '{"collecte":"c-1","seq":2,"latitude":0,"longitude":0,"horodatage":1000}',
        'pas du json',
        '{"collecte":"c-1","seq":4,"latitude":36.8,"longitude":10.1}',
        '{"collecte":"c-1","seq":5,"latitude":36.8,"lon',
      ].join('\n');
      final l = lireJournal(lignes, collecteId: 'c-1');
      expect(l.map((p) => p.seq), [1, 2], reason: 'sans heure, la mesure 4 n\'est pas datée « maintenant »');
      expect(l[0].precisionM, isNull);
      expect(l[1].latitude, 36.8, reason: 'la première ligne d\'un numéro est la bonne');
      expect(lireJournal(lignes, collecteId: 'c-1', apresSeq: 1).map((p) => p.seq), [2]);
    });

    test('une position hors du globe est illisible', () {
      expect(PositionTrace.lire({'collecte': 'c', 'seq': 1, 'latitude': 91, 'longitude': 0, 'horodatage': 1}), isNull);
    });
  });

  group('export GPX', () {
    test('un segment par tronçon, sans les points écartés, heures en UTC, points posés en wpt', () {
      final pts = trier(secondes5, [
        mesure(1, 0),
        mesure(2, 5, metresNord: 50),
        mesure(3, 10, metresNord: 100, precision: 60),
        mesure(4, 15, metresNord: 150),
        mesure(5, 20, metresNord: 200),
      ]);
      final troncons = couper([premierTroncon(id: 't1', prochainRang: 1, instant: 'x')],
          dernierRang: 2, nouvelId: 't2', instant: 'x');
      final gpx = versGpx(
        nomTrace: 'Collecte <test> & essai',
        points: pts,
        troncons: troncons,
        nomPoint: (n) => 'TEST point $n',
        description: (traces, ecartes) => 'TEST $traces tracés, $ecartes écartés',
        pointsPoses: [
          PointPose(
              instanceId: 'i1', rangTrace: 2, horodatage: pts[1].horodatage, latitude: 36.81, longitude: 10.18),
        ],
      );
      expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(RegExp('<trkseg>').allMatches(gpx).length, 2);
      expect(RegExp('<trkpt ').allMatches(gpx).length, 4, reason: 'le point écarté est hors du tracé');
      expect(gpx, contains('<desc>TEST 4 tracés, 1 écartés</desc>'), reason: "la description vient de l'appelant (ARB)");
      expect(gpx, contains('<name>TEST point 1</name>'));
      expect(gpx, contains('<time>2026-11-19T07:00:00.000Z</time>'), reason: '8 h à Tunis = 7 h UTC');
      expect(gpx, contains('<wpt lat="36.8100000" lon="10.1800000">'));
      expect(gpx, contains('Collecte &lt;test&gt; &amp; essai'));
      expect(RegExp('<trkseg>').allMatches(gpx).length, RegExp('</trkseg>').allMatches(gpx).length);
      expect(gpx, isNot(contains('agent')), reason: 'aucun nom ni compte dans le fichier');
    });
  });
}
