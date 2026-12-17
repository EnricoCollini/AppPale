// AppPale Arcade: l'app completa. L'onboarding raccoglie il profilo, il
// motore del builder (lib/motore, lo stesso della webapp) genera il piano sul
// telefono, in palestra si registrano kg e ripetizioni serie per serie, a fine
// settimana c'è il recap e a fine ciclo il ciclo successivo si genera qui,
// senza PC né connessione. Import/export del JSON restano come copia e per
// usare il piano con la webapp.

import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'accesso.dart';
import 'profilo.dart';
import 'adatta.dart';
import 'archivio.dart';
import 'catalogo.dart';
import 'cloud.dart';
import 'diario.dart';
import 'mascotte.dart';
import 'motore/motore.dart';
import 'nuovo_ciclo.dart';
import 'onboarding.dart';
import 'progressi.dart';
import 'recap.dart';
import 'seduta.dart';
import 'sprite.dart';
import 'tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // senza google-services.json (build di prova) Firebase non parte e l'app
  // va solo offline; con Firebase si entra solo con un account
  final cloud = await CloudFirebase.avvia();
  runApp(AppPale(cloud: cloud));
}

class AppPale extends StatelessWidget {
  const AppPale({super.key, this.archivio, this.cloud});
  final Archivio? archivio;
  final Cloud? cloud;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AppPale Arcade',
      debugShowCheckedModeBanner: false,
      theme: Arcade.tema(),
      home: cloud == null ? Home(archivio: archivio ?? Archivio()) : PortaAccesso(cloud: cloud!, archivio: archivio ?? Archivio()),
    );
  }
}

/// Senza account la pagina di accesso, con l'account l'app con i suoi dati.
class PortaAccesso extends StatelessWidget {
  const PortaAccesso({super.key, required this.cloud, required this.archivio});
  final Cloud cloud;
  final Archivio archivio;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Account?>(
      stream: cloud.cambiAccount,
      initialData: cloud.account,
      builder: (context, snap) {
        final a = snap.data;
        if (a == null) return PaginaAccesso(cloud: cloud);
        return Home(key: ValueKey(a.uid), archivio: archivio.perUtente(a.uid), cloud: cloud);
      },
    );
  }
}

/// Stato condiviso: il piano e il suo salvataggio.
class Stato extends ChangeNotifier {
  Stato(this.archivio, [this.cloud]);
  final Archivio archivio;

  /// Account e copia sul cloud (null: build senza Firebase).
  final Cloud? cloud;
  StatoCloud statoCloud = StatoCloud();
  Timer? _timerCloud;
  bool sincronizzando = false;
  Json? piano;
  Catalogo? catalogo;
  bool caricato = false;
  Timer? _timer;

  Future<void> avvia() async {
    unawaited(Motore.carica().then((_) {}, onError: (_) {}));
    await IndiceAnimazioni.carica();
    try {
      catalogo = Catalogo.daJson(await rootBundle.loadString('assets/catalogo.json', cache: false));
    } catch (_) {
      catalogo = null; // senza catalogo restano le alternative del piano
    }
    piano = await archivio.carica();
    primaAdattamento = await archivio.caricaPrimaAdattamento();
    statoCloud = StatoCloud.daJson(await archivio.leggiStatoCloud());
    caricato = true;
    notifyListeners();
  }

  /// Da chiamare dopo ogni modifica al piano: ridisegna subito, salva dopo un attimo.
  void modificato({bool subito = false}) {
    _segnaCambio();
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
    if (chiuso) return;
    if (piano != null) await archivio.salva(piano!);
    if (statoCloud.sporco) {
      await archivio.scriviStatoCloud(statoCloud.toJson());
      if (!_finito) _timerCloud ??= Timer(const Duration(seconds: 4), inviaCloud);
    }
  }

  // ------------------------------------------------------------ cloud
  void _segnaCambio() {
    statoCloud
      ..sporco = true
      ..modificatoIl = adessoUtc();
  }

  /// Manda il piano sul cloud se è cambiato (offline resta in coda in Firestore).
  Future<void> inviaCloud() async {
    _timerCloud?.cancel();
    _timerCloud = null;
    final c = cloud, p = piano;
    if (chiuso || c == null || c.account == null || p == null || !statoCloud.sporco) return;
    final quando = statoCloud.modificatoIl ?? adessoUtc();
    try {
      await c.carica(p, quando);
      statoCloud
        ..sincronizzato = quando
        ..sporco = false
        ..ricominciato = false;
      await archivio.scriviStatoCloud(statoCloud.toJson());
    } catch (_) {
      // riprova al prossimo salvataggio
    }
  }

