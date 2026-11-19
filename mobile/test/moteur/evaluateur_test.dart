import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/moteur/expression/analyseur.dart';
import 'package:siipi_terrain/moteur/expression/erreurs.dart';
import 'package:siipi_terrain/moteur/expression/evaluateur.dart';
import 'package:siipi_terrain/moteur/expression/lexique.dart';

/// Un contexte d'évaluation tenu à la main : les références sont un
/// dictionnaire, une liste (ensemble) ou rien.
class ContexteFaux implements ContexteEvaluation {
  ContexteFaux({
    this.valeurs = const {},
    this.courant = '',
    this.position,
    this.ligne,
  });

  final Map<String, Object> valeurs;
  final String courant;
  final int? position;
  final Map<String, String>? ligne;

  @override
  ValeurX reference(String nom) {
    final v = valeurs[nom];
    if (v == null) throw ErreurExpression('\${$nom} inconnu', nom);
    if (v is List<String>) return Ensemble(v);
    return Texte(v.toString());
  }

  @override
  String valeurCourante() => courant;

  @override
  int? positionRepetition() => position;

  @override
  ValeurX colonne(String nom) {
    if (ligne == null) throw ErreurExpression('nom nu', nom);
    return Texte(ligne![nom] ?? '');
  }

  @override
  String pulldata(String fichier, String colonneRendue, String colonneCle, String valeur) {
    const lignes = [
      {'name': 'e1', 'matricule': '123 TU 4567'},
      {'name': 'e2', 'matricule': '88 TU 1'},
    ];
    if (fichier != 'engins') throw ErreurExpression('fichier', fichier);
    for (final l in lignes) {
      if (l[colonneCle] == valeur) return l[colonneRendue] ?? '';
    }
    return '';
  }

  @override
  String nomChoix(String valeur, String question) =>
      question == 'gouvernorat' && valeur == '11' ? 'Gouvernorat A' : '';

  @override
  String maintenant() => '2026-11-19T08:00:00.000+01:00';
}

String t(String e, [ContexteFaux? c]) => evaluerTexte(e, c ?? ContexteFaux());
bool b(String e, [ContexteFaux? c]) => evaluerBooleen(e, c ?? ContexteFaux());

