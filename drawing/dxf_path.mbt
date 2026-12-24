// Ported from solidcore-sweep/src/prism/arc_conversion.rs (`polylines`, `can_pack` and what they
// need): a stroke's lines and arcs as DXF shapes, an arc in a polyline as a bulge where the
// written numbers still give that arc.

///|
/// A polyline's vertex: `bulge` is tan(sweep / 4) of the edge leaving it.
priv struct DxfVertex {
  mut at : Vec2
  bulge : Double
}

///|
/// What a sheet's file holds.
priv enum DxfShape {
  Polyline(vertices~ : Array[DxfVertex], closed~ : Bool)
  Circle(c~ : Vec2, r~ : Double)
  /// Its ends in degrees, counter-clockwise.
  Arc(c~ : Vec2, r~ : Double, a0~ : Double, a1~ : Double)
  /// Its ends as parameters, counter-clockwise from the major half axis.
  Ellipse(c~ : Vec2, major~ : Vec2, ratio~ : Double, t0~ : Double, t1~ : Double)
  /// A Bezier curve of any degree, its middle weight when it isn't 1.
  Spline(controls~ : Array[Vec2], weight~ : Double?)
}

///|
fn dxf_require(holds : Bool, why : String) -> Unit raise DrawingError {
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
priv struct DxfRun {
  shapes : Array[DxfShape]
  mut vertices : Array[DxfVertex]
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
fn DxfRun::settle(self : DxfRun) -> Unit {
  if self.idle_moved && self.end is Some(end) {
    for i in self.idle_from..<self.vertices.length() {
      self.vertices[i].at = end
    }
  }
  self.idle_moved = false
}

///|
fn DxfRun::edge(self : DxfRun, a : Vec2, b : Vec2, bulge : Double) -> Unit {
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
fn DxfRun::flush(self : DxfRun, closed : Bool) -> Unit {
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
fn DxfRun::extend_lead(self : DxfRun, a : Vec2, b : Vec2) -> Unit {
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
fn DxfRun::pass(self : DxfRun, a : Vec2, b : Vec2) -> Unit {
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
fn DxfRun::own(self : DxfRun, shape : DxfShape) -> Unit {
  self.flush(false)
  self.whole = false
  self.shapes.push(shape)
}

///|
/// An arc as a shape of its own.
fn DxfRun::arc(
  self : DxfRun,
  c : Vec2,
  r : Double,
  start : Double,
  sweep : Double,
) -> Unit raise DrawingError {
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
  dxf_require(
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
fn curve_shape(seg : Seg2) -> DxfShape raise DrawingError {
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
      dxf_require(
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
      dxf_require(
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
/// A stroke's or a fill's lines and arcs as shapes.
fn dxf_shapes(
  segs : Array[Seg2],
  closed : Bool,
) -> Array[DxfShape] raise DrawingError {
  dxf_require(segs.length() <= 200_000, "input piece budget exceeded")
  if closed && path_circle(segs) is Some((c, r)) {
    return [Circle(c~, r~)]
  }
  if closed && segs.iter().all(seg => seg is Conic(..)) && !segs.is_empty() {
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
        return [Ellipse(c~, major~, ratio~, t0=0.0, t1=TAU)]
      }
    }
  }
  let run : DxfRun = {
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
        dxf_require(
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
fn bulged_edge_points(from : DxfVertex, to : Vec2, out : Array[Vec2]) -> Unit {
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
/// A number known to lie between two.
priv struct Span {
  lo : Double
  hi : Double
}

///|
fn Span::exact(v : Double) -> Span {
  { lo: v, hi: v, }
}

///|
fn Span::equals(self : Span, v : Double) -> Bool {
  self.lo == v && self.hi == v
}

///|
fn Span::checked(lo : Double, hi : Double) -> Span? {
  if finite(lo) && finite(hi) && lo <= hi {
    Some({ lo, hi, })
  } else {
    None
  }
}

///|
fn Span::around(v : Double) -> Span? {
  Span::checked(@numerics.next_down(v), @numerics.next_up(v))
}

///|
fn Span::negated(self : Span) -> Span {
  { lo: -self.hi, hi: -self.lo, }
}

///|
/// `value` with the sign of what its rounding left.
fn Span::rounded(value : Double, left : Double, exact_zero : Bool) -> Span? {
  if !finite(value) || !finite(left) {
    return None
  }
  if left == 0.0 && !exact_zero {
    return Span::around(value)
  }
  Span::checked(
    if left < 0.0 {
      @numerics.next_down(value)
    } else {
      value
    },
    if left > 0.0 {
      @numerics.next_up(value)
    } else {
      value
    },
  )
}

///|
fn sum_span(a : Double, b : Double) -> Span? {
  let sum = a + b
  let virtual_b = sum - a
  let virtual_a = sum - virtual_b
  let left = a - virtual_a + (b - virtual_b)
  if !finite(sum) || !finite(left) {
    return Span::around(sum)
  }
  Span::rounded(sum, left, true)
}

///|
/// Whether a number's size is a normal double's.
fn is_normal(v : Double) -> Bool {
  finite(v) && v.abs() >= 2.2250738585072014e-308
}

///|
fn power_of_two(v : Double) -> Bool {
  is_normal(v) && (v.reinterpret_as_uint64() & 0xfffffffffffffUL) == 0UL
}

///|
fn product_span(a : Double, b : Double) -> Span? {
  let product = a * b
  if !finite(product) {
    return None
  }
  if a == 0.0 ||
    b == 0.0 ||
    a.abs() == 1.0 ||
    b.abs() == 1.0 ||
    (
      is_normal(product) &&
      ((power_of_two(a) && is_normal(b)) || (power_of_two(b) && is_normal(a)))
    ) {
    return Some(Span::exact(product))
  }
  Span::rounded(product, @det.fma(a, b, -product), false)
}

///|
fn quotient_span(a : Double, divisor : Double) -> Span? {
  let quotient = a / divisor
  if !finite(quotient) {
    return None
  }
  if a == 0.0 ||
    divisor == 1.0 ||
    a.abs() == divisor ||
    (power_of_two(divisor) && is_normal(a) && is_normal(quotient)) {
    return Some(Span::exact(quotient))
  }
  Span::rounded(quotient, @det.fma(-quotient, divisor, a), false)
}

///|
priv suberror NoSpan

///|
fn Span::add(self : Span, other : Span) -> Span raise NoSpan {
  if self.equals(0.0) {
    return other
  }
  if other.equals(0.0) {
    return self
  }
  guard sum_span(self.lo, other.lo) is Some(lo) &&
    sum_span(self.hi, other.hi) is Some(hi) &&
    Span::checked(lo.lo, hi.hi) is Some(s) else {
    raise NoSpan
  }
  s
}

///|
fn Span::sub(self : Span, other : Span) -> Span raise NoSpan {
  self.add(other.negated())
}

///|
fn Span::mul(self : Span, other : Span) -> Span raise NoSpan {
  if self.equals(0.0) || other.equals(0.0) {
    return Span::exact(0.0)
  }
  if self.equals(1.0) {
    return other
  }
  if other.equals(1.0) {
    return self
  }
  if self.equals(-1.0) {
    return other.negated()
  }
  if other.equals(-1.0) {
    return self.negated()
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for
    pair in [
      (self.lo, other.lo),
      (self.lo, other.hi),
      (self.hi, other.lo),
      (self.hi, other.hi),
    ] {
    guard product_span(pair.0, pair.1) is Some(p) else { raise NoSpan }
    lo = fmin(lo, p.lo)
    hi = fmax(hi, p.hi)
  }
  guard Span::checked(lo, hi) is Some(s) else { raise NoSpan }
  s
}

///|
fn Span::over(self : Span, divisor : Double) -> Span raise NoSpan {
  guard finite(divisor) &&
    divisor > 0.0 &&
    quotient_span(self.lo, divisor) is Some(lo) &&
    quotient_span(self.hi, divisor) is Some(hi) &&
    Span::checked(lo.lo, hi.hi) is Some(s) else {
    raise NoSpan
  }
  s
}

///|
fn Span::fits(self : Span, bound : Double) -> Bool {
  is_normal(bound) && bound > 0.0 && self.lo >= -bound && self.hi <= bound
}

///|
/// Sums and products of limits, rounded down.
fn lower_add(a : Double, b : Double) -> Double {
  if a == 0.0 {
    b
  } else if b == 0.0 {
    a
  } else {
    @numerics.next_down(a + b)
  }
}

///|
fn lower_mul(a : Double, b : Double) -> Double {
  if a == 0.0 || b == 0.0 {
    0.0
  } else {
    @numerics.next_down(a * b)
  }
}

///|
fn gamma_lower(operations : Double) -> Double {
  let nu = lower_mul(operations, 1.1102230246251565e-16)
  @numerics.next_down(nu / @numerics.next_up(1.0 - nu))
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
