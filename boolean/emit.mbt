// Not a port (see error.mbt), but what it writes follows docs/native-brep.md and the
// original's own results: an edge that is part of an operand's keeps its curve and takes a
// smaller interval; a new line runs from 0 to 1, a new circle or ellipse is a NURBS from 0
// to 1 the intersection takes its interval of, a traced curve is a spline of its own from 0.

///|
/// Where a result's face comes from.
#derive(Eq, @debug.Debug)
pub(all) struct Origin {
  /// The operand faces it holds a part of: which operand (0 or 1) and the face's index
  /// there; the one whose surface it is written on first.
  faces : Array[(Int32, Int32)]
  change : @brep.Change
}

///|
/// A piece of an exact curve restricted to `[a, b]`.
fn restricted(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  a : Double,
  b : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise BooleanError {
  let n = ctrl.length()
  if p == 1 && n == 2 {
    // a line, on past its ends too
    let (k0, k1) = (knots[1], knots[2])
    let at = (t : Double) => {
      let f = (t - k0) / (k1 - k0)
      if f == 0.0 {
        ctrl[0]
      } else if f == 1.0 {
        ctrl[1]
      } else {
        let (x, y) = (ctrl[0], ctrl[1])
        let m = (u : Double, v : Double) => u + (v - u) * f
        { x: m(x.x, y.x), y: m(x.y, y.y), z: m(x.z, y.z), w: m(x.w, y.w), }
      }
    }
    return ([a, a, b, b], [at(a), at(b)])
  }
  if a <= knots[p] && b >= knots[n] {
    return (knots, ctrl)
  }
  @nurbs.restrict_row(p, knots, ctrl, (dmax(a, knots[p]), dmin(b, knots[n]))) catch {
    e => raise Failed("trimming a curve: \{e.to_string()}")
  }
}

///|
/// The NURBS of a conic arc over `turns` quarters from its own x axis, knots 0 to 1.
fn conic_net(
  c : ConicCrv,
  quarters : Int32,
) -> (Array[Double], Array[@geom.HPoint]) {
  let half = 0.7071067811865476
  let knots = [0.0, 0.0, 0.0]
  let ctrl = []
  let dirs = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)]
  let at = (x : Double, y : Double) => {
    along(along(c.o, c.a * x, c.x), c.b * y, c.y)
  }
  for i in 0..<quarters {
    let (a, b) = (dirs[i % 4], dirs[(i + 1) % 4])
    ctrl.push(hom(at(a.0, a.1)))
    let m = at(a.0 + b.0, a.1 + b.1).scale(half)
    ctrl.push(({ x: m.x, y: m.y, z: m.z, w: half, } : @geom.HPoint))
    let k = (i + 1).to_double() / quarters.to_double()
    knots.push(k)
    knots.push(k)
  }
  let e = dirs[quarters % 4]
  ctrl.push(hom(at(e.0, e.1)))
  knots.push(1.0)
  (knots, ctrl)
}

///|
fn vec3_of(h : @geom.HPoint) -> @values.Vec3 {
  h.xyz().scale(1.0 / h.w)
}

///|
/// The tolerance the record says: never finer than the bodies SolidCraft starts from.
fn Work::said(self : Work) -> Double {
  dmax(self.eps, 2.0e-5)
}

///|
/// An arc as the record's edge curve: the curve, its NURBS and the interval.
priv struct Written {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  tolerance : Double
}

///|
/// `t`, or the knot it is all but at: a span of the last bits' width has no direction.
fn snapped(t : Double, knots : Array[Double]) -> Double {
  guard knots.get(0) is Some(a) && knots.get(knots.length() - 1) is Some(b) else {
    return t
  }
  for k in knots {
    if (t - k).abs() <= 1.0e-12 * (b - a) {
      return k
    }
  }
  t
}

///|
/// The knots an edge's record has: its own or its NURBS form's.
fn record_knots(e : @brep.Edge) -> Array[Double] {
  match e.nurbs.unwrap_or(e.curve) {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
    _ => []
  }
}

