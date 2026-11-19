/// L'écran de collecte : la carte épinglée en haut, les questions dessous.
///
/// La fenêtre de la carte a une hauteur fixe et sort du défilement : seul le
/// panneau des questions défile. Le panneau se recompose à chaque réponse
/// (`ListenableBuilder` sur le contrôleur) ; la carte n'est pas sous ce
/// constructeur : une réponse ne la reconstruit pas, ne la recharge pas, ne
/// la déplace pas. Voir `docs/specs_metier/jalon_f/MAQUETTE_MOBILE.md`.
library;

import 'package:material_ui/material_ui.dart';

import '../application/services.dart';
import '../collecte/controleur_collecte.dart';
import '../donnees/base_locale.dart';
import '../l10n/genere/textes.dart';
import '../widgets/carte_terrain.dart';
import '../widgets/etat_collecte.dart';
import '../widgets/questions.dart';

/// La part de la hauteur disponible donnée à la carte, et ses bornes : sur
/// un petit écran clavier ouvert, la carte rapetisse sans disparaître.
const double partCarte = 0.38;
const double carteMin = 96;
const double carteMax = 320;

double hauteurCarte(double disponible) =>
    (disponible * partCarte).clamp(carteMin, carteMax).toDouble();

class EcranCollecte extends StatefulWidget {
  const EcranCollecte({super.key, required this.services, required this.controleur});

  final Services services;
  final ControleurCollecte controleur;

  @override
  State<EcranCollecte> createState() => _EtatEcranCollecte();
}

class _EtatEcranCollecte extends State<EcranCollecte> {
  final GlobalKey<EtatCarteTerrain> _cleCarte = GlobalKey();
  final ScrollController _defilement = ScrollController();
  bool _afficherRequis = false;

  ControleurCollecte get _c => widget.controleur;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.changerLangue(Localizations.localeOf(context).languageCode);
  }

  @override
  void dispose() {
    _defilement.dispose();
    super.dispose();
  }

  Future<void> _terminer() async {
    final t = Textes.of(context);
    final anomalies = await _c.terminer();
    if (!mounted) return;
    if (anomalies.isEmpty) {
      widget.services.file.declencher();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.collecteTerminee)));
      Navigator.of(context).pop();
      return;
    }
    setState(() => _afficherRequis = true);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.anomaliesTitre),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.anomaliesExplication(anomalies.length)),
              const SizedBox(height: 8),
              for (final a in anomalies.take(12))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('• ${_libelle(a.question)}${a.index == null ? '' : ' (${a.index! + 1})'} : ${a.message}'),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.compris))],
      ),
    );
  }

  String _libelle(String nom) {
    final n = _c.definition.parNom[nom];
    final l = n == null ? '' : _c.moteur.texte(n.libelle, n);
    return l.isEmpty ? nom : l;
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final langue = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(_c.definition.titre.dans(langue), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          ListenableBuilder(
            listenable: _c,
            builder: (_, _) => Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: PastilleEtat(etat: _c.etat),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, contraintes) => Column(
            children: [
              // La fenêtre fixe : hors du défilement, hauteur tenue.
              SizedBox(
                key: const Key('fenetre-carte'),
                height: hauteurCarte(contraintes.maxHeight),
                child: CarteTerrain(
                  key: _cleCarte,
                  position: widget.services.position,
                  fondDeCarte: widget.services.fondDeCarte,
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: PanneauQuestions(
                  controleur: _c,
                  position: widget.services.position,
                  photo: widget.services.photo,
                  afficherRequis: _afficherRequis,
                  defilement: _defilement,
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _c,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  _c.modifiable ? t.enregistreAuFurEtAMesure : t.collecteNonModifiable,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (_c.etat == EtatCollecte.brouillon)
                FilledButton.icon(
                  key: const Key('terminer'),
                  icon: const Icon(Icons.check),
                  label: Text(t.terminer),
                  onPressed: _terminer,
                )
              else if (_c.etat == EtatCollecte.terminee)
                OutlinedButton(
                  onPressed: () async {
                    try {
                      await _c.rouvrir();
                    } on Exception catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    }
                  },
                  child: Text(t.rouvrir),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
