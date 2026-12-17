// Catalogo esercizi offline (assets/catalogo.json, generato dal database del
// backend con backend/scripts/esporta_catalogo.py): ricerca per lo swap e
// aggiunta di un esercizio a una seduta.

import 'dart:convert';
import 'dart:math' as math;

import 'diario.dart';

class Catalogo {
  Catalogo(this.esercizi) : _perId = {for (final e in esercizi) e['id'].toString(): e};
  final List<Json> esercizi;
  final Map<String, Json> _perId;

  factory Catalogo.daJson(String testo) {
    final d = jsonDecode(testo) as Map;
    return Catalogo([for (final e in d['esercizi'] as List) Map<String, dynamic>.from(e as Map)]);
  }

  Json? get(String id) => _perId[id];

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[àá]'), 'a')
      .replaceAll(RegExp('[èé]'), 'e')
      .replaceAll(RegExp('[ìí]'), 'i')
      .replaceAll(RegExp('[òó]'), 'o')
      .replaceAll(RegExp('[ùú]'), 'u');

  /// Ricerca per parole (nome, attrezzi, muscoli). Con [simileA] prima gli
  /// esercizi dello stesso schema e distretto, poi gli altri.
  List<Json> cerca(String testo, {Map? simileA, Set<String> escludi = const {}}) {
    final parole = _norm(testo).split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final out = <(int, Json)>[];
    for (final e in esercizi) {
      if (escludi.contains(e['id'])) continue;
      final pagliaio = _norm([
        e['nome'],
        ...(e['attrezzatura'] as List? ?? []),
        e['schema'],
        e['distretto'] ?? '',
        for (final g in ((e['gruppi'] as Map?) ?? {}).keys) etichetteGruppi[g] ?? g,
      ].join(' ').replaceAll('_', ' '));
      if (!parole.every(pagliaio.contains)) continue;
      var punteggio = intero(e['popolarita']) ?? 0;
      if (simileA != null) {
        if (e['schema'] == simileA['schema']) punteggio += 20;
        if (e['distretto'] != null && e['distretto'] == simileA['distretto']) punteggio += 20;
      }
      out.add((punteggio, e));
    }
    out.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final x in out) x.$2];
  }
}

/// Stima e1RM del profilo (parametri.stime_e1rm, scritta dalla webapp).
double? stimaE1rm(Json piano, String id) => numero(((piano['parametri'] as Map?)?['stime_e1rm'] as Map?)?[id]);

/// Esercizio del catalogo nella forma di un'alternativa del piano (come scheda_alternativa nel backend).
Json alternativaDaCatalogo(Json c, Json piano) => {
      'id': c['id'],
      'nome': c['nome'],
      'attrezzatura': c['attrezzatura'] ?? [],
      'schema': c['schema'],
      'distretto': c['distretto'],
      'cue_tecnici': c['cue_tecnici'] ?? [],
      'controindicazioni': c['controindicazioni'] ?? [],
      'gruppi': c['gruppi'] ?? {},
      'e1rm_kg': stimaE1rm(piano, c['id'].toString()),
      'passo_kg': numero(c['passo_kg']) ?? passoKg(c),
    };

const _recuperoRuolo = {'principale': 150, 'secondario': 120, 'accessorio': 90, 'isolamento': 75, 'core': 60};
const rirScarico = 4;

/// Alternative per un esercizio aggiunto: quelle indicate nel catalogo, poi le più
/// popolari dello stesso schema e distretto.
List<Json> _alternativePer(Json c, Catalogo catalogo, Json piano, Set<String> esclusi) {
  final ids = <String>[...((c['alternative'] as List?) ?? []).map((x) => x.toString())];
  for (final e in catalogo.esercizi) {
    if (e['schema'] == c['schema'] && e['distretto'] == c['distretto']) ids.add(e['id'].toString());
  }
  final out = <Json>[];
  for (final id in ids) {
    if (id == c['id'] || esclusi.contains(id) || out.any((a) => a['id'] == id)) continue;
    final e = catalogo.get(id);
    if (e != null) out.add(alternativaDaCatalogo(e, piano));
    if (out.length == 4) break;
  }
  return out;
}

