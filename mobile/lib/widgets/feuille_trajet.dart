/// La feuille du trajet (F4) : état, réglage de l'intervalle, batterie
/// consommée, tronçons et correction des coupures, export GPX.
///
/// Elle s'ouvre par-dessus l'écran de collecte et se referme : la carte et le
/// panneau des questions restent dessous, tels quels.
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
                '${r.origine == OrigineReglage.formulaire ? t.traceOrigineFormulaire : t.traceOrigineAgent}',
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
                for (var i = 0; i < e.troncons.length; i++)
                  _LigneTroncon(
                    key: ValueKey('troncon-${e.troncons[i].id}'),
                    index: i,
                    troncon: e.troncons[i],
                    points: pointsDuTroncon(e.points, e.troncons[i], fin).toList(),
                    derniere: i == e.troncons.length - 1,
                    modifiable: _c.modifiable,
                    avecQuestions: avecQuestions,
                    deplacer: (decalage) => _geste(() => _c.corrigerCoupure(i, e.troncons[i].fin(fin) + decalage)),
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
    required this.deplacer,
    required this.questions,
  });

  final int index;
  final Troncon troncon;
  final List<PointTrace> points;
  final bool derniere;
  final bool modifiable;
  final bool avecQuestions;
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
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
      ),
    );
  }
}
