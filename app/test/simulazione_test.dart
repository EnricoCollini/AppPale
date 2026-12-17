// ignore_for_file: avoid_print
// Cicli simulati da capo a fine: utenti diversi che saltano sedute, fanno
// settimane a metà, cambiano split, chiedono una settimana ponte, vanno in
// vacanza, si dicono stanchi, si piantano su un esercizio. A ogni fine
// settimana si fa quello che farebbe l'app (recap, Mantieni o Adatta) e si
// controlla che il piano resti sano.
//
//   flutter test test/simulazione_test.dart
//   SIMULA_REPORT=/tmp/sim.md flutter test test/simulazione_test.dart   (scrive il report)

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:apppale_app/diario.dart';
import 'package:apppale_app/motore/adattamento.dart';
import 'package:apppale_app/motore/carichi.dart' show e1rm;
import 'package:apppale_app/motore/continuazione.dart';
import 'package:apppale_app/motore/planner.dart';
import 'package:apppale_app/motore/riepilogo_ciclo.dart';
import 'package:apppale_app/recap.dart';
import 'package:flutter_test/flutter_test.dart';

import 'arcade_test.dart' show db;

/// Cosa succede alla fine di una settimana (prima della successiva).
class Evento {
  const Evento.adatta(this.modifiche) : soloProssima = false;
  const Evento.ponte(this.modifiche) : soloProssima = true;
  final Map<String, dynamic> modifiche;
  final bool soloProssima;
}

class Persona {
  const Persona({
    required this.nome,
    required this.descrizione,
    required this.profilo,
    this.settimane = 8,
    this.presenza = 1.0,
    this.crescita = 0.01,
    this.stallo = const {},
    this.sensibilita = 0.0,
    this.settimaneCorte = const {},
    this.vacanza = const {},
    this.eventi = const {},
    this.registraKg = true,
    this.seed = 1,
  });
  final String nome, descrizione;
  final Map<String, dynamic> profilo;
  final int settimane;

  /// Probabilità di fare ogni seduta.
  final double presenza;

  /// Crescita settimanale della forza vera (e1RM).
  final double crescita;

  /// Settimane (del calendario) da cui i principali smettono di crescere.
  final Set<int> stallo;

  /// Quanto la fatica sale settimana dopo settimana (0 = mai stanco).
  final double sensibilita;

  /// settimana -> sedute fatte (le altre saltate).
  final Map<int, int> settimaneCorte;

  /// Settimane senza allenamento.
  final Set<int> vacanza;

  /// Dopo la settimana n: adattamento o ponte per la n+1.
  final Map<int, Evento> eventi;

  /// false: segna le sedute come fatte senza scrivere le serie.
  final bool registraKg;
  final int seed;
}

