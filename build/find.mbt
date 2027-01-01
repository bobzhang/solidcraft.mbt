// Which edge of a body a saved edge name means today, and when it means none, so that a
// feature refuses as SolidCraft does. Ported from `crates/doc/src/name_lookup.rs`
// (`locate_edge`, `retied_piece`, `renamed_edge`, `recover_split_edge`, `successor_edge`),
// `matches_read` of `crates/doc/src/history_names.rs` and `blend_edges_on`,
// `replaced_blend_edge`, `off_the_ends` and `named_body` of `crates/doc/src/eval.rs`.
//
// Of the lookups that only read names of older builds most are not here: where one of them might
// find an edge, the answer is `NotCovered`, not that the edge is gone.

///|
/// How well a saved face name names a face, worst first.
#derive(Eq, Compare)
priv enum Level {
  /// A face of the same stem.
  Stem
  /// A piece of the named face, or the piece told apart by the faces around it.
  Piece
  /// One of the faces merged into this one.
  Alias
  /// The very name.
  Exact
}

///|
fn Level::exactly(self : Level) -> Bool {
  self is (Exact | Piece)
}

///|
/// A body's edges, as names are looked up on them.
priv struct EdgeTable {
  brep : @brep.Brep
  faces : Array[FaceName]
  names : Array[String]
  /// The faces each edge separates, each once.
  sides : Array[Array[Int32]]
  /// The stems of the faces around each face that may tell it apart.
  bounds : Array[Set[String]]
  size : Double
  makers : Makers
}

///|
priv struct EdgeHit {
  edge : Int32
  point : @values.Vec3
  verified : Bool
  on_point : Bool
}

///|
/// What a saved name finds on a body.
priv enum Lookup {
  One(EdgeHit)
  /// The pieces the named edge is in now, end to end.
  Pieces(Array[EdgeHit])
  Gone
  /// An older name that SolidCraft may still read.
  Unsure
}

///|
fn EdgeTable::of(
  shape : Shape,
  makers~ : Makers = Makers::none(),
) -> EdgeTable? {
  guard shape.brep is Some(brep) else { return None }
  let faces = shape.faces
  Some({
    brep,
    faces,
    names: edge_names(brep, faces),
    sides: brep.edges.map(used_faces),
    bounds: bounds_of(brep.faces.length(), faces, adjacent_faces(brep)),
    size: exact_size(brep),
    makers: { ..makers, sheets: makers.sheets || shape.metal is Some(_), },
  })
}

///|
/// The stems of the faces around each of `count` faces that may tell it apart.
fn bounds_of(
  count : Int32,
  faces : Array[FaceName],
  adjacent : Array[(Int32, Int32)],
) -> Array[Set[String]] {
  let bounds : Array[Set[String]] = Array::makei(count, _ => Set([]))
  for pair in adjacent {
    let (a, b) = pair
    guard faces.get(a) is Some(na) && faces.get(b) is Some(nb) else { continue }
    let sa = strip_piece(na.name)
    let sb = strip_piece(nb.name)
    if a == b || sa == sb {
      continue
    }
    if bounds.get(a) is Some(around) && qualifies_neighbours(sb, nb) {
      around.insert(sb)
    }
    if bounds.get(b) is Some(around) && qualifies_neighbours(sa, na) {
      around.insert(sa)
    }
  }
  bounds
}

///|
/// How far from an edge a picked point may lie and still be on it (`pick_reach`).
fn EdgeTable::reach(self : EdgeTable) -> Double {
  fmax(self.size * 2.0e-3, 1.0e-3)
}

///|
/// The number of the edge among those between its faces, taken off (`strip_edge_number`).
fn strip_edge_number(name : String) -> String {
  match name.rev_split_once("~") {
    Some((stem, k)) if all_digits(k) => stem.to_owned()
    _ => name
  }
}

///|
/// The feature that made a face, by its name.
fn made_by(name : String) -> String? {
  guard name.strip_prefix("F") is Some(rest) &&
    rest.split_once(":") is Some((id, role)) &&
    all_digits(id) &&
    !role.has_prefix("face:") else {
    return None
  }
  Some(id.to_owned())
}

