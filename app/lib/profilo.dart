// Profilo dell'account: nome, altezza, peso e misure nel tempo, sincronia
// del piano, uscita ed eliminazione di tutti i dati (richiesta da Google Play).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud.dart';
import 'diario.dart';
import 'mascotte.dart';
import 'tema.dart';

String descriviPiano(Json? p) {
  if (p == null) return 'nessun piano';
  final st = statoSedute(p);
  final nome = ((p['parametri'] as Map?)?['split_nome'] ?? 'piano').toString();
  return '$nome, ${st.completate} sedute fatte su ${st.pianificate}';
}

String dataCloud(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return 'in data sconosciuta';
  String due(int n) => n.toString().padLeft(2, '0');
  return 'il ${due(d.day)}/${due(d.month)}/${d.year} alle ${due(d.hour)}:${due(d.minute)}';
}

String dataBreve(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
}

String kg(num v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String messaggioErrore(Object e) => e is ErroreCloud ? e.messaggio : 'Qualcosa è andato storto: $e';

class PaginaProfilo extends StatefulWidget {
  const PaginaProfilo({
    super.key,
    required this.cloud,
    required this.statoCloud,
    required this.onEsci,
    required this.onElimina,
    required this.onSincronizza,
    this.onPeso,
    this.pesoPiano,
  });
  final Cloud cloud;
  final StatoCloud statoCloud;
  final Future<void> Function() onEsci, onSincronizza;
  final Future<void> Function({String? password}) onElimina;

  /// Peso nuovo (l'ultimo registrato): va anche nel piano.
  final void Function(double kg)? onPeso;
  final double? pesoPiano;

  @override
  State<PaginaProfilo> createState() => _PaginaProfiloState();
}

class _PaginaProfiloState extends State<PaginaProfilo> {
  bool lavoro = false;
  bool caricato = false;
  String? errore;
  Json profilo = {};
  List<Json> misure = [];

  @override
  void initState() {
    super.initState();
    _carica();
  }

  Future<void> _carica() async {
    try {
      final p = await widget.cloud.profilo();
      final m = await widget.cloud.misure();
      if (!mounted) return;
      setState(() {
        profilo = Map.of(p);
        misure = [...m]..sort((a, b) => a['data'].toString().compareTo(b['data'].toString()));
      });
    } catch (e) {
      if (mounted) setState(() => errore = 'Profilo non disponibile adesso (${messaggioErrore(e)})');
    } finally {
      if (mounted) setState(() => caricato = true);
    }
  }

  Future<void> _fai(Future<void> Function() f) async {
    setState(() {
      lavoro = true;
      errore = null;
    });
    try {
      await f();
    } catch (e) {
      errore = messaggioErrore(e);
    } finally {
      if (mounted) setState(() => lavoro = false);
    }
  }

  double? get pesoAttuale => misure.reversed.map((m) => numero(m['peso_kg'])).whereType<double>().firstOrNull ?? widget.pesoPiano;

  Future<void> _cambiaNome() async {
    final a = widget.cloud.account;
    final nuovo = await _chiediTesto(context, 'Come ti chiami', profilo['nome']?.toString() ?? a?.nome ?? '');
    if (nuovo == null || nuovo.trim().isEmpty) return;
    await _fai(() async {
      await widget.cloud.salvaProfilo({'nome': nuovo.trim()});
      setState(() => profilo['nome'] = nuovo.trim());
    });
  }

  Future<void> _cambiaAltezza() async {
    final v = await _chiediNumero(context, 'Altezza (cm)', numero(profilo['altezza_cm']), min: 100, max: 250);
    if (v == null) return;
    await _fai(() async {
      await widget.cloud.salvaProfilo({'altezza_cm': v});
      setState(() => profilo['altezza_cm'] = v);
    });
  }

  Future<void> _nuovaMisura() async {
    final m = await showDialog<Json>(context: context, builder: (_) => _DialogoMisura(peso: pesoAttuale));
    if (m == null) return;
    await _fai(() async {
      await widget.cloud.salvaMisura(m);
      setState(() {
        misure
          ..removeWhere((x) => x['data'] == m['data'])
          ..add(m)
          ..sort((a, b) => a['data'].toString().compareTo(b['data'].toString()));
      });
      final ultimo = numero(misure.last['peso_kg']);
      if (ultimo != null) widget.onPeso?.call(ultimo);
    });
  }

  Future<void> _togliMisura(Json m) async {
    await _fai(() async {
      await widget.cloud.eliminaMisura(m['data'].toString());
      setState(() => misure.remove(m));
    });
  }

  Future<void> _elimina() async {
    final a = widget.cloud.account;
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminare tutto?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Cancello il tuo account e tutti i tuoi dati: piani, diario delle sedute, misure e profilo, '
              'sul cloud e su questo telefono. Non si può annullare.\n\nSe vuoi tenere il piano, esportalo prima in JSON.'),
          if (a?.conPassword == true) ...[
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('password-elimina'),
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'La tua password, per conferma'),
            ),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Arcade.rosso),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Elimina tutto'),
          ),
        ],
      ),
    );
    final pw = password.text;
    if (ok != true) return;
    if (a?.conPassword == true && pw.isEmpty) {
      setState(() => errore = 'Serve la password per eliminare l\'account.');
      return;
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    await _fai(() async {
      await widget.onElimina(password: a?.conPassword == true ? pw : null);
      // fatto: si torna alla pagina di accesso
      nav.popUntil((r) => r.isFirst);
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.cloud.account;
    final st = widget.statoCloud;
    final testo = Theme.of(context).textTheme;
    final nome = profilo['nome']?.toString() ?? a?.nome;
    final altezza = numero(profilo['altezza_cm']);
    final peso = pesoAttuale;
    final bmi = (peso != null && altezza != null && altezza > 0) ? peso / math.pow(altezza / 100, 2) : null;
    final pesi = [
      for (final m in misure)
        if (numero(m['peso_kg']) != null) (m['data'].toString(), numero(m['peso_kg'])!),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('PROFILO')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PaleDice(
          umore: Umore.felice,
          testo: 'Ciao ${nome ?? 'campione'}! Segna il peso ogni tanto: lo uso anche per il prossimo ciclo.',
        ),
        const SizedBox(height: 12),
        if (errore != null) Riquadro(accento: Arcade.rosso, child: Text(errore!)),
        Riquadro(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('GIOCATORE', style: Arcade.titolo(8, color: Arcade.muted)),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(child: Text(nome ?? 'Senza nome', style: Arcade.titolo(11, color: Arcade.testo))),
              IconButton(tooltip: 'Cambia nome', onPressed: lavoro ? null : _cambiaNome, icon: const Icon(Icons.edit, size: 18)),
            ]),
            if (a?.email != null) Text(a!.email!),
            Text(a?.conPassword == true ? 'Accesso con email e password' : 'Accesso con Google', style: testo.bodySmall?.copyWith(color: Arcade.muted)),
          ]),
        ),
        Riquadro(
          accento: Arcade.ciano,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PARAMETRI', style: Arcade.titolo(8, color: Arcade.muted)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _Valore(etichetta: 'PESO', valore: peso == null ? '—' : '${kg(peso)} kg')),
              Expanded(
                child: InkWell(
                  onTap: lavoro ? null : _cambiaAltezza,
                  child: _Valore(etichetta: 'ALTEZZA ✎', valore: altezza == null ? 'tocca' : '${kg(altezza)} cm'),
                ),
              ),
              Expanded(child: _Valore(etichetta: 'BMI', valore: bmi == null ? '—' : bmi.toStringAsFixed(1))),
            ]),
            if (pesi.length >= 2) ...[
              const SizedBox(height: 12),
              SizedBox(height: 90, child: GraficoPeso(punti: pesi)),
              const SizedBox(height: 4),
              Text(_differenza(pesi), style: testo.bodySmall?.copyWith(color: Arcade.muted)),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: lavoro || !caricato ? null : _nuovaMisura,
              icon: const Icon(Icons.monitor_weight_outlined),
              label: const Text('SEGNA PESO E MISURE'),
            ),
            if (misure.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final m in misure.reversed.take(8))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text([
                    if (numero(m['peso_kg']) != null) '${kg(numero(m['peso_kg'])!)} kg',
                    if (numero(m['vita_cm']) != null) 'vita ${kg(numero(m['vita_cm'])!)} cm',
                  ].join(' · ')),
                  subtitle: Text(dataBreve(m['data'].toString())),
                  trailing: IconButton(
                    tooltip: 'Togli',
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: lavoro ? null : () => _togliMisura(m),
                  ),
                ),
            ],
          ]),
        ),
        Riquadro(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SALVATAGGIO', style: Arcade.titolo(8, color: Arcade.muted)),
            const SizedBox(height: 6),
            Text(st.sporco
                ? 'Modifiche da inviare: partono appena c\'è rete.'
                : st.sincronizzato == null
                    ? 'Ancora niente sul cloud.'
                    : 'Piano e diario salvati sul cloud ${dataCloud(st.sincronizzato!)}.'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: lavoro ? null : () => _fai(widget.onSincronizza),
              icon: const Icon(Icons.sync),
              label: const Text('SINCRONIZZA ORA'),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: lavoro
              ? null
              : () {
                  final nav = Navigator.of(context);
                  _fai(() async {
                    await widget.onEsci();
                    nav.popUntil((r) => r.isFirst);
                  });
                },
          icon: const Icon(Icons.logout),
          label: const Text('ESCI'),
        ),
        TextButton(
          onPressed: () => launchUrl(Uri.parse(urlPrivacy), mode: LaunchMode.externalApplication),
          child: const Text('Informativa sulla privacy'),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: lavoro ? null : _elimina,
          child: const Text('Elimina account e tutti i miei dati', style: TextStyle(color: Arcade.rosso)),
        ),
      ]),
    );
  }

  String _differenza(List<(String, double)> pesi) {
    final d = pesi.last.$2 - pesi.first.$2;
    final segno = d > 0 ? '+' : (d < 0 ? '−' : '±');
    return '$segno${kg(d.abs())} kg dal ${dataBreve(pesi.first.$1)}';
  }
}

