/// Les pièces de l'application, branchées une fois : réelles sur le
/// téléphone (`main.dart`), simulées dans les tests.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart' show MapCachingProvider;
import 'package:path/path.dart' as p;

import '../appareil/capture_objets.dart';
import '../appareil/photo.dart';
import '../appareil/position.dart';
import '../appareil/reseau.dart';
import '../appareil/selecteur_classeur.dart';
import '../commun/horodatage.dart';
import '../donnees/depot.dart';
import '../reseau/client_terrain.dart';
import '../synchro/file_envoi.dart';
import '../synchro/session.dart';
import '../synchro/synchro_descendante.dart';
import '../trace/registre_traces.dart';

class Services {
  Services({
    required this.depot,
    required this.client,
    required this.session,
    required this.synchro,
    required this.file,
    required this.reseau,
    required this.position,
    required this.photo,
    required this.video,
    required this.son,
    required this.dossierMedias,
    required this.nouvelId,
    required this.versionApplication,
    required this.traces,
    this.cacheTuiles,
    this.selecteurClasseur = const SelecteurClasseurAndroid(),
    String? dossierExports,
    Horloge? horloge,
  })  : horloge = horloge ?? const HorlogeSysteme(),
        dossierExports = dossierExports ?? p.join(p.dirname(dossierMedias), 'exports') {
    // La purge efface l'export GPX d'une collecte avec elle.
    depot.dossierExports = this.dossierExports;
  }

  final Depot depot;
  final ClientTerrain client;
  final Session session;
  final SynchroDescendante synchro;
  final FileEnvoi file;
  final SurveillanceReseau reseau;
  final SourcePosition position;
  final CapturePhoto photo;

  /// La vidéo et le son des objets libres (F5).
  final CaptureVideo video;
  final EnregistreurSon son;
  final String dossierMedias;
  final String Function() nouvelId;
  final String versionApplication;
  final Horloge horloge;

  /// Un enregistreur de trace par collecte, pour toute la vie de
  /// l'application (F4).
  final RegistreTraces traces;

  /// Le choix d'un XLSForm à importer (décision du 30/11/2026, partie 2).
  final SelecteurClasseur selecteurClasseur;

  /// Le cache borné des tuiles déjà vues ; nul dans les tests.
  final MapCachingProvider? cacheTuiles;

  /// Où s'écrit l'export GPX d'une trace.
  final String dossierExports;

  /// La langue choisie par l'agent (`fr`, `ar`), ou `null` : celle du
  /// téléphone.
  final ValueNotifier<String?> langue = ValueNotifier(null);

  /// Afficher la carte de fond ? Faux dans les tests de mise en page, qui ne
  /// chargent aucune tuile.
  bool fondDeCarte = true;
}
