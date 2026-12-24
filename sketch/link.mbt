// Making and breaking a sketch's links, from `add_link_with_wires` and `break_link` of
// `crates/sketch/src/link.rs`.

///|
/// Remember a link, as files have it but for its `id`, which is given back. What it makes of
/// the sketch's curves and points names it in their `link`.
pub fn Sketch::add_link(
  self : Sketch,
  saved : Map[String, Json],
) -> String raise SketchError {
  let id = self.fresh("j")
  let saved = saved.copy()
  saved["id"] = Json::string(id)
  let place : Place = { path: "links", unknown: [], strict: false, }
  self.links.push(place.link(Json::object(saved)))
  id
}

///|
/// Turn what a link made into curves and points of the sketch's own, where they lie. False
/// when there is no such link, or it holds curves in space, which this can't free yet.
pub fn Sketch::break_link(self : Sketch, id : String) -> Bool {
  guard self.link(id) is Some(_) && !self.wires.any(w => w.link == Some(id)) else {
    return false
  }
  // Pieces cut from a linked curve stand for it.
  let cut = self.cut_sources()
  let sources = []
  for i, c in self.curves {
    if c.link == Some(id) && cut[i] {
      sources.push(i)
    }
  }
  if !sources.is_empty() {
    let gone = sources.map(i => self.curves[i].id)
    for c in self.curves {
      if c.cut_from is Some(from) && gone.contains(from) {
        c.cut_from = None
      }
    }
    self.remove_curves(sources)
  }
  for c in self.curves {
    if c.link == Some(id) {
      c.link = None
    }
  }
  for p in self.points {
    if p.link == Some(id) {
      p.link = None
      p.fixed = false
    }
  }
  self.links = self.links.filter(l => l.id != id)
  true
}
