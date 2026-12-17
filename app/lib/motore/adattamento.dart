// Adattamento del piano settimana per settimana, tutto sul telefono.
//
// Diverso dal ciclo successivo: resta lo stesso piano (stesso id, stessa
// durata, niente promozione di livello). Le settimane già fatte restano come
// sono; dalla settimana [dalla] in poi il motore rigenera le sedute con:
//   - i carichi presi dal diario (e1RM), gli altri dal piano fin qui;
//   - gli stessi esercizi dove lo slot c'è ancora, e gli esercizi principali
//     spostati nel giorno con lo stesso schema di movimento se cambia lo split;
//   - la stessa posizione nella rampa di volume (blocco e settimana);
//   - lo scarico dove lo chiede il contatore di fatica, non a data fissa.
//
// Settimana ponte ("solo la prossima settimana"): una settimana con meno
// sedute full body a volume di mantenimento (circa un terzo), poi il piano
// riprende dov'era. Il piano si allunga di una settimana.
//
// Scarico dinamico: ogni settimana fatta sopra l'85% del volume previsto vale
// 1, tra 60 e 85% vale 0,5, al 60% o meno vale come scarico e azzera il
// contatore. Lo scarico arriva quando il contatore tocca la soglia del livello
// (3 settimane piene da intermedio in su, 7 novizio, 11 principiante: lo
// stesso calendario di prima se si fa tutto). "Stanco" nel recap con un
// esercizio principale in stallo o regressione anticipa lo scarico.
//
// Campi nuovi nel JSON (facoltativi, la webapp li ignora):
//   blocco.rampa, blocco.k_inizio, blocco.pos_inizio, blocco.ponte, settimana.ponte
//   piano.adattamenti: [{settimana, data, tipo, modifiche, split, scarico_settimana, note}]

import 'dart:convert';
import 'dart:math' as math;

import 'analisi.dart' as analisi;
import 'continuazione.dart';
import 'dati.dart';
import 'planner.dart';
import 'py.dart';

double sogliaScarico(int livello) => livello >= 3 ? 3 : (livello == 2 ? 7 : 11);

/// Dove si trova il piano all'inizio di una settimana.
class Posizione {
  Posizione({required this.rampa, required this.k, required this.pos, required this.contatore, required this.caricoPrima, this.vuote = 0});

  /// Settimane di fila senza allenamento subito prima (2 o più: rientro).
  final int vuote;
  bool get rientro => vuote >= 2;

  /// Indice del blocco nella rampa di volume (0 = primo blocco).
  final int rampa;

  /// Settimane di carico già fatte nel blocco (posizione nella rampa).
  final int k;

  /// Settimane già passate nel blocco (un blocco dura 4 settimane).
  final int pos;

  /// Contatore di fatica accumulato dall'ultimo scarico.
  final double contatore;

  /// Settimane di carico del piano prima di questa (crescita dei carichi).
  final int caricoPrima;
}

List<Map> _blocchi(Map piano) => [for (final b in (piano['blocchi'] as List?) ?? const []) b as Map];
List<Map> _settimane(Map b) => [for (final w in (b['settimane'] as List?) ?? const []) w as Map];

/// Settimane del piano in ordine: (numero, tipo, ponte).
List<(int, String, bool)> settimaneDelPiano(Map piano) => [
      for (final b in _blocchi(piano))
        for (final w in _settimane(b)) (w['settimana'] as int, (w['tipo'] ?? 'carico') as String, vero(w['ponte']))
    ];

int ultimaSettimana(Map piano) {
  final s = settimaneDelPiano(piano);
  return s.isEmpty ? 0 : s.map((w) => w.$1).reduce(math.max);
}

