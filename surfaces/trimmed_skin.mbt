// New in this port, not ported: the edges of a trimmed face on a spline surface carried onto
// the surface's offset. The original fits them with SMLib's curve-on-surface code.

///|
/// How far the fitted edge may lie from the surface's own curve, in millimetres.
const LIFT_FIT : Double = 2.0e-8

///|
/// Whether a use runs along a whole side of its face's box.
fn NUse::is_side(self : NUse, f : NFace) -> Bool raise SurfacesError {
  ignore(self.side(f)) catch {
    NotCovered(_) => return false
    e => raise e
  }
  true
}

///|
/// The curve of a use on `surface`, over its edge's interval: a side of the net where it is one,
/// else its trim followed over the surface.
fn NUse::row_on(
  self : NUse,
  f : NFace,
  surface : @brep.Surface,
  interval : (Double, Double),
) -> Row raise SurfacesError {
  if self.is_side(f) {
    let (a, b) = self.side(f)
    side_row(surface, f.domain, a, b, interval)
  } else {
    row_along(surface, self.pcurve, interval)
  }
}

///|
/// `surface` along the trim `pcurve`, parameter by parameter, as cubic pieces.
fn row_along(
  surface : @brep.Surface,
  pcurve : @brep.Curve2,
  interval : (Double, Double),
) -> Row raise SurfacesError {
  let (a, b) = interval
  let own = match pcurve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
  }
  let place = (t : Double) => {
    let (q, d) = pcurve_at(pcurve, t)
    let (p, su, sv) = surface_at(surface, q.x, q.y)
    (t, p, su.scale(d.x) + sv.scale(d.y))
  }
  // the net bends less smoothly over its own knot lines
  let cuts = distinct(own).filter(k => k > a && k < b)
  if surface
    is (Spline(u_knots~, v_knots~, ..) | RationalSpline(u_knots~, v_knots~, ..)) {
    let n = 32 * (cuts.length() + 1)
    let ts = Array::makei(n + 1, i => {
      a + (b - a) * (i.to_double() / n.to_double())
    })
    let qs = ts.map(t => pcurve_at(pcurve, t).0)
    let across = (line : Double, way : (@values.Vec2) -> Double) => {
      for i in 1..<ts.length() {
        let (x, y) = (way(at(qs, i - 1)) - line, way(at(qs, i)) - line)
        if (x < 0.0) == (y < 0.0) {
          continue
        }
        let mut lo = at(ts, i - 1)
        let mut hi = at(ts, i)
        for _ in 0..<60 {
          let m = (lo + hi) / 2.0
          if (way(pcurve_at(pcurve, m).0) - line < 0.0) == (x < 0.0) {
            lo = m
          } else {
            hi = m
          }
        }
        let t = (lo + hi) / 2.0
        let apart = 1.0e-7 * (b - a)
        if t - a > apart &&
          b - t > apart &&
          cuts.iter().all(k => (k - t).abs() > apart) {
          cuts.push(t)
        }
      }
    }
    for k in distinct(u_knots) {
      across(k, q => q.x)
    }
    for k in distinct(v_knots) {
      across(k, q => q.y)
    }
    cuts.sort()
  }
  let marks = [a, ..cuts, b].map(place)
  let todo = []
  for i in 1..<marks.length() {
    let i = marks.length() - i
    todo.push((at(marks, i - 1), at(marks, i), 0))
  }
  let knots = [a, a, a, a]
  let first = at(marks, 0)
  let points = [hp(first.1, 1.0)]
  while todo.pop() is Some((x, y, depth)) {
    let l = y.0 - x.0
    // the derivative of the piece before a knot is its own
    let p1 = x.1 + x.2.scale(l / 3.0)
    let p2 = y.1 - y.2.scale(l / 3.0)
    let mut good = depth > 0 || l < 0.3 * (b - a)
    if good {
      for s in [0.25, 0.5, 0.75] {
        let r = 1.0 - s
        let q = x.1.scale(r * r * r) +
          p1.scale(3.0 * r * r * s) +
          p2.scale(3.0 * r * s * s) +
          y.1.scale(s * s * s)
        if q.dist(place(x.0 + l * s).1) > LIFT_FIT {
          good = false
          break
        }
      }
    }
    if good {
      points.push(hp(p1, 1.0))
      points.push(hp(p2, 1.0))
      points.push(hp(y.1, 1.0))
      for _ in 0..<3 {
        knots.push(y.0)
      }
      continue
    }
    if depth >= 14 {
      raise NotCovered(
        "the offset of a spline surface trimmed along a sharp bend",
      )
    }
    let m = place((x.0 + y.0) / 2.0)
    todo.push((m, y, depth + 1))
    todo.push((x, m, depth + 1))
  }
  knots.push(b)
  { knots, points, }
}