  /// Confronta telefono e cloud. Ritorna la copia del cloud quando sono
  /// cambiati tutti e due (la scelta la fa la persona), altrimenti null.
  Future<CopiaCloud?> sincronizza() async {
    final c = cloud;
    if (c == null || c.account == null || sincronizzando) return null;
    sincronizzando = true;
    notifyListeners();
    try {
      final remoto = await c.scarica();
      switch (decidi(locale: piano, remoto: remoto, st: statoCloud)) {
        case Azione.niente:
          if (remoto != null && piano != null) {
            statoCloud
              ..sincronizzato = remoto.modificatoIl
              ..sporco = false;
            await archivio.scriviStatoCloud(statoCloud.toJson());
          }
        case Azione.invia:
          if (!statoCloud.sporco) _segnaCambio();
          await inviaCloud();
        case Azione.prendi:
          await prendiDalCloud(remoto!);
        case Azione.conflitto:
          return remoto;
      }
      return null;
    } catch (_) {
      return null; // offline o cloud non raggiungibile: si riprova più tardi
    } finally {
      sincronizzando = false;
      notifyListeners();
    }
  }

  Future<void> prendiDalCloud(CopiaCloud remoto) async {
    await salvaOra();
    if (piano != null) await archivio.copiaDiSicurezza();
    piano = remoto.piano;
    await archivio.salva(remoto.piano);
    statoCloud = StatoCloud(sincronizzato: remoto.modificatoIl, modificatoIl: remoto.modificatoIl);
    await archivio.scriviStatoCloud(statoCloud.toJson());
    notifyListeners();
  }

  /// Conflitto risolto tenendo il piano del telefono: sovrascrive il cloud.
  Future<void> tieniTelefono() async {
    _segnaCambio();
    await inviaCloud();
    notifyListeners();
  }

  /// Esce dall'account: il piano resta sul telefono (nella cartella di quell'account).
  Future<void> esci() async {
    await salvaOra();
    await inviaCloud();
    chiuso = true;
    _timerCloud?.cancel();
    await cloud?.esci();
  }

  /// Cancella tutto: dati sul cloud, account e file sul telefono.
  Future<void> eliminaAccount({String? password}) async {
    _timer?.cancel();
    _timerCloud?.cancel();
    final c = cloud;
    if (c == null) return;
    chiuso = true;
    try {
      await c.eliminaTutto(password: password);
    } catch (_) {
      chiuso = false;
      rethrow;
    }
    await archivio.cancellaTutto();
  }

  /// Dopo "esci" o "elimina" non si scrive più niente.
  bool chiuso = false;

  /// Peso nuovo dal profilo: va anche nel profilo del piano, così il
  /// prossimo ciclo parte dal peso di adesso.
  void aggiornaPeso(double kg) {
    final p = piano;
    if (p == null) return;
    final profilo = p['profilo'];
    if (profilo is! Map || numero(profilo['peso_kg']) == kg) return;
    profilo['peso_kg'] = kg;
    modificato();
  }

  Future<void> sostituisci(Json nuovo) async {
    await salvaOra();
    await archivio.copiaDiSicurezza();
    await archivio.cancellaPrimaAdattamento();
    primaAdattamento = null;
    piano = nuovo;
    await archivio.salva(nuovo);
    _segnaCambio();
    statoCloud.ricominciato = false;
    await salvaOra();
    unawaited(inviaCloud());
    notifyListeners();
  }

  /// Il piano prima dell'ultimo adattamento (per annullarlo), se c'è.
  Json? primaAdattamento;

  /// Stesso piano adattato: tiene la versione di prima per "annulla".
  Future<void> adatta(Json nuovo) async {
    await salvaOra();
    final vecchio = piano;
    if (vecchio != null) {
      await archivio.salvaPrimaAdattamento(vecchio);
      primaAdattamento = vecchio;
    }
    piano = nuovo;
    await archivio.salva(nuovo);
    _segnaCambio();
    await salvaOra();
    unawaited(inviaCloud());
    notifyListeners();
  }

