// Stesse regole del backend: shared/diario_esempio.json è letto anche da
// backend/tests/test_diario.py. Se un test fallisce qui ma non là (o viceversa),
// l'app e la webapp non leggono più il diario nello stesso modo.

import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/diario.dart';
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
    for (final b in blocchi(piano)) {
      for (final se in sedute(b)) {
        for (final ex in esercizi(se)) {
          expect(ripetizioniIndicative(ex, 1), (atteso['ripetizioni_indicative'] as Map)[idEsercizio(ex)], reason: idEsercizio(ex));
        }
      }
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
    expect(ereditaMemoria(nuovo, vecchio), 3); // dead_bug non è nel piano nuovo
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

  test('ripetizioni indicative al posto del range', () {
    final ex = <String, dynamic>{
      'ripetizioni': {'min': 6, 'max': 8, 'unita': 'ripetizioni'},
      'settimane': [
        {'settimana': 1, 'serie': 3},
        {'settimana': 2, 'serie': 3, 'schema_ripetizioni': [12, 10, 8]},
      ],
    };
    expect(ripetizioniIndicative(ex, 1), 7);
    expect(testoPrescrizione(ex, 1), '3 × 7 (6-8)');
    expect([0, 1, 2].map((i) => ripetizioniIndicative(ex, 2, i)), [12, 10, 8]);
    (ex['ripetizioni'] as Map)['min'] = 10;
    (ex['ripetizioni'] as Map)['max'] = 15;
    expect(ripetizioniIndicative(ex, 1), 13);
  });

  Json pianoConAlternative() {
    final piano = esempio()['piano'] as Json;
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    panca['e1rm_kg'] = 75.0;
    panca['alternative'] = [
      {'id': 'dumbbell_bench_press', 'nome': 'Panca piana con manubri', 'attrezzatura': ['manubri', 'panca'], 'gruppi': {'pettorali': 1}, 'e1rm_kg': 50.0, 'passo_kg': 2.0},
      {'id': 'machine_chest_press', 'nome': 'Chest press', 'attrezzatura': ['macchina'], 'gruppi': {'pettorali': 1}, 'e1rm_kg': null, 'passo_kg': 5.0},
    ];
    return piano;
  }

  test('swap solo oggi: le serie contano per l\'alternativa', () {
    final piano = pianoConAlternative();
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    final alt = (panca['alternative'] as List).first as Map;
    // stessa intensità: 60 kg su 75 di e1RM = 80% -> 40 kg sui manubri
    expect(caricoAlternativa(panca, 1, alt, memoriaEsercizi(piano)), 40);
    expect(caricoAlternativa(panca, 1, (panca['alternative'] as List)[1] as Map, memoriaEsercizi(piano)), isNull);
    scambiaSoloOggi(panca, 2, alt);
    expect(esercizioFatto(panca, 2)['id'], 'dumbbell_bench_press');
    expect(voceDiario(panca, 2)!['serie'], isNotEmpty, reason: 'le serie già scritte restano');
    registraSerie(panca, 2, [
      {'kg': 22, 'ripetizioni': 10},
    ]);
    expect(voceDiario(panca, 2)!['esercizio_id'], 'dumbbell_bench_press');
    final m = memoriaEsercizi(piano);
    expect(m['dumbbell_bench_press']!.ultimeSerie.single['kg'], 22);
    expect(m['barbell_bench_press']!.ultimeSerie.last['kg'], 60);
    scambiaSoloOggi(panca, 2, null);
    expect(voceDiario(panca, 2)!.containsKey('esercizio_id'), isFalse);
    expect(esercizioFatto(panca, 2)['id'], 'barbell_bench_press');
  });

  test('swap per tutto il piano: kg ricalcolati, diario al vecchio, vecchio escluso', () {
    final piano = pianoConAlternative();
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    final alt = Map<String, dynamic>.from((panca['alternative'] as List).first as Map);
    expect(sostituisciNelPiano(piano, 'barbell_bench_press', alt, data: '2026-12-13'), 1);
    expect(idEsercizio(panca), 'dumbbell_bench_press');
    expect((panca['esercizio'] as Map).containsKey('e1rm_kg'), isFalse);
    expect(prescrizione(panca, 1)['carico_kg'], 40);
    expect(panca['e1rm_kg'], 50);
    expect(panca['sostituzione'], {'da': 'barbell_bench_press', 'da_nome': 'Panca piana con bilanciere', 'motivo': 'non_mi_piace', 'data': '2026-12-13'});
    expect((panca['log'] as List).every((v) => v['esercizio_id'] == 'barbell_bench_press'), isTrue);
    expect(piano['profilo']['esercizi_esclusi'], ['barbell_bench_press']);
    final alts = [for (final a in panca['alternative'] as List) a['id']];
    expect(alts, ['barbell_bench_press', 'machine_chest_press']);
    // memoria intatta: la panca col bilanciere ricorda ancora le sue serie
    expect(memoriaEsercizi(piano)['barbell_bench_press']!.ultimeSerie.length, 3);
    // ci ripenso: torno al bilanciere
    final orig = Map<String, dynamic>.from((panca['alternative'] as List).first as Map);
    sostituisciNelPiano(piano, 'dumbbell_bench_press', orig, nonMiPiace: false);
    expect(idEsercizio(panca), 'barbell_bench_press');
    expect(panca.containsKey('sostituzione'), isFalse);
    expect(piano['profilo']['esercizi_esclusi'], isEmpty);
    expect((panca['log'] as List).any((v) => (v as Map).containsKey('esercizio_id')), isFalse);
    expect(prescrizione(panca, 1)['carico_kg'], 62.5); // ricalcolato dall'e1RM, al passo più vicino
  });
}
