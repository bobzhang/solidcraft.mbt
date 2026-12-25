// The faces that hang over further than a printer can build, measured on the bodies' own surfaces.
// Ported from crates/feature-fabrication/src/overhang.rs and, for the whole report,
// `inspect.overhang.report` of crates/engine/src/cmd/surface_analysis.rs. How far a face can
// lean at all is bounded here from its surface's own form.

///|
/// How near the plate a point still lies on it, in mm.
const ON_PLATE : Double = 1.0e-4

///|
/// An angle so little past the limit is on it, in radians: a thin round far from the origin shows
/// its normals no better.
const ANGLE_ROUNDING : Double = 1.0e-11

///|
const PANELS : Int32 = 16

///|
const PANELS_U : Int32 = 16

///|
const PANELS_V : Int32 = 24

///|
/// How often a panel along u is halved at most, and one along v.
const HALVINGS_U : Int32 = 13

///|
const HALVINGS_V : Int32 = 6

///|
/// From so many samples on a face an area known to 1 % is taken.
const ENOUGH_SAMPLES : Int32 = 120_000

///|
const MOST_SAMPLES : Int32 = 250_000

///|
/// Most bodies and most faces one report measures.
const MOST_BODIES : Int32 = 64

///|
const MOST_FACES : Int32 = 10_000

///|
let half_pi : Double = 1.5707963267948966

///|
/// The part of a face that leans over further than the limit.
pub struct Leaning {
  face : Int32
  area : Double
  /// In degrees from upright: 90 is level, facing down.
  steepest : Double
  steepest_at : @values.Vec3
  lowest_at : @values.Vec3
}

///|
pub struct Overhangs {
  /// The way up, of length 1.
  direction : @values.Vec3
  angle : Double
  tolerance : Double
  /// How high the plate lies along the direction.
  plate : Double?
  area : Double
  /// Each with its body's title.
  faces : Array[(String, Leaning)]
  /// What could not be measured: the body, its face if it is only that, and why.
  unchecked : Array[(String, Int32?, String)]
}

///|
/// The angle limit in effect, in degrees.
pub fn Overhangs::limit(self : Overhangs) -> Double {
  (self.angle + self.tolerance).fmin(90.0)
}

///|
/// The faces of the design that lean over by more than `angle` degrees from upright (and
/// `tolerance` more), built up along `direction`: of the body with the title `body` on a plate
/// under itself, or of all shown bodies on one plate under them all. What lies on the plate
/// doesn't count.
pub fn overhangs(
  model : @build.Model,
  body? : String,
  direction~ : @values.Vec3 = @values.vec3(0.0, 0.0, 1.0),
  angle~ : Double = 45.0,
  tolerance~ : Double = 0.0,
) -> Overhangs raise Refused {
  if !(angle >= 0.0 && angle <= 90.0) {
    raise Refused("The angle must be 0 to 90 degrees from upright.")
  }
  if !(tolerance >= 0.0 && tolerance <= 90.0) {
    raise Refused("The tolerance must be 0 to 90 degrees.")
  }
  guard direction.is_finite() && direction.normalized() is Some(up) else {
    raise Refused("The build direction has no length.")
  }
  let shown = model.bodies()
  let asked = match body {
    Some(title) => {
      chosen(shown, [title]) |> ignore
      shown.filter(b => b.title == title)
    }
    None => shown.filter(b => b.visible && b.opacity > 0.0)
  }
  if asked.length() > MOST_BODIES {
    raise Refused(
      "At most \{MOST_BODIES} shown bodies can be measured at a time: name one of them.",
    )
  }
  let count = asked.fold(init=0, (n, b) => {
    n +
    (match b.brep {
      Some(brep) => brep.faces.length()
      None => 0
    })
  })
  if count > MOST_FACES {
    raise Refused("At most \{MOST_FACES} faces can be measured at a time.")
  }
  let mut plate : Double? = Some(1.0 / 0.0)
  for b in asked {
    guard b.brep is Some(brep) else { continue }
    plate = match (plate, lowest_along(brep, up)) {
      (Some(a), Some(b)) => Some(a.fmin(b))
      _ => None
    }
  }
  if plate is Some(level) && !level.is_finite() {
    plate = None
  }
  let out : Array[(String, Leaning)] = []
  let unchecked = []
  let limit = (angle + tolerance).fmin(90.0)
  for b in asked {
    guard b.brep is Some(brep) else {
      unchecked.push((b.title, None, "its shape isn't known here"))
      continue
    }
    guard plate is Some(level) else {
      unchecked.push((b.title, None, "the build plate could not be found"))
      continue
    }
    let (faces, left) = leaning_faces(brep, up, limit, level)
    for f in faces {
      out.push((b.title, f))
    }
    for f in left {
      unchecked.push((b.title, Some(f.0), f.1))
    }
    if b.holes is Some(_) && !faces.is_empty() {
      unchecked.push((b.title, None, PERFORATED))
    }
  }
  {
    direction: up,
    angle,
    tolerance,
    plate,
    area: out.fold(init=0.0, (sum, f) => sum + f.1.area),
    faces: out,
    unchecked,
  }
}

