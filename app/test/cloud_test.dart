// Accesso obbligatorio, profilo e piano sul cloud, con un cloud finto in
// memoria che salva come Firestore (piano senza diario + una scheda per
// seduta, chiavi in ordine alfabetico). Firebase vero non gira nei test.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/accesso.dart';
import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/cloud.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_test.dart' show attendiCaricamento;
import 'arcade_test.dart' show attendi, chiudiSettimana, pianoDiProva, tocca;

class Utente {
  Utente(this.uid, this.nome, this.password);
  final String uid, nome;
  String password;
  Json profilo = {};
  final misure = <String, Json>{};
  Json? base;
  Map<String, Json> sedute = {};
  String? modificatoIl;
}

class CloudFinto implements Cloud {
  CloudFinto();
  final utenti = <String, Utente>{};
  final _cambi = StreamController<Account?>.broadcast();
  Utente? dentro;
  String? email;
  int invii = 0;
  final resetChiesti = <String>[];

  Utente crea(String email, String password, {String nome = 'Enrico', Json? piano, String modificatoIl = '2026-12-17T10:00:00Z'}) {
    final u = utenti[email] = Utente('u${utenti.length + 1}', nome, password);
    if (piano != null) _salva(u, piano, modificatoIl);
    return u;
  }

  void _salva(Utente u, Json piano, String quando) {
    final d = dividiPiano(piano);
    // come Firestore: mappe con le chiavi in ordine
    u.base = jsonDecode(canonico(d.base)) as Json;
    u.sedute = {for (final e in d.sedute.entries) e.key: jsonDecode(canonico(e.value)) as Json};
    u.modificatoIl = quando;
  }

  @override
  Account? get account => dentro == null ? null : Account(uid: dentro!.uid, nome: dentro!.nome, email: email, conPassword: true);
  @override
  Stream<Account?> get cambiAccount => _cambi.stream;

  Account _entra(String e, Utente u) {
    dentro = u;
    email = e;
    _cambi.add(account);
    return account!;
  }

  @override
  Future<Account?> accediGoogle() async => throw const ErroreCloud('Google non c\'è nei test');
  @override
  Future<Account> accediEmail(String email, String password) async {
    final u = utenti[email.trim()];
    if (u == null || u.password != password) throw ErroreCloud(messaggioAccesso('invalid-credential'));
    return _entra(email.trim(), u);
  }

  @override
  Future<Account> registrati(String nome, String email, String password) async {
    if (utenti.containsKey(email.trim())) throw ErroreCloud(messaggioAccesso('email-already-in-use'));
    final u = utenti[email.trim()] = Utente('u${utenti.length + 1}', nome.trim(), password);
    return _entra(email.trim(), u);
  }

  @override
  Future<void> recuperaPassword(String email) async => resetChiesti.add(email.trim());
  @override
  Future<void> esci() async {
    dentro = null;
    _cambi.add(null);
  }

  @override
  Future<void> eliminaTutto({String? password}) async {
    final u = dentro!;
    if (password != u.password) throw ErroreCloud(messaggioAccesso('wrong-password'));
    utenti.remove(email);
    dentro = null;
    _cambi.add(null);
  }

  @override
  Future<CopiaCloud?> scarica() async {
    final u = dentro!;
    if (u.base == null) return null;
    return CopiaCloud(piano: unisciPiano(u.base!, u.sedute), modificatoIl: u.modificatoIl!);
  }

  @override
  Future<void> carica(Json piano, String modificatoIl) async {
    invii++;
    _salva(dentro!, piano, modificatoIl);
  }

