// Animazioni pixel art degli esercizi.
// L'indice (shared/animazioni/indice.json) dice per ogni esercizio quale
// animazione usare e, per ogni animazione, lo sprite sheet (frame 64x64 in
// fila), quanti frame ha e a che velocità va. Lo stesso indice lo userà l'app.

const Animazioni = {
  indice: null,

  async carica() {
    if (this.indice) return this.indice;
    try {
      const r = await fetch("/animazioni/indice.json");
      this.indice = r.ok ? await r.json() : { animazioni: {}, esercizi: {} };
    } catch (_) {
      this.indice = { animazioni: {}, esercizi: {} };
    }
    return this.indice;
  },

  /** Elemento animato per l'esercizio (null se non ha animazione). scala intera: 1, 2, 3... */
  elemento(esercizioId, scala = 2, { ferma = false } = {}) {
    const idx = this.indice;
    const aid = idx && idx.esercizi[esercizioId];
    const a = aid && idx.animazioni[aid];
    if (!a) return null;
    const [w, hgt] = idx.frame;
    const el = document.createElement("div");
    el.className = "sprite" + (ferma ? " ferma" : "");
    el.setAttribute("role", "img");
    el.setAttribute("aria-label", "Animazione dell'esercizio");
    el.style.width = `${w * scala}px`;
    el.style.height = `${hgt * scala}px`;
    el.style.backgroundImage = `url("/animazioni/${a.file}")`;
    el.style.backgroundSize = `${w * scala * a.n_frame}px ${hgt * scala}px`;
    el.style.setProperty("--fine", `${-w * scala * a.n_frame}px`);
    el.style.animationDuration = `${a.n_frame / a.fps}s`;
    el.style.animationTimingFunction = `steps(${a.n_frame})`;
    return el;
  },
};
