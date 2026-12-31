// The number of an edge among those between the same faces (`A|B~2`), and the names saved before it
// was the original's. `number_pieces` of `crates/doc/src/naming.rs` orders such edges by the mean of
// the points they are drawn with (`edge_faces_and_points` of `crates/kernel-solidcore/src/body.rs`);
// this package took the middle between their ends up to its version 21, which orders some curved
// ones otherwise. New in this port: a saved name that means another edge or face than its pick.

///|
/// What an alias begins with that is no name of the face but the one it had with the former
/// numbers, where that differs.
const FORMER : String = "former "

///|
/// What the lookups of the step being worked out have to say.
let said_of_picks : Ref[Array[String]] = Ref([])

///|
fn say_of_pick(what : String, name : String) -> Unit {
  let note = "\{what} `\{elided(name)}` was found by geometry, not exact history; check it"
  if !said_of_picks.val.contains(note) {
    said_of_picks.val.push(note)
  }
}

///|
/// Says that a name of one piece of a face, or of an edge of one (`now`: the faces found by it),
/// found the whole one: the design has changed, or SolidCraft divides the face.
fn say_of_whole(what : String, name : String, now : Array[FaceName]) -> Unit {
  if !name.contains("#[") {
    return
  }
  let pieces = ways_to_split(name)
    .fold(init=[name], (all : Array[String], way) => [..all, way.0, way.1])
    .filter(part => part.contains("#[") && !part.contains("|"))
  let whole = (face : FaceName) => {
    let names = [face.name, ..face.synonyms, ..face.aliases]
    !names.any(n => n.contains("#")) &&
    pieces.any(part => names.any(n => n == strip_piece(part)))
  }
  if now.any(whole) {
    let note = "\{what} `\{elided(name)}` was picked on one part of a wall that is in one piece here, and all of it is taken; check it"
    if !said_of_picks.val.contains(note) {
      said_of_picks.val.push(note)
    }
  }
}

///|
/// What `make` gives, with what the lookups in it say, which is left out of the step's.
fn[T] overhearing(
  make : () -> T raise Failure,
) -> (T, Array[String]) raise Failure {
  let before = said_of_picks.val
  said_of_picks.val = []
  let made : Result[T, Failure] = Ok(make()) catch { why => Err(why) }
  let said = said_of_picks.val
  said_of_picks.val = before
  match made {
    Ok(made) => (made, said)
    Err(why) => raise why
  }
}

///|
fn say_again(said : Array[String]) -> Unit {
  for note in said {
    if !said_of_picks.val.contains(note) {
      said_of_picks.val.push(note)
    }
  }
}

///|
/// Where an edge is for the order of those between the same faces: the mean of its drawn points.
fn drawn_middle(
  brep : @brep.Brep,
  edge : Int32,
  chord : Double,
) -> @values.Vec3 {
  guard brep.edges.get(edge) is Some(curve) else { return @values.vec3_zero }
  let points = edge_points(curve, chord) catch {
    _ => return edge_middle(brep, edge)
  }
  points
  .fold(init=@values.vec3_zero, (sum, p) => sum + p)
  .scale(1.0 / points.length().to_double())
}

///|
/// The names of a body's edges, numbered by where `at` has each.
fn edges_numbered(
  brep : @brep.Brep,
  faces : Array[String],
  at : (Int32) -> @values.Vec3,
) -> Array[String] {
  let names = brep.edges.map(edge => {
    sorted(used_faces(edge).filter_map(f => faces.get(f))).join("|")
  })
  for group in groups_of(names) {
    let (name, same) = group
    if same.length() > 1 {
      let order = along_spread(same.map(j => (j, at(j))))
      for k, j in order {
        names[j] = "\{name}~\{k + 1}"
      }
    }
  }
  names
}

///|
/// The names of a body's edges: `<face A>|<face B>`, numbered when repeated.
fn edge_names(brep : @brep.Brep, faces : Array[FaceName]) -> Array[String] {
  let mut chord = 0.0
  edges_numbered(brep, faces.map(n => n.name), j => {
    if chord == 0.0 {
      chord = fmax(@tess.body_size(brep) * 1.0e-3, 1.0e-4)
    }
    drawn_middle(brep, j, chord)
  })
}

