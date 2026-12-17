// Fine seduta: card in stile arcade da scorrere e condividere (riepilogo,
// muscoli allenati, tonnellate "equivalenti") e la seduta come testo.
// Ogni card si può anche salvare nella galleria del telefono.

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'diario.dart';
import 'mascotte.dart';
import 'sessione.dart';
import 'sprite.dart';
import 'tema.dart';

const _larghezzaCard = 340.0, _altezzaCard = 520.0;

class PaginaRiepilogo extends StatefulWidget {
  const PaginaRiepilogo({super.key, required this.piano, required this.allenamento});
  final Json piano;
  final Allenamento allenamento;

  @override
  State<PaginaRiepilogo> createState() => _PaginaRiepilogoState();
}

class _PaginaRiepilogoState extends State<PaginaRiepilogo> {
  final pagine = PageController();
  final chiavi = [GlobalKey(), GlobalKey(), GlobalKey()];
  int pagina = 0;
  late final Sessione s = sessioneDi(widget.piano, widget.allenamento);

  void _avviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  String get _nomeCard => 'paleapp-${['riepilogo', 'muscoli', 'tonnellate'][pagina]}-${s.data ?? oggiIso()}';

  Future<Uint8List> _pngCard() async {
    final boundary = chiavi[pagina].currentContext!.findRenderObject() as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 3);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  Future<void> _condividiCard() async {
    try {
      final nome = '$_nomeCard.png';
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(await _pngCard(), mimeType: 'image/png', name: nome)],
        fileNameOverrides: [nome],
      ));
    } catch (e) {
      _avviso('Condivisione non riuscita: $e');
    }
  }

  /// Salva la card visibile nella galleria del telefono, album "PaleApp".
  Future<void> _salvaCard() async {
    try {
      final png = await _pngCard();
      if (!await Gal.hasPermission(toAlbum: true) && !await Gal.requestPermission(toAlbum: true)) {
        _avviso('Serve il permesso per salvare nella galleria');
        return;
      }
      await Gal.putImageBytes(png, album: 'PaleApp', name: _nomeCard);
      _avviso('Card salvata nella galleria (album PaleApp)');
    } on GalException catch (e) {
      _avviso('Salvataggio non riuscito: ${e.type.message}');
    } catch (e) {
      _avviso('Salvataggio non riuscito: $e');
    }
  }

  Future<void> _testo() async {
    final testo = testoSessione(s);
    final scelta = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('LA SEDUTA IN TESTO', style: Theme.of(c).textTheme.titleSmall),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.5),
              child: SingleChildScrollView(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  color: Arcade.bg2,
                  child: SelectableText(testo, style: const TextStyle(fontSize: 15, height: 1.4)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c, 'copia'), child: const Text('COPIA'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: () => Navigator.pop(c, 'condividi'), child: const Text('CONDIVIDI'))),
            ]),
          ]),
        ),
      ),
    );
    if (scelta == 'copia') {
      await Clipboard.setData(ClipboardData(text: testo));
      _avviso('Copiato');
    } else if (scelta == 'condividi') {
      await SharePlus.instance.share(ShareParams(text: testo, subject: 'Seduta ${s.nome}'));
    }
  }

  @override
  void dispose() {
    pagine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = [CardRiepilogo(s: s), CardMuscoli(s: s), CardTonnellate(s: s)];
    return Scaffold(
      appBar: AppBar(title: const Text('SEDUTA FATTA!')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: PageView(
              controller: pagine,
              onPageChanged: (i) => setState(() => pagina = i),
              children: [
                for (var i = 0; i < card.length; i++)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: FittedBox(
                        child: RepaintBoundary(key: chiavi[i], child: card[i]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < card.length; i++)
              Container(width: 10, height: 10, margin: const EdgeInsets.all(4), color: i == pagina ? Arcade.giallo : Arcade.bordo),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              Expanded(child: OutlinedButton(onPressed: _testo, child: const _Etichetta('TESTO'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton(onPressed: _salvaCard, child: const _Etichetta('SALVA'))),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(onPressed: _condividiCard, child: const _Etichetta('CONDIVIDI'))),
            ]),
          ),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('FINE')),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- le card
class _Card extends StatelessWidget {
  const _Card({required this.children, this.accento = Arcade.giallo});
  final List<Widget> children;
  final Color accento;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _larghezzaCard,
      height: _altezzaCard,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(
        color: Arcade.bg2,
        border: Border.all(color: accento, width: 3),
        boxShadow: const [BoxShadow(color: Arcade.ombra, offset: Offset(6, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

class LogoPaleApp extends StatelessWidget {
  const LogoPaleApp({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => Text(
        'PALEAPP',
        style: Arcade.titolo(size).copyWith(shadows: const [Shadow(color: Arcade.rosso, offset: Offset(3, 3))], height: 1.2),
      );
}

Widget _testata(Sessione s, String sottotitolo, Color colore) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const PaleFermo(lato: 30),
        const SizedBox(width: 8),
        const LogoPaleApp(),
        const Spacer(),
        Text(dataLeggibile(s.data), style: Arcade.titolo(7, color: Arcade.muted)),
      ]),
      const SizedBox(height: 8),
      Text(sottotitolo, style: Arcade.titolo(8, color: colore)),
      const SizedBox(height: 12),
    ]);

class _Numero extends StatelessWidget {
  const _Numero(this.valore, this.etichetta, this.colore);
  final String valore, etichetta;
  final Color colore;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: Arcade.card, border: Border.all(color: Arcade.bordo, width: 2)),
          child: Column(children: [
            Text(valore, style: Arcade.titolo(13, color: colore)),
            const SizedBox(height: 2),
            Text(etichetta, style: Arcade.titolo(6, color: Arcade.muted)),
          ]),
        ),
      );
}

class CardRiepilogo extends StatelessWidget {
  const CardRiepilogo({super.key, required this.s});
  final Sessione s;

  @override
  Widget build(BuildContext context) {
    const maxRighe = 7;
    final lista = s.esercizi.take(maxRighe).toList();
    return _Card(children: [
      _testata(s, '★ SESSIONE COMPLETATA ★', Arcade.ciano),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (s.esercizi.isNotEmpty) SpriteEsercizio(esercizioId: s.esercizi.first.id, lato: 64),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.nome.toUpperCase(), style: Arcade.titolo(11, color: Arcade.testo)),
            const SizedBox(height: 4),
            Text('SETTIMANA ${s.settimana}', style: Arcade.titolo(7, color: Arcade.muted)),
          ]),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        _Numero('${s.serie}', 'SERIE', Arcade.giallo),
        const SizedBox(width: 6),
        _Numero('${s.ripetizioni}', 'REPS', Arcade.ciano),
        const SizedBox(width: 6),
        _Numero(tonnellate(s.tonnellaggio), 'TONN.', Arcade.rosso),
      ]),
      const SizedBox(height: 12),
      for (final e in lista)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e.record ? '★ ' : ''}${e.nome}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: Arcade.corpo, fontSize: 15, fontWeight: FontWeight.w600, color: e.record ? Arcade.giallo : Arcade.testo)),
            Text(
              e.serie.map((x) => numero(x['kg']) == null || numero(x['kg']) == 0 ? '${x['ripetizioni']}' : '${_kg(x['kg'])}×${x['ripetizioni']}').join('  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Arcade.titolo(7, color: Arcade.muted),
            ),
          ]),
        ),
      if (s.esercizi.length > maxRighe) Text('+ ${s.esercizi.length - maxRighe} esercizi', style: Arcade.titolo(7, color: Arcade.muted)),
      const Spacer(),
      if (s.record.isNotEmpty) Text('★ ${s.record.length} NUOVI RECORD', style: Arcade.titolo(8, color: Arcade.giallo)),
    ]);
  }
}