///|
/// The faces of a body that lean over by more than `limit` degrees above a plate at the height
/// `plate` along `up`, which has length 1; and those that could not be measured, with why.
pub fn leaning_faces(
  body : @brep.Brep,
  up : @values.Vec3,
  limit : Double,
  plate : Double,
) -> (Array[Leaning], Array[(Int32, String)]) {
  let faces = []
  let unchecked = []
  if limit >= 90.0 {
    return (faces, unchecked)
  }
  let outward = Array::make(body.faces.length(), 1.0)
  for shell in body.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if f.face >= 0 && f.face < outward.length() {
          outward[f.face] = if f.forward { 1.0 } else { -1.0 }
        }
      }
    }
  }
  let limit = limit * tau / 360.0
  for i in 0..<body.faces.length() {
    let found = Leans::of(body, i, outward[i], up, limit, plate).measure(
      body, i,
    ) catch {
      Refused(why) => {
        unchecked.push((i, why))
        continue
      }
    }
    if found is Some(f) {
      faces.push(f)
    }
  }
  (faces, unchecked)
}

///|
priv struct LeanSample {
  uv : (Double, Double)
  point : @values.Vec3
  height : Double
  angle : Double
}

///|
priv struct LeanValue {
  /// Past the limit and above the plate.
  passes : Bool
  /// How much area a step in u and v covers.
  jacobian : Double
  /// How far past, above nought where it passes.
  margin : Double
}

///|
/// A face's surface over a box that holds the face, and which way of its natural normal is out.
priv struct LeanForm {
  surf : Surf
  extent : ((Double, Double), (Double, Double))
  outward : Double
}

///|
/// The measuring of one face.
priv struct Leans {
  trims : Trims
  extent : ((Double, Double), (Double, Double))
  /// The same surface in its simplest form.
  form : LeanForm
  outward : Double
  up : @values.Vec3
  limit : Double
  plate : Double
  mut steepest : LeanSample?
  mut lowest : LeanSample?
  mut samples : Int32
}

///|
fn Leans::of(
  body : @brep.Brep,
  face : Int32,
  outward : Double,
  up : @values.Vec3,
  limit : Double,
  plate : Double,
) -> Leans raise Refused {
  let trims = Trims::of(body, face)
  let extent = trims.extent()
  let own = { surf: trims.surf, extent, outward, }
  let form = match trims.surf {
    Net(_) =>
      match simple_form(body.faces[face], trims.surf, extent) {
        Some((surf, extent, same)) =>
          { surf, extent, outward: if same { outward } else { -outward }, }
        None => own
      }
    _ => own
  }
  {
    trims,
    extent,
    form,
    outward,
    up,
    limit,
    plate,
    steepest: None,
    lowest: None,
    samples: 0,
  }
}

///|
/// A plane or round surface that a face written as a spline lies on, the box of the spline's box
/// in its parameters, and whether the two have their natural normals on one side.
fn simple_form(
  face : @brep.Face,
  net : Surf,
  extent : ((Double, Double), (Double, Double)),
) -> (Surf, ((Double, Double), (Double, Double)), Bool)? {
  let form = Surf::of({ ..face, nurbs: None, }) catch { _ => return None }
  if form is Net(_) {
    return None
  }
  let ((u0, u1), (v0, v1)) = extent
  let steps = 32
  let place = (i : Int32, j : Int32) => {
    let part = (lo : Double, hi : Double, k : Int32) => {
      if k == steps {
        hi
      } else {
        lo + (hi - lo) * k.to_double() / steps.to_double()
      }
    }
    (part(u0, u1, i), part(v0, v1, j))
  }
  guard net.partials(0.5 * (u0 + u1), 0.5 * (v0 + v1), 1) is Some(d) &&
    form.nearest(d[0][0], (0.0, 0.0)) is Some((s, t)) &&
    form.partials(s, t, 1) is Some(e) else {
    return None
  }
  let side = d[1][0].cross(d[0][1]).dot(e[1][0].cross(e[0][1]))
  if !(side.abs() > 0.0) {
    return None
  }
  let same = side > 0.0
  if form is Flat(_, _, _) {
    return Some((form, extent, same))
  }
  // Gone through row by row, back and forth, so that a turn is followed.
  let inf = 1.0 / 0.0
  let mut near : (Double, Double)? = None
  let mut across = (inf, -inf)
  let mut along = (inf, -inf)
  let grow = (range : (Double, Double), x : Double) => {
    (range.0.fmin(x), range.1.fmax(x))
  }
  let mut stride = (0.0, 0.0)
  // How far each parameter of the form strays along the lines of the spline's v.
  let mut strays = (0.0, 0.0)
  for i in 0..<=steps {
    let mut first : (Double, Double)? = None
    for k in 0..<=steps {
      let j = if i % 2 == 0 { k } else { steps - k }
      let (u, v) = place(i, j)
      guard net.partials(u, v, 0) is Some(d) else { return None }
      let p = d[0][0]
      guard form.nearest(p, near.unwrap_or((0.0, 0.0))) is Some((s, t)) else {
        return None
      }
      let last = near.unwrap_or((s, t))
      // At a pole every turn is the same.
      let s = if form.at_pole(s, t, 1.0e-7) { last.0 } else { s }
      across = grow(across, s)
      along = grow(along, t)
      stride = (
        stride.0.fmax((s - last.0).abs()),
        stride.1.fmax((t - last.1).abs()),
      )
      let from = first.unwrap_or((s, t))
      strays = (
        strays.0.fmax((s - from.0).abs()),
        strays.1.fmax((t - from.1).abs()),
      )
      first = Some(from)
      near = Some((s, t))
    }
  }
  let still = strays.0 <= 1.0e-9 || strays.1 <= 1.0e-9
  let pad = if still { (1.0e-9, 1.0e-9) } else { stride }
  Some(
    (
      form,
      ((across.0 - pad.0, across.1 + pad.0), (along.0 - pad.1, along.1 + pad.1)),
      same,
    ),
  )
}

