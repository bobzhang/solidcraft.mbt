// New in this port, not ported: a profile's outline as curves in space, for sweeps, and its flat
// caps. The original's are `curve` of crates/kernel-solidcore/src/smlib_sweeps.rs and the
// planar faces of solidcore-kernel.

///|
/// One segment of an outline, as a rational spline over [0, 1] or a line.
priv struct Side {
  knots : Array[Double]
  net : Array[@geom.HPoint]
  straight : Bool
}

///|
fn world(plane : @values.Plane, q : @values.Vec2) -> @values.Vec3 {
  plane.origin + plane.x.scale(q.x) + plane.y.scale(q.y)
}

///|
fn point_of(h : @geom.HPoint) -> @values.Vec3 {
  if h.w == 1.0 {
    v3(h.x, h.y, h.z)
  } else {
    v3(h.x / h.w, h.y / h.w, h.z / h.w)
  }
}

///|
fn check_plane(plane : @values.Plane) -> Unit raise DressError {
  guard plane.origin.is_finite() &&
    plane.x.is_finite() &&
    plane.y.is_finite() &&
    (plane.x.len() - 1.0).abs() <= 1.0e-8 &&
    (plane.y.len() - 1.0).abs() <= 1.0e-8 &&
    plane.x.dot(plane.y).abs() <= 1.0e-8 else {
    raise Refused("profile plane")
  }
}

///|
/// A segment of a sketch as a curve in space.
fn side_of(plane : @values.Plane, seg : @values.Seg2) -> Side raise DressError {
  let n = plane.x.cross(plane.y)
  let bezier = (points : Array[@values.Vec2], weights : Array[Double]) => {
    let knots = Array::make(points.length(), 0.0)
    knots.append(Array::make(points.length(), 1.0))
    let s : Side = {
      knots,
      net: points.mapi((i, q) => {
        weighted(world(plane, q), weights.get(i).unwrap_or(1.0))
      }),
      straight: false,
    }
    s
  }
  match seg {
    Line(a~, b~) => { ..bezier([a, b], [1.0, 1.0]), straight: true, }
    Arc(center~, radius~, start~, sweep~) => {
      guard sweep.abs() <= 2.0 * PI * (1.0 + 1.0e-9) else {
        raise Refused("an arc turns more than once")
      }
      guard sweep.abs() > 1.0e-9 && radius > 1.0e-6 else {
        raise NotCovered("an arc of no length")
      }
      let sweep = fmax(fmin(sweep, 2.0 * PI), -2.0 * PI)
      let spans = (sweep.abs() / (0.5 * PI) - 1.0e-9).ceil().to_int()
      let step = sweep / spans.to_double()
      let c = world(plane, center)
      let at_angle = (a : Double, out : Double) => {
        c +
        (plane.x.scale(@det.cos(a)) + plane.y.scale(@det.sin(a))).scale(
          radius * out,
        )
      }
      let whole = sweep.abs() == 2.0 * PI
      let net : Array[@geom.HPoint] = []
      let knots = [0.0, 0.0]
      let x = plane.x.scale(@det.cos(start)) + plane.y.scale(@det.sin(start))
      let y = (if sweep > 0.0 { n } else { -n }).cross(x)
      for i in 0..<spans {
        let a = start + step * i.to_double()
        net.push(weighted(at_angle(a, 1.0), 1.0))
        let w = @det.cos(0.5 * step)
        net.push(weighted(at_angle(a + 0.5 * step, 1.0 / w), w))
        let k = i.to_double() / spans.to_double()
        knots.push(k)
        if i > 0 {
          knots.push(k)
        }
      }
      knots.append([1.0, 1.0, 1.0])
      if whole {
        {
          knots: quarter_knots(1.0),
          net: circle_net(c, x, y, radius),
          straight: false,
        }
      } else {
        net.push(weighted(at_angle(start + sweep, 1.0), 1.0))
        { knots, net, straight: false, }
      }
    }
    Cubic(p0~, p1~, p2~, p3~) => bezier([p0, p1, p2, p3], [1.0, 1.0, 1.0, 1.0])
    Conic(a~, apex~, b~, w~) => {
      guard w > 1.0e-6 && w < 1.0e6 else {
        raise NotCovered("a conic of an extreme weight")
      }
      bezier([a, apex, b], [1.0, w, 1.0])
    }
    Bezier(points) => {
      guard points.length() >= 2 && points.length() <= 26 else {
        raise Refused("Bézier degree")
      }
      bezier(points, Array::make(points.length(), 1.0))
    }
  }
}

///|
fn Side::degree(self : Side) -> Int32 raise DressError {
  let d = self.knots.length() - self.net.length() - 1
  guard d >= 1 && (self.net.length() - 1) % d == 0 else {
    raise Broken("a segment's knots don't fit its points")
  }
  d
}

