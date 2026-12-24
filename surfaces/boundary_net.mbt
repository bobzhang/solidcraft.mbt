// Boundary surfaces: one spline face through a network of curves. Ported from
// crates/kernel-solidcore/src/boundary_network.rs; the surface itself is `network`'s. New in
// this port: how far a side of the face is from the curve it was made from is measured at
// points along it, where the original proves a bound (`curve_face_gap_bound`); it is the
// tolerance of the side's edges, and nothing else.

///|
/// How far apart curves of the two directions may pass and still cross (mm).
const BNET_CROSS : Double = 0.01

///|
/// How far the surface may stray from its curves (mm).
const BNET_FIT : Double = 1.0e-4

///|
/// Most points picking the edges of one curve (`MAX_EDGE_PICKS`).
const BNET_EDGE_PICKS : Int32 = 10000

///|
/// How near an end of a side's curve (a fraction of its interval) a corner may be and not split
/// the side.
const BNET_CUT_MARGIN : Double = 1.0e-6

///|
/// Where a curve of a boundary surface comes from.
pub(all) enum BoundarySource {
  /// Curves of a sketch on its plane, meeting end to end.
  Sketch(@values.Plane, Array[@values.Seg2])
  /// Points a smooth curve is drawn through.
  Points(Array[@values.Vec3])
  /// Curves drawn in space: the points the curve is drawn through, and the curves themselves.
  Path(Array[@values.Vec3], Array[@geom.PathSpan])
  /// A chain of a body's edges, picked by points on them.
  Edges(@brep.Brep, Array[@values.Vec3])
  /// A side drawn together into a point.
  Point(@values.Vec3)
}

///|
/// A curve of a boundary surface: what messages call it, where it comes from, the continuity
/// with the face beside it (0, 1 or 2 for G0, G1 or G2) and the strength of the tangent there.
pub(all) struct BoundaryCurve {
  label : String
  source : BoundarySource
  continuity : Int32
  strength : Double
}

///|
fn BoundaryCurve::order(
  self : BoundaryCurve,
) -> @network.Continuity raise SurfacesError {
  match self.continuity {
    0 => G0
    1 => G1
    2 => G2
    n =>
      raise Refused(
        "\{self.label}: not supported yet: a curve network is built with g0, g1 or g2 by solidcore, not g\{n}",
      )
  }
}

///|
/// A curve as the network takes it, where a chain of edges starts, and the points its edges meet
/// at.
priv struct BnetInput {
  curve : @network.NetworkCurve
  start : @values.Vec3?
  corners : Array[@values.Vec3]
}

///|
/// The curves of the sketch segments, those of no length left out.
fn BoundaryCurve::sketch_pieces(
  self : BoundaryCurve,
  plane : @values.Plane,
  segs : Array[@values.Seg2],
) -> Array[@brep.Curve] raise SurfacesError {
  let out = []
  for s in segs {
    if bnet_no_length(s) {
      continue
    }
    let (curve, _) = seg_curve(plane, s) catch {
      Refused(why) => raise Refused("\{self.label}: \{why}")
      e => raise e
    }
    out.push(curve)
  }
  out
}

///|
/// Whether the segment has no length, exactly.
fn bnet_no_length(s : @values.Seg2) -> Bool {
  match s {
    Line(a~, b~) => a.dist2(b) == 0.0
    Arc(radius~, sweep~, ..) => radius * sweep.abs() == 0.0
    Cubic(p0~, p1~, p2~, p3~) => p0 == p1 && p1 == p2 && p2 == p3
    Conic(a~, apex~, b~, ..) => a == apex && apex == b
    Bezier(points) => points is [first, ..] && points.all(p => p == first)
  }
}

///|
/// The chain's start and the points between its edges.
fn bnet_chain_starts(
  body : @brep.Brep,
  chain : Array[(Int32, Bool)],
) -> Array[@values.Vec3] raise SurfacesError {
  let out = []
  for link in chain {
    let (a, b) = at(body.edges, link.0).vertices
    out.push(at(body.vertices, if link.1 { a } else { b }).point)
  }
  out
}

