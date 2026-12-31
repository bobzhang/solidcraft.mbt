// Rebuild Surface: spline faces of a body refitted in place, its edges kept shut:
// solidcore/crates/solidcore-ops/src/surface_cvs/edit.rs (`edit_faces`), with the splice of
// surface_cvs.rs, the refusals of crates/kernel-api/src/nets.rs and the measure of
// solidcore-kernel/src/query/continuity.rs up to G2. New in this port: a moved edge keeps its
// direction; the edges' trims are read at one parameter where the original drops points. An edge
// that would follow a curved neighbour is not covered; of the solid's own check only that the
// new faces bound it is made.

///|
/// One face of a rebuild: refitted to `degree` (u, v) with `spans` (u, v) spans of one length each
/// way over its own box.
pub(all) struct FaceRebuild {
  face : Int32
  degree : (Int32, Int32)
  spans : (Int32, Int32)
}

///|
/// How an edge of a rebuilt face took the edit.
#derive(Eq, @debug.Debug)
pub(all) enum EdgeKind {
  /// One use: it moved with its face.
  Free
  /// A closed face's own seam.
  Seam
  /// Between two rebuilt faces: one row for both.
  Inner
  /// Moved, and still on its other face, which is not rebuilt.
  Followed
  /// Kept exactly where it was.
  Held
}

///|
/// A face refitted: its control points (u, v) before and after, and the certified bound of how far it
/// moved.
pub(all) struct FaceRebuilt {
  face : Int32
  before : (Int32, Int32)
  after : (Int32, Int32)
  bound : Double
}

///|
/// The body with its faces refitted, and what was done to them and their edges.
pub(all) struct Rebuilt {
  made : Made
  faces : Array[FaceRebuilt]
  edges : Array[(Int32, EdgeKind)]
}

///|
/// The most samples a face, and all faces together, may take.
const REBUILD_SAMPLES : Int64 = 0x10_0000L

///|
const EDIT_SAMPLES : Int64 = 0x40_0000L

///|
/// The stations along each edge the continuity guard measures.
const GUARD_STATIONS : Int32 = 33

///|
/// The largest gap, normal angle (degrees) and curvature jump that count as G0, G1 and G2.
let guard_limits : FixedArray[Double] = [1.0e-3, 1.0, 1.0e-2]

///|
let net_sides : FixedArray[@network.BoxSide] = [Left, Right, Bottom, Top]

///|
fn[T] edit_stop(code : String, why : String) -> T raise SurfacesError {
  raise Refused("\{why} (\{code})")
}

///|
fn[T] edit_fault(e : Error) -> T raise SurfacesError {
  match e {
    Refused(why) => raise Refused(why)
    Unfit(why) => raise Unfit(why)
    NotCovered(why) => raise NotCovered(why)
    Broken(why) => raise Broken(why)
    @network.RefitInvalid(why) => raise NotCovered("a refit: \{why}")
    @network.BoundOverflows => raise NotCovered("the bound of a refit")
    _ => raise NotCovered("a refit")
  }
}

///|
/// A side in its face's parameter box: the parameter it runs over.
fn along_side(side : @network.BoxSide) -> Int32 {
  if side.runs_along_v() {
    1
  } else {
    0
  }
}

///|
priv struct SideUse {
  edge : Int32
  side : @network.BoxSide
  // whether the trim runs towards the larger parameter
  rising : Bool
}

///|
priv struct Refitted {
  face : Int32
  original : @network.TensorNet
  mut fit : @network.TensorNet
  uses : Array[SideUse]
  degree : (Int32, Int32)
  spans : (Int32, Int32)
  mut knots : (Array[Double], Array[Double])
  mut bound : Double
}

///|
fn Refitted::planned(self : Refitted, along : Int32) -> (Int32, Array[Double]) {
  if along == 0 {
    (self.degree.0, self.knots.0)
  } else {
    (self.degree.1, self.knots.1)
  }
}

///|
fn Refitted::plan(
  self : Refitted,
  along : Int32,
  knots : Array[Double],
) -> Unit {
  self.knots = if along == 0 {
    (knots, self.knots.1)
  } else {
    (self.knots.0, knots)
  }
}

///|
/// The range of the parameter a side runs over, and the one it pins.
fn Refitted::side_box(
  self : Refitted,
  side : @network.BoxSide,
) -> ((Double, Double), Double) {
  let ends = (k : Array[Double]) => (k[0], k[k.length() - 1])
  let (u, v) = (ends(self.original.knots.0), ends(self.original.knots.1))
  match side {
    Left => (v, u.0)
    Right => (v, u.1)
    Bottom => (u, v.0)
    Top => (u, v.1)
  }
}

///|
/// The trim along a side over `interval`.
fn Refitted::side_trim(
  self : Refitted,
  use_ : SideUse,
  interval : (Double, Double),
) -> @brep.Curve2 {
  let ((lo, hi), fixed) = self.side_box(use_.side)
  let (a, b) = if use_.rising { (lo, hi) } else { (hi, lo) }
  if use_.side.runs_along_v() {
    uv_line(v2(fixed, a), v2(fixed, b), interval)
  } else {
    uv_line(v2(a, fixed), v2(b, fixed), interval)
  }
}

///|
/// Where in the net the row along `side` starts, or ends for `last`.
fn Refitted::corner(
  self : Refitted,
  side : @network.BoxSide,
  last : Bool,
) -> (Int32, Int32, Int32) {
  let (nu, nv) = self.fit.count()
  let end = (far : Int32) => if last { far } else { 0 }
  match side {
    Left => (self.face, 0, end(nv - 1))
    Right => (self.face, nu - 1, end(nv - 1))
    Bottom => (self.face, end(nu - 1), 0)
    Top => (self.face, end(nu - 1), nv - 1)
  }
}

///|
/// The name the record gives a surface's kind.
fn record_kind(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "plane"
    Cylinder(..) => "cylinder"
    Cone(..) => "cone"
    Sphere(..) => "sphere"
    Torus(..) => "torus"
    BallPatch(..) => "ball_patch"
    Spline(..) => "spline"
    RationalSpline(..) => "rational_spline"
    PlacedRevolution(..) => "revolution"
    Blend(..) => "blend"
    Sweep(..) => "sweep"
  }
}