  @override
  Future<void> archiviaPiano() async => dentro!.base = null;
  @override
  Future<Json> profilo() async => {...dentro!.profilo, 'nome': dentro!.nome};
  @override
  Future<void> salvaProfilo(Json campi) async => dentro!.profilo.addAll(campi);
  @override
  Future<List<Json>> misure() async => dentro!.misure.values.toList();
  @override
  Future<void> salvaMisura(Json misura) async => dentro!.misure[misura['data'] as String] = misura;
  @override
  Future<void> eliminaMisura(String data) async => dentro!.misure.remove(data);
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

Future<void> entra(WidgetTester tester, String email, String password) async {
  await tester.enterText(find.byKey(const ValueKey('campo-email')), email);
  await tester.enterText(find.byKey(const ValueKey('campo-password')), password);
  await tester.tap(find.text('ENTRA ▶'));
  await tester.pump();
  await attendiCaricamento(tester);
}

void main() {
  SpriteEsercizio.animazioniAttive = false;

  group('piano diviso in sedute', () {
    test('si divide e torna identico', () {
      final p = comeJson(pianoDiProva(settimane: 12));
      for (final w in [1, 2, 3]) {
        chiudiSettimana(p, w);
      }
      final d = dividiPiano(p);
      expect(d.sedute.length, 9); // 3 sedute a settimana, 3 settimane
      expect(d.sedute.keys.first, matches(RegExp(r'^.+@1$')));
      final s = d.sedute.values.first;
      expect(s['stato'], 'completata');
      expect((s['esercizi'] as List).first['voci'], isNotEmpty);
      // nel piano non resta niente del diario
      for (final a in calendario(d.base)) {
        expect(esitoSeduta(a.seduta, a.settimana), isNull);
      }
      expect(canonico(unisciPiano(d.base, d.sedute)), canonico(p));
      // anche con le chiavi in un altro ordine è lo stesso piano
      expect(stessoPiano(jsonDecode(canonico(p)) as Json, p), isTrue);
    });

    test('il piano senza diario sta in un documento di Firestore anche a fine ciclo', () {
      final p = comeJson(pianoDiProva(settimane: 12));
      for (var w = 1; w <= 12; w++) {
        chiudiSettimana(p, w);
      }
      final d = dividiPiano(p);
      expect(jsonEncode(d.base).length, lessThan(maxPianoLeggibile));
      expect(d.sedute.values.map((s) => jsonEncode(s).length).reduce((a, b) => a > b ? a : b), lessThan(20000));
    });
  });

  test('errori di Google sempre con un messaggio', () {
    expect(messaggioGoogle('canceled', null), 'Accesso con Google annullato.');
    expect(messaggioGoogle('canceled', '[16] Account reauth failed.'), contains('impronta SHA-1'));
    expect(messaggioGoogle('clientConfigurationError', null), contains('google-services.json'));
    expect(messaggioGoogle('unknownError', 'boh'), contains('boh'));
  });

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
      expect(decidi(locale: a, remoto: cop(b, 't2'), st: StatoCloud()), Azione.conflitto);
      expect(decidi(locale: a, remoto: cop(jsonDecode(canonico(a)) as Json, 't2'), st: StatoCloud()), Azione.niente);
    });
  });

  testWidgets('senza Firebase: niente accesso, l\'app va offline come prima', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('START ▶'), findsOneWidget);
    expect(find.byType(PaginaAccesso), findsNothing);
  });

  testWidgets('senza account si vede solo la pagina di accesso; password sbagliata e recupero', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final cloud = CloudFinto()..crea('e@example.com', 'segreta1');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    expect(find.byType(PaginaAccesso), findsOneWidget);
    expect(find.text('START ▶'), findsNothing);

    await entra(tester, 'e@example.com', 'sbagliata');
    expect(find.textContaining('Email o password sbagliate.'), findsOneWidget);

    await tocca(tester, find.text('Password dimenticata?'));
    await tester.pumpAndSettle();
    expect(cloud.resetChiesti, ['e@example.com']);
    expect(find.textContaining('link per scegliere una password nuova'), findsOneWidget);

    // campi controllati prima di chiamare il cloud
    await tester.enterText(find.byKey(const ValueKey('campo-email')), 'non-una-email');
    await tocca(tester, find.text('ENTRA ▶'));
    expect(find.text('Email non valida'), findsOneWidget);
  });

  testWidgets('nuovo account: si registra e parte l\'onboarding', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final cloud = CloudFinto();
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await tocca(tester, find.text('NUOVO ACCOUNT'));
    await tester.enterText(find.byKey(const ValueKey('campo-nome')), 'Giulia');
    await tester.enterText(find.byKey(const ValueKey('campo-email')), 'g@example.com');
    await tester.enterText(find.byKey(const ValueKey('campo-password')), 'abcdef');
    await tester.tap(find.text('CREA ACCOUNT ▶'));
    await tester.pump();
    await attendiCaricamento(tester);
    expect(cloud.utenti['g@example.com']!.nome, 'Giulia');
    expect(find.text('START ▶'), findsOneWidget);
    expect(find.text('PROFILO'), findsOneWidget);
  });

  testWidgets('telefono nuovo: entri e ritrovi il piano con il diario', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = comeJson(pianoDiProva());
    chiudiSettimana(piano, 1);
    final cloud = CloudFinto();
    final u = cloud.crea('e@example.com', 'segreta1', piano: piano);
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await entra(tester, 'e@example.com', 'segreta1');
    await attendi(tester, find.text('SETTIMANA 1 COMPLETATA!'));
    await lascia(tester);
    final salvato = jsonDecode(File('${dir.path}/utenti/${u.uid}/piano.json').readAsStringSync()) as Json;
    expect(salvato['id'], piano['id']);
    expect(statoSedute(salvato).completate, 3);
  });

  testWidgets('due account sullo stesso telefono non si vedono i piani', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = comeJson(pianoDiProva());
    final cloud = CloudFinto();
    cloud.crea('a@example.com', 'segreta1', piano: piano);
    cloud.crea('b@example.com', 'segreta2', nome: 'Bea');
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await entra(tester, 'a@example.com', 'segreta1');
    await lascia(tester);
    expect(find.text('START ▶'), findsNothing);

    await tocca(tester, find.byTooltip('Profilo'));
    await attendi(tester, find.text('ESCI'));
    await tocca(tester, find.text('ESCI'));
    await lascia(tester);
    expect(find.byType(PaginaAccesso), findsOneWidget);

    await entra(tester, 'b@example.com', 'segreta2');
    await lascia(tester);
    expect(find.text('START ▶'), findsOneWidget);
  });

  testWidgets('con l\'account: modifiche sul cloud, peso nel profilo, poi elimina tutto', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = comeJson(pianoDiProva());
    chiudiSettimana(piano, 1);
    final cloud = CloudFinto();
    final u = cloud.crea('e@example.com', 'segreta1', piano: piano);
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await entra(tester, 'e@example.com', 'segreta1');
    await attendi(tester, find.text('MANTIENI ▶'));
    await lascia(tester);
    final prima = cloud.invii;
    // il recap cambia il piano: parte subito l'invio
    await tocca(tester, find.text('MANTIENI ▶'));
    await lascia(tester);
    await lascia(tester, secondi: 6);
    expect(cloud.invii, greaterThan(prima));
    expect((unisciPiano(u.base!, u.sedute)['recap_settimane'] as List).single['settimana'], 1);
    expect(u.sedute.length, 3);

    // profilo: peso nuovo, va anche nel piano
    await tocca(tester, find.byTooltip('Profilo'));
    await attendi(tester, find.text('SEGNA PESO E MISURE'));
    expect(find.text('80 kg'), findsOneWidget); // dal piano
    await tocca(tester, find.text('SEGNA PESO E MISURE'));
    await tester.enterText(find.byKey(const ValueKey('misura-peso')), '78,5');
    await tester.enterText(find.byKey(const ValueKey('misura-vita')), '84');
    await tocca(tester, find.text('Salva'));
    await lascia(tester);
    expect(u.misure.values.single['peso_kg'], 78.5);
    expect(u.misure.values.single['vita_cm'], 84.0);
    expect(find.text('78.5 kg'), findsWidgets);

    // elimina tutto: serve la password
    await tocca(tester, find.text('Elimina account e tutti i miei dati'));
    await tester.enterText(find.byKey(const ValueKey('password-elimina')), 'segreta1');
    await tocca(tester, find.text('Elimina tutto'));
    await lascia(tester);
    expect(find.byType(PaginaAccesso), findsOneWidget);
    expect(cloud.utenti, isEmpty);
    await lascia(tester);
    expect(Directory('${dir.path}/utenti/${u.uid}').existsSync(), isFalse);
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
    final cloud = CloudFinto();
    final u = cloud.crea('e@example.com', 'segreta1', piano: remoto, modificatoIl: '2026-12-17T08:00:00Z');
    final mia = Directory('${dir.path}/utenti/${u.uid}')..createSync(recursive: true);
    File('${mia.path}/piano.json').writeAsStringSync(jsonEncode(locale));
    File('${mia.path}/cloud.json').writeAsStringSync(jsonEncode({'sincronizzato': 't0', 'sporco': true, 'modificato_il': 't1'}));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir), cloud: cloud));
    await tester.pumpAndSettle();
    await entra(tester, 'e@example.com', 'segreta1');
    await attendi(tester, find.text('Due versioni del piano'));
    expect(find.textContaining('6 sedute fatte su 12'), findsOneWidget);
    await tocca(tester, find.text('Usa il cloud'));
    await lascia(tester);
    await lascia(tester);
    final salvato = jsonDecode(File('${mia.path}/piano.json').readAsStringSync()) as Json;
    expect(statoSedute(salvato).completate, 6);
    expect(File('${mia.path}/piano.bak.json').existsSync(), isTrue);
  });
}
