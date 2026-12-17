// Onboarding arcade: Pale fa le domande del questionario della webapp una
// alla volta, poi il builder dentro l'app genera il piano (offline).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'mascotte.dart';
import 'motore/motore.dart';
import 'sprite.dart';
import 'tema.dart';

/// Risposte dell'onboarding: il profilo per il motore più nome e durata del piano.
class Risposte {
  String nome = '';
  String sesso = 'M';
  int eta = 30;
  int altezza = 175;
  int peso = 75;
  String stileVita = 'attivo';
  String esperienza = 'principiante';
  String obiettivo = 'ibrido';
  int giorni = 3;
  int durata = 60;
  String metodologia = 'auto';
  List<String> zone = [];
  String intensita = 'moderata';
  List<String> sport = [];
  String focusSport = 'bilanciato';
  List<String> infortuni = [];
  int settimane = 4;

  int get livello => const {'principiante': 1, 'novizio': 2, 'intermedio': 3, 'avanzato': 4}[esperienza] ?? 1;

  Json profilo() => {
        if (nome.trim().isNotEmpty) 'nome': nome.trim(),
        'sesso': sesso,
        'eta': eta,
        'altezza_cm': altezza,
        'peso_kg': peso,
        'stile_vita': stileVita,
        'esperienza': esperienza,
        'obiettivo': obiettivo,
        'giorni': giorni,
        'durata_seduta_min': durata,
        'metodologia': metodologia,
        'zone_prioritarie': zone,
        'intensita_enfasi': intensita,
        'sport': sport,
        'focus_sport': focusSport,
        'infortuni': infortuni,
      };
}

class Onboarding extends StatefulWidget {
  const Onboarding({super.key, required this.onPiano, this.onImporta, this.onProfilo});
  final Future<void> Function(Json piano) onPiano;
  final VoidCallback? onImporta;

  /// Apre il profilo dell'account (null: build senza cloud).
  final VoidCallback? onProfilo;

  @override
  State<Onboarding> createState() => _OnboardingState();
}

enum _Fase { titolo, domande, generazione, pronto }

class _OnboardingState extends State<Onboarding> {
  final r = Risposte();
  _Fase fase = _Fase.titolo;
  int passo = 0;
  Motore? motore;
  Json? piano;
  String? errore;
  final _nome = TextEditingController();

  @override
  void dispose() {
    _nome.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    Motore.carica().then((m) => mounted ? setState(() => motore = m) : null);
  }

  List<_Domanda> get domande => [
        _Domanda('Ciao! Io sono Pale, il tuo kettlebell personale. Come ti chiami?', _passoNome),
        _Domanda('Piacere${r.nome.trim().isEmpty ? '' : ', ${r.nome.trim()}'}! Mi servono due dati per stimare i carichi di partenza.', _passoCorpo),
        _Domanda('Quanto ti muovi durante la giornata, fuori dalla palestra?', _passoStileVita),
        _Domanda('Da quanto ti alleni con i pesi? Scegli il tuo livello di gioco.', _passoEsperienza),
        _Domanda('Qual è la tua missione principale?', _passoObiettivo),
        _Domanda('Quanti giorni a settimana vieni in palestra, e per quanto?', _passoGiorni),
        _Domanda('Come vuoi dividere gli allenamenti? Se non sai, scelgo io lo split migliore.', _passoMetodologia),
        _Domanda('Vuoi dare una spinta in più a qualche zona? Facoltativo.', _passoZone),
        _Domanda('Fai anche altri sport? Adatto il piano per renderti più forte lì e prevenire gli infortuni.', _passoSport),
        _Domanda('Hai fastidi o vecchi infortuni? Tolgo gli esercizi a rischio e metto alternative più tollerate.', _passoInfortuni),
        _Domanda('Ultima domanda: quanto lungo vuoi il primo piano?', _passoSettimane),
        _Domanda('Ecco la tua scheda giocatore. Tutto giusto?', _passoRiepilogo),
      ];

  void avanti() {
    if (passo < domande.length - 1) {
      setState(() => passo++);
    } else {
      genera();
    }
  }

  void indietro() {
    if (passo == 0) {
      setState(() => fase = _Fase.titolo);
    } else {
      setState(() => passo--);
    }
  }

