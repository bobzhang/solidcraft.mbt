// Cams (`joint.cam`): a joint that turns drives a follower that rides its part's outline. Ported
// from `crates/doc/src/joints_cam.rs`.
//
// The follower's value over a turn of the cam is kept on the motion link as a table. It is worked
// out in the cam's fixed frame C, the frame of the side of its joint the outline isn't on. A
// follower that slides comes along its line from far off, one that swings turns in from pointing
// away from the cam's axis, and each stops where it first touches.

///|
/// Samples of a table over one turn of the cam.
pub const CAM_SAMPLES : Int32 = 360

///|
/// The most points of an outline, and the most edges picked for one.
pub const MAX_OUTLINE_POINTS : Int32 = 20000

///|
pub const MAX_OUTLINE_EDGES : Int32 = 64

///|
/// Where a cam's outline comes from.
#derive(Eq, Debug)
pub(all) enum CamProfile {
  /// A closed profile of a sketch in the cam's component, by the curves round it; without any,
  /// the largest.
  Sketch(sketch~ : UInt64, curves~ : Array[String])
  /// Edges of the cam's bodies in one closed loop: points on them as their component has them,
  /// and their names.
  Edges(
    occurrence~ : UInt64,
    picks~ : Array[@values.Vec3],
    names~ : Array[String],
  )
}

///|
/// What touches the cam.
#derive(Eq, Debug)
pub(all) enum Follower {
  /// A point.
  Knife
  Roller(Size)
  /// A flat face square to the line it slides along.
  Flat
}

///|
#derive(Eq, Debug)
pub(all) struct Cam {
  profile : CamProfile
  follower : Follower
  /// A swinging follower's point or roller's centre.
  tip : Origin?
  /// It rides from the other side of its line, or turns to the cam the other way.
  reverse : Bool
}

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  len2,
  normalized,
  perp,
}

///|
type Outline = @geom.Ring[@values.Vec2]

///|
fn at_angle(a : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(a)
  @values.vec2(c, s)
}

///|
fn turned(v : @values.Vec2, a : Double) -> @values.Vec2 {
  let (s, c) = @det.sin_cos(a)
  @values.vec2(v.x * c - v.y * s, v.x * s + v.y * c)
}

///|
/// Below 0, 1 or above 0, as Rust's `signum`.
fn signum(v : Double) -> Double {
  if v.is_nan() {
    v
  } else if v > 0.0 || (v == 0.0 && 1.0 / v > 0.0) {
    1.0
  } else {
    -1.0
  }
}

///|
/// The value of a table over a turn at `x` radians: a smooth curve through the samples that goes
/// past none of them. No number for an empty table.
fn lift_at(table : ArrayView[Double], x : Double) -> Double {
  let n = table.length()
  let count = n.to_double()
  let u = rem_euclid(rem_euclid(x, TAU) / TAU * count, count)
  if n == 0 || !@values.is_finite(u) {
    return @double.not_a_number
  }
  let i = u.floor()
  let f = u - i
  let i = i.to_int()
  let at = (k : Int32) => table[k % n]
  let (p0, p1, p2, p3) = (at(i + n - 1), at(i), at(i + 1), at(i + 2))
  // None where the steps on either side disagree, so that a dwell stays flat up to a rise.
  let slope = (a : Double, b : Double) => {
    if a * b <= 0.0 {
      0.0
    } else {
      0.5 * signum(a + b) * fmin((a + b).abs(), 6.0 * fmin(a.abs(), b.abs()))
    }
  }
  let (m1, m2) = (slope(p1 - p0, p2 - p1), slope(p2 - p1, p3 - p2))
  let (f2, f3) = (f * f, f * f * f)
  (2.0 * f3 - 3.0 * f2 + 1.0) * p1 +
  (f3 - 2.0 * f2 + f) * m1 +
  (3.0 * f2 - 2.0 * f3) * p2 +
  (f3 - f2) * m2
}

