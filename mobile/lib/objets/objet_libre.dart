/// Les objets libres (F5) : une note écrite, un son, une photo ou une vidéo,
/// pris à tout moment pendant une collecte, sans passer par une question.
///
/// Un objet libre appartient à la **collecte** et, s'il y a une trace, au
/// **tronçon** en cours au moment de la prise ; il porte sa position et son
/// instant. Il n'est lié à aucune question : SIIPI le rattache après coup à un
/// élément du circuit (F6.6). Il ne porte aucun compte, aucun nom, aucun
/// identifiant de téléphone (DECISIONS_2026-11-12.md § 3, point ouvert 1 non
/// tranché : variante B du cadrage F0 § 1.4).
library;

/// Ce qu'est un objet libre. Le nom est celui qui part vers SIIPI.
enum NatureObjet {
  note,
  son,
  photo,
  video;

  bool get aUnFichier => this != note;

  static NatureObjet? lire(Object? v) => switch (v) {
        'note' => note,
        'son' => son,
        'photo' => photo,
        'video' => video,
        _ => null,
      };
}

/// Les plafonds des objets libres (cadrage F0 § 6). Ce sont des **valeurs de
/// départ**, à mesurer sur les téléphones relevés : elles ne reprennent aucune
/// règle existante, sauf les 8 Mo du plafond général des fichiers de SIIPI et
/// les 50 Mo de `rapport_etude`.
class PlafondsObjets {
  const PlafondsObjets({
    this.noteCaracteres = 2000,
    this.photoPixels = 2048,
    this.photoOctets = 8 * 1024 * 1024,
    this.sonDuree = const Duration(seconds: 120),
    this.sonOctets = 8 * 1024 * 1024,
    this.videoDuree = const Duration(seconds: 30),
    this.videoOctets = 50 * 1024 * 1024,
  });

  final int noteCaracteres;

  /// Le plus grand côté d'une photo, en pixels (le `max-pixels` du formulaire
  /// de la FNCT pour ses questions `image`).
  final int photoPixels;
  final int photoOctets;
  final Duration sonDuree;
  final int sonOctets;

  /// 30 s et 720p. La définition n'est pas imposable par l'appareil photo
  /// d'Android lancé par intention (`mobile/ECARTS_CONTRAT.md` § 9) : seules
  /// la durée et la taille sont tenues.
  final Duration videoDuree;
  final int videoOctets;

  int? octetsMax(NatureObjet n) => switch (n) {
        NatureObjet.note => null,
        NatureObjet.son => sonOctets,
        NatureObjet.photo => photoOctets,
        NatureObjet.video => videoOctets,
      };

  Duration? dureeMax(NatureObjet n) => switch (n) {
        NatureObjet.son => sonDuree,
        NatureObjet.video => videoDuree,
        _ => null,
      };
}

/// Pourquoi un objet libre n'est pas gardé. Un code : l'écran le dit dans la
/// langue de l'agent (ARB).
enum MotifObjetRefuse {
  /// La collecte n'est plus un brouillon : elle est figée pour l'envoi.
  collecteFigee,

  /// Une note vide.
  noteVide,

  /// Une note au-delà de [PlafondsObjets.noteCaracteres].
  noteTropLongue,

  /// Un fichier au-delà du plafond de sa nature.
  tropLourd,

  /// Un son ou une vidéo au-delà de sa durée.
  tropLong,

  /// Les médias de la collecte dépasseraient leur plafond.
  collecteTropLourde,

  /// L'appareil n'a rien rendu de lisible (fichier absent ou vide).
  fichierIllisible,

  /// Le micro est refusé.
  microRefuse,

  /// L'appareil (micro, appareil photo, stockage) a échoué ou est occupé :
  /// l'objet n'a pas pu être pris. Dit à l'agent, jamais avalé.
  appareilIndisponible,
}

class ObjetRefuse implements Exception {
  const ObjetRefuse(this.motif, [this.detail, this.limite]);
  final MotifObjetRefuse motif;

  /// Le plafond dépassé, dans l'unité que l'agent lit (caractères, Mo,
  /// secondes) ; nul pour un refus sans plafond.
  final int? limite;

