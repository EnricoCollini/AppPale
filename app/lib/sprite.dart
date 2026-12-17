// Animazioni pixel art degli esercizi, offline.
// assets/animazioni/indice.json (copia di shared/animazioni, lo stesso indice
// della webapp) dice per ogni esercizio quale animazione usare e, per ogni
// animazione, lo sprite sheet (frame 64x64 in fila), quanti frame e che fps.

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tema.dart';

class Animazione {
  const Animazione(this.file, this.nFrame, this.fps, this.larghezza, this.altezza);
  final String file;
  final int nFrame, fps, larghezza, altezza;
}

class IndiceAnimazioni {
  IndiceAnimazioni(this.esercizi, this.animazioni);
  final Map<String, String> esercizi;
  final Map<String, Animazione> animazioni;

  factory IndiceAnimazioni.daJson(String testo) {
    final d = jsonDecode(testo) as Map;
    final frame = (d['frame'] as List?) ?? [64, 64];
    return IndiceAnimazioni(
      {for (final e in ((d['esercizi'] as Map?) ?? {}).entries) e.key.toString(): e.value.toString()},
      {
        for (final e in ((d['animazioni'] as Map?) ?? {}).entries)
          e.key.toString(): Animazione(
            'assets/animazioni/${(e.value as Map)['file']}',
            (e.value as Map)['n_frame'] as int,
            ((e.value as Map)['fps'] as int?) ?? 10,
            frame[0] as int,
            frame[1] as int,
          ),
      },
    );
  }

  Animazione? per(String esercizioId) {
    final a = esercizi[esercizioId];
    return a == null ? null : animazioni[a];
  }

  static IndiceAnimazioni? _caricato;
  static IndiceAnimazioni? get caricato => _caricato;

  static Future<IndiceAnimazioni?> carica() async {
    if (_caricato != null) return _caricato;
    try {
      _caricato = IndiceAnimazioni.daJson(await rootBundle.loadString('assets/animazioni/indice.json', cache: false));
    } catch (_) {
      _caricato = null;
    }
    return _caricato;
  }
}

/// Sprite animato di un esercizio; niente se l'esercizio non ha animazione.
class SpriteEsercizio extends StatefulWidget {
  const SpriteEsercizio({super.key, required this.esercizioId, this.lato = 96, this.animata = true});
  final String esercizioId;
  final double lato;
  final bool animata;

  /// Spento nei test: un'animazione infinita non lascia mai "assestare" l'interfaccia.
  static bool animazioniAttive = true;

  @override
  State<SpriteEsercizio> createState() => _SpriteEsercizioState();
}

class _SpriteEsercizioState extends State<SpriteEsercizio> with SingleTickerProviderStateMixin {
  static final _immagini = <String, ui.Image>{};
  ui.Image? immagine;
  Animazione? anim;
  int frame = 0;
  Ticker? ticker;

  @override
  void initState() {
    super.initState();
    _prepara();
  }

  @override
  void didUpdateWidget(SpriteEsercizio old) {
    super.didUpdateWidget(old);
    if (old.esercizioId != widget.esercizioId) {
      ticker?.dispose();
      ticker = null;
      immagine = null;
      anim = null;
      frame = 0;
      _prepara();
    }
  }

  Future<void> _prepara() async {
    final indice = IndiceAnimazioni.caricato ?? await IndiceAnimazioni.carica();
    final a = indice?.per(widget.esercizioId);
    if (a == null || !mounted) return;
    var img = _immagini[a.file];
    if (img == null) {
      try {
        final dati = await rootBundle.load(a.file);
        final codec = await ui.instantiateImageCodec(dati.buffer.asUint8List());
        img = (await codec.getNextFrame()).image;
        _immagini[a.file] = img;
      } catch (_) {
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      anim = a;
      immagine = img;
    });
    if (widget.animata && SpriteEsercizio.animazioniAttive && a.nFrame > 1) {
      ticker = createTicker((trascorso) {
        final f = (trascorso.inMilliseconds * a.fps ~/ 1000) % a.nFrame;
        if (f != frame && mounted) setState(() => frame = f);
      })
        ..start();
    }
  }

  @override
  void dispose() {
    ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = anim, img = immagine;
    return Container(
      width: widget.lato,
      height: widget.lato,
      decoration: BoxDecoration(color: Arcade.bg2, border: Border.all(color: Arcade.bordo, width: 2)),
      child: a == null || img == null
          ? null
          : Semantics(
              label: "Animazione dell'esercizio",
              child: CustomPaint(painter: _Frame(img, a, frame)),
            ),
    );
  }
}

class _Frame extends CustomPainter {
  _Frame(this.img, this.a, this.frame);
  final ui.Image img;
  final Animazione a;
  final int frame;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH((frame * a.larghezza).toDouble(), 0, a.larghezza.toDouble(), a.altezza.toDouble());
    canvas.drawImageRect(img, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.none);
  }

  @override
  bool shouldRepaint(covariant _Frame old) => old.frame != frame || old.img != img;
}