/// Posizione all'inizio della settimana [dalla], dai blocchi del piano e dal
/// volume fatto nelle settimane prima ([volumePct]: settimana -> % del previsto).
Posizione posizione(Map piano, int dalla, Map<int, int> volumePct) {
  var rampa = -1, k = 0, pos = 0, caricoPrima = 0, vuote = 0;
  var c = 0.0;
  var nuovo = true;
  for (final b in _blocchi(piano)) {
    final ws = [for (final w in _settimane(b)) if ((w['settimana'] as int) < dalla) w];
    if (ws.isEmpty) continue;
    rampa = (b['rampa'] as int?) ?? (((b['indice'] as int?) ?? 1) - 1);
    k = (b['k_inizio'] as int?) ?? 0;
    pos = (b['pos_inizio'] as int?) ?? 0;
    for (final w in ws) {
      final ponte = vero(w['ponte']);
      final scarico = w['tipo'] == 'scarico';
      final pct = volumePct[w['settimana']];
      if (pct == 0) {
        // settimana senza allenamento: vale come scarico ma la rampa non avanza
        vuote++;
        c = 0;
        nuovo = true;
        continue;
      }
      vuote = 0;
      var azzera = false;
      if (scarico) {
        azzera = true;
      } else if (ponte) {
        c = c / 2;
      } else if (pct == null || pct > 85) {
        c += 1;
      } else if (pct > 60) {
        c += 0.5;
      } else {
        azzera = true;
      }
      if (azzera) c = 0;
      if (!scarico && !ponte) {
        k++;
        caricoPrima++;
      }
      if (!ponte) pos++;
      nuovo = azzera;
    }
  }
  if (rampa < 0) return Posizione(rampa: 0, k: 0, pos: 0, contatore: 0, caricoPrima: 0);
  // rientro dopo due o più settimane ferme: stesso blocco, rampa dall'inizio
  if (vuote >= 2) return Posizione(rampa: rampa, k: 0, pos: 0, contatore: 0, caricoPrima: caricoPrima, vuote: vuote);
  if (nuovo || pos >= 4) return Posizione(rampa: rampa + 1, k: 0, pos: 0, contatore: c, caricoPrima: caricoPrima);
  return Posizione(rampa: rampa, k: k, pos: pos, contatore: c, caricoPrima: caricoPrima);
}

String _fase(String obiettivo, int rampa) =>
    (obiettivo == 'ibrido' || obiettivo == 'forza') && rampa % 2 == 1 ? 'intensificazione' : 'accumulo';

/// Blocchi dalla settimana [dalla] alla [fine]: carico finché il contatore non
/// tocca la soglia, poi scarico; un blocco dura 4 settimane o finisce con lo scarico.
List<Json> strutturaFutura({
  required int dalla,
  required int fine,
  required int livello,
  required String obiettivo,
  required Posizione da,
  bool scaricoSubito = false,
}) {
  final soglia = sogliaScarico(livello);
  var c = da.contatore;
  final blocchi = <Json>[];
  Json nuovoBlocco(int rampa, int k, int pos) =>
      {'rampa': rampa, 'k_inizio': k, 'pos_inizio': pos, 'fase': _fase(obiettivo, rampa), 'settimane': <Json>[]};
  var blocco = nuovoBlocco(da.rampa, da.k, da.pos);
  var pos = da.pos;
  for (var w = dalla; w <= fine; w++) {
    final scarico = (scaricoSubito && w == dalla) || c >= soglia;
    (blocco['settimane'] as List).add(<String, dynamic>{'settimana': w, 'tipo': scarico ? 'scarico' : 'carico'});
    c = scarico ? 0 : c + 1;
    pos++;
    // il blocco si chiude con lo scarico o dopo 4 settimane (se lo scarico
    // tocca proprio la settimana dopo, entra in questo blocco)
    final chiudi = scarico || (pos >= 4 && c < soglia);
    if (chiudi && w < fine) {
      blocchi.add(blocco);
      blocco = nuovoBlocco((blocco['rampa'] as int) + 1, 0, 0);
      pos = 0;
    }
  }
  if ((blocco['settimane'] as List).isNotEmpty) blocchi.add(blocco);
  for (var i = 0; i < blocchi.length; i++) {
    blocchi[i] = {'indice': i + 1, ...blocchi[i]};
  }
  return blocchi;
}

/// Il blocco che contiene la settimana [n] (null se nessuno).
Map? bloccoDellaSettimana(Map piano, int n) {
  for (final b in _blocchi(piano)) {
    if (_settimane(b).any((w) => w['settimana'] == n)) return b;
  }
  return null;
}

bool _principaleInStallo(DatiMotore db, Json piano, int finoA) {
  final es = analizzaLog(db, piano, finoA)['esercizi'] as Map;
  return es.values.any((v) => (v as Map)['ruolo'] == 'principale' && (v['stato'] == 'stallo' || v['stato'] == 'regressione'));
}

/// Settimane in cui il piano adattato andrebbe in scarico, da [dalla] in poi.
List<int> scarichiPrevisti(Map piano, int dalla) => [
      for (final w in settimaneDelPiano(piano))
        if (w.$1 >= dalla && w.$2 == 'scarico') w.$1
    ];

