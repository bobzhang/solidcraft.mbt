// The groove of a modelled thread cut into a round wall (`groove_tool`, `cut_with_flanks` of
// crates/doc/src/eval_thread.rs): the walls are those the original's screw sweep makes
// (solidcore/crates/solidcore-sweep/src/sweep/screw.rs), at its stations. New here: the
// original subtracts the swept groove with its boolean; this writes the result's faces down
// directly, for a wall whose ends are circles about its axis. All curves are exact on the
// walls' spline forms: along the turns an angle's direction, the lift and so the depth where a
// flank meets a flat or a cone are quadratics over one weight in every span.

///|
/// How a groove ends.
#derive(Eq, @debug.Debug)
pub(all) enum GrooveEnd {
  /// It runs out through the end of the wall and what follows, cutting whatever is there up to
  /// this far past the wall's end (0 at a shoulder it is cut off at).
  Through(Double)
  /// It stops at this place along the axis, square to its turning.
  Stops
}

///|
/// A thread's groove on a round wall.
#derive(Eq, @debug.Debug)
pub(all) struct GrooveSpec {
  /// A point on the axis.
  origin : @values.Vec3
  axis : @values.Vec3
  /// The direction from the axis the first start begins at.
  across : @values.Vec3
  left : Bool
  /// How far one turn climbs, and how many grooves there are side by side.
  lead : Double
  starts : Int32
  /// Where the sweep begins and ends along the axis, whether cut off there or not.
  from : Double
  to : Double
  /// The wall's radius, and the groove's half width along the axis there and at its root.
  crest : Double
  crest_half : Double
  root : Double
  root_half : Double
  internal : Bool
  ends : (GrooveEnd, GrooveEnd)
  /// One face for each flank, or one for every half turn.
  joined : Bool
}

///|
/// A span of a path about the axis: its directions, height and weight as quadratics.
priv struct Bow {
  p : FixedArray[@geom.HPoint]
  /// The angle it starts at.
  angle : Double
  t0 : Double
  t1 : Double
}

///|
/// A surface about the axis across which a groove ends: flat at `height`, or a cone.
priv enum Shore {
  Level(height~ : Double)
  Coned(radius~ : Double, height~ : Double, slope~ : Double)
}

///|
priv enum Way {
  /// At depth `v` (0 the crest, 1 the root) of a flank; by turn angle.
  Along(start~ : Int32, up~ : Bool, v~ : Double)
  /// Where a flank meets a `Shore`, at depth `c0 + c1 lift`; by turn angle.
  Skewed(start~ : Int32, up~ : Bool, c0~ : Double, c1~ : Double)
  /// Round the axis; by angle.
  Round(radius~ : Double, height~ : Double)
  /// A straight line: its angle and heights; on a flank its turn angle and depths.
  Straight(
    angle~ : Double,
    heights~ : (Double, Double),
    turn~ : Double,
    depths~ : (Double, Double),
  )
}

///|
/// A curve with the places it is cut at, in rising order of its parameter.
priv struct Strand {
  way : Way
  cuts : Array[(Double, Int32)]
  bits : Array[Bit]
}

///|
/// An edge of the result with what its faces' parameters need.
priv struct Bit {
  edge : Int32
  round : Array[Bow]
  line : (Double, Double, Double)?
  flank : @brep.Curve2?
  /// The middle of its stretch of the strand's parameter.
  middle : Double
}

///|
priv struct Step {
  bit : Bit
  forward : Bool
}

///|
/// A surface of revolution about the axis in its spline form, from height `low` up along the
/// screw's own axis.
priv struct Form {
  /// The angle its parameter starts at.
  angle : Double
  low : Double
  tall : Double
  radius : Double
  slope : Double
}

///|
priv struct Groover {
  spec : GrooveSpec
  draft : Draft
  o : @values.Vec3
  up : @values.Vec3
  /// The screw's axis: `up`, or against it for a left hand.
  k : @values.Vec3
  hand : Double
  x : @values.Vec3
  y : @values.Vec3
  stations : Array[Stations]
  breaks : Array[Double]
  total : Double
  strands : Array[Strand]
}

