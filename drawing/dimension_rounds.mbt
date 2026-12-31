// Ported from `Lookup::sphere`, `torus`, `cone`, `circle_on`, `ray_on`, `sphere_tangent` and
// `torus_tangent` in crates/doc/src/drawing/dimension.rs, `Cone::silhouettes` of measure.rs and
// solidcore's torus_view.rs: the sizes of balls, cones and rounded edges of round parts, read on
// their outlines in a view.

///|
/// The most edges round a surface's faces that its outline is read across.
const MAX_RIM_EDGES : Int32 = 128

///|
/// How far from a face a point of an outline still lies on it.
const ON_FACE : Double = 1.0e-6

///|
/// Cuts closer than this round an outline (radians, or a share of its length) are one.
const SAME_CUT : Double = 1.0e-7

///|
/// A torus: its ring's centre, unit axis and radius, and its tube's radius.
priv struct Ring {
  center : Vec3
  axis : Vec3
  major : Double
  minor : Double
}

///|
/// A cone: its apex, its unit axis into the cone, and the angle between that and its sides.
priv struct Spire {
  apex : Vec3
  axis : Vec3
  half : Double
}

///|
fn ring_of(face : @brep.Face) -> Ring? {
  guard face.surface is Torus(frame~, major_radius~, minor_radius~, ..) &&
    frame_axis(frame) is Some((center, axis)) else {
    return None
  }
  Some({ center, axis, major: major_radius, minor: minor_radius, })
}

///|
fn spire_of(face : @brep.Face) -> Spire? {
  guard hole_surface(face, None) is Some(Cone(apex, axis, half)) else {
    return None
  }
  Some({ apex, axis, half, })
}

///|
fn ball_of(face : @brep.Face) -> (Vec3, Double)? {
  guard hole_surface(face, None) is Some(Ball(center, radius)) else {
    return None
  }
  Some((center, radius))
}

///|
fn same_ball(a : (Vec3, Double), b : (Vec3, Double), tol : Double) -> Bool {
  a.0.dist(b.0) < tol && (a.1 - b.1).abs() < tol
}

///|
fn Spire::same(self : Spire, other : Spire, tol : Double) -> Bool {
  self.apex.dist(other.apex) < tol &&
  self.axis.dot(other.axis) > SAME_WAY &&
  @det.cos(self.half - other.half) > SAME_WAY
}

///|
fn Ring::same(self : Ring, other : Ring, tol : Double) -> Bool {
  self.center.dist(other.center) < tol &&
  self.axis.dot(other.axis).abs() > SAME_WAY &&
  (self.major - other.major).abs() < tol &&
  (self.minor - other.minor).abs() < tol
}

///|
/// The surface `face` lies on, in its body's own frame, with every face of the body on it.
fn[T] Bodies::on_surface(
  self : Bodies,
  face : ModelEdge,
  noun : String,
  of : (@brep.Face) -> T?,
  same : (T, T, Double) -> Bool,
) -> (OnFaces, T) raise DrawingError {
  let (part, brep, found) = self.faces_of(face)
  let tol = surface_tolerance(self.named(part).size())
  let surfaces = brep.faces.map(of)
  guard surfaces[found[0]] is Some(first) else {
    if !is_plain(brep.faces[found[0]]) {
      raise NotYet("a dimension on a face that is held as a spline")
    }
    raise Invalid("face `\{face.name}` isn't a \{noun}")
  }
  let on = (i : Int32) => surfaces[i] is Some(s) && same(first, s, tol)
  if !found.all(on) {
    raise Invalid("face `\{face.name}` is in several pieces now")
  }
  let faces = Array::makei(surfaces.length(), i => i).filter(on)
  (
    {
      part,
      brep,
      caster: self.caster(part, brep),
      faces,
      tol,
      named: self.named(part),
      known: Map([]),
    },
    first,
  )
}

