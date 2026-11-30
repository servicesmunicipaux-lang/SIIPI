/// L'accueil : l'état de l'envoi, la synchronisation, les formulaires, les
/// collectes prêtes que l'agent choisit d'envoyer ou de modifier
/// (application 0.6.0), et chaque autre collecte du téléphone avec son état
/// (F3.5). L'import d'un formulaire depuis le téléphone (décision du
/// 30/11/2026, partie 2) part d'ici.
library;

import 'package:material_ui/material_ui.dart';

import '../application/services.dart';
import '../appareil/selecteur_classeur.dart';
import '../collecte/controleur_collecte.dart';
import '../commun/horodatage.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../reseau/client_terrain.dart';
import '../synchro/file_envoi.dart';
import '../synchro/import_formulaire.dart';
import '../synchro/session.dart';
import '../widgets/messages.dart';
import '../widgets/etat_collecte.dart';
import 'ecran_collecte.dart';
import 'ecran_connexion.dart';
import 'ecran_parametres.dart';
import 'ecran_refus_import.dart';

class EcranAccueil extends StatefulWidget {
  const EcranAccueil({super.key, required this.services});
  final Services services;

  @override
  State<EcranAccueil> createState() => _EtatEcranAccueil();
}

class _EtatEcranAccueil extends State<EcranAccueil> {
  List<FormulaireLocal> _formulaires = const [];
  List<CollecteLocale> _collectes = const [];
  int _pretesEnRetard = 0;
  DateTime? _derniereSynchro;
  bool _peutCommencer = false;
  bool _synchroEnCours = false;
  bool _importEnCours = false;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    _s.file.etat.addListener(_recharger);
    _recharger();
  }

  @override
  void dispose() {
    _s.file.etat.removeListener(_recharger);
    super.dispose();
  }

  Future<void> _recharger() async {
    final f = await _s.depot.formulaires();
    final c = await _s.depot.collectes();
    final d = await _s.session.derniereSynchro();
    final p = await _s.session.peutCommencerCollecte();
    // Même durée que la saisie hors réseau : au-delà, l'agent est rappelé
    // à ses collectes prêtes. Un rappel, jamais un envoi.
    final r = await _s.depot.pretesEnAttente(depuisPlusDe: saisieHorsReseau);
    if (!mounted) return;
    setState(() {
      _formulaires = f;
      _collectes = c;
      _pretesEnRetard = r;
      _derniereSynchro = d;
      _peutCommencer = p;
    });
  }

  Future<void> _synchroniser() async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    setState(() => _synchroEnCours = true);
    try {
      final b = await _s.synchro.synchroniser();
      messager.showSnackBar(SnackBar(
          content: Text([
        t.synchroFaite(b.formulairesTelecharges, b.listesTelechargees),
        ...b.refus,
      ].join('\n'))));
      _s.file.declencher();
    } on ErreurAuthentification {
      if (mounted) await _reconnecter();
    } on ErreurReseau catch (e) {
      messager.showSnackBar(SnackBar(content: Text(t.erreurReseau(e.message))));
    } finally {
      if (mounted) setState(() => _synchroEnCours = false);
      await _recharger();
    }
  }

  /// « Importer un formulaire » : le sélecteur du système, puis SIIPI. Rien
  /// n'est gardé en file : sans réseau, l'import ne part pas, et c'est dit.
  Future<void> _importer() async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    final navigateur = Navigator.of(context);
    ClasseurChoisi? fichier;
    try {
      fichier = await _s.selecteurClasseur.choisir();
    } on ErreurLectureClasseur catch (e) {
      messager.showSnackBar(SnackBar(content: Text(e.code == 'trop_gros' ? t.importTropGros : t.importLectureImpossible)));
      return;
    }
    if (fichier == null || !mounted) return;
    setState(() => _importEnCours = true);
    final ResultatImport r;
    try {
      r = await ImportFormulaire(client: _s.client, session: _s.session, reseau: _s.reseau, synchro: _s.synchro)
          .importer(fichier);
    } finally {
      if (mounted) setState(() => _importEnCours = false);
    }
    if (!mounted) return;
    final langue = Localizations.localeOf(context).languageCode;
    final f = r.formulaire;
    switch (r.issue) {
      case IssueImport.importe:
        messager.showSnackBar(SnackBar(
            content: Text(r.synchronise
                ? t.importReussi(f!.titre.dans(langue), f.numero)
                : t.importReussiSansSynchro(f!.titre.dans(langue), f.numero))));
      case IssueImport.dejaEnService:
        messager.showSnackBar(SnackBar(content: Text(t.importDejaEnService(f!.titre.dans(langue)))));
      case IssueImport.refuse:
        await navigateur.push(MaterialPageRoute<void>(
          builder: (_) => EcranRefusImport(fichier: fichier!.nom, erreurs: r.erreurs),
        ));
      case IssueImport.refusServeur:
        messager.showSnackBar(SnackBar(content: Text(t.importRefuseServeur(r.message ?? ''))));
      case IssueImport.extensionRefusee:
        messager.showSnackBar(SnackBar(content: Text(t.importExtension)));
      case IssueImport.tropGros:
        messager.showSnackBar(SnackBar(content: Text(t.importTropGros)));
      case IssueImport.horsReseau:
        messager.showSnackBar(SnackBar(content: Text(t.importHorsReseau)));
      case IssueImport.reconnexion:
        await _reconnecter();
    }
    await _recharger();
  }

  Future<void> _reconnecter() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcranConnexion(services: _s, reconnexion: true),
    ));
    _s.file.declencher();
    await _recharger();
  }

  Future<void> _ouvrir(Future<ControleurCollecte> Function() fabrique) async {
    final c = await fabrique();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EcranCollecte(services: _s, controleur: c),
    ));
    await _recharger();
  }

  void _nouvelle(FormulaireLocal f) => _ouvrir(() => ControleurCollecte.nouvelle(
        depot: _s.depot,
        versionId: f.versionId,
        dossierMedias: _s.dossierMedias,
        nouvelId: _s.nouvelId,
        langue: Localizations.localeOf(context).languageCode,
      ));

  void _reprendre(CollecteLocale c) => _ouvrir(() => ControleurCollecte.reprendre(
        depot: _s.depot,
        collecteId: c.id,
        dossierMedias: _s.dossierMedias,
        nouvelId: _s.nouvelId,
        langue: Localizations.localeOf(context).languageCode,
      ));

  /// « Envoyer » : la collecte entre dans la file, qui part dès que le
  /// réseau le permet.
  Future<void> _envoyer(CollecteLocale c) async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    final n = await _s.depot.demanderEnvoi(c.id) ? 1 : 0;
    _apresDemande(messager, t, n);
  }

  Future<void> _envoyerTout() async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    _apresDemande(messager, t, await _s.depot.demanderEnvoiDeTout());
  }

  void _apresDemande(ScaffoldMessengerState messager, Textes t, int n) {
    if (n > 0) {
      messager.showSnackBar(SnackBar(content: Text(t.envoiDemande(n))));
      _s.file.declencher();
    }
    _recharger();
  }

  /// « Modifier » : la collecte prête redevient brouillon, trace, photos et
  /// objets libres compris, et s'ouvre.
  Future<void> _modifier(CollecteLocale c) async {
    try {
      await _s.depot.rouvrirCollecte(c.id);
    } on CollecteInterdite catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texteInterdiction(Textes.of(context), e))));
      }
      await _recharger();
      return;
    }
    _reprendre(c);
  }

  String _date(String? iso) {
    // L'heure de Tunis, pas celle du fuseau réglé sur le téléphone (règle
    // d'or 1.3) : un téléphone mal réglé ne doit pas déplacer une collecte.
    final instant = iso == null ? null : DateTime.tryParse(iso);
    final d = instant == null ? null : champsTunis(instant);
    if (d == null) return '—';
    String z(int n) => n.toString().padLeft(2, '0');
    return '${z(d.day)}/${z(d.month)}/${d.year} ${z(d.hour)}:${z(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final langue = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final pretes = [for (final c in _collectes) if (c.etat == EtatCollecte.prete) c];
    final autres = [for (final c in _collectes) if (c.etat != EtatCollecte.prete) c];
    return Scaffold(
      appBar: AppBar(
        title: Text(t.titreApplication),
        actions: [
          IconButton(
            tooltip: t.parametres,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => EcranParametres(services: _s),
              ));
              await _recharger();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _synchroniser,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ValueListenableBuilder<EtatFile>(
              valueListenable: _s.file.etat,
              builder: (context, e, _) => Card(
                child: ListTile(
                  leading: Icon(e == EtatFile.aJour && pretes.isNotEmpty ? Icons.inventory_2_outlined : switch (e) {
                    EtatFile.aJour => Icons.cloud_done_outlined,
                    EtatFile.envoi => Icons.cloud_upload_outlined,
                    EtatFile.horsReseau => Icons.cloud_off_outlined,
                    EtatFile.attenteWifi => Icons.wifi_off,
                    EtatFile.reconnexionRequise => Icons.lock_clock,
                    EtatFile.nouvelEssai => Icons.sync_problem,
                    EtatFile.refusees => Icons.report_outlined,
                  }),
                  // « Tout est envoyé » serait faux quand des collectes prêtes
                  // attendent le choix de l'agent.
                  title: Text(e == EtatFile.aJour && pretes.isNotEmpty
                      ? t.filePretesNonEnvoyees(pretes.length)
                      : libelleFile(t, e)),
                  trailing: e == EtatFile.reconnexionRequise
                      ? TextButton(onPressed: _reconnecter, child: Text(t.reconnecter))
                      : null,
                ),
              ),
            ),
            Row(children: [
              Expanded(
                child: Text(
                  _derniereSynchro == null
                      ? t.jamaisSynchronise
                      : t.derniereSynchro(_date(_derniereSynchro!.toIso8601String())),
                  style: theme.textTheme.bodySmall,
                ),
              ),
              FilledButton.tonalIcon(
                key: const Key('synchroniser'),
                onPressed: _synchroEnCours ? null : _synchroniser,
                icon: const Icon(Icons.sync),
                label: Text(_synchroEnCours ? t.synchroEnCours : t.synchroniser),
              ),
            ]),
            if (!_peutCommencer && _derniereSynchro != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t.saisieBloquee, style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (_pretesEnRetard > 0)
              Card(
                key: const Key('rappel-pretes'),
                color: theme.colorScheme.tertiaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.notification_important_outlined),
                  title: Text(t.rappelPretes(_pretesEnRetard)),
                ),
              ),
            if (pretes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Text(t.accueilPretes(pretes.length), style: theme.textTheme.titleMedium)),
                FilledButton.icon(
                  key: const Key('envoyer-tout'),
                  onPressed: _envoyerTout,
                  icon: const Icon(Icons.send),
                  label: Text(t.envoyerTout),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(t.accueilPretesExplication, style: theme.textTheme.bodySmall),
              ),
              for (final c in pretes)
                Card(
                  key: ValueKey('prete-${c.id}'),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(0, 4, 8, 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      // Sans pastille d'état : toute la section est « prête », et
                      // la place va aux trois gestes, sur un petit écran.
                      ListTile(
                        leading: const Icon(Icons.inventory_2_outlined),
                        title: Text(t.collecteDu(_date(c.creeLe))),
                        subtitle: Text(t.termineeLe(_date(c.termineeLe))),
                      ),
                      Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                        TextButton.icon(
                          key: ValueKey('voir-${c.id}'),
                          onPressed: () => _reprendre(c),
                          icon: const Icon(Icons.visibility_outlined),
                          label: Text(t.voir),
                        ),
                        OutlinedButton.icon(
                          key: ValueKey('modifier-${c.id}'),
                          onPressed: () => _modifier(c),
                          icon: const Icon(Icons.edit_outlined),
                          label: Text(t.modifier),
                        ),
                        FilledButton.icon(
                          key: ValueKey('envoyer-${c.id}'),
                          onPressed: () => _envoyer(c),
                          icon: const Icon(Icons.send),
                          label: Text(t.envoyer),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Text(t.accueilFormulaires, style: theme.textTheme.titleMedium),
            // Sur sa propre ligne : à côté du titre, le libellé ne tient pas sur un
            // petit écran, et le titre se replierait lettre par lettre.
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(t.importerFormulaireAide, style: theme.textTheme.bodySmall),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                key: const Key('importer-formulaire'),
                onPressed: _importEnCours ? null : _importer,
                icon: const Icon(Icons.upload_file),
                label: Text(_importEnCours ? t.importEnCours : t.importerFormulaire),
              ),
            ),
            if (_formulaires.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(t.aucunFormulaire)),
            for (final f in _formulaires)
              Card(
                child: ListTile(
                  title: Text(f.titre.dans(langue)),
                  subtitle: Text(t.versionNumero(f.numero)),
                  trailing: FilledButton(
                    key: ValueKey('nouvelle-${f.versionId}'),
                    onPressed: _peutCommencer ? () => _nouvelle(f) : null,
                    child: Text(t.nouvelleCollecte),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(t.accueilCollectes, style: theme.textTheme.titleMedium),
            if (autres.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(t.aucuneCollecte)),
            for (final c in autres)
              Card(
                child: ListTile(
                  title: Text(t.collecteDu(_date(c.creeLe))),
                  subtitle: c.derniereErreur == null
                      ? null
                      : Text(t.derniereErreur(c.derniereErreur!), style: TextStyle(color: theme.colorScheme.error)),
                  trailing: PastilleEtat(etat: c.etat),
                  // Une collecte dont l'envoi est demandé s'ouvre encore tant
                  // que rien n'est parti (refusée, ou en attente du réseau) :
                  // l'écran propose de la rouvrir. Partie, elle ne s'ouvre plus.
                  onTap: c.etat == EtatCollecte.brouillon ||
                          (c.etat == EtatCollecte.terminee && c.donneesEnvoyeesLe == null)
                      ? () => _reprendre(c)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
