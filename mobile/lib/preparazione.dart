// Riscaldamento, mobilità e defaticamento: la parte facoltativa della seduta.
// Il generatore la scrive in sedute[].preparazione; l'app la mostra in due
// tendine solo informative, senza tracciarla e fuori dal tonnellaggio.
// I piani generati prima non hanno il campo: le tendine non compaiono.

import 'package:material_ui/material_ui.dart';

import 'diario.dart';
import 'seduta.dart' show formattaKg;
import 'sprite.dart';
import 'tema.dart';

Json? preparazioneDi(Json seduta) => seduta['preparazione'] is Map ? (seduta['preparazione'] as Map).cast<String, dynamic>() : null;

/// Una serie di avvicinamento già calcolata: kg null se il carico non è noto.
typedef SerieAvvicinamento = ({int percentuale, int ripetizioni, double? kg});

/// Kg di una serie di avvicinamento: multipli di 2,5; sotto 2,5 è "a vuoto" (0).
double kgAvvicinamento(double kg, num percentuale) => (kg * percentuale / 100 / 2.5).round() * 2.5;

/// Serie di avvicinamento della seduta nella settimana: esercizio che si fa
/// oggi (anche se scambiato), serie con i kg dal carico previsto, nomi degli
/// altri esercizi che ne vogliono 1-2 leggere. null se mancano o se l'esercizio
/// non è più nella seduta.
({String esercizio, List<SerieAvvicinamento> serie, List<String> altri, String? nota})? avvicinamentoDi(
  Json seduta,
  int settimana,
  Map<String, Memoria> memoria,
) {
  final a = preparazioneDi(seduta)?['serie_avvicinamento'];
  if (a is! Map) return null;
  final perSlot = {for (final ex in esercizi(seduta)) ex['slot_id']?.toString(): ex};
  final ex = perSlot[a['slot_id']?.toString()];
  if (ex == null) return null;
  final fatto = esercizioFatto(ex, settimana);
  final base = fatto['id'] != idEsercizio(ex) ? caricoAlternativa(ex, settimana, fatto, memoria) : numero(prescrizione(ex, settimana)['carico_kg']);
  final serie = <SerieAvvicinamento>[
    for (final s in (a['schema'] as List? ?? []).whereType<Map>())
      (
        percentuale: intero(s['percentuale']) ?? 0,
        ripetizioni: intero(s['ripetizioni']) ?? 0,
        kg: base == null ? null : kgAvvicinamento(base, intero(s['percentuale']) ?? 0),
      ),
  ];
  final altri = [
    for (final id in (a['altri_esercizi'] as List? ?? []))
      if (perSlot[id?.toString()] != null) esercizioFatto(perSlot[id.toString()]!, settimana)['nome'].toString(),
  ];
  return (esercizio: fatto['nome'].toString(), serie: serie, altri: altri, nota: a['nota']?.toString());
}

String testoSerieAvvicinamento(SerieAvvicinamento s) {
  final kg = s.kg == null ? '${s.percentuale}%' : (s.kg! < 2.5 ? 'a vuoto' : '${formattaKg(s.kg)} kg');
  return '$kg × ${s.ripetizioni}';
}

/// Tendina sopra gli esercizi: riscaldamento generale, mobilità e attivazione,
/// serie di avvicinamento.
class TendinaRiscaldamento extends StatelessWidget {
  const TendinaRiscaldamento({super.key, required this.seduta, required this.settimana, required this.memoria});
  final Json seduta;
  final int settimana;
  final Map<String, Memoria> memoria;

  @override
  Widget build(BuildContext context) {
    final p = preparazioneDi(seduta);
    if (p == null) return const SizedBox.shrink();
    final gen = p['riscaldamento_generale'] is Map ? p['riscaldamento_generale'] as Map : null;
    final spec = (p['riscaldamento_specifico'] as List? ?? []).whereType<Map>().toList();
    final avv = avvicinamentoDi(seduta, settimana, memoria);
    return _Tendina(
      titolo: 'RISCALDAMENTO',
      sottotitolo: 'facoltativo, non conta nel volume',
      icona: Icons.local_fire_department_outlined,
      children: [
        if (gen != null) ...[
          _Sezione('Generale${gen['minuti'] != null ? ' · ${gen['minuti']} min' : ''}'),
          if ((gen['opzioni'] as List?)?.isNotEmpty ?? false) _Opzioni(gen),
          if (gen['intensita'] != null) _Nota('Intensità ${gen['intensita']}'),
          if (gen['perche'] != null) _Nota(gen['perche'].toString()),
        ],
        if (spec.isNotEmpty) ...[const _Sezione('Mobilità e attivazione'), for (final e in spec) _Voce(e)],
        if (avv != null) ...[
          _Sezione('Serie di avvicinamento · ${avv.esercizio}'),
          if (avv.serie.isNotEmpty) _Testo(avv.serie.map(testoSerieAvvicinamento).join('  ·  '), pixel: true),
          if (avv.altri.isNotEmpty) _Nota('1-2 serie leggere anche prima di: ${avv.altri.join(', ')}'),
          if (avv.nota != null) _Nota(avv.nota!),
        ],
      ],
    );
  }
}