///|
fn Work::write_arc(self : Work, a : Arc) -> Written raise BooleanError {
  match a.src {
    Piece(k) => {
      let e = self.edges[k]
      let r = e.rec
      let t0 = if a.t0 == e.t0 {
        r.interval.0
      } else {
        snapped(e.record(a.t0), record_knots(r))
      }
      let t1 = if a.t1 == e.t1 {
        r.interval.1
      } else {
        snapped(e.record(a.t1), record_knots(r))
      }
      let interval = (t0, t1)
      if interval == r.interval {
        return {
          curve: r.curve,
          nurbs: r.nurbs,
          interval,
          tolerance: r.tolerance,
        }
      }
      let cut = (c : @brep.Curve) => {
        match c {
          RationalSpline(knots~, homogeneous~) => {
            let (knots, homogeneous) = restricted(
              knots.length() - homogeneous.length() - 1,
              knots,
              homogeneous,
              t0,
              t1,
            )
            @brep.Curve::RationalSpline(knots~, homogeneous~)
          }
          Spline(knots~, points~) => {
            let (knots, ctrl) = restricted(
              knots.length() - points.length() - 1,
              knots,
              points.map(hom),
              t0,
              t1,
            )
            @brep.Curve::Spline(knots~, points=ctrl.map(vec3_of))
          }
          c => c
        }
      }
      match r.nurbs {
        Some(n) =>
          {
            curve: r.curve,
            nurbs: Some(cut(n)),
            interval,
            tolerance: r.tolerance,
          }
        None =>
          {
            curve: cut(r.curve),
            nurbs: None,
            interval,
            tolerance: r.tolerance,
          }
      }
    }
    Cut(s, _, _) | Joined(s, _, _) => {
      let tolerance = self.said()
      match a.crv {
        Line(_, _) =>
          {
            curve: Line(start=a.crv.at(a.t0), end=a.crv.at(a.t1)),
            nurbs: None,
            interval: (0.0, 1.0),
            tolerance,
          }
        Conic(c) => {
          let quarters = if s.closed { 4 } else { 2 }
          let (knots, ctrl) = conic_net(c, quarters)
          let spans = conic_spans(quarters)
          let at = (t : Double) => {
            if t == s.t0 {
              0.0
            } else if t == s.t1 {
              1.0
            } else if t > s.t1 {
              1.0 + spans_param(spans, t - TAU).0
            } else {
              spans_param(spans, t).0
            }
          }
          let interval = (snapped(at(a.t0), knots), snapped(at(a.t1), knots))
          let (knots, homogeneous) = restricted(
            2,
            knots,
            ctrl,
            interval.0,
            interval.1,
          )
          let frame : @brep.Frame = { origin: c.o, x_axis: c.x, y_axis: c.y, }
          {
            curve: if c.a == c.b {
              Circle(frame~, radius=c.a)
            } else {
              Ellipse(frame~, radii=(c.a, c.b))
            },
            nurbs: Some(RationalSpline(knots~, homogeneous~)),
            interval,
            tolerance,
          }
        }
        Spline(c) => {
          let (knots, ctrl) = restricted(
            c.p,
            c.knots,
            c.ctrl,
            snapped(a.t0, c.knots),
            snapped(a.t1, c.knots),
          )
          let t0 = knots[c.p]
          let knots = knots.map(k => k - t0)
          let interval = (0.0, knots[knots.length() - 1])
          {
            curve: if c.rational {
              RationalSpline(knots~, homogeneous=ctrl)
            } else {
              Spline(knots~, points=ctrl.map(vec3_of))
            },
            nurbs: None,
            interval,
            tolerance,
          }
        }
      }
    }
  }
}

///|
fn conic_spans(quarters : Int32) -> Array[ArcSpan] {
  let n = quarters.to_double()
  Array::makei(quarters, i => {
    k0: i.to_double() / n,
    k1: (i + 1).to_double() / n,
    th0: FRAC_PI_2 * i.to_double(),
    al: 0.25 * PI,
    c: 1.0,
    dir: 1.0,
  })
}

///|
/// The written curve in the engine's own form, by its own parameter.
fn Written::read(self : Written) -> Crv raise BooleanError {
  let c = match self.nurbs {
    Some(n) => n
    None => self.curve
  }
  let spline = (s : SplineCrv?) => {
    match s {
      Some(s) => Crv::Spline(s)
      None => raise Failed("an edge's curve isn't a spline that can be read")
    }
  }
  match c {
    Line(start~, end~) => Line(start, end - start)
    Spline(knots~, points~) =>
      spline(SplineCrv::new(knots, points.map(hom), false))
    RationalSpline(knots~, homogeneous~) =>
      spline(SplineCrv::new(knots, homogeneous, true))
    Circle(frame=f, radius=a) =>
      Conic({ o: f.origin, x: f.x_axis, y: f.y_axis, a, b: a, })
    Ellipse(frame=f, radii~) =>
      Conic({ o: f.origin, x: f.x_axis, y: f.y_axis, a: radii.0, b: radii.1, })
    SurfaceIntersection(leader=Spline(knots~, points~), ..) =>
      spline(SplineCrv::new(knots, points.map(hom), false))
    _ => raise NotCovered("an edge whose curve can't be put on a new face")
  }
}

///|
/// Whether a sheet in a flat net's plane passes none of the net's ends.
fn Work::sheet_on(self : Work, s : Sheet, w : Net) -> Bool {
  s.loops
  .iter()
  .all(l => {
    l
    .iter()
    .all(h => {
      let c = self.arcs[h.arc]
      c.crv
      .stations(c.t0, c.t1, 8)
      .iter()
      .all(t => w.past(c.crv.at(t)) <= 10.0 * self.eps)
    })
  })
}