final persone = <Persona>[
  const Persona(
    nome: 'Marco',
    descrizione: 'intermedio, full body 3 giorni, fa tutto',
    profilo: {'sesso': 'M', 'eta': 30, 'peso_kg': 78, 'giorni': 3, 'esperienza': 'intermedio', 'obiettivo': 'ipertrofia'},
  ),
  const Persona(
    nome: 'Enrico',
    descrizione: 'intermedio 4 giorni, settimana 3 fatta a metà (l\'esempio del documento)',
    profilo: {'sesso': 'M', 'eta': 34, 'peso_kg': 80, 'giorni': 4, 'esperienza': 'intermedio', 'obiettivo': 'ipertrofia'},
    settimane: 12,
    settimaneCorte: {3: 2},
    seed: 2,
  ),
  const Persona(
    nome: 'Giulia',
    descrizione: 'novizia 3 giorni, salta circa una seduta su cinque',
    profilo: {'sesso': 'F', 'eta': 27, 'peso_kg': 60, 'giorni': 3, 'esperienza': 'novizio', 'obiettivo': 'ricomposizione'},
    presenza: 0.8,
    seed: 3,
  ),
  const Persona(
    nome: 'Luca',
    descrizione: 'avanzato 5 giorni, si stanca in fretta e si pianta dalla settimana 2',
    profilo: {'sesso': 'M', 'eta': 38, 'peso_kg': 88, 'giorni': 5, 'esperienza': 'avanzato', 'obiettivo': 'forza'},
    settimane: 12,
    crescita: 0.004,
    stallo: {2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12},
    sensibilita: 1.1,
    seed: 4,
  ),
  const Persona(
    nome: 'Anna',
    descrizione: 'principiante 2 giorni, 12 settimane, fa tutto ma non scrive i kg',
    profilo: {'sesso': 'F', 'eta': 52, 'peso_kg': 65, 'giorni': 2, 'esperienza': 'principiante', 'obiettivo': 'salute'},
    settimane: 12,
    registraKg: false,
    seed: 5,
  ),
  Persona(
    nome: 'Paolo',
    descrizione: 'intermedio: full body, poi Push/Pull/Legs dalla 2, PHUL 4 giorni dalla 5, ponte di 2 giorni alla 7',
    profilo: const {'sesso': 'M', 'eta': 29, 'peso_kg': 82, 'giorni': 3, 'esperienza': 'intermedio', 'obiettivo': 'ibrido'},
    settimane: 8,
    eventi: const {
      1: Evento.adatta({'metodologia': 'push_pull_legs'}),
      4: Evento.adatta({'giorni': 4, 'metodologia': 'phul'}),
      6: Evento.ponte({'giorni': 2}),
    },
    seed: 6,
  ),
  const Persona(
    nome: 'Sara',
    descrizione: 'novizia 4 giorni, due settimane di vacanza (4 e 5), poi riprende',
    profilo: {'sesso': 'F', 'eta': 33, 'peso_kg': 58, 'giorni': 4, 'esperienza': 'novizio', 'obiettivo': 'ipertrofia'},
    settimane: 12,
    vacanza: {4, 5},
    seed: 7,
  ),
  Persona(
    nome: 'Davide',
    descrizione: 'intermedio 4 giorni, due settimane ponte di fila e un infortunio alla spalla dalla 6',
    profilo: const {'sesso': 'M', 'eta': 41, 'peso_kg': 90, 'giorni': 4, 'esperienza': 'intermedio', 'obiettivo': 'ipertrofia'},
    settimane: 8,
    eventi: const {
      2: Evento.ponte({'giorni': 2}),
      3: Evento.ponte({'giorni': 3}),
      5: Evento.adatta({'infortuni': ['spalla']}),
    },
    sensibilita: 0.3,
    seed: 8,
  ),
  const Persona(
    nome: 'Chiara',
    descrizione: 'avanzata 4 giorni, salta circa una seduta su tre (settimane tra il 40 e l\'80%)',
    profilo: {'sesso': 'F', 'eta': 31, 'peso_kg': 62, 'giorni': 4, 'esperienza': 'avanzato', 'obiettivo': 'ipertrofia'},
    presenza: 0.7,
    seed: 9,
  ),
];

/// Una riga del report: com'è andata la settimana.
class Riga {
  Riga(this.settimana, this.tipo, this.sedute, this.volume, this.fatica, this.azione);
  final int settimana;
  final String tipo, sedute, fatica, azione;
  final int volume;
}

class Esito {
  final righe = <Riga>[];
  final errori = <String>[];
  final note = <String>[];
  Json? piano;
}