///|
/// Those they had up to version 21.
fn former_edge_names(
  brep : @brep.Brep,
  faces : Array[FaceName],
) -> Array[String] {
  edges_numbered(brep, faces.map(FaceName::before), j => edge_middle(brep, j))
}

///|
/// The name the face had up to version 21. One that ends in a number (`F7:side:c1#2`) may be of the
/// face this one is a piece of now.
fn FaceName::before(self : FaceName) -> String {
  for other in self.aliases {
    guard other.strip_prefix(FORMER) is Some(former) else { continue }
    let former = former.to_owned()
    match former.rev_split_once("#") {
      Some((stem, k)) if all_digits(k) =>
        if self.name.strip_prefix("\{stem}#") is Some(rest) {
          let n = digits_from(rest.to_owned(), 0)
          if n > 0 {
            return former + rest[n:].to_owned()
          }
        }
      Some(_) => return former
      // a band had its number alone, any other face its piece's name as now
      None if former.contains(":blend(") => return former
      None => {
        let stem = strip_piece(self.name)
        return former + self.name[stem.length():].to_owned()
      }
    }
  }
  self.name
}

///|
/// Where the digits of `s` from `at` on end.
fn digits_from(s : String, at : Int32) -> Int32 {
  let mut k = at
  while k < s.length() && s[k] is ('0'..<='9') {
    k = k + 1
  }
  k
}

///|
/// Whether an edge between the faces `a` and `b`, or a piece of one, had this name up to version 21,
/// its number `~k` left out.
fn was_called(name : String, a : FaceName, b : FaceName) -> Bool {
  let (a, b) = (a.before(), b.before())
  ways_to_split(strip_edge_number(name)).any(way => {
    (descends(a, way.0) && descends(b, way.1)) ||
    (descends(b, way.0) && descends(a, way.1))
  })
}

///|
/// The name of a face made from an edge or a face that was called `former` up to version 21, as
/// `called` makes it of theirs.
fn made_from(
  name : String,
  former : String,
  verified : Bool,
  called : (String) -> String,
) -> FaceName {
  {
    name: called(name),
    synonyms: [],
    aliases: if former == name {
      []
    } else {
      [FORMER + called(former)]
    },
    verified,
    level: false,
  }
}

///|
/// Whether a face without a role stands inside the name, of a rim or an offset face made from it
/// (`F4:inner(F2:face:1)`), by a step that may number its faces in another order here.
fn Makers::within(self : Makers, name : String) -> Bool {
  let parts = name.split(":face:").map(x => x.to_owned()).to_array()
  for i in 1..<parts.length() {
    let before = parts[i - 1]
    let mut k = before.length()
    while k > 0 && !(before[k - 1] is ('(' | '|' | '[' | ',')) {
      k = k - 1
    }
    if k > 0 && !self.numbers.contains(before[k:].to_owned()) {
      return true
    }
  }
  false
}

///|
/// The name without what only an order tells: the numbers `~k`, and with `faces` those of faces
/// without a role.
fn order_out(name : String, faces : Bool) -> String {
  let parts = name.split("~").map(x => x.to_owned()).to_array()
  let out = StringBuilder()
  for i, part in parts {
    let mut k = 0
    if i > 0 {
      out.write_string("~")
      while k < part.length() && part[k] is ('0'..<='9') {
        k = k + 1
      }
    }
    out.write_string(part[k:].to_owned())
  }
  if faces {
    numbers_out(out.to_string())
  } else {
    out.to_string()
  }
}

///|
/// Which of `like` the pick is on rather than on the one that has the name: `far` says how far it
/// is from each. `None` when it is on that one, or on none.
fn picked_instead(
  named : Double,
  like : Array[(Int32, Double)],
  reach : Double,
  size : Double,
) -> Array[Int32]? {
  let near = like.fold(init=reach, (least, x) => fmin(least, x.1))
  let slack = fmax(size * 1.0e-6, 1.0e-6)
  if !(near < reach) || named <= 2.0 * near + slack {
    return None
  }
  Some(like.filter(x => x.1 <= 2.0 * near + slack).map(x => x.0))
}

///|
/// Whether the face was called `name` up to version 21 and isn't now, or is a part of the one that
/// `name` is a piece of.
fn FaceName::was(self : FaceName, name : String) -> Bool {
  let former = self.before()
  former != self.name &&
  (former == name || strip_piece(former) == strip_piece(name)) &&
  strip_piece(self.name) != strip_piece(name)
}