///|
/// The edges where the faces meet another face or none.
fn OnFaces::rim(self : OnFaces) -> Array[Int32] {
  self
  .edges()
  .filter(e => {
    let uses = self.brep.edges[e].uses
    uses.length() < 2 || uses.any(u => !self.faces.contains(u.face))
  })
}

///|
/// Where edge `e` meets the plane through `on` with the unit `normal`, and its ends when it runs
/// within the plane.
fn edge_crossings(
  named : @build.NamedEdges,
  e : Int32,
  on : Vec3,
  normal : Vec3,
  tol : Double,
) -> Array[Vec3] {
  let height = (p : Vec3) => (p - on).dot(normal)
  let out = []
  if named.is_circle(e) && named.round(e) is Some(arc) {
    let from = arc.start - arc.center
    let side = arc.axis.cross(from)
    let (a, b, c) = (height(arc.center), from.dot(normal), side.dot(normal))
    let wide = (b * b + c * c).sqrt()
    if wide <= tol {
      if a.abs() <= tol {
        out.append([arc.start, arc.end])
      }
      return out
    }
    if a.abs() > wide + tol {
      return out
    }
    let middle = @det.atan2(c, b)
    let half = @det.acos(fmax(-1.0, fmin(1.0, -a / wide)))
    for at in [middle + half, middle - half] {
      let at = rem_euclid(at, TAU)
      let slack = tol / fmax(arc.radius, tol)
      if at <= arc.angle + slack || at >= TAU - slack {
        out.push(
          arc.center + from.scale(@det.cos(at)) + side.scale(@det.sin(at)),
        )
      }
    }
    return out
  }
  let points = named.points(e, FINE)
  let n = points.length()
  if n < 2 {
    return out
  }
  if points.all(p => height(p).abs() <= tol) {
    out.append([points[0], points[n - 1]])
    return out
  }
  for k, p in points {
    if height(p).abs() <= tol {
      out.push(p)
    }
    guard k > 0 else { continue }
    let q = points[k - 1]
    let (a, b) = (height(q), height(p))
    if !(a * b < 0.0) || a.abs() <= tol || b.abs() <= tol {
      continue
    }
    let t = a / (a - b)
    // Between the steps, by the parabola through a third point.
    let (r, x) = if k + 1 < n {
      (points[k + 1], 2.0)
    } else if k >= 2 {
      (points[k - 2], -1.0)
    } else {
      out.push(q + (p - q).scale(t))
      continue
    }
    // `q + (p - q) t + bend t (t - 1)` is at `r` where t is `x`.
    let bend = (r - q - (p - q).scale(x)).scale(1.0 / (x * (x - 1.0)))
    let c = bend.dot(normal)
    let mut t = t
    for _ in 0..<8 {
      let slope = b - a + c * (2.0 * t - 1.0)
      if slope == 0.0 {
        break
      }
      t = fmax(
        0.0,
        fmin(1.0, t - (a + (b - a) * t + c * t * (t - 1.0)) / slope),
      )
    }
    out.push(q + (p - q).scale(t) + bend.scale(t * (t - 1.0)))
  }
  out
}

///|
const FREE_FACE : String = "telling what lies on a free-form face"

///|
/// Whether a point, in the body's own frame, lies on one of the faces.
fn OnFaces::holds(
  self : OnFaces,
  p : Vec3,
  tol : Double,
) -> Bool raise DrawingError {
  for f in self.faces {
    let on = self.caster.on_face(f, p, tol) catch { e => raise kernel_said(e) }
    if on {
      return true
    }
    if self.knows(f) {
      continue
    }
    guard ball_of(self.brep.faces[f]) is Some((center, radius)) else {
      raise NotYet(FREE_FACE)
    }
    if (p.dist(center) - radius).abs() > tol {
      continue
    }
    guard self.within_patch(f, center, p) is Some(within) else {
      raise NotYet(FREE_FACE)
    }
    if within {
      return true
    }
  }
  false
}

