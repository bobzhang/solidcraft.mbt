// Ported from crates/kernel-solidcore/src/build.rs (the checks and plans of an extrusion),
// crates/doc/src/eval.rs (`named_extrude`) and
// solidcore-kernel/src/primitive/primitive_creation/p1/primitives.rs
// (`linear_sweep_with_cap`).

///|
/// An extrusion refused, with the original's message.
#derive(Eq, @debug.Debug)
pub(all) suberror ExtrudeError {
  /// The input is refused.
  Invalid(String)
  /// The body can't be built.
  Failed(String)
}

///|
/// An extruded body.
#derive(Eq, @debug.Debug)
pub(all) struct Extruded {
  brep : @brep.Brep
  /// What each face of `brep` comes from, by its number.
  origins : Array[FaceOrigin]
}

///|
extend Loop2 with @profile.Loop2Geom::{is_ccw, reversed}

///|
extend Region2 with @profile.Region2Geom::{area}

///|
extend Seg2 with @profile.Seg2Geom::{start, end}

///|
extend Vec2 with @geom.Vec2Geom::{cross, dist, dot, len}

///|
extend Plane with @geom.PlaneGeom::{normal, offset, to_world}

///|
using @values {type Loop2, type Region2, type Seg2, type Plane}

///|
const BUILD_PARAMETER_LIMIT : Double = 1.0e7

///|
fn finite(x : Double, what : String) -> Double raise ExtrudeError {
  if !(x.is_nan() || x.is_inf()) && x.abs() < BUILD_PARAMETER_LIMIT {
    x
  } else {
    raise Invalid("\{what} = \{x}")
  }
}

///|
/// Extrudes each region from `start` to `end` (either way round) along the plane's normal,
/// each on its own: regions that touch or overlap give bodies that do, as in the original.
///
/// Lines that carry on one another make one wall, and so do free-form segments of one degree
/// that `one_curve` says are pieces of one curve; by default no two are.
pub fn extrude_regions(
  plane : Plane,
  regions : ArrayView[Region2],
  start : Double,
  end : Double,
  one_curve~ : (Seg2, Seg2) -> Bool = (_, _) => false,
  sheet? : Int32,
) -> Array[Extruded] raise ExtrudeError {
  if !frame_ok(plane) {
    raise Invalid("extrude frame is not finite and orthonormal")
  }
  let (start, end) = (finite(start, "start"), finite(end, "end"))
  let (lo, hi) = if end >= start { (start, end) } else { (end, start) }
  if hi - lo < 1.0e-6 {
    raise Invalid("extrude distance is zero")
  }
  if regions.length() == 0 {
    raise Invalid("no profile selected")
  }
  let out = []
  for r in regions {
    region_ok(r)
    region_fits(r)
    // A distant plane's rounding would tilt the caps: the body is made on the XY plane
    // and moved.
    let body = swept(whole_sides(r, one_curve), lo, hi - lo, sheet?)
    out.push(body.placed(plane))
  }
  out
}

///|
/// Extrudes one region (`extrude_regions`). `sheet`: only the walls of so many first segments
/// of the outer loop are wanted, the rest close it; no rounding of theirs reaches the sheet.
pub fn extrude_region(
  plane : Plane,
  region : Region2,
  start : Double,
  end : Double,
  one_curve~ : (Seg2, Seg2) -> Bool = (_, _) => false,
  sheet? : Int32,
) -> Extruded raise ExtrudeError {
  match extrude_regions(plane, [region], start, end, one_curve~, sheet?) {
    [body, ..] => body
    [] => raise Invalid("no profile selected")
  }
}

///|
/// The pieces swept from the XY plane at height `from` for `distance` along z.
fn swept(
  loops : Array[Array[Piece]],
  from : Double,
  distance : Double,
  sheet? : Int32,
) -> Extruded raise ExtrudeError {
  let base = @values.plane_xy.offset(from)
  let profile = []
  for l, pieces in loops {
    let row = []
    for run in runs(broken_at_seams(base, pieces)) {
      let (curve, numbers) = run_curve(base, run)
      for part in curve.wall_parts() {
        row.push((part, Side(loop_=l, segments=numbers)))
      }
    }
    profile.push(row)
  }
  let up = axis_z.scale(distance)
  let top = profile.map(row => row.map(c => c.0.moved(up)))
  prism(profile, top, axis_z, distance, sheet?)
}

