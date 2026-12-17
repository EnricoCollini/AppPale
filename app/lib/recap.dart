// Recap di fine settimana: quando tutte le sedute della settimana hanno un
// esito, l'app mostra com'è andata e chiede la fatica percepita, poi
// "mantieni il piano" (un tocco) o "adatta" (ripianifica da qui).
//
// Nel piano JSON (campi nuovi, facoltativi, ignorati dalla webapp):
//   "recap_settimane": [{"settimana": 2, "fatica": "normale", "scelta": "mantieni",
//                        "data": "2026-12-17", "sedute_completate": 3, "sedute_pianificate": 3,
//                        "volume_pct": 96, "tonnellaggio_kg": 8120}]
//   "feedback": {"fatica": 3}   (l'ultima fatica, scala 1-5: la usa il ciclo successivo)
//
// Questa è la base dell'adattamento settimanale: la volume_pct di ogni
// settimana servirà allo scarico dinamico (sotto il 60% conta come scarico).

import 'diario.dart';

const fatiche = {'fresco': 2, 'normale': 3, 'stanco': 4};

class DatiRecap {
  DatiRecap({
    required this.settimana,
    required this.tipo,
    required this.completate,
    required this.pianificate,
    required this.tonnellaggio,
    required this.seriePianificate,
    required this.serieFatte,
    required this.prossimaScarico,
    required this.ultima,
  });
  final int settimana;
  final String tipo;
  final int completate, pianificate;
  final double tonnellaggio;
  final double seriePianificate, serieFatte;
  final bool prossimaScarico;
  final bool ultima;

  int get volumePct => seriePianificate <= 0 ? 0 : (serieFatte / seriePianificate * 100).round();
}

List<Json> recapSalvati(Json piano) => [for (final r in (piano['recap_settimane'] as List? ?? [])) r as Json];

bool recapFatto(Json piano, int settimana) => recapSalvati(piano).any((r) => intero(r['settimana']) == settimana);

/// Settimane del piano in ordine, con il loro tipo.
List<(int, String)> settimanePiano(Json piano) => [
      for (final b in blocchi(piano))
        for (final w in settimaneBlocco(b)) (intero(w['settimana']) ?? 0, w['tipo']?.toString() ?? 'carico')
    ];

/// La settimana da riassumere: l'ultima con tutte le sedute chiuse e senza
/// recap, purché non sia già cominciata quella dopo e non sia l'ultima del
/// piano (lì c'è il riepilogo di fine ciclo).
int? settimanaDaRecap(Json piano) {
  final cal = calendario(piano);
  final sett = settimanePiano(piano);
  int? candidata;
  for (final (n, _) in sett) {
    final sue = cal.where((a) => a.settimana == n).toList();
    if (sue.isEmpty || sue.any((a) => esitoEsplicito(a.seduta, a.settimana) == null)) break;
    candidata = n;
  }
  if (candidata == null || candidata == sett.last.$1 || recapFatto(piano, candidata)) return null;
  // se la settimana dopo è già cominciata il recap ha perso il momento
  final dopo = cal.where((a) => a.settimana == candidata! + 1);
  if (dopo.any((a) => esitoEsplicito(a.seduta, a.settimana) != null)) return null;
  return candidata;
}

DatiRecap datiRecap(Json piano, int settimana) {
  final cal = calendario(piano).where((a) => a.settimana == settimana).toList();
  final sett = settimanePiano(piano);
  final i = sett.indexWhere((w) => w.$1 == settimana);
  final perGruppo = seriePerGruppo(piano, settimana);
  var pian = 0.0, fatte = 0.0;
  for (final v in perGruppo.values) {
    pian += v.pianificate;
    fatte += v.fatte;
  }
  return DatiRecap(
    settimana: settimana,
    tipo: i >= 0 ? sett[i].$2 : 'carico',
    completate: cal.where((a) => esitoEsplicito(a.seduta, a.settimana) == 'completata').length,
    pianificate: cal.length,
    tonnellaggio: tonnellaggioPerSettimana(piano)[settimana] ?? 0,
    seriePianificate: pian,
    serieFatte: fatte,
    prossimaScarico: i >= 0 && i + 1 < sett.length && sett[i + 1].$2 == 'scarico',
    ultima: i == sett.length - 1,
  );
}

/// Salva il recap della settimana e la fatica (anche in feedback, per il ciclo dopo).
void salvaRecap(Json piano, DatiRecap d, {required String fatica, required String scelta, String? data}) {
  final lista = recapSalvati(piano)..removeWhere((r) => intero(r['settimana']) == d.settimana);
  lista.add({
    'settimana': d.settimana,
    'fatica': fatica,
    'scelta': scelta,
    'data': data ?? oggiIso(),
    'sedute_completate': d.completate,
    'sedute_pianificate': d.pianificate,
    'volume_pct': d.volumePct,
    'tonnellaggio_kg': d.tonnellaggio.round(),
  });
  lista.sort((a, b) => (intero(a['settimana']) ?? 0).compareTo(intero(b['settimana']) ?? 0));
  piano['recap_settimane'] = lista;
  piano['feedback'] = {...((piano['feedback'] as Map?) ?? {}).cast<String, dynamic>(), 'fatica': fatiche[fatica] ?? 3};
}

/// Settimana fin dove è arrivato il piano (0 se non è cominciato), per
/// "adatta il piano da qui"; null se il ciclo è finito (c'è il nuovo ciclo).
int? settimanaInCorso(Json piano) {
  if (statoSedute(piano).concluso) return null;
  var ultima = 0;
  for (final a in calendario(piano)) {
    if (esitoSeduta(a.seduta, a.settimana) != null && a.settimana > ultima) ultima = a.settimana;
  }
  return ultima;
}
