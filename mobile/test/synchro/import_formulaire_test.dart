// L'import d'un formulaire depuis l'application (décision du 30/11/2026,
// partie 2), contre le faux serveur et la base locale réelle : ce qui part, ce
// qui ne part pas, et ce que l'agent reçoit.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/appareil/selecteur_classeur.dart';
import 'package:siipi_terrain/reseau/client_terrain.dart';
import 'package:siipi_terrain/synchro/import_formulaire.dart';

import '../outils/banc.dart';

/// Des octets de classeur fictifs : le faux serveur ne lit que leur empreinte.
List<int> classeurFictif(int graine) => List<int>.generate(4096, (i) => (i * 13 + graine) & 0xff);

void main() {
  late Banc b;
  late ImportFormulaire import;

  setUp(() async {
    b = await Banc.monter();
    await b.connecterEtSynchroniser();
    import = ImportFormulaire(client: b.client, session: b.session, reseau: b.reseau, synchro: b.synchro);
  });
  tearDown(() => b.demonter());

  int importsEnvoyes() => b.serveur.journal.where((l) => l == 'POST /terrain/formulaires/import').length;

  group('ce qui ne part pas', () {
    test('une extension qui n’est pas celle d’un classeur', () async {
      final r = await import.importer(ClasseurChoisi(nom: 'photo.jpg', octets: classeurFictif(1)));
      expect(r.issue, IssueImport.extensionRefusee);
      expect(importsEnvoyes(), 0);
    });

    test('un fichier de plus de 8 Mo', () async {
      final r = await import.importer(ClasseurChoisi(nom: 'gros.xlsx', octets: List<int>.filled(octetsMaxClasseur + 1, 0)));
      expect(r.issue, IssueImport.tropGros);
      expect(importsEnvoyes(), 0);
    });

    test('hors réseau : rien ne part, rien n’est gardé en file', () async {
      b.reseau.poser(EtatReseau.horsLigne);
      final r = await import.importer(ClasseurChoisi(nom: 'formulaire.xlsx', octets: classeurFictif(2)));
      expect(r.issue, IssueImport.horsReseau);
      expect(importsEnvoyes(), 0);
      // Le réseau revient : l'import ne part pas tout seul.
      b.reseau.poser(const EtatReseau(connecte: true, wifi: true));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(importsEnvoyes(), 0);
      expect(b.serveur.formulairesImportes, isEmpty);
    });

    test('jeton expiré : l’agent se reconnecte', () async {
      b.serveur.jetonsValides.clear();
      final r = await import.importer(ClasseurChoisi(nom: 'formulaire.xlsx', octets: classeurFictif(3)));
      expect(r.issue, IssueImport.reconnexion);
    });
  });

  test('refusé par le contrôle : chaque erreur avec sa feuille, sa ligne et sa colonne', () async {
    b.serveur.erreursImport = [
      {'feuille': 'survey', 'ligne': 12, 'colonne': 'type', 'message': 'Ligne 12 : le type « geoshape » n’est pas lu.'},
      {'feuille': 'choices', 'ligne': 4, 'colonne': null, 'message': 'Ligne 4 : le choix n’a pas de nom.'},
      {'feuille': 'classeur', 'ligne': null, 'colonne': null, 'message': 'Le classeur n’a pas de feuille settings.'},
    ];
    final avant = (await b.depot.formulaires()).length;
    final r = await import.importer(ClasseurChoisi(nom: 'mauvais.xls', octets: classeurFictif(4)));
    expect(r.issue, IssueImport.refuse);
    expect(r.erreurs.map((e) => (e.feuille, e.ligne, e.colonne)).toList(), [
      ('survey', 12, 'type'),
      ('choices', 4, null),
      ('classeur', null, null),
    ]);
    expect(r.erreurs.first.message, contains('geoshape'));
    expect((await b.depot.formulaires()).length, avant);
  });

  test('un autre refus de SIIPI (code déjà pris) : son message', () async {
    b.serveur.refusImport = 'Le formulaire « x » de votre commune a été conçu dans SIIPI.';
    final r = await import.importer(ClasseurChoisi(nom: 'x.xlsx', octets: classeurFictif(5)));
    expect(r.issue, IssueImport.refusServeur);
    expect(r.message, contains('conçu dans SIIPI'));
  });

  test('accepté (.xls) : en service, synchronisé, sur le téléphone ; le corps ne porte que le fichier', () async {
    final octets = classeurFictif(6);
    final avant = (await b.depot.formulaires()).length;
    final r = await import.importer(ClasseurChoisi(nom: 'Collecte terrain.xls', octets: octets));
    expect(r.issue, IssueImport.importe);
    expect(r.synchronise, isTrue);
    expect(r.formulaire!.format, 'xls');
    final locaux = await b.depot.formulaires();
    expect(locaux.length, avant + 1);
    expect(locaux.map((f) => f.versionId), contains(r.formulaire!.versionId));
    // Le corps : le nom et le contenu, rien qui désigne une personne.
    final corps = b.serveur.importsRecus.single;
    expect(corps.keys.toSet(), {'nomFichier', 'contenu'});
    expect(base64Decode(corps['contenu'] as String), octets);

    // Le même fichier, de nouveau : « déjà en service », rien de plus sur le téléphone.
    final rejeu = await import.importer(ClasseurChoisi(nom: 'Collecte terrain.xls', octets: octets));
    expect(rejeu.issue, IssueImport.dejaEnService);
    expect(rejeu.formulaire!.versionId, r.formulaire!.versionId);
    expect((await b.depot.formulaires()).length, avant + 1);
    expect(b.serveur.formulairesImportes.length, 1);
  });

  test('le client lit un refus 422 sans liste d’erreurs comme un refus ordinaire', () async {
    // Une collecte refusée (422, sans « erreurs ») reste une ErreurRefus, pas
    // une ErreurFormulaireRefuse : la file d'envoi la traite comme avant.
    final jeton = await b.session.jetonValide();
    b.serveur.circuitRefuse = 'X';
    final c = <String, dynamic>{
      'format': 'siipi-collecte/1', 'id': 'c-1', 'formulaire_version_id': 'version-ref-1',
      'commence_le': '2026-11-30T08:00:00.000+01:00', 'termine_le': '2026-11-30T08:10:00.000+01:00',
      'reponses': {'Nom_de_circuit': 'X'},
    };
    await expectLater(
      b.client.envoyerCollecte(jeton!, c),
      throwsA(isA<ErreurRefus>().having((e) => e is ErreurFormulaireRefuse, 'formulaire', isFalse)),
    );
  });
}