///|
fn Bow::new(
  t0 : Double,
  t1 : Double,
  angle0 : Double,
  half : Double,
  heights : (Double, Double, Double),
) -> Bow {
  let mid = angle0 + half
  let end = angle0 + 2.0 * half
  let (h0, h1, h2) = heights
  {
    p: [
      weighted_raw(@det.cos(angle0), @det.sin(angle0), h0, 1.0),
      weighted_raw(@det.cos(mid), @det.sin(mid), h1, @det.cos(half)),
      weighted_raw(@det.cos(end), @det.sin(end), h2, 1.0),
    ],
    angle: angle0,
    t0,
    t1,
  }
}

///|
/// The angle it goes round, with its sense.
fn Bow::sweep(self : Bow) -> Double {
  let (a, b) = (self.p[0], self.p[2])
  @det.atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
}

///|
fn Bow::cut(self : Bow, s : Double) -> (Bow, Bow) {
  let mix = (a : @geom.HPoint, b : @geom.HPoint) => {
    weighted_raw(
      a.x + (b.x - a.x) * s,
      a.y + (b.y - a.y) * s,
      a.z + (b.z - a.z) * s,
      a.w + (b.w - a.w) * s,
    )
  }
  let l = mix(self.p[0], self.p[1])
  let r = mix(self.p[1], self.p[2])
  let m = mix(l, r)
  let t = self.t0 + (self.t1 - self.t0) * s
  let first : Bow = { ..self, p: [self.p[0], l, m], t1: t, }
  let second : Bow = {
    p: [m, r, self.p[2]],
    angle: self.angle + first.sweep(),
    t0: t,
    t1: self.t1,
  }
  (first, second)
}

///|
fn spline_knots(ts : Array[Double], degree : Int32) -> Array[Double] {
  let out : Array[Double] = []
  for i, t in ts {
    let ends = i == 0 || i + 1 == ts.length()
    for _ in 0..<(if ends { degree + 1 } else { degree }) {
      out.push(t)
    }
  }
  out
}

///|
/// The Bernstein net of consecutive spans, their shared ends written once.
fn[P] nets(spans : Array[Array[P]]) -> Array[P] {
  let out : Array[P] = []
  for i, s in spans {
    for j, p in s {
      if i == 0 || j > 0 {
        out.push(p)
      }
    }
  }
  out
}

///|
fn Form::around(self : Form) -> Double {
  2.0 * PI * self.radius
}

///|
/// Where an angle lies along the form's first parameter.
fn Form::place(self : Form, angle : Double) -> Double {
  let quarter = 0.5 * PI
  let a = angle - self.angle
  let i = ((a + 1.0e-12) / quarter).floor()
  let off = a - (i + 0.5) * quarter
  self.radius *
  quarter *
  (i + 0.5 + @det.tan(0.5 * off) / (2.0 * @det.tan(PI / 8.0)))
}

///|
/// The image of a path on the form, exact: of degree 4, cut where the form's quarters end.
fn Form::image(self : Form, path : Array[Bow], hand : Double) -> @brep.Curve2 {
  let quarter = 0.5 * PI
  let wide = quarter * self.radius
  let k8 = @det.tan(PI / 8.0)
  let ts = []
  let spans : Array[Array[@values.Vec3]] = []
  let add = (b : Bow) => {
    let middle = b.angle - self.angle + 0.5 * b.sweep()
    let index = (middle / quarter).floor()
    let turned = self.angle + (index + 0.5) * quarter
    let (c, s) = (@det.cos(turned), @det.sin(turned))
    let base = (q : @geom.HPoint) => 0.5 * (q.w + (q.x * c + q.y * s))
    let place = (q : @geom.HPoint) => {
      (index + 0.5) * wide * base(q) + wide * (q.y * c - q.x * s) / (4.0 * k8)
    }
    let height = (q : @geom.HPoint) => hand * q.z - self.low * q.w
    let (p0, p1, p2) = (b.p[0], b.p[1], b.p[2])
    let bases = (base(p0), base(p1), base(p2))
    let weights = (p0.w, p1.w, p2.w)
    let us = product4((place(p0), place(p1), place(p2)), weights)
    let vs = product4((height(p0), height(p1), height(p2)), bases)
    let ws = product4(bases, weights)
    if ts.is_empty() {
      ts.push(b.t0)
    }
    ts.push(b.t1)
    spans.push(Array::makei(5, j => v3(us[j], vs[j], ws[j])))
  }
  for b in path {
    let mut rest = b
    for _ in 0..<8 {
      let turn = rest.sweep()
      let a = rest.angle - self.angle
      let next = if turn > 0.0 {
        ((a + 1.0e-9) / quarter).floor() * quarter + quarter
      } else {
        ((a - 1.0e-9) / quarter).ceil() * quarter - quarter
      }
      let left = if turn > 0.0 { a + turn - next } else { next - a - turn }
      if left <= 1.0e-9 {
        break
      }
      let (c, s) = (@det.cos(self.angle + next), @det.sin(self.angle + next))
      let side = (q : @geom.HPoint) => {
        (if turn > 0.0 { 1.0 } else { -1.0 }) * (c * q.y - s * q.x)
      }
      let (c0, c1, c2) = (side(rest.p[0]), side(rest.p[1]), side(rest.p[2]))
      let mut lo = 0.0
      let mut hi = 1.0
      for _ in 0..<60 {
        let m = 0.5 * (lo + hi)
        let n = 1.0 - m
        if c0 * n * n + 2.0 * c1 * m * n + c2 * m * m < 0.0 {
          lo = m
        } else {
          hi = m
        }
      }
      let (first, second) = rest.cut(0.5 * (lo + hi))
      add(first)
      rest = second
    }
    add(rest)
  }
  RationalSpline(knots=spline_knots(ts, 4), homogeneous=nets(spans))
}

