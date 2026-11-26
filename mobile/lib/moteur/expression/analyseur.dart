/// Analyse d'une expression en arbre, par descente récursive.
///
/// Précédences de XPath 1.0, de la plus faible à la plus forte :
/// `or`, `and`, `=` `!=`, `<` `<=` `>` `>=`, `+` `-`, `*` `div` `mod`, moins
/// unaire. `and`, `or`, `div`, `mod` ne sont des opérateurs qu'en position
/// d'opérateur : une colonne nommée « mod » reste lisible ailleurs.
library;

import 'erreurs.dart';
import 'lexique.dart';

sealed class Noeud {
  const Noeud();
}

class Litteral extends Noeud {
  const Litteral(this.valeur);
  final Object valeur; // String ou double
}

class Reference extends Noeud {
  const Reference(this.nom);
  final String nom;
}

class Courant extends Noeud {
  const Courant();
}

class Parent extends Noeud {
  const Parent();
}

/// Un nom sans `${}` ni parenthèses : une colonne de la liste filtrée dans un
/// `choice_filter` (sémantique ODK, `DEFINITION_FORMULAIRE.md` § 2).
class NomNu extends Noeud {
  const NomNu(this.nom);
  final String nom;
}

class Appel extends Noeud {
  const Appel(this.fonction, this.arguments);
  final String fonction;
  final List<Noeud> arguments;
}

class Binaire extends Noeud {
  const Binaire(this.operateur, this.gauche, this.droite);
  final String operateur;
  final Noeud gauche;
  final Noeud droite;
}

class Oppose extends Noeud {
  const Oppose(this.operande);
  final Noeud operande;
}

/// Les arbres déjà analysés : un formulaire réévalue les mêmes expressions à
/// chaque réponse, les relire à chaque fois coûterait pour rien.
final Map<String, Noeud> _cache = {};

Noeud analyser(String source) {
  final deja = _cache[source];
  if (deja != null) return deja;
  final arbre = _Analyseur(source, decouper(source)).analyserTout();
  if (_cache.length > 4000) _cache.clear();
  _cache[source] = arbre;
  return arbre;
}

class _Analyseur {
  _Analyseur(this.source, this.jetons);

  final String source;
  final List<Jeton> jetons;
  int _i = 0;

  Jeton get _courant => jetons[_i];

  bool _estNomOperateur(String nom) =>
      _courant.nature == NatureJeton.nom && _courant.texte == nom;

  bool _estOperateur(String op) =>
      _courant.nature == NatureJeton.operateur && _courant.texte == op;

  Noeud analyserTout() {
    if (_courant.nature == NatureJeton.fin) {
      throw ErreurExpression('expression vide', source, 0);
    }
    final arbre = _ou();
    if (_courant.nature != NatureJeton.fin) {
      throw ErreurExpression(
          '« ${_courant.texte} » inattendu', source, _courant.position);
    }
    return arbre;
  }

  Noeud _ou() {
    var g = _et();
    while (_estNomOperateur('or')) {
      _i++;
      g = Binaire('or', g, _et());
    }
    return g;
  }

  Noeud _et() {
    var g = _egalite();
    while (_estNomOperateur('and')) {
      _i++;
      g = Binaire('and', g, _egalite());
    }
    return g;
  }

  Noeud _egalite() {
    var g = _relation();
    while (_estOperateur('=') || _estOperateur('!=')) {
      final op = _courant.texte;
      _i++;
      g = Binaire(op, g, _relation());
    }
    return g;
  }

  Noeud _relation() {
    var g = _addition();
    while (_estOperateur('<') ||
        _estOperateur('<=') ||
        _estOperateur('>') ||
        _estOperateur('>=')) {
      final op = _courant.texte;
      _i++;
      g = Binaire(op, g, _addition());
    }
    return g;
  }

  Noeud _addition() {
    var g = _multiplication();
    while (_estOperateur('+') || _estOperateur('-')) {
      final op = _courant.texte;
      _i++;
      g = Binaire(op, g, _multiplication());
    }
    return g;
  }

  Noeud _multiplication() {
    var g = _unaire();
    while (_estOperateur('*') ||
        _estNomOperateur('div') ||
        _estNomOperateur('mod')) {
      final op = _courant.texte;
      _i++;
      g = Binaire(op, g, _unaire());
    }
    return g;
  }

  Noeud _unaire() {
    if (_estOperateur('-')) {
      _i++;
      return Oppose(_unaire());
    }
    return _primaire();
  }

  Noeud _primaire() {
    final j = _courant;
    switch (j.nature) {
      case NatureJeton.nombre:
        _i++;
        return Litteral(double.parse(j.texte));
      case NatureJeton.chaine:
        _i++;
        return Litteral(j.texte);
      case NatureJeton.reference:
        _i++;
        return Reference(j.texte);
      case NatureJeton.courant:
        _i++;
        return const Courant();
      case NatureJeton.parent:
        _i++;
        return const Parent();
      case NatureJeton.parentheseOuvrante:
        _i++;
        final interieur = _ou();
        _attendre(NatureJeton.parentheseFermante, ')');
        return interieur;
      case NatureJeton.nom:
        _i++;
        if (_courant.nature == NatureJeton.parentheseOuvrante) {
          _i++;
          final arguments = <Noeud>[];
          if (_courant.nature != NatureJeton.parentheseFermante) {
            arguments.add(_ou());
            while (_courant.nature == NatureJeton.virgule) {
              _i++;
              arguments.add(_ou());
            }
          }
          _attendre(NatureJeton.parentheseFermante, ')');
          return Appel(j.texte, arguments);
        }
        return NomNu(j.texte);
      case NatureJeton.fin:
        throw ErreurExpression('expression incomplète', source, j.position);
      default:
        throw ErreurExpression('« ${j.texte} » inattendu', source, j.position);
    }
  }

  void _attendre(NatureJeton nature, String texte) {
    if (_courant.nature != nature) {
      throw ErreurExpression(
          '« $texte » attendu, « ${_courant.texte} » trouvé',
          source,
          _courant.position);
    }
    _i++;
  }
}