///|
/// The face beside edge `e`, walked the way `forward` says: `beside`.
fn BoundaryCurve::beside(
  self : BoundaryCurve,
  body : @brep.Brep,
  e : Int32,
  forward : Bool,
  edge : BnetPiece,
) -> BnetBeside raise SurfacesError {
  guard at(body.edges, e).uses is [u] else {
    raise Refused(
      "\{self.label}: G1 and G2 need an open edge of a surface (an edge with a face on one side only)",
    )
  }
  let face = at(body.faces, u.face)
  guard at(face.loops, u.loop_) is Edges(edges~) else {
    raise bnet_failed("an edge's face")
  }
  let use_ = at(edges, u.position)
  let surface = face.nurbs.unwrap_or(face.surface)
  if !(surface
    is (Plane(..)
    | PlaneThrough(..)
    | Cylinder(..)
    | Cone(..)
    | Spline(..)
    | RationalSpline(..))) {
    raise NotCovered("a boundary surface leaving a face on \{kind_of(surface)}")
  }
  { edge, surface, trim: use_.pcurve, along: use_.forward == forward, }
}

///|
/// The curve as the network takes it: `to_net` of `boundary_surface`.
fn BoundaryCurve::input(self : BoundaryCurve) -> BnetInput raise SurfacesError {
  let edges = self.source is Edges(_, _)
  self.read_input() catch {
    e => raise bnet_source_refusal(self.label, e, edges)
  }
}

///|
fn BoundaryCurve::read_input(self : BoundaryCurve) -> BnetInput raise {
  let order = self.order()
  let label = self.label
  if !(order is G0) && !(self.source is Edges(_, _)) {
    raise Refused("\{label}: G1 and G2 apply only to a body's edges")
  }
  if self.strength != 1.0 && order is G0 {
    raise Refused(
      "\{label}: a tangent strength applies only to a curve with G1 or G2",
    )
  }
  let free = (curve : @network.NetCurve) => {
    (
      { curve: { curve, condition: None, }, start: None, corners: [], } :
      BnetInput)
  }
  match self.source {
    Sketch(plane, segs) => {
      if segs.is_empty() || segs.length() > BNET_CHAIN_CURVES {
        raise Refused("\{label} has no curves, or too many")
      }
      let pieces = self.sketch_pieces(plane, segs)
      if pieces.is_empty() {
        raise Refused("\{label} has no length")
      }
      free(
        bnet_chain(
          pieces.map(curve => ({ curve, interval: (0.0, 1.0), } : BnetPiece)),
          sketch=true,
        ),
      )
    }
    Points(points) | Path(points, _) => free(bnet_polyline(points))
    Point(p) => {
      if !p.is_finite() {
        raise Refused("\{label} is not a finite point")
      }
      free(@network.NetCurve::of_point(p))
    }
    Edges(body, picks) => {
      if picks.is_empty() ||
        picks.length() > BNET_EDGE_PICKS ||
        picks.any(p => !p.is_finite()) {
        raise Refused(
          "\{label}: pick 1 to \{BNET_EDGE_PICKS} points on its edges",
        )
      }
      let chain = bnet_edge_chain(body, picks)
      let starts = bnet_chain_starts(body, chain)
      let pieces = []
      let sides = []
      for link in chain {
        let (e, forward) = link
        let edge = at(body.edges, e)
        let (a, b) = edge.interval
        let piece = BnetPiece::of(
          edge.parameters(),
          if forward {
            (a, b)
          } else {
            (b, a)
          },
        )
        if piece.curve is SurfaceIntersection(..) {
          raise NotCovered(
            "a boundary surface along an edge known only as where two surfaces meet",
          )
        }
        pieces.push(piece)
        if !(order is G0) {
          sides.push(self.beside(body, e, forward, piece))
        }
      }
      let curve = bnet_chain(pieces, sketch=false)
      let condition = if order is G0 {
        None
      } else {
        Some(
          (
            {
              continuity: order,
              face: bnet_faces(sides),
              strength: self.strength,
            } : @network.Condition),
        )
      }
      {
        curve: { curve, condition, },
        start: starts.get(0),
        corners: starts[1:].to_owned(),
      }
    }
  }
}

