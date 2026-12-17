// Lettura del diario come la fa il motore (porting di diario.py), usata da
// continuazione e riepilogo. L'app registra il diario con lib/diario.dart,
// che segue le stesse regole.

import 'carichi.dart';
import 'py.dart';

const rirAssunto = 1;
const serieMemoria = 3;
const statiSeduta = ['completata', 'saltata'];

double? _float(dynamic v) {
  if (v == null || v == false || v == '' || v == 0) return 0;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  if (v == true) return 1;
  return null;
}

int? _int(dynamic v) {
  if (v == null || v == false || v == '' || v == 0) return 0;
  if (v is int) return v;
  if (v is double) return v.truncate();
  if (v is String) return int.tryParse(v.trim());
  if (v == true) return 1;
  return null;
}

List<Json> serieVoce(Map voce) {
  final s = voce['serie'];
  if (s is List) {
    return [
      for (final x in s)
        if (x is Map && x.isNotEmpty && x['ripetizioni'] != null && x['ripetizioni'] != '') x.cast<String, dynamic>()
    ];
  }
  final rip = voce['ripetizioni'];
  if (rip == null) return [];
  final ripList = rip is List ? rip : [rip];
  final kg = voce['kg'];
  var kgList = kg is List ? List<dynamic>.of(kg) : List<dynamic>.filled(ripList.length, kg);
  if (kgList.length < ripList.length) {
    kgList = [...kgList, ...List<dynamic>.filled(ripList.length - kgList.length, kgList.isNotEmpty ? kgList.last : null)];
  }
  return [
    for (var i = 0; i < ripList.length && i < kgList.length; i++) {'kg': kgList[i], 'ripetizioni': ripList[i], 'rir': voce['rir']}
  ];
}

double? e1rmSerie(Map s) {
  final kg = _float(s['kg']);
  final r = _int(s['ripetizioni']);
  if (kg == null || r == null) return null;
  if (kg <= 0 || r <= 0) return null;
  final rir0 = s['rir'];
  final rir = rir0 == null ? rirAssunto : _int(rir0);
  if (rir == null) return null;
  if (r + rir > 15) return null;
  return e1rm(kg, r, rir);
}

double arrotonda1(double v) => (v * 10 + 0.5).floor() / 10;

double? migliorE1rm(List<Map> serie) {
  final valori = [for (final s in serie) e1rmSerie(s)].whereType<double>().where((v) => v != 0).toList();
  if (valori.isEmpty) return null;
  return valori.reduce((a, b) => b > a ? b : a);
}

List<Json> cronologia(Map piano) {
  final voci = <Json>[];
  for (final blocco in (piano['blocchi'] as List?) ?? const []) {
    for (final s in ((blocco as Map)['sedute'] as List?) ?? const []) {
      for (final ex in ((s as Map)['esercizi'] as List?) ?? const []) {
        for (final voce in ((ex as Map)['log'] as List?) ?? const []) {
          final serie = serieVoce(voce as Map);
          if (serie.isEmpty) continue;
          voci.add({
            'id': vero(voce['esercizio_id']) ? voce['esercizio_id'] : (ex['esercizio'] as Map)['id'],
            'nome': (ex['esercizio'] as Map)['nome'],
            'settimana': vero(voce['settimana']) ? voce['settimana'] : 0,
            'data': vero(voce['data']) ? voce['data'] : '',
            'seduta': s['indice'] ?? 0,
            'ordine': ex['ordine'] ?? 0,
            'serie': serie,
          });
        }
      }
    }
  }
  ordinaStabile<Json>(voci, (v) => [v['settimana'], v['data'], v['seduta'], v['ordine']]);
  return voci;
}

Map<String, Json> memoriaEsercizi(Map piano, [int n = serieMemoria]) {
  final out = <String, Json>{};
  final storico = ((piano['storico'] as Map?)?['esercizi'] as Map?) ?? const {};
  storico.forEach((eid, h) {
    final us = (h as Map)['ultime_serie'] as List?;
    if (vero(us)) {
      final l = [for (final x in us!) Map<String, dynamic>.from(x as Map)];
      out[eid as String] = {'ultime_serie': l.length > n ? l.sublist(l.length - n) : l, 'e1rm_kg': h['e1rm_kg'], 'data': h['data']};
    }
  });
  for (final voce in cronologia(piano)) {
    final m = out.putIfAbsent(voce['id'] as String, () => {'ultime_serie': <Json>[], 'e1rm_kg': null, 'data': null});
    final us = List<Json>.from(m['ultime_serie'] as List);
    for (final s in voce['serie'] as List<Json>) {
      final x = <String, dynamic>{'kg': s['kg'], 'ripetizioni': s['ripetizioni'], 'settimana': voce['settimana']};
      if (vero(voce['data'])) x['data'] = voce['data'];
      us.add(x);
    }
    m['ultime_serie'] = us.length > n ? us.sublist(us.length - n) : us;
    final best = migliorE1rm(voce['serie'] as List<Json>);
    if (vero(best)) m['e1rm_kg'] = arrotonda1(best!);
    m['data'] = vero(voce['data']) ? voce['data'] : m['data'];
  }
  return out;
}

String? esitoSeduta(Map seduta, int settimana) {
  for (final e in (seduta['esiti'] as List?) ?? const []) {
    if ((e as Map)['settimana'] == settimana && statiSeduta.contains(e['stato'])) return e['stato'] as String;
  }
  for (final ex in (seduta['esercizi'] as List?) ?? const []) {
    for (final v in ((ex as Map)['log'] as List?) ?? const []) {
      if ((v as Map)['settimana'] == settimana && serieVoce(v).isNotEmpty) return 'completata';
    }
  }
  return null;
}
