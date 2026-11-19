/// La feuille du trajet (F4) : état, réglage de l'intervalle, batterie
/// consommée, tronçons et correction des coupures, export GPX.
///
/// Elle s'ouvre par-dessus le panneau des questions, sous la fenêtre de la
/// carte, qui reste visible : une coupure se déplace au curseur (ou point par
/// point) et la carte montre où elle tombe (F4.7). Sur une tournée de deux
/// heures à 5 s, plus d'un millier de points : des boutons « un point » seuls
/// ne suffiraient pas.
library;

import 'package:material_ui/material_ui.dart';

import '../collecte/controleur_collecte.dart';
import '../l10n/genere/textes.dart';
import '../trace/decoupage.dart';
import '../trace/point_trace.dart';
import '../trace/reglage_trace.dart';
import 'messages.dart';

class FeuilleTrajet extends StatefulWidget {
  const FeuilleTrajet({super.key, required this.controleur, required this.exporterGpx, required this.questionsTroncon});

  final ControleurCollecte controleur;
  final Future<void> Function() exporterGpx;
  final Future<void> Function(Troncon) questionsTroncon;

  @override
  State<FeuilleTrajet> createState() => _EtatFeuilleTrajet();
}

class _EtatFeuilleTrajet extends State<FeuilleTrajet> {
  /// La valeur du curseur pendant qu'il glisse ; écrite au lâcher.
  double? _glisse;

  /// La coupure en cours de déplacement (indice du tronçon qu'elle finit) et
  /// sa valeur, tant que le curseur glisse.
  int? _coupureGlissee;
  double? _valeurCoupure;

  ControleurCollecte get _c => widget.controleur;

  Future<void> _geste(Future<void> Function() f) async {
    try {
      await f();
    } on Object catch (e) {
      if (!mounted) return;
      final texte = texteRefusTerrain(Textes.of(context), e);
      if (texte == null) rethrow;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _c.trace;
    if (e == null) return const SizedBox.shrink();
    final t = Textes.of(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_c, e]),
      builder: (context, _) {
        final r = e.reglage;
        final secondes = r.mode == ModeIntervalle.secondes;
        final valeur = _glisse ?? (secondes ? r.intervalleS : r.distanceM).toDouble();
        final min = (secondes ? intervalleMinS : distanceMinM).toDouble();
        final max = (secondes ? intervalleMaxS : distanceMaxM).toDouble();
        final fin = e.dernierRang;
        final avecQuestions = _c.definition.troncon != null;
        // Une colonne dans un défilement, pas une ListView paresseuse : la
        // feuille est courte, et une ligne hors de l'écran (l'export GPX sur
        // un petit téléphone) doit exister pour le lecteur d'écran.
        return SingleChildScrollView(
          key: const Key('feuille-trajet'),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t.traceTitre, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(switch (e.etat) {
                null => t.traceAucun,
                'en_cours' => t.traceEtatEnCours,
                'en_pause' => t.traceEtatPause,
                _ => t.traceEtatArrete,
              }),
              if (e.etat != null)
                Text(t.traceResume(e.pointsFiables.length, (e.longueurTotaleM / 1000).toStringAsFixed(2))),
              if (e.nombreEcartes > 0) Text(t.traceEcartes(e.nombreEcartes), style: theme.textTheme.bodySmall),
              const Divider(height: 24),
              Text(t.traceIntervalle, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<ModeIntervalle>(
                key: const Key('reglage-mode'),
                segments: [
                  ButtonSegment(value: ModeIntervalle.secondes, label: Text(t.traceModeSecondes)),
                  ButtonSegment(value: ModeIntervalle.metres, label: Text(t.traceModeMetres)),
                ],
                selected: {r.mode},
                onSelectionChanged: _c.modifiable
                    ? (choix) => _geste(() => e.changerReglage(r.choisi(mode: choix.first)))
                    : null,
              ),
              Slider(
                key: const Key('reglage-valeur'),
                value: valeur.clamp(min, max),
                min: min,
                max: max,
                divisions: (max - min).round(),
                label: valeur.round().toString(),
                onChanged: _c.modifiable ? (v) => setState(() => _glisse = v) : null,
                onChangeEnd: _c.modifiable
                    ? (v) {
                        setState(() => _glisse = null);
                        _geste(
                          () => e.changerReglage(
                            secondes ? r.choisi(intervalleS: v.round()) : r.choisi(distanceM: v.round()),
                          ),
                        );
                      }
                    : null,
              ),
              Text(
                '${secondes ? t.traceValeurSecondes(valeur.round()) : t.traceValeurMetres(valeur.round())} · '
                '${switch (r.origine) {
                  OrigineReglage.formulaire => t.traceOrigineFormulaire,
                  OrigineReglage.defaut => t.traceOrigineDefaut,
                  OrigineReglage.agent => t.traceOrigineAgent,
                }}',
                style: theme.textTheme.bodySmall,
              ),
              const Divider(height: 24),
              FutureBuilder<int?>(
                future: e.batterieConsommee(),
                builder: (context, s) => Text(
                  s.data == null ? t.traceBatterieNonMesuree : t.traceBatterie(s.data!),
                  key: const Key('trace-batterie'),
                ),
              ),
              if (e.troncons.isNotEmpty) ...[
                const Divider(height: 24),
                Text(t.traceTroncons, style: theme.textTheme.titleMedium),
                if (e.troncons.length > 1) Text(t.traceCoupureSurCarte, style: theme.textTheme.bodySmall),
                for (var i = 0; i < e.troncons.length; i++)
                  _LigneTroncon(
                    key: ValueKey('troncon-${e.troncons[i].id}'),
                    index: i,
                    troncon: e.troncons[i],
                    points: pointsDuTroncon(e.points, e.troncons[i], fin).toList(),
                    derniere: i == e.troncons.length - 1,
                    modifiable: _c.modifiable,
                    avecQuestions: avecQuestions,
                    // Bornes de la coupure : le tronçon garde au moins un
                    // point, le suivant aussi (sauf le dernier, ouvert).
                    finMin: e.troncons[i].rangDebut,
                    finMax: i == e.troncons.length - 1
                        ? fin
                        : (e.troncons[i + 1].ouvert ? fin : e.troncons[i + 1].rangFin! - 1),
                    finGlissee: _coupureGlissee == i ? _valeurCoupure : null,
                    glisser: (v) {
                      setState(() {
                        _coupureGlissee = i;
                        _valeurCoupure = v;
                      });
                      e.surligner(v.round());
                    },
                    lacher: (v) {
                      setState(() {
                        _coupureGlissee = null;
                        _valeurCoupure = null;
                      });
                      _geste(() => _c.corrigerCoupure(i, v.round()));
                    },
                    deplacer: (decalage) => _geste(() async {
                      final nouvelle = e.troncons[i].fin(fin) + decalage;
                      await _c.corrigerCoupure(i, nouvelle);
                      e.surligner(nouvelle);
                    }),
                    questions: () => widget.questionsTroncon(e.troncons[i]),
                  ),
              ],
              const Divider(height: 24),
              FilledButton.tonalIcon(
                key: const Key('exporter-gpx'),
                icon: const Icon(Icons.download),
                label: Text(t.traceExporterGpx),
                onPressed: e.points.isEmpty ? null : widget.exporterGpx,
              ),
              const SizedBox(height: 12),
              Text(t.traceFondHorsLigne, style: theme.textTheme.bodySmall),
            ],
          ),
        );
      },
    );
  }
}