///|
/// The segments of a loop on `plane`, in order.
fn sides_of(
  plane : @values.Plane,
  outline : @values.Loop2,
) -> Array[Side] raise DressError {
  let out : Array[Side] = []
  guard outline.segs.length() <= 256 else {
    raise NotCovered("a profile of more than 256 segments")
  }
  for seg in outline.segs {
    out.push(side_of(plane, seg))
  }
  guard !out.is_empty() else { raise Refused("profile has no area") }
  // closed, every point finite
  let first = point_of(at(at(out, 0).net, 0))
  let mut last = first
  let count = out.length()
  for i, s in out {
    for h in s.net {
      guard h.x.is_finite() &&
        h.y.is_finite() &&
        h.z.is_finite() &&
        fmax(h.x.abs(), fmax(h.y.abs(), h.z.abs())) <= 1.0e9 else {
        raise Refused("a profile control point is not finite or out of range")
      }
    }
    guard (point_of(at(s.net, 0)) - last).len() <= 1.0e-6 else {
      raise Refused("the profile is not closed")
    }
    // one point for both segments
    s.net[0] = weighted(last, 1.0)
    last = point_of(at(s.net, s.net.length() - 1))
    if i + 1 == count {
      guard (last - first).len() <= 1.0e-6 else {
        raise Refused("the profile is not closed")
      }
      s.net[s.net.length() - 1] = weighted(first, 1.0)
    }
  }
  out
}

///|
fn Side::curve(self : Side) -> @brep.Curve {
  if self.net.iter().all(h => h.w == 1.0) {
    Spline(knots=self.knots, points=self.net.map(point_of))
  } else {
    RationalSpline(knots=self.knots, homogeneous=self.net)
  }
}

///|
fn Side::first(self : Side) -> @values.Vec3 raise DressError {
  point_of(at(self.net, 0))
}

///|
fn Side::last(self : Side) -> @values.Vec3 raise DressError {
  point_of(at(self.net, self.net.length() - 1))
}

///|
/// The area inside an outline on a plane, positive about `plane`'s normal, and its centroid.
fn area_of(
  plane : @values.Plane,
  sides : Array[Side],
) -> (Double, @values.Vec3) raise DressError {
  let about = at(sides, 0).first()
  let mut area = 0.0
  let mut mx = 0.0
  let mut my = 0.0
  for s in sides {
    let c = s.curve()
    let knots = distinct(s.knots)
    for k in 1..<knots.length() {
      gauss(at(knots, k - 1), at(knots, k), (t, w) => {
        let (p, d) = curve_at(c, t)
        let r = p - about
        let x = r.dot(plane.x)
        let y = r.dot(plane.y)
        let dx = d.dot(plane.x) * w
        let dy = d.dot(plane.y) * w
        area += 0.5 * (x * dy - y * dx)
        mx += 0.5 * x * x * dy
        my -= 0.5 * y * y * dx
      })
    }
  }
  guard area.abs() >= 1.0e-9 else { raise Refused("profile has no area") }
  (area, about + plane.x.scale(mx / area) + plane.y.scale(my / area))
}

///|
/// The two axes the original gives a new plane of normal `n`: the coordinate axis furthest from
/// it, laid flat, and the one square to that.
fn axes_across(
  n : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let tie = 1.0e-9
  let lean = if n.z.abs() <= n.x.abs() + tie && n.z.abs() <= n.y.abs() + tie {
    v3(0.0, 0.0, 1.0)
  } else if n.y.abs() <= n.x.abs() + tie {
    v3(0.0, 1.0, 0.0)
  } else {
    v3(1.0, 0.0, 0.0)
  }
  let x = unit_of(lean - n.scale(n.dot(lean)))
  (x, n.cross(x))
}

///|
/// A cap across edges that all lie on one plane: a square about their control points, a tenth
/// longer than their box's diagonal. `out` is the way it faces; `turned` exchanges its axes, as
/// the original has a cap it made facing the other way.
fn cap_face(
  edges : Array[DEdge],
  uses : Array[(Int32, Bool)],
  through : @values.Vec3,
  out : @values.Vec3,
  turned : Bool,
  from : FaceFrom,
) -> DFace raise DressError {
  let axes = if turned {
    let (x, y) = axes_across(-out)
    (y, x)
  } else {
    axes_across(out)
  }
  cap_on(edges, [uses], through, axes, from)
}

///|
/// The cap on the plane of `axes` through a point, one loop for each list of uses.
fn cap_on(
  edges : Array[DEdge],
  loops : Array[Array[(Int32, Bool)]],
  through : @values.Vec3,
  axes : (@values.Vec3, @values.Vec3),
  from : FaceFrom,
) -> DFace raise DressError {
  let (u, v) = axes
  let rough = @brep.Surface::Plane(origin=through, u_axis=u, v_axis=v)
  let laid = (surface : @brep.Surface) => {
    let all : Array[Array[DUse]] = []
    for uses in loops {
      let list : Array[DUse] = []
      for q in uses {
        list.push({
          edge: q.0,
          forward: q.1,
          pcurve: plane_pcurve(surface, at(edges, q.0)),
        })
      }
      all.push(list)
    }
    all
  }
  let ((u0, u1), (v0, v1)) = around(laid(rough))
  let size = 1.1 * ((u1 - u0) * (u1 - u0) + (v1 - v0) * (v1 - v0)).sqrt()
  let surface = @brep.Surface::Plane(
    origin=through +
      u.scale(0.5 * (u0 + u1) - 0.5 * size) +
      v.scale(0.5 * (v0 + v1) - 0.5 * size),
    u_axis=u,
    v_axis=v,
  )
  {
    surface,
    nurbs: None,
    domain: ((0.0, size), (0.0, size)),
    loops: laid(surface),
    forward: true,
    from,
  }
}
