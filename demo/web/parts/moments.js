// States of the design to go back to: those the person marked, and the one last saved or opened.
// They are kept with this page only, and going back is a change like any other, which Undo takes
// back.
const MOST = 16;

export default page => {
  const { el } = page;
  let open = false, marks = [], safe = null, name = "", why = "", told = "", made = 0;

  const now = () => page.kept();
  const same = (a, b) => !!a && !!b && a.length === b.length && a.every((x, i) => x === b[i]);
  async function back(to, said) {
    why = told = "";
    if (same(now()?.bytes, to)) { told = "The design is as it was then already."; return page.redraw(); }
    try { await page.changeWith("Going back", "go_back_to", [to]); told = said; } catch (e) { why = e.message; }
    page.redraw();
  }
  const b = (text, act, title = "", off = false) => Object.assign(page.button(text, act), { title, disabled: off });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const at = t => new Date(t).toLocaleTimeString([], { timeStyle: "short" });
  function mark() {
    const kept = now();
    why = told = "";
    if (!kept) { why = "The design can't be kept just now."; return page.redraw(); }
    marks = [...marks, { name: name || `Checkpoint ${++made}`, at: Date.now(), bytes: kept.bytes.slice() }];
    if (marks.length > MOST) { told = `${marks[0].name} is forgotten: the last ${MOST} are kept.`; marks = marks.slice(-MOST); }
    name = "";
    page.redraw();
  }
  const me = {
    name: "moments",
    menu: { title: "Variants", icon: "configs", items: () => [
      ["star", "Checkpoints", "Mark how the design is now, to go back to it", () => { open = true; why = told = ""; page.open(me); }],
      ["undo", "Revert to Saved", "The design as it was last saved or opened", () => { open = true; why = told = ""; page.open(me); if (safe) back(safe.bytes, `The design is as it was ${safe.what}. Undo brings back what you had.`); }],
    ] },
    changed: opened => { if (opened) { marks = []; made = 0; const kept = now(); safe = kept && { bytes: kept.bytes.slice(), what: "when you opened it" }; } if (open) page.redraw(); },
    /** The design was saved as a file. */
    saved: () => { const kept = now(); if (kept) safe = { bytes: kept.bytes.slice(), what: "when you last saved it" }; },
    closed: () => { open = false; },
    render: () => [
      el("h3", { textContent: "Checkpoints" }), el("p", { className: "dim", textContent: "Mark how the design is now, and go back to it when what you try doesn't work. They are gone when this page is closed or another design is opened." }),
      page.field("Name", name, x => { name = x; }, `Left empty: Checkpoint ${made + 1}.`),
      acts(b("Mark this state", mark)),
      ...(marks.length ? [el("ul", { className: "list" }, ...marks.map(m => el("li", {}, el("b", { textContent: m.name }), el("span", { className: "dim", textContent: "  " + at(m.at) }),
        acts(b("Go back to it", () => back(m.bytes, `The design is as it was at ${m.name}. Undo brings back what you had.`)), b("Forget it", () => { marks = marks.filter(o => o !== m); page.redraw(); })))))] : []),
      ...(safe ? [el("h4", { textContent: "Last saved" }), acts(b("Revert to Saved", () => back(safe.bytes, `The design is as it was ${safe.what}. Undo brings back what you had.`), `The design as it was ${safe.what}`))] : []),
      ...(told ? [el("p", { role: "status", id: "moments-told", textContent: told })] : []), el("p", { className: "bad", id: "moments-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, b("Close", () => page.close())),
    ],
  };
  return me;
};