  /// Pour le journal seulement ; jamais montré.
  final String? detail;
  @override
  String toString() => detail == null ? 'ObjetRefuse(${motif.name})' : 'ObjetRefuse(${motif.name} : $detail)';
}

/// La position d'un objet libre : celle de la carte au moment où l'agent a
/// ouvert la prise. Absente quand la carte n'avait pas de position de moins de
/// 30 s : l'objet est gardé sans position, jamais placé où l'agent n'est plus
/// ni à une position inventée (règle d'or 1.1).
class PositionObjet {
  const PositionObjet({required this.latitude, required this.longitude, this.altitude, this.precisionM});
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? precisionM;
}

/// Où se situe un objet dans la trace : le tronçon ouvert et le nombre de
/// points de trace déjà gardés, comme un point posé (F4.8).
class SituationTrace {
  const SituationTrace({required this.tronconId, required this.rangTrace});
  final String? tronconId;
  final int rangTrace;
}

class ObjetLibre {
  const ObjetLibre({
    required this.id,
    required this.collecteId,
    required this.nature,
    required this.horodatage,
    this.position,
    this.tronconId,
    this.rangTrace,
    this.tronconPrise,
    this.texte,
    this.typeMime,
    this.chemin,
    this.taille,
    this.sha256,
    this.dureeS,
    this.octetsEnvoyes = 0,
    this.etat = 'en_attente',
  });

  final String id;
  final String collecteId;
  final NatureObjet nature;

  /// L'instant de la prise, avec son décalage (variante C du cadrage F0 § 5.4).
  final String horodatage;
  final PositionObjet? position;

  /// Nuls hors trace : l'objet appartient alors à la seule collecte.
  final String? tronconId;
  final int? rangTrace;

  /// Le tronçon ouvert au moment de la prise, qui ne change jamais : à rang
  /// égal à une coupure corrigée, il départage les deux tronçons (un objet
  /// pris juste avant « Couper ici » et un objet pris juste après ont le même
  /// rang). Reste sur le téléphone, ne part pas vers SIIPI.
  final String? tronconPrise;

  /// Le texte d'une note ; nul pour un fichier.
  final String? texte;

  /// Le fichier d'un son, d'une photo ou d'une vidéo ; nuls pour une note.
  final String? typeMime;
  final String? chemin;
  final int? taille;

  /// L'empreinte du téléphone : elle contrôle le transport (cadrage F0 § 6,
  /// « Empreintes ») ; SIIPI garde aussi la sienne.
  final String? sha256;

  /// La durée mesurée d'un son ou d'une vidéo ; nulle quand elle n'est pas lue
  /// (vidéo au fichier illisible, prise retrouvée après qu'Android a tué
  /// l'application), jamais 0.
  final double? dureeS;
  final int octetsEnvoyes;
  final String etat;

  ObjetLibre dans(String? troncon) => ObjetLibre(
        id: id,
        collecteId: collecteId,
        nature: nature,
        horodatage: horodatage,
        position: position,
        tronconId: troncon,
        rangTrace: rangTrace,
        tronconPrise: tronconPrise,
        texte: texte,
        typeMime: typeMime,
        chemin: chemin,
        taille: taille,
        sha256: sha256,
        dureeS: dureeS,
        octetsEnvoyes: octetsEnvoyes,
        etat: etat,
      );

  /// L'objet tel qu'il part dans la collecte (`ECARTS_CONTRAT.md` § 9). Une
  /// valeur absente n'a pas de clé.
  Map<String, dynamic> versEnvoi() => {
        'id': id,
        'nature': nature.name,
        'horodatage': horodatage,
        if (position != null) 'latitude': position!.latitude,
        if (position != null) 'longitude': position!.longitude,
        if (position?.altitude != null) 'altitude': position!.altitude,
        if (position?.precisionM != null) 'precision_m': position!.precisionM,
        if (tronconId != null) 'troncon_id': tronconId,
        if (rangTrace != null) 'rang_trace': rangTrace,
        if (texte != null) 'texte': texte,
        if (typeMime != null) 'type_mime': typeMime,
        if (taille != null) 'taille': taille,
        if (sha256 != null) 'sha256': sha256,
        if (dureeS != null) 'duree_s': dureeS,
      };
}

