/// Le réglage de l'enregistrement de la trace (F4.2) : un intervalle en
/// secondes ou en mètres, au choix de l'agent ; la valeur par défaut vient du
/// formulaire (`definition.trace`, `DEFINITION_FORMULAIRE.md` § 5).
library;

import '../moteur/definition.dart';

enum ModeIntervalle { secondes, metres }

/// Bornes du cadrage F0 § 6 : de 1 à 60 s, ou de 5 à 100 m. Valeurs de
/// départ, à mesurer en F4 sur les téléphones relevés.
const int intervalleMinS = 1;
const int intervalleMaxS = 60;
const int distanceMinM = 5;
const int distanceMaxM = 100;

/// Sans réglage dans le formulaire : 5 s (cadrage F0 § 6, formulaire Kobo).
const int intervalleDefautS = 5;
const int distanceDefautM = 10;

/// Au-delà de cette précision estimée, un point est marqué et écarté du tracé
/// affiché, jamais effacé (cadrage F0 § 6 : seuil d'alerte de A-6).
const double seuilPrecisionM = 15;

/// D'où vient le réglage : du formulaire, de la valeur par défaut de SIIPI
/// quand le formulaire n'en donne pas (`intervalle_origine` = `defaut`), ou
/// d'un choix de l'agent.
enum OrigineReglage { formulaire, defaut, agent }

class ReglageEnregistrement {
  const ReglageEnregistrement({
    required this.mode,
    required this.intervalleS,
    required this.distanceM,
    this.origine = OrigineReglage.formulaire,
  });

  final ModeIntervalle mode;
  final int intervalleS;
  final int distanceM;
  final OrigineReglage origine;

  /// Le réglage du formulaire. Une distance donnée par le formulaire
  /// (`trajet_distance_m`) fait du mode « mètres » le mode par défaut ;
  /// sinon, l'intervalle en secondes (`trajet_intervalle_s`, ou le réglage
  /// `interval=n` écrit par Kobo). Une valeur hors bornes y est ramenée.
  factory ReglageEnregistrement.depuisDefinition(ReglageTrace? trace) {
    final distance = trace?.distanceM;
    final parDefaut = distance == null && (trace == null || trace.intervalleParDefaut);
    return ReglageEnregistrement(
      mode: distance == null ? ModeIntervalle.secondes : ModeIntervalle.metres,
      intervalleS: _borner(trace?.intervalleS ?? intervalleDefautS, intervalleMinS, intervalleMaxS),
      distanceM: _borner(distance?.round() ?? distanceDefautM, distanceMinM, distanceMaxM),
      origine: parDefaut ? OrigineReglage.defaut : OrigineReglage.formulaire,
    );
  }

  /// L'origine lue dans un réglage gardé (`versJson`) ; une valeur inconnue
  /// est celle du formulaire.
  static OrigineReglage lireOrigine(Object? nom) =>
      OrigineReglage.values.where((o) => o.name == nom).firstOrNull ?? OrigineReglage.formulaire;

  /// Le choix de l'agent, ramené dans les bornes.
  ReglageEnregistrement choisi({ModeIntervalle? mode, int? intervalleS, int? distanceM}) =>
      ReglageEnregistrement(
        mode: mode ?? this.mode,
        intervalleS: _borner(intervalleS ?? this.intervalleS, intervalleMinS, intervalleMaxS),
        distanceM: _borner(distanceM ?? this.distanceM, distanceMinM, distanceMaxM),
        origine: OrigineReglage.agent,
      );

  /// Ce qui est demandé au récepteur GPS d'Android : la cadence des mesures,
  /// et la distance minimale en mode « mètres ». Le tri exact se fait ensuite
  /// dans l'application ([Echantillonneur]), le même pour un point reçu en
  /// direct et pour un point relu dans le journal.
  int get cadenceMs => mode == ModeIntervalle.secondes ? intervalleS * 1000 : 1000;
  double get distanceDemandeeM => mode == ModeIntervalle.metres ? distanceM.toDouble() : 0;

  Map<String, dynamic> versJson() => {
        'mode': mode.name,
        'intervalle_s': mode == ModeIntervalle.secondes ? intervalleS : null,
        'distance_m': mode == ModeIntervalle.metres ? distanceM : null,
        'seuil_precision_m': seuilPrecisionM,
        'origine': origine.name,
      };

  @override
  bool operator ==(Object other) =>
      other is ReglageEnregistrement &&
      other.mode == mode &&
      other.intervalleS == intervalleS &&
      other.distanceM == distanceM &&
      other.origine == origine;

  @override
  int get hashCode => Object.hash(mode, intervalleS, distanceM, origine);
}

int _borner(int v, int min, int max) => v < min ? min : (v > max ? max : v);
