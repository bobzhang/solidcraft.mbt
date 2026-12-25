// New in this port, not ported: the body with its blended edges replaced by strips
// (`blend_straight.mbt`).

///|
/// `(cos t, sin t)` arcs as the record holds them: a circle, and its rational quadratic over
/// [0, 1] through `from`, `corner` (weighted) and `to`.
fn arc_edge(
  center : @values.Vec3,
  radius : Double,
  from : @values.Vec3,
  corner : @values.Vec3,
  to : @values.Vec3,
  weight : Double,
  ends : (Int32, Int32),
  tolerance : Double,
) -> DEdge raise DressError {
  let x = unit_of(from - center)
  let y = unit_of(to - center - x.scale((to - center).dot(x)))
  {
    curve: Circle(frame={ origin: center, x_axis: x, y_axis: y, }, radius~),
    nurbs: Some(quarter(from, corner, to, weight)),
    interval: (0.0, 1.0),
    ends,
    tolerance,
  }
}

///|
fn weighted(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
fn quarter(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  w : Double,
) -> @brep.Curve {
  RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
    weighted(a, 1.0),
    weighted(b, w),
    weighted(c, 1.0),
  ])
}

///|
/// The parameters of a strip's own surface: its extent along the edge, `from` (where the
/// surface's lines start) and `size`, and the interval its two ends lie at.
priv struct Extent {
  low : Double
  high : Double
  from : Double
  size : Double
  interval : (Double, Double)
}

///|
fn Strip::extent(self : Strip) -> Extent raise DressError {
  if self.arc is Some(_) {
    return { low: 0.0, high: 1.0, from: 0.0, size: 1.0, interval: (0.0, 1.0), }
  }
  let a = at(self.ends, 0).reach
  let b = at(self.ends, 1).reach
  let mut low = fmin(a.0, a.2)
  let mut high = fmax(b.0, b.2)
  for e in self.ends {
    if e.how is Peak(apex~, ..) {
      let s = (apex - self.start).dot(self.d)
      low = fmin(low, s)
      high = fmax(high, s)
    }
  }
  for k, e in self.ends {
    if e.level is Some(level) {
      // against a round wall the end may bulge past both its corners
      let far = (x : Double) => {
        let (t, h) = self.section_place(level.flat, x, grazes=level.grazes)
        let s = (level.place(t, h) - self.start).dot(self.d)
        if k == 0 {
          -s
        } else {
          s
        }
      }
      let mut most = @double.neg_infinity
      let mut there = 0
      for i in 0..<=64 {
        let s = far(i.to_double() / 64.0)
        if s > most {
          most = s
          there = i
        }
      }
      if there > 0 && there < 64 && level.under is Some(_) {
        // between two of these places, to the last digit: the strip's surface ends there
        let mut lo = (there - 1).to_double() / 64.0
        let mut hi = (there + 1).to_double() / 64.0
        for _ in 0..<60 {
          let a = lo + (hi - lo) / 3.0
          let b = hi - (hi - lo) / 3.0
          if far(a) < far(b) {
            lo = a
          } else {
            hi = b
          }
        }
        most = fmax(most, far(0.5 * (lo + hi))) + 1.0e-9
      }
      if k == 0 {
        low = fmin(low, -most)
      } else {
        high = fmax(high, most)
      }
    } else if self.cut is Round(_) {
      // an oblique end is an ellipse, which may bulge past both its corners too
      let turns = match self.smooth {
        // within its control points
        Some(_) => [e.reach.1]
        None => bulges(e.reach, self.weight)
      }
      for s in turns {
        if k == 0 {
          low = fmin(low, s)
        } else {
          high = fmax(high, s)
        }
      }
    }
  }
  if self.has_no_length() {
    return { low, high: low + 1.0, from: low, size: 1.0, interval: (0.0, 1.0), }
  }
  let least = if self.comes_to_a_point() { -1.0e-9 } else { 1.0e-9 }
  guard high - low > 1.0e-9 && b.0 - a.0 > least && b.2 - a.2 > least else {
    raise NotCovered("a blend longer at its corners than its edge")
  }
  let size = high - low
  // a strip between two balls or smooth joins is not carried on past them
  if at(self.ends, 0).how is (Ball(..) | Join | Swept) &&
    at(self.ends, 1).how is (Ball(..) | Join | Swept) {
    { low, high, from: low, size, interval: (0.0, 1.0), }
  } else {
    {
      low,
      high,
      from: low - 0.5 * size,
      size: 2.0 * size,
      interval: (0.25, 0.75),
    }
  }
}

