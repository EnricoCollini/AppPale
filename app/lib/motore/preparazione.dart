// Riscaldamento, mobilità e defaticamento di ogni seduta (parte informativa).
// Porting di preparazione.py.

import 'dati.dart';
import 'py.dart';

String dosaggioTesto(Map m) {
  final d = m['dosaggio'] as Map;
  final unita = const {'ripetizioni': 'rip.', 'secondi': 's', 'minuti': 'min', 'metri': 'm'}[d['unita']] ?? d['unita'];
  final rng = d['max'] != d['min'] ? '${d['min']}-${d['max']}' : '${d['min']}';
  final perLato = (const ['anca', 'caviglia', 'spalla'].contains(m['zona']) &&
          (d['unita'] == 'ripetizioni' || d['unita'] == 'secondi') &&
          m['categoria'] == 'stretching_statico')
      ? ' per lato'
      : '';
  return (d['serie'] as int) > 1 ? '${d['serie']}×$rng $unita$perLato' : '$rng $unita$perLato';
}

Json _voce(Map m, String motivo) => {
      'id': m['id'],
      'nome': m['nome'],
      'dosaggio': dosaggioTesto(m),
      'zona': m['zona'],
      'cue': ((m['cue_tecnici'] as List?)?.isNotEmpty ?? false) ? (m['cue_tecnici'] as List).first : null,
      'motivo': motivo,
      'descrizione': m['descrizione'],
    };

Map<String, double> _zoneSeduta(DatiMotore db, List esercizi) {
  final zoneSchema = db.preparazione['ZONE_SCHEMA'] as Map;
  final distrettoZona = db.preparazione['DISTRETTO_ZONA'] as Map;
  final zone = <String, double>{};
  for (final ex in esercizi) {
    final sett = ex['settimane'] as List?;
    final n = (sett != null && sett.isNotEmpty) ? (sett[0] as Map)['serie'] as int : 3;
    final peso = n * (ex['ruolo'] == 'principale' ? 2.0 : 1.0);
    for (final z in (zoneSchema[ex['schema']] as List?) ?? const []) {
      zone[z as String] = (zone[z] ?? 0) + peso;
    }
    final z = distrettoZona[ex['distretto'] ?? ''] as String?;
    if (z != null) zone[z] = (zone[z] ?? 0) + peso * 0.5;
  }
  return zone;
}

List<Map> _scegli(List<Map> cand, Map<String, double> zone, Set<String> schemi, int n, PyRandom rng, List<String> preferiti0) {
  final preferiti = preferiti0.take(2).toList();
  final rumore = <String, double>{};
  for (final m in cand) {
    rumore[m['id'] as String] = rng.random();
  }
  double punteggio(Map m) {
    var s = (zone[m['zona']] ?? 0) + 2 * schemi.intersection({...(m['schemi_collegati'] as List).cast<String>()}).length;
    if (preferiti.contains(m['id'])) s += 50;
    return s + rumore[m['id']]!;
  }

  final scelti = <Map>[];
  final zoneUsate = <String>{};
  final restanti = ordinata<Map>(cand, punteggio, reverse: true);
  for (final m in restanti) {
    if (scelti.length >= n) break;
    if (punteggio(m) < 1 && !preferiti.contains(m['id'])) continue;
    if (zoneUsate.contains(m['zona']) && !preferiti.contains(m['id'])) continue;
    scelti.add(m);
    zoneUsate.add(m['zona'] as String);
  }
  for (final m in restanti) {
    if (scelti.length >= n) break;
    if (!scelti.contains(m) && punteggio(m) >= 1) scelti.add(m);
  }
  return scelti;
}

