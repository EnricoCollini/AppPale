// "Adatta il piano": stesso piano rigenerato dalla prossima settimana, con il
// motore sul telefono. Da qui in avanti (giorni, durata, split, infortuni,
// esercizi da cambiare) oppure solo la prossima settimana (settimana ponte).
// Prima di confermare si vede l'anteprima della settimana; si può annullare.

import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'mascotte.dart';
import 'motore/motore.dart';
import 'nuovo_ciclo.dart' show SceltaFatica, copia;
import 'recap.dart';
import 'tema.dart';

class PaginaAdatta extends StatefulWidget {
  const PaginaAdatta({super.key, required this.piano, required this.dalla, required this.onAdattato, this.fatica});
  final Json piano;

  /// Prima settimana che cambia.
  final int dalla;
  final String? fatica;
  final Future<void> Function(Json nuovo) onAdattato;

  @override
  State<PaginaAdatta> createState() => _PaginaAdattaState();
}

class _PaginaAdattaState extends State<PaginaAdatta> {
  Motore? motore;
  late final Json profilo = {...((widget.piano['profilo'] as Map?) ?? {}).cast<String, dynamic>()};
  late int giorni = intero(profilo['giorni']) ?? 3;
  late int durata = intero(profilo['durata_seduta_min']) ?? 60;
  late String metodologia = profilo['metodologia']?.toString() ?? 'auto';
  late Set<String> infortuni = {...((profilo['infortuni'] as List?) ?? const []).map((e) => e.toString())};
  final Set<String> daCambiare = {};
  bool soloProssima = false;
  late String? fatica = widget.fatica;
  Json? anteprima;
  String? errore;
  bool lavoro = false;

  int get livello => intero((widget.piano['parametri'] as Map?)?['livello']) ?? 1;

  @override
  void initState() {
    super.initState();
    Motore.carica().then((m) {
      if (!mounted) return;
      motore = m;
      ricalcola();
    });
  }

  Map<String, dynamic> get modifiche {
    if (soloProssima) return {'giorni': giorni.clamp(2, 3), 'durata_seduta_min': durata};
    final esclusi = {...((profilo['esercizi_esclusi'] as List?) ?? const []).map((e) => e.toString()), ...daCambiare};
    return {
      'giorni': giorni,
      'durata_seduta_min': durata,
      'metodologia': metodologia,
      'infortuni': infortuni.toList()..sort(),
      'esercizi_esclusi': esclusi.toList()..sort(),
    };
  }

  void ricalcola() {
    final m = motore;
    if (m == null) return;
    setState(() {
      try {
        anteprima = m.adatta(copia(widget.piano),
            dalla: widget.dalla,
            modifiche: modifiche,
            soloProssima: soloProssima,
            volumePct: volumiFatti(widget.piano, widget.dalla),
            fatica: fatica);
        errore = null;
      } catch (e) {
        anteprima = null;
        errore = e.toString();
      }
    });
  }

  void cambia(VoidCallback f) {
    f();
    ricalcola();
  }

