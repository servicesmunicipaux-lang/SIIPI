/// La prise d'une photo pour une question `image`.
///
/// Le plus grand côté est borné par `max-pixels` (2048 dans le formulaire de
/// référence, cadrage F0 § 6), en JPEG. La photo est prise par l'appareil
/// photo, jamais choisie dans la galerie : une photo de la galerie n'aurait ni
/// l'heure ni le lieu de la collecte.
library;

import 'dart:io';

import 'package:image_picker/image_picker.dart';

/// Ce que l'appareil photo avait pris quand Android a tué l'application :
/// les octets d'une photo, ou le fichier d'une vidéo (objet libre, F5).
class PrisePerdue {
  const PrisePerdue.photo(List<int> this.octets)
      : chemin = null,
        video = false;
  const PrisePerdue.video(String this.chemin)
      : octets = null,
        video = true;

  final List<int>? octets;
  final String? chemin;
  final bool video;
}

abstract interface class CapturePhoto {
  /// Les octets JPEG de la photo, ou `null` si l'agent a renoncé.
  Future<List<int>?> prendre({required int pixelsMax});

  /// La photo ou la vidéo prise pendant qu'Android tuait l'application, s'il
  /// y en a une (à demander une fois, au démarrage) ; sinon `null`.
  /// `image_picker` n'en garde qu'une, photo ou vidéo : elle est lue une seule
  /// fois et rendue avec sa nature.
  Future<PrisePerdue?> recupererPerdue();
}

class CapturePhotoAppareil implements CapturePhoto {
  CapturePhotoAppareil([ImagePicker? selecteur]) : _selecteur = selecteur ?? ImagePicker();
  final ImagePicker _selecteur;

  @override
  Future<List<int>?> prendre({required int pixelsMax}) async {
    final f = await _selecteur.pickImage(
      source: ImageSource.camera,
      maxWidth: pixelsMax.toDouble(),
      maxHeight: pixelsMax.toDouble(),
      imageQuality: 85,
      requestFullMetadata: false,
    );
    return f?.readAsBytes();
  }

  @override
  Future<PrisePerdue?> recupererPerdue() async {
    final r = await _selecteur.retrieveLostData();
    if (r.isEmpty) return null;
    final f = r.file ?? ((r.files?.isNotEmpty ?? false) ? r.files!.first : null);
    if (f == null) return null;
    if (r.type == RetrieveType.video) return PrisePerdue.video(f.path);
    return PrisePerdue.photo(await f.readAsBytes());
  }
}

class CapturePhotoSimulee implements CapturePhoto {
  CapturePhotoSimulee(this.octets, {this.perdue, this.videoPerdue});
  List<int>? octets;
  int? dernierPixelsMax;

  /// La photo qu'Android aurait gardée pendant que l'application était tuée.
  List<int>? perdue;

  /// Les octets de la vidéo qu'Android aurait gardée ; écrits dans un fichier
  /// temporaire, comme le cache de l'appareil photo.
  List<int>? videoPerdue;

  @override
  Future<PrisePerdue?> recupererPerdue() async {
    final p = perdue;
    final v = videoPerdue;
    perdue = null;
    videoPerdue = null;
    if (p != null) return PrisePerdue.photo(p);
    if (v != null) {
      final d = await Directory.systemTemp.createTemp('video_perdue_');
      final f = File('${d.path}/video_perdue.mp4');
      await f.writeAsBytes(v, flush: true);
      return PrisePerdue.video(f.path);
    }
    return null;
  }

  @override
  Future<List<int>?> prendre({required int pixelsMax}) async {
    dernierPixelsMax = pixelsMax;
    return octets;
  }
}
