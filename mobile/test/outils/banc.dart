// Le banc d'essai commun : une base locale SQLite sur le poste (FFI), un
// dossier de médias jetable, le faux serveur, et les pièces de l'application
// branchées comme sur le téléphone.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:siipi_terrain/appareil/capture_objets.dart';
import 'package:siipi_terrain/appareil/photo.dart';
import 'package:siipi_terrain/appareil/position.dart';
import 'package:siipi_terrain/appareil/reseau.dart';
import 'package:siipi_terrain/appareil/selecteur_classeur.dart';
import 'package:siipi_terrain/application/services.dart';
import 'package:siipi_terrain/commun/horodatage.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/donnees/depot.dart';
import 'package:siipi_terrain/reseau/client_terrain.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';
import 'package:siipi_terrain/synchro/session.dart';
import 'package:siipi_terrain/synchro/synchro_descendante.dart';
import 'package:siipi_terrain/trace/registre_traces.dart';
import 'package:siipi_terrain/trace/source_trace.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'faux_serveur.dart';

/// La version 1 du formulaire de la FNCT (16/11/2026), sur laquelle les essais
/// de F3 à F5 ont été écrits : ils l'éprouvent telle quelle. Redevenue le
/// formulaire de référence le 30/11/2026 : sa branche « Collecte depuis le
/// terrain » décrit l'engin (`engin_decrit`, relu par le contrôle de F1).
Map<String, dynamic> definitionReference() => jsonDecode(
    File('test/donnees/collecte_donnees_primaires.definition.json').readAsStringSync()) as Map<String, dynamic>;

/// La version 2 (décision du 26/11/2026), formulaire de référence jusqu'au
/// 30/11/2026, retirée depuis : la version 1 plus `engin_terrain`, l'engin de
/// la liste dans la branche « Collecte depuis le terrain ». Lue en base le
/// 27/11/2026 ; `engin_decrit` et la correspondance de la migration 117 ajoutés
/// le 30/11/2026 par le contrôle de F1.
Map<String, dynamic> definitionReferenceV2() => jsonDecode(
    File('test/donnees/collecte_donnees_primaires_v2.definition.json').readAsStringSync()) as Map<String, dynamic>;

/// Les textes de notification des essais (l'application les tire des
/// fichiers ARB).
const textesEssai = TextesNotification(
    titre: 'TEST titre', enCours: 'TEST en cours', enPause: 'TEST en pause', gpsCoupe: 'TEST GPS coupé');

/// Engins fictifs, de même forme que `siipi_engins` (depuis la migration 117,
/// `type_formulaire` : la catégorie du formulaire de la FNCT, que `engins.csv`
/// sert dans `type_engin`).
final enginsFictifs = <Map<String, String>>[
  {'name': 'e-1', 'label': 'TEST-001 · benne', 'immatriculation': '111 TU 0001', 'type': 'benne', 'type_formulaire': 'benne', 'classe_collecte': 'c1', 'capacite_m3': '8'},
  {'name': 'e-2', 'label': 'TEST-002 · tracteur', 'immatriculation': '222 TU 0002', 'type': 'tracteur', 'type_formulaire': 'tracteur', 'classe_collecte': 'c2', 'capacite_m3': '4'},
];

class Banc {
  Banc._(this.dossier, this.db, this.depot, this.serveur, this.client, this.session, this.reseau,
      this.synchro, this.file, this.horloge);

  final Directory dossier;
  final Database db;
  final Depot depot;
  final FauxServeur serveur;
  final ClientTerrain client;
  final Session session;
  final ReseauSimule reseau;
  final SynchroDescendante synchro;
  final FileEnvoi file;
  final Horloge horloge;

  String get dossierMedias => p.join(dossier.path, 'medias');

  static const uuid = Uuid();
  static String nouvelId() => uuid.v4();

  static Future<Banc> monter({int tailleMorceau = 64 * 1024, Horloge? horloge, Map<String, dynamic>? definition}) async {
    sqfliteFfiInit();
    final dossier = await Directory.systemTemp.createTemp('siipi_terrain_');
    final db = await ouvrirBaseLocale(databaseFactoryFfi, p.join(dossier.path, 'terrain.db'));
    final h = horloge ?? const HorlogeSysteme();
    final depot = Depot(db, horloge: h);
    final serveur = FauxServeur(definition: definition ?? definitionReference(), listes: {'siipi_engins': enginsFictifs});
    await serveur.demarrer();
    final client = ClientTerrainHttp(serveur.adresse, delai: const Duration(seconds: 5));
    final session = Session(depot: depot, coffre: CoffreJetonMemoire(), client: client, horloge: h);
    final reseau = ReseauSimule(const EtatReseau(connecte: true, wifi: true));
    final synchro = SynchroDescendante(depot: depot, client: client, session: session, horloge: h);
    final file = FileEnvoi(
      depot: depot,
      client: client,
      session: session,
      reseau: reseau,
      tailleMorceau: tailleMorceau,
      relance: const Duration(hours: 1),
    );
    return Banc._(dossier, db, depot, serveur, client, session, reseau, synchro, file, h);
  }

  /// Les services de l'application, branchés sur ce banc ; sans fond de
  /// carte (aucune tuile chargée pendant les tests).
  /// Le service de trace simulé du banc, et sa batterie.
  final SourceTraceSimulee sourceTrace = SourceTraceSimulee();
  final BatterieSimulee batterie = BatterieSimulee(const NiveauBatterie(pourcentage: 80, enCharge: false));
  late final RegistreTraces traces = RegistreTraces(source: sourceTrace, batterie: batterie, textes: textesEssai);

  Services services(
          {SourcePosition? position, CapturePhoto? photo, CaptureVideo? video, EnregistreurSon? son, SelecteurClasseur? classeur}) =>
      Services(
        depot: depot,
        client: client,
        session: session,
        synchro: synchro,
        file: file,
        reseau: reseau,
        position: position ?? PositionSimulee(),
        photo: photo ?? CapturePhotoSimulee(null),
        video: video ?? CaptureVideoSimulee(),
        son: son ?? EnregistreurSonSimule(),
        dossierMedias: dossierMedias,
        nouvelId: nouvelId,
        versionApplication: 'essai',
        traces: traces,
        horloge: horloge,
        selecteurClasseur: classeur ?? SelecteurClasseurSimule(),
      )..fondDeCarte = false;

  Future<void> connecterEtSynchroniser() async {
    await session.connecter('agent.test@exemple.invalid', 'mot-de-passe-de-test');
    await synchro.synchroniser();
  }

  Future<void> demonter() async {
    await file.arreter();
    await db.close();
    await serveur.arreter();
    await reseau.fermer();
    await dossier.delete(recursive: true);
  }

  /// Attend qu'une condition tienne, sans dormir à l'aveugle.
  static Future<void> attendre(Future<bool> Function() condition,
      {Duration limite = const Duration(seconds: 20)}) async {
    final fin = DateTime.now().add(limite);
    while (!await condition()) {
      if (DateTime.now().isAfter(fin)) throw StateError('condition non atteinte en $limite');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}

/// Des octets de photo fictifs, assez nombreux pour partir en plusieurs
/// morceaux.
List<int> photoFictive(int taille, {int graine = 7}) =>
    List<int>.generate(taille, (i) => (i * 31 + graine) & 0xff);
