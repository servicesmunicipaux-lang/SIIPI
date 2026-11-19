// La durée d'une vidéo, mesurée par le canal de MainActivity.kt
// (MediaMetadataRetriever) : des fabricants ignorent la durée maximale passée
// à l'appareil photo, et seule la mesure permet le refus « trop long ». À part
// des autres tests des objets libres : le canal simulé demande la liaison de
// test de Flutter, qui couperait leur faux serveur HTTP.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siipi_terrain/appareil/capture_objets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la durée d\'une vidéo est mesurée par le canal ; illisible, elle est absente, jamais 0', () async {
    const canal = MethodChannel('tn.org.fnct.siipi_terrain/appareil');
    Object? reponse;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canal, (appel) async {
      expect(appel.method, 'dureeVideo');
      expect(appel.arguments, {'chemin': '/cache/v.mp4'});
      final r = reponse;
      if (r is PlatformException) throw r;
      return r;
    });
    addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
    reponse = 45000;
    expect(await dureeVideo('/cache/v.mp4'), const Duration(seconds: 45));
    reponse = null;
    expect(await dureeVideo('/cache/v.mp4'), isNull);
    reponse = 0;
    expect(await dureeVideo('/cache/v.mp4'), isNull);
    reponse = PlatformException(code: 'illisible');
    expect(await dureeVideo('/cache/v.mp4'), isNull);
  });
}