/// L'extension du fichier d'un objet libre, d'après son type ; `null` pour
/// un type qui n'est pas attendu (le fichier est alors refusé, jamais gardé
/// sans extension ni sous un type deviné).
String? extensionObjet(String typeMime) => switch (typeMime) {
      'image/jpeg' => '.jpg',
      'audio/mp4' => '.m4a',
      'video/mp4' => '.mp4',
      'video/3gpp' => '.3gp',
      'video/webm' => '.webm',
      _ => null,
    };

/// Les types qu'accepte chaque nature : une vidéo déclarée `audio/mp4`, ou
/// une photo autre que JPEG, est refusée.
bool typeAccepte(NatureObjet n, String typeMime) => switch (n) {
      NatureObjet.note => false,
      NatureObjet.photo => typeMime == 'image/jpeg',
      NatureObjet.son => typeMime == 'audio/mp4',
      NatureObjet.video => const {'video/mp4', 'video/3gpp', 'video/webm'}.contains(typeMime),
    };

/// Le type d'une vidéo rendue par l'appareil photo, d'après l'extension de
/// son fichier ; `null` si elle n'est pas reconnue (jamais `video/mp4` par
/// défaut : un `.mkv` déclaré MP4 tromperait SIIPI).
String? typeMimeVideo(String chemin) {
  final c = chemin.toLowerCase();
  if (c.endsWith('.mp4')) return 'video/mp4';
  if (c.endsWith('.3gp')) return 'video/3gpp';
  if (c.endsWith('.webm')) return 'video/webm';
  return null;
}

/// Une prise ouverte : ce qui est fixé au moment où l'agent appuie
/// (identifiant, instant, position, place dans la trace), et le chemin où
/// l'appareil écrit le fichier.
class PriseObjet {
  const PriseObjet({
    required this.id,
    required this.nature,
    required this.horodatage,
    this.position,
    this.situation,
    this.chemin,
  });

  final String id;
  final NatureObjet nature;
  final String horodatage;
  final PositionObjet? position;
  final SituationTrace? situation;
  final String? chemin;

  /// La prise telle qu'elle est notée avant d'ouvrir l'appareil photo ou le
  /// micro : Android peut tuer l'application pendant la prise, et la marque
  /// permet au démarrage de rattacher le fichier retrouvé à sa collecte.
  Map<String, dynamic> versMarque(String collecteId) => {
        'collecte': collecteId,
        'id': id,
        'nature': nature.name,
        'horodatage': horodatage,
        if (position != null) 'latitude': position!.latitude,
        if (position != null) 'longitude': position!.longitude,
        if (position?.altitude != null) 'altitude': position!.altitude,
        if (position?.precisionM != null) 'precision_m': position!.precisionM,
        if (situation != null) 'troncon_id': situation!.tronconId,
        if (situation != null) 'rang_trace': situation!.rangTrace,
        if (chemin != null) 'chemin': chemin,
      };

  /// Relit une marque ; `null` si elle est illisible.
  static PriseObjet? depuisMarque(Map<String, dynamic> j) {
    final nature = NatureObjet.lire(j['nature']);
    final id = j['id'];
    final horodatage = j['horodatage'];
    if (nature == null || id is! String || horodatage is! String) return null;
    final lat = (j['latitude'] as num?)?.toDouble();
    final lng = (j['longitude'] as num?)?.toDouble();
    final rang = (j['rang_trace'] as num?)?.toInt();
    return PriseObjet(
      id: id,
      nature: nature,
      horodatage: horodatage,
      position: lat == null || lng == null
          ? null
          : PositionObjet(
              latitude: lat,
              longitude: lng,
              altitude: (j['altitude'] as num?)?.toDouble(),
              precisionM: (j['precision_m'] as num?)?.toDouble(),
            ),
      situation: rang == null ? null : SituationTrace(tronconId: j['troncon_id'] as String?, rangTrace: rang),
      chemin: j['chemin'] as String?,
    );
  }
}
