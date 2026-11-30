/// Le seul endroit où l'application parle à SIIPI.
///
/// Les routes suivies sont celles que décrit `mobile/ECARTS_CONTRAT.md` :
/// `docs/specs_metier/jalon_f/API_TERRAIN.md` n'existait pas au dépôt quand F3
/// a été écrit. Si le contrat de F2 en diffère, seul ce fichier change.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../moteur/definition.dart';

/// Pas de réseau, serveur injoignable, coupure : on réessaiera plus tard.
class ErreurReseau implements Exception {
  ErreurReseau(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Jeton absent, expiré ou révoqué : l'agent doit se reconnecter.
class ErreurAuthentification implements Exception {
  ErreurAuthentification(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Le serveur refuse la demande telle qu'elle est : la rejouer ne changera
/// rien. Le message est celui de SIIPI (`ApiError`, actionnable).
class ErreurRefus implements Exception {
  ErreurRefus(this.statut, this.message);
  final int statut;
  final String message;
  @override
  String toString() => '$statut : $message';
}

/// Un constat du contrôle d'un formulaire (F1) : la feuille (`classeur`,
/// `survey`, `choices`, `settings`), la ligne du tableur, la colonne, et le
/// message de SIIPI, qui dit quoi corriger.
class ConstatFormulaire {
  const ConstatFormulaire({required this.feuille, this.ligne, this.colonne, required this.message});
  final String feuille;
  final int? ligne;
  final String? colonne;
  final String message;

  static ConstatFormulaire lire(Object? brut) {
    final m = (brut as Map?) ?? const {};
    return ConstatFormulaire(
      feuille: (m['feuille'] ?? 'classeur').toString(),
      ligne: (m['ligne'] as num?)?.toInt(),
      colonne: m['colonne']?.toString(),
      message: (m['message'] ?? '').toString(),
    );
  }
}

/// Un formulaire refusé par le contrôle de SIIPI (422) : chaque erreur avec sa
/// feuille et sa ligne (décision du 30/11/2026, partie 2). C'est un refus :
/// le renvoyer tel quel ne changera rien.
class ErreurFormulaireRefuse extends ErreurRefus {
  ErreurFormulaireRefuse(String message, this.erreurs, this.avis) : super(422, message);
  final List<ConstatFormulaire> erreurs;
  final List<ConstatFormulaire> avis;
}

/// Un formulaire importé depuis le téléphone, inscrit et en service dans la
/// commune de l'agent ; ou le même fichier, déjà en service.
class FormulaireImporte {
  const FormulaireImporte({
    required this.dejaEnService,
    required this.versionId,
    required this.code,
    required this.numero,
    required this.titre,
    required this.format,
    this.avis = const [],
  });
  final bool dejaEnService;
  final String versionId;
  final String code;
  final int numero;
  final Libelle titre;

  /// `xlsx` ou `xls` : le format que SIIPI a reconnu dans les octets.
  final String format;
  final List<ConstatFormulaire> avis;
}

class Connexion {
  const Connexion({required this.jeton, required this.communeId, required this.role});
  final String jeton;
  final String? communeId;
  final String role;
}

class ContexteTerrain {
  const ContexteTerrain({required this.commune});

  /// Les valeurs de la commune de l'agent (`id`, `code_municipalite`…), pour
  /// les colonnes `commune:…` des fichiers externes. Aucun nom de personne.
  final Map<String, String> commune;
}

class FormulaireDisponible {
  const FormulaireDisponible({
    required this.versionId,
    required this.formulaireId,
    required this.code,
    required this.numero,
    required this.titre,
  });

  final String versionId;
  final String formulaireId;
  final String code;
  final int numero;
  final Libelle titre;
}

class ListeDisponible {
  const ListeDisponible({required this.nom, required this.version});
  final String nom;
  final String version;
}

class ListeTelechargee {
  const ListeTelechargee({required this.nom, required this.version, required this.lignes});
  final String nom;
  final String version;
  final List<Map<String, String>> lignes;
}

class AccuseCollecte {
  const AccuseCollecte({required this.dejaRecue, this.contenuDifferent = false, this.message});

  /// Le serveur avait déjà cette collecte (envoi rejoué) : rien n'a été créé.
  final bool dejaRecue;

  /// … mais sous un autre contenu : les modifications faites depuis le
  /// premier envoi ne sont pas parties (`API_TERRAIN.md` § 2.4).
  final bool contenuDifferent;
  final String? message;
}

class EtatDistant {
  const EtatDistant({required this.recue, required this.mediasManquants, this.mediasRefuses = const {}});

  /// SIIPI a la collecte et tous ses médias, empreintes vérifiées.
  final bool recue;
  final List<String> mediasManquants;

  /// Les médias que SIIPI a refusés (leurs octets ne sont pas ce qu'ils
  /// disent) et leur motif : ils figurent aussi dans `mediasManquants`, mais
  /// les renvoyer ne changerait rien (`API_TERRAIN.md` § 4).
  final Map<String, String> mediasRefuses;
}

abstract interface class ClientTerrain {
  Future<Connexion> connecter(String identifiant, String motDePasse);
  Future<ContexteTerrain> contexte(String jeton);
  Future<List<FormulaireDisponible>> formulaires(String jeton);
  Future<Map<String, dynamic>> definition(String jeton, String versionId);
  Future<List<ListeDisponible>> listes(String jeton);
  Future<ListeTelechargee> liste(String jeton, String nom);
  Future<AccuseCollecte> envoyerCollecte(String jeton, Map<String, dynamic> collecte);

  /// Déclare un média (idempotent) ; rend le nombre d'octets que le serveur
  /// a déjà : c'est là que reprend l'envoi.
  Future<int> declarerMedia(String jeton, Map<String, dynamic> declaration);

  /// Envoie les octets `[debut, debut + octets.length)` ; rend le nombre
  /// d'octets que le serveur a désormais.
  Future<int> envoyerMorceau(String jeton, String mediaId, int debut, List<int> octets, int total);

  Future<EtatDistant> etatCollecte(String jeton, String collecteId);

  /// Importe un XLSForm (.xlsx ou .xls) choisi sur le téléphone : SIIPI le
  /// contrôle comme au portail et, s'il passe, le met en service dans la
  /// commune de l'agent. Refusé : [ErreurFormulaireRefuse], avec chaque erreur.
  Future<FormulaireImporte> importerFormulaire(String jeton, String nomFichier, List<int> octets);
}

class ClientTerrainHttp implements ClientTerrain {
  ClientTerrainHttp(this.adresse, {http.Client? client, this.delai = const Duration(seconds: 30)})
      : _http = client ?? http.Client();

  /// L'adresse de l'API, sans barre finale (`https://siipi.example/api`) ;
  /// l'agent la saisit à la connexion.
  String adresse;
  final Duration delai;
  final http.Client _http;

  Uri _uri(String chemin) => Uri.parse('$adresse$chemin');

  Map<String, String> _entetes(String? jeton, {String type = 'application/json'}) => {
        'Content-Type': type,
        'Accept': 'application/json',
        if (jeton != null) 'Authorization': 'Bearer $jeton',
      };

  /// Une réponse 2xx qui n'a pas la forme attendue (portail captif d'un
  /// Wi-Fi public, proxy, page d'erreur) n'est pas SIIPI : c'est le réseau,
  /// on réessaiera. Jamais une `FormatException` ou une `TypeError` qui
  /// échapperait à la file d'envoi.
  Future<T> _lire<T>(Future<http.Response> Function() requete, T Function(http.Response r) lire) async {
    final r = await _faire(requete);
    try {
      return lire(r);
    } on Object catch (e) {
      throw ErreurReseau('Réponse illisible (${r.statusCode}) : ce n\'est pas SIIPI qui répond ($e).');
    }
  }

  Future<http.Response> _faire(Future<http.Response> Function() requete) async {
    http.Response r;
    try {
      r = await requete().timeout(delai);
    } on TimeoutException {
      throw ErreurReseau('Le serveur ne répond pas.');
    } on SocketException catch (e) {
      throw ErreurReseau('Réseau indisponible (${e.message}).');
    } on http.ClientException catch (e) {
      throw ErreurReseau('Échange interrompu (${e.message}).');
    } on HttpException catch (e) {
      throw ErreurReseau('Échange interrompu (${e.message}).');
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return r;
    final message = _message(r);
    if (r.statusCode == 401) throw ErreurAuthentification(message);
    // 408, 429 et 5xx : le serveur ou le réseau, pas la demande.
    if (r.statusCode == 408 || r.statusCode == 429 || r.statusCode >= 500) {
      throw ErreurReseau('SIIPI indisponible (${r.statusCode}) : $message');
    }
    // Le refus d'un formulaire par le contrôle de F1 porte ses erreurs, ligne par
    // ligne : elles s'affichent à l'agent, pas seulement la première.
    final constats = r.statusCode == 422 ? _constats(r) : null;
    if (constats != null) throw ErreurFormulaireRefuse(message, constats.$1, constats.$2);
    throw ErreurRefus(r.statusCode, message);
  }

  (List<ConstatFormulaire>, List<ConstatFormulaire>)? _constats(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map || j['erreurs'] is! List) return null;
      return (
        [for (final e in j['erreurs'] as List) ConstatFormulaire.lire(e)],
        [for (final e in (j['avis'] as List?) ?? const []) ConstatFormulaire.lire(e)],
      );
    } catch (_) {
      return null;
    }
  }

  String _message(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map && j['error'] != null) return j['error'].toString();
      if (j is Map && j['message'] != null) return j['message'].toString();
    } catch (_) {
      // Corps illisible : le statut seul sera rapporté.
    }
    return 'réponse ${r.statusCode}';
  }

  dynamic _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));

  @override
  Future<Connexion> connecter(String identifiant, String motDePasse) => _lire(
        () => _http.post(_uri('/auth/login'),
            headers: _entetes(null),
            body: jsonEncode({'email': identifiant, 'password': motDePasse})),
        (r) {
          final j = _json(r) as Map<String, dynamic>;
          final u = j['user'] as Map<String, dynamic>;
          // `fullName` est dans la réponse : il n'est ni lu ni gardé (aucun nom
          // de personne sur le téléphone, DECISIONS_2026-11-12.md § 3, point 2).
          return Connexion(
            jeton: j['token'] as String,
            communeId: u['communeId'] as String?,
            role: u['role'] as String,
          );
        },
      );

  @override
  Future<ContexteTerrain> contexte(String jeton) => _lire(
        () => _http.get(_uri('/terrain/contexte'), headers: _entetes(jeton)),
        (r) {
          final j = _json(r) as Map<String, dynamic>;
          final c = (j['commune'] as Map?) ?? const {};
          return ContexteTerrain(commune: {
            for (final e in c.entries)
              if (e.value != null) e.key.toString(): e.value.toString(),
          });
        },
      );

  @override
  Future<List<FormulaireDisponible>> formulaires(String jeton) => _lire(
        () => _http.get(_uri('/terrain/formulaires'), headers: _entetes(jeton)),
        (r) => [
          for (final f in (_json(r) as Map<String, dynamic>)['formulaires'] as List)
            FormulaireDisponible(
              versionId: f['version_id'] as String,
              formulaireId: f['formulaire_id'] as String,
              code: f['code'] as String,
              numero: (f['numero'] as num).toInt(),
              titre: Libelle.lire(f['titre']) ?? Libelle(fr: f['code'] as String),
            ),
        ],
      );

  @override
  Future<Map<String, dynamic>> definition(String jeton, String versionId) => _lire(
        () => _http.get(_uri('/terrain/formulaires/versions/${Uri.encodeComponent(versionId)}'),
            headers: _entetes(jeton)),
        (r) => (_json(r) as Map<String, dynamic>)['definition'] as Map<String, dynamic>,
      );

  @override
  Future<List<ListeDisponible>> listes(String jeton) => _lire(
        () => _http.get(_uri('/terrain/listes'), headers: _entetes(jeton)),
        (r) => [
          for (final l in (_json(r) as Map<String, dynamic>)['listes'] as List)
            ListeDisponible(nom: l['nom'] as String, version: l['version'].toString()),
        ],
      );

  @override
  Future<ListeTelechargee> liste(String jeton, String nom) => _lire(
        () => _http.get(_uri('/terrain/listes/${Uri.encodeComponent(nom)}'), headers: _entetes(jeton)),
        (r) {
          final j = _json(r) as Map<String, dynamic>;
          return ListeTelechargee(
            nom: j['nom'] as String,
            version: j['version'].toString(),
            lignes: [
              for (final l in j['lignes'] as List)
                (l as Map).map((k, v) => MapEntry(k.toString(), v?.toString() ?? '')),
            ],
          );
        },
      );

  @override
  Future<AccuseCollecte> envoyerCollecte(String jeton, Map<String, dynamic> collecte) async {
    final accuse = await _lire(
      () => _http.post(_uri('/terrain/collectes'), headers: _entetes(jeton), body: jsonEncode(collecte)),
      (r) {
        final j = _json(r) as Map<String, dynamic>;
        return AccuseCollecte(
          dejaRecue: j['deja_recue'] == true || r.statusCode == 200,
          contenuDifferent: j['deja_recue'] == true && j['contenu_different'] == true,
          message: j['message'] as String?,
        );
      },
    );
    // Déjà reçue sous un autre contenu : SIIPI garde le premier envoi et
    // consigne l'écart ; les modifications ne sont pas parties. C'est un
    // refus, gardé avec son motif, jamais un succès qui laisserait purger la
    // collecte (API_TERRAIN.md § 2.4). Levé hors de la lecture : _lire
    // prendrait toute exception pour une réponse illisible, donc le réseau.
    if (accuse.contenuDifferent) {
      throw ErreurRefus(
          409,
          accuse.message ??
              'SIIPI a déjà reçu cette collecte sous une autre forme : les modifications faites depuis ne sont pas parties.');
    }
    return accuse;
  }

  @override
  Future<int> declarerMedia(String jeton, Map<String, dynamic> declaration) => _lire(
        () => _http.post(_uri('/terrain/medias'), headers: _entetes(jeton), body: jsonEncode(declaration)),
        (r) => ((_json(r) as Map<String, dynamic>)['octets_recus'] as num).toInt(),
      );

  @override
  Future<int> envoyerMorceau(String jeton, String mediaId, int debut, List<int> octets, int total) {
    final fin = debut + octets.length - 1;
    return _lire(
      () => _http.put(
        _uri('/terrain/medias/${Uri.encodeComponent(mediaId)}/contenu'),
        headers: {
          ..._entetes(jeton, type: 'application/octet-stream'),
          'Content-Range': 'bytes $debut-$fin/$total',
        },
        body: octets,
      ),
      (r) => ((_json(r) as Map<String, dynamic>)['octets_recus'] as num).toInt(),
    );
  }

  @override
  Future<EtatDistant> etatCollecte(String jeton, String collecteId) => _lire(
        () => _http.get(_uri('/terrain/collectes/${Uri.encodeComponent(collecteId)}/etat'),
            headers: _entetes(jeton)),
        (r) {
          final j = _json(r) as Map<String, dynamic>;
          return EtatDistant(
            recue: j['recue'] == true,
            mediasManquants: ((j['medias_manquants'] as List?) ?? const []).cast<String>().toList(),
            mediasRefuses: {
              for (final m in ((j['medias_refuses'] as List?) ?? const []).cast<Map<String, dynamic>>())
                m['id'] as String: (m['motif'] as String?) ?? 'refusé par SIIPI',
            },
          );
        },
      );

  @override
  Future<FormulaireImporte> importerFormulaire(String jeton, String nomFichier, List<int> octets) => _lire(
        () => _http.post(_uri('/terrain/formulaires/import'),
            headers: _entetes(jeton),
            body: jsonEncode({'nomFichier': nomFichier, 'contenu': base64Encode(octets)})),
        (r) {
          final j = _json(r) as Map<String, dynamic>;
          final f = j['formulaire'] as Map<String, dynamic>;
          return FormulaireImporte(
            dejaEnService: j['deja_en_service'] == true,
            versionId: f['version_id'] as String,
            code: f['code'] as String,
            numero: (f['numero'] as num).toInt(),
            titre: Libelle.lire(f['titre']) ?? Libelle(fr: f['code'] as String),
            format: (j['format'] ?? 'xlsx').toString(),
            avis: [for (final a in (j['avis'] as List?) ?? const []) ConstatFormulaire.lire(a)],
          );
        },
      );
}