Esito simula(Persona per) {
  final rng = math.Random(per.seed);
  final out = Esito();
  var piano = jsonDecode(jsonEncode(generaPiano(db, per.profilo, settimane: per.settimane, seed: per.seed))) as Json;
  final livello = (piano['parametri'] as Map)['livello'] as int;
  final soglia = sogliaScarico(livello);
  final forza = <String, double>{}; // e1RM vero per esercizio
  var fatica = 0.0;
  var caricoDiFila = 0.0; // carico accumulato senza scarico (controllo)

  void errore(int w, String m) => out.errori.add('${per.nome}, settimana $w: $m');

  for (var w = 1; w <= ultimaSettimana(piano); w++) {
    final sett = calendario(piano).where((a) => a.settimana == w).toList();
    if (sett.isEmpty) {
      errore(w, 'settimana senza sedute');
      break;
    }
    final tipo = sett.first.ponte ? 'ponte' : sett.first.tipo;
    // ---- controlli sulla settimana prima di farla
    for (final a in sett) {
      for (final ex in esercizi(a.seduta)) {
        final p = prescrizione(ex, w);
        if (p.isEmpty) errore(w, '${a.nome}: ${(ex['esercizio'] as Map)['nome']} senza prescrizione');
        final serie = intero(p['serie']) ?? 0;
        if (serie < 1 || serie > 8) errore(w, '${(ex['esercizio'] as Map)['nome']}: $serie serie');
        final kg = numero(p['carico_kg']);
        final eid = (ex['esercizio'] as Map)['id'] as String;
        // il carico proposto non salta rispetto all'ultimo fatto (in e1RM: il range di ripetizioni può cambiare)
        final ultimo = _ultimoE1rm(piano, eid, w);
        final rr = (ex['ripetizioni'] as Map?) ?? const {};
        // solo nelle settimane rigenerate dall'adattamento (i piani normali sono quelli del builder)
        // (e solo la prima settimana dopo l'adattamento: più avanti i kg sono quelli pianificati allora)
        final adattata = a.blocco.containsKey('rampa') &&
            ((piano['adattamenti'] as List?) ?? const []).any((x) => (x as Map)['settimana'] == w);
        if (adattata && kg != null && kg > 0 && ultimo != null && ultimo > 0 && rr['unita'] == 'ripetizioni' && tipo != 'scarico') {
          // la stima del motore (e1RM del blocco) deve stare vicino a quanto fatto
          final stima = numero(ex['e1rm_kg']);
          if (stima != null && ex['fonte_carico'] == 'storico') {
            // non sotto l'ultima fatta, non sopra la migliore (il simulato si ferma a fine range + 4)
            final migliore = _miglioreE1rm(piano, eid, w) ?? ultimo;
            if (stima / ultimo < 0.85 || stima / migliore > 1.2) {
              if (Platform.environment['SIMULA_DEBUG'] != null) {
                print('DEBUG ${per.nome} w$w $eid e1rm_kg=$stima ultimo=$ultimo rr=${ex['ripetizioni']} p=$p blocco=${a.blocco['indice']}');
                for (final aa in calendario(piano)) {
                  for (final x in esercizi(aa.seduta)) {
                    if ((x['esercizio'] as Map)['id'] == eid && voceDiario(x, aa.settimana) != null) print('   log w${aa.settimana} ${aa.tipo} ${serieVoce(voceDiario(x, aa.settimana)!)} b${aa.blocco['indice']}');
                  }
                }
              }
              errore(w, '${(ex['esercizio'] as Map)['nome']}: e1RM stimato ${stima.toStringAsFixed(1)} contro ${ultimo.toStringAsFixed(1)} fatto');
            }
          }
          // il kg proposto può scendere solo per l'arrotondamento dell'attrezzo
          final proposto = e1rm(kg, intero(rr['min']) ?? 8, intero(p['rir']) ?? 2);
          if (proposto / ultimo < 0.8) {
            out.note.add('Settimana $w, ${(ex['esercizio'] as Map)['nome']}: $kg kg proposti, sotto quanto fatto per l\'arrotondamento per difetto al passo dell\'attrezzo.');
          }
        }
      }
    }

    // ---- la settimana fatta dall'utente
    final fatte = <int>[];
    for (var i = 0; i < sett.length; i++) {
      final a = sett[i];
      var fa = rng.nextDouble() < per.presenza;
      if (per.vacanza.contains(w)) fa = false;
      if (per.settimaneCorte.containsKey(w)) fa = i < per.settimaneCorte[w]!;
      if (!fa) {
        impostaEsito(a.seduta, w, 'saltata', data: '2026-01-01');
        continue;
      }
      fatte.add(i);
      for (final ex in esercizi(a.seduta)) {
        final p = prescrizione(ex, w);
        final kg = numero(p['carico_kg']);
        final rr = (ex['ripetizioni'] as Map?) ?? const {};
        final lo = intero(rr['min']) ?? 8, hi = intero(rr['max']) ?? lo;
        final serie = intero(p['serie']) ?? 3;
        if (!per.registraKg) continue;
        if (kg == null || kg <= 0 || rr['unita'] != 'ripetizioni') {
          registraSerie(ex, w, [for (var s = 0; s < serie; s++) {'kg': kg, 'ripetizioni': lo}], data: '2026-01-01');
          continue;
        }
        final eid = (ex['esercizio'] as Map)['id'] as String;
        final rir = intero(p['rir']) ?? 2;
        // forza vera: la prima volta quella che il piano si aspetta, ± 8%
        final f = forza.putIfAbsent(eid, () => e1rm(kg, lo, rir) * (0.92 + rng.nextDouble() * 0.16));
        final stanco = fatica > 3 ? 0.97 : 1.0;
        var rip = (30 * (f * stanco / kg - 1)).floor() - 1; // si ferma a RIR 1
        rip = rip.clamp(1, hi + 4);
        registraSerie(ex, w, [for (var s = 0; s < serie; s++) {'kg': kg, 'ripetizioni': math.max(1, rip - (s >= 2 ? 1 : 0))}],
            data: '2026-01-01');
      }
      impostaEsito(a.seduta, w, 'completata', data: '2026-01-01');
    }
    // la forza cresce se ci si allena (non nelle settimane di stallo per i principali)
    if (fatte.isNotEmpty) {
      final principali = {
        for (final a in sett)
          for (final ex in esercizi(a.seduta))
            if (ex['ruolo'] == 'principale') (ex['esercizio'] as Map)['id'] as String
      };
      forza.updateAll((eid, v) => per.stallo.contains(w) && principali.contains(eid) ? v : v * (1 + per.crescita));
    }

    final d = datiRecap(piano, w);
    final pct = d.volumePct;
    // fatica percepita
    if (tipo == 'scarico' || pct <= 60) {
      fatica = math.max(0, fatica - 2);
    } else {
      fatica += (pct / 100) * per.sensibilita + (tipo == 'ponte' ? -1 : 0);
    }
    final risposta = fatica < 1.2 ? 'fresco' : (fatica < 2.5 ? 'normale' : 'stanco');

    // controllo scarichi: il carico accumulato (settimana piena 1, al 60-85% mezza) non supera la soglia + 1
    if (tipo == 'scarico' || pct <= 60) {
      caricoDiFila = 0;
    } else if (tipo == 'ponte') {
      caricoDiFila = caricoDiFila / 2;
    } else {
      caricoDiFila += pct > 85 ? 1 : 0.5;
      if (caricoDiFila > soglia + 1) errore(w, 'carico accumulato $caricoDiFila senza scarico (soglia $soglia)');
    }

    var azione = '';
    if (w < ultimaSettimana(piano)) {
      final ev = per.eventi[w];
      final prima = piano;
      final scaricoPrima = prossimoScarico(piano, w);
      try {
        if (ev != null) {
          salvaRecap(piano, d, fatica: risposta, scelta: 'adatta');
          piano = jsonDecode(jsonEncode(adattaPiano(db, piano,
              dalla: w + 1, modifiche: ev.modifiche, soloProssima: ev.soloProssima, volumePct: volumiFatti(piano, w + 1), fatica: risposta))) as Json;
          azione = ev.soloProssima ? 'ADATTA: ponte ${ev.modifiche['giorni']} giorni' : 'ADATTA: ${ev.modifiche}';
        } else {
          salvaRecap(piano, d, fatica: risposta, scelta: 'mantieni');
          final n = riprogrammaScarico(db, piano, dalla: w + 1, volumePct: volumiFatti(piano, w + 1), fatica: risposta);
          if (n != null) {
            final nn = jsonDecode(jsonEncode(n)) as Json;
            // con lo stesso profilo gli esercizi della settimana dopo non cambiano
            final cambiati = _esercizi(nn, w + 1).difference(_esercizi(piano, w + 1));
            if (cambiati.isNotEmpty && (nn['adattamenti'] as List).last['tipo'] != 'rientro') {
              errore(w, 'lo scarico spostato ha cambiato esercizi della settimana dopo: $cambiati');
              if (Platform.environment['SIMULA_DEBUG'] != null) {
                for (final pp in [piano, nn]) {
                  print('--- ${per.nome} w${w + 1}');
                  for (final a in calendario(pp).where((a) => a.settimana == w + 1)) {
                    print('  ${a.nome}: ${[for (final ex in esercizi(a.seduta)) '${ex['chiave_slot']}/${ex['ruolo']}/${(ex['esercizio'] as Map)['id']}'].join(', ')}');
                  }
                }
              }
            }
            piano = nn;
            final dopo = prossimoScarico(piano, w);
            final tipoA = (piano['adattamenti'] as List).last['tipo'];
            azione = tipoA == 'rientro' ? 'MANTIENI: rientro, carichi -7%' : 'MANTIENI: scarico ${scaricoPrima ?? '-'} > ${dopo ?? '-'}';
          } else {
            azione = 'MANTIENI';
          }
        }
      } catch (e, st) {
        errore(w, 'adattamento fallito: $e\n$st');
        break;
      }
      _controllaPiano(per, piano, prima, w, errore);
    } else {
      azione = 'fine ciclo';
    }
    out.righe.add(Riga(w, tipo, '${d.completate}/${d.pianificate}', pct, risposta, azione));
  }

  // il ciclo successivo e il riepilogo funzionano sul piano adattato
  try {
    final r = riepilogoCiclo(db, piano);
    final prog = ((r['esercizi'] as List?) ?? const []).where((e) => (e as Map)['stato'] == 'progresso').length;
    out.note.add('Riepilogo: aderenza ${r['aderenza'] ?? (r['costanza'] as Map?)?['aderenza'] ?? '?'}, esercizi in progresso $prog.');
    final dopo = continuaPiano(db, piano, seed: per.seed);
    out.note.add('Ciclo successivo: ${(dopo['parametri'] as Map)['split_nome']}, livello ${(dopo['parametri'] as Map)['livello_nome']}.');
  } catch (e) {
    out.errori.add('${per.nome}: fine ciclo fallita: $e');
  }
  out.piano = piano;
  return out;
}