///|
/// Whether the caster finds the points of a face, which it doesn't on every spline form: those of
/// its edges are on it.
fn OnFaces::knows(self : OnFaces, f : Int32) -> Bool {
  if self.known.get(f) is Some(known) {
    return known
  }
  let edges = { ..self, faces: [f], }.edges()
  let known = (edges.is_empty() ||
  edges.any(e => {
    match self.named.points(e, 3) {
      [_, middle, ..] => self.caster.on_face(f, middle, 1.0e-3)
      _ => false
    }
  })) catch {
    _ => false
  }
  self.known[f] = known
  known
}

///|
/// Whether `p` is seen from the centre of a ball within the edges of patch `f` of it, or on them;
/// none where the patch isn't well within half the ball.
fn OnFaces::within_patch(
  self : OnFaces,
  f : Int32,
  center : Vec3,
  p : Vec3,
) -> Bool? {
  let least = 0.05
  let lines = []
  let mut sum = vec3(0.0, 0.0, 0.0)
  for e in { ..self, faces: [f], }.edges() {
    let line = []
    for q in self.named.points(e, RIM_STEPS) {
      guard (q - center).normalized() is Some(way) else { return None }
      line.push(way)
      sum = sum + way
    }
    lines.push(line)
  }
  guard !lines.is_empty() &&
    sum.normalized() is Some(middle) &&
    (p - center).normalized() is Some(at) &&
    lines.all(line => line.all(q => q.dot(middle) > least)) else {
    return None
  }
  if at.dot(middle) <= least {
    return Some(false)
  }
  if !clear_of(lines, at, 1.0e-5, slack=0.005) {
    return Some(true)
  }
  // Great circles are straight lines on the plane square to the middle.
  let aside = if middle.x.abs() < 0.9 {
    vec3(1.0, 0.0, 0.0)
  } else {
    vec3(0.0, 1.0, 0.0)
  }
  guard middle.cross(aside).normalized() is Some(u) else { return None }
  let v = middle.cross(u)
  let flat = (q : Vec3) => {
    let far = q.dot(middle)
    vec2(q.dot(u) / far, q.dot(v) / far)
  }
  let at = flat(at)
  let mut inside = false
  for line in lines {
    for i in 1..<line.length() {
      let (a, b) = (flat(line[i - 1]), flat(line[i]))
      if (a.y > at.y) != (b.y > at.y) &&
        at.x < a.x + (b.x - a.x) * ((at.y - a.y) / (b.y - a.y)) {
        inside = !inside
      }
    }
  }
  Some(inside)
}

///|
/// How near a point where an edge crosses an outline's plane is to the outline.
fn OnFaces::near(self : OnFaces, size : Double) -> Double {
  fmax(self.tol, 1.0e-5 * (1.0 + size))
}

///|
fn OnFaces::rim_of(
  self : OnFaces,
  noun : String,
  give : String,
) -> Array[Int32] raise DrawingError {
  let rim = self.rim()
  require(
    rim.length() <= MAX_RIM_EDGES,
    "the \{noun}'s faces end at more than \{MAX_RIM_EDGES} edges: give \{give} another way",
  )
  rim
}

///|
/// Each cut once, least first.
fn cuts_once(cuts : Array[Double], tol : Double) -> Array[Double] {
  cuts.sort()
  let out : Array[Double] = []
  for t in cuts {
    if !(out.last() is Some(last) && t - last <= tol) {
      out.push(t)
    }
  }
  out
}