  /// Si può annullare finché dopo l'adattamento non si è registrato nulla
  /// nelle settimane cambiate.
  bool get puoAnnullare {
    final p = piano, prima = primaAdattamento;
    if (p == null || prima == null) return false;
    final ultimo = ((p['adattamenti'] as List?) ?? const []).lastOrNull as Map?;
    if (ultimo == null) return false;
    final dalla = intero(ultimo['settimana']) ?? 1;
    return !calendario(p).any((a) => a.settimana >= dalla && esitoSeduta(a.seduta, a.settimana) != null);
  }

  Future<void> annullaAdattamento() async {
    final prima = primaAdattamento;
    if (prima == null) return;
    piano = prima;
    primaAdattamento = null;
    await archivio.salva(prima);
    await archivio.cancellaPrimaAdattamento();
    _segnaCambio();
    await salvaOra();
    notifyListeners();
  }

  /// Torna all'onboarding (il piano attuale resta nella copia di sicurezza).
  Future<void> ricomincia() async {
    await salvaOra();
    await archivio.archivia();
    piano = null;
    statoCloud
      ..ricominciato = true
      ..sporco = false;
    await archivio.scriviStatoCloud(statoCloud.toJson());
    if (cloud?.account != null) {
      try {
        await cloud!.archiviaPiano();
      } catch (_) {}
    }
    notifyListeners();
  }

  bool _finito = false;

  @override
  void dispose() {
    _finito = true;
    _timer?.cancel();
    _timerCloud?.cancel();
    super.dispose();
  }
}