  Future<void> genera() async {
    final m = motore ?? await Motore.carica();
    setState(() {
      fase = _Fase.generazione;
      errore = null;
    });
    // un attimo di "caricamento livello": il motore impiega pochi millisecondi
    await Future<void>.delayed(Duration(milliseconds: SpriteEsercizio.animazioniAttive ? 1800 : 10));
    try {
      final p = m.nuovoPiano(r.profilo(), settimane: r.settimane);
      if (!mounted) return;
      setState(() {
        piano = p;
        fase = _Fase.pronto;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        errore = e.toString();
        fase = _Fase.domande;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (fase) {
      _Fase.titolo => _SchermataTitolo(
          onStart: () => setState(() => fase = _Fase.domande),
          onImporta: widget.onImporta,
          onProfilo: widget.onProfilo,
        ),
      _Fase.generazione => const _Caricamento(),
      _Fase.pronto => _PianoPronto(
          piano: piano!,
          nome: r.nome.trim(),
          onInizia: () => widget.onPiano(piano!),
          onRifai: () => setState(() {
            fase = _Fase.domande;
            passo = domande.length - 1;
          }),
        ),
      _Fase.domande => _scaffoldDomanda(context),
    };
  }

  Widget _scaffoldDomanda(BuildContext context) {
    final d = domande[passo];
    final m = motore;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
            child: Row(children: [
              IconButton(onPressed: indietro, icon: const Icon(Icons.arrow_back), tooltip: 'Indietro'),
              Text('LIVELLO ${passo + 1}/${domande.length}', style: Arcade.titolo(9, color: Arcade.ciano)),
              const SizedBox(width: 12),
              Expanded(child: BarraABlocchi(valore: (passo + 1) / domande.length, blocchi: domande.length, colore: Arcade.verde)),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
              PaleDice(key: ValueKey(passo), testo: d.testo),
              const SizedBox(height: 20),
              if (errore != null)
                Riquadro(accento: Arcade.rosso, child: Text('Non riesco a creare il piano: $errore')),
              if (m == null) const Center(child: CircularProgressIndicator()) else d.contenuto(context, m),
              if (passo == domande.length - 1) ...[const SizedBox(height: 16), const AvvisoSalute()],
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: const BoxDecoration(color: Arcade.bg2, border: Border(top: BorderSide(color: Arcade.ombra, width: 4))),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: m == null ? null : avanti,
                child: Text(passo == domande.length - 1 ? 'GENERA IL PIANO ▶' : 'AVANTI ▶'),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------- passi
  Widget _passoNome(BuildContext context, Motore m) => TextField(
        autofocus: false,
        textCapitalization: TextCapitalization.words,
        controller: _nome,
        onChanged: (v) => r.nome = v,
        onSubmitted: (_) => avanti(),
        style: Arcade.titolo(14, color: Arcade.testo),
        decoration: const InputDecoration(hintText: 'Il tuo nome (facoltativo)'),
      );

  Widget _passoCorpo(BuildContext context, Motore m) => Column(children: [
        Row(children: [
          Expanded(child: _Scelta(titolo: 'UOMO', selezionata: r.sesso == 'M', onTap: () => setState(() => r.sesso = 'M'), icona: Icons.male)),
          const SizedBox(width: 12),
          Expanded(child: _Scelta(titolo: 'DONNA', selezionata: r.sesso == 'F', onTap: () => setState(() => r.sesso = 'F'), icona: Icons.female)),
        ]),
        const SizedBox(height: 12),
        _Contatore(etichetta: 'ETÀ', valore: r.eta, unita: 'anni', min: 14, max: 90, onChanged: (v) => setState(() => r.eta = v)),
        _Contatore(etichetta: 'ALTEZZA', valore: r.altezza, unita: 'cm', min: 120, max: 230, onChanged: (v) => setState(() => r.altezza = v)),
        _Contatore(etichetta: 'PESO', valore: r.peso, unita: 'kg', min: 35, max: 250, onChanged: (v) => setState(() => r.peso = v)),
        if (r.eta < 18) const _Nota('Sotto i 18 anni il piano va seguito con un istruttore.'),
      ]);

  Widget _passoStileVita(BuildContext context, Motore m) => Column(children: [
        _Scelta(
          titolo: 'SEDENTARIO',
          sottotitolo: 'Lavoro seduto, poco movimento: parto un po\' più piano.',
          selezionata: r.stileVita == 'sedentario',
          onTap: () => setState(() => r.stileVita = 'sedentario'),
          sprite: 'cat_cow',
        ),
        _Scelta(
          titolo: 'ATTIVO',
          sottotitolo: 'Cammini, stai in piedi, fai movimento ogni giorno.',
          selezionata: r.stileVita == 'attivo',
          onTap: () => setState(() => r.stileVita = 'attivo'),
          sprite: 'jumping_jacks',
        ),
      ]);

  Widget _passoEsperienza(BuildContext context, Motore m) {
    const info = {
      'principiante': ('★', 'Meno di 6 mesi', 'goblet_squat_dumbbell'),
      'novizio': ('★★', 'Da 6 a 18 mesi', 'lat_pulldown'),
      'intermedio': ('★★★', 'Da 1 anno e mezzo a 4 anni', 'barbell_bench_press'),
      'avanzato': ('★★★★', 'Più di 4 anni', 'conventional_deadlift'),
    };
    return Column(children: [
      for (final e in info.entries)
        _Scelta(
          titolo: '${e.key.toUpperCase()} ${e.value.$1}',
          sottotitolo: e.value.$2,
          selezionata: r.esperienza == e.key,
          onTap: () => setState(() {
            r.esperienza = e.key;
            if (r.livello == 1) r.intensita = 'moderata';
          }),
          sprite: e.value.$3,
        ),
    ]);
  }

  Widget _passoObiettivo(BuildContext context, Motore m) {
    const info = {
      'ipertrofia': ('Più massa muscolare', 'dumbbell_curl'),
      'ibrido': ('Forza e massa insieme', 'back_squat_high_bar'),
      'forza': ('Sollevare di più sui fondamentali', 'conventional_deadlift'),
      'ricomposizione': ('Perdere grasso tenendo i muscoli', 'kettlebell_swing'),
      'salute': ('Stare bene e muoversi meglio', 'front_plank'),
    };
    return Column(children: [
      for (final e in m.obiettivi.entries)
        _Scelta(
          titolo: e.value.toUpperCase(),
          sottotitolo: info[e.key]?.$1,
          selezionata: r.obiettivo == e.key,
          onTap: () => setState(() => r.obiettivo = e.key),
          sprite: info[e.key]?.$2,
        ),
    ]);
  }

  Widget _passoGiorni(BuildContext context, Motore m) {
    final gmax = m.giorniMassimi(r.livello);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('GIORNI A SETTIMANA', style: Arcade.titolo(9, color: Arcade.ciano)),
      const SizedBox(height: 8),
      Row(children: [
        for (var g = 2; g <= 6; g++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: _Tasto(
                testo: '$g',
                selezionato: r.giorni == g,
                onTap: () => setState(() {
                  r.giorni = g;
                  if (r.metodologia != 'auto' && !splitPerGiorni(m.db, _giorniPesi(m)).contains(r.metodologia)) r.metodologia = 'auto';
                }),
              ),
            ),
          ),
      ]),
      if (r.giorni > gmax)
        _Nota('Da ${m.livelli[r.livello]} ti consiglio al massimo $gmax sedute di pesi: '
            'gli altri ${r.giorni - gmax} giorni sono per cardio, mobilità o sport.'),
      const SizedBox(height: 16),
      _Contatore(
        etichetta: 'MINUTI PER SEDUTA',
        valore: r.durata,
        unita: 'min',
        min: 30,
        max: 150,
        passo: 15,
        onChanged: (v) => setState(() => r.durata = v),
      ),
    ]);
  }

  int _giorniPesi(Motore m) {
    final gmax = m.giorniMassimi(r.livello);
    return r.giorni < gmax ? r.giorni : gmax;
  }

  Widget _passoMetodologia(BuildContext context, Motore m) {
    final ammessi = splitPerGiorni(m.db, _giorniPesi(m));
    const descr = {
      'full_body': 'Tutto il corpo in ogni seduta',
      'upper_lower': 'Parte alta e parte bassa a giorni alterni',
      'push_pull_legs': 'Spinte, trazioni e gambe',
      'phul': 'Upper/Lower di forza e di ipertrofia',
      'ulppl': 'Upper/Lower più Push/Pull/Legs',
      'bro_split': 'Un gruppo muscolare al giorno',
    };
    return Column(children: [
      _Scelta(
        titolo: 'SCEGLI TU, PALE',
        sottotitolo: 'Lo split consigliato per ${_giorniPesi(m)} giorni e il tuo livello',
        selezionata: r.metodologia == 'auto',
        onTap: () => setState(() => r.metodologia = 'auto'),
        icona: Icons.auto_awesome,
      ),
      for (final s in ammessi)
        _Scelta(
          titolo: m.split[s]!.toUpperCase(),
          sottotitolo: descr[s],
          selezionata: r.metodologia == s,
          onTap: () => setState(() => r.metodologia = s),
        ),
    ]);
  }

  Widget _passoZone(BuildContext context, Motore m) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final z in m.etichetteZone.entries)
            FilterChip(
              label: Text(z.value),
              selected: r.zone.contains(z.key),
              onSelected: (s) => setState(() => s ? r.zone.add(z.key) : r.zone.remove(z.key)),
            ),
        ]),
        const SizedBox(height: 12),
        if (r.zone.isNotEmpty && r.livello > 1)
          Row(children: [
            Text('INTENSITÀ', style: Arcade.titolo(8, color: Arcade.ciano)),
            const SizedBox(width: 12),
            Expanded(
              child: SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'moderata', label: Text('Moderata')), ButtonSegment(value: 'forte', label: Text('Forte'))],
                selected: {r.intensita},
                onSelectionChanged: (s) => setState(() => r.intensita = s.first),
              ),
            ),
          ]),
        const _Nota('Più zone scegli, meno serie in più riceve ciascuna: con poco tempo ne tengo una e le altre vanno in coda al ciclo dopo.'),
      ]);

  Widget _passoSport(BuildContext context, Motore m) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in m.sport.entries)
            FilterChip(
              label: Text(s.value),
              selected: r.sport.contains(s.key),
              onSelected: (v) => setState(() => v ? r.sport.add(s.key) : r.sport.remove(s.key)),
            ),
        ]),
        if (r.sport.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('IN PALESTRA PER LO SPORT VOGLIO…', style: Arcade.titolo(8, color: Arcade.ciano)),
          const SizedBox(height: 8),
          for (final f in m.focusSport.entries)
            _Scelta(titolo: f.value.toUpperCase(), selezionata: r.focusSport == f.key, onTap: () => setState(() => r.focusSport = f.key)),
        ],
      ]);

  Widget _passoInfortuni(BuildContext context, Motore m) => Column(children: [
        _Scelta(
          titolo: 'NESSUN FASTIDIO',
          selezionata: r.infortuni.isEmpty,
          onTap: () => setState(() => r.infortuni.clear()),
          icona: Icons.favorite,
        ),
        for (final i in m.infortuni.entries)
          _Scelta(
            titolo: i.value.split(' (').first.toUpperCase(),
            sottotitolo: i.value.contains(' (') ? i.value.substring(i.value.indexOf(' (') + 2).replaceAll(')', '') : null,
            selezionata: r.infortuni.contains(i.key),
            onTap: () => setState(() => r.infortuni.contains(i.key) ? r.infortuni.remove(i.key) : r.infortuni.add(i.key)),
          ),
        const _Nota('Il piano non sostituisce il fisioterapista: se il dolore supera 3 su 10 o peggiora il giorno dopo, riduci carico o ampiezza.'),
      ]);

  Widget _passoSettimane(BuildContext context, Motore m) => Column(children: [
        for (final (s, t) in const [(4, 'Un blocco per partire e prendere le misure'), (8, 'Due blocchi, con varietà a metà'), (12, 'Tre blocchi, per chi ha un obiettivo lungo')])
          _Scelta(titolo: '$s SETTIMANE', sottotitolo: t, selezionata: r.settimane == s, onTap: () => setState(() => r.settimane = s)),
        const _Nota('Ogni settimana ti faccio un recap e a fine piano il ciclo dopo riparte dai tuoi carichi veri.'),
      ]);

  Widget _passoRiepilogo(BuildContext context, Motore m) {
    String lista(List<String> l, Map<String, String> nomi) => l.isEmpty ? '—' : l.map((x) => nomi[x] ?? x).join(', ');
    final righe = <(String, String)>[
      ('GIOCATORE', r.nome.trim().isEmpty ? 'Anonimo' : r.nome.trim()),
      ('CORPO', '${r.sesso == 'M' ? 'Uomo' : 'Donna'}, ${r.eta} anni, ${r.altezza} cm, ${r.peso} kg'),
      ('STILE DI VITA', r.stileVita == 'attivo' ? 'Attivo' : 'Sedentario'),
      ('LIVELLO', r.esperienza),
      ('MISSIONE', m.obiettivi[r.obiettivo] ?? r.obiettivo),
      ('SEDUTE', '${r.giorni} a settimana da ${r.durata} min'),
      ('SPLIT', r.metodologia == 'auto' ? 'Lo sceglie Pale' : m.split[r.metodologia]!),
      ('ZONE', lista(r.zone, m.etichetteZone)),
      ('SPORT', r.sport.isEmpty ? '—' : '${lista(r.sport, m.sport)} (${m.focusSport[r.focusSport]?.split(' (').first.toLowerCase()})'),
      ('INFORTUNI', lista(r.infortuni, {for (final e in m.infortuni.entries) e.key: e.value.split(' (').first})),
      ('DURATA PIANO', '${r.settimane} settimane'),
    ];
    return Riquadro(
      accento: Arcade.giallo,
      child: Column(children: [
        for (final (k, v) in righe)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(k, style: Arcade.titolo(7, color: Arcade.ciano))),
              Expanded(child: Text(v)),
            ]),
          ),
      ]),
    );
  }
}

