/// Le panneau des questions : il se recompose à chaque réponse (pertinence,
/// groupes, répétitions) et défile seul, sous la carte épinglée.
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../appareil/photo.dart';
import '../appareil/position.dart';
import '../collecte/controleur_collecte.dart';
import '../commun/horodatage.dart';
import '../donnees/depot.dart';
import '../l10n/genere/textes.dart';
import '../moteur/definition.dart';
import '../moteur/moteur_formulaire.dart';
import 'messages.dart';

class PanneauQuestions extends StatelessWidget {
  const PanneauQuestions({
    super.key,
    required this.controleur,
    required this.position,
    required this.photo,
    required this.afficherRequis,
    this.defilement,
    this.questionReprise,
    this.indexReprise,
    this.cleReprise,
    this.racines,
    this.masquer = const {},
  });

  /// Les questions à poser : tout le formulaire par défaut ; le seul groupe
  /// `troncon` dans la feuille qui suit une coupure (F4.7).
  final List<NoeudFormulaire>? racines;

  /// Les groupes que ce panneau ne pose pas (le groupe `troncon`, posé à la
  /// coupure, pas dans le fil des questions).
  final Set<String> masquer;

  final ControleurCollecte controleur;
  final SourcePosition position;
  final CapturePhoto photo;

  /// Les réponses requises manquantes ne se signalent qu'après un essai de
  /// « Terminer » : avant, l'agent n'a simplement pas encore répondu.
  final bool afficherRequis;
  final ScrollController? defilement;

  /// La question où reprendre une collecte interrompue : elle porte
  /// [cleReprise], que l'écran suit pour l'amener à l'écran.
  final String? questionReprise;
  final int? indexReprise;
  final GlobalKey? cleReprise;

  Widget _reperer(NoeudFormulaire n, int? index, Widget w) =>
      cleReprise != null && n.nom == questionReprise && index == indexReprise
          ? KeyedSubtree(key: cleReprise, child: w)
          : w;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controleur,
      builder: (context, _) {
        final m = controleur.moteur;
        final t = Textes.of(context);
        final enfants = <Widget>[
          if (m.erreursExpressions.isNotEmpty)
            _Bandeau(texte: t.expressionIllisible, couleur: Theme.of(context).colorScheme.errorContainer),
          for (final liste in m.listesManquantes)
            _Bandeau(texte: t.listeAbsente(liste), couleur: Theme.of(context).colorScheme.tertiaryContainer),
          ..._noeuds(context, racines ?? m.definition.questions, null),
          const SizedBox(height: 96),
        ];
        return ListView(
          key: const Key('panneau-questions'),
          controller: defilement,
          padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
          children: enfants,
        );
      },
    );
  }

  List<Widget> _noeuds(BuildContext context, List<NoeudFormulaire> noeuds, int? index) {
    final m = controleur.moteur;
    final resultat = <Widget>[];
    for (final n in noeuds) {
      if (masquer.contains(n.nom)) continue;
      if (!m.visible(n, index: index)) continue;
      if (n.estRepetition) {
        resultat.add(_reperer(n, null, _Repetition(panneau: this, noeud: n)));
      } else if (n.estGroupe) {
        resultat.add(_Groupe(
          titre: m.texte(n.libelle, n, index: index),
          enfants: _noeuds(context, n.enfants, index),
        ));
      } else {
        resultat.add(_reperer(
          n,
          index,
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Question(
              key: ValueKey('q-${n.nom}-${index ?? ''}'),
              panneau: this,
              noeud: n,
              index: index,
            ),
          ),
        ));
      }
    }
    return resultat;
  }
}

class _Bandeau extends StatelessWidget {
  const _Bandeau({required this.texte, required this.couleur});
  final String texte;
  final Color couleur;
  @override
  Widget build(BuildContext context) => Card(
        color: couleur,
        child: Padding(padding: const EdgeInsets.all(12), child: Text(texte)),
      );
}

class _Groupe extends StatelessWidget {
  const _Groupe({required this.titre, required this.enfants});
  final String titre;
  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) {
    if (enfants.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (titre.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(titre, style: Theme.of(context).textTheme.titleMedium),
              ),
            ...enfants,
          ],
        ),
      ),
    );
  }
}

