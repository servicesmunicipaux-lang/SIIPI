/// Évaluation d'une expression XLSForm, écrite pour l'application.
///
/// Les règles de conversion et de comparaison sont celles de XPath 1.0, que
/// suivent ODK et Kobo : une valeur vide n'est pas un zéro (`number('')` vaut
/// NaN, et NaN n'est égal à rien), ce qui tient la règle d'or 1.1 jusque dans
/// les calculs du formulaire. Les fonctions sont celles du sous-ensemble arrêté
/// (cadrage F0 § 3.6, `DEFINITION_FORMULAIRE.md` § 6), plus `count`, demandée
/// pour F3 ; toute autre est refusée en la nommant.
library;

import 'analyseur.dart';
import 'erreurs.dart';

/// Une valeur au sens de XPath.
sealed class ValeurX {
  const ValeurX();
}

class Texte extends ValeurX {
  const Texte(this.valeur);
  final String valeur;
  @override
  String toString() => 'Texte($valeur)';
}

class Nombre extends ValeurX {
  const Nombre(this.valeur);
  final double valeur;
  @override
  String toString() => 'Nombre($valeur)';
}

class Booleen extends ValeurX {
  const Booleen(this.valeur);
  final bool valeur;
  @override
  String toString() => 'Booleen($valeur)';
}

/// Un ensemble de nœuds : les valeurs d'une question d'un groupe répété vue
/// depuis l'extérieur de la répétition (une valeur par instance), ou les
/// instances d'une répétition.
class Ensemble extends ValeurX {
  const Ensemble(this.valeurs);
  final List<String> valeurs;
  @override
  String toString() => 'Ensemble($valeurs)';
}

/// Ce que l'évaluateur demande au formulaire en cours de saisie.
abstract interface class ContexteEvaluation {
  /// `${nom}` : la valeur de la question, vue depuis le nœud évalué.
  ValeurX reference(String nom);

  /// `.` : la valeur du nœud évalué (contrainte, `once`).
  String valeurCourante();

  /// `position(..)` : le rang (1, 2, 3…) de l'instance de répétition courante.
  int? positionRepetition();

  /// Un nom nu : une colonne de la ligne de liste en cours de filtrage.
  ValeurX colonne(String nom);

  /// `pulldata(fichier, colonne rendue, colonne clé, valeur)`.
  String pulldata(
      String fichier, String colonneRendue, String colonneCle, String valeur);

  /// `jr:choice-name(valeur, '${question}')`.
  String nomChoix(String valeur, String question);

  /// `now()` : l'instant présent, avec son décalage.
  String maintenant();
}

// ---------------------------------------------------------------------------
// Conversions
// ---------------------------------------------------------------------------

String enTexte(ValeurX v) => switch (v) {
      Texte(:final valeur) => valeur,
      Nombre(:final valeur) => nombreEnTexte(valeur),
      Booleen(:final valeur) => valeur ? 'true' : 'false',
      Ensemble(:final valeurs) => valeurs.isEmpty ? '' : valeurs.first,
    };

String nombreEnTexte(double n) {
  if (n.isNaN) return 'NaN';
  if (n.isInfinite) return n > 0 ? 'Infinity' : '-Infinity';
  if (n == n.truncateToDouble() && n.abs() < 1e15) {
    return n.toInt().toString();
  }
  return n.toString();
}

double texteEnNombre(String s) {
  final t = s.trim();
  if (t.isEmpty) return double.nan;
  // XPath ne lit ni exposant ni signe « + » ; un nombre saisi par un agent
  // n'en porte pas.
  if (!RegExp(r'^-?(\d+(\.\d*)?|\.\d+)$').hasMatch(t)) return double.nan;
  return double.parse(t);
}

double enNombre(ValeurX v) => switch (v) {
      Texte(:final valeur) => texteEnNombre(valeur),
      Nombre(:final valeur) => valeur,
      Booleen(:final valeur) => valeur ? 1 : 0,
      Ensemble(:final valeurs) =>
        valeurs.isEmpty ? double.nan : texteEnNombre(valeurs.first),
    };

bool enBooleen(ValeurX v) => switch (v) {
      Texte(:final valeur) => valeur.isNotEmpty,
      Nombre(:final valeur) => !valeur.isNaN && valeur != 0,
      Booleen(:final valeur) => valeur,
      Ensemble(:final valeurs) => valeurs.isNotEmpty,
    };

final RegExp _date = RegExp(r'^\d{4}-\d{2}-\d{2}($|T)');

/// Pour `<`, `>` : une date ou un instant se compare comme un nombre de jours,
/// comme le fait ODK ; tout autre texte se lit en nombre.
double _pourRelation(String s) {
  if (_date.hasMatch(s.trim())) {
    final d = DateTime.tryParse(s.trim());
    if (d != null) {
      return d.toUtc().millisecondsSinceEpoch / Duration.millisecondsPerDay;
    }
  }
  return texteEnNombre(s);
}