typedef _Contenuto = Widget Function(BuildContext context, Motore m);

class _Domanda {
  const _Domanda(this.testo, this.contenuto);
  final String testo;
  final _Contenuto contenuto;
}

// ------------------------------------------------------------------ widget
class _Scelta extends StatelessWidget {
  const _Scelta({required this.titolo, this.sottotitolo, required this.selezionata, required this.onTap, this.sprite, this.icona});
  final String titolo;
  final String? sottotitolo;
  final bool selezionata;
  final VoidCallback onTap;
  final String? sprite;
  final IconData? icona;

  @override
  Widget build(BuildContext context) {
    final colTesto = selezionata ? Arcade.inchiostro : Arcade.testo;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        selected: selezionata,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(12),
            transform: Matrix4.translationValues(selezionata ? 2 : 0, selezionata ? 2 : 0, 0),
            decoration: BoxDecoration(
              color: selezionata ? Arcade.giallo : Arcade.card,
              border: Border.all(color: selezionata ? Arcade.ombra : Arcade.bordo, width: 2),
              boxShadow: [BoxShadow(color: Arcade.ombra, offset: selezionata ? const Offset(2, 2) : const Offset(4, 4))],
            ),
            child: Row(children: [
              if (sprite != null)
                Container(
                  color: Arcade.bg2,
                  margin: const EdgeInsets.only(right: 12),
                  child: SpriteEsercizio(esercizioId: sprite!, lato: 56),
                )
              else if (icona != null)
                Padding(padding: const EdgeInsets.only(right: 12), child: Icon(icona, color: selezionata ? Arcade.inchiostro : Arcade.giallo, size: 28)),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titolo, style: Arcade.titolo(10, color: colTesto)),
                  if (sottotitolo != null) ...[
                    const SizedBox(height: 4),
                    Text(sottotitolo!, style: TextStyle(color: selezionata ? Arcade.inchiostro : Arcade.muted, fontSize: 15)),
                  ],
                ]),
              ),
              if (selezionata) const Icon(Icons.check_box, color: Arcade.inchiostro),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Tasto extends StatelessWidget {
  const _Tasto({required this.testo, required this.selezionato, required this.onTap});
  final String testo;
  final bool selezionato;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 56,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selezionato ? Arcade.giallo : Arcade.card,
            border: Border.all(color: selezionato ? Arcade.ombra : Arcade.bordo, width: 2),
            boxShadow: const [BoxShadow(color: Arcade.ombra, offset: Offset(3, 3))],
          ),
          child: Text(testo, style: Arcade.titolo(16, color: selezionato ? Arcade.inchiostro : Arcade.testo)),
        ),
      );
}

