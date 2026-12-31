// The size a reduced round was saved with. A fillet with `fit: reduce` gets the largest radius
// that builds, which another version may find larger. A saved design has the radii it was given,
// and while the fillet rounds edges of the shape they were then it keeps those, so that what was
// made on it after still fits. Where the shape is another the radius is worked out as a new
// fillet's is, and the shape coming back brings the saved radii back.
//
// Ported from crates/doc/src/saved_radii.rs, and from `fillet_as_saved`, `saved_radii_note` and
// `other_radii_note` of crates/doc/src/eval.rs. Unlike the original this compares two bodies this
// package built, not the one in the file, which it can't read: the first is the one the design
// had when it was opened, or the shapes a design has written down.

///|
/// The least radius a saved size is taken at (mm).
const LEAST_SAVED : Double = 1.0e-6

///|
/// How far an edge may be from its saved place and still be there (mm).
const IN_PLACE : Double = 1.0e-5

///|
/// How many shapes a fillet's radii are kept for; the oldest go first.
const MOST_SAVED : Int32 = 16

///|
/// What a reduced fillet was saved with: the radii for each shape its round had, the newest last.
struct SavedRadii {
  shapes : Array[SavedShape]
}

///|
/// The radii a reduced fillet was saved with, and what it rounded then.
priv struct SavedShape {
  /// The radius the fillet asked for then (mm).
  asked : Double
  edges : Array[SavedRound]
}

///|
/// One edge a reduced fillet was saved with.
priv struct SavedRound {
  radius : Double
  /// The middle of the edge: which of two edges of the same shape this is.
  at : @values.Vec3
  shape : RoundedOn
}

///|
/// What an edge was when its round was saved.
priv enum RoundedOn {
  /// This edge of this body.
  Edge(@brep.Brep, Int32)
  /// As the design's file tells it.
  Told(RoundedShape)
}

///|
/// The shape of a rounded edge and the faces near it, wherever they lie.
priv struct RoundedShape {
  /// From the edge's middle to its two ends, the nearer first.
  ends : (Double, Double)
  /// The cosine of the angle between the normals of the two faces beside it, at its middle.
  turn : Double
  /// The faces beside the edge, and those a round of the radius asked for could reach.
  faces : Array[NearFace]
}

///|
/// A face near a rounded edge, measured from the edge.
priv struct NearFace {
  /// How far it is from the edge: 0 for one beside it, and where the edge is so sharp that a
  /// round reaches every face.
  away : Double
  area : Double
  /// Its centroid: from the edge's middle, and from its two ends.
  centre : Double
  from_ends : (Double, Double)
  /// And from the edge's middle along the normals of the two faces beside it.
  along : (Double, Double)
  /// How many edges bound it, and how far their middles are from the rounded edge's: the mean,
  /// and the root of the mean square.
  rim : (Int32, Double, Double)
  /// The mean square of how far those are along the two normals.
  spread : (Double, Double)
}

///|
/// Whether two lengths or cosines are those of one shape: over what rounding differs by, far
/// under an edit.
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-6 + 1.0e-8 * fmax(a.abs(), b.abs())
}

///|
/// Whether the pairs are near, `b` taken the other way round for `swapped`.
fn near_pair(
  a : (Double, Double),
  b : (Double, Double),
  swapped : Bool,
) -> Bool {
  if swapped {
    near(a.0, b.1) && near(a.1, b.0)
  } else {
    near(a.0, b.0) && near(a.1, b.1)
  }
}

///|
fn NearFace::same(
  self : NearFace,
  other : NearFace,
  ends_swapped : Bool,
  faces_swapped : Bool,
) -> Bool {
  self.rim.0 == other.rim.0 &&
  near(self.away, other.away) &&
  near(self.area, other.area) &&
  near(self.centre, other.centre) &&
  near_pair(self.from_ends, other.from_ends, ends_swapped) &&
  near_pair(self.along, other.along, faces_swapped) &&
  near(self.rim.1, other.rim.1) &&
  near(self.rim.2, other.rim.2) &&
  near_pair(self.spread, other.spread, faces_swapped)
}

