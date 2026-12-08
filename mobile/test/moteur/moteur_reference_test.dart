// Le moteur éprouvé sur la définition du formulaire de référence, telle que
// SIIPI l'a produite (formulaire type « Collecte des données primaires »,
// version 1, lue en base le 19/11/2026 : test/donnees/).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/moteur/definition.dart';
import 'package:siipi_terrain/moteur/moteur_formulaire.dart';

DefinitionFormulaire chargerReference() => DefinitionFormulaire.lire(jsonDecode(
        File('test/donnees/collecte_donnees_primaires.definition.json').readAsStringSync())
    as Map<String, dynamic>);

/// Engins fictifs, de même forme que la liste `siipi_engins` servie par SIIPI
/// (`type_formulaire` : la catégorie du formulaire de la FNCT, migration 118,
/// que `engins.csv` sert dans `type_engin`).
final listesFictives = SourceListesMemoire(
  listes: {
    'siipi_engins': [
      {'name': 'e-1', 'label': 'TEST-001 · benne', 'immatriculation': '111 TU 0001', 'type': 'benne', 'type_formulaire': 'benne', 'classe_collecte': 'c1', 'capacite_m3': '8'},
      {'name': 'e-2', 'label': 'TEST-002 · tracteur', 'immatriculation': '222 TU 0002', 'type': 'tracteur', 'type_formulaire': 'tracteur', 'classe_collecte': 'c2', 'capacite_m3': '4'},
      {'name': 'e-3', 'label': 'TEST-003 · benne tasseuse', 'immatriculation': '333 TU 0003', 'type': 'benne_tasseuse', 'type_formulaire': 'benne', 'classe_collecte': 'c1', 'capacite_m3': '12'},
    ],
  },
  commune: {'code_municipalite': '1111'},
);

MoteurFormulaire nouveauMoteur({SourceListes? listes, Horloge? horloge, String langue = 'fr'}) {
  var n = 0;
  return MoteurFormulaire(
    definition: chargerReference(),
    listes: listes ?? listesFictives,
    horloge: horloge ?? HorlogeFixe(DateTime.utc(2026, 11, 19, 7, 35, 41)),
    langue: langue,
    nouvelId: () => 'uuid-${++n}',
  );
}

