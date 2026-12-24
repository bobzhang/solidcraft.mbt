// `profile.rs`: the geometry of a profile segment (`@values.Seg2`, plain data in
// the record): evaluation, derivatives, lengths, splits and closest points.

///|
/// Highest derivative order `Seg2Geom::derivatives` hands out, and therefore the
/// highest continuity order a blend curve can be built for (4 = G4).
pub const MAX_DERIVATIVE_ORDER : Int32 = 4

///|
/// Largest conic weight `Seg2Geom::check` accepts.
const MAX_WEIGHT : Double = 1.0e12

///|
/// The nearest to either end, in parameter, that `Seg2Geom::split_at` splits a
/// segment.
pub const MIN_SPLIT : Double = 1.0e-9

///|
/// Why `Seg2Geom::check` or `coordinates` refuses a value.
#derive(Eq, Debug)
pub(all) suberror SegmentRefused {
  SegmentRefused(String)
}

///|
/// A Bézier segment over `pts` (2…`MAX_BEZIER_CTRL` points): a line, a cubic or a
/// higher-degree piece. A quadratic becomes a conic of weight 1.
pub fn bezier(pts : ArrayView[@values.Vec2]) -> @values.Seg2? {
  match pts {
    [] | [_] => None
    [a, b] => Some(Line(a~, b~))
    [a, apex, b] => Some(Conic(a~, apex~, b~, w=1.0))
    [p0, p1, p2, p3] => Some(Cubic(p0~, p1~, p2~, p3~))
    _ =>
      if pts.length() <= @values.MAX_BEZIER_CTRL {
        Some(Bezier(pts.to_owned()))
      } else {
        None
      }
  }
}

///|
fn require(condition : Bool, message : String) -> Unit raise SegmentRefused {
  if !condition {
    raise SegmentRefused(message)
  }
}

///|
/// Every value finite and at most `max_abs` in size: `Seg2Geom::check`'s rule for
/// coordinates, which `section` applies to its planes and contacts too.
pub fn coordinates(
  values : Iter[Double],
  max_abs : Double,
) -> Unit raise SegmentRefused {
  for v in values {
    require(
      v.is_finite() && v.abs() <= max_abs,
      "non-finite or excessive coordinate",
    )
  }
}

///|
fn controls(
  points : ArrayView[@values.Vec2],
  max_abs : Double,
) -> Unit raise SegmentRefused {
  for p in points {
    coordinates([p.x, p.y].iter(), max_abs)
  }
  guard points is [first, .. rest] else {
    raise SegmentRefused("empty controls")
  }
  require(rest.any(p => p != first), "collapsed curve")
}

///|
/// Binomial coefficient `C(n, k)` for the small orders the derivative rules need
/// (0 when `k > n` or either is negative).
pub fn binom(n : Int32, k : Int32) -> Double {
  if k > n || k < 0 {
    return 0.0
  }
  let mut v = 1.0
  for i in 0..<(if k < n - k { k } else { n - k }) {
    v = v * (n - i).to_double() / (i + 1).to_double()
  }
  v
}

///|
/// Derivatives 1…`order` of the Bézier over `c` (degree `c.length() - 1`) at `t`:
/// the j-th forward difference of the control polygon, scaled by `n!/(n − j)!` and
/// evaluated by de Casteljau. Exact in exact arithmetic, zero above the degree,
/// `None` for non-finite input.
fn bezier_derivatives(
  c : ArrayView[@values.Vec2],
  t : Double,
  order : Int32,
) -> Array[@values.Vec2]? {
  if !t.is_finite() || c.is_empty() || c.any(p => !p.is_finite()) {
    return None
  }
  let n = c.length() - 1
  let mut diffs = c.to_owned()
  let mut scale = 1.0
  let out = []
  for j in 1..<(order + 1) {
    if diffs.length() < 2 {
      out.push(@values.vec2_zero)
      continue
    }
    let d = diffs
    diffs = Array::makei(d.length() - 1, i => d[i + 1] - d[i])
    scale *= (n + 1 - j).to_double()
    out.push(@geom.casteljau(diffs, t).0.scale(scale))
  }
  Some(out)
}

