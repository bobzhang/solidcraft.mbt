// While a size is typed: the parameters, functions and units its last word may become, under the field.
// Which come first is `completion_rank` of crates/engine/src/cmd/parameters.rs. Fields that take a formula have data-sum.

/** The word that is being typed, up to the caret. */
export const wordAt = text => text.match(/[\p{L}\p{N}_.]*$/u)[0];
const wordsOf = name => name.replace(/(\p{Ll})(?=\p{Lu})|(\p{N})(?=\p{L})|(\p{L})(?=\p{N})/gu, "$& ").toLowerCase().match(/[\p{L}\p{N}]+/gu) || [];
/** Whether the letters asked for are the starts of words of the name, in order: `bw` finds base_width. */
function byWords(name, query) {
  const q = query.toLowerCase().replace(/[_\- ]/g, "");
  let reached = new Set([0]);
  for (const w of wordsOf(name)) {
    const more = new Set(reached);
    for (const from of reached) for (let k = 0; k < w.length && w[k] === q[from + k]; k++) more.add(from + k + 1);
    reached = more;
  }
  return q.length > 0 && reached.has(q.length);
}
/** 0: it starts so, 1: it has it inside, 2: the starts of its words; null: it is another. */
export function rank(name, word) {
  let own = name, asked = word;
  if (word.includes(".")) {
    const cut = word.lastIndexOf("."), at = name.lastIndexOf(".");
    if (at < 0 || name.slice(0, at) !== word.slice(0, cut) || !cut) return null;
    own = name.slice(at + 1); asked = word.slice(cut + 1);
  }
  if (!asked) return 0;
  const a = own.toLowerCase(), b = asked.toLowerCase();
  return a.startsWith(b) ? 0 : a.includes(b) ? 1 : byWords(own, asked) ? 2 : null;
}

export default page => {
  const { el } = page;
  let known = null, box = null, field = null, now = [], at = -1;
  const close = () => { box?.remove(); box = field = null; now = []; at = -1; };
  /** What fits the word, as [text, what is told beside it]. */
  function fitting(word) {
    const own = (page.state?.params || []).map((p, i) => ({ p, i, r: rank(p.name, word) })).filter(x => x.r != null);
    own.sort((a, b) => a.r - b.r || !!b.p.favorite - !!a.p.favorite || !!b.p.user - !!a.p.user || a.i - b.i);
    const starts = n => n.toLowerCase().startsWith(word.toLowerCase());
    return [...own.map(({ p }) => [p.name, p.expression]), ...known.functions.filter(([n]) => starts(n)).map(([n, how]) => [n + "(", how]), ...(starts("pi") ? [["pi", "3.14159…"]] : []), ...known.units.filter(([n]) => starts(n)).map(([n, kind]) => [n, kind])].slice(0, 8);
  }
  async function look(x) {
    known ||= await page.call("formula_words").catch(() => null);
    if (!known || document.activeElement !== x) return;
    const word = wordAt(x.value.slice(0, x.selectionStart));
    // A number may be followed by its unit; a word that is whole needs nothing.
    const list = /^[\p{L}_]/u.test(word) ? fitting(word).filter(([t]) => t !== word) : [];
    if (!list.length) return close();
    if (!box) { box = el("ul", { id: "words", className: "list" }); box.setAttribute("role", "listbox"); }
    field = x; now = list; at = -1;
    (x.closest("dialog") || document.body).append(box);
    const r = x.getBoundingClientRect(), wide = Math.max(r.width, 220);
    Object.assign(box.style, { left: Math.max(4, Math.min(r.left, innerWidth - wide - 4)) + "px", width: wide + "px", top: "0px" });
    draw();
    const h = box.offsetHeight;
    box.style.top = (r.bottom + h + 6 > innerHeight ? Math.max(4, r.top - h - 3) : r.bottom + 3) + "px";
  }
  function draw() {
    box.replaceChildren(...now.map(([text, how], i) => {
      const li = el("li", { className: i === at ? "on" : "", onpointerdown: e => { e.preventDefault(); take(i); } }, el("b", { textContent: text }), el("span", { className: "dim", textContent: how }));
      li.setAttribute("role", "option"); li.setAttribute("aria-selected", i === at);
      return li;
    }));
  }
  function take(i) {
    const x = field, end = x.selectionStart, from = end - wordAt(x.value.slice(0, end)).length, [text] = now[i];
    close();
    x.setRangeText(text, from, end, "end");
    x.dispatchEvent(new Event("input", { bubbles: true }));
    close();
  }
  addEventListener("input", e => { const x = e.target; if (x.dataset?.sum == null) return; if (e.isTrusted) look(x); }, true);
  addEventListener("focusout", close, true);
  addEventListener("resize", close);
  addEventListener("scroll", e => { if (box && e.target !== box) close(); }, true);
  addEventListener("keydown", e => {
    if (!box || e.target !== field) return;
    if (e.key === "ArrowDown" || e.key === "ArrowUp") { at = at < 0 ? (e.key === "ArrowDown" ? 0 : now.length - 1) : (at + (e.key === "ArrowDown" ? 1 : now.length - 1)) % now.length; draw(); }
    else if (e.key === "Tab" && !e.shiftKey) take(Math.max(at, 0));
    else if (e.key === "Enter" && at >= 0) take(at);
    else if (e.key === "Escape") close();
    else return void (e.key === "Enter" && close());
    e.preventDefault(); e.stopPropagation();
  }, true);
  return { name: "words" };
};