Json preparaSeduta(DatiMotore db, Map seduta, Map profilo, int seed) {
  final cat = db.mobilitaById;
  final prep = db.preparazione;
  final rng = PyRandom(seed);
  final infortuni = [for (final i in (profilo['infortuni'] as List?) ?? const []) i as String];
  final evitaMap = prep['EVITA'] as Map, utiliMap = prep['UTILI'] as Map, zonaInf = prep['ZONA_INFORTUNIO'] as Map;
  final evita = <String>{
    ...(prep['ESCLUSI_SEMPRE'] as List).cast<String>(),
    for (final i in infortuni) ...((evitaMap[i] as List?) ?? const []).cast<String>(),
  };
  final esercizi = seduta['esercizi'] as List;
  final zone = _zoneSeduta(db, esercizi);
  final preferiti = <String>[];
  for (final i in infortuni) {
    final utili = [for (final x in (utiliMap[i] as List?) ?? const []) if (!evita.contains(x)) x as String];
    final quanti = (zone[zonaInf[i] ?? ''] ?? 0) > 0 ? 2 : 1;
    preferiti.addAll(utili.take(quanti));
  }
  final zoneAllenate = {for (final e in zone.entries) if (e.value > 0) e.key};
  for (final i in infortuni) {
    final z = zonaInf[i] as String?;
    if (z != null) zone[z] = (zone[z] ?? 0) + 1;
  }
  final schemi = {for (final ex in esercizi) ex['schema'] as String};
  final gambe = const ['squat', 'lunge', 'hinge'].any(schemi.contains);
  final eta = (profilo['eta'] ?? 30) as num;
  final sedentario = profilo['stile_vita'] == 'sedentario';

  final ordine = gambe ? ['cyclette_easy', 'treadmill_incline_walk', 'rowing_easy'] : ['rowing_easy', 'cyclette_easy', 'treadmill_incline_walk'];
  final cardioId = [for (final c in ordine) if (cat.containsKey(c) && !evita.contains(c)) c];
  final cardio = [for (final c in cardioId) cat[c]!['nome']];
  final minuti = (eta >= 50 || sedentario) ? '8-10' : '5-8';
  final generale = {
    'minuti': minuti,
    'opzioni': [...cardio, 'Ellittica'],
    'opzioni_id': [...cardioId, null],
    'intensita': 'leggera: respiri più forte ma riesci a parlare (RPE 3-4 su 10)',
    'perche': 'Alza la temperatura dei muscoli e prepara cuore e articolazioni.',
  };

  final dinamici = [
    for (final m in cat.values)
      if ((m['fase'] as List).contains('riscaldamento') &&
          (m['categoria'] == 'mobilita_dinamica' || m['categoria'] == 'attivazione') &&
          !evita.contains(m['id']))
        m
  ];
  final nSpec = zone.length >= 3 ? 4 : 3;
  final specifico = [
    for (final m in _scegli(dinamici, zone, schemi, nSpec, rng, preferiti))
      _voce(m, preferiti.contains(m['id']) ? "per l'infortunio indicato" : "prepara: ${(m['zona'] as String).replaceAll('_', ' ')}")
  ];

  final livelloRaw = ((profilo['derivati'] as Map?) ?? const {})['livello'];
  final livello = vero(livelloRaw) ? (livelloRaw as num).toInt() : 2;
  final avv = prep['AVVICINAMENTO'] as Map;
  final principali = [
    for (final ex in esercizi)
      if (ex['ruolo'] == 'principale' && ((ex['settimane'] as List?) ?? const []).any((w) => vero((w as Map)['carico_kg']))) ex
  ];
  Json? avvicinamento;
  if (principali.isNotEmpty) {
    final primo = principali.first as Map;
    final attrezzi = {...(((primo['esercizio'] as Map)['attrezzatura'] as List?) ?? const []).cast<String>()};
    final pesante = attrezzi.intersection({'bilanciere', 'trap_bar', 'multipower'}).isNotEmpty;
    final schema = (pesante ? (avv['$livello'] ?? avv['2']) : avv['1']) as List;
    avvicinamento = {
      'slot_id': primo['slot_id'],
      'esercizio': (primo['esercizio'] as Map)['nome'],
      'schema': [for (final x in schema) {'percentuale': (x as List)[0], 'ripetizioni': x[1]}],
      'altri_esercizi': [for (final ex in principali.skip(1)) ex['slot_id']],
      'nota': 'Recupero breve (30-60 s) tra le serie di avvicinamento, senza arrivare alla fatica. '
          'Prima degli altri fondamentali bastano 1-2 serie leggere.',
    };
  } else if (esercizi.isNotEmpty) {
    final primo = (esercizi.cast<Map>().where((ex) => ex['ruolo'] == 'principale').firstOrNull ?? esercizi.first) as Map;
    avvicinamento = {
      'slot_id': primo['slot_id'],
      'esercizio': (primo['esercizio'] as Map)['nome'],
      'schema': [],
      'altri_esercizi': [],
      'nota': '1-2 serie facili del primo esercizio (versione assistita o con poco carico, 6-8 ripetizioni) prima delle serie allenanti.',
    };
  }

  final zoneInf = {for (final i in infortuni) zonaInf[i]};
  final finali = [
    for (final m in cat.values)
      if ((m['fase'] as List).contains('defaticamento') &&
          (m['categoria'] == 'stretching_statico' || m['categoria'] == 'mobilita_dinamica') &&
          !evita.contains(m['id']) &&
          (zoneAllenate.contains(m['zona']) || zoneInf.contains(m['zona'])))
        m
  ];
  final mobilita = [
    for (final m in _scegli(finali, zone, schemi, 3, rng, const []))
      _voce(m, zoneAllenate.contains(m['zona']) ? "${(m['zona'] as String).replaceAll('_', ' ')}: lavorata oggi" : "per l'infortunio indicato")
  ];

  return {
    'riscaldamento_generale': generale,
    'riscaldamento_specifico': specifico,
    'serie_avvicinamento': avvicinamento,
    'mobilita_finale': {
      'esercizi': mobilita,
      'nota': 'Facoltativa. Lo stretching statico a fine seduta (o in una seduta a parte, 2-3 volte a settimana) '
          'migliora la mobilità nel tempo; non previene i dolori muscolari del giorno dopo. Allunga senza dolore.',
    },
    'defaticamento': {
      'minuti': '5',
      'attivita': 'camminata lenta sul tapis roulant o cyclette senza resistenza',
      'nota': 'Facoltativo: aiuta a tornare calmi, ma non accelera il recupero né riduce i dolori muscolari.',
    },
  };
}

/// Aggiunge (o rigenera) la preparazione di ogni seduta del piano.
void aggiungi(DatiMotore db, Json piano) {
  final seed = ((piano['generazione'] as Map?)?['seed'] as num?)?.toInt() ?? 0;
  final profilo = (piano['profilo'] as Map?) ?? const {};
  for (final b in (piano['blocchi'] as List?) ?? const []) {
    final sedute = (b as Map)['sedute'] as List;
    for (var i = 0; i < sedute.length; i++) {
      (sedute[i] as Map)['preparazione'] = preparaSeduta(db, sedute[i] as Map, profilo, seed * 31 + (b['indice'] as int) * 7 + i);
    }
  }
}