///|
/// The longest arc on the faces of the circle about `center` that lies flat on the view `seen` (in
/// the body's own frame): its start and its sweep.
fn OnFaces::circle_on(
  self : OnFaces,
  named : @build.NamedEdges,
  seen : Plane,
  center : Vec3,
  radius : Double,
  noun : String,
) -> (Double, Double)? raise DrawingError {
  let normal = seen.x.cross(seen.y)
  let cuts = []
  for e in self.rim_of(noun, "a radius") {
    for p in edge_crossings(named, e, center, normal, self.tol) {
      if (p.dist(center) - radius).abs() <= self.near(radius) {
        let off = p - center
        cuts.push(rem_euclid(@det.atan2(off.dot(seen.y), off.dot(seen.x)), TAU))
      }
    }
  }
  let cuts = cuts_once(cuts, SAME_CUT)
  if cuts.length() > 1 && cuts[0] + TAU - cuts[cuts.length() - 1] <= SAME_CUT {
    ignore(cuts.pop())
  }
  let arcs = match cuts {
    [] => [(0.0, TAU)]
    [one] => [(one, TAU)]
    _ =>
      cuts.mapi((i, a) => {
        (a, rem_euclid(cuts[(i + 1) % cuts.length()] - a, TAU))
      })
  }
  let pieces = []
  for arc in arcs {
    let (start, sweep) = arc
    let middle = circle_point(center, seen, radius, start + sweep / 2.0)
    pieces.push((start, sweep, self.holds(middle, ON_FACE)))
  }
  longest_run(pieces, true)
}

///|
/// The longest piece on the body of the ray from the cone's apex along the unit `way`, one of its
/// sides: how far from the apex it starts and ends.
fn OnFaces::ray_on(
  self : OnFaces,
  named : @build.NamedEdges,
  cone : Spire,
  way : Vec3,
) -> (Double, Double)? raise DrawingError {
  guard way.cross(cone.axis).normalized() is Some(normal) else {
    raise Invalid("the cone's silhouette runs along its axis")
  }
  let from = named.ends(0).map(ends => ends.0).unwrap_or(cone.apex)
  let reach = cone.apex.dist(from) + 2.0 * named.size()
  let cuts = [0.0, reach]
  for e in self.rim_of("cone", "its angle") {
    for p in edge_crossings(named, e, cone.apex, normal, self.tol) {
      let t = (p - cone.apex).dot(way)
      if t > 0.0 &&
        t < reach &&
        p.dist(cone.apex + way.scale(t)) <= self.near(t) {
        cuts.push(t)
      }
    }
  }
  let cuts = cuts_once(cuts, SAME_CUT * reach)
  let pieces = []
  for k in 1..<cuts.length() {
    let (start, length) = (cuts[k - 1], cuts[k] - cuts[k - 1])
    let middle = cone.apex + way.scale(start + length / 2.0)
    pieces.push((start, length, self.holds(middle, ON_FACE)))
  }
  longest_run(pieces, false).map(run => (run.0, run.0 + run.1))
}

///|
/// The longest run of the pieces (a start, a length and whether it lies on the faces), those next
/// to each other joined; `round`, they go once round a full turn.
fn longest_run(
  pieces : Array[(Double, Double, Bool)],
  round : Bool,
) -> (Double, Double)? {
  let from = if round {
    match pieces.search_by(p => !p.2) {
      Some(off) => off
      None => return pieces.get(0).map(p => (p.0, TAU))
    }
  } else {
    0
  }
  let mut longest : (Double, Double)? = None
  let mut run : (Double, Double)? = None
  let n = pieces.length()
  for k in 0..<n {
    let (start, length, on) = pieces[(from + k) % n]
    run = if on {
      match run {
        Some((at, so_far)) => Some((at, so_far + length))
        None => Some((start, length))
      }
    } else {
      None
    }
    if run is Some((_, so_far)) &&
      !(longest is Some((_, most)) && so_far <= most) {
      longest = run
    }
  }
  longest
}

///|
/// The point `angle` round a circle that lies flat on a view.
fn circle_point(
  center : Vec3,
  seen : Plane,
  radius : Double,
  angle : Double,
) -> Vec3 {
  center +
  (seen.x.scale(@det.cos(angle)) + seen.y.scale(@det.sin(angle))).scale(radius)
}

///|
/// The view's plane in the body's own frame, through `at`.
fn OnFaces::seen(self : OnFaces, basis : Plane, at : Vec3) -> Plane {
  {
    origin: at,
    x: self.part.vector_back(basis.x),
    y: self.part.vector_back(basis.y),
  }
}

