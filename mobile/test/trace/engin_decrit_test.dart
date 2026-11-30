// L'engin DÉCRIT (décision de Karim Larguech du 30/11/2026) : dans la branche
// « Collecte depuis le terrain » de la version 1 du formulaire de la FNCT,
// redevenue le formulaire de référence, l'application n'affiche AUCUNE liste
// d'engin ; le trajet part dès que le type d'engin est choisi (« Autre »
// compris) et les chiffres du matricule saisis. L'engin part proposé : la
// commune le rattache à un engin de son registre (Relevés de terrain), jamais
// d'office. La définition le dit dans `engin_decrit`
// (`DEFINITION_FORMULAIRE.md` § 5.1).
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot_trace.dart';
import 'package:siipi_terrain/moteur/definition.dart';
import 'package:siipi_terrain/moteur/moteur_formulaire.dart';
import 'package:siipi_terrain/trace/enregistreur_trace.dart';

import '../outils/banc.dart';
import 'enregistreur_test.dart' show rouler;

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter();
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

  Matcher refus(MotifTraceInterdite motif) => throwsA(isA<TraceInterdite>().having((e) => e.motif, 'motif', motif));

  test('la définition de la version 1 décrit l\'engin : Type_d_engin et chiffres_matricule, groupe Engins', () async {
    final c = await collecteTerrain();
    final d = c.definition.enginDecrit;
    expect(d, isNotNull);
    expect([d!.type, d.matricule, d.groupe], ['Type_d_engin', 'chiffres_matricule', 'group_kp8ox73']);
    expect(c.definition.parNom.containsKey('engin_terrain'), isFalse, reason: 'la version 1 n\'a pas engin_terrain');
  });

  test('branche « Collecte depuis le terrain » : aucune liste d\'engin n\'est posée', () async {
    final c = await collecteTerrain();
    final listesPosees = c.definition.tousLesNoeuds
        .where((n) => n.type == TypeNoeud.choixFichier && !n.estNeutralise && c.moteur.pertinent(n))
        .map((n) => n.nom)
        .toList();
    expect(listesPosees, isEmpty, reason: 'aucune question qui choisit dans engins.csv ou siipi_engins');
    expect(c.moteur.pertinent(c.definition.parNom['Type_d_engin']!), isTrue);
    expect(c.moteur.pertinent(c.definition.parNom['chiffres_matricule']!), isTrue);
  });

  test('refus d\'abord : le refus nomme ce qui manque, aucun service lancé', () async {
    final c = await collecteTerrain();
    expect(c.enginPourTrace, EtatEngin.manquant);
    await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.enginDecritSansTypeNiMatricule));

    await c.repondre('Type_d_engin', 'benne');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: 'un type sans matricule ne décrit pas l\'engin');
    await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.enginDecritSansMatricule));

    await c.repondre('Type_d_engin', null);
    await c.repondre('chiffres_matricule', '1234');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: 'un matricule sans type non plus');
    await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.enginDecritSansType));

    await c.repondre('Type_d_engin', 'tracteur');
    await c.repondre('chiffres_matricule', '12a4');
    expect(c.enginPourTrace, EtatEngin.manquant);
    await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.enginDecritMatriculeIllisible));

    expect(b.sourceTrace.actif, isNull, reason: 'le service n\'a pas été lancé');
    expect(await b.depot.trace(c.collecteId), isNull);
  });

  test('type et matricule : l\'engin est décrit, le trajet part, la collecte se termine et part sans engin désigné', () async {
    final c = await collecteTerrain();
    await c.repondre('Type_d_engin', 'benne');
    await c.repondre('chiffres_matricule', '1234');
    expect(c.enginPourTrace, EtatEngin.decrit);
    await c.demarrerTrace();
    expect(b.sourceTrace.actif, c.collecteId);
    await rouler(b, c.trace!, 3);
    expect(await c.terminer(), isEmpty);

    expect(await c.envoyer(), isTrue);
    b.file.demarrer();
    await b.file.declencher();
    await Banc.attendre(() async => (await b.depot.collecte(c.collecteId))!.etat == EtatCollecte.recue);
    final recue = b.serveur.collectes[c.collecteId]!;
    final reponses = recue['reponses'] as Map<String, dynamic>;
    expect(reponses['Type_d_engin'], 'benne');
    expect(reponses['chiffres_matricule'], '1234');
    expect(reponses.keys.where((k) => k.startsWith('engin')), isEmpty, reason: 'aucun engin désigné ni proposé par une liste');
    expect((recue['trace'] as Map<String, dynamic>)['points'], hasLength(3));
  });

  test('« Autre » comme type, avec le matricule, suffit aussi', () async {
    final c = await collecteTerrain();
    await c.repondre('Type_d_engin', 'OTHER');
    expect(c.enginPourTrace, EtatEngin.manquant);
    await c.repondre('chiffres_matricule', '56789');
    expect(c.enginPourTrace, EtatEngin.decrit, reason: 'la précision « Autre » (texte) n\'est pas exigée');
    await c.demarrerTrace();
    expect(b.sourceTrace.actif, c.collecteId);
  });

  test('le trajet attend le matricule saisi au sens du formulaire (4 à 6 chiffres), pas le premier chiffre', () async {
    final c = await collecteTerrain();
    expect(c.definition.parNom['chiffres_matricule']!.contrainte, isNotNull);
    await c.repondre('Type_d_engin', 'tracteur');
    for (final saisie in ['4', '45', '456', '4567890']) {
      await c.repondre('chiffres_matricule', saisie);
      expect(c.enginPourTrace, EtatEngin.manquant, reason: '« $saisie » ne respecte pas la contrainte');
      await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.enginDecritMatriculeHorsContrainte));
    }
    expect(b.sourceTrace.actif, isNull, reason: 'le service n\'a pas été lancé');
    await c.repondre('chiffres_matricule', '4567');
    expect(c.enginPourTrace, EtatEngin.decrit);
    await c.repondre('chiffres_matricule', '٤٥٦');
    expect(c.enginPourTrace, EtatEngin.manquant, reason: 'trois chiffres, même en chiffres arabes orientaux');
  });

  test('un matricule en chiffres arabes orientaux est lu en chiffres', () async {
    final c = await collecteTerrain();
    await c.repondre('Type_d_engin', 'tracteur');
    await c.repondre('chiffres_matricule', '١٢٣٤');
    expect(c.enginPourTrace, EtatEngin.decrit);
  });

  test('la description effacée après le départ : la collecte ne se termine pas, l\'anomalie mène au matricule', () async {
    final c = await collecteTerrain();
    await c.repondre('Type_d_engin', 'benne');
    await c.repondre('chiffres_matricule', '1234');
    await c.demarrerTrace();
    await rouler(b, c.trace!, 2);
    await c.repondre('chiffres_matricule', null);
    final anomalies = await c.terminer();
    final engin = anomalies.where((a) => a.code == CodeAnomalie.enginDecritIncomplet).toList();
    expect(engin.map((a) => a.question), ['chiffres_matricule']);
    expect(c.modifiable, isTrue);
    await c.repondre('chiffres_matricule', '1234');
    expect(await c.terminer(), isEmpty);
  });

  test('l\'autre branche garde sa liste : un engin désigné l\'emporte, la description n\'est pas posée', () async {
    final c = await collecteTerrain();
    await c.repondre('Comment_souhaitez_vous_aliment', 't_l_charger_depuis_la_plateforme');
    expect(c.moteur.pertinent(c.definition.parNom['engin']!), isTrue);
    expect(c.moteur.pertinent(c.definition.parNom['Type_d_engin']!), isFalse);
    expect(c.enginPourTrace, EtatEngin.manquant);
    await expectLater(c.demarrerTrace(), refus(MotifTraceInterdite.sansEngin));
    await c.repondre('type_engin', 'benne');
    await c.repondre('engin', 'e-1');
    expect(c.enginPourTrace, EtatEngin.designe);
  });
}
