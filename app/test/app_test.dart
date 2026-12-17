import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/ricerca.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_ui/material_ui.dart';

/// Il piano si legge da file (I/O vero): si aspetta che lo spinner sparisca.
Future<void> attendiCaricamento(WidgetTester tester) async {
  for (var i = 0; i < 200 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  // lascia finire il resto dell'I/O (catalogo, piano)
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

void main() {
  SpriteEsercizio.animazioniAttive = false;
  testWidgets('senza piano parte l\'onboarding (o si importa un JSON)', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('START ▶'), findsOneWidget);
    expect(find.text('HO GIÀ UN PIANO JSON'), findsOneWidget);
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
    // il recap della settimana 1 è già stato fatto
    piano['recap_settimane'] = [
      {'settimana': 1, 'fatica': 'normale', 'scelta': 'mantieni'},
    ];
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('A'), findsOneWidget);
    expect(find.textContaining('Ultime: 60×8  60×8  60×7'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Seduta completata'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Seduta completata'), findsOneWidget);
    // registro una serie e chiudo la seduta: si passa alla prossima e il file è salvato
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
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
    // card di fine seduta
    expect(find.text('SEDUTA FATTA!'), findsOneWidget);
    expect(find.text('★ SESSIONE COMPLETATA ★'), findsOneWidget);
    expect(find.text('SALVA'), findsOneWidget);
    await tester.tap(find.text('FINE'));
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

  testWidgets('swap per tutto il piano dalla scheda dell\'esercizio', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final d = jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Map<String, dynamic>;
    final piano = d['piano'] as Map<String, dynamic>;
    for (final s in (piano['blocchi'][0]['sedute'] as List)) {
      (s as Map).remove('esiti');
      for (final ex in s['esercizi'] as List) {
        (ex as Map)['log'] = [];
      }
    }
    final panca = piano['blocchi'][0]['sedute'][0]['esercizi'][0] as Map;
    panca['e1rm_kg'] = 75.0;
    panca['alternative'] = [
      {'id': 'dumbbell_bench_press', 'nome': 'Panca piana con manubri', 'attrezzatura': ['manubri', 'panca'], 'gruppi': {'pettorali': 1}, 'e1rm_kg': 50.0, 'passo_kg': 2.0},
    ];
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tester.tap(find.byTooltip('Cambia esercizio').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('~40 kg'), findsOneWidget);
    await tester.tap(find.text('Per tutto il piano'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sostituisci'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('Panca piana con manubri'), findsOneWidget);
    expect(find.text('Al posto di Panca piana con bilanciere'), findsOneWidget);
    expect(find.textContaining('40 kg suggeriti'), findsOneWidget);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync());
    expect(salvato['profilo']['esercizi_esclusi'], ['barbell_bench_press']);
  });

  testWidgets('aggiungo un esercizio cercandolo nel catalogo', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final d = jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Map<String, dynamic>;
    final piano = d['piano'] as Map<String, dynamic>;
    piano['parametri'] = {'stime_e1rm': {'dumbbell_lateral_raise': 20.0}};
    for (final s in (piano['blocchi'][0]['sedute'] as List)) {
      (s as Map).remove('esiti');
      for (final ex in s['esercizi'] as List) {
        (ex as Map)['log'] = [];
      }
    }
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tester.scrollUntilVisible(find.text('Aggiungi esercizio'), 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi esercizio'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(PaginaRicerca), matching: find.byType(TextField)), 'alzate laterali manubri');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alzate laterali con manubri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('Alzate laterali con manubri', skipOffstage: false), findsOneWidget);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync());
    final ids = [for (final ex in salvato['blocchi'][0]['sedute'][0]['esercizi']) ex['esercizio']['id']];
    expect(ids, contains('dumbbell_lateral_raise'));
  });
}
