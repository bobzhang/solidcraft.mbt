// A sheet rolled as a cone: where the points of its flat, a sector about the cone's apex, lie in
// space. Ported from `Flatten::Cone` of crates/feature-sheet-metal/src/flat/chart.rs and `embed`
// of its fold.rs.

///|
/// A conical face: `inward` when its material lies toward the axis, which runs from the apex the
/// way the cone opens.
priv struct Horn {
  apex : @values.Vec3
  axis : @values.Vec3
  half : Double
  inward : Bool
}

///|
/// A point of the face in its chart: its distance from the apex, and the angle round the axis, the
/// material on the side `u x v` points to.
fn Horn::params(self : Horn, p : @values.Vec3) -> @values.Vec2 {
  let (e1, e2) = round_axes(self.axis)
  let w = p - self.apex
  let turn = @det.atan2(w.dot(e2), w.dot(e1))
  v2(w.len(), if self.inward { turn } else { -turn })
}

///|
fn Horn::out(self : Horn, p : @values.Vec3) -> @values.Vec3 {
  let off = p - self.apex
  let c = (off - self.axis.scale(off.dot(self.axis)))
    .normalized()
    .unwrap_or(self.axis)
  let (sin, cos) = @det.sin_cos(self.half)
  let n = c.scale(cos) - self.axis.scale(sin)
  if self.inward {
    n
  } else {
    -n
  }
}

///|
/// How far a point lies off the cone the face is on.
fn Horn::off(self : Horn, p : @values.Vec3) -> Double {
  let w = p - self.apex
  let z = w.dot(self.axis)
  let r = (w - self.axis.scale(z)).len()
  let (sin, cos) = @det.sin_cos(self.half)
  if r * sin + z * cos > 0.0 {
    (r * cos - z * sin).abs()
  } else {
    w.len()
  }
}

///|
/// How a rolled cone's flat lies on it: the flat point `(rho, angle)` about the apex is `rho - shift`
/// from the source cone's apex, `angle / sin` round its axis.
priv struct Funnel {
  /// From the flat to the chart about the apex.
  back : @geom.Rigid2
  /// The apex, the two directions its angle is measured from, and the axis.
  place : @geom.Rigid3
  sin : Double
  cos : Double
  /// 1 where the material lies toward the axis, else -1.
  side : Double
  shift : Double
  /// The angles round the axis the sheet lies between: the least and how far on.
  from : Double
  sweep : Double
}

///|
fn Funnel::of(
  rule : Rule,
  horn : Horn,
  from : Double,
  sweep : Double,
) -> Funnel {
  let (e1, e2) = round_axes(horn.axis)
  let (sin, cos) = @det.sin_cos(horn.half)
  let t = rule.thickness
  let deep = if horn.inward { -(1.0 - ROLL_K) * t } else { ROLL_K * t }
  {
    back: @geom.rigid2_identity,
    place: { x: e1, y: e2, z: horn.axis, shift: horn.apex, },
    sin,
    cos,
    side: if horn.inward {
      1.0
    } else {
      -1.0
    },
    shift: deep * cos / sin,
    from,
    sweep,
  }
}

///|
/// The flat point of a distance from the apex and an angle round the axis on the sheet's surface.
fn Funnel::flat(self : Funnel, p : @values.Vec2) -> @values.Vec2 {
  let (sin, cos) = @det.sin_cos(p.y * self.sin)
  v2(cos, sin).scale(p.x + self.shift)
}

///|
/// A flat point's distance from the apex, and its angle round the axis past the sheet's least.
fn Funnel::polar(self : Funnel, p : @values.Vec2) -> (Double, Double) {
  let q = self.back.point(p)
  let y = @det.atan2(q.y, q.x) / self.sin
  let turn = TAU / self.sin
  let mid = self.from + self.sweep / 2.0
  let y = y + ((mid - y) / turn).round() * turn
  let phi = y - self.from
  let phi = if phi.abs() <= 1.0e-8 {
    0.0
  } else if (phi - self.sweep).abs() <= 1.0e-8 {
    self.sweep
  } else {
    fmax(0.0, fmin(self.sweep, phi))
  }
  (@det.hypot(q.x, q.y), phi)
}

///|
/// The circle round the axis `depth` into the sheet over the flat's circle of radius `rho`.
fn Funnel::circle(self : Funnel, rho : Double, depth : Double) -> Axis {
  let s = rho - self.shift
  let z = s * self.cos + self.side * self.sin * depth
  let (sin, cos) = @det.sin_cos(self.from * self.side)
  {
    o: self.place.point(v3(0.0, 0.0, z)),
    x: self.place.vector(v3(cos, sin, 0.0)),
    y: self.place.vector(v3(-sin * self.side, cos * self.side, 0.0)),
    r: s * self.sin - self.side * self.cos * depth,
  }
}

