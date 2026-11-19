/// La connexion de l'agent, et ce qu'elle permet hors réseau (F3.1).
///
/// Cadrage F0 § 6 : l'agent se connecte une fois avec réseau ; il peut ensuite
/// saisir sans réseau pendant **7 jours** après la dernière synchronisation
/// (au-delà, aucune collecte nouvelle, rien n'est effacé) ; l'envoi demande un
/// jeton valide (8 h par défaut, `JWT_EXPIRES_IN` du serveur). Quand le jeton
/// a expiré, la file d'envoi attend et le dit : « Reconnectez-vous ». C'est
/// l'option A du cadrage § 7 (reconnexion assumée) ; l'option B (jeton d'envoi
/// à portée réduite) demande une décision et une route de F2.
library;

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../commun/horodatage.dart';
import '../donnees/depot.dart';
import '../donnees/base_locale.dart';
import '../reseau/client_terrain.dart';

const Duration saisieHorsReseau = Duration(days: 7);

/// Où vit le jeton : jamais dans la base SQLite.
abstract interface class CoffreJeton {
  Future<String?> lire();
  Future<void> ecrire(String jeton);
  Future<void> effacer();
}

class CoffreJetonMemoire implements CoffreJeton {
  String? _jeton;
  @override
  Future<String?> lire() async => _jeton;
  @override
  Future<void> ecrire(String jeton) async => _jeton = jeton;
  @override
  Future<void> effacer() async => _jeton = null;
}

/// Le Keystore d'Android, par `flutter_secure_storage`.
class CoffreJetonSecurise implements CoffreJeton {
  CoffreJetonSecurise([FlutterSecureStorage? stockage])
      : _stockage = stockage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _stockage;
  static const _cle = 'siipi_jeton';
  @override
  Future<String?> lire() => _stockage.read(key: _cle);
  @override
  Future<void> ecrire(String jeton) => _stockage.write(key: _cle, value: jeton);
  @override
  Future<void> effacer() => _stockage.delete(key: _cle);
}

/// L'échéance d'un jeton, lue dans sa charge (`exp`) ; la signature n'est pas
/// vérifiée ici, c'est l'affaire du serveur.
DateTime? echeanceJeton(String jeton) {
  final parties = jeton.split('.');
  if (parties.length != 3) return null;
  try {
    final charge = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parties[1]))));
    final exp = (charge as Map)['exp'];
    if (exp is num) {
      return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000, isUtc: true);
    }
  } catch (_) {
    // Jeton illisible : traité comme sans échéance connue, donc à renouveler.
  }
  return null;
}

class ConnexionRefusee implements Exception {
  ConnexionRefusee(this.message);
  final String message;
  @override
  String toString() => message;
}

class Session {
  Session({required this.depot, required this.coffre, required this.client, Horloge? horloge})
      : horloge = horloge ?? const HorlogeSysteme();

  final Depot depot;
  final CoffreJeton coffre;
  final ClientTerrain client;
  final Horloge horloge;

  /// Une session ouverte sur ce téléphone, jeton valide ou non.
  Future<bool> ouverte() async => (await depot.parametre('commune_id')) != null;

  Future<void> connecter(String identifiant, String motDePasse) async {
    final c = await client.connecter(identifiant.trim(), motDePasse);
    if (c.communeId == null) {
      throw ConnexionRefusee(
          'Ce compte n\'est rattaché à aucune commune : l\'application de terrain travaille pour une commune.');
    }
    final precedente = await depot.parametre('commune_id');
    if (precedente != null && precedente != c.communeId) {
      final enAttente = await depot.collectes(etats: EtatCollecte.aEnvoyer);
      if (enAttente.isNotEmpty) {
        throw ConnexionRefusee(
            'Des collectes d\'une autre commune attendent leur envoi sur ce téléphone. '
            'Reconnectez le compte de cette commune et laissez-les partir d\'abord.');
      }
    }
    await coffre.ecrire(c.jeton);
    await depot.poserParametre('commune_id', c.communeId);
    await depot.poserParametre('role', c.role);
  }

  /// Le jeton, s'il vaut encore au moins une minute ; sinon `null`.
  Future<String?> jetonValide() async {
    final j = await coffre.lire();
    if (j == null) return null;
    final echeance = echeanceJeton(j);
    if (echeance == null) return null;
    if (!echeance.isAfter(horloge.maintenant().toUtc().add(const Duration(minutes: 1)))) {
      return null;
    }
    return j;
  }

  Future<void> jetonRefuse() => coffre.effacer();

  Future<DateTime?> derniereSynchro() async {
    final s = await depot.parametre('derniere_synchro');
    return s == null ? null : DateTime.tryParse(s);
  }

  /// Une collecte nouvelle se commence dans les 7 jours qui suivent la
  /// dernière synchronisation ; une collecte commencée se termine toujours.
  Future<bool> peutCommencerCollecte() async {
    final d = await derniereSynchro();
    if (d == null) return false;
    return horloge.maintenant().difference(d) <= saisieHorsReseau;
  }

  /// Ferme la session. Refusé tant qu'une collecte attend son envoi : elle
  /// partirait sinon sous un autre compte, ou jamais.
  Future<void> deconnecter() async {
    final enAttente = await depot.collectes(etats: EtatCollecte.aEnvoyer);
    if (enAttente.isNotEmpty) {
      throw ConnexionRefusee(
          '${enAttente.length} collecte(s) attendent leur envoi : laissez-les partir avant de vous déconnecter.');
    }
    await coffre.effacer();
    for (final cle in ['commune_id', 'role', 'commune', 'derniere_synchro']) {
      await depot.poserParametre(cle, null);
    }
  }
}
