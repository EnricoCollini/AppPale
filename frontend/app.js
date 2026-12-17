// AppPale - frontend minimo per provare le API del generatore.
// Nessuna dipendenza: il piano vive nel browser (localStorage) e viene
// rimandato al backend per modifiche e per il ciclo successivo.

const API = "/api";
const STORAGE_KEY = "apppale.piano";

const state = {
  opzioni: null,
  piano: null,
  bloccoAttivo: 0,
  settimanaAnalisi: 1,
  settimanaLog: 1,
  diario: false,
  dialog: null, // {modo: "scegli"|"aggiungi", slotId?, sedutaId?, schema?, distretto?}
  continua: null, // riepilogo del ciclo mentre si riconfermano i parametri per il successivo
};

// ---------------------------------------------------------------- utilità
const $ = (sel) => document.querySelector(sel);

function h(tag, attrs = {}, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === "class") el.className = v;
    else if (k.startsWith("on")) el.addEventListener(k.slice(2), v);
    else if (k === "html") el.innerHTML = v; // usato solo con stringhe costanti
    else el.setAttribute(k, v === true ? "" : v);
  }
  for (const c of children.flat()) {
    if (c === null || c === undefined || c === false) continue;
    el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return el;
}

function toast(msg, ms = 3500) {
  const t = $("#toast");
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toast._t);
  toast._t = setTimeout(() => (t.hidden = true), ms);
}

async function api(path, body) {
  const opts = body === undefined ? {} : { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) };
  const res = await fetch(API + path, opts);
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const det = Array.isArray(data.dettagli) ? "\n• " + data.dettagli.join("\n• ") : "";
    throw new Error((data.errore || `Errore ${res.status}`) + det);
  }
  return data;
}

async function conCaricamento(fn) {
  document.body.classList.add("loading");
  try {
    return await fn();
  } catch (e) {
    toast(e.message, 6000);
    throw e;
  } finally {
    document.body.classList.remove("loading");
  }
}

function salvaPiano(piano) {
  state.piano = piano;
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(piano));
  } catch (_) { /* quota piena: si continua in memoria */ }
  $("#btn-scarica").disabled = !piano;
}

// ------------------------------------------------------------ onboarding
function riempiOpzioni(o) {
  const fill = (sel, items) => {
    sel.innerHTML = "";
    for (const it of items) sel.append(h("option", { value: it.id }, it.nome));
  };
  fill($("#sel-obiettivo"), o.obiettivi);
  $("#sel-obiettivo").value = "ibrido";
  fill($("#sel-metodologia"), o.metodologie.map((m) => ({ id: m.id, nome: m.id === "auto" ? m.nome : `${m.nome} (${m.giorni.join("/")} gg)` })));
  fill($("#sel-progressione"), o.modelli_progressione);

  const chips = (cont, items, name) => {
    cont.innerHTML = "";
    for (const it of items) {
      const c = h("span", { class: "chip", "data-name": name, "data-id": it.id }, it.nome);
      c.addEventListener("click", () => c.classList.toggle("on"));
      cont.append(c);
    }
  };
  chips($("#chips-sport"), o.sport, "sport");
  chips($("#chips-zone"), o.zone, "zone_prioritarie");
  chips($("#chips-infortuni"), o.infortuni, "infortuni");
  for (const c of document.querySelectorAll('#chips-infortuni .chip')) c.title = o.infortuni.find((x) => x.id === c.dataset.id).nota;
  fill($("#sel-focus-sport"), o.focus_sport);
  $("#sel-focus-sport").value = "bilanciato";
  $("#chips-sport").addEventListener("click", aggiornaFocusSport);
}

// il focus (potenziamento / prevenzione) ha senso solo se c'è almeno uno sport
function aggiornaFocusSport() {
  const conSport = !!document.querySelector('.chip.on[data-name="sport"]');
  $("#lbl-focus-sport").hidden = !conSport;
  $("#desc-focus-sport").hidden = !conSport;
}

function leggiProfilo() {
  const f = new FormData($("#form-profilo"));
  const p = {};
  for (const [k, v] of f.entries()) p[k] = v;
  for (const k of ["eta", "giorni", "durata_seduta_min"]) p[k] = parseInt(p[k], 10);
  for (const k of ["altezza_cm", "peso_kg"]) p[k] = parseFloat(p[k]);
  p.sport = [...document.querySelectorAll('.chip.on[data-name="sport"]')].map((c) => c.dataset.id);
  p.zone_prioritarie = [...document.querySelectorAll('.chip.on[data-name="zone_prioritarie"]')].map((c) => c.dataset.id);
  p.infortuni = [...document.querySelectorAll('.chip.on[data-name="infortuni"]')].map((c) => c.dataset.id);
  if (!p.sport.length) delete p.focus_sport;
  const settimane = parseInt(p.settimane, 10);
  const seed = p.seed ? parseInt(p.seed, 10) : null;
  delete p.settimane;
  delete p.seed;
  return { profilo: p, settimane, seed };
}

function impostaProfilo(p) {
  const form = $("#form-profilo");
  for (const [k, v] of Object.entries(p || {})) {
    const el = form.elements[k];
    if (el && typeof v !== "object") el.value = v;
  }
  document.querySelectorAll(".chip").forEach((c) => {
    const lista = p[c.dataset.name] || [];
    c.classList.toggle("on", lista.includes(c.dataset.id));
  });
  aggiornaFocusSport();
}

async function onGenera(ev) {
  ev.preventDefault();
  $("#errori-profilo").hidden = true;
  const body = leggiProfilo();
  try {
    const piano = state.continua
      ? await conCaricamento(() => api("/piani/continua", corpoContinua(body)))
      : await conCaricamento(() => api("/piani/genera", body));
    esciDaRiepilogo();
    state.bloccoAttivo = 0;
    salvaPiano(piano);
    mostraPiano();
  } catch (e) {
    const box = $("#errori-profilo");
    box.textContent = e.message;
    box.hidden = false;
  }
}

// ------------------------------------------------------ riepilogo del ciclo
// Si rivede com'è andato il ciclo (anche a metà) e si riconfermano tutti i
// parametri del profilo, poi il motore ripianifica dai dati del diario.
const ETICHETTE_STATO = { progresso: "progresso", stallo: "stallo", regressione: "regressione", dati_insufficienti: "pochi dati" };

function corpoContinua(body) {
  // al backend vanno solo i parametri cambiati: se l'esperienza non cambia,
  // il motore può ancora decidere da solo il passaggio di livello
  const vecchio = state.piano.profilo;
  const modifiche = {};
  for (const [k, v] of Object.entries(body.profilo)) {
    if (JSON.stringify(v) !== JSON.stringify(vecchio[k] ?? (Array.isArray(v) ? [] : undefined))) modifiche[k] = v;
  }
  if (!body.profilo.sport.length) modifiche.sport = [];
  return { piano: state.piano, settimane: body.settimane, seed: body.seed, modifiche_profilo: modifiche, fino_a_settimana: state.continua.fino_a_settimana };
}

