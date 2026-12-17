// Validazione e normalizzazione del profilo (onboarding). Porting di profile.py.

import 'dati.dart';
import 'py.dart';

class ErroreProfilo implements Exception {
  ErroreProfilo(this.errori);
  final List<String> errori;
  @override
  String toString() => errori.join('; ');
}

const profiloDefault = <String, dynamic>{
  'sesso': 'M',
  'eta': 30,
  'stile_vita': 'attivo',
  'altezza_cm': 175,
  'peso_kg': 75,
  'sport': <String>[],
  'focus_sport': 'bilanciato',
  'infortuni': <String>[],
  'giorni': 3,
  'durata_seduta_min': 60,
  'metodologia': 'auto',
  'obiettivo': 'ibrido',
  'esperienza': 'principiante',
  'zone_prioritarie': <String>[],
  'intensita_enfasi': 'moderata',
  'modello_progressione': 'auto',
  'esercizi_esclusi': <String>[],
};

num? _num(dynamic val, String nome, num lo, num hi, List<String> errori, {bool intero = false}) {
  num? v;
  if (val is num) {
    v = intero ? val.truncate() : val.toDouble();
  } else if (val is String) {
    v = intero ? int.tryParse(val.trim()) : double.tryParse(val.trim());
  }
  if (v == null) {
    errori.add('$nome: valore non numerico');
    return null;
  }
  if (!(lo <= v && v <= hi)) {
    errori.add('$nome: deve essere tra $lo e $hi');
    return null;
  }
  return v;
}

List<String> _listaDa(dynamic v) {
  if (v == null || v == '') return [];
  if (v is String) return [for (final s in v.split(',')) if (s.trim().isNotEmpty) s.trim()];
  return [for (final x in v as List) x as String];
}

List<String> _unici(Iterable<String> l) => {...l}.toList();