///|
/// One B-spline face through the curves `u` (two or more; or one with a continuity, crossed by
/// `v`) and `v` (none: a loft through `u`; two each way: a Coons patch; more: a Gordon surface).
/// The face is new, on edges of its own. A flat corner is refused, but for a flat loop of sketch
/// curves with nothing inside, which is the flat face inside it.
pub fn boundary_surface(
  u : Array[BoundaryCurve],
  v : Array[BoundaryCurve],
) -> Made raise SurfacesError {
  let nu = u.map(c => c.input())
  let nv = v.map(c => c.input())
  let corners : Array[@values.Vec3] = []
  for c in [..nu, ..nv] {
    corners.append(c.corners)
  }
  let curve_of = (id : @network.CurveId) => {
    match id.family {
      U => u.get(id.index)
      V => v.get(id.index)
    }
  }
  let label = (id : @network.CurveId) => {
    match curve_of(id) {
      Some(c) => c.label
      None => "a curve"
    }
  }
  let (surface, placed) = @network.network_surface(
    nu.map(c => c.curve),
    nv.map(c => c.curve),
    { cross: BNET_CROSS, fit: BNET_FIT, },
  ) catch {
    NoSurface(r) => raise bnet_refusal(r, label)
    Fault(why) => raise Broken("a boundary surface: \{why}")
  }
  let side = (id : @network.CurveId) => {
    guard curve_of(id) is Some(c) else {
      raise Broken("a boundary surface: a side names no curve")
    }
    (id, c)
  }
  let (low, high) = (side(placed.u_ends.0), side(placed.u_ends.1))
  if placed.closed {
    let rings = if placed.u_ends.0.family is V { nv } else { nu }
    for c in rings {
      if c.start is Some(p) {
        corners.push(p)
      }
    }
  }
  let tube = if placed.closed {
    Some((low.1.source is Point(_), high.1.source is Point(_)))
  } else {
    None
  }
  let (made, tolerance) = bnet_face(surface, corners, [], tube)
  // the curves along the sides of the face, each with whether it is a ring and its side
  let sides = [(low, placed.closed, 0), (high, placed.closed, 2)]
  if placed.v_ends is Some((a, b)) {
    sides.push((side(a), false, 3))
    sides.push((side(b), false, 1))
  }
  let boundary : Array[(BoundaryCurve, Bool, Int32)] = []
  let seen : Array[@network.CurveId] = []
  for s in sides {
    let ((id, c), ring, k) = s
    if !seen.contains(id) {
      seen.push(id)
      boundary.push((c, ring, k))
    }
  }
  if bnet_flat_corner(surface) is Some(corner) {
    let around = boundary.map(b => b.0)
    if bnet_flat_loop(u.length() + v.length(), around) is Some(face) {
      return face
    }
    raise bnet_flat_refusal(corner, around)
  }
  let inputs : Array[((@values.Vec3, @values.Vec3)?, Double)] = []
  for b in boundary {
    let (c, ring, k) = b
    if c.gap(surface, k, ring) is Some((ends, gap)) {
      if placed.closed && !(gap <= BNET_CROSS) {
        raise bnet_unproved(
          c.label,
          "the bound found, \{bnet_fixed(gap, 3)} mm, is past the \{BNET_CROSS} mm the curves may miss each other by",
        )
      }
      inputs.push((ends, 2.0 * gap))
    }
  }
  if inputs.all(i => i.1 <= tolerance) {
    made
  } else {
    bnet_face(surface, corners, inputs, tube).0
  }
}

