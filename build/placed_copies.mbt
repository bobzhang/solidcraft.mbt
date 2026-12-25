// Copies of bodies picked where a placement shows them. Ported from `mirrored_placement`,
// `migrated_copy_placement`, `placement_shows`, `mirror_copy_frame`, `frame_in_own` and
// `prepare_pattern_body` of `crates/doc/src/eval.rs`, and `path_placement` of
// `crates/doc/src/assembly.rs`.
//
// The body is copied where that placement shows it. Its copies go into the body's component, or,
// when that or a component around it is placed more than once, into the innermost one on the way
// that is placed once, as all around it are: a copy further in would show at every placement.

///|
/// A body of a pattern or a mirror, and how its copies are made. `into` and `from` are `None` for
/// a body of the copying feature's own component.
priv struct Copied {
  body : Body
  /// The component its copies go into.
  component : UInt64
  /// From the copying feature's frame into the component's.
  into : Placement?
  /// The frame of the body's own geometry, in the copying feature's.
  from : Placement?
}

///|
/// A motion given in the copying feature's frame, as it takes the body's own geometry into the
/// component of its copies.
fn Copied::motion(self : Copied, by : Placement) -> Placement {
  match (self.into, self.from) {
    (Some(into), Some(from)) => into.times(by.times(from))
    _ => by
  }
}

///|
/// The occurrences `path` leads through from the root; `None` when it leads nowhere now.
fn Run::placed_path(self : Run, path : Array[UInt64]) -> Array[Occurrence]? {
  if path.length() > MAX_PLACEMENT_DEPTH + 1 {
    return None
  }
  let unplaced = self.unplaced_at(self.document.features.length())
  let out = []
  let mut c = 0UL
  for id in path {
    guard !unplaced.contains(id) &&
      self.document.occurrences
      .iter()
      .find_first(o => o.id == id && o.parent == c)
      is Some(o) else {
      return None
    }
    out.push(o)
    c = o.component
  }
  for o in out {
    self.document.looked.insert(o.component)
    self.read_at[o.id] = o.transform
  }
  Some(out)
}

///|
/// The component a path of occurrences leads to.
fn end_of(path : ArrayView[Occurrence]) -> UInt64 {
  match path {
    [.., last] => last.component
    [] => 0
  }
}

///|
/// The frame a path of occurrences leads to, in component `own`'s. What the path shares with
/// `own`'s first placement is left out, so that it changes nothing, not even by rounding.
fn Document::path_in(
  self : Document,
  own : UInt64,
  path : ArrayView[Occurrence],
) -> Placement? {
  self.looked.insert(own)
  let down = (path : ArrayView[Occurrence]) => {
    path.fold(init=Placement::identity(), (m, o) => m.times(o.transform))
  }
  guard self.first_path(own) is Some(above) else {
    return self
      .component_transform(own)
      .inverse()
      .map(back => back.times(down(path)))
  }
  let mut shared = 0
  while above.get(shared) is Some(a) &&
        path.get(shared) is Some(b) &&
        a.id == b.id {
    shared += 1
  }
  let to = down(path[shared:])
  if shared == above.length() {
    Some(to)
  } else {
    down(above[shared:]).inverse().map(back => back.times(to))
  }
}

///|
/// How many of a path's occurrences, from the outermost, are the only one of their component.
fn Document::placed_once(
  self : Document,
  path : ArrayView[Occurrence],
) -> Int32 {
  let mut n = 0
  while path.get(n) is Some(o) &&
        self.occurrences.iter().filter(x => x.component == o.component).count() ==
        1 {
    n += 1
  }
  n
}

///|
/// Whether a body stays in the component it was given, whatever its feature's: a copy of a placed
/// body, or one moved to another component.
fn Run::kept_in_component(self : Run, body : Body) -> Bool {
  body.changed.any(i => {
    self.document.features.get(i) is Some(g) &&
    (
      g.kind == "body_transfer" ||
      (
        g.id == body.feature &&
        g.component != body.component &&
        g.kind is ("pattern" | "mirror")
      )
    )
  })
}

