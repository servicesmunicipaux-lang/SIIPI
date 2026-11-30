// Un faux serveur SIIPI, en mémoire, qui suit les routes de
// mobile/ECARTS_CONTRAT.md. Il tient ce que la zone de dépôt tiendrait :
// collectes, médias reconstitués morceau par morceau, et le journal des
// requêtes, pour vérifier l'ordre (données avant médias) et l'absence de
// doublon.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class MediaRecu {
  MediaRecu(this.declaration);
  final Map<String, dynamic> declaration;
  final BytesBuilder octets = BytesBuilder(copy: false);
  int get taille => (declaration['taille'] as num).toInt();
  bool get complet => octets.length == taille && sha256.convert(octets.toBytes()).toString() == declaration['sha256'];
}

String jetonFictif(Duration validite, {String sub = 'compte-test'}) {
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().toUtc().add(validite).millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'sub': sub, 'exp': exp})}.signature-fictive';
}

class FauxServeur {
  FauxServeur({
    required this.definition,
    this.versionId = 'version-ref-1',
    this.communeId = 'commune-test',
    Map<String, List<Map<String, String>>>? listes,
  }) : listes = listes ?? {};

  final Map<String, dynamic> definition;
  final String versionId;
  String communeId;
  final Map<String, List<Map<String, String>>> listes;
  final Map<String, String> versionsListes = {};

  late HttpServer _serveur;
  String get adresse => 'http://${_serveur.address.host}:${_serveur.port}';

  final Map<String, Map<String, dynamic>> collectes = {};
  final Map<String, MediaRecu> medias = {};
  final List<String> journal = [];
  int postsCollecte = 0;
  int requetesDefinition = 0;
  int requetesListe = 0;

  Duration validiteJeton = const Duration(hours: 8);
  final Set<String> jetonsValides = {};

  /// Coupe la connexion au N-ième morceau reçu (compté à partir de 1), sans
  /// réponse : le téléphone voit une coupure.
  int? couperAuMorceau;
  int morceauxRecus = 0;

  /// Enregistre la collecte puis coupe avant de répondre : l'accusé se
  /// perd, le téléphone rejouera l'envoi.
  bool perdreReponseCollecte = false;

  /// Appelé à la réception d'une collecte, avant la réponse : ce que fait
  /// l'agent pendant que l'envoi est en cours.
  Future<void> Function(Map<String, dynamic> collecte)? pendantReceptionCollecte;

  /// Refuse (422) une collecte dont la réponse `Nom_de_circuit` vaut ceci.
  String? circuitRefuse;

  /// Abîme un octet du prochain morceau reçu : l'empreinte ne correspondra
  /// pas, et l'accusé dira le média manquant.
  bool abimerProchainMorceau = false;

  /// Répond 404 à `/etat` pour ces collectes.
  final Set<String> etatsRefuses = {};

  /// Le corps reçu de chaque collecte, pour reconnaître un renvoi au contenu
  /// différent (`API_TERRAIN.md` § 2.4) ; et les renvois différents consignés.
  final Map<String, String> corpsRecus = {};
  final List<String> renvoisDifferents = [];

  /// Ces médias sont refusés au dernier morceau (leurs octets ne sont pas ce
  /// qu'ils disent) ; refusés, ils le restent, et l'accusé les nomme.
  final Set<String> mediasARefuser = {};
  final Map<String, String> mediasRefuses = {};
  int declarationsMedia = 0;

  /// Un portail captif : toute requête reçoit 200 et une page HTML.
  bool portailCaptif = false;

  /// Répond 403 à la définition de formulaire.
  bool definitionRefusee = false;

  /// L'import d'un formulaire depuis l'application (décision du 30/11/2026,
  /// partie 2) : les corps reçus, les formulaires inscrits (en service aussitôt),
  /// et, posées par un essai, les erreurs du contrôle qui le refusent (422).
  final List<Map<String, dynamic>> importsRecus = [];
  final List<Map<String, dynamic>> formulairesImportes = [];
  final Map<String, Map<String, dynamic>> definitionsImportees = {};
  final Map<String, String> empreintesImportees = {};
  List<Map<String, dynamic>>? erreursImport;
  String? refusImport;

  Future<void> demarrer() async {
    _serveur = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _serveur.listen(_traiter);
  }

