// Salvataggio del piano sul telefono: un file JSON nella cartella dell'app.
// Scrittura atomica (file temporaneo + rename) e copia del piano precedente,
// così un crash a metà salvataggio non perde il diario.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'diario.dart';

class Archivio {
  Archivio([this._cartella, this._sotto]);
  Directory? _cartella;

  /// Sottocartella (una per account), creata al primo uso.
  final String? _sotto;
  Directory? _pronta;

  Future<Directory> _dir() async {
    if (_pronta != null) return _pronta!;
    final base = _cartella ??= await getApplicationDocumentsDirectory();
    if (_sotto == null) return _pronta = base;
    final d = Directory('${base.path}/$_sotto');
    await d.create(recursive: true);
    return _pronta = d;
  }

  /// I file di un account: chi entra con un altro account non vede il piano del primo.
  Archivio perUtente(String uid) => Archivio(_cartella, 'utenti/$uid');

  /// Cancella tutti i file dell'account (eliminazione dell'account).
  Future<void> cancellaTutto() async {
    await _coda.catchError((_) {});
    final d = await _dir();
    if (_sotto != null && await d.exists()) await d.delete(recursive: true);
    _pronta = null;
  }
  Future<File> _file(String nome) async => File('${(await _dir()).path}/$nome');

  Future<Json?> carica() async {
    for (final nome in ['piano.json', 'piano.bak.json']) {
      final f = await _file(nome);
      if (!await f.exists()) continue;
      try {
        final d = jsonDecode(await f.readAsString());
        if (sembraUnPiano(d)) return d as Json;
      } catch (_) {
        // file rovinato: si prova la copia
      }
    }
    return null;
  }

  Future<void> _coda = Future.value();

  /// I salvataggi vanno in fila: due scritture insieme non si pestano i piedi.
  Future<void> salva(Json piano) {
    final testo = jsonEncode(piano); // fotografia del piano adesso
    return _coda = _coda.catchError((_) {}).then((_) async {
      final tmp = await _file('piano.tmp.json');
      await tmp.writeAsString(testo, flush: true);
      await tmp.rename((await _file('piano.json')).path);
    });
  }

  /// Toglie il piano attuale per ricominciare: resta in piano.archiviato.json
  /// (la copia di sicurezza no, altrimenti all'avvio tornerebbe lui).
  Future<void> archivia() async {
    await _coda.catchError((_) {});
    final f = await _file('piano.json');
    if (await f.exists()) await f.rename((await _file('piano.archiviato.json')).path);
    final bak = await _file('piano.bak.json');
    if (await bak.exists()) await bak.delete();
    await cancellaPrimaAdattamento();
  }

  /// Cosa sa il telefono della copia sul cloud (vedi cloud.dart).
  Future<Json?> leggiStatoCloud() async {
    final f = await _file('cloud.json');
    if (!await f.exists()) return null;
    try {
      return jsonDecode(await f.readAsString()) as Json;
    } catch (_) {
      return null;
    }
  }

  Future<void> scriviStatoCloud(Json stato) async => (await _file('cloud.json')).writeAsString(jsonEncode(stato), flush: true);

  /// Il piano com'era prima dell'ultimo adattamento, per "annulla".
  Future<void> salvaPrimaAdattamento(Json piano) async {
    await _coda.catchError((_) {});
    await (await _file('piano.prima_adattamento.json')).writeAsString(jsonEncode(piano), flush: true);
  }

  Future<Json?> caricaPrimaAdattamento() async {
    final f = await _file('piano.prima_adattamento.json');
    if (!await f.exists()) return null;
    try {
      final d = jsonDecode(await f.readAsString());
      return sembraUnPiano(d) ? d as Json : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancellaPrimaAdattamento() async {
    final f = await _file('piano.prima_adattamento.json');
    if (await f.exists()) await f.delete();
  }

  /// Prima di sostituire il piano con uno nuovo ne tiene una copia.
  Future<void> copiaDiSicurezza() async {
    final f = await _file('piano.json');
    if (await f.exists()) await f.copy((await _file('piano.bak.json')).path);
  }
}

/// Il JSON da esportare per la webapp (indentato come quello che scarica la webapp).
String esporta(Json piano) => const JsonEncoder.withIndent('  ').convert(piano);

String nomeFileEsportazione(Json piano) {
  final id = (piano['id'] ?? 'piano').toString();
  return 'piano-${id.length > 8 ? id.substring(0, 8) : id}-diario-${oggiIso()}.json';
}