///|
/// The face with a net all over its ball or ring, for a sheet of more faces than one of which
/// each may come with a net of its own part only. `None` where its own net will do.
fn Work::widened(self : Work, s : Sheet) -> Fac? {
  let f = self.faces[s.face]
  if s.members.length() > 1 &&
    f.map is Direct(_) &&
    f.srf is Plane(o~, x~, y~, n~) {
    // a flat net ends where its face did: the net of another of the faces, if one holds them
    // all, else their plane
    for m in s.members {
      let g = self.faces[m]
      if g.map is Direct(w) &&
        g.srf is Plane(n=k, ..) &&
        k.dot(n) > 0.0 &&
        self.sheet_on(s, w) {
        return if m == s.face {
          None
        } else {
          Some({ ..f, rec: g.rec, map: g.map, loops: [], })
        }
      }
    }
    let rec = {
      ..f.rec,
      surface: @brep.Surface::Plane(origin=o, u_axis=x, v_axis=y),
      nurbs: None,
      domain: ((0.0, 0.0), (0.0, 0.0)),
    }
    return Some({ ..f, rec, map: Flat(o, x, y), loops: [], })
  }
  guard s.members.length() > 1 &&
    f.map is Ball(_, ..) &&
    f.rec.surface is (Sphere(_, ..) | BallPatch(_, ..) | Torus(_, ..)) else {
    return None
  }
  let (a, big, r) = match f.srf {
    Sphere(a, r~) => (a, 0.0, r)
    Torus(a, big~, r~) => (a, big, r)
    _ => return None
  }
  let round = f.srf is Torus(_, ..)
  // where the sheet's boundary lies
  let (lo, hi) = ([inf, inf], [-inf, -inf])
  for l in s.loops {
    let angles = self.loop_angles(f, l)
    for k, h in l {
      let c = self.arcs[h.arc]
      let tm = 0.5 * (c.t0 + c.t1)
      for t in c.crv.stations(c.t0, c.t1, 24) {
        let q = f.srf.angles_of(chart_at(f.srf, c.crv, t, angles[k], tm))
        lo[0] = dmin(lo[0], q.x)
        hi[0] = dmax(hi[0], q.x)
        lo[1] = dmin(lo[1], q.y)
        hi[1] = dmax(hi[1], q.y)
      }
    }
  }
  // a whole turn that holds it: the net's own, else one with room at both ends
  let turn = (i : Int32, own : (Double, Double)) => {
    let wide = hi[i] - lo[i]
    if own.1 - own.0 > TAU - 1.0e-9 &&
      lo[i] > own.0 - 1.0e-6 &&
      hi[i] < own.1 + 1.0e-6 {
      Some(own.0)
    } else if wide > TAU - 1.0e-6 && wide < TAU + 1.0e-6 {
      Some(lo[i])
    } else if wide > -1.0 && wide < TAU - 0.1 {
      Some(lo[i] - 0.5 * (TAU - wide))
    } else {
      None
    }
  }
  let (own, up) = f.map.angles()
  guard turn(0, own) is Some(from) else { return None }
  if from == own.0 &&
    own.1 - own.0 > TAU - 1.0e-9 &&
    up.1 - up.0 > (if round { TAU } else { PI }) - 1.0e-9 {
    return None
  }
  let below = if round {
    guard turn(1, up) is Some(x) else { return None }
    x
  } else {
    -FRAC_PI_2
  }
  let quarters = if round { 4 } else { 2 }
  // the control points of quarter turns from an angle on, homogeneous
  let arc = (at : Double, n : Int32) => {
    Array::makei(2 * n + 1, i => {
      let (s, c) = @det.sin_cos(at + i.to_double() * 0.25 * PI)
      (c, s, if i % 2 == 0 { 1.0 } else { 0.5.sqrt() })
    })
  }
  let knots = (n : Int32) => {
    Array::makei(2 * n + 4, i => {
      let k = clamp(((i - 1) / 2).to_double(), 0.0, n.to_double())
      k / n.to_double()
    })
  }
  let (lon, lat) = (arc(from, 4), arc(below, quarters))
  let point = (p : (Double, Double, Double), q : (Double, Double, Double)) => {
    // (p.0/p.2, p.1/p.2) round the axis, out by big + r q.0/q.2
    let w = p.2 * q.2
    let out = big * q.2 + r * q.0
    let v = along(
      along(a.x.scale(p.0 * out), p.1 * out, a.y),
      p.2 * r * q.1,
      a.z,
    )
    let v = along(v, w, a.o)
    ({ x: v.x, y: v.y, z: v.z, w, } : @geom.HPoint)
  }
  let first = f.sign > 0.0
  let net : @brep.Surface = if first {
    RationalSpline(
      u_knots=knots(4),
      v_knots=knots(quarters),
      homogeneous=lon.map(p => lat.map(q => point(p, q))),
    )
  } else {
    RationalSpline(
      u_knots=knots(quarters),
      v_knots=knots(4),
      homogeneous=lat.map(q => lon.map(p => point(p, q))),
    )
  }
  let rec = { ..f.rec, nurbs: Some(net), }
  let read = if round { tube(net_of(rec), a, big, r) } else { ball(rec, a, r) }
  guard read is Some((Ball(first~, spans~, lat~), sign)) && sign == f.sign else {
    return None
  }
  // (read back, a net's angles start within half a turn of nought)
  let onto = (spans : Array[ArcSpan], at : Double) => {
    let by = TAU * ((at - spans_range(spans).0) / TAU).round()
    spans.map(s => { ..s, th0: s.th0 + by, })
  }
  let map = FaceMap::Ball(first~, spans=onto(spans, from), lat=onto(lat, below))
  Some({ ..f, rec, map, loops: [], })
}

///|
/// How far a parameter-space curve may leave the edge's curve on the surface.
const ON_FACE : Double = 1.0e-7

