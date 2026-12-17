// Il motore dell'app deve generare esattamente gli stessi piani del builder
// Python (backend/generator): stessi profili e seed, stessi JSON.
// I riferimenti si rigenerano con: python app/tool/genera_golden.py

import 'dart:convert';
import 'dart:io';

import 'package:apppale_app/motore/continuazione.dart';
import 'package:apppale_app/motore/dati.dart';
import 'package:apppale_app/motore/planner.dart';
import 'package:apppale_app/motore/riepilogo_ciclo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Prima differenza tra due JSON (null se uguali); i numeri si confrontano per valore.
String? differenza(dynamic a, dynamic b, [String percorso = r'$']) {
  if (a is num && b is num) return a == b ? null : '$percorso: $a != $b';
  if (a is Map && b is Map) {
    final ka = a.keys.toSet(), kb = b.keys.toSet();
    if (ka.length != kb.length || !ka.containsAll(kb)) {
      return '$percorso: chiavi diverse, solo in Dart ${ka.difference(kb)}, solo in Python ${kb.difference(ka)}';
    }
    for (final k in a.keys) {
      final d = differenza(a[k], b[k], '$percorso.$k');
      if (d != null) return d;
    }
    return null;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return '$percorso: lunghezza ${a.length} != ${b.length}';
    for (var i = 0; i < a.length; i++) {
      final d = differenza(a[i], b[i], '$percorso[$i]');
      if (d != null) return d;
    }
    return null;
  }
  return a == b ? null : '$percorso: $a != $b';
}

/// Il JSON come lo vedrebbe la webapp (tipi Dart normalizzati).
dynamic comeJson(dynamic v) => jsonDecode(jsonEncode(v));

void main() {
  final db = DatiMotore.daJson(File('assets/motore/motore.json').readAsStringSync());
  final golden = jsonDecode(utf8.decode(gzip.decode(File(Platform.environment['GOLDEN'] ?? 'test/golden/golden.json.gz').readAsBytesSync()))) as Map;
  final casi = golden['casi'] as List;

  for (var i = 0; i < casi.length; i++) {
    final c = casi[i] as Map;
    test('piano $i: ${c['profilo']}', () {
      final piano = generaPiano(db, c['profilo'] as Map,
          settimane: c['settimane'] as int, seed: c['seed'] as int, id: c['id'] as String, creatoIl: c['creato_il'] as String);
      expect(differenza(comeJson(piano), c['piano']), isNull);
    });
    final cont = c['continuazione'] as Map?;
    if (cont != null) {
      test('continuazione $i', () {
        final prec = jsonDecode(jsonEncode(cont['piano'])) as Map<String, dynamic>;
        final piano = continuaPiano(db, prec,
            settimane: cont['settimane'] as int,
            seed: cont['seed'] as int,
            finoASettimana: cont['fino_a_settimana'] as int?,
            id: cont['id'] as String,
            creatoIl: c['creato_il'] as String);
        expect(differenza(comeJson(piano), cont['risultato']), isNull);
      });
      test('riepilogo $i', () {
        final prec = jsonDecode(jsonEncode(cont['piano'])) as Map<String, dynamic>;
        expect(differenza(comeJson(riepilogoCiclo(db, prec)), c['riepilogo']), isNull);
      });
    }
  }
}
