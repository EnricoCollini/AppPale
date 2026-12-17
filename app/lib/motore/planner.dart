// Generazione del piano: split, slot, volume, scelta esercizi, progressione.
// Porting fedele di planner.py e templates.py: stesso profilo e stesso seed
// danno lo stesso piano della webapp.

import 'dart:math' as math;

import 'analisi.dart' as analisi;
import 'carichi.dart';
import 'dati.dart';
import 'preparazione.dart' as preparazione;
import 'profilo.dart';
import 'py.dart';
import 'selezione.dart';

const versioneSchema = '1.3';
const rangoRuolo = {'principale': 0, 'prioritario': 1, 'secondario': 2, 'accessorio': 3, 'isolamento': 4, 'core': 5};
const tipiCore = ['anti_extension', 'anti_rotation', 'anti_lateral_flexion'];

// ------------------------------------------------------------ templates.py
String defaultSplit(int giorni, int livello, String obiettivo, int durata) {
  if (giorni == 2) {
    if (livello >= 4 && obiettivo == 'ipertrofia' && durata >= 75) return 'upper_lower';
    return 'full_body';
  }
  if (giorni == 3) return 'full_body';
  if (giorni == 4) {
    if (livello >= 3 && (obiettivo == 'ibrido' || obiettivo == 'forza')) return 'phul';
    return 'upper_lower';
  }
  if (giorni == 5) return 'ulppl';
  return 'push_pull_legs';
}

(String, List<String>, List<String>) scegliSplit(DatiMotore db, Json profilo) {
  final d = profilo['derivati'] as Map;
  final giorni = d['giorni_pesi'] as int;
  final livello = d['livello'] as int;
  final avvisi = <String>[];
  final pref = profilo['metodologia'] as String;
  final split = db.m('SPLIT');
  String? scelto;
  if (pref != 'auto') {
    final ammessi = [for (final g in (split[pref] as Map)['giorni'] as List) g as int];
    if (ammessi.contains(giorni)) {
      scelto = pref;
      if (pref == 'bro_split') {
        avvisi.add('Bro split: frequenza 1 volta a settimana per muscolo, meno efficiente di 2 [MET 2.8]. '
            'Lo usiamo perché richiesto, con massimo 10 serie per muscolo per seduta.');
      }
      if (pref == 'push_pull_legs' && giorni == 3) {
        avvisi.add('PPL su 3 giorni allena ogni muscolo 1 volta a settimana: va bene, ma 2 volte rende di più [MET 2.5].');
      }
    } else {
      final ok = ammessi.join(', ');
      avvisi.add('${(split[pref] as Map)['nome']} richiede $ok giorni: con $giorni giorni uso lo split consigliato.');
    }
  }
  scelto ??= defaultSplit(giorni, livello, profilo['obiettivo'] as String, profilo['durata_seduta_min'] as int);
  return (scelto, [for (final t in db.sequenze['$scelto|$giorni'] as List) t as String], avvisi);
}

/// Split ammessi per un numero di giorni (per l'onboarding).
List<String> splitPerGiorni(DatiMotore db, int giorni) => [
      for (final e in db.m('SPLIT').entries)
        if (((e.value as Map)['giorni'] as List).contains(giorni)) e.key
    ];

// ------------------------------------------------------------ target
Json calcolaTarget(DatiMotore db, Json profilo, [Map? deltaVolume]) {
  final d = profilo['derivati'] as Map;
  final L = d['livello'] as int;
  final V = db.m('VOLUME')['$L'] as Map;
  final zone = List<String>.from(d['zone_attive'] as List);
  final nZone = zone.length;
  final intensita = d['intensita_enfasi'] as String;
  final volPrio = db.m('VOLUME_PRIORITARIO')['$L'] as Map;

  final prio = <String, int>{};
  for (final z in zone) {
    (db.zone[z] as Map).forEach((g, delta) {
      final t = (volPrio[intensita] as int) + (delta as int) - 2 * (nZone - 1);
      prio[g as String] = math.max(prio[g] ?? 0, t);
    });
  }

  var boost = <String, int>{};
  for (final s in profilo['sport'] as List) {
    ((db.profiloSport(s as String, (profilo['focus_sport'] ?? 'bilanciato') as String))['boost'] as Map).forEach((g, b) {
      boost[g as String] = (boost[g] ?? 0) + (b as int);
    });
  }
  final bmax = db.c('SPORT_BOOST_MAX') as int;
  boost = {for (final e in boost.entries) e.key: math.max(-bmax, math.min(bmax, e.value))};

  final areePrio = {for (final g in prio.keys) if (g != 'addome') (db.gruppiSuperiori.contains(g) ? 'upper' : 'lower')};
  final target = <String, dynamic>{};
  final mevRidotto = db.insieme('GRUPPI_MEV_RIDOTTO');
  for (final g in db.gruppiPrincipali) {
    int base, tetto, mrv;
    if (g == 'addome') {
      base = db.perLivello('VOLUME_ADDOME', L);
      tetto = base + 4;
      mrv = base + 6;
    } else {
      base = (V['mev'] as int) - (mevRidotto.contains(g) ? 2 : 0);
      if (g == 'polpacci') base = math.max(4, base - 2);
      tetto = (V['mav'] as List)[1] as int;
      mrv = V['mrv'] as int;
    }
    if (profilo['stile_vita'] == 'sedentario') base -= 1;
    if (profilo['obiettivo'] == 'salute') {
      base -= 2;
      tetto -= 2;
    }
    base = base + (boost[g] ?? 0) + (((deltaVolume ?? const {})[g] as num?)?.toInt() ?? 0);
    var tier = (boost[g] ?? 0) > 0 ? 'sport' : 'standard';
    var inc = V['inc'] as int;
    if (prio.containsKey(g)) {
      tier = 'prioritario';
      final t = math.min(math.min(prio[g]!, volPrio['tetto'] as int), mrv);
      base = math.max(base, t - 2);
      tetto = t;
      inc = 1;
    } else if (prio.isNotEmpty && g != 'addome') {
      final area = db.gruppiSuperiori.contains(g) ? 'upper' : 'lower';
      if (areePrio.contains(area)) {
        final pavimento = math.max((base / 3).ceil(), math.min(base, 4));
        base = math.max(pavimento, base - 2);
        tier = 'ridotto';
      }
    }
    base = math.max(2, math.min(base, mrv - 2));
    tetto = math.max(base, math.min(tetto, mrv));
    target[g] = <String, dynamic>{'tier': tier, 'inizio': base, 'tetto': tetto, 'mrv': mrv, 'inc': inc, 'sport': boost[g] ?? 0};
  }
  return target;
}

Map<String, int> targetSettimana(Json target, int bloccoIdx, int k) {
  final out = <String, int>{};
  target.forEach((g, t0) {
    final t = t0 as Map;
    final start = math.min((t['inizio'] as int) + (t['inc'] as int) * bloccoIdx, t['tetto'] as int);
    out[g] = math.min(start + (t['inc'] as int) * k, t['tetto'] as int);
  });
  return out;
}

// ------------------------------------------------------------ blocchi
List<Json> strutturaBlocchi(int settimane, int livello, String obiettivo) {
  final n = settimane ~/ 4;
  final blocchi = <Json>[];
  for (var b = 0; b < n; b++) {
    final ultima = (b + 1) * 4;
    bool scarico;
    if (livello >= 3) {
      scarico = true;
    } else if (livello == 2) {
      scarico = ultima == 8;
    } else {
      scarico = ultima == 12;
    }
    var fase = 'accumulo';
    if ((obiettivo == 'ibrido' || obiettivo == 'forza') && b % 2 == 1) fase = 'intensificazione';
    final tipi = List.filled(4, 'carico');
    if (scarico) tipi[3] = 'scarico';
    blocchi.add({
      'indice': b + 1,
      'fase': fase,
      'settimane': [for (var i = 0; i < 4; i++) <String, dynamic>{'settimana': b * 4 + i + 1, 'tipo': tipi[i]}],
    });
  }
  return blocchi;
}