///|
/// The written curve in the parameters of `f`, its angles near `angle` at the middle.
fn Fac::pcurve(
  self : Fac,
  w : Written,
  angle : @values.Vec2,
) -> @brep.Curve2 raise BooleanError {
  let (t0, t1) = w.interval
  let crv = w.read()
  if self.map is Flat(o, du, dv) {
    // the affine image of the curve's own net
    let (a, b, c) = (du.dot(du), du.dot(dv), dv.dot(dv))
    let det = a * c - b * b
    let flat = (h : @geom.HPoint) => {
      let v = along(h.xyz(), -h.w, o)
      let (e, f) = (v.dot(du), v.dot(dv))
      @values.vec3((e * c - f * b) / det, (f * a - e * b) / det, h.w)
    }
    return match crv {
      Line(_, _) => {
        let (p, q) = (flat(hom(crv.at(t0))), flat(hom(crv.at(t1))))
        Spline(knots=[t0, t0, t1, t1], points=[
          { x: p.x, y: p.y, },
          { x: q.x, y: q.y, },
        ])
      }
      Spline(s) =>
        if s.rational {
          RationalSpline(knots=s.knots, homogeneous=s.ctrl.map(flat))
        } else {
          Spline(
            knots=s.knots,
            points=s.ctrl.map(h => {
              let p = flat(h)
              ({ x: p.x, y: p.y, } : @values.Vec2)
            }),
          )
        }
      Conic(_) => self.fitted(crv, t0, t1, angle)
    }
  }
  self.fitted(crv, t0, t1, angle)
}

///|
/// A parameter-space curve through points of the curve, straight where that is exact, else
/// a cubic Hermite spline fine enough.
fn Fac::fitted(
  self : Fac,
  crv : Crv,
  t0 : Double,
  t1 : Double,
  angle : @values.Vec2,
) -> @brep.Curve2 {
  let tm = 0.5 * (t0 + t1)
  // (a flat net's parameters are still its own)
  let srf = match self.map {
    Direct(w) => Srf::Net(w)
    _ => self.srf
  }
  // an end on the seam of a net stays on the side the curve comes from
  let held = match self.map {
    Direct(w) => (th : @values.Vec2) => w.held(th, angle)
    _ => th => th
  }
  let at = (t : Double, near : @values.Vec2) => {
    let q = chart_at(srf, crv, t, near, tm)
    let th = srf.angles_of(q)
    let (p, d, _) = crv.ders(t)
    let (uv, dd) = self.map.param(srf, p, held(th), d)
    if srf.axis() is Some(a) && !(a.turn(p) is Some((rho, _)) && rho > 1.0e-6) {
      // on an axis the angle's rate comes from a step off it
      let step = 1.0e-4 * (tm - t)
      let next = srf.angles_of(chart_at(srf, crv, t + step, th, tm))
      let (p, d, _) = crv.ders(t + step)
      let (uw, _) = self.map.param(srf, p, next, d)
      return (uv, (uw - uv).scale(1.0 / step), th)
    }
    (uv, dd, th)
  }
  // the size of a parameter step, to weigh errors
  let size = dmax(self.box.diagonal(), 1.0e-3)
  let weigh = {
    let (a, b) = (self.rec.domain.0, self.rec.domain.1)
    (size / dmax(a.1 - a.0, 1.0e-300), size / dmax(b.1 - b.0, 1.0e-300))
  }
  let off = (p : @values.Vec2, q : @values.Vec2) => {
    dmax((p.x - q.x).abs() * weigh.0, (p.y - q.y).abs() * weigh.1)
  }
  // out from the middle, so that the angle runs on
  let st = near_axis(srf, crv, crv.stations(t0, t1, 24))
  let nodes = st.map(t => {
    (t, @values.vec2_zero, @values.vec2_zero, @values.vec2_zero)
  })
  let mut near = angle
  let mut c = st.length() - 1
  for j, t in st {
    if t >= tm {
      c = j
      break
    }
  }
  for j in c..<st.length() {
    let (uv, d, th) = at(st[j], near)
    nodes[j] = (st[j], uv, d, th)
    near = th
  }
  near = nodes[c].3
  for j in 0..<c {
    let j = c - 1 - j
    let (uv, d, th) = at(st[j], near)
    nodes[j] = (st[j], uv, d, th)
    near = th
  }
  let nodes = match self.map {
    Direct(w) => at_kinks(w.kinks, nodes, at)
    Fan(w, first~, ..) =>
      at_kinks(if first { (w.kinks, []) } else { ([], w.kinks) }, nodes, at)
    _ => nodes
  }
  let last = nodes[nodes.length() - 1]
  let lerp = (p : @values.Vec2, q : @values.Vec2, f : Double) => {
    p + (q - p).scale(f)
  }
  let mut straight = true
  for f in [0.25, 0.5, 0.75, 0.1] {
    let (uv, _, _) = at(
      t0 + (t1 - t0) * f,
      // the node nearest
      {
        let mut th = angle
        let mut least = inf
        for n in nodes {
          let d = (n.0 - (t0 + (t1 - t0) * f)).abs()
          if d < least {
            least = d
            th = n.3
          }
        }
        th
      },
    )
    if off(uv, lerp(nodes[0].1, last.1, f)) > 1.0e-10 * (1.0 + size) {
      straight = false
      break
    }
  }
  if straight {
    return Spline(knots=[t0, t0, t1, t1], points=[nodes[0].1, last.1])
  }
  let knots = [t0]
  let points = [nodes[0].1]
  letrec span = (
    a : (Double, @values.Vec2, @values.Vec2, @values.Vec2),
    b : (Double, @values.Vec2, @values.Vec2, @values.Vec2),
    depth : Int32,
  ) => {
    let h = b.0 - a.0
    if h == 0.0 {
      // the two sides of a kink
      return
    }
    let c1 = a.1 + a.2.scale(h / 3.0)
    let c2 = b.1 - b.2.scale(h / 3.0)
    let mut worst = 0.0
    for f in [0.5, 0.25, 0.75] {
      let g = 1.0 - f
      let p = a.1.scale(g * g * g) +
        c1.scale(3.0 * g * g * f) +
        c2.scale(3.0 * g * f * f) +
        b.1.scale(f * f * f)
      let (uv, _, _) = at(a.0 + h * f, lerp(a.3, b.3, f))
      worst = dmax(off(p, uv), worst)
    }
    if worst > ON_FACE && depth < 12 {
      let t = a.0 + 0.5 * h
      let (uv, d, th) = at(t, lerp(a.3, b.3, 0.5))
      span(a, (t, uv, d, th), depth + 1)
      span((t, uv, d, th), b, depth + 1)
    } else {
      for _ in 0..<3 {
        knots.push(a.0)
      }
      points.push(c1)
      points.push(c2)
      points.push(b.1)
    }
  }
  for i in 1..<nodes.length() {
    span(nodes[i - 1], nodes[i], 0)
  }
  for _ in 0..<4 {
    knots.push(t1)
  }
  Spline(knots~, points~)
}