///|
/// The path to a copy of a placed body whose component is another one than when it was picked,
/// because a component around it is placed more or less often now.
fn Run::path_to_copy(
  self : Run,
  body : Body,
  path : Array[Occurrence],
) -> Array[Occurrence]? {
  guard self.document.feature(body.feature) is Some(source) &&
    source.kind is ("pattern" | "mirror") else {
    return None
  }
  let picked = list_in(source.fields, "placements").map(ids_of)
  let owner = body.component
  let at = end_of(path)
  if owner != at && self.kept_in_component(body) {
    let unplaced = self.unplaced_at(self.document.features.length())
    let tail = []
    let mut c = owner
    while c != at && tail.length() <= MAX_PLACEMENT_DEPTH {
      let places = self.document.occurrences.filter(o => {
        o.component == c && !unplaced.contains(o.id)
      })
      guard places is [only] else { break }
      tail.push(only)
      c = only.parent
    }
    if c == at {
      tail.rev_in_place()
      return Some([..path, ..tail])
    }
  }
  let ids = path.map(o => o.id)
  if !picked.any(p => {
      !p.is_empty() &&
      p.length() >= ids.length() &&
      p[:ids.length()].to_owned() == ids
    }) {
    return None
  }
  let once = self.document.placed_once(path)
  if once < path.length() && end_of(path[:once]) == owner {
    Some(path[:once].to_owned())
  } else {
    None
  }
}

///|
fn ids_of(path : Json) -> Array[UInt64] {
  guard path is Array(ids) else { return [] }
  ids.filter_map(id => whole(Some(id)))
}

///|
/// The body `name` picked where `path` shows it, for a pattern or a mirror. `mine` keeps its
/// copies in its own component and frame, for a mirror that joins them to it.
/// `None` when the placement is gone: such a body is left out.
fn Run::placed_source(
  self : Run,
  f : Feature,
  name : String,
  path : Array[UInt64],
  mine : Bool,
) -> Copied? raise Failure {
  let document = self.document
  guard self.placed_path(path) is Some(path) else { return None }
  let at = end_of(path)
  // Another component's body can have the name too.
  let body = match
    self.bodies.iter().find_first(b => b.name == name && b.component == at) {
    Some(body) => body
    None => {
      guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
      self.bodies[i]
    }
  }
  let lost = "the placement `\{name}` was copied from no longer shows it"
  let path = if body.component == at {
    path
  } else {
    match self.path_to_copy(body, path) {
      Some(path) => path
      None => {
        // The names of a file inserted twice are those of its last insert.
        if document.feature(body.feature)
          is Some({ kind: "import" | "mesh_import", .. }) {
          raise NotCovered("a copy of a placed body of a file inserted twice")
        }
        raise Invalid(lost)
      }
    }
  }
  let singular = "the placement `\{name}` was copied from is singular"
  let into = path[:document.placed_once(path)]
  guard document.path_in(f.component, into) is Some(frame) &&
    document.path_in(f.component, path) is Some(placed) else {
    raise Invalid(singular)
  }
  let from = match document.offset(name) {
    Some(offset) if !self.kept_in_component(body) => placed.times(offset)
    _ => placed
  }
  guard (if mine { from } else { frame }).inverse() is Some(back) else {
    raise Invalid("the component holding `\{name}` has a singular placement")
  }
  Some({
    body,
    component: if mine {
      body.component
    } else {
      end_of(into)
    },
    into: Some(back),
    from: Some(from),
  })
}

///|
/// The body shown as `name` at a further placement of its component (`Drill (Hinge:2)`), and where
/// it stands there (`with_placed_copies`).
fn Run::shown_as(self : Run, name : String) -> (Body, Placement)? {
  let document = self.document
  if document.occurrences.is_empty() {
    return None
  }
  let names = WorldNames::new(document, self.bodies)
  for component, places in document.placements(Set([])) {
    for body in self.bodies {
      guard body.component == component else { continue }
      for place in places {
        let (path, at) = place
        if names.name(body.name, component, path) == name {
          let at = match document.offset(body.name) {
            Some(own) => at.times(own)
            None => at
          }
          return Some((body, at))
        }
      }
    }
  }
  None
}

