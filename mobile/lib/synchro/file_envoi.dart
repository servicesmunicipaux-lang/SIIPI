/// La file d'envoi (F3.6, F3.7) : les collectes terminées partent dès que le
/// réseau revient, sans action de l'agent ; les données avant les médias ;
/// les médias par morceaux, avec reprise après coupure, et l'option
/// « Wi-Fi seulement ». Une collecte n'est purgée du téléphone qu'après
/// l'accusé de réception de SIIPI, collecte et médias (`Depot.purger`).
///
/// Un envoi rejoué ne crée rien en double : chaque collecte et chaque média
/// portent un UUID tiré sur le téléphone, que le serveur reconnaît (F2.4).
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../appareil/reseau.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../donnees/depot_objets.dart';
import '../reseau/client_terrain.dart';
import 'session.dart';

/// 1 Mo décodé par morceau (cadrage F0 § 6) : sous le corps de 12 Mo de
/// l'API, et vite rejoué en 3G.
const int tailleMorceauDefaut = 1024 * 1024;

enum EtatFile {
  /// Rien à envoyer.
  aJour,

  /// Un passage est en cours.
  envoi,

  /// Des collectes attendent, le téléphone n'a pas de réseau.
  horsReseau,

  /// Les données sont parties ; les médias attendent le Wi-Fi.
  attenteWifi,

  /// Le jeton a expiré : l'agent doit se reconnecter.
  reconnexionRequise,

  /// Le serveur était injoignable ; nouvel essai plus tard.
  nouvelEssai,

  /// Plus rien ne part : il ne reste que des collectes refusées par SIIPI,
  /// que l'agent doit rouvrir et corriger d'après le motif.
  refusees,
}

class BilanEnvoi {
  int collectesEnvoyees = 0;
  int mediasEnvoyes = 0;
  int octetsEnvoyes = 0;
  int collectesRecues = 0;
  int purgees = 0;
  final List<String> refus = [];
  EtatFile etat = EtatFile.aJour;
}

class FileEnvoi {
  FileEnvoi({
    required this.depot,
    required this.client,
    required this.session,
    required this.reseau,
    this.tailleMorceau = tailleMorceauDefaut,
    this.relance = const Duration(minutes: 2),
  });

  final Depot depot;
  final ClientTerrain client;
  final Session session;
  final SurveillanceReseau reseau;
  final int tailleMorceau;
  final Duration relance;

  final ValueNotifier<EtatFile> etat = ValueNotifier(EtatFile.aJour);

  StreamSubscription<EtatReseau>? _abonnement;
  Timer? _minuterie;
  Future<BilanEnvoi>? _enCours;
  bool _rejouer = false;
  bool _arretee = false;

  /// Écoute le réseau : chaque retour de connexion déclenche un passage, et
  /// une relance périodique rattrape un serveur qui était injoignable.
  void demarrer() {
    _arretee = false;
    _abonnement ??= reseau.changements.listen((e) {
      if (e.connecte) declencher();
    });
    _minuterie ??= Timer.periodic(relance, (_) => declencher());
    declencher();
  }

  Future<void> arreter() async {
    _arretee = true;
    await _abonnement?.cancel();
    _abonnement = null;
    _minuterie?.cancel();
    _minuterie = null;
    _rejouer = false;
    while (_enCours != null) {
      await _enCours;
    }
  }

  /// Un seul passage à la fois ; une demande pendant un passage en relance
  /// un autre à la fin, pour ne rien laisser de côté.
  Future<BilanEnvoi> declencher() {
    final courant = _enCours;
    if (courant != null) {
      _rejouer = true;
      return courant;
    }
    final f = _passage().whenComplete(() {
      _enCours = null;
      if (_rejouer && !_arretee) {
        _rejouer = false;
        declencher();
      }
    });
    _enCours = f;
    return f;
  }

  Future<bool> _wifiSeulement() async => (await depot.parametre('wifi_seulement')) == '1';

