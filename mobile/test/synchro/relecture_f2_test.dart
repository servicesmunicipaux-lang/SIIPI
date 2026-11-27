// Les chemins que la relecture de F2 a trouvés côté téléphone : un renvoi au
// contenu différent (l'accusé du premier envoi perdu, la collecte modifiée
// depuis), lu comme un succès ; et un média refusé par SIIPI, redemandé sans
// fin à chaque passage (API_TERRAIN.md §§ 2.4 et 4).
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/collecte/controleur_collecte.dart';
import 'package:siipi_terrain/donnees/base_locale.dart';
import 'package:siipi_terrain/synchro/file_envoi.dart';

import '../outils/banc.dart';

void main() {
  late Banc b;

  setUp(() async {
    b = await Banc.monter();
    await b.connecterEtSynchroniser();
  });

  tearDown(() => b.demonter());

  Future<ControleurCollecte> nouvelle() async => ControleurCollecte.nouvelle(
      depot: b.depot,
      versionId: (await b.depot.formulaires()).single.versionId,
      dossierMedias: b.dossierMedias,
      nouvelId: Banc.nouvelId);

  test('un renvoi au contenu différent est un refus gardé sur le téléphone, jamais un succès', () async {
    // Une collecte rouverte après l'envoi n'est pas possible sur ce téléphone
    // (en cours d'envoi, elle ne se rouvre plus) ; le cas se prépare donc
    // côté serveur : SIIPI tient déjà cette collecte sous un autre contenu.
    final c = await nouvelle();
    await c.repondre('Nom_de_circuit', 'Circuit v2');
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    b.serveur.collectes[c.collecteId] = {'format': 'siipi-collecte/1', 'id': c.collecteId, 'medias': <Object>[]};
    b.serveur.corpsRecus[c.collecteId] = '{"premier":"envoi"}';

    final bilan = await b.file.declencher();
    expect(b.serveur.renvoisDifferents, [c.collecteId]);
    expect(bilan.refus, hasLength(1));
    final locale = (await b.depot.collecte(c.collecteId))!;
    expect(locale.etat, EtatCollecte.terminee, reason: 'gardée, jamais marquée envoyée ni purgée');
    expect(locale.donneesEnvoyeesLe, isNull);
    expect(locale.derniereErreur, contains('directeur'));
    expect(b.file.etat.value, EtatFile.refusees);
    expect(await b.depot.purger(), 0);

    await b.file.declencher();
    expect(b.serveur.renvoisDifferents, hasLength(1), reason: 'pas renvoyée telle quelle');
  });

  test('un média refusé par SIIPI n\'est plus redemandé ; sa collecte reste, refusée', () async {
    final c = await nouvelle();
    await c.repondre('Comment_souhaitez_vous_aliment', 'collecte_depuis_le_terrain');
    await c.ajouterPhoto('Photo_001', List<int>.generate(150000, (i) => (i * 31 + 7) & 0xff));
    expect(await c.terminer(), isEmpty);
    expect(await c.envoyer(), isTrue);
    final media = (await b.depot.medias(c.collecteId)).single;
    b.serveur.mediasARefuser.add(media.id);

    final bilan = await b.file.declencher();
    expect(bilan.refus, isNotEmpty);
    expect(b.serveur.mediasRefuses, contains(media.id));
    expect((await b.depot.medias(c.collecteId)).single.refus, contains('JPEG'));
    final locale = (await b.depot.collecte(c.collecteId))!;
    expect(locale.etat, EtatCollecte.envoyee);
    expect(locale.derniereErreur, contains(media.id));
    expect(b.file.etat.value, EtatFile.refusees);

    final declarations = b.serveur.declarationsMedia;
    final morceaux = b.serveur.morceauxRecus;
    await b.file.declencher();
    await b.file.declencher();
    expect(b.serveur.declarationsMedia, declarations, reason: 'le média refusé n\'est plus déclaré');
    expect(b.serveur.morceauxRecus, morceaux);
    expect(b.file.etat.value, EtatFile.refusees);
    expect(await b.depot.purger(), 0, reason: 'une collecte sans tous ses médias ne se purge pas');
  });
}
