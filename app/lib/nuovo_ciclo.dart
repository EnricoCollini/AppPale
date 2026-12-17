// Fine ciclo e ripianificazione, tutto sul telefono: riepilogo del ciclo
// (com'è andata, esercizi in progresso o in stallo), conferma dei parametri
// e generazione del ciclo successivo con il motore del builder.

import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'mascotte.dart';
import 'motore/motore.dart';
import 'recap.dart';
import 'tema.dart';

class PaginaNuovoCiclo extends StatefulWidget {
  const PaginaNuovoCiclo({super.key, required this.piano, required this.onNuovoPiano, this.daSettimana});
  final Json piano;
  final Future<void> Function(Json nuovo) onNuovoPiano;

  /// Ripianificazione a metà piano: il piano attuale si chiude a questa settimana.
  final int? daSettimana;

  @override
  State<PaginaNuovoCiclo> createState() => _PaginaNuovoCicloState();
}

class _PaginaNuovoCicloState extends State<PaginaNuovoCiclo> {
  Motore? motore;
  Json? riepilogo;
  late Json profilo = {...((widget.piano['profilo'] as Map?) ?? {}).cast<String, dynamic>()};
  late int giorni = intero(profilo['giorni']) ?? 3;
  late int durata = intero(profilo['durata_seduta_min']) ?? 60;
  late String metodologia = profilo['metodologia']?.toString() ?? 'auto';
  late double peso = numero(profilo['peso_kg']) ?? 75;
  int settimane = 4;
  String? fatica;
  bool lavoro = false;
  String? errore;

  @override
  void initState() {
    super.initState();
    final ultimo = recapSalvati(widget.piano).lastOrNull;
    fatica = ultimo?['fatica']?.toString();
    Motore.carica().then((m) {
      if (!mounted) return;
      setState(() {
        motore = m;
        riepilogo = m.riepilogo(widget.piano);
        final sugg = intero(riepilogo!['giorni_suggeriti']);
        if (sugg != null && widget.daSettimana == null) giorni = sugg;
      });
    });
  }

  int get livello => intero((widget.piano['parametri'] as Map?)?['livello']) ?? 1;

