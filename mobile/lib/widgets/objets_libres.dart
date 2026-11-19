/// Les objets libres à l'écran (F5) : le choix de la nature, la note, la
/// feuille du son, et la fiche des objets de la collecte.
///
/// Toutes ces feuilles s'ouvrent **sous la fenêtre de la carte**, qui reste
/// visible et vivante au-dessus : l'agent ne quitte pas la collecte, la trace
/// continue, et l'objet pris apparaît sur la carte à sa position.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../appareil/capture_objets.dart';
import '../collecte/controleur_collecte.dart';
import '../commun/horodatage.dart';
import '../l10n/genere/textes.dart';
import '../objets/objet_libre.dart';

IconData iconeObjet(NatureObjet n) => switch (n) {
      NatureObjet.note => Icons.sticky_note_2,
      NatureObjet.son => Icons.mic,
      NatureObjet.photo => Icons.photo_camera,
      NatureObjet.video => Icons.videocam,
    };

String libelleObjet(Textes t, NatureObjet n) => switch (n) {
      NatureObjet.note => t.objetNote,
      NatureObjet.son => t.objetSon,
      NatureObjet.photo => t.objetPhoto,
      NatureObjet.video => t.objetVideo,
    };

/// L'heure de Tunis d'un instant avec décalage (`HH:mm`) ; l'instant tel
/// qu'écrit s'il est illisible.
String heureTunis(String instant) {
  final d = DateTime.tryParse(instant);
  if (d == null) return instant;
  final c = champsTunis(d);
  return '${c.hour.toString().padLeft(2, '0')}:${c.minute.toString().padLeft(2, '0')}';
}

