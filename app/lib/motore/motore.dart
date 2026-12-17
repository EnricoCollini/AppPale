// Il builder dentro l'app: carica i dati del motore dagli asset e offre le
// operazioni che la webapp fa sul server (nuovo piano, ciclo successivo,
// riepilogo), tutte offline.

import 'package:flutter/services.dart';

import 'adattamento.dart' as adattamento;
import 'continuazione.dart' as continuazione;
import 'dati.dart';
import 'planner.dart';
import 'py.dart';
import 'riepilogo_ciclo.dart';

export 'dati.dart' show DatiMotore;
export 'planner.dart' show ErrorePiano, splitPerGiorni;
export 'profilo.dart' show ErroreProfilo, normalizzaProfilo, profiloDefault;

class Motore {
  Motore(this.db);
  final DatiMotore db;

  static Motore? _caricato;
  static Motore? get caricato => _caricato;

  static Future<Motore> carica() async {
    return _caricato ??= Motore(DatiMotore.daJson(await rootBundle.loadString('assets/motore/motore.json', cache: false)));
  }

  /// Nuovo piano dal profilo dell'onboarding (modalità 1 della webapp).
  Json nuovoPiano(Map profilo, {int settimane = 4, int? seed}) => generaPiano(db, profilo, settimane: settimane, seed: seed);

  /// Ciclo successivo dal piano con il diario (modalità 2). Con
  /// [finoASettimana] il piano attuale si interrompe lì e si ripianifica.
  Json cicloSuccessivo(Json piano, {int settimane = 4, Map? modificheProfilo, int? finoASettimana, int? seed}) =>
      continuazione.continuaPiano(db, piano, settimane: settimane, modificheProfilo: modificheProfilo, finoASettimana: finoASettimana, seed: seed);

  Json riepilogo(Json piano) => riepilogoCiclo(db, piano);

  int settimanaRaggiunta(Json piano) => continuazione.settimanaRaggiunta(piano);

  /// Stesso piano, rigenerato dalla settimana [dalla]: carichi dal diario,
  /// stessa rampa, scarico dal contatore di fatica (vedi adattamento.dart).
  Json adatta(Json piano,
          {required int dalla, Map? modifiche, bool soloProssima = false, Map<int, int> volumePct = const {}, String? fatica, int? seed}) =>
      adattamento.adattaPiano(db, piano,
          dalla: dalla, modifiche: modifiche, soloProssima: soloProssima, volumePct: volumePct, fatica: fatica, seed: seed);

  /// Dopo "mantieni": il piano con lo scarico spostato, o null se non cambia.
  Json? riprogrammaScarico(Json piano, {required int dalla, Map<int, int> volumePct = const {}, String? fatica}) =>
      adattamento.riprogrammaScarico(db, piano, dalla: dalla, volumePct: volumePct, fatica: fatica);

  double sogliaScarico(int livello) => adattamento.sogliaScarico(livello);

  // --------------------------------------------------------- etichette
  Map<String, String> _nomi(String tabella) => {for (final e in db.m(tabella).entries) e.key: e.value.toString()};
  Map<String, String> get obiettivi => _nomi('OBIETTIVI');
  Map<String, String> get etichetteZone => _nomi('ETICHETTE_ZONE');
  Map<String, String> get focusSport => _nomi('FOCUS_SPORT');
  Map<String, String> get modelliProgressione => _nomi('MODELLI_PROGRESSIONE');
  Map<String, String> get split => {for (final e in db.m('SPLIT').entries) e.key: (e.value as Map)['nome'].toString()};
  Map<String, String> get sport => {for (final e in db.m('SPORT').entries) e.key: (e.value as Map)['nome'].toString()};
  Map<String, String> get infortuni => {for (final e in db.infortuni.entries) e.key: (e.value as Map)['nome'].toString()};
  Map<int, String> get livelli => db.livelli;
  int giorniMassimi(int livello) => db.perLivello('GIORNI_MAX_PER_LIVELLO', livello);
}