function esciDaRiepilogo() {
  state.continua = null;
  $("#riepilogo-ciclo").hidden = true;
  $("#titolo-profilo").textContent = "Conosciamoci";
  $("#intro-profilo").textContent = "Rispondi a qualche domanda: il motore sceglie split, esercizi, volume e carichi con regole fisse e un pizzico di casualità.";
  $("#btn-genera").textContent = "Genera la scheda";
}

async function apriRiepilogo() {
  const r = await conCaricamento(() => api("/piani/riepilogo", { piano: state.piano }));
  state.continua = r;
  impostaProfilo(state.piano.profilo);
  renderRiepilogo(r);
  $("#titolo-profilo").textContent = "Riconferma i parametri";
  $("#intro-profilo").textContent = "Controlla tutto: peso, giorni, metodologia, sport e focus, infortuni, zone. Quello che cambi vale per il prossimo ciclo; il resto lo decide il motore dal diario.";
  $("#btn-genera").textContent = r.completo ? "Genera il ciclo successivo" : `Ripianifica dalla settimana ${r.settimana_raggiunta}`;
  mostraProfilo();
}

function renderRiepilogo(r) {
  const box = $("#riepilogo-ciclo");
  box.innerHTML = "";
  box.hidden = false;
  const kg = (v) => `${Math.round(v).toLocaleString("it-IT", { useGrouping: "always" })} kg`;
  const tile = (valore, etichetta) => h("div", { class: "tile" }, h("strong", {}, valore), h("span", { class: "muted small" }, etichetta));
  const maxT = Math.max(1, ...r.per_settimana.map((w) => w.tonnellaggio_kg));
  const usaGiorni = r.giorni_suggeriti
    ? h("button", { type: "button", class: "ghost mini", onclick: () => { $("#form-profilo").elements.giorni.value = r.giorni_suggeriti; toast(`Impostati ${r.giorni_suggeriti} giorni a settimana`); } }, `Usa ${r.giorni_suggeriti} giorni`)
    : null;
  box.append(
    h("div", { class: "row-between" },
      h("h1", {}, r.completo ? "Ciclo concluso" : r.settimana_raggiunta ? `Ciclo alla settimana ${r.settimana_raggiunta} di ${r.settimane_piano}` : "Riepilogo del ciclo"),
      h("button", { type: "button", class: "ghost", onclick: () => { esciDaRiepilogo(); mostraPiano(); } }, "Torna al piano"),
    ),
    h("div", { class: "tiles" },
      tile(`${r.settimana_raggiunta}/${r.settimane_piano}`, "settimane fatte"),
      tile(`${r.sedute_completate}/${r.sedute_pianificate}`, r.completo ? "sedute completate" : "sedute fino a qui"),
      tile(r.media_sedute_settimana != null ? `${String(r.media_sedute_settimana).replace(".", ",")}/${r.giorni_programmati}` : "–", "sedute a settimana"),
      tile(kg(r.tonnellaggio_kg), "tonnellaggio registrato"),
    ),
    r.suggerimenti.length ? h("ul", { class: "avvisi" }, r.suggerimenti.map((x) => h("li", {}, x)), usaGiorni ? h("li", { class: "nessun-punto" }, usaGiorni) : null) : null,
    h("div", { class: "riep-grid" },
      h("div", {},
        h("h3", {}, "Settimana per settimana"),
        h("table", { class: "riep-sett" },
          h("thead", {}, h("tr", {}, h("th", {}, "Sett."), h("th", {}, "Sedute"), h("th", {}, "Tonnellaggio"))),
          h("tbody", {}, r.per_settimana.map((w) => h("tr", { class: w.percorsa ? "" : "muted" },
            h("td", {}, `${w.settimana}${w.tipo === "scarico" ? " (scarico)" : ""}`),
            h("td", {}, w.percorsa ? `${w.completate}/${w.pianificate}${w.saltate ? ` · ${w.saltate} saltate` : ""}` : "–"),
            h("td", {}, w.tonnellaggio_kg ? h("div", { class: "riep-bar" }, h("span", { style: `width:${(w.tonnellaggio_kg / maxT) * 100}%` }), kg(w.tonnellaggio_kg)) : "–"),
          ))),
        ),
      ),
      h("div", {},
        h("h3", {}, "Esercizi"),
        r.esercizi.length
          ? h("ul", { class: "riep-ex" }, r.esercizi.slice(0, 12).map((e) => h("li", {},
              h("span", { class: `stato ${e.stato}` }, ETICHETTE_STATO[e.stato] || e.stato), " ", e.nome,
              e.variazione_pct != null ? h("span", { class: "muted small" }, ` ${e.variazione_pct > 0 ? "+" : ""}${String(e.variazione_pct).replace(".", ",")}%`) : null,
              e.e1rm_finale ? h("span", { class: "muted small" }, ` · e1RM ${String(e.e1rm_finale).replace(".", ",")} kg`) : null)))
          : h("p", { class: "muted" }, "Nessun esercizio registrato nel diario."),
        r.non_graditi.length ? h("p", { class: "small" }, h("strong", {}, "Non graditi (verranno esclusi): "), r.non_graditi.join(", ")) : null,
        r.sostituzioni.length ? h("p", { class: "small" }, h("strong", {}, "Sostituiti in palestra: "), r.sostituzioni.map((x) => `${x.pianificato} → ${x.fatto} (${x.volte}×)`).join(", ")) : null,
      ),
    ),
  );
}

// ------------------------------------------------------------------ piano
function mostraProfilo() {
  $("#vista-profilo").hidden = false;
  $("#vista-piano").hidden = true;
}

function mostraPiano() {
  if (!state.piano) return mostraProfilo();
  $("#vista-profilo").hidden = true;
  $("#vista-piano").hidden = false;
  renderHeader();
  renderContinuita();
  renderTabs();
  renderSelettoriSettimana();
  renderSedute();
  renderAnalisi();
  window.scrollTo({ top: 0, behavior: "smooth" });
}