class _Valore extends StatelessWidget {
  const _Valore({required this.etichetta, required this.valore});
  final String etichetta, valore;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(etichetta, style: Arcade.titolo(7, color: Arcade.muted)),
        const SizedBox(height: 4),
        Text(valore, style: Arcade.titolo(11, color: Arcade.giallo)),
      ]);
}

/// Linea del peso a pixel, come le barre dell'app.
class GraficoPeso extends StatelessWidget {
  const GraficoPeso({super.key, required this.punti});
  final List<(String, double)> punti;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PittorePeso(punti), size: Size.infinite);
}

class _PittorePeso extends CustomPainter {
  _PittorePeso(this.punti);
  final List<(String, double)> punti;

  @override
  void paint(Canvas canvas, Size size) {
    final v = punti.map((p) => p.$2).toList();
    var lo = v.reduce(math.min), hi = v.reduce(math.max);
    if (hi - lo < 1) {
      lo -= 0.5;
      hi += 0.5;
    }
    Offset pos(int i) => Offset(
          punti.length == 1 ? size.width / 2 : 6 + i * (size.width - 12) / (punti.length - 1),
          6 + (hi - v[i]) / (hi - lo) * (size.height - 12),
        );
    final linea = Paint()
      ..color = Arcade.ciano
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(pos(0).dx, pos(0).dy);
    for (var i = 1; i < punti.length; i++) {
      path.lineTo(pos(i).dx, pos(i).dy);
    }
    canvas.drawPath(path, linea);
    final punto = Paint()..color = Arcade.giallo;
    for (var i = 0; i < punti.length; i++) {
      canvas.drawRect(Rect.fromCenter(center: pos(i), width: 7, height: 7), punto);
    }
  }

