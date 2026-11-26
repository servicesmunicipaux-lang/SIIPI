import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import '../ecrans/ecran_accueil.dart';
import '../ecrans/ecran_connexion.dart';
import '../l10n/genere/textes.dart';
import 'services.dart';

class ApplicationTerrain extends StatefulWidget {
  const ApplicationTerrain({super.key, required this.services, required this.sessionOuverte});

  final Services services;
  final bool sessionOuverte;

  @override
  State<ApplicationTerrain> createState() => _EtatApplicationTerrain();
}

class _EtatApplicationTerrain extends State<ApplicationTerrain> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Au retour au premier plan, la file tente un passage : le réseau a pu
  /// revenir pendant que l'application dormait.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.services.file.declencher();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: widget.services.langue,
      builder: (context, langue, _) => MaterialApp(
        onGenerateTitle: (c) => Textes.of(c).titreApplication,
        debugShowCheckedModeBanner: false,
        locale: langue == null ? null : Locale(langue),
        supportedLocales: Textes.supportedLocales,
        localizationsDelegates: [
          Textes.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // Une langue du téléphone autre que l'arabe donne le français.
        localeResolutionCallback: (l, _) =>
            l?.languageCode == 'ar' ? const Locale('ar') : const Locale('fr'),
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1B6E4B), useMaterial3: true),
        home: widget.sessionOuverte
            ? EcranAccueil(services: widget.services)
            : EcranConnexion(services: widget.services),
      ),
    );
  }
}