  /// Une collecte refusée par SIIPI et pas modifiée depuis : la renvoyer
  /// telle quelle ne changerait rien. `terminerCollecte` et
  /// `rouvrirCollecte` effacent le motif : corrigée, elle repart.
  static bool _refuseeTelleQuelle(CollecteLocale c) =>
      c.etat == EtatCollecte.terminee && c.derniereErreur != null;

  /// Aucune erreur, prévue ou non, ne laisse la file figée sur « envoi » :
  /// une erreur imprévue (réponse illisible, fichier, base) se rejoue au
  /// passage suivant, et les autres collectes ne l'attendent pas.
  Future<BilanEnvoi> _passage() async {
    try {
      return await _passageSansGarde();
    } on Object catch (e, pile) {
      debugPrint('File d\'envoi : erreur imprévue, nouvel essai plus tard ($e)\n$pile');
      final bilan = BilanEnvoi()..etat = EtatFile.nouvelEssai;
      etat.value = bilan.etat;
      return bilan;
    }
  }

  Future<BilanEnvoi> _passageSansGarde() async {
    final bilan = BilanEnvoi();
    final aEnvoyer = (await depot.collectes(etats: EtatCollecte.aEnvoyer))
        .where((c) => !_refuseeTelleQuelle(c))
        .toList();
    if (aEnvoyer.isEmpty) {
      bilan.purgees = await depot.purger();
      etat.value = bilan.etat = await _etatAuRepos();
      return bilan;
    }
    final r = await reseau.etat();
    if (!r.connecte) {
      etat.value = bilan.etat = EtatFile.horsReseau;
      return bilan;
    }
    final jeton = await session.jetonValide();
    if (jeton == null) {
      etat.value = bilan.etat = EtatFile.reconnexionRequise;
      return bilan;
    }
    etat.value = EtatFile.envoi;
    try {
      await _donnees(jeton, bilan);
      final wifiSeulement = await _wifiSeulement();
      if (wifiSeulement && !(await reseau.etat()).wifi) {
        bilan.etat = EtatFile.attenteWifi;
      } else {
        await _medias(jeton, bilan);
      }
      await _accuses(jeton, bilan);
      bilan.purgees = await depot.purger();
      if (bilan.etat != EtatFile.attenteWifi) {
        final reste = (await depot.collectes(etats: EtatCollecte.aEnvoyer))
            .where((c) => !_refuseeTelleQuelle(c));
        bilan.etat = reste.isEmpty ? await _etatAuRepos() : EtatFile.nouvelEssai;
      }
    } on ErreurAuthentification {
      await session.jetonRefuse();
      bilan.etat = EtatFile.reconnexionRequise;
    } on ErreurReseau {
      bilan.etat = EtatFile.nouvelEssai;
    }
    etat.value = bilan.etat;
    return bilan;
  }

  /// Rien ne reste à pousser : « à jour », ou « refusées » s'il reste des
  /// collectes que seul l'agent peut débloquer (le dire « à jour » serait faux).
  Future<EtatFile> _etatAuRepos() async {
    final restantes = await depot.collectes(etats: [EtatCollecte.terminee]);
    return restantes.any(_refuseeTelleQuelle) ? EtatFile.refusees : EtatFile.aJour;
  }