///|
fn moved2(curve : @brep.Curve2, by : Double) -> @brep.Curve2 {
  if by == 0.0 {
    return curve
  }
  match curve {
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => v2(p.x + by, p.y)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => v3(h.x + by * h.z, h.y, h.z)),
      )
  }
}

///|
/// The span of the stations a turn angle is in: its middle and half width.
fn Groover::span(self : Groover, t : Double) -> (Double, Double) {
  let mut last = (0.0, 1.0)
  for st in self.stations {
    let n = st.t.length()
    let end = st.t[n - 1]
    last = (0.5 * (st.t[n - 2] + end), st.half)
    if t < end {
      let mut a = 0
      let mut b = n - 2
      while a < b {
        let m = (a + b + 1) / 2
        if st.t[m] <= t {
          a = m
        } else {
          b = m - 1
        }
      }
      return (0.5 * (st.t[a] + st.t[a + 1]), st.half)
    }
  }
  last
}

///|
/// The spans over [`a`, `b`]: their ends and half widths.
fn Groover::spans(
  self : Groover,
  a : Double,
  b : Double,
) -> Array[(Double, Double, Double)] {
  let out = []
  for st in self.stations {
    for i in 1..<st.t.length() {
      if st.t[i] > a && st.t[i - 1] < b {
        out.push((st.t[i - 1], st.t[i], st.half))
      }
    }
  }
  out
}

///|
/// The angle the walls' form is turned at parameter `t`, which is its own only at a station
/// and halfway.
fn Groover::angle_at(self : Groover, t : Double) -> Double {
  let (mid, half) = self.span(t)
  mid + 2.0 * @det.atan(@det.tan(0.5 * half) * ((t - mid) / half))
}

///|
fn Groover::at_angle(self : Groover, angle : Double) -> Double {
  let (mid, half) = self.span(angle)
  mid + half * @det.tan(0.5 * (angle - mid)) / @det.tan(0.5 * half)
}

///|
/// The lift of the walls' form at parameter `t`, as an angle.
fn Groover::lift_at(self : Groover, t : Double) -> Double {
  let (mid, half) = self.span(t)
  let s = (t - mid) / half
  mid + half * s / (1.0 - (1.0 - s * s) * (1.0 - @det.cos(half)) / 2.0)
}

///|
fn Groover::at_lift(self : Groover, lift : Double) -> Double {
  let (mid, half) = self.span(lift)
  let c = 0.5 * (1.0 - @det.cos(half))
  let d = lift - mid
  let root = half * half - 4.0 * d * d * c * (1.0 - c)
  mid + half * (2.0 * d * (1.0 - c) / (half + fmax(root, 0.0).sqrt()))
}

///|
fn Groover::climb(self : Groover) -> Double {
  self.spec.lead / (2.0 * PI)
}

