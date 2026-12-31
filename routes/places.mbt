// Where a route's anchors are: the design's placements, and what tells that the part under an
// anchor is still the one it was put on. Ported from `crates/doc/src/routes.rs` and
// `crates/engine/src/cmd/routes.rs`.

///|
/// Why an anchor can't be found.
#derive(Eq, @debug.Debug)
pub(all) enum Broken {
  /// What it was on is no longer placed there.
  Path
  /// Its point is no number in the world.
  Point
  /// Another component is placed there now.
  Component
  /// The linked file of its part changed.
  Source
}

///|
/// Why, in words.
pub fn Broken::said(self : Broken) -> String {
  match self {
    Path => "its occurrence path no longer resolves"
    Point => "its world point is not finite"
    Component =>
      "the path now places a different component than the anchor was made on"
    Source =>
      "the linked source under it changed or could not be verified: update the link or re-attach the anchor"
  }
}

///|
/// The design's placements as they are now.
priv struct Places {
  root : Map[String, Json]
  setting : @joints.Setting
  links : @cables.Links
}

///|
/// With the `links` of the same design with its parts elsewhere, what they have read isn't read again.
fn Places::of(
  model : @build.Model,
  links? : @cables.Links,
) -> Places raise @timeline.Refused {
  let setting = model.joint_setting() catch { e => refuse(@timeline.said(e)) }
  let root = model.design.root() catch { e => refuse(@timeline.said(e)) }
  { root, setting, links: links.unwrap_or(@cables.Links::of(root)), }
}

///|
fn Places::part(self : Places, id : UInt64) -> @joints.Part? {
  self.setting.parts.iter().find_first(p => p.id == id)
}

///|
fn objects(root : Map[String, Json], key : String) -> Array[Map[String, Json]] {
  guard root.get(key) is Some(Array(list)) else { return [] }
  list.filter_map(item => if item is Object(o) { Some(o) } else { None })
}

///|
/// The component a path of occurrences leads to and its place in the world.
fn Places::along(
  self : Places,
  path : ArrayView[UInt64],
) -> (UInt64, @joints.Mat)? {
  guard path.last() is Some(leaf) else {
    return Some((0, @joints.Mat::identity()))
  }
  guard self.setting.path_world(path) is Some(world) &&
    self.part(leaf) is Some(part) else {
    return None
  }
  Some((part.component, world))
}

///|
/// Where an anchor's part is, or why it isn't known.
fn Places::frame(
  self : Places,
  anchor : @cables.RouteAnchor,
) -> Result[@joints.Mat, Broken] {
  guard self.along(anchor.path) is Some((component, world)) else {
    return Err(Path)
  }
  if component != anchor.component {
    return Err(Component)
  }
  let sources = self.links.sources(anchor.path)
  if sources.any(s => !s.is_known()) || sources != anchor.sources {
    return Err(Source)
  }
  Ok(world)
}

///|
/// Where an anchor's point is in the world.
fn Places::point(
  self : Places,
  anchor : @cables.RouteAnchor,
) -> Result[@values.Vec3, Broken] {
  self
  .frame(anchor)
  .bind(world => {
    let at = world.point(anchor.point)
    if at.is_finite() {
      Ok(at)
    } else {
      Err(Point)
    }
  })
}

///|
/// The points of all anchors.
fn Places::points(
  self : Places,
  anchors : Array[@cables.RouteAnchor],
) -> Array[@values.Vec3] raise @timeline.Refused {
  anchors.mapi((i, anchor) => {
    match self.point(anchor) {
      Ok(at) => at
      Err(broken) => refuse("anchor \{i + 1} is broken: \{broken.said()}")
    }
  })
}

///|
/// What an anchor is put on.
pub(all) enum Where {
  /// The occurrences down to the part, none for the design itself.
  Along(Array[UInt64])
  /// The name or the id of an occurrence, or of a component; `0` or `root` for the design.
  Named(String)
}

///|
/// The id of the one that a name means, if there is one.
fn only(
  kind : String,
  key : String,
  ids : Array[UInt64],
) -> UInt64? raise @timeline.Refused {
  if ids.length() > 1 {
    ids.sort()
    refuse(
      "ambiguous \{kind} `\{key}`; matching IDs: \{ids.map(id => id.to_string()).join(", ")}; use a numeric \{kind} ID",
    )
  }
  ids.get(0)
}

///|
fn id_of(o : Map[String, Json]) -> UInt64? {
  whole(o.get("id"))
}

///|
/// The ids of those called `key`.
fn named(list : Array[Map[String, Json]], key : String) -> Array[UInt64] {
  list.filter_map(o => {
    if o.get("name") is Some(String(name)) && name == key {
      id_of(o)
    } else {
      None
    }
  })
}

///|
/// The occurrence that a name or an id means.
fn Places::occurrence(
  self : Places,
  key : String,
) -> @joints.Part? raise @timeline.Refused {
  let parts = self.setting.parts
  let occurrences = objects(self.root, "occurrences")
  // An id is never taken for a name, even when what it means isn't placed.
  if occurrences.any(o => id_of(o) is Some(id) && id.to_string() == key) {
    guard parts.iter().find_first(p => p.id.to_string() == key) is Some(part) else {
      refuse("no active occurrence")
    }
    return Some(part)
  }
  let placed = named(occurrences, key).filter(id => parts.any(p => p.id == id))
  match only("occurrence", key, placed) {
    Some(id) => self.part(id)
    None => None
  }
}

///|
/// The one path that something is placed at: an anchor must not end up on another copy.
fn Places::path(
  self : Places,
  place : Where,
) -> Array[UInt64] raise @timeline.Refused {
  let key = match place {
    Along(path) => return path
    Named(key) => key
  }
  if key == "0" || key.to_lower() == "root" {
    return []
  }
  let (owner, leaf) = match self.occurrence(key) {
    Some(part) => (part.parent, [part.id])
    None => {
      let components = objects(self.root, "components")
      let ids = components.filter_map(id_of)
      let component = match ids.iter().find_first(id => id.to_string() == key) {
        Some(id) => id
        None =>
          match only("component", key, named(components, key)) {
            Some(id) => id
            None => {
              if self.root.get("name") is Some(String(name)) && name == key {
                return []
              }
              refuse("no occurrence `\{key}`")
            }
          }
      }
      (component, [])
    }
  }
  match self.ways_to(owner) {
    Some([path]) => [..path, ..leaf]
    Some([]) => refuse("the occurrence has no placement in the design")
    _ =>
      refuse(
        "the occurrence has multiple placements; give its full occurrence path in `occurrence`",
      )
  }
}

///|
/// The paths that place a component, two of them at most. `None` where there is no end to them.
fn Places::ways_to(self : Places, component : UInt64) -> Array[Array[UInt64]]? {
  let out = []
  let todo : Array[(UInt64, Array[UInt64])] = [(component, [])]
  let mut work = 0
  while todo.pop() is Some((at, path)) {
    if at == 0 {
      out.push(path)
      if out.length() == 2 {
        break
      }
      continue
    }
    if path.length() > 64 {
      return None
    }
    for part in self.setting.parts {
      if part.component == at {
        work += 1
        if work > 100000 || path.contains(part.id) {
          return None
        }
        todo.push((part.parent, [part.id, ..path]))
      }
    }
  }
  Some(out)
}