  /// Toutes les données d'abord : une collecte sans ses photos est déjà
  /// utile au directeur, des photos sans collecte ne le sont pas.
  Future<void> _donnees(String jeton, BilanEnvoi bilan) async {
    for (final lue in await depot.collectes(etats: EtatCollecte.aEnvoyer)) {
      if (lue.donneesEnvoyeesLe != null || _refuseeTelleQuelle(lue)) continue;
      // La liste a été lue au début du passage ; l'agent a pu rouvrir la
      // collecte depuis (l'envoi d'une autre dure jusqu'à 30 s). On la prend
      // d'abord, puis on relit ce qui part : jamais l'ancienne version.
      if (!await depot.marquerEnCoursEnvoi(lue.id)) continue;
      final c = await depot.collecte(lue.id);
      final envoi = c?.envoi;
      if (c == null || envoi == null) continue;
      // Les médias des questions et les fichiers des objets libres (F5) sont
      // déclarés ensemble ; les objets libres partent en entier, notes
      // comprises, sous leur propre clé (ECARTS_CONTRAT.md § 9).
      final medias = await depot.mediasAEnvoyer(c.id);
      final objets = await depot.objetsLibres(c.id);
      final corps = {
        ...envoi,
        'medias': [for (final m in medias) m.versDeclaration()],
        if (objets.isNotEmpty) 'objets_libres': [for (final o in objets) o.versEnvoi()],
      };
      try {
        await client.envoyerCollecte(jeton, corps);
        if (!await depot.marquerDonneesEnvoyees(c.id)) continue;
        bilan.collectesEnvoyees++;
        if (medias.isEmpty) await depot.marquerEnvoyee(c.id);
      } on ErreurRefus catch (e) {
        // Le serveur refuse cette collecte : elle reste sur le téléphone,
        // avec le motif, jamais purgée ni réécrite.
        await depot.revenirTerminee(c.id);
        await depot.noterErreur(c.id, e.toString());
        bilan.refus.add('${c.id} : $e');
      }
    }
  }

  Future<void> _medias(String jeton, BilanEnvoi bilan) async {
    for (final c in await depot.collectes(etats: [EtatCollecte.enCoursEnvoi])) {
      if (c.donneesEnvoyeesLe == null) continue;
      var complet = true;
      for (final m in await depot.mediasAEnvoyer(c.id)) {
        if (m.etat == EtatMedia.envoye) continue;
        try {
          await _media(jeton, m, bilan);
        } on ErreurRefus catch (e) {
          complet = false;
          await depot.noterErreur(c.id, 'média ${m.id} : $e');
          bilan.refus.add('${m.id} : $e');
        }
      }
      if (complet && (await depot.mediasAEnvoyer(c.id)).every((m) => m.etat == EtatMedia.envoye)) {
        await depot.marquerEnvoyee(c.id);
      }
    }
  }

  Future<void> _media(String jeton, MediaLocal m, BilanEnvoi bilan) async {
    final fichier = File(m.chemin);
    if (!await fichier.exists()) {
      throw ErreurRefus(0, 'fichier du média absent du téléphone (${m.chemin})');
    }
    // Le serveur dit où il en est : c'est lui qui fait foi pour la reprise,
    // pas le compteur local, qu'une coupure a pu laisser en avance.
    var position = await client.declarerMedia(jeton, m.versDeclaration());
    final acces = await fichier.open();
    try {
      while (position < m.taille) {
        final longueur = min(tailleMorceau, m.taille - position);
        await acces.setPosition(position);
        final octets = await acces.read(longueur);
        final recus = await client.envoyerMorceau(jeton, m.id, position, octets, m.taille);
        if (recus <= position) {
          throw ErreurReseau('le serveur n\'a pas avancé (reste à $recus octets)');
        }
        bilan.octetsEnvoyes += recus - position;
        position = recus;
        await depot.avancerMedia(m.id, position, taille: m.taille);
      }
    } finally {
      await acces.close();
    }
    await depot.avancerMedia(m.id, position, taille: m.taille);
    bilan.mediasEnvoyes++;
  }

  /// L'accusé de réception : SIIPI a la collecte et tous ses médias, leurs
  /// empreintes vérifiées. Seul cet accusé ouvre la purge.
  Future<void> _accuses(String jeton, BilanEnvoi bilan) async {
    for (final c in await depot.collectes(etats: [EtatCollecte.envoyee])) {
      final EtatDistant e;
      try {
        e = await client.etatCollecte(jeton, c.id);
      } on ErreurRefus catch (r) {
        // Un refus sur une collecte (404, 403) ne bloque pas les autres ; elle
        // garde son motif, n'est jamais purgée, et sera redemandée.
        await depot.noterErreur(c.id, r.toString());
        bilan.refus.add('${c.id} : $r');
        continue;
      }
      if (e.recue) {
        await depot.marquerRecue(c.id);
        bilan.collectesRecues++;
      } else if (e.mediasManquants.isNotEmpty) {
        await depot.reprendreMedias(c.id, e.mediasManquants);
      }
    }
  }
}
