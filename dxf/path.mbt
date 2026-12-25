// Ported from solidcore-sweep/src/prism/arc_conversion.rs (`polylines`, `exact`, `can_pack` and
// what they need): a path as DXF shapes, an arc in a polyline as a bulge where the written
// numbers still give that arc.

///|
/// A polyline's vertex: `bulge` is tan(sweep / 4) of the edge leaving it.
#derive(Eq, @debug.Debug)
pub(all) struct Vertex {
  mut at : Vec2
  bulge : Double
}

///|
/// What a file holds, in its unit.
#derive(Eq, @debug.Debug)
pub(all) enum Shape {
  Line(Vec2, Vec2)
  Polyline(vertices~ : Array[Vertex], closed~ : Bool)
  /// A polyline whose vertices name only a bulge that isn't zero.
  Plain(vertices~ : Array[Vertex], closed~ : Bool)
  Circle(c~ : Vec2, r~ : Double)
  /// Its ends in degrees, counter-clockwise.
  Arc(c~ : Vec2, r~ : Double, a0~ : Double, a1~ : Double)
  /// Its ends as parameters, counter-clockwise from the major half axis.
  Ellipse(c~ : Vec2, major~ : Vec2, ratio~ : Double, t0~ : Double, t1~ : Double)
  /// A Bezier curve of any degree, its middle weight when it isn't 1.
  Spline(controls~ : Array[Vec2], weight~ : Double?)
  /// Centred on `at`, its baseline at `angle` degrees.
  Text(at~ : Vec2, height~ : Double, angle~ : Double, text~ : String)
}

///|
/// The shape with every length multiplied by `k`.
pub fn Shape::scaled(self : Shape, k : Double) -> Shape {
  let grown = (vertices : Array[Vertex]) => {
    vertices.map(v => { at: v.at.scale(k), bulge: v.bulge, })
  }
  match self {
    Line(a, b) => Line(a.scale(k), b.scale(k))
    Polyline(vertices~, closed~) => Polyline(vertices=grown(vertices), closed~)
    Plain(vertices~, closed~) => Plain(vertices=grown(vertices), closed~)
    Circle(c~, r~) => Circle(c=c.scale(k), r=r * k)
    Arc(c~, r~, a0~, a1~) => Arc(c=c.scale(k), r=r * k, a0~, a1~)
    Ellipse(c~, major~, ratio~, t0~, t1~) =>
      Ellipse(c=c.scale(k), major=major.scale(k), ratio~, t0~, t1~)
    Spline(controls~, weight~) =>
      Spline(controls=controls.map(p => p.scale(k)), weight~)
    Text(at~, height~, angle~, text~) =>
      Text(at=at.scale(k), height=height * k, angle~, text~)
  }
}

///|
fn path_require(holds : Bool, why : String) -> Unit raise DxfError {
  if !holds {
    raise Invalid("DXF path: \{why}")
  }
}

///|
/// The bounds a number of a sheet's file is read back in: whole steps of 1e-9 mm for lengths,
/// 1e-12 for the others, halves away from zero.
fn grid_steps(v : Double, per_unit : Double) -> Int64 {
  let size = v.abs()
  let near = size * per_unit
  let off = @det.fma(size, per_unit, -near)
  let whole = near.floor()
  let rest = near - whole + off
  let steps = whole.to_int64()
  let steps = if rest >= 0.5 { steps + 1L } else { steps }
  if v < 0.0 {
    -steps
  } else {
    steps
  }
}

///|
const LENGTH_STEPS : Double = 1.0e9

///|
const NUMBER_STEPS : Double = 1.0e12

///|
/// Whether two points are written as one.
fn written_alike(a : Vec2, b : Vec2) -> Bool {
  grid_steps(a.x, LENGTH_STEPS) == grid_steps(b.x, LENGTH_STEPS) &&
  grid_steps(a.y, LENGTH_STEPS) == grid_steps(b.y, LENGTH_STEPS)
}