///|
/// Nodes of a parameter curve with two more, one for each side, where it crosses a line over
/// which the net's speed jumps.
fn at_kinks(
  kinks : (Array[Double], Array[Double]),
  nodes : Array[(Double, @values.Vec2, @values.Vec2, @values.Vec2)],
  at : (Double, @values.Vec2) -> (@values.Vec2, @values.Vec2, @values.Vec2),
) -> Array[(Double, @values.Vec2, @values.Vec2, @values.Vec2)] {
  if kinks.0.is_empty() && kinks.1.is_empty() {
    return nodes
  }
  let (first, last) = (nodes[0].0, nodes[nodes.length() - 1].0)
  let side = 1.0e-7 * (last - first)
  let sided = (t : Double, th : @values.Vec2) => {
    let (uv, _, th) = at(t, th)
    let (_, d, _) = at(dmax(t - side, first), th)
    let (_, e, _) = at(dmin(t + side, last), th)
    ((t, uv, d, th), (t, uv, e, th))
  }
  let out = []
  for i, b in nodes {
    if i > 0 {
      let a = nodes[i - 1]
      let ts = []
      for way in [(kinks.0, true), (kinks.1, false)] {
        let of = (q : @values.Vec2) => if way.1 { q.x } else { q.y }
        for k in way.0 {
          let (x, y) = (of(a.1) - k, of(b.1) - k)
          if x.abs() > 1.0e-9 && y.abs() > 1.0e-9 && (x > 0.0) != (y > 0.0) {
            let mut lo = a.0
            let mut hi = b.0
            for _ in 0..<60 {
              let m = 0.5 * (lo + hi)
              let f = (m - a.0) / (b.0 - a.0)
              let (uv, _, _) = at(m, a.3 + (b.3 - a.3).scale(f))
              if (of(uv) - k > 0.0) == (x > 0.0) {
                lo = m
              } else {
                hi = m
              }
            }
            ts.push(0.5 * (lo + hi))
          }
        }
      }
      ts.sort()
      for t in ts {
        let f = (t - a.0) / (b.0 - a.0)
        let (l, r) = sided(t, a.3 + (b.3 - a.3).scale(f))
        out.push(l)
        out.push(r)
      }
    }
    let on = kinks.0.any(k => (b.1.x - k).abs() <= 1.0e-9) ||
      kinks.1.any(k => (b.1.y - k).abs() <= 1.0e-9)
    if on {
      let (l, r) = sided(b.0, b.3)
      if i > 0 {
        out.push(l)
      }
      if i + 1 < nodes.length() {
        out.push(r)
      }
    } else {
      out.push(b)
    }
  }
  out
}