///|
/// How far the outward normal `n` leans down, from upright.
fn Leans::angle(self : Leans, n : @values.Vec3) -> Double {
  @det.atan2(-n.dot(self.up), n.cross(self.up).len())
}

///|
fn Leans::measure(
  self : Leans,
  body : @brep.Brep,
  face : Int32,
) -> Leaning? raise Refused {
  let within = match self.form.surf {
    Net(net) => self.net_within(net)
    _ => self.most() <= self.limit + ANGLE_ROUNDING
  }
  if within {
    return None
  }
  let ((u0, u1), (v0, v1)) = self.extent
  if !(u0.is_finite() && u1.is_finite() && v0.is_finite() && v1.is_finite()) {
    raise Refused("the face has no bounds")
  }
  let mut whole : Double? = None
  let mut level = false
  if self.form.surf is Flat(o, x, y) && x.cross(y).normalized() is Some(n) {
    level = n.cross(self.up).len() <= 7.0e-15
    if level && o.dot(self.up) - self.plate <= ON_PLATE {
      return None
    }
    // All of it counts, or all but a strip along the plate.
    if level || self.trims.lowest(self.up) - self.plate > ON_PLATE {
      whole = Some(
        @tess.face_area(body, face) catch {
          e => raise Refused(e.message())
        },
      )
    }
  }
  let area = match whole {
    Some(area) => {
      for i in 0..<PANELS {
        let u = u0 + (u1 - u0) * (i.to_double() + 0.5) / PANELS.to_double()
        for span in self.trims.ranges(false, u) {
          self.value(u, 0.5 * (span.0 + span.1)) |> ignore
        }
        if self.lowest is Some(_) {
          break
        }
      }
      area
    }
    None => self.over_u(u0, u1)
  }
  if !(area.is_finite() && area > 0.0) {
    raise Refused("no part of the face was found past the limit")
  }
  if !level {
    for r in self.trims.reaches {
      guard r.trim is Some(trim) else { continue }
      for k in 0..<=PANELS {
        let f = k.to_double() / PANELS.to_double()
        let (u, v) = trim.at(r.start.0 + (r.end.0 - r.start.0) * f)
        (self.value(u, v) |> ignore) catch {
          _ => ()
        }
      }
    }
  }
  guard self.steepest is Some(steepest) && self.lowest is Some(lowest) else {
    raise Refused("no point of the face was found past the limit")
  }
  let (steepest, lowest) = if !level {
    (self.refined(steepest, s => s.angle), self.refined(lowest, s => -s.height))
  } else {
    (steepest, lowest)
  }
  Some({
    face,
    area,
    steepest: steepest.angle * 360.0 / tau,
    steepest_at: steepest.point,
    lowest_at: lowest.point,
  })
}

///|
/// Just inside a stretch at its ends, where a seam or a pole may lie.
fn inside(x : Double, lo : Double, hi : Double) -> Double {
  let margin = (hi - lo) * 1.0e-10
  x.fmax(lo + margin).fmin(hi - margin)
}

///|
fn Leans::look(
  self : Leans,
  u : Double,
  v : Double,
) -> (LeanSample, LeanValue) raise Refused {
  guard self.trims.surf.partials(u, v, 1) is Some(d) &&
    d[1][0].cross(d[0][1]) is square &&
    square.normalized() is Some(n) else {
    raise Refused("the face's surface can't be read there")
  }
  let angle = self.angle(n.scale(self.outward))
  let point = d[0][0]
  let height = point.dot(self.up)
  let margin = (angle - (self.limit + ANGLE_ROUNDING)).fmin(
    height - self.plate - ON_PLATE,
  )
  let jacobian = square.len()
  if !(jacobian.is_finite() && margin.is_finite()) {
    raise Refused("the face's surface can't be read there")
  }
  (
    { uv: (u, v), point, height, angle, },
    { passes: margin > 0.0, jacobian, margin, },
  )
}

///|
fn Leans::value(
  self : Leans,
  u : Double,
  v : Double,
) -> LeanValue raise Refused {
  if self.samples >= MOST_SAMPLES {
    raise Refused("the face takes too many samples")
  }
  self.samples += 1
  let (sample, value) = self.look(u, v)
  if value.passes {
    if !(self.steepest is Some(best) && best.angle >= sample.angle) {
      self.steepest = Some(sample)
    }
    if !(self.lowest is Some(best) && best.height <= sample.height) {
      self.lowest = Some(sample)
    }
  }
  value
}