///|
fn Funnel::point(
  self : Funnel,
  p : @values.Vec2,
  depth : Double,
) -> @values.Vec3 {
  let (rho, phi) = self.polar(p)
  let c = self.circle(rho, depth)
  let (sin, cos) = @det.sin_cos(phi)
  c.o + c.x.scale(c.r * cos) + c.y.scale(c.r * sin)
}

///|
/// A point of space as the flat has it, and its depth in the sheet.
fn Funnel::flat_point(
  self : Funnel,
  p : @values.Vec3,
) -> (@values.Vec2, Double) {
  let q = self.place.inverse().point(p)
  let r = @det.hypot(q.x, q.y)
  let s = r * self.sin + q.z * self.cos
  let depth = self.side * (q.z * self.sin - r * self.cos)
  let y = @det.atan2(q.y, q.x) * self.side
  let mid = self.from + self.sweep / 2.0
  let y = y + ((mid - y) / TAU).round() * TAU
  (self.back.inverse().point(self.flat(v2(s, y))), depth)
}

///|
/// The flat of an edge of the chart: a ruling and a circle round the axis exactly, any other by
/// cubics that keep within `FOLLOW_TOL` of it.
fn Funnel::laid(
  self : Funnel,
  s : @values.Seg2,
) -> Array[@values.Seg2] raise SheetError {
  if s is Line(a~, b~) {
    if (a.y - b.y).abs() <= 1.0e-12 {
      return [Line(a=self.flat(a), b=self.flat(b))]
    }
    if (a.x - b.x).abs() <= 1.0e-9 {
      return [
        Arc(
          center=v2(0.0, 0.0),
          radius=a.x + self.shift,
          start=a.y * self.sin,
          sweep=(b.y - a.y) * self.sin,
        ),
      ]
    }
  }
  let rate = (x : Double) => {
    let (p, d) = (s.point_at(x), seg_rate(s, x))
    let (sin, cos) = @det.sin_cos(p.y * self.sin)
    v2(cos, sin).scale(d.x) +
    v2(-sin, cos).scale((p.x + self.shift) * self.sin * d.y)
  }
  let span = (x0 : Double, x1 : Double) => {
    let w = (x1 - x0) / 3.0
    let (p, q) = (self.flat(s.point_at(x0)), self.flat(s.point_at(x1)))
    (
      Cubic(p0=p, p1=p + rate(x0).scale(w), p2=q - rate(x1).scale(w), p3=q) :
      @values.Seg2)
  }
  let mut n = 1
  while n <= 4096 {
    let out = Array::makei(n, i => {
      span(i.to_double() / n.to_double(), (i + 1).to_double() / n.to_double())
    })
    let mut off = 0.0
    for i, c in out {
      for k in 1..<8 {
        let x = k.to_double() / 8.0
        let on = self.flat(s.point_at((i.to_double() + x) / n.to_double()))
        off = fmax(off, c.point_at(x).dist2(on))
      }
    }
    if off <= FOLLOW_TOL * 0.1 {
      return out
    }
    n = n * 2
  }
  raise Refused("a line across a rolled cone that no flat curve follows")
}

///|
/// How close a curve that is none of the flat's own is followed there: `FOLLOW_TOL`.
const FOLLOW_TOL : Double = 1.0e-4

///|
/// The two ends of an edge along a ruling, cut back by `cut` on the sheet's surface to the left of
/// its way.
fn Funnel::cut_back(
  self : Funnel,
  ends : (@values.Vec2, @values.Vec2),
  cut : Double,
) -> (@values.Vec2, @values.Vec2) {
  let way = ends.1 - ends.0
  let moved = (p : @values.Vec2) => {
    let q = self.back.point(p)
    let d = self.back.vector(way)
    let turn = if q.cross2(d.left()) >= 0.0 { 1.0 } else { -1.0 }
    let (sin, cos) = @det.sin_cos(
      turn * cut / (@det.hypot(q.x, q.y) - self.shift),
    )
    self.back.inverse().point(v2(q.x * cos - q.y * sin, q.x * sin + q.y * cos))
  }
  (moved(ends.0), moved(ends.1))
}

