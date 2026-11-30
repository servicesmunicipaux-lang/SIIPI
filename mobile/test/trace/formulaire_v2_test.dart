// La version 2 du formulaire de la FNCT (décision du 26/11/2026) : dans la
// branche « Collecte depuis le terrain », la version 1 ne posait qu'un type
// d'engin ; aucun engin n'y était désigné, et une trace en exige un (point
// ouvert 1, variante B). L'agent ne pouvait y enregistrer aucun trajet
// (constaté sur émulateur le 26/11/2026). La version 2 y ajoute `engin_terrain`,
// un engin de `engins.csv` filtré par le type choisi. Les essais de F3 à F5
// restent écrits sur la version 1, qu'ils éprouvent telle quelle (`banc.dart`).
// Le 30/11/2026, la version 1 redevient le formulaire de référence (l'engin y
// est décrit, engin_decrit_test.dart) ; la version 2, retirée, reste lisible
// par les collectes commencées sous elle : ces essais la gardent.
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/trace/enregistreur_trace.dart';

import '../outils/banc.dart';
import 'enregistreur_test.dart' show rouler;

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter(definition: definitionReferenceV2());
    await b.connecterEtSynchroniser();
  });

  tearDown(() async => b.demonter());

  Future<ControleurCollecte> collecteTerrain() async {
    final c = await ControleurCollecte.nouvelle(
      depot: b.depot,
      versionId: (await b.depot.formulaires()).single.versionId,
      dossierMedias: b.dossierMedias,
      nouvelId: Banc.nouvelId,
    );
    await c.brancherTrace(b.traces);
    await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
    return c;
  }

  test('branche « Collecte depuis le terrain » : sans engin choisi, toujours pas de trace', () async {
    final c = await collecteTerrain();
    final question = c.definition.parNom['engin_terrain']!;
    expect(c.moteur.pertinent(question), isTrue, reason: 'la question est posée dans la branche terrain');
    expect(c.moteur.pertinent(c.definition.parNom['engin']!), isFalse, reason: 'la liste de l\'autre branche ne l\'est pas');
    await c.repondre('Type_d_engin', 'tracteur');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: 'un type ne désigne pas un engin');
    // La version 2 décrit aussi l'engin (type et matricule) : le refus nomme
    // le matricule qui manque (décision du 30/11/2026).
    await expectLater(c.demarrerTrace(),
        throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', MotifTraceInterdite.enginDecritSansMatricule)));
    expect(b.sourceTrace.actif, isNull);
  });

  test('branche « Collecte depuis le terrain » : l\'engin de la liste, filtré par le type, et la trace part', () async {
    final c = await collecteTerrain();
    final question = c.definition.parNom['engin_terrain']!;
    await c.repondre('Type_d_engin', 'tracteur');
    // « autre » est ajouté par l'application à toute liste servie, jamais filtré.
    expect(c.moteur.choix(question).map((x) => x.nom), ['e-2', 'autre'], reason: 'filtre type_engin=\${Type_d_engin}');
    await c.repondre('Type_d_engin', 'benne');
    expect(c.moteur.choix(question).map((x) => x.nom), ['e-1', 'autre']);
    await c.repondre('engin_terrain', 'e-1');
    expect(c.enginPourTrace, EtatEngin.designe);
    await c.demarrerTrace();
    expect(b.sourceTrace.actif, c.collecteId);
    await rouler(b, c.trace!, 3);
    expect(await c.terminer(), isEmpty, reason: 'la collecte de la branche terrain se termine avec son trajet');
    final envoi = await b.depot.collecte(c.collecteId);
    expect(envoi, isNotNull);
  });

  test('« Autre » comme type d\'engin : aucun engin de la liste ; « autre » précisé propose l\'engin, la trace part', () async {
    final c = await collecteTerrain();
    final question = c.definition.parNom['engin_terrain']!;
    await c.repondre('Type_d_engin', 'OTHER');
    expect(c.moteur.choix(question).map((x) => x.nom), ['autre'],
        reason: 'aucun engin de siipi_engins n\'a le type OTHER : seul « autre » reste');
    expect(c.enginPourTrace, EtatEngin.manquant);
    await c.repondre('engin_terrain', 'autre');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: '« autre » sans dire quoi');
    await c.preciserAutre('engin_terrain', 'Camion TEST prêté');
    expect(c.enginPourTrace, EtatEngin.propose);
    await c.demarrerTrace();
    expect(b.sourceTrace.actif, c.collecteId);
  });
}
