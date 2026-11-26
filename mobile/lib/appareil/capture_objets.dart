/// La prise du son et de la vidéo des objets libres (F5).
///
/// **Le son** est enregistré par le `MediaRecorder` d'Android, par le canal de
/// `MainActivity.kt`, sans paquet tiers : aucune dépendance nouvelle au
/// registre des licences. Le `MediaRecorder` tient lui-même les plafonds
/// (`setMaxDuration`, `setMaxFileSize`) : un son ne dépasse jamais 120 s ni
/// 8 Mo, même si l'application ne l'arrête pas à temps. AAC dans un conteneur
/// MPEG-4 (`audio/mp4`, `.m4a`) ; aucune métadonnée de lieu n'y est écrite
/// (`setLocation` n'est jamais appelé).
///
/// **La vidéo** est prise par l'appareil photo du téléphone, lancé par
/// `image_picker` (déjà au registre, Apache-2.0 et BSD-3-Clause), avec sa
/// durée maximale, puis sa durée est lue dans le fichier (des fabricants ignorent
/// la durée demandée). La définition (720p) n'est pas imposable par cette voie :
/// écart écrit dans `mobile/ECARTS_CONTRAT.md` § 9.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../objets/objet_libre.dart';

/// Un fichier rendu par l'appareil : son chemin, et sa durée quand elle est
/// mesurée (nulle sinon, jamais 0).
class FichierCapture {
  const FichierCapture({required this.chemin, required this.typeMime, this.duree});
  final String chemin;
  final String typeMime;
  final Duration? duree;
}

abstract interface class CaptureVideo {
  /// La vidéo prise, ou `null` si l'agent a renoncé.
  Future<FichierCapture?> prendre({required Duration dureeMax});
}

class CaptureVideoAppareil implements CaptureVideo {
  CaptureVideoAppareil([ImagePicker? selecteur]) : _selecteur = selecteur ?? ImagePicker();
  final ImagePicker _selecteur;

  @override
  Future<FichierCapture?> prendre({required Duration dureeMax}) async {
    final f = await _selecteur.pickVideo(source: ImageSource.camera, maxDuration: dureeMax);
    if (f == null) return null;
    // Le type d'après l'extension, jamais deviné : un fichier d'un type non
    // reconnu part avec un type vide, et la garde le refuse.
    return FichierCapture(chemin: f.path, typeMime: typeMimeVideo(f.path) ?? '', duree: await dureeVideo(f.path));
  }
}