///|
/// The refusal of a side whose distance from the surface can't be told.
fn bnet_unproved(label : String, why : String) -> SurfacesError {
  bnet_failed(
    "\{label}: its distance from the surface can't be proved (\{why})",
  )
}

///|
/// The curves `c` is made of, each on `[0, 1]`; None for a point: `input_curves`.
fn BoundaryCurve::exact(
  self : BoundaryCurve,
) -> Array[(Double) -> @values.Vec3?]? raise SurfacesError {
  let out : Array[(Double) -> @values.Vec3?] = []
  let label = self.label
  match self.source {
    Point(_) => return None
    Sketch(plane, segs) =>
      for curve in self.sketch_pieces(plane, segs) {
        let piece : BnetPiece = { curve, interval: (0.0, 1.0), }
        out.push(t => piece.along(t))
      }
    Points(points) =>
      for i in 1..<points.length() {
        let (a, b) = (points[i - 1], points[i])
        if a.dist(b) > 0.0 {
          out.push(t => Some(a + (b - a).scale(t)))
        }
      }
    Path(_, spans) =>
      for s in spans {
        if s.length() is Some(l) && l <= 0.0 {
          continue
        }
        out.push(t => s.along(t).map(p => p.0))
      }
    Edges(body, picks) =>
      for link in bnet_edge_chain(body, picks) {
        let edge = at(body.edges, link.0)
        let curve = edge.parameters()
        if curve is (Polyline(..) | SurfaceIntersection(..)) {
          raise bnet_unproved(label, "a curve has no spline form")
        }
        let piece : BnetPiece = { curve, interval: edge.interval, }
        out.push(t => piece.along(t))
      }
  }
  if out.is_empty() {
    raise bnet_unproved(label, "no curve")
  }
  Some(out)
}

///|
/// The ends of the pieces no other piece shares: `free_ends`.
fn BoundaryCurve::free_ends(
  self : BoundaryCurve,
  curves : Array[(Double) -> @values.Vec3?],
) -> Array[@values.Vec3] raise SurfacesError {
  let ends : Array[@values.Vec3] = []
  for curve in curves {
    for t in [0.0, 1.0] {
      guard curve(t) is Some(p) else {
        raise bnet_unproved(self.label, "an end is not evaluated")
      }
      match ends.search_by(q => q.dist(p) <= BNET_CROSS) {
        Some(i) => {
          // as Rust's `swap_remove`
          let last = ends.length() - 1
          ends[i] = ends[last]
          ends.pop() |> ignore
        }
        None => ends.push(p)
      }
    }
  }
  ends
}

///|
/// The ends of a side's curve (None for a ring) and how far it is from side `k` of the surface;
/// None for a point: `input_gap`.
fn BoundaryCurve::gap(
  self : BoundaryCurve,
  s : @network.NetSurface,
  k : Int32,
  ring : Bool,
) -> ((@values.Vec3, @values.Vec3)?, Double)? raise SurfacesError {
  guard self.exact() is Some(curves) else { return None }
  let ends = if ring {
    None
  } else {
    match self.free_ends(curves) {
      [a, z] => Some((a, z))
      _ => raise bnet_unproved(self.label, "its ends")
    }
  }
  let side = at(bnet_sides(s), k)
  let curve : @brep.Curve = Spline(knots=side.knots, points=side.points)
  let whole = side.interval()
  // an odd count, so that the points fall between the knots of a surface through even ones
  let steps = (512 / curves.length()).clamp(min=5, max=61) | 1
  let mut gap = 0.0
  for c in curves {
    for i in 0..<=steps {
      guard c(i.to_double() / steps.to_double()) is Some(p) else {
        raise bnet_unproved(self.label, "the surface's gap is not enclosed")
      }
      gap = fmax(gap, nearest_on(curve, whole, p).1)
    }
  }
  Some((ends, gap))
}