///|
/// The circle a closed path is: arcs of one centre and radius, each starting where the last
/// ends, one turn in all.
fn path_circle(segs : Array[Seg2]) -> (Vec2, Double)? {
  guard segs.get(0) is Some(Arc(center~, radius~, start=first, sweep=way)) else {
    return None
  }
  let mut turned = 0.0
  for seg in segs {
    guard seg is Arc(center=c, radius=r, start~, sweep~) else { return None }
    if c != center ||
      r != radius ||
      sweep == 0.0 ||
      (sweep > 0.0) != (way > 0.0) {
      return None
    }
    let gap = rem_euclid(start - (first + turned), TAU)
    if fmin(gap, TAU - gap) > 4.0e-15 * segs.length().to_double() {
      return None
    }
    turned += sweep
  }
  if (turned.abs() - TAU).abs() <= 4.0e-15 * segs.length().to_double() {
    Some((center, radius))
  } else {
    None
  }
}

///|
/// The run of edges being gathered.
priv struct Run {
  shapes : Array[Shape]
  mut vertices : Array[Vertex]
  mut end : Vec2?
  /// From here on the vertices are zero-length edges, which stand at the run's end.
  mut idle_from : Int32
  mut idle_moved : Bool
  /// Whether everything so far is one run from the path's start.
  mut whole : Bool
  /// The pieces written as one point before the first edge: where they start and end.
  mut lead : (Vec2, Vec2)?
}

///|
fn Run::settle(self : Run) -> Unit {
  if self.idle_moved && self.end is Some(end) {
    for i in self.idle_from..<self.vertices.length() {
      self.vertices[i].at = end
    }
  }
  self.idle_moved = false
}

///|
fn Run::edge(self : Run, a : Vec2, b : Vec2, bulge : Double) -> Unit {
  if self.end is Some(end) && end != a {
    self.flush(false)
    self.whole = false
  } else if self.vertices.is_empty() && self.lead is Some((_, end)) && end != a {
    self.whole = false
  }
  let idle = a == b && bulge == 0.0
  if !idle {
    self.settle()
  }
  self.vertices.push({ at: a, bulge, })
  self.end = Some(b)
  if !idle {
    self.idle_from = self.vertices.length()
  }
}

///|
fn Run::flush(self : Run, closed : Bool) -> Unit {
  guard self.end is Some(end) else { return }
  self.settle()
  if !closed {
    self.vertices.push({ at: end, bulge: 0.0, })
  }
  self.shapes.push(Polyline(vertices=self.vertices, closed~))
  self.vertices = []
  self.end = None
  self.idle_from = 0
}

///|
fn Run::extend_lead(self : Run, a : Vec2, b : Vec2) -> Unit {
  self.lead = match self.lead {
    None => Some((a, b))
    Some((start, end)) if end == a => Some((start, b))
    Some(_) => {
      self.whole = false
      None
    }
  }
}

///|
/// A piece written as one point: it adds no vertex, the run goes on from its end.
fn Run::pass(self : Run, a : Vec2, b : Vec2) -> Unit {
  match self.end {
    Some(end) if end == a => {
      let idle = self.vertices.length() - self.idle_from
      if idle > 0 {
        self.idle_moved = true
      }
      self.end = Some(b)
      if idle > 0 &&
        idle == self.vertices.length() &&
        self.whole &&
        self.shapes.is_empty() {
        self.extend_lead(a, b)
      }
    }
    None if self.whole && self.vertices.is_empty() && self.shapes.is_empty() =>
      self.extend_lead(a, b)
    _ => self.whole = false
  }
}

///|
/// A shape of its own.
fn Run::own(self : Run, shape : Shape) -> Unit {
  self.flush(false)
  self.whole = false
  self.shapes.push(shape)
}

