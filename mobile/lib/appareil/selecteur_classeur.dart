/// Le choix d'un classeur (XLSForm .xlsx ou .xls) dans les fichiers du
/// téléphone, pour l'importer dans SIIPI (décision du 30/11/2026, partie 2).
///
/// Par le sélecteur de documents du SYSTÈME (`ACTION_OPEN_DOCUMENT`, canal de
/// `MainActivity.kt`) : Android ne donne à l'application que le fichier choisi,
/// sans autorisation de lire le stockage. Aucun paquet n'est ajouté :
/// `file_picker` tire `dbus` (MPL-2.0) par `file_picker_linux`, écarté pour
/// la même raison que `connectivity_plus` (`REGISTRE_LICENCES.md` § 7.2).
library;

import 'package:flutter/services.dart';

/// Un fichier choisi : son nom tel que le système le montre, et ses octets.
class ClasseurChoisi {
  const ClasseurChoisi({required this.nom, required this.octets});
  final String nom;
  final List<int> octets;
}

/// Le fichier n'a pas pu être lu (fournisseur de documents en panne, fichier
/// distant indisponible hors réseau) ou dépasse ce que le canal accepte.
class ErreurLectureClasseur implements Exception {
  ErreurLectureClasseur(this.code);

  /// `trop_gros` (au-delà de 8 Mo), `illisible`, `occupe` (un choix est déjà ouvert).
  final String code;
  @override
  String toString() => 'Classeur illisible ($code)';
}

abstract interface class SelecteurClasseur {
  /// Le classeur choisi, ou `null` si l'agent a renoncé.
  Future<ClasseurChoisi?> choisir();
}

/// Le plafond du fichier, le même que celui de SIIPI (8 Mo).
const octetsMaxClasseur = 8 * 1024 * 1024;

class SelecteurClasseurAndroid implements SelecteurClasseur {
  const SelecteurClasseurAndroid();
  static const _canal = MethodChannel('tn.org.fnct.siipi_terrain/appareil');

  @override
  Future<ClasseurChoisi?> choisir() async {
    try {
      final r = await _canal.invokeMapMethod<String, Object?>('choisirClasseur', {'octets_max': octetsMaxClasseur});
      if (r == null) return null;
      final octets = r['octets'];
      final nom = r['nom'];
      if (octets is! Uint8List || nom is! String) throw ErreurLectureClasseur('illisible');
      return ClasseurChoisi(nom: nom, octets: octets);
    } on PlatformException catch (e) {
      throw ErreurLectureClasseur(e.code);
    }
  }
}

/// Pour les tests : rend le classeur posé, puis plus rien.
class SelecteurClasseurSimule implements SelecteurClasseur {
  SelecteurClasseurSimule([this.prochain]);
  ClasseurChoisi? prochain;
  ErreurLectureClasseur? erreur;
  int appels = 0;

  @override
  Future<ClasseurChoisi?> choisir() async {
    appels++;
    if (erreur != null) throw erreur!;
    final c = prochain;
    prochain = null;
    return c;
  }
}
