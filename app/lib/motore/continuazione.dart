// Ciclo successivo dal piano concluso (o interrotto) con il diario.
// Porting di continuation.py.

import 'dart:math' as math;

import 'carichi.dart';
import 'dati.dart';
import 'diario_motore.dart';
import 'planner.dart';
import 'py.dart';

const settimaneMaxZona = 16;

double? _e1rmAlteRip(List<Map> serie) {
  final valori = <double>[];
  for (final x in serie) {
    final kg = x['kg'] is num ? (x['kg'] as num).toDouble() : double.tryParse('${x['kg'] ?? 0}');
    final r = x['ripetizioni'] is num ? (x['ripetizioni'] as num).toInt() : int.tryParse('${x['ripetizioni'] ?? 0}');
    final rir = x['rir'] != null ? (x['rir'] is num ? (x['rir'] as num).toInt() : int.tryParse('${x['rir']}')) : rirAssunto;
    if (kg == null || r == null || rir == null) continue;
    if (kg > 0 && r > 0) valori.add(e1rm(kg, r, rir));
  }
  return valori.isEmpty ? null : valori.reduce((a, b) => b > a ? b : a);
}

int settimanaRaggiunta(Map piano) {
  var ultima = 0;
  for (final b in piano['blocchi'] as List) {
    for (final w in (b as Map)['settimane'] as List) {
      final n = (w as Map)['settimana'] as int;
      if ((b['sedute'] as List).any((s) => esitoSeduta(s as Map, n) != null)) ultima = math.max(ultima, n);
    }
  }
  return ultima;
}

Json analizzaLog(DatiMotore db, Map piano, [int? finoASettimana]) {
  final esercizi = <String, Json>{};
  var pianificate = 0, eseguite = 0;
  for (final blocco in piano['blocchi'] as List) {
    for (final s in (blocco as Map)['sedute'] as List) {
      for (final w in blocco['settimane'] as List) {
        final n = (w as Map)['settimana'] as int;
        if (vero(finoASettimana) && n > finoASettimana!) continue;
        pianificate++;
        if (esitoSeduta(s as Map, n) == 'completata') eseguite++;
      }
      for (final ex in (s as Map)['esercizi'] as List) {
        final eid = ((ex as Map)['esercizio'] as Map)['id'] as String;
        final info = esercizi.putIfAbsent(
            eid,
            () => {
                  'id': eid,
                  'nome': (ex['esercizio'] as Map)['nome'],
                  'ruolo': ex['ruolo'],
                  'misure': <Json>[],
                  'gradimento': null,
                  'e1rm_piano': null,
                });
        if (vero(ex['gradimento'])) info['gradimento'] = ex['gradimento'];
        if (ex['ruolo'] == 'principale') info['ruolo'] = 'principale';
        final tipi = {for (final x in ex['settimane'] as List) (x as Map)['settimana']: x['tipo']};
        final carico = [for (final x in ex['settimane'] as List) if ((x as Map)['tipo'] == 'carico' && vero(x['carico_kg'])) x];
        if (carico.isNotEmpty && (ex['ripetizioni'] as Map)['unita'] == 'ripetizioni') {
          final ult = carico.last;
          info['e1rm_piano'] = pyRound(e1rm(ult['carico_kg'] as num, (ex['ripetizioni'] as Map)['min'] as num, ult['rir'] as num), 1);
        }
        for (final voce in (ex['log'] as List?) ?? const []) {
          if (tipi[(voce as Map)['settimana']] == 'scarico') continue;
          final serie = serieVoce(voce);
          final best = migliorE1rm(serie);
          var tot = 0;
          for (final x in serie) {
            tot += (x['ripetizioni'] is num ? (x['ripetizioni'] as num).toInt() : int.tryParse('${x['ripetizioni'] ?? 0}') ?? 0);
          }
          var dest = info;
          final fatto = voce['esercizio_id'] as String?;
          if (vero(fatto) && fatto != eid) {
            final eFatto = db.get(fatto) ?? const {};
            dest = esercizi.putIfAbsent(
                fatto!,
                () => {
                      'id': fatto,
                      'nome': eFatto['nome'] ?? fatto,
                      'ruolo': ex['ruolo'],
                      'misure': <Json>[],
                      'gradimento': null,
                      'e1rm_piano': null,
                    });
          }
          (dest['misure'] as List<Json>).add({'settimana': voce['settimana'], 'e1rm': best, 'rip_totali': tot, 'e1rm_alte': _e1rmAlteRip(serie)});
        }
      }
    }
  }

  for (final info in esercizi.values) {
    final m = ordinata<Json>(info.remove('misure') as List<Json>, (x) => vero(x['settimana']) ? x['settimana'] : 0);
    info['sedute_registrate'] = m.length;
    final alte = [for (final x in m) if (vero(x['e1rm_alte'])) x['e1rm_alte'] as double];
    info['e1rm_alte_rip'] = alte.isNotEmpty ? pyRound(alte.last, 1) : null;
    if (m.length < 2) {
      info['stato'] = m.isNotEmpty ? 'dati_insufficienti' : 'non_eseguito';
      info['e1rm_finale'] = m.isNotEmpty ? m.last['e1rm'] : null;
      continue;
    }
    final primo = m.first, ultimo = m.last;
    double rapporto;
    if (vero(primo['e1rm']) && vero(ultimo['e1rm'])) {
      rapporto = (ultimo['e1rm'] as num) / (primo['e1rm'] as num);
    } else {
      final pr = vero(primo['rip_totali']) ? primo['rip_totali'] as int : 1;
      rapporto = ((ultimo['rip_totali'] as int?) ?? 0) / math.max(1, pr);
    }
    info['variazione_pct'] = pyRound((rapporto - 1) * 100, 1);
    if (rapporto >= 1.02) {
      info['stato'] = 'progresso';
    } else if (rapporto <= 0.97) {
      info['stato'] = 'regressione';
    } else {
      info['stato'] = 'stallo';
    }
    info['e1rm_finale'] = vero(ultimo['e1rm']) ? pyRound(ultimo['e1rm'] as num, 1) : null;
  }
  return {
    'esercizi': esercizi,
    'sedute_pianificate': pianificate,
    'sedute_eseguite': eseguite,
    'aderenza': pianificate > 0 ? pyRound(eseguite / pianificate, 2) : 0,
  };
}

