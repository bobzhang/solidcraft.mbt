// Which edges a round or a chamfer comes from, for its name. `blends` of
// `crates/smlib/src/history.rs`, `with_corners` and `taken_up` of
// `crates/kernel-solidcore/src/blend_smlib.rs`, and `role_name` of `crates/doc/src/naming.rs` for a
// band that comes from none.
//
// A band comes from every blended edge between two of the faces around it that meet nowhere any
// more: bands between the same two faces come from the same edges, and the faces around them tell
// them apart (`F3:blend(F1:side|F1:top~1)#[F2:+y]`). Which of those edges gives the name hangs on
// the order of the body's edges, which can be another one here; every other's name finds the band
// too (`same_band`).

///|
/// Whether edge `e` of `made` lies on edge `on` of `source`, its ends told by lines and circles and
/// by where they are.
fn part_of_edge(
  made : @brep.Brep,
  e : @brep.Edge,
  source : @brep.Brep,
  on : @brep.Edge,
) -> Bool {
  guard made.vertices.get(e.vertices.0) is Some(p) &&
    made.vertices.get(e.vertices.1) is Some(q) &&
    source.vertices.get(on.vertices.0) is Some(a) &&
    source.vertices.get(on.vertices.1) is Some(b) else {
    return false
  }
  let near = 1.0e-5
  let same = (x : @values.Vec3, y : @values.Vec3) => (x - y).len() <= near
  match (e.curve, on.curve) {
    (Line(..), Line(..)) => {
      let way = b.point - a.point
      let length = way.len()
      guard length > near else { return false }
      let way = way.scale(1.0 / length)
      [p.point, q.point].all(x => {
        let along = (x - a.point).dot(way)
        along >= -near &&
        along <= length + near &&
        (x - a.point - way.scale(along)).len() <= near
      })
    }
    (Circle(frame=f, radius=r), Circle(frame=g, radius=s)) =>
      same(f.origin, g.origin) &&
      (r - s).abs() <= near &&
      f.x_axis.cross(f.y_axis).cross(g.x_axis.cross(g.y_axis)).len() <= near &&
      edge_distance(on, p.point) <= near &&
      edge_distance(on, q.point) <= near
    _ =>
      (same(p.point, a.point) && same(q.point, b.point)) ||
      (same(p.point, b.point) && same(q.point, a.point))
  }
}

///|
/// For each face of `made`, the edges of `source` it comes from, where it is new; `picked`: the
/// edges blended.
fn blend_origins(
  source : @brep.Brep,
  made : @dress.Dressed,
  picked : Array[Int32],
) -> Array[Array[Int32]] {
  let count = made.faces.length()
  // The operand's face under each of the result's.
  let under = made.faces.map(from => {
    match from {
      Operand(i) | Outer(i) => Some(i)
      _ => None
    }
  })
  let fresh = made.faces.map(from => from is (Blend(..) | Corner(_)))
  let sides = source.edges.map(used_faces)
  let kept = Set::from_array(under.filter_map(x => x))
  let next : Array[Set[Int32]] = Array::makei(count, _ => Set([]))
  let meeting : Set[(Int32, Int32)] = Set([])
  let lost = sides
    .mapi((e, faces) => (e, faces))
    .filter(x => x.1.any(f => !kept.contains(f)))
  for e in made.body.edges {
    let faces = used_faces(e)
    for x in lost {
      if faces.any(f => under.get(f) is Some(Some(i)) && x.1.contains(i)) &&
        part_of_edge(made.body, e, source, source.edges[x.0]) {
        for f in faces {
          for i in x.1 {
            if !kept.contains(i) && f < count {
              next[f].insert(i)
            }
          }
        }
      }
    }
    for f in faces {
      for g in faces {
        if f != g && f < count && under.get(g) is Some(Some(i)) {
          next[f].insert(i)
        }
      }
    }
    if faces is [f, g] &&
      under.get(f) is Some(Some(a)) &&
      under.get(g) is Some(Some(b)) {
      meeting.insert(ordered_pair(a, b))
    }
  }
  let between = (edges : Array[Int32], around : Set[Int32]) => {
    edges.filter(e => {
      sides.get(e) is Some([a, b]) &&
      around.contains(a) &&
      around.contains(b) &&
      !meeting.contains(ordered_pair(a, b))
    })
  }
  // The edges the blend took up besides: worked out when a band asks for them.
  let mut taken : Array[Int32]? = None
  let from = (around : Set[Int32]) => {
    let own = between(picked, around)
    if !own.is_empty() {
      return own
    }
    let taken = match taken {
      Some(known) => known
      None => {
        let known = Array::makei(sides.length(), e => e).filter(e => {
          !picked.contains(e) &&
          !made.body.edges.any(x => {
            part_of_edge(made.body, x, source, source.edges[e])
          })
        })
        taken = Some(known)
        known
      }
    }
    between(taken, around)
  }
  let out : Array[Array[Int32]] = Array::makei(count, f => {
    if !fresh[f] {
      return []
    }
    let own = from(next[f])
    if !own.is_empty() {
      return own
    }
    // A face taken up whole lies under this one where this one meets every face it bordered.
    let around = next[f].copy()
    for x in lost {
      for gone in x.1 {
        if kept.contains(gone) || around.contains(gone) {
          continue
        }
        let beside = Set([])
        for faces in sides {
          if faces.contains(gone) {
            for g in faces {
              if g != gone {
                beside.insert(g)
              }
            }
          }
        }
        if !beside.is_empty() && beside.iter().all(g => next[f].contains(g)) {
          around.insert(gone)
        }
      }
    }
    if around.length() > next[f].length() {
      from(around)
    } else {
      []
    }
  })
  corner_origins(made.body, fresh, out)
}

