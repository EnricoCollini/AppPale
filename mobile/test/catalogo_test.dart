import 'dart:convert';
import 'dart:io';

import 'package:apppale_palestra/catalogo.dart';
import 'package:apppale_palestra/diario.dart';
import 'package:flutter_test/flutter_test.dart';

Catalogo catalogo() => Catalogo.daJson(File('assets/catalogo.json').readAsStringSync());
Json esempio() => (jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Json)['piano'] as Json;

void main() {
  test('ricerca per nome, attrezzo e muscolo', () {
    final c = catalogo();
    expect(c.esercizi.length, greaterThan(100));
    expect(c.cerca('alzate laterali').first['nome'], contains('Alzate laterali'));
    expect(c.cerca('manubri pettorali').every((e) => (e['attrezzatura'] as List).contains('manubri')), isTrue);
    final simili = c.cerca('', simileA: {'schema': 'push_orizzontale', 'distretto': null});
    expect(simili.first['schema'], 'push_orizzontale');
    expect(c.cerca('panca', escludi: {'barbell_bench_press'}).any((e) => e['id'] == 'barbell_bench_press'), isFalse);
  });

  test('swap con un esercizio cercato nel catalogo', () {
    final piano = esempio();
    piano['parametri'] = {'stime_e1rm': {'chest_press_machine': 70.0}};
    final c = catalogo().get('chest_press_machine')!;
    final alt = alternativaDaCatalogo(c, piano);
    expect(alt['e1rm_kg'], 70);
    expect(alt['passo_kg'], 5);
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    panca['e1rm_kg'] = 75.0;
    expect(sostituisciNelPiano(piano, 'barbell_bench_press', alt), 1);
    expect(idEsercizio(panca), 'chest_press_machine');
    expect((panca['esercizio'] as Map).keys.toSet(), {'id', 'nome', 'attrezzatura', 'schema', 'distretto', 'cue_tecnici', 'controindicazioni', 'gruppi'});
    expect(prescrizione(panca, 1)['carico_kg'], 55); // 60/75 di 70 = 56 -> 55 col passo da 5
  });

  test('aggiungo un esercizio a una seduta e lo tolgo', () {
    final piano = esempio();
    final cat = catalogo();
    final seduta = sedute(blocchi(piano).first).first;
    seduta['template'] = 'UPPER_A';
    esercizi(seduta)[1]['ruolo'] = 'core';
    piano['parametri'] = {'stime_e1rm': {'dumbbell_lateral_raise': 20.0}};
    final c = cat.get('dumbbell_lateral_raise')!;
    expect(aggiungiEsercizio(piano, 1, c, cat, serie: 4), 1);
    expect(aggiungiEsercizio(piano, 1, c, cat), 0, reason: 'già presente');
    final lista = esercizi(seduta);
    final nuovo = lista.firstWhere((x) => idEsercizio(x) == 'dumbbell_lateral_raise');
    expect(lista.indexOf(nuovo), 1, reason: 'prima del core (plank)');
    expect([for (final x in lista) x['ordine']], [1, 2, 3]);
    expect(nuovo['slot_id'], 'b1-s1-e1'); // gli slot dell'esempio non seguono lo schema bN-sN-eN
    expect(nuovo['chiave_slot'], 'UPPER_A:utente-dumbbell_lateral_raise');
    expect(nuovo['ruolo'], 'isolamento');
    expect(nuovo['aggiunto_da_utente'], isTrue);
    expect(prescrizione(nuovo, 1)['serie'], 4);
    expect(prescrizione(nuovo, 1)['rir'], 2, reason: 'RIR dalla seduta');
    expect(prescrizione(nuovo, 1)['carico_kg'], 14); // 20 / (1 + (10+2)/30) = 14.3 -> 14 coi manubri
    expect(ripetizioniIndicative(nuovo, 1), 15);
    expect((nuovo['alternative'] as List), isNotEmpty);
    expect(rimovibile(piano, nuovo), isTrue);
    registraSerie(nuovo, 1, [
      {'kg': 12, 'ripetizioni': 15},
    ]);
    expect(rimovibile(piano, nuovo), isFalse, reason: 'ha già il diario');
    nuovo['log'] = [];
    expect(rimuoviEsercizio(piano, nuovo), 1);
    expect(esercizi(seduta).length, 2);
    expect(rimovibile(piano, esercizi(seduta).first), isFalse, reason: 'esercizi del piano non si tolgono');
  });
}