/// Ciclo successivo. [finoASettimana]: il piano precedente è stato interrotto
/// a quella settimana (ripianificazione a metà ciclo).
Json continuaPiano(
  DatiMotore db,
  Json pianoPrec, {
  int settimane = 4,
  int? seed,
  Map? modificheProfilo,
  int? finoASettimana,
  String? id,
  String? creatoIl,
}) {
  seed ??= 1 + math.Random.secure().nextInt(1000000000);
  final rng = PyRandom(seed);
  final totSett = (pianoPrec['parametri'] as Map)['settimane'] as int;
  if (finoASettimana != null) {
    if (!(1 <= finoASettimana && finoASettimana <= totSett)) {
      throw ErrorePiano('fino_a_settimana: usa un numero tra 1 e $totSett');
    }
    if (finoASettimana == totSett) finoASettimana = null;
  }
  final esito = analizzaLog(db, pianoPrec, finoASettimana);
  final es = esito['esercizi'] as Map<String, Json>;
  final avvisi = <String>[];

  final profilo = <String, dynamic>{
    for (final e in (copiaProfonda(pianoPrec['profilo']) as Json).entries)
      if (e.key != 'derivati') e.key: e.value
  };
  (modificheProfilo ?? const {}).forEach((k, v) {
    if (v != null) profilo[k as String] = v;
  });
  final livello = (pianoPrec['parametri'] as Map)['livello'] as int;
  final storico = (copiaProfonda(pianoPrec['storico'] ?? <String, dynamic>{}) as Json);
  storico.putIfAbsent('cicli_completati', () => 0);
  storico.putIfAbsent('esercizi', () => <String, dynamic>{});
  storico.putIfAbsent('zone', () => <String, dynamic>{});
  storico.putIfAbsent('delta_volume', () => <String, dynamic>{});
  storico.putIfAbsent('settimane_totali', () => 0);
  storico.putIfAbsent('settimane_livello', () => 0);
  final stEs = storico['esercizi'] as Map<String, dynamic>;

  final settPrec = finoASettimana ?? totSett;
  num aderenza = esito['aderenza'] as num;
  final registrato = es.values.any((v) => vero(v['sedute_registrate']));
  if (!registrato) {
    avvisi.add('Nessun log nel piano inviato: assumo che il ciclo sia stato completato come pianificato.');
    aderenza = 1.0;
  }
  storico['cicli_completati'] = (storico['cicli_completati'] as int) + 1;
  storico['settimane_totali'] = (storico['settimane_totali'] as int) + pyRoundInt(settPrec * aderenza);
  storico['settimane_livello'] = (storico['settimane_livello'] as int) + pyRoundInt(settPrec * aderenza);

  // esercizi rifiutati
  final esclusi = <String>{...((profilo['esercizi_esclusi'] as List?) ?? const []).cast<String>()};
  final rifiutati = [for (final v in es.values) if (v['gradimento'] == 'non_mi_piace') v['id'] as String];
  esclusi.addAll(rifiutati);
  profilo['esercizi_esclusi'] = esclusi.toList()..sort();
  if (rifiutati.isNotEmpty) {
    avvisi.add('Esercizi esclusi perché non graditi: ${rifiutati.map((r) => es[r]!['nome']).join(', ')}.');
  }

  // storico per esercizio
  es.forEach((eid, v) {
    final h = stEs.putIfAbsent(eid, () => <String, dynamic>{'cicli': 0, 'stalli_consecutivi': 0}) as Map;
    h['cicli'] = (h['cicli'] as int) + 1;
    h['ultimo_stato'] = v['stato'];
    if (v['stato'] == 'stallo' || v['stato'] == 'regressione') {
      h['stalli_consecutivi'] = (h['stalli_consecutivi'] as int) + 1;
    } else if (v['stato'] == 'progresso') {
      h['stalli_consecutivi'] = 0;
    }
  });
  memoriaEsercizi(pianoPrec).forEach((eid, m) {
    (stEs.putIfAbsent(eid, () => <String, dynamic>{'cicli': 0, 'stalli_consecutivi': 0}) as Map).addAll(m);
  });

  // livello [GEN 7.5]
  final principali = [
    for (final v in es.values)
      if (v['ruolo'] == 'principale' && const ['progresso', 'stallo', 'regressione'].contains(v['stato'])) v
  ];
  final num quotaProg = principali.isNotEmpty
      ? principali.where((v) => v['stato'] == 'progresso').length / principali.length
      : (!registrato ? 1.0 : 0);
  int? nuovoLivello = livello;
  final sl = storico['settimane_livello'] as int;
  if (livello == 1 && sl >= 8 && aderenza >= 0.75) {
    nuovoLivello = 2;
  } else if (livello == 2 && sl >= 26 && quotaProg < 0.5) {
    nuovoLivello = 3;
  } else if (livello == 3 && sl >= 104 && quotaProg < 0.34) {
    nuovoLivello = 4;
  }
  if ((modificheProfilo ?? const {}).containsKey('esperienza')) {
    nuovoLivello = null;
  } else if (nuovoLivello != livello) {
    profilo['esperienza'] = db.livelli[nuovoLivello];
    storico['settimane_livello'] = 0;
    avvisi.add('Passaggio di livello: da ${db.livelli[livello]} a ${db.livelli[nuovoLivello]} [GEN 7.5].');
  }

  // volume iniziale per muscolo [GEN 7.3]
  final fatica = ((pianoPrec['feedback'] as Map?) ?? const {})['fatica'] as num?;
  final gruppiStato = {for (final g in db.gruppiPrincipali) g: <String>[]};
  es.forEach((eid, v) {
    final e = db.get(eid);
    if (e == null) return;
    (e['contributi'] as Map<String, double>).forEach((g, c) {
      if (c >= 1 && gruppiStato.containsKey(g) && const ['progresso', 'stallo', 'regressione'].contains(v['stato'])) {
        gruppiStato[g]!.add(v['stato'] as String);
      }
    });
  });
  final livEff = nuovoLivello ?? livello;
  final passo = livEff <= 2 ? 1 : 2;
  var delta = <String, dynamic>{...(storico['delta_volume'] as Map).cast<String, dynamic>()};
  final variazioni = <String, dynamic>{};
  final V = db.m('VOLUME')['$livEff'] as Map;
  gruppiStato.forEach((g, stati) {
    final d0 = (delta[g] as num?)?.toInt() ?? 0;
    if (stati.isEmpty || aderenza < 0.75) return;
    int d1;
    if (stati.where((s) => s == 'regressione').length > stati.length / 2 || (vero(fatica) && fatica! >= 4)) {
      d1 = d0 - 2;
    } else if (stati.where((s) => s == 'progresso').length >= stati.length / 2) {
      d1 = d0 + passo;
    } else {
      d1 = d0 + 1;
    }
    final cap = (V['mrv'] as int) - 4 - (V['mev'] as int);
    d1 = math.max(-2, math.min(d1, cap));
    if (d1 != d0) variazioni[g] = d1 - d0;
    delta[g] = d1;
  });
  if (livEff != livello) delta = {};
  storico['delta_volume'] = delta;

  // zone prioritarie [ENF 3.2]
  final zonePrec = (((pianoPrec['parametri'] as Map)['zone_prioritarie'] as List?) ?? const []).cast<String>();
  final stZone = storico['zone'] as Map<String, dynamic>;
  for (final z in stZone.keys.toList()) {
    if (!zonePrec.contains(z)) stZone[z] = 0;
  }
  for (final z in zonePrec) {
    stZone[z] = ((stZone[z] as int?) ?? 0) + settPrec;
  }
  final zoneOk = <String>[];
  for (final z in ((profilo['zone_prioritarie'] as List?) ?? const []).cast<String>()) {
    if (((stZone[z] as int?) ?? 0) >= settimaneMaxZona) {
      avvisi.add("La zona '$z' è prioritaria da ${stZone[z]} settimane: per questo ciclo torna al volume standard [ENF 3.2].");
      stZone[z] = 0;
    } else {
      zoneOk.add(z);
    }
  }
  profilo['zone_prioritarie'] = zoneOk;

  // cosa tenere e cosa ruotare [GEN 7.2]
  final blocchiPrec = pianoPrec['blocchi'] as List;
  var ultimoBlocco = blocchiPrec.last as Map;
  if (vero(finoASettimana)) {
    ultimoBlocco = blocchiPrec.firstWhere((b) => ((b as Map)['settimane'] as List).any((w) => (w as Map)['settimana'] == finoASettimana)) as Map;
  }
  final mantieni = <String, String>{};
  final daRuotare = <String>{};
  final decisioni = <Json>[];
  for (final s in ultimoBlocco['sedute'] as List) {
    for (final ex in (s as Map)['esercizi'] as List) {
      final eid = ((ex as Map)['esercizio'] as Map)['id'] as String;
      final v = es[eid] ?? const <String, dynamic>{};
      final h = (stEs[eid] as Map?) ?? const {};
      final stato = (v['stato'] ?? 'non_eseguito') as String;
      String dec, motivo;
      if (esclusi.contains(eid)) {
        (dec, motivo) = ('sostituito', 'non gradito');
      } else if (ex['ruolo'] == 'principale') {
        if (((h['stalli_consecutivi'] as int?) ?? 0) >= 2) {
          (dec, motivo) = ('sostituito', 'stallo da 2 cicli');
        } else {
          (dec, motivo) = ('tenuto', 'esercizio principale (ancora)');
        }
      } else if (stato == 'stallo' || stato == 'regressione') {
        (dec, motivo) = ('sostituito', stato);
      } else if (((h['cicli'] as int?) ?? 0) >= 2) {
        (dec, motivo) = rng.random() < 0.75 ? ('sostituito', 'rotazione dopo 2 cicli') : ('tenuto', 'progredisce');
      } else if (stato == 'progresso') {
        (dec, motivo) = rng.random() < 0.6 ? ('tenuto', 'progredisce') : ('sostituito', 'varietà');
      } else {
        (dec, motivo) = rng.random() < 0.5 ? ('tenuto', 'continuità') : ('sostituito', 'varietà');
      }
      if (dec == 'tenuto' && vero(ex['chiave_slot'])) {
        mantieni[ex['chiave_slot'] as String] = eid;
      } else {
        daRuotare.add(eid);
      }
      decisioni.add({'esercizio': (ex['esercizio'] as Map)['nome'], 'id': eid, 'stato': stato, 'decisione': dec, 'motivo': motivo});
    }
  }

  // carichi di partenza [GEN 7.4]
  final e1rmMap = <String, dynamic>{};
  es.forEach((eid, v) {
    if (vero(v['e1rm_finale'])) {
      e1rmMap[eid] = v['e1rm_finale'];
    } else if (vero(v['e1rm_alte_rip'])) {
      e1rmMap[eid] = v['e1rm_alte_rip'];
    } else if (vero(v['e1rm_piano']) && (!registrato || v['stato'] == 'non_eseguito')) {
      e1rmMap[eid] = v['e1rm_piano'];
    }
  });

  final contesto = <String, dynamic>{
    'modalita': 'continuazione',
    'piano_precedente_id': pianoPrec['id'],
    'mantieni': mantieni,
    'da_ruotare': daRuotare.toList()..sort(),
    'e1rm': e1rmMap,
    'delta_volume': delta,
    'storico': storico,
    'avvisi': avvisi,
  };
  final piano = generaPiano(db, profilo, settimane: settimane, seed: seed, contesto: contesto, id: id, creatoIl: creatoIl);
  piano['continuita'] = {
    'piano_precedente_id': pianoPrec['id'],
    'aderenza': aderenza,
    'sedute_eseguite': esito['sedute_eseguite'],
    'sedute_pianificate': esito['sedute_pianificate'],
    'esercizi': es.values.toList(),
    'decisioni': decisioni,
    'variazioni_volume': variazioni,
    'livello_precedente': db.livelli[livello],
    'interrotto_alla_settimana': finoASettimana,
    'settimane_piano_precedente': totSett,
  };
  if (vero(finoASettimana)) {
    (piano['avvisi'] as List).insert(0,
        'Ripianificato alla settimana $finoASettimana di $totSett: il nuovo piano parte dai carichi e dagli esercizi registrati fin qui.');
  }
  return piano;
}
