// Diario di allenamento sul piano JSON di AppPale.
//
// Il piano resta il JSON prodotto dal pianificatore (webapp), letto e
// scritto come Map così ogni campo che l'app non conosce torna intatto
// alla webapp. Le regole sono le stesse di backend/generator/diario.py:
// il file shared/diario_esempio.json è verificato dai test di entrambi.
//
// Cosa scrive l'app nel piano:
// - esercizio.log: [{settimana, data, serie: [{kg, ripetizioni}]}]
//   (solo le serie fatte davvero: 2 voci se ne hai fatte 2 su 3);
// - seduta.esiti: [{settimana, stato: "completata"|"saltata", data}];
// - all'import di un piano nuovo, storico.esercizi[id].ultime_serie/e1rm_kg
//   per gli esercizi che il piano nuovo non ricorda ancora.

const int rirAssunto = 1;
const int serieMemoria = 3;

typedef Json = Map<String, dynamic>;

double? numero(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().replaceAll(',', '.'));
}

int? intero(dynamic v) {
  final n = numero(v);
  return n?.round();
}

/// Arrotonda a un decimale con la mezza in su (come arrotonda_1 nel backend).
double arrotonda1(double v) => (v * 10 + 0.5).floorToDouble() / 10;

String oggiIso([DateTime? ora]) {
  final d = ora ?? DateTime.now();
  String due(int x) => x.toString().padLeft(2, '0');
  return '${d.year}-${due(d.month)}-${due(d.day)}';
}

/// Serie di una voce del diario, negli stessi formati accettati dal backend.
List<Json> serieVoce(Json voce) {
  final serie = voce['serie'];
  if (serie is List) {
    return serie
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .where((s) => s['ripetizioni'] != null && s['ripetizioni'] != '')
        .toList();
  }
  final rip = voce['ripetizioni'];
  if (rip == null) return [];
  final ripList = rip is List ? rip : [rip];
  final kg = voce['kg'];
  final kgList = kg is List ? List<dynamic>.from(kg) : List<dynamic>.filled(ripList.length, kg);
  while (kgList.length < ripList.length) {
    kgList.add(kgList.isEmpty ? null : kgList.last);
  }
  return [
    for (var i = 0; i < ripList.length; i++) {'kg': kgList[i], 'ripetizioni': ripList[i], 'rir': voce['rir']},
  ];
}

/// e1RM (Epley con RIR, 1 di margine se non indicato). Null a corpo libero o oltre 15+RIR.
double? e1rmSerie(Json s) {
  final kg = numero(s['kg']) ?? 0;
  final r = intero(s['ripetizioni']) ?? 0;
  if (kg <= 0 || r <= 0) return null;
  final rir = intero(s['rir']) ?? rirAssunto;
  if (r + rir > 15) return null;
  return kg * (1 + (r + rir) / 30);
}

double? migliorE1rm(List<Json> serie) {
  double? best;
  for (final s in serie) {
    final v = e1rmSerie(s);
    if (v != null && (best == null || v > best)) best = v;
  }
  return best;
}

// ------------------------------------------------------------ struttura piano
List<Json> blocchi(Json piano) => [for (final b in (piano['blocchi'] as List? ?? [])) b as Json];
List<Json> sedute(Json blocco) => [for (final s in (blocco['sedute'] as List? ?? [])) s as Json];
List<Json> esercizi(Json seduta) => [for (final e in (seduta['esercizi'] as List? ?? [])) e as Json];
List<Json> settimaneBlocco(Json blocco) => [for (final w in (blocco['settimane'] as List? ?? [])) w as Json];

/// Una seduta in una certa settimana: l'unità che si fa in palestra.
class Allenamento {
  Allenamento(this.blocco, this.seduta, this.settimana, this.tipo);
  final Json blocco;
  final Json seduta;
  final int settimana;
  final String tipo; // carico | scarico
  String get nome => seduta['nome']?.toString() ?? 'Seduta';
  String get chiave => '${seduta['seduta_id']}@$settimana';
}

/// Tutte le sedute del piano, nell'ordine in cui vanno fatte.
List<Allenamento> calendario(Json piano) {
  final out = <Allenamento>[];
  for (final b in blocchi(piano)) {
    for (final w in settimaneBlocco(b)) {
      for (final s in sedute(b)) {
        out.add(Allenamento(b, s, intero(w['settimana']) ?? 0, w['tipo']?.toString() ?? 'carico'));
      }
    }
  }
  return out;
}

/// Prescrizione dell'esercizio in quella settimana (serie, kg, eventuali ripetizioni modificate).
Json prescrizione(Json ex, int settimana) {
  for (final w in (ex['settimane'] as List? ?? [])) {
    if (intero(w['settimana']) == settimana) return w as Json;
  }
  return {};
}