/// Rinomina gli id del blocco (b3-s1, b3-s1-e2...) per l'indice nuovo.
void _rinumera(Json blocco, int indice) {
  blocco['indice'] = indice;
  final re = RegExp(r'^b\d+-');
  for (final s in (blocco['sedute'] as List)) {
    final sm = s as Map;
    sm['seduta_id'] = (sm['seduta_id'] as String).replaceFirst(re, 'b$indice-');
    for (final ex in sm['esercizi'] as List) {
      final em = ex as Map;
      em['slot_id'] = (em['slot_id'] as String).replaceFirst(re, 'b$indice-');
    }
  }
}

/// Le settimane prima di [dalla]: blocchi interi o tagliati.
List<Json> _blocchiPrima(Json piano, int dalla) {
  final out = <Json>[];
  for (final b in _blocchi(piano)) {
    final tenute = [for (final w in _settimane(b)) if ((w['settimana'] as int) < dalla) w];
    if (tenute.isEmpty) continue;
    final copia = copiaProfonda(b) as Json;
    if (tenute.length < _settimane(b).length) {
      copia['settimane'] = [for (final w in tenute) copiaProfonda(w)];
      for (final s in copia['sedute'] as List) {
        for (final ex in (s as Map)['esercizi'] as List) {
          final em = ex as Map;
          em['settimane'] = [
            for (final w in (em['settimane'] as List? ?? const []))
              if (((w as Map)['settimana'] as int) < dalla) w
          ];
        }
      }
    }
    out.add(copia);
  }
  return out;
}

int _seriePreviste(Map piano, int settimana) {
  var tot = 0;
  for (final b in _blocchi(piano)) {
    for (final s in (b['sedute'] as List)) {
      for (final ex in (s as Map)['esercizi'] as List) {
        for (final w in ((ex as Map)['settimane'] as List? ?? const [])) {
          if ((w as Map)['settimana'] == settimana) tot += ((w['serie'] as num?) ?? 0).toInt();
        }
      }
    }
  }
  return tot;
}

// Al generatore si passa sempre settimane: 4 (valore valido): la durata vera
// la decidono i blocchi della struttura, e parametri.settimane si corregge dopo.

/// Contesto per il generatore: esercizi da tenere, carichi dal diario, rampa.
Json _contesto(DatiMotore db, Json piano, int dalla, Posizione pos, List<Json> struttura, {bool stesseSedute = false}) {
  // al rientro dopo settimane ferme i carichi ripartono più bassi
  final rientro = pos.rientro ? fattoreRientro : 1.0;
  final es = dalla > 1 ? analizzaLog(db, piano, dalla - 1)['esercizi'] as Map : const {};
  final g = ((piano['parametri'] as Map)['crescita_e1rm_settimanale'] as num?)?.toDouble() ?? crescitaSettimanaleDefault;
  final e1rmMap = <String, dynamic>{};
  final nonGraditi = <String>{};
  for (final v in es.values) {
    final vm = v as Map;
    if (vm['gradimento'] == 'non_mi_piace') nonGraditi.add(vm['id'] as String);
    final e = vero(vm['e1rm_finale']) ? vm['e1rm_finale'] : (vero(vm['e1rm_alte_rip']) ? vm['e1rm_alte_rip'] : null);
    // misura dell'ultima settimana fatta: la settimana [dalla] è una settimana di carico dopo
    if (e != null) e1rmMap[vm['id'] as String] = pyRound((e as num) * (1 + g) * rientro, 1);
  }
  // esercizi del piano senza misure: il carico di partenza del piano, cresciuto fin qui
  for (final b in _blocchi(piano)) {
    for (final s in (b['sedute'] as List)) {
      for (final ex in (s as Map)['esercizi'] as List) {
        final em = ex as Map;
        final eid = (em['esercizio'] as Map)['id'] as String;
        if (vero(em['gradimento']) && em['gradimento'] == 'non_mi_piace') nonGraditi.add(eid);
        final base = em['e1rm_kg'] as num?;
        if (!e1rmMap.containsKey(eid) && base != null && base > 0) {
          e1rmMap[eid] = pyRound(base * math.pow(1 + g, pos.caricoPrima) * rientro, 1);
        }
      }
    }
  }
  // gli esercizi da tenere sono quelli che la settimana [dalla] aveva in programma
  final corrente = bloccoDellaSettimana(piano, dalla) ?? bloccoDellaSettimana(piano, dalla - 1) ?? _blocchi(piano).first;
  final preferiti = <String>{
    for (final s in (corrente['sedute'] as List))
      for (final ex in (s as Map)['esercizi'] as List) ((ex as Map)['esercizio'] as Map)['id'] as String
  }..removeAll(nonGraditi);
  final mantieni = <String, String>{};
  final principali = <String, List<String>>{};
  for (final s in (corrente['sedute'] as List)) {
    for (final ex in (s as Map)['esercizi'] as List) {
      final em = ex as Map;
      final eid = (em['esercizio'] as Map)['id'] as String;
      if (nonGraditi.contains(eid)) continue;
      if (vero(em['chiave_slot'])) mantieni[em['chiave_slot'] as String] = eid;
      if (em['ruolo'] == 'principale' && vero(em['schema'])) {
        final l = principali.putIfAbsent(em['schema'] as String, () => []);
        if (!l.contains(eid)) l.add(eid);
      }
    }
  }
  final storico = (piano['storico'] as Map?) ?? const {};
  return {
    'modalita': 'adattamento',
    'piano_precedente_id': piano['id'],
    'mantieni': mantieni,
    'principali_schema': principali,
    'preferiti': preferiti.toList()..sort(),
    'e1rm': e1rmMap,
    'delta_volume': storico['delta_volume'] ?? <String, dynamic>{},
    'storico': copiaProfonda(storico),
    'avvisi': <String>[],
    'struttura': struttura,
    'dalla': dalla,
    // stesso profilo: le sedute restano quelle che la settimana aveva in programma
    if (stesseSedute && !vero(corrente['ponte']) && nonGraditi.isEmpty) 'sedute_fisse': copiaProfonda(corrente['sedute']),
    '_non_graditi': nonGraditi.toList()..sort(),
  };
}