class _Contatore extends StatelessWidget {
  const _Contatore({required this.etichetta, required this.valore, required this.unita, required this.min, required this.max, required this.onChanged, this.passo = 1});
  final String etichetta, unita;
  final int valore, min, max, passo;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Riquadro(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          Expanded(child: Text(etichetta, style: Arcade.titolo(8, color: Arcade.ciano))),
          _Freccia(icona: Icons.remove, onTap: valore - passo >= min ? () => onChanged(valore - passo) : null, tooltip: 'Meno $etichetta'),
          SizedBox(
            width: 104,
            child: Text('$valore $unita', textAlign: TextAlign.center, style: Arcade.titolo(12, color: Arcade.testo)),
          ),
          _Freccia(icona: Icons.add, onTap: valore + passo <= max ? () => onChanged(valore + passo) : null, tooltip: 'Più $etichetta'),
        ]),
      );
}

/// Bottone +/- che continua a contare tenendolo premuto.
class _Freccia extends StatefulWidget {
  const _Freccia({required this.icona, required this.onTap, required this.tooltip});
  final IconData icona;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  State<_Freccia> createState() => _FrecciaState();
}

class _FrecciaState extends State<_Freccia> {
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPressStart: widget.onTap == null ? null : (_) => _t = Timer.periodic(const Duration(milliseconds: 70), (_) => widget.onTap?.call()),
        onLongPressEnd: (_) => _t?.cancel(),
        child: IconButton.filled(
          tooltip: widget.tooltip,
          onPressed: widget.onTap,
          style: IconButton.styleFrom(shape: const RoundedRectangleBorder(), backgroundColor: Arcade.morbido),
          icon: Icon(widget.icona, color: Arcade.giallo),
        ),
      );
}