function renderHeader() {
  const p = state.piano;
  const par = p.parametri;
  const prof = p.profilo;
  const box = $("#piano-header");
  box.innerHTML = "";
  const nomeSport = (id) => (state.opzioni?.sport.find((s) => s.id === id) || { nome: id }).nome;
  const nomeFocus = (id) => (state.opzioni?.focus_sport.find((s) => s.id === id) || { nome: id }).nome;
  const nomeZona = (id) => (state.opzioni?.zone.find((s) => s.id === id) || { nome: id }).nome;
  box.append(
    h("div", { class: "row-between" },
      h("h1", {}, `Piano di ${par.settimane} settimane · ${par.split_nome}`),
      h("button", { class: "ghost", onclick: () => { impostaProfilo(prof); mostraProfilo(); } }, "Modifica profilo"),
    ),
    h("div", { class: "badges" },
      h("span", { class: "badge" }, `Livello ${par.livello_nome}`),
      h("span", { class: "badge" }, par.obiettivo_nome),
      h("span", { class: "badge" }, `${par.giorni_pesi} sedute/settimana`),
      h("span", { class: "badge" }, par.modello_progressione_nome),
      ...par.zone_prioritarie.map((z) => h("span", { class: "badge" }, `Priorità: ${nomeZona(z)} (${par.intensita_enfasi})`)),
      ...par.sport.map((s) => h("span", { class: "badge grey" }, `Sport: ${nomeSport(s)}`)),
      par.sport.length && par.focus_sport ? h("span", { class: "badge grey" }, `Focus sport: ${nomeFocus(par.focus_sport)}`) : null,
      ...(par.infortuni || []).map((i) => h("span", { class: "badge warn", title: i.nota }, `Infortunio: ${i.nome.split(" (")[0]}`)),
      h("span", { class: "badge grey" }, `${prof.sesso === "F" ? "Donna" : "Uomo"}, ${prof.eta} anni, ${prof.peso_kg} kg, BMI ${prof.derivati.bmi}`),
      h("span", { class: "badge grey", title: "Rigenerando con lo stesso seed e gli stessi input ottieni lo stesso piano" }, `seed ${p.generazione.seed}`),
      p.generazione.modalita === "continuazione" ? h("span", { class: "badge" }, `Continuazione · ciclo ${p.storico.cicli_completati + 1}`) : null,
    ),
  );
  const avvisi = [...(p.avvisi || []), ...(par.note_sport || []), ...(par.infortuni || []).map((i) => i.nota)];
  if (avvisi.length) box.append(h("ul", { class: "avvisi" }, avvisi.map((a) => h("li", {}, a))));
}

function renderContinuita() {
  const c = state.piano.continuita;
  const box = $("#piano-continuita");
  box.innerHTML = "";
  box.hidden = !c;
  if (!c) return;
  const variazioni = Object.entries(c.variazioni_volume || {});
  box.append(
    h("h2", {}, "Cosa è cambiato rispetto al ciclo precedente"),
    h("p", { class: "muted small" }, `Aderenza ${Math.round(c.aderenza * 100)}% (${c.sedute_eseguite}/${c.sedute_pianificate} sedute registrate) · livello precedente: ${c.livello_precedente}`),
    variazioni.length
      ? h("p", { class: "small" }, "Volume iniziale: " + variazioni.map(([g, d]) => `${state.opzioni?.gruppi[g] || g} ${d > 0 ? "+" : ""}${d}`).join(", "))
      : null,
    h("div", { class: "table-wrap" },
      h("table", {},
        h("thead", {}, h("tr", {}, h("th", {}, "Esercizio"), h("th", {}, "Esito"), h("th", {}, "Decisione"), h("th", {}, "Motivo"))),
        h("tbody", {}, c.decisioni.map((d) => h("tr", {}, h("td", {}, d.esercizio), h("td", {}, d.stato.replace("_", " ")), h("td", {}, d.decisione), h("td", { class: "muted" }, d.motivo)))),
      ),
    ),
  );
}

function renderTabs() {
  const nav = $("#tabs-blocchi");
  nav.innerHTML = "";
  state.piano.blocchi.forEach((b, i) => {
    const w = b.settimane;
    nav.append(
      h("button", {
        class: "tab" + (i === state.bloccoAttivo ? " on" : ""),
        onclick: () => {
          state.bloccoAttivo = i;
          state.settimanaLog = w[0].settimana;
          state.settimanaAnalisi = w[0].settimana;
          renderTabs();
          renderSelettoriSettimana();
          renderSedute();
          renderAnalisi();
        },
      }, `Blocco ${b.indice} · sett. ${w[0].settimana}-${w[w.length - 1].settimana} · ${b.fase}`),
    );
  });
}

function renderSelettoriSettimana() {
  const blocco = state.piano.blocchi[state.bloccoAttivo];
  const tutte = state.piano.analisi.settimane;
  const selLog = $("#sel-settimana-log");
  selLog.innerHTML = "";
  for (const w of blocco.settimane) selLog.append(h("option", { value: w.settimana }, `${w.settimana}${w.tipo === "scarico" ? " (scarico)" : ""}`));
  if (!blocco.settimane.some((w) => w.settimana === state.settimanaLog)) state.settimanaLog = blocco.settimane[0].settimana;
  selLog.value = state.settimanaLog;

  const selA = $("#sel-settimana-analisi");
  selA.innerHTML = "";
  for (const w of tutte) selA.append(h("option", { value: w.settimana }, `${w.settimana} · blocco ${w.blocco}${w.tipo === "scarico" ? " (scarico)" : ""}`));
  if (!tutte.some((w) => w.settimana === state.settimanaAnalisi)) state.settimanaAnalisi = tutte[0].settimana;
  selA.value = state.settimanaAnalisi;
}

function formatoSerie(ex, w) {
  const r = w.ripetizioni || ex.ripetizioni;
  const sc = w.schema_ripetizioni || (w.ripetizioni ? null : ex.schema_ripetizioni);
  if (sc && w.tipo === "carico" && w.serie === sc.length) return sc.join("/");
  const unita = r.unita === "ripetizioni" ? "" : r.unita === "secondi" ? " s" : " m";
  return `${w.serie}×${r.min}-${r.max}${unita}`;
}

function renderSedute() {
  const cont = $("#sedute");
  cont.innerHTML = "";
  const blocco = state.piano.blocchi[state.bloccoAttivo];
  // con il diario aperto si vede solo la settimana che si sta registrando
  const visibili = state.diario ? blocco.settimane.filter((w) => w.settimana === state.settimanaLog) : blocco.settimane;
  for (const s of blocco.sedute) {
    const head = h("tr", {},
      h("th", {}, "Esercizio"),
      h("th", {}, "Rec."),
      ...visibili.map((w) => h("th", {}, `Sett. ${w.settimana}${w.tipo === "scarico" ? " (scarico)" : ""}`)),
      h("th", {}, ""),
    );
    const rows = s.esercizi.map((ex) => rigaEsercizio(ex, blocco, visibili));
    cont.append(
      h("div", { class: "card seduta" },
        h("h2", {}, h("span", {}, `${s.giorno} · ${s.nome}`), h("small", {}, `~${s.durata_stimata_min} min · ${s.esercizi.length} esercizi`)),
        s.preparazione ? riscaldamento(s, blocco, visibili) : null,
        h("div", { class: "table-wrap" }, h("table", {}, h("thead", {}, head), h("tbody", {}, rows))),
        h("div", { class: "actions" }, h("button", { class: "ghost mini", onclick: () => apriDialog({ modo: "aggiungi", sedutaId: s.seduta_id }) }, "+ Aggiungi esercizio")),
        s.preparazione ? defaticamento(s) : null,
      ),
    );
  }
}

