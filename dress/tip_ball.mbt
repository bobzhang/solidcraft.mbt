// New in this port, not ported: a shell's wall round the point of a cone, a drilled hole's tip.
// The walls run on into each other at an edge, but round a point SolidCraft's wall is a ball's
// (the original's engine is solidcore-ops/src/offset.rs): a cap of it as thick as the wall,
// smooth to the wall of the cone.

///|
/// This body, `source` with each face moved out by its `delta`, with a ball round each point of a
/// cone that would run out to a sharper one further off. The new faces come last.
fn Draft::round_tips(
  self : Draft,
  source : Draft,
  delta : Array[Double],
) -> Draft raise DressError {
  let out : Draft = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  for i, f in source.faces {
    if at(out.faces, i).loops.is_empty() || at(delta, i) == 0.0 {
      continue
    }
    guard f.loops is [[_, _, _] as ring] &&
      f.round_shape() is Some(Slope(center~, axis~, radius~, slope~)) &&
      slope.abs() > 1.0e-9 else {
      continue
    }
    // the point, and from the cone out through it
    let tip = center - axis.scale(radius / slope)
    let mut found : Int32? = None
    for q in ring {
      let v = q.end(source)
      if (at(source.vertices, v).point - tip).len() <
        1.0e-9 * (1.0 + radius.abs()) {
        found = Some(v)
      }
    }
    guard found is Some(v) else { continue }
    let rim = ring.filter(q => {
      let e = source.edges[q.edge].ends
      e.0 == e.1
    })
    guard rim is [rim] &&
      source.hoop(rim.edge, center, axis) is Some(hoop) &&
      hoop.radius > 1.0e-9 else {
      raise NotCovered("a wall round the point of part of a cone")
    }
    let base = center + axis.scale(hoop.up)
    let far = (tip - base).len()
    let d = (tip - base).scale(1.0 / far)
    let after = at(out.vertices, v).point
    let on = (after - tip).dot(d)
    if on <= 0.0 {
      // the wall is inside the cone, with a point of its own
      continue
    }
    let t = at(delta, i).abs()
    // of the angle between the cone's side and its axis
    let side = (far * far + hoop.radius * hoop.radius).sqrt()
    let (sin, cos) = (hoop.radius / side, far / side)
    guard (on * sin - t).abs() < 1.0e-9 * (1.0 + t) else {
      raise Broken("the point of a cone's wall")
    }
    let (wide, up) = (t * cos, t * sin)
    out.cap_tip(i, v, tip, d, wide, up, t)
  }
  out
}

///|
/// The face with its net's straight lines along v: where they run along u, as a round leaves the
/// walls beside it, the two are exchanged.
fn DFace::straight_across(self : DFace) -> DFace {
  guard self.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) &&
    u_knots is [_, _, _, _] &&
    v_knots.length() > 4 &&
    homogeneous is [a, b] &&
    a.length() == b.length() else {
    return self
  }
  let net = Array::makei(a.length(), k => [a[k], b[k]])
  {
    ..self,
    nurbs: Some(
      RationalSpline(u_knots=v_knots, v_knots=u_knots, homogeneous=net),
    ),
    domain: (self.domain.1, self.domain.0),
    loops: self.loops.map(l => {
      l.rev().map(q => { ..q, forward: !q.forward, pcurve: flipped(q.pcurve), })
    }),
    forward: !self.forward,
  }
}

