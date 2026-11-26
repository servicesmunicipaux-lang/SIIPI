/// Un seul enregistreur par collecte, pour toute la vie de l'application.
///
/// L'enregistreur continue d'écrire les points quand l'agent quitte l'écran
/// de la collecte (la trace tourne toujours). Rouvrir la collecte rend le
/// même enregistreur : deux enregistreurs écoutant le même service
/// numéroteraient les mêmes points chacun de son côté.
library;

import '../donnees/depot.dart';
import '../donnees/depot_trace.dart';
import 'enregistreur_trace.dart';
import 'reglage_trace.dart';
import 'source_trace.dart';

class RegistreTraces {
  RegistreTraces({required this.source, required this.batterie, required this.textes});

  final SourceTrace source;
  final SourceBatterie batterie;
  final Map<String, Future<EnregistreurTrace>> _ouverts = {};

  /// Les textes de la notification, dans la langue de l'agent : tirés des
  /// fichiers ARB au démarrage (`main.dart`), avant toute reprise de trace,
  /// puis reposés par l'écran quand la langue change.
  TextesNotification textes;

  /// De nouveaux textes : chaque trace ouverte les prend, et un service qui
  /// trace repart avec eux.
  Future<void> poserTextes(TextesNotification nouveaux) async {
    textes = nouveaux;
    for (final f in _ouverts.values) {
      try {
        await (await f).changerTextes(nouveaux);
      } on Object {
        // Un enregistreur qui n'a pas pu s'ouvrir n'a pas de service.
      }
    }
  }

  Future<EnregistreurTrace> ouvrir({
    required Depot depot,
    required String collecteId,
    required String Function() nouvelId,
  }) {
    return _ouverts.putIfAbsent(collecteId, () async {
      final collecte = await depot.collecte(collecteId);
      if (collecte == null) throw CollecteInterdite(MotifInterdiction.collecteAbsente, collecteId);
      final definition = await depot.definition(collecte.versionId);
      return EnregistreurTrace.ouvrir(
        depot: depot,
        source: source,
        batterie: batterie,
        collecteId: collecteId,
        nouvelId: nouvelId,
        reglageFormulaire: ReglageEnregistrement.depuisDefinition(definition.trace),
        questionTrajet: definition.trace?.question,
        textes: textes,
      );
    }).then((e) async {
      await e.changerTextes(textes);
      return e;
    }, onError: (Object erreur) {
      _ouverts.remove(collecteId);
      throw erreur;
    });
  }

  /// Au démarrage de l'application : chaque trace qui était en cours reprend
  /// (journal rattrapé, service relancé si Android l'avait arrêté), sans
  /// attendre que l'agent rouvre sa collecte. Rend le nombre de traces reprises.
  Future<int> reprendreTracesActives(Depot depot, String Function() nouvelId) async {
    var n = 0;
    for (final id in await depot.collectesATraceActive()) {
      await ouvrir(depot: depot, collecteId: id, nouvelId: nouvelId);
      n++;
    }
    return n;
  }
}
