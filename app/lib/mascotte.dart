// Pale, la mascotte: un kettlebell pixel art che saltella, sbatte gli occhi
// e parla dentro un fumetto con il testo che compare lettera per lettera.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'sprite.dart';
import 'tema.dart';

const _corpo = [
  '....oooooooo....',
  '...oyyyyyyyyo...',
  '...oyo....oyo...',
  '...oyo....oyo...',
  '..oooooooooooo..',
  '.oyyyyyyyyyyyyo.',
  'oyyhyyyyyyyyyyyo',
  'oyhyyyyyyyyyyyyo',
  'oyyyweyyyyweyyyo',
  'oyyyeeyyyyeeyyyo',
  'oyppyyymmyyyppyo',
  'oyyyyyyyyyyyyyyo',
  '.oyyyyyyyyyyyyo.',
  '..oooooooooooo..',
];

enum Umore { felice, parla, festa }

class Mascotte extends StatefulWidget {
  const Mascotte({super.key, this.lato = 96, this.umore = Umore.felice, this.colore = Arcade.giallo});
  final double lato;
  final Umore umore;
  final Color colore;

  @override
  State<Mascotte> createState() => _MascotteState();
}

class _MascotteState extends State<Mascotte> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    if (SpriteEsercizio.animazioniAttive) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.lato,
      height: widget.lato * 1.1,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = _c.value;
          final salto = widget.umore == Umore.festa ? (math.sin(t * math.pi * 8)).abs() * 0.12 : (math.sin(t * math.pi * 4)).abs() * 0.05;
          final occhiChiusi = (t > 0.46 && t < 0.5) || (t > 0.9 && t < 0.94);
          final boccaAperta = widget.umore != Umore.felice && ((t * 16).floor() % 2 == 0);
          return CustomPaint(painter: _PittoreMascotte(salto, occhiChiusi, boccaAperta, widget.colore));
        },
      ),
    );
  }
}

/// Pale fermo (niente animazione): per il logo nelle card da condividere.
class PaleFermo extends StatelessWidget {
  const PaleFermo({super.key, this.lato = 28, this.colore = Arcade.giallo});
  final double lato;
  final Color colore;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: lato,
        height: lato * 15 / 16,
        child: CustomPaint(painter: _PittoreMascotte(0, false, false, colore)),
      );
}

class _PittoreMascotte extends CustomPainter {
  _PittoreMascotte(this.salto, this.occhiChiusi, this.boccaAperta, this.colore);
  final double salto;
  final bool occhiChiusi, boccaAperta;
  final Color colore;

  @override
  void paint(Canvas canvas, Size size) {
    final px = size.width / 16;
    final dy = size.height - px * 15 - salto * size.height;
    // ombra a terra che si stringe quando salta
    final ombra = Paint()..color = Arcade.ombra;
    final larghezzaOmbra = (12 - salto * 30).clamp(6, 12).toDouble();
    canvas.drawRect(Rect.fromLTWH((16 - larghezzaOmbra) / 2 * px, size.height - px, larghezzaOmbra * px, px * 0.8), ombra);
    final colori = {
      'o': Arcade.ombra,
      'y': colore,
      'h': const Color(0xFFFFF3C4),
      'e': Arcade.ombra,
      'w': Colors.white,
      'p': const Color(0xFFFF8FA3),
      'm': Arcade.rosso,
    };
    for (var r = 0; r < _corpo.length; r++) {
      final riga = _corpo[r];
      for (var c = 0; c < riga.length; c++) {
        var ch = riga[c];
        if (occhiChiusi && (r == 8) && (ch == 'w' || ch == 'e')) ch = 'y';
        if (occhiChiusi && r == 9 && ch == 'e') ch = 'o';
        if (ch == '.') continue;
        canvas.drawRect(Rect.fromLTWH(c * px, dy + r * px, px + 0.5, px + 0.5), Paint()..color = colori[ch]!);
      }
    }
    if (boccaAperta) {
      canvas.drawRect(Rect.fromLTWH(7 * px, dy + 11 * px, 2 * px + 0.5, px + 0.5), Paint()..color = Arcade.rosso);
    }
  }

  @override
  bool shouldRepaint(_PittoreMascotte o) =>
      o.salto != salto || o.occhiChiusi != occhiChiusi || o.boccaAperta != boccaAperta || o.colore != colore;
}

/// Fumetto pixel con il testo che compare lettera per lettera (tocca per finire subito).
class Fumetto extends StatefulWidget {
  const Fumetto({super.key, required this.testo, this.velocita = const Duration(milliseconds: 22)});
  final String testo;
  final Duration velocita;

  @override
  State<Fumetto> createState() => _FumettoState();
}

class _FumettoState extends State<Fumetto> {
  int n = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _avvia();
  }

  @override
  void didUpdateWidget(Fumetto old) {
    super.didUpdateWidget(old);
    if (old.testo != widget.testo) _avvia();
  }

  void _avvia() {
    _t?.cancel();
    if (!SpriteEsercizio.animazioniAttive) {
      n = widget.testo.length;
      return;
    }
    n = 0;
    _t = Timer.periodic(widget.velocita, (t) {
      if (!mounted) return;
      setState(() => n = math.min(n + 1, widget.testo.length));
      if (n >= widget.testo.length) t.cancel();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() {
        _t?.cancel();
        n = widget.testo.length;
      }),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: Arcade.testo,
          border: Border.all(color: Arcade.ombra, width: 3),
          boxShadow: const [BoxShadow(color: Arcade.ombra, offset: Offset(4, 4))],
        ),
        child: Stack(children: [
          // il testo intero invisibile tiene ferma l'altezza del fumetto
          Opacity(opacity: 0, child: Text(widget.testo, style: _stile)),
          Text(widget.testo.substring(0, n), style: _stile),
        ]),
      ),
    );
  }

  static const _stile = TextStyle(fontFamily: Arcade.corpo, fontSize: 17, height: 1.3, color: Arcade.inchiostro, fontWeight: FontWeight.w600);
}

/// Mascotte con fumetto a fianco.
class PaleDice extends StatelessWidget {
  const PaleDice({super.key, required this.testo, this.umore = Umore.parla, this.lato = 72});
  final String testo;
  final Umore umore;
  final double lato;

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Mascotte(lato: lato, umore: umore),
        const SizedBox(width: 10),
        Expanded(child: Fumetto(testo: testo)),
      ]);
}

/// Testo che lampeggia come "PRESS START".
class Lampeggiante extends StatefulWidget {
  const Lampeggiante({super.key, required this.child});
  final Widget child;

  @override
  State<Lampeggiante> createState() => _LampeggianteState();
}

class _LampeggianteState extends State<Lampeggiante> {
  bool acceso = true;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (SpriteEsercizio.animazioniAttive) {
      _t = Timer.periodic(const Duration(milliseconds: 550), (_) => mounted ? setState(() => acceso = !acceso) : null);
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Opacity(opacity: acceso ? 1 : 0, child: widget.child);
}