///|
fn Groover::start_angle(self : Groover, start : Int32) -> Double {
  2.0 * PI * start.to_double() / self.spec.starts.to_double()
}

///|
/// The groove's half width at depth `v`, up for its upper flank.
fn Groover::half_at(self : Groover, up : Bool, v : Double) -> Double {
  let s = self.spec
  let h = s.crest_half + (s.root_half - s.crest_half) * v
  if up {
    h
  } else {
    -h
  }
}

///|
fn Groover::radius_at(self : Groover, v : Double) -> Double {
  self.spec.crest + (self.spec.root - self.spec.crest) * v
}

///|
fn Groover::point(
  self : Groover,
  radius : Double,
  angle : Double,
  height : Double,
) -> @values.Vec3 {
  self.o +
  self.x.scale(radius * @det.cos(angle)) +
  self.y.scale(radius * @det.sin(angle)) +
  self.up.scale(height)
}

///|
/// Radius, angle and height of a strand at a parameter.
fn Groover::where_at(
  self : Groover,
  way : Way,
  t : Double,
) -> (Double, Double, Double) {
  match way {
    Along(start~, up~, v~) =>
      (
        self.radius_at(v),
        self.start_angle(start) + self.angle_at(t),
        self.climb() * self.lift_at(t) + self.half_at(up, v),
      )
    Skewed(start~, up~, c0~, c1~) => {
      let lift = self.lift_at(t)
      let v = c0 + c1 * lift
      (
        self.radius_at(v),
        self.start_angle(start) + self.angle_at(t),
        self.climb() * lift + self.half_at(up, v),
      )
    }
    Round(radius~, height~) => (radius, t, height)
    Straight(angle~, heights~, ..) =>
      (0.0, angle, heights.0 + (heights.1 - heights.0) * t)
  }
}

///|
fn Groover::strand(
  self : Groover,
  way : Way,
  a : (Double, Int32),
  b : (Double, Int32),
) -> Int32 {
  self.strands.push({
    way,
    cuts: if a.0 <= b.0 {
      [a, b]
    } else {
      [b, a]
    },
    bits: [],
  })
  self.strands.length() - 1
}

///|
/// The vertex of a strand at a parameter, made there unless an end or cut is at hand.
fn Groover::cut(
  self : Groover,
  strand : Int32,
  t : Double,
) -> Int32 raise DressError {
  let s = at(self.strands, strand)
  for c in s.cuts {
    if (c.0 - t).abs() <= 1.0e-7 {
      return c.1
    }
  }
  let (r, a, h) = self.where_at(s.way, t)
  let v = self.draft.vertex(self.point(r, a, h), GROOVE_NEAR)
  s.cuts.push((t, v))
  s.cuts.sort_by((a, b) => a.0.compare(b.0))
  v
}

///|
const GROOVE_NEAR : Double = 2.0e-5

///|
/// The turns from `a` to `b` as spans, their height the lift as an angle.
fn Groover::run(
  self : Groover,
  start : Int32,
  a : Double,
  b : Double,
) -> Array[Bow] {
  let out : Array[Bow] = []
  for s in self.spans(a, b) {
    let (t0, t1, half) = s
    let mut bow = Bow::new(
      t0,
      t1,
      self.start_angle(start) + t0,
      half,
      (t0, 0.5 * (t0 + t1) * @det.cos(half), t1),
    )
    if t1 > b {
      bow = { ..bow.cut((b - t0) / (t1 - t0)).0, t1: b, }
    }
    if t0 < a {
      bow = { ..bow.cut((a - t0) / (bow.t1 - t0)).1, t0: a, }
    }
    out.push(bow)
  }
  out
}

///|
fn Bow::lifted(self : Bow, by : (@geom.HPoint) -> Double) -> Bow {
  let up = (i : Int32) => {
    let q = self.p[i]
    weighted_raw(q.x, q.y, by(q), q.w)
  }
  { ..self, p: [up(0), up(1), up(2)], }
}

