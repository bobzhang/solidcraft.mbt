// What a thing on a sheet is, how all of them stand, and several of them moved at once.
// The engine's side is demo/engine/drawing_tell.mbt.
const STANDS = { ok: "In order", current: "In order", overridden: "Its text was typed: it doesn't follow the model", ambiguous: "What it measures can't be told apart", suppressed: "What it measures is left out of the design", lost: "It doesn't find what it measures", failed: "It can't be drawn", unmeasurable: "It can't be measured", not_covered_here: "This page can't tell; SolidCraft may" };
const FINE = new Set(["ok", "current"]);
const MOVES = new Set(["dimension", "note", "balloon", "table", "tag", "gdt", "placed", "centre"]);

export default ({ page, act, row, on, sheet, called, things, say, marks, long, go, sheets }) => {
  const { el } = page;
  let group = [], several = false, stayed = [], by = { x: "0", y: "0" }, about = null, stands = null;
  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const all = () => [...(sheet()?.views || []).map(v => ({ ...v, what: "view" })), ...things()];
  const named = x => (x ? { view: called(x), dimension: `Dimension ${x.text || ""}`, note: "A note", balloon: `Balloon ${x.text || ""}`, table: "A table", tag: "A revision tag", gdt: x.datum ? "A datum" : "A tolerance frame", placed: "A symbol", centre: "A centre mark" }[x.what] || "A thing" : "What is gone").trim();
  const off = () => { group = []; several = false; };

  /** A press on `hit`, or on nothing: true when it only changes what is chosen together. */
  function press(hit, event, chosen) {
    stayed = [];
    if (!(event.shiftKey || several)) { if (!hit || !group.includes(hit.id)) group = []; return false; }
    if (!hit) return several;
    if (!MOVES.has(hit.what || "view") && hit.what) { say("This can't be moved together with others."); return true; }
    if (!group.length && chosen && chosen !== hit.id) group = [chosen];
    group = group.includes(hit.id) ? group.filter(id => id !== hit.id) : [...group, hit.id];
    return true;
  }
  const move = async way => {
    const made = await act("Moving them", { do: "move_objects", ...on(), things: group, at: way });
    if (made) { stayed = made.stayed || []; page.redraw(); }
  };
  /** Those chosen together that are still on the sheet; one alone is none. */
  const together = () => { const there = all().filter(x => group.includes(x.id)); return there.length > 1 ? there : []; };
  function ofGroup() {
    const list = together(), number = key => page.field(key === "x" ? "To the right, in mm" : "Up, in mm", by[key], v => { by[key] = v; });
    return [
      el("h4", { textContent: `${list.length} things together` }),
      el("ul", { className: "list" }, ...list.slice(0, 30).map(x => el("li", {}, el("span", { textContent: named(x) })))),
      ...(list.length > 30 ? [p(`And ${list.length - 30} more.`)] : []),
      p("Drag one of them, and all move. Shift and a click takes one more, or leaves one out."),
      number("x"), number("y"),
      row(page.button("Move them", () => {
        const way = [by.x, by.y].map(t => +String(t).trim().replace(",", "."));
        if (way.some(n => !Number.isFinite(n))) return say("How far is a number of millimetres.");
        if (way.some(n => n)) move(way);
      }, true), page.button("Choose one alone", () => { off(); marks(); page.redraw(); })),
      ...stay(),
    ];
  }
  const stay = () => (stayed.length ? [el("div", { id: "drawings-stayed", className: "warn", role: "status" }, p("These stayed where they are:", ""), el("ul", {}, ...stayed.map(s => el("li", { textContent: `${named(all().find(x => x.id === s.id))}: ${s.why}` }))))] : []);

  // ---- what it is

  const num = x => String(+(+x).toFixed(4));
  function lines(o) {
    const out = [["How it stands", STANDS[o.status] || o.status]];
    const put = (name, v) => { if (v !== undefined && v !== null && v !== "") out.push([name, String(v)]); };
    put("Why", o.why);
    put("It says", o.text); if (o.measured_text !== o.text) put("Measured", o.measured_text);
    if (typeof o.value === "number") put("Exact value", num(o.value));
    put("Letter", o.letters); put("Standard", o.standard && o.standard.toUpperCase());
    put("Item", o.item); if (o.row_status && o.row_status !== "ok") put("Its row", STANDS[o.row_status] || o.row_status);
    put("Rows", o.rows?.length); if (o.overrides?.length) put("Cells typed over", o.overrides.length);
    if (Array.isArray(o.point)) put("Points at", o.point.map(num).join(", "));
    if (typeof o.radius_mm === "number") put("Radius, in mm", num(o.radius_mm)); put("Holes", o.holes?.length);
    return out;
  }
  const words = x => (typeof x === "string" ? x : x?.why || x?.text || JSON.stringify(x));
  async function ask(x) {
    about = { id: x.id }; say("");
    try { const told = await long(d => d.call("drawing_inspect", JSON.stringify({ ...on(), id: x.id }))); if (about?.id !== x.id) return; if (told.error) throw new Error(told.error); about.told = told; } catch (e) { if (about?.id === x.id) about = null; say(e.message || String(e)); }
    page.redraw();
  }
  function ofThing(x) {
    if (!MOVES.has(x.what) && x.what !== "fill") return [];
    if (about?.id !== x.id || !about.told) return x.what === "placed" ? [] : [row(page.button("Tell all about it", () => ask(x)))];
    const o = about.told, look = [o.to_check, o.attention, o.warnings].flat().filter(Boolean);
    return [el("div", { id: "drawings-about", role: "status" },
      ...lines(o).map(([name, value]) => el("p", {}, el("span", { className: "dim", textContent: name + ": " }), el("span", { textContent: value }))),
      ...(look.length ? [el("div", { className: "warn" }, p("To check:", ""), el("ul", {}, ...look.map(t => el("li", { textContent: words(t) }))))] : []))];
  }

  // ---- how all of them stand

  async function ofAll() {
    stands = null; say("");
    try { const told = await long(d => d.call("drawing_status", JSON.stringify({ drawing: on().drawing }))); if (told.error) throw new Error(told.error); stands = told; } catch (e) { say(e.message || String(e)); }
    page.redraw();
  }
  function ofSheet() {
    if (!sheet()) return [];
    const button = row(page.button(stands ? "Look again" : "How everything stands", ofAll), ...(stands ? [page.button("Close the list", () => { stands = null; page.redraw(); })] : []), ...(together().length || all().length < 2 ? [] : [page.button(several ? "Choose one alone" : "Choose several", () => { several = !several; if (!several) off(); marks(); page.redraw(); })]));
    if (several && !together().length) return [p("Click the things that are to move together."), button];
    if (!stands) return [button];
    const list = [...stands.views.map(s => ({ ...s, object: "view" })), ...stands.dimensions.map(s => ({ ...s, object: "dimension" }))], wrong = list.filter(s => !FINE.has(s.status));
    const count = (n, one) => `${n} ${one}${n === 1 ? "" : "s"}`;
    return [button, el("div", { id: "drawings-stands", role: "status" },
      p(`${count(stands.views.length, "view")} and ${count(stands.dimensions.length, "dimension")} in the drawing: ${wrong.length ? `${wrong.length} to look at.` : "all in order."}`, ""),
      ...(wrong.length ? [el("ul", { className: "list" }, ...wrong.map(s => el("li", {}, Object.assign(el("button", { className: "link", title: "Show it on the sheet", textContent: `A ${s.object}${sheets().length > 1 ? `, on ${sheets().find(x => x.id === s.sheet)?.name}` : ""}`, onclick: () => go(s) })), el("span", { textContent: ` ${STANDS[s.status] || s.status}${s.why ? `: ${s.why}` : ""}` }))))] : []))];
  }
  return { press, move, together, ofGroup, stay, ofThing, ofSheet, has: id => together().some(x => x.id === id), changed: () => { about = stands = null; }, gone: () => { off(); stayed = []; about = stands = null; } };
};
