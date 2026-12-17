// Progressi: carichi ed e1RM settimana per settimana, tonnellaggio, serie per gruppo muscolare.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'seduta.dart' show formattaKg;
import 'tema.dart';

class TabProgressi extends StatefulWidget {
  const TabProgressi({super.key, required this.piano});
  final Json piano;

  @override
  State<TabProgressi> createState() => _TabProgressiState();
}

class _TabProgressiState extends State<TabProgressi> {
  String? esercizio;
  int? settimanaGruppi;

  List<int> get settimane => {for (final a in calendario(widget.piano)) a.settimana}.toList()..sort();

  @override
  Widget build(BuildContext context) {
    final piano = widget.piano;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final tutti = eserciziDelPiano(piano);
    final memoria = memoriaEsercizi(piano);
    // di default il primo esercizio con qualcosa nel diario
    esercizio ??= tutti.keys.firstWhere((id) => e1rmPerSettimana(piano, id).isNotEmpty || kgPerSettimana(piano, id).isNotEmpty,
        orElse: () => tutti.keys.isEmpty ? '' : tutti.keys.first);
    final id = esercizio!;
    final e1 = e1rmPerSettimana(piano, id);
    final kg = kgPerSettimana(piano, id);
    final mem = memoria[id];
    final sett = settimane;
    final prossimo = prossimoAllenamento(piano);
    settimanaGruppi ??= prossimo?.settimana ?? (sett.isEmpty ? 1 : sett.last);
    final gruppi = seriePerGruppo(piano, settimanaGruppi!).entries.where((g) => g.value.pianificate > 0).toList()
      ..sort((a, b) => b.value.pianificate.compareTo(a.value.pianificate));
    final ton = tonnellaggioPerSettimana(piano);

    String? variazione;
    if (e1.length >= 2) {
      final ks = e1.keys.toList()..sort();
      final pct = (e1[ks.last]! / e1[ks.first]! - 1) * 100;
      variazione = '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}% di e1RM dalla settimana ${ks.first}';
    }

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
      Text('Carico settimana per settimana', style: t.titleMedium),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: tutti.containsKey(id) ? id : null,
        isExpanded: true,
        decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, labelText: 'Esercizio'),
        items: [for (final e in tutti.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => setState(() => esercizio = v),
      ),
      const SizedBox(height: 12),
      if (e1.isEmpty && kg.isEmpty)
        Text('Ancora nessuna serie registrata per questo esercizio.', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
      else
        Grafico(
          settimane: sett,
          serie: [
            SerieGrafico('e1RM stimato', cs.primary, e1),
            SerieGrafico('Kg più alto', Arcade.rosso, kg),
          ],
          formato: (v) => '${formattaKg(v.round())} kg',
          formatoPunto: (v) => formattaKg(v),
        ),
      if (mem != null && mem.ultimeSerie.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Ultime serie: ${mem.ultimeSerie.map((s) => '${formattaKg(s['kg'])}×${s['ripetizioni']}').join(', ')}'
            '${mem.e1rmKg != null ? ' · e1RM ${formattaKg(mem.e1rmKg)} kg' : ''}',
            style: t.bodyMedium,
          ),
        ),
      if (variazione != null) Text(variazione, style: t.bodyMedium?.copyWith(color: cs.primary)),
      Text('e1RM = massimale stimato dalle serie (Epley, con 1 ripetizione di margine).', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      const Divider(height: 32),
      Text('Tonnellaggio (kg × ripetizioni)', style: t.titleMedium),
      const SizedBox(height: 8),
      if (ton.isEmpty)
        Text('Si riempie man mano che registri le serie.', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
      else
        Grafico(settimane: sett, serie: [SerieGrafico('Registrato', cs.primary, ton)], barre: true,
            formato: (v) => '${(v / 1000).toStringAsFixed(1).replaceAll('.', ',')} t',
            formatoPunto: (v) => (v / 1000).toStringAsFixed(1).replaceAll('.', ',')),
      if (ton.isNotEmpty)
        Text('Tonnellate per settimana: ${[for (final w in sett) if (ton[w] != null) 'S$w ${(ton[w]! / 1000).toStringAsFixed(2).replaceAll('.', ',')} t'].join(' · ')}',
            style: t.bodySmall),
      const Divider(height: 32),
      Text('Serie per gruppo muscolare', style: t.titleMedium),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final w in sett)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text('S$w'), selected: w == settimanaGruppi, onSelected: (_) => setState(() => settimanaGruppi = w)),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      if (gruppi.isEmpty)
        Text('Il piano non ha i gruppi muscolari sugli esercizi: rigeneralo o ricaricalo dalla webapp aggiornata.',
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
      else
        for (final g in gruppi)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 120, child: Text(etichetteGruppi[g.key] ?? g.key, overflow: TextOverflow.ellipsis)),
              Expanded(
                child: BarraABlocchi(
                  valore: math.min(1, g.value.fatte / g.value.pianificate),
                  colore: g.value.fatte >= g.value.pianificate ? Arcade.verde : Arcade.giallo,
                ),
              ),
              SizedBox(
                width: 64,
                child: Text('${_num(g.value.fatte)}/${_num(g.value.pianificate)}', textAlign: TextAlign.right, style: t.bodySmall),
              ),
            ]),
          ),
      if (gruppi.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Serie fatte / pianificate nella settimana. Muscolo principale = 1 serie, secondario = mezza.',
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ),
    ]);
  }

  String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1).replaceAll('.', ',');
}

