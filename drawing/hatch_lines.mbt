// Ported from solidcore/crates/solidcore-kernel/src/prism/profile/line_family (budget.rs,
// clip.rs, clip/exact.rs, generate.rs) and the exact sums of geom/expansion.rs, for unbroken lines
// across regions with straight sides. Where a line meets the outline is decided exactly; what can't
// be told refuses the whole hatching.

///|
/// Why a region isn't hatched.
priv suberror NoHatch {
  NoHatch(String)
}

///|
const HATCH_PIECES : Int32 = 8192

///|
const HATCH_COORDINATE_MM : Double = 1.0e5

///|
/// What one hatching may still cost.
priv struct HatchBudget {
  mut pieces : Int32
  mut work : Int32
  mut events : Int32
  mut marks : Int32
}

///|
fn HatchBudget::new() -> HatchBudget {
  { pieces: HATCH_PIECES, work: 2000000, events: 65536, marks: 40000, }
}

///|
fn HatchBudget::spend(self : HatchBudget, n : Int32) -> Unit raise NoHatch {
  guard n <= self.work else { raise NoHatch("clipping work budget exhausted") }
  self.work -= n
}

///|
let uncertain_hatch : NoHatch = NoHatch("unresolved clipping arithmetic")

///|
/// Bounds of a number; an open end is not reached.
priv struct Between {
  lo : Double
  hi : Double
  lo_open : Bool
  hi_open : Bool
}

///|
fn Between::new(
  lo : Double,
  hi : Double,
  lo_open~ : Bool = false,
  hi_open~ : Bool = false,
) -> Between raise NoHatch {
  guard finite(lo) && finite(hi) && lo <= hi else { raise uncertain_hatch }
  { lo, hi, lo_open, hi_open, }
}

///|
fn Between::point(x : Double) -> Between raise NoHatch {
  Between::new(x, x)
}

///|
/// The bounds of a rounded number that lies `error` from the exact one.
fn Between::rounded(value : Double, error : Double) -> Between raise NoHatch {
  guard finite(value) && finite(error) else { raise uncertain_hatch }
  Between::new(
    if error < 0.0 {
      @numerics.next_down(value)
    } else {
      value
    },
    if error > 0.0 {
      @numerics.next_up(value)
    } else {
      value
    },
    lo_open=error != 0.0,
    hi_open=error != 0.0,
  )
}

///|
fn bounded_sum(a : Double, b : Double) -> Between raise NoHatch {
  let value = a + b
  let part = value - a
  Between::rounded(value, a - (value - part) + (b - part))
}

///|
fn quantum_exponent(v : Double) -> Int32 {
  let e = ((v.reinterpret_as_uint64() >> 52) & 0x7FFUL).to_int()
  if e == 0 {
    -1074
  } else {
    e - 1075
  }
}

///|
fn bounded_product(a : Double, b : Double) -> Between raise NoHatch {
  let value = a * b
  guard finite(value) else { raise uncertain_hatch }
  if a == 0.0 || b == 0.0 || a.abs() == 1.0 || b.abs() == 1.0 {
    return Between::point(value)
  }
  if quantum_exponent(a) + quantum_exponent(b) < -1074 {
    return Between::new(@numerics.next_down(value), @numerics.next_up(value))
  }
  Between::rounded(value, @det.fma(a, b, -value))
}

///|
fn Between::add(self : Between, other : Between) -> Between raise NoHatch {
  let low = bounded_sum(self.lo, other.lo)
  let high = bounded_sum(self.hi, other.hi)
  Between::new(
    low.lo,
    high.hi,
    lo_open=low.lo_open || self.lo_open || other.lo_open,
    hi_open=high.hi_open || self.hi_open || other.hi_open,
  )
}

///|
fn Between::neg(self : Between) -> Between {
  { lo: -self.hi, hi: -self.lo, lo_open: self.hi_open, hi_open: self.lo_open, }
}

///|
fn Between::sub(self : Between, other : Between) -> Between raise NoHatch {
  self.add(other.neg())
}

