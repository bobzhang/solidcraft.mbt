// The edges of a body that a saved name means, for what measures them (a drawing's dimensions).
// Ported from `BodyEdges` of `crates/doc/src/name_lookup.rs` and `edge_circle` and
// `circle_through` of `crates/kernel-solidcore/src/surface_kind.rs`.

///|
/// The names of a body's edges, for looking them up.
struct NamedEdges {
  table : EdgeTable
  /// The steps (`F7`) whose faces without a role's name have the original's numbers.
  counted : Array[String]
  /// The body is sheet metal: which of a cut's walls another cut parted may differ too.
  sheet : Bool
}

///|
/// What a saved edge name means on a body, before any point decides between several.
pub(all) enum NamedEdge {
  /// The one edge, and whether exact history gives its name.
  One(Int32, verified~ : Bool)
  /// The edges it is in pieces of now.
  Pieces(Array[Int32])
  Gone
  /// A name only the original can tell of.
  Unsure
}

///|
/// The circle an edge lies on.
pub struct EdgeRound {
  center : @values.Vec3
  axis : @values.Vec3
  radius : Double
  start : @values.Vec3
  end : @values.Vec3
  /// How far round the axis it runs, up to a whole turn.
  angle : Double
}

///|
/// The body's edges by name; None for a body without exact faces.
pub fn Body::named_edges(self : Body) -> NamedEdges? {
  let counted = match self.shape.metal {
    Some(metal) => metal.counted_steps
    None => []
  }
  let sheet = self.shape.metal is Some(_)
  EdgeTable::of(self.shape).map(table => { table, counted, sheet, })
}

///|
/// What `name` means (`BodyEdges::matching`): the edge with that name, else the one edge between
/// the faces it names, else the pieces of it.
pub fn NamedEdges::find(self : NamedEdges, name : String) -> NamedEdge {
  let table = self.table
  let verified = (i : Int32) => {
    table.sides[i].all(f => table.faces.get(f) is Some(n) && n.verified) &&
    strip_edge_number(table.names[i]) == table.names[i]
  }
  if table.names.search(name) is Some(i) {
    let same = !name.contains("~") ||
      former_edge_names(table.brep, table.faces).get(i) == Some(name)
    return One(i, verified=same && verified(i))
  }
  let ways = ways_to_split(strip_edge_number(name))
  let mut best : Level? = None
  let found = []
  for i, sides in table.sides {
    guard sides is [a, b] && table.between(ways, a, b) is Some(level) else {
      continue
    }
    if best is Some(b) && b > level {
      continue
    }
    if best != Some(level) {
      found.clear()
    }
    best = Some(level)
    found.push(i)
  }
  match (best, found) {
    (Some(level), [i]) if level >= Piece => One(i, verified=verified(i))
    (Some(_), _) => Pieces(found)
    (None, _) => if needs_more(name) { Unsure } else { Gone }
  }
}

///|
/// The edges whose names differ from `name` in the kernel's numbers alone: which of them has which
/// number may differ from SolidCraft's.
pub fn NamedEdges::alike(self : NamedEdges, name : String) -> Array[Int32] {
  let name = self.without_numbers(name)
  let out = []
  for i, other in self.table.names {
    if self.without_numbers(other) == name {
      out.push(i)
    }
  }
  out
}

///|
/// The step written before position `end` of a name: `F7` of `F3:+z|F7:face:6`.
fn step_before(chars : Array[Char], end : Int32) -> String {
  let mut start = end
  while start > 0 && chars[start - 1] is ('0'..<='9' | 'F') {
    start -= 1
  }
  String::from_array(chars[start:end].to_owned())
}

///|
/// A name without the numbers a kernel gives: `#2` of edges, `~2` of split faces and the `6` of
/// `F2:face:6`, except of the steps `counted`. In sheet metal what tells the pieces of such a face
/// apart goes with it (`#[F16:+y]`): there the original can have parted another one, and takes the
/// name for all of the face that has the number.
fn NamedEdges::without_numbers(self : NamedEdges, name : String) -> String {
  let chars = name.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let mut j = i + 1
    let numbered = chars[i] is ('#' | '~') ||
      (
        chars[i] == ':' &&
        i >= 5 &&
        chars[i - 5:i].to_owned() == [':', 'f', 'a', 'c', 'e'] &&
        !self.counted.contains(step_before(chars, i - 5))
      )
    if numbered {
      while j < chars.length() && chars[j] is ('0'..<='9') {
        j += 1
      }
      if j > i + 1 {
        if self.sheet && chars[i] == ':' && chars[j:] is ['#', '[', ..] {
          let mut depth = 0
          while j < chars.length() {
            match chars[j] {
              '[' => depth += 1
              ']' => depth -= 1
              _ => ()
            }
            j += 1
            if depth == 0 && chars[j - 1] == ']' {
              break
            }
          }
        }
        i = j
        continue
      }
    }
    out.write_char(chars[i])
    i += 1
  }
  out.to_string()
}