///|
fn RoundedShape::same(self : RoundedShape, other : RoundedShape) -> Bool {
  if self.faces.length() != other.faces.length() || !near(self.turn, other.turn) {
    return false
  }
  for way in [(false, false), (false, true), (true, false), (true, true)] {
    if !near_pair(self.ends, other.ends, way.0) {
      continue
    }
    let free = other.faces.copy()
    let mut all = true
    for f in self.faces {
      match free.search_by(g => f.same(g, way.0, way.1)) {
        Some(i) => ignore(free.remove(i))
        None => {
          all = false
          break
        }
      }
    }
    if all {
      return true
    }
  }
  false
}

///|
/// How far from an edge a round of radius `asked` on it can reach, where the normals of the faces
/// beside it have the cosine `turn`. None where the edge is so sharp that it reaches anywhere.
fn reach_of(asked : Double, turn : Double) -> Double? {
  // the tangent of half the angle is 1 at the cosine 0 and 2 at -0.6
  if turn > -1.0e-6 {
    Some(1.013 * asked)
  } else if turn > -0.6 {
    Some(2.0 * 1.013 * asked)
  } else {
    None
  }
}

///|
/// A face's area and centroid.
fn DFace::centroid(
  self : DFace,
  draft : Draft,
) -> (Double, @values.Vec3) raise DressError {
  let surface = self.nurbs.unwrap_or(self.surface)
  let (u_breaks, v_breaks) = surface_breaks(surface)
  let u0 = self.domain.0.0
  let about = surface_at(surface, u0, self.domain.1.0).0
  let mut area = 0.0
  let mut moment = v3(0.0, 0.0, 0.0)
  for l in self.loops {
    let sides : Array[(@brep.Curve2, (Double, Double), Double)] = []
    for q in l {
      sides.push(
        (
          q.pcurve,
          at(draft.edges, q.edge).interval,
          if q.forward {
            1.0
          } else {
            -1.0
          },
        ),
      )
    }
    for gap in self.gaps(l, draft) {
      sides.push((straight2((0.0, 1.0), gap.0, gap.1), (0.0, 1.0), 1.0))
    }
    for side in sides {
      let (pcurve, (t0, t1), sign) = side
      let cuts = crossings(
        pcurve,
        cut_at(t0, t1, pcurve_breaks(pcurve)),
        u_breaks,
        v_breaks,
      )
      for k in 1..<cuts.length() {
        gauss(at(cuts, k - 1), at(cuts, k), (t, w) => {
          let (p, d) = pcurve_at(pcurve, t)
          let dv = d.y * w * sign
          if dv != 0.0 {
            let us = cut_at(u0, p.x, u_breaks)
            for j in 1..<us.length() {
              gauss(at(us, j - 1), at(us, j), (u, wu) => {
                let (s, su, sv) = surface_at(surface, u, p.y)
                let n = su.cross(sv).len() * wu * dv
                area += n
                moment += (s - about).scale(n)
              })
            }
          }
        })
      }
    }
  }
  guard area.abs() > 1.0e-300 else { raise Broken("a face of no area") }
  (area.abs(), about + moment.scale(1.0 / area))
}

///|
/// The least of `f` between `lo` and `hi`, where it falls to it and rises after.
fn least_of(
  lo : Double,
  hi : Double,
  f : (Double) -> Double raise DressError,
) -> Double raise DressError {
  let mut lo = lo
  let mut hi = hi
  let mut least = fmin(f(lo), f(hi))
  for _ in 0..<60 {
    let a = lo + (hi - lo) * 0.381966011250105
    let b = lo + (hi - lo) * 0.618033988749895
    let (da, db) = (f(a), f(b))
    least = fmin(least, fmin(da, db))
    if da <= db {
      hi = b
    } else {
      lo = a
    }
  }
  least
}

