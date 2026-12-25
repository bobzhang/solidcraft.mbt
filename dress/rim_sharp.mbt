// New in this port, not ported: the round or the bevel all round a hole's or a post's rim that a
// wall at least as thick as it leaves nothing of is taken off before the body is moved, so that
// the cavity has a sharp rim there, as SolidCraft's has. The original's engine is
// solidcore-ops/src/offset.rs ("collapsed" faces); `sharpened` does the same between straight edges.

///|
/// A whole circle about an axis: how far up its plane is, and its radius.
priv struct Hoop {
  up : Double
  radius : Double
}

///|
/// The edge as a whole circle about the axis through `center`, if it is one.
fn Draft::hoop(
  self : Draft,
  edge : Int32,
  center : @values.Vec3,
  axis : @values.Vec3,
) -> Hoop? raise DressError {
  let e = at(self.edges, edge)
  guard e.ends.0 == e.ends.1 && e.curve is Circle(frame~, radius~) else {
    return None
  }
  let slack = 1.0e-9 * (1.0 + radius)
  let r = frame.origin - center
  let up = r.dot(axis)
  guard (r - axis.scale(up)).len() < slack &&
    frame.x_axis.dot(axis).abs() < 1.0e-9 &&
    frame.y_axis.dot(axis).abs() < 1.0e-9 else {
    return None
  }
  Some({ up, radius, })
}

///|
/// The two whole circles of a face that runs all round between them, closed along one seam.
fn Draft::two_rims(self : Draft, face : Int32) -> (Int32, Int32)? {
  guard self.faces.get(face) is Some({ loops: [[_, _, _, _] as ring], .. }) else {
    return None
  }
  let once = ring.filter(q => {
    ring.iter().filter(p => p.edge == q.edge).count() == 1
  })
  guard once is [a, b] else { return None }
  Some((a.edge, b.edge))
}

///|
/// A round or a bevel all round a rim that dies: when, in parts of the whole way its faces go,
/// the faces and edges on its two sides, and where those faces meet without it.
priv struct DeadRim {
  when_ : Double
  sides : Array[(Int32, Int32)]
  meet : Hoop
  center : @values.Vec3
  axis : @values.Vec3
}

///|
/// The body without the rounds and bevels all round a rim, between flat faces, cylinders and
/// cones about one axis, that die when each face i moves out by `delta[i]`: the faces beside one
/// run on until they meet. Every index is kept; what is gone has no loops and no uses.
fn Draft::rims_sharpened(
  self : Draft,
  delta : Array[Double],
) -> Draft raise DressError {
  let mut out = self
  // the one that dies first goes first: another may die, or live, only without it
  for _ in 0..<self.faces.length() {
    let mut first : (Int32, DeadRim)? = None
    for i in 0..<out.faces.length() {
      if out.dead_rim(i, delta) is Some(rim) &&
        (first is None || (first is Some((_, f)) && rim.when_ < f.when_)) {
        first = Some((i, rim))
      }
    }
    guard first is Some((i, rim)) else { break }
    out = out.without_rim(i, rim)
  }
  out
}