///|
/// The control net of face `i` and the uses along the sides of its box, for a face an edit takes.
fn read_net(
  body : @brep.Brep,
  i : Int32,
) -> (@network.TensorNet, Array[SideUse]) raise SurfacesError {
  guard body.faces.get(i) is Some(face) else {
    return edit_stop(
      "no_face",
      "face \{i}: the body has no face \{i} (it has \{body.faces.length()})",
    )
  }
  let (u, v, points, rational) = match (face.surface, face.nurbs) {
    (Spline(u_knots~, v_knots~, points~), None) =>
      (
        u_knots,
        v_knots,
        points.map(r => r.map(p => @geom.HPoint::weighted(p, 1.0))),
        false,
      )
    (RationalSpline(u_knots~, v_knots~, homogeneous~), None) =>
      (u_knots, v_knots, homogeneous.map(r => r.copy()), true)
    (s, _) =>
      return edit_stop(
        "not_spline",
        "face \{i}: the face is a \{record_kind(s)} surface, not a B-spline surface, so it has no control net",
      )
  }
  let nv = at(points, 0).length()
  let degree = (u.length() - points.length() - 1, v.length() - nv - 1)
  let range = (k : Array[Double], p : Int32) => {
    (at(k, p), at(k, k.length() - 1 - p))
  }
  let (du, dv) = (range(u, degree.0), range(v, degree.1))
  let trimmed = "face \{i}: the face is trimmed on its surface"
  if face.domain != (du, dv) {
    return edit_stop("trimmed", trimmed)
  }
  guard face.loops is [Edges(edges~)] else {
    return edit_stop("trimmed", trimmed)
  }
  let uses = []
  for e in edges {
    guard e.pcurve is Spline(points=uv, ..) else {
      return edit_stop("trimmed", trimmed)
    }
    let side : @network.BoxSide = if uv.iter().all(p => p.x == du.0) {
      Left
    } else if uv.iter().all(p => p.x == du.1) {
      Right
    } else if uv.iter().all(p => p.y == dv.0) {
      Bottom
    } else if uv.iter().all(p => p.y == dv.1) {
      Top
    } else {
      return edit_stop("trimmed", trimmed)
    }
    guard uv is [a, .., b] else { raise Broken("a trim without points") }
    let (from, to) = if side.runs_along_v() { (a.y, b.y) } else { (a.x, b.x) }
    if from == to {
      return edit_stop(
        "argument", "an edge use that runs nowhere along its side",
      )
    }
    uses.push({ edge: e.edge, side, rising: from < to, })
  }
  let clamped = (k : Array[Double], p : Int32) => {
    let n = k.length()
    Array::makei(p + 1, j => j)
    .iter()
    .all(j => k[j] == k[0] && k[n - 1 - j] == k[n - 1])
  }
  if !clamped(u, degree.0) || !clamped(v, degree.1) {
    return edit_stop(
      "unclamped",
      "face \{i}: the surface's knots are not clamped",
    )
  }
  ({ degree, knots: (u, v), points, rational, }, uses)
}

///|
/// How an edge meets a face it bounds.
priv enum EdgeMeets {
  Alone
  Itself
  Other(Int32)
}

///|
fn edge_meets(
  body : @brep.Brep,
  edge : Int32,
  face : Int32,
) -> EdgeMeets raise SurfacesError {
  match at(body.edges, edge).uses {
    [_] => Alone
    [a, b] =>
      if a.face == b.face {
        Itself
      } else {
        Other(if a.face == face { b.face } else { a.face })
      }
    _ => edit_stop("argument", "an edge of more than two faces")
  }
}

///|
/// Two linked members, whether they run opposite ways, and the edge between them.
priv struct Tie {
  ends : ((Int32, Int32, Int32), (Int32, Int32, Int32))
  flip : Bool
  edge : Int32
}

///|
/// Linked members in the order they are reached from the least, each with whether it runs the
/// other way to the first and the edge it was reached across; and an edge that closes a loop
/// whose flips disagree.
priv struct Tied {
  members : Array[((Int32, Int32, Int32), Bool, Int32)]
  odd : Int32?
}

///|
fn tied_groups(ties : Array[Tie]) -> Array[Tied] {
  let keys = []
  for t in ties {
    keys.push(t.ends.0)
    keys.push(t.ends.1)
  }
  keys.sort()
  let seen : Map[(Int32, Int32, Int32), Bool] = Map([])
  let out = []
  for root in keys {
    if seen.contains(root) {
      continue
    }
    seen[root] = false
    let members = [(root, false, 0)]
    let mut odd = None
    for next = 0; next < members.length(); next = next + 1 {
      let (here, way, _) = members[next]
      for t in ties {
        for end in [(t.ends.0, t.ends.1), (t.ends.1, t.ends.0)] {
          if end.0 != here {
            continue
          }
          let way_to = way != t.flip
          match seen.get(end.1) {
            Some(known) =>
              if known != way_to && odd is None {
                odd = Some(t.edge)
              }
            None => {
              seen[end.1] = way_to
              members.push((end.1, way_to, t.edge))
            }
          }
        }
      }
    }
    out.push({ members, odd, })
  }
  out
}

///|
/// A row held where it was.
priv struct Kept {
  owner : Refitted
  side : @network.BoxSide
  row : @network.HeldRow
}

///|
/// An edge between two rebuilt faces, and whether its rows run opposite ways.
priv struct InnerEdge {
  edge : Int32
  first : (Refitted, SideUse)
  second : (Refitted, SideUse)
  reversed : Bool
}

///|
fn differ(edge : Int32, a : Int32, b : Int32) -> Unit raise SurfacesError {
  edit_stop(
    "spans_differ",
    "edge \{edge} between faces \{a} and \{b} has another degree, span count or knot spacing along it on each face",
  )
}

///|
fn corner_held(edge : Int32, a : Int32, b : Int32) -> Unit raise SurfacesError {
  edit_stop(
    "corner_held",
    "edge \{edge} between faces \{a} and \{b} ends where two held edges put its end at different points",
  )
}

