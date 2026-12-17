// Adattamento settimanale: stesso piano rigenerato da una settimana, cambio di
// split con la stessa rampa, settimana ponte, scarico dinamico.

import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/archivio.dart';
import 'package:apppale_app/diario.dart';
import 'package:apppale_app/main.dart';
import 'package:apppale_app/motore/adattamento.dart';
import 'package:apppale_app/motore/continuazione.dart';
import 'package:apppale_app/motore/planner.dart';
import 'package:apppale_app/sprite.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show PopupMenuButton, Scrollable;

import 'app_test.dart' show attendiCaricamento;
import 'arcade_test.dart' show attendi, chiudiSettimana, db, tocca;

Json intermedio({int settimane = 8, int giorni = 3}) => jsonDecode(jsonEncode(generaPiano(db, {
      'sesso': 'M',
      'eta': 32,
      'peso_kg': 80,
      'giorni': giorni,
      'esperienza': 'intermedio',
      'obiettivo': 'ipertrofia',
    }, settimane: settimane, seed: 11))) as Json;

Json comeJson(Json p) => jsonDecode(jsonEncode(p)) as Json;

List<String> tipi(Json piano) => [for (final w in settimaneDelPiano(piano)) w.$3 ? 'ponte' : w.$2];

Set<String> principali(Json piano, int settimana) => {
      for (final a in calendario(piano).where((a) => a.settimana == settimana))
        for (final ex in esercizi(a.seduta))
          if (ex['ruolo'] == 'principale') (ex['esercizio'] as Map)['id'] as String
    };

int serie(Json piano, int settimana) {
  var tot = 0;
  for (final a in calendario(piano).where((a) => a.settimana == settimana)) {
    for (final ex in esercizi(a.seduta)) {
      tot += intero(prescrizione(ex, settimana)['serie']) ?? 0;
    }
  }
  return tot;
}

/// Registra la settimana rifacendo i kg di [daSettimana] (esercizi fermi).
void chiudiFermo(Json piano, int settimana, int daSettimana) {
  for (final a in calendario(piano).where((a) => a.settimana == settimana)) {
    for (final ex in esercizi(a.seduta)) {
      final v = voceDiario(ex, daSettimana);
      if (v != null) registraSerie(ex, settimana, [for (final s in serieVoce(v)) Map<String, dynamic>.from(s)], data: '2026-12-20');
    }
    impostaEsito(a.seduta, settimana, 'completata', data: '2026-12-20');
  }
}