class _Repetition extends StatelessWidget {
  const _Repetition({required this.panneau, required this.noeud});
  final PanneauQuestions panneau;
  final NoeudFormulaire noeud;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final c = panneau.controleur;
    final titre = c.moteur.texte(noeud.libelle, noeud);
    final instances = c.moteur.instances(noeud.nom);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < instances.length; i++)
          Card(
            key: ValueKey('instance-${instances[i].id}'),
            margin: const EdgeInsets.symmetric(vertical: 6),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(t.instanceNumero(titre, i + 1),
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    if (c.modifiable)
                      IconButton(
                        tooltip: t.retirerInstance,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _retirer(context, i),
                      ),
                  ]),
                  ...panneau._noeuds(context, noeud.enfants, i),
                ],
              ),
            ),
          ),
        if (c.modifiable)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: OutlinedButton.icon(
              key: ValueKey('ajouter-${noeud.nom}'),
              icon: const Icon(Icons.add),
              label: Text(t.ajouterInstance(titre)),
              onPressed: () => c.ajouterInstance(noeud.nom),
            ),
          ),
      ],
    );
  }

  Future<void> _retirer(BuildContext context, int i) async {
    final t = Textes.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(t.confirmerRetrait),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.annuler)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.confirmer)),
        ],
      ),
    );
    if (ok == true) await panneau.controleur.retirerInstance(noeud.nom, i);
  }
}

/// Une question, selon son type.
class Question extends StatelessWidget {
  const Question({super.key, required this.panneau, required this.noeud, this.index});

  final PanneauQuestions panneau;
  final NoeudFormulaire noeud;
  final int? index;

  ControleurCollecte get _c => panneau.controleur;
  MoteurFormulaire get _m => _c.moteur;
  String get _valeur => _m.valeur(noeud.nom, index: index);

  Future<void> _repondre(String? v) => _c.repondre(noeud.nom, v, index: index);

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final libelle = _m.texte(noeud.libelle, noeud, index: index);
    final indice = _m.texte(noeud.indice, noeud, index: index);
    final anomalie = _m.anomalie(noeud, index: index);
    final montrer = anomalie != null &&
        (anomalie.nature != NatureAnomalie.requise || panneau.afficherRequis);
    final theme = Theme.of(context);

    if (noeud.type == TypeNoeud.note) {
      return Text(libelle, style: theme.textTheme.bodyMedium);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: libelle.isEmpty ? noeud.nom : libelle),
            if (noeud.requis)
              TextSpan(
                text: ' *',
                semanticsLabel: t.requise,
                style: TextStyle(color: theme.colorScheme.error),
              ),
          ]),
          style: theme.textTheme.titleSmall,
        ),
        if (indice.isNotEmpty) Text(indice, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        _champ(context),
        if (montrer)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(texteAnomalie(t, anomalie),
                key: ValueKey('anomalie-${noeud.nom}-${index ?? ''}'),
                style: TextStyle(color: theme.colorScheme.error)),
          ),
      ],
    );
  }

  Widget _champ(BuildContext context) {
    final t = Textes.of(context);
    final actif = _c.modifiable;
    switch (noeud.type) {
      case TypeNoeud.texte:
        return ChampTexte(valeur: _valeur, actif: actif, onChanged: _repondre);
      case TypeNoeud.entier:
        return ChampTexte(
            valeur: _valeur,
            actif: actif,
            clavier: const TextInputType.numberWithOptions(signed: true),
            onChanged: _repondre);
      case TypeNoeud.decimal:
        return ChampTexte(
            valeur: _valeur,
            actif: actif,
            clavier: const TextInputType.numberWithOptions(signed: true, decimal: true),
            onChanged: _repondre);
      case TypeNoeud.date:
      case TypeNoeud.dateHeure:
        return _ChampDate(question: this, avecHeure: noeud.type == TypeNoeud.dateHeure);
      case TypeNoeud.choixUnique:
      case TypeNoeud.choixFichier:
        return _ChoixUnique(question: this);
      case TypeNoeud.choixMultiple:
        return _ChoixMultiple(question: this);
      case TypeNoeud.image:
        return _ChampPhoto(question: this);
      case TypeNoeud.geopoint:
        return _ChampPosition(question: this);
      case TypeNoeud.geotrace:
        return _Information(texte: t.trajetDepuisCarte, icone: Icons.route);
      case TypeNoeud.audio:
        return _Information(texte: t.sonEnF5, icone: Icons.mic_none);
      default:
        return Text(_valeur);
    }
  }
}

class _Information extends StatelessWidget {
  const _Information({required this.texte, required this.icone});
  final String texte;
  final IconData icone;
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icone, size: 20, color: Theme.of(context).colorScheme.outline),
        const SizedBox(width: 8),
        Expanded(child: Text(texte, style: Theme.of(context).textTheme.bodySmall)),
      ]);
}

/// Un champ de texte qui garde son curseur pendant que le panneau se
/// recompose autour de lui.
class ChampTexte extends StatefulWidget {
  const ChampTexte({
    super.key,
    required this.valeur,
    required this.onChanged,
    this.actif = true,
    this.clavier,
  });

  final String valeur;
  final bool actif;
  final TextInputType? clavier;
  final ValueChanged<String?> onChanged;

  @override
  State<ChampTexte> createState() => _EtatChampTexte();
}

