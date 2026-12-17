// Riepilogo di una seduta fatta: esercizi e serie, totali, record, muscoli,
// pattern di movimento e testo da condividere. Legge solo il diario del piano.

import 'diario.dart';

class EsercizioFatto {
  EsercizioFatto(this.id, this.nome, this.schema, this.distretto, this.gruppi, this.serie, this.unita, this.record, this.e1rm);
  final String id, nome, schema, unita;
  final String? distretto;
  final Map<String, double> gruppi;
  final List<Json> serie;
  final bool record; // e1RM sopra quello registrato prima di questa seduta
  final double? e1rm;

  double get tonnellaggio {
    var t = 0.0;
    for (final s in serie) {
      final kg = numero(s['kg']) ?? 0, r = numero(s['ripetizioni']) ?? 0;
      if (kg > 0 && r > 0 && unita == 'ripetizioni') t += kg * r;
    }
    return t;
  }
}

class Sessione {
  Sessione(this.nome, this.settimana, this.data, this.esercizi);
  final String nome;
  final int settimana;
  final String? data;
  final List<EsercizioFatto> esercizi;

  int get serie => esercizi.fold(0, (a, e) => a + e.serie.length);
  int get ripetizioni => esercizi.fold(0, (a, e) => a + (e.unita == 'ripetizioni' ? e.serie.fold(0, (b, s) => b + (intero(s['ripetizioni']) ?? 0)) : 0));
  double get tonnellaggio => esercizi.fold(0.0, (a, e) => a + e.tonnellaggio);
  List<EsercizioFatto> get record => esercizi.where((e) => e.record).toList();

  /// Serie per gruppo muscolare (muscolo principale 1, secondario 0,5).
  Map<String, double> get seriePerGruppo {
    final out = <String, double>{};
    for (final e in esercizi) {
      for (final g in e.gruppi.entries) {
        out[g.key] = (out[g.key] ?? 0) + g.value * e.serie.length;
      }
    }
    return out;
  }

  /// Pattern di movimento coperti, nell'ordine dei fondamentali.
  List<String> get pattern {
    final visti = <String>{};
    for (final e in esercizi) {
      visti.add(patternDi(e.schema));
    }
    return [for (final p in ordinePattern) if (visti.contains(p)) p];
  }

  List<String> get patternMancanti => [for (final p in fondamentali) if (!pattern.contains(p)) p];
}

/// I fondamentali (i "7 movimenti"), poi core e isolamenti.
const fondamentali = ['Squat', 'Hip hinge', 'Affondi', 'Spinta orizzontale', 'Spinta verticale', 'Tirata orizzontale', 'Tirata verticale'];
const ordinePattern = [...fondamentali, 'Core', 'Trasporti', 'Isolamento'];

String patternDi(String schema) => switch (schema) {
      'squat' => 'Squat',
      'hinge' => 'Hip hinge',
      'lunge' => 'Affondi',
      'push_orizzontale' => 'Spinta orizzontale',
      'push_verticale' => 'Spinta verticale',
      'pull_orizzontale' => 'Tirata orizzontale',
      'pull_verticale' => 'Tirata verticale',
      'carry' => 'Trasporti',
      'anti_extension' || 'anti_rotation' || 'anti_lateral_flexion' || 'rotation' => 'Core',
      _ => 'Isolamento',
    };

/// La seduta come è stata fatta: per ogni esercizio l'esercizio fatto davvero
/// (anche se cambiato "solo oggi") e le serie registrate.
Sessione sessioneDi(Json piano, Allenamento a) {
  final prima = memoriaEsercizi(piano, primaDi: (a.settimana, intero(a.seduta['indice']) ?? 0));
  final out = <EsercizioFatto>[];
  String? data = esitoData(a.seduta, a.settimana);
  for (final ex in esercizi(a.seduta)) {
    final v = voceDiario(ex, a.settimana);
    final serie = v == null ? <Json>[] : serieVoce(v);
    if (serie.isEmpty) continue;
    data ??= v?['data']?.toString();
    final e = esercizioFatto(ex, a.settimana);
    final id = e['id'].toString();
    final best = migliorE1rm(serie);
    final precedente = prima[id]?.e1rmKg;
    out.add(EsercizioFatto(
      id,
      e['nome']?.toString() ?? id,
      (e['schema'] ?? ex['schema'] ?? '').toString(),
      (e['distretto'] ?? ex['distretto'])?.toString(),
      {for (final g in ((e['gruppi'] as Map?) ?? {}).entries) g.key.toString(): numero(g.value) ?? 0},
      serie,
      unita(ex),
      best != null && precedente != null && arrotonda1(best) > precedente,
      best == null ? null : arrotonda1(best),
    ));
  }
  return Sessione(a.nome, a.settimana, data, out);
}

