// The members of the frames in the design as a list to saw them by, and paper templates for coped tubes.
// The engine's side is demo/engine/frames.mbt. SolidCraft has no cut list; the template is its own.
const BLUE = [76, 127, 203];

export default page => {
  const { el } = page;
  let on = false, list = null, at = null, seam = "0", why = "", told = "", waits = 0;
  const index = n => page.state.bodies.findIndex(b => b.key === n || b.name === n);
  const cut = c => (typeof c === "number" ? `${+c.toFixed(2)}°` : c), long = r => (r.length == null ? "not known" : page.length(r.length));
  const show = () => page.mark({ tints: (at == null || !list ? [] : list[at].bodies).map(index).filter(i => i >= 0 && page.view?.meshes.has(i)).map(body => ({ body, faces: new Set(page.view.meshes.get(body).faces), color: BLUE })) });
  async function read() {
    const mine = ++waits;
    try { const got = await page.call("frame_cuts"); if (mine !== waits) return; list = got; } catch (e) { if (mine !== waits) return; list = []; why = e.message; }
    if (at != null && !list[at]) at = null;
    if (on) { show(); page.redraw(); }
  }
  const cell = x => (/[",\n\r]/.test(x) ? `"${x.replaceAll('"', '""')}"` : x);
  function csv() {
    const size = page.state.unitSize || 1, rows = [["Section", "Number", `Length (${page.state.units})`, "Start", "End", "Bodies"], ...list.map(r => [r.section, String(r.bodies.length), r.length == null ? "" : String(+(r.length / size).toFixed(4)), String(cut(r.start)), String(cut(r.end)), r.bodies.join(", ")])];
    page.save(rows.map(r => r.map(cell).join(",")).join("\r\n") + "\r\n", `${page.state.name || "design"} cut list.csv`);
  }
  async function template(body, end) {
    why = told = "";
    try {
      const turn = Number(seam.replace(",", ".").replace(/ *(deg|°)$/, ""));
      if (!seam.trim() || !Number.isFinite(turn) || Math.abs(turn) > 3600) throw new Error("Where the seam is, is a number of degrees.");
      const got = await page.call("cope_sheet", body, end ? 1 : 0, turn);
      if (got.error) throw new Error(got.error);
      page.save(got.dxf, `${body} ${end ? "end" : "start"}.dxf`);
      told = `The template is ${page.length(got.around)} long. Print it at its size and wrap it round the tube.`;
    } catch (e) { why = e.message; }
    page.redraw();
  }
  const me = {
    name: "frames",
    menu: { title: "Inspect", icon: "measure", items: () => [["frame_member", "Cut list", "The members of the frames: how many, how long, how their ends are cut", () => { on = true; at = null; why = told = ""; list = null; page.open(me); read(); }]] },
    changed: () => { list = null; told = ""; if (on) read(); },
    closed: () => { on = false; waits++; at = null; },
    bodies: () => true,
    click: hit => { if (hit.body == null || !list) return; const name = page.state.bodies[hit.body]?.key, k = list.findIndex(r => r.bodies.some(b => index(b) === hit.body || b === name)); at = k < 0 ? null : k; why = k < 0 ? "That body is no member of a frame." : ""; told = ""; show(); page.redraw(); },
    render: () => {
      const row = at != null && list?.[at], coped = row && [["start", row.start], ["end", row.end]].filter(([, c]) => c === "coped");
      return [
        el("h3", { textContent: "Cut list" }), el("p", { className: "dim", textContent: "Members cut alike stand together. Lengths are from tip to tip; angles are from square." }),
        ...(!list ? [el("p", { className: "dim", textContent: "Looking…" })] : !list.length ? [el("p", { textContent: "There is no frame member here yet." })] : [
          el("ul", { className: "list" }, ...list.map((r, i) => { const b = el("button", { className: "link", textContent: `${r.bodies.length} × ${r.section}, ${long(r)}`, onclick: () => { at = at === i ? null : i; why = told = ""; show(); page.redraw(); } }); b.setAttribute("aria-pressed", at === i); return el("li", {}, b, el("div", { className: "dim", textContent: `${r.bent ? "Bent. " : ""}Start: ${cut(r.start)}, end: ${cut(r.end)}` })); })),
          el("div", { className: "acts" }, page.button("Save as CSV", csv)),
        ]),
        ...(row ? [el("h4", { textContent: "Members" }), el("p", { textContent: row.bodies.join(", ") })] : []),
        ...(coped?.length ? [el("h4", { textContent: "Paper template" }), el("p", { className: "dim", textContent: "The cut laid flat, to wrap round the tube." }), page.field("Seam at, in degrees", seam, x => { seam = x; }), el("div", { className: "acts" }, ...coped.map(([end]) => page.button(end === "start" ? "Where its line starts" : "Where its line ends", () => template(row.bodies[0], end === "end"))))] : []),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "frames-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, page.button("Close", () => page.close())),
      ];
    },
  };
  return me;
};