const crescitaSettimanaleDefault = 0.0;

/// Carichi al rientro dopo 2 o più settimane senza allenamento (-7%).
const fattoreRientro = 0.93;

Json _profilo(Json piano, Map? modifiche, List<String> nonGraditi) {
  final profilo = <String, dynamic>{
    for (final e in (copiaProfonda(piano['profilo']) as Json).entries)
      if (e.key != 'derivati') e.key: e.value
  };
  (modifiche ?? const {}).forEach((k, v) {
    if (v != null) profilo[k as String] = v;
  });
  final esclusi = <String>{...((profilo['esercizi_esclusi'] as List?) ?? const []).cast<String>(), ...nonGraditi};
  profilo['esercizi_esclusi'] = esclusi.toList()..sort();
  return profilo;
}

/// Le modifiche non cambiano niente del profilo (es. solo lo scarico si sposta).
bool _stessoProfilo(Json piano, Map? modifiche) {
  final prima = (piano['profilo'] as Map?) ?? const {};
  for (final e in (modifiche ?? const {}).entries) {
    if (e.value == null) continue;
    if (jsonEncode(e.value) != jsonEncode(prima[e.key])) return false;
  }
  return true;
}

/// Adatta il piano dalla settimana [dalla] (1 = tutto il piano).
///
/// [modifiche]: campi del profilo che cambiano (giorni, durata_seduta_min,
/// metodologia, infortuni, esercizi_esclusi...). Con [soloProssima] la
/// settimana [dalla] diventa una settimana ponte con [modifiche] (giorni e
/// durata) e poi il piano riprende con il profilo di prima.
/// [volumePct]: % del volume previsto fatta nelle settimane prima (diario).
/// [fatica]: fresco | normale | stanco, dal recap della settimana prima.
Json adattaPiano(
  DatiMotore db,
  Json piano, {
  required int dalla,
  Map? modifiche,
  bool soloProssima = false,
  Map<int, int> volumePct = const {},
  String? fatica,
  int? seed,
  String tipo = 'adatta',
  String? data,
}) {
  final fine = ultimaSettimana(piano);
  if (dalla < 1 || dalla > fine) throw ErrorePiano('adatta: usa una settimana tra 1 e $fine');
  seed ??= ((((piano['generazione'] as Map?)?['seed'] as num?)?.toInt() ?? 1) * 31 + dalla * 7919) % 1000000000 + 1;
  final parametri = piano['parametri'] as Map;
  final livello = parametri['livello'] as int;
  final pos = posizione(piano, dalla, volumePct);
  final stanco = fatica == 'stanco' && pos.contatore > 0 && dalla > 1 && _principaleInStallo(db, piano, dalla - 1);
  final note = <String>[];
  if (stanco) note.add('Sei stanco e un esercizio principale è fermo: anticipo lo scarico alla settimana $dalla.');
  if (pos.rientro) {
    note.add('Rientro dopo ${pos.vuote} settimane senza allenamento: carichi un po\' più bassi (-7%) e rampa dall\'inizio del blocco.');
  }

  final nuoviBlocchi = <Json>[];
  Json? generato;
  Json profilo;
  var totale = fine;

  if (soloProssima) {
    // settimana ponte con meno sedute, poi il piano di prima, spostato di una settimana
    totale = fine + 1;
    final mod = <String, dynamic>{
      'giorni': ((modifiche ?? const {})['giorni'] as int?) ?? 2,
      if ((modifiche ?? const {})['durata_seduta_min'] != null) 'durata_seduta_min': modifiche!['durata_seduta_min'],
      'metodologia': 'auto',
    };
    final strPonte = [
      {
        'indice': 1,
        'rampa': pos.rampa,
        'k_inizio': pos.k,
        'pos_inizio': pos.pos,
        'ponte': true,
        'fase': _fase(parametri['obiettivo'] as String, pos.rampa),
        'settimane': [
          {'settimana': dalla, 'tipo': 'carico', 'ponte': true}
        ],
      }
    ];
    final ctx = _contesto(db, piano, dalla, pos, strPonte);
    final ponte = generaPiano(db, _profilo(piano, mod, (ctx['_non_graditi'] as List).cast<String>()),
        settimane: 4, seed: seed, contesto: ctx, id: piano['id'] as String?, creatoIl: piano['creato_il'] as String?);
    final bloccoPonte = (ponte['blocchi'] as List).first as Json;
    // volume di mantenimento: circa un terzo della settimana prevista
    final previste = _seriePreviste(piano, dalla);
    final ponteSerie = _seriePreviste(ponte, dalla);
    final f = ponteSerie > 0 ? math.min(1.0, previste / 3 / ponteSerie) : 1.0;
    for (final s in bloccoPonte['sedute'] as List) {
      var prima = 0, dopo = 0;
      for (final ex in (s as Map)['esercizi'] as List) {
        for (final w in ((ex as Map)['settimane'] as List)) {
          final wm = w as Map;
          prima += wm['serie'] as int;
          wm['serie'] = math.max(1, ((wm['serie'] as int) * f).round());
          dopo += wm['serie'] as int;
          wm['rir'] = math.max((wm['rir'] as num?)?.toInt() ?? 2, 2);
        }
      }
      final d = s['durata_stimata_min'] as num?;
      if (d != null && prima > 0) s['durata_stimata_min'] = math.max(20, (d * dopo / prima).round());
    }
    nuoviBlocchi.add(bloccoPonte);
    note.add('Settimana $dalla ponte: ${(bloccoPonte['sedute'] as List).length} sedute full body a volume di mantenimento, '
        'poi il piano riprende dalla settimana ${dalla + 1}.');
    // il resto: stesso profilo e stessa rampa, il contatore conta il ponte come mezzo scarico
    if (dalla < totale) {
      final dopo = Posizione(rampa: pos.rampa, k: pos.k, pos: pos.pos, contatore: pos.contatore / 2, caricoPrima: pos.caricoPrima);
      final str = strutturaFutura(
          dalla: dalla + 1, fine: totale, livello: livello, obiettivo: parametri['obiettivo'] as String, da: dopo);
      final ctx2 = _contesto(db, piano, dalla, pos, str, stesseSedute: true);
      profilo = _profilo(piano, null, (ctx2['_non_graditi'] as List).cast<String>());
      generato = generaPiano(db, profilo,
          settimane: 4, seed: seed + 1, contesto: ctx2, id: piano['id'] as String?, creatoIl: piano['creato_il'] as String?);
      nuoviBlocchi.addAll((generato['blocchi'] as List).cast<Json>());
    } else {
      profilo = copiaProfonda(piano['profilo']) as Json;
    }
  } else {
    final str = strutturaFutura(
        dalla: dalla, fine: fine, livello: livello, obiettivo: parametri['obiettivo'] as String, da: pos, scaricoSubito: stanco);
    final invariato = _stessoProfilo(piano, modifiche);
    final ctx = _contesto(db, piano, dalla, pos, str, stesseSedute: invariato);
    profilo = _profilo(piano, modifiche, (ctx['_non_graditi'] as List).cast<String>());
    generato = generaPiano(db, profilo,
        settimane: 4, seed: seed, contesto: ctx, id: piano['id'] as String?, creatoIl: piano['creato_il'] as String?);
    nuoviBlocchi.addAll((generato['blocchi'] as List).cast<Json>());
  }

  final blocchi = _blocchiPrima(piano, dalla);
  for (final b in nuoviBlocchi) {
    _rinumera(b, blocchi.length + 1);
    blocchi.add(b);
  }

  final nuovo = copiaProfonda(piano) as Json;
  nuovo['blocchi'] = blocchi;
  if (generato != null) {
    nuovo['profilo'] = generato['profilo'];
    nuovo['parametri'] = {...(generato['parametri'] as Map).cast<String, dynamic>(), 'settimane': totale};
  } else {
    nuovo['parametri'] = {...parametri.cast<String, dynamic>(), 'settimane': totale};
  }
  final scarichi = scarichiPrevisti(nuovo, dalla);
  final splitPrima = parametri['split'];
  final splitDopo = (nuovo['parametri'] as Map)['split'];
  if (!soloProssima && splitDopo != splitPrima) {
    note.add('Da qui ${(nuovo['parametri'] as Map)['split_nome']}: stessi esercizi principali dove il giorno li prevede, '
        'carichi dal diario, stessa posizione nella rampa.');
  }
  note.add(scarichi.isEmpty ? 'Nessuno scarico prima della fine del piano.' : 'Prossimo scarico: settimana ${scarichi.first}.');
  final adattamenti = [for (final a in (piano['adattamenti'] as List?) ?? const []) a];
  adattamenti.add({
    'settimana': dalla,
    'data': data ?? adessoIso().substring(0, 10),
    'tipo': soloProssima ? 'ponte' : tipo,
    'modifiche': {for (final e in (modifiche ?? const {}).entries) if (e.value != null) e.key: e.value},
    'split': splitDopo,
    'scarico_settimana': scarichi.firstOrNull,
    'note': note,
  });
  nuovo['adattamenti'] = adattamenti;
  nuovo['avvisi'] = [
    'Adattato dalla settimana $dalla: ${note.join(' ')}',
    for (final a in (piano['avvisi'] as List?) ?? const [])
      if (!(a as String).startsWith('Adattato dalla settimana')) a,
  ];
  nuovo['analisi'] = analisi.analizza(db, nuovo);
  return nuovo;
}

