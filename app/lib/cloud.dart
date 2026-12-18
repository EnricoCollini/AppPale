// Account e dati sul cloud (Firebase).
//
// Si entra con Google o con email e password; senza account l'app non parte
// (tranne nelle build senza google-services.json, che restano solo offline).
// Il piano vive comunque in un file sul telefono, uno per account, e si copia
// su Firestore in documenti leggibili dalla console:
//
//   utenti/{uid}                         profilo: nome, email, altezza, piano_attivo
//   utenti/{uid}/misure/{aaaa-mm-gg}     peso e misure nel tempo
//   utenti/{uid}/piani/{id piano}        il piano senza il diario (+ modificato_il)
//   utenti/{uid}/piani/{id}/sedute/{seduta_id@settimana}
//                                        una seduta fatta: esito e serie di ogni esercizio
//
// Così il documento del piano resta sotto il limite di 1 MB di Firestore
// anche a fine ciclo, e durante l'allenamento si riscrive solo la seduta del
// giorno. I piani dei cicli passati restano sul cloud come storico.
// Firestore tiene una cache sul telefono e manda le scritture quando torna la rete.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'diario.dart';

class Account {
  const Account({required this.uid, this.nome, this.email, this.conPassword = false});
  final String uid;
  final String? nome, email;

  /// Account email e password: per eliminarlo serve rimettere la password.
  final bool conPassword;
}

/// Errore con un messaggio da mostrare così com'è.
class ErroreCloud implements Exception {
  const ErroreCloud(this.messaggio);
  final String messaggio;
  @override
  String toString() => messaggio;
}

/// Il piano com'è sul cloud.
class CopiaCloud {
  const CopiaCloud({required this.piano, required this.modificatoIl});
  final Json piano;

  /// Quando il telefono che l'ha scritta l'aveva modificata (ISO, UTC).
  final String modificatoIl;
}

abstract class Cloud {
  Account? get account;
  Stream<Account?> get cambiAccount;

  Future<Account?> accediGoogle();
  Future<Account> accediEmail(String email, String password);
  Future<Account> registrati(String nome, String email, String password);
  Future<void> recuperaPassword(String email);
  Future<void> esci();

  /// Cancella tutto quello che c'è sul cloud e l'account.
  Future<void> eliminaTutto({String? password});

  Future<CopiaCloud?> scarica();
  Future<void> carica(Json piano, String modificatoIl);

  /// "Ricomincia da capo": il piano attuale resta sul cloud come storico.
  Future<void> archiviaPiano();

  Future<Json> profilo();
  Future<void> salvaProfilo(Json campi);

  /// Misure nel tempo ({data, peso_kg, vita_cm}), dalla più vecchia.
  Future<List<Json>> misure();
  Future<void> salvaMisura(Json misura);
  Future<void> eliminaMisura(String data);
}

// ------------------------------------------------- piano diviso in sedute
/// Chiave del documento di una seduta fatta.
String chiaveSeduta(Object? sedutaId, int settimana) => '$sedutaId@$settimana';

/// Divide il piano: il piano senza diario e una scheda per ogni seduta con
/// qualcosa dentro (esito o serie). Quello che non trova posto in una seduta
/// del calendario resta nel piano, così [unisciPiano] ridà sempre tutto.
({Json base, Map<String, Json> sedute}) dividiPiano(Json piano) {
  final base = jsonDecode(jsonEncode(piano)) as Json;
  final out = <String, Json>{};
  for (final b in blocchi(base)) {
    final settimane = [for (final w in settimaneBlocco(b)) ?intero(w['settimana'])];
    for (final s in sedute(b)) {
      final id = s['seduta_id'];
      if (id == null) continue;
      for (final w in settimane) {
        final k = chiaveSeduta(id, w);
        if (out.containsKey(k)) continue; // id ripetuto: resta nel piano
        final esiti = [for (final e in (s['esiti'] as List? ?? const [])) if (intero((e as Map)['settimana']) == w) e as Json];
        final ex = <Json>[];
        final lista = esercizi(s);
        for (var i = 0; i < lista.length; i++) {
          final voci = [for (final v in (lista[i]['log'] as List? ?? const [])) if (intero((v as Map)['settimana']) == w) v as Json];
          if (voci.isEmpty) continue;
          final e = lista[i]['esercizio'] as Map?;
          ex.add({'indice': i, 'esercizio_id': e?['id'], 'nome': e?['nome'], 'voci': voci});
        }
        if (esiti.isEmpty && ex.isEmpty) continue;
        out[k] = {
          'seduta_id': id,
          'settimana': w,
          'nome': s['nome'],
          'blocco': b['indice'],
          'stato': esiti.isEmpty ? null : esiti.last['stato'],
          'data': esiti.isNotEmpty ? esiti.last['data'] : ex.first['voci'][0]['data'],
          'esiti': esiti,
          'esercizi': ex,
        };
        if (esiti.isNotEmpty) s['esiti'] = [for (final e in s['esiti'] as List) if (intero((e as Map)['settimana']) != w) e];
        for (final x in ex) {
          final esercizio = lista[x['indice'] as int];
          esercizio['log'] = [for (final v in esercizio['log'] as List) if (intero((v as Map)['settimana']) != w) v];
        }
      }
    }
  }
  return (base: base, sedute: out);
}