///|
/// A strand's edges between its cuts.
fn Groover::lay(self : Groover, strand : Strand) -> Unit raise DressError {
  let edge = (
    curve : @brep.Curve,
    nurbs : @brep.Curve?,
    interval : (Double, Double),
    ends : (Int32, Int32),
  ) => {
    self.draft.edge({ curve, nurbs, interval, ends, tolerance: GROOVE_NEAR, })
  }
  for i in 1..<strand.cuts.length() {
    let (a, va) = at(strand.cuts, i - 1)
    let (b, vb) = at(strand.cuts, i)
    let middle = 0.5 * (a + b)
    match strand.way {
      Straight(angle~, heights~, turn~, depths~) => {
        let (p, q) = (
          at(self.draft.vertices, va).point,
          at(self.draft.vertices, vb).point,
        )
        strand.bits.push({
          edge: edge(Line(start=p, end=q), None, (0.0, 1.0), (va, vb)),
          round: [],
          line: Some((angle, heights.0, heights.1)),
          flank: Some(
            straight2((0.0, 1.0), v2(turn, depths.0), v2(turn, depths.1)),
          ),
          middle: turn,
        })
      }
      Round(radius~, height~) => {
        let n = ((b - a) / (0.5 * PI) - 1.0e-9).ceil()
        let half = 0.5 * (b - a) / n
        let bows = Array::makei(n.to_int(), i => {
          let i = i.to_double()
          Bow::new(
            i / n,
            (i + 1.0) / n,
            a + 2.0 * half * i,
            half,
            (height, height * @det.cos(half), height),
          )
        })
        let x = self.x.scale(@det.cos(a)) + self.y.scale(@det.sin(a))
        strand.bits.push({
          edge: edge(
            Circle(
              frame={
                origin: self.o + self.up.scale(height),
                x_axis: x,
                y_axis: self.k.cross(x),
              },
              radius~,
            ),
            Some(self.quadratic(bows, radius)),
            (0.0, 1.0),
            (va, vb),
          ),
          round: bows,
          line: None,
          flank: None,
          middle,
        })
      }
      Along(start~, up~, v~) => {
        let h = self.half_at(up, v)
        let bows = self
          .run(start, a, b)
          .map(bow => bow.lifted(q => self.climb() * q.z + h * q.w))
        strand.bits.push({
          edge: edge(
            self.quadratic(bows, self.radius_at(v)),
            None,
            (a, b),
            (va, vb),
          ),
          round: bows,
          line: None,
          flank: Some(straight2((a, b), v2(a, v), v2(b, v))),
          middle,
        })
      }
      Skewed(start~, up~, c0~, c1~) => {
        let bows = []
        let net : Array[Array[@geom.HPoint]] = []
        let image : Array[Array[@values.Vec3]] = []
        let ts = []
        let spread = self.half_at(up, 1.0) - self.half_at(up, 0.0)
        let deep = (q : @geom.HPoint) => c0 * q.w + c1 * q.z
        for turned in self.run(start, a, b) {
          let bow = turned.lifted(q => {
            self.climb() * q.z + self.half_at(up, 0.0) * q.w + spread * deep(q)
          })
          let (t0, t1) = (bow.t0, bow.t1)
          bows.push(bow)
          let read = (f : (@geom.HPoint) -> Double) => {
            (f(bow.p[0]), f(bow.p[1]), f(bow.p[2]))
          }
          let vs = (deep(turned.p[0]), deep(turned.p[1]), deep(turned.p[2]))
          let ws = read(p => p.w)
          let out = (w : Double, v : Double) => {
            self.spec.crest * w + (self.spec.root - self.spec.crest) * v
          }
          let r = (out(ws.0, vs.0), out(ws.1, vs.1), out(ws.2, vs.2))
          let xs = product4(r, read(p => p.x))
          let ys = product4(r, read(p => p.y))
          let hs = product4(read(p => p.z), ws)
          let w4 = product4(ws, ws)
          net.push(
            Array::makei(5, j => {
              let p = self.o.scale(w4[j]) +
                self.x.scale(xs[j]) +
                self.y.scale(ys[j]) +
                self.up.scale(hs[j])
              weighted_raw(p.x, p.y, p.z, w4[j])
            }),
          )
          image.push([
            v3(t0 * ws.0, vs.0, ws.0),
            v3(
              (2.0 * t0 * ws.1 + t1 * ws.0) / 3.0,
              (vs.0 + 2.0 * vs.1) / 3.0,
              (ws.0 + 2.0 * ws.1) / 3.0,
            ),
            v3(
              (t0 * ws.2 + 2.0 * t1 * ws.1) / 3.0,
              (2.0 * vs.1 + vs.2) / 3.0,
              (2.0 * ws.1 + ws.2) / 3.0,
            ),
            v3(t1 * ws.2, vs.2, ws.2),
          ])
          if ts.is_empty() {
            ts.push(t0)
          }
          ts.push(t1)
        }
        strand.bits.push({
          edge: edge(
            RationalSpline(knots=spline_knots(ts, 4), homogeneous=nets(net)),
            None,
            (a, b),
            (va, vb),
          ),
          round: bows,
          line: None,
          flank: Some(
            RationalSpline(knots=spline_knots(ts, 3), homogeneous=nets(image)),
          ),
          middle,
        })
      }
    }
  }
}