///|
/// Where a follower that comes against `d` along its line through `g` first touches the outline:
/// how far along `d` its point is, its roller's centre, or its flat face. `None` when it misses.
fn first_contact_along(
  outline : Outline,
  g : @values.Vec2,
  d : @values.Vec2,
  r : Double,
  flat : Bool,
) -> Double? {
  let n = d.perp()
  let mut best : Double? = None
  let take = (t : Double) => {
    if @values.is_finite(t) && !(best is Some(b) && b >= t) {
      best = Some(t)
    }
  }
  if flat {
    for p in outline.iter() {
      take((p - g).dot(d))
    }
    return best
  }
  for edge in outline.edges() {
    let (p, q) = edge
    let (a, b) = ((p - g).dot(n), (q - g).dot(n))
    // Beside all that the follower sweeps.
    if fmin(a, b) > r || fmax(a, b) < -r {
      continue
    }
    if r <= 0.0 {
      if a == b {
        take((p - g).dot(d))
        take((q - g).dot(d))
      } else {
        let k = a / (a - b)
        take((p - g).dot(d) + (q - p).dot(d) * k)
      }
      continue
    }
    // The centre is a radius off the edge, or off its start.
    let len = p.dist(q)
    if (q - p).normalized() is Some(e) {
      let m = e.perp()
      let dm = d.dot(m)
      if dm.abs() > 1.0e-15 {
        for side in [r, -r] {
          let t = (side - (g - p).dot(m)) / dm
          let foot = (g + d.scale(t) - p).dot(e)
          if foot >= 0.0 && foot <= len {
            take(t)
          }
        }
      }
    }
    if a.abs() <= r {
      take((p - g).dot(d) + fmax(r * r - a * a, 0.0).sqrt())
    }
  }
  best
}

///|
/// A follower that swings: its tip is `arm` from the pivot, and turns from the angle `start`
/// the way `turn` says (1 is counterclockwise).
priv struct Swing {
  outline : Outline
  pivot : @values.Vec2
  arm : Double
  r : Double
  start : Double
  turn : Double
}

///|
/// How far it has turned, from 0 to a whole turn, wherever its tip touches the outline.
fn Swing::touches(self : Swing) -> Array[Double] {
  let { outline, pivot, arm, r, start, turn, } = self
  let out : Array[Double] = []
  let take = (a : Double, keep : (@values.Vec2) -> Bool) => {
    let turned = rem_euclid(turn * (a - start), TAU)
    if @values.is_finite(turned) &&
      turned < TAU &&
      keep(pivot + at_angle(a).scale(arm)) {
      out.push(turned)
    }
  }
  // The angles of the directions whose product with `w` is `h`.
  let meet = (w : @values.Vec2, h : Double) => {
    let len = w.len()
    if len <= 0.0 || !@values.is_finite(h / len) || (h / len).abs() > 1.0 {
      return ([] : Array[Double])
    }
    let (base, spread) = (w.angle(), @det.acos(fmin(fmax(h / len, -1.0), 1.0)))
    [base + spread, base - spread]
  }
  for edge in outline.edges() {
    let (p, q) = edge
    let near = dist_to_segment(pivot, p, q)
    let far = fmax((p - pivot).len(), (q - pivot).len())
    if near > arm + r || far < arm - r {
      continue
    }
    let len = p.dist(q)
    guard (q - p).normalized() is Some(e) else { continue }
    let m = e.perp()
    for side in (if r > 0.0 { [r, -r] } else { [0.0] }) {
      for a in meet(m.scale(arm), side - (pivot - p).dot(m)) {
        take(a, t => {
          let foot = (t - p).dot(e)
          foot >= 0.0 && foot <= len
        })
      }
    }
    if r > 0.0 {
      let w = p - pivot
      for a in meet(w, (arm * arm + w.len2() - r * r) / (2.0 * arm)) {
        take(a, _ => true)
      }
    }
  }
  out.sort_by((a, b) => a.compare(b))
  out
}

///|
/// Whether its tip goes into the outline by more than `slack` once turned that far.
fn Swing::overlaps(self : Swing, turned : Double, slack : Double) -> Bool {
  let at = self.pivot +
    at_angle(self.start + self.turn * turned).scale(self.arm)
  let mut gap = @double.infinity
  for edge in self.outline.edges() {
    gap = fmin(gap, dist_to_segment(at, edge.0, edge.1))
  }
  // A point on an edge only touches it.
  gap < self.r - slack || (gap > slack && self.outline.contains(at))
}

///|
/// How far it turns to the first touch; `None` when it misses the outline or starts on it.
fn Swing::first(self : Swing) -> Double? {
  if self.overlaps(0.0, -2.220446049250313e-16) {
    return None
  }
  self.touches().iter().find_first(t => t > 0.0)
}