///|
/// The length of the body's box across, which what is near on it is reckoned by.
pub fn NamedEdges::size(self : NamedEdges) -> Double {
  self.table.size
}

///|
/// The two ends of edge `i`, in its direction.
pub fn NamedEdges::ends(
  self : NamedEdges,
  i : Int32,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.table.ends(i) is [a, b] else { return None }
  Some((a, b))
}

///|
/// Points along edge `i` from end to end: its two ends when it is a line, else `count` steps by its
/// curve's parameter.
pub fn NamedEdges::points(
  self : NamedEdges,
  i : Int32,
  count : Int32,
) -> Array[@values.Vec3] {
  guard self.table.brep.edges.get(i) is Some(edge) else { return [] }
  if edge.curve is Line(..) {
    return self.table.ends(i)
  }
  let (a, b) = edge.interval
  Array::makei(count + 1, k => {
    curve_point(edge, a + (b - a) * k.to_double() / count.to_double())
  })
}

///|
/// Whether edge `i` is held as a straight line.
pub fn NamedEdges::is_line(self : NamedEdges, i : Int32) -> Bool {
  self.table.brep.edges.get(i) is Some({ curve: Line(..), .. })
}

///|
/// Whether edge `i` is held as a circle.
pub fn NamedEdges::is_circle(self : NamedEdges, i : Int32) -> Bool {
  self.table.brep.edges.get(i) is Some({ curve: Circle(..), .. })
}

///|
/// The circle edge `i` is or is an arc of (`edge_circle`): exactly from a circle, and for any
/// other curve when its points all lie on one.
pub fn NamedEdges::round(self : NamedEdges, i : Int32) -> EdgeRound? {
  guard self.table.brep.edges.get(i) is Some(edge) else { return None }
  let (t0, t1) = edge.interval
  let start = curve_point(edge, t0)
  let end = curve_point(edge, t1)
  if edge.curve is Circle(frame~, radius~) {
    let center = frame.origin
    let axis = frame.x_axis.cross(frame.y_axis)
    let (axis, angle) = if edge.nurbs is None {
      (axis, t1 - t0)
    } else {
      // The interval is the spline's, not an angle.
      turn_about(self.points(i, 24), center, axis)
    }
    let whole = (start - end).len() <= fmax(self.table.size * 1.0e-7, 1.0e-9)
    return Some({
      center,
      axis,
      radius,
      start,
      end,
      angle: if whole {
        TAU
      } else {
        angle
      },
    })
  }
  if edge.curve is Line(..) {
    return None
  }
  round_through(
    self.points(i, 24),
    fmax(self.table.size * 1.0e-7, 1.0e-9) * 100.0,
  )
}

///|
/// The circle through evenly spaced points of a curve, first to last, if they all lie on one.
fn round_through(s : Array[@values.Vec3], tol : Double) -> EdgeRound? {
  let n = s.length() - 1
  guard n >= 4 else { return None }
  let (start, end) = (s[0], s[n])
  let closed = (start - end).len() <= tol
  let (a, b, c) = if closed {
    (s[n / 4], s[n / 2], s[3 * n / 4])
  } else {
    (start, s[n / 2], end)
  }
  let (u, v) = (b - a, c - a)
  let w = u.cross(v)
  let (uu, vv, ww) = (u.dot(u), v.dot(v), w.dot(w))
  if !(ww > uu * vv * 1.0e-16) {
    return None
  }
  let center = a + (v.scale(uu) - u.scale(vv)).cross(w).scale(1.0 / (2.0 * ww))
  let axis = w.scale(1.0 / w.len())
  let radius = (center - a).len()
  if !(radius < @double.infinity && radius > tol) ||
    s.any(p => {
      ((p - center).len() - radius).abs() > tol ||
      (p - center).dot(axis).abs() > tol
    }) {
    return None
  }
  let (axis, angle) = turn_about(s, center, axis)
  Some({
    center,
    axis,
    radius,
    start,
    end,
    angle: if closed {
      TAU
    } else {
      angle
    },
  })
}

