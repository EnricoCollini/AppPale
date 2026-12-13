// Ricerca nel catalogo esercizi (come la ricerca della webapp), offline.

import 'package:material_ui/material_ui.dart';

import 'catalogo.dart';
import 'diario.dart';
import 'sprite.dart';

class PaginaRicerca extends StatefulWidget {
  const PaginaRicerca({super.key, required this.catalogo, required this.titolo, this.simileA, this.escludi = const {}});
  final Catalogo catalogo;
  final String titolo;
  final Map? simileA;
  final Set<String> escludi;

  @override
  State<PaginaRicerca> createState() => _PaginaRicercaState();
}

class _PaginaRicercaState extends State<PaginaRicerca> {
  String testo = '';
  late bool soloSimili = widget.simileA != null;

  String _descrizione(Json e) {
    final gruppi = ((e['gruppi'] as Map?) ?? {}).entries.where((g) => (numero(g.value) ?? 0) >= 1).map((g) => etichetteGruppi[g.key] ?? g.key);
    return [(e['attrezzatura'] as List?)?.join(', ') ?? '', gruppi.join(', ')].where((x) => x.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final simile = widget.simileA;
    var risultati = widget.catalogo.cerca(testo, simileA: simile, escludi: widget.escludi);
    if (soloSimili && simile != null) {
      risultati = risultati
          .where((e) => e['schema'] == simile['schema'] && (simile['distretto'] == null || e['distretto'] == simile['distretto']))
          .toList();
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.titolo)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            autofocus: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Cerca per nome, attrezzo o muscolo',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => setState(() => testo = v),
          ),
        ),
        if (simile != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              FilterChip(
                label: const Text('Solo stesso movimento'),
                selected: soloSimili,
                onSelected: (v) => setState(() => soloSimili = v),
              ),
            ]),
          ),
        Expanded(
          child: risultati.isEmpty
              ? const Center(child: Text('Nessun esercizio trovato'))
              : ListView.builder(
                  itemCount: risultati.length,
                  itemBuilder: (_, i) {
                    final e = risultati[i];
                    return ListTile(
                      leading: SpriteEsercizio(esercizioId: e['id'].toString(), lato: 44, animata: false),
                      title: Text(e['nome'].toString()),
                      subtitle: Text(_descrizione(e)),
                      onTap: () => Navigator.pop(context, e),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
