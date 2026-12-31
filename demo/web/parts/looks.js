// The colours and looks used in the design, and one changed for another wherever it is. The engine's
// side is demo/engine/looks.mbt.
const BLUE = [76, 127, 203];

export default page => {
  const { el } = page;
  let on = false, looks = [], chosen = null, why = "", told = "", asked = 0;
  const hex = c => "#" + c.map(v => v.toString(16).padStart(2, "0")).join(""), parts = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const many = (n, one, more) => (n ? [`${n} ${n === 1 ? one : more}`] : []);
  const of = l => [...many(l.bodies.length, "body", "bodies"), ...many(l.faces, "face", "faces"), ...many(l.components, "component", "components")].join(", ") || "nothing that is there now";
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  async function read() {
    const mine = ++asked;
    try { const got = await page.call("looks_used"); if (mine !== asked) return; looks = got.looks; } catch (e) { why = e.message; }
    if (chosen && !looks.some(l => same(l.look, chosen))) chosen = null;
    if (on) { show(); page.redraw(); }
  }
  function show() {
    const l = chosen && looks.find(l => same(l.look, chosen));
    page.mark({ tints: (l ? l.bodies : []).filter(i => page.view?.meshes.has(i)).map(body => ({ body, faces: new Set(page.view.meshes.get(body).faces), color: BLUE })) });
  }
  async function put(to) {
    why = told = "";
    const from = chosen;
    try { await page.change("Changing the look", "replace_look", JSON.stringify({ from, to })); chosen = to; told = "Changed wherever it was."; } catch (e) { why = e.message; }
    await read();
  }
  const me = {
    name: "looks",
    menu: { title: "View", icon: "eye", items: () => [["measure", "Colours in the design", "What has which colour, and one changed for another everywhere", () => { on = true; chosen = null; why = told = ""; page.open(me); read(); }]] },
    changed: opened => { if (opened) { chosen = null; told = ""; } if (on) read(); },
    closed: () => { on = false; chosen = null; },
    back: () => page.close(),
    render: () => {
      const swatch = l => el("span", { style: `display:inline-block;flex:none;width:14px;height:14px;border-radius:3px;border:1px solid var(--line);background:${hex(l.color)}` });
      const color = chosen && el("input", { type: "color", id: "looks-color", value: hex(chosen.color) }), clear = chosen && el("input", { type: "range", id: "looks-clear", min: 5, max: 100, value: Math.round(chosen.opacity * 100), disabled: !!chosen.pbr });
      return [
        el("h3", { textContent: "Colours in the design" }), el("p", { className: "dim", textContent: looks.length ? "Choose one to see what has it, or to change it for another." : "Nothing has a colour of its own yet. Click a body to give it one." }),
        el("ul", { className: "list" }, ...looks.map(l => el("li", {}, el("button", { className: "link", onclick: () => { chosen = l.look; why = told = ""; show(); page.redraw(); } }, swatch(l.look), ` ${l.look.name}${l.look.opacity < 1 ? `, ${Math.round(l.look.opacity * 100)} %` : ""} `, el("span", { className: "dim", textContent: of(l) }))))),
        ...(chosen ? [
          el("h4", { textContent: `${chosen.name}: another colour for all of it` }),
          el("div", { className: "paint" }, color, el("span", { className: "dim", textContent: "Opacity" }), clear),
          el("div", { className: "acts" }, page.button("Change it everywhere", () => { const to = { name: "Custom", color: parts(color.value), opacity: chosen.pbr ? 1 : clear.value / 100 }; if (same({ ...chosen, name: "Custom" }, to)) { why = "Choose another colour or opacity first."; return page.redraw(); } put(to); }, true)),
          ...(looks.length > 1 ? [el("div", { className: "field" }, el("label", { htmlFor: "looks-other", textContent: "Or one of the others" }), el("select", { id: "looks-other", onchange: e => put(looks[+e.target.value].look) }, el("option", { value: "", textContent: "Choose…" }), ...looks.map((l, i) => [l, i]).filter(([l]) => !same(l.look, chosen)).map(([l, i]) => el("option", { value: i, textContent: `${l.look.name} ${hex(l.look.color)}` }))))] : []),
        ] : []),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "looks-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, page.button("Close", () => page.close())),
      ];
    },
  };
  return me;
};
