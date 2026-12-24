// An edge whose saved name tells a piece of a face by the faces around it, when those are others
// now: `resuffixed_edge` of `crates/doc/src/name_lookup.rs`, with `qualifier_status` of `crates/doc/src/history_names.rs`.

///|
/// How a saved qualifier (`stem#[a, b, …]`) compares with the faces around a face now.
priv struct QualifierStatus {
  /// How many of the faces listed are still around it.
  matched : Int32
  /// Whether the edge's other face was listed.
  lists_other : Bool
  /// Those no longer around it.
  missing : Array[String]
}

///|
/// Whether a face's name tells it by the faces around it.
fn has_qualifier(name : String) -> Bool {
  !split_piece(instance_suffix(name).0).1.is_empty()
}

///|
/// Whether only faces named by their place in a list tell the face apart.
fn told_by_index_only(name : String) -> Bool {
  let around = split_piece(name).1
  !around.is_empty() && around.all(a => named_by_index(strip_piece(a)))
}

///|
/// `qualifier_status`.
fn EdgeTable::qualifier_status(
  self : EdgeTable,
  index : Int32,
  name : String,
  other : String,
) -> QualifierStatus? {
  guard self.faces.get(index) is Some(face) &&
    self.bounds.get(index) is Some(bounds) else {
    return None
  }
  let (core, at) = instance_suffix(face_written_now(name))
  let (current, here) = instance_suffix(face_written_now(face.name))
  if at != here || !core.has_suffix("]") {
    return None
  }
  let (stem, around, _) = split_piece(core)
  if around.is_empty() || strip_piece(current) != strip_piece(stem) {
    return None
  }
  let other = strip_piece(instance_suffix(face_written_now(other)).0)
  let mut matched : Int32 = 0
  let mut lists_other = false
  let missing = []
  for f in around {
    if strip_piece(instance_suffix(f).0) == other {
      lists_other = true
    }
    let kept = bounds.contains("\{f}\{at}") ||
      bounds.contains(f) ||
      bounds
      .iter()
      .any(bound => {
        let (bound, on) = instance_suffix(bound)
        (on == at || on == "") && rounds_the_edge(bound, current, f)
      })
    if kept {
      matched += 1
    } else {
      missing.push(f)
    }
  }
  Some({ matched, lists_other, missing, })
}

///|
/// The one face a qualified name still tells after some of the faces around it changed
/// (`unique_resuffixed_on_body`).
fn EdgeTable::unique_resuffixed(self : EdgeTable, name : String) -> Int32? {
  if !name.contains("#[") {
    return None
  }
  let stems = []
  for face in 0..<self.faces.length() {
    match self.level(face, name) {
      Some(Stem) => stems.push(face)
      Some(level) if level.exactly() => return None
      _ => ()
    }
  }
  let mut found = None
  for face in stems {
    guard self.overlap(face, name, stems.length() > 1) is Some((matched, total)) &&
      matched > 0 else {
      continue
    }
    if found is Some(_) {
      return None
    }
    found = Some((face, matched, total))
  }
  match found {
    Some((face, matched, total)) if matched * 2 >= total => Some(face)
    _ => None
  }
}

///|
/// Which faces are beside one whose place in a list once told its neighbours apart.
fn EdgeTable::beside_index_named(self : EdgeTable) -> Array[Bool] {
  let by_index = self.faces.map(n => {
    !qualifies_neighbours(strip_piece(n.name), n)
  })
  let beside = Array::make(self.faces.length(), false)
  for sides in self.sides {
    for p in sides {
      if p >= 0 &&
        p < beside.length() &&
        sides.any(q => q != p && by_index.get(q) == Some(true)) {
        beside[p] = true
      }
    }
  }
  beside
}

///|
/// Whether a wall that older builds left in pieces is one round wall now, its saved name but for
/// the pieces.
fn EdgeTable::whole_round(
  self : EdgeTable,
  index : Int32,
  name : String,
) -> Bool {
  guard self.faces.get(index) is Some(face) && face.verified else {
    return false
  }
  // The copies stay, wherever a piece was told apart between them.
  let mut rest = face_written_now(name)
  let mut copies = ""
  while true {
    let (core, at) = instance_suffix(rest)
    copies = at + copies
    rest = core
    guard parent_piece(core) is Some(stem) else { break }
    rest = stem
  }
  let stem = rest + copies
  stem == face_written_now(face.name) &&
  self.with_stem(stem) == [index] &&
  self.brep.faces.get(index) is Some({ surface: Cylinder(..) | Cone(..), .. })
}