// ------------------------------------------------- riscaldamento e mobilità
// Parte informativa e facoltativa: non entra in serie, volume né tonnellaggio.
function voceMobilita(x) {
  // l'omino si crea solo quando la tendina si apre (vedi spriteAllApertura)
  return h("li", { class: "prep-voce" },
    h("div", { class: "prep-sprite", "data-id": x.id }),
    h("div", {},
      h("strong", {}, x.nome), ` ${x.dosaggio}`,
      h("span", { class: "muted small" }, ` · ${x.motivo}`),
      h("div", { class: "small" }, x.descrizione || x.cue || ""),
    ),
  );
}

function spriteAllApertura(det) {
  det.addEventListener("toggle", () => {
    if (!det.open) return;
    for (const box of det.querySelectorAll(".prep-sprite:empty")) {
      const el = Animazioni.elemento(box.dataset.id, 1);
      if (el) box.append(el);
      else box.classList.add("vuoto");
    }
  });
  return det;
}

function kgAvvicinamento(kg, perc) {
  const v = Math.round((kg * perc) / 100 / 2.5) * 2.5;
  return v >= 2.5 ? `${v.toLocaleString("it-IT")} kg` : "a vuoto";
}

function riscaldamento(s, blocco, visibili) {
  const pr = s.preparazione;
  const g = pr.riscaldamento_generale;
  const a = pr.serie_avvicinamento;
  let avv = null;
  if (a) {
    const ex = s.esercizi.find((x) => x.slot_id === a.slot_id);
    // kg calcolati sul carico della settimana mostrata (la prima se sono tutte visibili)
    const w = ex && (ex.settimane.find((x) => x.settimana === visibili[0].settimana) || ex.settimane[0]);
    const kg = w && w.carico_kg;
    avv = h("div", {},
      h("h4", {}, `3. Serie di avvicinamento · ${a.esercizio}`),
      a.schema.length
        ? h("ol", { class: "avvicinamento" }, a.schema.map((x) =>
            h("li", {}, `${x.percentuale}% × ${x.ripetizioni}`, kg ? h("span", { class: "kg" }, ` ${kgAvvicinamento(kg, x.percentuale)}`) : null)))
        : null,
      h("p", { class: "muted small" }, a.nota + (kg && visibili.length > 1 ? ` I kg sono calcolati sulla settimana ${w.settimana}.` : "")),
    );
  }
  const ids = g.opzioni_id || [];
  return spriteAllApertura(h("details", { class: "prep" },
    h("summary", {}, "Riscaldamento (facoltativo, non conta nel volume)"),
    h("h4", {}, `1. Generale · ${g.minuti} min`),
    h("div", { class: "prep-cardio" }, g.opzioni.map((nome, i) =>
      h("div", { class: "prep-cardio-voce" }, ids[i] ? h("div", { class: "prep-sprite", "data-id": ids[i] }) : h("div", { class: "prep-sprite vuoto" }), h("span", { class: "small" }, nome)))),
    h("p", { class: "small" }, `Intensità ${g.intensita}. `, h("span", { class: "muted" }, g.perche)),
    h("h4", {}, "2. Mobilità e attivazione per gli esercizi di oggi"),
    h("ul", { class: "prep-list" }, pr.riscaldamento_specifico.map(voceMobilita)),
    avv,
  ));
}

function defaticamento(s) {
  const pr = s.preparazione;
  return spriteAllApertura(h("details", { class: "prep" },
    h("summary", {}, "Mobilità e defaticamento a fine seduta (facoltativi)"),
    h("h4", {}, "Mobilità e allungamento"),
    h("ul", { class: "prep-list" }, pr.mobilita_finale.esercizi.map(voceMobilita)),
    h("p", { class: "muted small" }, pr.mobilita_finale.nota),
    h("h4", {}, `Defaticamento · ${pr.defaticamento.minuti} min`),
    h("p", { class: "small" }, `${pr.defaticamento.attivita}. `, h("span", { class: "muted" }, pr.defaticamento.nota)),
  ));
}

function rigaEsercizio(ex, blocco, visibili) {
  const numeri = new Set(visibili.map((w) => w.settimana));
  const e = ex.esercizio;
  const nomeCell = h("td", {},
    h("div", {},
      h("span", { class: "ex-name" }, e.nome),
      h("span", { class: "ruolo " + (ex.ruolo === "principale" ? "principale" : "") }, ex.ruolo),
      ex.prioritario ? h("span", { class: "ruolo prio" }, "priorità") : null,
      ex.aggiunto_da_utente ? h("span", { class: "ruolo" }, "tua scelta") : null,
      ex.modificato_da_utente ? h("span", { class: "ruolo utente" }, "modificato") : null,
    ),
    h("div", { class: "ex-meta" }, [e.attrezzatura.join(", "), ex.nota_carico, ex.e1rm_kg ? `e1RM ${ex.fonte_carico === "storico" ? "dal diario" : ex.fonte_carico === "stima_calibrata" ? "stimato sui tuoi carichi" : "stimato"} ${ex.e1rm_kg} kg` : null].filter(Boolean).join(" · ")),
    ex.alternative?.length
      ? h("div", { class: "alt" }, "Macchina occupata? ", ex.alternative.map((a) =>
          h("button", { class: "ghost", title: a.attrezzatura.join(", "), onclick: () => sostituisci(ex.slot_id, a.id, "scelta") }, a.nome)))
      : null,
    dettagliTecnica(e, ex),
    state.diario ? campiDiario(ex, blocco) : null,
  );
  const settimane = ex.settimane.filter((w) => numeri.has(w.settimana)).map((w) =>
    h("td", { class: "week" + (w.tipo === "scarico" ? " scarico" : "") },
      formatoSerie(ex, w), " ", h("span", { class: "muted" }, `RIR ${w.rir}`),
      w.carico_kg ? h("span", { class: "kg" }, (w.schema_ripetizioni || (!w.ripetizioni && ex.schema_ripetizioni)) && w.tipo === "carico" ? `${w.carico_kg} kg sulla serie da ${(w.ripetizioni || ex.ripetizioni).min}` : `${w.carico_kg} kg`) : null,
      w.modificata_da_utente ? h("span", { class: "kg" }, "✎ modificata") : null),
  );
  const azioni = h("td", {},
    h("div", { class: "ex-actions" },
      h("button", { class: "mini", title: "Modifica serie e ripetizioni", onclick: () => apriModifica(ex) }, "✎"),
      h("button", { class: "mini", title: "Proponi un altro esercizio", onclick: () => sostituisci(ex.slot_id, null, "rigenera") }, "↻"),
      h("button", { class: "mini", title: "Non mi piace: escludilo e sostituiscilo ovunque", onclick: () => sostituisci(ex.slot_id, null, "non_mi_piace") }, "👎"),
      h("button", { class: "mini", title: "Scegli tu l'esercizio", onclick: () => apriDialog({ modo: "scegli", slotId: ex.slot_id, schema: ex.schema, distretto: ex.distretto }) }, "☰"),
      h("button", { class: "mini", title: "Togli dal piano", onclick: () => rimuovi(ex.slot_id) }, "✕"),
    ),
  );
  return h("tr", {}, nomeCell, h("td", { class: "muted" }, `${ex.recupero_sec}s`), ...settimane, azioni);
}

