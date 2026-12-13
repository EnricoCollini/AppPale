// Una seduta in palestra: per ogni esercizio la prescrizione, le ultime 3 serie
// ricordate con l'e1RM, e le righe kg × ripetizioni da compilare.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'main.dart';

String formattaKg(dynamic kg) {
  final v = numero(kg);
  if (v == null) return '';
  return v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');
}

String formattaData(String? iso) {
  if (iso == null || iso.length < 10) return '';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}';
}

class PaginaSeduta extends StatelessWidget {
  const PaginaSeduta({super.key, required this.stato, required this.allenamento, required this.onEsito});
  final Stato stato;
  final Allenamento allenamento;
  final VoidCallback onEsito;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: stato,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text('Settimana ${allenamento.settimana}')),
        body: SedutaView(
          stato: stato,
          allenamento: allenamento,
          onEsito: () {
            Navigator.of(context).pop();
            onEsito();
          },
        ),
      ),
    );
  }
}

class SedutaView extends StatelessWidget {
  const SedutaView({super.key, required this.stato, required this.allenamento, required this.onEsito, this.intestazione});
  final Stato stato;
  final Allenamento allenamento;
  final VoidCallback onEsito;
  final Widget? intestazione;

  void _esito(BuildContext context, String? valore) {
    impostaEsito(allenamento.seduta, allenamento.settimana, valore);
    stato.modificato(subito: true);
    final testo = switch (valore) {
      'completata' => '${allenamento.nome} completata 💪',
      'saltata' => '${allenamento.nome} segnata come saltata',
      _ => '${allenamento.nome} di nuovo da fare',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
    if (valore != null) onEsito();
  }

  @override
  Widget build(BuildContext context) {
    final a = allenamento;
    final t = Theme.of(context).textTheme;
    final esito = esitoEsplicito(a.seduta, a.settimana);
    final memoria = memoriaEsercizi(stato.piano!, primaDi: (a.settimana, intero(a.seduta['indice']) ?? 0));
    final lista = esercizi(a.seduta);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        if (intestazione != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: intestazione),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(a.nome, style: t.headlineSmall),
            Text(
              ['Settimana ${a.settimana}', if (a.tipo == 'scarico') 'scarico: carichi leggeri', if (a.seduta['durata_stimata_min'] != null) '~${a.seduta['durata_stimata_min']} min']
                  .join(' · '),
              style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            if (esito != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Chip(
                  avatar: IconaEsito(esito: esito),
                  label: Text(esito == 'completata' ? 'Completata' : 'Saltata'),
                ),
              ),
          ]),
        ),
        for (final ex in lista)
          SchedaEsercizio(
            key: ValueKey('${a.chiave}/${ex['slot_id']}'),
            esercizio: ex,
            settimana: a.settimana,
            memoria: memoria[(ex['esercizio'] as Map)['id'].toString()],
            onModificato: stato.modificato,
          ),
        const SizedBox(height: 8),
        if (esitoEsplicito(a.seduta, a.settimana) == null) ...[
          FilledButton.icon(
            onPressed: () => _esito(context, 'completata'),
            icon: const Icon(Icons.check),
            label: const Text('Seduta completata'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _esito(context, 'saltata'),
            icon: const Icon(Icons.skip_next),
            label: const Text('Salta questa seduta'),
          ),
        ] else
          OutlinedButton.icon(
            onPressed: () => _esito(context, null),
            icon: const Icon(Icons.undo),
            label: const Text('Riapri la seduta'),
          ),
      ],
    );
  }
}

class _Riga {
  _Riga(String kg, String rip)
      : kg = TextEditingController(text: kg),
        rip = TextEditingController(text: rip);
  final TextEditingController kg, rip;
  void dispose() {
    kg.dispose();
    rip.dispose();
  }
}

class SchedaEsercizio extends StatefulWidget {
  const SchedaEsercizio({super.key, required this.esercizio, required this.settimana, required this.memoria, required this.onModificato});
  final Json esercizio;
  final int settimana;
  final Memoria? memoria;
  final VoidCallback onModificato;

  @override
  State<SchedaEsercizio> createState() => _SchedaEsercizioState();
}

class _SchedaEsercizioState extends State<SchedaEsercizio> {
  final righe = <_Riga>[];

  Json get ex => widget.esercizio;
  Json get pres => prescrizione(ex, widget.settimana);

  @override
  void initState() {
    super.initState();
    final voce = voceDiario(ex, widget.settimana);
    final fatte = voce == null ? <Json>[] : serieVoce(voce);
    final n = fatte.isNotEmpty ? fatte.length : (intero(pres['serie']) ?? 3);
    for (var i = 0; i < n; i++) {
      final s = i < fatte.length ? fatte[i] : null;
      righe.add(_Riga(formattaKg(s?['kg']), s?['ripetizioni']?.toString() ?? ''));
    }
  }

  @override
  void dispose() {
    for (final r in righe) {
      r.dispose();
    }
    super.dispose();
  }