Set<String> _esercizi(Json piano, int w) => {
      for (final a in calendario(piano).where((a) => a.settimana == w))
        for (final ex in esercizi(a.seduta)) (ex['esercizio'] as Map)['id'] as String
    };

double? _miglioreE1rm(Json piano, String eid, int primaDi) {
  double? best;
  for (final a in calendario(piano)) {
    if (a.settimana >= primaDi || a.tipo == 'scarico') continue;
    for (final ex in esercizi(a.seduta)) {
      if ((ex['esercizio'] as Map)['id'] != eid) continue;
      for (final s in serieVoce(voceDiario(ex, a.settimana) ?? {})) {
        final kg = numero(s['kg']), r = intero(s['ripetizioni']);
        if (kg == null || r == null || kg <= 0) continue;
        final e = e1rm(kg, r, 1);
        if (best == null || e > best) best = e;
      }
    }
  }
  return best;
}

double? _ultimoE1rm(Json piano, String eid, int primaDi) {
  double? best;
  var sett = 0;
  for (final a in calendario(piano)) {
    if (a.settimana >= primaDi || a.tipo == 'scarico' || a.settimana < sett) continue;
    for (final ex in esercizi(a.seduta)) {
      if ((ex['esercizio'] as Map)['id'] != eid) continue;
      final v = voceDiario(ex, a.settimana);
      if (v == null) continue;
      for (final s in serieVoce(v)) {
        final kg = numero(s['kg']), r = intero(s['ripetizioni']);
        if (kg == null || r == null || kg <= 0) continue;
        final e = e1rm(kg, r, 1);
        if (a.settimana > sett) {
          sett = a.settimana;
          best = e;
        } else if (best == null || e > best) {
          best = e;
        }
      }
    }
  }
  return best;
}