///|
/// The bodies a pattern or a mirror copies, `None` for those that are left out, which is said.
fn Run::copied(
  self : Run,
  f : Feature,
  names : Array[String],
  mine~ : Bool = false,
  said~ : Bool = true,
) -> Array[Copied?] raise Failure {
  let paths = list_in(f.fields, "placements").map(ids_of)
  let missing = names.filter(name => self.find(name) is None)
  let suppressed = (name : String) => {
    self.document.features
    .iter()
    .take(self.at)
    .any(g => g.suppressed && g.body_names.iter().any(n => n.trim() == name))
  }
  let gone = missing.filter(name => mine || !suppressed(name))
  match gone {
    [] => ()
    [one] => raise Unknown("body `\{one}`")
    [one, ..] => {
      let shown = gone.iter().take(3).map(n => "`\{n}`").collect().join(", ")
      let more = if gone.length() > 3 {
        " (+\{gone.length() - 3} more)"
      } else {
        ""
      }
      raise Unknown("body `\{one}` (\{gone.length()} missing: \{shown}\{more})")
    }
  }
  let mut why : Failure? = None
  let left_out = []
  let out = names.mapi((i, name) => {
    let leave = (e : Failure) => {
      left_out.push(name)
      if why is None {
        why = Some(e)
      }
      None
    }
    if missing.contains(name) {
      return leave(Unknown("body `\{name}`"))
    }
    match paths.get(i) {
      Some(path) =>
        match self.placed_source(f, name, path, mine) {
          Some(copied) => Some(copied)
          None =>
            leave(
              Invalid(
                "the placement `\{name}` was copied from no longer shows it",
              ),
            )
        }
      None => {
        guard self.find(name) is Some(at) else { return None }
        let body = self.bodies[at]
        // A mirror saved without placements mirrors the body's own geometry into its component,
        // wherever the body stands.
        if body.component == f.component || f.kind == "mirror" {
          return Some({
            body,
            component: if mine {
              body.component
            } else {
              f.component
            },
            into: None,
            from: None,
          })
        }
        // In the body's own frame.
        let here = self.document.component_transform(f.component)
        let frame = self.world(body)
        guard (frame.inverse(), here.inverse()) is (Some(out), Some(back)) else {
          raise Invalid(
            "the component holding `\{name}` has a singular placement",
          )
        }
        Some({
          body,
          component: body.component,
          into: Some(out.times(here)),
          from: Some(back.times(frame)),
        })
      }
    }
  })
  if why is Some(e) && said {
    if left_out.length() == names.length() ||
      (f.kind == "mirror" && !missing.contains(left_out[0])) {
      raise e
    }
    let shown = left_out.iter().take(3).collect().join(", ")
    let more = if left_out.length() > 3 {
      " (+\{left_out.length() - 3} more)"
    } else {
      ""
    }
    self.notes.push(
      if f.kind == "mirror" {
        let list = left_out.map(n => "`\{n}`").join(", ")
        if left_out.length() == 1 {
          "\{list} is left out: the feature that makes it is suppressed"
        } else {
          "\{list} are left out: the features that make them are suppressed"
        }
      } else {
        "\{left_out.length()} of the bodies could not be copied and were left out: \{shown}\{more} (\{e.message()})"
      },
    )
  }
  out
}

///|
/// The frame of a body's own geometry in the frame of a feature's component; `None` when it is that.
fn Run::frame_in(self : Run, f : Feature, body : Body) -> Placement? {
  let frame = self.document.component_in(f.component, body.component)
  match self.document.offset(body.name) {
    Some(offset) if !self.kept_in_component(body) =>
      match frame {
        Some(frame) => Some(frame.times(offset))
        None => Some(offset)
      }
    _ => frame
  }
}

///|
/// Whether the occurrences that bodies were copied at stand now where they did then.
fn Run::copied_where_placed(self : Run) -> Bool {
  if self.read_at.is_empty() {
    return true
  }
  let mut same = 0
  for o in self.document.occurrences {
    if self.read_at.get(o.id) is Some(at) {
      guard o.transform == at else { return false }
      same += 1
    }
  }
  same == self.read_at.length()
}

///|
/// Puts the occurrences of the design where `run` has them now; those it took away go.
fn Run::stand_as(self : Run, run : Run) -> Unit {
  let now = Map([])
  for o in run.document.occurrences {
    now[o.id] = o.transform
  }
  let occurrences = self.document.occurrences
  occurrences.retain(o => now.contains(o.id))
  for i, o in occurrences {
    if now.get(o.id) is Some(transform) {
      occurrences[i] = { ..o, transform, }
    }
  }
}