///|
/// Gauss–Legendre nodes and weights on [0, 1] (5 points).
let gl5 : FixedArray[(Double, Double)] = [
  (0.046910077030668, 0.118463442528095),
  (0.230765344947158, 0.239314335249683),
  (0.5, 0.284444444444444),
  (0.769234655052842, 0.239314335249683),
  (0.953089922969332, 0.118463442528095),
]

///|
/// The geometry of a profile segment: evaluation, derivatives, lengths, splits
/// and closest points.
pub trait Seg2Geom {
  /// Checks a segment read from outside before anything evaluates it: every stored
  /// coordinate finite and at most `max_abs` in size, a radius in
  /// 1e-12..=`max_abs`, an arc's start within ±1e6 radians and its absolute sweep
  /// 1e-12 to one turn (with 1e-12 radians of allowance), a conic weight in
  /// 1e-12..=1e12, a Bézier degree of 4 to `MAX_BEZIER_DEGREE`, controls not all
  /// at one point, and finite ends. The limits keep evaluation finite; they
  /// promise no accuracy. The caller wraps the message in its own error.
  fn check(Self, Double) -> Unit raise SegmentRefused
  /// Derivative with respect to the parameter at `t` (Béziers and conics; lines
  /// and arcs too).
  fn derivative(Self, Double) -> @values.Vec2
  /// Derivatives 1…`order` with respect to the segment's own parameter at `t`,
  /// exactly: a line and an arc from their analytic form (an arc's are the
  /// circular-motion recurrence, zero curvature terms included), a cubic and a
  /// higher-degree piece from the forward differences of their controls, a conic
  /// through the quotient rule of its rational form. `None`, never a wrong number,
  /// when `order` is above `MAX_DERIVATIVE_ORDER`, `t` is not finite or a value is
  /// not finite, as with a degenerate rational piece.
  fn derivatives(Self, Double, Int32) -> Array[@values.Vec2]?
  /// The point it starts at.
  fn start(Self) -> @values.Vec2
  /// The point it ends at.
  fn end(Self) -> @values.Vec2
  /// The point at parameter `t` (0 at the start, 1 at the end).
  fn point_at(Self, Double) -> @values.Vec2
  /// The point at parameter one half.
  fn mid(Self) -> @values.Vec2
  /// Unit tangent at the start (direction of travel).
  fn start_tangent(Self) -> @values.Vec2
  /// Unit tangent at the end (direction of travel).
  fn end_tangent(Self) -> @values.Vec2
  /// The same segment run from its end to its start.
  fn reversed(Self) -> @values.Seg2
  /// The segment with each control point mapped by `f`: exact for any affine map
  /// of lines, Béziers and conics. An arc is returned as it is, so callers go
  /// through `mapped`; only a segment that holds no arc, such as a glyph's
  /// outline, takes a map that doesn't keep shapes.
  fn map_controls(Self, (@values.Vec2) -> @values.Vec2) -> @values.Seg2
  /// The segment moved by the similarity `m`, exactly (`mapped`).
  fn similar(Self, Similarity2) -> @values.Seg2
  /// The segment under a map of the plane that keeps shapes: `f` moves its points
  /// (an arc's centre and every control point), and `arc` says how it turns an arc
  /// (start `angle - start` and the sweep reversed when mirrored, `angle + start`
  /// otherwise; the radius scaled). Points go through `f` itself, so a map exact
  /// on points stays exact.
  fn mapped(Self, (@values.Vec2) -> @values.Vec2, ArcMap) -> @values.Seg2
  /// The smallest box round the piece, from its own points, not a polyline's
  /// (which falls short by up to its chord error): a line's ends; an arc's ends
  /// and the quarter points it passes; a cubic's and a conic's ends and the points
  /// where x or y turns, the roots of their derivatives, exact to round-off. A
  /// higher-degree Bézier's is never smaller than it and larger by at most a
  /// billionth of its largest coordinate: the union of its parts' control boxes,
  /// halved until each lies within the box of the points reached on the curve
  /// grown by that much.
  fn bounds(Self) -> @geom.Aabb2
  /// Its length along the curve.
  fn length(Self) -> Double
  /// The segment split at parameter `t` in (0, 1), at least `MIN_SPLIT` from
  /// either end (same kind, exact; conic halves are re-normalised so their end
  /// weights stay 1).
  fn split_at(Self, Double) -> (@values.Seg2, @values.Seg2)
  /// The part of the segment from parameter `t0` to `t1` (0 <= t0 < t1 <= 1), the
  /// same kind: it starts at `point_at(t0)` and ends at `point_at(t1)`, exactly as
  /// `split_at` there puts them. A conic's tail after the first split is
  /// re-normalised, which moves its parameter: `t1` is carried into it (its end
  /// weights scaled to 1 by the factor `c`, a point at `u` of the tail is at
  /// `u / (u + c (1 - u))`).
  fn part(Self, Double, Double) -> @values.Seg2
  /// Parameter of the closest point: exact for lines and arcs. The remaining
  /// curves are sampled and refined from every dip in the sampled distance, since
  /// the lowest sample can sit on the wrong part of the curve; the ends count, so
  /// a closed segment is searched from both.
  fn closest_param(Self, @values.Vec2) -> Double
  /// How far `p` is from the segment as drawn, not from the rest of its line or
  /// circle: the distance to its closest point (`closest_param`).
  fn distance_to(Self, @values.Vec2) -> Double
  /// The pieces of the segment that none of `covers` runs along, in order along
  /// it, each longer than `tol`. A cover runs along the segment when its start,
  /// middle and end are all within `tol` of the segment as drawn (`distance_to`):
  /// one that only crosses it, or touches it, covers nothing. It covers the span
  /// between the closest parameters of its two ends. A segment nothing covers
  /// comes back whole, as the one piece. Each piece is a `part`, so its ends are
  /// where `split_at` puts them.
  fn uncovered_by(Self, ArrayView[@values.Seg2], Double) -> Array[@values.Seg2]
  /// The two halves of the segment (same kind, exact).
  fn split_half(Self) -> (@values.Seg2, @values.Seg2)
  /// Contribution to the loop's signed area (shoelace integral ½∮(x dy − y dx)).
  fn area_term(Self) -> Double
  /// How many equal steps of `t` keep every chord within `tol` (above 0) of the
  /// segment, unrounded and with no floor or cap: an arc by its chord's bulge, the
  /// others by the largest second difference of their controls (Wang's bound).
  fn chords(Self, Double) -> Double
  /// Polyline approximation (including both end points) with at most `tol` chord
  /// error (`chords`) in 2 to 4096 pieces, an arc's tolerance at least a millionth
  /// of its radius.
  fn polyline(Self, Double) -> Array[@values.Vec2]
}