///|
/// An operand's own curve on the face for a piece of its edge.
fn Work::own_pcurve(
  self : Work,
  f : Fac,
  face : Int32,
  a : Arc,
  h : Half,
  interval : (Double, Double),
) -> @brep.Curve2? raise BooleanError {
  guard a.src is Piece(k) else { return None }
  let e = self.edges[k]
  if !e.faces.contains(face) {
    return None
  }
  for l in f.loops {
    for u in l {
      if u.edge == k && u.forward == h.forward {
        guard f.rec.loops[u.loop_] is Edges(edges~) else { continue }
        let c = edges[u.position].pcurve
        if interval == e.rec.interval {
          return Some(c)
        }
        let flat = match c {
          Spline(knots~, points~) => points.length() == 2 && knots.length() == 4
          RationalSpline(..) => false
        }
        if !flat &&
          (interval.0 < e.rec.interval.0 || interval.1 > e.rec.interval.1) {
          return None
        }
        return Some(
          match c {
            Spline(knots~, points~) => {
              let (knots, ctrl) = restricted(
                knots.length() - points.length() - 1,
                knots,
                points.map(p => flat_point(p.x, p.y, 1.0)),
                interval.0,
                interval.1,
              )
              Spline(knots~, points=ctrl.map(h => { x: h.x, y: h.y, }))
            }
            RationalSpline(knots~, homogeneous~) => {
              let (knots, ctrl) = restricted(
                knots.length() - homogeneous.length() - 1,
                knots,
                homogeneous.map(p => flat_point(p.x, p.y, p.z)),
                interval.0,
                interval.1,
              )
              RationalSpline(
                knots~,
                homogeneous=ctrl.map(h => @values.vec3(h.x, h.y, h.w)),
              )
            }
          },
        )
      }
    }
  }
  None
}

///|
/// The chart angles at the middle of each half arc of a loop.
fn Work::loop_angles(
  self : Work,
  f : Fac,
  l : Array[Half],
) -> Array[@values.Vec2] {
  if !f.srf.turns() {
    return l.map(_ => @values.vec2_zero)
  }
  let out = l.map(h => h.angle)
  if !out.iter().any(a => a.x.is_nan()) {
    return out
  }
  for s in self.loop_chart(f, l) {
    let a = self.arcs[l[s.on].arc]
    let tm = 0.5 * (a.t0 + a.t1)
    if out[s.on].x.is_nan() && (s.ta - tm) * (s.tb - tm) <= 0.0 {
      let x = (s.a + s.b).scale(0.5)
      out[s.on] = f.srf.angles_of(
        chart_at(f.srf, a.crv, tm, f.srf.angles_of(x), a.t1),
      )
    }
  }
  out
}

///|
/// The box of a parameter-space curve's control points.
fn grow(b : Array[Double], c : @brep.Curve2) -> Unit {
  let add = (x : Double, y : Double) => {
    b[0] = dmin(x, b[0])
    b[1] = dmax(x, b[1])
    b[2] = dmin(y, b[2])
    b[3] = dmax(y, b[3])
  }
  match c {
    Spline(points~, ..) =>
      for p in points {
        add(p.x, p.y)
      }
    RationalSpline(homogeneous~, ..) =>
      for h in homogeneous {
        add(h.x / h.z, h.y / h.z)
      }
  }
}

///|
/// A face's record with new loops. `box` is what they cover in its parameters.
fn Work::write_face(
  self : Work,
  f : Fac,
  s : Sheet,
  loops : Array[@brep.Loop],
  box : Array[Double],
) -> @brep.Face {
  let r = f.rec
  if s.whole {
    return { ..r, loops, }
  }
  match f.map {
    Flat(o, du, dv) => {
      let ((u0, u1), (v0, v1)) = r.domain
      let b = [u0, u1, v0, v1]
      for m in s.members {
        if m == s.face {
          continue
        }
        // the domain of a face it took in
        let g = self.faces[m]
        guard g.map is Flat(p, eu, ev) else { continue }
        let ((a0, a1), (b0, b1)) = g.rec.domain
        for c in [(a0, b0), (a1, b0), (a0, b1), (a1, b1)] {
          let q = along(along(p, c.0, eu), c.1, ev) - o
          let (x, y, z) = (du.dot(du), du.dot(dv), dv.dot(dv))
          let (e, h) = (q.dot(du), q.dot(dv))
          let det = x * z - y * y
          let (u, v) = ((e * z - h * y) / det, (h * x - e * y) / det)
          b[0] = dmin(u, b[0])
          b[1] = dmax(u, b[1])
          b[2] = dmin(v, b[2])
          b[3] = dmax(v, b[3])
        }
      }
      for i in 0..<2 {
        b[2 * i] = dmin(box[2 * i], b[2 * i])
        b[2 * i + 1] = dmax(box[2 * i + 1], b[2 * i + 1])
      }
      { ..r, domain: ((b[0], b[1]), (b[2], b[3])), loops, }
    }
    Turned(first~, v0~, v1~, ..) => {
      let (lo, hi) = if first { (box[2], box[3]) } else { (box[0], box[1]) }
      let nurbs = if lo < v0 - 1.0e-9 || hi > v1 + 1.0e-9 {
        stretched(r.nurbs, first, v0, v1, dmin(lo, v0), dmax(hi, v1))
      } else {
        r.nurbs
      }
      let (lo, hi) = if nurbs == r.nurbs {
        (dmax(lo, v0), dmin(hi, v1))
      } else {
        (lo, hi)
      }
      let along_turn = (a : Double, b : Double) => {
        let k = match r.nurbs {
          Some(RationalSpline(u_knots~, v_knots~, ..)) =>
            if first {
              u_knots
            } else {
              v_knots
            }
          _ => return (a, b)
        }
        (dmax(a, k[0]), dmin(b, k[k.length() - 1]))
      }
      let domain = if first {
        (along_turn(box[0], box[1]), (lo, hi))
      } else {
        ((lo, hi), along_turn(box[2], box[3]))
      }
      { ..r, nurbs, domain, loops, }
    }
    Ruled(w, first~, v0~, v1~, ..) => {
      let (lo, hi) = if first { (box[2], box[3]) } else { (box[0], box[1]) }
      let (a, b) = if first { (box[0], box[1]) } else { (box[2], box[3]) }
      let on = (dmax(a, w.lo), dmin(b, w.hi))
      if lo < v0 - 1.0e-9 || hi > v1 + 1.0e-9 {
        let (lo, hi) = (dmin(lo, v0), dmax(hi, v1))
        let domain = if first { (on, (lo, hi)) } else { ((lo, hi), on) }
        let run = (s : @brep.Surface?) => stretched(s, first, v0, v1, lo, hi)
        return match r.nurbs {
          Some(_) => { ..r, nurbs: run(r.nurbs), domain, loops, }
          None =>
            {
              ..r,
              surface: run(Some(r.surface)).unwrap_or(r.surface),
              domain,
              loops,
            }
        }
      }
      let up = (dmax(lo, v0), dmin(hi, v1))
      { ..r, domain: if first { (on, up) } else { (up, on) }, loops, }
    }
    _ => {
      // (joined to others, the face may reach past what it was, over all of its net)
      let ((u0, u1), (v0, v1)) = if s.members.length() > 1 &&
        net_data(r) is Some((uk, vk, _)) &&
        uk is [ulo, .., uhi] &&
        vk is [vlo, .., vhi] {
        ((ulo, uhi), (vlo, vhi))
      } else {
        r.domain
      }
      {
        ..r,
        domain: (
          (dmax(box[0], u0), dmin(box[1], u1)),
          (dmax(box[2], v0), dmin(box[3], v1)),
        ),
        loops,
      }
    }
  }
}