///|
/// One way of a net cut to the part between `lo` and `hi`, by knot insertion: its knots, and what
/// cuts a line of its controls.
fn cut_way(
  knots : Array[Double],
  count : Int32,
  lo : Double,
  hi : Double,
) -> (
  Array[Double],
  (Array[@geom.HPoint]) -> Array[@geom.HPoint] raise SurfacesError,
) raise SurfacesError {
  let degree = knots.length() - count - 1
  let ends = [at(knots, degree), at(knots, count)]
  let marks = [lo, hi].filter(t => !ends.contains(t))
  if marks.is_empty() {
    return (knots, line => line)
  }
  let failed = NotCovered("the offset of a spline surface with uneven knots")
  let cut = (line : Array[@geom.HPoint]) => {
    let (all, points) = @nurbs.insert_to_multiplicity(
      degree, knots, line, marks, degree,
    ) catch {
      _ => raise failed
    }
    let inner = all.iter().filter(k => k > lo && k < hi).count()
    // the controls start with the one that lies on the cut
    let first = if lo == ends[0] {
      0
    } else {
      all.iter().filter(k => k < lo).count() - 1
    }
    let last = first + degree + inner
    if first < 0 || last >= points.length() {
      raise failed
    }
    points[first:last + 1].to_owned()
  }
  let own = [
    ..Array::make(degree + 1, lo),
    ..knots.filter(k => k > lo && k < hi),
    ..Array::make(degree + 1, hi),
  ]
  (own, cut)
}

///|
/// The face with its net cut down to its trims' box, a side within a thousandth of the box's
/// diagonal of the net's own side kept: `ShrinkGeometry` (topology/brep/p4.rs
/// `shrink_geometry`), which the original does before it fits offsets. Its rule for a trim that
/// ends just past a knot is left out, and turned surfaces stay as they are.
fn NFace::shrunk(self : NFace, turned : Bool) -> NFace raise SurfacesError {
  guard !turned && self.whole_loop() is None && uv_box(self.loops) is Some(box) else {
    return self
  }
  let ((a, b), (c, d)) = box
  let tol = @det.hypot(b - a, d - c) / 1000.0
  let to = (lo : Double, hi : Double, own : (Double, Double)) => {
    (
      if lo - own.0 < tol {
        own.0
      } else {
        lo
      },
      if own.1 - hi < tol {
        own.1
      } else {
        hi
      },
    )
  }
  let cut = (
    u_knots : Array[Double],
    v_knots : Array[Double],
    net : Array[Array[@geom.HPoint]],
  ) => {
    let (nu, nv) = (net.length(), at(net, 0).length())
    let (pu, pv) = (u_knots.length() - nu - 1, v_knots.length() - nv - 1)
    let us = to(a, b, (at(u_knots, pu), at(u_knots, nu)))
    let vs = to(c, d, (at(v_knots, pv), at(v_knots, nv)))
    let (ku, along_u) = cut_way(u_knots, nu, us.0, us.1)
    let (kv, along_v) = cut_way(v_knots, nv, vs.0, vs.1)
    let rows = net.map(r => along_v(r))
    let cols = Array::makei(at(rows, 0).length(), j => {
      along_u(rows.map(r => r[j]))
    })
    let out = Array::makei(at(cols, 0).length(), i => cols.map(col => col[i]))
    (ku, kv, out, (us, vs))
  }
  match self.parameters() {
    Spline(u_knots~, v_knots~, points~) => {
      let net = points.map(row => row.map(p => hp(p, 1.0)))
      let (u_knots, v_knots, net, domain) = cut(u_knots, v_knots, net)
      let points = net.map(row => row.map(h => v3(h.x, h.y, h.z)))
      let surface : @brep.Surface = Spline(u_knots~, v_knots~, points~)
      { ..self, surface, nurbs: None, domain, }
    }
    RationalSpline(u_knots~, v_knots~, homogeneous~) => {
      let (u_knots, v_knots, homogeneous, domain) = cut(
        u_knots, v_knots, homogeneous,
      )
      let surface : @brep.Surface = RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous~,
      )
      { ..self, surface, nurbs: None, domain, }
    }
    _ => self
  }
}

///|
/// The sheet with every trimmed spline face shrunk.
fn Net::shrunk(self : Net) -> Net raise SurfacesError {
  let skins = self.skins()
  {
    ..self,
    faces: self.faces.mapi((i, f) => f.shrunk(at(skins, i).turned() is Some(_))),
  }
}
