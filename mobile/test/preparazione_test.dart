import 'dart:convert';
import 'dart:io';

import 'package:apppale_palestra/diario.dart';
import 'package:apppale_palestra/preparazione.dart';
import 'package:apppale_palestra/sprite.dart';
import 'package:apppale_palestra/tema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Json esempio() => (jsonDecode(File('../shared/diario_esempio.json').readAsStringSync()) as Json)['piano'] as Json;

/// Preparazione come la scrive il generatore (backend/generator/preparazione.py).
Json preparazione({String slot = 'x-barbell_bench_press'}) => {
      'riscaldamento_generale': {
        'minuti': '5-8',
        'opzioni': ['Cyclette a ritmo blando', 'Camminata in salita sul tapis roulant', 'ellittica'],
        'opzioni_id': ['cyclette_easy', 'treadmill_incline_walk', null],
        'intensita': 'leggera (RPE 3-4 su 10)',
        'perche': 'Alza la temperatura dei muscoli.',
      },
      'riscaldamento_specifico': [
        {'id': 'band_pass_through', 'nome': 'Pass-through con elastico', 'dosaggio': '2×10-15 rip.', 'zona': 'spalla', 'cue': 'Presa larga', 'motivo': 'prepara: spalla', 'descrizione': 'Tieni l\'elastico con una presa larga.'},
      ],
      'serie_avvicinamento': {
        'slot_id': slot,
        'esercizio': 'Panca piana con bilanciere',
        'schema': [
          {'percentuale': 2, 'ripetizioni': 10},
          {'percentuale': 40, 'ripetizioni': 8},
          {'percentuale': 60, 'ripetizioni': 5},
          {'percentuale': 85, 'ripetizioni': 1},
        ],
        'altri_esercizi': ['x-plank'],
        'nota': 'Recupero breve.',
      },
      'mobilita_finale': {
        'esercizi': [
          {'id': 'thoracic_open_book', 'nome': 'Open book', 'dosaggio': '2×8-10 rip.', 'zona': 'colonna_toracica', 'cue': 'Sul fianco', 'motivo': 'lavorata oggi'},
        ],
        'nota': 'Facoltativa.',
      },
      'defaticamento': {'minuti': '5', 'attivita': 'camminata lenta sul tapis roulant', 'nota': 'Facoltativo.'},
    };

void main() {
  test('serie di avvicinamento dal carico della settimana', () {
    final seduta = sedute(blocchi(esempio()).first).first;
    seduta['preparazione'] = preparazione();
    // panca 60 kg: 2% a vuoto, 40% 25, 60% 35, 85% 50 (multipli di 2,5)
    final a = avvicinamentoDi(seduta, 2, {})!;
    expect(a.esercizio, 'Panca piana con bilanciere');
    expect(a.serie.map(testoSerieAvvicinamento), ['a vuoto × 10', '25 kg × 8', '35 kg × 5', '50 kg × 1']);
    // in settimana 2 al posto del plank si è fatto il dead bug
    expect(a.altri, ['dead_bug']);
    expect(a.nota, 'Recupero breve.');
  });

  test('piani senza preparazione o con esercizio tolto', () {
    final seduta = sedute(blocchi(esempio()).first).first;
    expect(preparazioneDi(seduta), isNull);
    expect(avvicinamentoDi(seduta, 1, {}), isNull);
    seduta['preparazione'] = preparazione(slot: 'non-esiste');
    expect(avvicinamentoDi(seduta, 1, {}), isNull);
  });

  testWidgets('tendine informative', (tester) async {
    SpriteEsercizio.animazioniAttive = false;
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seduta = sedute(blocchi(esempio()).first).first;
    seduta['preparazione'] = preparazione();
    await tester.pumpWidget(MaterialApp(
      theme: Arcade.tema(),
      home: Scaffold(
        body: ListView(children: [
          TendinaRiscaldamento(seduta: seduta, settimana: 1, memoria: const {}),
          TendinaDefaticamento(seduta: seduta),
        ]),
      ),
    ));
    expect(find.text('Pass-through con elastico'), findsNothing);
    await tester.tap(find.text('RISCALDAMENTO'));
    await tester.pumpAndSettle();
    expect(find.text('Generale · 5-8 min'), findsOneWidget);
    expect(find.text('ellittica'), findsOneWidget);
    // come si esegue al posto del cue; il cue resta per i piani vecchi (open book)
    expect(find.text("Tieni l'elastico con una presa larga."), findsOneWidget);
    expect(find.byType(SpriteEsercizio), findsNWidgets(3));
    expect(find.text('Serie di avvicinamento · Panca piana con bilanciere'), findsOneWidget);
    expect(find.textContaining('25 kg × 8'), findsOneWidget);
    await tester.tap(find.text('MOBILITÀ E DEFATICAMENTO'));
    await tester.pumpAndSettle();
    expect(find.text('Defaticamento · 5 min'), findsOneWidget);
  });
}