void main() {
  test('la définition se lit, et un format inconnu est refusé', () {
    final d = chargerReference();
    expect(d.id, 'collecte_donnees_primaires');
    expect(d.point, 'group_yr3lt49');
    expect(d.trace?.intervalleS, 5);
    expect(d.parNom['engin']?.fichier, 'engins.csv');
    expect(d.fichierPour(nomPulldata: 'engins')?.listeSiipi, 'siipi_engins');
    expect(
        () => DefinitionFormulaire.lire({'format': 'siipi-formulaire/2'}),
        throwsA(isA<FormatInconnu>()));
    expect(() => DefinitionFormulaire.lire({}), throwsA(isA<FormatInconnu>()));
  });

  group('ce qui désigne une personne', () {
    test('n\'est jamais affiché, ni collecté, ni envoyé', () {
      final m = nouveauMoteur()..demarrer();
      final d = m.definition;
      for (final nom in [
        'username', 'deviceid', 'phonenumber', 'audit', 'start-geopoint',
        'personnel_grp', 'fonction_personnel', 'chauffeur', 'nb_chauffeurs',
        'nb_agents', 'group_ps78j60', 'Nom_et_Pr_nom', 'Photo_002',
      ]) {
        final n = d.parNom[nom]!;
        expect(n.estNeutralise, isTrue, reason: nom);
        expect(m.visible(n), isFalse, reason: nom);
      }
      m.repondre('Nom_et_Pr_nom', 'Nom fictif');
      m.repondre('fonction_personnel', 'chauffeur', index: 0);
      expect(m.valeur('Nom_et_Pr_nom'), '');
      expect(m.instances('personnel_grp'), isEmpty);
      expect(() => m.ajouterInstance('personnel_grp'), returnsNormally);
      m.repondre('fonction_personnel', 'chauffeur', index: 0);
      final export = jsonEncode(m.exporter());
      for (final nom in ['Nom_et_Pr_nom', 'personnel_grp', 'nb_chauffeurs', 'nb_agents', 'username', 'deviceid', 'fonction_personnel']) {
        expect(export.contains('"$nom"'), isFalse, reason: nom);
      }
    });

    test('une métadonnée interdite est ignorée même sans la marque du serveur', () {
      final d = DefinitionFormulaire.lire({
        'format': 'siipi-formulaire/1',
        'formulaire': {'id': 'f', 'titre': {'fr': 'F'}},
        'questions': [
          {'type': 'deviceid', 'nom': 'deviceid', 'ligne': 2},
          {'type': 'text', 'nom': 'q', 'ligne': 3, 'calcul': null},
          {'type': 'calculate', 'nom': 'c', 'ligne': 4, 'calcul': r"concat('x', ${deviceid})"},
        ],
      });
      final m = MoteurFormulaire(definition: d, listes: SourceListesMemoire(), nouvelId: () => 'x')
        ..demarrer();
      expect(m.visible(d.parNom['deviceid']!), isFalse);
      expect(m.valeur('c'), 'x');
      expect((m.exporter()['reponses'] as Map).containsKey('deviceid'), isFalse);
    });
  });

  group('métadonnées et heure', () {
    test('start est un instant avec décalage, today le jour de Tunis', () {
      final m = nouveauMoteur(horloge: HorlogeFixe(DateTime.utc(2026, 11, 19, 23, 30)))
        ..demarrer();
      expect(m.valeur('start'), '2026-11-19T23:30:00.000+00:00');
      // 23 h 30 UTC, c'est déjà le 20 à Tunis.
      expect(m.valeur('today'), '2026-11-20');
      expect(m.valeur('end'), '');
      m.terminer();
      expect(m.valeur('end'), '2026-11-19T23:30:00.000+00:00');
    });

    test('une collecte reprise garde son début', () {
      final h = HorlogeFixe(DateTime.utc(2026, 11, 19, 7));
      final m = nouveauMoteur(horloge: h)..demarrer();
      h.avancer(const Duration(hours: 3));
      final reprise = MoteurFormulaire(
        definition: m.definition,
        listes: listesFictives,
        horloge: h,
        reponses: m.reponses,
        nouvelId: () => 'z',
      )..demarrer();
      expect(reprise.valeur('start'), '2026-11-19T07:00:00.000+00:00');
    });

    test('une valeur par défaut once(now()) est posée à la création', () {
      final m = nouveauMoteur()..demarrer();
      expect(m.valeur('Enter_a_date_and_time'), '2026-11-19T07:35:41.000+00:00');
      // Elle est cachée (relevant false()) : ni affichée ni envoyée.
      expect(m.visible(m.definition.parNom['Enter_a_date_and_time']!), isFalse);
      expect((m.exporter()['reponses'] as Map).containsKey('Enter_a_date_and_time'), isFalse);
    });
  });

  group('gouvernorat, commune et calculs', () {
    test('le filtre de choix retient les communes du gouvernorat', () {
      final m = nouveauMoteur()..demarrer();
      final commune = m.definition.parNom['commune']!;
      expect(m.choix(commune), isEmpty, reason: 'sans gouvernorat, aucun gouv_id ne vaut ""');
      m.repondre('gouvernorat', '11');
      final choix = m.choix(commune);
      expect(choix.length, 8);
      expect(choix.every((c) => c.colonnes['gouv_id'] == '11'), isTrue);
      expect(m.valeur('nom_gouvernorat'), 'Tunis');
      expect(m.valeur('id_gouvernorat'), '11');
      m.repondre('commune', '1111');
      expect(m.valeur('id_commune'), '1111');
      expect(m.valeur('nom_commune'), 'Tunis Ville');
      expect(m.visible(m.definition.parNom['note_id_com']!), isFalse);
    });

    test('changer de gouvernorat recalcule ce qui en dépend', () {
      final m = nouveauMoteur()..demarrer();
      m.repondre('gouvernorat', '11');
      m.repondre('gouvernorat', '12');
      expect(m.valeur('nom_gouvernorat'), 'Ariana');
      m.repondre('gouvernorat', null);
      expect(m.valeur('nom_gouvernorat'), '');
      expect(m.valeur('id_gouvernorat'), '');
    });

    test('l\'aiguillage montre un seul des deux blocs', () {
      final m = nouveauMoteur()..demarrer();
      final plateforme = m.definition.parNom['group_kc7qe91']!;
      final terrain = m.definition.parNom['group_mb2qr63']!;
      expect(m.visible(plateforme), isFalse);
      expect(m.visible(terrain), isFalse);
      m.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
      expect(m.visible(plateforme), isTrue);
      expect(m.visible(m.definition.parNom['type_engin']!), isTrue);
      expect(m.visible(terrain), isFalse);
      expect(m.visible(m.definition.parNom['chiffres_matricule']!), isFalse,
          reason: 'la pertinence d\'un groupe s\'hérite');
      m.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
      expect(m.visible(plateforme), isFalse);
      expect(m.visible(m.definition.parNom['chiffres_matricule']!), isTrue);
    });
  });

  group('engins servis par SIIPI (engins.csv ← siipi_engins)', () {
    MoteurFormulaire prepare() => nouveauMoteur()
      ..demarrer()
      ..repondre('gouvernorat', '11')
      ..repondre('commune', '1111')
      ..repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');

    test('filtre par commune et par type, autre toujours en dernier', () {
      final m = prepare();
      final engin = m.definition.parNom['engin']!;
      expect(m.choix(engin).map((c) => c.nom), ['autre']);
      m.repondre('type_engin', 'benne');
      // Depuis la migration 118, une benne tasseuse est servie dans la
      // catégorie « benne » du formulaire : e-3 passe le filtre.
      expect(m.choix(engin).map((c) => c.nom), ['e-1', 'e-3', 'autre']);
      m.repondre('type_engin', 'tracteur');
      expect(m.choix(engin).map((c) => c.nom), ['e-2', 'autre']);
      // Une autre commune : aucune ligne ne porte son code.
      m.repondre('commune', '1112');
      expect(m.choix(engin).map((c) => c.nom), ['autre']);
    });

    test('pulldata, jr:choice-name et la note interpolée', () {
      final m = prepare()
        ..repondre('type_engin', 'benne')
        ..repondre('engin', 'e-1');
      expect(m.valeur('id_engin'), 'e-1');
      expect(m.valeur('matricule_engin'), '111 TU 0001');
      expect(m.valeur('nom_type_engin'), 'Benne');
      final note = m.definition.parNom['note_engin']!;
      expect(m.texte(note.libelle, note), 'Engin : e-1, matricule 111 TU 0001');
      expect(m.libelleChoix(m.definition.parNom['engin']!, 'e-1'), 'TEST-001 · benne');
      m.repondre('engin', 'autre');
      expect(m.valeur('matricule_engin'), '', reason: 'pulldata rend une chaîne vide pour autre');
      expect(m.libelleChoix(m.definition.parNom['engin']!, 'autre'), 'autre',
          reason: 'sans écran, le moteur n\'écrit aucun libellé : c\'est l\'écran qui le pose (ARB)');
      m.libelleAutre = 'Autre';
      expect(m.libelleChoix(m.definition.parNom['engin']!, 'autre'), 'Autre');
    });

    test('une liste jamais téléchargée n\'est pas une liste vide : elle se signale', () {
      final m = nouveauMoteur(listes: SourceListesMemoire(commune: {'code_municipalite': '1111'}))
        ..demarrer()
        ..repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme')
        ..repondre('type_engin', 'benne');
      expect(m.choix(m.definition.parNom['engin']!), isEmpty);
      expect(m.listesManquantes, contains('siipi_engins'));
    });
  });

  group('collecte depuis le terrain', () {
    MoteurFormulaire prepare() => nouveauMoteur()
      ..demarrer()
      ..repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');

    test('contrainte regex et son calcul', () {
      final m = prepare();
      final q = m.definition.parNom['chiffres_matricule']!;
      m.repondre('chiffres_matricule', '123');
      expect(m.anomalie(q)?.nature, NatureAnomalie.contrainte);
      expect(m.anomalie(q)?.code, CodeAnomalie.contrainte);
      expect(m.anomalie(q)?.messageFormulaire, isNull, reason: 'le message vient des fichiers ARB');
      expect(nouveauMoteur(langue: 'ar').anomalie(q), isNull);
      m.repondre('chiffres_matricule', '12a45');
      expect(m.anomalie(q)?.nature, NatureAnomalie.format);
      m.repondre('chiffres_matricule', '12345');
      expect(m.anomalie(q), isNull);
      expect(m.valeur('calculation'), '02-12345');
      final note = m.definition.parNom['_calculation']!;
      expect(m.texte(note.libelle, note), '02-12345');
    });

    test('« Autre » ne s\'affiche que pour le choix OTHER', () {
      final m = prepare();
      final autre = m.definition.parNom['Autre']!;
      expect(m.visible(autre), isFalse);
      m.repondre('Type_d_engin', 'OTHER');
      expect(m.visible(autre), isTrue);
      m.repondre('Autre', 'Camion plateau');
      m.repondre('Type_d_engin', 'benne');
      expect(m.visible(autre), isFalse);
      // La saisie reste sur le téléphone, mais ne part pas.
      expect(m.valeur('Autre'), 'Camion plateau');
      expect((m.exporter()['reponses'] as Map).containsKey('Autre'), isFalse);
    });
  });

  group('la répétition des points', () {
    test('identité, rang calculé, valeurs par défaut', () {
      final m = nouveauMoteur()..demarrer();
      final i0 = m.ajouterInstance('group_yr3lt49');
      final i1 = m.ajouterInstance('group_yr3lt49');
      expect(m.instances('group_yr3lt49').map((i) => i.id), ['uuid-1', 'uuid-2']);
      expect(m.valeur('calculation_point', index: i0), 'PT-1');
      expect(m.valeur('calculation_point', index: i1), 'PT-2');
      final note = m.definition.parNom['ID_calculation_point']!;
      expect(m.texte(note.libelle, note, index: i1), 'ID: PT-2');
      expect(m.valeur('Enter_a_date_and_time_001', index: i1), '2026-11-19T07:35:41.000+00:00');
      m.retirerInstance('group_yr3lt49', 0);
      expect(m.instances('group_yr3lt49').single.id, 'uuid-2');
      expect(m.valeur('calculation_point', index: 0), 'PT-1');
    });

    test('pertinence, choix multiple, requis et contrainte par instance', () {
      final m = nouveauMoteur()..demarrer();
      m.ajouterInstance('group_yr3lt49');
      m.ajouterInstance('group_yr3lt49');
      final type = m.definition.parNom['Type']!;
      final etat = m.definition.parNom['_tat']!;
      final photo = m.definition.parNom['Point_and_shoot_Use_mera_to_take_a_photo']!;
      m.repondre('Point', 'conteneur point_noir', index: 0);
      m.repondre('Point', 'point_noir', index: 1);
      expect(m.visible(type, index: 0), isTrue);
      expect(m.visible(type, index: 1), isFalse);
      expect(m.anomalie(type, index: 0)?.nature, NatureAnomalie.requise);
      expect(m.anomalie(type, index: 1), isNull);
      m.repondre('_tat', 'mauvais', index: 0);
      // La contrainte du formulaire impose « bon » (constat du cadrage § 2.2) :
      // le téléphone l'applique telle qu'elle est écrite.
      expect(m.anomalie(etat, index: 0)?.nature, NatureAnomalie.contrainte);
      expect(m.visible(photo, index: 0), isTrue);
      m.repondre('_tat', 'bon', index: 0);
      expect(m.anomalie(etat, index: 0), isNull);
      m.repondre('Type', 'plastique', index: 0);
      expect(m.valider(), isEmpty);
    });

    test('la position du point et l\'export par instance', () {
      final m = nouveauMoteur()..demarrer();
      m.ajouterInstance('group_yr3lt49');
      m.repondre('Localisation', '36.8 10.18 12.0 4.5', index: 0);
      m.repondre('Point', 'parc', index: 0);
      m.repondre('photo', 'media-1.jpg', index: 0);
      final export = m.exporter();
      final points = (export['repetitions'] as Map)['group_yr3lt49'] as List;
      expect(points.single['id'], 'uuid-1');
      expect(points.single['rang'], 1);
      expect(points.single['reponses'], {
        'Localisation': '36.8 10.18 12.0 4.5',
        'calculation_point': 'PT-1',
        'Point': 'parc',
        'photo': 'media-1.jpg',
      });
      expect(m.mediasRetenus(), {'media-1.jpg'});
    });
  });

  test('l\'export ne porte ni valeur vide ni question non pertinente', () {
    final m = nouveauMoteur()..demarrer();
    m.repondre('Nom_de_circuit', 'Circuit TEST-A');
    m.repondre('Type_de_circuit', 'porte___porte');
    m.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
    m.repondre('chiffres_matricule', '4321');
    m.repondre('Photo_001', 'media-9.jpg');
    m.terminer();
    final r = m.exporter()['reponses'] as Map;
    expect(r['Nom_de_circuit'], 'Circuit TEST-A');
    expect(r['calculation'], '02-4321');
    expect(r['start'], isNotNull);
    expect(r['end'], isNotNull);
    expect(r['today'], '2026-11-19');
    expect(r.values.every((v) => (v as String).isNotEmpty), isTrue);
    expect(r.containsKey('type_engin'), isFalse);
    expect(r.containsKey('nom_gouvernorat'), isFalse, reason: 'calcul vide, non envoyé');
    expect(m.mediasRetenus(), {'media-9.jpg'});
    m.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
    expect(m.mediasRetenus(), isEmpty, reason: 'la photo d\'un bloc devenu sans objet ne part pas');
    expect(m.erreursExpressions, isEmpty);
  });

  test('libellés en arabe, ou en français à défaut', () {
    final m = nouveauMoteur(langue: 'ar')..demarrer();
    expect(m.definition.titre.dans('ar'), 'جمع المعطيات الأولية');
    final q = m.definition.parNom['Nom_de_circuit']!;
    expect(m.texte(q.libelle, q), 'Nom de circuit');
    // Le libellé d'« autre » vient des fichiers ARB, posé par l'écran.
    m.libelleAutre = 'أخرى';
    expect(m.libelleChoix(m.definition.parNom['engin']!, 'autre'), 'أخرى');
  });
}