///|
/// An arc as a shape of its own.
fn Run::arc(
  self : Run,
  c : Vec2,
  r : Double,
  start : Double,
  sweep : Double,
) -> Unit raise DxfError {
  if sweep.abs() == TAU {
    self.own(Circle(c~, r~))
    return
  }
  let (a0, a1) = if sweep > 0.0 {
    (start, start + sweep)
  } else {
    (start + sweep, start)
  }
  let degrees = (a : Double) => rem_euclid(a * (180.0 / PI), 360.0)
  let (a0, a1) = (degrees(a0), degrees(a1))
  path_require(
    rem_euclid(written_number(a0), 360.0) !=
    rem_euclid(written_number(a1), 360.0),
    "arc endpoints collapse in the DXF angular representation",
  )
  self.own(Arc(c~, r~, a0~, a1~))
}

///|
/// Whether the numbers of an ellipse survive being written.
fn ellipse_writes(
  c : Vec2,
  major : Vec2,
  ratio : Double,
  t0 : Double,
  t1 : Double,
) -> Bool {
  let within = (p : Vec2) => p.x.abs() <= MAX_LENGTH && p.y.abs() <= MAX_LENGTH
  c.is_finite() &&
  major.is_finite() &&
  ratio >= 1.0e-12 &&
  ratio <= 1.0 &&
  within(c) &&
  within(major) &&
  !written_alike(major, vec2(0.0, 0.0)) &&
  grid_steps(t0, NUMBER_STEPS) != grid_steps(t1, NUMBER_STEPS)
}

///|
/// A Bezier curve as the shape it is: a part of an ellipse, or a spline.
fn curve_shape(seg : Seg2) -> Shape raise DxfError {
  let turn = (t : Double) => {
    let r = rem_euclid(t, TAU)
    if r > TAU - 1.0e-12 {
      0.0
    } else {
      r
    }
  }
  let (controls, weight) = match seg {
    Conic(a~, apex~, b~, w~) => {
      path_require(
        finite(w) && w > 0.0,
        "conic weight must be finite and positive",
      )
      let on : EllipseArc? = Some(conic_ellipse(a, apex, b, w)) catch {
        _ => None
      }
      if on is Some(e) {
        let (t0, t1) = if e.end > e.start {
          (turn(e.start), turn(e.end))
        } else {
          (turn(e.end), turn(e.start))
        }
        if ellipse_writes(e.centre, e.major, e.ratio, t0, t1) {
          return Ellipse(c=e.centre, major=e.major, ratio=e.ratio, t0~, t1~)
        }
      }
      path_require(
        grid_steps(w, NUMBER_STEPS) > 0L,
        "conic weight is not positive at DXF writer precision",
      )
      ([a, apex, b], if w == 1.0 { None } else { Some(w) })
    }
    _ => (controls_of(seg), None)
  }
  Spline(controls~, weight~)
}

///|
/// The points that hold a line or a Bezier curve; an arc has none.
fn controls_of(seg : Seg2) -> Array[Vec2] {
  match seg {
    Line(a~, b~) => [a, b]
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    Bezier(p) => p
    Arc(..) => []
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
  }
}

///|
fn written_number(v : Double) -> Double {
  grid_steps(v, NUMBER_STEPS).to_double() / NUMBER_STEPS
}

///|
/// The circle or the ellipse a closed path is.
fn whole_shape(segs : Array[Seg2]) -> Shape? {
  if path_circle(segs) is Some((c, r)) {
    return Some(Circle(c~, r~))
  }
  if segs.iter().all(seg => seg is Conic(..)) && !segs.is_empty() {
    let whole : (Vec2, Vec2, Double)? = Some(path_ellipse(segs)) catch {
      _ => None
    }
    if whole is Some((c, major, ratio)) {
      // The axis keeps to the side of the first piece's own.
      let first : EllipseArc? = match segs[0] {
        Conic(a~, apex~, b~, w~) =>
          Some(conic_ellipse(a, apex, b, w)) catch {
            _ => None
          }
        _ => None
      }
      let size = (p : Vec2) => fmax(p.x.abs(), p.y.abs())
      let major = if first is Some(first) &&
        size(major) > 0.0 &&
        size(first.major) > 0.0 &&
        dot2(major.over(size(major)), first.major.over(size(first.major))) < 0.0 {
        -major
      } else {
        major
      }
      if ellipse_writes(c, major, ratio, 0.0, TAU) {
        return Some(Ellipse(c~, major~, ratio~, t0=0.0, t1=TAU))
      }
    }
  }
  None
}