/// Rimette insieme piano e sedute (l'inverso di [dividiPiano]).
Json unisciPiano(Json base, Map<String, Json> schede) {
  final piano = jsonDecode(jsonEncode(base)) as Json;
  final usate = <String>{};
  for (final b in blocchi(piano)) {
    final settimane = [for (final w in settimaneBlocco(b)) ?intero(w['settimana'])];
    for (final s in sedute(b)) {
      final id = s['seduta_id'];
      if (id == null) continue;
      for (final w in settimane) {
        final k = chiaveSeduta(id, w);
        final d = schede[k];
        if (d == null || !usate.add(k)) continue;
        final esiti = [for (final e in (d['esiti'] as List? ?? const [])) e];
        if (esiti.isNotEmpty) {
          s['esiti'] = [...(s['esiti'] as List? ?? const []), ...esiti]
            ..sort((a, c) => (intero((a as Map)['settimana']) ?? 0).compareTo(intero((c as Map)['settimana']) ?? 0));
        }
        final lista = esercizi(s);
        for (final x in (d['esercizi'] as List? ?? const [])) {
          final i = intero((x as Map)['indice']);
          if (i == null || i < 0 || i >= lista.length) continue;
          lista[i]['log'] = [...(lista[i]['log'] as List? ?? const []), ...(x['voci'] as List? ?? const [])];
        }
      }
    }
  }
  return piano;
}

/// JSON con le chiavi in ordine: Firestore restituisce le mappe ordinate.
String canonico(dynamic v) {
  dynamic ordina(dynamic x) => x is Map
      ? {for (final k in (x.keys.map((k) => k.toString()).toList()..sort())) k: ordina(x[k])}
      : x is List
          ? x.map(ordina).toList()
          : x;
  return jsonEncode(ordina(v));
}

/// Stesso piano con lo stesso diario (l'ordine delle chiavi non conta).
bool stessoPiano(Json a, Json b) {
  final x = dividiPiano(a), y = dividiPiano(b);
  return canonico(x.base) == canonico(y.base) && canonico(x.sedute) == canonico(y.sedute);
}

List<int> comprimi(Json piano) => gzip.encode(utf8.encode(jsonEncode(piano)));
Json decomprimi(List<int> dati) => jsonDecode(utf8.decode(gzip.decode(dati))) as Json;

/// Oltre questa misura il piano va compresso (Firestore: massimo 1 MiB a documento).
const maxPianoLeggibile = 700000;

// ------------------------------------------------------------- Firebase
class CloudFirebase implements Cloud {
  CloudFirebase._();

