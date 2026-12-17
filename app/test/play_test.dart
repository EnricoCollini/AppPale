// Schermate per la scheda di Google Play (1080 × 1920, 9:16).
// Gira solo con PLAY=cartella:
//   PLAY=/tmp/play flutter test test/play_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/riepilogo.dart';
import 'package:apppale_app/sprite.dart';
import 'package:apppale_app/tema.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show attendiCaricamento;
import 'arcade_test.dart' show attendi, chiudiSettimana, pianoDiProva, tocca;
import 'cloud_test.dart' show CloudFinto, entra, lascia;

final cartella = Platform.environment['PLAY'];

Future<void> _font(String famiglia, String file) async {
  final l = FontLoader(famiglia)..addFont(File(file).readAsBytes().then((b) => ByteData.view(b.buffer)));
  await l.load();
}

Future<void> foto(WidgetTester tester, String nome) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  });
  await tester.pump(const Duration(milliseconds: 50));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('schermo')));
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2.625);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$cartella/$nome.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  SpriteEsercizio.animazioniAttive = false;
  final salta = cartella == null ? 'imposta PLAY=cartella per le schermate dello store' : null;
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';

  Future<void> schermo(WidgetTester tester, Widget app) async {
    await tester.runAsync(() async {
      await _font('PressStart2P', 'assets/fonts/PressStart2P-Regular.ttf');
      await _font('PixelifySans', 'assets/fonts/PixelifySans.ttf');
      await _font('MaterialIcons', '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    });
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    Directory(cartella!).createSync(recursive: true);
    await tester.pumpWidget(RepaintBoundary(key: const Key('schermo'), child: app));
  }

  Json pianoAvviato(int settimane) {
    final p = pianoDiProva(settimane: 8);
    for (var w = 1; w <= settimane; w++) {
      chiudiSettimana(p, w);
      (p['recap_settimane'] ??= <dynamic>[]).add({'settimana': w, 'fatica': 'normale', 'scelta': 'mantieni'});
    }
    return p;
  }

  testWidgets('accesso e onboarding', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final cloud = CloudFinto()..crea('enrico@example.com', 'segreta1');
    await schermo(tester, AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await foto(tester, '01-accesso');
    await entra(tester, 'enrico@example.com', 'segreta1');
    await foto(tester, '02-titolo');
    await tocca(tester, find.text('START ▶'));
    await tester.enterText(find.byType(TextField), 'Enrico');
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('INTERMEDIO ★★★'));
    await foto(tester, '03-livello');
    while (find.text('GENERA IL PIANO ▶').evaluate().isEmpty) {
      await tocca(tester, find.text('AVANTI ▶'));
    }
    await tocca(tester, find.text('GENERA IL PIANO ▶'));
    await attendi(tester, find.text('PIANO PRONTO!'));
    await foto(tester, '04-piano-pronto');
    await tocca(tester, find.text('INIZIA ▶'));
    await attendi(tester, find.text('Seduta completata'));
    await foto(tester, '05-oggi');
  });

  testWidgets('piano, progressi, recap', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final p = pianoAvviato(3);
    chiudiSettimana(p, 4);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(p));
    await schermo(tester, AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tocca(tester, find.text('NORMALE'));
    await foto(tester, '06-recap');
    await tocca(tester, find.text('Piano'));
    await foto(tester, '07-piano');
    await tocca(tester, find.text('Progressi'));
    await lascia(tester);
    await foto(tester, '08-progressi');
  });

  testWidgets('profilo', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final cloud = CloudFinto();
    final u = cloud.crea('enrico@example.com', 'segreta1', piano: pianoAvviato(3));
    u.profilo['altezza_cm'] = 178.0;
    for (final (d, kg) in [('2026-10-01', 81.2), ('2026-10-22', 80.4), ('2026-11-12', 79.6), ('2026-12-03', 79.1), ('2026-12-17', 78.5)]) {
      u.misure[d] = {'data': d, 'peso_kg': kg};
    }
    await schermo(tester, AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await entra(tester, 'enrico@example.com', 'segreta1');
    await lascia(tester);
    await tocca(tester, find.byTooltip('Profilo'));
    await attendi(tester, find.text('SEGNA PESO E MISURE'));
    await foto(tester, '09-profilo');
  });

  testWidgets('card da condividere', skip: salta != null, (tester) async {
    final p = pianoAvviato(1);
    await schermo(tester, MaterialApp(theme: Arcade.tema(), debugShowCheckedModeBanner: false, home: PaginaRiepilogo(piano: p, allenamento: calendario(p).first)));
    await tester.pumpAndSettle();
    await foto(tester, '10-card');
  });
}