///|
/// A path's lines and arcs run together as polylines; its other curves are shapes of their own.
pub fn polylines(
  segs : Array[Seg2],
  closed : Bool,
) -> Array[Shape] raise DxfError {
  path_require(segs.length() <= 200_000, "input piece budget exceeded")
  if closed && whole_shape(segs) is Some(shape) {
    return [shape]
  }
  let run : Run = {
    shapes: [],
    vertices: [],
    end: None,
    idle_from: 0,
    idle_moved: false,
    whole: true,
    lead: None,
  }
  for seg in segs {
    let held = controls_of(seg)
    if held.iter().any(p => p != held[0]) &&
      held.iter().all(p => written_alike(p, held[0])) {
      run.pass(held[0], held[held.length() - 1])
      continue
    }
    match seg {
      Line(a~, b~) => run.edge(a, b, 0.0)
      Arc(center~, radius~, start~, sweep~) => {
        path_require(
          radius > 0.0 && sweep != 0.0 && sweep.abs() <= TAU,
          "an arc has a radius and turns at most once",
        )
        if sweep.abs() == TAU {
          run.arc(center, radius, start, sweep)
          continue
        }
        let (a, b) = (seg.start(), seg.end())
        let packs = (from : Vec2, to : Vec2, sweep : Double) => {
          match arc_bulge(sweep) {
            Some(bulge) if can_pack(from, to, bulge, center, radius, sweep) &&
              !written_alike(from, to) &&
              grid_steps(bulge, NUMBER_STEPS) != 0L => Some(bulge)
            _ => None
          }
        }
        if sweep.abs() > PI {
          let middle = start + sweep * 0.5
          let mid = center + from_angle(middle).scale(radius)
          match (packs(a, mid, sweep * 0.5), packs(mid, b, sweep * 0.5)) {
            (Some(bulge), Some(_)) => {
              run.edge(a, mid, bulge)
              run.edge(mid, b, bulge)
            }
            _ => run.arc(center, radius, start, sweep)
          }
        } else {
          match packs(a, b, sweep) {
            Some(bulge) => run.edge(a, b, bulge)
            None => run.arc(center, radius, start, sweep)
          }
        }
      }
      _ => run.own(curve_shape(seg))
    }
  }
  run.settle()
  let close = closed &&
    run.whole &&
    run.vertices.length() >= 2 &&
    run.end is Some(end) &&
    (
      end == run.vertices[0].at ||
      (
        run.lead is Some((start, to)) &&
        to == run.vertices[0].at &&
        start == end
      )
    ) &&
    !written_alike(
      run.vertices[0].at,
      run.vertices[run.vertices.length() - 1].at,
    )
  run.flush(close)
  run.shapes
}

///|
fn arc_bulge(sweep : Double) -> Double? {
  let bulge = if sweep.abs() == PI {
    signum(sweep)
  } else {
    @det.tan(sweep * 0.25)
  }
  if finite(bulge) && bulge != 0.0 && bulge.abs() <= 1.0 {
    Some(bulge)
  } else {
    None
  }
}

///|
/// The arc of a polyline's edge, `None` for one that has none.
fn bulge_arc(from : Vec2, bulge : Double, to : Vec2) -> Seg2? {
  let chord = to - from
  let length = @det.hypot(chord.x, chord.y)
  if !finite(length) || length == 0.0 || bulge == 0.0 || bulge.abs() > 1.0 {
    return None
  }
  let scaled = length * 0.25 / bulge
  let radius = scaled.abs() * (1.0 + bulge * bulge)
  let center = from.scale(0.5) +
    to.scale(0.5) +
    vec2(chord.x / length, chord.y / length)
    .perp()
    .scale(scaled * (1.0 - bulge * bulge))
  let radial = from - center
  if !center.is_finite() ||
    !finite(radius) ||
    (radial.x == 0.0 && radial.y == 0.0) {
    return None
  }
  Some(
    Arc(center~, radius~, start=radial.angle(), sweep=4.0 * @det.atan(bulge)),
  )
}