///|
/// The widest of the bounds of the four corners.
fn Between::corners(
  self : Between,
  other : Between,
  corner : (Double, Bool, Double, Bool) -> Between raise NoHatch,
) -> Between raise NoHatch {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let mut lo_open = true
  let mut hi_open = true
  for a in [(self.lo, self.lo_open), (self.hi, self.hi_open)] {
    for b in [(other.lo, other.lo_open), (other.hi, other.hi_open)] {
      let v = corner(a.0, a.1, b.0, b.1)
      if v.lo < lo {
        lo = v.lo
        lo_open = v.lo_open
      } else if v.lo == lo {
        lo_open = lo_open && v.lo_open
      }
      if v.hi > hi {
        hi = v.hi
        hi_open = v.hi_open
      } else if v.hi == hi {
        hi_open = hi_open && v.hi_open
      }
    }
  }
  Between::new(lo, hi, lo_open~, hi_open~)
}

///|
fn Between::mul(self : Between, other : Between) -> Between raise NoHatch {
  self.corners(other, (a, a_open, b, b_open) => {
    let v = bounded_product(a, b)
    let open = (a_open && b != 0.0) || (b_open && a != 0.0)
    { ..v, lo_open: v.lo_open || open, hi_open: v.hi_open || open, }
  })
}

///|
fn Between::div(self : Between, other : Between) -> Between raise NoHatch {
  guard !(other.lo <= 0.0 && other.hi >= 0.0) else { raise uncertain_hatch }
  self.corners(other, (a, a_open, b, b_open) => {
    let q = a / b
    let v = if a == 0.0 || b.abs() == 1.0 || a == b || a == -b {
      Between::point(q)
    } else {
      Between::new(
        @numerics.next_down(q),
        @numerics.next_up(q),
        lo_open=true,
        hi_open=true,
      )
    }
    let open = a_open || (b_open && a != 0.0)
    { ..v, lo_open: v.lo_open || open, hi_open: v.hi_open || open, }
  })
}

///|
fn Between::sign(self : Between) -> Int32 raise NoHatch {
  if self.lo > 0.0 || (self.lo == 0.0 && self.lo_open) {
    1
  } else if self.hi < 0.0 || (self.hi == 0.0 && self.hi_open) {
    -1
  } else if self.lo == 0.0 && self.hi == 0.0 {
    0
  } else {
    raise uncertain_hatch
  }
}

///|
fn Between::middle(self : Between) -> Double raise NoHatch {
  let value = self.lo + (self.hi - self.lo) * 0.5
  guard finite(value) && value >= self.lo && value <= self.hi else {
    raise uncertain_hatch
  }
  value
}

///|
/// Adds `b` to a sum held as doubles that don't overlap.
fn grow(terms : Array[Double], b : Double) -> Unit raise NoHatch {
  guard finite(b) else { raise uncertain_hatch }
  let mut q = b
  let mut kept = 0
  for i in 0..<terms.length() {
    let c = terms[i]
    let (s, err) = two_sum(q, c) catch { _ => raise uncertain_hatch }
    if err != 0.0 {
      terms[kept] = err
      kept += 1
    }
    q = s
  }
  terms.truncate(kept)
  if q != 0.0 {
    terms.push(q)
  }
}

///|
/// A number held as `terms` that don't overlap, and what was too small to hold exactly.
priv struct Summed {
  terms : Array[Double]
  mut rest : Between
}

///|
fn Summed::of(values : ArrayView[Double]) -> Summed raise NoHatch {
  let terms = []
  for v in values {
    grow(terms, v)
  }
  { terms, rest: Between::point(0.0), }
}

///|
/// Adds the product of two numbers.
fn Summed::add_product(
  self : Summed,
  a : Summed,
  b : Summed,
) -> Unit raise NoHatch {
  for x in a.terms {
    for y in b.terms {
      let p = x * y
      // 2^-968: from there on a product's rounding error is a double itself.
      if finite(p) &&
        p.abs() >= 3.2072777621383e-292 &&
        quantum_exponent(x) > -1074 &&
        quantum_exponent(y) > -1074 {
        grow(self.terms, @det.fma(x, y, -p))
        grow(self.terms, p)
      } else {
        self.rest = self.rest.add(bounded_product(x, y))
      }
    }
  }
  let rest = a.rest.mul(b.bound()).add(a.terms_bound().mul(b.rest))
  self.rest = self.rest.add(rest)
}

