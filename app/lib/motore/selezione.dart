// Scelta pesata e casuale degli esercizi e proposta di alternative.
// Porting di selection.py.

import 'dart:math' as math;

import 'dati.dart';
import 'py.dart';

const esponentePopolarita = 1.4;

class ContestoScelta {
  ContestoScelta({
    required this.db,
    required this.rng,
    required this.livello,
    required this.eta,
    required this.bmi,
    required this.obiettivo,
    Set<String>? esclusi,
    Set<String>? gruppiPrioritari,
    Set<String>? eserciziBonus,
    this.bonusUnilaterale = false,
    Set<String>? daRuotare,
    Map<String, double>? penalita,
    Set<String>? bonusForte,
    Set<String>? preferiti,
  })  : preferiti = preferiti ?? {},
        esclusi = esclusi ?? {},
        gruppiPrioritari = gruppiPrioritari ?? {},
        eserciziBonus = eserciziBonus ?? {},
        daRuotare = daRuotare ?? {},
        penalita = penalita ?? {},
        bonusForte = bonusForte ?? {};

  final DatiMotore db;
  final PyRandom rng;
  final int livello;
  final int eta;
  final double bmi;
  final String obiettivo;
  final Set<String> esclusi;
  final Set<String> gruppiPrioritari;
  final Set<String> eserciziBonus;
  final bool bonusUnilaterale;
  final Set<String> daRuotare;
  final Map<String, double> penalita;
  final Set<String> bonusForte;

  /// Piano adattato: gli esercizi che c'erano già vincono quasi sempre (vuoto
  /// nei piani nuovi, che restano identici al builder Python).
  final Set<String> preferiti;
}

bool ammessoEsercizio(Json e, ContestoScelta ctx) {
  if (ctx.esclusi.contains(e['id'])) return false;
  final liv = e['livello'] as int;
  if (liv > ctx.livello + 1) return false;
  if (liv == ctx.livello + 1 && e['complessita_tecnica'] == 'alta') return false;
  if (ctx.eta >= 60 && e['complessita_tecnica'] == 'alta') return false;
  return true;
}

double peso(Json e, Map slot, ContestoScelta ctx, List<Json> seduta, Set<String> usatiSettimana) {
  var w = math.pow((e['popolarita'] as num).toDouble(), esponentePopolarita).toDouble();
  final ruolo = slot['ruolo'];
  final pref = slot['pref'];
  final attr = DatiMotore.attrezzoPrincipale(e);
  final primari = (e['muscoli_primari'] as List?) ?? const [];

  if ((e['livello'] as int) > ctx.livello) w *= 0.35;
  if (ctx.livello == 1) w *= const {'bassa': 1.5, 'media': 1.0, 'alta': 0.3}[e['complessita_tecnica']]!;

  if (ruolo == 'principale') {
    if (e['tipo'] == 'multiarticolare' && !vero(e['unilaterale'])) w *= 1.5;
    if (ctx.livello >= 3 && attr == 'bilanciere') w *= 1.6;
    if (ctx.obiettivo == 'forza' && attr == 'bilanciere') w *= 2.0;
    if (vero(e['unilaterale'])) w *= 0.4;
  }
  if (ctx.livello >= 2 && attr == 'corpo_libero' && const ['squat', 'hinge', 'lunge', 'push_orizzontale'].contains(e['schema'])) {
    w *= (ruolo == 'principale' || ruolo == 'secondario') ? 0.1 : 0.3;
  }
  if (ruolo == 'accessorio' || ruolo == 'isolamento') {
    if (attr == 'macchina' || attr == 'cavi') w *= 1.2;
  }

  if (pref == 'macchina') {
    w *= (attr == 'macchina' || attr == 'multipower') ? 3.0 : 0.4;
  } else if (pref == 'inclinata') {
    w *= primari.contains('pettorale_alto') ? 4.0 : 0.15;
  } else if (pref == 'piana') {
    w *= primari.contains('pettorale_alto') ? 0.15 : 1.5;
  } else if (pref == 'leggero') {
    w *= const {'basso': 3.0, 'medio': 1.0, 'alto': 0.15}[e['carico_assiale_colonna']]!;
  } else if (pref == 'pesante') {
    w *= const {'basso': 0.6, 'medio': 1.0, 'alto': 2.0}[e['carico_assiale_colonna']]!;
  } else if (pref == 'cavi_macchina') {
    w *= (attr == 'macchina' || attr == 'cavi') ? 2.0 : 0.6;
  }

  final contr = e['contributi'] as Map<String, double>;
  if (ctx.gruppiPrioritari.any((g) => (contr[g] ?? 0) >= 1)) w *= 1.8;

  if (ctx.bonusForte.contains(e['id'])) {
    w *= 3.5;
  } else if (ctx.eserciziBonus.contains(e['id'])) {
    w *= 2.0;
  }
  w *= ctx.penalita[e['id']] ?? 1.0;
  if (ctx.bonusUnilaterale && vero(e['unilaterale']) && ruolo != 'principale') w *= 1.5;

  if (usatiSettimana.contains(e['id'])) w *= ruolo == 'principale' ? 0.3 : 0.08;
  if (ctx.daRuotare.contains(e['id'])) w *= 0.12;

  if (e['carico_assiale_colonna'] == 'alto' && seduta.any((x) => x['carico_assiale_colonna'] == 'alto')) {
    w *= pref == 'pesante' ? 0.6 : 0.2;
  }

  if (ctx.bmi >= 30) {
    if (attr == 'macchina' || attr == 'cavi') w *= 1.3;
    if (attr == 'corpo_libero' && const ['push_orizzontale', 'pull_verticale', 'lunge'].contains(e['schema'])) w *= 0.4;
  }
  if (ctx.eta >= 50 && e['carico_assiale_colonna'] == 'alto') w *= 0.6;
  if (ctx.preferiti.contains(e['id']) && !usatiSettimana.contains(e['id'])) w *= 1000;
  return w;
}