///|
/// The first corner of the surface where its two directions run parallel, within half a degree:
/// `face_flat_corners`.
fn bnet_flat_corner(
  s : @network.NetSurface,
) -> @values.Vec3? raise SurfacesError {
  let surface : @brep.Surface = Spline(
    u_knots=s.u_knots,
    v_knots=s.v_knots,
    points=s.points,
  )
  let ((a, b), (c, d)) = bnet_box(surface)
  for uv in [(a, c), (a, d), (b, c), (b, d)] {
    let (p, su, sv) = surface_at(surface, uv.0, uv.1)
    let (lu, lv) = (su.len(), sv.len())
    if !(lu > 1.0e-10 && lv > 1.0e-10) {
      continue
    }
    if su.cross(sv).len() <= @det.sin(0.5 * PI / 180.0) * lu * lv {
      return Some(p)
    }
  }
  None
}

///|
/// The refusal of a surface with a flat corner, naming the two sides that meet there.
fn bnet_flat_refusal(
  corner : @values.Vec3,
  boundary : Array[BoundaryCurve],
) -> SurfacesError raise SurfacesError {
  let named = []
  for c in boundary {
    guard c.exact() is Some(curves) else { continue }
    if c.free_ends(curves).any(p => p.dist(corner) <= BNET_CROSS) {
      named.push(c.label)
    }
  }
  let place = bnet_places(
    v3(
      bnet_thousandth(corner.x),
      bnet_thousandth(corner.y),
      bnet_thousandth(corner.z),
    ),
  )
  let sides = match named {
    [a, b] => "\{a} and \{b} meet tangent to each other at \{place}"
    _ => "two sides meet tangent to each other at \{place}"
  }
  Refused(
    "boundary surface: \{sides}, so the surface's two directions run parallel at that corner, which the kernel's check (and so Stitch) refuses. Give sides that meet at an angle at every corner, or, for a flat loop, use Patch",
  )
}

///|
/// The flat face inside a loop of sketch curves of one plane, where the network has no other
/// curves: `flat_loop`.
fn bnet_flat_loop(
  curves : Int32,
  boundary : Array[BoundaryCurve],
) -> Made? raise SurfacesError {
  if curves != boundary.length() {
    return None
  }
  let mut plane : @values.Plane? = None
  let left : Array[Array[@values.Seg2]] = []
  for c in boundary {
    match c.source {
      Sketch(p, segs) => {
        if plane is Some(q) {
          if q != p {
            return None
          }
        } else {
          plane = Some(p)
        }
        left.push(segs)
      }
      Point(_) => ()
      _ => return None
    }
  }
  guard plane is Some(plane) && !left.is_empty() else { return None }
  let segs = left.remove(0).copy()
  while !left.is_empty() {
    guard segs.last() is Some(last) else { return None }
    let end = last.end()
    let mut next = None
    for i, side in left {
      guard side is [a, ..] && side.last() is Some(z) else { return None }
      if a.start().dist2(end) <= BNET_CROSS {
        next = Some((i, false))
        break
      }
      if z.end().dist2(end) <= BNET_CROSS {
        next = Some((i, true))
        break
      }
    }
    guard next is Some((i, reversed)) else { return None }
    let side = at(left, i)
    // as Rust's `swap_remove`
    let last = left.length() - 1
    left[i] = left[last]
    left.pop() |> ignore
    if reversed {
      segs.append(side.rev().map(s => s.turned_back()))
    } else {
      segs.append(side)
    }
  }
  guard segs is [first, ..] && segs.last() is Some(last) else { return None }
  if !(first.start().dist2(last.end()) <= BNET_CROSS) {
    return None
  }
  Some(patch(plane, { outer: { segs, }, holes: [], }))
}

///|
/// The tolerance of an edge of a face `size` across: `default_tolerance`.
fn bnet_tolerance(size : Double) -> Double {
  fmax(size * 1.0e-6, 1.0e-5)
}

