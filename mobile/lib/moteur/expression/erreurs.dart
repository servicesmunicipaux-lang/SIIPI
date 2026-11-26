/// Une expression que l'application ne sait pas lire ou évaluer.
///
/// Elle porte l'expression et la position fautive : un formulaire publié a été
/// contrôlé par SIIPI, une erreur ici est donc un écart entre le contrôle du
/// serveur et la lecture du téléphone, qu'il faut pouvoir rapporter tel quel.
class ErreurExpression implements Exception {
  ErreurExpression(this.motif, this.expression, [this.position]);

  final String motif;
  final String expression;
  final int? position;

  @override
  String toString() => position == null
      ? 'Expression « $expression » : $motif'
      : 'Expression « $expression », position $position : $motif';
}
