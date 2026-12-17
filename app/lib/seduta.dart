// Una seduta in palestra: per ogni esercizio la prescrizione, le ultime 3 serie
// ricordate con l'e1RM, e le righe kg × ripetizioni da compilare.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'catalogo.dart';
import 'diario.dart';
import 'main.dart';
import 'preparazione.dart';
import 'ricerca.dart';
import 'riepilogo.dart';
import 'sprite.dart';
import 'tema.dart';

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

  Future<void> _esito(BuildContext context, String? valore) async {
    impostaEsito(allenamento.seduta, allenamento.settimana, valore);
    stato.modificato(subito: true);
    if (valore == 'completata') {
      // la card di fine seduta, da scorrere e condividere
      await _riepilogo(context);
      onEsito();
      return;
    }
    final testo = switch (valore) {
      'saltata' => '${allenamento.nome} segnata come saltata',
      _ => '${allenamento.nome} di nuovo da fare',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));
    if (valore != null) onEsito();
  }

  Future<void> _riepilogo(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PaginaRiepilogo(piano: stato.piano!, allenamento: allenamento),
      ));

  Future<void> _aggiungi(BuildContext context) async {
    final catalogo = stato.catalogo!;
    final piano = stato.piano!;
    final presenti = {for (final ex in esercizi(allenamento.seduta)) idEsercizio(ex)};
    final esclusi = {...(((piano['profilo'] as Map?)?['esercizi_esclusi'] as List?) ?? []).map((e) => e.toString())};
    final c = await Navigator.of(context).push<Json>(MaterialPageRoute(
      builder: (_) => PaginaRicerca(catalogo: catalogo, titolo: 'Aggiungi a ${allenamento.nome}', escludi: {...presenti, ...esclusi}),
    ));
    if (c == null || !context.mounted) return;
    var serie = 3;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c2) => StatefulBuilder(
        builder: (c2, setD) => AlertDialog(
          title: Text(c['nome'].toString()),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Lo aggiungo a ${allenamento.nome} in tutte le settimane del piano (nello scarico metà serie).'),
            const SizedBox(height: 12),
            Row(children: [
              const Text('Serie'),
              const Spacer(),
              IconButton(onPressed: serie > 1 ? () => setD(() => serie--) : null, icon: const Icon(Icons.remove)),
              Text('$serie', style: Theme.of(c2).textTheme.titleMedium),
              IconButton(onPressed: serie < 6 ? () => setD(() => serie++) : null, icon: const Icon(Icons.add)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c2, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(c2, true), child: const Text('Aggiungi')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    aggiungiEsercizio(piano, intero(allenamento.seduta['indice']) ?? 0, c, catalogo, serie: serie);
    stato.modificato(subito: true);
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
            Text(a.nome.toUpperCase(), style: t.headlineSmall),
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
        TendinaRiscaldamento(seduta: a.seduta, settimana: a.settimana, memoria: memoria),
        for (final ex in lista)
          SchedaEsercizio(
            key: ValueKey('${a.chiave}/${ex['slot_id']}/${esercizioFatto(ex, a.settimana)['id']}'),
            piano: stato.piano!,
            catalogo: stato.catalogo,
            esercizio: ex,
            settimana: a.settimana,
            memoria: memoria,
            onModificato: stato.modificato,
          ),
        if (stato.catalogo != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _aggiungi(context),
              icon: const Icon(Icons.add),
              label: const Text('Aggiungi esercizio'),
            ),
          ),
        TendinaDefaticamento(seduta: a.seduta),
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
        ] else ...[
          if (esitoEsplicito(a.seduta, a.settimana) == 'completata') ...[
            FilledButton.icon(
              onPressed: () => _riepilogo(context),
              icon: const Icon(Icons.emoji_events_outlined),
              label: const Text('Riepilogo e condivisione'),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: () => _esito(context, null),
            icon: const Icon(Icons.undo),
            label: const Text('Riapri la seduta'),
          ),
        ],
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
  const SchedaEsercizio({
    super.key,
    required this.piano,
    required this.catalogo,
    required this.esercizio,
    required this.settimana,
    required this.memoria,
    required this.onModificato,
  });
  final Json piano;
  final Catalogo? catalogo;
  final Json esercizio;
  final int settimana;
  final Map<String, Memoria> memoria;
  final void Function({bool subito}) onModificato;

  @override
  State<SchedaEsercizio> createState() => _SchedaEsercizioState();
}

class _SchedaEsercizioState extends State<SchedaEsercizio> {
  final righe = <_Riga>[];

  Json get ex => widget.esercizio;
  Json get pres => prescrizione(ex, widget.settimana);
  Json get fatto => esercizioFatto(ex, widget.settimana);
  bool get soloOggi => fatto['id'] != idEsercizio(ex);
  Memoria? get mem => widget.memoria[fatto['id'].toString()];

  /// Kg previsti per l'esercizio di oggi (ricalcolati se è un'alternativa).
  String get kgPrevisti => soloOggi
      ? formattaKg(caricoAlternativa(ex, widget.settimana, fatto, widget.memoria))
      : formattaKg(pres['carico_kg']);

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
  void _salva({bool subito = false}) {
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
    widget.onModificato(subito: subito);
  }

  /// ✓ sulla riga: la serie fatta come proposta (kg e ripetizioni suggeriti).
  void _confermaRiga(int i) {
    final r = righe[i];
    final kg = _suggerimentoKg(i);
    if (r.kg.text.trim().isEmpty && numero(kg) != null) r.kg.text = kg;
    final rip = ripetizioniIndicative(ex, widget.settimana, i);
    if (r.rip.text.trim().isEmpty && rip != null) r.rip.text = '$rip';
    setState(() {});
    _salva();
  }

  void _tecnica(List<Object> cue) {
    final t = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          Center(child: SpriteEsercizio(esercizioId: fatto['id'].toString(), lato: 192)),
          const SizedBox(height: 14),
          Text(fatto['nome'].toString(), style: t.titleMedium),
          for (final c in cue) Padding(padding: const EdgeInsets.only(top: 6), child: Text('▸ $c')),
        ]),
      ),
    );
  }

  Future<void> _rimuovi() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Togliere ${fatto['nome']}?'),
        content: const Text('Lo tolgo da questa seduta in tutte le settimane del piano.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Togli')),
        ],
      ),
    );
    if (ok != true) return;
    rimuoviEsercizio(widget.piano, ex);
    widget.onModificato(subito: true);
  }

  Future<void> _swap() async {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final slot = Map<String, dynamic>.from(ex['esercizio'] as Map);
    final alternative = [for (final a in (ex['alternative'] as List? ?? [])) Map<String, dynamic>.from(a as Map)];
    final sost = ex['sostituzione'] as Map?;
    final scelta = await showModalBottomSheet<(Map, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text('Cambia ${fatto['nome']}', style: t.titleMedium),
          const SizedBox(height: 4),
          Text('Solo oggi: macchina occupata, il piano resta com\'è. '
              'Per tutto il piano: non ti piace, lo sostituisci ovunque e la webapp non lo riproporrà.',
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          if (soloOggi)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.undo),
              title: Text('Torna a ${slot['nome']}'),
              onTap: () => Navigator.pop(c, (slot, 'oggi')),
            ),
          for (final a in alternative)
            if (a['id'] != fatto['id'])
              Riquadro(
                margin: const EdgeInsets.only(top: 10, right: 4),
                padding: const EdgeInsets.fromLTRB(10, 10, 6, 2),
                child: Padding(
                  padding: EdgeInsets.zero,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      SpriteEsercizio(esercizioId: a['id'].toString(), lato: 48, animata: false),
                      const SizedBox(width: 10),
                      Expanded(child: Text(a['nome'].toString(), style: t.titleMedium?.copyWith(fontSize: 17))),
                    ]),
                    Text(
                      [
                        (a['attrezzatura'] as List?)?.join(', ') ?? '',
                        if (sost != null && sost['da'] == a['id']) 'era nel piano',
                        if (widget.memoria[a['id']]?.ultimeSerie.isNotEmpty ?? false)
                          'ultime: ${widget.memoria[a['id']]!.ultimeSerie.map((x) => '${formattaKg(x['kg'])}×${x['ripetizioni']}').join(' ')}',
                        if (caricoAlternativa(ex, widget.settimana, a, widget.memoria) case final kg?) '~${formattaKg(kg)} kg',
                      ].where((x) => x.isNotEmpty).join(' · '),
                      style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton(onPressed: () => Navigator.pop(c, (a, 'oggi')), child: const Text('Solo oggi')),
                      TextButton(onPressed: () => Navigator.pop(c, (a, 'piano')), child: const Text('Per tutto il piano')),
                    ]),
                  ]),
                ),
              ),
          if (alternative.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Nessuna alternativa nel piano.')),
          if (widget.catalogo != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.search),
              title: const Text('Cerca un altro esercizio'),
              subtitle: const Text('Tutto il catalogo, come nella webapp'),
              onTap: () => Navigator.pop(c, (const <String, dynamic>{}, 'cerca')),
            ),
        ]),
      ),
    );
    if (scelta == null || !mounted) return;
    var (alt, modo) = scelta;
    if (modo == 'cerca') {
      final esclusi = {...(((widget.piano['profilo'] as Map?)?['esercizi_esclusi'] as List?) ?? []).map((e) => e.toString())};
      final c = await Navigator.of(context).push<Json>(MaterialPageRoute(
        builder: (_) => PaginaRicerca(
          catalogo: widget.catalogo!,
          titolo: 'Al posto di ${fatto['nome']}',
          simileA: slot,
          escludi: {fatto['id'].toString(), idEsercizio(ex), ...esclusi},
        ),
      ));
      if (c == null || !mounted) return;
      alt = alternativaDaCatalogo(c, widget.piano);
      final kg = caricoAlternativa(ex, widget.settimana, alt, widget.memoria);
      final m = await showDialog<String>(
        context: context,
        builder: (c2) => AlertDialog(
          title: Text(c['nome'].toString()),
          content: Text('Al posto di ${fatto['nome']}${kg != null ? ', circa ${formattaKg(kg)} kg' : ''}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c2), child: const Text('Annulla')),
            TextButton(onPressed: () => Navigator.pop(c2, 'oggi'), child: const Text('Solo oggi')),
            TextButton(onPressed: () => Navigator.pop(c2, 'piano'), child: const Text('Per tutto il piano')),
          ],
        ),
      );
      if (m == null || !mounted) return;
      modo = m;
      // resta tra le alternative, così il nome si ritrova anche nel diario
      if (!alternative.any((a) => a['id'] == alt['id'])) ex['alternative'] = [...alternative, alt];
    }
    if (modo == 'oggi') {
      scambiaSoloOggi(ex, widget.settimana, alt['id'] == idEsercizio(ex) ? null : alt);
      widget.onModificato(subito: true);
      return;
    }
    final vecchio = idEsercizio(ex);
    final tornaIndietro = sost != null && sost['da'] == alt['id'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tornaIndietro ? 'Rimetti ${alt['nome']}?' : 'Sostituire ${slot['nome']}?'),
        content: Text(tornaIndietro
            ? 'Torna nel piano al posto di ${slot['nome']}, in tutte le sedute.'
            : '${alt['nome']} prende il suo posto in tutte le sedute del piano, con i kg ricalcolati. '
                'Le serie già registrate restano a ${slot['nome']}, che non verrà più proposto nel prossimo ciclo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sostituisci')),
        ],
      ),
    );
    if (ok != true) return;
    // un eventuale "solo oggi" su questa settimana viene assorbito dallo swap
    if (soloOggi && fatto['id'] == alt['id']) scambiaSoloOggi(ex, widget.settimana, null);
    sostituisciNelPiano(widget.piano, vecchio, alt, nonMiPiace: !tornaIndietro);
    widget.onModificato(subito: true);
  }

  /// Kg suggerito: quello della serie sopra, poi quello previsto, poi l'ultimo usato.
  String _suggerimentoKg(int i) {
    for (var j = i - 1; j >= 0; j--) {
      if (righe[j].kg.text.trim().isNotEmpty) return righe[j].kg.text.trim();
    }
    if (kgPrevisti.isNotEmpty) return kgPrevisti;
    final ultime = mem?.ultimeSerie ?? const [];
    final daMemoria = ultime.isNotEmpty ? formattaKg(ultime.last['kg']) : '';
    return daMemoria.isNotEmpty ? daMemoria : 'kg';
  }

  String _suggerimentoRip(int i) => ripetizioniIndicative(ex, widget.settimana, i)?.toString() ?? 'rip';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final e = fatto;
    final u = unita(ex);
    final etichettaRip = u == 'secondi' ? 'sec' : (u == 'metri' ? 'm' : 'rip');
    final kgPiano = kgPrevisti;
    final mem = this.mem;
    final sost = ex['sostituzione'] as Map?;
    final cue = (e['cue_tecnici'] as List?)?.cast<Object>() ?? const [];

    return Riquadro(
      accento: soloOggi ? Arcade.ciano : null,
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 6),
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            GestureDetector(
              onTap: () => _tecnica(cue),
              child: SpriteEsercizio(esercizioId: e['id'].toString(), lato: 72),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(e['nome'].toString(), style: t.titleMedium)),
            if (rimovibile(widget.piano, ex))
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Togli dal piano',
                icon: const Icon(Icons.delete_outline),
                onPressed: _rimuovi,
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Cambia esercizio',
              icon: const Icon(Icons.swap_horiz),
              onPressed: _swap,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Tecnica',
              icon: const Icon(Icons.info_outline),
              onPressed: () => _tecnica(cue),
            ),
          ]),
          if (soloOggi)
            Text('Solo oggi, al posto di ${(ex['esercizio'] as Map)['nome']}', style: t.labelMedium?.copyWith(color: cs.tertiary))
          else if (sost != null)
            Text('Al posto di ${sost['da_nome'] ?? sost['da']}', style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
          Text(
            [testoPrescrizione(ex, widget.settimana), if (kgPiano.isNotEmpty) '$kgPiano kg suggeriti', if (ex['recupero_sec'] != null) 'rec. ${ex['recupero_sec']}"']
                .join(' · '),
            style: const TextStyle(fontFamily: Arcade.pixel, fontSize: 9.5, height: 1.7, color: Arcade.muted),
          ),
          if (mem != null && mem.ultimeSerie.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: cs.secondaryContainer, border: const Border(left: BorderSide(color: Arcade.giallo, width: 4))),
              child: Row(children: [
                Icon(Icons.history, size: 18, color: cs.onSecondaryContainer),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Ultime: ${mem.ultimeSerie.map((s) => formattaKg(s['kg']).isEmpty ? '${s['ripetizioni']}' : '${formattaKg(s['kg'])}×${s['ripetizioni']}').join('  ')}'
                    '${mem.data != null ? '  (${formattaData(mem.data)})' : ''}',
                    style: const TextStyle(fontFamily: Arcade.pixel, fontSize: 9.5, height: 1.7, color: Arcade.testo),
                  ),
                ),
                if (mem.e1rmKg != null)
                  Text('e1RM ${formattaKg(mem.e1rmKg)}', style: t.labelLarge?.copyWith(color: cs.onSecondaryContainer)),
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
                  tooltip: 'Fatta come proposto',
                  icon: Icon(Icons.check, size: 20, color: cs.primary),
                  onPressed: () => _confermaRiga(i),
                ),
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
      // numeri nel font pixel "a blocchi": cifre più leggibili in palestra
      style: const TextStyle(fontFamily: Arcade.pixel, fontSize: 13, color: Arcade.testo),
      decoration: InputDecoration(
        hintStyle: const TextStyle(fontFamily: Arcade.pixel, fontSize: 13, color: Arcade.muted),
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