///|
/// `own` with each new face that comes from no edge, a patch where bands meet, made from all the
/// edges of the bands around it.
fn corner_origins(
  body : @brep.Brep,
  fresh : Array[Bool],
  own : Array[Array[Int32]],
) -> Array[Array[Int32]] {
  let n = own.length()
  let beside : Array[Set[Int32]] = Array::makei(n, _ => Set([]))
  for pair in adjacent_faces(body) {
    let (a, b) = pair
    if a != b && a < n && b < n {
      beside[a].insert(b)
      beside[b].insert(a)
    }
  }
  let bare = (i : Int32) => fresh[i] && own[i].is_empty()
  let out = own.copy()
  let seen = Array::make(n, false)
  for start in 0..<n {
    if seen[start] || !bare(start) {
      continue
    }
    let patch = [start]
    seen[start] = true
    let mut at = 0
    while at < patch.length() {
      for v in beside[patch[at]] {
        if !seen[v] && bare(v) {
          seen[v] = true
          patch.push(v)
        }
      }
      at += 1
    }
    let around : Set[Int32] = Set([])
    let border : Set[Int32] = Set([])
    for u in patch {
      for v in beside[u] {
        if !patch.contains(v) {
          border.insert(v)
          for e in own[v] {
            around.insert(e)
          }
        }
      }
    }
    if around.is_empty() {
      continue
    }
    let edges = around.to_array()
    edges.sort()
    for u in patch {
      out[u] = edges
    }
    if patch.length() >= 2 {
      for t in border {
        if fresh[t] &&
          own[t].length() == 1 &&
          beside[t]
          .iter()
          .any(r => {
            !patch.contains(r) &&
            !border.contains(r) &&
            fresh[r] &&
            own[r] == own[t]
          }) {
          out[t] = edges
        }
      }
    }
  }
  out
}

///|
/// Whether the saved name `name` is of this very band, by another of the edges it comes from. One
/// that another of `faces` has is of that one, and one without the faces around it may be the name
/// another had up to version 21.
fn FaceName::same_band(
  self : FaceName,
  name : String,
  faces : Array[FaceName],
) -> Bool {
  name.contains("~") &&
  name.contains(":blend(") &&
  order_out(self.name, false) == order_out(name, false) &&
  split_piece(name) is (stem, _, _) &&
  self.aliases.contains(stem) &&
  !faces.any(f => f.name == name || (stem == name && f.before() == name))
}