///|
/// One of the two faces of a sheet rolled as a cone, `depth` into it.
fn Net::cone_cap(
  self : Net,
  rule : Rule,
  cell : Cell,
  c : Funnel,
  depth : Double,
  surface : Bool,
) -> Unit raise SheetError {
  let mut least = @double.infinity
  for l in cell.loops {
    for s in l {
      for g in s.segs {
        for k in 0..<=8 {
          least = fmin(least, c.polar(g.point_at(k.to_double() / 8.0)).0)
        }
      }
    }
  }
  let (low, _) = cell.lay.ring(rule, least, depth)
  // along the frame's axis from there
  let up = (rho : Double) => c.side * c.cos * (rho - least)
  let param = (p : @values.Vec2) => {
    let (rho, phi) = c.polar(p)
    v2(arc_param(c.sweep, phi), up(rho))
  }
  let loops = cell.loops.map(l => {
    l.map(s => {
      let e = self.laid(rule, cell.lay, s, depth)
      let interval = at(self.edges, e.edge).interval
      if !e.wound.is_empty() {
        let curve = hermite(
          e.wound,
          x => {
            let (_, _, (phi, rho), (dphi, drho)) = winding(
              rule,
              cell.lay,
              s,
              x,
              depth,
            )
            (
              v2(arc_param(c.sweep, phi), up(rho)),
              v2(arc_param_rate(c.sweep, phi) * dphi, c.side * c.cos * drho),
            )
          },
          (p : @values.Vec2, d, k) => p + d.scale(k),
        )
        return {
          edge: e.edge,
          forward: true,
          pcurve: Spline(knots=curve.0, points=curve.1),
        }
      }
      let (a, b) = if e.forward {
        (s.start(), s.end())
      } else {
        (s.end(), s.start())
      }
      let (a, b) = (param(a), param(b))
      let (a, b) = if e.round is None {
        (a, v2(a.x, b.y))
      } else {
        (v2(interval.0, a.y), v2(interval.1, a.y))
      }
      (
        { edge: e.edge, forward: e.forward, pcurve: uv_line(a, b, interval), } :
        NUse)
    })
  })
  // counter-clockwise in the flat is clockwise here where the material lies toward the axis
  let loops = if c.side > 0.0 { turned(loops) } else { loops }
  let ((t0, t1), (v0, v1)) = uv_box(loops)
  let (t0, t1) = (fmax(t0, 0.0), fmin(t1, c.sweep))
  let ends = [v0, v1].map(v => {
    let rho = least + v * c.side / c.cos
    let ring = c.circle(rho, depth)
    (ring, arc_form(ring.o, ring.x, ring.y, ring.r, c.sweep))
  })
  guard ends.all(e => e.0.r > 0.0) else {
    raise Refused(
      "the cone's neutral surface would pass its apex inside the panel",
    )
  }
  let forms = []
  for e in ends {
    forms.push(e.1.part(t0, t1))
  }
  let (one, two) = (at(forms, 0), at(forms, 1))
  self.faces.push({
    surface: Cone(
      frame={ origin: low.o, x_axis: low.x, y_axis: low.y, },
      radius_at_origin=low.r,
      half_angle=c.side * @det.atan2(c.sin, c.cos),
    ),
    nurbs: Some(
      RationalSpline(
        u_knots=one.knots,
        v_knots=[v0, v0, v1, v1],
        homogeneous=one.points.mapi((i, p) => [p, two.points[i]]),
      ),
    ),
    domain: ((t0, t1), (v0, v1)),
    loops,
    forward: surface == (c.side > 0.0),
  })
}

///|
/// The wall along an arc round the apex: a cone square to the sheet's.
fn Net::cone_end(
  self : Net,
  c : Funnel,
  rho : Double,
  t : Double,
  low : (Laid, (Form, Bool)),
  high : (Laid, (Form, Bool)),
  up_a : (Int32, Bool),
  up_b : (Int32, Bool),
) -> Unit raise SheetError {
  let (f0, ahead) = low.1
  let ring = c.circle(rho, 0.0)
  let top = c.sin * t
  let (x0, x1) = at(self.edges, low.0.edge).interval
  let line = (e : (Int32, Bool), along : Bool, x : Double) => {
    let interval = at(self.edges, e.0).interval
    let (p, q) = if e.1 {
      (v2(x, 0.0), v2(x, top))
    } else {
      (v2(x, top), v2(x, 0.0))
    }
    (
      { edge: e.0, forward: e.1 == along, pcurve: uv_line(p, q, interval), } :
      NUse)
  }
  let round = (e : Laid, along : Bool, v : Double) => {
    (
      {
        edge: e.edge,
        forward: e.forward == along,
        pcurve: uv_line(v2(x0, v), v2(x1, v), at(self.edges, e.edge).interval),
      } : NUse)
  }
  let (xa, xb) = if ahead { (x0, x1) } else { (x1, x0) }
  let loops = [
    [
      round(low.0, true, 0.0),
      line(up_b, true, xb),
      round(high.0, false, top),
      line(up_a, false, xa),
    ],
  ]
  self.faces.push({
    surface: Cone(
      frame={ origin: ring.o, x_axis: ring.x, y_axis: ring.y, },
      radius_at_origin=ring.r,
      half_angle=-c.side * @det.atan2(c.cos, c.sin),
    ),
    nurbs: Some(
      RationalSpline(
        u_knots=f0.knots,
        v_knots=[0.0, 0.0, top, top],
        homogeneous=f0.points.mapi((i, p) => [p, high.1.0.points[i]]),
      ),
    ),
    domain: ((x0, x1), (0.0, top)),
    loops: if ahead {
      loops
    } else {
      turned(loops)
    },
    forward: ahead,
  })
}