  /// Null se Firebase non è configurato in questa build.
  static Future<CloudFirebase?> avvia() async {
    try {
      await Firebase.initializeApp();
      FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);
      try {
        await GoogleSignIn.instance.initialize();
      } catch (_) {
        // senza Google si entra lo stesso con email e password
      }
      return CloudFirebase._();
    } catch (_) {
      return null;
    }
  }

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  static Account? _daUtente(User? u) => u == null
      ? null
      : Account(
          uid: u.uid,
          nome: (u.displayName ?? '').isEmpty ? null : u.displayName,
          email: u.email,
          conPassword: u.providerData.any((p) => p.providerId == 'password'),
        );

  @override
  Account? get account => _daUtente(_auth.currentUser);

  @override
  Stream<Account?> get cambiAccount => _auth.userChanges().map(_daUtente);

  DocumentReference<Map<String, dynamic>> _utente(String uid) => _db.collection('utenti').doc(uid);
  String get _uid {
    final u = _auth.currentUser;
    if (u == null) throw const ErroreCloud('Non sei dentro: rifai l\'accesso.');
    return u.uid;
  }

  Future<T> _protetto<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on FirebaseAuthException catch (e) {
      throw ErroreCloud(messaggioAccesso(e.code, e.message));
    } on GoogleSignInException catch (e) {
      throw ErroreCloud(messaggioGoogle(e.code.name, e.description));
    } on ErroreCloud {
      rethrow;
    } catch (e) {
      // qualunque altra cosa (canale nativo, rete): mai un errore muto
      throw ErroreCloud('Accesso non riuscito: $e');
    }
  }

  Future<AuthCredential?> _credenzialeGoogle() async {
    try {
      final g = await GoogleSignIn.instance.authenticate();
      final idToken = g.authentication.idToken;
      if (idToken == null) throw const ErroreCloud('Google non ha dato il token di accesso.');
      return GoogleAuthProvider.credential(idToken: idToken);
    } on GoogleSignInException catch (e) {
      // annullato davvero dalla persona (nessun dettaglio): niente credenziale.
      // Con un dettaglio ("[16] Account reauth failed") è Google che rifiuta l'app.
      if (e.code == GoogleSignInExceptionCode.canceled && (e.description ?? '').trim().isEmpty) return null;
      rethrow;
    }
  }

  /// Nome ed email nel profilo sul cloud (senza toccare il resto).
  void _registraProfilo(User? u) {
    if (u == null) return;
    _utente(u.uid).set({
      'nome': ?u.displayName,
      'email': ?u.email,
      'ultimo_accesso': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).ignore();
  }

  @override
  Future<Account?> accediGoogle() => _protetto(() async {
        final cred = await _credenzialeGoogle();
        if (cred == null) throw const ErroreCloud('Accesso con Google annullato.');
        final r = await _auth.signInWithCredential(cred);
        _registraProfilo(r.user);
        return _daUtente(r.user);
      });

  @override
  Future<Account> accediEmail(String email, String password) => _protetto(() async {
        final r = await _auth.signInWithEmailAndPassword(email: email.trim(), password: password);
        _registraProfilo(r.user);
        return _daUtente(r.user)!;
      });

  @override
  Future<Account> registrati(String nome, String email, String password) => _protetto(() async {
        final r = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
        final u = r.user!;
        if (nome.trim().isNotEmpty) await u.updateDisplayName(nome.trim());
        u.sendEmailVerification().ignore();
        await u.reload();
        final dopo = _auth.currentUser ?? u;
        _registraProfilo(dopo);
        return _daUtente(dopo)!;
      });

  @override
  Future<void> recuperaPassword(String email) => _protetto(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<void> esci() async {
    _inviato.clear();
    await _auth.signOut();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  Future<void> _cancellaRaccolta(CollectionReference<Map<String, dynamic>> c, {Future<void> Function(DocumentReference<Map<String, dynamic>>)? prima}) async {
    final docs = (await c.get()).docs;
    for (final d in docs) {
      if (prima != null) await prima(d.reference);
    }
    for (var i = 0; i < docs.length; i += 400) {
      final b = _db.batch();
      for (final d in docs.skip(i).take(400)) {
        b.delete(d.reference);
      }
      await b.commit();
    }
  }

  @override
  Future<void> eliminaTutto({String? password}) => _protetto(() async {
        final u = _auth.currentUser;
        if (u == null) return;
        // prima si rifà l'accesso: Firebase elimina solo account con accesso recente
        if (password != null && u.email != null) {
          await u.reauthenticateWithCredential(EmailAuthProvider.credential(email: u.email!, password: password));
        }
        final utente = _utente(u.uid);
        await _cancellaRaccolta(utente.collection('piani'), prima: (p) => _cancellaRaccolta(p.collection('sedute')));
        await _cancellaRaccolta(utente.collection('misure'));
        await utente.delete();
        try {
          await u.delete();
        } on FirebaseAuthException catch (e) {
          if (e.code != 'requires-recent-login' || password != null) rethrow;
          final cred = await _credenzialeGoogle();
          if (cred == null) throw const ErroreCloud('Per eliminare l\'account serve rifare l\'accesso con Google.');
          await u.reauthenticateWithCredential(cred);
          await u.delete();
        }
        _inviato.clear();
        try {
          await GoogleSignIn.instance.disconnect();
        } catch (_) {}
      });

  @override
  Future<CopiaCloud?> scarica() async {
    final utente = _utente(_uid);
    final id = (await utente.get()).data()?['piano_attivo'];
    if (id is! String) return null;
    final doc = utente.collection('piani').doc(id);
    final d = (await doc.get()).data();
    if (d == null) return null;
    final Json base;
    if (d['dati'] is Blob) {
      base = decomprimi((d['dati'] as Blob).bytes);
    } else if (d['piano'] is Map) {
      base = jsonDecode(jsonEncode(d['piano'])) as Json;
    } else {
      return null;
    }
    final schede = <String, Json>{
      for (final s in (await doc.collection('sedute').get()).docs) s.id: jsonDecode(jsonEncode(s.data())) as Json,
    };
    final piano = unisciPiano(base, schede);
    _inviato[id] = _Inviato(canonico(base).hashCode, {for (final e in schede.entries) e.key: canonico(e.value).hashCode});
    return CopiaCloud(piano: piano, modificatoIl: (d['modificato_il'] ?? '').toString());
  }

  /// Cosa è già sul cloud, per piano: si riscrive solo quello che cambia.
  final _inviato = <String, _Inviato>{};

  @override
  Future<void> carica(Json piano, String modificatoIl) async {
    final utente = _utente(_uid);
    final id = (piano['id'] ?? 'piano').toString();
    final doc = utente.collection('piani').doc(id);
    final diviso = dividiPiano(piano);
    final hashBase = canonico(diviso.base).hashCode;
    final hashSedute = {for (final e in diviso.sedute.entries) e.key: canonico(e.value).hashCode};

    var gia = _inviato[id];
    if (gia == null) {
      // prima volta in questa sessione: le sedute che ci sono già (dalla cache se offline)
      try {
        final esistenti = await doc.collection('sedute').get();
        gia = _Inviato(null, {for (final s in esistenti.docs) s.id: canonico(s.data()).hashCode});
      } catch (_) {
        gia = _Inviato(null, {});
      }
    }

    final b = _db.batch();
    if (gia.base != hashBase) {
      final testo = jsonEncode(diviso.base);
      final params = (piano['parametri'] as Map?) ?? const {};
      b.set(doc, {
        'piano_id': id,
        'nome': params['split_nome'],
        'settimane': params['settimane'],
        'creato_il': piano['creato_il'],
        'modificato_il': modificatoIl,
        'aggiornato': FieldValue.serverTimestamp(),
        if (testo.length <= maxPianoLeggibile) ...{'formato': 'mappa', 'piano': diviso.base}
        else ...{'formato': 'json+gzip', 'dati': Blob(Uint8List.fromList(comprimi(diviso.base)))},
      });
    } else {
      b.set(doc, {'modificato_il': modificatoIl, 'aggiornato': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    }
    for (final e in diviso.sedute.entries) {
      if (gia.sedute[e.key] != hashSedute[e.key]) {
        b.set(doc.collection('sedute').doc(e.key), {...e.value, 'aggiornato': FieldValue.serverTimestamp()});
      }
    }
    for (final k in gia.sedute.keys) {
      if (!diviso.sedute.containsKey(k)) b.delete(doc.collection('sedute').doc(k));
    }
    b.set(utente, {'piano_attivo': id, 'aggiornato': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    // niente await sulla conferma del server: offline la scrittura resta in coda
    b.commit().ignore();
    _inviato[id] = _Inviato(hashBase, hashSedute);
  }

  @override
  Future<void> archiviaPiano() async {
    _utente(_uid).set({'piano_attivo': null, 'aggiornato': FieldValue.serverTimestamp()}, SetOptions(merge: true)).ignore();
  }

  @override
  Future<Json> profilo() async => (await _utente(_uid).get()).data() ?? {};

  @override
  Future<void> salvaProfilo(Json campi) async {
    final u = _auth.currentUser;
    final nome = campi['nome']?.toString().trim();
    if (u != null && nome != null && nome.isNotEmpty && nome != u.displayName) await u.updateDisplayName(nome);
    _utente(_uid).set({...campi, 'aggiornato': FieldValue.serverTimestamp()}, SetOptions(merge: true)).ignore();
  }

  @override
  Future<List<Json>> misure() async {
    final q = await _utente(_uid).collection('misure').orderBy('data').get();
    return [for (final d in q.docs) d.data()];
  }

  @override
  Future<void> salvaMisura(Json misura) async {
    _utente(_uid).collection('misure').doc(misura['data'].toString()).set({...misura, 'aggiornato': FieldValue.serverTimestamp()}).ignore();
  }

  @override
  Future<void> eliminaMisura(String data) async {
    _utente(_uid).collection('misure').doc(data).delete().ignore();
  }
}

class _Inviato {
  _Inviato(this.base, this.sedute);
  final int? base;
  final Map<String, int> sedute;
}

/// Errori di Google Sign-In in italiano. Su Android un'app non autorizzata
/// (impronta SHA-1 della firma non registrata in Firebase, o json vecchio)
/// arriva come "canceled" con il dettaglio "[16] Account reauth failed".
String messaggioGoogle(String codice, String? dettaglio) {
  final d = (dettaglio ?? '').trim();
  const configurazione = 'Google non riconosce questa versione dell\'app. Va aggiunta in Firebase l\'impronta SHA-1 '
      'della firma (per l\'app scaricata da Play: quella di "Firma dell\'app" in Play Console), poi riprova tra qualche minuto.';
  if (codice == 'clientConfigurationError' || codice == 'providerConfigurationError' || d.contains('serverClientId')) {
    return 'Accesso con Google non configurato: serve il google-services.json scaricato dopo aver attivato Google in Firebase.';
  }
  if (codice == 'canceled') {
    return d.isEmpty ? 'Accesso con Google annullato.' : '$configurazione\n(dettaglio: $d)';
  }
  if (codice == 'interrupted') return 'Accesso con Google interrotto: riprova.';
  if (codice == 'uiUnavailable') return 'Non riesco ad aprire la scelta dell\'account Google: riprova.';
  return 'Accesso con Google non riuscito ($codice${d.isEmpty ? '' : ': $d'}).';
}

/// Messaggi di Firebase Auth in italiano.
String messaggioAccesso(String codice, [String? altro]) => switch (codice) {
      'invalid-email' => 'L\'email non è scritta bene.',
      'user-not-found' => 'Non c\'è un account con questa email: tocca NUOVO ACCOUNT per crearlo.',
      'wrong-password' || 'invalid-credential' || 'INVALID_LOGIN_CREDENTIALS' =>
        'Email o password sbagliate. Se non hai ancora un account, tocca NUOVO ACCOUNT; se l\'hai creato con Google, usa ENTRA CON GOOGLE.',
      'email-already-in-use' => 'C\'è già un account con questa email: entra, o recupera la password.',
      'weak-password' => 'Password troppo debole: almeno 6 caratteri.',
      'user-disabled' => 'Questo account è stato disattivato.',
      'too-many-requests' => 'Troppi tentativi: riprova tra qualche minuto.',
      'network-request-failed' => 'Serve la connessione per entrare.',
      'requires-recent-login' => 'Per sicurezza rifai l\'accesso e riprova.',
      'operation-not-allowed' => 'Questo tipo di accesso non è attivo in Firebase.',
      'account-exists-with-different-credential' => 'Questa email è già usata con un altro tipo di accesso.',
      _ => 'Accesso non riuscito ($codice)${altro == null ? '' : ': $altro'}',
    };

// ------------------------------------------------------------ sincronia
/// Cosa sa il telefono della copia sul cloud (file cloud.json accanto al piano).
class StatoCloud {
  StatoCloud({this.sincronizzato, this.sporco = false, this.modificatoIl, this.ricominciato = false});

  /// modificato_il dell'ultima versione inviata o presa dal cloud.
  String? sincronizzato;

  /// Il piano sul telefono è cambiato dopo l'ultima sincronia.
  bool sporco;

  /// Quando il piano sul telefono è cambiato l'ultima volta.
  String? modificatoIl;

  /// "Ricomincia da capo": la copia sul cloud non torna sul telefono da sola.
  bool ricominciato;

  Json toJson() => {'sincronizzato': sincronizzato, 'sporco': sporco, 'modificato_il': modificatoIl, 'ricominciato': ricominciato};
  static StatoCloud daJson(Map? m) => StatoCloud(
        sincronizzato: m?['sincronizzato'] as String?,
        sporco: m?['sporco'] == true,
        modificatoIl: m?['modificato_il'] as String?,
        ricominciato: m?['ricominciato'] == true,
      );
}

enum Azione { niente, invia, prendi, conflitto }

/// Telefono e cloud a confronto: chi ha la versione buona.
Azione decidi({required Json? locale, required CopiaCloud? remoto, required StatoCloud st}) {
  if (remoto == null) return locale == null ? Azione.niente : Azione.invia;
  if (locale == null) return st.ricominciato ? Azione.niente : Azione.prendi;
  if (remoto.modificatoIl == st.sincronizzato) return st.sporco ? Azione.invia : Azione.niente;
  // il cloud è cambiato da un altro telefono (o è il primo accesso su questo)
  if (stessoPiano(locale, remoto.piano)) return Azione.niente;
  if (!st.sporco && st.sincronizzato != null) return Azione.prendi;
  return Azione.conflitto;
}

/// Pagine pubbliche (GitHub Pages del repo).
const urlPrivacy = 'https://enricocollini.github.io/AppPale/privacy.html';
const urlEliminaAccount = 'https://enricocollini.github.io/AppPale/elimina-account.html';

String adessoUtc() => DateTime.now().toUtc().toIso8601String();