/// Dopo il recap della settimana [dalla]-1 con "mantieni": se il contatore
/// di fatica sposta lo scarico, ripianifica da [dalla] con lo stesso profilo.
/// Null se lo scarico resta dov'era (niente da cambiare).
Json? riprogrammaScarico(DatiMotore db, Json piano, {required int dalla, Map<int, int> volumePct = const {}, String? fatica, String? data}) {
  final fine = ultimaSettimana(piano);
  if (dalla < 2 || dalla > fine) return null;
  final parametri = piano['parametri'] as Map;
  final pos = posizione(piano, dalla, volumePct);
  final stanco = fatica == 'stanco' && pos.contatore > 0 && _principaleInStallo(db, piano, dalla - 1);
  final str = strutturaFutura(
      dalla: dalla, fine: fine, livello: parametri['livello'] as int, obiettivo: parametri['obiettivo'] as String, da: pos, scaricoSubito: stanco);
  final voluti = {for (final b in str) for (final w in b['settimane'] as List) (w as Map)['settimana']: w['tipo']};
  final attuali = {for (final w in settimaneDelPiano(piano)) if (w.$1 >= dalla) w.$1: w.$2};
  final uguali = voluti.length == attuali.length && voluti.entries.every((e) => attuali[e.key] == e.value);
  final rientroFatto = ((piano['adattamenti'] as List?) ?? const []).any((a) => (a as Map)['settimana'] == dalla);
  if (pos.rientro && !rientroFatto) {
    return adattaPiano(db, piano, dalla: dalla, volumePct: volumePct, fatica: fatica, tipo: 'rientro', data: data);
  }
  if (uguali) return null;
  return adattaPiano(db, piano, dalla: dalla, volumePct: volumePct, fatica: fatica, tipo: 'scarico', data: data);
}