///|
/// Face i's point, vertex `v`, taken off where the cone's radius is `wide`, `up` past the old
/// point along `d`, and a cap of the ball of radius `t` about that point `tip` put on.
fn Draft::cap_tip(
  self : Draft,
  i : Int32,
  v : Int32,
  tip : @values.Vec3,
  d : @values.Vec3,
  wide : Double,
  up : Double,
  t : Double,
) -> Unit raise DressError {
  let f = at(self.faces, i).straight_across()
  guard f.loops is [[_, _, _] as ring] &&
    f.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) &&
    v_knots is [lo, _, hi, _] else {
    raise NotCovered("a wall round the point of part of a cone")
  }
  let whole = (q : DUse) => {
    let e = self.edges[q.edge].ends
    e.0 == e.1
  }
  guard place_of(ring, whole) is Some(k) else {
    raise Broken("a cone without a rim")
  }
  // from the rim on: the rim, the seam to the point, and back
  let ring = rotated(ring, k)
  guard ring is [rim, there, back] &&
    there.edge == back.edge &&
    there.end(self) == v else {
    raise NotCovered("a wall round the point of part of a cone")
  }
  let rim_edge = at(self.edges, rim.edge)
  let seam = at(self.edges, there.edge)
  let (uv, _) = pcurve_at(rim.pcurve, rim_edge.interval.0)
  let (low, high) = {
    let (a, _) = pcurve_at(there.pcurve, seam.interval.0)
    let (b, _) = pcurve_at(there.pcurve, seam.interval.1)
    if there.forward {
      (a, b)
    } else {
      (b, a)
    }
  }
  guard (uv.y - low.y).abs() < 1.0e-9 &&
    ((low.y == lo && high.y == hi) || (low.y == hi && high.y == lo)) else {
    raise NotCovered("a wall round the point of part of a cone")
  }
  let turned = low.y > high.y
  let ball = tip + d.scale(up)
  let axis = (p : @values.Vec3) => {
    let r = p - tip
    r - d.scale(r.dot(d))
  }
  guard rim_edge.curve is Circle(frame~, radius~) &&
    rim_edge.nurbs is Some(RationalSpline(knots~, homogeneous=circle)) else {
    raise NotCovered("a wall round the point of part of a cone")
  }
  let grown = wide / radius
  let place = (h : @geom.HPoint) => {
    let p = ball + axis(v3(h.x / h.w, h.y / h.w, h.z / h.w)).scale(grown)
    let q : @geom.HPoint = { x: p.x * h.w, y: p.y * h.w, z: p.z * h.w, w: h.w, }
    q
  }
  // the circle the cap meets the cone in, along the rim
  let start = at(self.vertices, rim_edge.ends.0)
  let mark = self.vertex(ball + axis(start.point).scale(grown), start.tolerance)
  let hoop = self.edge({
    curve: Circle(frame={ ..frame, origin: ball, }, radius=wide),
    nurbs: Some(RationalSpline(knots~, homogeneous=circle.map(place))),
    interval: rim_edge.interval,
    ends: (mark, mark),
    tolerance: rim_edge.tolerance,
  })
  let old = at(self.vertices, v)
  self.vertices[v] = { ..old, point: tip + d.scale(t), }
  // the cone's seam ends there, over the parameters it had
  let ends = if there.forward {
    (seam.ends.0, mark)
  } else {
    (mark, seam.ends.1)
  }
  let (t0, t1) = seam.interval
  let (a, b) = (
    at(self.vertices, ends.0).point,
    at(self.vertices, ends.1).point,
  )
  let run = (b - a).scale(1.0 / (t1 - t0))
  let from = a - run.scale(t0)
  self.edges[there.edge] = {
    ..seam,
    curve: Line(start=from, end=from + run),
    nurbs: None,
    ends,
  }
  // the cap's own seam, from the circle over to the point. Half its angle: the middle control
  // point is where the tangents at the two ends meet
  let turn = 0.5 * @det.atan2(wide, up)
  let (weight, corner) = (@det.cos(turn), t * @det.sin(turn) / @det.cos(turn))
  let point = (p : @values.Vec3, w : Double) => {
    let q : @geom.HPoint = { x: p.x * w, y: p.y * w, z: p.z * w, w, }
    q
  }
  let side = axis(start.point).scale(1.0 / radius)
  let arc = self.edge({
    curve: Circle(
      frame={
        origin: tip,
        x_axis: (side.scale(wide) + d.scale(up)).scale(1.0 / t),
        y_axis: (d.scale(wide) - side.scale(up)).scale(1.0 / t),
      },
      radius=t,
    ),
    nurbs: Some(
      RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
        point(at(self.vertices, mark).point, 1.0),
        point(tip + side.scale(corner) + d.scale(t), weight),
        point(tip + d.scale(t), 1.0),
      ]),
    ),
    interval: (0.0, 1.0),
    ends: (mark, v),
    tolerance: seam.tolerance,
  })
  let net : Array[Array[@geom.HPoint]] = []
  let cap : Array[Array[@geom.HPoint]] = []
  for row in homogeneous {
    let foot = at(row, if turned { 1 } else { 0 })
    let r = axis(v3(foot.x / foot.w, foot.y / foot.w, foot.z / foot.w))
    let there = (r_ : Double, z : Double, w : Double) => {
      let p = tip + d.scale(z) + r.scale(r_ / radius)
      point(p, foot.w * w)
    }
    let end = there(wide, up, 1.0)
    net.push(if turned { [end, foot] } else { [foot, end] })
    cap.push([end, there(corner, t, weight), there(0.0, t, 1.0)])
  }
  let (u0, u1) = (
    low.x,
    {
      let (a, _) = pcurve_at(back.pcurve, seam.interval.0)
      a.x
    },
  )
  // the circle's pcurve, over the rim's parameters at another height
  let along = (y : Double) => {
    let (a, _) = pcurve_at(rim.pcurve, rim_edge.interval.0)
    let (b, _) = pcurve_at(rim.pcurve, rim_edge.interval.1)
    straight2(rim_edge.interval, v2(a.x, y), v2(b.x, y))
  }
  self.faces[i] = {
    ..f,
    nurbs: Some(RationalSpline(u_knots~, v_knots~, homogeneous=net)),
    loops: [
      [
        rim,
        there,
        { edge: hoop, forward: !rim.forward, pcurve: along(high.y), },
        back,
      ],
    ],
  }
  // (over [0, 1] across, away from the circle: the other way round where the cone's runs so)
  let cap_net : @brep.Surface = RationalSpline(
    u_knots~,
    v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    homogeneous=if turned {
      cap.map(row => [row[2], row[1], row[0]])
    } else {
      cap
    },
  )
  let (near, over) = if turned { (1.0, 0.0) } else { (0.0, 1.0) }
  let rise = (u : Double) => straight2((0.0, 1.0), v2(u, near), v2(u, over))
  self.faces.push({
    surface: BallPatch(center=tip, radius=t),
    nurbs: Some(cap_net),
    domain: (f.domain.0, (0.0, 1.0)),
    loops: [
      [
        { edge: hoop, forward: rim.forward, pcurve: along(near), },
        { edge: arc, forward: true, pcurve: rise(u0), },
        { edge: arc, forward: false, pcurve: rise(u1), },
      ],
    ],
    forward: f.forward,
    from: f.from,
  })
}