void main() {
  SpriteEsercizio.animazioniAttive = false;

  test('senza adattamenti il piano di un intermedio ha lo scarico alla 4 e alla 8', () {
    final p = intermedio();
    expect(tipi(p), ['carico', 'carico', 'carico', 'scarico', 'carico', 'carico', 'carico', 'scarico']);
    // tutto fatto al 100%: lo scarico resta dov'è
    chiudiSettimana(p, 1);
    chiudiSettimana(p, 2);
    expect(riprogrammaScarico(db, p, dalla: 3, volumePct: {1: 100, 2: 100}), isNull);
  });

  test('cambio di split dalla settimana 2: stesso piano, stessa rampa, principali e carichi tenuti', () {
    final p = intermedio();
    chiudiSettimana(p, 1);
    final prima = comeJson(p);
    final n = comeJson(adattaPiano(db, p, dalla: 2, modifiche: {'metodologia': 'push_pull_legs'}, volumePct: {1: 100}, data: '2026-12-17'));

    expect(n['id'], prima['id']);
    expect((n['parametri'] as Map)['settimane'], 8);
    expect((n['parametri'] as Map)['split'], 'push_pull_legs');
    expect(tipi(n), tipi(prima), reason: 'lo scarico resta alla 4 e alla 8');
    // la settimana 1 con il suo diario non cambia
    final b1 = (n['blocchi'] as List).first as Map;
    expect([for (final w in b1['settimane'] as List) w['settimana']], [1]);
    expect(calendario(n).where((a) => a.settimana == 1).map((a) => a.seduta['nome']).toList(),
        calendario(prima).where((a) => a.settimana == 1).map((a) => a.seduta['nome']).toList());
    expect(esercizi(calendario(n).first.seduta).first['log'], isNotEmpty);
    // la settimana 2 riprende la rampa: stesso blocco, una settimana di carico già fatta
    final b2 = (n['blocchi'] as List)[1] as Map;
    expect(b2['rampa'], 0);
    expect(b2['k_inizio'], 1);
    expect(b2['indice'], 2);
    expect((b2['sedute'] as List).first['seduta_id'], startsWith('b2-'));
    // gli esercizi principali passano nei giorni del nuovo split
    final tenuti = principali(n, 2).intersection(principali(prima, 1));
    expect(tenuti.length, greaterThanOrEqualTo(2), reason: 'principali prima ${principali(prima, 1)}, dopo ${principali(n, 2)}');
    // il carico parte dal diario: per un principale tenuto il kg è quello cresciuto di una settimana, non quello di partenza
    final eid = tenuti.first;
    final exNuovo = [for (final a in calendario(n).where((a) => a.settimana == 2)) ...esercizi(a.seduta)]
        .firstWhere((ex) => (ex['esercizio'] as Map)['id'] == eid);
    expect(exNuovo['fonte_carico'], 'storico');
    expect(numero(prescrizione(exNuovo, 2)['carico_kg']), greaterThan(0));
    // storico dell'adattamento
    final a = (n['adattamenti'] as List).single as Map;
    expect(a['settimana'], 2);
    expect(a['split'], 'push_pull_legs');
    expect(a['scarico_settimana'], 4);
    // il piano adattato funziona ancora col ciclo successivo
    chiudiSettimana(n, 2);
    final dopo = continuaPiano(db, n, seed: 3, finoASettimana: 2);
    expect((dopo['blocchi'] as List), isNotEmpty);
  });

  test('due cambi di split di fila: ogni cambio apre un nuovo tratto', () {
    var p = intermedio();
    chiudiSettimana(p, 1);
    p = comeJson(adattaPiano(db, p, dalla: 2, modifiche: {'metodologia': 'push_pull_legs'}, volumePct: {1: 100}));
    chiudiSettimana(p, 2);
    p = comeJson(adattaPiano(db, p, dalla: 3, modifiche: {'giorni': 4, 'metodologia': 'phul'}, volumePct: {1: 100, 2: 100}));
    expect((p['parametri'] as Map)['split'], 'phul');
    expect(calendario(p).where((a) => a.settimana == 3).length, 4);
    expect(calendario(p).where((a) => a.settimana == 2).length, 3);
    expect(tipi(p), ['carico', 'carico', 'carico', 'scarico', 'carico', 'carico', 'carico', 'scarico']);
    expect((p['adattamenti'] as List).length, 2);
    final ids = [for (final a in calendario(p)) a.chiave];
    expect(ids.toSet().length, ids.length, reason: 'id delle sedute unici');
  });

  test('settimana ponte: 2 full body a un terzo del volume, poi il piano di prima', () {
    final p = intermedio(giorni: 4);
    chiudiSettimana(p, 1);
    final n = comeJson(adattaPiano(db, p, dalla: 2, modifiche: {'giorni': 2}, soloProssima: true, volumePct: {1: 100}));
    expect((n['parametri'] as Map)['settimane'], 9);
    expect(tipi(n)[1], 'ponte');
    expect(calendario(n).where((a) => a.settimana == 2).length, 2);
    expect(serie(n, 2), lessThanOrEqualTo((serie(p, 2) / 3).ceil() + 4));
    // dopo il ponte tornano le 4 sedute del piano, con la stessa rampa
    expect(calendario(n).where((a) => a.settimana == 3).length, 4);
    expect((n['parametri'] as Map)['split'], (p['parametri'] as Map)['split']);
    final b3 = bloccoDellaSettimana(n, 3)!;
    expect(b3['k_inizio'], 1);
    expect(tipi(n).where((t) => t == 'scarico'), isNotEmpty);
    expect((n['adattamenti'] as List).single['tipo'], 'ponte');
  });

  test('settimana fatta a metà: vale come scarico e lo scarico programmato si sposta', () {
    final p = intermedio();
    chiudiSettimana(p, 1);
    chiudiSettimana(p, 2);
    chiudiSettimana(p, 3);
    final n = riprogrammaScarico(db, p, dalla: 4, volumePct: {1: 100, 2: 100, 3: 50});
    expect(n, isNotNull);
    // come nell'esempio del documento: la 4 diventa carico, lo scarico va alla 7
    expect(tipi(comeJson(n!)), ['carico', 'carico', 'carico', 'carico', 'carico', 'carico', 'scarico', 'carico']);
    expect(bloccoDellaSettimana(n, 4)!['rampa'], 1);
    expect(bloccoDellaSettimana(n, 4)!['k_inizio'], 0);
    expect((n['adattamenti'] as List).single['tipo'], 'scarico');
    // settimane al 70%: valgono mezza, lo scarico arriva più tardi
    final m = riprogrammaScarico(db, p, dalla: 4, volumePct: {1: 70, 2: 70, 3: 70});
    expect(tipi(comeJson(m!)).sublist(3, 5), ['carico', 'carico']);
  });

  test('stanco con un principale fermo: lo scarico si anticipa', () {
    final p = intermedio();
    chiudiSettimana(p, 1);
    chiudiFermo(p, 2, 1);
    expect(riprogrammaScarico(db, p, dalla: 3, volumePct: {1: 100, 2: 100}, fatica: 'normale'), isNull);
    final n = riprogrammaScarico(db, p, dalla: 3, volumePct: {1: 100, 2: 100}, fatica: 'stanco');
    expect(n, isNotNull);
    final t = tipi(comeJson(n!));
    expect(t[2], 'scarico');
    // lo scarico in testa al nuovo tratto ha comunque i carichi
    final kg = [
      for (final a in calendario(n).where((a) => a.settimana == 3))
        for (final ex in esercizi(a.seduta))
          if (ex['ruolo'] == 'principale') numero(prescrizione(ex, 3)['carico_kg'])
    ];
    expect(kg.whereType<double>(), isNotEmpty);
  });

  test('adattare dalla settimana 1 senza cambi rigenera lo stesso numero di sedute', () {
    final p = intermedio(settimane: 4);
    final n = comeJson(adattaPiano(db, p, dalla: 1, modifiche: {'durata_seduta_min': 45}));
    expect(tipi(n), tipi(p));
    expect((n['profilo'] as Map)['durata_seduta_min'], 45);
    expect(() => adattaPiano(db, p, dalla: 5), throwsA(isA<ErrorePiano>()));
  });

  testWidgets('recap con settimana a metà: MANTIENI sposta lo scarico', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = intermedio();
    chiudiSettimana(piano, 1);
    chiudiSettimana(piano, 2);
    // settimana 3: una seduta fatta, le altre saltate
    final w3 = calendario(piano).where((a) => a.settimana == 3).toList();
    chiudiSettimana(piano, 3);
    for (final a in w3.skip(1)) {
      for (final ex in esercizi(a.seduta)) {
        registraSerie(ex, 3, []);
      }
      impostaEsito(a.seduta, 3, 'saltata');
    }
    piano['recap_settimane'] = [
      {'settimana': 1, 'fatica': 'normale', 'scelta': 'mantieni'},
      {'settimana': 2, 'fatica': 'normale', 'scelta': 'mantieni'},
    ];
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    expect(find.text('SETTIMANA 3 COMPLETATA!'), findsOneWidget);
    await tocca(tester, find.text('MANTIENI ▶'));
    await attendi(tester, find.textContaining('lo scarico si sposta alla settimana 7'));
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Json;
    expect(tipi(salvato), ['carico', 'carico', 'carico', 'carico', 'carico', 'carico', 'scarico', 'carico']);
    expect(salvato['id'], piano['id']);
    expect(File('${dir.path}/piano.prima_adattamento.json').existsSync(), isTrue);
  });

  testWidgets('recap: ADATTA con un altro split, anteprima, conferma e annulla', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = intermedio();
    chiudiSettimana(piano, 1);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tocca(tester, find.text('ADATTA'));
    await attendi(tester, find.text('ANTEPRIMA · SETTIMANA 2'));
    await tocca(tester, find.text('Lo sceglie Pale'));
    await tocca(tester, find.text('Push / Pull / Legs').last);
    await attendi(tester, find.textContaining('Push ·'));
    await tester.scrollUntilVisible(find.text('Prossimo scarico: settimana 4.'), 300, scrollable: find.byType(Scrollable).first);
    await tocca(tester, find.text('CONFERMA ▶'));
    await attendi(tester, find.text('Piano adattato dalla settimana 2!'));
    var salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Json;
    expect((salvato['parametri'] as Map)['split'], 'push_pull_legs');
    expect(salvato['id'], piano['id']);
    // annulla dal menu
    await tocca(tester, find.byType(PopupMenuButton<String>));
    await tocca(tester, find.text('Annulla l\'ultimo adattamento'));
    await tocca(tester, find.text('Annulla adattamento'));
    await attendi(tester, find.textContaining('Adattamento annullato'));
    salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Json;
    expect((salvato['parametri'] as Map)['split'], (piano['parametri'] as Map)['split']);
  });

  testWidgets('recap: ADATTA solo la prossima settimana fa la settimana ponte', (tester) async {
    final dir = Directory.systemTemp.createTempSync('apppale');
    final piano = intermedio(giorni: 4);
    chiudiSettimana(piano, 1);
    File('${dir.path}/piano.json').writeAsStringSync(jsonEncode(piano));
    await tester.pumpWidget(AppPale(archivio: Archivio(dir)));
    await attendiCaricamento(tester);
    await tocca(tester, find.text('ADATTA'));
    await attendi(tester, find.text('ANTEPRIMA · SETTIMANA 2'));
    await tocca(tester, find.text('SOLO 1 SETTIMANA'));
    await attendi(tester, find.textContaining('Full body A ·'));
    await tocca(tester, find.text('CONFERMA ▶'));
    await attendi(tester, find.text('Settimana ponte pronta: poi si torna al piano!'));
    final salvato = jsonDecode(File('${dir.path}/piano.json').readAsStringSync()) as Json;
    expect(tipi(salvato)[1], 'ponte');
    expect((salvato['parametri'] as Map)['settimane'], 9);
  });
}
