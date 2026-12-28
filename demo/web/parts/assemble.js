// Assemble Mode: parts are dragged and turned into place while the steps that make geometry wait.
// It stays open beside the panels, with a bar over the view, until it is finished or cancelled.
// The engine's side is demo/engine/assembling.mbt.
import { V } from "../camera.js";

export default page => {
  const { el } = page;
  let on = false, shown = false, why = "", told = "", held = 0, changes = 0;
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const bar = el("div", { id: "assemble-bar", hidden: true, role: "status" });
  bar.style.cssText = "position:absolute;top:12px;left:50%;transform:translateX(-50%);align-items:center;gap:10px;padding:6px 8px 6px 14px;background:var(--panel);border:1px solid var(--accent);border-radius:8px;z-index:3;white-space:nowrap";
  page.view?.canvas.after(bar);
  const joints = () => page.part("joints");
  function draw() {
    bar.hidden = !on; bar.style.display = on ? "flex" : "none";
    if (on) bar.replaceChildren(el("b", { textContent: "Assemble Mode" }), ...(shown ? [] : [page.button("Drag parts", open)]), page.button("Cancel", () => end("cancel")), page.button("Finish", () => end("finish"), true));
    if (shown) page.redraw();
  }
  const take = got => { on = got.on; changes = got.changes; draw(); };
  const look = () => page.call("assemble", "state").then(got => { if (got.error) return; const was = on; take(got); if (was && !on) page.say("Assemble Mode is finished."); }, () => {});
  async function open() {
    page.open(me); shown = true; why = told = "";
    try { const got = await page.call("assemble", "begin"); if (got.error) why = got.error; else take(got); } catch (e) { why = e.message; }
    draw(); page.redraw();
  }
  async function end(how) {
    held++;
    page.preview();
    const n = changes;
    try {
      const got = await page.change(how === "finish" ? "Finishing" : "Putting everything back", "assemble", how);
      on = got.on; why = ""; draw();
      if (shown) page.close();
      page.say(how === "finish" ? (n ? "Assemble Mode is finished. One Undo takes back all that was done in it." : "Assemble Mode is finished.") : "All is as it was before Assemble Mode. Undo brings back what was done in it.");
    } catch (e) { why = e.message; page.say(e.message); draw(); }
  }

  /** The middle of the box around the bodies of the part at `path`, as they stand. */
  function middle(path) {
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    page.state.bodies.forEach((b, i) => {
      const m = page.view.meshes.get(i);
      if (!m || !path.every((id, k) => b.path?.[k] === id)) return;
      const T = m.turn || [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0], P = m.positions;
      for (let k = 0; k < P.length; k += 3) for (let r = 0; r < 3; r++) { const x = T[r * 4] * P[k] + T[r * 4 + 1] * P[k + 1] + T[r * 4 + 2] * P[k + 2] + T[r * 4 + 3]; if (x < lo[r]) lo[r] = x; if (x > hi[r]) hi[r] = x; }
    });
    return lo[0] <= hi[0] ? lo.map((x, r) => (x + hi[r]) / 2) : null;
  }
  /** The pointer's way round `about`, seen along `axis`, in radians; null when the look lies in the ring's plane. */
  function round(e, about, axis) {
    const view = page.view, r = view.canvas.getBoundingClientRect(), [o, d] = view.cam.ray(e.clientX - r.left, e.clientY - r.top, r.width, r.height), across = V.dot(d, axis);
    if (Math.abs(across) < 1e-3) return null;
    const at = V.sub(V.add(o, V.mul(d, V.dot(V.sub(about, o), axis) / across)), about), x = Math.abs(axis[0]) > 0.5 ? [0, 1, 0] : [1, 0, 0], y = V.cross(axis, x);
    return Math.atan2(V.dot(at, y), V.dot(at, x));
  }
  /** The angle at a multiple of 5° when it is within a degree of it, as SolidCraft holds it. */
  const sticky = a => { const step = Math.PI / 36, near = Math.round(a / step) * step; return Math.abs(a - near) <= Math.PI / 180 ? near : a; };

  const me = {
    name: "assemble",
    menu: { title: "Assembly", icon: "components", items: () => (page.state?.bodies.some(b => b.path?.length) ? [["move", "Assemble Mode", "Drag parts into place, and take it all back at once if you like", open]] : []) },
    render: () => [
      el("h3", { textContent: "Assemble Mode" }),
      p("Drag a part to move it: freely, or as its joints let it. With Alt it turns."),
      joints().scoped(),
      p("Make joints before you drag parts freely: a free drag adds a step to the history, and while it is there joints can't be changed here yet. Steps that make or change shapes wait until you finish."),
      ...(changes ? [p(`${changes} ${changes === 1 ? "change" : "changes"} so far.`)] : []),
      ...(told ? [p(told, "", "assemble-told")] : []), p(why, "bad", "assemble-why"),
      el("div", { className: "end" }, page.button("Cancel", () => end("cancel")), page.button("Finish", () => end("finish"), true)),
    ],
    click: () => {},
    grab(hit, event) {
      if (hit.body == null || !on) return null;
      const id = ++held, body = page.state.bodies[hit.body], scope = joints().scope, turns = event?.altKey;
      let how = null, last = null, said = "", about = null, axis = null, before = null, gone = 0, pointer = null;
      const say = no => { if (id !== held || no === said) return; said = no; why = no; page.redraw(); };
      const asks = () => (how.how === "joints" ? JSON.stringify({ drag: 1e6 + id, body: body.key, path: how.path, at: hit.point, to: last, scope }) : JSON.stringify(turns ? { path: how.path, about, axis, angle: sticky(gone) } : { path: how.path, at: hit.point, to: last }));
      const frame = () => { if (id !== held || !how || !last || why && how.stopped) return; page.preview(how.how === "joints" ? "joint_try_reach" : "assemble_try", asks()).then(say); };
      const ready = page.call("assemble_grip", JSON.stringify({ body: body.key, scope })).then(got => {
        if (id !== held) return;
        const no = got.error || (got.how === "stays" ? got.why || "This part stays where it is." : got.how === "mode" ? "This part is loose only inside Assemble Mode." : turns && got.how === "joints" ? "This part turns only as its joints let it: drag it without Alt." : "");
        if (no) { say(no); return; }
        how = got;
        if (turns) {
          about = middle(got.path) || hit.point;
          const b = page.view.cam.back(), k = [0, 1, 2].reduce((a, c) => (Math.abs(b[c]) > Math.abs(b[a]) ? c : a), 0);
          axis = [0, 1, 2].map(c => (c === k ? Math.sign(b[k]) || 1 : 0));
          before = pointer = round(event, about, axis);
        }
        frame();
      }, e => say(e.message));
      return {
        move(point, e) {
          if (id !== held) return;
          last = point;
          if (turns && axis) { const now = round(e, about, axis); if (now != null) { if (pointer != null) { const d = now - pointer; gone += d - 2 * Math.PI * Math.round(d / (2 * Math.PI)); } pointer = now; } }
          frame();
        },
        async drop() {
          await ready;
          if (id !== held || !how || !last) return;
          if (said) { page.preview(); return; }
          held++;
          try { const answer = await page.change(turns ? "Turning the part" : "Moving the part", how.how === "joints" ? "joint_let_go" : "assemble_drop", asks()); why = ""; told = (answer?.notes || []).join(" "); }
          catch (e) { why = e.message; page.preview(); }
          look();
        },
        leave() { held++; if (last) page.preview(); },
      };
    },
    changed(opened) { held++; if (opened) { on = false; changes = 0; draw(); if (shown) page.close(); } else if (on) look(); },
    closed() { shown = false; held++; why = told = ""; draw(); },
  };
  return me;
};