class SerieGrafico {
  const SerieGrafico(this.nome, this.colore, this.valori);
  final String nome;
  final Color colore;
  final Map<int, double> valori;
}

/// Grafico minimo a linee o barre, settimane sull'asse x.
class Grafico extends StatelessWidget {
  const Grafico({super.key, required this.settimane, required this.serie, required this.formato, this.formatoPunto, this.barre = false});
  final List<int> settimane;
  final List<SerieGrafico> serie;
  final String Function(double) formato;
  /// Testo del valore sopra ogni punto o barra (più corto di quello degli assi).
  final String Function(double)? formatoPunto;
  final bool barre;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stile = Theme.of(context).textTheme.labelSmall!.copyWith(color: cs.onSurfaceVariant);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        height: 200,
        width: double.infinity,
        child: CustomPaint(painter: _Pittore(settimane, serie, formato, formatoPunto ?? formato, barre, cs.outlineVariant, stile)),
      ),
      if (serie.length > 1)
        Wrap(spacing: 12, children: [
          for (final s in serie)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: s.colore, shape: BoxShape.circle)),
              const SizedBox(width: 4),
              Text(s.nome, style: stile),
            ]),
        ]),
    ]);
  }
}

class _Pittore extends CustomPainter {
  _Pittore(this.settimane, this.serie, this.formato, this.formatoPunto, this.barre, this.griglia, this.stile);
  final List<int> settimane;
  final List<SerieGrafico> serie;
  final String Function(double) formato, formatoPunto;
  final bool barre;
  final Color griglia;
  final TextStyle stile;

  void _testo(Canvas c, String s, Offset o, {bool centro = false}) {
    final tp = TextPainter(text: TextSpan(text: s, style: stile), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, centro ? o - Offset(tp.width / 2, 0) : o);
  }

  /// Valore scritto sopra un punto o una barra, centrato, su fondo scuro.
  void _etichetta(Canvas c, String testo, Offset centro, Color colore) {
    final tp = TextPainter(
      text: TextSpan(text: testo, style: const TextStyle(fontFamily: Arcade.pixel, fontSize: 7, color: Arcade.testo)),
      textDirection: TextDirection.ltr,
    )..layout();
    final r = Rect.fromCenter(center: centro + Offset(0, tp.height / 2), width: tp.width + 6, height: tp.height + 4);
    c.drawRect(r, Paint()..color = Arcade.ombra.withValues(alpha: 0.85));
    c.drawRect(Rect.fromLTWH(r.left, r.bottom - 2, r.width, 2), Paint()..color = colore);
    tp.paint(c, Offset(r.left + 3, r.top + 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (settimane.isEmpty) return;
    final valori = [for (final s in serie) ...s.valori.values];
    if (valori.isEmpty) return;
    var maxV = valori.reduce(math.max);
    var minV = barre ? 0.0 : valori.reduce(math.min);
    if (maxV == minV) {
      maxV += 1;
      minV = math.max(0, minV - 1);
    }
    final pad = (maxV - minV) * 0.1;
    maxV += pad;
    if (!barre) minV = math.max(0, minV - pad);
    const sx = 44.0, basso = 18.0, alto = 24.0;
    final w = size.width - sx, h = size.height - basso - alto;
    double x(int i) => sx + w * (i + 0.5) / settimane.length;
    double y(double v) => alto + h * (1 - (v - minV) / (maxV - minV));

    final pGriglia = Paint()
      ..color = griglia
      ..strokeWidth = 1;
    for (var k = 0; k <= 2; k++) {
      final v = minV + (maxV - minV) * k / 2;
      canvas.drawLine(Offset(sx, y(v)), Offset(size.width, y(v)), pGriglia);
      _testo(canvas, formato(v), Offset(0, y(v) - 7));
    }
    final passoEtichette = (settimane.length / 8).ceil();
    for (var i = 0; i < settimane.length; i++) {
      if (i % passoEtichette == 0) _testo(canvas, 'S${settimane[i]}', Offset(x(i), size.height - 14), centro: true);
    }

    for (final s in serie) {
      final p = Paint()
        ..color = s.colore
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke;
      final pPunto = Paint()..color = s.colore;
      if (barre) {
        final larg = math.max(4.0, w / settimane.length * 0.6);
        for (var i = 0; i < settimane.length; i++) {
          final v = s.valori[settimane[i]];
          if (v == null) continue;
          canvas.drawRect(Rect.fromLTRB(x(i) - larg / 2, y(v), x(i) + larg / 2, y(0)), pPunto);
          // valore preciso sopra la barra
          _etichetta(canvas, formatoPunto(v), Offset(x(i), y(v) - 15), s.colore);
        }
        continue;
      }
      final path = Path();
      var primo = true;
      for (var i = 0; i < settimane.length; i++) {
        final v = s.valori[settimane[i]];
        if (v == null) continue; // settimana senza dati: la linea la salta
        final o = Offset(x(i), y(v));
        if (primo) {
          path.moveTo(o.dx, o.dy);
          primo = false;
        } else {
          path.lineTo(o.dx, o.dy);
        }
        canvas.drawRect(Rect.fromCenter(center: o, width: 8, height: 8), pPunto);
        _etichetta(canvas, formatoPunto(v), Offset(o.dx, o.dy - 18), s.colore);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _Pittore old) => true;
}