///|
/// Where the rational quadratic over `reach`, with the weight `c` in the middle, turns back
/// between its ends.
fn bulges(reach : (Double, Double, Double), c : Double) -> Array[Double] {
  let (r0, r1, r2) = reach
  // of x = t / (1 - t): p x^2 + q x + r = 0
  let p = c * (r2 - r1)
  let q = r2 - r0
  let r = c * (r1 - r0)
  let out : Array[Double] = []
  let inside = q * q - 4.0 * p * r
  guard p != 0.0 && r != 0.0 && inside > 0.0 else { return out }
  let k = -0.5 * (q + (if q < 0.0 { -inside.sqrt() } else { inside.sqrt() }))
  for x in [k / p, r / k] {
    if x > 0.0 && x < 1.0e12 {
      out.push(
        (r0 + 2.0 * c * x * r1 + x * x * r2) / (1.0 + 2.0 * c * x + x * x),
      )
    }
  }
  out
}

///|
/// The parameter of the place `s` along the edge.
fn Extent::parameter(self : Extent, s : Double) -> Double {
  if s == self.low {
    self.interval.0
  } else if s == self.high {
    self.interval.1
  } else {
    (s - self.from) / self.size
  }
}

///|
/// The strip's contact line on a side.
fn Strip::contact(
  self : Strip,
  side : Int32,
  extent : Extent,
  ends : (Int32, Int32),
  tolerance : Double,
) -> DEdge raise DressError {
  if self.arc is Some(arc) {
    return self.arc_contact(arc, side, ends, tolerance)
  }
  let reach = (e : StripEnd) => if side == 0 { e.reach.0 } else { e.reach.2 }
  {
    curve: Line(
      start=self.point(side, extent.from),
      end=self.point(side, extent.from + extent.size),
    ),
    nurbs: None,
    interval: (
      extent.parameter(reach(at(self.ends, 0))),
      extent.parameter(reach(at(self.ends, 1))),
    ),
    ends,
    tolerance,
  }
}

///|
/// Whether a ridge's blend between two mitres has no length on one of its faces: beside a face
/// that blends all round take to a ridge or a point, as a roof's gable end.
fn Strip::comes_to_a_point(self : Strip) -> Bool {
  !self.concave &&
  self.arc is None &&
  self.bent is None &&
  self.smooth is None &&
  self.ends is [{ how: Mitre, reach: a, .. }, { how: Mitre, reach: b, .. }] &&
  ((b.0 - a.0).abs() <= 1.0e-9 || (b.2 - a.2).abs() <= 1.0e-9)
}

///|
/// Whether two balls leave nothing of a round between them: they touch.
fn Strip::has_no_length(self : Strip) -> Bool {
  !self.concave &&
  self.arc is None &&
  self.cut is Round(_) &&
  self.ends
  is [{ how: Ball(..), reach: a, .. }, { how: Ball(..), reach: b, .. }] &&
  (b.0 - a.0).abs() <= 1.0e-9 &&
  (b.2 - a.2).abs() <= 1.0e-9
}

///|
/// The edge across the strip's end `k`, from side 0 to side 1 if `outward`.
fn Strip::across(
  self : Strip,
  k : Int32,
  outward : Bool,
  tolerance : Double,
) -> DEdge raise DressError {
  let e = at(self.ends, k)
  if e.level is Some(level) {
    let ends = if outward { e.vertices } else { (e.vertices.1, e.vertices.0) }
    return self.level_edge(level, outward, ends, tolerance)
  }
  let (section, corner) = self.section_at(k)
  let (a, m, b) = if self.arc is Some(arc) {
    let (a, b) = self.arc_ends(arc, k)
    (a, corner, b)
  } else {
    (
      self.point(0, e.reach.0),
      self.point(1, e.reach.1),
      self.point(2, e.reach.2),
    )
  }
  let (from, to) = if outward { (a, b) } else { (b, a) }
  let ends = if outward { e.vertices } else { (e.vertices.1, e.vertices.0) }
  if self.smooth is Some(smooth) {
    return {
      curve: smooth.curve(from, m, to),
      nurbs: None,
      interval: (0.0, 1.0),
      ends,
      tolerance,
    }
  }
  match self.cut {
    Flat(_, _) =>
      {
        curve: Line(start=from, end=to),
        nurbs: None,
        interval: (0.0, 1.0),
        ends,
        tolerance,
      }
    Round(radius) =>
      if e.how is Join && self.arc is None && e.normal == section.d {
        // the straight piece's own section: its circle starts from side 0 whichever way it runs
        let center = corner + section.center
        let edge = arc_edge(
          center,
          radius,
          from,
          m,
          to,
          self.weight,
          ends,
          tolerance,
        )
        let out = if self.concave { -1.0 } else { 1.0 }
        let x_axis = section.normals.0.scale(out)
        let way = if outward { 1.0 } else { -1.0 }
        let y_axis = section.d.cross(x_axis).scale(way)
        {
          ..edge,
          curve: Circle(frame={ origin: center, x_axis, y_axis, }, radius~),
        }
      } else if self.arc is None &&
        (e.normal.dot(self.d).abs() - 1.0).abs() < 1.0e-14 &&
        !(e.how is Mitre) {
        let center = self.start + self.center + self.d.scale(e.reach.1)
        arc_edge(center, radius, from, m, to, self.weight, ends, tolerance)
      } else {
        {
          curve: quarter(from, m, to, self.weight),
          nurbs: None,
          interval: (0.0, 1.0),
          ends,
          tolerance,
        }
      }
  }
}