///|
/// Where it is after the cam turned on a little, having touched at `from`: pushed back where its
/// tip is in the outline now, else on to the next touch. So it stays on the part it rides.
fn Swing::next(self : Swing, from : Double, slack : Double) -> Double? {
  let touches = self.touches()
  let clear = (t : Double) => !self.overlaps(t, slack)
  if self.overlaps(from, slack) {
    touches.rev_iter().find_first(t => t < from && clear(t))
  } else {
    touches.iter().find_first(t => t >= from - 1.0e-12 && clear(t))
  }
}

///|
fn dist_to_segment(
  x : @values.Vec2,
  p : @values.Vec2,
  q : @values.Vec2,
) -> Double {
  let d = q - p
  let t = if d.len2() > 0.0 {
    fmin(fmax((x - p).dot(d) / d.len2(), 0.0), 1.0)
  } else {
    0.0
  }
  x.dist(p + d.scale(t))
}

///|
/// The area inside, worked out from its first point.
fn area_in(outline : Outline) -> Double {
  guard outline.iter().head() is Some(o) else { return 0.0 }
  let mut sum = 0.0
  for edge in outline.edges() {
    sum += (edge.0 - o).cross(edge.1 - o)
  }
  sum / 2.0
}

///|
fn cam_error(why : String) -> JointError {
  Invalid("cam: \{why}")
}

///|
/// All a table is worked out from, in the frame C.
priv struct CamSetup {
  /// As it is where the cam's value is 0.
  outline : Outline
  /// 1 when the cam turns by its value about C's z, -1 when against it.
  turn : Double
  /// A sliding follower's line, or the pivot of one that swings.
  at : @values.Vec2
  dir : @values.Vec2
  /// From the pivot to the tip as they are now.
  arm : @values.Vec2?
  /// The side of its line it rides from, or the way it turns to the cam.
  side : Double
  /// The follower's value for each mm along `dir`, or each radian.
  gain : Double
  radius : Double
  flat : Bool
  size : Double
  frame : Mat
  /// The occurrence the follower's joint moves.
  moving : UInt64
}

///|
fn Setting::is_fixed(self : Setting, occurrence : UInt64) -> Bool {
  occurrence == 0 ||
  self.parts.iter().any(p => p.id == occurrence && p.grounded)
}

///|
/// How many joints that move are between an occurrence and each other one, but for the joints
/// `skip`. All that is fixed counts as one.
fn Setting::hops(
  self : Setting,
  assembly : Assembly,
  from : UInt64,
  skip : Array[UInt64],
) -> Map[UInt64, Int32] {
  let world = @uint64.MAX_VALUE
  let next : Map[UInt64, Array[(UInt64, Int32)]] = Map([])
  let join = (a : UInt64, b : UInt64, cost : Int32) => {
    next.get_or_init(a, () => []).push((b, cost))
    next.get_or_init(b, () => []).push((a, cost))
  }
  let mut taken = 0
  for j in assembly.joints {
    if j.suppressed || skip.contains(j.id) {
      continue
    }
    if taken == MAX_JOINTS {
      break
    }
    taken += 1
    join(j.a.occurrence, j.b.occurrence, if j.kind is Rigid { 0 } else { 1 })
  }
  join(0, world, 0)
  for p in self.parts {
    if p.grounded {
      join(p.id, world, 0)
    }
  }
  let cost : Map[UInt64, Int32] = Map([(from, 0)])
  let done : Set[UInt64] = Set([])
  let queue : @deque.Deque[UInt64] = Deque([from])
  while queue.pop_front() is Some(o) {
    if done.contains(o) {
      continue
    }
    done.insert(o)
    let here = cost.get(o).unwrap_or(0)
    for step in next.get(o).unwrap_or([]) {
      let d = here + step.1
      if !(cost.get(step.0) is Some(c) && c <= d) {
        cost[step.0] = d
        if step.1 == 0 {
          queue.push_front(step.0)
        } else {
          queue.push_back(step.0)
        }
      }
    }
  }
  cost
}

