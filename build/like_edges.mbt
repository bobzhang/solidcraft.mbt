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
/// What the note of a pick that fits no edge or face its name may mean begins with.
const FITS_NOT : String = "the place picked no longer fits: "

///|
/// Says that the name alone decides, which up to version 21 another edge or face had.
fn say_it_fits_not(what : String, name : String) -> Unit {
  let note = "\{FITS_NOT}\{what} `\{elided(name)}` may be another \{what} than before; pick it again"
  if !said_of_picks.val.contains(note) {
    said_of_picks.val.push(note)
  }
}

///|
/// Leaves out what is said of a pick in general where it is known to fit nothing.
fn Run::drop_weaker_notes(self : Run) -> Unit {
  let subjects = self.notes.filter_map(n => {
    n
    .strip_prefix(FITS_NOT)
    .bind(rest => rest.split_once(" may be another ").map(x => x.0.to_owned()))
  })
  if !subjects.is_empty() {
    self.notes.retain(n => {
      !(n.split_once(" was found by geometry") is Some((subject, _)) &&
      subjects.contains(subject.to_owned()))
    })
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
      // the pick is on none of them, or on another as well
      let off = !(named < self.reach())
      if (off || between_both(named, like, self.size)) &&
        former_edge_names(self.brep, self.faces).get(i) != Some(name) {
        if off {
          say_it_fits_not("edge", name)
        } else {
          say_of_pick("edge", name)
        }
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
      if (!(named <= reach) || between_both(named, like, table.size)) &&
        table.faces[i].before() != name {
        if named > reach {
          say_it_fits_not("face", name)
        } else {
          say_of_pick("face", name)
        }
      }
      At(body, i)
    }
  }
}

///|
/// The name of a rest's or groove's side without its piece (`F4:rest:side:0` of `F4:rest:side:0#2`),
/// and which copy it is of. Up to version 21 the sides of the inner wall were counted anew, so
/// that the sides of both walls had these names.
fn part_side(name : String) -> (String, String)? {
  let (core, copy) = instance_suffix(name)
  let stem = match core.split_once("#") {
    Some((stem, _)) => stem.to_owned()
    None => core
  }
  for part in [":rest:side:", ":groove:side:"] {
    if stem.split_once(part) is Some((step, k)) &&
      !step.contains(":") &&
      !step.contains("|") &&
      all_digits(k) {
      return Some((stem, copy))
    }
  }
  None
}

///|
/// Whether the face has a name of that side, now or up to version 21.
fn FaceName::is_side(self : FaceName, side : (String, String)) -> Bool {
  part_side(self.name) == Some(side) || part_side(self.before()) == Some(side)
}

///|
/// Whether two walls of the body may have had this name: another one had it up to version 21, or
/// it is a piece's that none has now, of a part whose sides were counted anew.
fn EdgeTable::shared_side(self : EdgeTable, name : String) -> Bool {
  guard part_side(name) is Some(side) else { return false }
  let of_part = (x : (String, String)?) => {
    x is Some((stem, copy)) &&
    copy == side.1 &&
    without_digits(stem) == without_digits(side.0)
  }
  let gone = name != side.0 + side.1 && !self.faces.any(f => f.name == name)
  self.faces.any(face => {
    let now = part_side(face.name)
    let former = part_side(face.before())
    now != former && (former == Some(side) || (gone && of_part(former)))
  })
}

///|
fn without_digits(s : String) -> String {
  let mut n = s.length()
  while n > 0 && s[n - 1] is ('0'..<='9') {
    n = n - 1
  }
  s[:n].to_owned()
}

///|
/// Where a pick is whose name two walls of a part had.
priv enum OnPart {
  /// No other wall had the name.
  Named
  On(Int32)
  Nowhere
}

///|
/// Which of `like` (a face or an edge, and how far the pick is from it) the pick is clearly on.
/// `one`: whether two of them are pieces of one.
fn clearly_on(
  like : Array[(Int32, Double)],
  reach : Double,
  size : Double,
  one : (Int32, Int32) -> Bool raise Failure,
) -> OnPart raise Failure {
  let least = like.fold(init=@double.infinity, (least, x) => fmin(least, x.1))
  guard least < reach else { return Nowhere }
  let slack = fmax(size * 1.0e-6, 1.0e-6)
  let near = like.filter(x => x.1 <= 2.0 * least + slack)
  guard near is [first, .. rest] else { return Nowhere }
  for other in rest {
    guard one(first.0, other.0) else { return Nowhere }
  }
  On(first.0)
}