///|
/// Every inner edge's two rows planned on one knot vector up to the affine map between their
/// domains: `share_knots`.
fn share_knots(
  picked : Array[Refitted],
  held : Array[Kept],
  inner : Array[InnerEdge],
) -> Unit raise SurfacesError {
  let of = (key : (Int32, Int32, Int32)) => {
    match picked.iter().find_first(p => p.face == key.0) {
      Some(p) => p
      None => raise Broken("an edge of a face not rebuilt")
    }
  }
  let held_along = (key : (Int32, Int32, Int32)) => {
    held.any(h => h.owner.face == key.0 && along_side(h.side) == key.1)
  }
  let key = (end : (Refitted, SideUse)) => {
    (end.0.face, along_side(end.1.side), 0)
  }
  let ties = inner.map(e => {
    let t : Tie = {
      ends: (key(e.first), key(e.second)),
      flip: e.reversed,
      edge: e.edge,
    }
    t
  })
  for group in tied_groups(ties) {
    let (lead, lead_way, _) = match
      group.members.iter().find_first(m => held_along(m.0)) {
      Some(m) => m
      None => group.members[0]
    }
    let knots = of(lead).planned(lead.1).1
    if group.odd is Some(edge) {
      let same = @network.knots_match(knots, knots, true) catch {
        e => edit_fault(e)
      }
      if !same {
        differ(edge, lead.0, lead.0)
      }
    }
    for m in group.members {
      let (other, way, via) = m
      if other == lead {
        continue
      }
      let onto = of(other).planned(other.1).1
      let carried = @network.knots_onto(knots, onto, way != lead_way) catch {
        e => edit_fault(e)
      }
      match carried {
        None => differ(via, lead.0, other.0)
        Some(carried) =>
          if held_along(other) {
            if carried != onto {
              differ(via, lead.0, other.0)
            }
          } else {
            of(other).plan(other.1, carried)
          }
      }
    }
  }
}

///|
/// Every corner of a net that a seam or an inner edge shares set to one point: `agree_corners`.
fn agree_corners(
  picked : Array[Refitted],
  held : Array[Kept],
  seams : Array[(Int32, Refitted, SideUse, SideUse)],
  inner : Array[InnerEdge],
) -> Unit raise SurfacesError {
  let fixed : Map[(Int32, Int32, Int32), @geom.HPoint] = Map([])
  for h in held {
    guard h.row.points is [first, .., final_] else { continue }
    for end in [(false, first), (true, final_)] {
      let corner = h.owner.corner(h.side, end.0)
      if fixed.get(corner) is Some(was) && was != end.1 {
        let edge = match h.owner.uses.iter().find_first(u => u.side == h.side) {
          Some(u) => u.edge
          None => 0
        }
        corner_held(edge, h.owner.face, h.owner.face)
      }
      fixed[corner] = end.1
    }
  }
  let ties : Array[Tie] = []
  for s in seams {
    let (edge, p, a, b) = s
    for last in [false, true] {
      ties.push({
        ends: (p.corner(a.side, last), p.corner(b.side, last)),
        flip: false,
        edge,
      })
    }
  }
  for e in inner {
    for last in [false, true] {
      ties.push({
        ends: (
          e.first.0.corner(e.first.1.side, last),
          e.second.0.corner(e.second.1.side, last != e.reversed),
        ),
        flip: false,
        edge: e.edge,
      })
    }
  }
  for group in tied_groups(ties) {
    let lead = match group.members.iter().find_first(m => fixed.contains(m.0)) {
      Some(m) => m.0
      None => group.members[0].0
    }
    let net = (f : Int32) => {
      match picked.iter().find_first(p => p.face == f) {
        Some(p) => p.fit.points
        None => raise Broken("a corner of a face not rebuilt")
      }
    }
    let point = match fixed.get(lead) {
      Some(p) => p
      None => at(at(net(lead.0), lead.1), lead.2)
    }
    for m in group.members {
      if fixed.get(m.0) is Some(p) && p != point {
        corner_held(m.2, lead.0, m.0.0)
      }
    }
    for m in group.members {
      let (f, i, j) = m.0
      put(at(net(f), i), j, point)
    }
  }
}

///|
/// Whether every held row of a face is still its row exactly.
fn still_held(held : Array[Kept], p : Refitted) -> Bool {
  held
  .iter()
  .all(h => h.owner.face != p.face || p.fit.row_along(h.side) == h.row.points)
}

///|
/// The curve a row of the fit is, run backwards for a trim that falls.
fn Refitted::side_curve(self : Refitted, use_ : SideUse) -> @brep.Curve {
  let knots = self.planned(along_side(use_.side)).1
  let points = self.fit.row_along(use_.side).map(p => p.xyz())
  if use_.rising {
    return Spline(knots~, points~)
  }
  let (lo, hi) = (knots[0], knots[knots.length() - 1])
  let back = knots
    .rev()
    .map(k => if k == lo { hi } else if k == hi { lo } else { lo + (hi - k) })
  Spline(knots=back, points=points.rev())
}

///|
/// Whether the face `n` beside the edge is a flat sector turned less than full about its centre:
/// the original holds such a side as a net turned about the axis, on which it finds no exact trim
/// of a moved edge, unless it is a quarter or three of a ring. Measured in the app: of a sheet's
/// 64 such sides two others hold one, a solid's go either way.
fn on_turned_net(
  body : @brep.Brep,
  edge : Int32,
  n : Int32,
) -> Bool raise SurfacesError {
  let face = at(body.faces, n)
  guard face.surface is (Plane(..) | PlaneThrough(..)) else { return false }
  let points = (e : Int32) => {
    let e = at(body.edges, e)
    let (a, b) = e.interval
    let form = e.nurbs.unwrap_or(e.curve)
    Array::makei(9, i => curve_at(form, a + (b - a) * (i.to_double() / 8.0)).0)
  }
  let p = points(edge)
  let (a, b, c) = (at(p, 0), at(p, 3), at(p, 6))
  let (u, v) = (b - a, c - a)
  let w = u.cross(v)
  let size = fmax(u.len(), v.len())
  guard size > 0.0 && w.len() > 1.0e-9 * size * size else { return false }
  // the circle through three of them
  let centre = a +
    (w.cross(u).scale(v.dot(v)) + v.cross(w).scale(u.dot(u))).over(
      2.0 * w.dot(w),
    )
  let radius = a.dist(centre)
  let near = 1.0e-7 * (1.0 + radius)
  guard p.iter().all(q => (q.dist(centre) - radius).abs() <= near) else {
    return false
  }
  let end = at(p, 8)
  guard a.dist(end) > near else { return false }
  // its turn, the arc's middle telling which way round
  let half = @det.asin(fmin(a.dist(end) / (2.0 * radius), 1.0))
  let middle = at(p, 4)
  let short = (middle - centre).dot(a + end - centre.scale(2.0)) > 0.0
  let quarters = (if short { half } else { PI - half }) * 4.0 / PI
  let mut tip = false
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    for e in edges {
      let q = points(e.edge)
      let (s, t) = (at(q, 0), at(q, 8))
      if s.dist(centre) <= near || t.dist(centre) <= near {
        tip = true
      }
      let round = q
        .iter()
        .all(x => (x.dist(centre) - s.dist(centre)).abs() <= near)
      let radial = q
        .iter()
        .all(x => (x - centre).cross(t - s).len() <= near * (1.0 + t.dist(s)))
      if !round && !radial {
        raise NotCovered("an edge beside a flat face that may have been turned")
      }
    }
  }
  if !tip && [1.0, 3.0].iter().any(q => (quarters - q).abs() < 1.0e-6) {
    return false
  }
  if body.edges.all(e => e.uses.length() > 1) {
    // a solid turned from lines and arcs alone has planes there
    if !body.faces
      .iter()
      .any(f => f.surface is (Spline(..) | RationalSpline(..))) {
      return false
    }
    raise NotCovered("an edge beside a flat face turned part of the way round")
  }
  true
}