/// La durée d'une vidéo, lue dans le fichier par `MediaMetadataRetriever`
/// (canal de `MainActivity.kt`) : des fabricants ignorent la durée maximale
/// passée à l'appareil photo, et seule la mesure permet de refuser une vidéo
/// trop longue. Nulle si elle est illisible (jamais 0) : la vidéo n'est alors
/// tenue que par sa taille (`mobile/ECARTS_CONTRAT.md` § 9).
Future<Duration?> dureeVideo(String chemin) async {
  try {
    final ms = await _methodes.invokeMethod<num>('dureeVideo', {'chemin': chemin});
    return ms == null || ms <= 0 ? null : Duration(milliseconds: ms.toInt());
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

class CaptureVideoSimulee implements CaptureVideo {
  CaptureVideoSimulee({this.octets, this.duree, this.dossier, this.extension = '.mp4'});

  /// L'extension du fichier que l'appareil rendrait (`.mp4`, `.3gp`, `.mkv`…).
  String extension;

  /// Les octets de la vidéo que l'appareil rendrait ; `null` : l'agent renonce.
  List<int>? octets;
  Duration? duree;
  Directory? dossier;
  Duration? derniereDureeMax;
  int prises = 0;

  @override
  Future<FichierCapture?> prendre({required Duration dureeMax}) async {
    derniereDureeMax = dureeMax;
    final o = octets;
    if (o == null) return null;
    final d = dossier ?? await Directory.systemTemp.createTemp('video_simulee_');
    final f = File('${d.path}/video_${prises++}$extension');
    await f.writeAsBytes(o, flush: true);
    // Le type par la même règle que l'appareil : d'après l'extension.
    return FichierCapture(chemin: f.path, typeMime: typeMimeVideo(f.path) ?? '', duree: duree);
  }
}

/// Pourquoi un enregistrement s'est arrêté.
enum FinSon { agent, dureeMax, tailleMax }

class SonEnregistre {
  const SonEnregistre({required this.chemin, required this.duree, required this.fin});
  final String chemin;
  final Duration duree;
  final FinSon fin;
}

abstract interface class EnregistreurSon {
  /// Demande le micro ; rend `true` s'il est accordé.
  Future<bool> autorisation();

  /// Commence à écrire dans [chemin] ; l'appareil s'arrête seul à
  /// [dureeMax] ou à [octetsMax].
  Future<void> demarrer({required String chemin, required Duration dureeMax, required int octetsMax});

  /// Arrête et rend le son ; `null` si rien n'a été enregistré.
  Future<SonEnregistre?> arreter();

  /// Abandonne l'enregistrement en cours ; le fichier est effacé.
  Future<void> abandonner();
}

const MethodChannel _methodes = MethodChannel('tn.org.fnct.siipi_terrain/appareil');

class EnregistreurSonAndroid implements EnregistreurSon {
  String? _chemin;

  @override
  Future<bool> autorisation() async {
    try {
      return await _methodes.invokeMethod<String>('autorisationMicro') == 'accordee';
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> demarrer({required String chemin, required Duration dureeMax, required int octetsMax}) async {
    _chemin = chemin;
    await _methodes.invokeMethod<void>('demarrerSon', {
      'chemin': chemin,
      'duree_max_ms': dureeMax.inMilliseconds,
      'octets_max': octetsMax,
    });
  }

  @override
  Future<SonEnregistre?> arreter() async {
    final m = await _methodes.invokeMethod<Map<Object?, Object?>>('arreterSon');
    final chemin = _chemin;
    _chemin = null;
    if (m == null || chemin == null) return null;
    final ms = m['duree_ms'];
    return SonEnregistre(
      chemin: chemin,
      duree: Duration(milliseconds: ms is num ? ms.toInt() : 0),
      fin: switch (m['fin']) {
        'duree_max' => FinSon.dureeMax,
        'taille_max' => FinSon.tailleMax,
        _ => FinSon.agent,
      },
    );
  }

  @override
  Future<void> abandonner() async {
    try {
      await _methodes.invokeMethod<void>('abandonnerSon');
    } on PlatformException {
      // Rien n'était en cours.
    }
    final c = _chemin;
    _chemin = null;
    if (c != null && await File(c).exists()) await File(c).delete();
  }
}

class EnregistreurSonSimule implements EnregistreurSon {
  EnregistreurSonSimule({this.octets, this.duree = const Duration(seconds: 5), this.micro = true, this.erreur});

  /// Ce que le micro aurait enregistré ; `null` : rien.
  List<int>? octets;
  Duration duree;
  bool micro;

  /// L'erreur que l'appareil lèverait au démarrage (micro occupé…).
  Object? erreur;
  String? _chemin;
  Duration? derniereDureeMax;
  int? derniersOctetsMax;
  int abandons = 0;
  bool get enCours => _chemin != null;

  @override
  Future<bool> autorisation() async => micro;

  @override
  Future<void> demarrer({required String chemin, required Duration dureeMax, required int octetsMax}) async {
    final e = erreur;
    if (e != null) throw e;
    _chemin = chemin;
    derniereDureeMax = dureeMax;
    derniersOctetsMax = octetsMax;
  }

  @override
  Future<SonEnregistre?> arreter() async {
    final c = _chemin;
    _chemin = null;
    final o = octets;
    if (c == null || o == null) return null;
    await File(c).writeAsBytes(o, flush: true);
    return SonEnregistre(chemin: c, duree: duree, fin: FinSon.agent);
  }

  @override
  Future<void> abandonner() async {
    abandons++;
    _chemin = null;
  }
}