///|
pub impl Seg2Geom for @values.Seg2 with fn check(self, max_abs) {
  match self {
    Line(a~, b~) => controls([a, b], max_abs)
    Arc(center~, radius~, start~, sweep~) => {
      check_arc(center, radius, start, sweep, max_abs)
      return
    }
    Cubic(p0~, p1~, p2~, p3~) => controls([p0, p1, p2, p3], max_abs)
    Conic(a~, apex~, b~, w~) => {
      controls([a, apex, b], max_abs)
      require(
        w.is_finite() && w >= @geom.MIN_POSITIVE && w <= MAX_WEIGHT,
        "conic weight",
      )
    }
    Bezier(p) => {
      require(
        p.length() >= 5 && p.length() <= @values.MAX_BEZIER_CTRL,
        "Bezier degree",
      )
      controls(p, max_abs)
    }
  }
  require(
    self.start().is_finite() && self.end().is_finite(),
    "non-finite curve endpoint",
  )
}

///|
pub impl Seg2Geom for @values.Seg2 with fn derivative(self, t) {
  match self {
    Line(a~, b~) => b - a
    Arc(radius~, start~, sweep~, ..) =>
      @geom.from_angle(start + sweep * t).perp().scale(radius * sweep)
    Cubic(p0~, p1~, p2~, p3~) => {
      let u = 1.0 - t
      (p1 - p0).scale(3.0 * u * u) +
      (p2 - p1).scale(6.0 * u * t) +
      (p3 - p2).scale(3.0 * t * t)
    }
    Conic(a~, apex~, b~, w~) => {
      let u = 1.0 - t
      let n = a.scale(u * u) + apex.scale(2.0 * w * u * t) + b.scale(t * t)
      let d = u * u + 2.0 * w * u * t + t * t
      let dn = a.scale(-2.0 * u) +
        apex.scale(2.0 * w * (1.0 - 2.0 * t)) +
        b.scale(2.0 * t)
      let dd = -2.0 * u + 2.0 * w * (1.0 - 2.0 * t) + 2.0 * t
      (dn.scale(d) - n.scale(dd)).over((d * d).fmax(1.0e-300))
    }
    Bezier(p) => {
      let c = @geom.bezier_controls(p)
      let n = c.length() - 1
      if n < 1 {
        return @values.vec2_zero
      }
      let diffs = Array::makei(n, i => (c[i + 1] - c[i]).scale(n.to_double()))
      @geom.casteljau(diffs, t).0
    }
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn derivatives(self, t, order) {
  if !t.is_finite() || order > MAX_DERIVATIVE_ORDER || order < 0 {
    return None
  }
  let d : Array[@values.Vec2] = match self {
    Line(a~, b~) => {
      if !a.is_finite() || !b.is_finite() {
        return None
      }
      let d = Array::make(MAX_DERIVATIVE_ORDER, @values.vec2_zero)
      d[0] = b - a
      d
    }
    Arc(center~, radius~, start~, sweep~) => {
      if !center.is_finite() ||
        !radius.is_finite() ||
        !start.is_finite() ||
        !sweep.is_finite() {
        return None
      }
      // Differentiating the radial direction twice returns its negative, so the
      // directions of the successive derivatives are tangential, radial,
      // tangential… with alternating signs, each order picking up one more factor
      // of the sweep.
      let mut v = @geom.from_angle(start + sweep * t).perp()
      let d = []
      for j in 1..<(MAX_DERIVATIVE_ORDER + 1) {
        d.push(v.scale(radius * @det.powi(sweep, j)))
        v = v.perp()
      }
      d
    }
    Cubic(p0~, p1~, p2~, p3~) =>
      match bezier_derivatives([p0, p1, p2, p3], t, MAX_DERIVATIVE_ORDER) {
        Some(d) => d
        None => return None
      }
    Bezier(p) =>
      match
        bezier_derivatives(@geom.bezier_controls(p), t, MAX_DERIVATIVE_ORDER) {
        Some(d) => d
        None => return None
      }
    Conic(a~, apex~, b~, w~) => {
      if !a.is_finite() || !apex.is_finite() || !b.is_finite() || !w.is_finite() {
        return None
      }
      // The conic is `N(t) / d(t)` with `N` the quadratic through `a`, `w·apex`,
      // `b` and `d` its weight polynomial; both are evaluated here in the power
      // basis (at the ends `d` = 1, so a join is never singular). The quotient
      // rule in its derivative-of-a-product form gives the higher derivatives: the
      // numerator of `x⁽ʲ⁾` is `N⁽ʲ⁾` minus the terms that already use `d` and a
      // lower `x`.
      let n0 = a
      let n1 = apex.scale(2.0 * w) - a.scale(2.0)
      let n2 = a - apex.scale(2.0 * w) + b
      let e1 = 2.0 * (w - 1.0)
      let e2 = 2.0 * (1.0 - w)
      let quotient = (j : Int32) => {
        match j {
          0 => n0 + n1.scale(t) + n2.scale(t * t)
          1 => n1 + n2.scale(2.0 * t)
          2 => n2.scale(2.0)
          _ => @values.vec2_zero
        }
      }
      let weight = (j : Int32) => {
        match j {
          0 => 1.0 + e1 * t + e2 * (t * t)
          1 => e1 + e2 * (2.0 * t)
          2 => e2 * 2.0
          _ => 0.0
        }
      }
      let den = weight(0)
      if !(den.abs() > 1.0e-300) {
        return None
      }
      let x = [quotient(0).over(den)]
      for j in 1..<(MAX_DERIVATIVE_ORDER + 1) {
        let mut v = quotient(j)
        // x holds j values here: x[j - i] for i = 1..=j is x read backwards.
        for i in 1..<(j + 1) {
          v = v - x[j - i].scale(weight(i) * binom(j, i))
        }
        x.push(v.over(den))
      }
      x[1:].to_owned()
    }
  }
  d.truncate(order)
  if d.all(q => q.is_finite()) {
    Some(d)
  } else {
    None
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn start(self) {
  @geom.seg_start(self)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn end(self) {
  @geom.seg_end(self)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn point_at(self, t) {
  @geom.seg_point_at(self, t)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn mid(self) {
  @geom.seg_point_at(self, 0.5)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn start_tangent(self) {
  @geom.seg_start_tangent(self)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn end_tangent(self) {
  @geom.seg_end_tangent(self)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn reversed(self) {
  @geom.seg_reversed(self)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn map_controls(self, f) {
  match self {
    Line(a~, b~) => Line(a=f(a), b=f(b))
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=f(p0), p1=f(p1), p2=f(p2), p3=f(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=f(a), apex=f(apex), b=f(b), w~)
    Bezier(p) => Bezier(p.map(q => f(q)))
    Arc(..) => self
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn similar(self, m) {
  self.mapped(p => m.apply(p), {
    angle: m.angle,
    mirrored: false,
    scale: m.scale,
  })
}

///|
pub impl Seg2Geom for @values.Seg2 with fn mapped(self, f, arc) {
  match self {
    Arc(center~, radius~, start~, sweep~) => {
      let (start, sweep) = if arc.mirrored {
        (arc.angle - start, -sweep)
      } else {
        (arc.angle + start, sweep)
      }
      Arc(center=f(center), radius=radius * arc.scale, start~, sweep~)
    }
    _ => self.map_controls(f)
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn bounds(self) {
  match self {
    Line(a~, b~) => @geom.aabb2_empty.add(a).add(b)
    Arc(center~, radius~, start~, sweep~) =>
      arc_bounds(center, radius, start, sweep)
    Cubic(p0~, p1~, p2~, p3~) => {
      // A third of the derivative: d0 (1 - t)² + 2 d1 (1 - t) t + d2 t².
      let (d0, d1, d2) = (p1 - p0, p2 - p1, p3 - p2)
      turning_box(self, d0 - d1.scale(2.0) + d2, (d1 - d0).scale(2.0), d0)
    }
    Conic(a~, apex~, b~, w~) => {
      // The conic is N(t) / d(t) in the power basis (`derivatives`); the numerator
      // of its derivative, N' d - N d', loses its cubic terms.
      let n0 = a
      let n1 = apex.scale(2.0 * w) - a.scale(2.0)
      let n2 = a - apex.scale(2.0 * w) + b
      let e1 = 2.0 * (w - 1.0)
      let e2 = 2.0 * (1.0 - w)
      turning_box(
        self,
        n2.scale(e1) - n1.scale(e2),
        (n2 - n0.scale(e2)).scale(2.0),
        n1 - n0.scale(e1),
      )
    }
    Bezier(p) => halved_box(@geom.bezier_controls(p))
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn length(self) {
  match self {
    Line(a~, b~) => a.dist(b)
    Arc(radius~, sweep~, ..) => (radius * sweep).abs()
    Cubic(..) | Conic(..) | Bezier(_) =>
      integrate(t => self.derivative(t).len())
  }
}

///|
/// A cubic's two parts at `t`.
fn split_cubic(
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  p2 : @values.Vec2,
  p3 : @values.Vec2,
  t : Double,
) -> (@values.Seg2, @values.Seg2) {
  let (a, b, c) = (p0.lerp(p1, t), p1.lerp(p2, t), p2.lerp(p3, t))
  let (d, e) = (a.lerp(b, t), b.lerp(c, t))
  let m = d.lerp(e, t)
  (Cubic(p0~, p1=a, p2=d, p3=m), Cubic(p0=m, p1=e, p2=c, p3~))
}

///|
pub impl Seg2Geom for @values.Seg2 with fn split_at(self, t) {
  let t = t.fclamp(MIN_SPLIT, 1.0 - MIN_SPLIT)
  match self {
    Line(a~, b~) => {
      let m = a.lerp(b, t)
      (Line(a~, b=m), Line(a=m, b~))
    }
    Arc(center~, radius~, start~, sweep~) =>
      (
        Arc(center~, radius~, start~, sweep=sweep * t),
        Arc(center~, radius~, start=start + sweep * t, sweep=sweep * (1.0 - t)),
      )
    Cubic(p0~, p1~, p2~, p3~) => split_cubic(p0, p1, p2, p3, t)
    Conic(a~, apex~, b~, w~) => {
      // Homogeneous de Casteljau: (a, 1), (w·apex, w), (b, 1).
      let h = (p : @values.Vec2, wt : Double) => (p.scale(wt), wt)
      let lerp = (x : (@values.Vec2, Double), y : (@values.Vec2, Double)) => {
        (x.0.scale(1.0 - t) + y.0.scale(t), x.1 * (1.0 - t) + y.1 * t)
      }
      let (p0, p1, p2) = (h(a, 1.0), h(apex, w), h(b, 1.0))
      let (q0, q1) = (lerp(p0, p1), lerp(p1, p2))
      let r = lerp(q0, q1)
      let pt = (x : (@values.Vec2, Double)) => x.0.over(x.1.fmax(1.0e-300))
      let m = pt(r)
      let root = r.1.fmax(1.0e-300).sqrt()
      (
        Conic(a~, apex=pt(q0), b=m, w=q0.1 / root),
        Conic(a=m, apex=pt(q1), b~, w=q1.1 / root),
      )
    }
    Bezier(p) => {
      let (_, l, r) = @geom.casteljau(@geom.bezier_controls(p), t)
      (bezier(l).unwrap_or(self), bezier(r).unwrap_or(self))
    }
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn part(self, t0, t1) {
  let tail = if t0 > 0.0 { self.split_at(t0).1 } else { self }
  if t1 >= 1.0 {
    return tail
  }
  let u = (t1 - t0) / (1.0 - t0)
  let s = match self {
    Conic(w~, ..) if t0 > 0.0 => {
      let c = ((1.0 - t0) * (1.0 - t0) + 2.0 * w * t0 * (1.0 - t0) + t0 * t0).sqrt()
      u / (u + c * (1.0 - u))
    }
    _ => u
  }
  tail.split_at(s).0
}

///|
pub impl Seg2Geom for @values.Seg2 with fn closest_param(self, p) {
  match self {
    Line(a~, b~) if a.is_finite() && b.is_finite() && p.is_finite() => {
      let d = b - a
      if a == b {
        return 0.0
      }
      let denominator = d.len2()
      let t = (p - a).dot(d) / denominator
      if denominator > 0.0 && denominator.is_finite() && t.is_finite() {
        return t.fclamp(0.0, 1.0)
      }
    }
    Arc(center~, radius~, start~, sweep~) if radius > 0.0 && sweep != 0.0 => {
      let angle = (p - center).angle()
      let along = if sweep > 0.0 {
        rem_euclid(angle - start, TAU)
      } else {
        rem_euclid(start - angle, TAU)
      }
      if along <= sweep.abs() {
        return along / sweep.abs()
      }
      return if self.start().dist(p) <= self.end().dist(p) { 0.0 } else { 1.0 }
    }
    _ => ()
  }
  let n = 64
  let at = (i : Int32) => i.to_double() / n.to_double()
  let dist = FixedArray::makei(n + 1, i => self.point_at(at(i)).dist(p))
  // Refined from sample `i`, within its neighbours.
  let refine = (i : Int32) => {
    let t = newton_closest(
      self,
      p,
      at(i),
      at(if i > 0 { i - 1 } else { 0 }),
      at(if i < n { i + 1 } else { n }),
    )
    (t, self.point_at(t).dist(p))
  }
  let mut lowest = 0
  for i in 1..<(n + 1) {
    if total_cmp(dist[i], dist[lowest]) < 0 {
      lowest = i
    }
  }
  let (first, first_dist) = refine(lowest)
  let mut t = first
  let mut near = first_dist
  for i in 0..<(n + 1) {
    if i != lowest &&
      (i == 0 || dist[i] < dist[i - 1]) &&
      (i == n || dist[i] <= dist[i + 1]) {
      let (other, d) = refine(i)
      // Clearly nearer only: two parts of a curve the same distance away keep the
      // first answer.
      if d + 1.0e-12 * (1.0 + d) < near {
        t = other
        near = d
      }
    }
  }
  t
}

///|
pub impl Seg2Geom for @values.Seg2 with fn distance_to(self, p) {
  self.point_at(self.closest_param(p)).dist(p)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn uncovered_by(self, covers, tol) {
  let covered = []
  for c in covers {
    if [c.start(), c.mid(), c.end()].all(p => self.distance_to(p) <= tol) {
      let (a, b) = (self.closest_param(c.start()), self.closest_param(c.end()))
      covered.push((a.fmin(b), a.fmax(b)))
    }
  }
  stable_sort(covered, (a, b) => total_cmp(a.0, b.0))
  // The end of the segment closes the last gap.
  covered.push((1.0, 1.0))
  let pieces = []
  let mut at = 0.0
  for span in covered {
    let (from, to) = span
    if from > at {
      let piece = self.part(at, from)
      if piece.length() > tol {
        pieces.push(piece)
      }
    }
    at = at.fmax(to)
  }
  pieces
}

///|
pub impl Seg2Geom for @values.Seg2 with fn split_half(self) {
  match self {
    Line(a~, b~) => {
      let m = a.lerp(b, 0.5)
      (Line(a~, b=m), Line(a=m, b~))
    }
    Arc(center~, radius~, start~, sweep~) =>
      (
        Arc(center~, radius~, start~, sweep=sweep / 2.0),
        Arc(center~, radius~, start=start + sweep / 2.0, sweep=sweep / 2.0),
      )
    Cubic(p0~, p1~, p2~, p3~) => split_cubic(p0, p1, p2, p3, 0.5)
    Conic(a~, apex~, b~, w~) => {
      // Rational de Casteljau at the middle, weights normalised to 1 at the ends.
      let m = self.point_at(0.5)
      let w2 = ((1.0 + w) / 2.0).fmax(0.0).sqrt()
      let l = (a + apex.scale(w)).over(1.0 + w)
      let r = (apex.scale(w) + b).over(1.0 + w)
      (Conic(a~, apex=l, b=m, w=w2), Conic(a=m, apex=r, b~, w=w2))
    }
    Bezier(_) => self.split_at(0.5)
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn area_term(self) {
  match self {
    Line(a~, b~) => 0.5 * a.cross(b)
    Arc(radius~, sweep~, ..) => {
      let (a, b) = (self.start(), self.end())
      // Chord term plus the circular segment between chord and arc.
      0.5 * a.cross(b) + 0.5 * radius * radius * (sweep - @det.sin(sweep))
    }
    Cubic(..) | Conic(..) | Bezier(_) =>
      integrate(t => 0.5 * self.point_at(t).cross(self.derivative(t)))
  }
}

///|
pub impl Seg2Geom for @values.Seg2 with fn chords(self, tol) {
  @geom.seg_chords(self, tol)
}

///|
pub impl Seg2Geom for @values.Seg2 with fn polyline(self, tol) {
  @geom.seg_polyline(self, tol)
}

///|
/// The box round a curve's ends and the points where its x or its y turns: the
/// roots inside (0, 1) of `a t² + b t + c`, taken per coordinate, which has the
/// sign of the curve's derivative.
fn turning_box(
  seg : @values.Seg2,
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
) -> @geom.Aabb2 {
  let mut bounds = @geom.aabb2_empty.add(seg.start()).add(seg.end())
  for t in roots_inside(a.x, b.x, c.x) {
    bounds = bounds.add(seg.point_at(t))
  }
  for t in roots_inside(a.y, b.y, c.y) {
    bounds = bounds.add(seg.point_at(t))
  }
  bounds
}

///|
/// The roots of `a t² + b t + c` strictly inside (0, 1), by the form that loses no
/// digits to cancellation (`q = -(b + sign(b) √disc) / 2`, roots `q / a` and
/// `c / q`); a linear or a constant one has its root, or none, as `q / a` or
/// `c / q` is not finite.
fn roots_inside(a : Double, b : Double, c : Double) -> Array[Double] {
  let disc = b * b - 4.0 * a * c
  if disc.is_nan() || disc < 0.0 {
    return []
  }
  let q = -0.5 * (b + copysign(@det.sqrt(disc), b))
  [q / a, c / q].filter(t => t > 0.0 && t < 1.0)
}

///|
/// Most halvings `halved_box` makes: past them, the parts left keep their control
/// boxes, which still hold them.
const MAX_BOX_HALVINGS : Int32 = 1024

///|
/// The box round a Bézier piece of controls `c`, never smaller than it: the piece
/// is halved until each part's control box (which holds the part) lies within the
/// box of the points reached on the curve, its ends and every halving point, grown
/// by a billionth of its largest coordinate; the answer is the union of those
/// parts' boxes, so it exceeds the curve's own by at most that.
fn halved_box(c : ArrayView[@values.Vec2]) -> @geom.Aabb2 {
  guard c is [first, ..] && c is [.., last] else { return @geom.aabb2_empty }
  let mut largest = 1.0
  for p in c {
    largest = largest.fmax(p.x.abs()).fmax(p.y.abs())
  }
  let eps = 1.0e-9 * largest
  let mut reached = @geom.aabb2_empty.add(first).add(last)
  let mut bounds = reached
  let parts = [c.to_owned()]
  let mut halvings = 0
  while parts.pop() is Some(part) {
    let b = @geom.Aabb2::from_iter(part.iter())
    let settled = b.min.x >= reached.min.x - eps &&
      b.min.y >= reached.min.y - eps &&
      b.max.x <= reached.max.x + eps &&
      b.max.y <= reached.max.y + eps
    if settled || halvings >= MAX_BOX_HALVINGS {
      bounds = bounds.union(b)
      continue
    }
    halvings += 1
    let (mid, left, right) = @geom.casteljau(part, 0.5)
    reached = reached.add(mid)
    parts.push(left)
    parts.push(right)
  }
  bounds
}

///|
/// Newton's method for the parameter of the point nearest `p`, from `t`, within
/// `[lo, hi]`: the range closes in on the minimum, and a step that leaves it
/// bisects.
fn newton_closest(
  seg : @values.Seg2,
  p : @values.Vec2,
  t : Double,
  lo : Double,
  hi : Double,
) -> Double {
  let mut t = t
  let mut lo = lo
  let mut hi = hi
  for _ in 0..<30 {
    let (q, d) = (seg.point_at(t), seg.derivative(t))
    let d2 = (seg.derivative((t + 1.0e-6).fmin(1.0)) -
    seg.derivative((t - 1.0e-6).fmax(0.0))).over(2.0e-6)
    let h = q - p
    let f = h.dot(d)
    let df = d.dot(d) + h.dot(d2)
    if f < 0.0 {
      lo = t
    } else if f > 0.0 {
      hi = t
    } else {
      break
    }
    let step = t - f / df
    // Arrived, even where the step rounds to the end of the range it has just
    // closed.
    if (step - t).abs() < 1.0e-14 {
      break
    }
    t = if step > lo && step < hi { step } else { 0.5 * (lo + hi) }
  }
  t
}

///|
/// ∫₀¹ f(t) dt by composite Gauss–Legendre (16 pieces of 5 points).
fn integrate(f : (Double) -> Double) -> Double {
  let n = 16.0
  let mut sum = 0.0
  for k in 0..<16 {
    let (t0, h) = (k.to_double() / n, 1.0 / n)
    for node in gl5 {
      let (x, w) = node
      sum += w * h * f(t0 + x * h)
    }
  }
  sum
}