String _kg(dynamic v) {
  final n = numero(v);
  if (n == null) return '';
  return (n == n.roundToDouble() ? n.toInt().toString() : n.toString()).replaceAll('.', ',');
}

class CardMuscoli extends StatelessWidget {
  const CardMuscoli({super.key, required this.s});
  final Sessione s;

  @override
  Widget build(BuildContext context) {
    final gruppi = s.seriePerGruppo.entries.where((g) => g.value >= 0.5).toList()..sort((a, b) => b.value.compareTo(a.value));
    final massimo = gruppi.isEmpty ? 1.0 : gruppi.first.value;
    return _Card(accento: Arcade.rosso, children: [
      _testata(s, 'MUSCOLI ALLENATI', Arcade.rosso),
      Center(child: SizedBox(width: 240, height: 200, child: CustomPaint(painter: CorpoPixel(s.seriePerGruppo)))),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('DAVANTI', style: Arcade.titolo(6, color: Arcade.muted)),
        const SizedBox(width: 70),
        Text('DIETRO', style: Arcade.titolo(6, color: Arcade.muted)),
      ]),
      const SizedBox(height: 12),
      for (final g in gruppi.take(6))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            SizedBox(width: 110, child: Text(etichetteGruppi[g.key] ?? g.key, style: const TextStyle(fontFamily: Arcade.corpo, fontSize: 14, color: Arcade.testo))),
            Expanded(child: BarraABlocchi(valore: g.value / massimo, colore: coloreIntensita(g.value), altezza: 10)),
            SizedBox(width: 40, child: Text(_kg(g.value), textAlign: TextAlign.right, style: Arcade.titolo(7, color: Arcade.testo))),
          ]),
        ),
      const Spacer(),
      Text('PATTERN: ${s.pattern.where((p) => p != 'Isolamento').join(' · ').toUpperCase()}',
          maxLines: 2, overflow: TextOverflow.ellipsis, style: Arcade.titolo(6, color: Arcade.ciano)),
    ]);
  }
}