/// Tendina sotto gli esercizi: mobilità finale e defaticamento.
class TendinaDefaticamento extends StatelessWidget {
  const TendinaDefaticamento({super.key, required this.seduta});
  final Json seduta;

  @override
  Widget build(BuildContext context) {
    final p = preparazioneDi(seduta);
    if (p == null) return const SizedBox.shrink();
    final mob = p['mobilita_finale'] is Map ? p['mobilita_finale'] as Map : null;
    final def = p['defaticamento'] is Map ? p['defaticamento'] as Map : null;
    final esMob = (mob?['esercizi'] as List? ?? []).whereType<Map>().toList();
    if (esMob.isEmpty && def == null) return const SizedBox.shrink();
    return _Tendina(
      titolo: 'MOBILITÀ E DEFATICAMENTO',
      sottotitolo: 'a fine seduta, facoltativi',
      icona: Icons.self_improvement,
      children: [
        if (esMob.isNotEmpty) ...[
          const _Sezione('Mobilità'),
          for (final e in esMob) _Voce(e),
          if (mob?['nota'] != null) _Nota(mob!['nota'].toString()),
        ],
        if (def != null) ...[
          _Sezione('Defaticamento${def['minuti'] != null ? ' · ${def['minuti']} min' : ''}'),
          if (def['attivita'] != null) _Testo(def['attivita'].toString()),
          if (def['nota'] != null) _Nota(def['nota'].toString()),
        ],
      ],
    );
  }
}

class _Tendina extends StatelessWidget {
  const _Tendina({required this.titolo, required this.sottotitolo, required this.icona, required this.children});
  final String titolo, sottotitolo;
  final IconData icona;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Riquadro(
      padding: EdgeInsets.zero,
      accento: Arcade.morbido,
      child: Material(
        type: MaterialType.transparency,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            leading: Icon(icona, color: Arcade.ciano),
            title: Text(titolo, style: t.titleSmall?.copyWith(color: Arcade.ciano)),
            subtitle: Text(sottotitolo, style: t.bodySmall?.copyWith(color: Arcade.muted)),
            iconColor: Arcade.ciano,
            collapsedIconColor: Arcade.muted,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _Sezione extends StatelessWidget {
  const _Sezione(this.testo);
  final String testo;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Text(testo, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Arcade.giallo)),
  );
}

class _Testo extends StatelessWidget {
  const _Testo(this.testo, {this.pixel = false});
  final String testo;
  final bool pixel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      testo,
      style: pixel
          ? const TextStyle(fontFamily: Arcade.pixel, fontSize: 10, height: 1.8, color: Arcade.testo)
          : Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

class _Nota extends StatelessWidget {
  const _Nota(this.testo);
  final String testo;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(testo, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Arcade.muted)),
  );
}

/// Un esercizio di mobilità: omino animato, nome e dosaggio, come si fa e perché.
/// I piani generati prima delle descrizioni mostrano il cue tecnico.
class _Voce extends StatelessWidget {
  const _Voce(this.e);
  final Map e;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final come = e['descrizione'] ?? e['cue'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SpriteEsercizio(esercizioId: '${e['id']}', lato: 64),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${e['nome']}',
                        style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (e['dosaggio'] != null)
                        TextSpan(
                          text: '  ${e['dosaggio']}',
                          style: t.bodyMedium?.copyWith(color: Arcade.giallo),
                        ),
                    ],
                  ),
                ),
                if (come != null) Text('$come', style: t.bodySmall),
                if (e['motivo'] != null) Text('${e['motivo']}', style: t.bodySmall?.copyWith(color: Arcade.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Le opzioni del riscaldamento generale, con l'omino dove c'è l'id.
class _Opzioni extends StatelessWidget {
  const _Opzioni(this.gen);
  final Map gen;
  @override
  Widget build(BuildContext context) {
    final opzioni = (gen['opzioni'] as List? ?? []).map((o) => '$o').toList();
    final ids = gen['opzioni_id'] as List? ?? [];
    final conId = [
      for (var i = 0; i < opzioni.length; i++)
        if (i < ids.length && ids[i] != null) i,
    ];
    if (conId.isEmpty) return _Testo(opzioni.join(' · '));
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          for (var i = 0; i < opzioni.length; i++)
            SizedBox(
              width: 92,
              child: Column(
                children: [
                  if (conId.contains(i))
                    SpriteEsercizio(esercizioId: '${ids[i]}', lato: 64)
                  else
                    const SizedBox(
                      width: 64,
                      height: 64,
                      child: Center(child: Icon(Icons.directions_run, color: Arcade.muted)),
                    ),
                  const SizedBox(height: 4),
                  Text(opzioni[i], textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