int rirSettimana(DatiMotore db, int k, int nCarico, int livello, Map slot, Map profilo) {
  int rir;
  if (livello == 1) {
    rir = (db.c('RIR_PRINCIPIANTE') as List)[math.min(k, 3)] as int;
  } else {
    // blocchi irregolari (piano adattato): tabella da 4 e ultima voce oltre la fine
    final tab = (db.m('RIR_SETTIMANE')['$nCarico'] ?? db.m('RIR_SETTIMANE')['4']) as List;
    rir = tab[math.min(k, tab.length - 1)] as int;
    if ((slot['ruolo'] == 'isolamento' || slot['ruolo'] == 'core') && k >= 2 && livello >= 3) rir = math.max(0, rir - 1);
  }
  final e = slot['esercizio'] as Map;
  final attr = DatiMotore.attrezzoPrincipale(e);
  if (e['tipo'] == 'multiarticolare' && (attr == 'bilanciere' || attr == 'trap_bar')) rir = math.max(1, rir);
  if ((profilo['eta'] as int) >= 60) rir = math.max(2, rir);
  if (profilo['stile_vita'] == 'sedentario' && k == 0) rir = math.min(4, rir + 1);
  return rir;
}

Json rangeRipetizioni(DatiMotore db, Map slot, Map profilo, String? focus, String fase) {
  final e = slot['esercizio'] as Map;
  final rr = (e['range_ripetizioni_consigliato'] as Map?) ?? const {'min': 8, 'max': 12, 'unita': 'ripetizioni'};
  if (rr['unita'] != 'ripetizioni' || slot['ruolo'] == 'core') {
    return {'min': rr['min'], 'max': rr['max'], 'unita': rr['unita']};
  }
  final ruolo = slot['ruolo'] as String;
  final r = ((db.m('RANGE_RIP')[profilo['obiettivo']] as Map)[ruolo] as List);
  var lo = r[0] as int, hi = r[1] as int;
  if (db.insieme('DISTRETTI_RIP_ALTE').contains(e['distretto'])) {
    final a = db.c('RANGE_RIP_ALTE') as List;
    lo = a[0] as int;
    hi = a[1] as int;
  }
  final ps = ruolo == 'principale' || ruolo == 'secondario';
  if (focus == 'forza' && ps) {
    (lo, hi) = ruolo == 'principale' ? (3, 5) : (6, 10);
  } else if (focus == 'ipertrofia' && ps) {
    (lo, hi) = (8, 12);
  }
  if (fase == 'intensificazione' && ps) {
    (lo, hi) = (math.max(3, lo - 2), math.max(5, hi - 2));
  }
  if (((profilo['derivati'] as Map)['livello'] as int) == 1 && ps) {
    final minP = db.c('RANGE_RIP_MIN_PRINCIPIANTE') as int;
    if (lo < minP) (lo, hi) = (minP, math.max(hi, 10));
  }
  final attr = DatiMotore.attrezzoPrincipale(e);
  if (lo < 6 && !(attr == 'bilanciere' || attr == 'trap_bar' || attr == 'multipower')) {
    (lo, hi) = (6, math.max(hi, 10));
  }
  if (lo > (rr['max'] as int)) {
    (lo, hi) = (math.max(rr['min'] as int, (rr['max'] as int) - 3), (rr['max'] as int) + 2);
  }
  return {'min': lo, 'max': hi, 'unita': 'ripetizioni'};
}

// ------------------------------------------------------------ volume
(Map<String, double>, List<Map<String, double>>) volumeSedute(List<Json> sedute) {
  final tot = <String, double>{};
  final per = <Map<String, double>>[];
  for (final s in sedute) {
    final v = <String, double>{};
    for (final sl in s['slots'] as List) {
      ((sl['esercizio'] as Map)['contributi'] as Map<String, double>).forEach((g, c) {
        v[g] = (v[g] ?? 0) + c * (sl['serie'] as int);
      });
    }
    per.add(v);
    v.forEach((g, x) => tot[g] = (tot[g] ?? 0) + x);
  }
  return (tot, per);
}

double durataSeduta(DatiMotore db, Map seduta) {
  var sec = 0;
  for (final sl in seduta['slots'] as List) {
    sec += (sl['serie'] as int) * (db.secondiPerSerie + db.recuperoSec[sl['ruolo']]!);
  }
  return db.riscaldamentoMin + sec / 60;
}

bool puoAggiungere(DatiMotore db, Map seduta, Map sl, Map<String, double> volSeduta, Map profilo) {
  final L = (profilo['derivati'] as Map)['livello'] as int;
  if ((sl['serie'] as int) >= db.serieMaxSlot[sl['ruolo']]!) return false;
  var tot = 0;
  for (final x in seduta['slots'] as List) {
    tot += x['serie'] as int;
  }
  if (tot >= db.perLivello('SERIE_MAX_SEDUTA', L)) return false;
  for (final e in ((sl['esercizio'] as Map)['contributi'] as Map<String, double>).entries) {
    if (e.value >= 1 && (volSeduta[e.key] ?? 0) + e.value > db.tettoPerSeduta) return false;
  }
  final extra = (db.secondiPerSerie + db.recuperoSec[sl['ruolo']]!) / 60;
  return durataSeduta(db, seduta) + extra <= (profilo['durata_seduta_min'] as int) * 1.1;
}

Set<String> esclusiPerInfortuni(DatiMotore db, List infortuni) {
  final out = <String>{};
  for (final i in infortuni) {
    final regole = db.infortuni[i] as Map;
    out.addAll([for (final x in regole['evita'] as List) x as String]);
    ((regole['evita_se'] as Map?) ?? const {}).forEach((campo, valori) {
      for (final e in db.esercizi) {
        if ((valori as List).contains(e[campo])) out.add(e['id'] as String);
      }
    });
  }
  return out;
}

String? _areaGruppo(DatiMotore db, String g) {
  if (db.gruppiSuperiori.contains(g)) return 'upper';
  if (db.gruppiInferiori.contains(g)) return 'lower';
  return null;
}

/// Il distretto è coerente col giorno? (niente gambe nel Pull, niente bicipiti nel Push...)
bool ammessoSeduta(DatiMotore db, Map seduta, String distretto) {
  if ((seduta['escludi'] as Set? ?? const {}).contains(distretto)) return false;
  final solo = seduta['solo'] as Set? ?? const {};
  if (solo.isNotEmpty && !solo.contains(distretto)) return false;
  if (distretto == 'avambracci') return (seduta['area'] as Set).contains('upper');
  final area = _areaGruppo(db, db.distrettoAGruppo[distretto] ?? distretto);
  return area == null || (seduta['area'] as Set).contains(area);
}

Json _nuovoSlot(String schema, String ruolo, {String? distretto, String? pref, String? chiave, bool prioritario = false}) => {
      'schema': schema,
      'ruolo': ruolo,
      'distretto': distretto,
      'pref': pref,
      'opz': false,
      'prioritario': prioritario,
      'chiave': chiave,
      'esercizio': null,
      'serie': 0,
    };

int _serieTotali(List<Json> sedute) {
  var n = 0;
  for (final s in sedute) {
    for (final sl in s['slots'] as List) {
      n += sl['serie'] as int;
    }
  }
  return n;
}

List<Json> _slots(Map s) => (s['slots'] as List).cast<Json>();
Map<String, double> _contr(Map sl) => (sl['esercizio'] as Map)['contributi'] as Map<String, double>;