String? esitoData(Json seduta, int settimana) {
  for (final e in (seduta['esiti'] as List? ?? [])) {
    if (intero(e['settimana']) == settimana && e['data'] != null && e['data'].toString().isNotEmpty) return e['data'].toString();
  }
  return null;
}

String dataLeggibile(String? iso) {
  if (iso == null || iso.length < 10) return '';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
}

String _kg(dynamic v) {
  final n = numero(v);
  if (n == null) return '';
  return (n == n.roundToDouble() ? n.toInt().toString() : n.toString()).replaceAll('.', ',');
}

String tonnellate(double kg) => (kg / 1000).toStringAsFixed(1).replaceAll('.', ',');

/// La seduta come testo: esercizio per esercizio, serie per serie, poi totali,
/// pattern di movimento e muscoli.
String testoSessione(Sessione s) {
  final righe = <String>[
    'PALEAPP · ${s.nome} · Settimana ${s.settimana}${s.data != null ? ' · ${dataLeggibile(s.data)}' : ''}',
    '',
  ];
  for (final e in s.esercizi) {
    final u = e.unita == 'secondi' ? 's' : (e.unita == 'metri' ? 'm' : 'reps');
    final serie = e.serie.map((x) {
      final kg = _kg(x['kg']);
      return kg.isEmpty ? '${x['ripetizioni']} $u' : '$kg kg ${x['ripetizioni']} $u';
    }).join(', ');
    righe.add('${e.nome} ${e.serie.length} serie ($serie)${e.record ? ' ★ record' : ''}');
  }
  righe.add('');
  righe.add('Totale: ${s.serie} serie, ${s.ripetizioni} ripetizioni, ${tonnellate(s.tonnellaggio)} t sollevate');
  if (s.pattern.isNotEmpty) righe.add('Pattern di movimento: ${s.pattern.join(', ')}');
  if (s.patternMancanti.isNotEmpty) righe.add('Fondamentali non coperti oggi: ${s.patternMancanti.join(', ')}');
  final gruppi = s.seriePerGruppo.entries.where((g) => g.value >= 1).toList()..sort((a, b) => b.value.compareTo(a.value));
  if (gruppi.isNotEmpty) {
    righe.add('Muscoli (serie): ${gruppi.map((g) => '${etichetteGruppi[g.key] ?? g.key} ${_kg(g.value)}').join(', ')}');
  }
  return righe.join('\n');
}

