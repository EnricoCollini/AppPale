import 'dart:convert';
import 'dart:io';

import 'package:apppale_palestra/archivio.dart';
import 'package:apppale_palestra/main.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';

/// Il piano si legge da file (I/O vero): si aspetta che lo spinner sparisca.
Future<void> attendiCaricamento(WidgetTester tester) async {
  for (var i = 0; i < 50 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('senza piano chiede di importarlo', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('Importa il piano JSON'), findsOneWidget);
  });

  testWidgets('con un piano mostra la prossima seduta e le ultime serie', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final d = jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Map<String, dynamic>;
    final piano = d['piano'] as Map<String, dynamic>;
    piano['profilo'] = {};
    for (final s in (piano['blocchi'][0]['sedute'] as List)) {
      (s as Map).remove('esiti');
    }
    // seduta A della settimana 2 ancora da fare: la panca deve ricordare la settimana 1
    final panca = piano['blocchi'][0]['sedute'][0]['esercizi'][0] as Map;
    (panca['log'] as List).removeWhere((v) => v['settimana'] == 2);
    piano['blocchi'][0]['sedute'][0]['esiti'] = [
      {'settimana': 1, 'stato': 'completata'},
    ];
    piano['blocchi'][0]['sedute'][1]['esiti'] = [
      {'settimana': 1, 'stato': 'completata'},
    ];
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('A'), findsOneWidget);
    expect(find.textContaining('Ultime: 60×8  60×8  60×7'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Seduta completata'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Seduta completata'), findsOneWidget);
    // registro una serie e chiudo la seduta: si passa alla prossima e il file è salvato
    await tester.scrollUntilVisible(find.text('S1').first, -300, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField).at(0), '62,5');
    await tester.enterText(find.byType(TextField).at(1), '8');
    await tester.scrollUntilVisible(find.text('Seduta completata'), 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seduta completata'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync());
    final a = salvato['blocchi'][0]['sedute'][0];
    final voce = (a['esercizi'][0]['log'] as List).firstWhere((v) => v['settimana'] == 2);
    expect(voce['serie'], [
      {'kg': 62.5, 'ripetizioni': 8},
    ]);
    expect((a['esiti'] as List).last['stato'], 'completata');
  });
}