class CardTonnellate extends StatelessWidget {
  const CardTonnellate({super.key, required this.s});
  final Sessione s;

  static const frasi = ['OTTIMO LAVORO!', 'LIVELLO SUPERATO!', 'COMBO PERFETTA!', 'SESSIONE DA BOSS!'];

  @override
  Widget build(BuildContext context) {
    final (n, nome, emoji) = equivalenza(s.tonnellaggio);
    final frase = frasi[(s.data ?? s.nome).hashCode.abs() % frasi.length];
    final punti = s.tonnellaggio.round().toString().padLeft(7, '0');
    return _Card(accento: Arcade.ciano, children: [
      _testata(s, frase, Arcade.giallo),
      Center(child: Text('HAI SOLLEVATO', style: Arcade.titolo(9, color: Arcade.muted))),
      const SizedBox(height: 10),
      Center(child: Text('${tonnellate(s.tonnellaggio)} T', style: Arcade.titolo(34, color: Arcade.giallo).copyWith(shadows: const [Shadow(color: Arcade.rosso, offset: Offset(4, 4))]))),
      const SizedBox(height: 18),
      Center(child: Text(emoji, style: const TextStyle(fontSize: 72))),
      const SizedBox(height: 12),
      Center(
        child: Text('come ${quante(n)} $nome', textAlign: TextAlign.center, style: const TextStyle(fontFamily: Arcade.corpo, fontSize: 22, fontWeight: FontWeight.w600, color: Arcade.testo)),
      ),
      const Spacer(),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(color: Arcade.card, border: Border.all(color: Arcade.bordo, width: 2)),
        child: Column(children: [
          Text('SCORE', style: Arcade.titolo(7, color: Arcade.muted)),
          const SizedBox(height: 4),
          Text(punti, style: Arcade.titolo(18, color: Arcade.ciano)),
          if (s.record.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('★ NEW HIGH SCORE ★', style: Arcade.titolo(8, color: Arcade.giallo)),
          ],
        ]),
      ),
    ]);
  }
}