class Generatore {
  Generatore(this.db, this.p, this.settimane, this.seed, [Json? contesto])
      : d = p['derivati'] as Json,
        L = (p['derivati'] as Map)['livello'] as int,
        rng = PyRandom(seed),
        ctxCont = contesto ?? {} {
    calibrazione = vero(ctxCont['e1rm']) ? calibrazionePersonale(db, ctxCont['e1rm'] as Map, p) : {};
    gruppiPrio = {
      for (final z in d['zone_attive'] as List) ...(db.zone[z] as Map).keys.cast<String>()
    };
    final focus = (p['focus_sport'] ?? 'bilanciato') as String;
    regoleSport = {for (final s in p['sport'] as List) s as String: db.profiloSport(s, focus)};
    final infortuni = (p['infortuni'] as List?) ?? const [];
    esclusiInfortuni = esclusiPerInfortuni(db, infortuni);
    final bonus = <String>{for (final r in regoleSport.values) ...(r['esercizi_bonus'] as List).cast<String>()};
    for (final i in infortuni) {
      bonus.addAll(((db.infortuni[i] as Map)['bonus'] as List).cast<String>());
    }
    final penalita = <String, double>{};
    for (final regole in [...regoleSport.values, for (final i in infortuni) db.infortuni[i] as Map]) {
      ((regole['penalizza'] as Map?) ?? const {}).forEach((eid, k) {
        penalita[eid as String] = (penalita[eid] ?? 1.0) * (k as num);
      });
    }
    sel = ContestoScelta(
      db: db,
      rng: rng,
      livello: L,
      eta: p['eta'] as int,
      bmi: (d['bmi'] as num).toDouble(),
      obiettivo: p['obiettivo'] as String,
      esclusi: {...(p['esercizi_esclusi'] as List).cast<String>(), ...esclusiInfortuni},
      gruppiPrioritari: gruppiPrio,
      eserciziBonus: bonus,
      bonusUnilaterale: regoleSport.values.any((r) => vero(r['bonus_unilaterale'])),
      penalita: penalita,
      bonusForte: focus == 'prevenzione' ? {for (final r in regoleSport.values) ...(r['esercizi_bonus'] as List).cast<String>()} : {},
      daRuotare: {...((ctxCont['da_ruotare'] as List?) ?? const []).cast<String>()},
      preferiti: {...((ctxCont['preferiti'] as List?) ?? const []).cast<String>()},
    );
    target = calcolaTarget(db, p, ctxCont['delta_volume'] as Map?);
  }

  final DatiMotore db;
  final Json p;
  final Json d;
  final int L;
  final int settimane;
  final int seed;
  final PyRandom rng;
  final Json ctxCont;
  late final Map<String, double> calibrazione;
  final List<String> avvisi = [];
  late final Set<String> gruppiPrio;
  late final Map<String, Json> regoleSport;
  late final Set<String> esclusiInfortuni;
  late final ContestoScelta sel;
  late Json target;
  Set<Json> _ruotatiPrec = Set.identity();

  // ------------------------------------------------------------ slot
  List<Json> creaSedute(List<String> sequenza) {
    final giorni = (db.m('GIORNI_SETTIMANA')['${sequenza.length}'] as List).cast<String>();
    final occorrenze = <String, int>{};
    final sedute = <Json>[];
    var coreI = 0;
    final nomiVisti = <String, int>{};
    for (var i = 0; i < sequenza.length; i++) {
      final tname = sequenza[i];
      final t = db.templates[tname] as Map;
      final occ = (occorrenze[tname] ?? 0) + 1;
      occorrenze[tname] = occ;
      nomiVisti[t['nome'] as String] = (nomiVisti[t['nome']] ?? 0) + 1;
      final slots = <Json>[];
      final ts = t['slots'] as List;
      for (var j = 0; j < ts.length; j++) {
        final s = ts[j] as Map;
        var schema = s['schema'] as String;
        if (schema == 'core') {
          schema = tipiCore[coreI % 3];
          coreI++;
        }
        final sl = _nuovoSlot(schema, s['ruolo'] as String, distretto: s['distretto'] as String?, pref: s['pref'] as String?, chiave: '$tname#$occ:$j');
        sl['opz'] = s['opz'];
        slots.add(sl);
      }
      sedute.add({
        'template': tname,
        'nome': t['nome'],
        'area': {...(t['area'] as List).cast<String>()},
        'escludi': {...((t['escludi'] as List?) ?? const []).cast<String>()},
        'solo': {...((t['solo'] as List?) ?? const []).cast<String>()},
        'focus': t['focus'],
        'giorno': giorni[i],
        'slots': slots,
      });
    }
    nomiVisti.forEach((nome, n) {
      if (n > 1) {
        var k = 0;
        for (final s in sedute) {
          if (s['nome'] == nome) {
            k++;
            s['nome'] = '$nome $k';
          }
        }
      }
    });
    _slotOpzionali(sedute);
    _slotSport(sedute);
    _slotPrioritari(sedute);
    return sedute;
  }

  void _slotOpzionali(List<Json> sedute) {
    var cap = db.perLivello('ESERCIZI_MAX_SEDUTA', L);
    if ((p['durata_seduta_min'] as int) <= 45) cap = math.min(cap, 5);
    for (final s in sedute) {
      final slots = _slots(s);
      while (slots.length > cap && slots.any((x) => vero(x['opz']))) {
        var idx = -1;
        for (var i = 0; i < slots.length; i++) {
          if (vero(slots[i]['opz'])) idx = i;
        }
        slots.removeAt(idx);
      }
    }
  }

  void _slotSport(List<Json> sedute) {
    final extra = <List>[for (final r in regoleSport.values) ...(r['slot_extra'] as List).cast<List>()];
    for (final i in (p['infortuni'] as List?) ?? const []) {
      extra.addAll((((db.infortuni[i] as Map)['slot_extra'] as List?) ?? const []).cast<List>());
    }
    final visti = <String>{};
    for (final x in extra) {
      final schema = x[0] as String;
      final distretto0 = x[1] as String?;
      if (!visti.add('$schema|$distretto0')) continue;
      if (schema == 'rotation') {
        for (final s in sedute) {
          final core = [for (final x in _slots(s)) if (x['ruolo'] == 'core' && x['schema'] != 'rotation') x];
          if (core.isNotEmpty && !_slots(s).any((x) => x['schema'] == 'rotation')) {
            core[0]['schema'] = 'rotation';
            core[0]['chiave'] = '${core[0]['chiave'] ?? ''}:rot';
            break;
          }
        }
      } else {
        final distretto = distretto0!;
        var cand = [for (final s in sedute) if (ammessoSeduta(db, s, distretto) && !_slots(s).any((x) => x['distretto'] == distretto)) s];
        if (cand.isEmpty) {
          cand = [
            for (final s in sedute)
              if (ammessoSeduta(db, s, distretto) && _slots(s).length < db.perLivello('ESERCIZI_MAX_SEDUTA', L)) s
          ];
        }
        if (cand.isNotEmpty) {
          final s = minPer<Json>(cand, (s) => _slots(s).length);
          final sl = _nuovoSlot(schema, 'isolamento', distretto: distretto, chiave: '${s['template']}:sport-$distretto');
          sl['protetto'] = true;
          _slots(s).add(sl);
        }
      }
    }
  }

