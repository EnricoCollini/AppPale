// Dati del motore (assets/motore/motore.json, esportato da
// tool/esporta_motore.py): database esercizi, catalogo di mobilità e tabelle
// di backend/generator/config.py. Porting di db.py.

import 'dart:convert';
import 'dart:math' as math;

import 'py.dart';

class DatiMotore {
  DatiMotore._(Json raw)
      : esercizi = [for (final e in raw['esercizi'] as List) _esercizio(e as Json)],
        mobilita = [for (final m in raw['mobilita'] as List) m as Json],
        config = raw['config'] as Json,
        sport = raw['sport'] as Json,
        templates = raw['templates'] as Json,
        sequenze = raw['sequenze'] as Json,
        preparazione = raw['preparazione'] as Json,
        nomiSchemi = (raw['nomi_schemi'] as Map).cast<String, String>() {
    for (final e in esercizi) {
      byId[e['id'] as String] = e;
    }
    for (final m in mobilita) {
      mobilitaById[m['id'] as String] = m;
    }
  }

  factory DatiMotore.daJson(String testo) => DatiMotore._(jsonDecode(testo) as Json);

  final List<Json> esercizi;
  final Map<String, Json> byId = {};
  final List<Json> mobilita;
  final Map<String, Json> mobilitaById = {};
  final Json config, sport, templates, sequenze, preparazione;
  final Map<String, String> nomiSchemi;

  static Json _esercizio(Json e) {
    // i contributi arrivano già calcolati dal backend (db.contributi_gruppi)
    final c = <String, double>{};
    (e['contributi'] as Map).forEach((k, v) => c[k as String] = (v as num).toDouble());
    return {...e, 'contributi': c};
  }

  Json? get(String? id) => id == null ? null : byId[id];

  List<Json> candidati(String schema, [String? distretto]) {
    var out = esercizi.where((e) => e['schema'] == schema);
    if (schema == 'isolamento' && distretto != null) {
      out = out.where((e) => e['distretto'] == distretto);
    }
    return out.toList();
  }

  List<Json> cerca({String q = '', String? schema, String? distretto}) {
    final qq = q.trim().toLowerCase();
    return [
      for (final e in esercizi)
        if ((schema == null || e['schema'] == schema) &&
            (distretto == null || e['distretto'] == distretto) &&
            (qq.isEmpty || (e['nome'] as String).toLowerCase().contains(qq) || (e['id'] as String).contains(qq)))
          e
    ];
  }

  // ------------------------------------------------------------ tabelle
  dynamic c(String nome) => config[nome];
  Map<String, dynamic> m(String nome) => config[nome] as Map<String, dynamic>;
  Set<String> insieme(String nome) => {for (final x in config[nome] as List) x as String};
  List<String> lista(String nome) => [for (final x in config[nome] as List) x as String];

  late final Map<int, String> livelli = {for (final e in m('LIVELLI').entries) int.parse(e.key): e.value as String};
  late final Map<String, int> livelloDaNome = {for (final e in livelli.entries) e.value: e.key};
  late final List<String> gruppiPrincipali = lista('GRUPPI_PRINCIPALI');
  late final List<String> gruppiInfo = lista('GRUPPI_INFO');
  late final Set<String> gruppiSuperiori = insieme('GRUPPI_SUPERIORI');
  late final Set<String> gruppiInferiori = insieme('GRUPPI_INFERIORI');
  late final Set<String> schemiCore = insieme('SCHEMI_CORE');
  late final Map<String, String> gruppoADistretto = m('GRUPPO_A_DISTRETTO').cast<String, String>();
  late final Map<String, String> distrettoAGruppo = {for (final e in gruppoADistretto.entries) e.value: e.key};
  late final Map<String, int> recuperoSec = m('RECUPERO_SEC').cast<String, int>();
  late final int secondiPerSerie = c('SECONDI_PER_SERIE') as int;
  late final int riscaldamentoMin = c('RISCALDAMENTO_MIN') as int;
  late final int tettoPerSeduta = c('TETTO_PER_SEDUTA') as int;
  late final int serieMinSlot = c('SERIE_MIN_SLOT') as int;
  late final Map<String, int> serieMaxSlot = m('SERIE_MAX_SLOT').cast<String, int>();
  int perLivello(String tabella, int livello) => (m(tabella)['$livello'] as num).toInt();
  late final Map<String, dynamic> infortuni = m('INFORTUNI');
  late final Map<String, dynamic> zone = m('ZONE');
  late final Map<String, double> rapportoE1rmPc = {for (final e in m('RAPPORTO_E1RM_PC').entries) e.key: (e.value as num).toDouble()};

  /// Regole di uno sport per il focus scelto (config.profilo_sport).
  Json profiloSport(String s, [String focus = 'bilanciato']) => (sport[s] as Json)[focus] as Json;

  // ------------------------------------------------------------ db.py
  static String attrezzoPrincipale(Map e) {
    final a = e['attrezzatura'] as List?;
    return (a == null || a.isEmpty) ? 'altro' : a.first as String;
  }

  /// Coseno tra i vettori dei contributi muscolari [ENF 5.3].
  static double similarita(Json a, Json b) {
    final va = a['contributi'] as Map<String, double>, vb = b['contributi'] as Map<String, double>;
    final keys = {...va.keys, ...vb.keys};
    var dot = 0.0;
    for (final k in keys) {
      dot += (va[k] ?? 0) * (vb[k] ?? 0);
    }
    var sa = 0.0, sb = 0.0;
    for (final v in va.values) {
      sa += v * v;
    }
    for (final v in vb.values) {
      sb += v * v;
    }
    final na = math.sqrt(sa), nb = math.sqrt(sb);
    if (na == 0 || nb == 0) return 0.0;
    return dot / (na * nb);
  }

  static Json schedaBreve(Json e) => {
        'id': e['id'],
        'nome': e['nome'],
        'attrezzatura': e['attrezzatura'] ?? [],
        'schema': e['schema'],
        'distretto': e['distretto'],
      };

  static Json schedaPiano(Json e) => {
        ...schedaBreve(e),
        'cue_tecnici': e['cue_tecnici'] ?? [],
        'controindicazioni': e['controindicazioni'] ?? [],
        'gruppi': {
          for (final x in (e['contributi'] as Map<String, double>).entries)
            if (x.value > 0) x.key: x.value
        },
      };
}
