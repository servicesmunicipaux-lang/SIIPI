/// La synchronisation descendante (F3.2) : formulaires et listes `siipi_`,
/// chacun avec sa version ; on ne retélécharge que ce qui a changé.
library;

import 'dart:convert';

import '../commun/horodatage.dart';
import '../donnees/depot.dart';
import '../reseau/client_terrain.dart';
import 'session.dart';

class BilanSynchro {
  BilanSynchro();
  int formulairesTelecharges = 0;
  int formulairesInchanges = 0;
  int listesTelechargees = 0;
  int listesInchangees = 0;
  final List<String> refus = [];
}

class SynchroDescendante {
  SynchroDescendante({required this.depot, required this.client, required this.session, Horloge? horloge})
      : horloge = horloge ?? const HorlogeSysteme();

  final Depot depot;
  final ClientTerrain client;
  final Session session;
  final Horloge horloge;

  Future<BilanSynchro> synchroniser() async {
    final jeton = await session.jetonValide();
    if (jeton == null) {
      throw ErreurAuthentification('Connexion expirée : reconnectez-vous pour synchroniser.');
    }
    final bilan = BilanSynchro();
    try {
      final contexte = await client.contexte(jeton);
      await depot.poserParametre('commune', jsonEncode(contexte.commune));

      final disponibles = await client.formulaires(jeton);
      final connues = await depot.versionsConnues();
      for (final f in disponibles) {
        // Une version publiée ne se modifie plus (F1) : son identifiant suffit
        // à dire qu'elle n'a pas changé — sauf si le téléphone la garde telle
        // qu'une application antérieure l'a reçue (`versionsConnues` ne la
        // compte pas) : elle se retélécharge alors une fois.
        if (connues.contains(f.versionId)) {
          bilan.formulairesInchanges++;
          continue;
        }
        // Un formulaire à la fois : une définition refusée ou illisible
        // (`ErreurRefus`, `FormatException`, `TypeError`…) ne doit ni arrêter
        // les autres ni empêcher `derniere_synchro` d'avancer — sans quoi, au
        // bout de 7 jours, plus aucune collecte ne pourrait commencer. Seuls
        // le jeton et le réseau interrompent la synchronisation.
        try {
          final definition = await client.definition(jeton, f.versionId);
          await depot.enregistrerFormulaire(
            versionId: f.versionId,
            formulaireId: f.formulaireId,
            code: f.code,
            numero: f.numero,
            titre: f.titre,
            definition: definition,
          );
          bilan.formulairesTelecharges++;
        } on ErreurAuthentification {
          rethrow;
        } on ErreurReseau {
          rethrow;
        } on Object catch (e) {
          bilan.refus.add('${f.code} v${f.numero} : $e');
        }
      }
      await depot.mettreEnService({for (final f in disponibles) f.versionId});

      // Liste blanche : une liste inattendue (`siipi_personnel` servie par
      // erreur) n'est ni téléchargée ni gardée.
      final servies = [
        for (final l in await client.listes(jeton))
          if (listesAttendues.contains(l.nom)) l,
      ];
      // Une liste que le serveur ne sert plus quitte le téléphone.
      await depot.retirerListesSauf({for (final l in servies) l.nom});
      for (final l in servies) {
        if (await depot.versionListe(l.nom) == l.version) {
          bilan.listesInchangees++;
          continue;
        }
        try {
          final t = await client.liste(jeton, l.nom);
          if (t.nom != l.nom) throw FormatException('liste ${t.nom} reçue pour ${l.nom}');
          await depot.enregistrerListe(t.nom, t.version, t.lignes);
          bilan.listesTelechargees++;
        } on ErreurAuthentification {
          rethrow;
        } on ErreurReseau {
          rethrow;
        } on Object catch (e) {
          bilan.refus.add('${l.nom} : $e');
        }
      }
    } on ErreurAuthentification {
      await session.jetonRefuse();
      rethrow;
    }
    await depot.poserParametre('derniere_synchro', instantAvecDecalage(horloge.maintenant()));
    return bilan;
  }
}