  void _slotPrioritari(List<Json> sedute) {
    for (final g in gruppiPrio.toList()..sort()) {
      final distretto = db.gruppoADistretto[g];
      if (distretto == null) continue;
      var fmin = g == 'polpacci' ? 3 : 2;
      fmin = math.max(fmin, (((target[g] as Map)['tetto'] as int) / db.tettoPerSeduta).ceil());
      bool haDiretto(Json s) => _slots(s).any((x) => x['distretto'] == distretto);
      final presenti = sedute.where(haDiretto).length;
      final cand = [for (final s in sedute) if (!haDiretto(s) && ammessoSeduta(db, s, distretto)) s];
      if (presenti + cand.length < math.min(fmin, 2)) {
        final n = presenti + cand.length;
        avvisi.add('Zona prioritaria ${g.replaceAll('_', ' ')}: con questo split ha lavoro diretto '
            '${n == 1 ? '1 volta' : '$n volte'} a settimana. '
            'Per allenarla più spesso scegli upper/lower o full body.');
      }
      ordinaStabile<Json>(cand, (s) => _slots(s).length);
      for (final s in cand.take(math.max(0, fmin - presenti))) {
        _slots(s).add(_nuovoSlot('isolamento', 'isolamento', distretto: distretto, chiave: '${s['template']}:prio-$g', prioritario: true));
      }
      for (final s in sedute) {
        for (final x in _slots(s)) {
          if (x['distretto'] == distretto) x['prioritario'] = true;
        }
      }
    }
  }

  // ------------------------------------------------------------ esercizi
  Set<String> scegliEsercizi(List<Json> sedute, [Map? mantieni, Set<String>? usati]) {
    mantieni ??= {};
    usati ??= {};
    final tutti = <(Json, Json)>[
      for (final s in sedute)
        for (final sl in _slots(s))
          if (sl['esercizio'] == null) (s, sl)
    ];
    ordinaStabile<(Json, Json)>(tutti, (x) => rangoRuolo[x.$2['ruolo']]!);
    for (final (s, sl) in tutti) {
      final scelteSeduta = [for (final x in _slots(s)) if (x['esercizio'] != null) x['esercizio'] as Json];
      final eid = mantieni[sl['chiave']] as String?;
      Json? e = eid != null ? db.get(eid) : null;
      if (e != null && (sel.esclusi.contains(e['id']) || scelteSeduta.any((x) => x['id'] == e!['id']))) e = null;
      if (e == null && sl['ruolo'] == 'principale') {
        // piano adattato con un altro split: gli esercizi principali passano
        // al giorno che ha lo stesso schema di movimento
        for (final alt in (((ctxCont['principali_schema'] as Map?) ?? const {})[sl['schema']] as List?) ?? const []) {
          final c = db.get(alt as String);
          if (c != null && !sel.esclusi.contains(alt) && !usati.contains(alt) && !scelteSeduta.any((x) => x['id'] == alt)) {
            e = c;
            break;
          }
        }
      }
      e ??= scegli(sl, sel, scelteSeduta, usati);
      if (e == null && sl['schema'] == 'isolamento') {
        sl['_vuoto'] = true;
        continue;
      }
      if (e == null) {
        final vicino = const {'lunge': 'squat', 'squat': 'lunge', 'push_verticale': 'push_orizzontale'}[sl['schema']];
        if (vicino != null) {
          sl['schema'] = vicino;
          e = scegli(sl, sel, scelteSeduta, usati);
        }
      }
      if (e == null) {
        sl['_vuoto'] = true;
        continue;
      }
      sl['esercizio'] = e;
      usati.add(e['id'] as String);
    }
    for (final s in sedute) {
      s['slots'] = [for (final x in _slots(s)) if (!vero(x['_vuoto'])) x];
    }
    return usati;
  }

  // ------------------------------------------------------------ volume
  void serieIniziali(List<Json> sedute) {
    for (final s in sedute) {
      for (final sl in _slots(s)) {
        if (sl['serie'] == 0) sl['serie'] = ((db.m('SERIE_DEFAULT')[sl['ruolo']] as Map)['$L'] as int);
      }
    }
  }

  void bilancia(List<Json> sedute, Map<String, int> obiettivi, {bool soloAumenti = false, bool nuoviSlot = true, Set<String>? usati}) {
    usati ??= {};
    if (!soloAumenti) _riduciEccessi(sedute, obiettivi);
    for (var it = 0; it < 300; it++) {
      final (tot, per) = volumeSedute(sedute);
      final deficit = ordinata<List>([
        for (final g in db.gruppiPrincipali)
          if ((tot[g] ?? 0) < obiettivi[g]! - 0.5) [obiettivi[g]! - (tot[g] ?? 0), g]
      ], (x) => x, reverse: true);
      var fatto = false;
      for (final x in deficit) {
        final g = x[1] as String;
        if (_aggiungiSerie(sedute, per, g)) {
          fatto = true;
          break;
        }
        if (nuoviSlot && _aggiungiSlot(sedute, g, usati)) {
          fatto = true;
          break;
        }
      }
      if (!fatto) break;
    }
    if (!soloAumenti) _riduciEccessi(sedute, obiettivi);
    _rientraMrv(sedute, obiettivi, togliSlot: !soloAumenti);
  }

  int _mrv(String g) => (target[g] as Map)['mrv'] as int;

  void _rientraMrv(List<Json> sedute, Map<String, int> obiettivi, {bool togliSlot = false}) {
    for (var it = 0; it < 60; it++) {
      final (tot, _) = volumeSedute(sedute);
      final oltre = ordinata<List>([
        for (final g in target.keys)
          if ((tot[g] ?? 0) > _mrv(g)) [(tot[g] ?? 0) - _mrv(g), g]
      ], (x) => x, reverse: true);
      if (oltre.isEmpty) return;
      final g = oltre[0][1] as String;
      if (_togliSerie(sedute, g, tot, _mrv(g), obiettivi)) continue;
      if (!togliSlot || !_togliSlot(sedute, g, tot, obiettivi)) return;
    }
  }

  bool _togliSlot(List<Json> sedute, String g, Map<String, double> tot, Map<String, int> obiettivi) {
    final cand = <(int, int, Json, Json)>[];
    for (final s in sedute) {
      if (_slots(s).length <= 3) continue;
      for (final sl in _slots(s)) {
        final contr = _contr(sl);
        if ((contr[g] ?? 0) < 1 || sl['ruolo'] == 'principale' || sl['ruolo'] == 'core' || vero(sl['protetto'])) continue;
        if (contr.entries.any((x) => x.value >= 1 && x.key != g && (tot[x.key] ?? 0) - x.value * (sl['serie'] as int) < (obiettivi[x.key] ?? 0) - 1)) {
          continue;
        }
        final rango = ((sl['chiave'] as String?) ?? '').contains('prio-')
            ? 0
            : (sl['ruolo'] == 'accessorio' || sl['ruolo'] == 'isolamento' ? 1 : 2);
        cand.add((rango, -(sl['serie'] as int), s, sl));
      }
    }
    if (cand.isEmpty) return false;
    ordinaStabile<(int, int, Json, Json)>(cand, (x) => [x.$1, x.$2]);
    final (_, _, s, sl) = cand[0];
    _slots(s).remove(sl);
    return true;
  }

  void _riduciEccessi(List<Json> sedute, Map<String, int> obiettivi) {
    for (var it = 0; it < 300; it++) {
      final (tot, _) = volumeSedute(sedute);
      final eccesso = ordinata<List>([
        for (final g in db.gruppiPrincipali)
          if ((tot[g] ?? 0) > obiettivi[g]! + 2) [(tot[g] ?? 0) - obiettivi[g]!, g]
      ], (x) => x, reverse: true);
      var fatto = false;
      for (final x in eccesso) {
        final g = x[1] as String;
        if (_togliSerie(sedute, g, tot, obiettivi[g]!, obiettivi)) {
          fatto = true;
          break;
        }
      }
      if (!fatto) break;
    }
  }

  bool _sforaMrv(Map sl, Map<String, double> tot) =>
      _contr(sl).entries.any((x) => x.value > 0 && target.containsKey(x.key) && (tot[x.key] ?? 0) + x.value > _mrv(x.key));