///|
/// A side of the surface's domain: its curve, the corners it runs between, whether the face's
/// loop runs along it, and where it is in the domain.
priv struct BnetSide {
  knots : Array[Double]
  points : Array[@values.Vec3]
  ends : (Int32, Int32)
  forward : Bool
  uv : (Double) -> @values.Vec2
}

///|
fn BnetSide::interval(self : BnetSide) -> (Double, Double) raise SurfacesError {
  let n = self.points.length()
  (at(self.knots, self.knots.length() - n - 1), at(self.knots, n))
}

///|
fn bnet_sides(s : @network.NetSurface) -> Array[BnetSide] raise SurfacesError {
  let last = s.points.length() - 1
  let width = at(s.points, 0).length() - 1
  if last < 1 || width < 1 || s.points.any(r => r.length() != width + 1) {
    raise bnet_failed("control net")
  }
  let surface : @brep.Surface = Spline(
    u_knots=s.u_knots,
    v_knots=s.v_knots,
    points=s.points,
  )
  let ((u0, u1), (v0, v1)) = bnet_box(surface)
  [
    {
      knots: s.u_knots,
      points: s.points.map(r => r[0]),
      ends: (0, 1),
      forward: true,
      uv: t => v2(t, v0),
    },
    {
      knots: s.v_knots,
      points: s.points[last],
      ends: (1, 2),
      forward: true,
      uv: t => v2(u1, t),
    },
    {
      knots: s.u_knots,
      points: s.points.map(r => r[width]),
      ends: (3, 2),
      forward: false,
      uv: t => v2(t, v1),
    },
    {
      knots: s.v_knots,
      points: s.points[0],
      ends: (0, 3),
      forward: false,
      uv: t => v2(u0, t),
    },
  ]
}

