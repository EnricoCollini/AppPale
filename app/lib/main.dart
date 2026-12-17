// AppPale Palestra: si importa il piano JSON generato dalla webapp, si
// registrano kg e ripetizioni serie per serie, e a fine ciclo si esporta il
// JSON da ricaricare nella webapp per generare il ciclo successivo.

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'archivio.dart';
import 'catalogo.dart';
import 'diario.dart';
import 'progressi.dart';
import 'seduta.dart';
import 'sprite.dart';
import 'tema.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AppPale());
}

class AppPale extends StatelessWidget {
  const AppPale({super.key, this.archivio});
  final Archivio? archivio;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AppPale',
      debugShowCheckedModeBanner: false,
      theme: Arcade.tema(),
      home: Home(archivio: archivio ?? Archivio()),
    );
  }
}

/// Stato condiviso: il piano e il suo salvataggio.
class Stato extends ChangeNotifier {
  Stato(this.archivio);
  final Archivio archivio;
  Json? piano;
  Catalogo? catalogo;
  bool caricato = false;
  Timer? _timer;

  Future<void> avvia() async {
    await IndiceAnimazioni.carica();
    try {
      catalogo = Catalogo.daJson(await rootBundle.loadString('assets/catalogo.json', cache: false));
    } catch (_) {
      catalogo = null; // senza catalogo restano le alternative del piano
    }
    piano = await archivio.carica();
    caricato = true;
    notifyListeners();
  }

  /// Da chiamare dopo ogni modifica al piano: ridisegna subito, salva dopo un attimo.
  void modificato({bool subito = false}) {
    notifyListeners();
    _timer?.cancel();
    if (subito) {
      salvaOra();
    } else {
      _timer = Timer(const Duration(milliseconds: 600), salvaOra);
    }
  }

  Future<void> salvaOra() async {
    _timer?.cancel();
    if (piano != null) await archivio.salva(piano!);
  }

  Future<void> sostituisci(Json nuovo) async {
    await salvaOra();
    await archivio.copiaDiSicurezza();
    piano = nuovo;
    await archivio.salva(nuovo);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class Home extends StatefulWidget {
  const Home({super.key, required this.archivio});
  final Archivio archivio;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final Stato stato = Stato(widget.archivio);
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stato.addListener(() => setState(() {}));
    stato.avvia();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) stato.salvaOra();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stato.salvaOra();
    stato.dispose();
    super.dispose();
  }

  void _avviso(String testo) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(testo)));

  Future<void> importa() async {
    try {
      final f = await FilePicker.pickFile(dialogTitle: 'Scegli il piano JSON');
      if (f == null) return;
      final dati = jsonDecode(await f.xFile.readAsString());
      if (!sembraUnPiano(dati)) {
        _avviso('Il file non sembra un piano di AppPale');
        return;
      }
      final nuovo = dati as Json;
      final vecchio = stato.piano;
      if (vecchio != null && mounted) {
        final st = statoSedute(vecchio);
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Sostituire il piano?'),
            content: Text(
              'Sul telefono c\'è un piano con ${st.completate} sedute completate. '
              'Il diario resta solo se è già nel file che importi: se non l\'hai esportato, fallo prima.\n\n'
              'Le ultime serie di ogni esercizio restano comunque in memoria.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sostituisci')),
            ],
          ),
        );
        if (ok != true) return;
      }
      completaEsitiDaDiario(nuovo);
      final n = ereditaMemoria(nuovo, vecchio);
      await stato.sostituisci(nuovo);
      setState(() => tab = 0);
      final st = statoSedute(nuovo);
      _avviso('Piano importato: ${st.pianificate} sedute${n > 0 ? ', memoria ripresa per $n esercizi' : ''}');
    } catch (e) {
      _avviso('Non riesco a leggere il file: $e');
    }
  }

  Future<void> esportaPiano() async {
    final piano = stato.piano;
    if (piano == null) return;
    await stato.salvaOra();
    final nome = nomeFileEsportazione(piano);
    final bytes = Uint8List.fromList(utf8.encode(esporta(piano)));
    if (!mounted) return;
    final scelta = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Esporta il piano con il diario'), subtitle: Text('Poi caricalo nella webapp con "Carica piano"')),
          ListTile(leading: const Icon(Icons.save_alt), title: const Text('Salva come file'), onTap: () => Navigator.pop(c, 'salva')),
          ListTile(leading: const Icon(Icons.share), title: const Text('Condividi (Drive, mail, WhatsApp…)'), onTap: () => Navigator.pop(c, 'condividi')),
        ]),
      ),
    );
    try {
      if (scelta == 'salva') {
        final uri = await FilePicker.saveFile(fileName: nome, bytes: bytes, mimeType: 'application/json', dialogTitle: 'Salva il piano');
        if (uri != null) _avviso('Salvato: $nome');
      } else if (scelta == 'condividi') {
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'application/json', name: nome)],
          fileNameOverrides: [nome],
          subject: 'Piano AppPale con diario',
        ));
      }
    } catch (e) {
      _avviso('Esportazione non riuscita: $e');
    }
  }

  /// Dopo aver chiuso una seduta: se il ciclo è finito, invita a esportare.
  Future<void> dopoEsito() async {
    final piano = stato.piano;
    if (piano == null || prossimoAllenamento(piano) != null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.emoji_events_outlined),
        title: const Text('Ciclo finito!'),
        content: const Text('Scarica il JSON con il diario e caricalo nella webapp sul PC: genererà il ciclo successivo partendo dai tuoi carichi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Dopo')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Esporta JSON')),
        ],
      ),
    );
    if (ok == true) await esportaPiano();
  }

  @override
  Widget build(BuildContext context) {
    if (!stato.caricato) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final piano = stato.piano;
    if (piano == null) return Benvenuto(onImporta: importa);

    final pagine = [
      TabOggi(stato: stato, onEsporta: esportaPiano, onEsito: dopoEsito),
      TabPiano(stato: stato, onEsito: dopoEsito),
      TabProgressi(piano: piano),
    ];
    final titoli = ['Allenamento', 'Piano', 'Progressi'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titoli[tab].toUpperCase()),
        actions: [
          IconButton(tooltip: 'Esporta JSON', icon: const Icon(Icons.upload_file), onPressed: esportaPiano),
          PopupMenuButton<String>(
            onSelected: (v) => v == 'importa' ? importa() : esportaPiano(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'importa', child: Text('Importa un piano')),
              PopupMenuItem(value: 'esporta', child: Text('Esporta JSON per la webapp')),
            ],
          ),
        ],
      ),
      body: pagine[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.fitness_center), label: 'Oggi'),
          NavigationDestination(icon: Icon(Icons.calendar_month), label: 'Piano'),
          NavigationDestination(icon: Icon(Icons.show_chart), label: 'Progressi'),
        ],
      ),
    );
  }
}