// ---------------------------------------------------------------------------
// Évaluation
// ---------------------------------------------------------------------------

ValeurX evaluer(String source, ContexteEvaluation contexte) =>
    _Evaluation(source, contexte).evaluer(analyser(source));

bool evaluerBooleen(String source, ContexteEvaluation contexte) =>
    enBooleen(evaluer(source, contexte));

String evaluerTexte(String source, ContexteEvaluation contexte) =>
    enTexte(evaluer(source, contexte));

/// Les fonctions lues ; le contrôle du serveur porte la même liste.
const Set<String> fonctionsLues = {
  'selected',
  'if',
  'concat',
  'coalesce',
  'sum',
  'count',
  'regex',
  'position',
  'once',
  'now',
  'pulldata',
  'jr:choice-name',
  'not',
  'true',
  'false',
};

class _Evaluation {
  _Evaluation(this.source, this.contexte);

  final String source;
  final ContexteEvaluation contexte;

  ValeurX evaluer(Noeud n) => switch (n) {
        Litteral(:final valeur) =>
          valeur is double ? Nombre(valeur) : Texte(valeur as String),
        Reference(:final nom) => contexte.reference(nom),
        Courant() => Texte(contexte.valeurCourante()),
        Parent() => throw ErreurExpression(
            '« .. » ne se lit que dans position(..)', source),
        NomNu(:final nom) => contexte.colonne(nom),
        Oppose(:final operande) => Nombre(-enNombre(evaluer(operande))),
        Binaire() => _binaire(n),
        Appel() => _appel(n),
      };

  ValeurX _binaire(Binaire b) {
    switch (b.operateur) {
      case 'or':
        return Booleen(enBooleen(evaluer(b.gauche)) || enBooleen(evaluer(b.droite)));
      case 'and':
        return Booleen(enBooleen(evaluer(b.gauche)) && enBooleen(evaluer(b.droite)));
    }
    final g = evaluer(b.gauche);
    final d = evaluer(b.droite);
    switch (b.operateur) {
      case '=':
        return Booleen(_egal(g, d));
      case '!=':
        return Booleen(_different(g, d));
      case '<':
      case '<=':
      case '>':
      case '>=':
        return Booleen(_relation(b.operateur, g, d));
      case '+':
        return Nombre(enNombre(g) + enNombre(d));
      case '-':
        return Nombre(enNombre(g) - enNombre(d));
      case '*':
        return Nombre(enNombre(g) * enNombre(d));
      case 'div':
        return Nombre(enNombre(g) / enNombre(d));
      case 'mod':
        final x = enNombre(g), y = enNombre(d);
        return Nombre(y == 0 ? double.nan : x.remainder(y));
    }
    throw ErreurExpression('opérateur ${b.operateur} non lu', source);
  }

  bool _comparerScalaires(ValeurX g, ValeurX d, bool Function(int) test) {
    if (g is Booleen || d is Booleen) {
      final a = enBooleen(g), b = enBooleen(d);
      return test(a == b ? 0 : 1);
    }
    if (g is Nombre || d is Nombre) {
      final a = enNombre(g), b = enNombre(d);
      if (a.isNaN || b.isNaN) return test(1);
      return test(a == b ? 0 : 1);
    }
    return test(enTexte(g) == enTexte(d) ? 0 : 1);
  }

  bool _egal(ValeurX g, ValeurX d) => _existe(g, d, (a, b) => _comparerScalaires(a, b, (r) => r == 0));

  bool _different(ValeurX g, ValeurX d) =>
      _existe(g, d, (a, b) => _comparerScalaires(a, b, (r) => r != 0));

  /// XPath compare un ensemble à une valeur en cherchant un nœud qui satisfait
  /// la comparaison ; un ensemble vide ne satisfait rien.
  bool _existe(ValeurX g, ValeurX d, bool Function(ValeurX, ValeurX) test) {
    if (g is Ensemble && d is Booleen) return test(Booleen(enBooleen(g)), d);
    if (d is Ensemble && g is Booleen) return test(g, Booleen(enBooleen(d)));
    if (g is Ensemble) {
      return g.valeurs.any((v) => _existe(Texte(v), d, test));
    }
    if (d is Ensemble) {
      return d.valeurs.any((v) => _existe(g, Texte(v), test));
    }
    return test(g, d);
  }

  bool _relation(String op, ValeurX g, ValeurX d) {
    bool comparer(double a, double b) => switch (op) {
          '<' => a < b,
          '<=' => a <= b,
          '>' => a > b,
          _ => a >= b,
        };
    double lire(ValeurX v) => v is Texte ? _pourRelation(v.valeur) : enNombre(v);
    if (g is Ensemble) {
      return g.valeurs.any((v) => _relation(op, Texte(v), d));
    }
    if (d is Ensemble) {
      return d.valeurs.any((v) => _relation(op, g, Texte(v)));
    }
    final a = lire(g), b = lire(d);
    if (a.isNaN || b.isNaN) return false;
    return comparer(a, b);
  }

