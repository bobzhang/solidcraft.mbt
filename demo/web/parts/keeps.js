// What a design keeps beside its shape: views of it by name, notes at points of it, and its
// properties. The engine's side is demo/engine/keepsakes.mbt.
const PROPERTIES = [["project", "Project"], ["part_number", "Part number"], ["revision", "Revision"], ["author", "Author"], ["organization", "Organization"], ["description", "Description"], ["material", "Material"], ["finish", "Finish"], ["license", "Licence"]];

import { V, frame } from "../camera.js";

export default page => {
  const { el, view } = page;
  const none = { views: [], home: null, notes: [], properties: {}, written: null };
  // Which of the three lists is open, and what is typed in it.
  let kept = none, open = "", name = "", why = "", told = "", text = "", at = null, one = null, moving = false, given = {};

  // ---- the notes over the picture

  const layer = el("div", { id: "keeps-notes" });
  layer.style.cssText = "position:absolute;left:var(--vl,0);top:var(--vt,0);width:var(--vw,100%);height:var(--vh,100%);overflow:hidden;pointer-events:none";
  view?.canvas.after(layer);
  function lay() {
    if (!layer.childElementCount || !view) return;
    const w = view.canvas.clientWidth, h = view.canvas.clientHeight;
    for (const box of layer.children) {
      const [x, y] = view.cam.toScreen(box.place, w, h), off = !(x > -200 && y > -20 && x < w + 20 && y < h + 200);
      box.hidden = off;
      if (!off) box.style.transform = `translate(${x}px, ${y}px)`;
    }
  }
  function callouts() {
    const shown = kept.notes.filter(n => !n.hidden);
    layer.replaceChildren(...shown.map(n => {
      const box = el("div", {}), dot = el("i"), line = el("i"), says = el("button", { textContent: n.text.length > 300 ? n.text.slice(0, 300) + "…" : n.text, title: "Change this note", onclick: () => { show("notes"); choose(n); } });
      box.place = n.anchor;
      box.style.cssText = "position:absolute;left:0;top:0";
      dot.style.cssText = "position:absolute;left:-3px;top:-3px;width:6px;height:6px;border-radius:50%;background:#e8a33d";
      line.style.cssText = "position:absolute;left:0;top:0;width:28px;height:1px;background:#e8a33d;transform-origin:0 0;transform:rotate(-45deg)";
      says.style.cssText = `position:absolute;left:20px;bottom:18px;width:max-content;max-width:220px;padding:4px 8px;border:1px solid ${n.id === one ? "var(--accent)" : "#e8a33d"};border-radius:4px;background:var(--panel, #fff);color:inherit;font-size:12px;text-align:left;white-space:pre-wrap;pointer-events:auto;cursor:pointer`;
      box.append(dot, line, says);
      return box;
    }));
    lay();
  }

  // ---- asking the engine

  async function read() {
    const of = page.state;
    let now = none;
    if (of) try { now = await page.call("keepsakes"); if (now.error) { why = now.error; now = none; } } catch (e) { why = e.message; }
    if (of !== page.state) return;
    kept = now;
    if (one != null && !kept.notes.some(n => n.id === one)) one = null;
    callouts();
    if (open) page.redraw();
  }
  async function change(what, asked, said = "") {
    why = told = "";
    try { await page.change(what, "keepsake", JSON.stringify(asked)); told = said; page.redraw(); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }

  // ---- views

  const camera = () => view.cam.kept();
  function look(v) {
    why = told = "";
    view.moveTo(view.cam.copy().take(v));
    return true;
  }
  /** The side that is looked at becomes the front, or the top, of the design; the other one stays where it can. */
  function facing(which) {
    const [, up, back] = view.cam.basis(), sizes = back.map(Math.abs).sort((a, b) => b - a), was = frame() || { front: [0, -1, 0], top: [0, 0, 1] };
    if (sizes[0] - sizes[1] < Math.sin(Math.PI / 36)) { told = ""; why = "You look at it from between two sides: turn it to look straight at one."; return page.redraw(); }
    const nearest = v => { const m = Math.max(...v.map(Math.abs)), k = v.findIndex(x => Math.abs(x) === m); return v.map((_, i) => (i === k ? Math.sign(v[i]) : 0)); };
    const now = nearest(back), kept = which === "front" ? was.top : was.front;
    const other = V.dot(kept, now) ? nearest(V.sub(up, V.mul(now, V.dot(up, now)))) : kept;
    return change(`Making this the ${which}`, { do: "frame", frame: which === "front" ? { front: now, top: other } : { front: other, top: now } }, `This is the ${which} now.`).then(done => done && view.look(which));
  }

  // ---- the panel

  const b = (t, act, title = "", off = false) => Object.assign(page.button(t, act), { title, disabled: off });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const area = (id, label, value, input) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), Object.assign(el("textarea", { id, rows: 3, oninput: e => input(e.target.value) }), { value }));
  function show(which) { open = which; why = told = ""; one = null; text = ""; at = page.picked?.point ? [...page.picked.point] : null; moving = false; given = {}; page.open(me); read(); }
  function choose(n) { one = n.id; text = n.text; moving = false; why = told = ""; callouts(); page.redraw(); }

  function views() {
    const typed = page.field("Name", name, x => { name = x; }, "Left empty: Named View and a number.");
    return [
      el("h3", { textContent: "Named views" }), typed,
      acts(b("Keep this view", async () => { const now = name; if (await change("Keeping the view", { do: "view", name: now, camera: camera() }, "The view is kept.")) { name = ""; page.redraw(); } }, "Keep the direction and the distance the design is seen from")),
      ...(kept.views.length ? [el("ul", { className: "list" }, ...kept.views.map(v => el("li", {}, el("button", { className: "link", textContent: v.name, title: "Look from there", onclick: () => { look(v); page.redraw(); } }),
        acts(b("Rename", () => { const to = name; if (!to || to === v.name) { why = `Type the new name of ${v.name} in the field above, then choose this again.`; return page.redraw(); } name = ""; change("Renaming the view", { do: "rename_view", name: v.name, to }, `${v.name} is ${to} now.`); }), b("Delete", () => change("Deleting the view", { do: "delete_view", name: v.name }, `${v.name} is no longer kept.`))))))]
        : [el("p", { className: "dim", textContent: "None yet." })]),
      el("h4", { textContent: "Front and top" }), el("p", { className: "dim", textContent: page.state.frame ? "The design has a front and a top of its own. Its shapes stay where they are." : "The front looks along Y, and Z is up. The design can have a front and a top of its own; its shapes stay where they are." }),
      acts(b("What I see is the front", () => facing("front")), b("What I see is the top", () => facing("top")), ...(page.state.frame ? [b("As it was at first", () => change("Forgetting the front", { do: "frame" }, "The front looks along Y again.").then(done => done && view.look("home")))] : []), b("Upright", () => { const c = view.cam.copy(); c.roll = 0; view.moveTo(c); }, "When a view leans to one side: up is up again", !view.cam.roll)),
      el("h4", { textContent: "Home" }), el("p", { className: "dim", textContent: kept.home ? "The design has a Home view of its own." : "Home shows all of the design from a corner." }),
      acts(b("This view is Home", () => change("Keeping the view", { do: "home", camera: camera() }, "Home goes here now.")), ...(kept.home ? [b("Home as it was at first", () => change("Forgetting the view", { do: "home" }, "Home shows all of the design again."))] : [])),
    ];
  }
  function notes() {
    const now = kept.notes.find(n => n.id === one);
    const put = async () => { if (!at) { why = "Click the place in the design the note is for."; return page.redraw(); } const last = new Set(kept.notes.map(n => n.id)); if (await change("Adding the note", { do: "note", anchor: at, text }, "The note is there.")) { text = ""; at = null; page.redraw(); } };
    return [
      el("h3", { textContent: "Notes" }),
      ...(now ? [
        area("keeps-text", "Text", text, x => { text = x; }), ...(moving ? [el("p", { textContent: "Click its new place." })] : []),
        acts(b("Change the note", () => change("Changing the note", { do: "change_note", id: one, text }, "Changed.")), b("Put it elsewhere", () => { moving = !moving; page.redraw(); }), b(now.hidden ? "Show it" : "Hide it", () => change("Changing the note", { do: "change_note", id: one, hidden: !now.hidden })), b("Delete it", () => change("Deleting the note", { do: "delete_note", id: one }, "Deleted.")), b("A new one", () => { one = null; text = ""; callouts(); page.redraw(); })),
      ] : [
        el("p", { className: "dim", textContent: at ? "It goes to the point clicked. Click elsewhere to change that." : "Click the place in the design the note is for." }),
        area("keeps-text", "Text", text, x => { text = x; }), acts(b("Add the note", put)),
      ]),
      ...(kept.notes.length ? [el("ul", { className: "list" }, ...kept.notes.map(n => el("li", {}, el("button", { className: "link", textContent: n.text.split("\n")[0].slice(0, 60) + (n.hidden ? " (hidden)" : ""), title: "Change it", onclick: () => choose(n) }))))] : []),
    ];
  }
  function properties() {
    const value = k => given[k] ?? kept.properties[k] ?? "", changed = () => Object.fromEntries(PROPERTIES.map(([k]) => [k, value(k)]).filter(([k, v]) => v !== (kept.properties[k] ?? "")));
    return [
      el("h3", { textContent: "Design properties" }), el("p", { className: "dim", textContent: "What title blocks and parts lists say of the design. An empty field is left out." }),
      ...PROPERTIES.map(([k, label]) => page.field(label, value(k), x => { given[k] = x; }, k === "part_number" && kept.written ? `Follows ${kept.written}; typing another ends that.` : "")),
      acts(b("Keep them", async () => { const values = changed(); if (!Object.keys(values).length) { told = "Nothing was changed."; return page.redraw(); } if (await change("Changing the properties", { do: "properties", values }, "The design keeps them.")) given = {}; })),
      el("h4", { textContent: "Units" }), unit(),
    ];
  }
  /** What the lengths of the design are given in. */
  function unit() {
    const x = page.el("select", { id: "keeps-units", onchange: async () => { why = told = ""; try { await page.change("Changing the units", "change_units", x.value); told = `Lengths are in ${x.selectedOptions[0].textContent.toLowerCase()} now; nothing changed its size.`; } catch (e) { why = e.message; } page.redraw(); } }, ...[["mm", "Millimetres"], ["cm", "Centimetres"], ["m", "Metres"], ["in", "Inches"], ["ft", "Feet"]].map(([value, textContent]) => page.el("option", { value, textContent, selected: value === page.state.units })));
    return page.el("div", { className: "field" }, page.el("label", { htmlFor: "keeps-units", textContent: "Lengths in" }), x, page.el("span", { className: "dim", textContent: "The design keeps its size; its lengths are only written otherwise." }));
  }

  const me = {
    name: "keeps",
    menu: [{ title: "View", icon: "eye", on: () => open !== "properties", items: () => [["home", "Named views", "Keep where you look from, and go back there", () => show("views")], ["edit", "Notes", "A text at a place of the design", () => show("notes")]] }, { title: "Details", icon: "params", on: () => open === "properties", items: () => [["params", "Design properties", "Part number, author and what else title blocks say", () => show("properties")]] }],
    changed: opened => { if (opened) { name = text = ""; one = at = null; given = {}; } read(); },
    closed: () => { open = ""; one = null; moving = false; callouts(); },
    camera: lay,
    /** Go to the design's own Home view, when it has one that can be shown. */
    home: () => !!kept.home && !!view && look(kept.home),
    click: hit => {
      if (open !== "notes" || !hit.point) return;
      if (one != null && moving) { moving = false; return change("Moving the note", { do: "change_note", id: one, anchor: hit.point }, "Moved."); }
      if (one == null) { at = [...hit.point]; page.mark({ spots: [{ at, text: "" }] }); page.redraw(); }
    },
    render: () => [
      ...(open === "views" ? views() : open === "notes" ? notes() : properties()),
      ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "keeps-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, b("Close", () => page.close())),
    ],
  };
  return me;
};