///|
/// The best place near `best` by `score`, looked for in steps that halve.
fn Leans::refined(
  self : Leans,
  best : LeanSample,
  score : (LeanSample) -> Double,
) -> LeanSample {
  let ((u0, u1), (v0, v1)) = self.extent
  let mut best = best
  let mut du = (u1 - u0) / PANELS.to_double()
  let mut dv = (v1 - v0) / PANELS.to_double()
  for _ in 0..<12 {
    let (u, v) = best.uv
    for a in [-du, 0.0, du] {
      let u = inside(u + a, u0, u1)
      let spans = self.trims.ranges(false, u) catch { _ => continue }
      for span in spans {
        for b in [-dv, 0.0, dv] {
          let (sample, value) = self.look(u, inside(v + b, span.0, span.1)) catch {
            _ => continue
          }
          if value.passes && score(sample) > score(best) {
            best = sample
          }
        }
      }
    }
    du *= 0.5
    dv *= 0.5
  }
  best
}

///|
fn simpson(
  a : (Double, Double),
  middle : Double,
  b : (Double, Double),
) -> Double {
  (b.0 - a.0) * (a.1 + 4.0 * middle + b.1) / 6.0
}

///|
/// A panel along u: its ends and middle with their values, those at its quarters, what its
/// halves come to and how far that is from the whole.
priv struct LeanPanel {
  left : (Double, Double)
  centre : (Double, Double)
  right : (Double, Double)
  quarters : (Double, Double)
  halves : (Double, Double)
  error : Double
  halvings : Int32
}

///|
fn Leans::panel(
  self : Leans,
  left : (Double, Double),
  middle : Double,
  right : (Double, Double),
  estimate : Double,
  halvings : Int32,
) -> LeanPanel raise Refused {
  let centre = (0.5 * (left.0 + right.0), middle)
  let a = self.along_v(0.5 * (left.0 + centre.0))
  let b = self.along_v(0.5 * (centre.0 + right.0))
  let halves = (simpson(left, a, centre), simpson(centre, b, right))
  let error = (halves.0 + halves.1 - estimate).abs()
  if !error.is_finite() {
    raise Refused("the face's area is not a number")
  }
  { left, centre, right, quarters: (a, b), halves, error, halvings, }
}

///|
/// The area between two u, the panel with the largest error halved first.
fn Leans::over_u(
  self : Leans,
  lo : Double,
  hi : Double,
) -> Double raise Refused {
  if hi <= lo {
    return 0.0
  }
  // The largest error first; `heap[k]` is no smaller than `heap[2k + 1]` and `heap[2k + 2]`.
  let heap : Array[LeanPanel] = []
  let push = (p : LeanPanel) => {
    if p.error > 0.0 && p.halvings > 0 {
      heap.push(p)
      let mut k = heap.length() - 1
      while k > 0 && heap[(k - 1) / 2].error < heap[k].error {
        heap.swap(k, (k - 1) / 2)
        k = (k - 1) / 2
      }
    }
  }
  let pop = () => {
    let n = heap.length()
    if n == 0 {
      None
    } else {
      heap.swap(0, n - 1)
      let top = heap.pop()
      let mut k = 0
      while true {
        let mut m = k
        for c in [2 * k + 1, 2 * k + 2] {
          if c < heap.length() && heap[c].error > heap[m].error {
            m = c
          }
        }
        if m == k {
          break
        }
        heap.swap(k, m)
        k = m
      }
      top
    }
  }
  let mut left = (lo, self.along_v(lo))
  let mut area = 0.0
  let mut error = 0.0
  for n in 1..<=PANELS_U {
    let x = lo + (hi - lo) * (n.to_double() / PANELS_U.to_double())
    let right = (x, self.along_v(x))
    let middle = self.along_v(0.5 * (left.0 + x))
    let p = self.panel(
      left,
      middle,
      right,
      simpson(left, middle, right),
      HALVINGS_U,
    )
    area += p.halves.0 + p.halves.1
    error += p.error
    push(p)
    left = right
  }
  while error > 1.0e-10 + 1.0e-6 * area.abs() {
    if self.samples >= ENOUGH_SAMPLES {
      if error <= 1.0e-2 * area.abs() {
        break
      }
      raise Refused("the face's area does not settle")
    }
    guard pop() is Some(p) else { break }
    area -= p.halves.0 + p.halves.1
    error = (error - p.error).fmax(0.0)
    for
      half in [
        self.panel(p.left, p.quarters.0, p.centre, p.halves.0, p.halvings - 1),
        self.panel(p.centre, p.quarters.1, p.right, p.halves.1, p.halvings - 1),
      ] {
      area += half.halves.0 + half.halves.1
      error += half.error
      push(half)
    }
  }
  area
}

///|
/// What passes on the line at `u`, by the area each step along u covers.
fn Leans::along_v(self : Leans, u : Double) -> Double raise Refused {
  let (lo, hi) = self.extent.0
  let u = inside(u, lo, hi)
  let mut sum = 0.0
  for span in self.trims.ranges(false, u) {
    let line = {
      at: v => self.value(u, inside(v, span.0, span.1)),
      length: span.1 - span.0,
    }
    sum += line.whole(span.0)
  }
  sum
}

///|
/// A stretch of a line whose places pass or don't: `at` is asked for each.
priv struct LeanLine {
  at : (Double) -> LeanValue raise Refused
  length : Double
}

///|
priv struct LeanPoint {
  v : Double
  value : LeanValue
}