///|
/// Whether a moved edge stays on the face `n` it also bounds, and its trim there: exact on a
/// plane.
fn follow_edge(
  body : @brep.Brep,
  curve : @brep.Curve,
  interval : (Double, Double),
  n : Int32,
) -> @brep.Curve2? raise SurfacesError {
  guard curve is Spline(knots~, points~) else {
    raise Broken("a moved edge of another kind")
  }
  let face = at(body.faces, n)
  let surface = face.nurbs.unwrap_or(face.surface)
  let tol = body.tolerance
  let count = Int32::min(4 * points.length() + 1, 257)
  let sampled = (far : (@values.Vec3) -> Double raise SurfacesError) => {
    let mut most = 0.0
    for k in 0..<count {
      let t = interval.0 +
        (interval.1 - interval.0) * (k.to_double() / (count - 1).to_double())
      most = fmax(most, far(curve_at(curve, t).0))
    }
    most
  }
  match surface {
    Plane(..) | PlaneThrough(..) => {
      let (o, a, b) = surface_at(surface, 0.0, 0.0)
      let normal = unit_of(a.cross(b))
      if points.iter().all(p => (p - o).dot(normal).abs() <= tol) {
        let (e, f, g) = (a.dot(a), a.dot(b), b.dot(b))
        let det = e * g - f * f
        return Some(
          Spline(
            knots~,
            points=points.map(p => {
              let r = p - o
              let (x, y) = (r.dot(a), r.dot(b))
              v2((g * x - f * y) / det, (e * y - f * x) / det)
            }),
          ),
        )
      }
      if sampled(p => (p - o).dot(normal).abs()) > tol {
        None
      } else {
        raise NotCovered("an edge that follows a plane closely")
      }
    }
    _ => {
      let finder = Finder::of(surface)
      let far = sampled(p => {
        match finder.nearest(p) {
          Some((_, d)) => d
          None => raise NotCovered("an edge beside a curved face")
        }
      })
      if far > tol {
        None
      } else {
        raise NotCovered("an edge that follows a curved face")
      }
    }
  }
}

///|
/// What a face is like at a point of an edge: the point, the unit normal on the body's outer side,
/// and the second fundamental form over the directions `du`, `dv`.
priv struct SideForm {
  point : @values.Vec3
  normal : @values.Vec3
  du : @values.Vec3
  dv : @values.Vec3
  form : (Double, Double, Double)
}

///|
/// A spline surface's point and derivatives to the second order at `(u, v)`: S, Su, Sv, Suu, Suv, Svv.
fn second_partials(
  net : @network.TensorNet,
  u : Double,
  v : Double,
) -> Array[@values.Vec3] raise SurfacesError {
  let line = (k : Array[Double], p : Int32, t : Double) => {
    match @nurbs.basis_derivatives(k[:], p, k.length() - p - 1, t, 2) {
      Some(found) => found
      None => raise Broken("a surface off its domain")
    }
  }
  let (iu, bu) = line(net.knots.0, net.degree.0, u)
  let (iv, bv) = line(net.knots.1, net.degree.1, v)
  let sum = (a : Int32, b : Int32) => {
    let mut q : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
    for i in 0..<=net.degree.0 {
      for j in 0..<=net.degree.1 {
        q = q +
          net.points[iu + i][iv + j].scale(at(at(bu, i), a) * at(at(bv, j), b))
      }
    }
    q
  }
  let flat = (q : @geom.HPoint) => v3(q.x, q.y, q.z)
  let (q, qu, qv, quu, quv, qvv) = (
    sum(0, 0),
    sum(1, 0),
    sum(0, 1),
    sum(2, 0),
    sum(1, 1),
    sum(0, 2),
  )
  let w = q.w
  let s = flat(q).over(w)
  let su = (flat(qu) - s.scale(qu.w)).over(w)
  let sv = (flat(qv) - s.scale(qv.w)).over(w)
  let suu = (flat(quu) - su.scale(2.0 * qu.w) - s.scale(quu.w)).over(w)
  let suv = (flat(quv) - su.scale(qv.w) - sv.scale(qu.w) - s.scale(quv.w)).over(
    w,
  )
  let svv = (flat(qvv) - sv.scale(2.0 * qv.w) - s.scale(qvv.w)).over(w)
  [s, su, sv, suu, suv, svv]
}

///|
/// The net of a spline surface.
fn net_of_surface(s : @brep.Surface) -> @network.TensorNet? {
  let (u, v, points, rational) = match s {
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(r => r.map(p => @geom.HPoint::weighted(p, 1.0))),
        false,
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous, true)
    _ => return None
  }
  guard points is [first, ..] else { return None }
  Some({
    degree: (u.length() - points.length() - 1, v.length() - first.length() - 1),
    knots: (u, v),
    points,
    rational,
  })
}