void main() {
  group('lexique', () {
    test('découpe références, chaînes, opérateurs et noms', () {
      final j = decouper(r"${a} != 'x' and jr:choice-name(${b}, '${b}') <= 2.5");
      expect(j.map((x) => x.nature).toList(), [
        NatureJeton.reference,
        NatureJeton.operateur,
        NatureJeton.chaine,
        NatureJeton.nom,
        NatureJeton.nom,
        NatureJeton.parentheseOuvrante,
        NatureJeton.reference,
        NatureJeton.virgule,
        NatureJeton.chaine,
        NatureJeton.parentheseFermante,
        NatureJeton.operateur,
        NatureJeton.nombre,
        NatureJeton.fin,
      ]);
      expect(j[8].texte, r'${b}');
    });

    test('distingue . et .. et un nombre décimal .5', () {
      expect(decouper('.').first.nature, NatureJeton.courant);
      expect(decouper('..').first.nature, NatureJeton.parent);
      expect(decouper('.5').first.nature, NatureJeton.nombre);
    });

    test('refuse un chemin XPath, une accolade non fermée, une chaîne ouverte, un !', () {
      expect(() => decouper('/data/a'), throwsA(isA<ErreurExpression>()));
      expect(() => decouper('a[1]'), throwsA(isA<ErreurExpression>()));
      expect(() => decouper('@id'), throwsA(isA<ErreurExpression>()));
      expect(() => decouper(r'${a'), throwsA(isA<ErreurExpression>()));
      expect(() => decouper("'abc"), throwsA(isA<ErreurExpression>()));
      expect(() => decouper('!a'), throwsA(isA<ErreurExpression>()));
      expect(() => decouper(r'${}'), throwsA(isA<ErreurExpression>()));
    });

    test('un nom ne finit pas par un tiret', () {
      final j = decouper('a- 1');
      expect(j[0].texte, 'a');
      expect(j[1].texte, '-');
    });
  });

  group('analyse', () {
    test('refuse une expression vide, incomplète ou à parenthèse ouverte', () {
      expect(() => analyser(''), throwsA(isA<ErreurExpression>()));
      expect(() => analyser('1 +'), throwsA(isA<ErreurExpression>()));
      expect(() => analyser('if(1, 2'), throwsA(isA<ErreurExpression>()));
      expect(() => analyser('1 2'), throwsA(isA<ErreurExpression>()));
      expect(() => analyser(')'), throwsA(isA<ErreurExpression>()));
    });

    test('respecte les précédences de XPath', () {
      expect(t('1 + 2 * 3'), '7');
      expect(t('(1 + 2) * 3'), '9');
      expect(t('10 - 4 - 3'), '3');
      expect(t('7 mod 3 + 1'), '2');
      expect(t('8 div 2 div 2'), '2');
      expect(b('1 = 1 or 1 = 2 and 1 = 2'), isTrue);
      expect(b('1 < 2 = true()'), isTrue);
      expect(t('-3 + 5'), '2');
      expect(t('- - 2'), '2');
    });

    test('and, or, div, mod restent des noms de colonne hors position d\'opérateur', () {
      final c = ContexteFaux(ligne: {'mod': 'm', 'and': 'x'});
      expect(b("mod = 'm'", c), isTrue);
      expect(b("and = 'x'", c), isTrue);
    });
  });

  group('conversions et comparaisons (XPath 1.0)', () {
    test('une valeur vide n\'est pas un zéro', () {
      final c = ContexteFaux(valeurs: {'x': ''});
      expect(b(r'${x} = 0', c), isFalse);
      expect(b(r'${x} != 0', c), isTrue);
      expect(b(r'${x} < 1', c), isFalse);
      expect(b(r'${x} >= 0', c), isFalse);
      expect(t(r'${x} + 1', c), 'NaN');
      expect(b(r"${x} = ''", c), isTrue);
    });

    test('nombre contre texte : comparaison numérique', () {
      final c = ContexteFaux(valeurs: {'n': '1', 'm': '01', 's': 'abc'});
      expect(b(r'${n} = 1', c), isTrue);
      expect(b(r'${m} = 1', c), isTrue);
      expect(b(r"${m} = '1'", c), isFalse);
      expect(b(r'${s} = 0', c), isFalse);
      expect(b(r'${n} <= 1', c), isTrue);
      expect(b(r'${n} > 0.5', c), isTrue);
    });

    test('booléens', () {
      expect(b('true()'), isTrue);
      expect(b('false()'), isFalse);
      expect(b('not(false())'), isTrue);
      expect(b("not('')"), isTrue);
      expect(b("not('a')"), isFalse);
      expect(b('not(0)'), isTrue);
      expect(b("true() = 'x'"), isTrue);
      expect(b("false() = ''"), isTrue);
      expect(b('1 = true()'), isTrue);
    });

    test('affichage des nombres', () {
      expect(t('3'), '3');
      expect(t('2.50'), '2.5');
      expect(t('1 div 0'), 'Infinity');
      expect(t('-1 div 0'), '-Infinity');
      expect(t('0 div 0'), 'NaN');
      expect(t('5 mod 0'), 'NaN');
      expect(t('-7 mod 3'), '-1');
      expect(t('0.1 * 3'), '0.30000000000000004');
    });

    test('un texte qui n\'est pas un nombre XPath vaut NaN', () {
      expect(texteEnNombre(' 12 '), 12);
      expect(texteEnNombre('-3.5'), -3.5);
      expect(texteEnNombre('.5'), 0.5);
      expect(texteEnNombre('1e3').isNaN, isTrue);
      expect(texteEnNombre('+1').isNaN, isTrue);
      expect(texteEnNombre('12abc').isNaN, isTrue);
    });

    test('les dates se comparent dans le temps', () {
      final c = ContexteFaux(valeurs: {
        'a': '2026-11-01',
        'b': '2026-11-19',
        'i': '2026-11-19T08:00:00.000+01:00',
      });
      expect(b(r'${a} < ${b}', c), isTrue);
      expect(b(r'${b} > ${a}', c), isTrue);
      expect(b(r"${i} >= '2026-11-19T06:59:00Z'", c), isTrue);
      expect(b(r"${i} < '2026-11-19T07:01:00Z'", c), isTrue);
    });

    test('un ensemble se compare nœud par nœud', () {
      final c = ContexteFaux(valeurs: {
        'e': ['a', 'b'],
        'vide': <String>[],
        'n': ['1', '5'],
      });
      expect(b(r"${e} = 'b'", c), isTrue);
      expect(b(r"${e} = 'z'", c), isFalse);
      expect(b(r"${e} != 'a'", c), isTrue);
      expect(b(r"${vide} = ''", c), isFalse);
      expect(b(r"${vide} != ''", c), isFalse);
      expect(b(r'${n} > 4', c), isTrue);
      expect(b(r'${n} > 5', c), isFalse);
      expect(b(r'${vide} = false()', c), isTrue);
      expect(b(r'${e} = true()', c), isTrue);
      expect(t(r'${e}', c), 'a');
    });
  });

  group('fonctions du sous-ensemble', () {
    test('selected sur un choix multiple', () {
      final c = ContexteFaux(valeurs: {'p': 'conteneur  point_noir'});
      expect(b(r"selected(${p}, 'conteneur')", c), isTrue);
      expect(b(r"selected(${p}, 'point_noir')", c), isTrue);
      expect(b(r"selected(${p}, 'conte')", c), isFalse);
      expect(b(r"selected('', 'a')"), isFalse);
      expect(b(r"selected(., 'bon')", ContexteFaux(courant: 'bon mauvais')), isTrue);
    });

    test('if est paresseux', () {
      expect(t("if(1 = 1, 'oui', 'non')"), 'oui');
      expect(t("if('', 'oui', 'non')"), 'non');
      // La branche non prise appellerait une fonction inconnue.
      expect(t("if(true(), 'ok', inconnue())"), 'ok');
    });

    test('concat, y compris sur un ensemble', () {
      final c = ContexteFaux(valeurs: {'m': '1234', 'e': ['a', 'b', 'c']});
      expect(t(r"concat('02-', ${m})", c), '02-1234');
      expect(t(r"concat(${e}, '-', 1 + 1)", c), 'abc-2');
      expect(t('concat()'), '');
    });

    test('coalesce', () {
      final c = ContexteFaux(valeurs: {'v': '', 'w': 'x'});
      expect(t(r'coalesce(${v}, ${w})', c), 'x');
      expect(t(r"coalesce(${w}, 'y')", c), 'x');
      expect(t(r"coalesce(${v}, '')", c), '');
      expect(() => t(r'coalesce(${w})', c), throwsA(isA<ErreurExpression>()));
    });

    test('sum et count sur une répétition', () {
      final c = ContexteFaux(valeurs: {
        'est': ['1', '0', '1'],
        'vide': <String>[],
        'trou': ['1', ''],
      });
      expect(t(r'sum(${est})', c), '2');
      expect(t(r'sum(${vide})', c), '0');
      // XPath : une instance sans valeur rend la somme indéfinie, jamais un
      // total qui passerait pour complet.
      expect(t(r'sum(${trou})', c), 'NaN');
      expect(t(r'count(${est})', c), '3');
      expect(t(r'count(${vide})', c), '0');
      expect(() => t("count('a')"), throwsA(isA<ErreurExpression>()));
    });

    test('regex cherche le motif, sans l\'ancrer', () {
      expect(b(r"regex('12345', '^\d{4,6}$')"), isTrue);
      expect(b(r"regex('123', '^\d{4,6}$')"), isFalse);
      expect(b(r"regex('1234567', '^\d{4,6}$')"), isFalse);
      expect(b(r"regex('ab12', '\d')"), isTrue);
      expect(b(r"regex(., '^\d{4,6}$')", ContexteFaux(courant: '0042')), isTrue);
      expect(() => b("regex('a', '(')"), throwsA(isA<ErreurExpression>()));
    });

    test('position(..) dans une répétition, refusée hors d\'elle', () {
      expect(t("concat('PT-', position(..))", ContexteFaux(position: 3)), 'PT-3');
      expect(t('position()', ContexteFaux(position: 2)), '2');
      expect(() => t('position(..)'), throwsA(isA<ErreurExpression>()));
      expect(() => t("position('a')", ContexteFaux(position: 1)), throwsA(isA<ErreurExpression>()));
    });

    test('once garde la première valeur', () {
      expect(t('once(now())'), '2026-11-19T08:00:00.000+01:00');
      expect(t('once(now())', ContexteFaux(courant: '2026-01-01T00:00:00.000+01:00')),
          '2026-01-01T00:00:00.000+01:00');
    });

    test('pulldata sur une liste locale', () {
      final c = ContexteFaux(valeurs: {'engin': 'e2'});
      expect(t(r"pulldata('engins', 'matricule', 'name', ${engin})", c), '88 TU 1');
      expect(t(r"pulldata('engins', 'matricule', 'name', 'zz')", c), '');
      expect(t(r"pulldata('engins', 'absente', 'name', 'e1')", c), '');
      expect(() => t("pulldata('personnel', 'label', 'name', 'x')"), throwsA(isA<ErreurExpression>()));
    });

    test('jr:choice-name lit la question dans la chaîne', () {
      final c = ContexteFaux(valeurs: {'gouvernorat': '11'});
      expect(t(r"jr:choice-name(${gouvernorat}, '${gouvernorat}')", c), 'Gouvernorat A');
      expect(t(r'jr:choice-name(${gouvernorat}, ${gouvernorat})', c), 'Gouvernorat A');
      expect(t(r"jr:choice-name('11', '/data/grp/gouvernorat')", c), 'Gouvernorat A');
      expect(() => t(r"jr:choice-name('11', 3)", c), throwsA(isA<ErreurExpression>()));
    });

    test('une fonction hors du sous-ensemble est refusée en la nommant', () {
      for (final f in ['string-length(\'a\')', 'round(1.5)', 'today()', 'int(2)', 'count-selected(\'a\')']) {
        expect(
            () => t(f),
            throwsA(isA<ErreurExpression>()
                .having((e) => e.motif, 'motif', contains('n\'est pas lue'))));
      }
    });

    test('nombre d\'arguments contrôlé', () {
      expect(() => t('true(1)'), throwsA(isA<ErreurExpression>()));
      expect(() => t("if(1, 2)"), throwsA(isA<ErreurExpression>()));
      expect(() => t("selected('a')"), throwsA(isA<ErreurExpression>()));
      expect(() => t("pulldata('engins', 'a', 'b')"), throwsA(isA<ErreurExpression>()));
    });

    test('un nom nu ne se lit que dans un filtre de choix', () {
      expect(() => b("id_commune = '1'"), throwsA(isA<ErreurExpression>()));
      final c = ContexteFaux(
          valeurs: {'commune': '1111', 'type_engin': 'benne'},
          ligne: {'id_commune': '1111', 'type_engin': 'benne'});
      expect(b(r'id_commune=${commune} and type_engin=${type_engin}', c), isTrue);
      final c2 = ContexteFaux(
          valeurs: {'commune': '1111', 'type_engin': 'tracteur'},
          ligne: {'id_commune': '1111', 'type_engin': 'benne'});
      expect(b(r'id_commune=${commune} and type_engin=${type_engin}', c2), isFalse);
    });

    test('. seul et .. hors position', () {
      expect(t('.', ContexteFaux(courant: 'v')), 'v');
      expect(() => t('..'), throwsA(isA<ErreurExpression>()));
    });
  });
}