String unita(Json ex) => (ex['ripetizioni'] as Map?)?['unita']?.toString() ?? 'ripetizioni';

/// Testo "4 × 6-8" con eventuale schema a piramide.
String testoPrescrizione(Json ex, int settimana) {
  final p = prescrizione(ex, settimana);
  final rr = (p['ripetizioni'] ?? ex['ripetizioni']) as Map? ?? {};
  final schema = p['schema_ripetizioni'] ?? ex['schema_ripetizioni'];
  final u = unita(ex) == 'secondi' ? ' sec' : (unita(ex) == 'metri' ? ' m' : '');
  final serie = p['serie'] ?? '?';
  if (schema is List && schema.isNotEmpty) return '$serie serie: ${schema.join('/')}$u';
  final min = rr['min'], max = rr['max'];
  final range = min == max ? '$min' : '$min-$max';
  return '$serie × $range$u';
}

// ------------------------------------------------------------------- diario
Json? voceDiario(Json ex, int settimana) {
  for (final v in (ex['log'] as List? ?? [])) {
    if (intero(v['settimana']) == settimana) return v as Json;
  }
  return null;
}

/// Scrive le serie fatte (vuoto = cancella la voce). La data resta quella della prima registrazione.
void registraSerie(Json ex, int settimana, List<Json> serie, {String? data}) {
  final log = [for (final v in (ex['log'] as List? ?? [])) v as Json];
  final vecchia = voceDiario(ex, settimana);
  log.removeWhere((v) => intero(v['settimana']) == settimana);
  final valide = serie.where((s) => s['ripetizioni'] != null).toList();
  if (valide.isNotEmpty) {
    log.add({'settimana': settimana, 'data': vecchia?['data'] ?? data ?? oggiIso(), 'serie': valide});
  }
  ex['log'] = log;
}

/// 'completata', 'saltata' o null (da fare). Senza esito, una seduta con
/// qualcosa nel diario conta come completata (come nel backend).
String? esitoSeduta(Json seduta, int settimana) {
  for (final e in (seduta['esiti'] as List? ?? [])) {
    final stato = e['stato'];
    if (intero(e['settimana']) == settimana && (stato == 'completata' || stato == 'saltata')) return stato as String;
  }
  for (final ex in esercizi(seduta)) {
    final v = voceDiario(ex, settimana);
    if (v != null && serieVoce(v).isNotEmpty) return 'completata';
  }
  return null;
}

/// Imposta l'esito (null = torna "da fare").
void impostaEsito(Json seduta, int settimana, String? stato, {String? data}) {
  final esiti = [for (final e in (seduta['esiti'] as List? ?? [])) e as Json];
  esiti.removeWhere((e) => intero(e['settimana']) == settimana);
  if (stato != null) esiti.add({'settimana': settimana, 'stato': stato, if ((data ?? oggiIso()).isNotEmpty) 'data': data ?? oggiIso()});
  esiti.sort((a, b) => (intero(a['settimana']) ?? 0).compareTo(intero(b['settimana']) ?? 0));
  seduta['esiti'] = esiti;
}

/// Esito esplicito registrato (senza dedurlo dal diario).
String? esitoEsplicito(Json seduta, int settimana) {
  for (final e in (seduta['esiti'] as List? ?? [])) {
    if (intero(e['settimana']) == settimana) return e['stato']?.toString();
  }
  return null;
}

class StatoSedute {
  int pianificate = 0, completate = 0, saltate = 0, daFare = 0;
  bool get concluso => pianificate > 0 && daFare == 0;
}

StatoSedute statoSedute(Json piano) {
  final st = StatoSedute();
  for (final a in calendario(piano)) {
    st.pianificate++;
    switch (esitoSeduta(a.seduta, a.settimana)) {
      case 'completata':
        st.completate++;
      case 'saltata':
        st.saltate++;
      default:
        st.daFare++;
    }
  }
  return st;
}

/// Stato mostrato nell'app: l'esito esplicito, oppure 'in_corso' se c'è già
/// qualcosa nel diario ma la seduta non è stata chiusa.
String? statoInApp(Json seduta, int settimana) {
  final e = esitoEsplicito(seduta, settimana);
  if (e != null) return e;
  return esitoSeduta(seduta, settimana) == null ? null : 'in_corso';
}

/// La prossima seduta da fare: la prima non chiusa (né completata né saltata).
Allenamento? prossimoAllenamento(Json piano) {
  for (final a in calendario(piano)) {
    if (esitoEsplicito(a.seduta, a.settimana) == null) return a;
  }
  return null;
}