///|
/// The occurrence that moves on a joint: the side that isn't fixed, else the one farther from the
/// design through the other joints, else b (`moving_occurrence`).
fn Setting::moving_side(
  self : Setting,
  assembly : Assembly,
  j : Joint,
) -> UInt64 {
  let (a, b) = (j.a.occurrence, j.b.occurrence)
  match (self.is_fixed(a), self.is_fixed(b)) {
    (true, false) => return b
    (false, true) => return a
    _ => ()
  }
  let from_root = self.hops(assembly, 0, [j.id, 0])
  match (from_root.get(a), from_root.get(b)) {
    (Some(da), Some(db)) if db < da => a
    (None, Some(_)) => a
    _ => b
  }
}

///|
/// What a message calls a part: its component's name.
fn Setting::part_name(
  self : Setting,
  occurrence : UInt64,
  component : UInt64?,
) -> String {
  let part = self.parts.iter().find_first(p => p.id == occurrence)
  let component = match component {
    Some(c) => Some(c)
    None if occurrence == 0 => Some(0)
    None => part.map(p => p.component)
  }
  if occurrence == 0 && component.unwrap_or(0) == 0 {
    return "the root design"
  }
  if component is Some(c) && c != 0 && self.names.get(c) is Some(name) {
    return name
  }
  match (part, component) {
    (Some(p), _) => p.name
    (None, Some(c)) => "Component\{c}"
    (None, None) => "occurrence \{occurrence}"
  }
}

///|
/// Whether a slider moves an occurrence, or a component (`part_slides`).
fn Setting::part_slides(
  self : Setting,
  assembly : Assembly,
  occurrence : UInt64?,
  component : UInt64?,
) -> Bool {
  if occurrence is Some(o) && self.is_fixed(o) {
    return false
  }
  let placed = (o : UInt64) => {
    if o == 0 {
      Some(0UL)
    } else {
      self.parts.iter().find_first(p => p.id == o).map(p => p.component)
    }
  }
  let component = match (component, occurrence) {
    (Some(c), _) => Some(c)
    (None, Some(o)) => placed(o)
    (None, None) => None
  }
  let sliders = assembly.joints
    .iter()
    .filter(j => !j.suppressed && j.kind is Slider)
    .map(j => self.moving_side(assembly, j))
    .to_array()
  if sliders.any(o => {
      occurrence == Some(o) || (component is Some(c) && placed(o) == Some(c))
    }) {
    return true
  }
  guard occurrence is Some(o) else { return false }
  for other, cost in self.hops(assembly, o, [0, 0]) {
    if cost == 0 && other != o && sliders.contains(other) {
      return true
    }
  }
  false
}

///|
/// The refusal of an outline on a part the cam's joint doesn't turn.
fn Setting::off_the_cam(
  self : Setting,
  assembly : Assembly,
  cam : Joint,
  occurrence : UInt64?,
  component : UInt64?,
) -> JointError {
  let turned = self.moving_side(assembly, cam)
  let mut turned_name = self.part_name(turned, None)
  let mut name = self.part_name(occurrence.unwrap_or(0), component)
  if turned_name == name {
    let own = (id : UInt64) => self.parts.iter().find_first(p => p.id == id)
    if own(turned) is Some(p) {
      turned_name = p.name
    }
    if occurrence is Some(o) {
      if own(o) is Some(p) {
        name = p.name
      }
      if turned_name == name {
        name = "\{name} (occurrence \{o})"
      }
    }
  }
  let note = if self.part_slides(assembly, occurrence, component) {
    ", which slides. Cams on sliding parts are not supported yet."
  } else {
    "."
  }
  cam_error(
    "the Cam joint must turn the part the profile is on; \{cam.name} turns \{turned_name}, while the profile is on \{name}\{note}",
  )
}

///|
/// The outline as its part has it, the occurrence it is on, and its size (`profile_points`).
fn Setting::cam_outline(
  self : Setting,
  assembly : Assembly,
  cam : Joint,
  profile : CamProfile,
  fa : Mat,
  fb : Mat,
) -> (Array[@values.Vec3], UInt64, Double) raise JointError {
  let occurrence = match profile {
    Sketch(sketch~, ..) => {
      let component = (self.sketch_owner)(sketch)
      let sides = [cam.b.occurrence, cam.a.occurrence].filter(o => {
        (Some(self.component_of(o)) catch { _ => None }) == Some(component)
      })
      match sides {
        [o] => o
        [] =>
          raise self.off_the_cam(
            assembly,
            cam,
            self.parts
            .iter()
            .find_first(p => p.component == component)
            .map(p => p.id),
            Some(component),
          )
        _ =>
          raise cam_error(
            "both sides of the cam joint are that sketch's component: pick the cam's edges instead",
          )
      }
    }
    Edges(occurrence~, picks~, ..) => {
      if occurrence != cam.a.occurrence && occurrence != cam.b.occurrence {
        raise self.off_the_cam(assembly, cam, Some(occurrence), None)
      }
      if picks.is_empty() ||
        picks.length() > MAX_OUTLINE_EDGES ||
        !picks.all(p => p.is_finite()) {
        raise cam_error("pick 1 to \{MAX_OUTLINE_EDGES} edges")
      }
      occurrence
    }
  }
  let (points, size) = (self.outline)(
    self.component_of(occurrence),
    profile,
    if occurrence == cam.b.occurrence {
      fb
    } else {
      fa
    },
  )
  (points, occurrence, size)
}

