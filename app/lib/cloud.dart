// Account e copia del piano sul cloud (Firebase), facoltativi.
//
// L'app resta offline-first: il piano vive nel file sul telefono e funziona
// senza account. Con l'accesso Google il piano (diario compreso) viene copiato
// in Firestore, in utenti/{uid}/piani/attuale, compresso (gzip) in un campo
// bytes: un piano di 12 settimane con il diario pesa ~500 KB in JSON, ~60 KB
// compresso. Firestore tiene una cache sul telefono e manda le scritture
// quando torna la rete.
//
// Senza google-services.json (build di prova, test) Firebase non parte e
// l'app mostra "cloud non disponibile": tutto il resto funziona uguale.

import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'diario.dart';

class Account {
  const Account({required this.uid, this.nome, this.email});
  final String uid;
  final String? nome, email;
}

/// Il piano com'è sul cloud.
class CopiaCloud {
  const CopiaCloud({required this.piano, required this.modificatoIl});
  final Json piano;

  /// Quando il telefono che l'ha scritta l'aveva modificata (ISO, ora locale UTC).
  final String modificatoIl;
}

abstract class Cloud {
  Account? get account;
  Stream<Account?> get cambiAccount;
  Future<Account?> accedi();
  Future<void> esci();

  /// Cancella i dati sul cloud e l'account (il piano sul telefono resta).
  Future<void> eliminaAccount();
  Future<CopiaCloud?> scarica();
  Future<void> carica(Json piano, String modificatoIl);
}

List<int> comprimi(Json piano) => gzip.encode(utf8.encode(jsonEncode(piano)));
Json decomprimi(List<int> dati) => jsonDecode(utf8.decode(gzip.decode(dati))) as Json;

class CloudFirebase implements Cloud {
  CloudFirebase._();

  /// Null se Firebase non è configurato in questa build.
  static Future<CloudFirebase?> avvia() async {
    try {
      await Firebase.initializeApp();
      FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);
      await GoogleSignIn.instance.initialize();
      return CloudFirebase._();
    } catch (_) {
      return null;
    }
  }

  final _auth = FirebaseAuth.instance;
  final _db = FirebaseFirestore.instance;

  static Account? _daUtente(User? u) => u == null ? null : Account(uid: u.uid, nome: u.displayName, email: u.email);

  @override
  Account? get account => _daUtente(_auth.currentUser);

  @override
  Stream<Account?> get cambiAccount => _auth.authStateChanges().map(_daUtente);

  Future<AuthCredential?> _credenzialeGoogle() async {
    try {
      final g = await GoogleSignIn.instance.authenticate();
      final idToken = g.authentication.idToken;
      if (idToken == null) throw StateError('Google non ha dato il token');
      return GoogleAuthProvider.credential(idToken: idToken);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }

  @override
  Future<Account?> accedi() async {
    final cred = await _credenzialeGoogle();
    if (cred == null) return null;
    final r = await _auth.signInWithCredential(cred);
    return _daUtente(r.user);
  }

  @override
  Future<void> esci() async {
    await _auth.signOut();
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  DocumentReference<Map<String, dynamic>> _doc(String uid) => _db.collection('utenti').doc(uid).collection('piani').doc('attuale');

  @override
  Future<void> eliminaAccount() async {
    final u = _auth.currentUser;
    if (u == null) return;
    // prima i dati: le regole li lasciano cancellare solo a chi è ancora dentro
    await _doc(u.uid).delete();
    await _db.collection('utenti').doc(u.uid).delete();
    try {
      await u.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code != 'requires-recent-login') rethrow;
      final cred = await _credenzialeGoogle();
      if (cred == null) throw StateError('Serve rifare l\'accesso per eliminare l\'account');
      await u.reauthenticateWithCredential(cred);
      await u.delete();
    }
    try {
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
  }

  @override
  Future<CopiaCloud?> scarica() async {
    final u = _auth.currentUser;
    if (u == null) return null;
    final snap = await _doc(u.uid).get();
    final d = snap.data();
    if (d == null || d['dati'] is! Blob) return null;
    return CopiaCloud(piano: decomprimi((d['dati'] as Blob).bytes), modificatoIl: (d['modificato_il'] ?? '').toString());
  }

  @override
  Future<void> carica(Json piano, String modificatoIl) async {
    final u = _auth.currentUser;
    if (u == null) return;
    // niente await sulla conferma del server: offline la scrittura resta in coda
    _doc(u.uid).set({
      'dati': Blob(Uint8List.fromList(comprimi(piano))),
      'piano_id': piano['id'],
      'modificato_il': modificatoIl,
      'aggiornato': FieldValue.serverTimestamp(),
      'formato': 'json+gzip',
    }).ignore();
  }
}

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
  if (jsonEncode(locale) == jsonEncode(remoto.piano)) return Azione.niente;
  if (!st.sporco && st.sincronizzato != null) return Azione.prendi;
  return Azione.conflitto;
}

String adessoUtc() => DateTime.now().toUtc().toIso8601String();