  bool _aggiungiSerie(List<Json> sedute, List<Map<String, double>> per, String g) {
    final distretto = db.gruppoADistretto[g];
    final cand = <(int, int, double, int, Json)>[];
    final tot = <String, double>{};
    for (final v in per) {
      v.forEach((h, x) => tot[h] = (tot[h] ?? 0) + x);
    }
    for (var i = 0; i < sedute.length; i++) {
      final s = sedute[i];
      for (final sl in _slots(s)) {
        final c = _contr(sl)[g] ?? 0;
        if (c < 1) continue;
        if (!puoAggiungere(db, s, sl, per[i], p) || _sforaMrv(sl, tot)) continue;
        final diretto = sl['distretto'] == distretto || (g == 'addome' && sl['ruolo'] == 'core');
        var pri = diretto ? 0 : (sl['ruolo'] == 'secondario' || sl['ruolo'] == 'accessorio' ? 1 : 2);
        if (sl['ruolo'] == 'principale') pri = 3;
        cand.add((pri, sl['serie'] as int, -(per[i][g] ?? 0), i, sl));
      }
    }
    if (cand.isEmpty) return false;
    ordinaStabile<(int, int, double, int, Json)>(cand, (x) => [x.$1, x.$2, x.$3]);
    cand[0].$5['serie'] = (cand[0].$5['serie'] as int) + 1;
    return true;
  }

  bool _aggiungiSlot(List<Json> sedute, String g, Set<String> usati) {
    final distretto = db.gruppoADistretto[g];
    if (distretto == null) return false;
    final cap = db.perLivello('ESERCIZI_MAX_SEDUTA', L);
    final (_, per) = volumeSedute(sedute);
    final cand = <(int, int, Json)>[];
    for (var i = 0; i < sedute.length; i++) {
      final s = sedute[i];
      if (!ammessoSeduta(db, s, distretto)) continue;
      if (_slots(s).length >= cap) continue;
      if (_slots(s).any((x) => x['distretto'] == distretto)) continue;
      if ((per[i][g] ?? 0) + db.serieMinSlot > db.tettoPerSeduta) continue;
      final prova = {
        'slots': [..._slots(s), {'serie': db.serieMinSlot, 'ruolo': 'isolamento'}]
      };
      if (durataSeduta(db, prova) > (p['durata_seduta_min'] as int) * 1.1) continue;
      var n = 0;
      for (final x in _slots(s)) {
        n += x['serie'] as int;
      }
      cand.add((n, i, s));
    }
    if (cand.isEmpty) return false;
    ordinaStabile<(int, int, Json)>(cand, (x) => [x.$1, x.$2]);
    final s = cand[0].$3;
    var sl = _nuovoSlot('isolamento', 'isolamento', distretto: distretto, chiave: '${s['template']}:extra-$distretto', prioritario: gruppiPrio.contains(g));
    if (g == 'addome') sl = _nuovoSlot('isolamento', 'core', distretto: distretto, chiave: '${s['template']}:extra-addome');
    final e = scegli(sl, sel, [for (final x in _slots(s)) x['esercizio'] as Json], usati);
    if (e == null) return false;
    sl['esercizio'] = e;
    sl['serie'] = db.serieMinSlot;
    usati.add(e['id'] as String);
    _slots(s).add(sl);
    return true;
  }

  bool _tuttiSopra(Map<String, double> contr, Map<String, double> tot, Map<String, int>? obiettivi) => contr.entries
      .where((x) => x.value >= 1 && obiettivi != null && obiettivi.containsKey(x.key))
      .every((x) => (tot[x.key] ?? 0) - x.value >= (obiettivi![x.key] ?? 0) - 1);

  bool _togliSerie(List<Json> sedute, String g, Map<String, double> tot, int obiettivo, [Map<String, int>? obiettivi]) {
    final distretto = db.gruppoADistretto[g];
    final cand = <(int, int, Json, Json)>[];
    if (obiettivi != null && (tot[g] ?? 0) > obiettivo + 3) {
      for (final s in sedute) {
        for (final sl in _slots(s)) {
          final contr = _contr(sl);
          final r = sl['ruolo'];
          if (r == 'principale' || r == 'isolamento' || r == 'core' || (contr[g] ?? 0) < 1 || (sl['serie'] as int) <= db.serieMinSlot) continue;
          if (_tuttiSopra(contr, tot, obiettivi)) cand.add((2, -(sl['serie'] as int), s, sl));
        }
      }
    }
    for (final s in sedute) {
      for (final sl in _slots(s)) {
        if (sl['distretto'] != distretto) continue;
        final c = _contr(sl)[g] ?? 0;
        if ((sl['serie'] as int) > db.serieMinSlot) {
          cand.add((0, -(sl['serie'] as int), s, sl));
        } else if ((tot[g] ?? 0) - c * (sl['serie'] as int) >= obiettivo - 1 && !vero(sl['prioritario']) && !vero(sl['protetto'])) {
          cand.add((1, 0, s, sl));
        }
      }
      // infine i principali, mai sotto 3 serie (in Python questo giro è dentro il primo)
      for (final s2 in sedute) {
        for (final sl in _slots(s2)) {
          final contr = _contr(sl);
          if (sl['ruolo'] == 'principale' && (contr[g] ?? 0) >= 1 && (sl['serie'] as int) > 3) {
            if (_tuttiSopraNull(contr, tot, obiettivi)) cand.add((3, -(sl['serie'] as int), s2, sl));
          }
        }
      }
    }
    if (cand.isEmpty) return false;
    ordinaStabile<(int, int, Json, Json)>(cand, (x) => [x.$1, x.$2]);
    final (tipo, _, s, sl) = cand[0];
    if (tipo == 0 || tipo == 2 || tipo == 3) {
      sl['serie'] = (sl['serie'] as int) - 1;
    } else {
      _slots(s).remove(sl);
    }
    return true;
  }

  /// Come `all(... for h, c in contr.items() if c >= 1 and h in obiettivi)`
  /// quando obiettivi può essere None (in Python darebbe errore solo se usato).
  bool _tuttiSopraNull(Map<String, double> contr, Map<String, double> tot, Map<String, int>? obiettivi) {
    for (final x in contr.entries) {
      if (x.value < 1) continue;
      if (obiettivi == null) throw StateError('obiettivi mancanti');
      if (!obiettivi.containsKey(x.key)) continue;
      if (!((tot[x.key] ?? 0) - x.value >= (obiettivi[x.key] ?? 0) - 1)) return false;
    }
    return true;
  }

  void bilanciaPushPull(List<Json> sedute) {
    const pushS = ['push_orizzontale', 'push_verticale'], pullS = ['pull_orizzontale', 'pull_verticale'];
    for (var it = 0; it < 20; it++) {
      var push = 0, pull = 0;
      for (final s in sedute) {
        for (final sl in _slots(s)) {
          if (pushS.contains(sl['schema'])) push += sl['serie'] as int;
          if (pullS.contains(sl['schema'])) pull += sl['serie'] as int;
        }
      }
      if (pull >= push) return;
      final (tot, per) = volumeSedute(sedute);
      final cand = <(int, int, Json)>[
        for (var i = 0; i < sedute.length; i++)
          for (final sl in _slots(sedute[i]))
            if (pullS.contains(sl['schema']) && puoAggiungere(db, sedute[i], sl, per[i], p) && !_sforaMrv(sl, tot)) (sl['serie'] as int, i, sl)
      ];
      if (cand.isNotEmpty) {
        final x = minPer<(int, int, Json)>(cand, (x) => [x.$1, x.$2]).$3;
        x['serie'] = (x['serie'] as int) + 1;
        continue;
      }
      final rid = [
        for (final s in sedute)
          for (final sl in _slots(s))
            if (pushS.contains(sl['schema']) && sl['ruolo'] != 'principale' && (sl['serie'] as int) > db.serieMinSlot) sl
      ];
      if (rid.isEmpty) return;
      final x = maxPer<Json>(rid, (x) => x['serie']);
      x['serie'] = (x['serie'] as int) - 1;
    }
  }