///|
/// The body between a closed profile and its copy `top`, `distance` along `dir`.
fn prism(
  profile : Array[Array[(EdgeCurve, FaceOrigin)]],
  top : Array[Array[EdgeCurve]],
  dir : Vec3,
  distance : Double,
  sheet? : Int32,
) -> Extruded raise ExtrudeError {
  let work = Work::new(sheet?)
  for row in profile {
    for wall in row {
      work.add_wall(wall.0, dir, distance, wall.1)
    }
  }
  work.add_cap(profile.map(row => row.map(c => c.0)), StartCap)
  work.add_cap(top, EndCap)
  work.glue_vertices()
  guard work.glue_edges() is Some(start) &&
    work.edges.all(e => !e.alive || (e.uses.length() == 2 && !e.at_a_point())) else {
    raise Failed("SMLib extrude: the result is not a closed solid")
  }
  guard work.record(work.face_order(start)) is Some(out) else {
    raise Failed("SMLib extrude: a face has an edge off its surface")
  }
  out
}

///|
/// Whether both ends are one vertex though the curve doesn't come back: a side of the profile shorter
/// than vertices are told apart by, whose wall has shrunk to a line.
fn WorkEdge::at_a_point(self : WorkEdge) -> Bool {
  let span = self.curve.span()
  self.start == self.end &&
  distance(self.curve.eval(span.lo), self.curve.eval(span.at(0.5))) < BODY_TOL
}

///|
fn EdgeCurve::wall_parts(self : EdgeCurve) -> Array[EdgeCurve] {
  match self {
    Free(c) =>
      c
      .wall_parts()
      .iter()
      .flat_map(part => part.gentle_parts().iter())
      .map(part => Free(part))
      .collect()
    _ => [self]
  }
}

///|
/// The wall over `curve` along `dir`, its normal the curve's tangent crossed with `dir`.
fn Work::add_wall(
  self : Work,
  curve : EdgeCurve,
  dir : Vec3,
  distance : Double,
  origin : FaceOrigin,
) -> Unit raise ExtrudeError {
  match curve {
    Straight(l) => {
      let v = l.end - l.start
      let len = @geom.vector_length(v)
      // the plane under a very short wall is wider than the wall
      let (scale, u_max) = if len > 0.0 && len <= 2.0 * BODY_TOL {
        let wide = 10.0 * BODY_TOL
        (wide, len / wide)
      } else {
        (len, 1.0)
      }
      let flat = Flat::new(l.start, unit_or_z(v), dir, scale, distance)
      let flat = { ..flat, u: { lo: 0.0, hi: u_max, }, }
      let side = (u0 : Double, v0 : Double, u1 : Double, v1 : Double, knots) => {
        match LineCurve::segment(flat.point(u0, v0), flat.point(u1, v1)) {
          Some(line) =>
            Some(
              (
                Straight({ ..line, knots, }),
                uv_line({ x: u0, y: v0, }, { x: u1, y: v1, }, knots),
              ),
            )
          None => None
        }
      }
      guard side(0.0, 0.0, 0.0, 1.0, flat.v) is Some((left, left_uv)) &&
        side(0.0, 0.0, u_max, 0.0, flat.u) is Some((low, low_uv)) &&
        side(u_max, 0.0, u_max, 1.0, flat.v) is Some((right, right_uv)) &&
        side(0.0, 1.0, u_max, 1.0, flat.u) is Some((high, high_uv)) else {
        raise Failed("SMLib extrude: a wall has no size")
      }
      self.add_face(
        origin,
        Flat(flat),
        true,
        [
          [
            (left, false, left_uv),
            (low, true, low_uv),
            (right, true, right_uv),
            (high, false, high_uv),
          ],
        ],
        false,
      )
    }
    Free(c) if c.is_linear(EFF_ZERO) => {
      guard LineCurve::segment(c.first(), c.last()) is Some(line) else {
        raise Failed("SMLib extrude: a wall has no size")
      }
      self.add_wall(Straight(line), dir, distance, origin)
    }
    Circular(arc) => self.add_round(arc, dir, distance, origin)
    Free(c) => {
      if c.rational && c.round() is Some(arc) {
        self.add_round(arc, dir, distance, origin)
        return
      }
      let wall = Ruled::new(c, dir, distance)
      self.add_curved(
        origin,
        Swept(wall),
        true,
        (wall.curve.span(), wall.v),
        (Free(wall.side(false)), Free(wall.side(true))),
        (Free(wall.curve), Free(wall.top())),
        wall.closed(),
      )
    }
  }
}

///|
fn Work::add_round(
  self : Work,
  arc : Round,
  dir : Vec3,
  distance : Double,
  origin : FaceOrigin,
) -> Unit {
  let (frame, sweep) = arc.wall_frame(dir)
  let wall = Cylinder::new(frame, arc.radius, sweep, distance)
  self.add_curved(
    origin,
    Curved(wall),
    arc.at.z().dot(dir) > 0.0,
    (wall.u(), wall.v),
    (Straight(wall.side(false)), Straight(wall.side(true))),
    (Circular(wall.ring_at(wall.low)), Circular(wall.ring_at(wall.high))),
    wall.closed(),
  )
}

