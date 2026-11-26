/// Découpage d'une expression XLSForm en jetons.
///
/// Le sous-ensemble est celui du cadrage F0 § 3.6 et de
/// `DEFINITION_FORMULAIRE.md` § 6 : `${nom}`, `.`, `..`, nombres, chaînes entre
/// apostrophes ou guillemets, opérateurs, appels de fonction, et noms nus (les
/// colonnes d'une liste dans un `choice_filter`). Un chemin XPath (`/`, `[`,
/// `@`) n'est pas lu : le serveur le refuse déjà au téléversement, et
/// l'application le refuse aussi plutôt que de l'interpréter de travers.
library;

import 'erreurs.dart';

enum NatureJeton {
  nombre,
  chaine,
  reference, // ${nom}
  courant, // .
  parent, // ..
  nom, // identifiant : fonction, colonne nue, ou opérateur nommé
  operateur, // = != < <= > >= + - *
  parentheseOuvrante,
  parentheseFermante,
  virgule,
  fin,
}

class Jeton {
  const Jeton(this.nature, this.texte, this.position);

  final NatureJeton nature;
  final String texte;
  final int position;

  @override
  String toString() => '$nature($texte)@$position';
}

bool _estDebutNom(int c) =>
    (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || c == 0x5f;

bool _estSuiteNom(int c) =>
    _estDebutNom(c) ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0x2d || // -  (choice-name)
    c == 0x3a; // :  (jr:choice-name)

bool _estChiffre(int c) => c >= 0x30 && c <= 0x39;

List<Jeton> decouper(String source) {
  final jetons = <Jeton>[];
  var i = 0;
  final n = source.length;
  while (i < n) {
    final c = source.codeUnitAt(i);
    // Espaces, tabulations, retours à la ligne : un classeur Kobo en contient.
    if (c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d || c == 0xa0) {
      i++;
      continue;
    }
    if (c == 0x24) {
      // ${nom}
      if (i + 1 < n && source.codeUnitAt(i + 1) == 0x7b) {
        final fin = source.indexOf('}', i + 2);
        if (fin < 0) {
          throw ErreurExpression('accolade non fermée après \${', source, i);
        }
        final nom = source.substring(i + 2, fin).trim();
        if (nom.isEmpty) {
          throw ErreurExpression('référence vide \${}', source, i);
        }
        jetons.add(Jeton(NatureJeton.reference, nom, i));
        i = fin + 1;
        continue;
      }
      throw ErreurExpression('caractère \$ inattendu', source, i);
    }
    if (c == 0x27 || c == 0x22) {
      final fin = source.indexOf(String.fromCharCode(c), i + 1);
      if (fin < 0) {
        throw ErreurExpression('chaîne non fermée', source, i);
      }
      jetons.add(Jeton(NatureJeton.chaine, source.substring(i + 1, fin), i));
      i = fin + 1;
      continue;
    }
    if (_estChiffre(c) ||
        (c == 0x2e && i + 1 < n && _estChiffre(source.codeUnitAt(i + 1)))) {
      var j = i;
      while (j < n && _estChiffre(source.codeUnitAt(j))) {
        j++;
      }
      if (j < n && source.codeUnitAt(j) == 0x2e) {
        j++;
        while (j < n && _estChiffre(source.codeUnitAt(j))) {
          j++;
        }
      }
      jetons.add(Jeton(NatureJeton.nombre, source.substring(i, j), i));
      i = j;
      continue;
    }
    if (c == 0x2e) {
      if (i + 1 < n && source.codeUnitAt(i + 1) == 0x2e) {
        jetons.add(Jeton(NatureJeton.parent, '..', i));
        i += 2;
      } else {
        jetons.add(Jeton(NatureJeton.courant, '.', i));
        i++;
      }
      continue;
    }
    if (_estDebutNom(c)) {
      var j = i + 1;
      while (j < n && _estSuiteNom(source.codeUnitAt(j))) {
        j++;
      }
      // Un nom ne finit pas par un tiret : « a- 1 » se lit a - 1.
      while (j > i + 1 && source.codeUnitAt(j - 1) == 0x2d) {
        j--;
      }
      jetons.add(Jeton(NatureJeton.nom, source.substring(i, j), i));
      i = j;
      continue;
    }
    switch (c) {
      case 0x28:
        jetons.add(Jeton(NatureJeton.parentheseOuvrante, '(', i));
        i++;
        continue;
      case 0x29:
        jetons.add(Jeton(NatureJeton.parentheseFermante, ')', i));
        i++;
        continue;
      case 0x2c:
        jetons.add(Jeton(NatureJeton.virgule, ',', i));
        i++;
        continue;
      case 0x3d: // =
        jetons.add(Jeton(NatureJeton.operateur, '=', i));
        i++;
        continue;
      case 0x21: // !=
        if (i + 1 < n && source.codeUnitAt(i + 1) == 0x3d) {
          jetons.add(Jeton(NatureJeton.operateur, '!=', i));
          i += 2;
          continue;
        }
        throw ErreurExpression('« ! » seul n\'est pas un opérateur ; employez not() ou !=', source, i);
      case 0x3c: // < <=
      case 0x3e: // > >=
        final egal = i + 1 < n && source.codeUnitAt(i + 1) == 0x3d;
        final op = String.fromCharCode(c) + (egal ? '=' : '');
        jetons.add(Jeton(NatureJeton.operateur, op, i));
        i += egal ? 2 : 1;
        continue;
      case 0x2b: // +
      case 0x2d: // -
      case 0x2a: // *
        jetons.add(Jeton(NatureJeton.operateur, String.fromCharCode(c), i));
        i++;
        continue;
    }
    if (c == 0x2f || c == 0x5b || c == 0x40) {
      throw ErreurExpression(
          'un chemin XPath (« ${String.fromCharCode(c)} ») n\'est pas lu : désignez une question par \${nom}',
          source,
          i);
    }
    throw ErreurExpression(
        'caractère « ${String.fromCharCode(c)} » inattendu', source, i);
  }
  jetons.add(Jeton(NatureJeton.fin, '', n));
  return jetons;
}