///|
/// Which of the things that were called `name` up to version 21 the pick means: the one it is on,
/// where it is on several or none the one that had this very name. `called`: each with that name, `far` from the pick.
fn meant_then(
  called : Array[(Int32, String)],
  name : String,
  far : (Int32) -> Double,
  reach : Double,
) -> Int32? {
  let near = called.map(x => (x.0, far(x.0))).filter(x => x.1 < reach)
  stable_sort(near, (a, b) => a.1.compare(b.1))
  match near {
    [(i, _)] => Some(i)
    [(i, d), (_, next), ..] if next > 2.0 * d + reach * 1.0e-3 => Some(i)
    [] =>
      match called.filter(x => x.1 == name) {
        [(i, _)] => Some(i)
        _ => None
      }
    // On two at once, as beside the line where they meet.
    [(_, d), ..] =>
      match
        near.filter(x => {
          !(x.1 > 2.0 * d + reach * 1.0e-3) && called.contains((x.0, name))
        }) {
        [(i, _)] => Some(i)
        _ => None
      }
  }
}

///|
/// The name of a band without what only an order tells: which of its edges, or which pick, it is
/// called after.
fn band_order_out(name : String) -> String {
  let parts = name.split(":blend(").map(x => x.to_owned()).to_array()
  let out = StringBuilder()
  for i, part in parts {
    let k = digits_from(part, 0)
    if i > 0 {
      out.write_string(":blend(")
    }
    let after = if i > 0 && k > 0 && k < part.length() && part[k] == ')' {
      k
    } else {
      0
    }
    out.write_string(part[after:].to_owned())
  }
  order_out(out.to_string(), false).replace_all(old="~", new="")
}

///|
/// Whether this band, which had another name up to version 21, may be the one `name` was saved for.
/// `there`: a band with its number is, or was then, among the faces.
fn FaceName::may_be_band(self : FaceName, name : String, there : Bool) -> Bool {
  let before = self.before()
  before != self.name &&
  (
    descends(before, name) ||
    (there && order_out(before, false) == order_out(name, false)) ||
    (
      there &&
      self.name.contains(":blend(") &&
      band_order_out(self.name) == band_order_out(name)
    )
  )
}

///|
/// Whether a face of `faces` has or had the number a band's name gives, or it is called after a pick.
fn band_there(faces : Array[FaceName], name : String) -> Bool {
  let (stem, _, _) = split_piece(name)
  !name.contains("~") ||
  faces.any(f => {
    f.name == stem || f.before() == stem || f.aliases.contains(stem)
  })
}

///|
/// The edge of a band that shares its name with others now and had one of its own up to version 21,
/// or that is called after another of its edges, when `found` is what the present names say of
/// `name`.
fn EdgeTable::of_former_band(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
  found : Lookup,
) -> Lookup {
  if found is One(hit) &&
    (
      hit.on_point ||
      name.contains(":blend(") ||
      !name.contains("#") ||
      self.names[hit.edge] == name
    ) {
    return found
  }
  if !name.contains(":blend(") {
    let ways = ways_to_split(strip_edge_number(edge_written_now(name)))
    // Another piece than the one named so may lie under the pick.
    return if found is (Gone | Unsure | One(_)) {
      self.of_former_faces(name, ways, near).unwrap_or(found)
    } else {
      found
    }
  }
  let ways = ways_to_split(strip_edge_number(name))
  let called = []
  let mut former : Array[String] = []
  for i, sides in self.sides {
    guard sides is [a, b] else { continue }
    let (x, y) = (self.faces[a], self.faces[b])
    let either = (one : FaceName, side : String) => {
      one.name == side || one.may_be_band(side, band_there(self.faces, side))
    }
    if ways.any(way => {
        (either(x, way.0) && either(y, way.1)) ||
        (either(x, way.1) && either(y, way.0))
      }) {
      if former.is_empty() {
        former = former_edge_names(self.brep, self.faces)
      }
      called.push((i, former[i]))
    }
  }
  if found is Pieces(_) && !called.any(x => x.1 == name) {
    return found
  }
  match meant_then(called, name, i => self.distance(i, near), self.reach()) {
    Some(edge) => {
      say_of_pick("edge", name)
      let on = self.distance(edge, near) < self.reach()
      let point = if on { near } else { self.middle(edge) }
      One({ edge, point, verified: false, on_point: on, })
    }
    None =>
      if !called.is_empty() || (found is Gone && self.cut_otherwise(ways, near)) {
        Unsure
      } else {
        found
      }
  }
}