///|
fn LeanLine::point(self : LeanLine, v : Double) -> LeanPoint raise Refused {
  { v, value: (self.at)(v), }
}

///|
fn LeanLine::between(
  self : LeanLine,
  a : LeanPoint,
  b : LeanPoint,
) -> LeanPoint raise Refused {
  self.point(0.5 * (a.v + b.v))
}

///|
fn LeanPoint::area(self : LeanPoint) -> (Double, Double) {
  (self.v, self.value.jacobian)
}

///|
fn LeanPoint::marked(self : LeanPoint, passes : Bool) -> LeanPoint {
  { ..self, value: { ..self.value, passes, }, }
}

///|
fn lean_simpson(a : LeanPoint, m : LeanPoint, b : LeanPoint) -> Double {
  simpson(a.area(), m.value.jacobian, b.area())
}

///|
fn LeanLine::whole(self : LeanLine, from : Double) -> Double raise Refused {
  let mut left = self.point(from)
  let mut sum = 0.0
  for n in 1..<=PANELS_V {
    let right = self.point(
      from + self.length * (n.to_double() / PANELS_V.to_double()),
    )
    let middle = self.between(left, right)
    sum += self.panel(left, middle, right, HALVINGS_V)
    left = right
  }
  sum
}

///|
/// Whether places that do not pass may have one that does between them: the parabola through
/// three of them comes near.
fn may_pass(margins : Array[Double]) -> Bool {
  if margins.iter().any(m => m.is_nan() || m == 1.0 / 0.0) {
    return true
  }
  for i in 0..<(margins.length() - 2) {
    let (a, b, c) = (margins[i], margins[i + 1], margins[i + 2])
    if !(a.is_finite() && b.is_finite() && c.is_finite()) {
      continue
    }
    let bend = a - 2.0 * b + c
    if bend < -1.0e-15 {
      let slope = c - a
      let s = -slope / (2.0 * bend)
      if s.abs() < 1.0 && b + 0.5 * slope * s + 0.5 * bend * s * s >= -1.0e-4 {
        return true
      }
    }
  }
  false
}

///|
fn LeanLine::panel(
  self : LeanLine,
  a : LeanPoint,
  m : LeanPoint,
  b : LeanPoint,
  halvings : Int32,
) -> Double raise Refused {
  match (a.value.passes, m.value.passes, b.value.passes) {
    (false, false, false) => {
      let margin = (p : LeanPoint) => p.value.margin
      if halvings == 0 ||
        (halvings < HALVINGS_V && !may_pass([margin(a), margin(m), margin(b)])) {
        return 0.0
      }
      let l = self.between(a, m)
      let r = self.between(m, b)
      if l.value.passes ||
        r.value.passes ||
        may_pass([margin(a), margin(l), margin(m), margin(r), margin(b)]) {
        self.panel(a, l, m, halvings - 1) + self.panel(m, r, b, halvings - 1)
      } else {
        0.0
      }
    }
    (true, true, true) => self.smooth(a, m, b, lean_simpson(a, m, b), halvings)
    _ => self.half(a, m, halvings) + self.half(m, b, halvings)
  }
}

///|
fn LeanLine::half(
  self : LeanLine,
  a : LeanPoint,
  b : LeanPoint,
  halvings : Int32,
) -> Double raise Refused {
  match (a.value.passes, b.value.passes) {
    (false, false) => 0.0
    (true, true) => {
      let m = self.between(a, b)
      if m.value.passes {
        let estimate = lean_simpson(a, m, b)
        if halvings == 0 {
          estimate
        } else {
          self.smooth(a, m, b, estimate, halvings - 1)
        }
      } else if halvings == 0 {
        0.0
      } else {
        self.half(a, m, halvings - 1) + self.half(m, b, halvings - 1)
      }
    }
    (true, false) => {
      let cut = self.crossing(a, b)
      let mut sum = self.piece(a, cut.marked(true), halvings)
      if halvings > 0 && b.v - cut.v > self.length * 1.0e-9 {
        let rest = self.between(cut, b)
        if rest.value.passes {
          sum += self.panel(cut.marked(false), rest, b, halvings - 1)
        }
      }
      sum
    }
    (false, true) => {
      let cut = self.crossing(a, b)
      let mut sum = self.piece(cut.marked(true), b, halvings)
      if halvings > 0 && cut.v - a.v > self.length * 1.0e-9 {
        let rest = self.between(a, cut)
        if rest.value.passes {
          sum += self.panel(a, rest, cut.marked(false), halvings - 1)
        }
      }
      sum
    }
  }
}

///|
/// A stretch that passes as far as is known, one end of it a crossing.
fn LeanLine::piece(
  self : LeanLine,
  a : LeanPoint,
  b : LeanPoint,
  halvings : Int32,
) -> Double raise Refused {
  if b.v <= a.v {
    return 0.0
  }
  let m = self.between(a, b)
  if !m.value.passes {
    if halvings == 0 {
      return 0.0
    }
    return self.half(a, m, halvings - 1) + self.half(m, b, halvings - 1)
  }
  if halvings == 0 {
    return lean_simpson(a, m, b)
  }
  let l = self.between(a, m)
  let r = self.between(m, b)
  if l.value.passes && r.value.passes {
    lean_simpson(a, l, m) + lean_simpson(m, r, b)
  } else {
    self.panel(a, l, m, halvings - 1) + self.panel(m, r, b, halvings - 1)
  }
}