///|
/// A cylinder's, cone's or swept curve's net run on along its straight direction to the range `[lo, hi]`.
fn stretched(
  s : @brep.Surface?,
  first : Bool,
  v0 : Double,
  v1 : Double,
  lo : Double,
  hi : Double,
) -> @brep.Surface? {
  if s is Some(Spline(u_knots~, v_knots~, points~)) {
    let net = @brep.Surface::RationalSpline(
      u_knots~,
      v_knots~,
      homogeneous=points.map(row => row.map(hom)),
    )
    return match stretched(Some(net), first, v0, v1, lo, hi) {
      Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) =>
        Some(
          Spline(
            u_knots~,
            v_knots~,
            points=homogeneous.map(row => row.map(vec3_of)),
          ),
        )
      s => s
    }
  }
  guard s is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) else {
    return s
  }
  let mix = (a : @geom.HPoint, b : @geom.HPoint, t : Double) => {
    let f = (t - v0) / (v1 - v0)
    let m = (x : Double, y : Double) => {
      if f == 0.0 {
        x
      } else if f == 1.0 {
        y
      } else {
        x + (y - x) * f
      }
    }
    (
      { x: m(a.x, b.x), y: m(a.y, b.y), z: m(a.z, b.z), w: m(a.w, b.w), } :
      @geom.HPoint)
  }
  let knots = [lo, lo, hi, hi]
  if first {
    Some(
      RationalSpline(
        u_knots~,
        v_knots=knots,
        homogeneous=homogeneous.map(row => {
          match row {
            [a, b] => [mix(a, b, lo), mix(a, b, hi)]
            _ => row
          }
        }),
      ),
    )
  } else {
    guard homogeneous is [r0, r1] else { return s }
    let row = (t : Double) => {
      Array::makei(r0.length().min(r1.length()), i => mix(r0[i], r1[i], t))
    }
    Some(
      RationalSpline(u_knots=knots, v_knots~, homogeneous=[row(lo), row(hi)]),
    )
  }
}