class Benvenuto extends StatelessWidget {
  const Benvenuto({super.key, required this.onImporta});
  final VoidCallback onImporta;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Center(child: SpriteEsercizio(esercizioId: 'back_squat_high_bar', lato: 160)),
            const SizedBox(height: 20),
            Text('APPPALE',
                style: t.headlineMedium?.copyWith(shadows: const [Shadow(color: Arcade.rosso, offset: Offset(3, 3))]),
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Genera il piano nella webapp sul PC, scaricalo con "Scarica JSON" e importalo qui. '
              'In palestra scrivi kg e ripetizioni di ogni serie; a fine ciclo esporti il JSON e lo ricarichi nella webapp.',
              style: t.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: onImporta, icon: const Icon(Icons.file_open), label: const Text('Importa il piano JSON')),
          ]),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- Oggi
class TabOggi extends StatelessWidget {
  const TabOggi({super.key, required this.stato, required this.onEsporta, required this.onEsito});
  final Stato stato;
  final VoidCallback onEsporta;
  final VoidCallback onEsito;

  @override
  Widget build(BuildContext context) {
    final piano = stato.piano!;
    final st = statoSedute(piano);
    final prossimo = prossimoAllenamento(piano);
    if (prossimo == null) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        Riquadro(
          accento: Arcade.giallo,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CICLO FINITO!', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('${st.completate} sedute completate, ${st.saltate} saltate. '
                  'Esporta il JSON e caricalo nella webapp per continuare la preparazione.'),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: onEsporta, icon: const Icon(Icons.upload_file), label: const Text('Esporta JSON')),
            ]),
          ),
        ),
      ]);
    }
    return SedutaView(
      key: ValueKey(prossimo.chiave),
      stato: stato,
      allenamento: prossimo,
      intestazione: Text('${st.completate + st.saltate}/${st.pianificate} sedute fatte',
          style: Theme.of(context).textTheme.labelMedium),
      onEsito: onEsito,
    );
  }
}

// ------------------------------------------------------------------- Piano
class TabPiano extends StatelessWidget {
  const TabPiano({super.key, required this.stato, required this.onEsito});
  final Stato stato;
  final VoidCallback onEsito;

  @override
  Widget build(BuildContext context) {
    final piano = stato.piano!;
    final cal = calendario(piano);
    final prossimo = prossimoAllenamento(piano);
    final perSettimana = <int, List<Allenamento>>{};
    for (final a in cal) {
      perSettimana.putIfAbsent(a.settimana, () => []).add(a);
    }
    final st = statoSedute(piano);
    final params = (piano['parametri'] as Map?) ?? {};
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      ListTile(
        title: Text(params['split_nome']?.toString() ?? 'Piano'),
        subtitle: Text('${params['settimane'] ?? perSettimana.length} settimane · ${st.completate} completate, ${st.saltate} saltate, ${st.daFare} da fare'),
      ),
      for (final w in perSettimana.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text('Settimana ${w.key}${w.value.first.tipo == 'scarico' ? ' · scarico' : ''}',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
        ),
        for (final a in w.value)
          ListTile(
            leading: IconaEsito(esito: statoInApp(a.seduta, a.settimana), prossimo: prossimo?.chiave == a.chiave),
            title: Text(a.nome),
            subtitle: Text([a.seduta['giorno'], '${esercizi(a.seduta).length} esercizi'].whereType<Object>().join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PaginaSeduta(stato: stato, allenamento: a, onEsito: onEsito),
            )),
          ),
      ],
    ]);
  }
}

class IconaEsito extends StatelessWidget {
  const IconaEsito({super.key, required this.esito, this.prossimo = false});
  final String? esito;
  final bool prossimo;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return switch (esito) {
      'completata' => Icon(Icons.check_circle, color: cs.primary),
      'saltata' => Icon(Icons.remove_circle_outline, color: cs.outline),
      'in_corso' => Icon(Icons.timelapse, color: cs.tertiary),
      _ => Icon(prossimo ? Icons.play_circle : Icons.radio_button_unchecked, color: prossimo ? cs.tertiary : cs.outlineVariant),
    };
  }
}
