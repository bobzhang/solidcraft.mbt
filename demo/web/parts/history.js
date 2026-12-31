// What a step of the history is made on: its tool opened again, filled with what the step has.
// The engine's side is demo/engine/history.mbt.
export default page => {
  const { el } = page;
  // Tools of one face whose steps can have several of a body.
  const MANY = new Set(["shell", "draft", "offset_face", "delete_face", "surface_offset"]);
  const LOST = { support: "the face it lies on", turned: "the member", coped: "the tube", mates: "a tube it meets", face: "the face", edges: "an edge", bodies: "a body", spots: "a corner", points: "a region", members: "a member", others: "a member", cap_ends: "an end" };
  let next = null;

  /** The regions of `shape` that the points lie in, as the view has them. */
  function regions(shape, points) {
    const within = (loop, [x, y]) => {
      let r = false;
      loop.forEach((a, i) => { const b = loop.at(i - 1); if (a[1] > y !== b[1] > y && x < ((b[0] - a[0]) * (y - a[1])) / (b[1] - a[1]) + a[0]) r = !r; });
      return r;
    };
    const found = new Map();
    for (const at of points) {
      const i = shape.profiles.findIndex(p => p.loops.reduce((r, l) => r !== within(l, at), false));
      if (i >= 0) found.set(i, at);
    }
    return found;
  }

  async function reopen(i) {
    const step = page.state.features[i], back = page.state.marker;
    let form;
    try { form = await page.change("Rolling the history", "step_form", i); } catch (e) { return page.say(e.message); }
    const asked = { ...form.fields }, sketch = asked.sketch || asked.path_sketch;
    let start = null;
    const with_all = feature => {
      const untouched = {};
      for (const [k, v] of Object.entries(own.defaults)) if (!(k in asked) && k in feature.fields) untouched[k] = v;
      return { ...feature, more: own.more, untouched };
    };
    const own = {
      index: i, name: step.name, more: form.more || [], defaults: {},
      fill(tool) {
        own.defaults = { ...tool.values };
        for (const [k, v] of Object.entries(asked)) if (k !== "points" && k !== "line" && k !== "only") tool.values[k] = Array.isArray(v) ? [...v] : v;
        for (const k of ["edges", "bodies", "spots"]) tool[k] = [...(form[k] || [])];
        tool.face = form.face || null;
        tool.chooses = false;
      },
      /** The lines it takes of the sketch `id`, when not all. */
      lines: id => (id === String(sketch) && asked.only) || [],
      /** The sketch it uses came: what it takes of it. */
      shaped(shape, id, sketcher) {
        if (id !== String(sketch)) return;
        if (asked.points) sketcher.regions = regions(shape, asked.points);
        if (asked.line) sketcher.line = asked.line;
      },
      /** A click on a face; of some steps it is one more, or one less. */
      face(tool, face) {
        const all = [tool.face, ...own.more].filter(Boolean), at = all.findIndex(f => f.body === face.body && f.face === face.face);
        const now = !MANY.has(tool.kind) || all.some(f => f.body !== face.body) ? [face] : at < 0 ? [...all, face] : all.filter((_, k) => k !== at);
        tool.face = now[0] || null;
        own.more = now.slice(1);
      },
      picks: tool => (own.more.length ? [tool.face, ...own.more].map((f, k) => ({ at: f.point, text: String(k + 1) })) : []),
      says: tool => [
        ...(form.lost.length ? [el("p", { className: "warn", textContent: `${step.name} was made on something that is not found any more: ${[...new Set(form.lost.map(l => LOST[l] || "a plane or a line"))].join(", ")}. Pick it again.` })] : []),
        ...(own.more.length ? [el("p", { className: "dim", textContent: `${own.more.length + 1} faces picked. Click one again to leave it out.` })] : []),
      ],
      try: feature => {
        const text = JSON.stringify(with_all(feature));
        start ??= text;
        return { call: "try_redefine", args: [i, text] };
      },
      /** Whether all is as it was, and no pick is to get another name. */
      same: feature => JSON.stringify(with_all(feature)) === start && !form.lost.length && !form.renames,
      apply: feature => page.change("Rebuilding", "redefine", i, JSON.stringify(with_all(feature)), back),
      left: () => page.roll(back),
      /** Another tool is asked for: it opens once the history is where it was. */
      then(kind) { next = kind; },
    };
    page.tool(form.kind, own);
  }

  return {
    changed() { const kind = next; next = null; if (kind) page.tool(kind); },
    about: (f, i) => (f.type === "sketch" || f.status === "off" ? [] : [el("div", { className: "acts" }, page.button("Change what it is made on", () => reopen(i)))]),
  };
};