///|
/// The face of a network's surface, and the tolerance of its edges where `inputs` ask for no
/// more: `face_of`. Its sides are split at the `corners` on them. A side drawn into a point is
/// left out. A `tube` (closed round in u) has one seam edge, used twice, and a ring at either
/// end but where `tube` says that end is a point.
fn bnet_face(
  s : @network.NetSurface,
  corners : Array[@values.Vec3],
  inputs : Array[((@values.Vec3, @values.Vec3)?, Double)],
  tube : (Bool, Bool)?,
) -> (Made, Double) raise SurfacesError {
  let sides = bnet_sides(s)
  let last = s.points.length() - 1
  let width = at(s.points, 0).length() - 1
  let c = [
    s.points[0][0],
    s.points[last][0],
    s.points[last][width],
    s.points[0][width],
  ]
  let mut size = 0.0
  for p in c {
    size = fmax(size, p.dist(c[0]))
  }
  size = fmax(size, 1.0)
  let collapsed = match tube {
    Some((low, high)) => [low, false, high, false]
    None => sides.map(x => c[x.ends.0].dist(c[x.ends.1]) <= size * 1.0e-9)
  }
  let ring = (k : Int32) => tube is Some(_) && (k == 0 || k == 2)
  if collapsed.filter(x => !x).length() < 2 {
    raise bnet_unsupported("a boundary surface with fewer than two sides left")
  }
  let vertex_of = [0, 1, 2, 3]
  for _ in 0..<4 {
    for k, side in sides {
      if collapsed[k] || ring(k) {
        let (a, z) = side.ends
        let low = Int32::min(vertex_of[a], vertex_of[z])
        vertex_of[a] = low
        vertex_of[z] = low
      }
    }
  }
  let base = bnet_tolerance(size)
  let side_tolerance = sides.mapi((k, side) => {
    let (a, z) = side.ends
    let near = (p : @values.Vec3, i : Int32) => p.dist(c[i]) <= BNET_CROSS
    let mut t = base
    for input in inputs {
      let here = match input.0 {
        Some((p, q)) => (near(p, a) && near(q, z)) || (near(p, z) && near(q, a))
        None => ring(k)
      }
      if here {
        t = fmax(t, input.1)
      }
    }
    t
  })
  let corner_tolerance = [base, base, base, base]
  for k, side in sides {
    if !collapsed[k] {
      for i in [side.ends.0, side.ends.1] {
        let j = vertex_of[i]
        corner_tolerance[j] = fmax(corner_tolerance[j], side_tolerance[k])
      }
    }
  }
  let net = Net::new(base)
  for i, p in c {
    net.vertices.push({ point: p, tolerance: corner_tolerance[i], })
  }
  let uses : Array[NUse] = []
  let built : Array[Array[(Int32, (Double, Double))]] = [[], [], [], []]
  for k, side in sides {
    if collapsed[k] {
      continue
    }
    let pieces : Array[NUse] = []
    if tube is Some(_) && k == 3 {
      for b in built[1] {
        let (edge, w) = b
        pieces.push({
          edge,
          forward: side.forward,
          pcurve: uv_line((side.uv)(w.0), (side.uv)(w.1), w),
        })
      }
    } else {
      let tolerance = side_tolerance[k]
      let curve : @brep.Curve = Spline(knots=side.knots, points=side.points)
      let whole = side.interval()
      let cuts = bnet_cuts(curve, whole, corners, BNET_CUT_MARGIN, ring(k))
      let cuts = if ring(k) {
        bnet_long_enough(cuts, curve, whole, tolerance)
      } else {
        cuts
      }
      let mut from = whole.0
      let mut start = vertex_of[side.ends.0]
      let stops = cuts.map(x => (x.0, Some(x.1)))
      stops.push((whole.1, None))
      for stop in stops {
        let end = match stop.1 {
          Some(p) => {
            net.vertices.push({ point: p, tolerance, })
            net.vertices.length() - 1
          }
          None => vertex_of[side.ends.1]
        }
        let w = (from, stop.0)
        let edge = net.edges.length()
        built[k].push((edge, w))
        net.edges.push({
          curve,
          nurbs: None,
          interval: w,
          ends: (start, end),
          tolerance,
        })
        pieces.push({
          edge,
          forward: side.forward,
          pcurve: uv_line((side.uv)(w.0), (side.uv)(w.1), w),
        })
        from = stop.0
        start = end
      }
    }
    if !side.forward {
      pieces.rev_in_place()
    }
    uses.append(pieces)
  }
  let surface : @brep.Surface = Spline(
    u_knots=s.u_knots,
    v_knots=s.v_knots,
    points=s.points,
  )
  net.faces.push({
    surface,
    nurbs: None,
    domain: bnet_box(surface),
    loops: [uses],
    forward: true,
    from: { origins: [], change: Generated, },
  })
  (net.made(), base)
}

///|
/// The points of `corners` on a side's curve strictly between its ends, with their parameters,
/// in order: `cuts_on`.
fn bnet_cuts(
  curve : @brep.Curve,
  interval : (Double, Double),
  corners : Array[@values.Vec3],
  margin : Double,
  ring : Bool,
) -> Array[(Double, @values.Vec3)] raise SurfacesError {
  let samples = 256
  let (t0, t1) = interval
  let margin = (t1 - t0) * margin
  let place = (i : Int32) => {
    t0 + (t1 - t0) * i.to_double() / samples.to_double()
  }
  if corners.is_empty() {
    return []
  }
  let marks = Array::makei(samples + 1, i => curve_at(curve, place(i)).0)
  let g = 0.5 * (5.0.sqrt() - 1.0)
  let cuts = []
  for p in corners {
    let far = (t : Double) => curve_at(curve, t).0.dist(p)
    let nearest = (i : Int32) => {
      let mut lo = place(Int32::max(i - 1, 0))
      let mut hi = place(Int32::min(i + 1, samples))
      for _ in 0..<80 {
        let (x, y) = (hi - g * (hi - lo), lo + g * (hi - lo))
        if far(x) < far(y) {
          hi = y
        } else {
          lo = x
        }
      }
      let t = 0.5 * (lo + hi)
      if t > t0 + margin && t < t1 - margin && far(t) <= BNET_CROSS {
        Some((t, curve_at(curve, t).0))
      } else {
        None
      }
    }
    let mut i = 0
    for k, q in marks {
      if q.dist(p) < marks[i].dist(p) {
        i = k
      }
    }
    let found = match nearest(i) {
      Some(cut) => Some(cut)
      None =>
        if ring && (i == 0 || i == samples) {
          nearest(if i == 0 { samples } else { 0 })
        } else {
          None
        }
    }
    if found is Some(cut) {
      cuts.push(cut)
    }
  }
  cuts.sort_by((a, b) => a.0.compare(b.0))
  let out : Array[(Double, @values.Vec3)] = []
  for cut in cuts {
    if !(out.last() is Some(before) && (cut.0 - before.0).abs() <= margin) {
      out.push(cut)
    }
  }
  out
}