///|
/// The least of `f` between `t0` and `t1`, about the least of 65 places there. The two ends count
/// as neighbours too, as they are on a closed edge.
fn least_along(
  t0 : Double,
  t1 : Double,
  f : (Double) -> Double raise DressError,
) -> Double raise DressError {
  let place = (i : Int32) => t0 + (t1 - t0) * i.to_double() / 64.0
  let mut best = (@double.infinity, 0)
  for i in 0..<=64 {
    let d = f(place(i))
    if d < best.0 {
      best = (d, i)
    }
  }
  let i = best.1
  if i == 0 || i == 64 {
    fmin(least_of(place(0), place(1), f), least_of(place(63), place(64), f))
  } else {
    least_of(place(i - 1), place(i + 1), f)
  }
}

///|
/// How far `p` is from a face of any surface: from its inside, or its boundary where that is nearer.
fn Draft::away_from(
  self : Draft,
  face : DFace,
  p : @values.Vec3,
) -> Double raise DressError {
  let mut best = @double.infinity
  for l in face.loops {
    for q in l {
      let e = at(self.edges, q.edge)
      let curve = e.nurbs.unwrap_or(e.curve)
      best = fmin(
        best,
        if curve is Line(..) {
          e.distance(p)
        } else {
          least_along(e.interval.0, e.interval.1, t => {
            (curve_at(curve, t).0 - p).len()
          })
        },
      )
    }
  }
  if face.surface
    is (Plane(..)
    | Cylinder(..)
    | Blend(..)
    | Torus(..)
    | BallPatch(..)
    | Sphere(..)
    | Cone(..)) {
    return fmin(best, self.face_distance(face, p))
  }
  let (uv, far) = face.foot(p)
  if far < best && inside_loops(face.outlines(), uv) {
    far
  } else {
    best
  }
}

///|
/// How far an edge is from a face, where that is less than `reach`; `boxes` are theirs.
fn Draft::edge_to_face(
  self : Draft,
  edge : Int32,
  face : Int32,
  reach : Double,
) -> Double? raise DressError {
  let e = at(self.edges, edge)
  let f = at(self.faces, face)
  let curve = e.nurbs.unwrap_or(e.curve)
  let least = least_along(e.interval.0, e.interval.1, t => {
    self.away_from(f, curve_at(curve, t).0)
  })
  if least <= reach {
    Some(least)
  } else {
    None
  }
}

///|
/// A box about an edge, a little larger than the places along it that it is taken from.
fn DEdge::box_about(self : DEdge) -> @geom.Aabb3 raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let mut box = @geom.aabb3_empty
  for k in 0..<=64 {
    let (p, _) = curve_at(curve, t0 + (t1 - t0) * k.to_double() / 64.0)
    box = box.union({ min: p, max: p, })
  }
  let slack = 0.01 * box.size().len()
  let slack = v3(slack, slack, slack)
  { min: box.min - slack, max: box.max + slack, }
}

///|
/// Whether the face is plainly further than `reach` from `box`. Told only of a face that lies
/// within the box of its boundary: a flat one, or one with straight lines through every place.
fn Draft::is_far(
  self : Draft,
  face : Int32,
  box : @geom.Aabb3,
  reach : Double,
) -> Bool raise DressError {
  let f = at(self.faces, face)
  guard f.surface is (Plane(..) | Cylinder(..) | Cone(..)) else { return false }
  let mut own = @geom.aabb3_empty
  for l in f.loops {
    for q in l {
      own = own.union(at(self.edges, q.edge).box_about())
    }
  }
  own.distance_to_box(box) > reach
}