///|
fn Summed::terms_bound(self : Summed) -> Between raise NoHatch {
  let mut sum = Between::point(0.0)
  for term in self.terms {
    sum = sum.add(Between::point(term))
  }
  sum
}

///|
fn Summed::bound(self : Summed) -> Between raise NoHatch {
  self.terms_bound().add(self.rest)
}

///|
/// The side of the line from `a` to `b` that `p` lies on: 1 left, -1 right, 0 on it.
fn side_of_line(a : Vec2, b : Vec2, p : Vec2) -> Int32 raise NoHatch {
  let at = (p : Vec2) => (Summed::of([p.x, -a.x]), Summed::of([p.y, -a.y]))
  let (bx, by) = at(b)
  let (px, py) = at(p)
  let area = Summed::of([])
  area.add_product(bx, py)
  area.add_product({ terms: by.terms.map(t => -t), rest: by.rest, }, px)
  area.bound().sign()
}

///|
fn in_corners(p : Vec2, a : Vec2, b : Vec2) -> Bool {
  p.x >= fmin(a.x, b.x) &&
  p.x <= fmax(a.x, b.x) &&
  p.y >= fmin(a.y, b.y) &&
  p.y <= fmax(a.y, b.y)
}

///|
fn sides_meet(a : Vec2, b : Vec2, c : Vec2, d : Vec2) -> Bool raise NoHatch {
  if fmax(a.x, b.x) < fmin(c.x, d.x) ||
    fmax(c.x, d.x) < fmin(a.x, b.x) ||
    fmax(a.y, b.y) < fmin(c.y, d.y) ||
    fmax(c.y, d.y) < fmin(a.y, b.y) {
    return false
  }
  let ab_c = side_of_line(a, b, c)
  let ab_d = side_of_line(a, b, d)
  let cd_a = side_of_line(c, d, a)
  let cd_b = side_of_line(c, d, b)
  (ab_c == 0 && in_corners(c, a, b)) ||
  (ab_d == 0 && in_corners(d, a, b)) ||
  (cd_a == 0 && in_corners(a, c, d)) ||
  (cd_b == 0 && in_corners(b, c, d)) ||
  (ab_c * ab_d < 0 && cd_a * cd_b < 0)
}

///|
fn side_at(points : Array[Vec2], i : Int32) -> (Vec2, Vec2) {
  (points[i], points[(i + 1) % points.length()])
}

///|
fn check_simple(
  points : Array[Vec2],
  budget : HatchBudget,
) -> Unit raise NoHatch {
  let n = points.length()
  for i in 0..<n {
    let (a, b) = side_at(points, i)
    for j in (i + 1)..<n {
      budget.spend(1)
      let (c, d) = side_at(points, j)
      if j == i + 1 || (i == 0 && j + 1 == n) {
        let (p, q, r) = if j == i + 1 { (a, b, d) } else { (c, d, b) }
        if side_of_line(p, q, r) == 0 && !in_corners(q, p, r) {
          raise NoHatch("overlapping adjacent boundary edges")
        }
      } else if sides_meet(a, b, c, d) {
        raise NoHatch("boundary is not a simple loop")
      }
    }
  }
}

///|
fn check_separate(
  a : Array[Vec2],
  b : Array[Vec2],
  budget : HatchBudget,
) -> Unit raise NoHatch {
  for i in 0..<a.length() {
    let (p, q) = side_at(a, i)
    for j in 0..<b.length() {
      budget.spend(1)
      let (r, s) = side_at(b, j)
      if sides_meet(p, q, r, s) {
        raise NoHatch("region boundaries touch or intersect")
      }
    }
  }
}

