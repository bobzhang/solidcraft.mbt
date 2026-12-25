// New in this port, not ported: the torus, cone and ball pieces of blends as shapes that a shell
// can move: read from a face's record, moved along their normals, and their net moved with them.
// The original's engine is solidcore-ops/src/offset.rs.

///|
/// A curved face as a shape round an axis or a point.
priv enum RoundShape {
  /// A torus: its centre circle about `axis`.
  Ring(
    center~ : @values.Vec3,
    axis~ : @values.Vec3,
    major~ : Double,
    minor~ : Double,
  )
  Ball(center~ : @values.Vec3, radius~ : Double)
  /// A cone: its radius at `center`, growing by `slope` along `axis`.
  Slope(
    center~ : @values.Vec3,
    axis~ : @values.Vec3,
    radius~ : Double,
    slope~ : Double,
  )
}

///|
fn json_vec(json : Json?) -> @values.Vec3 raise DressError {
  guard json is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    raise NotCovered("a blend with a definition of another form")
  }
  v3(x, y, z)
}

///|
/// The torus of a blend rolled between a flat face and a cylinder, by its definition.
fn torus_of(definition : Json) -> RoundShape raise DressError {
  guard definition is Object(whole) &&
    whole.get("exact_round") is Some(Object(d)) &&
    d.get("net_kind") is Some(String("Torus")) &&
    d.get("radius") is Some(Number(minor, ..)) &&
    d.get("inputs") is Some(Object(inputs)) &&
    d.get("supports") is Some(Array(supports)) else {
    raise NotCovered("a blend that isn't a torus")
  }
  let ball = json_vec(inputs.get("centre"))
  for s in supports {
    if s is Object(s) &&
      s.get("Nurbs") is Some(Object(s)) &&
      s.get("revolution") is Some(Object(r)) {
      let axis = unit_of(
        json_vec(r.get("x_axis")).cross(json_vec(r.get("y_axis"))),
      )
      let origin = json_vec(r.get("origin"))
      let center = origin + axis.scale((ball - origin).dot(axis))
      return Ring(center~, axis~, major=(ball - center).len(), minor~)
    }
  }
  raise NotCovered("a torus between two flat faces")
}

///|
/// The face's shape; `None` for the flat faces and cylinders that `offset.mbt` moves itself.
fn DFace::round_shape(self : DFace) -> RoundShape? raise DressError {
  match self.surface {
    Plane(..) | Cylinder(..) => None
    Blend(definition~) => Some(torus_of(definition))
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      Some(
        Ring(
          center=frame.origin,
          axis=frame.x_axis.cross(frame.y_axis),
          major=major_radius,
          minor=minor_radius,
        ),
      )
    BallPatch(center~, radius~) => Some(Ball(center~, radius~))
    Sphere(frame~, radius~) => Some(Ball(center=frame.origin, radius~))
    Cone(frame~, radius_at_origin~, half_angle~) =>
      Some(
        Slope(
          center=frame.origin,
          axis=frame.x_axis.cross(frame.y_axis),
          radius=radius_at_origin,
          slope=@det.sin(half_angle) / @det.cos(half_angle),
        ),
      )
    _ =>
      raise NotCovered(
        "offsetting a face that is neither flat nor a cylinder, a cone, a torus or a ball",
      )
  }
}

///|
/// The place of the shape nearest to `p`, where there is one alone.
fn RoundShape::foot(self : RoundShape, p : @values.Vec3) -> @values.Vec3? {
  let split = (center : @values.Vec3, axis : @values.Vec3) => {
    let r = p - center
    let up = r.dot(axis)
    let out = r - axis.scale(up)
    (up, out, out.len())
  }
  match self {
    Ball(center~, radius~) => {
      let r = p - center
      guard r.len() > 1.0e-9 else { return None }
      Some(center + r.scale(radius / r.len()))
    }
    Ring(center~, axis~, major~, minor~) => {
      let (_, out, far) = split(center, axis)
      guard far > 1.0e-9 else { return None }
      let core = center + out.scale(major / far)
      let r = p - core
      guard r.len() > 1.0e-9 else { return None }
      Some(core + r.scale(minor / r.len()))
    }
    Slope(center~, axis~, radius~, slope~) => {
      let (up, out, far) = split(center, axis)
      guard far > 1.0e-9 else { return None }
      // the line (radius + slope h, h) in the half plane of p
      let h = (up + slope * (far - radius)) / (1.0 + slope * slope)
      guard radius + slope * h > 0.0 else { return None }
      Some(center + axis.scale(h) + out.scale((radius + slope * h) / far))
    }
  }
}

