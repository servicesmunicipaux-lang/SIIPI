/// Le refus d'un formulaire importé (décision du 30/11/2026, partie 2) :
/// chaque erreur du contrôle de SIIPI, avec sa feuille et sa ligne, pour que
/// l'agent (ou la personne qui tient le tableur) corrige tout en une relecture.
///
/// Les lieux (feuille, ligne, colonne) sont dits dans la langue de l'agent ; le
/// message est celui de SIIPI, rédigé en français, et l'écran le dit en arabe.
library;

import 'package:material_ui/material_ui.dart';

import '../l10n/genere/textes.dart';
import '../reseau/client_terrain.dart';

/// Où porte un constat, dans la langue de l'agent.
String lieuConstat(Textes t, ConstatFormulaire c) {
  final lieu = c.feuille == 'classeur'
      ? t.importLieuClasseur
      : c.ligne == null
          ? t.importLieuFeuille(c.feuille)
          : t.importLieuLigne(c.feuille, c.ligne!);
  return c.colonne == null || c.colonne!.isEmpty ? lieu : '$lieu · ${t.importLieuColonne(c.colonne!)}';
}

class EcranRefusImport extends StatelessWidget {
  const EcranRefusImport({super.key, required this.fichier, required this.erreurs});
  final String fichier;
  final List<ConstatFormulaire> erreurs;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final theme = Theme.of(context);
    final arabe = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(title: Text(t.importRefuseTitre)),
      body: ListView(
        key: const Key('erreurs-import'),
        padding: const EdgeInsets.all(12),
        children: [
          Text(t.importRefuseExplication(fichier), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 4),
          Text(t.importNombreErreurs(erreurs.length), style: theme.textTheme.titleMedium),
          if (arabe)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(t.importMessagesEnFrancais, style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 8),
          for (final (i, e) in erreurs.indexed)
            Card(
              key: ValueKey('erreur-import-$i'),
              child: ListTile(
                leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
                title: Text(lieuConstat(t, e), style: theme.textTheme.labelLarge),
                // Le message de SIIPI est en français : il garde son sens de lecture
                // même dans l'écran arabe, sans quoi la ponctuation se déplacerait.
                subtitle: Text(e.message, textDirection: TextDirection.ltr),
              ),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(t.fermer)),
          ),
        ],
      ),
    );
  }
}