///|
/// The strip's own face: a cylinder or a plane, with its loop.
fn Strip::face(
  self : Strip,
  extent : Extent,
  lines : (Int32, Int32),
  edges : Array[DEdge],
) -> DFace raise DressError {
  let e0 = at(self.ends, 0)
  let e1 = at(self.ends, 1)
  let (lo, hi) = extent.interval
  let from = Blend(edge=self.edge, pick=self.pick)
  match self.cut {
    Round(radius) => {
      let origin = self.start + self.center + self.d.scale(extent.from)
      let out = if self.concave { -1.0 } else { 1.0 }
      let x_axis = self.normals.0.scale(out)
      let y_axis = self.d.cross(x_axis)
      let row = (side, w) => {
        [
          weighted(self.point(side, extent.low), w),
          weighted(self.point(side, extent.high), w),
        ]
      }
      let nurbs = if self.smooth is Some(smooth) {
        let (a, c, b) = (row(0, 1.0), row(1, 1.0), row(2, 1.0))
        let rows : Array[Array[@geom.HPoint]] = Array::makei(8, _ => [])
        for k in 0..<2 {
          for i, p in smooth.net(at(a, k), at(c, k), at(b, k)) {
            at(rows, i).push(p)
          }
        }
        @brep.Surface::RationalSpline(
          u_knots=smooth_knots(),
          v_knots=[lo, lo, hi, hi],
          homogeneous=rows,
        )
      } else {
        RationalSpline(
          u_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
          v_knots=[lo, lo, hi, hi],
          homogeneous=[row(0, 1.0), row(1, self.weight), row(2, 1.0)],
        )
      }
      let across = (e : StripEnd) => {
        if e.level is Some(level) {
          return self.level_pcurve(level, e.outward, p => {
            extent.parameter((p - self.start).dot(self.d))
          })
        }
        let v0 = extent.parameter(e.reach.0)
        let vm = extent.parameter(e.reach.1)
        let v1 = extent.parameter(e.reach.2)
        let (a, b, u0, u1) = if e.outward {
          (v0, v1, 0.0, 1.0)
        } else {
          (v1, v0, 1.0, 0.0)
        }
        if e.reach.0 == e.reach.1 && e.reach.1 == e.reach.2 {
          return straight2((0.0, 1.0), v2(u0, a), v2(u1, b))
        }
        if self.smooth is Some(smooth) {
          return smooth.pcurve((u0, u1), (a, vm, b))
        }
        let c = self.weight
        let w = (1.0 + 2.0 * c) / 3.0
        @brep.Curve2::RationalSpline(
          knots=[0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
          homogeneous=[
            v3(u0, a, 1.0),
            v3((2.0 * c * u0 + u1) / 3.0, (a + 2.0 * c * vm) / 3.0, w),
            v3((u0 + 2.0 * c * u1) / 3.0, (2.0 * c * vm + b) / 3.0, w),
            v3(u1, b, 1.0),
          ],
        )
      }
      let line = (side : Int32, id : Int32) => {
        let u = side.to_double()
        let t = at(edges, id).interval
        straight2(t, v2(u, t.0), v2(u, t.1))
      }
      {
        surface: if self.smooth is Some(_) {
          nurbs
        } else {
          Cylinder(frame={ origin, x_axis, y_axis, }, radius~)
        },
        nurbs: if self.smooth is Some(_) {
          None
        } else {
          Some(nurbs)
        },
        domain: ((0.0, 1.0), extent.interval),
        loops: [
          [
            { edge: e0.edge, forward: e0.outward, pcurve: across(e0), },
            { edge: lines.1, forward: true, pcurve: line(1, lines.1), },
            { edge: e1.edge, forward: !e1.outward, pcurve: across(e1), },
            { edge: lines.0, forward: false, pcurve: line(0, lines.0), },
          ],
        ],
        forward: !self.concave,
        from,
      }
    }
    Flat(_, _) => {
      let origin = self.point(2, extent.from)
      let wide = self.point(0, extent.from) - origin
      let surface = @brep.Surface::Plane(
        origin~,
        u_axis=self.d,
        v_axis=unit_of(wide),
      )
      let flat = (id : Int32) => plane_pcurve(surface, at(edges, id))
      // an end's edges, from side 0 to side 1 or back
      let over = (e : StripEnd, up : Bool) => {
        let list : Array[DUse] = if e.how is Peak(edges=[a, b], ..) {
          if up {
            [
              { edge: a, forward: true, pcurve: flat(a), },
              { edge: b, forward: false, pcurve: flat(b), },
            ]
          } else {
            [
              { edge: b, forward: true, pcurve: flat(b), },
              { edge: a, forward: false, pcurve: flat(a), },
            ]
          }
        } else {
          [{ edge: e.edge, forward: e.outward == up, pcurve: flat(e.edge), }]
        }
        list
      }
      {
        surface,
        nurbs: None,
        domain: (
          (extent.low - extent.from, extent.high - extent.from),
          (0.0, wide.len()),
        ),
        loops: [
          [
            { edge: lines.1, forward: true, pcurve: flat(lines.1), },
            ..over(e1, false),
            { edge: lines.0, forward: false, pcurve: flat(lines.0), },
            ..over(e0, true),
          ],
        ],
        forward: true,
        from,
      }
    }
  }
}

///|
/// The ball where three rounds meet, on `faces` (the lowest numbered first), with the unit
/// normals `out` they have there, from the ball's centre. `arcs[i]` runs from the contact on
/// face i to that on face i + 1; `true` in `runs` if its edge does.
fn ball_face(
  vertex : Int32,
  center : @values.Vec3,
  radius : Double,
  out : Array[@values.Vec3],
  arcs : Array[(Int32, Bool)],
  concave : Bool,
) -> DFace raise DressError {
  let a = at(out, 0)
  let b = at(out, 1)
  let c = at(out, 2)
  // the net below has its pole at `a`, a quarter turn from both others
  guard a.dot(b).abs() < 1.0e-12 && a.dot(c).abs() < 1.0e-12 else {
    raise NotCovered("a ball at a corner that isn't square to one of its faces")
  }
  let k = (0.5 * (1.0 + b.dot(c))).sqrt()
  let mid = (b + c).scale(0.5 / k)
  // the quarter turn from b to c, times its own weight function: degree 4
  let equator = [
    b,
    (b.scale(k) + mid).scale(0.5),
    (b + c + mid.scale(4.0 * k)).scale(1.0 / 6.0),
    (c.scale(k) + mid).scale(0.5),
    c,
  ]
  let weights = [1.0, k, (1.0 + 2.0 * k * k) / 3.0, k, 1.0]
  let homogeneous : Array[Array[@geom.HPoint]] = []
  for i, e in equator {
    let w = at(weights, i)
    let place = (v : @values.Vec3, w : Double) => {
      let p = center.scale(w) + v.scale(radius)
      let h : @geom.HPoint = { x: p.x, y: p.y, z: p.z, w, }
      h
    }
    homogeneous.push([
      place(a.scale(w), w),
      place(a.scale(w) + e, w),
      place(e.scale(2.0), 2.0 * w),
    ])
  }
  let h = 0.5.sqrt()
  let one = (0.0, 1.0)
  // the pcurve of each arc, along the edge's own direction
  let side = (u : Double, down : Bool) => {
    let pole = v3(0.0 * u, 0.0, 1.0)
    let pole = if u == 1.0 { v3(1.0, 0.0, 1.0) } else { pole }
    let foot = v3(u * h, h, h)
    @brep.Curve2::RationalSpline(
      knots=[0.0, 0.0, 1.0, 1.0],
      homogeneous=if down { [pole, foot] } else { [foot, pole] },
    )
  }
  let (ab, ab_runs) = at(arcs, 0)
  let (bc, bc_runs) = at(arcs, 1)
  let (ca, ca_runs) = at(arcs, 2)
  {
    surface: BallPatch(center~, radius~),
    nurbs: Some(
      RationalSpline(
        u_knots=[0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0],
        v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
        homogeneous~,
      ),
    ),
    domain: (one, one),
    loops: [
      [
        {
          edge: bc,
          forward: !bc_runs,
          pcurve: if bc_runs {
            straight2(one, v2(0.0, 1.0), v2(1.0, 1.0))
          } else {
            straight2(one, v2(1.0, 1.0), v2(0.0, 1.0))
          },
        },
        { edge: ab, forward: !ab_runs, pcurve: side(0.0, ab_runs), },
        { edge: ca, forward: !ca_runs, pcurve: side(1.0, !ca_runs), },
      ],
    ],
    forward: !concave,
    from: Corner(vertex),
  }
}