  void riempiTempo(List<Json> sedute, Set<String> usati) {
    final soglia = (p['durata_seduta_min'] as int) * 0.9;
    final originali = {for (final e in target.entries) e.key: ((e.value as Map)['inizio'] as int, (e.value as Map)['tetto'] as int)};
    var alzati = 0;
    for (var it = 0; it < 8; it++) {
      var somma = 0.0;
      for (final s in sedute) {
        somma += durataSeduta(db, s);
      }
      if (somma / sedute.length >= soglia) break;
      final prima = _serieTotali(sedute);
      final foto = (copiaSedute(sedute), {for (final e in target.entries) e.key: Map<String, dynamic>.from(e.value as Map)}, {...usati});
      var mossi = false;
      for (final t0 in target.values) {
        final t = t0 as Map;
        if (t['tier'] == 'ridotto') continue;
        t.putIfAbsent('tetto_base', () => t['tetto']);
        final limite = math.min(t['tetto_base'] as int, (t['mrv'] as int) - 2);
        if ((t['inizio'] as int) < limite) {
          t['inizio'] = (t['inizio'] as int) + 1;
          t['tetto'] = math.min(t['mrv'] as int, math.max(t['tetto'] as int, (t['inizio'] as int) + (t['inc'] as int) * 2));
          mossi = true;
        }
      }
      if (!mossi) break;
      bilancia(sedute, targetSettimana(target, 0, 0), usati: usati);
      final (tot, _) = volumeSedute(sedute);
      final sforano = target.entries.any((e) => (tot[e.key] ?? 0) > ((e.value as Map)['mrv'] as int));
      if (sforano || _serieTotali(sedute) <= prima) {
        sedute
          ..clear()
          ..addAll(foto.$1);
        target = foto.$2;
        usati
          ..clear()
          ..addAll(foto.$3);
        break;
      }
      alzati++;
    }
    final (tot, _) = volumeSedute(sedute);
    target.forEach((g, t0) {
      final t = t0 as Map;
      final (base, tetto) = originali[g]!;
      t['inizio'] = math.max(base, math.min(t['inizio'] as int, (tot[g] ?? 0).floor()));
      t['tetto'] = math.max(tetto, math.min(t['tetto'] as int, (t['inizio'] as int) + (t['inc'] as int) * 2));
      t.remove('tetto_base');
    });
    if (alzati > 0) {
      avvisi.add('Hai tempo per più lavoro: volume di partenza alzato per riempire le sedute da ${p['durata_seduta_min']} min '
          '(entro il range ottimale per il tuo livello e sotto il massimo recuperabile).');
    }
  }

  /// copy.deepcopy delle sedute: gli esercizi del database restano condivisi
  /// (in Python la copia li duplica, ma non vengono mai modificati).
  static List<Json> copiaSedute(List<Json> sedute) => [
        for (final s in sedute)
          {
            ...s,
            'area': {...(s['area'] as Set)},
            'escludi': {...(s['escludi'] as Set)},
            'solo': {...(s['solo'] as Set)},
            'slots': [for (final sl in _slots(s)) Map<String, dynamic>.of(sl)],
          }
      ];

  void controllaDurata(List<Json> sedute) {
    final limite = (p['durata_seduta_min'] as int) * 1.1;
    for (final s in sedute) {
      for (var it = 0; it < 40; it++) {
        if (durataSeduta(db, s) <= limite) break;
        var cand = [
          for (final x in _slots(s))
            if ((x['serie'] as int) > db.serieMinSlot && x['ruolo'] != 'principale' && !vero(x['prioritario'])) x
        ];
        if (cand.isEmpty) cand = [for (final x in _slots(s)) if ((x['serie'] as int) > db.serieMinSlot) x];
        if (cand.isEmpty) break;
        final x = maxPer<Json>(cand, (x) => [rangoRuolo[x['ruolo']]!, x['serie']]);
        x['serie'] = (x['serie'] as int) - 1;
      }
      if (durataSeduta(db, s) > limite) {
        avvisi.add('${s['nome']}: durata stimata ${pyRoundInt(durataSeduta(db, s))} min oltre i ${p['durata_seduta_min']} disponibili; '
            'usa superserie tra isolamenti antagonisti (es. curl + pushdown) per rientrare.');
      }
    }
  }

  static void ordina(List<Json> sedute) {
    for (final s in sedute) {
      final idx = [for (var i = 0; i < _slots(s).length; i++) (i, _slots(s)[i])];
      ordinaStabile<(int, Json)>(idx, (x) {
        final r = x.$2['ruolo'] as String;
        var rank = rangoRuolo[r]!;
        if (r == 'isolamento' && vero(x.$2['prioritario'])) rank = rangoRuolo['prioritario']!;
        return [rank, x.$1];
      });
      s['slots'] = [for (final x in idx) x.$2];
    }
  }

  // ------------------------------------------------------------ progressione
  int progressioneSerie(List<Json> sedute, Json blocco, int bloccoIdx, Set<String> usati) {
    final tipi = [for (final w in blocco['settimane'] as List) w['tipo'] as String];
    final nCarico = tipi.where((t) => t == 'carico').length;
    for (final s in sedute) {
      for (final sl in _slots(s)) {
        sl['serie_sett'] = <int>[];
      }
    }
    // piano adattato: il blocco può riprendere a metà rampa
    var k = (blocco['k_inizio'] as int?) ?? 0;
    for (final t in tipi) {
      if (t == 'carico') {
        if (k > 0) bilancia(sedute, targetSettimana(target, bloccoIdx, k), soloAumenti: true, nuoviSlot: false, usati: usati);
        for (final s in sedute) {
          for (final sl in _slots(s)) {
            (sl['serie_sett'] as List<int>).add(sl['serie'] as int);
          }
        }
        k++;
      } else {
        for (final s in sedute) {
          for (final sl in _slots(s)) {
            final ss = sl['serie_sett'] as List<int>;
            final ultimo = ss.isNotEmpty ? ss.last : sl['serie'] as int;
            ss.add(math.max(1, (ultimo / 2).ceil()));
          }
        }
      }
    }
    for (final s in sedute) {
      for (final sl in _slots(s)) {
        sl['serie'] = (sl['serie_sett'] as List<int>)[0];
      }
    }
    return nCarico;
  }