///|
/// The two faces of the edge a blend's face replaced: `F4:blend(A|B)`.
fn blend_sides(name : String) -> (String, String)? {
  let (core, _) = instance_suffix(name)
  guard core.find(":blend(") is Some(at) else { return None }
  let feature = core[:at]
  let feature = match feature.rev_find("(") {
    Some(k) => feature[k + 1:]
    None => feature
  }
  guard feature.strip_prefix("F") is Some(id) && all_digits(id) else {
    return None
  }
  let edge = core[at + 7:].to_owned()
  let mut depth = 0
  let mut bar = None
  for i in 0..<edge.length() {
    match edge[i] {
      '(' | '[' => depth += 1
      ']' => depth -= 1
      ')' => {
        if depth == 0 {
          guard bar is Some(k) else { return None }
          return Some((edge[:k].to_owned(), edge[k + 1:i].to_owned()))
        }
        depth -= 1
      }
      '|' => if depth == 0 && bar is None { bar = Some(i) }
      _ => ()
    }
  }
  None
}

///|
/// Whether `bound` is a blend of the edge between the faces `here` and `face`.
fn rounds_the_edge(bound : String, here : String, face : String) -> Bool {
  let here = strip_piece(here)
  let face = strip_piece(face)
  guard blend_sides(bound) is Some((a, b)) else { return false }
  let a = strip_piece(a)
  let b = strip_piece(b)
  (a == here && b == face) || (a == face && b == here)
}

///|
/// How the saved name `name` names face `index` (`matches`).
fn EdgeTable::level(self : EdgeTable, index : Int32, name : String) -> Level? {
  guard self.faces.get(index) is Some(face) else { return None }
  let current = face.name
  if current == name {
    return Some(Exact)
  }
  if face.synonyms.contains(name) {
    // A piece's name of before Split Face named its pieces is the one with its own stem.
    return Some(
      if strip_piece(current) == current || former_name(face) == Some(name) {
        Exact
      } else {
        Piece
      },
    )
  }
  if face.same_band(name, self.faces) {
    return Some(Exact)
  }
  if face.aliases.contains(name) {
    return Some(Alias)
  }
  let (name, at) = instance_suffix(name)
  let (current, here) = instance_suffix(current)
  if at != here {
    return None
  }
  if descends(current, name) {
    return Some(Piece)
  }
  let bounds = self.bounds.get(index).unwrap_or(Set([]))
  let (stem, around, _) = split_piece(name)
  let own = split_piece(current).1.filter(is_piece_role)
  if stem != name &&
    (
      parent_piece(current) == Some(stem) ||
      (current == stem && !around.is_empty() && name.has_suffix("]"))
    ) &&
    around.all(f => {
      bounds.contains(f) ||
      own.contains(f) ||
      bounds.iter().any(bound => rounds_the_edge(bound, current, f))
    }) {
    return Some(Piece)
  }
  if strip_piece(current) == strip_piece(name) {
    Some(Stem)
  } else {
    None
  }
}

///|
/// The ways an edge name reads as two face names (a face's own may hold `|`).
fn ways_to_split(wanted : String) -> Array[(String, String)] {
  let out = []
  for i in 0..<wanted.length() {
    if wanted[i] == '|' {
      out.push((wanted[:i].to_owned(), wanted[i + 1:].to_owned()))
    }
  }
  out
}

///|
/// How well a name read by `ways_to_split` names the edge between two faces.
fn EdgeTable::between(
  self : EdgeTable,
  ways : Array[(String, String)],
  a : Int32,
  b : Int32,
) -> Level? {
  let mut best : Level? = None
  for way in ways {
    for pair in [(a, b), (b, a)] {
      if self.level(pair.0, way.0) is Some(x) &&
        self.level(pair.1, way.1) is Some(y) {
        let weaker = if x < y { x } else { y }
        if !(best is Some(level) && level >= weaker) {
          best = Some(weaker)
        }
      }
    }
  }
  best
}

///|
fn EdgeTable::distance(
  self : EdgeTable,
  edge : Int32,
  p : @values.Vec3,
) -> Double {
  match self.brep.edges.get(edge) {
    Some(edge) => edge_distance(edge, p)
    None => @double.infinity
  }
}

///|
/// The middle of an edge, by its curve's parameter.
fn EdgeTable::middle(self : EdgeTable, edge : Int32) -> @values.Vec3 {
  guard self.brep.edges.get(edge) is Some(edge) else {
    return @values.vec3_zero
  }
  let (a, b) = edge.interval
  curve_point(edge, a + (b - a) * 0.5)
}

///|
fn EdgeTable::ends(self : EdgeTable, edge : Int32) -> Array[@values.Vec3] {
  guard self.brep.edges.get(edge) is Some(edge) else { return [] }
  [edge.vertices.0, edge.vertices.1].filter_map(v => {
    self.brep.vertices.get(v).map(v => v.point)
  })
}