  Future<void> arreter() => _serveur.close(force: true);

  Future<void> _repondre(HttpRequest r, int statut, Object corps) async {
    r.response.statusCode = statut;
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(corps));
    await r.response.close();
  }

  bool _autorise(HttpRequest r) {
    final a = r.headers.value('authorization') ?? '';
    return a.startsWith('Bearer ') && jetonsValides.contains(a.substring(7));
  }

  /// Ce que la zone de dépôt refuserait d'un objet libre (F5,
  /// `ECARTS_CONTRAT.md` § 9) : une nature inconnue, une note sans texte ou
  /// avec un fichier, un fichier sans sa déclaration de média, une position à
  /// moitié, et toute clé qui désignerait une personne. Nul : accepté.
  String? _controlerObjetsLibres(Map<String, dynamic> j) {
    final objets = ((j['objets_libres'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final declares = {
      for (final m in ((j['medias'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (m['libre'] == true) m['id']: m,
    };
    const interdites = {'depose_par', 'agent', 'compte', 'auteur', 'utilisateur', 'nom', 'telephone'};
    for (final o in objets) {
      if (o.keys.any(interdites.contains)) return 'Un objet libre ne désigne aucune personne.';
      final nature = o['nature'];
      if (!['note', 'son', 'photo', 'video'].contains(nature)) return "Nature d'objet libre inconnue.";
      if (o['horodatage'] is! String) return 'Objet libre sans instant.';
      if ((o['latitude'] == null) != (o['longitude'] == null)) return "Position d'objet libre incomplète.";
      final m = declares[o['id']];
      if (nature == 'note') {
        if ((o['texte'] as String?)?.isNotEmpty != true || m != null) return 'Une note porte un texte et aucun fichier.';
      } else if (m == null || m['sha256'] != o['sha256'] || m['taille'] != o['taille']) {
        return "Fichier d'objet libre non déclaré dans les médias.";
      }
    }
    if (declares.keys.any((id) => !objets.any((o) => o['id'] == id))) return 'Média libre sans objet libre.';
    return null;
  }

  Future<void> _traiter(HttpRequest r) async {
    final chemin = r.uri.path;
    journal.add('${r.method} $chemin');
    if (portailCaptif) {
      r.response.statusCode = 200;
      r.response.headers.contentType = ContentType.html;
      r.response.write('<html><body>Connectez-vous au Wi-Fi</body></html>');
      await r.response.close();
      return;
    }
    try {
      if (r.method == 'POST' && chemin == '/auth/login') {
        final j = jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
        if (j['email'] != 'agent.test@exemple.invalid' || j['password'] != 'mot-de-passe-de-test') {
          return await _repondre(r, 401, {'error': 'Identifiants invalides'});
        }
        final jeton = jetonFictif(validiteJeton);
        jetonsValides.add(jeton);
        return await _repondre(r, 200, {
          'token': jeton,
          'user': {'id': 'compte-test', 'email': j['email'], 'fullName': 'Nom Fictif', 'role': 'agent_terrain', 'communeId': communeId},
        });
      }
      if (!_autorise(r)) return await _repondre(r, 401, {'error': 'Session expirée : reconnectez-vous.'});

      if (r.method == 'GET' && chemin == '/terrain/contexte') {
        return await _repondre(r, 200, {'commune': {'id': communeId, 'code_municipalite': '1111'}});
      }
      if (r.method == 'GET' && chemin == '/terrain/formulaires') {
        return await _repondre(r, 200, {
          'formulaires': [
            {'version_id': versionId, 'formulaire_id': 'formulaire-ref', 'code': 'collecte_donnees_primaires', 'numero': 1, 'titre': definition['formulaire']['titre']},
            ...formulairesImportes,
          ],
        });
      }
      if (r.method == 'GET' && chemin == '/terrain/formulaires/versions/$versionId') {
        requetesDefinition++;
        if (definitionRefusee) return await _repondre(r, 403, {'error': 'Formulaire non affecté à votre commune.'});
        return await _repondre(r, 200, {'definition': definition});
      }
      final versionImportee = RegExp(r'^/terrain/formulaires/versions/([^/]+)$').firstMatch(chemin);
      if (r.method == 'GET' && versionImportee != null && definitionsImportees.containsKey(versionImportee.group(1))) {
        return await _repondre(r, 200, {'definition': definitionsImportees[versionImportee.group(1)]});
      }
      if (r.method == 'POST' && chemin == '/terrain/formulaires/import') {
        final j = jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
        importsRecus.add(j);
        // Comme le schéma strict de SIIPI : une clé de plus est refusée.
        if (j.keys.toSet().difference({'nomFichier', 'contenu'}).isNotEmpty) {
          return await _repondre(r, 400, {'error': 'Clé inconnue dans le corps.'});
        }
        if (refusImport != null) return await _repondre(r, 409, {'error': refusImport});
        if (erreursImport != null) {
          return await _repondre(r, 422, {
            'error': 'Formulaire refusé (${erreursImport!.length} erreurs) : ${erreursImport!.first['message']}',
            'erreurs': erreursImport,
            'avis': const [],
          });
        }
        final empreinte = sha256.convert(base64Decode(j['contenu'] as String)).toString();
        final deja = empreintesImportees[empreinte];
        final numero = formulairesImportes.length + 1;
        final vid = deja ?? 'version-importee-$numero';
        if (deja == null) {
          empreintesImportees[empreinte] = vid;
          final code = 'formulaire_importe_$numero';
          final titre = {'fr': 'Formulaire importé $numero', 'ar': 'استمارة مستوردة $numero'};
          formulairesImportes.add({'version_id': vid, 'formulaire_id': 'f-$vid', 'code': code, 'numero': 1, 'titre': titre});
          final def = jsonDecode(jsonEncode(definition)) as Map<String, dynamic>;
          (def['formulaire'] as Map<String, dynamic>)['id'] = code;
          (def['formulaire'] as Map<String, dynamic>)['titre'] = titre;
          definitionsImportees[vid] = def;
        }
        final f = formulairesImportes.firstWhere((x) => x['version_id'] == vid);
        final nom = (j['nomFichier'] as String).toLowerCase();
        return await _repondre(r, deja == null ? 201 : 200, {
          'deja_en_service': deja != null,
          'formulaire': f,
          'format': nom.endsWith('.xls') ? 'xls' : 'xlsx',
          'avis': const [],
          'resume': null,
        });
      }
      if (r.method == 'GET' && chemin == '/terrain/listes') {
        return await _repondre(r, 200, {
          'listes': [for (final n in listes.keys) {'nom': n, 'version': versionsListes[n] ?? 'v1'}],
        });
      }
      if (r.method == 'GET' && chemin.startsWith('/terrain/listes/')) {
        final nom = chemin.substring('/terrain/listes/'.length);
        requetesListe++;
        return await _repondre(r, 200, {'nom': nom, 'version': versionsListes[nom] ?? 'v1', 'lignes': listes[nom]});
      }
      if (r.method == 'POST' && chemin == '/terrain/collectes') {
        postsCollecte++;
        final brut = await utf8.decodeStream(r);
        final j = jsonDecode(brut) as Map<String, dynamic>;
        if (j['format'] != 'siipi-collecte/1') return await _repondre(r, 400, {'error': 'Format de collecte inconnu.'});
        final id = j['id'] as String;
        if (collectes.containsKey(id)) {
          if (corpsRecus[id] != brut) {
            renvoisDifferents.add(id);
            return await _repondre(r, 200, {
              'deja_recue': true,
              'contenu_different': true,
              'message': 'SIIPI a déjà reçu cette collecte sous une autre forme : voyez le directeur de votre commune.',
            });
          }
          return await _repondre(r, 200, {'deja_recue': true, 'contenu_different': false});
        }
        await pendantReceptionCollecte?.call(j);
        if (circuitRefuse != null && (j['reponses'] as Map)['Nom_de_circuit'] == circuitRefuse) {
          return await _repondre(r, 422, {'error': 'Circuit inconnu : corrigez le nom du circuit.'});
        }
        final refusObjets = _controlerObjetsLibres(j);
        if (refusObjets != null) return await _repondre(r, 422, {'error': refusObjets});
        collectes[id] = j;
        corpsRecus[id] = brut;
        if (perdreReponseCollecte) {
          perdreReponseCollecte = false;
          await r.response.detachSocket().then((s) => s.destroy());
          return;
        }
        return await _repondre(r, 201, {'deja_recue': false});
      }
      if (r.method == 'POST' && chemin == '/terrain/medias') {
        final j = jsonDecode(await utf8.decodeStream(r)) as Map<String, dynamic>;
        final c = collectes[j['collecte_id']];
        if (c == null) return await _repondre(r, 404, {'error': 'Collecte introuvable : envoyez la collecte avant ses médias.'});
        // Un fichier d'objet libre (F5) doit être annoncé par sa collecte.
        if (j['libre'] == true &&
            !((c['objets_libres'] as List?) ?? const []).any((o) => (o as Map)['id'] == j['id'])) {
          return await _repondre(r, 422, {'error': 'Objet libre inconnu de sa collecte.'});
        }
        declarationsMedia++;
        if (mediasRefuses.containsKey(j['id'])) return await _repondre(r, 422, {'error': 'Média refusé : ${mediasRefuses[j['id']]}.'});
        if (!((c['medias'] as List?) ?? const []).any((d) => (d as Map)['id'] == j['id'])) {
          return await _repondre(r, 422, {'error': 'Ce média n’est pas déclaré par sa collecte.'});
        }
        final m = medias.putIfAbsent(j['id'] as String, () => MediaRecu(j));
        return await _repondre(r, 200, {'octets_recus': m.octets.length});
      }
      final contenu = RegExp(r'^/terrain/medias/([^/]+)/contenu$').firstMatch(chemin);
      if (r.method == 'PUT' && contenu != null) {
        final m = medias[contenu.group(1)];
        if (m == null) return await _repondre(r, 404, {'error': 'Média non déclaré.'});
        final plage = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(r.headers.value('content-range') ?? '');
        if (plage == null) return await _repondre(r, 400, {'error': 'Content-Range attendu.'});
        final corps = await r.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d));
        morceauxRecus++;
        if (couperAuMorceau != null && morceauxRecus == couperAuMorceau) {
          couperAuMorceau = null;
          // Le morceau est perdu avec la connexion.
          await r.response.detachSocket().then((s) => s.destroy());
          return;
        }
        final debut = int.parse(plage.group(1)!);
        final octets = corps.toBytes();
        if (abimerProchainMorceau && octets.isNotEmpty) {
          abimerProchainMorceau = false;
          octets[0] = octets[0] ^ 0xff;
        }
        if (debut == m.octets.length) m.octets.add(octets);
        if (m.octets.length >= m.taille && mediasARefuser.contains(contenu.group(1))) {
          mediasRefuses[contenu.group(1)!] = 'les octets reçus ne sont pas une image JPEG';
          medias.remove(contenu.group(1));
          return await _repondre(r, 422, {'error': 'Média refusé : ${mediasRefuses[contenu.group(1)]}.'});
        }
        return await _repondre(r, 200, {'octets_recus': m.octets.length});
      }
      final etat = RegExp(r'^/terrain/collectes/([^/]+)/etat$').firstMatch(chemin);
      if (r.method == 'GET' && etat != null) {
        final c = collectes[etat.group(1)];
        if (c == null || etatsRefuses.contains(etat.group(1))) {
          return await _repondre(r, 404, {'error': 'Collecte introuvable.'});
        }
        // L'accusé n'est donné que si chaque média est complet ET que son
        // empreinte recalculée est celle que la collecte a déclarée. Un média
        // dont l'empreinte ne correspond pas est écarté : il repartira de zéro.
        final manquants = <String>[];
        for (final d in (c['medias'] as List).cast<Map<String, dynamic>>()) {
          final m = medias[d['id']];
          final bon = m != null &&
              m.octets.length == (d['taille'] as num).toInt() &&
              sha256.convert(m.octets.toBytes()).toString() == d['sha256'];
          if (!bon) {
            manquants.add(d['id'] as String);
            if (m != null && m.octets.length >= m.taille) medias.remove(d['id']);
          }
        }
        return await _repondre(r, 200, {
          'recue': manquants.isEmpty,
          'medias_manquants': manquants,
          'medias_refuses': [
            for (final id in manquants)
              if (mediasRefuses.containsKey(id)) {'id': id, 'motif': mediasRefuses[id]},
          ],
        });
      }
      return await _repondre(r, 404, {'error': 'Route inconnue $chemin'});
    } catch (e) {
      return await _repondre(r, 500, {'error': '$e'});
    }
  }
}
