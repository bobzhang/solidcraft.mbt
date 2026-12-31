// Where a hole starts and the tools that drill it. Ported from `hole_surface_start`,
// `hole_on_surface_hit_by`, `sketch_hole_dir`, `sketch_plane_follows_face`, `hole_reach`,
// `hole_run_on_clearing` and `hole_tools_reaching` of `crates/doc/src/eval.rs`, and
// `body_entry_rise` of `crates/feature-holes/src/entry_rise_body.rs`.
//
// Tools start above the face they enter, far enough to clear its slope. Where a body stands so
// near that they would take of it, they start at the face instead, or, where the face slopes,
// the hole is `NotCovered`: the original cuts that body out of them, which comes to the same.

///|
/// What a hole is drilled with.
priv struct Drill {
  diameter : Double
  /// `None` goes through everything.
  depth : Double?
  kind : @dress.HoleKind
  /// The whole angle of the drill point of a blind hole.
  tip : Double?
  /// How far under the face a countersink begins, below a bore as wide as it.
  clearance : Double
}

///|
/// How far a point picked on a curved face may be from it (`CURVED_FACE_BAND`).
const CURVED_FACE_BAND = 0.025

///|
/// The least gap tools leave to a body above them (`RUN_ON_CLEAR`).
const RUN_ON_CLEAR = 0.2

///|
fn Drill::key(self : Drill) -> String {
  "\{bits(self.diameter)}|\{self.depth.map_or("", bits)}|\{kind_key(self.kind)}|\{self.tip.map_or("", bits)}|\{bits(self.clearance)}"
}

///|
/// The radius of the widest tool.
fn Drill::wide(self : Drill) -> Double {
  let r = self.diameter / 2.0
  match self.kind {
    Counterbore(diameter~, ..) | Countersink(diameter~, ..) =>
      fmax(diameter / 2.0, r)
    _ => r
  }
}

///|
/// The bodies a hole is cut from.
fn Run::drilled(
  self : Run,
  f : Feature,
  participants : Array[String],
) -> Array[Int32] raise Failure {
  self.without_meshes(self.targets(f, participants), Cut, participants)
}

///|
/// The body's record, for a hole that comes near it.
fn Run::met_by_hole(
  self : Run,
  f : Feature,
  i : Int32,
) -> @brep.Brep raise Failure {
  let body = self.bodies[i]
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("a hole beside a body not rebuilt")
  }
  if self.world(body) != self.document.component_transform(f.component) {
    raise NotCovered("a hole in a body of another component")
  }
  brep
}

///|
/// Whether the points are in material.
fn within(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
) -> Array[Bool] raise Failure {
  @boolean.contains(brep, points[:]) catch {
    e => raise NotCovered("telling where a hole runs (\{e.message()})")
  }
}

///|
/// Where the line `p + t * d` meets the whole surface; `None` for a surface this can't tell of.
fn line_meets(
  surface : @brep.Surface,
  p : @values.Vec3,
  d : @values.Vec3,
) -> Array[Double]? {
  let roots = (a : Double, b : Double, c : Double) => {
    // a t² + 2 b t + c
    if a.abs() < 1.0e-14 {
      return if b.abs() < 1.0e-14 { [] } else { [-c / (2.0 * b)] }
    }
    let disc = b * b - a * c
    if disc < 0.0 {
      return []
    }
    let s = disc.sqrt()
    [(-b - s) / a, (-b + s) / a]
  }
  match surface {
    Plane(..) | PlaneThrough(..) | Spline(..) => {
      guard flat_side(surface) is Some((origin, normal)) else { return None }
      let rate = d.dot(normal)
      Some(
        if rate.abs() < 1.0e-12 {
          []
        } else {
          [(origin - p).dot(normal) / rate]
        },
      )
    }
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let flat = (v : @values.Vec3) => v - axis.scale(v.dot(axis))
      let (o, w) = (flat(p - frame.origin), flat(d))
      Some(roots(w.dot(w), o.dot(w), o.dot(o) - radius * radius))
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let flat = (v : @values.Vec3) => v - axis.scale(v.dot(axis))
      let slope = @det.tan(half_angle)
      let (o, w) = (flat(p - frame.origin), flat(d))
      let r = radius_at_origin + (p - frame.origin).dot(axis) * slope
      let k = d.dot(axis) * slope
      Some(roots(w.dot(w) - k * k, o.dot(w) - r * k, o.dot(o) - r * r))
    }
    Sphere(frame={ origin: center, .. }, radius~)
    | BallPatch(center~, radius~) => {
      let o = p - center
      Some(roots(d.dot(d), o.dot(d), o.dot(o) - radius * radius))
    }
    _ => None
  }
}