///|
fn LeanLine::smooth(
  self : LeanLine,
  a : LeanPoint,
  m : LeanPoint,
  b : LeanPoint,
  estimate : Double,
  halvings : Int32,
) -> Double raise Refused {
  let l = self.between(a, m)
  let r = self.between(m, b)
  if !l.value.passes || !r.value.passes {
    if halvings == 0 {
      return (if l.value.passes { lean_simpson(a, l, m) } else { 0.0 }) +
        (if r.value.passes { lean_simpson(m, r, b) } else { 0.0 })
    }
    return self.panel(a, l, m, halvings - 1) + self.panel(m, r, b, halvings - 1)
  }
  let first = lean_simpson(a, l, m)
  let second = lean_simpson(m, r, b)
  let sum = first + second
  if halvings == 0 || (sum - estimate).abs() <= 1.0e-10 + 1.0e-5 * sum.abs() {
    return sum
  }
  self.smooth(a, l, m, first, halvings - 1) +
  self.smooth(m, r, b, second, halvings - 1)
}

///|
/// Where the line begins or ceases to pass between two places.
fn LeanLine::crossing(
  self : LeanLine,
  a : LeanPoint,
  b : LeanPoint,
) -> LeanPoint raise Refused {
  let small = self.length * 1.0e-9
  let mut a = a
  let mut b = b
  let mut last = a
  for k in 0..<16 {
    let width = b.v - a.v
    if width <= small {
      break
    }
    let rise = b.value.margin - a.value.margin
    let v = if k % 3 != 2 && rise.abs() > 1.0e-15 {
      a.v + (-a.value.margin / rise).fmax(0.05).fmin(0.95) * width
    } else {
      0.5 * (a.v + b.v)
    }
    last = self.point(v)
    if last.value.passes == a.value.passes {
      a = last
    } else {
      b = last
    }
  }
  let middle = 0.5 * (a.v + b.v)
  if (last.v - middle).abs() <= small {
    last
  } else {
    self.point(middle)
  }
}

///|
/// The furthest a plane or round surface leans over within the face's extent, or more than that.
fn Leans::most(self : Leans) -> Double {
  let outward = self.form.outward
  let (u, v) = self.form.extent
  // Down, seen from the surface's natural side.
  let down = self.up.scale(-outward)
  match self.form.surf {
    Flat(_, x, y) =>
      match x.cross(y).normalized() {
        Some(n) => self.angle(n.scale(outward))
        None => half_pi
      }
    Turned(x~, y~, z~, outline~, ..) => {
      // The normal is `cos f · (away from the axis at u) + sin f · z`.
      let round = greatest_wave(down.dot(x), down.dot(y), u)
      let least = -greatest_wave(-down.dot(x), -down.dot(y), u)
      let high = down.dot(z)
      let mut most = -1.0
      let take = (f : (Double, Double), side : Double) => {
        for r in [round, least] {
          most = most.fmax(greatest_wave(side * r, side * high, f))
        }
      }
      match outline {
        Straight(at~, slope~) => {
          // Beyond the tip of a cone the surface is turned inside out.
          let f = -@det.atan2(slope, 1.0)
          let (a, b) = (at + v.0 * slope, at + v.1 * slope)
          if a.fmax(b) > 0.0 {
            take((f, f), 1.0)
          }
          if a.fmin(b) < 0.0 {
            take((f, f), -1.0)
          }
        }
        Round(out~, radius~, from~) => {
          let f = (v.0 + from, v.1 + from)
          let nearest = out - radius.abs()
          take(f, 1.0)
          if nearest < 0.0 &&
            out + radius * -greatest_wave(-1.0, 0.0, f) < -1.0e-9 * radius.abs() {
            take(f, -1.0)
          }
        }
      }
      let most = most.fmin(1.0).fmax(-1.0)
      @det.atan2(most, (1.0 - most * most).fmax(0.0).sqrt())
    }
    Net(_) => half_pi
  }
}

///|
/// The greatest `a cos t + b sin t` for `t` in the range.
fn greatest_wave(a : Double, b : Double, range : (Double, Double)) -> Double {
  let at = (t : Double) => {
    let (s, c) = @det.sin_cos(t)
    a * c + b * s
  }
  let top = @det.atan2(b, a)
  let first = top + ((range.0 - top) / tau).ceil() * tau
  if first <= range.1 {
    @det.hypot(a, b)
  } else {
    at(range.0).fmax(at(range.1))
  }
}

///|
/// Most products of tangents looked at to show that a spline face stays within the limit.
const MOST_PRODUCTS : Int32 = 1_500_000