///|
fn Groover::quadratic(
  self : Groover,
  bows : Array[Bow],
  radius : Double,
) -> @brep.Curve {
  let ts = []
  for b in bows {
    if ts.is_empty() {
      ts.push(b.t0)
    }
    ts.push(b.t1)
  }
  RationalSpline(
    knots=spline_knots(ts, 2),
    homogeneous=nets(
      bows.map(b => {
        Array::makei(3, i => {
          let h = b.p[i]
          let p = self.o.scale(h.w) +
            self.x.scale(radius * h.x) +
            self.y.scale(radius * h.y) +
            self.up.scale(h.z)
          weighted_raw(p.x, p.y, p.z, h.w)
        })
      }),
    ),
  )
}

///|
/// A full circle about the axis that the body has already, as a path.
fn Groover::circle_bit(self : Groover, edge : Int32) -> Bit raise DressError {
  let e = at(self.draft.edges, edge)
  guard e.curve is Circle(radius~, ..) &&
    e.nurbs is Some(RationalSpline(knots~, homogeneous~)) &&
    knots.length() == homogeneous.length() + 3 else {
    raise NotCovered("a thread beside an edge of an odd kind")
  }
  let ts = distinct(knots)
  guard homogeneous.length() == 2 * ts.length() - 1 else {
    raise NotCovered("a thread beside an edge of an odd kind")
  }
  let round : Array[Bow] = []
  let mut angle = None
  for i in 1..<ts.length() {
    let part = (j : Int32) => {
      let h = homogeneous[2 * i - 2 + j]
      let w = v3(h.x, h.y, h.z) - self.o.scale(h.w)
      weighted_raw(
        w.dot(self.x) / radius,
        w.dot(self.y) / radius,
        w.dot(self.up),
        h.w,
      )
    }
    let p : FixedArray[@geom.HPoint] = [part(0), part(1), part(2)]
    let bow : Bow = {
      p,
      angle: angle.unwrap_or(@det.atan2(p[0].y, p[0].x)),
      t0: ts[i - 1],
      t1: ts[i],
    }
    angle = Some(bow.angle + bow.sweep())
    round.push(bow)
  }
  { edge, round, line: None, flank: None, middle: 0.0, }
}

///|
/// The closed ring that edges make, walked along the first.
fn Groover::ring(
  self : Groover,
  bits : Array[Bit],
) -> Array[Step] raise DressError {
  let left = bits.copy()
  guard left.length() > 1 else { raise Broken("a loop of one edge") }
  let first = left.remove(0)
  let out : Array[Step] = [{ bit: first, forward: true, }]
  let start = at(self.draft.edges, first.edge).ends.0
  let mut end = at(self.draft.edges, first.edge).ends.1
  while !left.is_empty() {
    let mut found = None
    for i, b in left {
      let ends = at(self.draft.edges, b.edge).ends
      if ends.0 == end || ends.1 == end {
        found = Some((i, ends.0 == end))
        break
      }
    }
    guard found is Some((i, forward)) else { raise Broken("an open loop") }
    let bit = left.remove(i)
    let ends = at(self.draft.edges, bit.edge).ends
    end = if forward { ends.1 } else { ends.0 }
    out.push({ bit, forward, })
  }
  guard end == start else { raise Broken("an open loop") }
  out
}

///|
fn Groover::first_of(self : Groover, s : Step) -> Int32 raise DressError {
  let ends = at(self.draft.edges, s.bit.edge).ends
  if s.forward {
    ends.0
  } else {
    ends.1
  }
}

