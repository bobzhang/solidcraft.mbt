// Planar patches: `patch_region` of crates/kernel-solidcore/src/surfaces.rs, with the exact
// curves of crates/kernel-solidcore/src/freeform.rs.

///|
/// The record tolerance of a planar patch (mm): the kernel's working tolerance.
const PATCH_TOLERANCE : Double = 1.0e-5

///|
fn frame_ok(plane : @values.Plane) -> Bool {
  plane.origin.is_finite() &&
  plane.x.is_finite() &&
  plane.y.is_finite() &&
  (plane.x.dot(plane.x) - 1.0).abs() <= 1.0e-8 &&
  (plane.y.dot(plane.y) - 1.0).abs() <= 1.0e-8 &&
  plane.x.dot(plane.y).abs() <= 1.0e-8
}

///|
/// A clamped Bézier knot vector of `degree`.
fn bezier_knots(degree : Int32) -> Array[Double] {
  Array::makei(2 * degree + 2, i => if i <= degree { 0.0 } else { 1.0 })
}

///|
/// How many even arcs an arc turning by `sweep` is written in, each a quarter turn at most.
fn quarter_arcs(sweep : Double) -> Int32 {
  fmax((sweep.abs() / (PI / 2.0) - 1.0e-9).ceil(), 1.0).to_int()
}

///|
/// How many the older kernel's revolve writes a turn in: it counts whole degrees only, so that one
/// of 90.99° is one arc still and one of 91° two. Measured in SolidCraft 0.70.0 round 90°, 180° and
/// 270°, either way.
fn turned_arcs(sweep : Double) -> Int32 {
  let degrees = (sweep.abs() * 180.0 / PI + 1.0e-9).floor()
  fmax((degrees / 90.0).ceil(), 1.0).to_int()
}

///|
/// The control net of `s` (points, weights, knots) on `[0, 1]`: `freeform::net`; `arcs` tells how many
/// pieces an arc is written in.
fn seg_net(
  s : @values.Seg2,
  arcs? : (Double) -> Int32 = quarter_arcs,
) -> (Array[@values.Vec2], Array[Double], Array[Double]) raise SurfacesError {
  match s {
    Line(a~, b~) => ([a, b], [1.0, 1.0], bezier_knots(1))
    Arc(center~, radius~, start~, sweep~) => {
      guard radius.is_finite() &&
        radius > 0.0 &&
        sweep.is_finite() &&
        sweep != 0.0 &&
        sweep.abs() <= @values.TAU * (1.0 + 1.0e-9) else {
        raise Refused(
          "an arc with no radius or turn, or turning more than once",
        )
      }
      let sweep = fmin(fmax(sweep, -@values.TAU), @values.TAU)
      let m = arcs(sweep)
      let d = sweep / m.to_double()
      let place = (a : Double, r : Double) => {
        center + v2(@det.cos(a), @det.sin(a)).scale(r)
      }
      let w = @det.cos(d / 2.0)
      let points = [place(start, radius)]
      let weights = [1.0]
      let knots = [0.0, 0.0, 0.0]
      for j in 0..<m {
        let a0 = start + d * j.to_double()
        points.push(place(a0 + d / 2.0, radius / w))
        weights.push(w)
        points.push(place(a0 + d, radius))
        weights.push(1.0)
        let u = (j + 1).to_double() / m.to_double()
        knots.push(u)
        knots.push(u)
      }
      knots.push(1.0)
      (points, weights, knots)
    }
    Cubic(p0~, p1~, p2~, p3~) =>
      ([p0, p1, p2, p3], [1.0, 1.0, 1.0, 1.0], bezier_knots(3))
    Conic(a~, apex~, b~, w~) => {
      guard w.is_finite() && w > 0.0 else {
        raise Refused("a conic's weight must be positive")
      }
      ([a, apex, b], [1.0, w, 1.0], bezier_knots(2))
    }
    Bezier(points) => {
      let n = points.length() - 1
      guard n >= 1 && n <= @values.MAX_BEZIER_DEGREE else {
        raise Refused("Bézier degree")
      }
      (points, Array::make(n + 1, 1.0), bezier_knots(n))
    }
  }
}

///|
/// `s` on `plane` as an edge curve and its trim on the plane, both on `[0, 1]`:
/// `freeform::segment`.
fn seg_curve(
  plane : @values.Plane,
  s : @values.Seg2,
  arcs? : (Double) -> Int32 = quarter_arcs,
) -> (@brep.Curve, @brep.Curve2) raise SurfacesError {
  let (points, weights, knots) = seg_net(s, arcs~)
  guard points.all(p => p.is_finite()) else {
    raise Refused("a profile curve is not finite")
  }
  if s is Line(a~, b~) {
    guard a.dist2(b) > 0.0 else {
      raise Refused("a profile line has no length")
    }
    return (
      Line(start=plane.to_world(a), end=plane.to_world(b)),
      Spline(knots~, points=[a, b]),
    )
  }
  if weights.all(w => w == 1.0) {
    return (
      Spline(knots~, points=points.map(p => plane.to_world(p))),
      Spline(knots~, points~),
    )
  }
  let homogeneous = []
  let flat = []
  for i, q in points {
    let h = at(weights, i)
    let p = plane.to_world(q)
    homogeneous.push(
      ({ x: p.x * h, y: p.y * h, z: p.z * h, w: h, } : @geom.HPoint),
    )
    flat.push(v3(q.x * h, q.y * h, h))
  }
  (
    RationalSpline(knots~, homogeneous~),
    RationalSpline(knots~, homogeneous=flat),
  )
}

///|
/// A planar surface filling the sketch region `region` on `plane`: one face, with one edge for
/// each segment, facing along the plane's normal. The face is new (no origins); the original
/// names it `F<feature>:face:<k>`, numbered through the feature's bodies.
pub fn patch(
  plane : @values.Plane,
  region : @values.Region2,
) -> Made raise SurfacesError {
  guard frame_ok(plane) else {
    raise Refused("patch frame is not finite and orthonormal")
  }
  let net = Net::new(PATCH_TOLERANCE)
  let loops = [
    net.sketch_loop(plane, region.outer.ccw().segs),
    ..region.holes.map(h => net.sketch_loop(plane, h.ccw().run_back().segs)),
  ]
  guard uv_box(loops) is Some(domain) else {
    raise Refused("the region has no area")
  }
  net.faces.push({
    surface: Plane(origin=plane.origin, u_axis=plane.x, v_axis=plane.y),
    nurbs: None,
    domain,
    loops,
    forward: true,
    from: { origins: [], change: Generated, },
  })
  net.made()
}

///|
/// One closed loop of segments on `plane`: one edge a segment, each segment's start a vertex.
fn Net::sketch_loop(
  self : Net,
  plane : @values.Plane,
  segs : Array[@values.Seg2],
) -> Array[NUse] raise SurfacesError {
  let n = segs.length()
  guard n >= 1 && n <= 100_000 else {
    raise Refused("a loop needs 1…100000 curves")
  }
  let v0 = self.vertices.length()
  for s in segs {
    self.vertices.push({
      point: plane.to_world(s.start()),
      tolerance: self.tolerance,
    })
  }
  let uses = []
  for i, s in segs {
    let (curve, pcurve) = seg_curve(plane, s)
    uses.push({ edge: self.edges.length(), forward: true, pcurve, })
    self.edges.push({
      curve,
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (v0 + i, v0 + (i + 1) % n),
      tolerance: self.tolerance,
    })
  }
  uses
}