// "Come si fa": animazione pixel art (se c'è) accanto alle indicazioni tecniche.
// L'animazione si crea solo quando si apre il riquadro, così la pagina resta leggera.
function dettagliTecnica(e, ex) {
  const ul = h("ul", {}, ...(e.cue_tecnici || []).map((c) => h("li", {}, c)), h("li", {}, ex.progressione));
  const box = h("div", { class: "come-si-fa" }, ul);
  const ha = !!(Animazioni.indice && Animazioni.indice.esercizi[e.id]);
  const det = h("details", { class: "cue" }, h("summary", {}, ha ? "Come si fa, tecnica e progressione" : "Tecnica e progressione"), box);
  det.addEventListener("toggle", () => {
    const presente = box.querySelector(".sprite");
    if (det.open && !presente) {
      const sp = Animazioni.elemento(e.id, 2);
      if (sp) box.prepend(sp);
    } else if (!det.open && presente) presente.remove();
  });
  return det;
}

function campiDiario(ex, blocco) {
  // Una riga per serie: peso e ripetizioni possono cambiare a ogni serie (es. piramide 40/45/50 kg x 10/8/6).
  // Il RIR non si chiede: il motore lo stima.
  const sett = state.settimanaLog;
  ex.log = ex.log || [];
  const voce = ex.log.find((v) => v.settimana === sett) || {};
  const registrate = voce.serie || [];
  const pres = ex.settimane.find((w) => w.settimana === sett) || {};
  const unita = ex.ripetizioni.unita === "ripetizioni" ? "rip." : ex.ripetizioni.unita === "secondi" ? "sec" : "metri";
  const nSerie = Math.max(pres.serie || 1, registrate.length);
  const righe = [];
  for (let i = 0; i < nSerie; i++) {
    const r = registrate[i] || {};
    const kg = h("input", { type: "number", step: "0.5", min: 0, placeholder: pres.carico_kg ? `${pres.carico_kg}` : "kg", value: r.kg ?? "" });
    const rip = h("input", { type: "number", min: 0, placeholder: ripetizioniIndicative(ex, sett, i) ?? unita, value: r.ripetizioni ?? "" });
    righe.push({ kg, rip });
  }
  const salva = () => {
    const serie = [];
    let ultimoKg = null;
    for (const { kg, rip } of righe) {
      if (kg.value !== "") ultimoKg = parseFloat(kg.value);
      if (rip.value === "") continue;
      serie.push({ kg: kg.value === "" ? ultimoKg : parseFloat(kg.value), ripetizioni: parseInt(rip.value, 10) });
    }
    ex.log = ex.log.filter((v) => v.settimana !== sett);
    // data ed esercizio fatto davvero (se registrati dall'app sul telefono) restano
    const extra = {};
    if (voce.data) extra.data = voce.data;
    if (voce.esercizio_id) extra.esercizio_id = voce.esercizio_id;
    if (serie.length) ex.log.push({ settimana: sett, ...extra, serie });
    salvaPiano(state.piano);
    renderGrafico();
  };
  const box = h("div", { class: "log-sets", title: `Diario settimana ${sett}: kg e ${unita} per ogni serie` });
  if (voce.esercizio_id && voce.esercizio_id !== ex.esercizio.id) {
    const nome = [...(ex.alternative || []), ex.sostituzione ? { id: ex.sostituzione.da, nome: ex.sostituzione.da_nome } : null]
      .find((a) => a && a.id === voce.esercizio_id)?.nome || voce.esercizio_id;
    box.append(h("div", { class: "muted small" }, `Questa settimana hai fatto: ${nome}`));
  }
  const mem = memoriaEsercizi(state.piano)[voce.esercizio_id || ex.esercizio.id];
  if (mem && mem.ultime_serie.length) {
    const testo = mem.ultime_serie.map((x) => (x.kg ? `${x.kg}×${x.ripetizioni}` : `${x.ripetizioni}`)).join(", ");
    box.append(h("div", { class: "muted small" }, `Ultime serie: ${testo}${mem.e1rm_kg ? ` · e1RM ${mem.e1rm_kg} kg` : ""}`));
  }
  righe.forEach(({ kg, rip }, i) => {
    kg.addEventListener("change", salva);
    rip.addEventListener("change", salva);
    box.append(h("div", { class: "log-inputs" }, h("span", { class: "muted small" }, `S${i + 1}`), kg, h("span", { class: "muted small" }, "kg ×"), rip));
  });
  return box;
}

// --------------------------------------------------------------- analisi
function renderAnalisi() {
  const an = state.piano.analisi;
  $("#legenda-volume").textContent = an.legenda.serie + ". " + an.legenda.frequenza + ".";
  const w = an.settimane.find((x) => x.settimana === state.settimanaAnalisi) || an.settimane[0];
  const box = $("#analisi-volume");
  box.innerHTML = "";
  const maxScala = Math.max(...w.gruppi.map((g) => Math.max(g.serie, g.mrv || 0, g.target || 0)), 10);
  box.append(h("div", { class: "vol-row info" }, h("strong", {}, "Gruppo"), h("span", {}, "Serie frazionarie (linea bianca = target, rossa = MRV)"), h("span", {}, "serie / target"), h("span", { class: "freq" }, "freq.")));
  for (const g of w.gruppi) {
    const stato = g.stato || "info";
    const bar = h("div", { class: "bar" }, h("div", { class: "fill " + stato, style: `width:${(g.serie / maxScala) * 100}%` }));
    if (g.target) bar.append(h("div", { class: "target", style: `left:${(g.target / maxScala) * 100}%` }));
    if (g.mrv) bar.append(h("div", { class: "mrv", style: `left:${(g.mrv / maxScala) * 100}%` }));
    box.append(
      h("div", { class: "vol-row" + (g.target === undefined ? " info" : "") },
        h("span", {}, g.nome, g.tier && g.tier !== "standard" ? h("span", { class: "ruolo" + (g.tier === "prioritario" ? " prio" : "") }, g.tier) : null),
        bar,
        h("span", {}, g.target ? `${g.serie} / ${g.target}` : `${g.serie}`),
        h("span", { class: "freq muted" }, `${g.frequenza}×`),
      ),
    );
  }
  box.append(h("p", { class: "muted small" }, `Settimana ${w.settimana} (${w.tipo}): ${w.serie_totali} serie totali, RIR medio ${w.rir_medio}. Sedute: ` +
    w.sedute.map((s) => `${s.seduta} ${s.serie} serie ~${s.durata_min}'`).join(" · ")));

  renderGrafico();

  // andamento
  const and = $("#analisi-andamento");
  and.innerHTML = "";
  const gruppiPrincipali = an.settimane[0].gruppi.filter((g) => g.target !== undefined);
  and.append(h("div", { class: "table-wrap" }, h("table", {},
    h("thead", {}, h("tr", {}, h("th", {}, "Sett."), h("th", {}, "Tipo"), h("th", {}, "Serie tot."), h("th", {}, "RIR medio"), h("th", {}, "Tonnellaggio stimato"),
      ...gruppiPrincipali.map((g) => h("th", { title: g.nome }, nomeBreve(g.nome))))),
    h("tbody", {}, an.settimane.map((s) => h("tr", {},
      h("td", {}, s.settimana), h("td", {}, s.tipo), h("td", {}, s.serie_totali), h("td", {}, s.rir_medio), h("td", {}, `${s.tonnellaggio_stimato_kg.toLocaleString("it-IT")} kg`),
      ...s.gruppi.filter((g) => g.target !== undefined).map((g) => h("td", { title: g.target ? `target ${g.target}` : "scarico" }, g.serie)),
    ))),
  )));

  const rap = $("#analisi-rapporti");
  rap.innerHTML = "";
  for (const b of an.blocchi) {
    const r = b.rapporti;
    rap.append(h("p", { class: "small" },
      h("strong", {}, `Blocco ${b.blocco} (${b.fase}): `),
      `trazioni/spinte ${r.push_pull ?? "-"} · orizzontale/verticale ${r.orizzontale_verticale ?? "-"} · ginocchio/anca ${r.squat_hinge ?? "-"}`,
      r.schemi_mancanti.length ? ` · schemi mancanti: ${r.schemi_mancanti.join(", ")}` : "",
    ));
  }
  if (an.avvisi.length) rap.append(h("ul", { class: "avvisi" }, an.avvisi.map((a) => h("li", {}, a))));
}