///|
/// The shape of an edge for a round of radius `asked`.
fn Draft::rounded_shape(
  self : Draft,
  edge : Int32,
  asked : Double,
) -> RoundedShape raise DressError {
  let e = at(self.edges, edge)
  let curve = e.nurbs.unwrap_or(e.curve)
  let middle = e.middle()
  let a = curve_at(curve, e.interval.0).0
  let b = curve_at(curve, e.interval.1).0
  let (a, b) = if (b - middle).len() < (a - middle).len() {
    (b, a)
  } else {
    (a, b)
  }
  let beside = self.edge_faces(edge)
  let first = self.normal_of(beside.0, edge)
  let second = self.normal_of(beside.1, edge)
  let turn = first.dot(second)
  let reach = reach_of(asked, turn)
  let faces : Array[NearFace] = []
  let edge_box = e.box_about()
  for face in 0..<self.faces.length() {
    let away = if face == beside.0 || face == beside.1 {
      0.0
    } else {
      match reach {
        // every face counts, so its distance decides nothing
        None => 0.0
        Some(r) => {
          if self.is_far(face, edge_box, r) {
            continue
          }
          guard self.edge_to_face(edge, face, r) is Some(d) else { continue }
          d
        }
      }
    }
    let f = at(self.faces, face)
    let (area, centre) = f.centroid(self)
    let along = (p : @values.Vec3) => {
      ((p - middle).dot(first), (p - middle).dot(second))
    }
    let mut count : Int32 = 0
    let mut sum = 0.0
    let mut squares = 0.0
    let mut spread = (0.0, 0.0)
    for l in f.loops {
      for q in l {
        let m = at(self.edges, q.edge).middle()
        let d = (m - middle).len()
        let (u, v) = along(m)
        count += 1
        sum += d
        squares += d * d
        spread = (spread.0 + u * u, spread.1 + v * v)
      }
    }
    let n = fmax(count.to_double(), 1.0)
    faces.push({
      away,
      area,
      centre: (centre - middle).len(),
      from_ends: ((centre - a).len(), (centre - b).len()),
      along: along(centre),
      rim: (count, sum / n, (squares / n).sqrt()),
      spread: (spread.0 / n, spread.1 / n),
    })
  }
  { ends: ((middle - a).len(), (middle - b).len()), turn, faces, }
}

///|
/// The radii a file has for a fillet that asked for `asked`, each with the middle of its edge,
/// on the bodies the design had before the fillet. None unless every one is on an edge of these
/// and they are sizes a reduced round can have, at least one of them reduced. `before`: what the
/// design itself has for the fillet, which stays with it for other shapes.
pub fn SavedRadii::recorded(
  bodies : Array[@brep.Brep],
  rounds : Array[(@values.Vec3, Double)],
  asked : Double,
  before? : SavedRadii,
) -> SavedRadii? {
  guard !asked.is_nan() &&
    !asked.is_inf() &&
    rounds.iter().all(r => r.0.is_finite() && r.1 > LEAST_SAVED && r.1 <= asked) &&
    rounds.iter().any(r => r.1 < asked) else {
    return None
  }
  let edges : Array[SavedRound] = []
  let mut left = rounds
  for body in bodies {
    let rest : Array[(@values.Vec3, Double)] = []
    let draft = Draft::hollow(body) catch { _ => continue }
    for r in left {
      let mut found : (Double, Int32)? = None
      for i in 0..<draft.edges.length() {
        let d = draft.edges[i].nearest(r.0) catch { _ => continue }
        if d <= IN_PLACE && (found is None || (found is Some(f) && d < f.0)) {
          found = Some((d, i))
        }
      }
      match found {
        Some((_, edge)) if !edges
          .iter()
          .any(e => {
            e.shape is Edge(b, k) && k == edge && physical_equal(b, body)
          }) => edges.push({ radius: r.1, at: r.0, shape: Edge(body, edge), })
        _ => rest.push(r)
      }
    }
    left = rest
  }
  guard left.is_empty() else { return None }
  let now : SavedShape = { asked, edges, }
  let shapes = match before {
    Some(before) => before.shapes.filter(s => !s.same_round(now))
    None => []
  }
  shapes.push(now)
  while shapes.length() > MOST_SAVED {
    ignore(shapes.remove(0))
  }
  Some({ shapes, })
}