///|
/// Points that hold a polyline's edge: its ends and where its arc is furthest along an axis.
fn bulged_edge_points(from : Vertex, to : Vec2, out : Array[Vec2]) -> Unit {
  out.push(from.at)
  out.push(to)
  guard bulge_arc(from.at, from.bulge, to)
    is Some(Arc(center~, radius~, start~, sweep~)) else {
    return
  }
  for
    side in [
      (0.0, vec2(radius, 0.0)),
      (PI / 2.0, vec2(0.0, radius)),
      (PI, vec2(-radius, 0.0)),
      (3.0 * (PI / 2.0), vec2(0.0, -radius)),
    ] {
    let (angle, offset) = side
    let delta = if sweep > 0.0 {
      rem_euclid(angle - start, TAU)
    } else {
      rem_euclid(start - angle, TAU)
    }
    if delta <= sweep.abs() {
      out.push(center + offset)
    }
  }
}

///|
/// Whether the edge from `a` to `z` with `bulge` is the arc round `center`, by the values that
/// are written, within the rounding of its own arithmetic.
fn can_pack(
  a : Vec2,
  z : Vec2,
  bulge : Double,
  center : Vec2,
  radius : Double,
  sweep : Double,
) -> Bool {
  if !is_normal(radius) || signum(bulge) != signum(sweep) || sweep.abs() > PI {
    return false
  }
  let normal_or_zero = (v : Double) => v == 0.0 || is_normal(v)
  let from = a - center
  let to = z - center
  let u = vec2(from.x / radius, from.y / radius)
  let v = vec2(to.x / radius, to.y / radius)
  for pair in [(from.x, u.x), (from.y, u.y), (to.x, v.x), (to.y, v.y)] {
    if !normal_or_zero(pair.0) ||
      !normal_or_zero(pair.1) ||
      (pair.0 != 0.0 && pair.1 == 0.0) {
      return false
    }
  }
  let b = bulge
  let total = u + v
  let d = v - u
  let square = b * b
  let minus = 1.0 - square
  let plus = 1.0 + square
  let chord2 = d.x * d.x + d.y * d.y
  for
    v in [
      total.x,
      total.y,
      d.x,
      d.y,
      square,
      2.0 * b,
      minus,
      2.0 * b * total.x,
      d.y * minus,
      2.0 * b * total.x - d.y * minus,
      2.0 * b * total.y,
      d.x * minus,
      2.0 * b * total.y + d.x * minus,
      d.x * d.x,
      d.y * d.y,
      chord2,
      chord2 * (plus * plus),
      16.0 * square,
      chord2 * (plus * plus) - 16.0 * square,
    ] {
    if !normal_or_zero(v) {
      return false
    }
  }
  if square == 0.0 || chord2 == 0.0 {
    return false
  }
  let norm = (p : Vec2) => fmax(p.x.abs(), p.y.abs())
  let b2_lo = lower_mul(b.abs(), b.abs())
  let plus_lo = lower_add(1.0, b2_lo)
  let center_scale = lower_add(
    lower_mul(lower_mul(2.0, b.abs()), lower_add(norm(u), norm(v))),
    lower_mul(norm(d), plus_lo),
  )
  let chord2_lo = lower_add(
    lower_mul(d.x.abs(), d.x.abs()),
    lower_mul(d.y.abs(), d.y.abs()),
  )
  let radius_scale = lower_add(
    lower_mul(chord2_lo, lower_mul(plus_lo, plus_lo)),
    lower_mul(16.0, b2_lo),
  )
  let center_bound = fmin(
    lower_mul(gamma_lower(21.0), center_scale),
    lower_mul(lower_mul(4.0, b.abs()), gamma_lower(21.0)),
  )
  let radius_bound = fmin(
    lower_mul(gamma_lower(19.0), radius_scale),
    lower_mul(lower_mul(16.0, b2_lo), gamma_lower(19.0)),
  )
  let exact = Span::exact
  let fits = try {
    let on_unit = (p : Double, c : Double) => {
      exact(p).sub(exact(c)).over(radius)
    }
    let (ux, uy) = (on_unit(a.x, center.x), on_unit(a.y, center.y))
    let (vx, vy) = (on_unit(z.x, center.x), on_unit(z.y, center.y))
    let ib = exact(b)
    let square = ib.mul(ib)
    let twice = exact(2.0).mul(ib)
    let minus = exact(1.0).sub(square)
    let plus = exact(1.0).add(square)
    let dx = vx.sub(ux)
    let dy = vy.sub(uy)
    let qx = twice.mul(ux.add(vx)).sub(dy.mul(minus))
    let qy = twice.mul(uy.add(vy)).add(dx.mul(minus))
    let qr = dx
      .mul(dx)
      .add(dy.mul(dy))
      .mul(plus.mul(plus))
      .sub(exact(16.0).mul(square))
    qx.fits(center_bound) && qy.fits(center_bound) && qr.fits(radius_bound)
  } catch {
    _ => false
  }
  fits && bulge_arc(a, bulge, z) is Some(_)
}

