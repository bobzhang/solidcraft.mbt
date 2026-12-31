// Work that was never saved as a file: this browser keeps it, on this computer only, until it is
// saved, thrown away or 30 days old. After a crash or a closed tab it can be opened again.
const DAYS = 30, MOST = 10, WAIT = 1200;

export default page => {
  const { el } = page;
  const wait = r => new Promise((done, not) => { r.onsuccess = () => done(r.result); r.onerror = () => not(r.error); });
  let base = null;
  const open = () => (base ||= new Promise((done, not) => {
    const r = indexedDB.open("solidcraft-mbt", 1);
    r.onupgradeneeded = () => r.result.createObjectStore("unsaved", { keyPath: "id" });
    r.onsuccess = () => done(r.result); r.onerror = () => not(r.error); r.onblocked = () => not(new Error("blocked"));
  }));
  const store = async way => (await open()).transaction("unsaved", way).objectStore("unsaved");
  // This tab holds a lock of this name while it lives: what it works on is not offered in others.
  const tab = Array.from(crypto.getRandomValues(new Uint32Array(2)), x => x.toString(36)).join("");
  const LOCK = "solidcraft-mbt-";
  navigator.locks?.request(LOCK + tab, () => new Promise(() => {}));
  // A person can turn it off; where nothing can be remembered, it is on.
  const remembered = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* a private window */ } } };
  let on = remembered.get("unsaved") !== "off", said = !!remembered.get("unsaved-said");
  let work = 0, id = "", timer = 0, dirty = false, safe = true, line = Promise.resolve();
  // Whether the design itself has changes, and the Form worked on beside it, which no file has.
  let changed = false, form = "";
  const next = () => { id = `${tab}-${++work}`; dirty = changed = false; form = ""; safe = true; clearTimeout(timer); };
  next();
  /** One after the other, so that an older state never comes last. */
  const inTurn = f => (line = line.then(f, f));

  function keep() {
    clearTimeout(timer);
    const now = page.kept(), mine = id, beside = form;
    if (!on || !now || !dirty) return;
    return inTurn(async () => {
      // Saved or left meanwhile.
      if (mine === id && !dirty) return false;
      try { await wait((await store("readwrite")).put({ id: mine, tab, name: now.name, at: Date.now(), bytes: now.bytes.slice(), ...(beside ? { form: beside } : {}) })); if (mine === id) safe = beside === form && (page.kept() === null || page.kept().bytes === now.bytes); if (!said) { said = true; remembered.set("unsaved-said", "1"); page.say("Changes you haven't saved are kept in this browser, on this computer only, for " + DAYS + " days. Under Designs you can delete them or turn this off.", true); } return true; } catch { /* a private window, or no room: closing the tab asks first */ return false; }
    });
  }
  const forget = which => inTurn(async () => { try { await wait((await store("readwrite")).delete(which)); } catch { /* none is kept */ } });
  /** What other tabs left behind, and what this one worked on before, the newest first. A page that is just being left counts as gone when it lets go within `patience`. */
  async function left(patience = 0) {
    try {
      if (patience && navigator.locks) {
        const tabs = new Set((await wait((await store("readonly")).getAll())).map(d => d.tab).filter(t => t !== tab)), signal = AbortSignal.timeout(patience);
        await Promise.allSettled([...tabs].map(t => navigator.locks.request(LOCK + t, { mode: "shared", signal }, () => {})));
      }
      const all = await wait((await store("readonly")).getAll()), held = new Set((await navigator.locks?.query())?.held.map(l => l.name) || []);
      const old = Date.now() - DAYS * 864e5, mine = all.filter(d => (d.tab === tab ? d.id !== id : !held.has(LOCK + d.tab))).sort((a, b) => b.at - a.at);
      const [good, gone] = [mine.filter((d, i) => d.at > old && i < MOST), mine.filter((d, i) => !(d.at > old && i < MOST))];
      for (const d of gone) forget(d.id);
      return good;
    } catch { return []; }
  }
  const when = at => { const m = Math.round((Date.now() - at) / 60000); return m < 1 ? "just now" : m < 60 ? `${m} ${m === 1 ? "minute" : "minutes"} ago` : new Date(at).toLocaleString([], { dateStyle: "medium", timeStyle: "short" }); };
  /** Opened, it is this tab's own work from then on, and still not saved. */
  function take(d) {
    if (dirty) keep();
    page.openBytes(d.bytes.slice().buffer, d.name, d);
  }
  /** Keeping it, on or off. Off: what this tab kept goes too; what other tabs left stays until it is thrown away. */
  const choice = () => { const x = el("input", { type: "checkbox", id: "unsaved-on", checked: on, onchange: () => { on = x.checked; remembered.set("unsaved", on ? "on" : "off"); if (on) keep(); else { clearTimeout(timer); safe = false; forget(id); } } }); return el("label", { className: "dim", style: "display:flex;gap:8px;align-items:center;margin-top:12px" }, x, `Keep unsaved changes in this browser for ${DAYS} days, on this computer only`); };
  const rows = (list, close) => el("ul", { className: "list" }, ...list.map(d => {
    const row = el("li", {}, el("b", { textContent: d.name }), el("span", { className: "dim", textContent: (d.form ? "  with a Form," : " ") + " " + when(d.at) }), el("div", { className: "acts" },
      page.button("Open it", () => { close(); take(d); }), page.button("Throw it away", e => { const b = e.currentTarget; if (!b.sure) { b.sure = true; b.textContent = "Really delete it?"; setTimeout(() => { b.sure = false; b.textContent = "Throw it away"; }, 5000); return; } forget(d.id); row.remove(); if (!--list.left) close(); })));
    return row;
  }));

  // What was left behind is offered once, over the first design.
  (async () => {
    const list = await left(6000);
    if (!list.length || dirty || document.querySelector("#dialog").open) return;
    list.left = list.length;
    const d = document.querySelector("#dialog"), close = () => d.close();
    d.replaceChildren(el("h2", { textContent: "Work that wasn't saved" }), el("p", { textContent: list.length === 1 ? "This browser kept a design whose changes were never saved as a file." : "This browser kept designs whose changes were never saved as a file." }), rows(list, close), el("div", { className: "end" }, Object.assign(page.button("Not now", close), { title: "They stay under Designs" })));
    d.showModal();
  })();
  addEventListener("beforeunload", e => { if (dirty && !safe) { keep(); e.preventDefault(); } });
  addEventListener("visibilitychange", () => { if (document.hidden && dirty && !safe) keep(); });

  /** The Form beside the design as it is now, or "" when there is none any more. */
  page.beside = text => {
    if (text === form) return;
    form = text;
    if (!form && !changed) { dirty = false; safe = true; clearTimeout(timer); forget(id); return; }
    dirty = true; safe = false;
    keep();
  };

  return {
    name: "unsaved",
    changed: (opened, from) => {
      if (opened) {
        next();
        // A design taken over goes on under this tab's name; only when that is kept, the old one goes.
        if (from) { dirty = changed = true; form = from.form || ""; safe = false; keep()?.then(done => done && forget(from.id)); }
        return;
      }
      dirty = changed = true; safe = false;
      clearTimeout(timer);
      timer = setTimeout(keep, WAIT);
    },
    /** The design was saved as a file. */
    saved: () => { changed = false; if (form) { safe = false; keep(); return; } dirty = false; safe = true; clearTimeout(timer); forget(id); },
    /** Below the designs to open: what was never saved. */
    designs: async close => { const list = await left(); list.left = Infinity; return [...(list.length ? [el("h4", { textContent: "Work that wasn't saved" }), rows(list, close)] : []), choice()]; },
  };
};
