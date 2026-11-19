/// L'heure d'une collecte : un instant avec son décalage, et le jour de Tunis.
///
/// Point ouvert 4 de `DECISIONS_2026-11-12.md` § 3, variante C du cadrage F0
/// § 5.4 : un instant sans ambiguïté (`2026-11-13T07:35:41.000+01:00`) que le
/// serveur stocke en `timestamptz`, et un jour métier qui est celui de Tunis.
/// Ni texte UTC sans décalage (le piège des waypoints écrits « Z » en heure
/// locale), ni heure locale nue (ambiguë dès que le téléphone est mal réglé).
library;

/// Une source d'heure, remplaçable dans les tests.
abstract interface class Horloge {
  DateTime maintenant();
}

class HorlogeSysteme implements Horloge {
  const HorlogeSysteme();
  @override
  DateTime maintenant() => DateTime.now();
}

/// Une horloge arrêtée, avancée à la main (tests).
class HorlogeFixe implements Horloge {
  HorlogeFixe(this.instant);
  DateTime instant;
  void avancer(Duration d) => instant = instant.add(d);
  @override
  DateTime maintenant() => instant;
}

String _deux(int n) => n.toString().padLeft(2, '0');
String _trois(int n) => n.toString().padLeft(3, '0');

/// L'instant au format ISO 8601, à l'heure du téléphone, avec son décalage.
///
/// Un `DateTime` UTC est écrit en `+00:00` : c'est le même instant, et le
/// serveur en tire le jour de Tunis.
String instantAvecDecalage(DateTime instant) {
  final d = instant.isUtc ? instant : instant.toLocal();
  final decalage = d.isUtc ? Duration.zero : d.timeZoneOffset;
  final signe = decalage.isNegative ? '-' : '+';
  final minutes = decalage.inMinutes.abs();
  return '${d.year.toString().padLeft(4, '0')}-${_deux(d.month)}-${_deux(d.day)}'
      'T${_deux(d.hour)}:${_deux(d.minute)}:${_deux(d.second)}.${_trois(d.millisecond)}'
      '$signe${_deux(minutes ~/ 60)}:${_deux(minutes % 60)}';
}

/// Tunis est à UTC+1 toute l'année (pas d'heure d'été depuis 2009). Le jour
/// métier ne dépend donc pas du fuseau réglé sur le téléphone.
const Duration decalageTunis = Duration(hours: 1);

/// Le jour de Tunis d'un instant, `AAAA-MM-JJ`.
String jourTunis(DateTime instant) {
  final t = instant.toUtc().add(decalageTunis);
  return '${t.year.toString().padLeft(4, '0')}-${_deux(t.month)}-${_deux(t.day)}';
}