/// Le choix de la nature : note, son, photo, vidéo.
class FeuilleChoixObjet extends StatelessWidget {
  const FeuilleChoixObjet({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Text(t.objetChoisir, style: Theme.of(context).textTheme.titleMedium),
          ),
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final n in NatureObjet.values)
                SizedBox(
                  width: 72,
                  child: InkWell(
                    key: Key('objet-${n.name}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => Navigator.of(context).pop(n),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(children: [
                        Icon(iconeObjet(n), size: 30),
                        const SizedBox(height: 4),
                        Text(libelleObjet(t, n), textAlign: TextAlign.center, maxLines: 2),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// La note écrite : 2 000 caractères au plus, compteur visible.
class DialogueNote extends StatefulWidget {
  const DialogueNote({super.key, required this.maxCaracteres, this.texteInitial});
  final int maxCaracteres;

  /// Le texte déjà saisi, rendu quand la note a été refusée (vide, trop
  /// longue) : l'agent le corrige, il ne le retape pas.
  final String? texteInitial;

  @override
  State<DialogueNote> createState() => _EtatDialogueNote();
}

class _EtatDialogueNote extends State<DialogueNote> {
  late final TextEditingController _texte = TextEditingController(text: widget.texteInitial);

  @override
  void dispose() {
    _texte.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    return AlertDialog(
      title: Text(t.objetNote),
      content: TextField(
        key: const Key('objet-note-texte'),
        controller: _texte,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        maxLength: widget.maxCaracteres,
        decoration: InputDecoration(hintText: t.objetNoteAide),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.annuler)),
        FilledButton(
          key: const Key('objet-note-garder'),
          onPressed: () => Navigator.pop(context, _texte.text),
          child: Text(t.objetGarder),
        ),
      ],
    );
  }
}

/// Le son : l'enregistrement commence à l'ouverture, le compteur tourne, et
/// il s'arrête seul au plafond (l'appareil le tient aussi). La feuille rend
/// l'objet gardé, `null` si l'agent a annulé, ou l'erreur à dire.
class FeuilleSon extends StatefulWidget {
  const FeuilleSon({super.key, required this.controleur, required this.son, required this.prise});
  final ControleurCollecte controleur;
  final EnregistreurSon son;
  final PriseObjet prise;

  @override
  State<FeuilleSon> createState() => _EtatFeuilleSon();
}

class _EtatFeuilleSon extends State<FeuilleSon> {
  final Stopwatch _chrono = Stopwatch();
  Timer? _minuterie;
  bool _enCours = false;
  bool _fini = false;

  Duration get _max => widget.controleur.plafondsObjets.sonDuree;

  @override
  void initState() {
    super.initState();
    _commencer();
  }

  Future<void> _commencer() async {
    try {
      await widget.controleur.commencerSon(widget.son, widget.prise);
    } on Object catch (e) {
      _fini = true;
      _sortir(e);
      return;
    }
    // La feuille a pu être fermée pendant que le micro démarrait : il ne
    // tourne jamais sans rien à l'écran.
    if (!mounted || _fini) {
      unawaited(widget.controleur.abandonnerSon(widget.son));
      return;
    }
    _chrono.start();
    setState(() => _enCours = true);
    _minuterie = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {});
      if (_chrono.elapsed >= _max) _arreter();
    });
  }

  Future<void> _arreter() async {
    if (_fini) return;
    _fini = true;
    _minuterie?.cancel();
    _chrono.stop();
    try {
      _sortir(await widget.controleur.terminerSon(widget.son, widget.prise));
    } on Object catch (e) {
      _sortir(e);
    }
  }

  Future<void> _annuler() async {
    if (_fini) return;
    _fini = true;
    _minuterie?.cancel();
    await widget.controleur.abandonnerSon(widget.son);
    _sortir(null);
  }

  void _sortir(Object? resultat) {
    if (mounted) Navigator.of(context).pop(resultat);
  }

  @override
  void dispose() {
    _minuterie?.cancel();
    // Fermée sans « Arrêter » ni « Annuler » (la feuille retirée par
    // l'écran) : le micro s'arrête et le fichier part. Sans cela, le
    // MediaRecorder tournerait jusqu'à 120 s sans rien à l'écran.
    if (!_fini) {
      _fini = true;
      unawaited(widget.controleur.abandonnerSon(widget.son));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final s = _chrono.elapsed.inSeconds.clamp(0, _max.inSeconds);
    // Le retour d'Android ferme la feuille malgré `isDismissible: false` : il
    // vaut « Annuler », le micro s'arrête et le fichier part.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (aFerme, _) {
        if (!aFerme) _annuler();
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Icon(Icons.mic, color: _enCours ? Theme.of(context).colorScheme.error : null),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(t.objetSonEnCours(s, _max.inSeconds),
                      key: const Key('objet-son-compteur'), style: Theme.of(context).textTheme.titleMedium),
                ),
              ]),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _max.inMilliseconds == 0 ? 0 : s / _max.inSeconds),
              const SizedBox(height: 12),
              // Sur un petit écran, ou en arabe, les deux boutons passent l'un sous
              // l'autre plutôt que de déborder.
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                overflowSpacing: 4,
                children: [
                  TextButton(key: const Key('objet-son-annuler'), onPressed: _annuler, child: Text(t.annuler)),
                  FilledButton.icon(
                    key: const Key('objet-son-arreter'),
                    icon: const Icon(Icons.stop),
                    label: Text(t.objetSonArreter),
                    onPressed: _enCours ? _arreter : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La fiche des objets libres de la collecte (F5.4) : chacun avec son heure,
/// son tronçon, sa position ou son absence. Un appui montre l'objet sur la
/// carte ; tant que la collecte est un brouillon, un objet pris par erreur se
/// retire.
class FicheObjetsLibres extends StatelessWidget {
  const FicheObjetsLibres({super.key, required this.controleur, required this.montrer});
  final ControleurCollecte controleur;
  final void Function(ObjetLibre o) montrer;

  Future<void> _retirer(BuildContext context, ObjetLibre o) async {
    final t = Textes.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(t.objetRetirerConfirmer),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.annuler)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.objetRetirer)),
        ],
      ),
    );
    if (ok == true) await controleur.retirerObjetLibre(o.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    return ValueListenableBuilder<List<ObjetLibre>>(
      valueListenable: controleur.objetsLibres,
      builder: (context, objets, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
            child: Text(t.objetsTitre, style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
            child: Text(t.objetsRattachementApres, style: Theme.of(context).textTheme.bodySmall),
          ),
          Flexible(
            child: objets.isEmpty
                ? Padding(padding: const EdgeInsets.all(16), child: Text(t.objetsAucun))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final o in objets)
                        ListTile(
                          key: Key('fiche-objet-${o.id}'),
                          leading: Icon(iconeObjet(o.nature)),
                          title: Text(
                            o.texte ?? libelleObjet(t, o.nature),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text([
                            heureTunis(o.horodatage),
                            if (controleur.rangTronconObjet(o) case final r?) t.objetTroncon(r),
                            if (o.dureeS != null) t.objetDuree(o.dureeS!.round()),
                            if (o.position == null) t.objetSansPosition,
                          ].join(' · ')),
                          onTap: o.position == null ? null : () => montrer(o),
                          trailing: controleur.modifiable
                              ? IconButton(
                                  key: Key('retirer-objet-${o.id}'),
                                  tooltip: t.objetRetirer,
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => _retirer(context, o),
                                )
                              : null,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