///|
/// The edge's shape, for a fillet that asked for `asked`; `drafts` are the bodies read so far.
fn SavedRound::rounded(
  self : SavedRound,
  asked : Double,
  drafts : Array[(@brep.Brep, Draft)],
) -> RoundedShape raise DressError {
  match self.shape {
    Told(shape) => shape
    Edge(body, edge) => {
      let draft = match
        drafts.iter().find_first(d => physical_equal(d.0, body)) {
        Some(d) => d.1
        None => {
          let d = Draft::hollow(body)
          drafts.push((body, d))
          d
        }
      }
      draft.rounded_shape(edge, asked)
    }
  }
}

///|
/// Whether these are sizes a reduced round can have: a file can hold anything.
fn SavedShape::sound(self : SavedShape) -> Bool {
  !self.asked.is_nan() &&
  !self.asked.is_inf() &&
  self.edges
  .iter()
  .all(e => {
    e.radius > LEAST_SAVED &&
    e.radius <= self.asked &&
    (match e.shape {
      Told(shape) => shape.sound()
      Edge(_, _) => true
    })
  }) &&
  self.edges.iter().any(e => e.radius < self.asked)
}

///|
/// Whether both were saved for the same round. False where one can't be told.
fn SavedShape::same_round(self : SavedShape, other : SavedShape) -> Bool {
  guard self.asked == other.asked && self.edges.length() == other.edges.length() else {
    return false
  }
  let drafts : Array[(@brep.Brep, Draft)] = []
  let now = other.edges.map(e => (e.at, e.rounded(other.asked, drafts))) catch {
    _ => return false
  }
  (Some(self.radii_of(now, self.asked)) is Some(Some(_))) catch {
    _ => false
  }
}

///|
/// The radius of each edge of `now` (its middle and shape), where every one is an edge these radii
/// were saved for, each taken once. Edges of one shape have one radius as a rule; where they have
/// several, only an edge in the saved place has its own.
fn SavedShape::radii_of(
  self : SavedShape,
  now : Array[(@values.Vec3, RoundedShape)],
  asked : Double,
) -> Array[Double]? raise DressError {
  let drafts : Array[(@brep.Brep, Draft)] = []
  let free = self.edges.map(e => (e, e.rounded(asked, drafts)))
  let out : Array[Double] = []
  for e in now {
    let (middle, shape) = e
    let mut nearest : (Double, Int32)? = None
    let radii : Array[Double] = []
    for i, f in free {
      if f.1.same(shape) {
        let away = (f.0.at - middle).len()
        radii.push(f.0.radius)
        if nearest is None || (nearest is Some(n) && away < n.0) {
          nearest = Some((away, i))
        }
      }
    }
    guard nearest is Some((away, i)) else { return None }
    guard away <= IN_PLACE || radii.iter().all(r => r == radii[0]) else {
      return None
    }
    out.push(free.remove(i).0.radius)
  }
  Some(out)
}

///|
/// The radii these have for the edges of a fillet that asks for `asked`: the newest whose shape
/// is theirs. `count`: how many it has in all, on every body.
fn SavedRadii::held(
  self : SavedRadii,
  body : @brep.Brep,
  draft : Draft,
  edges : Array[(Int32, Int32)],
  asked : Double,
  count : Int32,
) -> Array[Double]? raise DressError {
  let mut now : Array[(@values.Vec3, RoundedShape)]? = None
  for saved in self.shapes.rev() {
    if !((saved.asked - asked).abs() <= 1.0e-9 * asked.abs()) ||
      saved.edges.length() != count ||
      !saved.sound() {
      continue
    }
    // the very body
    let own = edges.map(e => {
      saved.edges
      .iter()
      .find_first(s => {
        s.shape is Edge(b, k) && k == e.1 && physical_equal(b, body)
      })
      .map(s => s.radius)
    })
    if own.iter().all(r => r is Some(_)) {
      return Some(own.filter_map(r => r))
    }
    let shapes = match now {
      Some(shapes) => shapes
      None => {
        let shapes = edges.map(e => {
          (at(draft.edges, e.1).middle(), draft.rounded_shape(e.1, asked))
        })
        now = Some(shapes)
        shapes
      }
    }
    if saved.radii_of(shapes, asked) is Some(radii) {
      return Some(radii)
    }
  }
  None
}