  Future<void> genera() async {
    final m = motore!;
    setState(() {
      lavoro = true;
      errore = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      final piano = copia(widget.piano);
      if (fatica != null) piano['feedback'] = {...((piano['feedback'] as Map?) ?? {}).cast<String, dynamic>(), 'fatica': fatiche[fatica]};
      final modifiche = {'giorni': giorni, 'durata_seduta_min': durata, 'metodologia': metodologia, 'peso_kg': peso};
      final raggiunta = m.settimanaRaggiunta(piano);
      Json nuovo;
      if (raggiunta == 0) {
        // niente di registrato: si rifà il piano con i nuovi parametri
        nuovo = m.nuovoPiano({...profilo, ...modifiche}..remove('derivati'), settimane: settimane);
      } else {
        final fino = widget.daSettimana ?? (statoSedute(piano).concluso ? null : raggiunta);
        nuovo = m.cicloSuccessivo(piano, settimane: settimane, modificheProfilo: modifiche, finoASettimana: fino);
      }
      await widget.onNuovoPiano(nuovo);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => errore = e.toString());
    } finally {
      if (mounted) setState(() => lavoro = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = motore, r = riepilogo;
    final meta = widget.daSettimana != null;
    return Scaffold(
      appBar: AppBar(title: Text(meta ? 'ADATTA IL PIANO' : 'NUOVO CICLO')),
      body: m == null || r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              PaleDice(
                umore: meta ? Umore.parla : Umore.festa,
                testo: meta
                    ? 'Cambiamo rotta dalla settimana ${widget.daSettimana! + 1}: tengo i tuoi carichi e gli esercizi che vanno bene.'
                    : 'Livello completato! Ecco com\'è andata. Poi scegli come continuare e preparo il ciclo dopo.',
              ),
              const SizedBox(height: 16),
              _riepilogo(context, r),
              const SizedBox(height: 8),
              Text('PROSSIMO CICLO', style: Arcade.titolo(10, color: Arcade.ciano)),
              const SizedBox(height: 8),
              _sceltaGiorni(m),
              _contatore('MINUTI PER SEDUTA', '$durata min', () => setState(() => durata = (durata - 15).clamp(30, 150)),
                  () => setState(() => durata = (durata + 15).clamp(30, 150))),
              _contatore('PESO', '${peso.toStringAsFixed(peso == peso.roundToDouble() ? 0 : 1)} kg', () => setState(() => peso = (peso - 1).clamp(35, 250)),
                  () => setState(() => peso = (peso + 1).clamp(35, 250))),
              const SizedBox(height: 8),
              _sceltaSplit(m),
              const SizedBox(height: 8),
              Text('DURATA', style: Arcade.titolo(8, color: Arcade.muted)),
              const SizedBox(height: 6),
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 4, label: Text('4 sett.')), ButtonSegment(value: 8, label: Text('8 sett.')), ButtonSegment(value: 12, label: Text('12 sett.'))],
                selected: {settimane},
                onSelectionChanged: (s) => setState(() => settimane = s.first),
              ),
              const SizedBox(height: 12),
              Text('COME TI SENTI?', style: Arcade.titolo(8, color: Arcade.muted)),
              const SizedBox(height: 6),
              SceltaFatica(valore: fatica, onChanged: (f) => setState(() => fatica = f)),
              if (errore != null) Riquadro(accento: Arcade.rosso, child: Text('Non riesco a generare il piano: $errore')),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: lavoro ? null : genera,
                child: Text(lavoro ? 'CARICAMENTO…' : (meta ? 'ADATTA DA QUI ▶' : 'GENERA IL CICLO ▶')),
              ),
              const SizedBox(height: 8),
              Text(
                'Il piano attuale resta in una copia di sicurezza; esercizi non graditi e infortuni restano esclusi.',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ]),
    );
  }

  Widget _riepilogo(BuildContext context, Json r) {
    final aderenza = ((numero(r['aderenza']) ?? 0) * 100).round();
    final es = [for (final e in (r['esercizi'] as List? ?? [])) e as Map];
    final colori = {'progresso': Arcade.verde, 'stallo': Arcade.giallo, 'regressione': Arcade.rosso};
    final etichette = {'progresso': 'SU', 'stallo': 'FERMO', 'regressione': 'GIÙ', 'dati_insufficienti': 'POCHI DATI'};
    return Riquadro(
      accento: Arcade.giallo,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Numero('${r['sedute_completate']}/${r['sedute_pianificate']}', 'SEDUTE'),
          const SizedBox(width: 8),
          _Numero('$aderenza%', 'COSTANZA'),
          const SizedBox(width: 8),
          _Numero('${((numero(r['tonnellaggio_kg']) ?? 0) / 1000).toStringAsFixed(1)} t', 'SOLLEVATE'),
        ]),
        if (es.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final e in es.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Container(
                  width: 92,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  color: colori[e['stato']] ?? Arcade.card2,
                  child: Text(etichette[e['stato']] ?? '${e['stato']}',
                      textAlign: TextAlign.center, style: Arcade.titolo(6, color: colori.containsKey(e['stato']) ? Arcade.inchiostro : Arcade.muted)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${e['nome']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (e['variazione_pct'] != null) Text('${(numero(e['variazione_pct']) ?? 0) > 0 ? '+' : ''}${e['variazione_pct']}%'),
              ]),
            ),
        ],
        for (final s in (r['suggerimenti'] as List? ?? []))
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('> $s', style: const TextStyle(color: Arcade.ciano))),
      ]),
    );
  }

  Widget _sceltaGiorni(Motore m) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(width: 92, child: Text('GIORNI', style: Arcade.titolo(8, color: Arcade.muted))),
          for (var g = 2; g <= 6; g++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: Text('$g', style: TextStyle(color: giorni == g ? Arcade.inchiostro : Arcade.testo, fontWeight: FontWeight.w700)),
                  selected: giorni == g,
                  onSelected: (_) => setState(() {
                    giorni = g;
                    final gp = g < m.giorniMassimi(livello) ? g : m.giorniMassimi(livello);
                    if (metodologia != 'auto' && !splitPerGiorni(m.db, gp).contains(metodologia)) metodologia = 'auto';
                  }),
                ),
              ),
            ),
        ]),
      );

  Widget _sceltaSplit(Motore m) {
    final gp = giorni < m.giorniMassimi(livello) ? giorni : m.giorniMassimi(livello);
    return DropdownButtonFormField<String>(
      initialValue: metodologia,
      decoration: const InputDecoration(labelText: 'Split'),
      items: [
        const DropdownMenuItem(value: 'auto', child: Text('Lo sceglie Pale')),
        for (final s in splitPerGiorni(m.db, gp)) DropdownMenuItem(value: s, child: Text(m.split[s]!)),
      ],
      onChanged: (v) => setState(() => metodologia = v ?? 'auto'),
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
}

Json copia(Json piano) => (piano.map((k, v) => MapEntry(k, _copia(v))));
dynamic _copia(dynamic v) {
  if (v is Map) return <String, dynamic>{for (final e in v.entries) e.key.toString(): _copia(e.value)};
  if (v is List) return [for (final x in v) _copia(x)];
  return v;
}

class _Numero extends StatelessWidget {
  const _Numero(this.valore, this.etichetta);
  final String valore, etichetta;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: Arcade.bg2, border: Border.all(color: Arcade.bordo, width: 2)),
          child: Column(children: [
            Text(valore, style: Arcade.titolo(11, color: Arcade.verde)),
            const SizedBox(height: 4),
            Text(etichetta, style: Arcade.titolo(6, color: Arcade.muted)),
          ]),
        ),
      );
}

