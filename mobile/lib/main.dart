import 'dart:io';

import 'package:flutter_map/flutter_map.dart' show BuiltInMapCachingProvider;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'appareil/capture_objets.dart';
import 'appareil/photo.dart';
import 'appareil/position.dart';
import 'appareil/reseau.dart';
import 'application/application.dart';
import 'application/services.dart';
import 'collecte/controleur_collecte.dart';
import 'donnees/base_locale.dart';
import 'donnees/depot.dart';
import 'reseau/client_terrain.dart';
import 'synchro/file_envoi.dart';
import 'synchro/session.dart';
import 'synchro/synchro_descendante.dart';
import 'trace/registre_traces.dart';
import 'trace/source_trace.dart';
import 'widgets/messages.dart';

/// L'adresse de l'API proposée à la première connexion, fixée à la
/// construction (`--dart-define=SIIPI_API=https://…/api`) ; l'agent peut la
/// changer sur l'écran de connexion.
const String adresseApiParDefaut = String.fromEnvironment('SIIPI_API');
const String versionApplication = "0.7.0 (engin décrit, import d'un formulaire)";

/// Plafond du cache des tuiles déjà vues : 100 Mo (flutter_map en garde 1 Go
/// par défaut, trop pour un téléphone d'entrée de gamme). Valeur de départ, à
/// mesurer sur les téléphones relevés.
const int plafondCacheTuiles = 100 * 1000 * 1000;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await ouvrirBaseLocale(databaseFactory, p.join(await getDatabasesPath(), 'siipi_terrain.db'));
  final depot = Depot(db);
  final dossier = await getApplicationSupportDirectory();
  final client = ClientTerrainHttp((await depot.parametre('adresse_api')) ?? adresseApiParDefaut);
  final session = Session(depot: depot, coffre: CoffreJetonSecurise(), client: client);
  final reseau = ReseauAndroid();
  final file = FileEnvoi(depot: depot, client: client, session: session, reseau: reseau);
  const uuid = Uuid();
  // L'export GPX va dans le dossier de l'application visible par câble USB
  // (Android/data/…/files), sinon dans son dossier privé.
  Directory? externe;
  try {
    externe = await getExternalStorageDirectory();
  } on Object {
    externe = null;
  }
  // La langue de l'agent avant toute reprise de trace : la notification
  // permanente part dans sa langue (fichiers ARB), jamais avec un texte en
  // dur que l'écran ne viendrait corriger qu'à la réouverture de la collecte.
  final langue = await depot.parametre('langue');
  final textes = textesHorsEcran(langue, WidgetsBinding.instance.platformDispatcher.locale.languageCode);
  final traces = RegistreTraces(
      source: SourceTraceAndroid(), batterie: BatterieAndroid(), textes: textesNotification(textes));
  final services = Services(
    depot: depot,
    client: client,
    session: session,
    synchro: SynchroDescendante(depot: depot, client: client, session: session),
    file: file,
    reseau: reseau,
    position: PositionAndroid(),
    photo: CapturePhotoAppareil(),
    video: CaptureVideoAppareil(),
    son: EnregistreurSonAndroid(),
    dossierMedias: p.join(dossier.path, 'medias'),
    nouvelId: uuid.v4,
    versionApplication: versionApplication,
    traces: traces,
    cacheTuiles: BuiltInMapCachingProvider.getOrCreateInstance(
      cacheDirectory: p.join(dossier.path, 'tuiles'),
      maxCacheSize: plafondCacheTuiles,
    ),
    dossierExports: externe == null ? null : p.join(externe.path, 'exports'),
  );
  services.langue.value = langue;
  // Une prise interrompue quand Android a tué l'application (photo d'une
  // question ; photo, vidéo ou son d'un objet libre) rejoint sa collecte si
  // elle est encore un brouillon, sinon son fichier est effacé.
  await ControleurCollecte.recupererPrisesPerdues(
      depot: depot, photo: services.photo, dossierMedias: services.dossierMedias, nouvelId: services.nouvelId);
  // Une trace en cours quand Android a arrêté l'application reprend tout de
  // suite : journal du service rattrapé, service relancé s'il le faut (F4.9).
  await traces.reprendreTracesActives(depot, services.nouvelId);
  final ouverte = await session.ouverte();
  file.demarrer();
  runApp(ApplicationTerrain(services: services, sessionOuverte: ouverte));
}