void _controllaPiano(Persona per, Json piano, Json prima, int w, void Function(int, String) errore) {
  final ws = settimaneDelPiano(piano).map((x) => x.$1).toList();
  final attese = [for (var i = 1; i <= ws.length; i++) i];
  if (ws.join(',') != attese.join(',')) errore(w, 'settimane non in fila: $ws');
  if ((piano['parametri'] as Map)['settimane'] != ws.length) errore(w, 'parametri.settimane ${(piano['parametri'] as Map)['settimane']} ma ${ws.length} settimane');
  if (piano['id'] != prima['id']) errore(w, 'id del piano cambiato');
  final ids = [for (final b in blocchi(piano)) for (final s in sedute(b)) s['seduta_id']];
  if (ids.toSet().length != ids.length) errore(w, 'seduta_id doppi');
  // il diario delle settimane fatte resta
  int serieDiario(Json p) => [
        for (final a in calendario(p))
          if (a.settimana <= w)
            for (final ex in esercizi(a.seduta)) serieVoce(voceDiario(ex, a.settimana) ?? {}).length
      ].fold(0, (x, y) => x + y);
  if (serieDiario(piano) != serieDiario(prima)) errore(w, 'diario cambiato dopo l\'adattamento');
  // niente due scarichi di fila
  final t = settimaneDelPiano(piano);
  for (var i = 1; i < t.length; i++) {
    if (t[i].$2 == 'scarico' && t[i - 1].$2 == 'scarico') errore(w, 'due scarichi di fila alle settimane ${t[i - 1].$1}-${t[i].$1}');
  }
  // e niente scarico subito dopo una settimana che ha già fatto da scarico
  final pct = volumiFatti(piano, w + 1);
  final prossima = t.where((x) => x.$1 == w + 1).firstOrNull;
  if (prossima != null && prossima.$2 == 'scarico' && (pct[w] ?? 100) <= 60) {
    errore(w, 'scarico alla ${w + 1} subito dopo una settimana al ${pct[w]}%');
  }
}

