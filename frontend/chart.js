// Grafico a linee in SVG, senza librerie: settimane sull'asse x, un solo asse y.
// Crosshair + tooltip al passaggio del mouse, bande grigie per le settimane di scarico.
// Palette categoriale su sfondo scuro, ordine fisso: ciano, giallo, rosso, verde
// (gli stessi toni degli sprite). Gli altri colori arrivano dalle variabili CSS.
const SERIE_COLORI = ["#4fd8e8", "#ffce40", "#ff6b5a", "#4fd17a"];
const cssVar = (nome, riserva) => getComputedStyle(document.documentElement).getPropertyValue(nome).trim() || riserva;

const SVG_NS = "http://www.w3.org/2000/svg";
function s(tag, attrs = {}, ...children) {
  const el = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) if (v !== null && v !== undefined) el.setAttribute(k, v);
  for (const c of children.flat()) if (c) el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  return el;
}

function scalaY(max) {
  if (!(max > 0)) return { top: 1, step: 0.25 };
  const grezzo = max / 4;
  const pot = 10 ** Math.floor(Math.log10(grezzo));
  const step = [1, 2, 2.5, 5, 10].map((m) => m * pot).find((x) => x >= grezzo);
  return { top: Math.ceil(max / step) * step, step };
}

/**
 * graficoLinee(box, {settimane:[{n, scarico}], serie:[{nome, colore, valori:[num|null], tratteggio}], formato})
 * valori null = settimana senza dato (la linea si interrompe).
 */
function graficoLinee(box, cfg) {
  box.innerHTML = "";
  box.classList.add("grafico");
  const W = Math.max(320, box.clientWidth || 640);
  const H = 260;
  const m = { l: 88, r: 36, t: 12, b: 32 };
  const pw = W - m.l - m.r;
  const ph = H - m.t - m.b;
  const n = cfg.settimane.length;
  const fmt = cfg.formato || ((v) => v.toLocaleString("it-IT"));
  const tutti = cfg.serie.flatMap((x) => x.valori).filter((v) => v !== null && v !== undefined);
  const { top, step } = scalaY(Math.max(0, ...tutti));
  const x = (i) => m.l + (n === 1 ? pw / 2 : (i * pw) / (n - 1));
  const y = (v) => m.t + ph - (v / top) * ph;
  const passo = n > 1 ? pw / (n - 1) : pw;

  const svg = s("svg", { viewBox: `0 0 ${W} ${H}`, width: W, height: H, role: "img", "aria-label": cfg.titolo || "grafico" });

  // bande di scarico
  cfg.settimane.forEach((w, i) => {
    if (w.scarico) {
      const x0 = Math.max(m.l, x(i) - passo / 2);
      const x1 = Math.min(W - m.r, x(i) + passo / 2);
      svg.append(s("rect", { x: x0, y: m.t, width: x1 - x0, height: ph, fill: cssVar("--g-fondo-scarico", "#f1f2f4") }));
      svg.append(s("text", { x: (x0 + x1) / 2, y: m.t + 12, "text-anchor": "middle", class: "g-tick" }, "scarico"));
    }
  });
  // griglia e asse y
  for (let v = 0; v <= top + 1e-9; v += step) {
    svg.append(s("line", { x1: m.l, x2: W - m.r, y1: y(v), y2: y(v), stroke: v === 0 ? cssVar("--g-zero", "#c9ced6") : cssVar("--g-griglia", "#eceef1") }));
    svg.append(s("text", { x: m.l - 8, y: y(v) + 4, "text-anchor": "end", class: "g-tick" }, fmt(v)));
  }
  // asse x
  const ogni = n > 16 ? 2 : 1;
  cfg.settimane.forEach((w, i) => {
    if (i % ogni === 0) svg.append(s("text", { x: x(i), y: H - 10, "text-anchor": "middle", class: "g-tick" }, `S${w.n}`));
  });

  // linee: segmenti solo tra settimane consecutive con dato
  // la prima serie (di solito il pianificato, tratteggiato) si disegna sopra le altre
  for (const serie of [...cfg.serie].reverse()) {
    let d = "";
    serie.valori.forEach((v, i) => {
      if (v === null || v === undefined) return;
      const prec = serie.valori[i - 1];
      d += `${prec === null || prec === undefined || i === 0 ? "M" : "L"}${x(i).toFixed(1)},${y(v).toFixed(1)}`;
    });
    svg.append(s("path", { d, fill: "none", stroke: serie.colore, "stroke-width": 2, "stroke-linejoin": "round", "stroke-dasharray": serie.tratteggio ? "5 4" : null }));
    serie.valori.forEach((v, i) => {
      if (v === null || v === undefined) return;
      svg.append(s("circle", { cx: x(i), cy: y(v), r: 4, fill: serie.colore, stroke: cssVar("--g-punto-bordo", "#fff"), "stroke-width": 2 }));
    });
  }

  // crosshair + tooltip
  const croce = s("line", { y1: m.t, y2: m.t + ph, stroke: cssVar("--g-croce", "#9aa3b2"), "stroke-width": 1, visibility: "hidden" });
  svg.append(croce);
  const tip = h("div", { class: "g-tip", hidden: true });
  const area = s("rect", { x: m.l - passo / 2, y: 0, width: pw + passo, height: H, fill: "transparent" });
  area.addEventListener("mousemove", (ev) => {
    const r = svg.getBoundingClientRect();
    const px = ((ev.clientX - r.left) / r.width) * W;
    const i = Math.max(0, Math.min(n - 1, Math.round(n === 1 ? 0 : ((px - m.l) / pw) * (n - 1))));
    croce.setAttribute("x1", x(i));
    croce.setAttribute("x2", x(i));
    croce.setAttribute("visibility", "visible");
    const w = cfg.settimane[i];
    tip.innerHTML = "";
    tip.append(h("strong", {}, `Settimana ${w.n}${w.scarico ? " · scarico" : ""}`));
    for (const serie of cfg.serie) {
      const v = serie.valori[i];
      tip.append(h("div", { class: "g-tip-row" }, h("span", { class: "g-sw", style: `background:${serie.colore}` }), serie.nome, h("b", {}, v === null || v === undefined ? "–" : fmt(v))));
    }
    tip.hidden = false;
    const left = (x(i) / W) * r.width;
    tip.style.left = `${left + 12}px`;
    tip.style.top = "8px";
    if (left > r.width * 0.6) tip.style.left = `${left - tip.offsetWidth - 12}px`;
  });
  area.addEventListener("mouseleave", () => {
    croce.setAttribute("visibility", "hidden");
    tip.hidden = true;
  });
  svg.append(area);

  // legenda (testo nei colori del testo, il colore sta nel campione)
  const legenda = h("div", { class: "g-legenda" },
    cfg.serie.map((serie) => h("span", {}, h("span", { class: "g-sw" + (serie.tratteggio ? " tratt" : ""), style: `background:${serie.colore}` }), serie.nome)));
  box.append(legenda, h("div", { class: "g-plot" }, svg, tip));
  if (cfg.nota) box.append(h("p", { class: "muted small" }, cfg.nota));
}