///|
fn within_loop(
  points : Array[Vec2],
  p : Vec2,
  budget : HatchBudget,
) -> Bool raise NoHatch {
  let mut odd = false
  for i in 0..<points.length() {
    budget.spend(1)
    let (a, b) = side_at(points, i)
    let crosses = (a.y > p.y) != (b.y > p.y)
    if crosses || in_corners(p, a, b) {
      let side = side_of_line(a, b, p)
      if side == 0 && in_corners(p, a, b) {
        raise NoHatch("region boundaries touch")
      }
      if crosses && (side > 0) == (b.y > a.y) {
        odd = !odd
      }
    }
  }
  odd
}

///|
/// The corners of a region's loops, the outline first, checked: simple loops, the holes inside
/// and apart.
fn hatch_loops(
  loops : Array[Array[Vec2]],
  budget : HatchBudget,
) -> Unit raise NoHatch {
  guard loops.length() - 1 <= HATCH_PIECES / 3 else {
    raise NoHatch("too many region holes")
  }
  for points in loops {
    let n = points.length()
    guard n <= budget.pieces else {
      raise NoHatch("input piece budget exhausted")
    }
    budget.pieces -= n
    budget.spend(n)
    guard n >= 3 else {
      raise NoHatch("a polygon loop needs at least three edges")
    }
    for i in 0..<n {
      let (a, b) = side_at(points, i)
      guard finite(a.x) &&
        finite(a.y) &&
        a.x.abs() <= HATCH_COORDINATE_MM &&
        a.y.abs() <= HATCH_COORDINATE_MM else {
        raise NoHatch("non-finite or excessive coordinate")
      }
      guard a != b else { raise NoHatch("collapsed curve") }
    }
    check_simple(points, budget)
  }
  for i in 1..<loops.length() {
    let hole = loops[i]
    check_separate(loops[0], hole, budget)
    guard within_loop(loops[0], hole[0], budget) else {
      raise NoHatch("hole is not strictly inside outer boundary")
    }
    for j in (i + 1)..<loops.length() {
      check_separate(hole, loops[j], budget)
      if within_loop(hole, loops[j][0], budget) ||
        within_loop(loops[j], hole[0], budget) {
        raise NoHatch("holes must not overlap or nest")
      }
    }
  }
}

///|
/// The directions along and across the lines, from the origin of the paper.
priv struct HatchFrame {
  origin : Vec2
  tangent : Vec2
  norm : Between
  exact_norm : Summed
}

///|
fn HatchFrame::new(origin : Vec2, way : Vec2) -> HatchFrame raise NoHatch {
  let scale = fmax(way.x.abs(), way.y.abs())
  let scaled = vec2(way.x / scale, way.y / scale)
  let length = @det.hypot(scaled.x, scaled.y)
  let t = vec2(scaled.x / length, scaled.y / length)
  let norm = bounded_product(t.x, t.x).add(bounded_product(t.y, t.y))
  let (x, y) = (Summed::of([t.x]), Summed::of([t.y]))
  let exact_norm = Summed::of([])
  exact_norm.add_product(x, x)
  exact_norm.add_product(y, y)
  { origin, tangent: t, norm, exact_norm, }
}

///|
/// How far along and across the lines `p` lies.
fn HatchFrame::project(
  self : HatchFrame,
  p : Vec2,
) -> (Between, Between) raise NoHatch {
  let x = bounded_sum(p.x, -self.origin.x)
  let y = bounded_sum(p.y, -self.origin.y)
  let u = self.tangent
  let t = x
    .mul(Between::point(u.x))
    .add(y.mul(Between::point(u.y)))
    .div(self.norm)
  let h = x
    .mul(Between::point(-u.y))
    .add(y.mul(Between::point(u.x)))
    .div(self.norm)
  (t, h)
}

///|
fn HatchFrame::at(
  self : HatchFrame,
  offset : Double,
  t : Double,
) -> Vec2 raise NoHatch {
  let p = self.origin +
    self.tangent.perp().scale(offset) +
    self.tangent.scale(t)
  guard finite(p.x) && finite(p.y) else {
    raise NoHatch("non-finite or excessive hatch output point")
  }
  p
}

///|
/// One of the lines, at its exact distance `k spacing` from the origin.
priv struct HatchLine {
  frame : HatchFrame
  offset : Between
  /// Minus the distance, by the square of the tangent's length.
  level : Summed
}

