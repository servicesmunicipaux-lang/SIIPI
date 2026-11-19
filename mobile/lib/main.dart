import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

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

/// L'adresse de l'API proposée à la première connexion, fixée à la
/// construction (`--dart-define=SIIPI_API=https://…/api`) ; l'agent peut la
/// changer sur l'écran de connexion.
const String adresseApiParDefaut = String.fromEnvironment('SIIPI_API');
const String versionApplication = '0.3.0 (F3)';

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
  final services = Services(
    depot: depot,
    client: client,
    session: session,
    synchro: SynchroDescendante(depot: depot, client: client, session: session),
    file: file,
    reseau: reseau,
    position: PositionAndroid(),
    photo: CapturePhotoAppareil(),
    dossierMedias: p.join(dossier.path, 'medias'),
    nouvelId: uuid.v4,
    versionApplication: versionApplication,
  );
  services.langue.value = await depot.parametre('langue');
  // Une photo prise pendant qu'Android tuait l'application rejoint sa
  // question (image_picker, retrieveLostData).
  await ControleurCollecte.recupererPhotoPerdue(
      depot: depot, photo: services.photo, dossierMedias: services.dossierMedias, nouvelId: services.nouvelId);
  final ouverte = await session.ouverte();
  file.demarrer();
  runApp(ApplicationTerrain(services: services, sessionOuverte: ouverte));
}