///|
/// The edge through `p`, clear of its ends (`exact_edge_through`).
fn EdgeTable::through(self : EdgeTable, p : @values.Vec3) -> Int32? {
  let reach = self.reach()
  let mut best = None
  for i in 0..<self.brep.edges.length() {
    // A seam is no edge to pick.
    guard self.sides[i].length() > 1 else { continue }
    let d = self.distance(i, p)
    if d <= reach && !(best is Some((other, _)) && other <= d) {
      best = Some((d, i))
    }
  }
  guard best is Some((_, i)) else { return None }
  if self.ends(i).all(v => (v - p).len() > reach) {
    Some(i)
  } else {
    None
  }
}

///|
/// Whether a name may be one only older builds gave, or one that numbers what nothing else
/// tells apart: SolidCraft has more ways to find those.
fn needs_more(name : String) -> Bool {
  // Those of before format 14, marked `?`, find nothing.
  !name.has_prefix("?") &&
  (
    name.contains("#") ||
    name.contains(":face:") ||
    name.contains(":blend:") ||
    name.contains(":inner:") ||
    !name.has_prefix("F")
  )
}

///|
/// Whether the name is of the edge between two pieces of a face that is in one piece here:
/// `A#[B]|A#[C]`.
fn EdgeTable::between_joined(self : EdgeTable, name : String) -> Bool {
  ways_to_split(name).any(way => {
    let stem = strip_piece(way.0)
    stem != way.0 &&
    way.1 != stem &&
    strip_piece(way.1) == stem &&
    way.0.has_suffix("]") &&
    way.1.has_suffix("]") &&
    self.faces.filter(f => strip_piece(f.name) == stem) is [face] &&
    face.verified
  })
}