/// Piani scaricati dalla webapp prima degli esiti: le sedute con il diario
/// compilato diventano "completata" (stessa regola del backend), così nell'app
/// si riparte dalla prima seduta davvero da fare. Restituisce quante ne ha segnate.
int completaEsitiDaDiario(Json piano) {
  var n = 0;
  for (final a in calendario(piano)) {
    if (esitoEsplicito(a.seduta, a.settimana) != null || esitoSeduta(a.seduta, a.settimana) == null) continue;
    String? data;
    for (final ex in esercizi(a.seduta)) {
      data ??= voceDiario(ex, a.settimana)?['data']?.toString();
    }
    impostaEsito(a.seduta, a.settimana, 'completata', data: data ?? '');
    n++;
  }
  return n;
}

// ------------------------------------------------------------------ memoria
class Memoria {
  Memoria(this.ultimeSerie, this.e1rmKg, this.data);
  final List<Json> ultimeSerie;
  double? e1rmKg;
  String? data;
  Json toJson() => {'ultime_serie': ultimeSerie, 'e1rm_kg': e1rmKg, 'data': data};
}

class _Voce {
  _Voce(this.id, this.settimana, this.data, this.seduta, this.ordine, this.serie);
  final String id;
  final int settimana;
  final String data;
  final int seduta, ordine;
  final List<Json> serie;
}

int _confronta(_Voce a, _Voce b) {
  var c = a.settimana.compareTo(b.settimana);
  if (c != 0) return c;
  c = a.data.compareTo(b.data);
  if (c != 0) return c;
  c = a.seduta.compareTo(b.seduta);
  if (c != 0) return c;
  return a.ordine.compareTo(b.ordine);
}

List<_Voce> _cronologia(Json piano) {
  final voci = <_Voce>[];
  for (final b in blocchi(piano)) {
    for (final s in sedute(b)) {
      for (final ex in esercizi(s)) {
        for (final v in (ex['log'] as List? ?? [])) {
          final serie = serieVoce(v as Json);
          if (serie.isEmpty) continue;
          voci.add(_Voce((ex['esercizio'] as Map)['id'].toString(), intero(v['settimana']) ?? 0, v['data']?.toString() ?? '',
              intero(s['indice']) ?? 0, intero(ex['ordine']) ?? 0, serie));
        }
      }
    }
  }
  voci.sort(_confronta);
  return voci;
}

/// Per ogni esercizio: ultime 3 serie (storico dei cicli precedenti + diario di questo piano)
/// ed e1RM della sua ultima seduta registrata. Identica a memoria_esercizi nel backend.
///
/// Con [primaDi] (settimana, indice seduta) conta solo ciò che è stato fatto prima
/// di quella seduta: è quello che si mostra mentre la si registra.
Map<String, Memoria> memoriaEsercizi(Json piano, {int n = serieMemoria, (int, int)? primaDi}) {
  final out = <String, Memoria>{};
  final storico = ((piano['storico'] as Map?)?['esercizi'] as Map?) ?? {};
  for (final e in storico.entries) {
    final h = e.value as Map;
    final ultime = h['ultime_serie'];
    if (ultime is List && ultime.isNotEmpty) {
      final l = [for (final x in ultime) Map<String, dynamic>.from(x as Map)];
      out[e.key.toString()] = Memoria(l.sublist(l.length > n ? l.length - n : 0), numero(h['e1rm_kg']), h['data']?.toString());
    }
  }
  for (final v in _cronologia(piano)) {
    if (primaDi != null && (v.settimana > primaDi.$1 || (v.settimana == primaDi.$1 && v.seduta >= primaDi.$2))) continue;
    final m = out.putIfAbsent(v.id, () => Memoria([], null, null));
    for (final s in v.serie) {
      m.ultimeSerie.add({'kg': s['kg'], 'ripetizioni': s['ripetizioni'], 'settimana': v.settimana, if (v.data.isNotEmpty) 'data': v.data});
    }
    if (m.ultimeSerie.length > n) m.ultimeSerie.removeRange(0, m.ultimeSerie.length - n);
    final best = migliorE1rm(v.serie);
    if (best != null) m.e1rmKg = arrotonda1(best);
    if (v.data.isNotEmpty) m.data = v.data;
  }
  return out;
}