// "Deltoidi laterali" -> "Delt. laterali" (laterali e posteriori sono gruppi diversi), gli altri gruppi con la prima parola
function nomeBreve(nome) {
  const p = nome.split(" ");
  if (p.length > 1 && p[0] === "Deltoidi") return `Delt. ${p[1]}`;
  return p[0];
}

// serie di una voce del diario, negli stessi formati accettati dal backend
function serieDiario(voce) {
  if (Array.isArray(voce.serie)) return voce.serie.filter((x) => x && x.ripetizioni !== null && x.ripetizioni !== "" && x.ripetizioni !== undefined);
  if (voce.ripetizioni === undefined || voce.ripetizioni === null) return [];
  const rip = Array.isArray(voce.ripetizioni) ? voce.ripetizioni : [voce.ripetizioni];
  const kg = Array.isArray(voce.kg) ? voce.kg : rip.map(() => voce.kg);
  return rip.map((r, i) => ({ kg: kg[Math.min(i, kg.length - 1)], ripetizioni: r }));
}

// Ripetizioni da proporre: schema serie per serie se c'è, altrimenti il centro del
// range arrotondato per eccesso (6-8 -> 7). Come ripetizioni_indicative nel backend.
function ripetizioniIndicative(ex, sett, i = 0) {
  const pres = ex.settimane.find((w) => w.settimana === sett) || {};
  const schema = pres.schema_ripetizioni || ex.schema_ripetizioni;
  if (schema && schema.length) return schema[Math.min(i, schema.length - 1)];
  const rr = pres.ripetizioni || ex.ripetizioni || {};
  if (rr.min === undefined || rr.min === null) return null;
  return Math.floor((rr.min + (rr.max ?? rr.min) + 1) / 2);
}

// Memoria per esercizio: ultime 3 serie (storico dei cicli precedenti + diario) ed
// e1RM dell'ultima seduta. Stessa regola di backend/generator/diario.py e dell'app.
const RIR_ASSUNTO = 1;
function e1rmSerie(x) {
  const kg = parseFloat(x.kg), r = parseInt(x.ripetizioni, 10);
  if (!(kg > 0) || !(r > 0)) return null;
  const rir = x.rir === undefined || x.rir === null ? RIR_ASSUNTO : parseInt(x.rir, 10);
  return r + rir > 15 ? null : kg * (1 + (r + rir) / 30);
}

function memoriaEsercizi(piano, n = 3) {
  const out = {};
  for (const [id, hh] of Object.entries((piano.storico || {}).esercizi || {})) {
    if (hh.ultime_serie && hh.ultime_serie.length) out[id] = { ultime_serie: hh.ultime_serie.slice(-n), e1rm_kg: hh.e1rm_kg ?? null };
  }
  const voci = [];
  for (const b of piano.blocchi) for (const s of b.sedute) for (const ex of s.esercizi) {
    for (const voce of ex.log || []) {
      const serie = serieDiario(voce);
      if (serie.length) voci.push({ id: voce.esercizio_id || ex.esercizio.id, k: [voce.settimana || 0, voce.data || "", s.indice || 0, ex.ordine || 0], serie, voce });
    }
  }
  const cmp = (a, b) => { for (let i = 0; i < 4; i++) { if (a.k[i] < b.k[i]) return -1; if (a.k[i] > b.k[i]) return 1; } return 0; };
  for (const v of voci.sort(cmp)) {
    const m = (out[v.id] = out[v.id] || { ultime_serie: [], e1rm_kg: null });
    m.ultime_serie = m.ultime_serie.concat(v.serie.map((x) => ({ kg: x.kg, ripetizioni: x.ripetizioni, settimana: v.k[0] }))).slice(-n);
    const best = Math.max(...v.serie.map(e1rmSerie).filter((x) => x));
    if (best > 0) m.e1rm_kg = Math.floor(best * 10 + 0.5) / 10;
  }
  return out;
}

// tonnellaggio (kg × ripetizioni) e serie registrate nel diario, per settimana
function datiDiario() {
  const out = {};
  for (const b of state.piano.blocchi) {
    for (const s of b.sedute) {
      for (const ex of s.esercizi) {
        for (const voce of ex.log || []) {
          const w = (out[voce.settimana] = out[voce.settimana] || { tonnellaggio: 0, serie: 0 });
          for (const x of serieDiario(voce)) {
            w.serie += 1;
            const kg = parseFloat(x.kg);
            const r = parseInt(x.ripetizioni, 10);
            if (kg > 0 && r > 0) w.tonnellaggio += kg * r;
          }
        }
      }
    }
  }
  return out;
}

const METRICHE = [
  ["tonnellaggio", "Tonnellaggio"],
  ["serie", "Serie totali"],
  ["rir", "RIR medio"],
  ["gruppi", "Serie per gruppo"],
];