///|
/// Whether no normal of the spline surface leans over further than the limit within the face, as
/// far as its control points show: they are cut finer until they do.
fn Leans::net_within(self : Leans, net : Net) -> Bool {
  let (u, v) = self.extent
  let spans = (d : Int32, range : (Double, Double)) => {
    let (knots, degree, count) = if d == 0 {
      (net.knots.0, net.degree.0, net.rows.length())
    } else {
      (net.knots.1, net.degree.1, net.rows[0].length())
    }
    let out = []
    for s in degree..<count {
      let (a, b) = (knots[s].fmax(range.0), knots[s + 1].fmin(range.1))
      if a < b {
        out.push((s, (a, b)))
      }
    }
    out
  }
  let cells = []
  let in_v = spans(1, v)
  for a in spans(0, u) {
    for b in in_v {
      cells.push((a, b))
    }
  }
  let (p, q) = net.degree
  let each = p *
    (p + 1) *
    (q + 1) *
    (q + 2) *
    q *
    (q + 1) *
    (p + 1) *
    (p + 2) /
    16
  let mut left = MOST_PRODUCTS / each
  let mut at = 0
  while at < cells.length() {
    if cells.length() - at > left {
      return false
    }
    let ((su, (u0, u1)), (sv, (v0, v1))) = cells[at]
    at += 1
    left -= 1
    let (um, vm) = (0.5 * (u0 + u1), 0.5 * (v0 + v1))
    // What lies past the outline is not the face's.
    if self.trims.clear_of((u0, u1), (v0, v1)) && !self.trims.contains((um, vm)) {
      continue
    }
    if self.patch_within(net.patch((su, (u0, u1)), (sv, (v0, v1)))) {
      continue
    }
    // Nothing shows it where the surface does lean over.
    let shows = (self.look(um, vm).0.angle > self.limit + ANGLE_ROUNDING) catch {
      _ => false
    }
    if shows || um <= u0 || um >= u1 || vm <= v0 || vm >= v1 {
      return false
    }
    for a in [(u0, um), (um, u1)] {
      for b in [(v0, vm), (vm, v1)] {
        cells.push(((su, a), (sv, b)))
      }
    }
  }
  true
}

///|
/// The Bézier points over a stretch inside a knot span, from the control points of that span.
fn stretch_points(
  knots : Array[Double],
  degree : Int32,
  span : Int32,
  stretch : (Double, Double),
  points : Array[@geom.HPoint],
) -> Array[@geom.HPoint] {
  let p = degree
  Array::makei(p + 1, j => {
    let d = points.copy()
    for r in 1..<=p {
      let t = if r <= p - j { stretch.0 } else { stretch.1 }
      for k = p; k >= r; k = k - 1 {
        let lo = knots[span - p + k]
        let hi = knots[span + 1 + k - r]
        let f = (t - lo) / (hi - lo)
        d[k] = d[k - 1].scale(1.0 - f) + d[k].scale(f)
      }
    }
    d[p]
  })
}

///|
/// The Bézier points of the surface over a box, each side with the knot span it lies in.
fn Net::patch(
  self : Net,
  u : (Int32, (Double, Double)),
  v : (Int32, (Double, Double)),
) -> Array[Array[@geom.HPoint]] {
  let (p, q) = self.degree
  let rows = Array::makei(p + 1, i => {
    let row = self.rows[u.0 - p + i]
    stretch_points(
      self.knots.1,
      q,
      v.0,
      v.1,
      Array::makei(q + 1, j => row[v.0 - q + j]),
    )
  })
  let columns = Array::makei(q + 1, j => {
    stretch_points(self.knots.0, p, u.0, u.1, rows.map(row => row[j]))
  })
  Array::makei(p + 1, i => columns.map(column => column[i]))
}

///|
/// The tangents along the first index of a patch are sums of these, none with a factor below
/// nought.
fn patch_tangents(
  rows : Int32,
  columns : Int32,
  at : (Int32, Int32) -> @geom.HPoint,
) -> Array[@values.Vec3] {
  let out = []
  // `w v (P - Q)` of two points.
  let part = (a : @geom.HPoint, b : @geom.HPoint) => {
    a.xyz().scale(b.w) - b.xyz().scale(a.w)
  }
  for i in 1..<rows {
    for k in 0..<i {
      for j in 0..<columns {
        for l in j..<columns {
          out.push(part(at(i, j), at(k, l)) + part(at(i, l), at(k, j)))
        }
      }
    }
  }
  out
}

///|
/// Whether every normal of the patch leans within the limit, by its points alone.
fn Leans::patch_within(
  self : Leans,
  patch : Array[Array[@geom.HPoint]],
) -> Bool {
  let (rows, columns) = (patch.length(), patch[0].length())
  // Seen from its first point, which loses less in the differences.
  let from = patch[0][0].xyz().scale(1.0 / patch[0][0].w)
  let near = patch.map(row => {
    row.map(c => {
      let p = c.xyz() - from.scale(c.w)
      ({ x: p.x, y: p.y, z: p.z, w: c.w, } : @geom.HPoint)
    })
  })
  let along_u = patch_tangents(rows, columns, (i, j) => near[i][j])
  let along_v = patch_tangents(columns, rows, (j, i) => near[i][j])
  let normals = []
  let mut sum = @values.vec3_zero
  for a in along_u {
    for b in along_v {
      let n = a.cross(b).scale(self.outward)
      let size = a.len() * b.len()
      if size > 0.0 {
        normals.push((n, size))
        sum = sum + n.scale(1.0 / size)
      }
    }
  }
  guard sum.normalized() is Some(middle) else { return false }
  // With a direction `d` of length 1, `-n·up <= sin(limit) n·d` for each of them holds for their
  // sums too, and `n·d` is no more than the length of n.
  let most = @det.sin(self.limit)
  for tilt in [0.0, 0.5, 1.5] {
    guard (middle - self.up.scale(tilt)).normalized() is Some(d) else {
      continue
    }
    if normals
      .iter()
      .all(n => -n.0.dot(self.up) <= most * n.0.dot(d) + 1.0e-12 * n.1) {
      return true
    }
  }
  false
}