///|
/// The edge at `near`, where its faces were called as one of `ways` has them up to version 21.
fn EdgeTable::of_former_faces(
  self : EdgeTable,
  name : String,
  ways : Array[(String, String)],
  near : @values.Vec3,
) -> Lookup? {
  let renamed = (face : FaceName, side : String) => {
    self.makers.may_have_been(face, side)
  }
  let called = (face : FaceName, side : String) => {
    renamed(face, side) || strip_piece(face.name) == strip_piece(side)
  }
  let on = []
  for i, sides in self.sides {
    guard sides is [a, b] else { continue }
    let (x, y) = (self.faces[a], self.faces[b])
    // Pieces were named otherwise where a round rim lies between them.
    let round = name.contains("#") &&
      self.brep.edges[i].curve is (Circle(..) | Ellipse(..))
    let meant = (u : String, v : String) => {
      called(x, u) &&
      called(y, v) &&
      (round || renamed(x, u) || renamed(y, v)) &&
      self.may_be_piece(a, u) &&
      self.may_be_piece(b, v)
    }
    if ways.any(way => meant(way.0, way.1) || meant(way.1, way.0)) {
      on.push((i, self.distance(i, near)))
    }
  }
  guard picked_instead(@double.infinity, on, self.reach(), self.size)
    is Some([edge]) else {
    return None
  }
  say_of_pick("edge", name)
  Some(One({ edge, point: near, verified: false, on_point: true, }))
}

///|
/// Whether the edge at `near` is between faces like those of one of `ways` but for the number and
/// the piece of a band: the bands may be cut otherwise than SolidCraft cuts them.
fn EdgeTable::cut_otherwise(
  self : EdgeTable,
  ways : Array[(String, String)],
  near : @values.Vec3,
) -> Bool {
  let bare = (name : String) => {
    let (stem, _, _) = split_piece(name)
    band_order_out(stem)
  }
  let alike = (a : String, b : String) => {
    a == b ||
    (a.contains(":blend(") && b.contains(":blend(") && bare(a) == bare(b))
  }
  for i, sides in self.sides {
    guard sides is [a, b] && self.distance(i, near) < self.reach() else {
      continue
    }
    let (x, y) = (self.faces[a].name, self.faces[b].name)
    if ways.any(way => {
        (alike(x, way.0) && alike(y, way.1)) ||
        (alike(x, way.1) && alike(y, way.0))
      }) {
      return true
    }
  }
  false
}