///|
/// The face that was called `name` up to version 21 and isn't now, where the pick `p` is on it and
/// not on the one of that name.
fn EdgeTable::changed_places(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Int32? raise Failure {
  let far = face_distances(self.brep, p)
  let mut named = @double.infinity
  let was = []
  for i, face in self.faces {
    let d = far.get(i).unwrap_or(@double.infinity)
    if face.name == name {
      named = fmin(named, d)
    } else if self.makers.may_have_been(face, name) {
      was.push((i, d))
    }
  }
  match picked_instead(named, was, on_reach(self.size), self.size) {
    Some([one]) => Some(one)
    _ => None
  }
}

///|
/// Whether `p` is on a face that has the name now.
fn EdgeTable::on_named(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Bool raise Failure {
  let far = face_distances(self.brep, p)
  self.faces
  .mapi((i, face) => (i, face))
  .any(x => {
    x.1.name == name && far.get(x.0) is Some(d) && d <= on_reach(self.size)
  })
}

///|
/// Whether one of the edge's faces had another name up to version 21.
fn EdgeTable::renamed_side(self : EdgeTable, i : Int32) -> Bool {
  self.sides[i].any(f => {
    self.faces.get(f) is Some(face) && face.before() != face.name
  })
}

///|
/// Whether `name` has no number of an order in it, and no edge but `i` answers to it, now or up to
/// version 21.
fn EdgeTable::alone_called(self : EdgeTable, i : Int32, name : String) -> Bool {
  let ways = ways_to_split(name)
  !name.contains("~") &&
  !self.sides
  .mapi((k, sides) => (k, sides))
  .any(edge => {
    edge.0 != i &&
    edge.1 is [a, b] &&
    (
      self.between(ways, a, b) is Some(Exact | Piece) ||
      was_called(name, self.faces[a], self.faces[b]) ||
      ways.any(way => {
        let x = order_out(self.faces[a].before(), false)
        let y = order_out(self.faces[b].before(), false)
        (x, y) == way || (y, x) == way
      })
    )
  })
}

///|
/// Whether a pick as far from the one named is on another just as well.
fn between_both(
  named : Double,
  like : Array[(Int32, Double)],
  size : Double,
) -> Bool {
  like.any(x => x.1 <= 2.0 * named + fmax(size * 1.0e-6, 1.0e-6))
}

///|
/// What a saved name means that edge `i` has now, where only an order tells it from others: the
/// one it was picked on, with a word; `None` for `i` itself.
fn EdgeTable::picked_otherwise(
  self : EdgeTable,
  i : Int32,
  name : String,
  near : @values.Vec3,
) -> Lookup? {
  let faces = self.makers.within(name)
  let other = self.renamed_side(i)
  if !faces && !name.contains("~") && !other {
    return None
  }
  let wanted = order_out(name, faces)
  let like = []
  for k, own in self.names {
    if k != i &&
      (
        ((faces || name.contains("~")) && order_out(own, faces) == wanted) ||
        (
          other &&
          self.sides[k] is [a, b] &&
          was_called(name, self.faces[a], self.faces[b])
        )
      ) {
      like.push((k, self.distance(k, near)))
    }
  }
  if like.is_empty() {
    return None
  }
  let named = self.distance(i, near)
  match picked_instead(named, like, self.reach(), self.size) {
    Some(on) => {
      let one = match on {
        [one] => Some(one)
        _ => {
          let former = former_edge_names(self.brep, self.faces)
          match on.filter(k => former.get(k) == Some(name)) {
            [one] => Some(one)
            _ => None
          }
        }
      }
      guard one is Some(edge) else { return Some(Unsure) }
      say_of_pick("edge", name)
      Some(One({ edge, point: near, verified: false, on_point: true, }))
    }
    None => {
      if (
          !(named < self.reach()) ||
          (other && between_both(named, like, self.size))
        ) &&
        former_edge_names(self.brep, self.faces).get(i) != Some(name) {
        say_of_pick("edge", name)
      }
      None
    }
  }
}

///|
/// The same for face `i` of `body`.
fn FaceFinder::picked_otherwise(
  self : FaceFinder,
  body : Int32,
  i : Int32,
  name : String,
  p : @values.Vec3,
) -> FaceLookup raise Failure {
  let table = self.table(body)
  let faces = self.run.makers().within(name)
  let other = table.faces[i].before() != table.faces[i].name
  if !faces && !name.contains("~") && !other {
    return At(body, i)
  }
  let wanted = order_out(name, faces)
  // those that changed numbers are faces of their own, though they lie on one surface
  let own = self
    .halves(body, i)
    .filter(k => k == i || table.faces[k].before() == table.faces[k].name)
  let far = face_distances(table.brep, p)
  let like = []
  for k, face in table.faces {
    if !own.contains(k) &&
      (
        ((faces || name.contains("~")) && order_out(face.name, faces) == wanted) ||
        (other && descends(face.before(), name))
      ) {
      like.push((k, far.get(k).unwrap_or(@double.infinity)))
    }
  }
  if like.is_empty() {
    return At(body, i)
  }
  let named = own.fold(init=@double.infinity, (least, k) => {
    fmin(least, far.get(k).unwrap_or(@double.infinity))
  })
  let reach = on_reach(table.size)
  match picked_instead(named, like, reach, table.size) {
    Some(on) => {
      let one = match on {
        [one] => one
        [first, ..] if on.all(k => self.halves(body, first).contains(k)) =>
          first
        _ =>
          match on.filter(k => table.faces[k].before() == name) {
            [one] => one
            _ => raise NotCovered("finding the face `\{elided(name)}` again")
          }
      }
      say_of_pick("face", name)
      At(body, one)
    }
    None => {
      if (!(named <= reach) || (other && between_both(named, like, table.size))) &&
        table.faces[i].before() != name {
        say_of_pick("face", name)
      }
      At(body, i)
    }
  }
}

///|
/// The step and part (`F4:rest:side:`) of a side's name with a number behind (`F4:rest:side:0#2`).
/// Up to version 21 the sides of a rest's or groove's inner wall were counted anew, so the names of
/// both walls had such numbers.
fn part_sides(name : String) -> String? {
  guard name.split_once("#") is Some((stem, _)) else { return None }
  for part in [":rest:side:", ":groove:side:"] {
    if stem.split_once(part) is Some((step, k)) &&
      !step.contains(":") &&
      !step.contains("|") &&
      all_digits(k) {
      return Some(step.to_owned() + part)
    }
  }
  None
}

///|
/// What `found` is of a side of a part by a name with a number: where the pick is on one other side
/// of that part and not on it, that one.
fn FaceFinder::of_part_side(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
  found : FaceLookup,
) -> FaceLookup raise Failure {
  guard part_sides(name) is Some(part) else { return found }
  let there = []
  for b in bodies {
    let faces = self.table(b).faces
    let sides = Array::makei(faces.length(), i => i).filter(i => {
      faces[i].name.has_prefix(part)
    })
    for i in self.on(b, sides, p, size => fmax(size * 1.0e-6, 1.0e-6)) {
      there.push((b, i))
    }
  }
  match (found, there) {
    (At(b, i), _) if there.contains((b, i)) => found
    (_, [(b, i)]) => {
      say_of_pick("face", name)
      At(b, i)
    }
    (At(_, _), _) => {
      say_of_pick("face", name)
      found
    }
    _ => found
  }
}

///|
/// The same of an edge of such a side.
fn EdgeTable::of_part_edge(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
  found : Lookup,
) -> Lookup {
  let wanted = ways_to_split(name).filter(way => {
    part_sides(way.0) is Some(_) || part_sides(way.1) is Some(_)
  })
  guard wanted is [(a, b), ..] else { return found }
  let is_of = (face : FaceName, part : String) => {
    match part_sides(part) {
      Some(sides) => face.name.has_prefix(sides)
      None => strip_piece(face.name) == strip_piece(part)
    }
  }
  let same = fmax(self.size * 1.0e-6, 1.0e-6)
  if found is One(hit) && self.distance(hit.edge, near) <= same {
    return found
  }
  let there = Array::makei(self.sides.length(), i => i).filter(i => {
    self.sides[i] is [x, y] &&
    (
      (is_of(self.faces[x], a) && is_of(self.faces[y], b)) ||
      (is_of(self.faces[x], b) && is_of(self.faces[y], a))
    ) &&
    self.distance(i, near) <= same
  })
  if there is [edge] {
    say_of_pick("edge", name)
    return One({ edge, point: near, verified: false, on_point: true, })
  }
  if found is One(_) {
    say_of_pick("edge", name)
  }
  found
}