  Json prescrizione(Map sl, Map seduta, Json blocco, int nCarico, int settimaneCaricoPrecedenti) {
    final e = sl['esercizio'] as Json;
    final rr = (sl['rr_override'] as Json?) ?? rangeRipetizioni(db, sl, p, seduta['focus'] as String?, blocco['fase'] as String);
    final modello = d['modello_progressione'] as String;
    final r = sl['ruolo'];
    final modelloSl = (r == 'isolamento' || r == 'accessorio' || r == 'core') ? 'doppia' : modello;
    num? e1 = ((ctxCont['e1rm'] as Map?) ?? const {})[e['id']] as num?;
    var fonte = vero(e1) ? 'storico' : 'stima';
    if (e1 == null && rr['unita'] == 'ripetizioni') {
      e1 = stimaE1rmIniziale(db, e, p);
      final fattore = calibrazione[areaCorpo(db, e)];
      if (vero(e1) && vero(fattore) && fattore != 1) {
        e1 = pyRound(e1! * fattore!, 1);
        fonte = 'stima_calibrata';
      }
    }
    final g = crescitaSettimanale(db, L);
    final sett = <Json>[];
    final k0 = (blocco['k_inizio'] as int?) ?? 0;
    final nRir = k0 + nCarico;
    var k = k0;
    double? ultimoKg;
    final settimane = blocco['settimane'] as List;
    for (var i = 0; i < settimane.length; i++) {
      final w = settimane[i] as Map;
      final serie = (sl['serie_sett'] as List)[i];
      if (w['tipo'] == 'carico') {
        final rir = rirSettimana(db, k, nRir, L, sl, p);
        double? kg;
        if (vero(e1)) {
          final e1k = e1! * math.pow(1 + g, settimaneCaricoPrecedenti + k - k0);
          kg = arrotonda(e, caricoDaE1rm(e1k, rr['min'] as num, rir));
          ultimoKg = kg;
        }
        sett.add({'settimana': w['settimana'], 'tipo': 'carico', 'serie': serie, 'rir': rir, 'carico_kg': kg});
        k++;
      } else {
        double? kg;
        if (ultimoKg == null && vero(e1)) {
          // scarico in testa al blocco (piano adattato): parte dal carico della settimana
          ultimoKg = arrotonda(e, caricoDaE1rm(e1! * math.pow(1 + g, settimaneCaricoPrecedenti), rr['min'] as num, rirSettimana(db, k, math.max(nRir, 1), L, sl, p)));
        }
        if (ultimoKg != null) kg = e['tipo'] == 'multiarticolare' ? arrotonda(e, ultimoKg * 0.9) : ultimoKg;
        sett.add({'settimana': w['settimana'], 'tipo': 'scarico', 'serie': serie, 'rir': db.c('RIR_SCARICO'), 'carico_kg': kg});
      }
    }
    final rec = (e['recupero_consigliato'] as Map?) ?? const {};
    var recupero = db.recuperoSec[r]!;
    if (rec.isNotEmpty) {
      final lo = (rec['min_sec'] as num?) ?? recupero, hi = (rec['max_sec'] as num?) ?? recupero;
      recupero = math.min(math.max(recupero, lo), hi).toInt();
    }
    return {
      'ripetizioni': rr,
      'recupero_sec': recupero,
      'modello': modelloSl,
      'progressione': testoProgressione(db, modelloSl, r as String, e, L),
      'e1rm_kg': vero(e1) ? pyRound(e1!, 1) : null,
      'fonte_carico': vero(e1) ? fonte : null,
      'nota_carico': notaCarico(e),
      'settimane': sett,
    };
  }

  // ------------------------------------------------------------ blocchi
  int ruota(List<Json> sedute, Set<String> storico, [double quota = 0.5]) {
    final ruotabili = <(Json, Json)>[
      for (final s in sedute)
        for (final sl in _slots(s))
          if (sl['ruolo'] != 'principale') (s, sl)
    ];
    final n = ruotabili.isNotEmpty ? math.max(1, pyRoundInt(ruotabili.length * quota)) : 0;
    final prec = _ruotatiPrec;
    final fermi = [for (final x in ruotabili) if (!prec.contains(x.$2)) x];
    final appena = [for (final x in ruotabili) if (prec.contains(x.$2)) x];
    rng.shuffle(fermi);
    rng.shuffle(appena);
    final scelti = [...fermi, ...appena].take(n).toList();
    final usati = {for (final s in sedute) for (final sl in _slots(s)) (sl['esercizio'] as Map)['id'] as String};
    var cambiati = 0;
    final ruotati = Set<Json>.identity();
    for (final (s, sl) in scelti) {
      final vecchio = sl['esercizio'] as Json;
      final sedutaAltri = [for (final x in _slots(s)) if (!identical(x, sl)) x['esercizio'] as Json];
      final senzaVecchio = {...usati}..remove(vecchio['id']);
      final nuovo = scegli(sl, sel, sedutaAltri, senzaVecchio, escludi: {...storico, ...usati}) ??
          scegli(sl, sel, sedutaAltri, senzaVecchio, escludi: {vecchio['id'] as String});
      if (nuovo != null) {
        sl['esercizio'] = nuovo;
        usati.add(nuovo['id'] as String);
        storico.add(nuovo['id'] as String);
        ruotati.add(sl);
        cambiati++;
      }
    }
    _ruotatiPrec = ruotati;
    return cambiati;
  }

  Json esportaBlocco(List<Json> sedute, Json blocco, int nCarico, int settimaneCaricoPrec, int bIdx) {
    final outSedute = <Json>[];
    for (var si = 0; si < sedute.length; si++) {
      final s = sedute[si];
      final esercizi = <Json>[];
      final slots = _slots(s);
      for (var ei = 0; ei < slots.length; ei++) {
        final sl = slots[ei];
        final e = sl['esercizio'] as Json;
        final pres = prescrizione(sl, s, blocco, nCarico, settimaneCaricoPrec);
        esercizi.add({
          'slot_id': 'b${bIdx + 1}-s${si + 1}-e${ei + 1}',
          'chiave_slot': sl['chiave'],
          'ordine': ei + 1,
          'schema': sl['schema'],
          'ruolo': sl['ruolo'],
          'distretto': sl['distretto'],
          'pref': sl['pref'],
          'prioritario': vero(sl['prioritario']),
          'esercizio': DatiMotore.schedaPiano(e),
          'alternative': [
            for (final a in alternative(e, sl, sel)) schedaAlternativa(db, db.get(a['id'] as String)!, p, ctxCont['e1rm'] as Map?)
          ],
          ...pres,
          'log': <Json>[],
          'gradimento': null,
        });
      }
      outSedute.add({
        'seduta_id': 'b${bIdx + 1}-s${si + 1}',
        'indice': si + 1,
        'nome': s['nome'],
        'template': s['template'],
        'giorno': s['giorno'],
        'focus': s['focus'],
        'area': (s['area'] as Set).cast<String>().toList()..sort(),
        'durata_stimata_min': pyRoundInt(durataSeduta(db, {
          'slots': [for (final x in slots) {'serie': (x['serie_sett'] as List)[0], 'ruolo': x['ruolo']}]
        })),
        'esercizi': esercizi,
      });
    }
    return {...blocco, 'sedute': outSedute};
  }

  /// Seduta del generatore ricostruita da una seduta del piano (stessi esercizi,
  /// stessi slot), con le serie della settimana di carico più vicina a [dalla].
  Json _sedutaDaPiano(Map s, int dalla) {
    final t = (db.templates[s['template']] as Map?) ?? const {};
    final slots = <Json>[];
    for (final ex in (s['esercizi'] as List)) {
      final em = ex as Map;
      final e = db.get((em['esercizio'] as Map)['id'] as String?);
      if (e == null) continue;
      final carico = [
        for (final w in (em['settimane'] as List? ?? const []))
          if ((w as Map)['tipo'] == 'carico' && w['ponte'] != true) w
      ];
      final prima = carico.where((w) => (w['settimana'] as int) <= dalla).toList();
      final rif = prima.isNotEmpty ? prima.last : (carico.isNotEmpty ? carico.first : null);
      final sl = _nuovoSlot(em['schema'] as String, em['ruolo'] as String,
          distretto: em['distretto'] as String?, pref: em['pref'] as String?, chiave: em['chiave_slot'] as String?, prioritario: em['prioritario'] == true);
      sl['esercizio'] = e;
      sl['serie'] = ((rif?['serie'] as num?) ?? db.serieMinSlot).toInt();
      slots.add(sl);
    }
    return {
      'template': s['template'],
      'nome': s['nome'],
      'area': {...((s['area'] as List?) ?? const []).cast<String>()},
      'escludi': {...((t['escludi'] as List?) ?? const []).cast<String>()},
      'solo': {...((t['solo'] as List?) ?? const []).cast<String>()},
      'focus': s['focus'],
      'giorno': s['giorno'],
      'slots': slots,
    };
  }

