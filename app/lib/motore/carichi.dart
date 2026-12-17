// Stima dei carichi: e1RM iniziale, carico per ripetizioni + RIR,
// arrotondamento per attrezzo. Porting di loads.py.

import 'dati.dart';
import 'py.dart';

double e1rm(num kg, num ripetizioni, [num rir = 0]) => kg * (1 + (ripetizioni + rir) / 30);

double caricoDaE1rm(num e1, num ripetizioni, num rir) => e1 / (1 + (ripetizioni + rir) / 30);

double passoAttrezzo(Map e) =>
    const {
      'bilanciere': 2.5,
      'trap_bar': 2.5,
      'multipower': 2.5,
      'manubri': 2.0,
      'kettlebell': 4.0,
      'macchina': 5.0,
      'cavi': 2.5,
    }[DatiMotore.attrezzoPrincipale(e)] ??
    2.5;

double arrotonda(Map e, num kg) {
  final passo = passoAttrezzo(e);
  // al passo più vicino (la mezza in su), come loads.py
  final v = (kg / passo + 0.5).floor() * passo;
  return v > passo ? v : passo;
}

const distrettiSuperiori = {'pettorali', 'spalle_laterali', 'spalle_posteriori', 'spalle_anteriori', 'bicipiti', 'tricipiti', 'dorsali', 'trapezio'};

String areaCorpo(DatiMotore db, Map e) {
  final sup = db.insieme('SCHEMI_SUPERIORI').contains(e['schema']) || distrettiSuperiori.contains(e['distretto']);
  return sup ? 'superiore' : 'inferiore';
}

/// Quanto sei più forte (o meno) della stima da profilo, per parte del corpo.
Map<String, double> calibrazionePersonale(DatiMotore db, Map e1rmNoti, Json profilo) {
  final rapporti = <String, List<double>>{'superiore': [], 'inferiore': []};
  e1rmNoti.forEach((eid, v) {
    final e = db.get(eid as String);
    if (e == null || !vero(v)) return;
    final stima = stimaE1rmIniziale(db, e, profilo);
    if (vero(stima)) rapporti[areaCorpo(db, e)]!.add((v as num) / stima!);
  });
  final tutti = [for (final l in rapporti.values) ...l]..sort();
  final out = <String, double>{};
  rapporti.forEach((area, l0) {
    final lst = l0.length >= 2 ? ([...l0]..sort()) : tutti;
    if (lst.length >= 2) {
      final h = lst.length ~/ 2;
      final mediana = lst.length.isOdd ? lst[h] : (lst[h - 1] + lst[h]) / 2;
      out[area] = pyRound(mediana < 0.6 ? 0.6 : (mediana > 1.6 ? 1.6 : mediana), 2);
    }
  });
  return out;
}

double? stimaE1rmIniziale(DatiMotore db, Map e, Map profilo) {
  final rapp = db.rapportoE1rmPc[e['id']];
  if (rapp == null) return null;
  final d = profilo['derivati'] as Map;
  var v = rapp * (profilo['peso_kg'] as num) * (db.m('MOLT_LIVELLO_E1RM')['${d['livello']}'] as num);
  if (profilo['sesso'] == 'F') v *= (db.m('FATTORE_DONNA')[areaCorpo(db, e)] as num);
  if (profilo['stile_vita'] == 'sedentario') v *= 0.85;
  final eta = profilo['eta'] as num;
  if (eta >= 60) {
    v *= 0.8;
  } else if (eta >= 50) {
    v *= 0.9;
  }
  if ((d['bmi'] as num) >= 30) v *= 0.85;
  return pyRound(v, 1);
}

double crescitaSettimanale(DatiMotore db, int livello) => (db.m('CRESCITA_E1RM_SETTIMANALE')['$livello'] as num).toDouble();

String notaCarico(Map e) {
  final attr = DatiMotore.attrezzoPrincipale(e);
  if (attr == 'manubri') return 'kg per manubrio';
  if (attr == 'macchina' || attr == 'cavi') return 'kg indicativi: le macchine variano, regola sul RIR';
  if (attr == 'corpo_libero') return 'corpo libero';
  return '';
}

String testoProgressione(DatiMotore db, String modello, String ruolo, Map e, int livello) {
  final inferiore = const ['squat', 'hinge', 'lunge'].contains(e['schema']);
  final unita = (e['range_ripetizioni_consigliato'] as Map?)?['unita'];
  if (unita == 'secondi' || unita == 'metri') {
    return 'Aumenta di 5 s (o 5 m) quando completi tutte le serie in cima al range; poi passa a una variante più difficile.';
  }
  if (DatiMotore.attrezzoPrincipale(e) == 'corpo_libero' && !db.rapportoE1rmPc.containsKey(e['id'])) {
    return 'Prima aumenta le ripetizioni fino al massimo del range, poi aggiungi zavorra (+1,25-2,5 kg) o passa alla variante più difficile.';
  }
  if ((ruolo == 'principale' || ruolo == 'secondario') && modello == 'lineare') {
    final inc = inferiore ? '5 kg' : '2,5 kg';
    return 'Progressione lineare: +$inc ogni seduta finché chiudi tutte le serie con il RIR target. '
        'Primo fallimento: ripeti il carico; secondo di fila: -10% e riparti.';
  }
  if (ruolo == 'principale' && modello == 'rir') {
    return 'Carico autoregolato: regola il carico sul RIR della prima serie '
        '(RIR più alto del target di 2 = +2 salti; +1 = +1 salto; 1 sotto = invariato; 2 sotto = -1 salto).';
  }
  return 'Doppia progressione: quando chiudi tutte le serie al massimo del range con il RIR target, '
      'aumenta il carico del salto minimo e riparti dal minimo del range.';
}

/// Alternativa come appare nel piano, con e1RM di partenza e passo dei kg.
Json schedaAlternativa(DatiMotore db, Json e, Json profilo, [Map? e1rmNoti]) {
  var e1 = (e1rmNoti ?? const {})[e['id']] as num?;
  if (!vero(e1)) {
    final rr = (e['range_ripetizioni_consigliato'] as Map?) ?? const {};
    e1 = (rr['unita'] ?? 'ripetizioni') == 'ripetizioni' ? stimaE1rmIniziale(db, e, profilo) : null;
  }
  return {...DatiMotore.schedaPiano(e), 'e1rm_kg': vero(e1) ? pyRound(e1!, 1) : null, 'passo_kg': passoAttrezzo(e)};
}