/// Restituisce (profilo normalizzato, avvisi). Solleva [ErroreProfilo] se invalido.
(Json, List<String>) normalizzaProfilo(DatiMotore db, Map? raw) {
  final p = <String, dynamic>{...profiloDefault};
  (raw ?? {}).forEach((k, v) {
    if (v != null && v != '') p[k as String] = v;
  });
  final errori = <String>[];
  final avvisi = <String>[];

  final s = p['sesso'].toString().toUpperCase();
  final sesso = s.isEmpty ? '' : s.substring(0, 1);
  if (sesso != 'M' && sesso != 'F') errori.add('sesso: usa M o F');
  p['sesso'] = sesso;

  p['eta'] = _num(p['eta'], 'eta', 14, 90, errori, intero: true);
  p['altezza_cm'] = _num(p['altezza_cm'], 'altezza_cm', 120, 230, errori);
  p['peso_kg'] = _num(p['peso_kg'], 'peso_kg', 35, 250, errori);
  p['giorni'] = _num(p['giorni'], 'giorni', 2, 6, errori, intero: true);
  p['durata_seduta_min'] = _num(p['durata_seduta_min'], 'durata_seduta_min', 30, 150, errori, intero: true);

  if (p['stile_vita'] != 'sedentario' && p['stile_vita'] != 'attivo') {
    errori.add("stile_vita: usa 'sedentario' o 'attivo'");
  }

  final esp = p['esperienza'];
  int? livello;
  if (esp is int) {
    livello = esp;
  } else if (esp is String && RegExp(r'^\d+$').hasMatch(esp)) {
    livello = int.parse(esp);
  } else {
    livello = db.livelloDaNome[esp.toString().toLowerCase()];
  }
  if (!db.livelli.containsKey(livello)) {
    errori.add('esperienza: usa uno tra ${db.livelloDaNome.keys.toList()}');
    livello = 1;
  }
  p['esperienza'] = db.livelli[livello];

  if (!db.m('OBIETTIVI').containsKey(p['obiettivo'])) errori.add('obiettivo: usa uno tra ${db.m('OBIETTIVI').keys.toList()}');
  if (p['metodologia'] != 'auto' && !db.m('SPLIT').containsKey(p['metodologia'])) {
    errori.add("metodologia: usa 'auto' o uno tra ${db.m('SPLIT').keys.toList()}");
  }
  if (p['modello_progressione'] != 'auto' && !db.m('MODELLI_PROGRESSIONE').containsKey(p['modello_progressione'])) {
    errori.add("modello_progressione: usa 'auto' o uno tra ${db.m('MODELLI_PROGRESSIONE').keys.toList()}");
  }

  final sport = _listaDa(p['sport']);
  final sportOk = db.m('SPORT');
  final sportIgnoti = sport.where((x) => !sportOk.containsKey(x)).toList();
  if (sportIgnoti.isNotEmpty) errori.add('sport non riconosciuti: $sportIgnoti. Valori ammessi: ${sportOk.keys.toList()}');
  p['sport'] = _unici(sport).where(sportOk.containsKey).toList();
  if (p['focus_sport'] == null || p['focus_sport'] == '') p['focus_sport'] = 'bilanciato';
  if (!db.m('FOCUS_SPORT').containsKey(p['focus_sport'])) errori.add('focus_sport: usa uno tra ${db.m('FOCUS_SPORT').keys.toList()}');

  final inf = _listaDa(p['infortuni']);
  final infIgnoti = inf.where((x) => !db.infortuni.containsKey(x)).toList();
  if (infIgnoti.isNotEmpty) errori.add('infortuni non riconosciuti: $infIgnoti. Valori ammessi: ${db.infortuni.keys.toList()}');
  p['infortuni'] = _unici(inf).where(db.infortuni.containsKey).toList();

  final zone = _listaDa(p['zone_prioritarie']);
  final zoneIgnote = zone.where((z) => !db.zone.containsKey(z)).toList();
  if (zoneIgnote.isNotEmpty) errori.add('zone_prioritarie non riconosciute: $zoneIgnote. Valori ammessi: ${db.zone.keys.toList()}');
  p['zone_prioritarie'] = _unici(zone).where(db.zone.containsKey).toList();
  if (p['intensita_enfasi'] != 'moderata' && p['intensita_enfasi'] != 'forte') {
    errori.add("intensita_enfasi: usa 'moderata' o 'forte'");
  }

  p['esercizi_esclusi'] = _unici(_listaDa(p['esercizi_esclusi']));

  if (errori.isNotEmpty) throw ErroreProfilo(errori);

  // ---- derivati
  final d = <String, dynamic>{};
  d['livello'] = livello;
  final peso = p['peso_kg'] as num, alt = p['altezza_cm'] as num;
  final bmi = peso / ((alt / 100) * (alt / 100));
  d['bmi'] = pyRound(bmi, 1);
  if (bmi >= 30) {
    avvisi.add('BMI ${_py(d['bmi'])}: privilegio macchine ed esercizi a basso impatto; affianca attività aerobica e, se serve, un parere medico.');
  }
  final eta = p['eta'] as int;
  if (eta < 18) avvisi.add('Età sotto i 18 anni: il programma va seguito con un istruttore; enfasi muscolare disattivata [ENF 5.4].');
  if (eta >= 60) avvisi.add('Da 60 anni: RIR minimo 2, frequenza ≥ 2 per muscolo e niente esercizi ad alta complessità tecnica [ENF 5.4].');

  final gmax = db.perLivello('GIORNI_MAX_PER_LIVELLO', livello!);
  final giorni = p['giorni'] as int;
  d['giorni_pesi'] = giorni < gmax ? giorni : gmax;
  if (giorni > gmax) {
    avvisi.add('Con livello ${db.livelli[livello]} si consigliano al massimo $gmax sedute di pesi: '
        'i ${giorni - gmax} giorni in più sono per cardio, mobilità o sport.');
  }

  var zoneAtt = List<String>.from(p['zone_prioritarie'] as List);
  if (eta < 18) zoneAtt = [];
  int zmax, gmaxZ;
  final durata = p['durata_seduta_min'] as int;
  if (livello == 1) {
    (zmax, gmaxZ) = (1, 1);
  } else if ((d['giorni_pesi'] as int) <= 2 || durata <= 45) {
    (zmax, gmaxZ) = (1, 1);
  } else if ((d['giorni_pesi'] as int) <= 4) {
    (zmax, gmaxZ) = (2, 1);
  } else {
    (zmax, gmaxZ) = (3, 1);
  }
  final grandiSet = db.insieme('ZONE_GRANDI');
  final accettate = <String>[], inCoda = <String>[];
  var grandi = 0;
  for (final z in zoneAtt) {
    if (accettate.length >= zmax || (grandiSet.contains(z) && grandi >= gmaxZ)) {
      inCoda.add(z);
      continue;
    }
    accettate.add(z);
    if (grandiSet.contains(z)) grandi++;
  }
  if (inCoda.isNotEmpty) {
    avvisi.add('Zone prioritarie in coda per il prossimo ciclo: ${inCoda.join(', ')} '
        '(con questo profilo massimo $zmax zona/e, di cui $gmaxZ grande) [ENF 3.1].');
  }
  d['zone_attive'] = accettate;
  d['zone_in_coda'] = inCoda;
  var intensita = p['intensita_enfasi'] as String;
  if (livello == 1 && intensita == 'forte') {
    intensita = 'moderata';
    avvisi.add("Il principiante usa solo l'enfasi moderata [ENF 3.1].");
  }
  if (p['obiettivo'] == 'ricomposizione' && intensita == 'forte') intensita = 'moderata';
  d['intensita_enfasi'] = intensita;

  if (p['modello_progressione'] != 'auto') {
    d['modello_progressione'] = p['modello_progressione'];
  } else if (livello == 1) {
    d['modello_progressione'] = 'lineare';
  } else if (livello == 2) {
    d['modello_progressione'] = 'doppia';
  } else {
    d['modello_progressione'] = 'rir';
  }
  p['derivati'] = d;
  return (p, avvisi);
}

/// Numero come lo stampa Python (float con ".0").
String _py(dynamic v) => v is double && v == v.roundToDouble() ? '${v.toInt()}.0' : '$v';