///|
/// A circle's centre and its arc's start, middle and end, where the design has them.
fn OnFaces::arc_points(
  self : OnFaces,
  center : Vec3,
  seen : Plane,
  radius : Double,
  arc : (Double, Double),
) -> Array[Vec3] {
  let (start, sweep) = arc
  let at = (angle : Double) => {
    self.part.place.point(circle_point(center, seen, radius, angle))
  }
  [
    self.part.place.point(center),
    at(start),
    at(start + sweep / 2.0),
    at(start + sweep),
  ]
}

///|
/// A ball's diameter when the body has all of it, else its radius on the longest arc of its outline
/// that its faces hold; and the sign that says which.
fn Bodies::ball_size(
  self : Bodies,
  face : ModelEdge,
  basis : Plane,
) -> (Double, Array[Vec3], String) raise DrawingError {
  let (on, (center, radius)) = self.on_surface(
    face, "sphere", ball_of, same_ball,
  )
  let seen = on.seen(basis, center)
  if on.rim().is_empty() {
    return (
      2.0 * radius,
      on.arc_points(center, seen, radius, (0.0, TAU)),
      "SØ",
    )
  }
  guard on.circle_on(self.named(on.part), seen, center, radius, "sphere")
    is Some(arc) else {
    raise Invalid(
      "face `\{face.name}`'s contour in this view isn't on it: the view sees its rim, not its radius",
    )
  }
  (radius, on.arc_points(center, seen, radius, arc), "SR")
}

///|
/// The centres of the two circles a torus's tube shows on a view square to its axis.
fn Ring::tube_centres(
  self : Ring,
  seen : Plane,
) -> (Vec3, Vec3) raise DrawingError {
  let normal = seen.x.cross(seen.y)
  guard normal.dot(self.axis).abs() <= 1.0e-6 &&
    normal.cross(self.axis).normalized() is Some(side) else {
    raise Invalid(
      "the rounded edge shows its radius only on a view square to its axis (a side view of the round part)",
    )
  }
  (self.center + side.scale(self.major), self.center - side.scale(self.major))
}

///|
/// The radius of a rounded edge of a round part, on the longest arc of its tube's circles.
fn Bodies::tube_radius(
  self : Bodies,
  face : ModelEdge,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let (on, ring) = self.on_surface(
    face,
    "rounded edge of a round part (a torus)",
    ring_of,
    (a, b, tol) => a.same(b, tol),
  )
  let seen = on.seen(basis, ring.center)
  let (one, two) = ring.tube_centres(seen)
  let named = self.named(on.part)
  let mut best : (Vec3, (Double, Double))? = None
  for center in [one, two] {
    if on.circle_on(named, seen, center, ring.minor, "rounded edge")
      is Some(arc) &&
      !(best is Some((_, (_, most))) && arc.1 <= most + SAME_CUT) {
      best = Some((center, arc))
    }
  }
  guard best is Some((center, arc)) else {
    raise Invalid(
      "face `\{face.name}`'s outline in this view isn't on it: the view sees its rim, not its radius",
    )
  }
  (ring.minor, on.arc_points(center, seen, ring.minor, arc))
}

///|
/// The ways from a cone's apex along its two outlines on a view.
fn Spire::sides(self : Spire, normal : Vec3) -> (Vec3, Vec3) raise DrawingError {
  let end_on = "the cone is seen end-on in this view: its rim is a circle"
  let along = normal.dot(self.axis)
  let across = normal - self.axis.scale(along)
  guard across.normalized() is Some(u) else { raise Invalid(end_on) }
  let (sin, cos) = (@det.sin(self.half), @det.cos(self.half))
  let at = along * sin / (across.len() * cos)
  if !(at.abs() < 1.0 - EPS) {
    raise Invalid(end_on)
  }
  let (v, off) = (self.axis.cross(u), @det.acos(at))
  let side = (phi : Double) => {
    self.axis.scale(cos) +
    (u.scale(@det.cos(phi)) + v.scale(@det.sin(phi))).scale(sin)
  }
  (side(off), side(-off))
}

