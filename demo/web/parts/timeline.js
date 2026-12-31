// The order of the history, its folders, and copies of steps.
// The engine's side is demo/engine/timeline.mbt.
export default page => {
  const { el } = page;
  let folders = [], open = null, opened = null, shown = null, copied = null, bars = null, STEP = 36, drag = null;
  const more = new Set(); // ids of steps picked beside the one that is open
  const by = { X: "0", Y: "0", Z: "0" };
  const at = id => page.state.features.findIndex(f => f.id === id);
  const s = n => (n === 1 ? "" : "s");
  /** The places of the step that is open and of those picked with it, in order. */
  const chosen = i => [...new Set([i, ...[...more].map(at)])].filter(i => i >= 0).sort((a, b) => a - b);

  /** Do it; the step that is open stays open where it goes. */
  async function change(what, change) {
    const on = shown?.isConnected ? opened : null;
    try { await page.change(what, "history", JSON.stringify(change)); if (on != null && at(on) >= 0) page.pick(at(on)); return true; } catch (e) { page.say(e.message); return false; }
  }
  async function read() {
    const of = page.state;
    let list;
    try { list = of ? await page.call("folders") : []; } catch { list = []; }
    if (of !== page.state) return;
    folders = list;
    if (!folders.some(f => f.id === open)) { if (open != null) page.close(); open = null; }
    draw();
    page.redraw();
    if (shown?.isConnected) page.pick();
  }

  // The folders lie as bars under their steps, those in others lower.
  function draw() {
    if (!bars?.isConnected) return;
    bars.replaceChildren(...folders.filter(f => f.steps.some(i => page.history.shows(i))).map(f => {
      const a = page.history.slot(f.steps[0]), z = page.history.slot(f.steps.at(-1) + 1) - 1;
      return el("button", { className: "fold", title: `Folder ${f.name}: ${f.steps.length} step${s(f.steps.length)}`, onclick: () => show(f.id), style: `position:absolute;left:${a * STEP + 5}px;width:${(z - a + 1) * STEP - 4}px;top:${33 + 4 * Math.min(f.depth, 2)}px;height:4px;padding:0;border:0;border-radius:2px;background:var(--accent);opacity:${f.id === open ? 1 : 0.55}` });
    }));
  }
  function show(id) { open = id; page.open(me); draw(); }

  const place = e => { const n = page.history.slot(page.state.features.length); return page.history.place(Math.max(0, Math.min(n, Math.round((e.clientX - bars.parentNode.getBoundingClientRect().left - 6) / STEP)))); };
  function listen(chips) {
    chips.addEventListener("click", e => {
      const c = e.target.closest(".chip");
      if (!c || !(e.shiftKey || e.ctrlKey || e.metaKey)) return;
      e.stopPropagation();
      const i = +c.dataset.i, on = [...chips.querySelectorAll(".chip.on")][0], from = on ? +on.dataset.i : i;
      if (e.shiftKey) for (let k = Math.min(i, from); k <= Math.max(i, from); k++) page.history.shows(k) && more.add(page.state.features[k].id);
      else { const id = page.state.features[i].id; more.has(id) ? more.delete(id) : more.add(id); }
      if (!on) c.click();
      page.pick();
    }, true);
    chips.addEventListener("dragstart", e => { const c = e.target.closest(".chip"); if (c) { drag = +c.dataset.i; e.dataTransfer.effectAllowed = "move"; e.dataTransfer.setData("text/plain", c.title); } });
    const line = el("span", { style: "position:absolute;top:0;width:2px;height:34px;background:var(--accent);pointer-events:none" });
    chips.addEventListener("dragover", e => { if (drag == null) return; e.preventDefault(); line.style.left = page.history.slot(place(e)) * STEP + 2 + "px"; chips.append(line); });
    chips.addEventListener("dragend", () => { drag = null; line.remove(); });
    chips.addEventListener("drop", e => {
      if (drag == null) return;
      e.preventDefault();
      const all = chosen(drag), steps = more.has(page.state.features[drag].id) ? all : [drag], before = place(e);
      drag = null; line.remove();
      if (steps.length > 1 || (before !== steps[0] && before !== steps[0] + 1)) change("Moving the step" + s(steps.length), { act: "move", steps, before });
    });
  }

  function about(f, i) {
    opened = f.id;
    const steps = chosen(i), n = steps.length, last = page.state.features.length, many = n > 1, run = steps.at(-1) - steps[0] === n - 1;
    const b = (text, title, act, off) => Object.assign(page.button(text, act), { title, disabled: !!off });
    const move = before => change("Moving the step" + s(n), { act: "move", steps, before });
    const own = folders.find(f => f.own.includes(i));
    shown = el("h4", { textContent: many ? `${n} steps picked` : "Order" });
    const out = [shown,
      el("div", { className: "acts" }, b("Earlier", "Before the step that is before it", () => move(steps[0] - 1), !steps[0]), b("Later", "After the step that is after it", () => move(steps.at(-1) + 2), steps.at(-1) + 1 >= last),
        b("Copy", "Remember it, to paste copies", () => { copied = steps.map(i => page.state.features[i].id); page.pick(); }),
        b("Group", run ? "Put it into a folder of the history" : "Only steps next to one another can be in a folder", () => change("Making the folder", { act: "group", steps }), !run),
        ...(many ? [] : [b("What needs it?", "What would go with it or fail if it was deleted", () => needs(f, i)), b("Rebuild everything", "Build every step anew, not only what changed", () => rebuild())])),
      el("p", { className: "dim", textContent: many ? "Shift or Ctrl and a click pick more steps, or leave one out." : "Drag a step in the history to move it. Shift or Ctrl and a click pick several." })];
    const others = folders.filter(f => f !== own);
    if (own) out.push(el("div", { className: "acts" }, b(`In ${own.name}`, "Open the folder", () => show(own.id)), b("Take it out", "Out of all folders", () => change("Taking it out", { act: "into", steps }))));
    if (others.length) {
      const list = el("select", { ariaLabel: "Put it into a folder", onchange: () => list.value && change("Putting it into the folder", { act: "into", steps, folder: +list.value }) }, el("option", { value: "", textContent: "Put it into a folder…" }), ...others.map(f => el("option", { value: f.id, textContent: f.name })));
      out.push(el("div", { className: "field" }, list));
    }
    const back = copied?.map(at).filter(i => i >= 0) || [];
    if (back.length) {
      const name = back.length === 1 ? page.state.features[back[0]].name : `${back.length} steps`;
      out.push(el("h4", { textContent: `Paste ${name}` }), ...["X", "Y", "Z"].map(a => page.field(`Move by ${a}`, by[a], x => { by[a] = x; }, a === "Z" ? "In mm. The copies go where the history is rolled to." : "")),
        el("div", { className: "acts" }, b("Paste", "Add the copies as new steps", async () => {
          const go = ["X", "Y", "Z"].map(a => Number(by[a].trim().replace(",", ".")));
          if (go.some(x => !Number.isFinite(x))) return page.say("Give how far to move the copies as numbers.");
          if (await change("Pasting", { act: "paste", steps: back, by: go })) more.clear();
        })));
    }
    return out;
  }

  async function needs(f, i) {
    let found;
    try { found = await page.change("Looking at what needs it", "dependents", i); } catch (e) { return page.say(e.message); }
    const list = (names, what) => (names.length ? [`${names.slice(0, 8).join(", ")}${names.length > 8 ? ` and ${names.length - 8} more` : ""} ${what}.`] : []);
    page.say([...list(found.with, "would be deleted with it"), ...list(found.fails, "would fail"), ...found.unknown].join(" ") || `Nothing needs ${f.name}.`);
  }

  async function rebuild() {
    try { await page.change("Building every step", "compute_all"); page.say("Every step was built anew."); } catch (e) { page.say(e.message); }
  }

  function render() {
    const f = folders.find(f => f.id === open);
    if (!f) return [];
    let name = f.name;
    const steps = f.steps.map(i => page.state.features[i]);
    const list = el("ul", { className: "list" }, ...steps.slice(0, 60).map(x => el("li", {}, el("button", { className: "link", textContent: x.name, onclick: () => { page.close(); page.pick(at(x.id)); } }))));
    return [el("h4", { textContent: "Folder of the history" }), page.field("Name", f.name, x => { name = x; }),
      el("div", { className: "acts" }, page.button("Rename", () => change("Renaming the folder", { act: "rename", folder: f.id, name }), true), page.button("Ungroup", () => change("Taking the folder away", { act: "ungroup", folders: [f.id] })),
        page.button("Pick its steps", () => { more.clear(); for (const x of steps) more.add(x.id); page.close(); page.pick(f.steps[0]); }), page.button("Close", () => page.close())), list];
  }

  const me = {
    render, about,
    closed() { open = null; draw(); },
    changed(opened) { if (opened) { more.clear(); copied = null; } for (const id of [...more]) if (at(id) < 0) more.delete(id); read(); },
    /** The steps were drawn again. */
    chips(chips, step) {
      STEP = step;
      if (!bars) { bars = el("span"); listen(chips); }
      chips.append(bars);
      for (const c of chips.querySelectorAll(".chip")) { c.draggable = true; c.style.outline = more.has(page.state.features[+c.dataset.i]?.id) ? "2px solid var(--accent)" : ""; }
      draw();
    },
  };
  return me;
};