/// Import di un piano nuovo: gli esercizi che il piano non ricorda prendono la
/// memoria del piano precedente sul telefono (scritta nello storico, come fa la
/// continuazione nel backend). Restituisce quanti esercizi ha completato.
int ereditaMemoria(Json nuovo, Json? vecchio) {
  if (vecchio == null) return 0;
  final mem = memoriaEsercizi(vecchio);
  final storico = (nuovo['storico'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  final es = (storico['esercizi'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
  final ids = {for (final b in blocchi(nuovo)) for (final s in sedute(b)) for (final ex in esercizi(s)) (ex['esercizio'] as Map)['id'].toString()};
  var n = 0;
  for (final id in ids) {
    final h = (es[id] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final m = mem[id];
    if (m == null || (h['ultime_serie'] is List && (h['ultime_serie'] as List).isNotEmpty)) continue;
    es[id] = {...h, ...m.toJson()};
    n++;
  }
  storico['esercizi'] = es;
  nuovo['storico'] = storico;
  return n;
}

// ---------------------------------------------------------------- progressi
/// Miglior e1RM per settimana di un esercizio (solo dal diario).
Map<int, double> e1rmPerSettimana(Json piano, String id) {
  final out = <int, double>{};
  for (final v in _cronologia(piano)) {
    if (v.id != id) continue;
    final b = migliorE1rm(v.serie);
    if (b != null && b > (out[v.settimana] ?? 0)) out[v.settimana] = arrotonda1(b);
  }
  return out;
}

/// Kg massimo usato per settimana di un esercizio.
Map<int, double> kgPerSettimana(Json piano, String id) {
  final out = <int, double>{};
  for (final v in _cronologia(piano)) {
    if (v.id != id) continue;
    for (final s in v.serie) {
      final kg = numero(s['kg']) ?? 0;
      if (kg > (out[v.settimana] ?? 0)) out[v.settimana] = kg;
    }
  }
  return out;
}

/// Tonnellaggio registrato (kg × ripetizioni) per settimana.
Map<int, double> tonnellaggioPerSettimana(Json piano) {
  final out = <int, double>{};
  for (final v in _cronologia(piano)) {
    for (final s in v.serie) {
      final kg = numero(s['kg']) ?? 0, r = numero(s['ripetizioni']) ?? 0;
      if (kg > 0 && r > 0) out[v.settimana] = (out[v.settimana] ?? 0) + kg * r;
    }
  }
  return out;
}

/// Serie per gruppo muscolare in una settimana: pianificate e fatte
/// (1 serie su un muscolo primario = 1, secondario = 0,5; da esercizio.gruppi).
Map<String, ({double pianificate, double fatte})> seriePerGruppo(Json piano, int settimana) {
  final pian = <String, double>{}, fatte = <String, double>{};
  for (final b in blocchi(piano)) {
    for (final s in sedute(b)) {
      for (final ex in esercizi(s)) {
        final gruppi = ((ex['esercizio'] as Map)['gruppi'] as Map?) ?? {};
        final p = prescrizione(ex, settimana);
        final nPian = numero(p['serie']) ?? 0;
        final v = voceDiario(ex, settimana);
        final nFatte = v == null ? 0 : serieVoce(v).length;
        for (final g in gruppi.entries) {
          final c = numero(g.value) ?? 0;
          pian[g.key.toString()] = (pian[g.key.toString()] ?? 0) + nPian * c;
          fatte[g.key.toString()] = (fatte[g.key.toString()] ?? 0) + nFatte * c;
        }
      }
    }
  }
  return {for (final g in pian.keys) g: (pianificate: pian[g]!, fatte: fatte[g] ?? 0)};
}

/// Esercizi del piano (id -> nome), nell'ordine in cui compaiono.
Map<String, String> eserciziDelPiano(Json piano) {
  final out = <String, String>{};
  for (final b in blocchi(piano)) {
    for (final s in sedute(b)) {
      for (final ex in esercizi(s)) {
        final e = ex['esercizio'] as Map;
        out.putIfAbsent(e['id'].toString(), () => e['nome'].toString());
      }
    }
  }
  return out;
}

const etichetteGruppi = {
  'pettorali': 'Pettorali',
  'dorsali': 'Dorsali',
  'deltoidi_anteriori': 'Delt. anteriori',
  'deltoidi_laterali': 'Delt. laterali',
  'deltoidi_posteriori': 'Delt. posteriori',
  'bicipiti': 'Bicipiti',
  'tricipiti': 'Tricipiti',
  'quadricipiti': 'Quadricipiti',
  'glutei': 'Glutei',
  'femorali': 'Femorali',
  'polpacci': 'Polpacci',
  'addome': 'Addome',
  'trapezio': 'Trapezio',
  'erettori': 'Erettori',
  'adduttori': 'Adduttori',
  'avambracci': 'Avambracci',
};

/// Controllo minimo che il file sia un piano di AppPale.
bool sembraUnPiano(dynamic d) => d is Map && d['blocchi'] is List && d['profilo'] is Map;