///|
/// Whether a follower is on its joint's b side: the side its guide is on is fewer moving joints from
/// what the cam turns against. A guide joined only to the cam would turn with it.
fn Setting::follower_is_b(
  self : Setting,
  assembly : Assembly,
  cam : Joint,
  follower : Joint,
  fixed : UInt64,
  on : UInt64,
) -> Bool raise JointError {
  let skip = [cam.id, follower.id]
  let (a, b) = (follower.a.occurrence, follower.b.occurrence)
  let from = self.hops(assembly, fixed, skip)
  match (from.get(a), from.get(b)) {
    (Some(a), Some(b)) => a <= b
    (Some(_), None) => true
    (None, Some(_)) => false
    (None, None) => {
      let from = self.hops(assembly, on, skip)
      if from.contains(a) || from.contains(b) {
        raise cam_error(
          "the follower's guide turns with the cam's profile (put it on the part the cam turns against)",
        )
      }
      true
    }
  }
}

///|
/// The joints, the frames and the outline a link's table comes from (`setup`).
fn Setting::cam_setup(
  self : Setting,
  assembly : Assembly,
  l : MotionLink,
  c : Cam,
) -> CamSetup raise JointError {
  let joint = (id : UInt64) => {
    guard assembly.joint(id) is Some(j) else {
      raise JointError::Unknown("joint \{id}")
    }
    j
  }
  let cam = joint(l.a)
  let fol = joint(l.b)
  if cam.kind is Slider {
    raise cam_error(
      "cams on sliding parts are not supported yet (the cam turns on a revolute joint)",
    )
  }
  if !(cam.kind is Revolute) {
    raise cam_error("the cam turns on a revolute joint")
  }
  if !(fol.kind is (Slider | Revolute)) {
    raise cam_error("the follower slides (slider) or swings (revolute)")
  }
  if cam.a.occurrence == cam.b.occurrence {
    raise cam_error("the cam joint joins two parts")
  }
  let fa = cam.offset_frame_a(self.origin_frame(cam.a))
  let fb = self.origin_frame(cam.b)
  let (points, on, size) = self.cam_outline(assembly, cam, c.profile, fa, fb)
  if points.length() < 3 ||
    points.length() > MAX_OUTLINE_POINTS ||
    !@values.is_finite(size) ||
    size <= 0.0 {
    raise cam_error("the profile must have 3 to \{MAX_OUTLINE_POINTS} points")
  }
  let inverse = (m : Mat) => {
    guard m.inverse() is Some(i) else { raise cam_error("degenerate frame") }
    i
  }
  let on_b = on == cam.b.occurrence
  let (frame, own, fixed) = if on_b {
    (
      self.world(cam.a.occurrence).times(fa),
      cam.mate().times(inverse(fb)),
      cam.a.occurrence,
    )
  } else {
    (
      self.world(cam.b.occurrence).times(fb).times(inverse(cam.mate())),
      inverse(fa),
      cam.b.occurrence,
    )
  }
  let v = points.map(p => own.point(p))
  let mut sum = 0.0
  for p in v {
    sum += p.z
  }
  let mean = sum / v.length().to_double()
  if v.any(p => (p.z - mean).abs() > 1.0e-6 * size + 1.0e-9) {
    raise cam_error("the profile must lie in a plane square to the cam's axis")
  }
  let outline = @geom.Ring::new(v.map(p => @values.vec2(p.x, p.y)))
  if !outline.iter().all(p => p.is_finite()) ||
    area_in(outline).abs() <= 1.0e-12 * size * size {
    raise cam_error("the profile encloses no area")
  }
  let to_frame = inverse(frame)
  let moves_b = self.follower_is_b(assembly, cam, fol, fixed, on)
  let ga = fol.offset_frame_a(self.origin_frame(fol.a))
  let gb = self.origin_frame(fol.b)
  let guide = if moves_b {
    self.world(fol.a.occurrence).times(ga)
  } else {
    self.world(fol.b.occurrence).times(gb).times(inverse(fol.mate()))
  }
  let guide = to_frame.times(guide)
  let g = guide.point(@values.vec3_zero)
  let d = guide.vector(@values.vec3_z)
  let (moving, gain) = if moves_b {
    (fol.b.occurrence, 1.0)
  } else {
    (fol.a.occurrence, -1.0)
  }
  let (radius, flat) = match c.follower {
    Knife => (0.0, false)
    Roller(radius) => (self.length_of(radius), false)
    Flat => (0.0, true)
  }
  let side = if c.reverse { -1.0 } else { 1.0 }
  let turn = if on_b { 1.0 } else { -1.0 }
  let at = @values.vec2(g.x, g.y)
  let place = (o : Origin) => {
    to_frame.times(self.world(o.occurrence).times(self.origin_frame(o)))
  }
  let face = if c.follower is Roller(Circle(o)) { Some(o) } else { None }
  if c.follower is Roller(_) {
    for o in [c.tip, face] {
      if o is Some(o) && o.snap is CircleCenter(..) {
        let z = place(o).axis(2)
        if @values.vec3(z.x, z.y, 0.0).len() > 1.0e-6 {
          raise cam_error("the roller's axis must be parallel to the cam's")
        }
      }
    }
  }
  let tip = match (c.tip, face) {
    (Some(o), _) | (None, Some(o)) => {
      let t = place(o).point(@values.vec3_zero)
      Some(@values.vec2(t.x, t.y))
    }
    (None, None) => None
  }
  if fol.kind is Slider {
    if d.z.abs() > 1.0e-6 {
      raise cam_error("the follower must slide square to the cam's axis")
    }
    guard @values.vec2(d.x, d.y).normalized() is Some(dir) else {
      raise cam_error("degenerate frame")
    }
    // Through its tip, where that is across the line.
    let at = match tip {
      Some(t) => at + dir.perp().scale((t - at).dot(dir.perp()))
      None => at
    }
    return {
      outline,
      turn,
      at,
      dir,
      arm: None,
      side,
      gain,
      radius,
      flat,
      size,
      frame,
      moving,
    }
  }
  if flat {
    raise cam_error("a flat-faced follower slides (use a slider)")
  }
  if @values.vec2(d.x, d.y).len() > 1.0e-6 {
    raise cam_error(
      "the follower must swing about an axis parallel to the cam's",
    )
  }
  guard tip is Some(t) else {
    raise cam_error(
      "an oscillating follower needs its tip (the knife's point or the roller's centre)",
    )
  }
  if at.len() <= 1.0e-9 * size {
    raise cam_error("the follower's pivot is on the cam's axis")
  }
  let arm = t - at
  if arm.len() <= 1.0e-9 * size {
    raise cam_error("the follower's tip is on its pivot")
  }
  {
    outline,
    turn,
    at,
    dir: @values.vec2(1.0, 0.0),
    arm: Some(arm),
    side,
    gain: gain * signum(d.z),
    radius,
    flat,
    size,
    frame,
    moving,
  }
}