/// Cose pesanti per dire quanto hai sollevato (kg ciascuna, indicativi).
const equivalenze = <(double, String, String, String)>[
  (4, 'gatto', 'gatti', '🐈'),
  (6, 'anguria', 'angurie', '🍉'),
  (9, 'bici da corsa', 'bici da corsa', '🚲'),
  (12, 'pneumatico', 'pneumatici', '🛞'),
  (18, 'monopattino elettrico', 'monopattini elettrici', '🛴'),
  (25, 'fusto di birra', 'fusti di birra', '🍺'),
  (30, 'labrador', 'labrador', '🐕'),
  (45, 'canguro', 'canguri', '🦘'),
  (70, 'lavatrice', 'lavatrici', '🧺'),
  (100, 'panda gigante', 'panda giganti', '🐼'),
  (115, 'scooter', 'scooter', '🛵'),
  (160, 'gorilla', 'gorilla', '🦍'),
  (190, 'leone', 'leoni', '🦁'),
  (250, 'pianoforte', 'pianoforti', '🎹'),
  (300, 'tigre siberiana', 'tigri siberiane', '🐅'),
  (380, 'moto da turismo', 'moto da turismo', '🏍️'),
  (450, 'orso polare', 'orsi polari', '🐻‍❄️'),
  (520, 'cavallo', 'cavalli', '🐎'),
  (600, 'cammello', 'cammelli', '🐫'),
  (700, 'mucca', 'mucche', '🐄'),
  (800, 'bisonte', 'bisonti', '🦬'),
  (900, 'Fiat 500', 'Fiat 500', '🚗'),
  (1000, 'coccodrillo marino', 'coccodrilli marini', '🐊'),
  (1100, 'squalo bianco', 'squali bianchi', '🦈'),
  (1200, 'giraffa', 'giraffe', '🦒'),
  (1400, 'beluga', 'beluga', '🐳'),
  (1600, 'station wagon', 'station wagon', '🚘'),
  (1800, 'ippopotamo', 'ippopotami', '🦛'),
  (2200, 'SUV', 'SUV', '🚙'),
  (2400, 'rinoceronte', 'rinoceronti', '🦏'),
  (2700, 'Hummer', 'Hummer', '🚙'),
  (3000, 'furgone', 'furgoni', '🚐'),
  (3250, 'pick-up americano', 'pick-up americani', '🛻'),
  (3500, 'orca', 'orche', '🐬'),
  (3750, 'limousine', 'limousine', '🚘'),
  (4000, 'ambulanza', 'ambulanze', '🚑'),
  (4250, 'trattore', 'trattori', '🚜'),
  (4500, 'elefante asiatico', 'elefanti asiatici', '🐘'),
  (4750, 'camper', 'camper', '🚐'),
  (5000, 'miniescavatore', 'miniescavatori', '🏗️'),
  (5250, 'elicottero', 'elicotteri', '🚁'),
  (5500, 'stegosauro', 'stegosauri', '🦕'),
  (5750, 'squalo elefante', 'squali elefante', '🦈'),
  (6000, 'elefante africano', 'elefanti africani', '🐘'),
  (6250, 'mammut', 'mammut', '🦣'),
  (6500, 'barca a vela da 12 m', 'barche a vela da 12 m', '⛵'),
  (6750, 'triceratopo', 'triceratopi', '🦕'),
  (7000, 'carro attrezzi', 'carri attrezzi', '🚚'),
  (7250, 'scuolabus', 'scuolabus', '🚌'),
  (7500, 'anchilosauro', 'anchilosauri', '🦕'),
  (7750, 'orca gigante', 'orche giganti', '🐬'),
  (8000, 'T-Rex', 'T-Rex', '🦖'),
  (8500, 'spazzaneve', 'spazzaneve', '🚜'),
  (9000, 'spinosauro', 'spinosauri', '🦖'),
  (9500, 'yacht a motore', 'yacht a motore', '🛥️'),
  (10000, 'elicottero Chinook', 'elicotteri Chinook', '🚁'),
  (11000, 'camion dei pompieri', 'camion dei pompieri', '🚒'),
  (11500, 'betoniera', 'betoniere', '🚚'),
  (12000, 'autobus', 'autobus', '🚌'),
  (12500, 'jet privato', 'jet privati', '🛩️'),
  (13000, 'escavatore', 'escavatori', '🏗️'),
  (13700, 'campana del Big Ben', 'campane del Big Ben', '🔔'),
  (14500, 'tram storico', 'tram storici', '🚋'),
  (15000, 'camion della spazzatura', 'camion della spazzatura', '🚛'),
  (15500, 'mosasauro', 'mosasauri', '🐉'),
  (16000, 'pullman gran turismo', 'pullman gran turismo', '🚍'),
  (17000, 'squalo balena', 'squali balena', '🦈'),
  (18000, 'vagone merci', 'vagoni merci', '🚃'),
  (20000, 'bulldozer', 'bulldozer', '🚜'),
  (25000, 'balena grigia', 'balene grigie', '🐋'),
  (30000, 'megattera', 'megattere', '🐋'),
  (40000, 'TIR carico', 'TIR carichi', '🚛'),
  (50000, 'megalodonte', 'megalodonti', '🦈'),
  (60000, 'carro armato', 'carri armati', '🛡️'),
  (70000, 'argentinosauro', 'argentinosauri', '🦕'),
  (100000, 'locomotiva', 'locomotive', '🚂'),
  (150000, 'balenottera azzurra', 'balenottere azzurre', '🐳'),
  (400000, 'Boeing 747', 'Boeing 747', '✈️'),
];

/// L'equivalenza più grossa che ci sta almeno una volta: (quante, nome, emoji).
(double, String, String) equivalenza(double kg) {
  var scelta = equivalenze.first;
  for (final e in equivalenze) {
    if (kg >= e.$1) scelta = e;
  }
  final n = kg / scelta.$1;
  return (n, (n >= 0.95 && n < 1.05) ? scelta.$2 : scelta.$3, scelta.$4);
}

String quante(double n) => n >= 10 ? n.round().toString() : n.toStringAsFixed(1).replaceAll('.', ',');
