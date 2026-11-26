import 'package:material_ui/material_ui.dart';

import '../application/services.dart';
import '../l10n/genere/textes.dart';
import '../reseau/client_terrain.dart';
import '../synchro/session.dart';
import '../widgets/messages.dart';
import 'ecran_accueil.dart';

class EcranConnexion extends StatefulWidget {
  const EcranConnexion({super.key, required this.services, this.reconnexion = false});

  final Services services;

  /// Reconnexion après expiration du jeton : on revient où l'on était.
  final bool reconnexion;

  @override
  State<EcranConnexion> createState() => _EtatEcranConnexion();
}

class _EtatEcranConnexion extends State<EcranConnexion> {
  final _adresse = TextEditingController();
  final _identifiant = TextEditingController();
  final _motDePasse = TextEditingController();
  bool _enCours = false;
  String? _erreur;

  Services get _s => widget.services;

  @override
  void initState() {
    super.initState();
    _s.depot.parametre('adresse_api').then((a) {
      final client = _s.client;
      _adresse.text = a ?? (client is ClientTerrainHttp ? client.adresse : '');
    });
  }

  @override
  void dispose() {
    _adresse.dispose();
    _identifiant.dispose();
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _connecter() async {
    final t = Textes.of(context);
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      final adresse = _adresse.text.trim().replaceAll(RegExp(r'/+$'), '');
      final client = _s.client;
      if (client is ClientTerrainHttp) client.adresse = adresse;
      await _s.depot.poserParametre('adresse_api', adresse);
      await _s.session.connecter(_identifiant.text, _motDePasse.text);
      await _s.synchro.synchroniser();
      _s.file.declencher();
      if (!mounted) return;
      if (widget.reconnexion) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => EcranAccueil(services: _s)));
      }
    } on ErreurReseau catch (e) {
      setState(() => _erreur = t.erreurReseau(e.message));
    } on ErreurAuthentification catch (e) {
      setState(() => _erreur = t.erreurConnexion(e.message));
    } on ErreurRefus catch (e) {
      setState(() => _erreur = t.erreurConnexion(e.message));
    } on ConnexionRefusee catch (e) {
      setState(() => _erreur = t.erreurConnexion(texteRefusConnexion(t, e)));
    } finally {
      _motDePasse.clear();
      if (mounted) setState(() => _enCours = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Textes.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.connexionTitre)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(t.connexionExplication),
            const SizedBox(height: 16),
            TextField(
              controller: _adresse,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: t.adresseServeur, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _identifiant,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              autocorrect: false,
              decoration: InputDecoration(labelText: t.identifiant, border: const OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _motDePasse,
              obscureText: true,
              decoration: InputDecoration(labelText: t.motDePasse, border: const OutlineInputBorder()),
              onSubmitted: (_) => _connecter(),
            ),
            const SizedBox(height: 16),
            if (_erreur != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(_erreur!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            FilledButton(
              onPressed: _enCours ? null : _connecter,
              child: Text(_enCours ? t.connexionEnCours : t.seConnecter),
            ),
          ],
        ),
      ),
    );
  }
}
