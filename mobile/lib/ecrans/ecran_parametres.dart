import 'package:material_ui/material_ui.dart';

import '../application/services.dart';
import '../l10n/genere/textes.dart';
import '../synchro/session.dart';
import '../widgets/messages.dart';
import 'ecran_connexion.dart';

class EcranParametres extends StatefulWidget {
  const EcranParametres({super.key, required this.services});
  final Services services;

  @override
  State<EcranParametres> createState() => _EtatEcranParametres();
}

class _EtatEcranParametres extends State<EcranParametres> {
  bool _wifiSeulement = false;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    _s.depot.parametre('wifi_seulement').then((v) {
      if (mounted) setState(() => _wifiSeulement = v == '1');
    });
  }

  Future<void> _langue(String? l) async {
    await _s.depot.poserParametre('langue', l);
    _s.langue.value = l;
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.parametres)),
      body: ListView(children: [
        ListTile(title: Text(t.langue)),
        ValueListenableBuilder<String?>(
          valueListenable: _s.langue,
          builder: (context, l, _) => Column(children: [
            for (final (code, libelle) in [(null, t.langueSysteme), ('fr', 'Français'), ('ar', 'العربية')])
              ListTile(
                leading: Icon(l == code ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                title: Text(libelle),
                onTap: () => _langue(code),
              ),
          ]),
        ),
        const Divider(),
        SwitchListTile(
          title: Text(t.wifiSeulement),
          subtitle: Text(t.wifiSeulementExplication),
          value: _wifiSeulement,
          onChanged: (v) async {
            await _s.depot.poserParametre('wifi_seulement', v ? '1' : '0');
            setState(() => _wifiSeulement = v);
            _s.file.declencher();
          },
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: Text(t.licences),
          onTap: () => showLicensePage(
            context: context,
            applicationName: t.titreApplication,
            applicationVersion: _s.versionApplication,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(t.seDeconnecter),
          onTap: () async {
            final messager = ScaffoldMessenger.of(context);
            final navigateur = Navigator.of(context);
            try {
              await _s.session.deconnecter();
              navigateur.pushAndRemoveUntil(
                MaterialPageRoute<void>(builder: (_) => EcranConnexion(services: _s)),
                (_) => false,
              );
            } on ConnexionRefusee catch (e) {
              messager.showSnackBar(SnackBar(content: Text(texteRefusConnexion(t, e))));
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(t.aPropos(_s.versionApplication), style: Theme.of(context).textTheme.bodySmall),
        ),
      ]),
    );
  }
}