///|
/// A piece of a path as a shape of its own; `index` counts from 0.
fn exact(seg : Seg2, index : Int32, total : Int32) -> Shape raise DxfError {
  let refuse = (why : String) => {
    Invalid("DXF path: piece \{index + 1} of \{total}: \{why}")
  }
  let writes = (p : Vec2) => p.x.abs() <= MAX_LENGTH && p.y.abs() <= MAX_LENGTH
  match seg {
    Line(a~, b~) => {
      guard a.is_finite() && b.is_finite() else {
        raise refuse("non-finite coordinate")
      }
      guard writes(a) && writes(b) else {
        raise refuse("line endpoint cannot be encoded")
      }
      guard a == b || !written_alike(a, b) else {
        raise refuse("line endpoints collapse at DXF writer precision")
      }
      Line(a, b)
    }
    Arc(center~, radius~, start~, sweep~) => {
      guard center.is_finite() &&
        finite(radius) &&
        finite(start) &&
        finite(sweep) else {
        raise refuse("non-finite circular arc")
      }
      guard radius > 0.0 else { raise refuse("arc radius must be positive") }
      guard sweep != 0.0 else { raise refuse("arc sweep must be nonzero") }
      guard sweep.abs() <= TAU else {
        raise refuse("arc sweep exceeds one turn")
      }
      guard writes(center) else { raise refuse("arc centre cannot be encoded") }
      guard radius <= MAX_LENGTH && grid_steps(radius, LENGTH_STEPS) > 0L else {
        raise refuse("arc radius is not positive at DXF writer precision")
      }
      if sweep.abs() == TAU {
        return Circle(c=center, r=radius)
      }
      let (a0, a1) = if sweep > 0.0 {
        (start, start + sweep)
      } else {
        (start + sweep, start)
      }
      let degrees = (a : Double) => rem_euclid(a * (180.0 / PI), 360.0)
      let (a0, a1) = (degrees(a0), degrees(a1))
      guard degrees_hold(start, sweep, a0, a1) else {
        raise refuse("arc degree endpoints exceed the angular rounding budget")
      }
      guard rem_euclid(written_number(a0), 360.0) !=
        rem_euclid(written_number(a1), 360.0) else {
        raise refuse("arc endpoints collapse in the DXF angular representation")
      }
      Arc(c=center, r=radius, a0~, a1~)
    }
    _ => {
      let held = controls_of(seg)
      guard held.iter().all(p => p.is_finite()) else {
        raise refuse("non-finite coordinate")
      }
      let shape = curve_shape(seg) catch {
        Invalid(why) => raise refuse(why.replace(old="DXF path: ", new=""))
      }
      if shape is Spline(controls~, ..) {
        guard controls.iter().all(writes) else {
          raise refuse("spline control cannot be encoded")
        }
        guard controls.iter().all(p => p == controls[0]) ||
          !controls.iter().all(p => written_alike(p, controls[0])) else {
          raise refuse("spline controls collapse at DXF writer precision")
        }
      }
      shape
    }
  }
}