class _LigneTroncon extends StatelessWidget {
  const _LigneTroncon({
    super.key,
    required this.index,
    required this.troncon,
    required this.points,
    required this.derniere,
    required this.modifiable,
    required this.avecQuestions,
    required this.finMin,
    required this.finMax,
    required this.finGlissee,
    required this.glisser,
    required this.lacher,
    required this.deplacer,
    required this.questions,
  });

  final int index;
  final Troncon troncon;
  final List<PointTrace> points;
  final bool derniere;
  final bool modifiable;
  final bool avecQuestions;
  final int finMin;
  final int finMax;
  final double? finGlissee;
  final void Function(double) glisser;
  final void Function(double) lacher;
  final void Function(int decalage) deplacer;
  final VoidCallback questions;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final fiables = points.where((p) => !p.ecarte).length;
    final detail = [
      t.traceTronconDetail(fiables, (longueurM(points) / 1000).toStringAsFixed(2)),
      if (avecQuestions) troncon.reponses == null ? t.traceARenseigner : t.traceRenseigne,
    ].join(' · ');
    final fin = troncon.rangFin;
    final ligne = Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.traceTroncon(troncon.rang), style: Theme.of(context).textTheme.titleSmall),
                Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (avecQuestions)
            IconButton(
              key: ValueKey('troncon-questions-$index'),
              tooltip: t.traceQuestionsTroncon(troncon.rang),
              icon: const Icon(Icons.edit_note),
              onPressed: modifiable ? questions : null,
            ),
          // La coupure qui suit ce tronçon : la fin recule ou avance d'un point.
          if (!derniere) ...[
            IconButton(
              key: ValueKey('coupure-$index-tot'),
              tooltip: t.traceCoupurePlusTot(troncon.rang),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: modifiable ? () => deplacer(-1) : null,
            ),
            IconButton(
              key: ValueKey('coupure-$index-tard'),
              tooltip: t.traceCoupurePlusTard(troncon.rang),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: modifiable ? () => deplacer(1) : null,
            ),
          ],
        ],
      );
    // Le curseur de la coupure : du premier point du tronçon au dernier que
    // le suivant peut lui céder ; la carte montre le point pendant le geste.
    final curseur = !derniere && fin != null && finMax > finMin;
    // Bornée seulement quand le curseur existe : le dernier tronçon, vide
    // juste après une coupure, a un début au-delà du dernier point.
    final valeur = curseur
        ? (finGlissee ?? fin.toDouble()).clamp(finMin.toDouble(), finMax.toDouble())
        : finMin.toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ligne,
          if (curseur)
            Slider(
              key: ValueKey('coupure-$index-curseur'),
              value: valeur.toDouble(),
              min: finMin.toDouble(),
              max: finMax.toDouble(),
              divisions: finMax - finMin,
              label: t.traceCoupureCurseur(troncon.rang, valeur.round()),
              semanticFormatterCallback: (v) => t.traceCoupureCurseur(troncon.rang, v.round()),
              onChanged: modifiable ? glisser : null,
              onChangeEnd: modifiable ? lacher : null,
            ),
        ],
      ),
    );
  }
}