class _EtatChampTexte extends State<ChampTexte> {
  late final TextEditingController _texte = TextEditingController(text: widget.valeur);
  final FocusNode _focus = FocusNode();

  @override
  void didUpdateWidget(ChampTexte ancien) {
    super.didUpdateWidget(ancien);
    if (!_focus.hasFocus && widget.valeur != _texte.text) _texte.text = widget.valeur;
  }

  @override
  void dispose() {
    _texte.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _texte,
        focusNode: _focus,
        enabled: widget.actif,
        keyboardType: widget.clavier,
        decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
        onChanged: widget.onChanged,
      );
}

class _ChampDate extends StatelessWidget {
  const _ChampDate({required this.question, required this.avecHeure});
  final Question question;
  final bool avecHeure;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final v = question._valeur;
    return Row(children: [
      Expanded(child: Text(v.isEmpty ? '—' : v)),
      TextButton.icon(
        icon: const Icon(Icons.event),
        label: Text(t.choisirDate),
        onPressed: question._c.modifiable ? () => _choisir(context) : null,
      ),
    ]);
  }

  Future<void> _choisir(BuildContext context) async {
    // Les champs de l'heure de Tunis : le sélecteur propose le jour et
    // l'heure de Tunis, même si le téléphone est réglé sur un autre fuseau.
    final tunis = champsTunis(DateTime.now());
    final maintenant = DateTime(tunis.year, tunis.month, tunis.day, tunis.hour, tunis.minute);
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(maintenant.year + 5),
      initialDate: maintenant,
    );
    if (d == null || !context.mounted) return;
    if (!avecHeure) {
      await question._repondre('${d.year.toString().padLeft(4, '0')}-'
          '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
      return;
    }
    final h = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(maintenant));
    if (h == null) return;
    // L'heure saisie est une heure de Tunis : l'instant enregistré ne dépend
    // pas du fuseau du téléphone (règle d'or 1.3).
    await question._repondre(instantTunis(instantDepuisHeureTunis(d.year, d.month, d.day, h.hour, h.minute)));
  }
}

class _LigneChoix extends StatelessWidget {
  const _LigneChoix({
    super.key,
    required this.libelle,
    required this.choisi,
    required this.multiple,
    required this.onTap,
  });
  final String libelle;
  final bool choisi;
  final bool multiple;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final icone = multiple
        ? (choisi ? Icons.check_box : Icons.check_box_outline_blank)
        : (choisi ? Icons.radio_button_checked : Icons.radio_button_unchecked);
    return Semantics(
      selected: choisi,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Icon(icone, color: choisi ? Theme.of(context).colorScheme.primary : null),
            const SizedBox(width: 12),
            Expanded(child: Text(libelle)),
          ]),
        ),
      ),
    );
  }
}

/// Au-delà de ce nombre de choix, la liste s'ouvre dans une feuille avec
/// recherche : 24 gouvernorats en ligne noieraient le panneau.
const int choixEnLigneMax = 6;

class _ChoixUnique extends StatelessWidget {
  const _ChoixUnique({required this.question});
  final Question question;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final m = question._m;
    final n = question.noeud;
    final choix = m.choix(n, index: question.index);
    final v = question._valeur;
    final actif = question._c.modifiable;
    if (choix.isEmpty) return Text(t.aucunChoix, style: Theme.of(context).textTheme.bodySmall);
    final liste = _liste(context, t, m, n, choix, v, actif);
    // « Autre » sur une liste servie ouvre une saisie hors liste
    // (`DEFINITION_FORMULAIRE.md` § 4) : l'engin vu sur le terrain n'est
    // pas perdu.
    if (n.type != TypeNoeud.choixFichier || v != choixAutre) return liste;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      liste,
      const SizedBox(height: 4),
      Text(t.precisezAutre, style: Theme.of(context).textTheme.bodySmall),
      ChampTexte(
        key: ValueKey('autre-${n.nom}-${question.index ?? ''}'),
        valeur: m.precisionAutre(n.nom, index: question.index),
        actif: actif,
        onChanged: (s) => question._c.preciserAutre(n.nom, s, index: question.index),
      ),
    ]);
  }

  Widget _liste(BuildContext context, Textes t, MoteurFormulaire m, NoeudFormulaire n, List<Choix> choix,
      String v, bool actif) {
    if (choix.length <= choixEnLigneMax) {
      return Column(children: [
        for (final c in choix)
          _LigneChoix(
            key: ValueKey('choix-${n.nom}-${question.index ?? ''}-${c.nom}'),
            libelle: c.libelle.dans(m.langue),
            choisi: c.nom == v,
            multiple: false,
            onTap: actif ? () => question._repondre(c.nom == v ? null : c.nom) : null,
          ),
      ]);
    }
    return OutlinedButton(
      key: ValueKey('ouvrir-${n.nom}-${question.index ?? ''}'),
      onPressed: actif ? () => _ouvrir(context, choix) : null,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(v.isEmpty ? t.choisir : m.libelleChoix(n, v, index: question.index)),
      ),
    );
  }

  Future<void> _ouvrir(BuildContext context, List<Choix> choix) async {
    final langue = question._m.langue;
    final pris = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FeuilleChoix(choix: choix, langue: langue, valeur: question._valeur),
    );
    if (pris != null) await question._repondre(pris);
  }
}

