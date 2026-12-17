// Login facoltativo e copia del piano sul cloud, con un cloud finto in memoria
// (Firebase vero non gira nei test).

import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/cloud.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show attendiCaricamento;
import 'arcade_test.dart' show attendi, chiudiSettimana, pianoDiProva, tocca;

class CloudFinto implements Cloud {
  CloudFinto({this.copia, bool dentro = false}) : _account = dentro ? const Account(uid: 'u1', nome: 'Enrico', email: 'e@example.com') : null;
  Account? _account;
  CopiaCloud? copia;
  int invii = 0;
  bool eliminato = false;

  @override
  Account? get account => _account;
  @override
  Stream<Account?> get cambiAccount => const Stream.empty();
  @override
  Future<Account?> accedi() async => _account = const Account(uid: 'u1', nome: 'Enrico', email: 'e@example.com');
  @override
  Future<void> esci() async => _account = null;
  @override
  Future<void> eliminaAccount() async {
    copia = null;
    _account = null;
    eliminato = true;
  }

  @override
  Future<CopiaCloud?> scarica() async => copia;
  @override
  Future<void> carica(Json piano, String modificatoIl) async {
    invii++;
    // come Firestore: passa dal JSON compresso
    copia = CopiaCloud(piano: decomprimi(comprimi(piano)), modificatoIl: modificatoIl);
  }
}

/// Lascia finire I/O e timer (anche quello da 4 secondi dell'invio al cloud).
Future<void> lascia(WidgetTester tester, {int secondi = 0}) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(Duration(milliseconds: secondi * 1000 ~/ 10 + 10));
  }
  await tester.pumpAndSettle();
}

Json comeJson(Json p) => jsonDecode(jsonEncode(p)) as Json;

void main() {
  SpriteEsercizio.animazioniAttive = false;

  group('chi vince tra telefono e cloud', () {
    final a = comeJson(pianoDiProva());
    final b = comeJson(pianoDiProva())..['avvisi'] = ['altro'];
    CopiaCloud cop(Json p, String t) => CopiaCloud(piano: p, modificatoIl: t);

    test('casi semplici', () {
      expect(decidi(locale: null, remoto: null, st: StatoCloud()), Azione.niente);
      expect(decidi(locale: a, remoto: null, st: StatoCloud()), Azione.invia);
      expect(decidi(locale: null, remoto: cop(a, 't1'), st: StatoCloud()), Azione.prendi);
      expect(decidi(locale: null, remoto: cop(a, 't1'), st: StatoCloud(ricominciato: true)), Azione.niente);
    });
    test('il cloud è quello che conosco', () {
      expect(decidi(locale: a, remoto: cop(a, 't1'), st: StatoCloud(sincronizzato: 't1')), Azione.niente);
      expect(decidi(locale: b, remoto: cop(a, 't1'), st: StatoCloud(sincronizzato: 't1', sporco: true)), Azione.invia);
    });
    test('il cloud è cambiato da un altro telefono', () {
      expect(decidi(locale: a, remoto: cop(b, 't2'), st: StatoCloud(sincronizzato: 't1')), Azione.prendi);
      expect(decidi(locale: a, remoto: cop(b, 't2'), st: StatoCloud(sincronizzato: 't1', sporco: true)), Azione.conflitto);
      // primo accesso su questo telefono con piani diversi: si chiede
      expect(decidi(locale: a, remoto: cop(b, 't2'), st: StatoCloud()), Azione.conflitto);
      expect(decidi(locale: a, remoto: cop(comeJson(a), 't2'), st: StatoCloud()), Azione.niente);
    });
    test('il piano compresso torna identico', () {
      final p = comeJson(pianoDiProva(settimane: 12));
      chiudiSettimana(p, 1);
      expect(jsonEncode(decomprimi(comprimi(p))), jsonEncode(p));
      expect(comprimi(p).length, lessThan(jsonEncode(p).length ~/ 4));
    });
  });

  testWidgets('senza Firebase: niente bottone di accesso, l\'app va come prima', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('START ▶'), findsOneWidget);
    expect(find.text('ACCEDI E RIPRENDI IL PIANO'), findsNothing);
  });

  testWidgets('telefono nuovo: accedi dal titolo e riprendi il piano dal cloud', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = comeJson(pianoDiProva());
    chiudiSettimana(piano, 1);
    final cloud = CloudFinto(copia: CopiaCloud(piano: piano, modificatoIl: '2026-12-17T10:00:00Z'));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await attendiCaricamento(tester);
    await tocca(tester, find.text('ACCEDI E RIPRENDI IL PIANO'));
    await attendi(tester, find.text('SETTIMANA 1 COMPLETATA!'));
    await lascia(tester);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Map;
    expect(salvato['id'], piano['id']);
    expect(jsonDecode(File('${dir.path}/cloud.json').readAsStringSync())['sincronizzato'], '2026-12-17T10:00:00Z');
  });

  testWidgets('con l\'account: le modifiche vanno sul cloud, poi esci ed elimina', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = comeJson(pianoDiProva());
    chiudiSettimana(piano, 1);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    final cloud = CloudFinto(dentro: true);
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await attendiCaricamento(tester);
    // all'avvio il cloud è vuoto: il piano del telefono parte subito
    expect(cloud.invii, 1);
    expect(cloud.copia!.piano['id'], piano['id']);
    // il recap cambia il piano: dopo qualche secondo parte l'invio
    await tocca(tester, find.text('MANTIENI ▶'));
    await lascia(tester);
    await lascia(tester, secondi: 6);
    expect(cloud.invii, 2);
    expect((cloud.copia!.piano['recap_settimane'] as List).single['settimana'], 1);

    await tocca(tester, find.byType(PopupMenuButton<String>));
    await tocca(tester, find.text('Account (Enrico)'));
    await attendi(tester, find.text('e@example.com'));
    expect(find.text('e@example.com'), findsOneWidget);
    await tocca(tester, find.text('Elimina account e dati sul cloud'));
    await tocca(tester, find.text('Elimina'));
    await attendi(tester, find.text('ACCEDI CON GOOGLE'));
    expect(cloud.eliminato, isTrue);
    expect(cloud.copia, isNull);
    // il piano sul telefono resta
    expect(File('${dir.path}/piano.json').existsSync(), isTrue);
  });

  testWidgets('due telefoni cambiati: si sceglie quale tenere', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final locale = comeJson(pianoDiProva());
    final remoto = comeJson(pianoDiProva());
    for (final w in [1, 2]) {
      chiudiSettimana(remoto, w);
    }
    remoto['recap_settimane'] = [
      {'settimana': 1, 'fatica': 'normale'},
      {'settimana': 2, 'fatica': 'normale'}
    ];
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(locale));
    File('${dir.path}/cloud.json').writeAsStringSync(jsonEncode({'sincronizzato': 't0', 'sporco': true, 'modificato_il': 't1'}));
    final cloud = CloudFinto(dentro: true, copia: CopiaCloud(piano: remoto, modificatoIl: '2026-12-17T08:00:00Z'));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await attendiCaricamento(tester);
    await attendi(tester, find.text('Due versioni del piano'));
    expect(find.textContaining('6 sedute fatte su 12'), findsOneWidget);
    await tocca(tester, find.text('Usa il cloud'));
    await lascia(tester);
    await lascia(tester);
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Json;
    expect(statoSedute(salvato).completate, 6);
    expect(File('${dir.path}/piano.bak.json').existsSync(), isTrue);
  });
}