  Future<void> conferma() async {
    final nuovo = anteprima;
    if (nuovo == null) return;
    setState(() => lavoro = true);
    await widget.onAdattato(nuovo);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final m = motore;
    return Scaffold(
      appBar: AppBar(title: const Text('ADATTA IL PIANO')),
      body: m == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              PaleDice(
                testo: 'Cambiamo dalla settimana ${widget.dalla}: tengo i carichi del diario, '
                    'gli esercizi principali e il punto del ciclo in cui sei.',
              ),
              const SizedBox(height: 16),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('DA QUI IN AVANTI')),
                  ButtonSegment(value: true, label: Text('SOLO 1 SETTIMANA')),
                ],
                selected: {soloProssima},
                showSelectedIcon: false,
                onSelectionChanged: (s) => cambia(() {
                  soloProssima = s.first;
                  giorni = soloProssima ? 2 : (intero(profilo['giorni']) ?? 3);
                }),
              ),
              const SizedBox(height: 6),
              Text(
                soloProssima
                    ? 'Una settimana ponte con poche sedute full body a volume di mantenimento, poi il piano riprende da dove era.'
                    : 'Il piano resta lo stesso: cambiano le sedute dalla settimana ${widget.dalla} alla fine.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              _sceltaGiorni(m),
              _contatore('MINUTI PER SEDUTA', '$durata min', () => cambia(() => durata = (durata - 15).clamp(30, 150)),
                  () => cambia(() => durata = (durata + 15).clamp(30, 150))),
              if (!soloProssima) ...[
                const SizedBox(height: 8),
                _sceltaSplit(m),
                const SizedBox(height: 12),
                _infortuni(m),
                _eserciziDaCambiare(),
              ],
              const SizedBox(height: 12),
              Text('COME TI SENTI?', style: Arcade.titolo(8, color: Arcade.muted)),
              const SizedBox(height: 6),
              SceltaFatica(valore: fatica, onChanged: (f) => cambia(() => fatica = f)),
              const SizedBox(height: 16),
              if (errore != null) Riquadro(accento: Arcade.rosso, child: Text('Non riesco ad adattare il piano: $errore')),
              if (anteprima != null) _anteprima(context, anteprima!),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: lavoro || anteprima == null ? null : conferma,
                child: Text(lavoro ? 'SALVO…' : 'CONFERMA ▶'),
              ),
              const SizedBox(height: 8),
              Text(
                'Le settimane già fatte e il diario restano come sono. Puoi annullare dal menu finché non registri una seduta nuova.',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ]),
    );
  }

  Widget _sceltaGiorni(Motore m) {
    final scelte = soloProssima ? [2, 3] : [for (var g = 2; g <= 6; g++) g];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: 92, child: Text('GIORNI', style: Arcade.titolo(8, color: Arcade.muted))),
        for (final g in scelte)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text('$g', style: TextStyle(color: giorni == g ? Arcade.inchiostro : Arcade.testo, fontWeight: FontWeight.w700)),
                selected: giorni == g,
                onSelected: (_) => cambia(() {
                  giorni = g;
                  final gp = g < m.giorniMassimi(livello) ? g : m.giorniMassimi(livello);
                  if (metodologia != 'auto' && !splitPerGiorni(m.db, gp).contains(metodologia)) metodologia = 'auto';
                }),
              ),
            ),
          ),
        if (soloProssima) const Spacer(flex: 3),
      ]),
    );
  }

  Widget _sceltaSplit(Motore m) {
    final gp = giorni < m.giorniMassimi(livello) ? giorni : m.giorniMassimi(livello);
    return DropdownButtonFormField<String>(
      key: ValueKey('split-$gp'),
      initialValue: metodologia,
      decoration: const InputDecoration(labelText: 'Metodologia (split)'),
      items: [
        const DropdownMenuItem(value: 'auto', child: Text('Lo sceglie Pale')),
        for (final s in splitPerGiorni(m.db, gp)) DropdownMenuItem(value: s, child: Text(m.split[s]!)),
      ],
      onChanged: (v) => cambia(() => metodologia = v ?? 'auto'),
    );
  }

  Widget _contatore(String etichetta, String valore, VoidCallback meno, VoidCallback piu) => Riquadro(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        margin: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(etichetta, style: Arcade.titolo(8, color: Arcade.muted))),
          IconButton(onPressed: meno, icon: const Icon(Icons.remove), tooltip: 'Meno'),
          SizedBox(width: 90, child: Text(valore, textAlign: TextAlign.center, style: Arcade.titolo(10, color: Arcade.testo))),
          IconButton(onPressed: piu, icon: const Icon(Icons.add), tooltip: 'Più'),
        ]),
      );

  Widget _infortuni(Motore m) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('INFORTUNI${infortuni.isEmpty ? '' : ' (${infortuni.length})'}', style: Arcade.titolo(8, color: Arcade.muted)),
          subtitle: const Text('Nuovi o passati: tolgo o rimetto gli esercizi a rischio.'),
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in m.infortuni.entries)
                FilterChip(
                  showCheckmark: false,
                  label: Text(e.value, style: TextStyle(color: infortuni.contains(e.key) ? Arcade.inchiostro : Arcade.testo)),
                  selected: infortuni.contains(e.key),
                  onSelected: (v) => cambia(() => v ? infortuni.add(e.key) : infortuni.remove(e.key)),
                ),
            ]),
          ],
        ),
      );

  /// Esercizi della prossima settimana da togliere (non piacciono, manca l'attrezzo).
  Widget _eserciziDaCambiare() {
    final nomi = <String, String>{};
    for (final a in calendario(widget.piano).where((a) => a.settimana == widget.dalla)) {
      for (final ex in esercizi(a.seduta)) {
        final e = ex['esercizio'] as Map;
        nomi[e['id'].toString()] = e['nome'].toString();
      }
    }
    if (nomi.isEmpty) return const SizedBox.shrink();
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('ESERCIZI DA CAMBIARE${daCambiare.isEmpty ? '' : ' (${daCambiare.length})'}', style: Arcade.titolo(8, color: Arcade.muted)),
        subtitle: const Text('Non ti piacciono o manca l\'attrezzo: li tolgo dal piano.'),
        children: [
          for (final e in nomi.entries)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: daCambiare.contains(e.key),
              title: Text(e.value),
              onChanged: (v) => cambia(() => v == true ? daCambiare.add(e.key) : daCambiare.remove(e.key)),
            ),
        ],
      ),
    );
  }

  Widget _anteprima(BuildContext context, Json nuovo) {
    final w = widget.dalla;
    final sedute = calendario(nuovo).where((a) => a.settimana == w).toList();
    final prima = seriePerGruppo(widget.piano, w), dopo = seriePerGruppo(nuovo, w);
    double tot(Map<String, ({double pianificate, double fatte})> m) => m.values.fold(0.0, (a, v) => a + v.pianificate);
    final totPrima = tot(prima), totDopo = tot(dopo);
    final calo = totPrima > 0 ? ((1 - totDopo / totPrima) * 100).round() : 0;
    final adattamenti = (nuovo['adattamenti'] as List?) ?? const [];
    final ultimo = adattamenti.isNotEmpty ? adattamenti.last as Map : const {};
    final scarico = intero(ultimo['scarico_settimana']);
    final split = (nuovo['parametri'] as Map)['split'];
    // cambi di split nelle ultime tre settimane (avviso: progressi più difficili da misurare)
    final cambiRecenti = adattamenti.where((a) {
      final am = a as Map;
      return am['tipo'] == 'adatta' && (intero(am['settimana']) ?? 0) > w - 3;
    }).toList();
    final splitCambiati = {for (final a in cambiRecenti) (a as Map)['split']};
    final gruppi = [
      for (final g in {...prima.keys, ...dopo.keys})
        if ((prima[g]?.pianificate ?? 0) >= 1 || (dopo[g]?.pianificate ?? 0) >= 1) g
    ]..sort();
    return Riquadro(
      accento: Arcade.ciano,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('ANTEPRIMA · SETTIMANA $w', style: Arcade.titolo(9, color: Arcade.ciano)),
        const SizedBox(height: 8),
        for (final a in sedute)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              '${a.nome} · ${esercizi(a.seduta).length} esercizi · '
              '${esercizi(a.seduta).fold<int>(0, (t, ex) => t + (intero(prescrizione(ex, w)['serie']) ?? 0))} serie'
              '${a.seduta['durata_stimata_min'] != null ? ' · ~${a.seduta['durata_stimata_min']} min' : ''}',
            ),
          ),
        const SizedBox(height: 8),
        Text('SERIE PER MUSCOLO (PRIMA > DOPO)', style: Arcade.titolo(7, color: Arcade.muted)),
        const SizedBox(height: 4),
        Wrap(spacing: 10, runSpacing: 2, children: [
          for (final g in gruppi)
            Text('${g.replaceAll('_', ' ')} ${(prima[g]?.pianificate ?? 0).round()} > ${(dopo[g]?.pianificate ?? 0).round()}',
                style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 8),
        Text(scarico == null ? 'Nessuno scarico prima della fine del piano.' : 'Prossimo scarico: settimana $scarico.'),
        if (!soloProssima && calo >= 15)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Attenzione: il volume della settimana scende del $calo%. Con meno giorni per muscolo c\'è un tetto di serie per seduta.',
              style: const TextStyle(color: Arcade.giallo),
            ),
          ),
        if (!soloProssima && split != (widget.piano['parametri'] as Map)['split'] && splitCambiati.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Secondo cambio di split in tre settimane: tengo i principali, ma i progressi diventano più difficili da confrontare.',
              style: TextStyle(color: Arcade.giallo),
            ),
          ),
      ]),
    );
  }
}
