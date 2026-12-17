// Riepilogo di un ciclo (concluso o interrotto) prima di generare il
// successivo. Porting di riepilogo.py.

import 'continuazione.dart';
import 'dati.dart';
import 'diario_motore.dart';
import 'py.dart';

const statiOrdine = {'progresso': 0, 'stallo': 1, 'regressione': 2, 'dati_insufficienti': 3, 'non_eseguito': 4};

Json riepilogoCiclo(DatiMotore db, Json piano) {
  final totSett = (piano['parametri'] as Map)['settimane'] as int;
  final raggiunta = settimanaRaggiunta(piano);
  final completo = raggiunta >= totSett;
  final int? limite = (completo || raggiunta == 0) ? null : raggiunta;
  final esito = analizzaLog(db, piano, limite);

  final perSettimana = <Json>[];
  final sostituzioni = <String, (String, String, int)>{};
  var tonnTot = 0.0;
  for (final blocco in piano['blocchi'] as List) {
    for (final w in (blocco as Map)['settimane'] as List) {
      final n = (w as Map)['settimana'] as int;
      var fatte = 0, saltate = 0;
      var tonn = 0.0;
      for (final s in blocco['sedute'] as List) {
        final stato = esitoSeduta(s as Map, n);
        if (stato == 'completata') fatte++;
        if (stato == 'saltata') saltate++;
        for (final ex in s['esercizi'] as List) {
          for (final voce in ((ex as Map)['log'] as List?) ?? const []) {
            if ((voce as Map)['settimana'] != n) continue;
            for (final x in serieVoce(voce)) {
              final kg = x['kg'] is num ? (x['kg'] as num).toDouble() : double.tryParse('${x['kg'] ?? 0}');
              final r = x['ripetizioni'] is num ? (x['ripetizioni'] as num).toInt() : int.tryParse('${x['ripetizioni'] ?? 0}');
              if (kg != null && r != null) tonn += kg * r;
            }
            final fatto = voce['esercizio_id'] as String?;
            final pianificato = (ex['esercizio'] as Map)['id'];
            if (vero(fatto) && fatto != pianificato) {
              final a = (ex['esercizio'] as Map)['nome'] as String;
              final b = (db.get(fatto)?['nome'] ?? fatto) as String;
              final k = '$a\u0000$b';
              final prec = sostituzioni[k];
              sostituzioni[k] = (a, b, (prec?.$3 ?? 0) + 1);
            }
          }
        }
      }
      tonnTot += tonn;
      perSettimana.add({
        'settimana': n,
        'tipo': w['tipo'],
        'pianificate': (blocco['sedute'] as List).length,
        'completate': fatte,
        'saltate': saltate,
        'tonnellaggio_kg': pyRoundInt(tonn),
        'percorsa': n <= raggiunta,
      });
    }
  }

  final percorse = [for (final w in perSettimana) if (w['percorsa'] == true) w];
  final giorniPar = (piano['parametri'] as Map)['giorni_pesi'];
  final giorni = vero(giorniPar) ? giorniPar as int : (percorse.isNotEmpty ? percorse.first['pianificate'] as int : null);
  double? media;
  if (percorse.isNotEmpty) {
    var tot = 0;
    for (final w in percorse) {
      tot += w['completate'] as int;
    }
    media = pyRound(tot / percorse.length, 1);
  }

  final suggerimenti = <String>[];
  int? giorniSuggeriti;
  if (media != null && vero(giorni) && media <= giorni! - 1) {
    final r = pyRoundInt(media);
    giorniSuggeriti = r > 2 ? r : 2;
    suggerimenti.add('Hai fatto in media ${formatG(media)} sedute a settimana su $giorni programmate: '
        'con $giorniSuggeriti giorni il piano ti starà più comodo e il volume per seduta si adatta.');
  }
  if (raggiunta == 0) {
    suggerimenti.add('Il diario è vuoto: il ciclo successivo assume che sia andato come pianificato.');
  } else if (!completo) {
    suggerimenti.add('Sei arrivato alla settimana $raggiunta di $totSett: il nuovo piano parte da qui, con i carichi e gli esercizi registrati.');
  }

  final es = (esito['esercizi'] as Map<String, Json>).values;
  final esercizi = ordinata<Json>(
    es.where((v) => v['stato'] != 'non_eseguito'),
    (v) => [statiOrdine[v['stato']] ?? 9, -((v['variazione_pct'] as num?) ?? 0)],
  );
  final profilo = {for (final e in ((piano['profilo'] as Map?) ?? const {}).entries) if (e.key != 'derivati') e.key: e.value};
  final sost = ordinata<(String, String, int)>(sostituzioni.values, (x) => -x.$3);
  return {
    'settimane_piano': totSett,
    'settimana_raggiunta': raggiunta,
    'completo': completo,
    'fino_a_settimana': limite,
    'giorni_programmati': giorni,
    'media_sedute_settimana': media,
    'giorni_suggeriti': giorniSuggeriti,
    'sedute_completate': esito['sedute_eseguite'],
    'sedute_pianificate': esito['sedute_pianificate'],
    'aderenza': esito['aderenza'],
    'tonnellaggio_kg': pyRoundInt(tonnTot),
    'per_settimana': perSettimana,
    'esercizi': [
      for (final v in esercizi)
        {for (final k in const ['id', 'nome', 'ruolo', 'stato', 'variazione_pct', 'e1rm_finale', 'sedute_registrate']) k: v[k]}
    ],
    'non_graditi': [for (final v in es) if (v['gradimento'] == 'non_mi_piace') v['nome'] as String]..sort(),
    'sostituzioni': [for (final x in sost) {'pianificato': x.$1, 'fatto': x.$2, 'volte': x.$3}],
    'suggerimenti': suggerimenti,
    'profilo': profilo,
    'livello': (piano['parametri'] as Map)['livello_nome'],
  };
}