  // ------------------------------------------------------------ main
  Json genera({String? id, String? creatoIl}) {
    final (split, sequenza, avvSplit) = scegliSplit(db, p);
    avvisi.addAll(avvSplit);
    // piano adattato senza cambi di profilo: si riparte dalle sedute che c'erano
    final fisse = ctxCont['sedute_fisse'] as List?;
    final sedute = fisse != null ? [for (final s in fisse) _sedutaDaPiano(s as Map, ctxCont['dalla'] as int)] : creaSedute(sequenza);
    final usati = fisse != null
        ? {for (final s in sedute) for (final sl in _slots(s)) (sl['esercizio'] as Map)['id'] as String}
        : scegliEsercizi(sedute, ctxCont['mantieni'] as Map?);
    // piano adattato: blocchi e posizione nella rampa li decide l'adattamento
    final struttura = ctxCont['struttura'] as List?;
    final blocchiDef = struttura != null
        ? [for (final b in struttura) Map<String, dynamic>.from(b as Map)]
        : strutturaBlocchi(settimane, L, p['obiettivo'] as String);
    int rampa(int bIdx) => (blocchiDef[bIdx]['rampa'] as int?) ?? bIdx;
    if (fisse == null) {
      serieIniziali(sedute);
      bilancia(sedute, targetSettimana(target, rampa(0), 0), usati: usati);
      riempiTempo(sedute, usati);
      bilanciaPushPull(sedute);
      controllaDurata(sedute);
      ordina(sedute);
    }

    final blocchi = <Json>[];
    var settimaneCarico = 0;
    final storico = {for (final s in sedute) for (final sl in _slots(s)) (sl['esercizio'] as Map)['id'] as String};
    for (var bIdx = 0; bIdx < blocchiDef.length; bIdx++) {
      final blocco = blocchiDef[bIdx];
      if (bIdx > 0) {
        ruota(sedute, storico);
        bilancia(sedute, targetSettimana(target, rampa(bIdx), 0), usati: usati);
        bilanciaPushPull(sedute);
        controllaDurata(sedute);
        ordina(sedute);
      }
      final nCarico = progressioneSerie(sedute, blocco, rampa(bIdx), usati);
      blocchi.add(esportaBlocco(sedute, blocco, nCarico, settimaneCarico, bIdx));
      settimaneCarico += nCarico;
    }
    return _assembla(split, blocchi, id: id, creatoIl: creatoIl);
  }

  Json _assembla(String split, List<Json> blocchi, {String? id, String? creatoIl}) {
    final pp = copiaProfonda(p) as Json;
    final dd = pp['derivati'] as Map;
    final infortuni = (pp['infortuni'] as List?) ?? const [];
    final piano = <String, dynamic>{
      'id': id ?? nuovoUuid(),
      'versione_schema': versioneSchema,
      'creato_il': creatoIl ?? adessoIso(),
      'generazione': {
        'modalita': ctxCont['modalita'] ?? 'nuova',
        'seed': seed,
        'piano_precedente_id': ctxCont['piano_precedente_id'],
      },
      'profilo': pp,
      'parametri': {
        'settimane': settimane,
        'livello': L,
        'livello_nome': db.livelli[L],
        'obiettivo': pp['obiettivo'],
        'obiettivo_nome': db.m('OBIETTIVI')[pp['obiettivo']],
        'split': split,
        'split_nome': (db.m('SPLIT')[split] as Map)['nome'],
        'giorni_pesi': dd['giorni_pesi'],
        'modello_progressione': dd['modello_progressione'],
        'modello_progressione_nome': db.m('MODELLI_PROGRESSIONE')[dd['modello_progressione']],
        'zone_prioritarie': dd['zone_attive'],
        'intensita_enfasi': dd['intensita_enfasi'],
        'sport': pp['sport'],
        'target_volume': target,
        'focus_sport': pp['focus_sport'] ?? 'bilanciato',
        'note_sport': [for (final r in regoleSport.values) r['nota']],
        'infortuni': [
          for (final i in infortuni) {'id': i, 'nome': (db.infortuni[i] as Map)['nome'], 'nota': (db.infortuni[i] as Map)['nota']}
        ],
        'esercizi_evitati_per_infortuni': esclusiInfortuni.toList()..sort(),
        'stime_e1rm': stimeE1rm(db, pp, ctxCont['e1rm'] as Map?, calibrazione),
        'ripetizioni_aggiunta': ripetizioniAggiunta(db, pp),
        'crescita_e1rm_settimanale': crescitaSettimanale(db, L),
      },
      'blocchi': blocchi,
      'storico': ctxCont['storico'] ?? {'cicli_completati': 0, 'esercizi': <String, dynamic>{}, 'zone': <String, dynamic>{}},
      'avvisi': [...((ctxCont['avvisi'] as List?) ?? const []), ...avvisi],
    };
    preparazione.aggiungi(db, piano);
    piano['analisi'] = analisi.analizza(db, piano);
    return piano;
  }
}

Map<String, double> stimeE1rm(DatiMotore db, Json profilo, [Map? e1rmNoti, Map<String, double>? calibrazione]) {
  final out = <String, double>{};
  for (final e in db.esercizi) {
    final rr = (e['range_ripetizioni_consigliato'] as Map?) ?? const {};
    if ((rr['unita'] ?? 'ripetizioni') != 'ripetizioni') continue;
    num? v = (e1rmNoti ?? const {})[e['id']] as num?;
    if (!vero(v)) {
      v = stimaE1rmIniziale(db, e, profilo);
      final f = calibrazione?[areaCorpo(db, e)];
      if (vero(v) && calibrazione != null && vero(f)) v = v! * f!;
    }
    if (vero(v)) out[e['id'] as String] = pyRound(v!, 1);
  }
  return out;
}

String ruoloAggiunta(DatiMotore db, Map e) {
  if (db.schemiCore.contains(e['schema']) || e['distretto'] == 'addome') return 'core';
  if (e['schema'] == 'isolamento') return 'isolamento';
  return 'accessorio';
}

Map<String, Json> ripetizioniAggiunta(DatiMotore db, Json profilo) => {
      for (final e in db.esercizi)
        e['id'] as String: rangeRipetizioni(db, {'esercizio': e, 'ruolo': ruoloAggiunta(db, e)}, profilo, null, 'accumulo')
    };

class ErrorePiano implements Exception {
  ErrorePiano(this.messaggio);
  final String messaggio;
  @override
  String toString() => messaggio;
}

Json generaPiano(DatiMotore db, Map profiloRaw, {int settimane = 4, int? seed, Json? contesto, String? id, String? creatoIl}) {
  if (![4, 8, 12].contains(settimane)) throw ErrorePiano('settimane: usa 4, 8 o 12');
  final (profilo, avvisi) = normalizzaProfilo(db, profiloRaw);
  seed ??= 1 + math.Random.secure().nextInt(1000000000);
  final g = Generatore(db, profilo, settimane, seed, contesto);
  g.avvisi.addAll(avvisi);
  if (vero(profilo['infortuni'])) {
    g.avvisi.add('Infortuni indicati: ${g.esclusiInfortuni.length} esercizi tolti e alternative più tollerate in evidenza. '
        'Il piano non sostituisce il fisioterapista: se il dolore supera 3/10 o peggiora il giorno dopo, riduci carico o ampiezza.');
  }
  return g.genera(id: id, creatoIl: creatoIl);
}

String nuovoUuid() {
  final r = math.Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  final s = [for (var i = 0; i < 16; i++) h(i)].join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

String adessoIso() {
  final t = DateTime.now().toUtc();
  String d2(int x) => x.toString().padLeft(2, '0');
  return '${t.year}-${d2(t.month)}-${d2(t.day)}T${d2(t.hour)}:${d2(t.minute)}:${d2(t.second)}+00:00';
}