///|
/// A ring turned to begin at a vertex.
fn Groover::from(
  self : Groover,
  ring : Array[Step],
  vertex : Int32,
) -> Array[Step] raise DressError {
  for i, s in ring {
    if self.first_of(s) == vertex {
      return [..ring[i:], ..ring[:i]]
    }
  }
  raise Broken("a loop without its vertex")
}

///|
/// A ring joined to another by a seam, from its vertex on this one.
fn Groover::joined(
  self : Groover,
  ring : Array[Step],
  seam : Bit,
  other : Array[Step],
) -> Array[Step] raise DressError {
  let ends = at(self.draft.edges, seam.edge).ends
  let here = ring.length() > 0 &&
    ({
      let mut on = false
      for s in ring {
        if self.first_of(s) == ends.0 {
          on = true
        }
      }
      on
    })
  let (a, b) = if here { ends } else { (ends.1, ends.0) }
  [
    ..self.from(ring, a),
    { bit: seam, forward: here, },
    ..self.from(other, b),
    { bit: seam, forward: !here, },
  ]
}

///|
/// Twice the area a loop goes round in its face's parameters.
fn Groover::loop_area(
  self : Groover,
  uses : Array[DUse],
) -> Double raise DressError {
  let mut area = 0.0
  let mut first = None
  let mut last = v2(0.0, 0.0)
  for q in uses {
    let (a, b) = at(self.draft.edges, q.edge).interval
    let ts = samples((a, b), pcurve_breaks(q.pcurve))
    for t in (if q.forward { ts } else { ts.rev() }) {
      let (p, _) = pcurve_at(q.pcurve, t)
      if first is Some(o) {
        let d = p - o
        let e = last - o
        area += e.x * d.y - e.y * d.x
      } else {
        first = Some(p)
      }
      last = p
    }
  }
  area
}

///|
fn backwards(uses : Array[DUse]) -> Array[DUse] {
  uses.rev().map(q => { ..q, forward: !q.forward, })
}

///|
/// A face about the axis inside one ring, unrolled along it.
fn Groover::round_face(
  self : Groover,
  form : Form,
  ring : Array[Step],
  cone~ : Bool,
) -> DFace raise DressError {
  let around = form.around()
  let uses : Array[DUse] = []
  let mut last = None
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for s in ring {
    let e = at(self.draft.edges, s.bit.edge)
    let image = match s.bit.line {
      Some((angle, h0, h1)) => {
        let u = form.place(angle)
        straight2(
          (0.0, 1.0),
          v2(u, self.hand * h0 - form.low),
          v2(u, self.hand * h1 - form.low),
        )
      }
      None => form.image(s.bit.round, self.hand)
    }
    let (p, _) = pcurve_at(image, e.interval.0)
    let (q, _) = pcurve_at(image, e.interval.1)
    let (p, q) = if s.forward { (p.x, q.x) } else { (q.x, p.x) }
    let by = match last {
      Some(u) => ((u - p) / around).round() * around
      None => 0.0
    }
    last = Some(q + by)
    lo = fmin(lo, fmin(p, q) + by)
    hi = fmax(hi, fmax(p, q) + by)
    uses.push({
      edge: s.bit.edge,
      forward: s.forward,
      pcurve: moved2(image, by),
    })
  }
  let back = -((lo + 1.0e-7 * around) / around).floor() * around
  let uses = uses.map(q => { ..q, pcurve: moved2(q.pcurve, back), })
  let turns = fmax(((hi + back) / around - 1.0e-7).ceil(), 1.0).to_int()
  let uses = if self.loop_area(uses) < 0.0 { backwards(uses) } else { uses }
  // the form, once round for every turn the face goes
  let x = self.x.scale(@det.cos(form.angle)) +
    self.y.scale(@det.sin(form.angle))
  let y = self.k.cross(x)
  let origin = self.o + self.k.scale(form.low)
  let foot = circle_net(origin, x, y, form.radius)
  let head = circle_net(
    origin + self.k.scale(form.tall),
    x,
    y,
    form.radius + form.slope * form.tall,
  )
  let rows : Array[Array[@geom.HPoint]] = []
  let ts = []
  for n in 0..<turns {
    for i in (if n == 0 { 0 } else { 1 })..<9 {
      rows.push([at(foot, i), at(head, i)])
    }
    for i in 0..<4 {
      ts.push(around * (n.to_double() + i.to_double() / 4.0))
    }
  }
  ts.push(around * turns.to_double())
  let frame : @brep.Frame = { origin, x_axis: x, y_axis: y, }
  {
    surface: if cone {
      Cone(
        frame~,
        radius_at_origin=form.radius,
        half_angle=@det.atan(form.slope),
      )
    } else {
      Cylinder(frame~, radius=form.radius)
    },
    nurbs: Some(
      RationalSpline(
        u_knots=spline_knots(ts, 2),
        v_knots=[0.0, 0.0, form.tall, form.tall],
        homogeneous=rows,
      ),
    ),
    domain: ((0.0, around * turns.to_double()), (0.0, form.tall)),
    loops: [uses],
    forward: !self.spec.internal,
    from: Side(segment=0, piece=0),
  }.facing_out()
}