List<Json> candidatiSlot(Map slot, ContestoScelta ctx) =>
    [for (final e in ctx.db.candidati(slot['schema'] as String, slot['distretto'] as String?)) if (ammessoEsercizio(e, ctx)) e];

Json? scegli(Map slot, ContestoScelta ctx, List<Json> seduta, Set<String> usatiSettimana, {Set<String>? escludi}) {
  var cand = [for (final e in candidatiSlot(slot, ctx)) if (escludi == null || escludi.isEmpty || !escludi.contains(e['id'])) e];
  final idsSeduta = {for (final x in seduta) x['id']};
  cand = [for (final e in cand) if (!idsSeduta.contains(e['id'])) e];
  if (cand.isEmpty) return null;
  final pesi = [for (final e in cand) peso(e, slot, ctx, seduta, usatiSettimana)];
  return ctx.rng.scegliPesato(cand, pesi);
}

/// Alternative per lo slot (es. macchina occupata) [MET 6.8, ENF 5.3].
List<Json> alternative(Json scelto, Map slot, ContestoScelta ctx, {int n = 4}) {
  final cand = [for (final e in candidatiSlot(slot, ctx)) if (e['id'] != scelto['id']) e];
  if (cand.isEmpty) return [];
  final attr = DatiMotore.attrezzoPrincipale(scelto);
  final dbAlt = {...((scelto['alternative'] as List?) ?? const [])};

  double score(Json e) {
    var s = DatiMotore.similarita(scelto, e);
    s += DatiMotore.attrezzoPrincipale(e) != attr ? 0.25 : 0.0;
    s += dbAlt.contains(e['id']) ? 0.15 : 0.0;
    s += (e['popolarita'] as num) / 20;
    s -= (e['livello'] as int) > ctx.livello ? 0.3 : 0.0;
    return s;
  }

  ordinaStabile<Json>(cand, (e) => score(e), reverse: true);
  final scelti = cand.take(n).toList();
  if (scelti.isNotEmpty && scelti.every((e) => DatiMotore.attrezzoPrincipale(e) == attr)) {
    final diverso = cand.skip(n).where((e) => DatiMotore.attrezzoPrincipale(e) != attr).firstOrNull;
    if (diverso != null) scelti[scelti.length - 1] = diverso;
  }
  return [for (final e in scelti) DatiMotore.schedaBreve(e)];
}