///|
/// The warning of a fillet whose radius `asked` was reduced to `used`, per edge.
fn reduced_note(used : Array[Double], asked : Double) -> String {
  let values : Array[Double] = []
  let mut n = 0
  for r in used {
    if r < asked {
      n += 1
      if !values.contains(r) {
        values.push(r)
      }
    }
  }
  values.sort()
  let shown = values.map(shown_mm).join(", ")
  if n == used.length() && values.length() == 1 {
    "the radius is reduced to \{shown} mm, the largest that fits these edges"
  } else {
    "the radius is reduced to \{shown} mm on \{n} of \{used.length()} edges, the largest that fits them"
  }
}

///|
/// A length in mm, to six places, without trailing zeros.
fn shown_mm(x : Double) -> String {
  let s = decimals(x, 6)
  let mut n = s.length()
  while n > 0 && s[n - 1] == '0' {
    n -= 1
  }
  if n > 0 && s[n - 1] == '.' {
    n -= 1
  }
  s[:n].to_owned()
}

///|
/// The radii these edges of `body` were saved with, in the order `fillet_at` takes them, while the
/// fillet, which asks for `radius`, rounds edges of the shape they were saved for. `count`: how
/// many edges it rounds in all (`count_edges`), where some are of other bodies.
pub fn SavedRadii::radii_for(
  self : SavedRadii,
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  count? : Int32,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Array[Double]? raise DressError {
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  self.held(body, draft, edges, radius, count.unwrap_or(edges.length()))
}

///|
/// How many edges of `body` these picks are for a blend.
pub fn count_edges(
  body : @brep.Brep,
  picks : EdgePicks,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Int32 raise DressError {
  blended_edges(body, picks, face_names~, allow_nearest~, tangent_chain~).length()
}

///|
/// The edges of `body` these picks are for a blend, those the chain runs on into after them. Every
/// one of them with the same two faces is where a blend's face between those comes from, for its
/// name (`blends` in the original's crates/smlib/src/history.rs).
pub fn blended_edges(
  body : @brep.Brep,
  picks : EdgePicks,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Array[Int32] raise DressError {
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  (if tangent_chain { chain_of(draft, edges) } else { edges }).map(c => c.1)
}

///|
/// The edges rounded, each at its own of `radii`, which a fillet that asks for `radius` was saved
/// with, and the original's warning. `current`: this version finds such a size as the one that
/// saved it does, so there is nothing to say of it but the size.
pub fn fillet_at(
  body : @brep.Brep,
  picks : EdgePicks,
  radii : Array[Double],
  radius : Double,
  current~ : Bool = false,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (edges, warning) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  guard edges.length() == radii.length() else {
    raise Broken("a radius for each edge")
  }
  let cuts : Array[(Int32, Int32, Cut)] = []
  for i, e in edges {
    blend_size(
      radii[i],
      "fillet: the size",
      "fillet: the size must be positive and finite",
    )
    cuts.push((e.0, e.1, Round(radii[i])))
  }
  let made = blend_all(body, cuts, "", false) catch {
    e =>
      // a round past the end of the face its edge ends on: of a size that isn't known to build
      // that is refused
      blend_swallowing(body, cuts, "", false, kept=true) catch {
        _ => raise e
      }
  }
  let notes = if warning == "" { [] } else { [warning] }
  if radii.iter().any(r => r < radius) {
    let note = reduced_note(radii, radius)
    notes.push(
      if current {
        note
      } else {
        let what = match note.find(", the largest") {
          Some(i) => note[:i].to_owned()
          None => note
        }
        "\{what}, as it was saved; change its radius or its fit to get the largest that fits now"
      },
    )
  }
  { ..made, warning: notes.join("; "), }
}

///|
/// The rounds of `now`, each an edge of `draft`, that have another radius than these: the radius
/// each was saved with, the least first. A round is told by its shape, then by the nearest place;
/// each saved one is taken once. `asked` is what the fillet asks for now, `radius` what it got.
fn SavedShape::changes(
  self : SavedShape,
  draft : Draft,
  now : Array[Int32],
  asked : Double,
  radius : Double,
) -> Array[Double] {
  let drafts : Array[(@brep.Brep, Draft)] = []
  let free : Array[(SavedRound, RoundedShape?)] = self.edges.map(s => {
    let shape = Some(s.rounded(self.asked, drafts)) catch { _ => None }
    (s, shape)
  })
  let out : Array[Double] = []
  let left : Array[@values.Vec3] = []
  let take = (p : @values.Vec3, alike : ((SavedRound, RoundedShape?)) -> Bool) => {
    let mut nearest : (Double, Int32)? = None
    for i, f in free {
      let away = (f.0.at - p).len()
      if alike(f) && (nearest is None || (nearest is Some(n) && away < n.0)) {
        nearest = Some((away, i))
      }
    }
    match nearest {
      Some((_, i)) => {
        let then = free.remove(i).0.radius
        if (radius - then).abs() > 1.0e-9 * radius.abs() && !out.contains(then) {
          out.push(then)
        }
        true
      }
      None => false
    }
  }
  for e in now {
    guard draft.edges.get(e) is Some(edge) else { continue }
    let p = edge.middle() catch { _ => continue }
    let shape = Some(draft.rounded_shape(e, asked)) catch { _ => None }
    if !take(p, f => shape is Some(a) && f.1 is Some(b) && a.same(b)) {
      left.push(p)
    }
  }
  for p in left {
    ignore(take(p, _ => true))
  }
  out.sort()
  out
}

///|
/// `fillet_to_fit` for a fillet that no longer rounds what these radii are for, with what the
/// original says of the change.
pub fn SavedRadii::fit_again(
  self : SavedRadii,
  body : @brep.Brep,
  picks : EdgePicks,
  radius : Double,
  face_names~ : Array[String] = [],
  allow_nearest~ : Bool = true,
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  let (made, size) = fitted_round(
    body,
    picks,
    radius,
    face_names~,
    allow_nearest~,
    tangent_chain~,
  )
  let draft = Draft::hollow(body)
  let (edges, _) = resolve_edges(
    draft, picks, face_names, allow_nearest, tangent_chain,
  )
  let edges = if tangent_chain { chain_of(draft, edges) } else { edges }
  // of several shapes the one nearest this, the newest first
  let mut told : (Double, Array[Double])? = None
  for saved in self.shapes.rev() {
    let changes = saved.changes(draft, edges.map(e => e.1), radius, size)
    if told is None || (told is Some(t) && changes.length() < t.1.length()) {
      told = Some((saved.asked, changes))
    }
  }
  guard told is Some((asked, changes)) && changes.get(0) is Some(then) else {
    return made
  }
  let was = if then < asked {
    "reduced from \{shown_mm(asked)} mm to \{shown_mm(then)} mm"
  } else {
    "at \{shown_mm(then)} mm"
  }
  let now = shown_mm(size)
  let mut more = ""
  for i in 1..<changes.length() {
    if i <= 3 {
      more = "\{more}, and another was \{shown_mm(changes[i])} mm and is \{now} mm"
    }
  }
  let note = "the design was saved with this round \{was}; its radius, its edges or the faces near them have changed since, so its size is worked out again, now \{now} mm\{more}"
  let warning = if made.warning == "" {
    note
  } else {
    made.warning + "; " + note
  }
  { ..made, warning, }
}