///|
/// How far points in order along a circle run round it, up to a whole turn, and the axis they run
/// round counterclockwise.
fn turn_about(
  s : Array[@values.Vec3],
  center : @values.Vec3,
  axis : @values.Vec3,
) -> (@values.Vec3, Double) {
  let start = s[0]
  let x = (start - center).scale(1.0 / (start - center).len())
  let y = axis.cross(x)
  let mut angle = 0.0
  let mut last = 0.0
  for i in 1..<s.length() {
    let d = s[i] - center
    let t = @det.atan2(d.dot(y), d.dot(x))
    let t = if t < 0.0 { t + TAU } else { t }
    let mut step = t - last
    if step < -TAU / 2.0 {
      step += TAU
    } else if step > TAU / 2.0 {
      step -= TAU
    }
    angle += step
    last = t
  }
  if angle < 0.0 {
    (-axis, fmin(-angle, TAU))
  } else {
    (axis, fmin(angle, TAU))
  }
}

///|
/// How many edges there are.
pub fn NamedEdges::count(self : NamedEdges) -> Int32 {
  self.table.names.length()
}

///|
/// The name of edge `i`, "" when there is none.
pub fn NamedEdges::name(self : NamedEdges, i : Int32) -> String {
  self.table.names.get(i).unwrap_or("")
}

///|
/// What a saved face name means (`faces_named`): the face with that name, else the pieces of it.
pub fn NamedEdges::find_face(self : NamedEdges, name : String) -> NamedEdge {
  let table = self.table
  let found = []
  let mut stem = false
  for i in 0..<table.faces.length() {
    match table.level(i, name) {
      Some(level) if level.exactly() => found.push(i)
      Some(Stem) => stem = true
      _ => ()
    }
  }
  match found {
    [i] => return One(i, verified=table.faces[i].verified)
    [_, ..] => return Pieces(found)
    [] => ()
  }
  // A name made anew after a split only the original can follow.
  if stem && name.contains("#[") {
    return Unsure
  }
  match table.with_stem(name) {
    [] => if needs_more(name) { Unsure } else { Gone }
    pieces => Pieces(pieces)
  }
}

///|
/// The faces whose names differ from `name` in the kernel's numbers alone.
pub fn NamedEdges::faces_alike(
  self : NamedEdges,
  name : String,
) -> Array[Int32] {
  let name = self.without_numbers(name)
  let out = []
  for i, face in self.table.faces {
    if self.without_numbers(face.name) == name {
      out.push(i)
    }
  }
  out
}

///|
/// Whether the body is sheet metal.
pub fn NamedEdges::is_sheet(self : NamedEdges) -> Bool {
  self.sheet
}

///|
/// The edges that a version up to 21 may have meant by `name`, in which it gave a number: all between
/// the same faces as far as those have the name of a role, which meant what it does now or, for the wall
/// of a pocket, what `named_until_21` tells. A role that no face has now may have been any.
pub fn NamedEdges::maybe_until_21(
  self : NamedEdges,
  name : String,
) -> Array[Int32] {
  let every = { ..self, counted: [], }
  let has = (face : Int32, name : String) => {
    self.table.level(face, name) is Some(level) && level.exactly()
  }
  // The names each side may have now; None where that can't be told.
  let side = (wanted : String) => {
    let names = [wanted, ..self.named_until_21(wanted)]
    if every.without_numbers(wanted) != wanted ||
      !Array::makei(self.table.faces.length(), i => i).any(face => {
        names.any(name => has(face, name))
      }) {
      None
    } else {
      Some(names)
    }
  }
  let ways = ways_to_split(strip_edge_number(name)).map(way => {
    (side(way.0), side(way.1))
  })
  let may_be = (face : Int32, wanted : Array[String]?) => {
    match wanted {
      None => true
      Some(names) => names.any(name => has(face, name))
    }
  }
  let out = []
  for i, sides in self.table.sides {
    let (a, b) = match sides {
      [a, b, ..] => (a, b)
      [a] => (a, a)
      [] => continue
    }
    if ways.is_empty() ||
      ways.any(way => {
        (may_be(a, way.0) && may_be(b, way.1)) ||
        (may_be(b, way.0) && may_be(a, way.1))
      }) {
      out.push(i)
    }
  }
  out
}