///|
/// The unit normal, away from its axis or centre, of a round surface that `p` is within `tol`
/// of, or a flat one's; with whether it is flat and its radius there.
fn surface_side(
  surface : @brep.Surface,
  p : @values.Vec3,
  tol : Double,
) -> (@values.Vec3, Double?)? {
  let round = (
    from : @values.Vec3,
    radius : Double,
    lean : (@values.Vec3) -> @values.Vec3,
  ) => {
    guard from.normalized() is Some(out) && (from.len() - radius).abs() <= tol else {
      return None
    }
    lean(out).normalized().map(n => (n, Some(radius)))
  }
  match surface {
    Plane(..) | PlaneThrough(..) | Spline(..) => {
      guard flat_side(surface) is Some((origin, normal)) &&
        (p - origin).dot(normal).abs() <= tol else {
        return None
      }
      Some((normal, None))
    }
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let o = p - frame.origin
      round(o - axis.scale(o.dot(axis)), radius, n => n)
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let o = p - frame.origin
      let h = o.dot(axis)
      let slope = @det.tan(half_angle)
      round(o - axis.scale(h), (radius_at_origin + h * slope).abs(), n => {
        n - axis.scale(slope)
      })
    }
    Sphere(frame={ origin: center, .. }, radius~)
    | BallPatch(center~, radius~) => round(p - center, radius, n => n)
    _ => None
  }
}

///|
/// `on_side` for the normal of face `i`. A face whose surface alone passes through `p` is on
/// neither side of it, even where the line along its normal runs in another face's skin.
fn face_on_side(
  brep : @brep.Brep,
  i : Int32,
  p : @values.Vec3,
  normal : @values.Vec3,
  tol : Double,
) -> Bool raise Failure {
  on_side(brep, p, normal) catch {
    NotCovered(_) as why => {
      let away = @faces.distances(brep, p) catch { _ => raise why }
      if away.get(i) is Some(d) && d > tol + 4.0 * skin_step(brep) {
        false
      } else {
        raise why
      }
    }
    why => raise why
  }
}

