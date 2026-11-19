/// Les réponses d'une collecte, telles qu'elles s'écrivent dans la base locale
/// à chaque saisie et telles qu'elles partent vers SIIPI.
///
/// Toute valeur est un texte, comme dans ODK : un entier « 12 », un choix
/// multiple « a b », une position « lat lng alt précision », un instant avec
/// décalage. Une réponse absente n'a pas de clé : jamais une chaîne vide ni un
/// zéro à sa place (règle d'or 1.1).
library;

class InstanceRepetition {
  InstanceRepetition({required this.id, Map<String, String>? valeurs})
      : valeurs = valeurs ?? {};

  /// UUID tiré sur le téléphone : un point relevé garde son identité d'un
  /// envoi à l'autre (cadrage F0 § 5).
  final String id;
  final Map<String, String> valeurs;

  Map<String, dynamic> versJson() => {'id': id, 'valeurs': valeurs};

  static InstanceRepetition depuisJson(Map<String, dynamic> j) =>
      InstanceRepetition(
        id: j['id'] as String,
        valeurs: ((j['valeurs'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), v.toString())),
      );
}

class Reponses {
  Reponses({Map<String, String>? racine, Map<String, List<InstanceRepetition>>? repetitions})
      : racine = racine ?? {},
        repetitions = repetitions ?? {};

  final Map<String, String> racine;
  final Map<String, List<InstanceRepetition>> repetitions;

  List<InstanceRepetition> instances(String repetition) =>
      repetitions.putIfAbsent(repetition, () => []);

  Map<String, dynamic> versJson() => {
        'racine': racine,
        'repetitions': repetitions.map(
            (k, v) => MapEntry(k, v.map((i) => i.versJson()).toList())),
      };

  static Reponses depuisJson(Map<String, dynamic> j) => Reponses(
        racine: ((j['racine'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), v.toString())),
        repetitions: ((j['repetitions'] as Map?) ?? const {}).map((k, v) =>
            MapEntry(
                k.toString(),
                (v as List)
                    .map((i) => InstanceRepetition.depuisJson(i as Map<String, dynamic>))
                    .toList())),
      );
}