///|
/// The shape's own outward side at a place on it: away from its centre, centre circle or axis.
fn RoundShape::away(
  self : RoundShape,
  p : @values.Vec3,
) -> @values.Vec3 raise DressError {
  match self {
    Ball(center~, ..) => unit_of(p - center)
    Ring(center~, axis~, major~, ..) => {
      let r = p - center
      let out = unit_of(r - axis.scale(r.dot(axis)))
      unit_of(p - (center + out.scale(major)))
    }
    Slope(center~, axis~, slope~, ..) => {
      let r = p - center
      let out = unit_of(r - axis.scale(r.dot(axis)))
      unit_of(out - axis.scale(slope))
    }
  }
}

///|
/// The shape `by` further out on its own outward side.
fn RoundShape::moved(
  self : RoundShape,
  by : Double,
) -> RoundShape raise DressError {
  match self {
    Ball(center~, radius~) => {
      guard radius + by > 1.0e-6 else {
        raise NotCovered("a wall as thick as a round it follows")
      }
      Ball(center~, radius=radius + by)
    }
    Ring(center~, axis~, major~, minor~) => {
      guard minor + by > 1.0e-6 else {
        raise NotCovered("a wall as thick as a round it follows")
      }
      Ring(center~, axis~, major~, minor=minor + by)
    }
    Slope(center~, axis~, radius~, slope~) =>
      Slope(
        center~,
        axis~,
        radius=radius + by * (1.0 + slope * slope).sqrt(),
        slope~,
      )
  }
}

///|
/// The face's net moved from `from` to `to`, the same parameters on it all along.
fn moved_net(
  net : Array[Array[@geom.HPoint]],
  from : RoundShape,
  to : RoundShape,
) -> Array[Array[@geom.HPoint]] raise DressError {
  let place = (p : @values.Vec3, w : Double) => {
    let h : @geom.HPoint = { x: p.x * w, y: p.y * w, z: p.z * w, w, }
    h
  }
  match (from, to) {
    (Ball(center~, radius~), Ball(radius=after, ..)) =>
      net.map(row => {
        row.map(h => {
          let p = v3(h.x, h.y, h.z).scale(1.0 / h.w) - center
          place(center + p.scale(after / radius), h.w)
        })
      })
    (Ring(center~, axis~, major~, minor~), Ring(minor=after, ..)) => {
      let k = after / minor
      round_net(net, center, axis, (r, h) => (major + (r - major) * k, h * k))
    }
    _ => raise Broken("a shape moved to another kind")
  }
}

///|
/// A net round an axis with each place's (radius, height) taken to another.
fn round_net(
  net : Array[Array[@geom.HPoint]],
  center : @values.Vec3,
  axis : @values.Vec3,
  to : (Double, Double) -> (Double, Double),
) -> Array[Array[@geom.HPoint]] raise DressError {
  let split = (h : @geom.HPoint) => {
    let r = v3(h.x, h.y, h.z).scale(1.0 / h.w) - center
    let up = r.dot(axis)
    (r - axis.scale(up), up)
  }
  // which way the net runs round the axis: heights change only across that
  let (_, h0) = split(at(at(net, 0), 0))
  let mut rows_round = true
  for row in net {
    let (_, a) = split(at(row, 0))
    for h in row {
      if (split(h).1 - a).abs() > 1.0e-9 {
        rows_round = false
      }
    }
  }
  if !rows_round {
    for row in net {
      for j, h in row {
        guard (split(h).1 - split(at(at(net, 0), j)).1).abs() < 1.0e-9 else {
          raise NotCovered("a round face whose net doesn't run round its axis")
        }
      }
    }
  }
  ignore(h0)
  let across = if rows_round { net.length() } else { at(net, 0).length() }
  let round = if rows_round { at(net, 0).length() } else { net.length() }
  let get = (i : Int32, j : Int32) => {
    if rows_round {
      at(at(net, i), j)
    } else {
      at(at(net, j), i)
    }
  }
  // the unit circle's own control points, from the widest section
  let mut widest = 0
  for i in 0..<across {
    if split(get(i, 0)).0.len() > split(get(widest, 0)).0.len() {
      widest = i
    }
  }
  let wide = split(get(widest, 0)).0.len()
  guard wide > 1.0e-9 else { raise Broken("a net on its axis") }
  let made : Array[Array[@geom.HPoint]] = []
  for i in 0..<across {
    let (r, up) = split(get(i, 0))
    let (radius, height) = to(r.len(), up)
    let row : Array[@geom.HPoint] = []
    for j in 0..<round {
      let x = split(get(widest, j)).0.scale(1.0 / wide)
      let w = get(i, j).w
      let p = center + axis.scale(height) + x.scale(radius)
      row.push({ x: p.x * w, y: p.y * w, z: p.z * w, w, })
    }
    made.push(row)
  }
  if rows_round {
    made
  } else {
    let out : Array[Array[@geom.HPoint]] = []
    for j in 0..<round {
      out.push(made.map(row => row[j]))
    }
    out
  }
}