class _Nota extends StatelessWidget {
  const _Nota(this.testo);
  final String testo;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline, size: 18, color: Arcade.muted),
          const SizedBox(width: 8),
          Expanded(child: Text(testo, style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

// ------------------------------------------------------------- schermate
class _SchermataTitolo extends StatelessWidget {
  const _SchermataTitolo({required this.onStart, this.onImporta, this.onProfilo});
  final VoidCallback onStart;
  final VoidCallback? onImporta, onProfilo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // sui telefoni bassi si scorre, sugli altri gli spazi restano elastici
        child: LayoutBuilder(
          builder: (context, vincoli) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: vincoli.maxHeight - 48),
              child: IntrinsicHeight(
                child: _contenuto(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _contenuto() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Spacer(),
            Text('APPPALE',
                textAlign: TextAlign.center,
                style: Arcade.titolo(34).copyWith(height: 1.2, shadows: const [Shadow(color: Arcade.rosso, offset: Offset(4, 4))])),
            const SizedBox(height: 6),
            Text('ARCADE', textAlign: TextAlign.center, style: Arcade.titolo(14, color: Arcade.ciano)),
            const SizedBox(height: 28),
            const Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              SpriteEsercizio(esercizioId: 'back_squat_high_bar', lato: 112),
              SizedBox(width: 8),
              Mascotte(lato: 88, umore: Umore.festa),
            ]),
            const SizedBox(height: 24),
            const Text(
              'Il tuo piano di allenamento, costruito sul telefono e adattato settimana dopo settimana.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            const AvvisoSalute(),
            const Spacer(),
            Lampeggiante(child: Text('PREMI START', textAlign: TextAlign.center, style: Arcade.titolo(11))),
            const SizedBox(height: 12),
            FilledButton(onPressed: onStart, child: const Text('START ▶')),
            if (onProfilo != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(onPressed: onProfilo, icon: const Icon(Icons.account_circle_outlined), label: const Text('PROFILO')),
            ],
            if (onImporta != null) ...[
              const SizedBox(height: 8),
              TextButton(onPressed: onImporta, child: const Text('HO GIÀ UN PIANO JSON')),
            ],
          ]);
  }
}