///|
/// A face's form at `uv`; `None` where it has no normal.
fn side_form(
  surface : @brep.Surface,
  net : @network.TensorNet?,
  uv : @values.Vec2,
  out : Bool,
) -> SideForm? raise SurfacesError {
  let sign = if out { 1.0 } else { -1.0 }
  let (point, du, dv, second) = match (net, surface) {
    (Some(net), _) => {
      let d = second_partials(net, uv.x, uv.y)
      (d[0], d[1], d[2], (d[3], d[4], d[5]))
    }
    (None, Plane(..) | PlaneThrough(..)) => {
      let (p, a, b) = surface_at(surface, uv.x, uv.y)
      let o = v3(0.0, 0.0, 0.0)
      (p, a, b, (o, o, o))
    }
    (None, Cylinder(frame~, ..) | Cone(frame~, ..)) => {
      // turned about the axis: Suu points back to it, Suv is what Su grows by along v
      let (p, a, b) = surface_at(surface, uv.x, uv.y)
      let axis = frame.x_axis.cross(frame.y_axis)
      let r = p - frame.origin
      let away = r - axis.scale(r.dot(axis))
      let radius = away.len()
      let grows = if radius > 0.0 {
        (b - axis.scale(b.dot(axis))).dot(away) / (radius * radius)
      } else {
        0.0
      }
      (p, a, b, (-away, a.scale(grows), v3(0.0, 0.0, 0.0)))
    }
    _ => raise NotCovered("the curvature beside a rebuilt face")
  }
  let n = du.cross(dv)
  let size = n.len()
  if !(size > 1.0e-12 * (1.0 + du.len() * dv.len())) || !size.is_finite() {
    return None
  }
  let normal = n.scale(sign / size)
  Some({
    point,
    normal,
    du,
    dv,
    form: (second.0.dot(normal), second.1.dot(normal), second.2.dot(normal)),
  })
}

///|
/// The normal curvature along the tangent direction `w` of unit length.
fn SideForm::curvature(self : SideForm, w : @values.Vec3) -> Double {
  let (e, f, g) = (
    self.du.dot(self.du),
    self.du.dot(self.dv),
    self.dv.dot(self.dv),
  )
  let (x, y) = (w.dot(self.du), w.dot(self.dv))
  let det = e * g - f * f
  let (a, b) = ((g * x - f * y) / det, (e * y - f * x) / det)
  self.form.0 * a * a + 2.0 * self.form.1 * a * b + self.form.2 * b * b
}

///|
/// How smoothly an edge's two uses meet: the order met at every station (`None`: not even G0), and
/// the largest angle between the normals in degrees. `None` where no station measures.
fn edge_order(
  body : @brep.Brep,
  outward : Array[Bool],
  edge : Int32,
) -> (Int32?, Double)? raise SurfacesError {
  let e = at(body.edges, edge)
  guard e.uses is [first, second] else { return None }
  let sides = [first, second].map(r => {
    let face = at(body.faces, r.face)
    guard at(face.loops, r.loop_) is Edges(edges~) else {
      raise Broken("an edge of a point")
    }
    let surface = face.nurbs.unwrap_or(face.surface)
    (
      surface,
      net_of_surface(surface),
      at(edges, r.position).pcurve,
      at(outward, r.face),
    )
  })
  let worst = [0.0, 0.0, 0.0]
  let mut any = false
  let curve = e.parameters()
  for k in 0..<GUARD_STATIONS {
    let t = e.interval.0 +
      (e.interval.1 - e.interval.0) *
      (k.to_double() / (GUARD_STATIONS - 1).to_double())
    let met = sides.map(s => side_form(s.0, s.1, pcurve_at(s.2, t).0, s.3))
    guard met is [Some(a), Some(b)] else { continue }
    let (_, along) = curve_at(curve, t)
    let size = along.len()
    if !(size > 0.0 && size.is_finite()) {
      continue
    }
    any = true
    worst[0] = fmax(worst[0], a.point.dist(b.point))
    let turn = @det.atan2(
      a.normal.cross(b.normal).len(),
      a.normal.dot(b.normal),
    )
    worst[1] = fmax(worst[1], turn * (180.0 / @det.acos(-1.0)))
    let across = a.normal.cross(along.scale(1.0 / size))
    let across = across.scale(1.0 / across.len())
    let own = a.curvature(across)
    let other = b.curvature(across)
    let other = if a.normal.dot(b.normal) < 0.0 { -other } else { other }
    let jump = (own - other).abs()
    worst[2] = if jump.is_nan() {
      @double.infinity
    } else {
      fmax(worst[2], jump)
    }
  }
  if !any {
    return None
  }
  let mut order : Int32? = None
  for k in 0..<3 {
    if !(worst[k] <= guard_limits[k]) {
      break
    }
    order = Some(k)
  }
  Some((order, worst[1]))
}

///|
/// `x` to three decimals.
fn three_decimals(x : Double) -> String {
  let n = @values.round_half_away(x.abs() * 1000.0).to_int64()
  let part = (n % 1000L).to_string()
  let zeros = "0".repeat(3 - part.length())
  "\{if x < 0.0 && n > 0L { "-" } else { "" }}\{n / 1000L}.\{zeros}\{part}"
}

///|
/// `x` as Rust's `{:.3e}` writes it.
fn three_exponent(x : Double) -> String {
  if x == 0.0 || !x.is_finite() {
    return if x == 0.0 { "0.000e0" } else { x.to_string() }
  }
  let mut size = x.abs()
  let mut power = 0
  while size >= 10.0 {
    size = size / 10.0
    power += 1
  }
  while size < 1.0 {
    size = size * 10.0
    power -= 1
  }
  let mut n = @values.round_half_away(size * 1000.0).to_int64()
  if n >= 10000L {
    n = n / 10L
    power += 1
  }
  let text = n.to_string()
  "\{if x < 0.0 { "-" } else { "" }}\{text[0:1]}.\{text[1:]}e\{power}"
}

///|
/// Which way each face of the body faces.
fn faces_outward(body : @brep.Brep) -> Array[Bool] {
  let out = body.faces.map(_ => true)
  for shell in body.shells {
    guard shell is Faces(faces~, ..) else { continue }
    for f in faces {
      if f.face < out.length() {
        out[f.face] = f.forward
      }
    }
  }
  out
}

///|
/// Whether a rebuild moves an edge along a flat sector that isn't rebuilt itself (`on_turned_net`).
/// The original finds no trim for most of these and refuses; where it does build, the result is the
/// one made here, so this is for a note.
pub fn moves_flat_sector(
  body : @brep.Brep,
  edits : Array[FaceRebuild],
) -> Bool raise SurfacesError {
  for asked in edits {
    let (original, uses) = read_net(body, asked.face)
    let knots = @network.refit_knots(original, asked.degree, asked.spans) catch {
      e => edit_fault(e)
    }
    guard knots is Some(knots) else { continue }
    for u in uses {
      guard edge_meets(body, u.edge, asked.face) is Other(n) else { continue }
      if edits.any(o => o.face == n) || !on_turned_net(body, u.edge, n) {
        continue
      }
      let (degree, row) = if along_side(u.side) == 0 {
        (asked.degree.0, knots.0)
      } else {
        (asked.degree.1, knots.1)
      }
      let kept = @network.held_row(original, u.side, degree, row) catch {
        e => edit_fault(e)
      }
      if kept is None {
        return true
      }
    }
  }
  false
}