///|
/// Whether a loop runs along the parameters all the way: round the face, or along it.
fn runs_square(loop_ : Array[DUse]) -> Bool {
  loop_
  .iter()
  .all(q => {
    q.pcurve is Spline(points=[a, b], ..) &&
    ((a.x - b.x).abs() < 1.0e-9 || (a.y - b.y).abs() < 1.0e-9)
  })
}

///|
/// A curved face moved out by `delta`, its edges already moved in `out`.
fn Draft::moved_round(
  self : Draft,
  out : Draft,
  i : Int32,
  shape : RoundShape,
  delta : Double,
  from : FaceFrom,
) -> DFace raise DressError {
  let f = at(self.faces, i)
  let one = (0.0, 1.0)
  guard f.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) &&
    f.loops is [loop_] &&
    (f.domain == (one, one) || (shape is Slope(..) && runs_square(loop_))) else {
    raise NotCovered("offsetting part of a round face")
  }
  let (p, su, sv) = surface_at(f.nurbs.unwrap_or(f.surface), 0.5, 0.5)
  let n = unit_of(su.cross(sv))
  let n = if f.forward { n } else { -n }
  let bulge = n.dot(shape.away(p)) > 0.0
  let after = shape.moved(if bulge { delta } else { -delta })
  let net = match (shape, after) {
    (Slope(center~, axis~, ..), Slope(radius~, slope~, ..)) => {
      // each contact circle to its moved edge's height
      let heights : Array[(Double, Double)] = []
      for q in loop_ {
        for t in [0.0, 1.0] {
          let e = at(self.edges, q.edge)
          let g = at(out.edges, q.edge)
          let (a, _) = curve_at(
            e.nurbs.unwrap_or(e.curve),
            e.interval.0 + (e.interval.1 - e.interval.0) * t,
          )
          let (b, _) = curve_at(
            g.nurbs.unwrap_or(g.curve),
            g.interval.0 + (g.interval.1 - g.interval.0) * t,
          )
          heights.push(((a - center).dot(axis), (b - center).dot(axis)))
        }
      }
      let height = (h : Double) => {
        guard place_of(heights, x => (x.0 - h).abs() < 1.0e-9) is Some(k) else {
          raise NotCovered("offsetting a cone past its own edges")
        }
        at(heights, k).1
      }
      let mut lo = @double.infinity
      let mut hi = @double.neg_infinity
      for row in homogeneous {
        for h in row {
          let up = (v3(h.x, h.y, h.z).scale(1.0 / h.w) - center).dot(axis)
          lo = fmin(lo, up)
          hi = fmax(hi, up)
        }
      }
      // A cone a boolean cut keeps the net it had, longer than the face: the ends of the face go
      // to their new heights, and the net along with them.
      let whole = f.domain == (one, one)
      if !whole {
        lo = heights.iter().fold(init=@double.infinity, (m, x) => fmin(m, x.0))
        hi = heights
          .iter()
          .fold(init=@double.neg_infinity, (m, x) => fmax(m, x.0))
        guard hi - lo > 1.0e-9 else {
          raise NotCovered("offsetting part of a round face")
        }
      }
      let (a, b) = (height(lo), height(hi))
      guard b - a > 1.0e-9 else {
        raise NotCovered("walls that leave no room for a cone between them")
      }
      round_net(homogeneous, center, axis, (_, h) => {
        let up = if whole {
          if h - lo < hi - h {
            a
          } else {
            b
          }
        } else {
          a + (h - lo) * ((b - a) / (hi - lo))
        }
        // a cone that ends in its point does so when moved
        let r = radius + slope * up
        (if r.abs() < 1.0e-9 { 0.0 } else { r }, up)
      })
    }
    _ => moved_net(homogeneous, shape, after)
  }
  let surface : @brep.Surface = match after {
    Ball(center~, radius~) => BallPatch(center~, radius~)
    Slope(center~, axis~, radius~, slope~) => {
      guard f.surface is Cone(frame~, half_angle~, ..) else {
        raise Broken("a cone that isn't")
      }
      ignore((center, axis, slope))
      Cone(frame~, radius_at_origin=radius, half_angle~)
    }
    Ring(center~, axis~, major~, minor~) => {
      let (start, _, _) = surface_at(f.nurbs.unwrap_or(f.surface), 0.5, 0.0)
      let r = start - center
      let x_axis = unit_of(r - axis.scale(r.dot(axis)))
      Torus(
        frame={ origin: center, x_axis, y_axis: axis.cross(x_axis), },
        major_radius=major,
        minor_radius=minor,
        tube_start=0.0,
      )
    }
  }
  let list : Array[DUse] = []
  for q in loop_ {
    let e = at(out.edges, q.edge)
    let old = at(self.edges, q.edge)
    list.push({
      ..q,
      pcurve: if q.pcurve is Spline(points=[_, _], ..) {
        let (a, _) = pcurve_at(q.pcurve, old.interval.0)
        let (b, _) = pcurve_at(q.pcurve, old.interval.1)
        straight2(e.interval, a, b)
      } else {
        guard e.interval == old.interval else {
          raise NotCovered("offsetting a ball whose edges run otherwise")
        }
        q.pcurve
      },
    })
  }
  {
    surface,
    nurbs: Some(RationalSpline(u_knots~, v_knots~, homogeneous=net)),
    domain: f.domain,
    loops: [list],
    forward: f.forward,
    from,
  }
}

