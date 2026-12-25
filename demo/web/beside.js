// The worker that runs the engine, as the page uses it. What the worker needs to go on is kept here
// too, so it can be ended while it is at something that takes too long, and another takes over.

/** Whether a message asks for a change of the design or of the open sketch, or opens another. */
const changes = m => ["open", "set", "sets", "param", "add", "sketched", "paint", "step", "undo", "redo", "marker"].includes(m.type) || m.type === "try" || (m.type === "part" && m.as === "change") || (m.type === "sketch" && m.call !== "shape");

/** `slow` is told what takes longer than `patience` milliseconds, and null once that is over. */
export function beside(slow, patience = 10000) {
  const out = { onmessage: null, onerror: null };
  const files = new Map(), given = new Map();
  let worker, loaded = false, again = false, early = [], program = null, waits = [], kept = null, next = null, drawing = [], done = false, timer = 0, said = false;

  const quiet = () => { clearTimeout(timer); timer = 0; if (said) { said = false; slow(null); } };
  const watch = () => { quiet(); timer = setTimeout(() => { said = true; slow(done ? "measures" : waits[0]?.type); }, patience); };

  function take(data) {
    if (data.type === "loaded") { loaded = true; again = false; for (const [m, transfer] of early.splice(0)) worker.postMessage(m, transfer); return; }
    if (data.type === "program") { program = data.program; return; }
    if (data.type === "began") return watch();
    if (data.type === "kept") { for (const f of data.fresh) files.set(f.id, f); next = data; return; }
    if (data.type === "ended") {
      const m = waits.shift();
      quiet();
      done = false;
      drawing = data.call ? [...drawing.slice(0, data.drawn - 1), data.call] : drawing.slice(0, data.drawn);
      if (m?.type === "part" && m.as === "bytes" && !m.failed) given.set(m.call, [m.files, m.more]);
      return;
    }
    if (data.type === "state" || data.type === "again") {
      // The change is made: from here on it is only measured.
      if (next) {
        kept = next.kept;
        if (!next.drawn) drawing = [];
        const live = new Set(), see = k => { if (k) { live.add(k.file); for (const p of k.past) live.add(p.file); see(k.before); } };
        see(kept);
        for (const id of [...files.keys()]) if (!live.has(id)) files.delete(id);
        next = null;
      }
      done = true;
      watch();
    }
    if (data.type === "part" && data.id === waits[0]?.id) { waits[0].answered = true; if (data.error) waits[0].failed = true; }
    out.onmessage?.({ data });
  }
  function begin() {
    loaded = false;
    worker = new Worker("worker.js", { type: "module" });
    worker.onerror = e => {
      if (loaded || again) return out.onerror?.(e);
      again = true;
      setTimeout(begin, 1000);
    };
    worker.onmessage = ({ data }) => take(data);
  }
  out.postMessage = (message, transfer = []) => {
    // A file that is opened goes to the worker for good.
    waits.push(transfer.length ? { ...message, bytes: null } : { ...message });
    // Before the worker is there nothing goes to it: a file would be gone if it never came.
    if (loaded) worker.postMessage(message, transfer); else early.push([message, transfer]);
  };
  /** The design as it was after the last change, `{name, bytes}`, for when no engine comes any more. */
  out.kept = () => kept && { name: kept.name, bytes: files.get(kept.file).bytes };
  /** End what the engine is at. Another engine opens the design as it was after the last change. */
  out.stop = () => {
    if (!said) return;
    worker.onmessage = worker.onerror = null;
    worker.terminate();
    quiet();
    const [now, ...rest] = waits, whole = k => k && { ...k, file: files.get(k.file), past: k.past.map(p => ({ ...p, file: files.get(p.file) })), before: whole(k.before) };
    const left = [...(!done ? [now] : now.type === "part" && !now.answered ? [now] : []), ...rest.filter(changes)];
    const message = { type: "resume", kept: whole(kept), drawing, program, given: [...given], done, left };
    waits = [];
    next = null;
    done = false;
    begin();
    out.postMessage(message);
    for (const m of rest) if (!changes(m)) out.postMessage(m);
  };
  begin();
  return out;
}