///|
fn HatchLine::new(
  frame : HatchFrame,
  k : Double,
  spacing : Double,
) -> HatchLine raise NoHatch {
  let p = k * spacing
  let exact = Summed::of([@det.fma(k, spacing, -p), p])
  let level = Summed::of([])
  level.add_product(
    { terms: exact.terms.map(t => -t), rest: exact.rest, },
    frame.exact_norm,
  )
  { frame, offset: exact.bound(), level, }
}

///|
/// The height of `p` over the line, by the square of the tangent's length.
fn HatchLine::height(self : HatchLine, p : Vec2) -> Between raise NoHatch {
  let { origin, tangent, .. } = self.frame
  let out : Summed = { terms: self.level.terms.copy(), rest: self.level.rest, }
  out.add_product(Summed::of([tangent.x]), Summed::of([p.y, -origin.y]))
  out.add_product(Summed::of([-tangent.y]), Summed::of([p.x, -origin.x]))
  out.bound()
}

///|
/// Where a line meets the outline: at a corner, or across a side from below to above it.
priv enum HatchSite {
  Corner(Vec2)
  Crossing(Vec2, Vec2)
}

///|
priv struct HatchEvent {
  at : Between
  /// The corner, or the side of the corner it starts at.
  corner : Bool
  key : Int32
  toggle : Bool
  /// 1 where a stretch along the outline starts, -1 where it ends.
  along : Int32
  site : HatchSite
}

///|
fn before_on_line(p : Vec2, q : Vec2, way : Vec2) -> Bool {
  if way.x == 0.0 {
    (p.y < q.y) == (way.y > 0.0)
  } else {
    (p.x < q.x) == (way.x > 0.0)
  }
}

///|
/// The side of the line from `below` to `above` a site keeps to; nothing when it reaches both.
fn HatchSite::side(
  self : HatchSite,
  below : Vec2,
  above : Vec2,
) -> Int32? raise NoHatch {
  let (p, q) = match self {
    Corner(p) => (p, p)
    Crossing(p, q) => (p, q)
  }
  let a = side_of_line(below, above, p)
  let b = side_of_line(below, above, q)
  if a * b >= 0 && a + b != 0 {
    Some(if a + b > 0 { 1 } else { -1 })
  } else {
    None
  }
}

///|
fn HatchEvent::precedes(
  self : HatchEvent,
  other : HatchEvent,
  way : Vec2,
) -> Bool raise NoHatch {
  if self.corner == other.corner && self.key == other.key {
    return false
  }
  if self.at.hi < other.at.lo {
    return true
  }
  if other.at.hi < self.at.lo {
    return false
  }
  if (self.site, other.site) is (Corner(p), Corner(q)) {
    return before_on_line(p, q, way)
  }
  if other.site is Crossing(below, above) &&
    self.site.side(below, above) is Some(side) {
    return side > 0
  }
  if self.site is Crossing(below, above) &&
    other.site.side(below, above) is Some(side) {
    return side < 0
  }
  raise NoHatch("unresolved boundary contact ordering")
}