/// Aggiunge l'esercizio [c] del catalogo alla seduta con indice [indiceSeduta] in
/// tutti i blocchi (come /api/piani/aggiungi), prima degli esercizi di core.
/// Serie: [serie] nelle settimane di carico, metà nello scarico; RIR settimana per
/// settimana preso da un esercizio dello stesso tipo nella seduta; kg dall'e1RM
/// (diario, poi stima del profilo). Restituisce quante sedute ha cambiato.
int aggiungiEsercizio(Json piano, int indiceSeduta, Json c, Catalogo catalogo, {int serie = 3}) {
  final memoria = memoriaEsercizi(piano);
  final id = c['id'].toString();
  final ruolo = c['ruolo']?.toString() ?? 'accessorio';
  final parametri = (piano['parametri'] as Map?) ?? {};
  // stesso range con cui la webapp prescrive un esercizio aggiunto (parametri.ripetizioni_aggiunta)
  final rr = Map<String, dynamic>.from(((parametri['ripetizioni_aggiunta'] as Map?)?[id] as Map?) ??
      (c['range_ripetizioni_consigliato'] as Map?) ??
      {'min': 8, 'max': 12, 'unita': 'ripetizioni'});
  final crescita = numero(parametri['crescita_e1rm_settimanale']) ?? 0;
  var caricoPrecedenti = 0;
  final perKg = rr['unita'] == 'ripetizioni';
  final e1 = perKg ? (memoria[id]?.e1rmKg ?? stimaE1rm(piano, id)) : null;
  final passo = numero(c['passo_kg']) ?? passoKg(c);
  final rec = (c['recupero_consigliato'] as Map?) ?? {};
  var recupero = _recuperoRuolo[ruolo] ?? 90;
  recupero = math.min(math.max(recupero, intero(rec['min_sec']) ?? recupero), intero(rec['max_sec']) ?? recupero);
  final esclusi = {...(((piano['profilo'] as Map?)?['esercizi_esclusi'] as List?) ?? []).map((e) => e.toString())};
  serie = serie.clamp(1, 6);
  var n = 0;
  for (final b in blocchi(piano)) {
    final precedentiQui = caricoPrecedenti;
    caricoPrecedenti += settimaneBlocco(b).where((w) => w['tipo'] != 'scarico').length;
    final s = sedute(b).where((x) => intero(x['indice']) == indiceSeduta).firstOrNull;
    if (s == null) continue;
    final lista = esercizi(s);
    if (lista.any((x) => idEsercizio(x) == id)) continue;
    // riferimento per il RIR: stesso ruolo, poi qualsiasi accessorio, poi il primo
    final rif = lista.where((x) => x['ruolo'] == ruolo).firstOrNull ??
        lista.where((x) => x['ruolo'] != 'principale').firstOrNull ??
        lista.firstOrNull;
    final nMax = lista.map((x) => int.tryParse(RegExp(r'-e(\d+)$').firstMatch(x['slot_id'].toString())?.group(1) ?? '') ?? 0).fold(0, math.max);
    final settimane = <Json>[];
    double? ultimoKg;
    var k = 0;
    final ws = settimaneBlocco(b);
    for (var i = 0; i < ws.length; i++) {
      final w = ws[i];
      final carico = w['tipo'] != 'scarico';
      final rifW = rif == null ? null : prescrizione(rif, intero(w['settimana']) ?? 0);
      final rir = intero(rifW?['rir']) ?? (carico ? 2 : rirScarico);
      double? kg;
      if (e1 != null) {
        if (carico) {
          // e1RM proiettato con la crescita settimanale, come nel pianificatore
          final e1k = e1 * math.pow(1 + crescita, precedentiQui + k);
          kg = arrotondaKg(e1k / (1 + ((intero(rr['min']) ?? 8) + rir) / 30), passo);
          ultimoKg = kg;
        } else if (ultimoKg != null) {
          kg = c['tipo'] == 'multiarticolare' ? arrotondaKg(ultimoKg * 0.9, passo) : ultimoKg;
        }
      }
      if (carico) k++;
      settimane.add({
        'settimana': w['settimana'],
        'tipo': carico ? 'carico' : 'scarico',
        'serie': carico ? serie : (serie / 2).ceil(),
        'rir': rir,
        'carico_kg': kg,
      });
    }
    final nuovo = <String, dynamic>{
      'slot_id': '${s['seduta_id']}-e${nMax + 1}',
      'chiave_slot': '${s['template']}:utente-$id',
      'ordine': 0,
      'schema': c['schema'],
      'ruolo': ruolo,
      'distretto': c['distretto'],
      'pref': null,
      'prioritario': false,
      'aggiunto_da_utente': true,
      'esercizio': {
        for (final k in ['id', 'nome', 'attrezzatura', 'schema', 'distretto', 'cue_tecnici', 'controindicazioni', 'gruppi']) k: c[k],
      },
      'alternative': _alternativePer(c, catalogo, piano, esclusi),
      'ripetizioni': {'min': rr['min'], 'max': rr['max'], 'unita': rr['unita']},
      'recupero_sec': recupero,
      'modello': 'doppia',
      'progressione': c['progressione'] ?? '',
      'e1rm_kg': e1 == null ? null : arrotonda1(e1),
      'fonte_carico': e1 == null ? null : (memoria[id]?.e1rmKg != null ? 'storico' : 'stima'),
      'nota_carico': c['nota_carico'] ?? '',
      'settimane': settimane,
      'log': <Json>[],
      'gradimento': null,
    };
    final pos = lista.indexWhere((x) => x['ruolo'] == 'core');
    lista.insert(pos < 0 ? lista.length : pos, nuovo);
    for (var i = 0; i < lista.length; i++) {
      lista[i]['ordine'] = i + 1;
    }
    s['esercizi'] = lista;
    n++;
  }
  return n;
}

/// Un esercizio si può togliere solo se l'hai aggiunto tu e non ha ancora diario.
bool rimovibile(Json piano, Json ex) {
  if (ex['aggiunto_da_utente'] != true) return false;
  for (final b in blocchi(piano)) {
    for (final s in sedute(b)) {
      for (final x in esercizi(s)) {
        if (x['chiave_slot'] == ex['chiave_slot'] && idEsercizio(x) == idEsercizio(ex) && ((x['log'] as List?) ?? []).isNotEmpty) return false;
      }
    }
  }
  return true;
}

/// Toglie l'esercizio aggiunto da tutti i blocchi (come /api/piani/rimuovi).
int rimuoviEsercizio(Json piano, Json ex) {
  var n = 0;
  for (final b in blocchi(piano)) {
    for (final s in sedute(b)) {
      final lista = esercizi(s);
      final prima = lista.length;
      lista.removeWhere((x) => x['chiave_slot'] == ex['chiave_slot'] && idEsercizio(x) == idEsercizio(ex));
      n += prima - lista.length;
      for (var i = 0; i < lista.length; i++) {
        lista[i]['ordine'] = i + 1;
      }
      s['esercizi'] = lista;
    }
  }
  return n;
}