String report(List<(Persona, Esito)> tutti) {
  final b = StringBuffer('# Cicli simulati\n\n');
  b.writeln('Ogni riga è una settimana: tipo previsto, sedute fatte, volume fatto, fatica detta nel recap, scelta nel recap.\n');
  for (final (p, e) in tutti) {
    b.writeln('## ${p.nome}: ${p.descrizione}\n');
    b.writeln('| Sett. | Tipo | Sedute | Volume | Fatica | Recap |');
    b.writeln('|---|---|---|---|---|---|');
    for (final r in e.righe) {
      b.writeln('| ${r.settimana} | ${r.tipo} | ${r.sedute} | ${r.volume}% | ${r.fatica} | ${r.azione} |');
    }
    b.writeln();
    for (final n in e.note) {
      b.writeln('- $n');
    }
    b.writeln(e.errori.isEmpty ? '- Controlli: tutti ok.' : '- **Problemi:**\n${e.errori.map((x) => '  - ${x.split('\n').first}').join('\n')}');
    b.writeln();
  }
  return b.toString();
}

/// Utenti a caso: livello, giorni, obiettivo, presenza, eventi a caso.
List<Persona> casuali(int n, int seme) {
  final r = math.Random(seme);
  final livelli = ['principiante', 'novizio', 'intermedio', 'avanzato'];
  final obiettivi = ['ipertrofia', 'ibrido', 'forza', 'ricomposizione', 'salute'];
  final infortuni = ['lombare', 'spalla', 'ginocchio', 'gomito', 'polso', 'anca', 'cervicale', 'caviglia'];
  return [
    for (var i = 0; i < n; i++)
      () {
        final liv = r.nextInt(4);
        final giorni = 2 + r.nextInt(liv >= 2 ? 4 : 3);
        final settimane = [4, 8, 12][r.nextInt(3)];
        final eventi = <int, Evento>{};
        for (var w = 1; w < settimane; w++) {
          final x = r.nextDouble();
          if (x < 0.08) {
            final g = 2 + r.nextInt(liv >= 2 ? 4 : 3);
            final split = splitPerGiorni(db, g);
            eventi[w] = Evento.adatta({'giorni': g, 'metodologia': r.nextBool() ? 'auto' : split[r.nextInt(split.length)]});
          } else if (x < 0.13) {
            eventi[w] = Evento.ponte({'giorni': 2 + r.nextInt(2)});
          } else if (x < 0.16) {
            eventi[w] = Evento.adatta({'infortuni': [infortuni[r.nextInt(infortuni.length)]], 'durata_seduta_min': 45 + 15 * r.nextInt(4)});
          }
        }
        final vacanza = <int>{};
        if (r.nextDouble() < 0.25 && settimane >= 8) {
          final da = 2 + r.nextInt(settimane - 4);
          vacanza.addAll([da, da + 1]);
        }
        return Persona(
          nome: 'Casuale ${i + 1}',
          descrizione: '${livelli[liv]}, $giorni giorni, $settimane settimane',
          profilo: {
            'sesso': r.nextBool() ? 'M' : 'F',
            'eta': 18 + r.nextInt(50),
            'peso_kg': 55 + r.nextInt(45),
            'giorni': giorni,
            'esperienza': livelli[liv],
            'obiettivo': obiettivi[r.nextInt(obiettivi.length)],
            'durata_seduta_min': 45 + 15 * r.nextInt(4),
          },
          settimane: settimane,
          presenza: 0.6 + r.nextDouble() * 0.4,
          crescita: r.nextDouble() * 0.015,
          sensibilita: r.nextDouble() * 1.2,
          stallo: r.nextBool() ? {for (var w = 3; w <= 12; w++) w} : const {},
          vacanza: vacanza,
          eventi: eventi,
          registraKg: r.nextDouble() > 0.1,
          seed: 100 + i,
        );
      }()
  ];
}

void main() {
  final tutti = <(Persona, Esito)>[];
  final n = int.tryParse(Platform.environment['SIMULA_N'] ?? '') ?? 30;
  for (final p in casuali(n, 2026)) {
    test('${p.nome}: ${p.descrizione}', () {
      final e = simula(p);
      if (e.errori.isNotEmpty) tutti.add((p, e));
      expect(e.errori, isEmpty, reason: e.errori.join('\n'));
    });
  }
  for (final p in persone) {
    test('${p.nome}: ${p.descrizione}', () {
      final e = simula(p);
      tutti.add((p, e));
      expect(e.errori, isEmpty, reason: e.errori.join('\n'));
    });
  }
  tearDownAll(() {
    final dest = Platform.environment['SIMULA_REPORT'];
    if (dest != null) File(dest).writeAsStringSync(report(tutti));
  });
}
