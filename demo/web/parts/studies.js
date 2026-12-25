// Motion studies: joints moved along a line of steps, shown in the view while the design stays. And contact sets:
// parts that stop each other. The engine's side is demo/engine/studies.mbt.
import { another } from "../view.js";
const SPEEDS = [[0.25, "¼ as fast"], [0.5, "Half as fast"], [1, "24 steps a second"], [2, "Twice as fast"], [4, "4 times as fast"]], PER_SECOND = 24;
const EASINGS = [["linear", "evenly"], ["ease_in", "starting slowly"], ["ease_out", "ending slowly"], ["ease_in_out", "starting and ending slowly"], ["step", "at once, at the next one"]];
const SHOWN = [["value", "Where it is", ""], ["velocity", "How fast", " a step"], ["acceleration", "How its speed changes", " a step²"]];
const LINE = "display:flex;align-items:center;gap:6px;margin:0 0 6px";
const STAY = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0];

export default page => {
  const { el } = page;
  let on = false, mode = "list", all = null, joints = null, why = "", notes = [], told = "", reads = 0;
  let d = null; // the study in hand: { study, name, steps, keys: [{ joint, index, points: [{ step, text, easing, curve }] }], switches, was }
  let step = 0, playing = false, loop = true, speed = 1, tick = 0, last = 0;
  let frames = null, asks = 0, wait = 0; // the places of the parts along the steps
  let found = null; // what was looked for: { what: "meet" | "chart" | "path", … }
  let helper = null, chart = { joint: 0, show: "value" }, following = false;
  let film = { ending: "gif", width: "800", height: "500" };
  let sets = null, make = null; // contact sets, and the one being made: { set, name, parts: [{ id, name }] }

  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const small = (textContent, title, onclick) => el("button", { className: "second", style: "width:auto;padding:0 8px", textContent, title, ariaLabel: title, onclick });
  const round = x => String(+x.toFixed(4)), total = () => Math.max(1, Math.min(100000, Math.round(+d?.steps) || 100));
  const valueOf = k => joints?.find(v => v.joint === k.joint && v.index === k.index);
  const choice = (label, id, given, value, set) => {
    const x = el("select", { id: "studies-" + id, style: label ? "" : "flex:1;min-width:0", ariaLabel: label || "", onchange: () => set(x.value) }, ...given.map(([v, t]) => el("option", { value: v, textContent: t })));
    x.value = value;
    return label ? el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x) : x;
  };

  // ---- the study as the engine takes it
  const asked = () => ({
    ...(d.study != null ? { study: d.study } : {}), ...(d.name.trim() ? { name: d.name.trim() } : {}), steps: total(),
    keys: d.keys.map(k => {
      const between = k.points.slice(0, -1);
      return { joint: k.joint, index: k.index, points: k.points.map(q => [q.step, q.text]), ...(between.some(q => q.easing !== "linear") ? { easings: between.map(q => q.easing) } : {}), ...(between.some(q => q.curve) ? { curves: between.map(q => q.curve) } : {}) };
    }),
  });
  const same = () => d.was === JSON.stringify(asked());
  function take(s) {
    stop(); leaveLook(); frames = null; step = 0; why = told = ""; notes = s?.errors || [];
    d = s ? { study: s.id, name: s.name, steps: String(s.steps), switches: [...s.configs.map(c => `${c.config} from step ${c.step}`), ...s.params.map(q => `${q.name} = ${q.value} at step ${q.step}`)],
      keys: s.keys.map(k => ({ joint: k.joint, index: k.index, points: k.points.map(([at, x], i) => ({ step: at, text: k.expressions?.[i] ?? `${round(x)} ${k.unit}`, easing: k.easings?.[i] || "linear", curve: k.curves?.[i] || null })) })) }
      : { name: "", steps: "100", keys: [], switches: [] };
    if (s) d.was = JSON.stringify(asked());
    show("edit"); look();
  }
  const show = to => { mode = to; page.redraw(); };

  // ---- the parts along the steps
  /** Ask for the places again, a moment after the last change. */
  function look(now) {
    clearTimeout(wait);
    const mine = ++asks;
    wait = setTimeout(async () => {
      if (!d || !on) return;
      if (d.switches.length) { frames = null; return showStep(); }
      if (!d.keys.some(k => k.points.length)) { frames = null; why = ""; tell(); return draw(); }
      const got = await page.call("study_look", JSON.stringify({ act: "frames", draft: asked(), samples: Math.min(total(), 400) + 1 }));
      if (mine !== asks || !on || !d) return;
      frames = got.error ? null : got; why = got.error || "";
      notes = got.error ? [] : [...(got.notes || []), ...ended(got)];
      tell(); draw(); page.redraw();
    }, now ? 0 : 200);
  }
  const ended = got => [
    ...(got.stopped_by_loop ? [`The parts stop on the way: the loop at ${got.stopped_by_loop.joint} can't close further.`] : []),
    ...(got.stopped_by_contact ? [`The parts stop where ${got.stopped_by_contact.a} and ${got.stopped_by_contact.b} touch.`] : []),
  ];
  const tell = () => { const at = document.querySelector("#studies-why"); if (at) at.textContent = why; };
  /** A step of a study that changes the bodies themselves is built one by one. */
  function showStep() { if (following) return; page.preview("study_try", JSON.stringify({ draft: asked(), step })).then(w => { if (!on || !d) return; why = w; tell(); }); }
  function draw() {
    const v = page.view;
    if (!v || d?.switches.length) return;
    const own = v.base || { meshes: v.meshes, looks: v.looks };
    const k = frames ? Math.min(frames.step.length - 1, Math.round((step / total()) * Math.min(total(), 400))) : -1;
    if (k < 0 || following) { if (v.base) v.setTrial(null); return; }
    pose(v, own, frames.bodies, frames.moves[k]);
  }
  function pose(v, own, bodies, moves) {
    const moved = new Map(own.meshes);
    bodies.forEach((i, n) => {
      const m = own.meshes.get(i), M = moves[n];
      if (!m) return;
      const T = m.turn || STAY, turn = [];
      for (let r = 0; r < 3; r++) for (let c = 0; c < 4; c++) turn.push(M[r] * T[c] + M[4 + r] * T[4 + c] + M[8 + r] * T[8 + c] + (c === 3 ? M[12 + r] : 0));
      moved.set(i, another(m, turn));
    });
    v.setTrial(moved, own.looks.map(l => ({ ...l, picked: false })));
  }
  function to(x, still) {
    step = Math.max(0, Math.min(total(), x));
    const slide = document.querySelector("#studies-step"), says = document.querySelector("#studies-at"), line = document.querySelector("#studies-now");
    if (slide) slide.value = step;
    if (says) says.textContent = `Step ${Math.round(step)} of ${total()}`;
    if (line) { const x = 40 + (step / total()) * 220; line.setAttribute("x1", x); line.setAttribute("x2", x); }
    if (d.switches.length) { if (!still) showStep(); } else draw();
  }
  function stop() { playing = false; cancelAnimationFrame(tick); }
  function play() {
    if (playing) { stop(); return page.redraw(); }
    following = false;
    if (Math.round(step) >= total()) step = 0;
    playing = true; last = performance.now();
    const go = now => {
      if (!playing || !on || !d) return;
      const next = step + Math.min(0.1, (now - last) / 1000) * PER_SECOND * speed;
      last = now;
      if (next >= total() && !loop) { to(total()); stop(); return page.redraw(); }
      to(next >= total() ? 0 : next);
      tick = requestAnimationFrame(go);
    };
    tick = requestAnimationFrame(go);
    page.redraw();
  }

  // ---- keys
  const sort = k => k.points.sort((a, b) => a.step - b.step);
  function add(joint, index) {
    const v = joints.find(v => v.joint === joint && v.index === index), text = `${round(v.value)} ${v.turn ? "deg" : "mm"}`;
    d.keys.push({ joint, index, points: [0, total()].map(step => ({ step, text, easing: "linear", curve: null })) });
    told = "Give the value it is to have at the last step."; look(); page.redraw();
  }
  function keyHere(k) {
    const now = Math.round(step), at = k.points.findLastIndex(q => q.step < now);
    if (k.points.some(q => q.step === now)) { why = `There is a key at step ${now} already: change it, or go to another step first.`; return page.redraw(); }
    const by = k.points[at] || k.points[0], v = valueOf(k);
    k.points.push({ step: now, text: by?.text ?? `${round(v?.value || 0)} ${v?.turn ? "deg" : "mm"}`, easing: k.points[at]?.easing || "linear", curve: null });
    why = ""; sort(k); look(); page.redraw();
  }
  function dropKey(k, i) {
    if (i && i === k.points.length - 1) Object.assign(k.points[i - 1], { easing: "linear", curve: null });
    k.points.splice(i, 1);
    if (!k.points.length) d.keys.splice(d.keys.indexOf(k), 1);
    look(); page.redraw();
  }
  function card(k, n) {
    const v = valueOf(k), title = v ? v.name : "A joint that isn't there any more", out = [];
    const box = (id, value, label, given) => { const x = el("input", { type: "text", id: `studies-${id}`, value, spellcheck: false, ariaLabel: label, title: label, style: "min-width:0;flex:1", onchange: () => given(x.value.trim()), onkeydown: e => { if (e.key === "Enter") x.blur(); } }); return x; };
    k.points.forEach((q, i) => {
      out.push(el("div", { className: "field", style: LINE }, el("span", { className: "dim", textContent: "Step" }), box(`at${n}-${i}`, q.step, `Step of key ${i + 1} of ${title}`, x => {
        const to = +x;
        if (!Number.isFinite(to) || !x || to < 0 || to > total()) why = `A step is a number from 0 to ${total()}.`; else if (k.points.some(o => o !== q && o.step === to)) why = `There is a key at step ${x} already.`; else { q.step = to; why = ""; sort(k); look(); }
        page.redraw();
      }), box(`value${n}-${i}`, q.text, `Value of ${title} at step ${q.step}`, x => { q.text = x; told = ""; look(); }), small("×", `Delete the key at step ${q.step}`, () => dropKey(k, i))));
      if (i < k.points.length - 1) out.push(q.curve ? el("div", { className: "row" }, el("span", { className: "name", textContent: `by the formula ${q.curve}` }), small("×", "Move evenly in place of the formula", () => { q.curve = null; look(); page.redraw(); })) : el("div", { className: "field", style: LINE }, el("span", { className: "dim", textContent: "then" }), choice("", `how${n}-${i}`, EASINGS, q.easing, x => { q.easing = x; look(); })));
    });
    return [el("div", { className: "row" }, el("b", { className: "name", textContent: title }), small("Key here", "Add a key at the step that is shown", () => keyHere(k)), small("×", `Leave ${title} out of the study`, () => { d.keys.splice(d.keys.indexOf(k), 1); look(); page.redraw(); })), ...out];
  }

  // ---- looked for in the motion
  function leaveLook() { helper?.end(); helper = null; found = null; if (following) { following = false; } page.mark({}); }
  async function meet(depth = false) {
    leaveLook(); found = { what: "meet", busy: true }; page.redraw();
    const h = (helper = page.helper()), of = page.state;
    try {
      await h.design("drawing_design");
      const got = await h.call("study_look", JSON.stringify({ act: "interference", draft: asked(), ...(depth ? { depth } : {}) }));
      if (helper !== h || of !== page.state) return;
      found = got.error ? { what: "meet", why: got.error } : { what: "meet", got, depth };
    } catch (e) { if (helper !== h) return; found = { what: "meet", why: e.message }; }
    h.end(); helper = null; page.redraw();
  }
  /** The study as an animated picture: drawn by the view, written by the second engine. */
  async function record() {
    const width = +film.width, height = +film.height, { ending } = film;
    if (![width, height].every(x => Number.isInteger(x) && x >= 16 && x <= 4096)) { found.why = "The width and the height are whole numbers from 16 to 4096."; return page.redraw(); }
    stop(); leaveLook(); found = { what: "film", busy: "Reading the motion…" }; page.redraw();
    const h = (helper = page.helper()), of = page.state, v = page.view, cam = v.cam, draft = asked();
    const live = () => { if (helper !== h) throw new Error("It was stopped."); if (of !== page.state) throw new Error("The design was changed meanwhile, so nothing was saved."); };
    const tells = text => { found.busy = text; const at = document.querySelector("#studies-film"); if (at) at.textContent = text; };
    let error = "", stays = [], steps = false;
    try {
      await h.design("drawing_design");
      const got = await h.call("film", JSON.stringify({ path: `Study.${ending}`, draft, fps: PER_SECOND, width, height }));
      live(); if (got.error) throw new Error(got.error);
      steps = got.by_step; stays = [...(got.notes || []), ...ended(got)];
      const kept = new Map(), n = got.frames;
      const shoot = async k => {
        if (kept.has(k)) return kept.get(k);
        if (steps) { const w = await page.preview("study_try", JSON.stringify({ draft, step: got.step[k] })); live(); if (w) throw new Error(w); }
        else { await new Promise(done => setTimeout(done)); live(); pose(v, v.base || { meshes: v.meshes, looks: v.looks }, got.bodies, got.moves[k]); }
        const px = v.picture(width, height, cam);
        if (!px) throw new Error("The view can't draw just now.");
        return px;
      };
      for (const [i, k] of got.count.entries()) {
        tells(`Looking at the colours: frame ${i + 1} of ${got.count.length}`);
        const px = await shoot(k);
        if ((kept.size + 1) * px.length < 2e8) kept.set(k, px);
        await h.bytes("film_count", [px]); live();
      }
      for (let k = 0; k < n; k++) { tells(`Drawing: frame ${k + 1} of ${n}`); await h.bytes("film_frame", [await shoot(k)]); live(); kept.delete(k); }
      tells("Writing the file…");
      await h.file(ending, d.name.trim() || "Motion Study", "film_end"); live();
      told = `The animation is saved: ${n} frames, ${width} by ${height}.`; notes = stays; why = "";
    } catch (e) { error = e.message; }
    const mine = helper === h; h.end();
    if (!mine) { if (on && d && steps && !d.switches.length) page.preview(); if (on && d) to(step); return; }
    helper = null; found = error ? { what: "film", why: error } : null;
    if (on && d) to(step); else page.preview();
    page.redraw();
  }
  async function graph() {
    leaveLook(); found = { what: "chart", busy: true };
    const got = await page.call("study_look", JSON.stringify({ act: "plot", draft: asked(), samples: Math.max(3, Math.min(total(), 300) + 1) }));
    if (found?.what !== "chart") return;
    found = got.error ? { what: "chart", why: got.error } : { what: "chart", got };
    page.redraw();
  }
  async function csv() {
    const got = await page.call("study_look", JSON.stringify({ act: "export", draft: asked() }));
    why = got.error || ""; if (!got.error) { page.save(got.csv, `${got.study}.csv`); notes = got.notes || []; }
    page.redraw();
  }
  function follow() { stop(); leaveLook(); following = true; draw(); if (d.switches.length) page.preview(); found = { what: "path" }; page.redraw(); }
  async function click(hit) {
    if (hit.body == null) return;
    const b = page.state.bodies[hit.body];
    if (mode === "contacts" && make) {
      const id = b.path?.[0];
      if (id == null) { why = `${b.name} is in the design itself, not in a component: only components stop each other.`; return page.redraw(); }
      const at = make.parts.findIndex(x => x.id === id); why = "";
      if (at < 0) make.parts.push({ id, name: partName(id) }); else make.parts.splice(at, 1);
      tint(); return page.redraw();
    }
    if (!following) return;
    if (!b.path?.length) { why = `${b.name} is in the design itself: it stays where it is.`; return page.redraw(); }
    const got = await page.call("study_look", JSON.stringify({ act: "trace", occurrence: b.path.at(-1), point: hit.point, draft: asked(), samples: Math.min(500, total() + 1) }));
    if (!following) return;
    if (!got.error && !got.points.some(q => q.some((x, a) => Math.abs(x - got.points[0][a]) > 1e-6))) { why = `${got.occurrence} stands still in this study: click a part that moves.`; return page.redraw(); }
    following = false; why = got.error || "";
    found = got.error ? null : { what: "path", got };
    if (!got.error) page.mark({ lines: [{ points: got.points, color: [240, 170, 60], width: 2.5, over: true }] });
    draw(); page.redraw();
  }
  function chartOf(got) {
    const s = got.joints[Math.min(chart.joint, got.joints.length - 1)], [, , per] = SHOWN.find(x => x[0] === chart.show);
    if (!s) return [p("No joint of this study moves.")];
    const all = s[chart.show], low = Math.min(...all), high = Math.max(...all), flat = high - low < 1e-9, y = x => (flat ? 60 : 110 - ((x - low) / (high - low)) * 100), svg = "http://www.w3.org/2000/svg";
    const put = (tag, a, text) => { const x = document.createElementNS(svg, tag); for (const k in a) x.setAttribute(k, a[k]); if (text != null) x.textContent = text; return x; };
    const g = put("svg", { viewBox: "0 0 270 132", role: "img", "aria-label": `${s.name}, ${s.dof}: from ${round(low)} to ${round(high)} ${s.unit}${per}`, style: "width:100%;display:block" });
    g.append(put("path", { d: "M40 10V110H260", fill: "none", stroke: "var(--line)" }), ...(flat ? [[60, low]] : [[110, low], [10, high]]).map(([at, x]) => put("text", { x: 36, y: at + 3, "text-anchor": "end", "font-size": 9, fill: "var(--dim)" }, String(+x.toPrecision(3)))),
      ...[0, total() / 2, total()].map(x => put("text", { x: 40 + (x / total()) * 220, y: 124, "text-anchor": "middle", "font-size": 9, fill: "var(--dim)" }, round(x))),
      put("polyline", { points: all.map((x, i) => `${(40 + (got.step[i] / total()) * 220).toFixed(2)},${y(x).toFixed(2)}`).join(" "), fill: "none", stroke: "var(--accent)", "stroke-width": 1.8 }), put("line", { id: "studies-now", x1: 40 + (step / total()) * 220, x2: 40 + (step / total()) * 220, y1: 10, y2: 110, stroke: "var(--warn)" }));
    return [choice("Joint", "chart", got.joints.map((j, i) => [i, got.joints.filter(o => o.joint === j.joint).length > 1 ? `${j.name}: ${j.dof}` : j.name]), Math.min(chart.joint, got.joints.length - 1), x => { chart.joint = +x; page.redraw(); }), choice("Shown", "chart-of", SHOWN, chart.show, x => { chart.show = x; page.redraw(); }), g, p(`Along the steps, in ${s.unit}${per}.`)];
  }
  function paneFound() {
    if (!found) return [];
    const { what, got } = found, close = page.button("Close", () => { leaveLook(); draw(); page.redraw(); });
    if (what === "film" && !found.busy) return [
      el("h4", { textContent: "As an animated picture" }), p("Seen as the view shows it now, with 24 steps a second."),
      choice("Kind of file", "film-kind", [["gif", "GIF, 256 colours"], ["apng", "Animated PNG, all colours"]], film.ending, x => { film.ending = x; }),
      page.field("Width of the picture, in pixels", film.width, x => { film.width = x; }), page.field("Height of the picture, in pixels", film.height, x => { film.height = x; }),
      ...(found.why ? [p(found.why, "bad")] : []), el("div", { className: "acts" }, page.button("Save the animation", record, true), close)];
    if (what === "film") return [el("p", { id: "studies-film", role: "status", textContent: found.busy }), p("Leave the design and the view as they are meanwhile."), page.button("Stop", () => { leaveLook(); page.redraw(); })];
    if (found.why) return [p(found.why, "bad"), close];
    if (what === "meet" && found.busy) return [p("Looking at every step for parts that go into each other. You can go on working meanwhile."), page.button("Stop", () => { leaveLook(); page.redraw(); })];
    if (what === "meet") return [
      el("h4", { textContent: "Parts that go into each other" }),
      ...(got.collisions.length ? [el("ul", { className: "list" }, ...got.collisions.map(c => el("li", {}, el("button", { className: "link", textContent: `${c.a} and ${c.b}`, title: "Show where they are deepest in each other", onclick: () => { stop(); to(c.deepest); page.redraw(); } }), el("div", { className: "dim", textContent: `${c.steps.map(([a, b]) => (a === b ? `step ${round(a)}` : `steps ${round(a)} to ${round(b)}`)).join(", ")}; up to ${page.volume(c.volume)}${!found.depth ? "" : c.depth == null ? ", how deep is not known" : `, ${c.depth < 0.01 ? "under 0.01" : +c.depth.toFixed(2)} mm deep`}` })))), ...(found.depth ? [] : [page.button("How deep?", () => meet(true))])] : [p(got.clear ? `None, at ${got.samples} places along the steps.` : "None was found, but not all could be looked at.", got.clear ? "" : "warn")]),
      ...(got.unchecked?.length ? [p(`Not looked at: ${got.unchecked.slice(0, 6).join("; ")}${got.unchecked.length > 6 ? ` and ${got.unchecked.length - 6} more` : ""}.`, "warn")] : []),
      ...(got.intended?.length ? [p(`Meant to touch, and left out: ${got.intended.map(([a, b]) => `${a} and ${b}`).join(", ")}.`)] : []), ...ended(got).map(t => p(t, "warn")), close];
    if (what === "chart") return found.busy ? [p("Reading the motion…")] : [el("h4", { textContent: "Along the steps" }), ...chartOf(got), ...ended(got).map(t => p(t, "warn")), close];
    return [el("h4", { textContent: "The way of a point" }), p(got ? `The way that the clicked point of ${got.occurrence} takes.` : "Click a point of a part that moves. The parts stand as in the design meanwhile."), ...(got ? ended(got).map(t => p(t, "warn")) : []), close];
  }

  // ---- parts that stop each other
  let names = new Map(); // of the parts, by their number
  const partName = id => names.get(id) || `Part ${id}`;
  const tint = () => page.mark({ tints: (make?.parts || []).flatMap(x => page.state.bodies.flatMap((b, i) => (b.path?.[0] === x.id ? [{ body: i, faces: { has: () => true }, color: [58, 136, 238] }] : []))) });
  async function readSets(act = "list") { const [got, { occurrences = [] }] = await Promise.all([page.call("contact", JSON.stringify({ act })), page.call("components")]); if (!on) return; names = new Map(occurrences.map(o => [o.id, o.name])); if (got.error) { why = got.error; } else { sets = got; if (act === "check") told = got.collisions.length ? "" : "None of them are in each other now."; } page.redraw(); }
  const setChange = (what, ask) => page.change(what, "contact", JSON.stringify(ask)).then(got => { why = told = ""; sets = got; page.redraw(); return true; }, e => { why = e.message; page.redraw(); return false; });
  function paneContacts() {
    const which = !sets ? "off" : !sets.enabled ? "off" : sets.all ? "all" : "sets";
    const parts = s => s.occurrences.map(x => (typeof x === "object" ? x.name : partName(x))).join(", ");
    return [
      el("h3", { textContent: "Parts that stop each other" }), p("When a joint moves a part, it stops where it touches another part of its set."),
      ...(!sets ? [p("Reading the sets…")] : make ? [
        page.field("Name", make.name, x => { make.name = x; }, "Left empty: Contact Set and a number."), p("Click the parts, two or more. A click on one again takes it out."),
        ...make.parts.map(x => el("div", { className: "row" }, el("span", { className: "name", textContent: x.name }), small("×", `Leave ${x.name} out`, () => { make.parts.splice(make.parts.indexOf(x), 1); tint(); page.redraw(); }))),
        el("div", { className: "acts" }, page.button("Keep the set", async () => { if (make.parts.length < 2) { why = "A set has two parts or more."; return page.redraw(); } const { set, name, parts } = make; if (await setChange("Keeping the set", { act: "save", ...(set != null ? { set } : {}), ...(name.trim() ? { name: name.trim() } : {}), occurrences: parts.map(x => x.id) })) { make = null; page.mark({}); page.redraw(); } }, true), page.button("Cancel", () => { make = null; why = ""; page.mark({}); page.redraw(); })),
      ] : [
        choice("Parts stop each other", "contact", [["off", "Not at all"], ["sets", "Those in a set together"], ["all", "All parts"]], which, x => setChange("Changing what stops parts", { act: "use", which: x })),
        ...sets.sets.flatMap(s => [el("div", { className: "row" + (s.suppressed ? " off" : ""), title: parts(s) }, el("span", { className: "name", textContent: s.name }), small(s.suppressed ? "Use" : "Rest", s.suppressed ? "Let these parts stop each other again" : "Let these parts pass each other for now", () => setChange("Changing the set", { act: "save", set: s.id, suppressed: !s.suppressed })), small("Change", "Change its name or its parts", () => { make = { set: s.id, name: s.name, parts: s.occurrences.map(id => ({ id, name: partName(id) })) }; tint(); page.redraw(); }), small("×", `Delete ${s.name}`, () => setChange("Deleting the set", { act: "delete", set: s.id }))), p(parts(s))]),
        page.button("New set", () => { make = { name: "", parts: [] }; why = told = ""; page.redraw(); }, true),
        ...(sets.sets.length || sets.all ? [page.button("Which are in each other now?", () => readSets("check"))] : []), ...(sets.collisions || []).map(([a, b]) => p(`${a} and ${b} are in each other.`, "warn")),
      ]), ...said(),
    ];
  }

  // ---- the panel
  const said = () => [...(told ? [p(told, "")] : []), p(why, "bad", "studies-why"), ...notes.map(n => p(n, "warn"))];
  function paneList() {
    if (!all) return [p("Reading the studies…")];
    return [
      el("h3", { textContent: "Motion studies" }), p("Joints move along a line of steps, one after the other or together. To look at it the design stays as it is."),
      ...(all.length ? [el("ul", { className: "list" }, ...all.map(s => el("li", {}, el("button", { className: "link", textContent: s.name, onclick: () => take(s) }), el("div", { className: "dim", textContent: `${s.steps} steps, ${[...new Set(s.keys.map(k => k.joint_name))].join(", ") || "no joint yet"}` }), el("div", { className: "acts" }, page.button("Play", () => { take(s); play(); }), page.button("Delete", () => remove(s))))))] : []),
      ...(joints?.length ? [page.button("New study", () => take(null), true)] : [p("No joint of this design can move. Make one first, under Joints.", "")]), ...said(),
    ];
  }
  async function remove(s) { try { await page.change("Deleting the study", "study", JSON.stringify({ act: "delete", study: s.id })); told = `${s.name} is deleted. Undo brings it back.`; why = ""; } catch (e) { why = e.message; } read(); }
  async function keep() {
    stop();
    try {
      const got = await page.change("Keeping the study", "study", JSON.stringify({ act: "save", ...asked() }));
      told = `${got.name} is kept.`; notes = got.warnings || []; why = ""; d = null; frames = null; leaveLook(); mode = "list"; draw(); read();
    } catch (e) { why = e.message; page.redraw(); }
  }
  async function leave() {
    stop(); const at = Math.round(step), study = d.study;
    try { const got = await page.change("Moving the parts", "study", JSON.stringify({ act: "play", study, step: at })); told = got.moved ? `The parts stand as at step ${at} now.` : "The parts stood like this already."; notes = got.notes || []; why = ""; d = null; frames = null; leaveLook(); mode = "list"; read(); } catch (e) { why = e.message; page.redraw(); }
  }
  function paneEdit() {
    const free = (joints || []).filter(v => !d.keys.some(k => k.joint === v.joint && k.index === v.index)), n = total();
    const slide = el("input", { type: "range", id: "studies-step", min: 0, max: n, step: 1, value: Math.round(step), style: "padding:0", ariaLabel: "Step", oninput: () => { if (playing) { stop(); document.querySelector("#studies-play").textContent = "Play"; } to(+slide.value); } });
    const moves = d.keys.length || d.switches.length, go = el("button", { id: "studies-play", className: "second", style: "width:auto;min-width:72px;margin:0", textContent: playing ? "Stop" : "Play", disabled: !moves, onclick: play });
    return [
      el("h3", { textContent: d.study != null ? "Motion study" : "New motion study" }),
      page.field("Name", d.name, x => { d.name = x; }, d.study != null ? "" : "Left empty: Motion Study and a number."),
      el("div", { className: "field" }, el("label", { htmlFor: "studies-steps", textContent: "Steps" }), el("input", { type: "text", id: "studies-steps", value: d.steps, spellcheck: false, onchange: e => {
        const x = +e.target.value, most = Math.max(0, ...d.keys.flatMap(k => k.points.map(q => q.step)));
        if (!Number.isInteger(x) || x < 1 || x > 100000) why = "The steps are a whole number from 1 to 100000."; else if (x < most) why = `There is a key at step ${round(most)}: move it or delete it first.`; else { d.steps = String(x); why = ""; step = Math.min(step, x); look(); }
        page.redraw();
      } })),
      ...(moves ? [
        el("div", { className: "field" }, el("label", { id: "studies-at", htmlFor: "studies-step", textContent: `Step ${Math.round(step)} of ${n}` }), slide),
        el("div", { style: LINE }, small("|◀", "To the first step", () => { stop(); to(0); page.redraw(); }), small("◀", "One step back", () => { stop(); to(Math.round(step) - 1); page.redraw(); }), go, small("▶", "One step on", () => { stop(); to(Math.round(step) + 1); page.redraw(); }), small("▶|", "To the last step", () => { stop(); to(n); page.redraw(); })),
        el("div", { className: "field", style: LINE }, choice("", "speed", SPEEDS, speed, x => { speed = +x; }), el("label", { className: "tick", htmlFor: "studies-loop" }, el("input", { type: "checkbox", id: "studies-loop", checked: loop, onchange: e => { loop = e.target.checked; } }), "Again and again")),
      ] : []),
      ...said(),
      ...d.keys.flatMap(card),
      ...(free.length ? [choice(d.keys.length ? "Another joint" : "The joint to move", "add", [["", "Choose one"], ...free.map(v => [`${v.joint} ${v.index}`, v.name])], "", x => x && add(...x.split(" ").map(Number)))] : []),
      ...(d.switches.length ? [p(`This study also changes the design: ${d.switches.join(", ")}. That stays as it is here, and each step takes time to build.`)] : []),
      ...paneFound(),
      ...(moves && !found ? [el("div", { className: "acts" }, page.button("Do parts meet?", meet), page.button("Chart", graph), page.button("Way of a point", follow), page.button("As CSV", csv))] : []),
      ...((moves || d.switches.length) && !found ? [page.button("Export animation…", () => { leaveLook(); draw(); found = { what: "film" }; page.redraw(); })] : []),
      ...(d.study != null && same() ? [page.button("Leave the parts as shown", leave)] : []),
      page.button(d.study != null ? "Keep the changes" : "Keep the study", keep, true), page.button("Back", () => { stop(); leaveLook(); d = null; frames = null; why = told = ""; notes = []; page.preview(); draw(); show("list"); read(); }),
    ];
  }
  async function read() {
    const mine = ++reads, [list, { joints: held = [], error }] = await Promise.all([page.call("studies"), page.call("joint_list")]);
    if (mine !== reads || !on) return;
    if (list.error || error) { why = list.error || error; all ||= []; joints ||= []; return page.redraw(); }
    all = list;
    joints = held.filter(j => !j.suppressed).flatMap(j => j.values.map((v, index) => ({ joint: j.id, index, turn: v.turn, value: v.value, name: j.values.length > 1 ? `${j.name}: ${v.name}` : j.name })));
    page.redraw();
  }
  const open = to => () => { page.open(me); on = true; mode = to; why = told = ""; notes = []; d = null; make = null; to === "contacts" ? readSets() : read(); page.redraw(); };
  const me = {
    name: "studies",
    icons: { motion: '<path d="M4 18V6m0 12h16"/><path d="M7 15c3 0 3-7 6-7s2 4 6 4"/><circle cx="7" cy="15" r="1.4"/><circle cx="19" cy="12" r="1.4"/>' },
    menu: { title: "Assembly", icon: "components", items: () => [["motion", "Motion studies", "Let joints move along a line of steps, and watch", open("list")], ["motion", "Contact sets", "Parts that stop each other when joints move them", open("contacts")]] },
    render: () => (mode === "contacts" ? paneContacts() : mode === "edit" && d ? paneEdit() : paneList()),
    mode: () => `${mode} ${d?.study ?? ""} ${!!make}`,
    click,
    back() { if (following || found) { leaveLook(); draw(); page.redraw(); return true; } if (make) { make = null; page.mark({}); page.redraw(); return true; } return false; },
    changed(opened) {
      if (opened) { stop(); leaveLook(); d = make = all = joints = sets = frames = null; mode = mode === "contacts" ? mode : "list"; why = told = ""; notes = []; }
      if (!on) return;
      if (helper) leaveLook();
      frames = null;
      if (mode === "contacts") readSets(); else { read(); if (d) look(true); }
    },
    closed() { on = false; stop(); leaveLook(); reads++; asks++; clearTimeout(wait); frames = d = make = null; mode = "list"; },
  };
  return me;
};
