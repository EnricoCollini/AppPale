// Analisi del piano: volume per gruppo, frequenza, rapporti tra schemi,
// durata e carico, settimana per settimana. Porting di analysis.py.

import 'dati.dart';
import 'py.dart';

Map<String, double> _contributi(DatiMotore db, Map ex) {
  final e = db.get((ex['esercizio'] as Map)['id'] as String?);
  if (e != null) return e['contributi'] as Map<String, double>;
  // esercizio fuori dal database: in Python i contributi risultano vuoti
  return const {};
}

int _targetSett(Map t, int bloccoIdx, int k) {
  final start = ((t['inizio'] as int) + (t['inc'] as int) * bloccoIdx).clamp(-1 << 30, t['tetto'] as int);
  final v = start + (t['inc'] as int) * k;
  return v < (t['tetto'] as int) ? v : t['tetto'] as int;
}

Json analizza(DatiMotore db, Json piano) {
  final parametri = piano['parametri'] as Map;
  final target = parametri['target_volume'] as Map;
  final infortuni = [
    for (final i in (parametri['infortuni'] as List?) ?? const []) ((i as Map)['nome'] as String).split(' (').first.toLowerCase()
  ];
  final gruppi = [...db.gruppiPrincipali, ...db.gruppiInfo];
  final settimaneOut = <Json>[];
  final avvisi = <String>[];
  final perBlocco = <Json>[];
  final recupero = db.recuperoSec;

  final blocchi = piano['blocchi'] as List;
  for (var bIdx = 0; bIdx < blocchi.length; bIdx++) {
    final blocco = blocchi[bIdx] as Map;
    var kCarico = (blocco['k_inizio'] as int?) ?? 0;
    final rampa = (blocco['rampa'] as int?) ?? bIdx;
    final settimane = blocco['settimane'] as List;
    for (var wI = 0; wI < settimane.length; wI++) {
      final w = settimane[wI] as Map;
      final vol = {for (final g in gruppi) g: 0.0};
      final freq = {for (final g in gruppi) g: 0};
      var serieTot = 0;
      var tonnellaggio = 0.0;
      var rirPesati = 0.0;
      final perSeduta = <Json>[];
      for (final s in blocco['sedute'] as List) {
        final vs = {for (final g in gruppi) g: 0.0};
        var serieS = 0;
        var durataSec = 0;
        for (final ex in (s as Map)['esercizi'] as List) {
          final pres = ((ex as Map)['settimane'] as List)[wI] as Map;
          final n = pres['serie'] as int;
          serieS += n;
          durataSec += n * (db.secondiPerSerie + (recupero[ex['ruolo']] ?? 75));
          rirPesati += n * (pres['rir'] as num);
          final rr = (pres['ripetizioni'] ?? ex['ripetizioni']) as Map;
          if (vero(pres['carico_kg']) && rr['unita'] == 'ripetizioni') {
            tonnellaggio += n * (rr['min'] as num) * (pres['carico_kg'] as num);
          }
          _contributi(db, ex).forEach((g, c) {
            if (vs.containsKey(g)) vs[g] = vs[g]! + c * n;
          });
        }
        for (final g in gruppi) {
          vol[g] = vol[g]! + vs[g]!;
          if (vs[g]! >= 2) freq[g] = freq[g]! + 1;
        }
        serieTot += serieS;
        perSeduta.add({
          'seduta': s['nome'],
          'serie': serieS,
          'esercizi': (s['esercizi'] as List).length,
          'durata_min': pyRoundInt(db.riscaldamentoMin + durataSec / 60),
          'gruppi_oltre_tetto': [for (final g in db.gruppiPrincipali) if (vs[g]! > db.tettoPerSeduta) g],
        });
      }
      final righe = <Json>[];
      for (final g in gruppi) {
        final riga = <String, dynamic>{
          'gruppo': g,
          'nome': db.m('ETICHETTE_GRUPPI')[g],
          'serie': pyRound(vol[g]!, 1),
          'frequenza': freq[g],
        };
        if (target.containsKey(g)) {
          final t = target[g] as Map;
          final int? tgt = w['tipo'] == 'carico' ? _targetSett(t, rampa, kCarico) : null;
          riga.addAll({'target': tgt, 'tier': t['tier'], 'mrv': t['mrv']});
          String stato;
          if (tgt != null) {
            if (vol[g]! < tgt - 1.5) {
              stato = 'sotto';
            } else if (vol[g]! > (t['mrv'] as num)) {
              stato = 'oltre_mrv';
            } else if (vol[g]! > tgt + 2.5) {
              stato = 'sopra';
            } else {
              stato = 'ok';
            }
          } else {
            stato = 'scarico';
          }
          riga['stato'] = stato;
        }
        righe.add(riga);
      }
      settimaneOut.add({
        'settimana': w['settimana'],
        'blocco': blocco['indice'],
        'tipo': w['tipo'],
        'serie_totali': serieTot,
        'rir_medio': serieTot > 0 ? pyRound(rirPesati / serieTot, 1) : null,
        'tonnellaggio_stimato_kg': pyRoundInt(tonnellaggio),
        'gruppi': righe,
        'sedute': perSeduta,
      });
      if (w['tipo'] == 'carico') kCarico++;
    }

    final serieSchema = <String, int>{};
    final serieIso = <String?, int>{};
    for (final s in blocco['sedute'] as List) {
      for (final ex in (s as Map)['esercizi'] as List) {
        final n = (((ex as Map)['settimane'] as List)[0] as Map)['serie'] as int;
        serieSchema[ex['schema'] as String] = (serieSchema[ex['schema']] ?? 0) + n;
        if (ex['schema'] == 'isolamento') serieIso[ex['distretto'] as String?] = (serieIso[ex['distretto']] ?? 0) + n;
      }
    }
    int sc(String k) => serieSchema[k] ?? 0;
    final push = sc('push_orizzontale') + sc('push_verticale');
    final pull = sc('pull_orizzontale') + sc('pull_verticale');
    final oriz = sc('push_orizzontale') + sc('pull_orizzontale');
    final vert = sc('push_verticale') + sc('pull_verticale');
    final knee = sc('squat') + sc('lunge') + (serieIso['quadricipiti'] ?? 0);
    final hip = sc('hinge') + (serieIso['femorali'] ?? 0) + (serieIso['glutei'] ?? 0);
    final mancanti = [for (final x in db.lista('SCHEMI_PRINCIPALI')) if (!vero(serieSchema[x])) x];
    final rapporti = {
      'push_pull': push > 0 ? pyRound(pull / push, 2) : null,
      'orizzontale_verticale': vert > 0 ? pyRound(oriz / vert, 2) : null,
      'squat_hinge': hip > 0 ? pyRound(knee / hip, 2) : null,
      'serie_per_schema': serieSchema,
      'schemi_mancanti': mancanti,
    };
    final controlli = <String>[];
    final ib = blocco['indice'];
    if (push > 0 && pull < push) {
      controlli.add('Blocco $ib: trazioni ($pull) meno delle spinte ($push); consigliato almeno 1:1 [MET V5].');
    }
    if (hip > 0 && !(0.67 <= knee / hip && knee / hip <= 1.5)) {
      controlli.add('Blocco $ib: rapporto squat/hinge $knee:$hip fuori da 0,67-1,5 [MET V7].');
    }
    if (mancanti.isNotEmpty && infortuni.isNotEmpty) {
      controlli.add('Blocco $ib: per gli infortuni indicati (${infortuni.join(', ')}) mancano gli schemi '
          '${mancanti.map((m) => db.nomiSchemi[m] ?? m).join(', ')}: è voluto, li riprendi quando il fastidio è passato.');
    } else if (mancanti.isNotEmpty) {
      controlli.add('Blocco $ib: schemi principali assenti: ${mancanti.join(', ')} [MET V8].');
    }
    perBlocco.add({'blocco': ib, 'fase': blocco['fase'], 'rapporti': rapporti, 'controlli': controlli});
    avvisi.addAll(controlli);
  }

  if (settimaneOut.isNotEmpty) {
    final sotto = [for (final r in settimaneOut[0]['gruppi'] as List) if ((r as Map)['stato'] == 'sotto') r['nome'] as String];
    if (sotto.isNotEmpty) {
      avvisi.add('Settimana 1: volume sotto il target per ${sotto.join(', ')} (limiti di tempo o di esercizi per seduta).');
    }
  }

  return {
    'settimane': settimaneOut,
    'blocchi': perBlocco,
    'avvisi': avvisi,
    'legenda': {
      'serie': 'Serie frazionarie a settimana: 1 per muscolo primario, 0,5 per secondario [GEN 2.2]',
      'target': 'Volume obiettivo della settimana (rampa MEV → MAV) [GEN 2.4, ENF 2.1]',
      'frequenza': 'Sedute nella settimana con almeno 2 serie frazionarie per il gruppo',
      'tonnellaggio_stimato_kg': 'Somma serie × ripetizioni minime × kg suggeriti; utile solo per vedere l\'andamento del carico',
    },
  };
}