///|
/// Writes the shells as a record in the canonical order, with each face's origin.
fn Work::emit(
  self : Work,
  hulls : Array[Hull],
  top : Array[Int32],
  op : Op,
) -> (@brep.Brep, Array[Origin]) raise BooleanError {
  // regions, and the shells in the order they first appear
  let order : Array[Int32] = []
  let number : Map[Int32, Int32] = Map([])
  let regions : Array[Array[Int32]] = [top]
  let voids = [false]
  let see = (i : Int32) => {
    if !number.contains(i) {
      number[i] = order.length()
      order.push(i)
    }
  }
  letrec visit = (i : Int32, void_ : Bool) => {
    let list = [i]
    for j in hulls[i].inner {
      list.push(j)
    }
    regions.push(list)
    voids.push(void_)
    for j in hulls[i].inner {
      visit(j, !void_)
    }
  }
  for i in top {
    visit(i, false)
  }
  for r in regions {
    for i in r {
      see(i)
    }
  }
  // (the kernel makes anew the lumps a join has added to: they come after those it left as
  // they were, though not their faces. Which of two that touch stays in the body goes by it.)
  let joined = (i : Int32) => {
    let from = [false, false]
    for j in [i, ..hulls[i].inner] {
      for s in hulls[j].sheets {
        for f in s.members {
          from[self.faces[f].op] = true
        }
      }
    }
    from[0] && from[1]
  }
  if op is Union && top.length() > 1 {
    let late = top.map(joined)
    regions.truncate(1)
    voids.truncate(1)
    for turn in [false, true] {
      for k, i in top {
        if late[k] == turn {
          visit(i, false)
        }
      }
    }
  }
  let faces = []
  let origins = []
  let shells = []
  let edges : Array[@brep.Edge] = []
  let edge_uses : Array[Array[@brep.EdgeUseRef]] = []
  let verts : Array[@brep.Vertex] = []
  let vert_at : Map[(Int32, Int32), Int32] = Map([])
  let pending = []
  let written : Map[Int32, Written] = Map([])
  for si, i in order {
    let used = []
    // an edge's copy is one only within its shell
    let edge_at : Map[(Int32, Int32), Int32] = Map([])
    for s in hulls[i].sheets {
      let fi = faces.length()
      used.push(({ face: fi, forward: s.forward, } : @brep.OrientedFace))
      let f = if s.whole {
        self.faces[s.face]
      } else {
        self.widened(s).unwrap_or(self.faces[s.face])
      }
      let loops = []
      let box = [inf, -inf, inf, -inf]
      for li, l in s.loops {
        let n = l.length()
        let ids = Array::make(n, 0)
        for k in 0..<n {
          let k = if s.forward { k } else { n - 1 - k }
          let h = l[k]
          let key = (h.arc, h.copy)
          let id = match edge_at.get(key) {
            Some(id) => id
            None => {
              let id = pending.length()
              edge_at[key] = id
              pending.push((h.arc, si))
              edge_uses.push([])
              id
            }
          }
          ids[k] = id
          edge_uses[id].push({
            face: fi,
            loop_: li,
            position: k,
            upper: !h.forward,
          })
        }
        let angles = self.loop_angles(f, l)
        let out = []
        for k, h in l {
          let a = self.arcs[h.arc]
          let w = match written.get(h.arc) {
            Some(w) => w
            None => {
              let w = self.write_arc(a)
              written[h.arc] = w
              w
            }
          }
          let pcurve = match self.own_pcurve(f, s.face, a, h, w.interval) {
            Some(c) => c
            None =>
              if f.srf is Other(name) {
                raise NotCovered("a new edge on a \{name} face")
              } else {
                f.pcurve(w, angles[k])
              }
          }
          grow(box, pcurve)
          out.push(
            ({ edge: ids[k], forward: h.forward, pcurve, } : @brep.OrientedEdge),
          )
        }
        if !s.whole && !(f.srf is Other(_)) {
          self.check_loop(f, l, out, written)
        }
        loops.push(@brep.Loop::Edges(edges=out))
      }
      if s.whole {
        // (a pole's loop stays)
        for l in f.rec.loops {
          if l is Vertex(_) {
            raise NotCovered("a face with a pole loop")
          }
        }
      }
      faces.push(self.write_face(f, s, loops, box))
      let from = s.members.map(m => (self.faces[m].op, self.faces[m].idx))
      origins.push({
        faces: from,
        change: if from.length() > 1 {
          Merged
        } else if s.whole {
          Kept
        } else {
          Modified
        },
      })
    }
    shells.push(@brep.Shell::Faces(faces=used, wires=[]))
  }
  for id, e in pending {
    let (arc, shell) = e
    let a = self.arcs[arc]
    guard written.get(arc) is Some(w) else { continue }
    let vertex = (v : Int32) => {
      match vert_at.get((v, shell)) {
        Some(i) => i
        None => {
          let i = verts.length()
          verts.push({ point: self.verts[v], tolerance: self.said(), })
          vert_at[(v, shell)] = i
          i
        }
      }
    }
    let v0 = vertex(a.v0)
    let v1 = vertex(a.v1)
    for end in [(a.t0, a.v0), (a.t1, a.v1)] {
      let p = self.verts[end.1]
      if !(a.crv.at(end.0).dist(p) <= 2.0 * self.eps) {
        raise Ambiguous(
          "an edge ends \{a.crv.at(end.0).dist(p)} from its vertex \{show_point(p)}",
        )
      }
    }
    edges.push({
      curve: w.curve,
      nurbs: w.nurbs,
      interval: w.interval,
      vertices: (v0, v1),
      tolerance: w.tolerance,
      uses: edge_uses[id],
    })
  }
  let number = (i : Int32) => number.get_or_default(i, 0)
  let b : @brep.Brep = {
    version: @brep.VERSION,
    tolerance: self.said(),
    regions: Array::makei(regions.length(), i => {
      shells: regions[i].map(number),
      void_: voids[i],
    }),
    shells,
    faces,
    edges,
    vertices: verts,
  }
  // a face cut in several parts
  let count : Map[(Int32, Int32), Int32] = Map([])
  for o in origins {
    for f in o.faces {
      count[f] = count.get_or_default(f, 0) + 1
    }
  }
  let origins = origins.map(o => {
    if o.faces.length() == 1 && count.get_or_default(o.faces[0], 0) > 1 {
      { ..o, change: @brep.Change::Split, }
    } else {
      o
    }
  })
  b.validate_built() catch {
    e => raise Failed(e.to_string())
  }
  (b, origins)
}
