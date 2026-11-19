/// La prise d'une photo pour une question `image`.
///
/// Le plus grand côté est borné par `max-pixels` (2048 dans le formulaire de
/// référence, cadrage F0 § 6), en JPEG. La photo est prise par l'appareil
/// photo, jamais choisie dans la galerie : une photo de la galerie n'aurait ni
/// l'heure ni le lieu de la collecte.
library;

import 'package:image_picker/image_picker.dart';

abstract interface class CapturePhoto {
  /// Les octets JPEG de la photo, ou `null` si l'agent a renoncé.
  Future<List<int>?> prendre({required int pixelsMax});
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
}

class CapturePhotoSimulee implements CapturePhoto {
  CapturePhotoSimulee(this.octets);
  List<int>? octets;
  int? dernierPixelsMax;

  @override
  Future<List<int>?> prendre({required int pixelsMax}) async {
    dernierPixelsMax = pixelsMax;
    return octets;
  }
}