///|
/// The follower's places over a turn, both ends included; `place(u, before)` gives it `u` samples
/// on. One that `follows` goes on from where it was and must come back there. A step much larger
/// than those beside it is gone through more finely: a rise shrinks, a jump stays and is refused.
fn over_a_turn(
  place : (Double, Double?) -> Double raise JointError,
  follows : Bool,
  floor : Double,
) -> Array[Double] raise JointError {
  let raw : Array[Double] = []
  for k in 0..<=CAM_SAMPLES {
    raw.push(place(k.to_double(), if follows { raw.last() } else { None }))
  }
  if follows && (raw[0] - raw[CAM_SAMPLES]).abs() > 1.0e-6 {
    raise cam_error(
      "after a turn of the cam the follower does not come back where it started (it would jump)",
    )
  }
  let step = (k : Int32) => (raw[k + 1] - raw[k]).abs()
  for k in 0..<CAM_SAMPLES {
    let d = step(k)
    let around = fmax(
      step((k + CAM_SAMPLES - 1) % CAM_SAMPLES),
      step((k + 1) % CAM_SAMPLES),
    )
    if d <= floor || d <= 3.0 * around {
      continue
    }
    let mut here = raw[k]
    let mut most = 0.0
    for j in 1..<=32 {
      let next = place(
        k.to_double() + j.to_double() / 32.0,
        if follows {
          Some(here)
        } else {
          None
        },
      )
      most = fmax(most, (next - here).abs())
      here = next
    }
    if most > 0.5 * d {
      raise cam_error(
        "the follower would jump near \{k} degrees of the cam's turn (it leaves the profile there)",
      )
    }
  }
  raw
}