class _Caricamento extends StatefulWidget {
  const _Caricamento();

  @override
  State<_Caricamento> createState() => _CaricamentoState();
}

class _CaricamentoState extends State<_Caricamento> {
  static const _messaggi = [
    'Scelgo lo split…',
    'Peso gli esercizi…',
    'Bilancio le serie per muscolo…',
    'Stimo i tuoi carichi…',
    'Preparo riscaldamento e mobilità…',
  ];
  int i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (SpriteEsercizio.animazioniAttive) {
      _t = Timer.periodic(const Duration(milliseconds: 360), (_) => mounted ? setState(() => i++) : null);
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: Mascotte(lato: 110, umore: Umore.festa)),
              const SizedBox(height: 28),
              Text('CARICAMENTO LIVELLO', textAlign: TextAlign.center, style: Arcade.titolo(12)),
              const SizedBox(height: 16),
              BarraABlocchi(valore: ((i + 1) / _messaggi.length).clamp(0, 1).toDouble(), blocchi: 12, colore: Arcade.verde, altezza: 18),
              const SizedBox(height: 16),
              Text(_messaggi[i.clamp(0, _messaggi.length - 1)], textAlign: TextAlign.center, style: const TextStyle(color: Arcade.muted)),
            ]),
          ),
        ),
      );
}

