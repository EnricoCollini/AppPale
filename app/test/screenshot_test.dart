// Schermate dell'app con i font veri, per controllare lo stile a occhio.
// Non è un test di regressione: gira solo con SCREENSHOT=cartella.
//   SCREENSHOT=/tmp/schermate flutter test test/screenshot_test.dart

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/riepilogo.dart';
import 'package:apppale_app/tema.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show attendiCaricamento;
import 'arcade_test.dart' show attendi, chiudiSettimana, pianoDiProva, tocca;

final cartella = Platform.environment['SCREENSHOT'];

Future<void> _font(String famiglia, String file) async {
  final l = FontLoader(famiglia)..addFont(File(file).readAsBytes().then((b) => ByteData.view(b.buffer)));
  await l.load();
}

Future<void> foto(WidgetTester tester, String nome) async {
  await tester.runAsync(() async {
    // lascia decodificare gli sprite
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  });
  await tester.pump(const Duration(milliseconds: 50));
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('schermo')));
  await tester.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$cartella/$nome.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  SpriteEsercizio.animazioniAttive = false;
  final salta = cartella == null ? 'imposta SCREENSHOT=cartella per le schermate' : null;
  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter';

  Future<void> prepara(WidgetTester tester, Directory dir) async {
    await tester.runAsync(() async {
      await _font('PressStart2P', 'assets/fonts/PressStart2P-Regular.ttf');
      await _font('PixelifySans', 'assets/fonts/PixelifySans.ttf');
      await _font('MaterialIcons', '$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    });
    tester.view.physicalSize = const Size(412 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Directory(cartella!).createSync(recursive: true);
    await tester.pumpWidget(RepaintBoundary(key: const Key('schermo'), child: AppPale(archivio: Archivio(dir))));
    await attendiCaricamento(tester);
  }

  testWidgets('onboarding', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await prepara(tester, dir);
    await foto(tester, '01-titolo');
    await tocca(tester, find.text('START ▶'));
    await tester.enterText(find.byType(TextField), 'Enrico');
    await tester.pumpAndSettle();
    await foto(tester, '02-nome');
    await tocca(tester, find.text('AVANTI ▶'));
    await foto(tester, '03-corpo');
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('INTERMEDIO ★★★'));
    await foto(tester, '04-livello');
    await tocca(tester, find.text('AVANTI ▶'));
    await foto(tester, '05-obiettivo');
    await tocca(tester, find.text('AVANTI ▶'));
    await tocca(tester, find.text('4'));
    await foto(tester, '06-giorni');
    await tocca(tester, find.text('AVANTI ▶'));
    await foto(tester, '07-split');
    while (find.text('GENERA IL PIANO ▶').evaluate().isEmpty) {
      await tocca(tester, find.text('AVANTI ▶'));
    }
    await foto(tester, '08-scheda-giocatore');
    await tocca(tester, find.text('GENERA IL PIANO ▶'));
    await foto(tester, '09-caricamento');
    await attendi(tester, find.text('PIANO PRONTO!'));
    await foto(tester, '10-piano-pronto');
    await tocca(tester, find.text('INIZIA ▶'));
    await attendi(tester, find.text('Seduta completata'));
    await foto(tester, '11-oggi');
  });

  testWidgets('recap e nuovo ciclo', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = pianoDiProva();
    chiudiSettimana(piano, 1);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await prepara(tester, dir);
    await tocca(tester, find.text('NORMALE'));
    await foto(tester, '12-recap');
    await tocca(tester, find.text('ADATTA'));
    await attendi(tester, find.text('ANTEPRIMA · SETTIMANA 2'));
    await foto(tester, '13-adatta');
    await tester.scrollUntilVisible(find.text('CONFERMA ▶'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await foto(tester, '14-anteprima');
    await tester.dragUntilVisible(find.text('SOLO 1 SETTIMANA'), find.byType(ListView), const Offset(0, 300));
    await tocca(tester, find.text('SOLO 1 SETTIMANA'));
    await tester.dragUntilVisible(find.text('CONFERMA ▶'), find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await foto(tester, '15-ponte');
  });

  testWidgets('card da condividere', skip: salta != null, (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await prepara(tester, dir);
    final piano = pianoDiProva();
    chiudiSettimana(piano, 1);
    final a = calendario(piano).first;
    await tester.pumpWidget(RepaintBoundary(
      key: const Key('schermo'),
      child: MaterialApp(theme: Arcade.tema(), home: PaginaRiepilogo(piano: piano, allenamento: a)),
    ));
    await tester.pumpAndSettle();
    await foto(tester, '16-card-condividi');
  });
}
