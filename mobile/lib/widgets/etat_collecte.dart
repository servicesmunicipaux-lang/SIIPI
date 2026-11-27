import 'package:material_ui/material_ui.dart';

import '../donnees/base_locale.dart';
import '../l10n/genere/textes.dart';
import '../synchro/file_envoi.dart';

String libelleEtat(Textes t, String etat) => switch (etat) {
      EtatCollecte.brouillon => t.etatBrouillon,
      EtatCollecte.prete => t.etatPrete,
      EtatCollecte.terminee => t.etatTerminee,
      EtatCollecte.enCoursEnvoi => t.etatEnCoursEnvoi,
      EtatCollecte.envoyee => t.etatEnvoyee,
      EtatCollecte.recue => t.etatRecue,
      _ => etat,
    };

/// L'état d'une collecte, en mot et en icône : la couleur ne porte jamais
/// seule le sens.
class PastilleEtat extends StatelessWidget {
  const PastilleEtat({super.key, required this.etat});
  final String etat;

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    final icone = switch (etat) {
      EtatCollecte.brouillon => Icons.edit_note,
      EtatCollecte.prete => Icons.inventory_2_outlined,
      EtatCollecte.terminee => Icons.schedule_send,
      EtatCollecte.enCoursEnvoi => Icons.cloud_upload_outlined,
      EtatCollecte.envoyee => Icons.cloud_done_outlined,
      EtatCollecte.recue => Icons.verified_outlined,
      _ => Icons.help_outline,
    };
    return Chip(
      avatar: Icon(icone, size: 18),
      label: Text(libelleEtat(t, etat)),
      visualDensity: VisualDensity.compact,
    );
  }
}

String libelleFile(Textes t, EtatFile e) => switch (e) {
      EtatFile.aJour => t.fileAJour,
      EtatFile.envoi => t.fileEnvoi,
      EtatFile.horsReseau => t.fileHorsReseau,
      EtatFile.attenteWifi => t.fileAttenteWifi,
      EtatFile.reconnexionRequise => t.fileReconnexion,
      EtatFile.nouvelEssai => t.fileNouvelEssai,
      EtatFile.refusees => t.fileRefusees,
    };
