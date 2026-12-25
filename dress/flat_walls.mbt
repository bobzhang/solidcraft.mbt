// New in this port, not ported: walls that a sweep or a loft records as free surfaces although
// they are flat, as those of a bar swept along a path in one plane. For a blend beside them they
// are read as the planes that they are. And how a free wall is carried on past its ends for a
// blend.

///|
/// The plane a free surface lies in, all its control points within 1e-12 of its size, with the
/// surface's own side; None for another surface.
fn plane_under(surface : @brep.Surface) -> @brep.Surface? raise DressError {
  let net = match surface {
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) => {
      let net : Array[Array[@values.Vec3]] = []
      for row in homogeneous {
        guard row.iter().all(h => h.w > 0.0) else { return None }
        net.push(row.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w)))
      }
      net
    }
    _ => return None
  }
  let (us, vs) = surface_breaks(surface)
  guard us is [u0, .., u1] && vs is [v0, .., v1] else { return None }
  let (origin, su, sv) = surface_at(surface, 0.5 * (u0 + u1), 0.5 * (v0 + v1))
  let normal = su.cross(sv)
  guard normal.len() > 1.0e-9 * su.len() * sv.len() && su.len() > 0.0 else {
    return None
  }
  let normal = unit_of(normal)
  let mut size = 0.0
  let mut off = 0.0
  for row in net {
    for p in row {
      size = fmax(size, (p - origin).len())
      off = fmax(off, (p - origin).dot(normal).abs())
    }
  }
  guard off <= 1.0e-12 * (1.0 + size) else { return None }
  // (it must not turn over anywhere)
  for j in 0..<=8 {
    for k in 0..<=8 {
      let (_, a, b) = surface_at(
        surface,
        u0 + (u1 - u0) * j.to_double() / 8.0,
        v0 + (v1 - v0) * k.to_double() / 8.0,
      )
      guard a.cross(b).dot(normal) > 0.0 else { return None }
    }
  }
  let u_axis = unit_of(su - normal.scale(su.dot(normal)))
  Some(Plane(origin~, u_axis~, v_axis=normal.cross(u_axis)))
}

///|
/// The body with the flat ones among the free faces at the picked edges as planes, or None where
/// there are none; every index stays.
fn with_walls_flat(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
) -> @brep.Brep? raise DressError {
  let ends : Array[Int32] = []
  for c in cuts {
    let (a, b) = at(body.edges, c.1).vertices
    ends.push(a)
    ends.push(b)
  }
  let near = (l : @brep.Loop) => {
    l is Edges(edges=uses) &&
    uses
    .iter()
    .any(q => {
      body.edges.get(q.edge) is Some(e) &&
      (ends.contains(e.vertices.0) || ends.contains(e.vertices.1))
    })
  }
  let mut any = false
  let faces = body.faces.copy()
  for i, f in body.faces {
    guard f.nurbs is None &&
      f.loops.iter().any(near) &&
      plane_under(f.surface) is Some(plane) else {
      continue
    }
    let mut low = v2(@double.infinity, @double.infinity)
    let mut high = v2(-@double.infinity, -@double.infinity)
    let loops : Array[@brep.Loop] = []
    for l in f.loops {
      guard l is Edges(edges=uses) else { return None }
      loops.push(
        Edges(
          edges=uses.map(q => {
            let e = at(body.edges, q.edge)
            let pcurve = plane_pcurve(plane, {
              curve: e.curve,
              nurbs: e.nurbs,
              interval: e.interval,
              ends: e.vertices,
              tolerance: e.tolerance,
            })
            for k in 0..<=16 {
              let (p, _) = pcurve_at(
                pcurve,
                e.interval.0 +
                (e.interval.1 - e.interval.0) * k.to_double() / 16.0,
              )
              low = v2(fmin(low.x, p.x), fmin(low.y, p.y))
              high = v2(fmax(high.x, p.x), fmax(high.y, p.y))
            }
            { ..q, pcurve, }
          }),
        ),
      )
    }
    faces[i] = {
      surface: plane,
      nurbs: None,
      domain: ((low.x, high.x), (low.y, high.y)),
      loops,
    }
    any = true
  }
  if any {
    Some({ ..body, faces, })
  } else {
    None
  }
}

///|
/// The surface carried on past its sides where u is least and most, `u` how far: by its own
/// polynomials, or straight on where its last piece is short beside that: carried so far, the
/// polynomial of a short piece shoots away and folds.
fn surface_beyond(
  surface : @brep.Surface,
  u : Double,
) -> @brep.Surface? raise DressError {
  let (us, vs, net) = match surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.map(p => weighted(p, 1.0))))
    _ => return None
  }
  let n = net.length()
  let degree = us.length() - n - 1
  let own = distinct(us)
  guard degree >= 1 && own.length() >= 2 else { return None }
  let first = at(own, 1) - at(own, 0)
  let last = at(own, own.length() - 1) - at(own, own.length() - 2)
  if fmin(first, last) >= 0.25 * u {
    return widened_surface(surface, u)
  }
  let (a, b) = (at(own, 0), at(own, own.length() - 1))
  // only where all of the knots at its ends are there
  guard at(us, degree) == a && at(us, n) == b else { return None }
  // the places of a straight piece from the row `from`, away from the row `next`
  let line = (
    from : Array[@geom.HPoint],
    next : Array[@geom.HPoint],
    h : Double,
  ) => {
    Array::makei(degree, i => {
      let far = -u * (i + 1).to_double() / h
      from.mapi((j, p) => {
        let q = at(next, j)
        let out : @geom.HPoint = {
          x: p.x + (q.x - p.x) * far,
          y: p.y + (q.y - p.y) * far,
          z: p.z + (q.z - p.z) * far,
          w: p.w + (q.w - p.w) * far,
        }
        out
      })
    })
  }
  let before = line(at(net, 0), at(net, 1), first)
  before.rev_in_place()
  let after = line(at(net, n - 1), at(net, n - 2), last)
  let inner = us[degree + 1:n].to_owned()
  let knots = [
    ..Array::make(degree + 1, a - u),
    ..Array::make(degree, a),
    ..inner,
    ..Array::make(degree, b),
    ..Array::make(degree + 1, b + u),
  ]
  let rows = [..before, ..net, ..after]
  // (a weight may run out)
  guard rows.iter().all(r => r.iter().all(p => p.w > 0.0)) else { return None }
  Some(RationalSpline(u_knots=knots, v_knots=vs, homogeneous=rows))
}