///|
/// The band that `name` means at `p`, where it had that name, or one like it, up to version 21.
fn EdgeTable::former_band(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Int32? {
  guard name.contains(":blend(") else { return None }
  let there = band_there(self.faces, name)
  let called = []
  for i, face in self.faces {
    if face.may_be_band(name, there) {
      called.push((i, face.before()))
    }
  }
  guard !called.is_empty() else { return None }
  let far = face_distances(self.brep, p) catch { _ => return None }
  let far = i => far.get(i).unwrap_or(@double.infinity)
  meant_then(called, name, far, on_reach(self.size))
}

///|
/// The same for a face of `bodies`, when `found` is what the present names say of `name`.
fn FaceFinder::of_former_band(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
  found : FaceLookup,
) -> FaceLookup raise Failure {
  if found is At(_, _) {
    return found
  }
  for b in bodies {
    if self.table(b).former_band(name, p) is Some(i) {
      say_of_pick("face", name)
      return At(b, i)
    }
  }
  if found is Gone {
    return self.of_former_name(bodies, name, p).unwrap_or(found)
  }
  found
}

///|
/// What `found` is of a sheet's face by a name that up to version 21 was often another one's: a pick
/// that lies on one other face tells which. A name that is certain keeps its face, with a word.
fn FaceFinder::of_other_face(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
  found : FaceLookup,
) -> FaceLookup raise Failure {
  guard found is At(body, face) &&
    self.table(body) is table &&
    table.makers.sheets &&
    table.may_mean_another(name) else {
    return found
  }
  let off = face_distances(table.brep, p).get(face).unwrap_or(0.0)
  guard off > fmax(table.size * 1.0e-6, 1.0e-6) else { return found }
  let far = []
  for b in bodies {
    for i, d in face_distances(self.table(b).brep, p) {
      far.push(((b, i), d))
    }
  }
  let least = far.fold(init=@double.infinity, (least, x) => fmin(least, x.1))
  guard least <= fmin(on_reach(table.size), off / 4.0) else { return found }
  let there = far.filter(x => {
    x.1 <= 4.0 * least + fmax(table.size * 1.0e-6, 1.0e-6)
  })
  say_of_pick("face", name)
  if table.faces[face].name == name && table.faces[face].verified {
    return found
  }
  match there {
    [((b, i), _)] => At(b, i)
    _ => Several
  }
}

///|
/// The face of `bodies` that was called `name` up to version 21, where the pick is on it: one that
/// had this name, or the one piece of the same face, whose pieces have been told apart otherwise.
fn FaceFinder::of_former_name(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup? raise Failure {
  let pieces = []
  for b in bodies {
    let table = self.table(b)
    if table.changed_places(name, p) is Some(i) {
      say_of_pick("face", name)
      return Some(At(b, i))
    }
    if table.piece_under(name, p) is Some(i) {
      pieces.push((b, i))
    }
  }
  guard pieces is [(b, i)] else { return None }
  say_of_pick("face", name)
  Some(At(b, i))
}

///|
/// Whether face `i` can be the piece that `name` calls so: its face is still in pieces, as many as
/// the number says, and those it was told apart by are around it. A name of a piece that is gone
/// asks for its pick again, as in SolidCraft; it never means the whole face.
fn EdgeTable::may_be_piece(self : EdgeTable, i : Int32, name : String) -> Bool {
  let root = strip_piece(name)
  let face = self.faces[i]
  if root == name || face.name == name || face.before() == name {
    return true
  }
  let pieces = Set::from_array(
    self.faces
    .filter(f => strip_piece(f.name) == root || strip_piece(f.before()) == root)
    .map(f => f.name),
  ).length()
  let (_, around, tie) = split_piece(name)
  let beside = (stem : String) => {
    self.bounds[i].contains(stem) ||
    self.faces.any(f => {
      strip_piece(f.before()) == stem &&
      self.bounds[i].contains(strip_piece(f.name))
    })
  }
  let at_least = match tie {
    Some(k) => @string.parse_int(k) catch { _ => pieces + 1 }
    None => 2
  }
  pieces > 1 && at_least <= pieces && around.all(beside)
}

///|
/// The one piece of the face of which `name` calls a piece that the pick is on; for a number of a
/// step's faces, the one of them all that it is on.
fn EdgeTable::piece_under(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Int32? raise Failure {
  let stem = strip_piece(name)
  let maker = numbered_maker(name)
  guard self.makers.sheets && (stem != name || maker is Some(_)) else {
    return None
  }
  let far = face_distances(self.brep, p)
  let on = Array::makei(self.faces.length(), i => i).filter(i => {
    (
      strip_piece(self.faces[i].name) == stem ||
      (maker is Some(_) && numbered_maker(self.faces[i].name) == maker)
    ) &&
    far.get(i) is Some(d) &&
    d <= on_reach(self.size) &&
    self.may_be_piece(i, name)
  })
  if on is [one] {
    Some(one)
  } else {
    None
  }
}

///|
fn ordered_pair(a : Int32, b : Int32) -> (Int32, Int32) {
  if a <= b {
    (a, b)
  } else {
    (b, a)
  }
}