function renderGrafico() {
  const box = $("#analisi-grafico");
  if (!box || !state.piano) return;
  const an = state.piano.analisi;
  const sett = an.settimane.map((w) => ({ n: w.settimana, scarico: w.tipo === "scarico" }));
  const diario = datiDiario();
  const nDiario = Object.keys(diario).length;
  state.grafico = state.grafico || { metrica: "tonnellaggio", gruppi: [], colori: {} };
  const g = state.grafico;
  const principali = an.settimane[0].gruppi.filter((x) => x.target !== undefined);
  if (!g.gruppi.length) {
    // di default: i gruppi prioritari, altrimenti i primi due
    const prio = principali.filter((x) => x.tier === "prioritario").map((x) => x.gruppo);
    for (const id of (prio.length ? prio : principali.slice(0, 2).map((x) => x.gruppo)).slice(0, 4)) aggiungiGruppo(id);
  }

  const controlli = h("div", { class: "g-controlli" },
    h("div", { class: "seg" }, METRICHE.map(([id, nome]) =>
      h("button", { type: "button", class: "seg-btn" + (g.metrica === id ? " attivo" : ""), onclick: () => { g.metrica = id; renderGrafico(); } }, nome))),
  );
  const chips = g.metrica === "gruppi"
    ? h("div", { class: "chips g-chips" }, principali.map((x) => {
      const on = g.gruppi.includes(x.gruppo);
      return h("button", {
        type: "button", class: "chip" + (on ? " on" : ""), style: on ? `border-color:${g.colori[x.gruppo]}` : null,
        title: on ? "Togli dal grafico" : g.gruppi.length >= 4 ? "Massimo 4 gruppi insieme: togline uno" : "Aggiungi al grafico",
        onclick: () => {
          if (on) { g.gruppi = g.gruppi.filter((id) => id !== x.gruppo); delete g.colori[x.gruppo]; }
          else if (g.gruppi.length < 4) aggiungiGruppo(x.gruppo);
          else return toast("Puoi confrontare fino a 4 gruppi insieme: togline uno");
          renderGrafico();
        },
      }, on ? h("span", { class: "g-sw", style: `background:${g.colori[x.gruppo]}` }) : null, x.nome);
    }))
    : null;

  let cfg;
  const kg = (v) => `${Math.round(v).toLocaleString("it-IT", { useGrouping: "always" })} kg`;
  if (g.metrica === "tonnellaggio") {
    cfg = {
      titolo: "Tonnellaggio per settimana", formato: kg,
      serie: [
        { nome: "Pianificato (stima)", colore: SERIE_COLORI[0], tratteggio: true, valori: an.settimane.map((w) => w.tonnellaggio_stimato_kg) },
        { nome: "Registrato nel diario", colore: SERIE_COLORI[1], valori: an.settimane.map((w) => (diario[w.settimana] ? Math.round(diario[w.settimana].tonnellaggio) : null)) },
      ],
      nota: (nDiario ? "Registrato = somma di kg × ripetizioni di tutte le serie scritte nel diario. " : "Il diario è ancora vuoto: compila kg e ripetizioni e la linea arancione si riempie settimana per settimana. ") +
        "Pianificato = serie × ripetizioni minime × kg suggeriti, solo esercizi con carico.",
    };
  } else if (g.metrica === "serie") {
    cfg = {
      titolo: "Serie per settimana", formato: (v) => `${Math.round(v)}`,
      serie: [
        { nome: "Pianificate", colore: SERIE_COLORI[0], tratteggio: true, valori: an.settimane.map((w) => w.serie_totali) },
        { nome: "Registrate nel diario", colore: SERIE_COLORI[1], valori: an.settimane.map((w) => (diario[w.settimana] ? diario[w.settimana].serie : null)) },
      ],
    };
  } else if (g.metrica === "rir") {
    cfg = {
      titolo: "RIR medio pianificato", formato: (v) => `${Math.round(v * 10) / 10}`,
      serie: [{ nome: "RIR medio pianificato", colore: SERIE_COLORI[0], valori: an.settimane.map((w) => w.rir_medio) }],
      nota: "Ripetizioni lasciate in riserva: più è basso, più la settimana è dura.",
    };
  } else {
    cfg = {
      titolo: "Serie per gruppo muscolare", formato: (v) => `${Math.round(v * 10) / 10}`,
      serie: g.gruppi.map((id) => ({
        nome: principali.find((x) => x.gruppo === id).nome, colore: g.colori[id],
        valori: an.settimane.map((w) => (w.gruppi.find((x) => x.gruppo === id) || {}).serie ?? null),
      })),
      nota: "Serie frazionarie pianificate (1 se il muscolo è primario, 0,5 se secondario). Scegli fino a 4 gruppi.",
    };
  }
  box.innerHTML = "";
  const plot = h("div");
  box.append(controlli);
  if (chips) box.append(chips);
  box.append(plot);
  graficoLinee(plot, { ...cfg, settimane: sett });
}

function aggiungiGruppo(id) {
  const g = state.grafico;
  const libero = SERIE_COLORI.find((c) => !Object.values(g.colori).includes(c));
  g.gruppi.push(id);
  g.colori[id] = libero;
}

// ---------------------------------------------------------------- azioni
async function sostituisci(slotId, esercizioId, motivo) {
  const piano = await conCaricamento(() => api("/piani/sostituisci", { piano: state.piano, slot_id: slotId, esercizio_id: esercizioId, motivo }));
  salvaPiano(piano);
  renderSedute();
  renderAnalisi();
  toast(motivo === "non_mi_piace" ? "Escluso e sostituito in tutto il piano" : "Esercizio aggiornato");
}

async function rimuovi(slotId) {
  const piano = await conCaricamento(() => api("/piani/rimuovi", { piano: state.piano, slot_id: slotId }));
  salvaPiano(piano);
  renderSedute();
  renderAnalisi();
  toast("Esercizio rimosso: controlla l'analisi del volume");
}

async function aggiungi(sedutaId, esercizioId) {
  const piano = await conCaricamento(() => api("/piani/aggiungi", { piano: state.piano, seduta_id: sedutaId, esercizio_id: esercizioId, serie: 3 }));
  salvaPiano(piano);
  renderSedute();
  renderAnalisi();
  toast("Esercizio aggiunto");
}

// dialog di modifica serie/ripetizioni
let modificaEx = null;
function apriModifica(ex) {
  modificaEx = ex;
  const f = $("#form-modifica");
  $("#mod-titolo").textContent = `Serie e ripetizioni · ${ex.esercizio.nome}`;
  const sel = f.elements.ambito;
  sel.innerHTML = "";
  for (const w of ex.settimane) sel.append(h("option", { value: w.settimana }, `Solo settimana ${w.settimana}${w.tipo === "scarico" ? " (scarico)" : ""}`));
  sel.append(h("option", { value: "blocco" }, "Tutte le settimane di questo blocco"));
  sel.append(h("option", { value: "piano" }, "Tutte le settimane di tutti i blocchi"));
  const preferita = ex.settimane.find((w) => w.settimana === state.settimanaLog) || ex.settimane[0];
  sel.value = preferita.settimana;
  riempiModifica();
  $("#dlg-modifica").showModal();
}

