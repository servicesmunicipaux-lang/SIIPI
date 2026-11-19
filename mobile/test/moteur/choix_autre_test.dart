// « Autre » sur une liste servie par SIIPI ouvre une saisie hors liste
// (DEFINITION_FORMULAIRE.md § 4) : ce que l'agent a vu part avec la collecte,
// sous la clé `<question>@autre` (mobile/ECARTS_CONTRAT.md § 2).
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/moteur/moteur_formulaire.dart';

import 'moteur_reference_test.dart' show nouveauMoteur;

void main() {
  MoteurFormulaire prepare() => nouveauMoteur()
    ..demarrer()
    ..repondre('gouvernorat', '11')
    ..repondre('commune', '1111')
    ..repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme')
    ..repondre('type_engin', 'benne');

  test('autre sans précision ne se termine pas ; précisé, il part avec la collecte', () {
    final m = prepare()..repondre('engin', choixAutre);
    final engin = m.definition.parNom['engin']!;
    expect(m.anomalie(engin)?.code, CodeAnomalie.precisionAutre);
    expect(m.valider().map((a) => a.question), contains('engin'));

    m.preciserAutre('engin', 'Camion prêté par la commune voisine');
    expect(m.anomalie(engin), isNull);
    expect(m.precisionAutre('engin'), 'Camion prêté par la commune voisine');
    final export = m.exporter()['reponses'] as Map;
    expect(export['engin'], choixAutre);
    expect(export[cleAutre('engin')], 'Camion prêté par la commune voisine');
    m.libelleAutre = 'Autre';
    expect(m.libelleChoix(engin, choixAutre), 'Autre : Camion prêté par la commune voisine');
  });

  test('un autre choix efface la précision : elle ne part jamais avec un engin de la liste', () {
    final m = prepare()
      ..repondre('engin', choixAutre)
      ..preciserAutre('engin', 'Engin hors liste')
      ..repondre('engin', 'e-1');
    expect(m.precisionAutre('engin'), '');
    expect((m.exporter()['reponses'] as Map).containsKey(cleAutre('engin')), isFalse);
    // Sans « autre », la précision n'est pas reçue.
    m.preciserAutre('engin', 'ignoré');
    expect(m.precisionAutre('engin'), '');
  });

  test('une liste du formulaire (pas servie) n\'a pas de choix autre', () {
    final m = prepare();
    final q = m.definition.parNom['type_engin']!;
    expect(m.choix(q).any((c) => c.nom == choixAutre), isFalse);
  });
}