  void _arite(Appel a, int min, [int? max]) {
    final n = a.arguments.length;
    if (n < min || n > (max ?? min)) {
      final attendu = max == null || max == min ? '$min' : '$min à $max';
      throw ErreurExpression(
          '${a.fonction}() attend $attendu argument(s), $n donné(s)', source);
    }
  }

  ValeurX _appel(Appel a) {
    final args = a.arguments;
    switch (a.fonction) {
      case 'true':
        _arite(a, 0);
        return const Booleen(true);
      case 'false':
        _arite(a, 0);
        return const Booleen(false);
      case 'not':
        _arite(a, 1);
        return Booleen(!enBooleen(evaluer(args[0])));
      case 'if':
        _arite(a, 3);
        // Paresseuse : la branche non prise n'est pas évaluée (un pulldata
        // sur une valeur absente ne doit pas faire échouer le calcul).
        return enBooleen(evaluer(args[0])) ? evaluer(args[1]) : evaluer(args[2]);
      case 'selected':
        _arite(a, 2);
        final liste = enTexte(evaluer(args[0]))
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty);
        final cherche = enTexte(evaluer(args[1])).trim();
        return Booleen(liste.contains(cherche));
      case 'concat':
        final morceaux = StringBuffer();
        for (final arg in args) {
          final v = evaluer(arg);
          if (v is Ensemble) {
            morceaux.writeAll(v.valeurs);
          } else {
            morceaux.write(enTexte(v));
          }
        }
        return Texte(morceaux.toString());
      case 'coalesce':
        _arite(a, 2);
        final premier = enTexte(evaluer(args[0]));
        return Texte(premier.isNotEmpty ? premier : enTexte(evaluer(args[1])));
      case 'sum':
        _arite(a, 1);
        final v = evaluer(args[0]);
        if (v is Ensemble) {
          var total = 0.0;
          for (final x in v.valeurs) {
            total += texteEnNombre(x);
          }
          return Nombre(total);
        }
        return Nombre(enNombre(v));
      case 'count':
        _arite(a, 1);
        final v = evaluer(args[0]);
        if (v is Ensemble) return Nombre(v.valeurs.length.toDouble());
        throw ErreurExpression(
            'count() compte les instances d\'un groupe répété ou les valeurs d\'une de ses questions',
            source);
      case 'regex':
        _arite(a, 2);
        final valeur = enTexte(evaluer(args[0]));
        final motif = enTexte(evaluer(args[1]));
        try {
          // ODK cherche le motif dans la valeur (find), il ne l'ancre pas :
          // les formulaires écrivent eux-mêmes ^ et $.
          return Booleen(RegExp(motif).hasMatch(valeur));
        } on FormatException {
          throw ErreurExpression('motif regex illisible : $motif', source);
        }
      case 'position':
        _arite(a, 0, 1);
        if (args.isNotEmpty && args[0] is! Parent && args[0] is! Courant) {
          throw ErreurExpression('position() ne lit que position(..)', source);
        }
        final rang = contexte.positionRepetition();
        if (rang == null) {
          throw ErreurExpression(
              'position(..) hors d\'un groupe répété', source);
        }
        return Nombre(rang.toDouble());
      case 'once':
        _arite(a, 1);
        final deja = contexte.valeurCourante();
        if (deja.isNotEmpty) return Texte(deja);
        return evaluer(args[0]);
      case 'now':
        _arite(a, 0);
        return Texte(contexte.maintenant());
      case 'pulldata':
        _arite(a, 4);
        return Texte(contexte.pulldata(
          enTexte(evaluer(args[0])),
          enTexte(evaluer(args[1])),
          enTexte(evaluer(args[2])),
          enTexte(evaluer(args[3])),
        ));
      case 'jr:choice-name':
        _arite(a, 2);
        final valeur = enTexte(evaluer(args[0]));
        final question = _nomQuestion(args[1]);
        return Texte(contexte.nomChoix(valeur, question));
    }
    throw ErreurExpression(
        'la fonction ${a.fonction} n\'est pas lue. Fonctions lues : ${fonctionsLues.join(', ')}',
        source);
  }

  /// Le second argument de `jr:choice-name` désigne une question : Kobo
  /// l'écrit `'${nom}'` (pyxform le change en chemin), parfois `${nom}` nu.
  String _nomQuestion(Noeud n) {
    if (n is Reference) return n.nom;
    if (n is Litteral && n.valeur is String) {
      final s = (n.valeur as String).trim();
      final m = RegExp(r'^\$\{\s*([^}]+?)\s*\}$').firstMatch(s);
      if (m != null) return m.group(1)!;
      final segments = s.split('/').where((x) => x.isNotEmpty).toList();
      if (segments.isNotEmpty) return segments.last;
    }
    throw ErreurExpression(
        'jr:choice-name attend la question en second argument, écrite \'\${nom}\'',
        source);
  }
}