  @override
  bool shouldRepaint(_PittorePeso old) => old.punti != punti;
}

class _DialogoMisura extends StatefulWidget {
  const _DialogoMisura({this.peso});
  final double? peso;

  @override
  State<_DialogoMisura> createState() => _DialogoMisuraState();
}

class _DialogoMisuraState extends State<_DialogoMisura> {
  late final peso = TextEditingController(text: widget.peso == null ? '' : kg(widget.peso!));
  final vita = TextEditingController();
  DateTime data = DateTime.now();
  String? errore;

  @override
  void dispose() {
    peso.dispose();
    vita.dispose();
    super.dispose();
  }

  void _ok() {
    final p = numero(peso.text.trim()), v = numero(vita.text.trim());
    if (p == null || p < 30 || p > 300) {
      setState(() => errore = 'Peso tra 30 e 300 kg');
      return;
    }
    if (vita.text.trim().isNotEmpty && (v == null || v < 40 || v > 200)) {
      setState(() => errore = 'Vita tra 40 e 200 cm');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'data': oggiIso(data),
      'peso_kg': arrotonda1(p),
      if (v != null) 'vita_cm': arrotonda1(v),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Peso e misure'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('misura-peso'),
            controller: peso,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Peso', suffixText: 'kg'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('misura-vita'),
            controller: vita,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Circonferenza vita (facoltativa)', suffixText: 'cm'),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('Data: ${dataBreve(oggiIso(data))}')),
            TextButton(
              onPressed: () async {
                final d = await showDatePicker(context: context, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime.now());
                if (d != null) setState(() => data = d);
              },
              child: const Text('Cambia'),
            ),
          ]),
          if (errore != null) Text(errore!, style: const TextStyle(color: Arcade.rosso)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          FilledButton(onPressed: _ok, child: const Text('Salva')),
        ],
      );
}

Future<String?> _chiediTesto(BuildContext context, String titolo, String iniziale) async {
  final c = TextEditingController(text: iniziale);
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(titolo),
      content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.words),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Salva')),
      ],
    ),
  );
  return r;
}

Future<double?> _chiediNumero(BuildContext context, String titolo, double? iniziale, {required double min, required double max}) async {
  final r = await _chiediTesto(context, titolo, iniziale == null ? '' : kg(iniziale));
  final v = numero(r?.trim());
  if (v == null || v < min || v > max) return null;
  return arrotonda1(v);
}