///|
fn Draft::dead_rim(
  self : Draft,
  face : Int32,
  delta : Array[Double],
) -> DeadRim? raise DressError {
  let f = at(self.faces, face)
  if f.surface is (Plane(..) | Cylinder(..)) {
    return None
  }
  guard self.two_rims(face) is Some((a, b)) else { return None }
  let (center, axis, minor) = match f.round_shape() {
    Some(Ring(center~, axis~, minor~, ..)) => (center, axis, Some(minor))
    Some(Slope(center~, axis~, ..)) => (center, axis, None)
    _ => return None
  }
  let axis = unit_of(axis)
  let sides : Array[(Int32, Int32)] = []
  let hoops : Array[Hoop] = []
  for e in [a, b] {
    let (g, h) = self.edge_faces(e)
    let i = if g == face { h } else { g }
    guard i != face && self.hoop(e, center, axis) is Some(hoop) else {
      return None
    }
    match at(self.faces, i).surface {
      Plane(..) => {
        guard self.flat_face(i).1.cross(axis).len() < 1.0e-9 else {
          return None
        }
      }
      Cylinder(..) => ()
      _ =>
        if !(at(self.faces, i).round_shape() is Some(Slope(..))) {
          return None
        }
    }
    sides.push((i, e))
    hoops.push(hoop)
  }
  // the line of a face in the half plane through the axis, and by how much it moves
  let line = (i : Int32, k : Int32) => {
    let e = at(sides, k).1
    let x = at(hoops, k)
    let edge = at(self.edges, e)
    let middle = 0.5 * (edge.interval.0 + edge.interval.1)
    let (p, _) = curve_at(edge.nurbs.unwrap_or(edge.curve), middle)
    let r = p - center
    let r = unit_of(r - axis.scale(r.dot(axis)))
    let n = self.normal_of(i, e)
    let n = v2(n.dot(r), n.dot(axis))
    (n, n.x * x.radius + n.y * x.up, at(delta, i))
  }
  let cross = (
    l : (@values.Vec2, Double, Double),
    m : (@values.Vec2, Double, Double),
    far : Double,
  ) => {
    let det = l.0.x * m.0.y - l.0.y * m.0.x
    if det.abs() < 1.0e-6 {
      None
    } else {
      let (c, d) = (l.1 + far * l.2, m.1 + far * m.2)
      Some(v2((c * m.0.y - d * l.0.y) / det, (l.0.x * d - m.0.x * c) / det))
    }
  }
  let one = line(at(sides, 0).0, 0)
  let two = line(at(sides, 1).0, 1)
  let when_ = match minor {
    Some(radius) => {
      guard f.dies(at(delta, face)) else { return None }
      // smooth on both sides, or it isn't a round between them
      for s in sides {
        guard (self.normal_of(face, s.1) - self.normal_of(s.0, s.1)).len() <
          1.0e-6 else {
          return None
        }
      }
      radius / at(delta, face).abs()
    }
    None => {
      let own = line(face, 0)
      guard cross(one, own, 1.0) is Some(from) &&
        cross(own, two, 1.0) is Some(to) else {
        return None
      }
      let run = v2(
        at(hoops, 1).radius - at(hoops, 0).radius,
        at(hoops, 1).up - at(hoops, 0).up,
      )
      let wide = (run.x * run.x + run.y * run.y).sqrt()
      let left = ((to.x - from.x) * run.x + (to.y - from.y) * run.y) / wide
      guard left <= 1.0e-6 else { return None }
      wide / (wide - left)
    }
  }
  guard cross(one, two, 0.0) is Some(p) && p.x > 1.0e-6 else { return None }
  let mut meet : Hoop = { up: p.y, radius: p.x, }
  for k, s in sides {
    match at(self.faces, s.0).surface {
      Plane(..) => meet = { ..meet, up: at(hoops, k).up, }
      Cylinder(..) => meet = { ..meet, radius: at(hoops, k).radius, }
      _ => ()
    }
  }
  Some({ when_, sides, meet, center, axis, })
}