///|
/// How low the body reaches along `up`, of length 1.
fn lowest_along(body : @brep.Brep, up : @values.Vec3) -> Double? {
  let axis = @values.vec3(up.x.abs(), up.y.abs(), up.z.abs())
  if axis.x == 1.0 || axis.y == 1.0 || axis.z == 1.0 {
    let found = @tess.measure(body) catch { _ => return None }
    let along = (lo : Double, hi : Double, way : Double) => {
      if way > 0.0 {
        lo
      } else {
        -hi
      }
    }
    return Some(
      if axis.x == 1.0 {
        along(found.min.x, found.max.x, up.x)
      } else if axis.y == 1.0 {
        along(found.min.y, found.max.y, up.y)
      } else {
        along(found.min.z, found.max.z, up.z)
      },
    )
  }
  let mut lowest = 1.0 / 0.0
  for i in 0..<body.faces.length() {
    let low = try {
      let trims = Trims::of(body, i)
      trims.lowest(up)
    } catch {
      _ => return None
    }
    lowest = lowest.fmin(low)
  }
  if lowest.is_finite() {
    Some(lowest)
  } else {
    None
  }
}

///|
/// Places from `lo` to `hi`, their ends included: `each` steps between two neighbouring knots, and
/// no fewer than `least` in all.
fn places_between(
  lo : Double,
  hi : Double,
  knots : Array[Double],
  each : Int32,
  least : Int32,
) -> Array[Double] {
  let marks = [lo]
  for k in knots {
    if k > marks[marks.length() - 1] && k < hi {
      marks.push(k)
    }
  }
  marks.push(hi)
  let spans = marks.length() - 1
  let steps = each.max((least + spans - 1) / spans)
  let out = [lo]
  for i in 0..<spans {
    for k in 1..<=steps {
      let f = k.to_double() / steps.to_double()
      out.push(marks[i] * (1.0 - f) + marks[i + 1] * f)
    }
  }
  out
}

///|
/// How low the face reaches along `up`: on its outline, and between it where the surface bends.
fn Trims::lowest(self : Trims, up : @values.Vec3) -> Double raise Refused {
  let height = (u : Double, v : Double) => {
    match self.surf.partials(u, v, 0) {
      Some(d) => d[0][0].dot(up)
      None => 1.0 / 0.0
    }
  }
  let mut best = 1.0 / 0.0
  for r in self.reaches {
    guard r.trim is Some(trim) else { continue }
    let (a, b) = (r.start.0.fmin(r.end.0), r.start.0.fmax(r.end.0))
    let at = (t : Double) => {
      let (u, v) = trim.at(t)
      height(u, v)
    }
    let ts = places_between(a, b, trim.knots, 6, PANELS)
    let hs = ts.map(at)
    for i, h in hs {
      best = best.fmin(h)
      let before = if i > 0 { hs[i - 1] } else { h }
      let after = if i + 1 < hs.length() { hs[i + 1] } else { h }
      if h > before || h > after {
        continue
      }
      let mut t = ts[i]
      let mut low = h
      let mut step = (b - a) / (hs.length() - 1).to_double()
      for _ in 0..<26 {
        for x in [t - step, t + step] {
          if x >= a && x <= b {
            let h = at(x)
            if h < low {
              low = h
              t = x
            }
          }
        }
        step *= 0.5
      }
      best = best.fmin(low)
    }
  }
  if self.surf is Flat(_, _, _) {
    return best
  }
  let ((u0, u1), (v0, v1)) = self.extent()
  let (ku, kv) = self.surf.knots()
  let us = places_between(u0, u1, ku, 4, 2 * PANELS)
  // The lowest place on the line at each u.
  let lines = us.map(u => {
    let mut low : (Double, Double)? = None
    for span in self.ranges(false, inside(u, u0, u1)) {
      for v in places_between(span.0, span.1, kv, 4, PANELS) {
        let h = height(u, v)
        if !(low is Some(l) && l.0 <= h) {
          low = Some((h, v))
        }
      }
    }
    low
  })
  let of_line = (i : Int32) => {
    match lines.get(i) {
      Some(Some(l)) => l.0
      _ => 1.0 / 0.0
    }
  }
  for i, line in lines {
    guard line is Some((h, v)) && h <= of_line(i - 1) && h <= of_line(i + 1) else {
      continue
    }
    let mut p = (us[i], v)
    let mut low = h
    let mut du = (u1 - u0) / (us.length() - 1).to_double()
    let mut dv = (v1 - v0) / PANELS.to_double()
    for _ in 0..<26 {
      let from = p
      for a in [-du, 0.0, du] {
        let u = inside(from.0 + a, u0, u1)
        for span in self.ranges(false, u) {
          for b in [-dv, 0.0, dv] {
            let v = (from.1 + b).fmax(span.0).fmin(span.1)
            let h = height(u, v)
            if h < low {
              low = h
              p = (u, v)
            }
          }
        }
      }
      du *= 0.5
      dv *= 0.5
    }
    best = best.fmin(low)
  }
  best
}