///|
/// The body with the faces of `edits` refitted within `tolerance`, each certified, every edge of
/// theirs kept shut, and with `keep` no edge less smooth than it was (up to G2). Faces, edges and
/// vertices keep their numbers.
pub fn rebuild_faces(
  body : @brep.Brep,
  edits : Array[FaceRebuild],
  tolerance : Double,
  keep : Bool,
) -> Rebuilt raise SurfacesError {
  body.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  check_edits(edits, tolerance)
  let picked = edits.map(asked => {
    let (original, uses) = read_net(body, asked.face)
    let knots = @network.refit_knots(original, asked.degree, asked.spans) catch {
      e => edit_fault(e)
    }
    guard knots is Some(knots) else {
      return edit_stop("argument", "a degree or span count out of range")
    }
    let p : Refitted = {
      face: asked.face,
      original,
      fit: original,
      uses,
      degree: asked.degree,
      spans: asked.spans,
      knots,
      bound: 0.0,
    }
    p
  })
  picked.sort_by((a, b) => a.face.compare(b.face))
  // each edge's kind and the rows it sets, from the nets and the knots alone
  let kinds : Map[Int32, EdgeKind] = Map([])
  let held : Array[Kept] = []
  let seams : Array[(Int32, Refitted, SideUse, SideUse)] = []
  let inner_uses : Map[Int32, Array[(Refitted, SideUse)]] = Map([])
  let outer : Array[(Int32, Refitted, SideUse, Int32)] = []
  let free : Array[(Int32, Refitted, SideUse)] = []
  let hold = (p : Refitted, side : @network.BoxSide) => {
    let (degree, knots) = p.planned(along_side(side))
    @network.held_row(p.original, side, degree, knots) catch {
      e => edit_fault(e)
    }
  }
  let is_picked = (f : Int32) => picked.any(p => p.face == f)
  for p in picked {
    for side in net_sides {
      let on = p.uses.filter(u => u.side == side)
      match on {
        [] => ()
        [u] =>
          match edge_meets(body, u.edge, p.face) {
            Alone => {
              kinds[u.edge] = Free
              free.push((u.edge, p, u))
            }
            Itself =>
              if !kinds.contains(u.edge) {
                kinds[u.edge] = Seam
                guard p.uses
                  .iter()
                  .find_first(o => o.edge == u.edge && o.side != side)
                  is Some(twin) else {
                  edit_stop("argument", "a seam on one side of its face")
                }
                seams.push((u.edge, p, u, twin))
              }
            Other(g) if is_picked(g) => {
              kinds[u.edge] = Inner
              match inner_uses.get(u.edge) {
                Some(list) => list.push((p, u))
                None => inner_uses[u.edge] = [(p, u)]
              }
            }
            Other(n) =>
              match hold(p, side) {
                Some(row) => {
                  held.push({ owner: p, side, row, })
                  kinds[u.edge] = Held
                }
                None => outer.push((u.edge, p, u, n))
              }
          }
        several => {
          for u in several {
            let shared = match edge_meets(body, u.edge, p.face) {
              Itself => true
              Other(g) => is_picked(g)
              Alone => false
            }
            if shared {
              side_split(p.face, u.edge)
            }
          }
          match hold(p, side) {
            Some(row) => held.push({ owner: p, side, row, })
            None => side_split(p.face, several[0].edge)
          }
          for u in several {
            kinds[u.edge] = Held
          }
        }
      }
    }
  }
  for h in held {
    h.owner.plan(along_side(h.side), h.row.knots)
  }
  let inner : Array[InnerEdge] = []
  let edges = inner_uses.keys().to_array()
  edges.sort()
  for e in edges {
    guard inner_uses.get(e) is Some([first, second]) else {
      edit_stop("argument", "an inner edge not on one side of each face")
    }
    let a = first.0.planned(along_side(first.1.side))
    let b = second.0.planned(along_side(second.1.side))
    if a.0 != b.0 || a.1.length() != b.1.length() {
      differ(e, first.0.face, second.0.face)
    }
    inner.push({
      edge: e,
      first,
      second,
      reversed: first.1.rising != second.1.rising,
    })
  }
  share_knots(picked, held, inner)
  for p in picked {
    if net_close_knots(p.knots.0) is Some(_) ||
      net_close_knots(p.knots.1) is Some(_) {
      edit_stop(
        "argument", "knots closer than the kernel's zero for parameters (ask for fewer spans)",
      )
    }
  }
  let mut total = 0L
  for p in picked {
    let points = @network.certificate_points(p.original, p.degree, p.knots)
    if points > REBUILD_SAMPLES {
      too_many(points, REBUILD_SAMPLES)
    }
    total += points
  }
  if total > EDIT_SAMPLES {
    too_many(total, EDIT_SAMPLES)
  }
  for p in picked {
    let most = @nurbs.MAX_SPACE_DIMENSION
    if p.degree.0 + p.spans.0 > most || p.degree.1 + p.spans.1 > most {
      raise NotCovered("a net of more than \{most} control points along a side")
    }
    let fit = @network.refit(p.original, p.degree, p.spans, REBUILD_SAMPLES) catch {
      e => edit_fault(e)
    }
    p.fit = { ..fit, knots: p.knots, }
  }
  for h in held {
    if !h.owner.fit.set_row(h.side, h.row.points) {
      raise Broken("a held row of another length")
    }
  }
  agree_corners(picked, held, seams, inner)
  for s in seams {
    let (edge, p, a, b) = s
    if along_side(a.side) != along_side(b.side) {
      edit_stop("argument", "a seam not across its face")
    }
    p.fit.set_row(b.side, p.fit.row_along(a.side)) |> ignore
    if !still_held(held, p) {
      corner_held(edge, p.face, p.face)
    }
  }
  for e in inner {
    let (from, a) = e.first
    let (to, b) = e.second
    let row = from.fit.row_along(a.side)
    if e.reversed {
      row.rev_in_place()
    }
    to.fit.set_row(b.side, row) |> ignore
    if !still_held(held, to) {
      corner_held(e.edge, from.face, to.face)
    }
  }
  // the moved edges' curves and their trims
  let edges = body.edges.copy()
  let vertices = body.vertices.copy()
  let trims : Map[(Int32, Int32, Int32), @brep.Curve2] = Map([])
  let touched = body.faces.map(_ => false)
  let moved = (edge : Int32, p : Refitted, use_ : SideUse) => {
    let old = at(body.edges, edge)
    let curve = p.side_curve(use_)
    let interval = p.side_box(use_.side).0
    edges[edge] = { ..old, curve, nurbs: None, interval, }
    guard curve is Spline(points=[first, .., last], ..) else {
      raise Broken("a moved edge of one point")
    }
    let (a, b) = old.vertices
    vertices[a] = { ..at(vertices, a), point: first, }
    vertices[b] = { ..at(vertices, b), point: last, }
    (curve, interval)
  }
  let lay = (edge : Int32, face : Int32, trim : @brep.Curve2) => {
    for r in at(body.edges, edge).uses {
      if r.face == face {
        trims[(r.face, r.loop_, r.position)] = trim
      }
    }
  }
  for f in free {
    let (edge, p, use_) = f
    let (_, interval) = moved(edge, p, use_)
    lay(edge, p.face, p.side_trim(use_, interval))
  }
  for s in seams {
    let (edge, p, a, b) = s
    let (_, interval) = moved(edge, p, a)
    // the two uses in the order of the face's loop
    for r in at(body.edges, edge).uses {
      guard at(at(body.faces, r.face).loops, r.loop_) is Edges(edges=list) else {
        continue
      }
      let on_a = trim_on(at(list, r.position).pcurve, p, a.side)
      trims[(r.face, r.loop_, r.position)] = p.side_trim(
        if on_a {
          a
        } else {
          b
        },
        interval,
      )
    }
  }
  for e in inner {
    let (_, interval) = moved(e.edge, e.first.0, e.first.1)
    for end in [e.first, e.second] {
      lay(e.edge, end.0.face, end.0.side_trim(end.1, interval))
    }
  }
  for o in outer {
    let (edge, p, use_, n) = o
    let (curve, interval) = moved(edge, p, use_)
    // not known of some solids; a sheet's flat sector is followed (`moves_flat_sector`)
    ignore(on_turned_net(body, edge, n))
    guard follow_edge(body, curve, interval, n) is Some(trim) else {
      edit_stop(
        "held_edge",
        "edge \{edge} leaves face \{n}, which is not edited, and the new net cannot hold it where it is",
      )
    }
    kinds[edge] = Followed
    lay(edge, p.face, p.side_trim(use_, interval))
    lay(edge, n, trim)
    touched[n] = true
  }
  for p in picked {
    p.bound = try {
      if p.original.rational {
        @network.certified_rational_distance(p.original, p.fit, tolerance)
      } else {
        @network.certified_distance(p.original, p.fit)
      }
    } catch {
      e => edit_fault(e)
    }
    if p.bound.is_nan() || p.bound > tolerance {
      edit_stop(
        "past_tolerance",
        "face \{p.face}'s refit could not be certified within the tolerance: its certified bound is \{three_exponent(p.bound)}",
      )
    }
  }
  // the record, every number as it was
  let faces = body.faces.mapi((i, f) => {
    let loops : Array[@brep.Loop] = f.loops.mapi((li, l) => {
      match l {
        Edges(edges~) =>
          Edges(
            edges=edges.mapi((k, u) => {
              match trims.get((i, li, k)) {
                Some(pcurve) => { ..u, pcurve, }
                None => u
              }
            }),
          )
        l => l
      }
    })
    match picked.iter().find_first(p => p.face == i) {
      Some(p) => {
        let surface : @brep.Surface = Spline(
          u_knots=p.knots.0,
          v_knots=p.knots.1,
          points=p.fit.points.map(r => r.map(q => q.xyz())),
        )
        { ..f, surface, nurbs: None, loops, }
      }
      None =>
        if touched[i] {
          let domain = loops_box(loops).unwrap_or(f.domain)
          { ..f, loops, domain, }
        } else {
          { ..f, loops, }
        }
    }
  })
  let result : @brep.Brep = { ..body, faces, edges, vertices, }
  result.validate_built() catch {
    e => raise Broken("the result: " + e.to_string())
  }
  if keep {
    let outward = faces_outward(body)
    let two_sided = (seam : Bool) => {
      let out = kinds
        .to_array()
        .filter(k => (k.1 is Seam) == seam && k.1 != Free)
        .map(k => k.0)
      out.sort()
      out
    }
    for e in [..two_sided(false), ..two_sided(true)] {
      guard edge_order(body, outward, e) is Some((Some(before), was)) else {
        continue
      }
      guard edge_order(result, outward, e) is Some((after, now)) else {
        edit_stop(
          "failed", "the edit failed: an edge's continuity no longer measures",
        )
      }
      let less = match after {
        None => true
        Some(o) => o < before
      }
      if less {
        let reached = match after {
          None => "not even G0 (apart)"
          Some(o) => "G\{o}"
        }
        edit_stop(
          "continuity_lost",
          "edge \{e} would go from G\{before} to \{reached} (normals \{three_decimals(was)}° apart before, \{three_decimals(now)}° after)",
        )
      }
    }
  }
  still_bounds(body, result, picked.map(p => p.face), "rebuilt")
  let history = body.faces.mapi((i, _) => {
    same_face(0, i, if touched[i] || is_picked(i) { Modified } else { Kept })
  })
  let list = kinds.to_array()
  list.sort_by((a, b) => a.0.compare(b.0))
  {
    made: { body: result, faces: history, notes: [], },
    faces: edits.map(asked => {
      guard picked.iter().find_first(p => p.face == asked.face) is Some(p) else {
        raise Broken("a face that was not rebuilt")
      }
      {
        face: p.face,
        before: p.original.count(),
        after: p.fit.count(),
        bound: p.bound,
      }
    }),
    edges: list,
  }
}