///|
/// The edge a name (without its number) meant when a face of it is told by the faces around it
/// and those are others now. `may_move`: take the only one even where the pick isn't on it.
fn EdgeTable::resuffixed(
  self : EdgeTable,
  ways : Array[(String, String)],
  near : @values.Vec3,
  may_move : Bool,
) -> Lookup {
  if !ways.any(way => has_qualifier(way.0) || has_qualifier(way.1)) {
    return Gone
  }
  let beside = self.beside_index_named()
  let unique : Map[String, Int32?] = Map([])
  let counts : Map[String, Int32] = Map([])
  for face in self.faces {
    let (core, at) = instance_suffix(face_written_now(face.name))
    let key = "\{strip_piece(core)}\n\{at}"
    counts[key] = counts.get(key).unwrap_or(0) + 1
  }
  for way in ways {
    for part in [way.0, way.1] {
      if has_qualifier(part) && !unique.contains(part) {
        unique[part] = self.unique_resuffixed(part)
      }
    }
  }
  // A face whole again where this edge wasn't split.
  let whole = (status : QualifierStatus, x : String, other : String) => {
    if told_by_index_only(x) || status.missing.any(is_piece_role) {
      return None
    }
    if status.lists_other && status.matched > 0 {
      return Some(true)
    }
    guard maker_number(x) is Some(own) && maker_number(other) is Some(later) else {
      return None
    }
    if later > own &&
      !status.missing.is_empty() &&
      status.missing.all(m => maker_number(m) is Some(k) && k < later) {
      Some(status.matched > 0)
    } else {
      None
    }
  }
  // How a face answers to a name beside `other`: whether by a qualifier that isn't its own, and
  // whether the faces around it bear that out even where the edge moved.
  let side = (f : Int32, x : String, other : String) => {
    guard self.level(f, x) is Some(level) else {
      return if has_qualifier(x) && self.whole_round(f, x) {
        Some((true, false))
      } else {
        None
      }
    }
    guard self.faces.get(f) is Some({ name: own, .. }) else { return None }
    if level.exactly() {
      return Some(
        (level is Piece && has_qualifier(x) && !descends(own, x), true),
      )
    }
    if !(level is Stem) || !has_qualifier(x) {
      return None
    }
    let (core, at) = instance_suffix(face_written_now(own))
    let status = self.qualifier_status(f, x, other)
    let overlap = status is Some(s) &&
      s.matched > 0 &&
      !s.missing.any(is_piece_role)
    if counts.get("\{strip_piece(core)}\n\{at}") is Some(n) && n > 1 {
      return Some((true, overlap))
    }
    if has_qualifier(own) || unique.get(x) == Some(Some(f)) {
      return Some((true, overlap))
    }
    if told_by_index_only(x) && beside.get(f) == Some(true) {
      return Some((true, false))
    }
    match status {
      Some(s) if whole(s, x, other) is Some(supported) =>
        Some((true, supported))
      _ => if self.whole_round(f, x) { Some((true, false)) } else { None }
    }
  }
  let cands : Array[(Int32, Bool)] = []
  for i, sides in self.sides {
    guard sides is [a, b] else { continue }
    let mut matched : Bool? = None
    for way in ways {
      let (x, y) = way
      for pair in [(a, b), (b, a)] {
        if side(pair.0, x, y) is Some((sx, cx)) &&
          side(pair.1, y, x) is Some((sy, cy)) &&
          (sx || sy) {
          matched = Some(matched == Some(true) || (cx && cy))
        }
      }
    }
    if matched is Some(supported) {
      cands.push((i, supported))
    }
  }
  let reach = self.reach()
  match cands.filter(c => self.distance(c.0, near) <= reach) {
    [] => ()
    [(edge, _)] =>
      return One({ edge, point: near, verified: false, on_point: true, })
    _ => return Gone
  }
  if may_move && cands is [(edge, true)] {
    // The app names some strips of chamfers that meet otherwise: with the pick on another edge
    // that may be the one meant.
    if ways.any(way => {
        (has_qualifier(way.0) && way.0.contains(":blend(")) ||
        (has_qualifier(way.1) && way.1.contains(":blend("))
      }) &&
      self.through(near) is Some(_) {
      return Unsure
    }
    let verified = self.sides[edge].all(f => {
        self.faces.get(f) is Some(n) && n.verified
      }) &&
      strip_edge_number(self.names[edge]) == self.names[edge]
    return One({ edge, point: self.middle(edge), verified, on_point: false, })
  }
  Gone
}

///|
/// The number of the feature that made a face.
fn maker_number(name : String) -> UInt64? {
  match made_by(name) {
    Some(id) => plain_number(id, 0xFFFFFFFFFFFFFFFFUL)
    None => None
  }
}