class _PianoPronto extends StatelessWidget {
  const _PianoPronto({required this.piano, required this.nome, required this.onInizia, required this.onRifai});
  final Json piano;
  final String nome;
  final VoidCallback onInizia, onRifai;

  @override
  Widget build(BuildContext context) {
    final par = piano['parametri'] as Map;
    final primo = blocchi(piano).first;
    final avvisi = [for (final a in (piano['avvisi'] as List? ?? [])) a.toString()];
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(16), children: [
              PaleDice(
                umore: Umore.festa,
                testo: '${nome.isEmpty ? 'Ecco' : '$nome, ecco'} il tuo piano: ${par['split_nome']}, '
                    '${par['giorni_pesi']} giorni a settimana per ${par['settimane']} settimane. Si parte!',
              ),
              const SizedBox(height: 16),
              Text('PIANO PRONTO!', textAlign: TextAlign.center, style: Arcade.titolo(18).copyWith(shadows: const [Shadow(color: Arcade.rosso, offset: Offset(3, 3))])),
              const SizedBox(height: 12),
              Row(children: [
                _Stat('${par['settimane']}', 'SETTIMANE'),
                const SizedBox(width: 8),
                _Stat('${par['giorni_pesi']}', 'GIORNI'),
                const SizedBox(width: 8),
                _Stat('${par['livello_nome']}'.toUpperCase(), 'LIVELLO', piccolo: true),
              ]),
              const SizedBox(height: 8),
              for (final s in sedute(primo))
                Riquadro(
                  child: Row(children: [
                    if (esercizi(s).isNotEmpty)
                      Container(
                        color: Arcade.bg2,
                        margin: const EdgeInsets.only(right: 12),
                        child: SpriteEsercizio(esercizioId: (esercizi(s).first['esercizio'] as Map)['id'].toString(), lato: 56),
                      ),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${s['giorno'] ?? ''}'.toUpperCase(), style: Arcade.titolo(7, color: Arcade.ciano)),
                        const SizedBox(height: 4),
                        Text(s['nome'].toString(), style: Theme.of(context).textTheme.titleMedium),
                        Text('${esercizi(s).length} esercizi · ~${s['durata_stimata_min']} min',
                            style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ]),
                ),
              if (avvisi.isNotEmpty)
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('NOTE DI PALE (${avvisi.length})', style: Arcade.titolo(8, color: Arcade.ciano)),
                    children: [for (final a in avvisi) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('• $a'))],
                  ),
                ),
            ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: const BoxDecoration(color: Arcade.bg2, border: Border(top: BorderSide(color: Arcade.ombra, width: 4))),
            child: Row(children: [
              OutlinedButton(onPressed: onRifai, child: const Text('MODIFICA')),
              const SizedBox(width: 12),
              Expanded(child: FilledButton(onPressed: onInizia, child: const Text('INIZIA ▶'))),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.valore, this.etichetta, {this.piccolo = false});
  final String valore, etichetta;
  final bool piccolo;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: Arcade.card, border: Border.all(color: Arcade.bordo, width: 2)),
          child: Column(children: [
            Text(valore, style: Arcade.titolo(piccolo ? 8 : 16, color: Arcade.verde)),
            const SizedBox(height: 4),
            Text(etichetta, style: Arcade.titolo(6, color: Arcade.muted)),
          ]),
        ),
      );
}

/// Avviso sulla salute (richiesto per le app di fitness su Google Play).
class AvvisoSalute extends StatelessWidget {
  const AvvisoSalute({super.key});

  static const testo = 'AppPale non è un dispositivo medico e non sostituisce il parere di un medico o di un professionista. '
      'Se hai problemi di salute, infortuni o dubbi, chiedi al medico prima di allenarti. Fermati se senti dolore.';

  @override
  Widget build(BuildContext context) => Text(
        testo,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Arcade.muted),
      );
}