///|
fn side_split(face : Int32, edge : Int32) -> Unit raise SurfacesError {
  edit_stop(
    "side_split",
    "a side of face \{face} holds several edges (edge \{edge} among them), and the new net cannot hold that side where it is",
  )
}

///|
fn too_many(samples : Int64, most : Int64) -> Unit raise SurfacesError {
  edit_stop(
    "too_many_samples",
    "the fit or its certificate would take \{samples} points, more than the \{most} it takes",
  )
}

///|
/// The arguments and sample budgets, before anything is read: `check`.
fn check_edits(
  edits : Array[FaceRebuild],
  tolerance : Double,
) -> Unit raise SurfacesError {
  if edits.is_empty() {
    edit_stop("argument", "no faces to edit")
  }
  if !(tolerance.is_finite() && tolerance > 0.0) {
    edit_stop("argument", "a tolerance not finite and positive")
  }
  let mut total = 0L
  for i, asked in edits {
    if edits[:i].iter().any(e => e.face == asked.face) {
      edit_stop("argument", "a face picked twice")
    }
    let good = (d : Int32) => d >= 1 && d <= @nurbs.MAX_SPLINE_DEGREE
    if !good(asked.degree.0) || !good(asked.degree.1) {
      edit_stop("argument", "a degree of 0 or past the record's most")
    }
    guard @network.refit_budget(asked.degree, asked.spans) is Some(samples) else {
      edit_stop("argument", "no spans, or more than 4096 control points")
    }
    if samples > REBUILD_SAMPLES {
      too_many(samples, REBUILD_SAMPLES)
    }
    total += samples
  }
  if total > EDIT_SAMPLES {
    too_many(total, EDIT_SAMPLES)
  }
}