///|
fn Draft::without_rim(
  self : Draft,
  face : Int32,
  rim : DeadRim,
) -> Draft raise DressError {
  let out : Draft = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  let { sides, meet, center, axis, .. } = rim
  let place = center + axis.scale(meet.up)
  // the edge that stays: a wall's, which its parameters run along
  let k = if at(self.faces, at(sides, 0).0).surface is Plane(..) {
    1
  } else {
    0
  }
  let kept = at(sides, k).1
  let e = at(self.edges, kept)
  guard e.curve is Circle(frame~, radius=was) else {
    raise Broken("a rim that isn't round")
  }
  let grown = meet.radius / was
  let old = frame.origin
  let goes = (x : @values.Vec3) => place + (x - old).scale(grown)
  let v = e.ends.0
  let vertex = at(self.vertices, v)
  out.vertices[v] = { ..vertex, point: goes(vertex.point), }
  out.edges[kept] = {
    ..e,
    curve: Circle(frame={ ..frame, origin: place, }, radius=meet.radius),
    nurbs: match e.nurbs {
      Some(RationalSpline(knots~, homogeneous~)) =>
        Some(
          RationalSpline(
            knots~,
            homogeneous=homogeneous.map(h => {
              let x = goes(v3(h.x / h.w, h.y / h.w, h.z / h.w))
              let q : @geom.HPoint = {
                x: x.x * h.w,
                y: x.y * h.w,
                z: x.z * h.w,
                w: h.w,
              }
              q
            }),
          ),
        )
      None => None
      _ => raise NotCovered("a rim of another form")
    },
  }
  let start = (i : Int32) => {
    let g = at(self.edges, i)
    let (x, d) = curve_at(g.nurbs.unwrap_or(g.curve), g.interval.0)
    let r = x - center
    (unit_of(r - axis.scale(r.dot(axis))), axis.dot(r.cross(d)) > 0.0)
  }
  let base = start(kept)
  for s in sides {
    let (i, lip) = s
    let own = at(self.faces, i)
    let here = start(lip)
    if own.surface is Plane(..) {
      let loops : Array[Array[DUse]] = []
      for l in own.loops {
        if !l.iter().any(q => q.edge == lip) {
          loops.push(l)
          continue
        }
        guard l is [q] else { raise NotCovered("a rim of more edges than one") }
        loops.push([
          {
            edge: kept,
            forward: (here.1 == base.1) == q.forward,
            pcurve: plane_pcurve(own.surface, at(out.edges, kept)),
          },
        ])
      }
      check_loops_apart(loops)
      out.faces[i] = { ..own, loops, }
      continue
    }
    // a wall: its net and its seam run on to the new rim, over the parameters they had
    guard (here.0 - base.0).len() < 1.0e-9 &&
      here.1 == base.1 &&
      at(self.edges, lip).interval == e.interval else {
      raise NotCovered("walls round one axis with their seams apart")
    }
    guard self.two_rims(i) is Some((p, q)) &&
      (p == lip || q == lip) &&
      own.loops is [ring] else {
      raise NotCovered("a wall with a hole in it beside a rim")
    }
    let foot = if p == lip { q } else { p }
    guard self.hoop(foot, center, axis) is Some(low) &&
      self.hoop(lip, center, axis) is Some(high) else {
      raise NotCovered("a wall that doesn't end square to its axis")
    }
    let run = v2(high.radius - low.radius, high.up - low.up)
    let to = v2(meet.radius - low.radius, meet.up - low.up)
    let k = (to.x * run.x + to.y * run.y) / (run.x * run.x + run.y * run.y)
    guard k > 1.0e-6 else {
      raise NotCovered("a wall that ends before the next one")
    }
    let was = at(self.edges, lip).ends.0
    let loops = [
      ring.map(q => if q.edge == lip { { ..q, edge: kept, } } else { q }),
    ]
    for q in ring {
      if q.edge == lip || q.edge == foot {
        continue
      }
      let seam = at(self.edges, q.edge)
      guard seam.nurbs.unwrap_or(seam.curve) is (Line(..) | Spline(_)) &&
        (seam.ends.0 == was) != (seam.ends.1 == was) else {
        raise NotCovered("a wall with a seam that isn't straight")
      }
      let ends = if seam.ends.0 == was {
        (v, seam.ends.1)
      } else {
        (seam.ends.0, v)
      }
      let (t0, t1) = seam.interval
      out.edges[q.edge] = {
        ..seam,
        ends,
        curve: Spline(knots=[t0, t0, t1, t1], points=[
          at(out.vertices, ends.0).point,
          at(out.vertices, ends.1).point,
        ]),
        nurbs: None,
      }
    }
    let (net, domain) = own.longer(e.interval.0, lip, foot, k)
    out.faces[i] = { ..own, loops, nurbs: Some(net), domain, }
  }
  out.faces[face] = { ..at(self.faces, face), loops: [], }
  out
}

///|
/// A straight-ruled wall's net run on from the rim `foot` through the rim `lip` to `k` times as
/// far, its parameters as they were at both rims and ending there. And its domain.
fn DFace::longer(
  self : DFace,
  start : Double,
  lip : Int32,
  foot : Int32,
  k : Double,
) -> (@brep.Surface, ((Double, Double), (Double, Double))) raise DressError {
  guard self.nurbs is Some(RationalSpline(v_knots~, ..)) else {
    raise NotCovered("a wall without its spline form")
  }
  let turned = v_knots.length() != 4
  let f = if turned { self.turned() } else { self }
  guard f.nurbs is Some(net) && f.loops is [turned_ring] else {
    raise NotCovered("a wall without its spline form")
  }
  // where along the wall each rim is
  let height = (edge : Int32) => {
    guard place_of(turned_ring, q => q.edge == edge) is Some(i) else {
      raise Broken("a wall without its rim")
    }
    let (uv, _) = pcurve_at(at(turned_ring, i).pcurve, start)
    uv.y
  }
  let a = height(foot)
  let b = height(lip)
  guard (b - a).abs() > 1.0e-12 && net is RationalSpline(u_knots~, ..) else {
    raise NotCovered("a wall whose spline form isn't straight along it")
  }
  let far = a + k * (b - a)
  let long = if a < b { along_v(net, a, far) } else { along_v(net, far, a) }
  guard long is RationalSpline(homogeneous~, ..) else {
    raise Broken("a wall of another form")
  }
  let (lo, hi) = if a < b { (a, b) } else { (b, a) }
  let made : @brep.Surface = RationalSpline(
    u_knots~,
    v_knots=[lo, lo, hi, hi],
    homogeneous~,
  )
  let whole = { ..f, nurbs: Some(made), domain: (f.domain.0, (lo, hi)), }
  let whole = if turned { whole.turned() } else { whole }
  guard whole.nurbs is Some(made) else {
    raise Broken("a wall of another form")
  }
  (made, whole.domain)
}