///|
/// Whether `p` is on the body's skin, with `dir` or a face's normal crossing it there.
fn on_skin(
  brep : @brep.Brep,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> Bool raise Failure {
  if on_side(brep, p, dir) {
    return true
  }
  let tol = fmax(brep.tolerance, 1.0e-7) * 2.0
  for i, face in brep.faces {
    if surface_side(face.surface, p, tol) is Some((normal, _)) &&
      face_on_side(brep, i, p, normal, tol) {
      return true
    }
  }
  false
}

///|
/// Where along the line from `p` it runs through the tip of a cone, if it does.
fn tip_met(
  surface : @brep.Surface,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> Double? {
  guard surface is Cone(frame~, radius_at_origin~, half_angle~) else {
    return None
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let tip = frame.origin -
    axis.scale(radius_at_origin / @det.tan(half_angle)) -
    p
  let t = tip.dot(dir) / dir.dot(dir)
  if (tip - dir.scale(t)).len() <= 1.0e-7 * (1.0 + tip.len()) {
    Some(t)
  } else {
    None
  }
}

///|
/// Where a line from `p` along `dir` first goes into the body or comes out of it, if ahead. `None`
/// where that is in the tip of a cone, as a drill's: the original's ray doesn't meet the body then.
fn skin_ahead(
  brep : @brep.Brep,
  p : @values.Vec3,
  dir : @values.Vec3,
) -> Double? raise Failure {
  let at = []
  let tips = []
  for face in brep.faces {
    if tip_met(face.surface, p, dir) is Some(t) {
      if t > 0.0 && @values.is_finite(t) {
        at.push(t)
        tips.push(t)
      }
      continue
    }
    guard line_meets(face.surface, p, dir) is Some(meets) else {
      raise NotCovered("telling where a hole starts beside such a curved face")
    }
    for t in meets {
      if t > 0.0 && @values.is_finite(t) {
        at.push(t)
      }
    }
  }
  if at.is_empty() {
    return None
  }
  at.sort_by((a, b) => a.compare(b))
  // Between two meetings the line stays in the material or out of it.
  let points = []
  let mut last = 0.0
  for t in at {
    points.push(p + dir.scale((last + t) / 2.0))
    last = t
  }
  points.push(p + dir.scale(last + 1.0))
  let inside = within(brep, points)
  for i, t in at {
    if inside.get(i) != inside.get(i + 1) {
      return if tips.contains(t) { None } else { Some(t) }
    }
  }
  None
}

///|
/// Whether `p` is in the plane of a flat face, inside its outer loop (`over_a_mouth`).
fn over_a_mouth(brep : @brep.Brep, p : @values.Vec3) -> Bool {
  let tol = fmax(brep.tolerance, 1.0e-9)
  for i, face in brep.faces {
    guard flat_side(face.surface) is Some((origin, normal)) &&
      (p - origin).dot(normal).abs() <= tol else {
      continue
    }
    let x = @geom.Vec3Geom::any_perp(normal)
    let y = normal.cross(x)
    // How often a line from `p` crosses the outer loop's edges.
    let mut inside = false
    for edge in brep.edges {
      let times = edge.uses.filter(u => u.face == i && u.loop_ == 0).length()
      if times % 2 == 0 {
        continue
      }
      let steps = if edge.curve is Line(..) { 1 } else { 256 }
      let (t0, t1) = edge.interval
      let place = (k : Int32) => {
        let q = curve_point(
          edge,
          t0 + (t1 - t0) * (k.to_double() / steps.to_double()),
        )
        ((q - p).dot(x), (q - p).dot(y))
      }
      let mut a = place(0)
      for k in 1..<=steps {
        let b = place(k)
        if (a.1 > 0.0) != (b.1 > 0.0) &&
          0.0 < a.0 + (0.0 - a.1) / (b.1 - a.1) * (b.0 - a.0) {
          inside = !inside
        }
        a = b
      }
    }
    if inside {
      return true
    }
  }
  false
}

///|
/// The spot `p` moved along `dir` onto a body's surface: ahead from the air, and back from
/// inside when `from_inside` (`hole_on_surface_hit_by`). Also says whether it is on one already.
fn Run::on_surface(
  self : Run,
  f : Feature,
  p : @values.Vec3,
  dir : @values.Vec3,
  scope : Array[String],
  from_inside : Bool,
) -> (@values.Vec3, Bool) raise Failure {
  let near = []
  let mut size = 1.0
  for i, body in self.bodies {
    if body.is_mesh() {
      continue
    }
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("a hole beside a body not rebuilt")
    }
    let box = curve_box(brep)
    size = fmax(size, box.size())
    if scope.is_empty() || scope.contains(body.name) {
      near.push((i, box))
    }
  }
  let mut best : Double? = None
  for one in near {
    if !one.1.met_by(p, dir, size * 1.0e-6 + 1.0e-3 * one.1.size()) {
      continue
    }
    let brep = self.met_by_hole(f, one.0)
    if on_skin(brep, p, dir) {
      return (p, true)
    }
    let inside = within(brep, [p]) is [true]
    if inside && !from_inside {
      return (p, false)
    }
    let back = if inside { -1.0 } else { 1.0 }
    if skin_ahead(brep, p, dir.scale(back)) is Some(t) &&
      !(best is Some(b) && b.abs() <= t) {
      best = Some(back * t)
    }
  }
  match best {
    Some(t) => (p + dir.scale(t), false)
    None => (p, false)
  }
}

///|
/// Where a hole placed at `p` starts (`hole_surface_start`).
fn Run::surface_start(
  self : Run,
  f : Feature,
  p : @values.Vec3,
  dir : @values.Vec3,
  participants : Array[String],
) -> @values.Vec3 raise Failure {
  let targets = self.drilled(f, participants)
  let boxes = self.bodies.map(b => b.shape.brep.map(curve_box))
  for i in targets {
    if boxes.get(i) is Some(Some(box)) &&
      box.met_by(p, dir, 1.0e-3 * box.size()) {
      let brep = self.met_by_hole(f, i)
      if on_skin(brep, p, dir) ||
        (over_a_mouth(brep, p) && within(brep, [p]) is [false]) {
        return p
      }
    }
  }
  let (anywhere, on) = self.on_surface(f, p, dir, [], true)
  if on || anywhere == p {
    return anywhere
  }
  // A pick on the display of a curved face is a little off it, and starts on it.
  for i, box in boxes {
    guard box is Some(box) else { continue }
    let band = fmax(box.size() * 1.0e-3, CURVED_FACE_BAND)
    if box.apart({ lo: p, hi: p, }.grown(band)) {
      continue
    }
    let brep = self.met_by_hole(f, i)
    let away = @faces.distances(brep, p) catch { _ => [] }
    if away.any(d => d <= band) {
      let ahead = skin_ahead(brep, p, dir).unwrap_or(@double.infinity)
      let back = skin_ahead(brep, p, -dir).unwrap_or(@double.infinity)
      let t = fmin(ahead, back)
      if t > 4.0 * band {
        raise NotCovered("a hole placed beside a face it doesn't start on")
      }
      return p + dir.scale(if ahead <= back { t } else { -t })
    }
  }
  if targets.length() == self.bodies.length() {
    anywhere
  } else {
    self.on_surface(f, p, dir, targets.map(i => self.bodies[i].name), true).0
  }
}

///|
/// Which way holes at points of a sketch go: against its normal, unless only the other side
/// has material (`sketch_hole_dir`).
fn Run::sketch_side(
  self : Run,
  f : Feature,
  spots : Array[@values.Vec3],
  normal : @values.Vec3,
  scope : Array[String],
) -> @values.Vec3 raise Failure {
  let down = -normal
  let bodies = []
  for i, body in self.bodies {
    if !body.is_surface() &&
      !body.is_mesh() &&
      (scope.is_empty() || scope.contains(body.name)) {
      bodies.push(i)
    }
  }
  let mut up = false
  let near = []
  for p in spots {
    for i in bodies {
      guard self.bodies[i].shape.brep is Some(brep) else {
        raise NotCovered("a hole beside a body not rebuilt")
      }
      let box = curve_box(brep)
      if !box.met_by(p, normal, 1.0e-3 * box.size()) {
        continue
      }
      let brep = self.met_by_hole(f, i)
      near.push((p, brep))
      let step = skin_step(brep)
      match within(brep, [p - normal.scale(step), p + normal.scale(step)]) {
        [true, false] => return down
        [false, true] => up = true
        // Inside, with material on both sides, it touches nothing.
        _ => ()
      }
    }
  }
  if up {
    return normal
  }
  if near.any(one => skin_ahead(one.1, one.0, down) is Some(_)) ||
    !near.any(one => skin_ahead(one.1, one.0, normal) is Some(_)) {
    down
  } else {
    normal
  }
}

///|
/// Whether holes at the points of a sketch on that plane go back to the surface
/// (`sketch_plane_follows_face`).
fn follows_face(plane : Json?) -> Bool {
  match plane {
    Some(Object(p)) =>
      match p.get("type") {
        Some(String("origin" | "face" | "custom" | "placed")) => true
        Some(String("flipped")) => follows_face(p.get("base"))
        _ => false
      }
    _ => false
  }
}

///|
/// How far the face a hole enters at `p` rises over it within `reach` across the axis `up`,
/// or more; `None` where this can't tell.
fn entry_rise(
  brep : @brep.Brep,
  p : @values.Vec3,
  up : @values.Vec3,
  reach : Double,
) -> Double? raise Failure {
  let tol = fmax(brep.tolerance, 1.0e-7) * 2.0
  let mut best = 0.0
  let mut other = false
  for i, face in brep.faces {
    if line_meets(face.surface, p, up) is None {
      other = true
      continue
    }
    guard surface_side(face.surface, p, tol) is Some((normal, round)) &&
      face_on_side(brep, i, p, normal, tol) else {
      continue
    }
    let c = normal.dot(up)
    if c.abs() < 1.0e-6 {
      continue
    }
    let slope = (1.0 - c * c).max(0.0).sqrt() / c.abs()
    match round {
      Some(radius) if enters(brep, p, normal) => {
        // The inside of a round face comes up around the opening.
        guard slope < 1.0e-9 && reach < radius else { return None }
        best = fmax(best, radius - (radius * radius - reach * reach).sqrt())
      }
      // Material lies under the plane that touches it.
      _ => best = fmax(best, reach * slope)
    }
  }
  if other {
    let away = @faces.distances(brep, p) catch { _ => return None }
    for i, d in away {
      if d <= tol &&
        brep.faces.get(i) is Some(face) &&
        line_meets(face.surface, p, up) is None {
        return None
      }
    }
  }
  Some(best)
}

///|
/// How far tools of radius `reach` may run on out of the plane, up to `top`, past the material
/// that rises to `rise` there; `None` when a body stands too near (`hole_run_on_clearing`).
fn Run::run_on(
  self : Run,
  cut : Array[Int32],
  plane : @values.Plane,
  reach : Double,
  top : Double,
  rise : Double,
) -> Double? raise Failure {
  let up = plane.x.cross(plane.y)
  let frame : Placement = {
    columns: [plane.x, plane.y, up, plane.origin].mapi((i, v) => {
      [v.x, v.y, v.z, if i == 3 { 1.0 } else { 0.0 }]
    }),
  }
  guard frame.inverse() is Some(into) else { raise Invalid("hole axis") }
  let level : @values.Plane = @values.plane_xy
  let column = (lo : Double, hi : Double) => {
    let disc : @values.Region2 = {
      outer: @values.Loop2::circle(@values.vec2_zero, reach),
      holes: [],
    }
    @extrude.extrude_region(level, disc, lo, hi).brep catch {
      Invalid(m) | Failed(m) => raise Failure::Kernel(m)
    }
  }
  let mut lowest = @double.infinity
  // Material near the start is left out of the tools, for the body it belongs to; one that is
  // drilled from within has them run on.
  let mut stands_near = false
  let mut runs_on = false
  for i in cut {
    guard self.bodies[i].shape.brep is Some(brep) else { continue }
    let slack = 2.0 * brep.tolerance + 1.0e-6
    let own = finite_box(brep)
    let mut highest = @double.neg_infinity
    for x in [own.lo.x, own.hi.x] {
      for y in [own.lo.y, own.hi.y] {
        for z in [own.lo.z, own.hi.z] {
          highest = fmax(
            highest,
            (@values.vec3(x, y, z) - plane.origin).dot(up),
          )
        }
      }
    }
    if highest <= 2.0 * slack {
      continue
    }
    let there = moved_brep(brep, into)
    let box = outer_box(there)
    let low = rise + 2.0 * slack
    if box.hi.z <= low {
      if rise > 0.0 && box.hi.z > 2.0 * slack {
        self.one_lump(there, column(0.0, low))
      }
      continue
    }
    if drilled_from_within(there) {
      // The hole starts inside this one: its material around the start is drilled with the rest.
      let piece = boolean_brep(there, column(0.0, top), Intersect)
      if piece is Some((piece, _)) && material_regions(piece) > 1 {
        raise NotCovered("a hole that starts inside a body with a gap above it")
      }
      if opens_and_closes(there, reach, top) {
        stands_near = true
      } else {
        runs_on = true
      }
      continue
    }
    let above = column(low, top)
    if !box.apart(outer_box(above)) &&
      boolean_brep(there, above, Intersect) is Some((piece, _)) {
      let from = finite_box(piece).lo.z
      if from < rise + RUN_ON_CLEAR {
        stands_near = true
        continue
      }
      lowest = fmin(lowest, from)
    }
    if rise > 0.0 {
      self.one_lump(there, column(0.0, low))
    }
  }
  if stands_near {
    if runs_on {
      raise NotCovered("a hole that starts inside a body, with another near it")
    }
    return None
  }
  Some(
    if lowest.is_inf() {
      top
    } else {
      fmin(top, rise + (lowest - rise) / 2.0)
    },
  )
}

///|
/// Whether the origin lies inside the body, with material above and below it.
fn drilled_from_within(brep : @brep.Brep) -> Bool {
  let step = fmax(skin_step(brep), exact_size(brep) * 1.0e-5)
  let around = [
    @values.vec3(0.0, 0.0, -step),
    @values.vec3(0.0, 0.0, 0.0),
    @values.vec3(0.0, 0.0, step),
  ]
  (within(brep, around) catch { _ => [false] }).all(b => b)
}

///|
/// Whether a line up from the disc of radius `reach` about the origin comes from the air into the
/// body below `top` (`entry_lump_reentry`).
fn opens_and_closes(brep : @brep.Brep, reach : Double, top : Double) -> Bool {
  let up = @values.vec3(0.0, 0.0, 1.0)
  let apart = fmax(4.0 * brep.tolerance + 2.0e-6, 1.0e-5)
  let feet = [@values.vec3(0.0, 0.0, 0.0)]
  for ring in [0.25, 0.5, 0.75, 0.95] {
    for k in 0..<16 {
      let a = @values.TAU * k.to_double() / 16.0
      feet.push(
        @values.vec3(
          reach * ring * @det.cos(a),
          reach * ring * @det.sin(a),
          0.0,
        ),
      )
    }
  }
  for foot in feet {
    let levels = [0.0, top]
    for face in brep.faces {
      let meets = line_meets(face.surface, foot, up).unwrap_or_else(() => {
        // a surface a line's crossings aren't known of: looked for between close levels
        Array::makei(15, i => top * (i + 1).to_double() / 16.0)
      })
      levels.append(meets.filter(h => h > 0.0 && h < top))
    }
    levels.sort()
    let middles = []
    for i in 1..<levels.length() {
      if levels[i] - levels[i - 1] > apart {
        middles.push(foot + up.scale((levels[i] + levels[i - 1]) / 2.0))
      }
    }
    let mut air = false
    for middle in middles {
      match (within(brep, [middle]) catch { _ => [] }) {
        [false] => air = true
        [true] if air => return true
        _ => () // along the skin it says nothing
      }
    }
  }
  false
}

///|
/// Material in the column over a sloping entry that isn't the sloping face's own is kept.
fn Run::one_lump(
  _ : Run,
  brep : @brep.Brep,
  column : @brep.Brep,
) -> Unit raise Failure {
  if boolean_brep(brep, column, Intersect) is Some((piece, _)) &&
    material_regions(piece) > 1 {
    raise NotCovered("a hole into a slope with material standing beside it")
  }
}

///|
/// The tools that drill one hole from `start` along `dir`, named by `names` from their roles.
/// `begins` says what they may take above it.
fn Run::hole_tools(
  self : Run,
  start : @values.Vec3,
  dir : @values.Vec3,
  drill : Drill,
  cut : Array[Int32],
  begins : Begins,
  names : (Array[Array[String]]) -> Array[FaceName],
  key : String,
) -> Array[Operand] raise Failure {
  let r = drill.diameter / 2.0
  if !(r > 1.0e-6) {
    raise Invalid(
      "the hole diameter must be more than \{show_mm(2.0e-6)} mm, not \{2.0 * r} mm",
    )
  }
  if !@values.is_finite(r) || !start.is_finite() {
    raise Invalid("the hole's position and size must be finite")
  }
  let mut size = 0.0
  let mut largest = 1.0
  for body in self.bodies {
    if body.is_mesh() {
      continue
    }
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("a hole beside a body not rebuilt")
    }
    let box = curve_box(brep)
    let own = @tess.body_size(brep)
    largest = fmax(largest, own)
    if box.met_by(start, dir, 2.0e-3 * box.size()) {
      size = fmax(size, own)
    }
  }
  let size = if size > 0.0 { size } else { largest }
  guard @geom.plane_from_normal(start, -dir) is Some(plane) else {
    raise Invalid("hole axis")
  }
  let classes = (h : Double) => {
    let p = start - dir.scale(h)
    let mut found = false
    for body in self.bodies {
      if body.shape.brep is Some(brep) &&
        !curve_box(brep).apart({ lo: p, hi: p, }.grown(size * 1.0e-3)) &&
        (within(brep, [p]) catch {
          e => if on_skin(brep, p, dir) { [false] } else { raise e }
        })
        is [true] {
        found = true
      }
    }
    found
  }
  let run = fmax(size * 0.01, 0.1)
  let top = if begins is InAir {
    0.0
  } else if begins is Within && classes(0.0) {
    size * 1.0e-4
  } else {
    let mut rise = 0.0
    for i in cut {
      if self.bodies[i].shape.brep is Some(brep) &&
        !curve_box(brep).apart(
          { lo: start, hi: start, }.grown(1.0e-3 * size + 1.0e-3),
        ) {
        guard entry_rise(brep, start, -dir, drill.wide()) is Some(own) else {
          raise NotCovered("a hole into a curved face like this")
        }
        rise = fmax(rise, own)
      }
    }
    match self.run_on(cut, plane, drill.wide(), run + rise, rise) {
      Some(top) => top
      None if rise == 0.0 => 0.0
      None =>
        raise NotCovered("a hole into a slope with material standing beside it")
    }
  }
  let bottom = match drill.depth {
    Some(d) => -d
    None =>
      if begins is InAir {
        // From far off, past the far side of every body.
        let mut far = size * 2.0
        for i in cut {
          if self.bodies[i].shape.brep is Some(brep) {
            let box = curve_box(brep)
            far = fmax(far, (box.lo - start).len() + box.size())
          }
        }
        -(far * 1.02 + 1.0)
      } else {
        -(size * 2.0 + 1.0)
      }
  }
  if !(bottom < 0.0) {
    raise Invalid("hole depth must be positive")
  }
  // A hole exactly as deep as the material goes through, and on past the face it leaves by.
  // Far enough from the skin for `within` to tell.
  let mut eps = size * 1.0e-6
  for i in cut {
    if self.bodies[i].shape.brep is Some(brep) {
      eps = fmax(eps, 2.0 * skin_step(brep))
    }
  }
  let exits = drill.depth is Some(_) &&
    classes(bottom + eps) &&
    !classes(bottom - eps)
  if exits {
    let p = start - dir.scale(bottom)
    let near = self.bodies.any(body => {
      body.shape.brep is Some(brep) &&
      !curve_box(brep).apart({ lo: p, hi: p, }.grown(size * 1.0e-3)) &&
      (@faces.distances(brep, p) catch { _ => [] }).any(d => {
        d <= size * 1.0e-6 + 2.0 * brep.tolerance
      })
    })
    if !near {
      raise NotCovered("a hole that ends a hair from the face behind it")
    }
  }
  let end = if exits &&
    @geom.plane_from_normal(start - dir.scale(bottom), dir) is Some(beyond) {
    if begins is InAir {
      bottom
    } else {
      bottom - self.run_on(cut, beyond, r, run, 0.0).unwrap_or(0.0)
    }
  } else {
    bottom
  }
  let tools : Array[Operand] = []
  let mut seam = 0.0
  let part = (brep : @brep.Brep, roles : Array[String?]) => {
    tools.push({
      brep,
      names: names(
        roles.map(role => {
          match role {
            Some(role) => [role]
            None => []
          }
        }),
      ),
      key: "\{key}|\{tools.length()}|\{vec_key(start)}|\{vec_key(dir)}|\{bits(top)}|\{bits(end)}|\{bits(size)}|\{drill.key()}",
      trace: None,
    })
  }
  let round = (radius : Double, lo : Double, name : String) => {
    seam += 0.613
    let disc : @values.Region2 = {
      outer: @values.Loop2::circle(@values.vec2_zero, radius, start=seam),
      holes: [],
    }
    let made = @extrude.extrude_region(plane, disc, lo, top) catch {
      Invalid(m) | Failed(m) => raise Failure::Kernel(m)
    }
    part(
      made.brep,
      made.origins.map(origin => {
        match origin {
          StartCap => Some("\{name}:base")
          EndCap => Some("\{name}:top")
          Side(segments~, ..) => segments.get(0).map(s => "\{name}:side:\{s}")
        }
      }),
    )
  }
  // Turned about the hole's axis: `profile` in (out from the axis, up from the face).
  let out = @geom.Vec3Geom::any_perp(-dir)
  let turned = (profile : Array[@values.Vec2], name : String) => {
    let made = @primitives.revolve_region(
      { origin: start, x: out, y: -dir, },
      { outer: @values.Loop2::polygon(profile), holes: [], },
      @values.vec2_zero,
      @values.vec2(0.0, 1.0),
      @values.TAU,
    ) catch {
      e => raise Failure::Kernel(e.to_string())
    }
    part(
      made.brep,
      made.origins.map(origin => {
        match origin {
          Segment(segments~, ..) =>
            segments.get(0).map(s => "\{name}:side:\{s}")
          _ => None
        }
      }),
    )
  }
  match drill.kind {
    Counterbore(diameter~, depth=dc) => {
      let rc = diameter / 2.0
      if !(rc > r) {
        raise Invalid(
          "the counterbore must be wider than the hole: its \{show_mm(2.0 * rc)} mm diameter is not wider than the hole's \{show_mm(2.0 * r)} mm",
        )
      }
      if !(dc > 0.0) {
        raise Invalid(
          "the counterbore depth must be more than 0 mm, not \{show_mm(dc)} mm",
        )
      }
      if drill.depth is Some(_) && !(-dc > bottom) {
        raise Invalid(
          "the counterbore must be shallower than the hole's \{show_mm(-bottom)} mm depth: its \{show_mm(dc)} mm depth reaches the end of it",
        )
      }
      if drill.depth is None && classes(eps - dc) && !classes(-dc - eps) {
        raise NotCovered("a counterbore as deep as the body")
      }
      round(rc, -dc, "cbore")
    }
    Countersink(diameter~, angle~) => {
      let rc = diameter / 2.0
      let half = angle / 2.0
      let least = 0.115
      let quarter = @values.TAU / 4.0
      if !(angle > least * quarter / 90.0 && half < quarter) {
        let degrees = @values.round_half_away(angle * 90.0 / quarter * 1.0e6) /
          1.0e6
        raise Invalid(
          "the countersink angle must be more than \{least}° and less than 180°, not \{degrees}°",
        )
      }
      if !(@values.is_finite(rc) && rc >= r - r * 1.0e-9) {
        raise Invalid("the countersink must be at least as wide as the hole")
      }
      let clear = drill.clearance
      if !(clear >= 0.0 && @values.is_finite(clear)) {
        raise Invalid("the countersink head clearance must be non-negative")
      }
      if drill.depth is Some(_) && clear > 0.0 && !(-clear > bottom) {
        raise Invalid(
          "the countersink head clearance must be shallower than the hole",
        )
      }
      if drill.depth is None &&
        clear > 0.0 &&
        classes(eps - clear) &&
        !classes(-clear - eps) {
        raise NotCovered("a head clearance as deep as the body")
      }
      if rc > r + r * 1.0e-9 {
        // The cone to just inside the bore, or to the hole's depth where that comes first.
        let slope = @det.tan(half)
        let reach = (rc - r * 0.9) / slope
        let length = if -clear > bottom {
          fmin(reach, -bottom - clear)
        } else {
          reach
        }
        let rim = 0.0 - clear
        let profile = [
          @values.vec2(rc, rim),
          @values.vec2(rc - length * slope, rim - length),
          @values.vec2(0.0, rim - length),
          @values.vec2(0.0, top),
        ]
        if top > rim {
          profile.push(@values.vec2(rc, top))
        }
        turned(profile, "csink")
        // The bore's circle starts where the cone's does.
        let n = plane.x.cross(plane.y)
        seam = @det.atan2(n.dot(plane.x.cross(out)), plane.x.dot(out)) - 0.613
      }
    }
    _ => ()
  }
  match drill.tip {
    Some(tip_angle) if drill.depth is Some(_) &&
      tip_angle / 2.0 > 1.0e-3 &&
      tip_angle / 2.0 < @values.TAU / 4.0 &&
      !exits =>
      turned(
        [
          @values.vec2(0.0, top),
          @values.vec2(r, top),
          @values.vec2(r, bottom),
          @values.vec2(0.0, bottom - r / @det.tan(tip_angle / 2.0)),
        ],
        "bore",
      )
    _ => round(r, end, "bore")
  }
  tools
}
