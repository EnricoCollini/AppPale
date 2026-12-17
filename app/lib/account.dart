// Pagina "Account e cloud": accesso con Google (facoltativo), sincronia del
// piano, uscita ed eliminazione dell'account (richiesta da Google Play).

import 'package:material_ui/material_ui.dart';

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

/// Messaggio leggibile per un errore di accesso.
String erroreAccesso(Object e) {
  final t = e.toString();
  if (t.contains('serverClientId') || t.contains('clientConfigurationError')) {
    return 'Accesso con Google non configurato: serve il google-services.json scaricato dopo aver attivato Google in Firebase.';
  }
  if (t.contains('network')) return 'Serve la connessione per accedere.';
  return 'Accesso non riuscito: $t';
}

class PaginaAccount extends StatefulWidget {
  const PaginaAccount({
    super.key,
    required this.cloud,
    required this.statoCloud,
    required this.onAccedi,
    required this.onEsci,
    required this.onElimina,
    required this.onSincronizza,
  });
  final Cloud? cloud;
  final StatoCloud statoCloud;
  final Future<Account?> Function() onAccedi;
  final Future<void> Function() onEsci, onElimina, onSincronizza;

  @override
  State<PaginaAccount> createState() => _PaginaAccountState();
}

class _PaginaAccountState extends State<PaginaAccount> {
  bool lavoro = false;
  String? errore;

  Future<void> _fai(Future<void> Function() f) async {
    setState(() {
      lavoro = true;
      errore = null;
    });
    try {
      await f();
    } catch (e) {
      errore = erroreAccesso(e);
    } finally {
      if (mounted) setState(() => lavoro = false);
    }
  }

  Future<void> _elimina() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminare l\'account?'),
        content: const Text('Cancello il tuo account AppPale e il piano salvato sul cloud. Non si può annullare.\n\n'
            'Il piano e il diario sul telefono restano: puoi continuare a usare l\'app senza account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annulla')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Arcade.rosso),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _fai(widget.onElimina);
    if (errore == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Account e dati sul cloud eliminati')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cloud;
    final a = c?.account;
    final st = widget.statoCloud;
    return Scaffold(
      appBar: AppBar(title: const Text('ACCOUNT')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        PaleDice(
          umore: a == null ? Umore.parla : Umore.felice,
          testo: c == null
              ? 'In questa versione dell\'app il cloud non è attivo. Il piano resta sul telefono: puoi sempre esportarlo in JSON.'
              : a == null
                  ? 'Accedi con Google e salvo il piano e il diario sul cloud: li ritrovi se cambi telefono. Senza account l\'app funziona lo stesso.'
                  : 'Ciao ${a.nome ?? ''}! Il piano si salva da solo sul cloud, anche quando torni online dopo la palestra.',
        ),
        const SizedBox(height: 16),
        if (errore != null) Riquadro(accento: Arcade.rosso, child: Text(errore!)),
        if (c != null && a == null)
          FilledButton.icon(
            onPressed: lavoro
                ? null
                : () => _fai(() async {
                      final acc = await widget.onAccedi();
                      if (acc != null) await widget.onSincronizza();
                    }),
            icon: const Icon(Icons.login),
            label: Text(lavoro ? 'ACCESSO…' : 'ACCEDI CON GOOGLE'),
          ),
        if (c != null && a != null) ...[
          Riquadro(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('ACCOUNT', style: Arcade.titolo(8, color: Arcade.muted)),
              const SizedBox(height: 6),
              Text(a.nome ?? 'Google', style: Arcade.titolo(10, color: Arcade.testo)),
              if (a.email != null) Text(a.email!),
              const SizedBox(height: 10),
              Text(
                st.sporco
                    ? 'Modifiche da inviare: partono appena c\'è rete.'
                    : st.sincronizzato == null
                        ? 'Non ancora sincronizzato.'
                        : 'Ultima copia sul cloud ${dataCloud(st.sincronizzato!)}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: lavoro ? null : () => _fai(widget.onSincronizza),
            icon: const Icon(Icons.sync),
            label: const Text('SINCRONIZZA ORA'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: lavoro ? null : () => _fai(widget.onEsci), child: const Text('ESCI')),
          const SizedBox(height: 24),
          TextButton(
            onPressed: lavoro ? null : _elimina,
            child: const Text('Elimina account e dati sul cloud', style: TextStyle(color: Arcade.rosso)),
          ),
        ],
      ]),
    );
  }
}