class Home extends StatefulWidget {
  const Home({super.key, required this.archivio, this.cloud});
  final Archivio archivio;
  final Cloud? cloud;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final Stato stato = Stato(widget.archivio, widget.cloud);
  int tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stato.addListener(() => setState(() {}));
    stato.avvia().then((_) => sincronizza());
  }

  /// Telefono e cloud: se sono cambiati tutti e due chiede quale tenere.
  Future<void> sincronizza({bool avvisa = false}) async {
    final remoto = await stato.sincronizza();
    if (!mounted) return;
    if (remoto == null) {
      if (avvisa) _avviso('Piano sincronizzato');
      return;
    }
    final scelta = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: const Text('Due versioni del piano'),
        content: Text('Il piano sul telefono e quello salvato sul cloud sono diversi.\n\n'
            'Telefono: ${descriviPiano(stato.piano)}\nCloud: ${descriviPiano(remoto.piano)} (salvato ${dataCloud(remoto.modificatoIl)})\n\n'
            'Quello che non tieni resta in una copia di sicurezza sul telefono.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'cloud'), child: const Text('Usa il cloud')),
          FilledButton(onPressed: () => Navigator.pop(c, 'telefono'), child: const Text('Tieni il telefono')),
        ],
      ),
    );
    if (scelta == 'cloud') {
      await stato.prendiDalCloud(remoto);
      _avviso('Piano preso dal cloud');
    } else if (scelta == 'telefono') {
      await stato.tieniTelefono();
      _avviso('Piano del telefono salvato sul cloud');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.inactive) stato.salvaOra().then((_) => stato.inviaCloud());
    if (s == AppLifecycleState.resumed) sincronizza();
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

  /// Dopo aver chiuso una seduta: se il ciclo è finito, propone il ciclo successivo.
  Future<void> dopoEsito() async {
    // seduta chiusa: va subito sul cloud
    unawaited(stato.salvaOra().then((_) => stato.inviaCloud()));
    final piano = stato.piano;
    if (piano == null || prossimoAllenamento(piano) != null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.emoji_events_outlined),
        title: const Text('CICLO FINITO!'),
        content: const Text('Hai chiuso tutte le sedute. Vediamo com\'è andata e preparo il ciclo successivo partendo dai tuoi carichi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Dopo')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Nuovo ciclo')),
        ],
      ),
    );
    if (ok == true) await nuovoCiclo();
  }

  /// Fine ciclo (o ripianificazione da [daSettimana]) con il motore sul telefono.
  Future<void> nuovoCiclo({int? daSettimana}) async {
    final piano = stato.piano;
    if (piano == null) return;
    await stato.salvaOra();
    if (!mounted) return;
    final fatto = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaginaNuovoCiclo(piano: piano, daSettimana: daSettimana, onNuovoPiano: stato.sostituisci),
    ));
    if (fatto == true && mounted) {
      setState(() => tab = 0);
      _avviso(daSettimana == null ? 'Nuovo ciclo pronto: si riparte!' : 'Piano adattato: si riparte dalla prossima seduta');
    }
  }

  /// Recap di fine settimana: mantieni (un tocco) o adatta da qui.
  /// Anche con "mantieni" lo scarico si sposta se il volume fatto o la
  /// fatica lo chiedono (scarico dinamico).
  Future<void> recapMantieni(int settimana, String fatica) async {
    final piano = stato.piano!;
    final scaricoPrima = prossimoScarico(piano, settimana);
    salvaRecap(piano, datiRecap(piano, settimana), fatica: fatica, scelta: 'mantieni');
    stato.modificato(subito: true);
    Json? nuovo;
    try {
      final m = await Motore.carica();
      nuovo = m.riprogrammaScarico(copia(piano), dalla: settimana + 1, volumePct: volumiFatti(piano, settimana + 1), fatica: fatica);
    } catch (_) {
      nuovo = null; // se il motore non ce la fa il piano resta com'è
    }
    if (nuovo != null) {
      await stato.adatta(nuovo);
      final dopo = prossimoScarico(nuovo, settimana);
      if (dopo == null) {
        _avviso('Hai già scaricato abbastanza: niente scarico fino alla fine del piano.');
      } else if (scaricoPrima == null || dopo < scaricoPrima) {
        _avviso('Ti serve recuperare: scarico anticipato alla settimana $dopo.');
      } else {
        _avviso('Settimana leggera = mezzo scarico: lo scarico si sposta alla settimana $dopo.');
      }
    } else {
      _avviso('Si continua con il piano: settimana ${settimana + 1}!');
    }
  }

  Future<void> recapAdatta(int settimana, String fatica) async {
    final piano = stato.piano!;
    salvaRecap(piano, datiRecap(piano, settimana), fatica: fatica, scelta: 'adatta');
    stato.modificato(subito: true);
    await adatta(dalla: settimana + 1, fatica: fatica);
  }

  /// Adatta lo stesso piano dalla settimana [dalla] (dall'ultima settimana si passa al ciclo successivo).
  Future<void> adatta({int? dalla, String? fatica}) async {
    final piano = stato.piano;
    if (piano == null) return;
    final sett = settimanePiano(piano);
    dalla ??= (settimanaInCorso(piano) ?? sett.last.$1) + 1;
    if (dalla > sett.last.$1) return nuovoCiclo(daSettimana: dalla - 1);
    await stato.salvaOra();
    if (!mounted) return;
    final fatto = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PaginaAdatta(piano: piano, dalla: dalla!, fatica: fatica ?? faticaSettimana(piano, dalla - 1), onAdattato: stato.adatta),
    ));
    if (fatto == true && mounted) {
      setState(() => tab = 0);
      final a = ((stato.piano?['adattamenti'] as List?) ?? const []).lastOrNull as Map?;
      _avviso(a?['tipo'] == 'ponte' ? 'Settimana ponte pronta: poi si torna al piano!' : 'Piano adattato dalla settimana $dalla!');
    }
  }

  Future<void> annullaAdattamento() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Annullare l\'adattamento?'),
        content: const Text('Torni al piano com\'era prima dell\'ultimo adattamento. Il diario delle settimane fatte resta.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Annulla adattamento')),
        ],
      ),
    );
    if (ok == true) {
      await stato.annullaAdattamento();
      _avviso('Adattamento annullato: piano di prima ripristinato.');
    }
  }

  Future<void> apriProfilo() async {
    await stato.salvaOra();
    if (!mounted || stato.cloud == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PaginaProfilo(
        cloud: stato.cloud!,
        statoCloud: stato.statoCloud,
        pesoPiano: numero((stato.piano?['profilo'] as Map?)?['peso_kg']),
        onPeso: stato.aggiornaPeso,
        onEsci: stato.esci,
        onElimina: stato.eliminaAccount,
        onSincronizza: () => sincronizza(avvisa: true),
      ),
    ));
    if (mounted) setState(() {});
  }

  Future<void> ricomincia() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ricominciare da capo?'),
        content: const Text('Rifai l\'onboarding e generi un piano nuovo. Il piano attuale resta in una copia di sicurezza: '
            'se vuoi tenerlo, esportalo prima.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ricomincia')),
        ],
      ),
    );
    if (ok == true) await stato.ricomincia();
  }

  @override
  Widget build(BuildContext context) {
    if (!stato.caricato) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final piano = stato.piano;
    if (piano == null) {
      return Onboarding(
        onImporta: importa,
        onProfilo: stato.cloud?.account == null ? null : apriProfilo,
        onPiano: (p) async {
          await stato.sostituisci(p);
          if (mounted) setState(() => tab = 0);
        },
      );
    }

    final recap = settimanaDaRecap(piano);
    final cardRecap = recap == null
        ? null
        : CardRecap(
            key: ValueKey('recap-$recap'),
            piano: piano,
            settimana: recap,
            onMantieni: (f) => recapMantieni(recap, f),
            onAdatta: (f) => recapAdatta(recap, f),
          );
    final pagine = [
      TabOggi(stato: stato, onEsporta: esportaPiano, onEsito: dopoEsito, onNuovoCiclo: nuovoCiclo, recap: cardRecap),
      TabPiano(stato: stato, onEsito: dopoEsito, recap: cardRecap),
      TabProgressi(piano: piano),
    ];
    final titoli = ['Allenamento', 'Piano', 'Progressi'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titoli[tab].toUpperCase()),
        actions: [
          if (stato.cloud?.account != null) IconButton(onPressed: apriProfilo, tooltip: 'Profilo', icon: const Icon(Icons.account_circle_outlined)),
          PopupMenuButton<String>(
            onSelected: (v) => switch (v) {
              'adatta' => adatta(),
              'annulla' => annullaAdattamento(),
              'importa' => importa(),
              'ricomincia' => ricomincia(),
              _ => esportaPiano(),
            },
            itemBuilder: (_) => [
              if (settimanaInCorso(piano) != null) const PopupMenuItem(value: 'adatta', child: Text('Adatta il piano da qui')),
              if (stato.puoAnnullare) const PopupMenuItem(value: 'annulla', child: Text('Annulla l\'ultimo adattamento')),
              const PopupMenuItem(value: 'esporta', child: Text('Esporta JSON (copia o webapp)')),
              const PopupMenuItem(value: 'importa', child: Text('Importa un piano')),
              const PopupMenuItem(value: 'ricomincia', child: Text('Ricomincia da capo')),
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

// -------------------------------------------------------------------- Oggi
class TabOggi extends StatelessWidget {
  const TabOggi({super.key, required this.stato, required this.onEsporta, required this.onEsito, required this.onNuovoCiclo, this.recap});
  final Stato stato;
  final VoidCallback onEsporta;
  final VoidCallback onEsito;
  final VoidCallback onNuovoCiclo;
  final Widget? recap;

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
              const Center(child: Mascotte(lato: 80, umore: Umore.festa)),
              const SizedBox(height: 8),
              Text('CICLO FINITO!', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('${st.completate} sedute completate, ${st.saltate} saltate. '
                  'Guarda com\'è andata e genera il ciclo successivo: riparte dai tuoi carichi.'),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: onNuovoCiclo, icon: const Icon(Icons.autorenew), label: const Text('Nuovo ciclo')),
              const SizedBox(height: 8),
              OutlinedButton.icon(onPressed: onEsporta, icon: const Icon(Icons.upload_file), label: const Text('Esporta JSON')),
            ]),
          ),
        ),
      ]);
    }
    if (recap != null) return ListView(children: [recap!]);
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
  const TabPiano({super.key, required this.stato, required this.onEsito, this.recap});
  final Stato stato;
  final VoidCallback onEsito;
  final Widget? recap;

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
    final recapFatti = {for (final r in recapSalvati(piano)) intero(r['settimana']): r};
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      ?recap,
      ListTile(
        title: Text(params['split_nome']?.toString() ?? 'Piano'),
        subtitle: Text('${params['settimane'] ?? perSettimana.length} settimane · ${st.completate} completate, ${st.saltate} saltate, ${st.daFare} da fare'),
      ),
      for (final w in perSettimana.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
              'Settimana ${w.key}${w.value.first.tipo == 'scarico' ? ' · scarico' : ''}${w.value.first.ponte ? ' · ponte' : ''}'
              '${recapFatti[w.key] != null ? ' · ${recapFatti[w.key]!['fatica']}' : ''}',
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