///|
/// The side of a part that the pick `p` by `name` is on.
fn EdgeTable::on_part_side(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> OnPart raise Failure {
  guard self.shared_side(name) && part_side(name) is Some(side) else {
    return Named
  }
  let far = face_distances(self.brep, p)
  let like = []
  for i, face in self.faces {
    if face.is_side(side) && self.may_be_piece(i, name) {
      like.push((i, far.get(i).unwrap_or(@double.infinity)))
    }
  }
  clearly_on(like, on_reach(self.size), self.size, (a, b) => {
    self.faces[a].name == self.faces[b].name
  })
}

///|
/// Which faces a step should look at by this name: only the one the pick is on where two walls of
/// a part had it, with a word where that one has another name now; `None` for all.
fn EdgeTable::only_side(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Array[Int32]? raise Failure {
  match self.on_part_side(name, p) {
    Named => None
    Nowhere => Some([])
    On(i) => {
      if self.faces[i].name != name {
        say_of_pick("face", name)
      }
      Some([i])
    }
  }
}

///|
/// The side of a part that a pick by a name two of its walls had is on, with a word where the name
/// is another one now; refused where the pick is on neither. `None` for any other name.
fn FaceFinder::of_part_side(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup? raise Failure {
  let mut some = false
  let on = []
  for b in bodies {
    match self.table(b).on_part_side(name, p) {
      Named => ()
      Nowhere => some = true
      On(i) => on.push((b, i))
    }
  }
  match on {
    [(b, i)] => {
      if self.table(b).faces[i].name != name {
        say_of_pick("face", name)
      }
      Some(At(b, i))
    }
    [] if !some => None
    _ => raise NotCovered("finding the face `\{elided(name)}` again")
  }
}

///|
/// Whether the face, or one it was a piece of, is called `part` now or was up to version 21.
fn FaceName::is_part(self : FaceName, part : String) -> Bool {
  match part_side(part) {
    Some(side) => self.is_side(side)
    None => {
      let stem = strip_piece(part)
      strip_piece(self.name) == stem || strip_piece(self.before()) == stem
    }
  }
}

///|
/// The same of an edge of such a side.
fn EdgeTable::of_part_edge(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup? {
  let ways = named_sides(name).filter(way => {
    self.shared_side(way.0) || self.shared_side(way.1)
  })
  let like = self.edges_like(ways)
  if like.is_empty() {
    return None
  }
  let on = clearly_on(
    like.map(i => (i, self.distance(i, near))),
    self.reach(),
    self.size,
    (a, b) => a == b,
  ) catch {
    _ => Nowhere
  }
  guard on is On(edge) else { return Some(Unsure) }
  if self.names[edge] != name {
    say_of_pick("edge", name)
  }
  Some(One({ edge, point: near, verified: false, on_point: true, }))
}

///|
/// The two faces an edge's name may stand for; the seam of a face has that one's.
fn named_sides(name : String) -> Array[(String, String)] {
  let name = strip_edge_number(name)
  match ways_to_split(name) {
    [] => [(name, name)]
    ways => ways
  }
}

///|
fn EdgeTable::edges_like(
  self : EdgeTable,
  ways : Array[(String, String)],
) -> Array[Int32] {
  Array::makei(self.sides.length(), i => i).filter(i => {
    let (x, y) = match self.sides[i] {
      [x, y] => (x, y)
      [x] => (x, x)
      _ => return false
    }
    let is_part = (face : Int32, part : String) => {
      self.faces[face].is_part(part) && self.may_be_piece(face, part)
    }
    ways.any(way => {
      (is_part(x, way.0) && is_part(y, way.1)) ||
      (is_part(x, way.1) && is_part(y, way.0))
    })
  })
}

///|
/// The edge that had this name up to version 21, where the pick is on it, with a word: for names
/// that nothing has any more.
fn EdgeTable::formerly(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup? {
  guard self.faces.any(face => face.before() != face.name) else { return None }
  let on = former_edge_names(self.brep, self.faces)
    .mapi((i, was) => (i, was))
    .filter(x => x.1 == name && self.distance(x.0, near) < self.reach())
  guard on is [(edge, _)] else { return None }
  say_of_pick("edge", name)
  Some(One({ edge, point: near, verified: false, on_point: true, }))
}

///|
/// The same for a face, on the first of `bodies` that has one.
fn FaceFinder::formerly(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup? raise Failure {
  for body in bodies {
    let faces = self.table(body).faces
    let had = []
    for i, face in faces {
      if face.name != name && face.before() == name {
        had.push(i)
      }
    }
    if !had.is_empty() && self.on(body, had, p, on_reach) is [face] {
      say_of_pick("face", name)
      return Some(At(body, face))
    }
  }
  None
}