  /// Le serie con le ripetizioni scritte; un kg vuoto prende quello della serie prima.
  void _salva() {
    final serie = <Json>[];
    double? ultimoKg;
    for (final r in righe) {
      final kg = numero(r.kg.text.trim());
      if (kg != null) ultimoKg = kg;
      final rip = intero(r.rip.text.trim());
      if (rip == null) continue;
      serie.add({'kg': kg ?? ultimoKg, 'ripetizioni': rip});
    }
    registraSerie(ex, widget.settimana, serie);
    widget.onModificato();
  }

  /// Kg suggerito per il placeholder: quello della serie sopra, poi l'ultimo usato, poi quello del piano.
  String _suggerimentoKg(int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (righe[j].kg.text.trim().isNotEmpty) return righe[j].kg.text.trim();
    }
    final ultime = widget.memoria?.ultimeSerie ?? const [];
    final daMemoria = ultime.isNotEmpty ? formattaKg(ultime.last['kg']) : '';
    if (daMemoria.isNotEmpty) return daMemoria;
    final pianificato = formattaKg(pres['carico_kg']);
    return pianificato.isNotEmpty ? pianificato : 'kg';
  }

  String _suggerimentoRip(int i) {
    final schema = pres['schema_ripetizioni'] ?? ex['schema_ripetizioni'];
    if (schema is List && i < schema.length) return schema[i].toString();
    final rr = (pres['ripetizioni'] ?? ex['ripetizioni']) as Map? ?? {};
    return rr['min'] == null ? 'rip' : (rr['min'] == rr['max'] ? '${rr['min']}' : '${rr['min']}-${rr['max']}');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final e = ex['esercizio'] as Map;
    final u = unita(ex);
    final etichettaRip = u == 'secondi' ? 'sec' : (u == 'metri' ? 'm' : 'rip');
    final kgPiano = formattaKg(pres['carico_kg']);
    final mem = widget.memoria;
    final cue = (e['cue_tecnici'] as List?)?.cast<Object>() ?? const [];
    final alternative = [for (final a in (ex['alternative'] as List? ?? [])) (a as Map)['nome'].toString()];

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(e['nome'].toString(), style: t.titleMedium)),
            if (cue.isNotEmpty || alternative.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Tecnica e alternative',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  builder: (_) => SafeArea(
                    child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
                      Text(e['nome'].toString(), style: t.titleMedium),
                      for (final c in cue) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $c')),
                      if (alternative.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Macchina occupata? Alternative', style: t.titleSmall),
                        for (final a in alternative) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $a')),
                      ],
                    ]),
                  ),
                ),
              ),
          ]),
          Text(
            [testoPrescrizione(ex, widget.settimana), if (kgPiano.isNotEmpty) '$kgPiano kg suggeriti', if (ex['recupero_sec'] != null) 'rec. ${ex['recupero_sec']}"']
                .join(' · '),
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (mem != null && mem.ultimeSerie.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(Icons.history, size: 18, color: cs.onSecondaryContainer),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Ultime: ${mem.ultimeSerie.map((s) => formattaKg(s['kg']).isEmpty ? '${s['ripetizioni']}' : '${formattaKg(s['kg'])}×${s['ripetizioni']}').join('  ')}'
                    '${mem.data != null ? '  (${formattaData(mem.data)})' : ''}',
                    style: t.bodyMedium?.copyWith(color: cs.onSecondaryContainer),
                  ),
                ),
                if (mem.e1rmKg != null)
                  Text('1RM ~${formattaKg(mem.e1rmKg)}', style: t.labelLarge?.copyWith(color: cs.onSecondaryContainer)),
              ]),
            ),
          const SizedBox(height: 6),
          for (var i = 0; i < righe.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 30, child: Text('S${i + 1}', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant))),
                Expanded(
                  child: _Campo(controller: righe[i].kg, hint: _suggerimentoKg(i), suffisso: 'kg', decimali: true, onChanged: (_) {
                    _salva();
                    setState(() {}); // aggiorna i suggerimenti delle righe sotto
                  }),
                ),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
                Expanded(child: _Campo(controller: righe[i].rip, hint: _suggerimentoRip(i), suffisso: etichettaRip, onChanged: (_) => _salva())),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Togli la serie',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: righe.length <= 1
                      ? null
                      : () => setState(() {
                            righe.removeAt(i).dispose();
                            _salva();
                          }),
                ),
              ]),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => righe.add(_Riga('', ''))),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Serie'),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Campo extends StatelessWidget {
  const _Campo({required this.controller, required this.hint, required this.suffisso, required this.onChanged, this.decimali = false});
  final TextEditingController controller;
  final String hint, suffisso;
  final bool decimali;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimali),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(decimali ? r'[0-9.,]' : r'[0-9]'))],
      textAlign: TextAlign.center,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        suffixText: suffisso,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      ),
      onChanged: onChanged,
    );
  }
}