///|
/// The follower's values at each sample of a turn of the cam, without the link's offset.
fn Setting::cam_table(
  self : Setting,
  assembly : Assembly,
  l : MotionLink,
  c : Cam,
) -> Array[Double] raise JointError {
  let s = self.cam_setup(assembly, l, c)
  let start = s.at.angle()
  let follows = s.arm is Some(_)
  let place = (u : Double, before : Double?) => {
    // The follower turned back, not the outline on.
    let q = -s.turn * TAU * u / CAM_SAMPLES.to_double()
    match s.arm {
      None =>
        match
          first_contact_along(
            s.outline,
            turned(s.at, q),
            turned(s.dir.scale(s.side), q),
            s.radius,
            s.flat,
          ) {
          Some(t) => t * s.side
          None =>
            raise cam_error("the follower's line misses the cam at some angles")
        }
      Some(arm) => {
        let swing = Swing::{
          outline: s.outline,
          pivot: turned(s.at, q),
          arm: arm.len(),
          r: s.radius,
          start: start + q,
          turn: s.side,
        }
        let found = match before {
          None => swing.first()
          Some(p) => swing.next(p, 1.0e-9 * s.size)
        }
        guard found is Some(t) else {
          raise cam_error(
            "the follower's arm does not reach the cam at every angle (or starts on it)",
          )
        }
        t
      }
    }
  }
  let raw = over_a_turn(
    place,
    follows,
    if follows {
      1.0e-6
    } else {
      1.0e-6 * s.size
    },
  )
  let out = Array::makei(CAM_SAMPLES, k => {
    s.gain * (if follows { start + s.side * raw[k] } else { raw[k] })
  })
  if !out.all(v => @values.is_finite(v) && v.abs() <= 1.0e9 * fmax(s.size, 1.0)) {
    raise cam_error("the follower's travel is out of range")
  }
  out
}

///|
/// The side a new follower rides from, as `Cam::reverse`: the side of the cam's axis its bodies
/// are on, or the way its arm is turned from pointing away from the axis.
fn Setting::cam_side(
  self : Setting,
  assembly : Assembly,
  l : MotionLink,
  c : Cam,
) -> Bool raise JointError {
  let s = self.cam_setup(assembly, l, { ..c, reverse: false, })
  if s.arm is Some(arm) {
    return rem_euclid(arm.angle() - s.at.angle() + PI, TAU) - PI < 0.0
  }
  let box = (self.bounds)(self.component_of(s.moving))
  if box.is_empty() {
    return false
  }
  guard s.frame.inverse() is Some(inverse) else {
    raise cam_error("degenerate frame")
  }
  let centre = inverse.times(self.world(s.moving)).point(box.center())
  @values.vec2(centre.x, centre.y).dot(s.dir) < 0.0
}

///|
/// The travel of a cam's follower over a turn: its lowest and highest value, in degrees or mm.
/// `None` for another link, or a table that isn't whole.
pub fn Assembly::cam_travel(
  self : Assembly,
  l : MotionLink,
) -> (Double, Double)? {
  if !l.is_cam() || l.lift.length() != CAM_SAMPLES {
    return None
  }
  let angle = self.joint(l.b) is Some(j) && j.kind.is_angle(l.ib)
  let unit = (v : Double) => if angle { degrees(v) } else { v }
  let mut lo = @double.infinity
  let mut hi = -lo
  for v in l.lift {
    lo = fmin(lo, v)
    hi = fmax(hi, v)
  }
  Some((unit(lo + l.offset), unit(hi + l.offset)))
}