///|
/// Whether a trim lies on a side of the face's box.
fn trim_on(trim : @brep.Curve2, p : Refitted, side : @network.BoxSide) -> Bool {
  let (_, fixed) = p.side_box(side)
  guard trim is Spline(points~, ..) else { return false }
  points
  .iter()
  .all(q => if side.runs_along_v() { q.x == fixed } else { q.y == fixed })
}

///|
/// The box of a face's trims.
fn loops_box(
  loops : Array[@brep.Loop],
) -> ((Double, Double), (Double, Double))? {
  uv_box(
    loops.map(l => {
      match l {
        Edges(edges~) =>
          edges.map(u => {
            let n : NUse = {
              edge: u.edge,
              forward: u.forward,
              pcurve: u.pcurve,
            }
            n
          })
        _ => []
      }
    }),
  )
}

///|
/// Refuses a solid the new faces no longer bound: beside points spread over each of them there must
/// be the solid on the inner side and nothing on the outer (the original checks the whole solid).
/// The rays are counted on a fine mesh, which only ever refuses. `how` names what was done to them.
fn still_bounds(
  before : @brep.Brep,
  after : @brep.Brep,
  picked : Array[Int32],
  how : String,
) -> Unit raise SurfacesError {
  if before.regions.length() < 2 {
    return
  }
  let outward = faces_outward(after)
  // a body all round may have one vertex: the faces' own points tell its size
  let mut size = placed_size(after)
  for i in picked {
    guard net_of_surface(at(after.faces, i).surface) is Some(net) else {
      continue
    }
    let first = net_point(net, (0, 0))
    for row in net.points {
      for p in row {
        if p.project() is Some(q) {
          size = fmax(size, q.dist(first))
        }
      }
    }
  }
  let chord = size * 2.0e-4
  let mesh = @tess.tessellate(
    after,
    Tolerance(@mesh.MeshTolerance::chord(chord)),
  ) catch {
    e =>
      raise NotCovered(
        "checking the solid with its \{how} faces: \{e.message()}",
      )
  }
  let corners = mesh.triangles.map(t => {
    (at(mesh.positions, t.0), at(mesh.positions, t.1), at(mesh.positions, t.2))
  })
  for picked_face in picked {
    let face = at(after.faces, picked_face)
    let net = net_of_surface(face.surface)
    let ((u0, u1), (v0, v1)) = face.domain
    for i in 0..<7 {
      for j in 0..<7 {
        let uv = v2(
          u0 + (u1 - u0) * ((i.to_double() + 0.53) / 7.0),
          v0 + (v1 - v0) * ((j.to_double() + 0.47) / 7.0),
        )
        guard side_form(face.surface, net, uv, at(outward, picked_face))
          is Some(f) else {
          continue
        }
        for way in [1.0, -1.0] {
          let from = f.point + f.normal.scale(way * 3.0 * chord)
          let odd = way < 0.0
          // a ray through an edge of the mesh may count wrong: one of three has to agree
          let agrees = [(0.0, 0.0), (0.11, 0.07), (-0.05, 0.13)]
            .iter()
            .any(turn => {
              let to = f.normal.scale(way) +
                f.du.scale(turn.0 / (f.du.len() + 1.0e-300)) +
                f.dv.scale(turn.1 / (f.dv.len() + 1.0e-300))
              let mut met = 0
              for c in corners {
                if ray_meets(from, to, c) {
                  met += 1
                }
              }
              (met % 2 == 1) == odd
            })
          if !agrees {
            raise NotCovered("a solid that its \{how} faces may pass through")
          }
        }
      }
    }
  }
}

///|
/// Whether the ray from `p` along `d` meets a triangle ahead.
fn ray_meets(
  p : @values.Vec3,
  d : @values.Vec3,
  t : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> Bool {
  let (a, b) = (t.1 - t.0, t.2 - t.0)
  let q = d.cross(b)
  let det = a.dot(q)
  if det == 0.0 {
    return false
  }
  let s = p - t.0
  let u = s.dot(q) / det
  if !(u >= 0.0 && u <= 1.0) {
    return false
  }
  let r = s.cross(a)
  let v = d.dot(r) / det
  v >= 0.0 && u + v <= 1.0 && b.dot(r) / det > 0.0
}

///|
/// Whether a face's own surface is creased: a line of its net's parameters where it is only
/// continuous and turns. The original's checks refuse such a face in what it stitches.
fn creased(surface : @brep.Surface) -> Bool {
  guard net_of_surface(surface) is Some(net) else { return false }
  let turns = (
    rows : Array[Array[@geom.HPoint]],
    knots : Array[Double],
    p : Int32,
  ) => {
    for k in (p + 1)..<rows.length() {
      // the last of `p` like knots: the row before it is on the surface
      if knots[k] != knots[k + p - 1] || knots[k] == knots[k + p] {
        continue
      }
      for j in 0..<rows[k].length() {
        let flat = (q : @geom.HPoint) => v3(q.x / q.w, q.y / q.w, q.z / q.w)
        let here = flat(rows[k - 1][j])
        let a = here - flat(rows[k - 2][j])
        let b = flat(rows[k][j]) - here
        if a.cross(b).len() > 1.0e-3 * a.len() * b.len() || a.dot(b) < 0.0 {
          return true
        }
      }
    }
    false
  }
  turns(net.points, net.knots.0, net.degree.0) ||
  turns(@nurbs.transposed(net.points), net.knots.1, net.degree.1)
}
