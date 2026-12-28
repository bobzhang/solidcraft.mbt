// Exploded views: the parts of an assembly drawn apart, while the design keeps them in place.
// The engine's side is demo/engine/explode.mbt.
import { another } from "../view.js";

export default page => {
  const { el } = page;
  // `at` is the id of the view shown, "new" for the one being made, null for none.
  let on = false, views = [], at = null, ways = null, name = "", scale = "1", out = 1, why = "", told = "", waits = 0, reads = 0, own = null, one = 0;
  // `own`: the parts moved by hand, each {body, name, way: [x, y, z] as typed}; null: all of them apart alike.
  const number = t => Number(t.trim().replace(",", ".") || 0) * (page.state.unitSize || 1);
  const asked = () => own ? { moves: own.map(m => ({ body: page.state.bodies.findIndex(b => b.key === m.key), way: m.way.map(number) })) } : { scale: Number(scale.trim().replace(",", ".")) };

  /** Draw every body `out` of its way. */
  function draw() {
    const v = page.view;
    if (!v) return;
    if (!ways || !out) { if (v.base) v.setTrial(null); return; }
    const own = v.base || { meshes: v.meshes, looks: v.looks }, moved = new Map();
    for (const [i, m] of own.meshes) {
      const way = ways[i];
      if (!way || !way.some(x => x)) { moved.set(i, m); continue; }
      const turn = [...(m.turn || [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0])];
      way.forEach((x, k) => { turn[k * 4 + 3] += x * out; });
      moved.set(i, another(m, turn));
    }
    v.setTrial(moved, own.looks.map(l => ({ ...l, picked: false })));
  }
  async function look() {
    const mine = ++waits, of = page.state;
    why = "";
    try {
      const x = Number(scale.trim().replace(",", "."));
      if (at === "new" && own?.some(m => m.way.some(t => !Number.isFinite(number(t))))) throw new Error("Type the three ways as numbers.");
      if (at === "new" && !own && (!scale.trim() || !(Math.abs(x) <= 100))) throw new Error("How far is a number up to 100.");
      const got = at == null ? null : await page.call("exploded_at", JSON.stringify(at === "new" ? asked() : { view: at }));
      if (mine !== waits || of !== page.state || !on) return;
      if (got?.error) throw new Error(got.error);
      ways = got;
    } catch (e) { if (mine !== waits) return; ways = null; why = e.message; }
    draw();
    page.redraw();
  }
  async function read() {
    const mine = ++reads;
    ways = null;
    try { const got = await page.call("exploded_views"); if (mine !== reads || !on) return; views = got; } catch (e) { if (mine !== reads) return; why = e.message; views = []; }
    if (at !== "new" && !views.some(v => v.id === at)) at = null;
    look();
  }
  async function change(what, asked, said) {
    why = told = "";
    try { await page.change(what, "explode", JSON.stringify(asked)); told = said; page.redraw(); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  const how = () => { const x = el("select", { id: "explode-how", onchange: () => { own = x.value === "hand" ? [] : null; out = 1; look(); } }, el("option", { value: "all", textContent: "All apart from the middle", selected: !own }), el("option", { value: "hand", textContent: "Each its own way", selected: !!own })); return x; };
  /** The parts moved by hand; the one clicked last can be changed. */
  function hands() {
    const m = own[one], unit = page.state.units;
    return [
      el("p", { className: "dim", textContent: own.length ? "Click another part to move it as well." : "Click a part to move it." }),
      ...(own.length ? [el("ul", { className: "list" }, ...own.map((o, i) => { const b = el("button", { className: "link", textContent: `${o.name}: ${o.way.map(t => t.trim() || "0").join(", ")}`, title: "Change its way", onclick: () => { one = i; page.redraw(); } }); b.setAttribute("aria-pressed", i === one); return el("li", {}, b, el("div", { className: "acts" }, page.button("Leave it in place", () => { own.splice(i, 1); one = own.length - 1; look(); }))); }))] : []),
      ...(m ? [el("div", { className: "field" }, el("label", { htmlFor: "explode-0", textContent: `${m.name} goes, in ${unit}` }), el("div", { className: "three" }, ...["X", "Y", "Z"].map((axis, k) => { const x = el("input", { type: "text", id: "explode-" + k, value: m.way[k], placeholder: axis, spellcheck: false, onchange: () => { m.way[k] = x.value; look(); } }); x.setAttribute("aria-label", axis); return x; })))] : []),
    ];
  }
  const show = id => { at = at === id ? null : id; out = 1; told = ""; look(); };
  const me = {
    name: "explode",
    menu: { title: "Assembly", icon: "components", items: () => [["components", "Exploded views", "The parts drawn apart, so that all can be seen", () => { on = true; why = told = ""; at = null; out = 1; page.open(me); read(); }]] },
    /** A click on a body in the picture: its part gets a way of its own. */
    click: hit => {
      if (at !== "new" || !own || hit.body == null) return;
      const b = page.state.bodies[hit.body], part = String(b.path), i = own.findIndex(m => m.key === b.key || (b.path?.length && m.part === part));
      if (i >= 0) one = i; else { own.push({ key: b.key, part, name: b.name, way: ["", "", ""] }); one = own.length - 1; }
      look();
    },
    changed: opened => { ways = null; if (opened) { at = null; views = []; name = ""; scale = "1"; own = null; } own = own?.filter(m => page.state.bodies.some(b => b.key === m.key)) ?? null; if (on) read(); },
    closed: () => { on = false; waits++; reads++; ways = null; at = null; },
    render: () => {
      const slider = el("input", { type: "range", id: "explode-out", min: 0, max: 1, step: 0.02, value: out, oninput: () => { out = +slider.value; draw(); } });
      return [
        el("h3", { textContent: "Exploded views" }), el("p", { className: "dim", textContent: "They only show the parts apart: in the design nothing moves." }),
        ...(views.length ? [el("ul", { className: "list" }, ...views.map(v => { const b = el("button", { className: "link", textContent: v.name, onclick: () => show(v.id) }); b.setAttribute("aria-pressed", at === v.id); return el("li", {}, b, el("div", { className: "acts" }, page.button(at === v.id ? "Put together" : "Show", () => show(v.id)), page.button("Delete", () => change("Deleting the exploded view", { do: "delete", id: v.id }, `${v.name} is deleted.`)))); }))] : []),
        ...(at === "new" ? [
          el("h4", { textContent: "New view" }), page.field("Name", name, x => { name = x; }, "Left empty: Exploded View and a number."),
          el("div", { className: "field" }, el("label", { htmlFor: "explode-how", textContent: "The parts go" }), how()),
          ...(own ? hands() : [el("div", { className: "field" }, el("label", { htmlFor: "explode-scale", textContent: "How far apart" }), el("input", { type: "text", id: "explode-scale", value: scale, spellcheck: false, onchange: e => { scale = e.target.value; look(); } }), el("p", { className: "dim", textContent: "1: every part goes as far again from the middle of all as it is." }))]),
          el("div", { className: "acts" }, page.button("Keep it", async () => { if (why) return; if (await change("Keeping the exploded view", { do: "create", name, ...asked() }, "The view is kept.")) { name = ""; own = null; at = null; look(); } }), page.button("Leave it", () => { at = null; look(); })),
        ] : [el("div", { className: "acts" }, page.button("New view", () => { at = "new"; out = 1; told = ""; look(); }))]),
        ...(ways ? [el("div", { className: "field" }, el("label", { htmlFor: "explode-out", textContent: "From together to apart" }), slider)] : []),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "explode-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, page.button("Close", () => page.close())),
      ];
    },
  };
  return me;
};