// ------------------------------------------------------------- corpo pixel
Color coloreIntensita(double serie) {
  if (serie <= 0) return Arcade.morbido;
  if (serie < 2) return const Color(0xFF8A7230);
  if (serie < 4) return Arcade.giallo;
  if (serie < 7) return const Color(0xFFFF9A3C);
  return Arcade.rosso;
}

const _davanti = [
  '....HHHH....',
  '....HHHH....',
  '....HHHH....',
  '.....HH.....',
  '..TTTTTTTT..',
  '.SAPPPPPPAS.',
  '.SAPPPPPPAS.',
  '.BB.PPPP.BB.',
  '.BB.CCCC.BB.',
  '.FF.CCCC.FF.',
  '.FF.CCCC.FF.',
  '.hh.CCCC.hh.',
  '...DDDDDD...',
  '...QQ..QQ...',
  '...QQ..QQ...',
  '...QQ..QQ...',
  '...QQ..QQ...',
  '...kk..kk...',
  '...VV..VV...',
  '...VV..VV...',
  '..fff..fff..',
];

const _dietro = [
  '....HHHH....',
  '....HHHH....',
  '....HHHH....',
  '.....HH.....',
  '..TTTTTTTT..',
  '.SLTTTTTTLS.',
  '.SLWWWWWWLS.',
  '.RR.WWWW.RR.',
  '.RR.WWWW.RR.',
  '.FF.EEEE.FF.',
  '.FF.EEEE.FF.',
  '.hh.EEEE.hh.',
  '...GGGGGG...',
  '...GG..GG...',
  '...MM..MM...',
  '...MM..MM...',
  '...MM..MM...',
  '...kk..kk...',
  '...VV..VV...',
  '...VV..VV...',
  '..fff..fff..',
];

const _zone = {
  'T': 'trapezio',
  'S': 'deltoidi_laterali',
  'A': 'deltoidi_anteriori',
  'L': 'deltoidi_posteriori',
  'P': 'pettorali',
  'B': 'bicipiti',
  'R': 'tricipiti',
  'C': 'addome',
  'F': 'avambracci',
  'D': 'adduttori',
  'Q': 'quadricipiti',
  'V': 'polpacci',
  'W': 'dorsali',
  'E': 'erettori',
  'G': 'glutei',
  'M': 'femorali',
};

/// Omino a blocchi, davanti e dietro, con i muscoli colorati per serie fatte.
class CorpoPixel extends CustomPainter {
  CorpoPixel(this.serie);
  final Map<String, double> serie;

  @override
  void paint(Canvas canvas, Size size) {
    const colonne = 12, righe = 21, spazio = 2;
    final lato = (size.height / righe).floorToDouble().clamp(1.0, (size.width / (colonne * 2 + spazio)).floorToDouble());
    final larghezza = lato * (colonne * 2 + spazio);
    final x0 = (size.width - larghezza) / 2;
    final pelle = Paint()..color = const Color(0xFF4A4078);
    for (final (vista, dx) in [(_davanti, 0), (_dietro, colonne + spazio)]) {
      for (var r = 0; r < vista.length; r++) {
        for (var c = 0; c < vista[r].length; c++) {
          final ch = vista[r][c];
          if (ch == '.') continue;
          final gruppo = _zone[ch];
          final p = gruppo == null ? pelle : (Paint()..color = coloreIntensita(serie[gruppo] ?? 0));
          canvas.drawRect(Rect.fromLTWH(x0 + (c + dx) * lato, r * lato, lato - 1, lato - 1), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CorpoPixel old) => old.serie != serie;
}

/// Testo di un bottone che si rimpicciolisce invece di andare a capo.
class _Etichetta extends StatelessWidget {
  const _Etichetta(this.testo);
  final String testo;
  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(testo, maxLines: 1));
}
