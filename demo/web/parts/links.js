// Designs linked from other files: inserted, read again, linked to another file, and where a design
// is used. The engine's side is demo/engine/links.mbt.
export default page => {
  const { el } = page;
  const KINDS = ".solidcraft,.sc", isDesign = f => /\.(solidcraft|sc)$/i.test(f.name), last = path => path.split(/[\\/]/).at(-1);
  let files = new Map(); // what the person chose for this design: a link's path => its bytes
  let sent = null; // the files as the engine has them
  let all = [], mode = "list", why = "", told = "", on = false;
  let put = null; // the design to insert: { file, bytes, path, name, structure, flexible }
  let out = null; // the component to make a file of: { component, path, no, busy, bytes }
  let same = null; // { of, copies, chosen: Set }: components that build the same as a linked one
  let used = null; // { files: Map, of, found, busy, helper }

  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const b = (text, title, act, off) => Object.assign(page.button(text, act), { title, disabled: !!off });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const said = () => [...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "links-why", role: "alert", textContent: why })];
  const tick = (id, text, checked, given, off) => { const x = el("input", { type: "checkbox", id: "links-" + id, checked, disabled: !!off, onchange: () => given(x.checked) }); return el("div", { className: "tick" }, x, el("label", { htmlFor: x.id, textContent: text })); };
  const component = id => page.state?.components.find(c => c.id === id);
  const title = id => component(id)?.name || "component " + id;

  /** Ask for files; what is done with them gets `[[File, its bytes], …]`. */
  function choose(id, done, more = {}) {
    document.getElementById(id)?.remove();
    const x = el("input", { type: "file", id, accept: KINDS, hidden: true, ...more, onchange: async () => {
      const list = [...x.files];
      x.remove();
      try { done(await Promise.all(list.filter(isDesign).map(async f => [f, new Uint8Array(await f.arrayBuffer())])), list.length); } catch (e) { why = `The file could not be read: ${e.message || e}`; page.redraw(); }
    } });
    document.body.append(x);
    x.click();
  }
  const whole = map => { const out = new Uint8Array([...map.values()].reduce((n, f) => n + f.length, 0)); let at = 0; for (const f of map.values()) { out.set(f, at); at += f.length; } return [out, JSON.stringify([...map].map(([path, f]) => [path, f.length]))]; };
  /** Bring the engine the files, when it has others. */
  async function send() {
    if (sent === files) return;
    const mine = files, [bytes, names] = whole(mine);
    await page.bytes("link_files", [bytes], names);
    sent = mine;
  }
  const keep = (path, bytes) => { files = new Map(files).set(path, bytes); };
  async function read() {
    const of = page.state;
    try { await send(); const list = of ? await page.call("links") : []; if (of === page.state) all = list; } catch (e) { why = e.message; }
    page.redraw();
  }
  async function change(what, change) {
    why = told = "";
    try { await send(); const made = await page.change(what, "component", JSON.stringify(change)); told = (made.notes || []).join(" "); return made; } catch (e) { why = e.message; page.redraw(); return null; }
  }
  const show = to => { mode = to; why = told = ""; on = true; page.preview(); page.open(me); page.redraw(); };
  const list = () => { show("list"); read(); };

  // ---- a design put into this one
  const insert = () => choose("links-insert", ([one], n) => {
    if (!one) return n && page.fail("Choose a design of SolidCraft: a file ending in .solidcraft or .sc.", "This can't be inserted");
    const [file, bytes] = one;
    show("insert");
    put = { file: file.name, bytes, path: file.name, name: file.name.replace(/\.[^.]*$/, ""), structure: false, flexible: false };
    page.redraw();
    attempt();
  });
  const inserting = () => ({ act: "insert_design", path: put.path, name: put.name, structure: put.structure, flexible: put.structure && put.flexible });
  async function attempt() {
    const mine = put;
    why = "";
    if (!mine.path) { why = "Give the name of its file."; return page.redraw(); }
    keep(mine.path, mine.bytes);
    try { await send(); } catch (e) { why = e.message; return page.redraw(); }
    if (mine !== put) return;
    const answer = await page.preview("try_component", JSON.stringify(inserting()));
    if (mine !== put) return;
    why = answer || "";
    page.redraw();
  }
  async function inserted() {
    const what = inserting();
    page.preview();
    const made = await change(`Inserting ${put.name || put.file}`, what);
    if (!made) return;
    put = null;
    const notes = told;
    page.part("components").one(made.component);
    if (notes) page.say(notes);
  }
  function paneInsert() {
    return [el("h3", { textContent: "Insert a design" }), p(`${put.file} comes in as a component that stays linked to its file.`),
      page.field("Name", put.name, x => { put.name = x; }),
      page.field("Its file", put.path, x => { put.path = x; }, "As seen from the folder of this design, such as parts/bolt.solidcraft. SolidCraft looks for it there."),
      tick("structure", "Keep its components", put.structure, x => { put.structure = x; page.redraw(); attempt(); }),
      tick("flexible", "Its joints move here too", put.structure && put.flexible, x => { put.flexible = x; attempt(); }, !put.structure),
      ...said(), acts(Object.assign(b("Insert", "", inserted), { className: "primary" }), b("Cancel", "", () => page.close()))];
  }

  // ---- the links there are
  /** Files the person chose, each for the links that name it. */
  function take(chosen) {
    const missed = [], twice = [];
    let next = files;
    for (const [f, bytes] of chosen) {
      const paths = [...new Set(all.map(l => l.path).filter(path => last(path) === f.name))];
      if (!paths.length) missed.push(f.name);
      else if (paths.length > 1) twice.push(f.name);
      else next = new Map(next).set(paths[0], bytes);
    }
    files = next;
    why = [missed.length ? `No link names ${missed.join(", ")}.` : "", twice.length ? `More than one link could mean ${twice.join(", ")}: use Update on each.` : ""].filter(Boolean).join(" ");
    told = "";
    read();
  }
  const update = async l => {
    const made = await change(`Updating ${title(l.component)}`, { act: "update_link", component: l.component });
    if (made) { told = [made.changed ? `${title(l.component)} is as its file now.` : `${title(l.component)} was up to date.`, told].filter(Boolean).join(" "); read(); }
    return made;
  };
  const updateFrom = l => (l.changed !== null ? update(l) : choose("links-update", ([one]) => {
    if (!one) return;
    if (one[0].name !== last(l.path)) { why = `The link is to ${last(l.path)}, and this file is ${one[0].name}. Another design links it to that one.`; told = ""; return page.redraw(); }
    keep(l.path, one[1]);
    update(l);
  }));
  async function updateAll() {
    const old = all.filter(l => l.changed), done = [], notes = [];
    for (const l of old) { const made = await change(`Updating ${title(l.component)}`, { act: "update_link", component: l.component }); if (!made) break; done.push(title(l.component)); notes.push(...made.notes); }
    const bad = why;
    told = [done.length ? `Updated: ${done.join(", ")}.` : "", ...notes].filter(Boolean).join(" ");
    await read();
    why = bad;
    page.redraw();
  }
  const relink = l => choose("links-relink", async ([one]) => {
    if (!one) return;
    // Beside the old one, in the folder the link names.
    const path = l.path.slice(0, l.path.length - last(l.path).length) + one[0].name;
    keep(path, one[1]);
    const made = await change(`Linking ${title(l.component)}`, { act: "relink", component: l.component, path });
    if (made) { told = [`${title(l.component)} is linked to ${path} now.`, told].filter(Boolean).join(" "); read(); }
  });
  /** Its design is only read when more of it is needed. */
  const settle = async (l, set) => {
    const go = async () => { if (await change(`Changing ${title(l.component)}`, { act: "link_mode", component: l.component, ...set })) read(); };
    if (l.changed !== null || set.flexible === false) return go();
    choose("links-mode", ([one]) => {
      if (!one || one[0].name !== last(l.path)) { why = `This needs the linked file, ${last(l.path)}.`; return page.redraw(); }
      keep(l.path, one[1]);
      go();
    });
    page.redraw();
  };
  function paneList() {
    const old = all.filter(l => l.changed).length;
    const state = l => (!l.path ? "It names no file." : l.changed === null ? "Choose its file to see whether it changed." : l.changed ? "Its file has changed." : "As in its file.");
    const row = l => el("li", {}, el("button", { className: "link", textContent: title(l.component), title: "Its places and bodies", onclick: () => page.part("components").one(l.component) }), el("p", { className: "dim", textContent: `${l.path || "no file"} · ${state(l)}` }),
      ...(l.path ? [tick(`keep-${l.component}`, "Keep its components", l.structure, x => settle(l, { structure: x })),
        ...(l.structure ? page.part("components").places(l.component).slice(0, 50).map(o => tick(`flexible-${o.id}`, `The joints in ${o.name} move here`, l.flexible.includes(o.id), x => settle(l, { occurrence: o.id, flexible: x }))) : [])] : []),
      acts(...(l.path ? [b(l.changed === null ? "Update from its file…" : "Update", "The bodies as its file has them now; what was set here stays", () => updateFrom(l), l.changed === false)] : []), b("Another design…", "Show another file in all its places", () => relink(l)), b("Find equal parts", "Components that build the same bodies", () => equals(l)),
        b("Break the link", "It keeps the bodies it has, and can be changed here", async () => { if (await change("Breaking the link", { act: "break_link", component: l.component })) read(); })));
    return [el("h3", { textContent: "Linked designs" }),
      p(all.length ? "They stay as they were read until they are updated. The browser can't look for files by itself: choose them, all at once if you like." : "This design has no linked designs."),
      acts(...(all.length ? [b("Choose their files…", "To see which have changed", () => choose("links-files", take, { multiple: true }))] : []), ...(old > 1 ? [b(`Update all ${old}`, "Those whose file has changed", updateAll)] : []), b("Insert a design…", "One more, from a file", insert)),
      el("ul", { className: "list", style: "margin-top:12px" }, ...all.slice(0, 200).map(row)), ...said(), ...paneSame()];
  }

  // ---- a component made a design of its own
  async function extract(id) {
    const mine = { component: id, name: title(id), path: title(id).replace(/[\\/:*?"<>|]+/g, "-").trim() + ".sc", no: null };
    show("extract");
    out = mine; same = null;
    page.redraw();
    const no = await page.call("extract_refusal", String(id)).catch(e => e.message);
    if (mine === out) { mine.no = no; page.redraw(); }
  }
  const saveOut = () => page.save(out.bytes.slice(), last(out.path));
  async function extracted() {
    const mine = out;
    mine.busy = true;
    page.redraw();
    const made = await change(`Making a file of ${mine.name}`, { act: "extract", component: mine.component, path: mine.path });
    mine.busy = false;
    if (!made) return page.redraw();
    try { mine.bytes = await page.taken("used_file", made.path); keep(made.path, mine.bytes); saveOut(); } catch (e) { why = `The file could not be saved: ${e.message} Undo the step, so that nothing is lost.`; }
    if (made.copies.length) same = { of: mine.component, copies: made.copies, chosen: new Set(made.copies) };
    page.redraw();
  }
  function paneExtract() {
    const main = (...x) => Object.assign(b(...x), { className: "primary" });
    if (out.bytes) return [el("h3", { textContent: out.name }), p(`It is linked to ${out.path} now. Keep that file: its sketches and steps are only there.`), ...said(), ...paneSame(), acts(b("Save the file again", "", saveOut), b("Linked designs", "", list), main("Done", "", () => page.close()))];
    return [el("h3", { textContent: `Make a file of ${out.name}` }), p("Its sketches and steps go into a design of their own. Here a link to that file takes its place, and its joints stay."),
      page.field("The file", out.path, x => { out.path = x; }, "As seen from the folder of this design. It ends in .sc, .scprt or .scasm."),
      ...(out.no ? [p(out.no, "bad")] : []), ...said(), ...(out.busy ? [p("Building it on its own…")] : []),
      acts(main("Make the file", "", extracted, out.no !== "" || out.busy), b("Cancel", "", () => page.close()))];
  }
  /** The components that could give way to a link. */
  function paneSame() {
    if (!same) return [];
    if (!same.copies.length) return [p(`No other component builds the same bodies as ${title(same.of)}.`)];
    return [el("h4", { textContent: `The same as ${title(same.of)}` }), p("These build the same bodies. The link can take their places; their own steps go."),
      ...same.copies.slice(0, 200).map(id => tick(`same-${id}`, title(id), same.chosen.has(id), x => { x ? same.chosen.add(id) : same.chosen.delete(id); page.redraw(); })),
      acts(b("Replace them with the link", "", async () => { const mine = same, made = await change("Replacing equal parts", { act: "replace_with_link", component: mine.of, components: [...mine.chosen] }); if (made) { told = [`${mine.chosen.size === 1 ? "One gave" : mine.chosen.size + " gave"} way to the link.`, told].filter(Boolean).join(" "); same = null; if (mode === "list") read(); page.redraw(); } }, !same.chosen.size))];
  }
  const equals = async l => {
    why = told = ""; same = null;
    const got = await page.call("component_copies", String(l.component)).catch(e => ({ error: e.message }));
    if (got.error) why = got.error; else same = { of: l.component, copies: got.copies, chosen: new Set(got.copies) };
    page.redraw();
  };

  // ---- where a design is used
  const lookFor = async dry => {
    const mine = used;
    mine.busy = true; mine.found = null; why = told = "";
    page.redraw();
    try {
      // Beside the page's engine: the designs above are built again one by one.
      mine.helper ||= page.helper();
      const [bytes, names] = whole(mine.files);
      await mine.helper.bytes("link_files", [bytes], names);
      const found = await mine.helper.call("where_used", mine.of, dry ? 1 : 0);
      if (mine !== used) return;
      if (found.error) why = found.error; else mine.found = { ...found, dry };
    } catch (e) { if (mine !== used) return; why = e.message; }
    mine.busy = false;
    page.redraw();
  };
  const leaveUsed = () => { used?.helper?.end(); used = null; };
  const folder = whole => choose("links-folder", chosen => {
    leaveUsed();
    if (!chosen.length) { why = "There is no design of SolidCraft among these."; return page.redraw(); }
    const own = new Map(chosen.map(([f, bytes]) => [(f.webkitRelativePath || f.name).replace(/^[^/]*\//, ""), bytes])), mine = (page.state?.name || "") + ".";
    used = { files: own, of: [...own.keys()].find(path => last(path).startsWith(mine)) || [...own.keys()].sort()[0] };
    lookFor(true);
  }, whole ? { webkitdirectory: true, multiple: true } : { multiple: true });
  function paneUsed() {
    const f = used?.found, SAYS = { planned: "", updated: "Updated.", unchanged: "It was up to date.", failed: "Failed.", skipped: "Left as it is." };
    const pick = used && el("select", { id: "links-of", onchange: () => { used.of = pick.value; lookFor(true); } }, ...[...used.files.keys()].sort().map(path => el("option", { value: path, textContent: path, selected: path === used.of })));
    const save = path => used.helper.file(path.split(".").at(-1), last(path).replace(/\.[^.]*$/, ""), "used_file", path).catch(e => { why = e.message; page.redraw(); });
    return [el("h3", { textContent: "Where a design is used" }),
      p("Choose the folder with your designs. They are read here, in the browser, and go nowhere."),
      acts(b("Choose the folder…", "", () => folder(true)), b("Choose files…", "All in one folder", () => folder(false))),
      ...(used ? [el("div", { className: "field" }, el("label", { htmlFor: "links-of", textContent: `The design, of ${used.files.size}` }), pick)] : []),
      ...(used?.busy ? [p("Reading them…"), acts(b("Stop", "", () => { leaveUsed(); page.redraw(); }))] : []),
      ...(f ? [p(f.steps.length ? `${f.steps.length} ${f.steps.length === 1 ? "design links" : "designs link"} it, directly or through others:` : "None of them links it."),
        el("ul", { className: "list" }, ...f.steps.map(s => el("li", {}, el("div", { className: "name", textContent: s.path }), p([`Links ${s.uses.join(", ")}.`, SAYS[s.status], s.error || "", ...s.notes].filter(Boolean).join(" ")), ...(f.files.includes(s.path) ? [acts(b("Save", "The new file", () => save(s.path)))] : [])))),
        ...f.notes.map(n => p(n)),
        ...(f.steps.length && f.dry ? [p("The files stay as they are until you save the new ones over them."), acts(Object.assign(b("Update them", "Read their links again, from the lowest up", () => lookFor(false)), { className: "primary" }))] : []),
        ...(!f.dry && f.files.length > 1 ? [acts(b(`Save all ${f.files.length}`, "", async () => { for (const path of f.files) await save(path); }))] : [])] : []),
      ...said()];
  }

  const me = {
    name: "links",
    icons: { link: '<path d="M10 14a4 4 0 0 0 6 .4l3-3a4 4 0 0 0-5.7-5.7l-1.200 1.200"/><path d="M14 10a4 4 0 0 0-6-.4l-3 3a4 4 0 0 0 5.700 5.700l1.200-1.200"/>' },
    menu: { title: "Assembly", icon: "components", items: () => [
      ["link", "Insert a design", "From a file, as a linked component", insert],
      ["link", "Linked designs", "Update them, or link others", list],
      ["link", "Where a design is used", "Among the files of a folder", () => show("used")],
    ] },
    list, extract,
    render: () => (mode === "extract" && out ? paneExtract() : mode === "insert" && put ? paneInsert() : mode === "used" ? paneUsed() : paneList()),
    changed(opened) { if (opened) { files = new Map(); all = []; put = out = same = null; if (mode !== "used") mode = "list"; } if (on && mode === "list") read(); },
    closed() { on = false; mode = "list"; put = out = same = null; why = told = ""; leaveUsed(); },
  };
  return me;
};