///|
/// Whether an arc's ends in degrees are its ends in radians, up to the rounding of the
/// conversion: an angle of many turns loses more.
fn degrees_hold(
  start : Double,
  sweep : Double,
  d0 : Double,
  d1 : Double,
) -> Bool {
  try {
    // π, off by at most 2^-105.
    let pi = Wide::checked(PI, 1.2246467991473532e-16, 2.465190328815662e-32)
    let turn = Wide::exact(360.0)
    let scale = Wide::exact(180.0).over(pi)
    let up = @numerics.next_up
    let gamma = {
      let nu = up(2.0 * 1.1102230246251565e-16)
      up(nu / @numerics.next_down(1.0 - nu))
    }
    let budget = up(up(up(gamma) * 360.0) + (up(360.0) - 360.0) * 0.5)
    let first = Wide::exact(start)
    let last = first.plus(Wide::exact(sweep))
    let ends = if sweep > 0.0 {
      [(first, start, d0), (last, start + sweep, d1)]
    } else {
      [(last, start + sweep, d0), (first, start, d1)]
    }
    for end in ends {
      let (angle, rounded, degrees) = end
      let turns = ((rounded * (180.0 / PI) - degrees) / 360.0).round()
      let left = angle
        .times(scale)
        .minus(Wide::exact(turns).times(turn))
        .minus(Wide::exact(degrees))
      if !left.fits(budget) {
        return false
      }
    }
    let span = Wide::exact(d1).minus(Wide::exact(d0))
    let span = if d1 < d0 { span.plus(turn) } else { span }
    Wide::exact(sweep.abs()).times(scale).minus(span).fits(up(budget + budget))
  } catch {
    _ => false
  }
}

///|
/// How a path is written.
#derive(Eq, @debug.Debug)
pub(all) enum Style {
  /// Every piece as it is.
  Exact
  /// Lines and arcs run together, other curves as they are.
  Joined
  /// Lines and arcs only, other curves as chains of them within `tolerance` mm: proved when
  /// `certify`, else checked at samples.
  Arcs(tolerance~ : Double, certify~ : Bool)
}

///|
/// A path as the shapes of a file, in millimetres. A closed one that is a circle or, but for
/// `Arcs`, an ellipse is that.
pub fn path_shapes(
  segs : Array[Seg2],
  closed~ : Bool,
  style : Style,
) -> Array[Shape] raise DxfError {
  if style is Joined {
    return polylines(segs, closed)
  }
  path_require(segs.length() <= 200_000, "input piece budget exceeded")
  if closed {
    match style {
      Arcs(..) =>
        if path_circle(segs) is Some((c, r)) {
          return [Circle(c~, r~)]
        }
      _ => if whole_shape(segs) is Some(shape) { return [shape] }
    }
  }
  if style is Arcs(tolerance~, certify~) &&
    !segs.iter().all(seg => seg is (Line(..) | Arc(..))) {
    path_require(
      finite(tolerance) && tolerance >= 1.0e-9,
      "arc tolerance must be finite and at least 1e-9 mm",
    )
    return fitted_shapes(segs, tolerance, certify)
  }
  segs.mapi((i, seg) => exact(seg, i, segs.length()))
}

///|
/// Every piece as lines and arcs.
fn fitted_shapes(
  segs : Array[Seg2],
  tolerance : Double,
  certify : Bool,
) -> Array[Shape] raise DxfError {
  let out = []
  for i, seg in segs {
    let refuse = (why : String) => {
      Invalid("DXF path: piece \{i + 1} of \{segs.length()}: \{why}")
    }
    guard fit_arcs(seg, tolerance, certify~) is Some(pieces) else {
      raise refuse("curve could not be fitted within the arc fitting budget")
    }
    if pieces.is_empty() {
      raise refuse("fitting produced no pieces")
    }
    if out.length() + pieces.length() > MAX_FIT_PIECES * 8 {
      raise refuse("path arc fitting budget exceeded")
    }
    for piece in pieces {
      out.push(exact(piece, i, segs.length()))
    }
  }
  out
}