///|
/// A wall with its natural edges: the sides at its first and last u, and its bottom and top.
/// A closed one has one side, used twice.
fn Work::add_curved(
  self : Work,
  origin : FaceOrigin,
  surface : FaceSurface,
  outward : Bool,
  domain : (Span, Span),
  sides : (EdgeCurve, EdgeCurve),
  rims : (EdgeCurve, EdgeCurve),
  closed : Bool,
) -> Unit {
  let (u, v) = domain
  let side = (c : EdgeCurve, along, u0 : Double, v0, u1 : Double, v1) => {
    (c, along, uv_line({ x: u0, y: v0, }, { x: u1, y: v1, }, c.span()))
  }
  self.add_face(
    origin,
    surface,
    outward,
    [
      [
        side(sides.0, false, u.lo, v.lo, u.lo, v.hi),
        side(rims.0, true, u.lo, v.lo, u.hi, v.lo),
        side(sides.1, true, u.hi, v.lo, u.hi, v.hi),
        side(rims.1, false, u.lo, v.hi, u.hi, v.hi),
      ],
    ],
    false,
    seam=closed,
  )
}

///|
fn Work::add_cap(
  self : Work,
  loops : Array[Array[EdgeCurve]],
  origin : FaceOrigin,
) -> Unit raise ExtrudeError {
  guard cap_plane(loops) is Some(flat) else {
    raise Failed("SMLib extrude: the profile has no plane")
  }
  let surface : FaceSurface = Flat(flat)
  self.add_face(
    origin,
    surface,
    origin == EndCap,
    loops.map(row => row.map(c => (c, true, surface.drop_curve(c)))),
    true,
  )
}

///|
/// The place and the angle of the cylinder over an arc swept along `dir`: its axis along
/// `dir`, its start where the arc starts or, seen the other way, ends (`square_to_sweep`,
/// `arc_sweep_cylinder`).
fn Round::wall_frame(self : Round, dir : Vec3) -> (Place, Double) {
  let zero = 1.0e-9 *
    (
      1.0 +
      fmax(max_dimension(self.nurb.first()), max_dimension(self.nurb.last()))
    )
  let mut frame = self.at.squared_to(dir, self.nurb, self.radius, zero)
  let against = dir.dot(frame.z()) < 0.0
  let whole = self.sweep > 360.0 - BODY_TOL
  if !whole {
    let turn = if against { self.sweep } else { 0.0 }
    frame = frame.turned(turn * PI / 180.0, frame.z())
  }
  if against {
    frame = frame.turned(180.0 * PI / 180.0, frame.x)
  }
  (frame, if whole { 360.0 } else { self.sweep })
}

///|
/// The place with its axis made exactly along the sweep where a curve on it lies square to
/// that within `zero` (`square_to_sweep`).
fn Place::squared_to(
  self : Place,
  dir : Vec3,
  curve : Nurb,
  radius : Double,
  zero : Double,
) -> Place {
  let axis = if dir.dot(self.z()) < 0.0 { -dir } else { dir }
  if self.z() == axis {
    return self
  }
  let on_plane = curve.first()
  let spread = axis.x.abs() + axis.y.abs() + axis.z.abs()
  let eps = 2.220446049250313e-16
  let mut axial = 0.0
  for q in curve.points {
    let p = euclid(q, curve.rational)
    let off = (p - on_plane).dot(axis).abs() +
      4.0 * eps * (max_dimension(p) + max_dimension(on_plane)) * spread
    if !(off <= zero) {
      return self
    }
    axial = fmax(axial, off)
  }
  let { origin, x, y, } = self
  let s = x.dot(y).abs()
  let skew = (x.dot(x) - 1.0).abs() +
    (y.dot(y) - 1.0).abs() +
    2.0 * s +
    4.0 * s * s +
    16.0 * eps
  let (xa, ya) = (x.dot(axis), y.dot(axis))
  let t2 = xa * xa + ya * ya
  if !(skew <= 1.0e-6 && t2 <= 0.25) {
    return self
  }
  let m = (xa * ya).abs() / (1.0 - xa * xa).sqrt()
  let across = (radius * (t2 + m + m * m) + 4.0 * radius * skew) *
    (1.0 + 16.0 * eps) +
    64.0 * eps * radius
  if !(axial + across <= zero) {
    return self
  }
  let (_, px, py) = @geom.unit_ortho_vectors(axis, Some(x)) catch {
    _ => return self
  }
  { origin: origin + axis.scale((on_plane - origin).dot(axis)), x: px, y: py, }
}