///|
/// The angle between a cone's two outlines, and each one's ends, the one nearer the apex first.
fn Bodies::cone_angle(
  self : Bodies,
  face : ModelEdge,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let (on, cone) = self.on_surface(face, "cone", spire_of, (a, b, tol) => {
    a.same(b, tol)
  })
  let seen = on.seen(basis, cone.apex)
  let (one, two) = cone.sides(seen.x.cross(seen.y))
  let named = self.named(on.part)
  let points = []
  for way in [one, two] {
    guard on.ray_on(named, cone, way) is Some((near, far)) else {
      raise Invalid(
        "face `\{face.name}` isn't a whole cone in this view: one of its silhouettes isn't on it",
      )
    }
    for t in [near, far] {
      points.push(on.part.place.point(cone.apex + way.scale(t)))
    }
  }
  (2.0 * cone.half, points)
}

///|
/// Whether every face looks out of the material: away from what `from` gives for a point on it.
fn OnFaces::face_out(
  self : OnFaces,
  named : @build.NamedEdges,
  from : (Vec3) -> Vec3,
) -> Bool raise DrawingError {
  for f in self.faces {
    guard edge_uses(self.brep.faces[f]) is [(e, _), ..] &&
      named.points(e, 2) is [_, .., p] else {
      return false
    }
    let out = self.caster.outward(f, p) catch { e => raise kernel_said(e) }
    if !(out.dot(p - from(p)) > 0.0) {
      return false
    }
  }
  true
}

///|
/// The point of the ring nearest to `p`, in whose section `p`'s tube circle lies.
fn Ring::middle(self : Ring, p : Vec3) -> Vec3 {
  let off = p - self.center
  match (off - self.axis.scale(off.dot(self.axis))).normalized() {
    Some(out) => self.center + out.scale(self.major)
    None => self.center
  }
}

///|
/// Where a ball's faces have their tangent square to the unit `way`, in the design's frame.
fn OnFaces::ball_tangent(
  self : OnFaces,
  center : Vec3,
  radius : Double,
  way : Vec3,
) -> Vec3? raise DrawingError {
  guard self.part.vector_back(way).normalized() is Some(back) else {
    return None
  }
  let p = center + back.scale(radius)
  if self.holds(p, self.tol) {
    Some(self.part.place.point(p))
  } else {
    None
  }
}

///|
/// Where a torus's faces reach farthest along the unit `way` at a tangent square to it.
fn OnFaces::ring_tangent(
  self : OnFaces,
  ring : Ring,
  way : Vec3,
) -> Vec3? raise DrawingError {
  let back = self.part.vector_back(way)
  let off = back.dot(ring.axis)
  guard off.abs() <= 1.0e-6 &&
    (back - ring.axis.scale(off)).normalized() is Some(back) else {
    raise Invalid(
      "a rounded edge of a round part is measured to only along a direction square to its axis",
    )
  }
  let reach = [
    ring.major + ring.minor,
    ring.major - ring.minor,
    ring.minor - ring.major,
    -(ring.major + ring.minor),
  ]
  reach.sort_by((a, b) => b.compare(a))
  for r in reach {
    let p = ring.center + back.scale(r)
    if self.holds(p, self.tol) {
      return Some(self.part.place.point(p))
    }
  }
  None
}

///|
/// Of a round's tangents `low`, back along `along`, and `high` the one away from `other`, or the
/// only one its faces have. With both and `other` level with it, the first face takes `low`.
fn away_from(
  gap : Double,
  same : Bool,
  tol : Double,
  first : Bool,
  low : (Vec3, Vec3)?,
  high : (Vec3, Vec3)?,
) -> (Vec3, Vec3)? {
  match (low, high) {
    (Some(low), Some(high)) =>
      if gap > tol || (same && first) {
        Some(low)
      } else if gap < -tol || same {
        Some(high)
      } else {
        None
      }
    (Some(side), None) | (None, Some(side)) => Some(side)
    _ => None
  }
}