///|
/// An arc edge between faces of which neither or either is flat, each moved out by its delta:
/// still an arc about the same axis, by where its middle goes.
fn Draft::moved_arc(
  self : Draft,
  edge : Int32,
  faces : (Int32, Int32),
  delta : (Double, Double),
) -> (@values.Vec3, Double, @brep.Frame, Double) raise DressError {
  let e = at(self.edges, edge)
  let curve = e.nurbs.unwrap_or(e.curve)
  let (t0, t1) = e.interval
  let (a, da) = curve_at(curve, t0)
  let (m, dm) = curve_at(curve, 0.5 * (t0 + t1))
  // the circle through the start, along the curve there, and the middle
  let d = unit_of(da)
  let chord = m - a
  let side = chord - d.scale(chord.dot(d))
  guard side.len() > 1.0e-9 else {
    raise NotCovered("offsetting an arc too flat to tell")
  }
  let x = unit_of(side)
  let radius = chord.dot(chord) / (2.0 * side.len())
  let center = a + x.scale(radius)
  for k in 0..<=4 {
    let (p, _) = curve_at(curve, t0 + (t1 - t0) * k.to_double() / 4.0)
    guard ((p - center).len() - radius).abs() < 1.0e-9 * (1.0 + radius) else {
      raise NotCovered("offsetting an edge that is neither straight nor round")
    }
  }
  let axis = unit_of((-x).cross(d))
  let n = self.normal_of(faces.0, edge)
  let o = self.normal_of(faces.1, edge)
  let goes = if (n - o).len() < 1.0e-6 {
    guard (delta.0 - delta.1).abs() < 1.0e-12 else {
      raise NotCovered("an opened face that runs on smoothly into a wall")
    }
    n.scale(delta.0)
  } else {
    let c = n.dot(o)
    let det = 1.0 - c * c
    guard det > 1.0e-9 else { raise NotCovered("a flat corner") }
    n.scale((delta.0 - c * delta.1) / det) +
    o.scale((delta.1 - c * delta.0) / det)
  }
  let out = unit_of(m - center)
  guard goes.dot(unit_of(dm)).abs() < 1.0e-9 else {
    raise NotCovered("offsetting an arc that doesn't stay round its axis")
  }
  let after = radius + goes.dot(out)
  guard after > 1.0e-6 else {
    raise NotCovered("a wall as thick as a round it follows")
  }
  (
    center + axis.scale(goes.dot(axis)),
    after,
    { origin: center, x_axis: -x, y_axis: d, },
    radius,
  )
}