function riempiModifica() {
  const f = $("#form-modifica");
  const ex = modificaEx;
  const v = f.elements.ambito.value;
  const w = ex.settimane.find((x) => String(x.settimana) === v) || ex.settimane.find((x) => x.tipo === "carico") || ex.settimane[0];
  const r = w.ripetizioni || ex.ripetizioni;
  f.elements.serie.value = w.serie;
  f.elements.rip_min.value = r.min;
  f.elements.rip_max.value = r.max;
  f.elements.schema.value = (w.schema_ripetizioni || (w.ripetizioni ? [] : ex.schema_ripetizioni) || []).join(",");
}

async function salvaModifica() {
  if ($("#dlg-modifica").returnValue !== "ok" || !modificaEx) return;
  const f = $("#form-modifica");
  const ambito = f.elements.ambito.value;
  const body = { piano: state.piano, slot_id: modificaEx.slot_id, tutti_i_blocchi: ambito === "piano" };
  if (ambito === "blocco") body.settimane = modificaEx.settimane.map((w) => w.settimana);
  else if (ambito !== "piano") body.settimane = [parseInt(ambito, 10)];
  const schema = f.elements.schema.value.split(/[,\s/]+/).map((x) => parseInt(x, 10)).filter((x) => !isNaN(x));
  if (schema.length) body.schema_ripetizioni = schema;
  else {
    body.serie = parseInt(f.elements.serie.value, 10);
    body.ripetizioni_min = parseInt(f.elements.rip_min.value, 10);
    body.ripetizioni_max = parseInt(f.elements.rip_max.value, 10);
  }
  const piano = await conCaricamento(() => api("/piani/modifica", body));
  salvaPiano(piano);
  renderSedute();
  renderAnalisi();
  toast(body.settimane?.length === 1 ? `Settimana ${body.settimane[0]} aggiornata` : "Serie e ripetizioni aggiornate");
}

// dialog di scelta
let cercaTimer = null;
function apriDialog(cfg) {
  state.dialog = cfg;
  $("#dlg-titolo").textContent = cfg.modo === "aggiungi" ? "Aggiungi un esercizio alla seduta" : "Scegli l'esercizio per questo slot";
  $("#dlg-cerca").value = "";
  cercaEsercizi();
  $("#dlg-esercizi").showModal();
  $("#dlg-cerca").focus();
}

async function cercaEsercizi() {
  const cfg = state.dialog;
  const params = new URLSearchParams({ q: $("#dlg-cerca").value });
  if (cfg.modo === "scegli") {
    params.set("schema", cfg.schema);
    if (cfg.distretto) params.set("distretto", cfg.distretto);
  }
  const data = await api("/esercizi?" + params.toString());
  const esclusi = new Set(state.piano.profilo.esercizi_esclusi || []);
  const ul = $("#dlg-risultati");
  ul.innerHTML = "";
  for (const e of data.esercizi.filter((x) => !esclusi.has(x.id))) {
    ul.append(h("li", {
      onclick: async () => {
        $("#dlg-esercizi").close();
        if (cfg.modo === "aggiungi") await aggiungi(cfg.sedutaId, e.id);
        else await sostituisci(cfg.slotId, e.id, "scelta");
      },
    }, Animazioni.elemento(e.id, 1, { ferma: true }), h("span", {}, e.nome, " "), h("span", { class: "muted small" }, `${e.schema === "isolamento" ? e.distretto : e.schema} · ${e.attrezzatura[0]} · liv. ${e.livello}`)));
  }
  if (!ul.children.length) ul.append(h("li", { class: "muted" }, "Nessun esercizio trovato"));
}

async function continua() {
  await apriRiepilogo();
}

function haDiario(piano) {
  return piano.blocchi.some((b) => b.sedute.some((s) => (s.esiti || []).length || s.esercizi.some((e) => (e.log || []).length)));
}

async function simula() {
  const piano = await conCaricamento(() => api("/piani/simula-log", { piano: state.piano, seed: Math.floor(Math.random() * 1e6) }));
  salvaPiano(piano);
  state.diario = true;
  $("#chk-diario").checked = true;
  renderSedute();
  renderGrafico();
  toast("Diario simulato: alcuni esercizi progrediscono, altri sono in stallo, uno è segnato come non gradito");
}

function scarica() {
  const blob = new Blob([JSON.stringify(state.piano, null, 2)], { type: "application/json" });
  const a = h("a", { href: URL.createObjectURL(blob), download: `piano-${state.piano.id.slice(0, 8)}.json` });
  document.body.append(a);
  a.click();
  a.remove();
}

async function carica(ev) {
  const file = ev.target.files[0];
  if (!file) return;
  try {
    const piano = JSON.parse(await file.text());
    if (!piano.blocchi || !piano.profilo) throw new Error("Il file non sembra un piano generato da AppPale");
    piano.analisi = await api("/piani/analizza", { piano });
    state.bloccoAttivo = 0;
    salvaPiano(piano);
    if (haDiario(piano)) {
      // piano con il diario (dall'app o dalla webapp): si parte dal riepilogo
      await apriRiepilogo();
      toast("Piano caricato: ecco com'è andata. Riconferma i parametri e ripianifica, oppure torna al piano.", 6000);
    } else {
      esciDaRiepilogo();
      mostraPiano();
      toast("Piano caricato. Compila il diario o genera subito il ciclo successivo.");
    }
  } catch (e) {
    toast(e.message, 6000);
  } finally {
    ev.target.value = "";
  }
}

// ------------------------------------------------------------------ avvio
async function init() {
  $("#form-profilo").addEventListener("submit", onGenera);
  $("#btn-nuovo").addEventListener("click", () => { esciDaRiepilogo(); mostraProfilo(); });
  $("#btn-scarica").addEventListener("click", scarica);
  $("#file-carica").addEventListener("change", carica);
  $("#btn-continua").addEventListener("click", continua);
  $("#btn-simula").addEventListener("click", simula);
  $("#chk-diario").addEventListener("change", (e) => { state.diario = e.target.checked; renderSedute(); });
  $("#sel-settimana-log").addEventListener("change", (e) => { state.settimanaLog = parseInt(e.target.value, 10); renderSedute(); });
  $("#sel-settimana-analisi").addEventListener("change", (e) => { state.settimanaAnalisi = parseInt(e.target.value, 10); renderAnalisi(); });
  $("#dlg-modifica").addEventListener("close", salvaModifica);
  $("#form-modifica").elements.ambito.addEventListener("change", riempiModifica);
  $("#dlg-cerca").addEventListener("input", () => { clearTimeout(cercaTimer); cercaTimer = setTimeout(cercaEsercizi, 200); });

  try {
    await Animazioni.carica();
    state.opzioni = await api("/opzioni");
    riempiOpzioni(state.opzioni);
  } catch (e) {
    toast("Backend non raggiungibile: avvia python backend/app.py", 8000);
    return;
  }
  const salvato = localStorage.getItem(STORAGE_KEY);
  if (salvato) {
    try {
      salvaPiano(JSON.parse(salvato));
      impostaProfilo(state.piano.profilo);
      mostraPiano();
    } catch (_) {
      localStorage.removeItem(STORAGE_KEY);
    }
  }
}

init();