///|
/// A flat face inside a ring.
fn Groover::flat_uses(
  self : Groover,
  surface : @brep.Surface,
  ring : Array[Step],
  ahead : Bool,
) -> Array[DUse] raise DressError {
  let uses : Array[DUse] = []
  for s in ring {
    uses.push({
      edge: s.bit.edge,
      forward: s.forward,
      pcurve: plane_pcurve(surface, at(self.draft.edges, s.bit.edge)),
    })
  }
  if (self.loop_area(uses) > 0.0) == ahead {
    uses
  } else {
    backwards(uses)
  }
}

///|
/// The wall of a flank over some of the stations, its loop the ring.
fn Groover::flank(
  self : Groover,
  up : Bool,
  start : Int32,
  stations : Array[Stations],
  ring : Array[Step],
  piece : Int32,
) -> DFace raise DressError {
  let screw : Screw = {
    o: self.o,
    k: self.k,
    pitch: self.hand * self.spec.lead,
    total: self.total,
  }
  let a = self.start_angle(start)
  let p = self.point(self.spec.crest, a, self.half_at(up, 0.0))
  let q = self.point(self.spec.root, a, self.half_at(up, 1.0))
  let side : Side = {
    knots: [0.0, 0.0, 1.0, 1.0],
    net: [weighted(p, 1.0), weighted(q, 1.0)],
    straight: true,
  }
  let rows : Array[Array[@geom.HPoint]] = []
  let ts = []
  let halves = []
  let mut bound = 0.0
  for i, st in stations {
    let (a, b) = (screw.path(p, st), screw.path(q, st))
    for j in 0..<a.length() {
      if i == 0 || j > 0 {
        let w = st.weight(j)
        rows.push([weighted(a[j], w), weighted(b[j], w)])
      }
    }
    for j, t in st.t {
      if i == 0 || j > 0 {
        ts.push(t)
      }
    }
    halves.append(Array::make(st.t.length() - 1, st.half))
    bound = fmax(bound, screw.wall_bound(side, st))
  }
  // does the wall face into the groove with the turns first?
  let turning = self.y.scale(@det.cos(a)).cross((q - p).scale(1.0)) +
    self.x.scale(-@det.sin(a)).cross(q - p)
  let forward = (turning.dot(self.up) > 0.0) != up
  guard screw.definition(side, at(stations, 0), forward) is Object(definition) else {
    raise Broken("a wall without its definition")
  }
  definition["stations"] = numbers(ts)
  definition["half_angles"] = numbers(halves)
  definition["bound"] = Json::number(bound)
  let uses : Array[DUse] = []
  for s in ring {
    guard s.bit.flank is Some(pcurve) else {
      raise Broken("an edge that isn't on its flank")
    }
    uses.push({ edge: s.bit.edge, forward: s.forward, pcurve, })
  }
  let uses = if self.loop_area(uses) < 0.0 { backwards(uses) } else { uses }
  {
    surface: Sweep(definition=Json::object(definition)),
    nurbs: Some(
      RationalSpline(
        u_knots=spline_knots(ts, 2),
        v_knots=side.knots,
        homogeneous=rows,
      ),
    ),
    domain: ((at(ts, 0), at(ts, ts.length() - 1)), (0.0, 1.0)),
    loops: [uses],
    forward,
    from: Side(segment=if up { 2 } else { 1 }, piece~),
  }.facing_out()
}
