import 'dart:convert';
import 'dart:io';

import 'package:apppale_palestra/diario.dart';
import 'package:apppale_palestra/sessione.dart';
import 'package:flutter_test/flutter_test.dart';

Json esempio() => (jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Json)['piano'] as Json;

void main() {
  test('riepilogo e testo della seduta', () {
    final piano = esempio();
    final panca = esercizi(sedute(blocchi(piano).first).first).first;
    panca['schema'] = 'push_orizzontale';
    (panca['esercizio'] as Map)['schema'] = 'push_orizzontale';
    registraSerie(panca, 2, [
      {'kg': 65, 'ripetizioni': 6},
      {'kg': 62.5, 'ripetizioni': 5},
    ]);
    final a = calendario(piano).firstWhere((x) => x.chiave == 'b1-s1@2');
    final s = sessioneDi(piano, a);
    // panca 65x6 + 62,5x5 e dead bug (fatto al posto del plank) 12 + 10
    expect(s.esercizi.map((e) => e.nome), ['Panca piana con bilanciere', 'dead_bug']);
    expect(s.serie, 4);
    expect(s.ripetizioni, 6 + 5 + 12 + 10);
    expect(s.tonnellaggio, 65 * 6 + 62.5 * 5);
    expect(s.data, '2026-12-08');
    // e1RM 65x6 = 80,2 contro 78 della settimana 1 (60x8): record
    expect(s.esercizi.first.record, isTrue);
    expect(s.seriePerGruppo['pettorali'], 2);
    expect(s.seriePerGruppo['tricipiti'], 1);
    expect(s.pattern, contains('Spinta orizzontale'));
    final testo = testoSessione(s);
    expect(testo, contains('PALEAPP · A · Settimana 2 · 08/12/2026'));
    expect(testo, contains('Panca piana con bilanciere 2 serie (65 kg 6 reps, 62,5 kg 5 reps) ★ record'));
    expect(testo, contains('Totale: 4 serie, 33 ripetizioni, 0,7 t sollevate'));
    expect(testo, contains('Pattern di movimento: Spinta orizzontale'));
    expect(testo, contains('Fondamentali non coperti oggi: Squat, Hip hinge'));
  });

  test('equivalenze divertenti', () {
    expect(equivalenza(8400).$2, 'T-Rex');
    expect(quante(equivalenza(8400).$1), '1,1');
    expect(equivalenza(30000).$2, 'megattera');
    expect(equivalenza(65000).$2, 'carri armati');
    expect(equivalenze.length, greaterThanOrEqualTo(65));
    for (var i = 1; i < equivalenze.length; i++) {
      expect(equivalenze[i].$1, greaterThan(equivalenze[i - 1].$1));
    }
    // sedute da un'ora (3-8 t) e quelle lunghe (12-17 t): paragoni fitti
    final fascia = equivalenze.where((e) => e.$1 >= 3000 && e.$1 <= 8000).length;
    expect(fascia, greaterThanOrEqualTo(20));
    expect(equivalenza(4100).$2, isNot(equivalenza(4600).$2));
    expect(equivalenza(12100).$2, isNot(equivalenza(13100).$2));
    expect(equivalenza(2).$3, '🐈');
  });
}