///|
/// Whether `name`, given by a version up to 21, has a number that may be of another edge or face of
/// this sheet now: those versions numbered some otherwise, and nothing in the body tells which. The
/// pieces of one circle are the same to all that is named by them.
pub fn NamedEdges::number_until_21(self : NamedEdges, name : String) -> Bool {
  if !self.sheet {
    return false
  }
  let every = { ..self, counted: [], }
  let bare = every.without_numbers(name)
  if bare == name {
    return false
  }
  if bare.contains(":face") {
    return true
  }
  let mut first : EdgeRound? = None
  let mut pieces = 0
  for i, other in self.table.names {
    if every.without_numbers(other) != bare {
      continue
    }
    guard self.round(i) is Some(round) else { return true }
    let near = 1.0e-6 * fmax(1.0, self.size())
    if first is Some(one) &&
      !((one.center - round.center).len() <= near &&
      (one.radius - round.radius).abs() <= near) {
      return true
    }
    first = Some(round)
    pieces += 1
  }
  pieces < 2
}

///|
/// The present names of the edges or faces that were called `name` up to version 21, where that is
/// another one's name now or none's: none where the name means what it did, or nothing had it, and
/// several where an order told them apart. Those of version 21 name the walls of a pocket in a
/// sheet after the ones across from them.
pub fn NamedEdges::named_until_21(
  self : NamedEdges,
  name : String,
) -> Array[String] {
  let table = self.table
  let saved = name
  let name = without_converted_walls(saved)
  let now : Map[String, String] = Map([])
  for face in table.faces {
    let was = strip_piece(face.before())
    let own = strip_piece(face.name)
    if was != own && !was.contains("(") {
      now[was] = own
    }
  }
  let own = [..table.faces.map(f => f.name), ..table.names].filter(n => n != "")
  let mut out = []
  if !now.is_empty() {
    let wanted = name_in_order(renamed_walls(name, now))
    if wanted != name_in_order(name) {
      out = own.filter(n => name_in_order(n) == wanted)
      if out.is_empty() {
        let wanted = name_in_order(strip_edge_number(renamed_walls(name, now)))
        out = own.filter(n => name_in_order(strip_edge_number(n)) == wanted)
      }
    }
  }
  if out.is_empty() && name != saved {
    let wanted = name_in_order(name)
    out = own.filter(n => name_in_order(n) == wanted)
  }
  if out.is_empty() && name.contains(":blend(") {
    let former = former_edge_names(table.brep, table.faces)
    out = [
      ..table.faces
      .filter(f => f.before() == name && f.name != name)
      .map(f => f.name),
      ..table.names
      .mapi((i, n) => (i, n))
      .filter(x => former.get(x.0) == Some(name) && x.1 != name)
      .map(x => x.1),
    ]
  }
  Set::from_array(out).to_array()
}

///|
/// `name` with each face in it that is a key of `now` called by its value.
fn renamed_walls(name : String, now : Map[String, String]) -> String {
  let out = StringBuilder()
  let mut from = 0
  let put = (to : Int32) => {
    let word = name[from:to].to_owned()
    out.write_string(now.get(word).unwrap_or(word))
  }
  for i in 0..<name.length() {
    if name[i] is ('(' | ')' | '[' | ']' | '|' | ',' | '#' | '~') {
      put(i)
      out.write_string(name[i:i + 1].to_owned())
      from = i + 1
    }
  }
  put(name.length())
  out.to_string()
}

///|
/// `name` with the faces of each edge in it and those around each piece in one order.
fn name_in_order(name : String) -> String {
  if name.length() > 2048 {
    return name
  }
  let parts = []
  let part = StringBuilder()
  let mut i = 0
  while i < name.length() {
    match name[i] {
      '(' | '[' => {
        let mut depth = 1
        let mut j = i + 1
        while j < name.length() && depth > 0 {
          match name[j] {
            '(' | '[' => depth += 1
            ')' | ']' => depth -= 1
            _ => ()
          }
          j += 1
        }
        if depth > 0 {
          return name
        }
        let inside = split_top_level(name[i + 1:j - 1].to_owned()).map(
          name_in_order,
        )
        part.write_string(name[i:i + 1].to_owned())
        part.write_string(sorted(inside).join(","))
        part.write_string(name[j - 1:j].to_owned())
        i = j
      }
      '|' => {
        parts.push(part.to_string())
        part.reset()
        i += 1
      }
      _ => {
        part.write_string(name[i:i + 1].to_owned())
        i += 1
      }
    }
  }
  parts.push(part.to_string())
  sorted(parts).join("|")
}