///|
/// The edge the saved name means, where the pick `near` was made (`locate_projected_edge`).
/// `Gone` only when nothing SolidCraft tries finds it.
fn EdgeTable::locate(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup {
  if self.of_part_edge(name, near) is Some(found) {
    return found
  }
  let found = self.of_other_number(name, near, self.locate_by_name(name, near))
  if found is One(hit) {
    say_of_whole("edge", name, self.sides[hit.edge].map(f => self.faces[f]))
  }
  found
}

///|
/// Whether a sheet's face or edge called `name` may have been another one up to version 21: the name
/// has a number or is of a wall past a rip, or is one that a face with another name now had.
fn EdgeTable::may_mean_another(self : EdgeTable, name : String) -> Bool {
  name.contains("#") ||
  name.contains("~") ||
  name.contains(":face:") ||
  name.contains(":past") ||
  self.faces.any(face => self.makers.may_have_been(face, name)) ||
  ways_to_split(name).any(way => {
    self.faces.any(face => {
      self.makers.may_have_been(face, way.0) ||
      self.makers.may_have_been(face, way.1)
    })
  })
}

///|
/// What `found` is of a sheet's edge by a name with a number, which up to version 21 was often
/// another one: a pick that lies on another edge than the named one tells which it was.
fn EdgeTable::of_other_number(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
  found : Lookup,
) -> Lookup {
  guard self.makers.sheets && found is One(hit) && self.may_mean_another(name) else {
    return found
  }
  let own = self.names[hit.edge] == name
  let same = fmax(self.size * 1.0e-6, 1.0e-6)
  let off = self.distance(hit.edge, near)
  guard off > same else { return found }
  let far = Array::makei(self.names.length(), i => self.distance(i, near))
  let least = far.fold(init=@double.infinity, fmin)
  if own && hit.verified {
    // SolidCraft goes by the name, but the wall past a rip with this number was another one
    if name.contains(":past") && least <= same {
      say_of_pick("edge", name)
    }
    return found
  }
  guard least <= fmin(on_reach(self.size), off / 4.0) else {
    return if own {
      found
    } else {
      One({ ..hit, point: self.middle(hit.edge), on_point: false, })
    }
  }
  let there = [ for i, d in far if d <= 4.0 * least + same => i ]
  guard there is [edge] else { return Unsure }
  say_of_pick("edge", name)
  One({ edge, point: near, verified: false, on_point: true, })
}

///|
/// The same for a name whose pick isn't known, or as far as the name goes.
fn EdgeTable::locate_by_name(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup {
  let found = self.of_former_band(
    name,
    near,
    match self.locate_one(name, near) {
      Gone | Unsure as lost => self.formerly(name, near).unwrap_or(lost)
      found => found
    },
  )
  // A piece of a band told by a numbered band beside it: SolidCraft may number those otherwise, and a
  // pick right on another edge of theirs contradicts the name.
  if found is One(hit) &&
    !hit.on_point &&
    self.names[hit.edge] != name &&
    name.contains(":blend(") &&
    beside_numbered(name) &&
    self.through(near) is Some(other) &&
    self.sides[other].any(f => self.faces[f].name.contains(":blend(")) {
    return Unsure
  }
  // Its number, or that of an edge its faces are made from, is another one than the name's; or
  // the pieces are named otherwise, and the pick is on another edge.
  if found is One(hit) &&
    self.names[hit.edge] != name &&
    !self.named_outright(hit.edge, name) &&
    (
      (
        name.contains("~") &&
        (
          order_out(self.names[hit.edge], false) == order_out(name, false) ||
          (
            !hit.on_point &&
            self.through(near) is Some(other) &&
            other != hit.edge
          )
        )
      ) ||
      (
        self.renamed_side(hit.edge) &&
        self.sides[hit.edge] is [a, b] &&
        was_called(name, self.faces[a], self.faces[b]) &&
        !self.alone_called(hit.edge, name)
      )
    ) {
    say_of_pick("edge", name)
  }
  found
}

///|
/// Whether `name` tells a piece by a face with a number: `#[F4:blend(F3:face:0~4)]`.
fn beside_numbered(name : String) -> Bool {
  name
  .split("#[")
  .drop(1)
  .any(rest => rest.split_once("]").map_or(rest, x => x.0).contains("~"))
}

///|
/// Whether the faces beside the edge are the very ones named, and nothing but they tells it.
fn EdgeTable::named_outright(
  self : EdgeTable,
  edge : Int32,
  name : String,
) -> Bool {
  strip_edge_number(name) == name &&
  strip_edge_number(self.names[edge]) == self.names[edge] &&
  self.sides[edge] is [a, b] &&
  self.between(ways_to_split(name), a, b) is Some(Exact)
}

///|
fn EdgeTable::locate_one(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup {
  let now = self.by_number(edge_written_now(name))
  if self.numbered(now, near) is Some(found) {
    return found
  }
  let found = self.locate_named(now, near)
  if found is (One(_) | Pieces(_)) {
    return found
  }
  if self.whole_now(now, near) is Some(hit) {
    return One(hit)
  }
  if now != name {
    return Unsure
  }
  // A step it names made a face without a name of its own here, which may be the one.
  if self.faces.any(face => {
      face.name.split_once(":face:") is Some((maker, _)) &&
      maker.has_prefix("F") &&
      !self.makers.nameless.contains(maker.to_owned()) &&
      name.contains("\{maker}:")
    }) {
    return Unsure
  }
  if self.between_joined(name) || self.lost_piece(name, near) {
    Gone
  } else {
    found
  }
}

///|
/// The faces of an edge's name, each without its piece number (`numbered_edge_whole_faces`);
/// `None` when none has one.
fn whole_faces(name : String) -> Array[String]? {
  let mut numbered = false
  let out = []
  for part in name.split("|") {
    let part = part.to_owned()
    match part.rev_split_once("#") {
      Some((stem, number)) if !stem.is_empty() &&
        strip_piece(stem.to_owned()) == stem.to_owned() &&
        all_digits(number) &&
        !number.has_prefix("0") => {
        numbered = true
        out.push(stem.to_owned())
      }
      _ => out.push(part)
    }
  }
  if numbered {
    Some(out)
  } else {
    None
  }
}

///|
/// The faces that are the named one or pieces of it (`faces_with_stem`).
fn EdgeTable::with_stem(self : EdgeTable, name : String) -> Array[Int32] {
  let stem = strip_piece(name)
  let out = []
  for i, face in self.faces {
    if strip_piece(face.name) == stem ||
      face.synonyms.any(n => strip_piece(n) == stem) ||
      face.aliases.any(n => strip_piece(n) == stem) {
      out.push(i)
    }
  }
  out
}

///|
/// The edge between faces that were in numbered pieces once and are whole now
/// (`recover_numbered_projected_edge`).
fn EdgeTable::whole_now(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> EdgeHit? {
  guard near.is_finite() && whole_faces(name) is Some(whole) else {
    return None
  }
  if whole.all(face => self.with_stem(face).length() == 1) &&
    self.locate_named(whole.join("|"), near) is One(hit) &&
    hit.verified &&
    hit.on_point &&
    self.distance(hit.edge, near) <= self.reach() {
    return Some(hit)
  }
  guard whole is [left, right] &&
    self.with_stem(left) is [a] &&
    self.with_stem(right) is [b] &&
    self.faces[a].verified &&
    self.faces[b].verified &&
    self.faces[a].name == left &&
    self.faces[b].name == right else {
    return None
  }
  let reach = fmax(self.brep.tolerance, 1.0e-8)
  let mut found = None
  for i, sides in self.sides {
    if sides is [p, q] &&
      ((p == a && q == b) || (p == b && q == a)) &&
      self.distance(i, near) <= reach {
      if found is Some(_) {
        return None
      }
      found = Some(i)
    }
  }
  found.map(edge => {
    ({ edge, point: near, verified: false, on_point: true, } : EdgeHit)
  })
}

///|
/// Whether a name with one numbered piece is certainly lost: none of the ways SolidCraft reads
/// such names finds an edge. The two halves of an old cylinder's rim, the pieces of a face made
/// by another step than its neighbour, and a pick inside an edge may still be found.
fn EdgeTable::lost_piece(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Bool {
  guard name.split("|").map(p => p.to_owned()).to_array() is [a, b] &&
    whole_faces(name) is Some([wa, wb]) &&
    (wa == a) != (wb == b) &&
    strip_edge_number(name) == name &&
    !name.contains(":face:") &&
    !name.contains(":blend") &&
    !name.contains(":inner") &&
    !name.contains("?") &&
    !name.contains("@") else {
    return false
  }
  let (piece, other) = if wa == a { (b, a) } else { (a, b) }
  let round = self
    .with_stem(piece)
    .any(f => {
      !(self.brep.faces.get(f)
      is Some({ surface: Plane(..) | PlaneThrough(..) | Cone(..), .. }))
    })
  made_by(piece) is Some(maker) &&
  made_by(other) == Some(maker) &&
  !round &&
  !Array::makei(self.faces.length(), f => f).any(f => {
    self.level(f, piece) is Some(level) && level.exactly()
  }) &&
  self.through(near) is None
}

///|
/// `locate_edge`.
fn EdgeTable::locate_named(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup {
  let hit = (i : Int32) => {
    let on = self.distance(i, near) < self.reach()
    {
      edge: i,
      point: if on {
        near
      } else {
        self.middle(i)
      },
      verified: self.sides[i].all(f => {
        self.faces.get(f) is Some(n) && n.verified
      }) &&
      strip_edge_number(self.names[i]) == self.names[i],
      on_point: on,
    }
  }
  if self.names.search(name) is Some(i) {
    if self.picked_otherwise(i, name, near) is Some(found) {
      return found
    }
    return One(hit(i))
  }
  let wanted = strip_edge_number(name)
  let numbered = wanted != name
  let ways = ways_to_split(wanted)
  let mut best : Level? = None
  let cands = []
  let mut loose = false
  for i, sides in self.sides {
    guard sides is [a, b] && self.between(ways, a, b) is Some(level) else {
      continue
    }
    if !level.exactly() {
      loose = true
      continue
    }
    if best is Some(b) && b > level {
      continue
    }
    if best != Some(level) {
      cands.clear()
    }
    best = Some(level)
    cands.push(i)
  }
  if cands is [i] {
    if self.renamed_side(i) &&
      self.picked_otherwise(i, name, near) is Some(found) {
      return found
    }
    let found = hit(i)
    if !numbered || found.on_point {
      return One(found)
    }
  }
  let resuffixed = if cands.is_empty() && loose {
    self.resuffixed(ways, near, !numbered)
  } else if cands.is_empty() {
    match self.renamed(ways, near) {
      One(hit) if !name.contains(":face:") => One(hit)
      Gone => self.resuffixed(ways, near, false)
      _ => Gone
    }
  } else if cands.length() > 1 {
    self.resuffixed(ways, near, false)
  } else {
    Gone
  }
  if !(resuffixed is Gone) {
    return resuffixed
  }
  if needs_more(name) {
    return Unsure
  }
  if numbered {
    // Of several between its faces, the one the pick lies on.
    if cands.length() > 1 &&
      self.through(near) is Some(i) &&
      cands.contains(i) &&
      strip_edge_number(self.names[i]) == wanted {
      return One({ edge: i, point: near, verified: false, on_point: true, })
    }
    // A face split since makes the number say nothing.
    let pieces = cands.any(i => {
      self.sides[i].any(f => self.faces[f].name.contains("#"))
    })
    return if pieces { Unsure } else { Gone }
  }
  if cands.is_empty() {
    if !loose {
      match self.renamed(ways, near) {
        Gone => ()
        found => return found
      }
    }
    return if self.past_strip(ways, near) { Unsure } else { Gone }
  }
  match self.pieces(ways, near) {
    [] => if self.past_strip(ways, near) { Unsure } else { Gone }
    pieces => Pieces(pieces)
  }
}

///|
/// The edge under the pick, of the face the name still finds, when no face answers to its
/// other name (`renamed_edge`).
fn EdgeTable::renamed(
  self : EdgeTable,
  ways : Array[(String, String)],
  near : @values.Vec3,
) -> Lookup {
  let count = self.faces.length()
  let kept : Array[(Int32, String, String)] = []
  for way in ways {
    for pair in [(way.0, way.1), (way.1, way.0)] {
      let (x, y) = pair
      let hits = Array::makei(count, f => f).filter(f => {
        self.level(f, x) is Some(level) && level.exactly()
      })
      guard hits is [face] && !kept.any(k => k.0 == face) else { continue }
      guard made_by(y) is Some(id) &&
        self.faces.any(n => made_by(n.name) == Some(id)) &&
        Array::makei(count, f => f).all(f => {
          match self.level(f, y) {
            None => true
            // A side of a revolve may have been named otherwise once.
            Some(level) =>
              self.makers.revolves is Some(revolves) &&
              revolves.contains(id) &&
              !level.exactly()
          }
        }) else {
        continue
      }
      kept.push((face, id, y))
    }
  }
  guard kept is [(face, id, lost)] && self.through(near) is Some(edge) else {
    return Gone
  }
  let sides = self.sides[edge]
  guard sides.contains(face) else { return Gone }
  let same_feature = sides.any(f => {
    f != face && self.faces.get(f) is Some(n) && made_by(n.name) == Some(id)
  })
  // The sides of a revolve were named otherwise once.
  if same_feature {
    guard self.makers.revolves is Some(revolves) else { return Unsure }
    let moved = revolves.contains(id) &&
      (
        has_qualifier(lost) ||
        sides.any(f => {
          f != face && self.faces.get(f) is Some(n) && n.name.contains(":side:")
        })
      )
    if !moved {
      return Gone
    }
  }
  One({ edge, point: near, verified: false, on_point: true, })
}

///|
/// Whether the pick lies on an edge of one of the name's faces beside a flat face that may
/// once have been part of the other (`recover_edge_past_coplanar_strip`).
fn EdgeTable::past_strip(
  self : EdgeTable,
  ways : Array[(String, String)],
  near : @values.Vec3,
) -> Bool {
  guard self.through(near) is Some(edge) && self.sides[edge] is [a, b] else {
    return false
  }
  let flat = (f : Int32) => {
    self.brep.faces.get(f)
    is Some({ surface: Plane(..) | PlaneThrough(..), .. })
  }
  let answers = (f : Int32, x : String) => {
    self.level(f, x) is Some(level) && level.exactly()
  }
  let maker = (f : Int32) => self.faces.get(f).map(n => made_by(n.name))
  ways.any(way => {
    [(way.0, way.1), (way.1, way.0)].any(names => {
      [(a, b), (b, a)].any(pair => {
        let (strip, beyond) = pair
        answers(beyond, names.1) &&
        flat(strip) &&
        maker(strip) == Some(made_by(names.1)) &&
        !answers(strip, names.0) &&
        Array::makei(self.faces.length(), f => f).any(f => {
          answers(f, names.0) && flat(f)
        })
      })
    })
  })
}

///|
/// The pieces a whole edge is in now, when they join end to end and are all there is
/// between its faces (`recover_split_edge`); empty when they don't.
fn EdgeTable::pieces(
  self : EdgeTable,
  ways : Array[(String, String)],
  near : @values.Vec3,
) -> Array[EdgeHit] {
  let cands = []
  for i, sides in self.sides {
    if sides is [a, b] &&
      self.between(ways, a, b) is Some(level) &&
      level.exactly() {
      cands.push(i)
    }
  }
  guard cands is [start, ..] else { return [] }
  let ends = (i : Int32) => {
    let v = self.brep.edges[i].vertices
    [v.0, v.1]
  }
  let pieces = [start]
  let mut grew = true
  while grew {
    grew = false
    for i in cands {
      if !pieces.contains(i) &&
        pieces.any(j => ends(j).any(v => ends(i).contains(v))) {
        pieces.push(i)
        grew = true
      }
    }
  }
  if pieces.length() < 2 || pieces.length() != cands.length() {
    return []
  }
  let degree : Map[Int32, Int32] = Map([])
  for i in pieces {
    for v in ends(i) {
      degree[v] = degree.get(v).unwrap_or(0) + 1
    }
  }
  let tips = degree.to_array().filter(d => d.1 == 1).map(d => d.0)
  if degree.values().any(d => d > 2) || !(tips.length() is (0 | 2)) {
    return []
  }
  let reach = self.reach()
  let on = pieces.map(i => self.distance(i, near) <= reach)
  if tips.is_empty() && !on.contains(true) {
    return []
  }
  let one = on.filter(x => x).length() == 1
  let clear = tips.all(v => {
    self.brep.vertices.get(v) is Some(v) && (v.point - near).len() > reach
  })
  pieces.mapi((k, i) => {
    let at = on[k] && one && clear
    {
      edge: i,
      point: if at {
        near
      } else {
        self.middle(i)
      },
      verified: false,
      on_point: at,
    }
  })
}

///|
/// The straight corner that took the place of a named edge whose faces are both there but no
/// longer meet (`successor_edge`). `taken`: the edges the blend's other names find.
fn EdgeTable::successor(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
  dir : @values.Vec3,
  taken : Array[Int32],
) -> EdgeHit? {
  let parallel = (a : @values.Vec3, b : @values.Vec3) => {
    match (a.normalized(), b.normalized()) {
      (Some(a), Some(b)) => a.cross(b).len() <= 1.0e-3
      _ => false
    }
  }
  if !parallel(dir, dir) || name.has_prefix("?") {
    return None
  }
  let answers = (f : Int32, x : String) => {
    self.level(f, x) is Some(level) && level.exactly()
  }
  let all = Array::makei(self.faces.length(), f => f)
  let pairs = ways_to_split(strip_edge_number(name)).filter(way => {
    all.any(f => answers(f, way.0)) && all.any(f => answers(f, way.1))
  })
  if pairs.is_empty() ||
    self.sides.any(sides => {
      sides is [a, b] &&
      self.between(pairs, a, b) is Some(level) &&
      level.exactly()
    }) {
    return None
  }
  let maker = (f : Int32) => {
    match self.faces.get(f) {
      Some(n) => made_by(n.name)
      None => None
    }
  }
  let own = (f : Int32, g : Int32) => {
    pairs.any(way => {
      [way.0, way.1].any(x => {
        answers(f, x) && maker(g) is Some(m) && made_by(x) == Some(m)
      })
    })
  }
  let normal = (f : Int32) => {
    match self.brep.faces.get(f) {
      Some({ surface: Plane(u_axis~, v_axis~, ..), .. }) =>
        Some(u_axis.cross(v_axis))
      Some({ surface: PlaneThrough(origin~, u_point~, v_point~), .. }) =>
        Some((u_point - origin).cross(v_point - origin))
      _ => None
    }
  }
  let reach = fmax(self.size * 0.25, 1.0e-3)
  let mut best = None
  for i, sides in self.sides {
    guard sides is [a, b] &&
      !taken.contains(i) &&
      (own(a, b) || own(b, a)) &&
      normal(a) is Some(na) &&
      normal(b) is Some(nb) &&
      !parallel(na, nb) &&
      self.brep.edges[i].curve is Line(start~, end~) &&
      parallel(end - start, dir) else {
      continue
    }
    let d = self.distance(i, near)
    if d <= reach && !(best is Some((other, _)) && other <= d) {
      best = Some((d, i))
    }
  }
  best.map(b => {
    edge: b.1,
    point: self.middle(b.1),
    verified: false,
    on_point: false,
  })
}

///|
/// Whether a picked point lies in the box of the body it was picked on (`in_ref_box`).
fn in_ref_box(r : @dress.EdgeRef, p : @values.Vec3) -> Bool {
  let slack = fmax((r.max - r.min).len() * 1.0e-2, 1.0e-3)
  p.x >= r.min.x - slack &&
  p.x <= r.max.x + slack &&
  p.y >= r.min.y - slack &&
  p.y <= r.max.y + slack &&
  p.z >= r.min.z - slack &&
  p.z <= r.max.z + slack
}

///|
/// What a feature that lost a reference says (`reselect_message`).
fn reselect(f : Feature, reference : String) -> Failure {
  Invalid(
    "\{f.name}: the reference `\{reference}` no longer exists as it was picked; reselect it",
  )
}

///|
/// The features up to `f` that are suppressed and made a face of edge `name`
/// (`suppressed_edge_makers`).
fn Run::suppressed_makers(self : Run, f : Feature, name : String) -> Bool {
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    let mark = "F\{g.id}:"
    if g.suppressed && name.contains(mark) {
      return true
    }
  }
  false
}

///|
/// A saved name as a message quotes it: its start and end when it is long.
fn elided(name : String) -> String {
  let chars = name.to_array()
  if chars.length() <= 80 {
    return name
  }
  "\{String::from_array(chars[:48])}…\{String::from_array(chars[chars.length() - 24:])}"
}

///|
/// A point on each edge a blend rounds, found by the names saved with its picks, and what
/// it says about how they were found (`blend_edges_on`).
fn Run::named_edges(
  self : Run,
  f : Feature,
  picks : @dress.EdgePicks,
  table : EdgeTable,
) -> (Array[@values.Vec3], Array[String]) raise Failure {
  let names = picks.points.mapi((i, p) => {
    match (picks.names.get(i), picks.refs.get(i)) {
      (None | Some(""), _) => None
      (Some(_), Some(r)) if !in_ref_box(r, p) => None
      (name, _) => name
    }
  })
  let found = names.mapi((i, name) => {
    match name {
      Some(name) => table.locate(name, picks.points[i])
      None => Gone
    }
  })
  let taken = found.filter_map(hit => {
    if hit is One(hit) {
      Some(hit.edge)
    } else {
      None
    }
  })
  let out = []
  let notes = []
  let reach = table.reach()
  let clear = (hit : EdgeHit) => {
    if table.ends(hit.edge).all(v => (v - hit.point).len() > reach) {
      hit.point
    } else {
      table.middle(hit.edge)
    }
  }
  for i, hit in found {
    let stored = match picks.names.get(i) {
      None | Some("") =>
        raise Failure::NotCovered("edges picked partly without names")
      Some(name) => name
    }
    match hit {
      One(hit) => {
        if !hit.verified && !hit.on_point {
          notes.push(
            "edge `\{elided(stored)}` was found by geometry, not exact history; check it",
          )
        }
        out.push(clear(hit))
      }
      Pieces(pieces) => {
        for piece in pieces {
          out.push(clear(piece))
        }
        notes.push(
          "the saved edge `\{stored}` now exists as \{pieces.length()} pieces; every piece is blended",
        )
      }
      Unsure => raise NotCovered("finding the edge `\{elided(stored)}` again")
      Gone => {
        if self.suppressed_makers(f, stored) {
          raise NotCovered("an edge of a suppressed step")
        }
        let next = match (names[i], picks.refs.get(i)) {
          (Some(name), Some(r)) =>
            table.successor(name, picks.points[i], r.dir, taken)
          _ => None
        }
        guard next is Some(hit) else { raise reselect(f, stored) }
        taken.push(hit.edge)
        out.push(hit.point)
        notes.push(
          "edge `\{stored}` no longer exists; using the edge that took its place on one of its faces",
        )
      }
    }
  }
  (out, notes)
}

///|
/// The body an edge name finds an edge on (`named_body`), `None` when no one body has it.
fn Run::named_body(
  self : Run,
  f : Feature,
  name : String,
  p : @values.Vec3,
) -> Int32? raise Failure {
  // Only a body with a face of the feature the name starts with can hold it.
  let token = match name.find(":") {
    Some(k) => name[:k + 1].to_owned()
    None => name
  }
  let hits : Array[(Int32, Bool)] = []
  let words : Map[Int32, Array[String]] = Map([])
  let chosen = (i : Int32) => {
    say_again(words.get(i).unwrap_or([]))
    Some(i)
  }
  for i, body in self.bodies {
    guard EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
      raise NotCovered("an edge that may be on a body not rebuilt")
    }
    if !body.shape.faces.any(n => n.name.contains(token)) {
      continue
    }
    let (found, said) = overhearing(() => table.locate(name, p))
    words[i] = said
    match found {
      One(hit) => hits.push((i, hit.on_point))
      Pieces(pieces) => {
        let on = pieces.any(hit => table.distance(hit.edge, p) <= table.reach())
        hits.push((i, on))
      }
      Unsure => raise NotCovered("finding the edge `\{elided(name)}` again")
      Gone => ()
    }
  }
  match hits {
    [(i, _)] => chosen(i)
    _ =>
      match hits.filter(h => h.1) {
        [(i, _)] => chosen(i)
        _ if hits.is_empty() && self.suppressed_makers(f, name) =>
          raise NotCovered("an edge of a suppressed step")
        _ => None
      }
  }
}