class _FeuilleChoix extends StatefulWidget {
  const _FeuilleChoix({required this.choix, required this.langue, required this.valeur});
  final List<Choix> choix;
  final String langue;
  final String valeur;
  @override
  State<_FeuilleChoix> createState() => _EtatFeuilleChoix();
}

class _EtatFeuilleChoix extends State<_FeuilleChoix> {
  String _filtre = '';

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final f = _filtre.toLowerCase();
    final retenus = [
      for (final c in widget.choix)
        if (f.isEmpty || c.libelle.dans(widget.langue).toLowerCase().contains(f)) c,
    ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: t.rechercher),
              onChanged: (s) => setState(() => _filtre = s),
            ),
          ),
          Expanded(
            child: ListView(children: [
              for (final c in retenus)
                ListTile(
                  title: Text(c.libelle.dans(widget.langue)),
                  selected: c.nom == widget.valeur,
                  onTap: () => Navigator.pop(context, c.nom),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ChoixMultiple extends StatelessWidget {
  const _ChoixMultiple({required this.question});
  final Question question;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final m = question._m;
    final n = question.noeud;
    final choix = m.choix(n, index: question.index);
    if (choix.isEmpty) return Text(t.aucunChoix, style: Theme.of(context).textTheme.bodySmall);
    final pris = question._valeur.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    return Column(children: [
      for (final c in choix)
        _LigneChoix(
          key: ValueKey('choix-${n.nom}-${question.index ?? ''}-${c.nom}'),
          libelle: c.libelle.dans(m.langue),
          choisi: pris.contains(c.nom),
          multiple: true,
          onTap: question._c.modifiable
              ? () {
                  final nouveau = [...pris];
                  if (!nouveau.remove(c.nom)) nouveau.add(c.nom);
                  // L'ordre de la liste, comme ODK : la valeur ne dépend pas
                  // de l'ordre des touches.
                  final ordre = [for (final x in choix) if (nouveau.contains(x.nom)) x.nom];
                  question._repondre(ordre.isEmpty ? null : ordre.join(' '));
                }
              : null,
        ),
    ]);
  }
}

class _ChampPhoto extends StatelessWidget {
  const _ChampPhoto({required this.question});
  final Question question;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final v = question._valeur;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (v.isNotEmpty)
        FutureBuilder<String?>(
          future: question._c.cheminMedia(v),
          builder: (context, s) {
            final chemin = s.data;
            if (chemin == null) return Text(t.photoEnregistree);
            return ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(File(chemin), height: 120, fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Text(t.photoEnregistree)),
            );
          },
        ),
      OutlinedButton.icon(
        key: ValueKey('photo-${question.noeud.nom}-${question.index ?? ''}'),
        icon: const Icon(Icons.photo_camera),
        label: Text(v.isEmpty ? t.prendrePhoto : t.reprendrePhoto),
        onPressed: question._c.modifiable ? () => _prendre(context) : null,
      ),
    ]);
  }

  Future<void> _prendre(BuildContext context) async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    try {
      await question._c.prendrePhoto(question.panneau.photo, question.noeud.nom, index: question.index);
    } on CollecteInterdite catch (e) {
      messager.showSnackBar(SnackBar(content: Text(texteInterdiction(t, e))));
    }
  }
}

class _ChampPosition extends StatelessWidget {
  const _ChampPosition({required this.question});
  final Question question;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final v = question._valeur;
    final termes = v.split(' ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (v.isNotEmpty)
        Text([
          '${termes[0]}, ${termes.length > 1 ? termes[1] : ''}',
          if (termes.length > 3) t.precisionMetres(termes[3]),
        ].join(' · ')),
      OutlinedButton.icon(
        key: ValueKey('position-${question.noeud.nom}-${question.index ?? ''}'),
        icon: const Icon(Icons.place),
        label: Text(t.prendrePosition),
        onPressed: question._c.modifiable ? () => _poser(context) : null,
      ),
    ]);
  }

  Future<void> _poser(BuildContext context) async {
    final t = Textes.of(context);
    final messager = ScaffoldMessenger.of(context);
    final p = await question.panneau.position.derniere();
    if (p == null) {
      messager.showSnackBar(SnackBar(content: Text(t.positionIndisponible)));
      return;
    }
    await question._repondre(p.enReponse());
  }
}