/// Fresco / normale / stanco, come tre tasti arcade.
class SceltaFatica extends StatelessWidget {
  const SceltaFatica({super.key, required this.valore, required this.onChanged});
  final String? valore;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const voci = {'fresco': ('FRESCO', Icons.bolt), 'normale': ('NORMALE', Icons.sentiment_satisfied), 'stanco': ('STANCO', Icons.battery_1_bar)};
    return Row(children: [
      for (final e in voci.entries)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: GestureDetector(
              onTap: () => onChanged(e.key),
              child: Semantics(
                button: true,
                selected: valore == e.key,
                label: e.value.$1,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: valore == e.key ? Arcade.giallo : Arcade.bg2,
                    border: Border.all(color: valore == e.key ? Arcade.ombra : Arcade.bordo, width: 2),
                  ),
                  child: Column(children: [
                    Icon(e.value.$2, color: valore == e.key ? Arcade.inchiostro : Arcade.giallo),
                    const SizedBox(height: 4),
                    Text(e.value.$1, style: Arcade.titolo(7, color: valore == e.key ? Arcade.inchiostro : Arcade.testo)),
                  ]),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Card del recap di fine settimana (in cima a Oggi e Piano).
class CardRecap extends StatefulWidget {
  const CardRecap({super.key, required this.piano, required this.settimana, required this.onMantieni, required this.onAdatta});
  final Json piano;
  final int settimana;
  final void Function(String fatica) onMantieni;
  final void Function(String fatica) onAdatta;

  @override
  State<CardRecap> createState() => _CardRecapState();
}

class _CardRecapState extends State<CardRecap> {
  String fatica = 'normale';

  @override
  Widget build(BuildContext context) {
    final d = datiRecap(widget.piano, widget.settimana);
    final scarico = prossimoScarico(widget.piano, d.settimana);
    final prossima = d.prossimaScarico
        ? 'La prossima è una settimana di scarico: meno serie e carichi più leggeri.'
        : 'La prossima settimana si sale un po\' di volume. '
            '${scarico == null ? 'Niente scarico fino alla fine del piano.' : 'Scarico previsto alla settimana $scarico'}'
            '${scarico == null ? '' : ': si sposta se il volume fatto o la fatica lo chiedono.'}';
    return Riquadro(
      accento: Arcade.giallo,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Mascotte(lato: 48, umore: Umore.festa),
          const SizedBox(width: 10),
          Expanded(child: Text('SETTIMANA ${d.settimana} COMPLETATA!', style: Arcade.titolo(10))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _Numero('${d.completate}/${d.pianificate}', 'SEDUTE'),
          const SizedBox(width: 6),
          _Numero('${d.volumePct}%', 'VOLUME FATTO'),
          const SizedBox(width: 6),
          _Numero('${(d.tonnellaggio / 1000).toStringAsFixed(1)} t', 'SOLLEVATE'),
        ]),
        const SizedBox(height: 8),
        Text(prossima, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        Text('COME TI SENTI?', style: Arcade.titolo(7, color: Arcade.muted)),
        const SizedBox(height: 6),
        SceltaFatica(valore: fatica, onChanged: (f) => setState(() => fatica = f)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => widget.onAdatta(fatica), child: const Text('ADATTA'))),
          const SizedBox(width: 10),
          Expanded(flex: 2, child: FilledButton(onPressed: () => widget.onMantieni(fatica), child: const Text('MANTIENI ▶'))),
        ]),
      ]),
    );
  }
}
