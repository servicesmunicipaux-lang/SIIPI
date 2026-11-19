/// L'accueil : l'état de l'envoi, la synchronisation, les formulaires, et
/// chaque collecte du téléphone avec son état (F3.5).
library;

import 'package:material_ui/material_ui.dart';

import '../application/services.dart';
import '../collecte/controleur_collecte.dart';
import '../commun/horodatage.dart';
import '../donnees/base_locale.dart';
import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../reseau/client_terrain.dart';
import '../synchro/file_envoi.dart';
import '../widgets/etat_collecte.dart';
import 'ecran_collecte.dart';
import 'ecran_connexion.dart';
import 'ecran_parametres.dart';

class EcranAccueil extends StatefulWidget {
  const EcranAccueil({super.key, required this.services});
  final Services services;

  @override
  State<EcranAccueil> createState() => _EtatEcranAccueil();
}

class _EtatEcranAccueil extends State<EcranAccueil> {
  List<FormulaireLocal> _formulaires = const [];
  List<CollecteLocale> _collectes = const [];
  DateTime? _derniereSynchro;
  bool _peutCommencer = false;
  bool _synchroEnCours = false;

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
    if (!mounted) return;
    setState(() {
      _formulaires = f;
      _collectes = c;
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
                  leading: Icon(switch (e) {
                    EtatFile.aJour => Icons.cloud_done_outlined,
                    EtatFile.envoi => Icons.cloud_upload_outlined,
                    EtatFile.horsReseau => Icons.cloud_off_outlined,
                    EtatFile.attenteWifi => Icons.wifi_off,
                    EtatFile.reconnexionRequise => Icons.lock_clock,
                    EtatFile.nouvelEssai => Icons.sync_problem,
                    EtatFile.refusees => Icons.report_outlined,
                  }),
                  title: Text(libelleFile(t, e)),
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
            const SizedBox(height: 12),
            Text(t.accueilFormulaires, style: theme.textTheme.titleMedium),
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
            if (_collectes.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(t.aucuneCollecte)),
            for (final c in _collectes)
              Card(
                child: ListTile(
                  title: Text(t.collecteDu(_date(c.creeLe))),
                  subtitle: c.derniereErreur == null
                      ? null
                      : Text(t.derniereErreur(c.derniereErreur!), style: TextStyle(color: theme.colorScheme.error)),
                  trailing: PastilleEtat(etat: c.etat),
                  onTap: c.etat == EtatCollecte.brouillon || c.etat == EtatCollecte.terminee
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