///|
/// The cuts of a ring but those that would leave a piece no longer than `least`: `long_enough`.
fn bnet_long_enough(
  cuts : Array[(Double, @values.Vec3)],
  curve : @brep.Curve,
  interval : (Double, Double),
  least : Double,
) -> Array[(Double, @values.Vec3)] raise SurfacesError {
  let piece : BnetPiece = { curve, interval, }
  let mut from = interval.0
  let out = []
  for cut in cuts {
    if piece.length((from, cut.0)) > least &&
      piece.length((cut.0, interval.1)) > least {
      from = cut.0
      out.push(cut)
    }
  }
  out
}

///|
/// The face without the vertices that part an edge no longer than `BNET_CROSS` from a side: the
/// sewing takes that edge's two ends for one point.
fn bnet_without_specks(body : @brep.Brep) -> @brep.Brep raise SurfacesError {
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  let mut changed = false
  for f in net.faces {
    for li, l in f.loops {
      let uses = l.copy()
      let mut i = 0
      while uses.length() > 2 && i < uses.length() {
        let u = uses[i]
        let e = at(net.edges, u.edge)
        let piece : BnetPiece = { curve: e.parameters(), interval: e.interval, }
        if piece.length(e.interval) > BNET_CROSS {
          i += 1
          continue
        }
        // the piece beside it on the same curve
        let mut other = -1
        for j, w in uses {
          let o = at(net.edges, w.edge)
          if j != i &&
            w.forward == u.forward &&
            o.curve == e.curve &&
            (o.interval.1 == e.interval.0 || o.interval.0 == e.interval.1) {
            other = j
          }
        }
        if other < 0 {
          i += 1
          continue
        }
        let w = uses[other]
        let o = at(net.edges, w.edge)
        let (first, second) = if o.interval.1 == e.interval.0 {
          ((o, w), (e, u))
        } else {
          ((e, u), (o, w))
        }
        let whole = (first.0.interval.0, second.0.interval.1)
        put(net.edges, w.edge, {
          ..o,
          interval: whole,
          ends: (first.0.ends.0, second.0.ends.1),
        })
        let from = pcurve_at(first.1.pcurve, whole.0).0
        let to = pcurve_at(second.1.pcurve, whole.1).0
        uses[other] = { ..w, pcurve: uv_line(from, to, whole), }
        uses.remove(i) |> ignore
        changed = true
      }
      f.loops[li] = uses
    }
  }
  if changed {
    net.finish().0
  } else {
    body
  }
}

///|
/// `made`, a boundary surface, sewn into `target` along the edges they share: a solid where it
/// closes the gap. Operand 0 of the faces' history is `target`, operand 1 `made`.
pub fn boundary_join(
  target : @brep.Brep,
  made : @brep.Brep,
) -> Made raise SurfacesError {
  let made = bnet_without_specks(made)
  let joined = stitch([target, made], BNET_CROSS)
  if joined.body.edges.length() == target.edges.length() + made.edges.length() {
    raise Refused("the surface shares no edge with the body it joins")
  }
  joined
}
