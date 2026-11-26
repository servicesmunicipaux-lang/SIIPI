// Le moteur éprouvé sur un formulaire construit entièrement dans l'éditeur de
// SIIPI (jalon F, F8) : contraintes, calculs et listes en cascade choisis par
// les menus, sans Kobo. La définition (test/donnees/logique_f8.definition.json)
// est celle que SIIPI garde pour ce formulaire ; la campagne `editeur-complet`
// vérifie que sa copie côté serveur (backend/tests/donnees/) est la définition
// enregistrée, et les deux fichiers sont identiques à l'octet près.
//
// Ce que ces tests prouvent : les expressions que les menus écrivent (cascade,
// pulldata, bornes, comparaison, nombre de chiffres, somme avec coalesce,
// condition, assemblage, libellé d'un choix, somme d'une répétition, nombre de
// répétitions par un compteur) se comportent sur le téléphone comme l'auteur l'a
// choisi dans l'éditeur.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/moteur/definition.dart';
import 'package:siipi_terrain/moteur/moteur_formulaire.dart';

DefinitionFormulaire chargerF8() => DefinitionFormulaire.lire(jsonDecode(
        File('test/donnees/logique_f8.definition.json').readAsStringSync())
    as Map<String, dynamic>);

/// Engins fictifs, de même forme que la liste `siipi_engins` servie par SIIPI.
final enginsFictifs = SourceListesMemoire(
  listes: {
    'siipi_engins': [
      {'name': 'e-1', 'label': 'TEST-001 · benne', 'immatriculation': '111 TU 0001', 'type': 'benne', 'classe_collecte': 'c1', 'capacite_m3': '8'},
      {'name': 'e-2', 'label': 'TEST-002 · tracteur', 'immatriculation': '222 TU 0002', 'type': 'tracteur', 'classe_collecte': 'c2', 'capacite_m3': '4'},
    ],
  },
);

MoteurFormulaire moteurF8({String langue = 'fr'}) {
  var n = 0;
  return MoteurFormulaire(
    definition: chargerF8(),
    listes: enginsFictifs,
    horloge: HorlogeFixe(DateTime.utc(2026, 11, 26, 8)),
    langue: langue,
    nouvelId: () => 'uuid-${++n}',
  )..demarrer();
}

void main() {
  test('la définition de l\'éditeur se lit, avec ses expressions XLSForm', () {
    final d = chargerF8();
    expect(d.id, 'test_f8_logique');
    expect(d.parNom['quartier']?.filtreChoix, r'zone = ${zone}');
    expect(d.parNom['nombre_points']?.calcul, r'sum(${compte_point})');
    expect(d.parNom['compte_point']?.calcul, '1');
  });

  test('liste en cascade : les quartiers de la zone choisie', () {
    final m = moteurF8();
    final quartier = m.definition.parNom['quartier']!;
    expect(m.choix(quartier), isEmpty, reason: 'sans zone, aucun quartier');
    m.repondre('zone', 'nord');
    expect(m.choix(quartier).map((c) => c.nom), ['q_nord_1', 'q_nord_2']);
    m.repondre('zone', 'sud');
    expect(m.choix(quartier).map((c) => c.nom), ['q_sud_1']);
  });

  test('valeur d\'une liste servie (pulldata sur siipi_engins)', () {
    final m = moteurF8()..repondre('engin', 'e-2');
    expect(m.valeur('immatriculation'), '222 TU 0002');
    m.repondre('engin', 'e-1');
    expect(m.valeur('immatriculation'), '111 TU 0001');
  });

  group('contraintes, avec le message écrit dans l\'éditeur', () {
    test('bornes', () {
      final m = moteurF8();
      final q = m.definition.parNom['bacs_pleins']!;
      m.repondre('bacs_pleins', '60');
      expect(m.anomalie(q)?.nature, NatureAnomalie.contrainte);
      expect(m.anomalie(q)?.messageFormulaire, 'Entre 0 et 50 bacs.');
      m.repondre('bacs_pleins', '50');
      expect(m.anomalie(q), isNull);
    });

    test('le message en arabe pour un agent en arabe', () {
      final m = moteurF8(langue: 'ar')..repondre('bacs_pleins', '60');
      expect(m.anomalie(m.definition.parNom['bacs_pleins']!)?.messageFormulaire, 'بين 0 و50 حاوية.');
    });

    test('comparaison à une autre réponse', () {
      final m = moteurF8()..repondre('bacs_pleins', '20');
      final q = m.definition.parNom['bacs_vus']!;
      m.repondre('bacs_vus', '10');
      expect(m.anomalie(q)?.nature, NatureAnomalie.contrainte);
      m.repondre('bacs_vus', '25');
      expect(m.anomalie(q), isNull);
    });

    test('nombre de chiffres', () {
      final m = moteurF8();
      final q = m.definition.parNom['code_bac']!;
      m.repondre('code_bac', '12345');
      expect(m.anomalie(q)?.nature, NatureAnomalie.contrainte);
      m.repondre('code_bac', '123456');
      expect(m.anomalie(q), isNull);
    });
  });

  group('calculs', () {
    test('somme (une réponse vide compte zéro) et condition', () {
      final m = moteurF8()..repondre('bacs_pleins', '20');
      expect(m.valeur('total_bacs'), '20');
      expect(m.valeur('niveau'), 'eleve');
      m
        ..repondre('bacs_pleins', '5')
        ..repondre('bacs_vides', '3');
      expect(m.valeur('total_bacs'), '8');
      expect(m.valeur('niveau'), 'normal');
    });

    test('assemblage et libellé d\'un choix', () {
      final m = moteurF8()
        ..repondre('zone', 'nord')
        ..repondre('quartier', 'q_nord_2');
      expect(m.valeur('etiquette'), 'nord / q_nord_2');
      expect(m.valeur('nom_zone'), 'Nord');
    });

    test('somme d\'une répétition et nombre de répétitions', () {
      final m = moteurF8();
      m.ajouterInstance('point');
      m.ajouterInstance('point');
      m.repondre('volume_m3', '1.5', index: 0);
      m.repondre('volume_m3', '2', index: 1);
      expect(m.valeur('volume_total'), '3.5');
      expect(m.valeur('nombre_points'), '2');
      m.retirerInstance('point', 0);
      expect(m.valeur('nombre_points'), '1');
    });
  });

  test('aucune expression illisible', () {
    final m = moteurF8()
      ..repondre('zone', 'sud')
      ..repondre('quartier', 'q_sud_1')
      ..repondre('engin', 'e-1')
      ..repondre('bacs_pleins', '3')
      ..repondre('bacs_vides', '4');
    m.ajouterInstance('point');
    expect(m.erreursExpressions, isEmpty);
  });
}