///|
/// The stretches of the line inside the loops.
fn HatchLine::inside(
  self : HatchLine,
  loops : Array[Array[Vec2]],
  budget : HatchBudget,
) -> Array[(Double, Double)] raise NoHatch {
  let events : Array[HatchEvent] = []
  let event = (e : HatchEvent) => {
    guard budget.events > 0 else {
      raise NoHatch("boundary event budget exhausted")
    }
    budget.events -= 1
    budget.spend(1)
    events.push(e)
  }
  let way = self.frame.tangent
  let mut base = 0
  for points in loops {
    let ts = []
    let signs = []
    for i, p in points {
      budget.spend(1)
      let (t, height) = self.frame.project(p)
      let sign = height.sub(self.offset).sign() catch {
          _ => {
            budget.spend(1)
            self.height(p).sign()
          }
        }
      if sign == 0 {
        event({
          at: t,
          corner: true,
          key: base + i,
          toggle: false,
          along: 0,
          site: Corner(p),
        })
      }
      ts.push(t)
      signs.push(sign)
    }
    for i in 0..<points.length() {
      budget.spend(1)
      let j = (i + 1) % points.length()
      let (p, q) = (points[i], points[j])
      if signs[i] == 0 && signs[j] == 0 {
        let (first, last) = if before_on_line(p, q, way) {
          (i, j)
        } else {
          (j, i)
        }
        for end in [(first, 1), (last, -1)] {
          event({
            at: ts[end.0],
            corner: true,
            key: base + end.0,
            toggle: false,
            along: end.1,
            site: Corner(points[end.0]),
          })
        }
      } else if (signs[i] > 0) != (signs[j] > 0) {
        if signs[i] == 0 || signs[j] == 0 {
          let k = if signs[i] == 0 { i } else { j }
          event({
            at: ts[k],
            corner: true,
            key: base + k,
            toggle: true,
            along: 0,
            site: Corner(points[k]),
          })
        } else {
          let (below, above) = if signs[i] < 0 { (i, j) } else { (j, i) }
          let down = self.height(points[below]).neg()
          let up = self.height(points[above])
          let fraction = down.div(down.add(up))
          event({
            at: ts[below].add(ts[above].sub(ts[below]).mul(fraction)),
            corner: false,
            key: base + i,
            toggle: true,
            along: 0,
            site: Crossing(points[below], points[above]),
          })
        }
      }
    }
    base += points.length()
  }
  for i in 1..<events.length() {
    let current = events[i]
    let mut j = i
    while j > 0 {
      budget.spend(1)
      guard current.precedes(events[j - 1], way) else { break }
      events[j] = events[j - 1]
      j -= 1
    }
    events[j] = current
  }
  let spans = []
  let mut previous : Between? = None
  let mut odd = false
  let mut along = 0
  let mut i = 0
  while i < events.length() {
    let first = events[i]
    i += 1
    budget.spend(1)
    if previous is Some(start) && odd && along == 0 && start.hi < first.at.lo {
      spans.push((start.middle(), first.at.middle()))
    }
    odd = odd != first.toggle
    along += first.along
    while i < events.length() &&
          events[i].corner == first.corner &&
          events[i].key == first.key {
      budget.spend(1)
      odd = odd != events[i].toggle
      along += events[i].along
      i += 1
    }
    guard along >= 0 else { raise NoHatch("inconsistent boundary intervals") }
    previous = Some(first.at)
  }
  guard !odd && along == 0 else {
    raise NoHatch("inconsistent boundary crossings")
  }
  spans
}

///|
/// The lines at `angle`, `spacing` apart, one of them through `origin`, inside `loops`: an outline
/// and its holes.
fn hatch_lines(
  loops : Array[Array[Vec2]],
  angle : Double,
  origin : Vec2,
  spacing : Double,
) -> Array[Seg2] raise NoHatch {
  let budget = HatchBudget::new()
  hatch_loops(loops, budget)
  budget.spend(1)
  let frame = HatchFrame::new(origin, vec2(@det.cos(angle), @det.sin(angle)))
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for points in loops {
    for p in points {
      budget.spend(1)
      let (_, h) = frame.project(p)
      low = fmin(low, h.lo)
      high = fmax(high, h.hi)
    }
  }
  let start = (low / spacing).floor() - 1.0
  let end = (high / spacing).ceil() + 1.0
  guard finite(start) && finite(end) && end - start + 1.0 <= 10000.0 else {
    raise NoHatch("candidate line budget exhausted")
  }
  // What the original counts for the pattern's own numbers.
  budget.spend(4)
  let out = []
  let mut k = start
  while k <= end {
    budget.spend(10)
    let line = HatchLine::new(frame, k, spacing)
    let offset = k * spacing
    for span in line.inside(loops, budget) {
      budget.spend(1)
      guard span.0 < span.1 else { raise NoHatch("invalid clipped span") }
      let a = frame.at(offset, span.0)
      let b = frame.at(offset, span.1)
      if a == b || !((b - a).dot(frame.tangent) > 0.0) {
        continue
      }
      guard budget.marks > 0 else {
        raise NoHatch("output mark budget exhausted")
      }
      budget.marks -= 1
      out.push(Seg2::Line(a~, b~))
    }
    k += 1.0
  }
  out
}
