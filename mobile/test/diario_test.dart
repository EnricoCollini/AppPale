// Stesse regole del backend: shared/diario_esempio.json è letto anche da
// backend/tests/test_diario.py. Se un test fallisce qui ma non là (o viceversa),
// l'app e la webapp non leggono più il diario nello stesso modo.

import 'dart:convert';
import 'dart:io';

import 'package:apppale_palestra/diario.dart';
import 'package:flutter_test/flutter_test.dart';

Json esempio() => jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Json;

void main() {
  test('memoria e sedute come nel backend', () {
    final d = esempio();
    final piano = d['piano'] as Json;
    final atteso = d['atteso'] as Json;
    final mem = memoriaEsercizi(piano);
    for (final e in (atteso['memoria'] as Map).entries) {
      final m = mem[e.key]!;
      expect(jsonEncode(m.ultimeSerie), jsonEncode(e.value['ultime_serie']), reason: e.key);
      expect(m.e1rmKg, numero(e.value['e1rm_kg']), reason: e.key);
    }
    final st = statoSedute(piano);
    final s = atteso['sedute'] as Map;
    expect([st.pianificate, st.completate, st.saltate, st.daFare, st.concluso],
        [s['pianificate'], s['completate'], s['saltate'], s['da_fare'], s['concluso']]);
  });

  test('e1RM con 1 ripetizione di margine', () {
    expect(e1rmSerie({'kg': 100, 'ripetizioni': 5}), 120);
    expect(e1rmSerie({'kg': 0, 'ripetizioni': 10}), isNull);
    expect(e1rmSerie({'kg': 20, 'ripetizioni': 15}), isNull);
    expect(arrotonda1(81.25), 81.3);
  });

  test('registro 2 serie su 3 e la memoria tiene le ultime 3', () {
    final piano = esempio()['piano'] as Json;
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    registraSerie(panca, 2, [
      {'kg': 65, 'ripetizioni': 5},
      {'kg': 65, 'ripetizioni': 4},
    ], data: '2026-12-09');
    final v = voceDiario(panca, 2)!;
    expect(v['data'], '2026-12-08', reason: 'la data della prima registrazione resta');
    expect(serieVoce(v).length, 2);
    final m = memoriaEsercizi(piano)['barbell_bench_press']!;
    expect(m.ultimeSerie.map((s) => [s['kg'], s['ripetizioni']]).toList(), [
      [60, 7],
      [65, 5],
      [65, 4],
    ]);
    // mentre registro la settimana 2 vedo quello fatto prima
    final prima = memoriaEsercizi(piano, primaDi: (2, 1))['barbell_bench_press']!;
    expect(prima.ultimeSerie.last['kg'], 60);
    registraSerie(panca, 2, []);
    expect(voceDiario(panca, 2), isNull);
  });

  test('esiti, prossima seduta e fine ciclo', () {
    final piano = esempio()['piano'] as Json;
    // tolgo gli esiti: la seduta B in settimana 1 ha il diario e niente esito
    for (final s in sedute(blocchi(piano).first)) {
      s.remove('esiti');
    }
    expect(prossimoAllenamento(piano)!.chiave, 'b1-s1@1');
    expect(statoInApp(sedute(blocchi(piano).first)[1], 1), 'in_corso');
    expect(completaEsitiDaDiario(piano), 3);
    expect(prossimoAllenamento(piano)!.chiave, 'b1-s2@2');
    impostaEsito(sedute(blocchi(piano).first)[1], 2, 'saltata', data: '2026-12-10');
    expect(prossimoAllenamento(piano), isNull);
    expect(statoSedute(piano).concluso, isTrue);
    impostaEsito(sedute(blocchi(piano).first)[1], 2, null);
    expect(prossimoAllenamento(piano)!.chiave, 'b1-s2@2');
  });

  test('import di un piano nuovo: la memoria passa nello storico', () {
    final vecchio = esempio()['piano'] as Json;
    final nuovo = jsonDecode(jsonEncode(vecchio)) as Json;
    nuovo['storico'] = {'esercizi': {}};
    for (final s in sedute(blocchi(nuovo).first)) {
      for (final ex in esercizi(s)) {
        ex['log'] = [];
      }
      s.remove('esiti');
    }
    expect(ereditaMemoria(nuovo, vecchio), 3);
    final h = (nuovo['storico']['esercizi'] as Map)['barbell_bench_press'] as Map;
    expect((h['ultime_serie'] as List).length, 3);
    expect(h['e1rm_kg'], 77.1);
    // il JSON resta serializzabile e leggibile dal backend
    expect(() => jsonEncode(nuovo), returnsNormally);
  });

  test('serie per gruppo muscolare', () {
    final piano = esempio()['piano'] as Json;
    final g = seriePerGruppo(piano, 1);
    expect(g['pettorali']!.pianificate, 3);
    expect(g['pettorali']!.fatte, 3);
    expect(g['tricipiti']!.fatte, 1.5);
    expect(g['dorsali']!.fatte, 2);
  });
}
