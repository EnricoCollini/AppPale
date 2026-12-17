// L'app completa: onboarding -> piano generato sul telefono, recap di fine
// settimana, nuovo ciclo generato sul telefono.

import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/motore/dati.dart';
import 'package:apppale_app/motore/planner.dart';
import 'package:apppale_app/recap.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show attendiCaricamento;

final db = DatiMotore.daJson(File('assets/motore/motore.json').readAsStringSync());

Json pianoDiProva({int settimane = 4}) => jsonDecode(jsonEncode(generaPiano(db, {
      'sesso': 'M',
      'eta': 30,
      'peso_kg': 80,
      'giorni': 3,
      'esperienza': 'novizio',
    }, settimane: settimane, seed: 7))) as Json;

/// Chiude tutte le sedute della settimana registrando i kg proposti.
void chiudiSettimana(Json piano, int settimana) {
  for (final a in calendario(piano).where((a) => a.settimana == settimana)) {
    for (final ex in esercizi(a.seduta)) {
      final p = prescrizione(ex, settimana);
      final kg = numero(p['carico_kg']);
      final rip = ripetizioniIndicative(ex, settimana) ?? 8;
      registraSerie(ex, settimana, [for (var i = 0; i < (intero(p['serie']) ?? 3); i++) {'kg': kg, 'ripetizioni': rip}], data: '2026-12-1$settimana');
    }
    impostaEsito(a.seduta, settimana, 'completata', data: '2026-12-1$settimana');
  }
}

Future<void> tocca(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) await tester.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Aspetta il lavoro vero (I/O, generazione) e l'interfaccia che si assesta.
Future<void> attendi(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

void main() {
  SpriteEsercizio.animazioniAttive = false;

  test('recap: compare a settimana chiusa, non sull\'ultima, sparisce quando è fatto', () {
    final piano = pianoDiProva();
    expect(settimanaDaRecap(piano), isNull);
    chiudiSettimana(piano, 1);
    expect(settimanaDaRecap(piano), 1);
    final d = datiRecap(piano, 1);
    expect(d.completate, 3);
    expect(d.volumePct, 100);
    expect(d.tonnellaggio, greaterThan(0));
    salvaRecap(piano, d, fatica: 'stanco', scelta: 'mantieni');
    expect(settimanaDaRecap(piano), isNull);
    expect((piano['feedback'] as Map)['fatica'], 4);
    expect(recapSalvati(piano).single['volume_pct'], 100);
    // l'ultima settimana del piano non ha recap: c'è il nuovo ciclo
    for (final w in [2, 3, 4]) {
      chiudiSettimana(piano, w);
    }
    expect(settimanaDaRecap(piano), isNull);
    expect(settimanaInCorso(piano), isNull);
  });

  testWidgets('onboarding: dalle domande al piano generato sul telefono', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tocca(tester, find.text('START ▶'));
    await tester.enterText(find.byType(TextField), 'Enrico');
    var passi = 0;
    while (find.text('GENERA IL PIANO ▶').evaluate().isEmpty && passi++ < 20) {
      if (find.text('INTERMEDIO ★★★').evaluate().isNotEmpty) await tocca(tester, find.text('INTERMEDIO ★★★'));
      if (find.text('4').evaluate().isNotEmpty && find.text('GIORNI A SETTIMANA').evaluate().isNotEmpty) await tocca(tester, find.text('4'));
      await tocca(tester, find.text('AVANTI ▶'));
    }
    expect(find.text('Enrico'), findsOneWidget); // scheda giocatore
    await tocca(tester, find.text('GENERA IL PIANO ▶'));
    await attendi(tester, find.text('PIANO PRONTO!'));
    expect(find.text('PIANO PRONTO!'), findsOneWidget);
    await tocca(tester, find.text('INIZIA ▶'));
    await attendi(tester, find.text('Seduta completata'));
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Map;
    expect(salvato['profilo']['nome'], 'Enrico');
    expect(salvato['parametri']['giorni_pesi'], 4);
    expect(salvato['parametri']['livello_nome'], 'intermedio');
    expect((salvato['blocchi'] as List).first['sedute'], hasLength(4));
  });

  testWidgets('recap di fine settimana: fatica e mantieni il piano', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = pianoDiProva();
    chiudiSettimana(piano, 1);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('SETTIMANA 1 COMPLETATA!'), findsOneWidget);
    await tocca(tester, find.text('STANCO'));
    await tocca(tester, find.text('MANTIENI ▶'));
    await attendi(tester, find.text('Seduta completata'));
    expect(find.text('SETTIMANA 1 COMPLETATA!'), findsNothing);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Map;
    expect(salvato['recap_settimane'][0]['fatica'], 'stanco');
    expect(salvato['feedback']['fatica'], 4);
  });

  testWidgets('fine ciclo: il ciclo successivo si genera sul telefono', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = pianoDiProva();
    for (final w in [1, 2, 3, 4]) {
      chiudiSettimana(piano, w);
    }
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('CICLO FINITO!'), findsOneWidget);
    await tocca(tester, find.text('Nuovo ciclo'));
    await attendi(tester, find.text('SOLLEVATE'));
    expect(find.text('SOLLEVATE'), findsOneWidget);
    await tocca(tester, find.text('GENERA IL CICLO ▶'));
    await attendi(tester, find.text('Seduta completata'));
    final nuovo = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Map;
    expect(nuovo['generazione']['modalita'], 'continuazione');
    expect(nuovo['generazione']['piano_precedente_id'], piano['id']);
    expect(nuovo['continuita']['sedute_eseguite'], 12);
    expect(File('${dir.path}/piano.bak.json').existsSync(), isTrue);
  });
}
