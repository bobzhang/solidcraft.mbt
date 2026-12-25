// New in this port, not ported: a body with each face moved along its normal, faces, edges and
// vertices keeping their places. The original's engine is solidcore-ops/src/offset.rs, which
// also makes and removes edges; here a body that would need that is refused.

///|
/// The outward normals of the faces round a vertex.
fn Draft::normals_at(
  self : Draft,
) -> Array[Array[(Int32, @values.Vec3)]] raise DressError {
  let out : Array[Array[(Int32, @values.Vec3)]] = self.vertices.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        let v = q.end(self)
        let list = at(out, v)
        if list.iter().any(x => x.0 == i) {
          continue
        }
        let (t0, t1) = at(self.edges, q.edge).interval
        let (uv, _) = pcurve_at(q.pcurve, if q.forward { t1 } else { t0 })
        let (_, su, sv) = surface_at(f.nurbs.unwrap_or(f.surface), uv.x, uv.y)
        // a net that closes to a point here leaves the direction to the other faces
        let across = su.cross(sv)
        if across.len() < 1.0e-9 * (1.0 + su.len() + sv.len()) {
          continue
        }
        let n = unit_of(across)
        list.push((i, if f.forward { n } else { -n }))
      }
    }
  }
  out
}

///|
/// Where a vertex goes when each face round it moves by its `delta`.
fn moved_vertex(
  point : @values.Vec3,
  faces : Array[(Int32, @values.Vec3)],
  delta : Array[Double],
) -> @values.Vec3 raise DressError {
  // faces that meet smoothly here count once
  let planes : Array[(@values.Vec3, Double)] = []
  for f in faces {
    let d = at(delta, f.0)
    let mut known = false
    for p in planes {
      if (p.0 - f.1).len() < 1.0e-7 {
        guard (p.1 - d).abs() < 1.0e-12 else {
          raise NotCovered("an opened face that runs on smoothly into a wall")
        }
        known = true
      }
    }
    if !known {
      planes.push((f.1, d))
    }
  }
  match planes {
    [a, b, c] => planes_meet(point, a, b, c)
    [a, b] => {
      let c = a.0.dot(b.0)
      guard c.abs() < 1.0 - 1.0e-9 else { raise NotCovered("a flat corner") }
      let det = 1.0 - c * c
      point +
      a.0.scale((a.1 - c * b.1) / det) +
      b.0.scale((b.1 - c * a.1) / det)
    }
    [a] => point + a.0.scale(a.1)
    [a, b, c, ..] => {
      // more planes than needed, as round a point where a round closes: they must agree
      let p = planes_meet(point, a, b, c)
      for q in planes {
        guard ((p - point).dot(q.0) - q.1).abs() < 1.0e-9 else {
          raise NotCovered("a corner that comes apart when its faces move")
        }
      }
      p
    }
    _ => raise NotCovered("a corner without faces")
  }
}

///|
/// Where a corner goes whose two walls stay and all but run on into each other, as a flat side
/// drawn a hair past where a round one begins: along the edge between them. Where they cross says
/// little there. `None` for any other corner.
fn Draft::along_its_edge(
  self : Draft,
  vertex : Int32,
  users : Array[Array[Int32]],
  faces : Array[(Int32, @values.Vec3)],
  delta : Array[Double],
) -> @values.Vec3? raise DressError {
  guard faces.filter(f => at(delta, f.0) != 0.0) is [(foot, n)] else {
    return None
  }
  for i, e in self.edges {
    guard (e.ends.0 == vertex || e.ends.1 == vertex) &&
      e.nurbs.unwrap_or(e.curve) is (Line(..) | Spline(_)) &&
      at(users, i) is [f, g] &&
      f != g &&
      faces.filter(x => x.0 == f || x.0 == g) is [a, b] &&
      at(delta, f) == 0.0 &&
      at(delta, g) == 0.0 else {
      continue
    }
    let lean = a.1.cross(b.1).len()
    guard lean > 1.0e-7 && lean < 0.05 else { return None }
    // (the corner itself may lie a little beside the edge's line)
    let line = e.nurbs.unwrap_or(e.curve)
    let (p, _) = curve_at(line, e.interval.0)
    let (q, _) = curve_at(line, e.interval.1)
    let along = unit_of(q - p)
    let up = along.dot(n)
    guard up.abs() > 0.5 else { return None }
    let start = if e.ends.0 == vertex { p } else { q }
    return Some(start + along.scale(at(delta, foot) / up))
  }
  None
}

///|
/// Whether two walls all but run on into each other: a flat side drawn a hair past where a round
/// one begins. Such a corner is known no better than the hair is long.
fn Draft::has_a_hair(self : Draft) -> Bool raise DressError {
  for i, e in self.edges {
    guard e.nurbs.unwrap_or(e.curve) is (Line(..) | Spline(_)) else { continue }
    // (a round wall's own seam has the wall on both its sides)
    let (a, b) = self.edge_faces(i) catch { _ => continue }
    let lean = self.normal_of(a, i).cross(self.normal_of(b, i)).len()
    if lean > 1.0e-7 && lean < 0.05 {
      return true
    }
  }
  false
}

///|
/// An arc of one span with 1 for the weights at its ends: the same arc run through evenly, as
/// the walls' nets are. A piece cut from a longer arc has other weights there.
fn evened(net : Array[@geom.HPoint]) -> Array[@geom.HPoint] {
  guard net is [a, b, c] && a.w > 0.0 && c.w > 0.0 && (a.w != 1.0 || c.w != 1.0) else {
    return net
  }
  let by = (p : @geom.HPoint, k : Double) => {
    let q : @geom.HPoint = { x: p.x * k, y: p.y * k, z: p.z * k, w: p.w * k, }
    q
  }
  [by(a, 1.0 / a.w), by(b, 1.0 / (a.w * c.w).sqrt()), by(c, 1.0 / c.w)]
}

///|
/// A spline surface straight along v, over another range of v.
fn along_v(
  surface : @brep.Surface,
  lo : Double,
  hi : Double,
) -> @brep.Surface raise DressError {
  guard surface is RationalSpline(u_knots~, v_knots~, homogeneous~) &&
    v_knots is [a, _, b, _] &&
    b > a else {
    raise NotCovered("a cylinder whose spline form isn't straight along v")
  }
  let net : Array[Array[@geom.HPoint]] = []
  for row in homogeneous {
    let p = at(row, 0)
    let q = at(row, 1)
    let place = (v : Double) => {
      let s = (v - a) / (b - a)
      if s == 0.0 {
        p
      } else if s == 1.0 {
        q
      } else {
        let h : @geom.HPoint = {
          x: p.x + (q.x - p.x) * s,
          y: p.y + (q.y - p.y) * s,
          z: p.z + (q.z - p.z) * s,
          w: p.w,
        }
        h
      }
    }
    net.push([place(lo), place(hi)])
  }
  RationalSpline(u_knots~, v_knots=[lo, lo, hi, hi], homogeneous=net)
}

///|
/// Where the point of a cone goes when the cone moves by its `delta`, if the vertex is one.
fn Draft::moved_point(
  self : Draft,
  vertex : Int32,
  delta : Array[Double],
) -> @values.Vec3? raise DressError {
  let here = at(self.vertices, vertex).point
  let mut found : @values.Vec3? = None
  for i, f in self.faces {
    if !f.loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(q => {
          let e = self.edges[q.edge].ends
          e.0 == vertex || e.1 == vertex
        })
      }) {
      continue
    }
    guard found is None &&
      f.round_shape() is Some(Slope(center~, axis~, radius~, slope~) as shape) &&
      slope.abs() > 1.0e-9 else {
      return None
    }
    let place = (r : Double) => center - axis.scale(r / slope)
    guard (place(radius) - here).len() < 1.0e-9 * (1.0 + radius.abs()) else {
      return None
    }
    let ((u0, u1), (v0, v1)) = f.domain
    let (p, su, sv) = surface_at(
      f.nurbs.unwrap_or(f.surface),
      0.5 * (u0 + u1),
      0.5 * (v0 + v1),
    )
    let bulge = (su.cross(sv).dot(shape.away(p)) > 0.0) == f.forward
    let by = if bulge { at(delta, i) } else { -at(delta, i) }
    found = Some(place(radius + by * (1.0 + slope * slope).sqrt()))
  }
  found
}

///|
/// The body with face i moved out by `delta[i]`, every index kept. Flat faces and whole or
/// tangent cylinders; `reach`: how much further than its source an edge's own line runs; `tips`:
/// the points of cones move too, for `round_tips` to finish.
fn Draft::moved(
  self : Draft,
  delta : Array[Double],
  reach : Double,
  from : (Int32) -> FaceFrom,
  tips~ : Bool = false,
) -> Draft raise DressError {
  let self = self.sharpened(delta)
  let out = Draft::new(self.tolerance)
  let round_vertex = self.normals_at()
  let place = 2.0e-5
  // the corners of a mitre between two like rounds go straight to where their axes meet
  let mitred : Array[@values.Vec3?] = self.vertices.map(_ => None)
  let users : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        at(users, q.edge).push(i)
      }
    }
  }
  for e, edge in self.edges {
    guard edge.nurbs.unwrap_or(edge.curve) is RationalSpline(..) &&
      at(users, e) is [f, g] else {
      continue
    }
    guard self.mitre((f, g)) is Some(center) &&
      at(delta, f) == at(delta, g) &&
      at(self.faces, f).surface is Cylinder(radius~, ..) else {
      continue
    }
    let by = if self.bulges(f) { at(delta, f) } else { -at(delta, f) }
    for v in [edge.ends.0, edge.ends.1] {
      let p = at(self.vertices, v).point
      mitred[v] = Some(center + (p - center).scale((radius + by) / radius))
    }
  }
  for i, v in self.vertices {
    if at(round_vertex, i).is_empty() {
      if tips && self.moved_point(i, delta) is Some(p) {
        ignore(out.vertex(p, fmin(v.tolerance, place)))
        continue
      }
      ignore(out.vertex(v.point, v.tolerance))
      continue
    }
    if at(mitred, i) is Some(p) &&
      at(round_vertex, i)
      .iter()
      .all(f => at(self.faces, f.0).surface is Cylinder(..)) {
      ignore(out.vertex(p, fmin(v.tolerance, place)))
      continue
    }
    let to = match self.along_its_edge(i, users, at(round_vertex, i), delta) {
      Some(p) => p
      None => moved_vertex(v.point, at(round_vertex, i), delta)
    }
    ignore(out.vertex(to, fmin(v.tolerance, place)))
  }
  // each cylinder's radius after, over its radius before
  let scale : Array[Double] = []
  for i, f in self.faces {
    if f.loops.is_empty() {
      scale.push(1.0)
      continue
    }
    match f.surface {
      Plane(..) => scale.push(1.0)
      Cylinder(frame~, radius~) => {
        let ((u0, u1), (v0, v1)) = f.domain
        let (p, su, sv) = surface_at(
          f.nurbs.unwrap_or(f.surface),
          0.5 * (u0 + u1),
          0.5 * (v0 + v1),
        )
        let z = frame.x_axis.cross(frame.y_axis)
        let r = p - frame.origin
        let r = r - z.scale(r.dot(z))
        let bulge = (su.cross(sv).dot(r) > 0.0) == f.forward
        let after = radius + (if bulge { at(delta, i) } else { -at(delta, i) })
        guard after > 1.0e-6 else {
          raise NotCovered("a wall as thick as a round it follows")
        }
        scale.push(after / radius)
      }
      _ => {
        ignore(f.round_shape())
        scale.push(1.0)
      }
    }
  }
  for i, e in self.edges {
    if at(users, i).is_empty() {
      ignore(out.edge(e))
      continue
    }
    let a = at(out.vertices, e.ends.0).point
    let b = at(out.vertices, e.ends.1).point
    guard at(users, i) is [f, g] else {
      raise NotCovered("an edge with other than two faces")
    }
    let seam = f == g
    match e.nurbs.unwrap_or(e.curve) {
      Line(..) | Spline(_) => {
        let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), e.interval.0)
        let (q, _) = curve_at(e.nurbs.unwrap_or(e.curve), e.interval.1)
        let old = q - p
        let d = unit_of(old)
        guard (b - a).dot(d) > 1.0e-6 &&
          (b - a).cross(d).len() < 1.0e-9 * (1.0 + old.len()) else {
          raise NotCovered("walls that leave no room for an edge between them")
        }
        // (where neither moves, the line they cross in is only longer or shorter)
        if !seam &&
          (at(delta, f) != 0.0 || at(delta, g) != 0.0) &&
          !(at(self.faces, f).surface is Plane(..) &&
          at(self.faces, g).surface is Plane(..)) {
          let n = self.normal_of(f, i)
          let m = self.normal_of(g, i)
          guard (n - m).len() < 1.0e-6 else {
            raise NotCovered(
              "offsetting a cylinder that a flat face cuts along",
            )
          }
        }
        if seam {
          // left to the wall, which knows its own parameters
          ignore(
            out.edge({
              curve: Line(start=a, end=b),
              nurbs: None,
              interval: (0.0, 1.0),
              ends: e.ends,
              tolerance: e.tolerance,
            }),
          )
          continue
        }
        // the source's line moved twice as far as its middle, and `reach` longer each way
        let middle = (p + q).scale(0.5)
        let center = middle +
          (a + b).scale(0.5).add_scaled(middle, -1.0).scale(2.0)
        let along = a + d.scale((center - a).dot(d))
        let half = 0.5 * old.len() + reach
        let start = along - d.scale(half)
        let size = 2.0 * half
        let (t0, t1) = if reach == 0.0 {
          (0.0, 1.0)
        } else {
          ((a - start).dot(d) / size, (b - start).dot(d) / size)
        }
        let line : @brep.Curve = if reach == 0.0 {
          Line(start=a, end=b)
        } else {
          Line(start~, end=start + d.scale(size))
        }
        ignore(
          out.edge({
            curve: line,
            nurbs: None,
            interval: (t0, t1),
            ends: e.ends,
            // an edge that runs on past its source is known half as well
            tolerance: if at(delta, f) <= 0.0 &&
              at(delta, g) <= 0.0 &&
              ((a - p).dot(d) < -1.0e-9 || (b - q).dot(d) > 1.0e-9) {
              2.0 * place
            } else {
              place
            },
          }),
        )
      }
      RationalSpline(knots~, homogeneous~) => {
        if self.mitre((f, g)) is Some(center) && at(delta, f) == at(delta, g) {
          // two like rounds, their axes meeting: everything grows from where they meet
          let k = at(scale, f)
          let about = (p : @values.Vec3) => center + (p - center).scale(k)
          let net : @brep.Curve = RationalSpline(
            knots~,
            homogeneous=homogeneous.map(h => {
              let p = about(v3(h.x / h.w, h.y / h.w, h.z / h.w))
              let q : @geom.HPoint = {
                x: p.x * h.w,
                y: p.y * h.w,
                z: p.z * h.w,
                w: h.w,
              }
              q
            }),
          )
          let (curve, nurbs) : (@brep.Curve, @brep.Curve?) = match e.curve {
            Ellipse(frame~, radii~) =>
              (
                Ellipse(
                  frame={ ..frame, origin: about(frame.origin), },
                  radii=(radii.0 * k, radii.1 * k),
                ),
                Some(net),
              )
            _ => (net, None)
          }
          ignore(
            out.edge({
              curve,
              nurbs,
              interval: e.interval,
              ends: e.ends,
              tolerance: place,
            }),
          )
          continue
        }
        // an arc that runs evenly over its walls' own parameters is left as it is
        let homogeneous = if self.runs_evenly(i) {
          homogeneous
        } else {
          evened(homogeneous)
        }
        let plain = (k : Int32) => {
          at(self.faces, k).surface is (Plane(..) | Cylinder(..))
        }
        if !plain(f) ||
          !plain(g) ||
          !(at(self.faces, f).surface is Plane(..) ||
          at(self.faces, g).surface is Plane(..)) {
          let (center, after, old, radius) = self.moved_arc(
            i,
            (f, g),
            (at(delta, f), at(delta, g)),
          )
          let k = after / radius
          let net = homogeneous.map(h => {
            let r = v3(
              h.x - old.origin.x * h.w,
              h.y - old.origin.y * h.w,
              h.z - old.origin.z * h.w,
            )
            let p = center.scale(h.w) + r.scale(k)
            let q : @geom.HPoint = { x: p.x, y: p.y, z: p.z, w: h.w, }
            q
          })
          let (t0, t1) = e.interval
          guard knots.get(0) == Some(t0) && knots.last() == Some(t1) else {
            raise NotCovered("offsetting part of a longer arc")
          }
          ignore(
            out.edge({
              curve: Circle(frame={ ..old, origin: center, }, radius=after),
              nurbs: Some(
                RationalSpline(
                  knots=knots.map(t => (t - t0) / (t1 - t0)),
                  homogeneous=net,
                ),
              ),
              interval: (0.0, 1.0),
              ends: e.ends,
              tolerance: place,
            }),
          )
          continue
        }
        guard e.curve is Circle(frame~, radius~) else {
          raise NotCovered(
            "offsetting an edge that is neither straight nor round",
          )
        }
        let k = if at(self.faces, f).surface is Cylinder(..) {
          at(scale, f)
        } else {
          at(scale, g)
        }
        // the flat face carries the circle's plane
        // (of two flat faces the one it lies in: a hair of a round wall can count as the other)
        let axis = frame.x_axis.cross(frame.y_axis)
        let lies_in = (k : Int32) => {
          at(self.faces, k).surface is Plane(..) &&
          self.flat_face(k).1.cross(axis).len() < 1.0e-6
        }
        let flat = if lies_in(f) { f } else { g }
        guard at(self.faces, flat).surface is Plane(..) else {
          raise NotCovered("offsetting where two cylinders meet")
        }
        let (_, n) = self.flat_face(flat)
        let center = frame.origin + n.scale(at(delta, flat))
        let net = homogeneous.map(h => {
          let r = v3(
            h.x - frame.origin.x * h.w,
            h.y - frame.origin.y * h.w,
            h.z - frame.origin.z * h.w,
          )
          let p = center.scale(h.w) + r.scale(k)
          let q : @geom.HPoint = { x: p.x, y: p.y, z: p.z, w: h.w, }
          q
        })
        // over [0, 1], as the original writes a new round edge
        let (t0, t1) = e.interval
        guard knots is [first, ..] &&
          knots.last() is Some(last) &&
          first == t0 &&
          last == t1 else {
          raise NotCovered("offsetting part of a longer arc")
        }
        ignore(
          out.edge({
            curve: Circle(frame={ ..frame, origin: center, }, radius=radius * k),
            nurbs: Some(
              RationalSpline(
                knots=knots.map(t => (t - t0) / (t1 - t0)),
                homogeneous=net,
              ),
            ),
            interval: (0.0, 1.0),
            ends: e.ends,
            tolerance: place,
          }),
        )
      }
      _ =>
        raise NotCovered(
          "offsetting an edge that is neither straight nor round",
        )
    }
  }
  for i, f in self.faces {
    if f.loops.is_empty() {
      out.faces.push({ ..f, from: from(i), })
      continue
    }
    match f.surface {
      Plane(origin~, u_axis~, v_axis~) => {
        let (_, n) = self.flat_face(i)
        let surface = @brep.Surface::Plane(
          origin=origin + n.scale(at(delta, i)),
          u_axis~,
          v_axis~,
        )
        let loops : Array[Array[DUse]] = []
        for l in f.loops {
          let list : Array[DUse] = []
          for q in l {
            list.push({
              ..q,
              pcurve: plane_pcurve(surface, at(out.edges, q.edge)),
            })
          }
          loops.push(list)
        }
        check_loops_apart(loops)
        out.faces.push({
          surface,
          nurbs: None,
          domain: domain_for(
            f.domain,
            around(loops),
            if delta.iter().any(d => d > 0.0) {
              reach
            } else {
              0.0
            },
          ),
          loops,
          forward: f.forward,
          from: from(i),
        })
      }
      Cylinder(frame~, radius~) =>
        out.faces.push(
          self.moved_cylinder(out, i, frame, radius, at(scale, i), from(i)),
        )
      _ => {
        guard f.round_shape() is Some(shape) else {
          raise Broken("a round face that isn't")
        }
        out.faces.push(self.moved_round(out, i, shape, at(delta, i), from(i)))
      }
    }
  }
  for e in out.edges {
    for v in [e.ends.0, e.ends.1] {
      let p = at(out.vertices, v)
      if p.tolerance < e.tolerance {
        out.vertices[v] = { ..p, tolerance: e.tolerance, }
      }
    }
  }
  out
}

///|
/// The domain of a moved flat face: its loops' box; the source's domain where that still holds
/// them after a face grew, or that domain grown by `reach`.
fn domain_for(
  old : ((Double, Double), (Double, Double)),
  box : ((Double, Double), (Double, Double)),
  reach : Double,
) -> ((Double, Double), (Double, Double)) {
  let ((u0, u1), (v0, v1)) = old
  let ((a0, a1), (b0, b1)) = box
  let holds = (u0 : Double, u1 : Double, v0 : Double, v1 : Double) => {
    u0 <= a0 && a1 <= u1 && v0 <= b0 && b1 <= v1
  }
  if holds(u0, u1, v0, v1) || reach == 0.0 {
    box
  } else if holds(u0 - reach, u1 + reach, v0 - reach, v1 + reach) {
    ((u0 - reach, u1 + reach), (v0 - reach, v1 + reach))
  } else {
    box
  }
}

///|
fn @values.Vec3::add_scaled(
  self : @values.Vec3,
  o : @values.Vec3,
  k : Double,
) -> @values.Vec3 {
  self + o.scale(k)
}

///|
/// The box of the loops' parameter curves in a face's parameters, by their control points, as
/// the original bounds a new face.
fn around(loops : Array[Array[DUse]]) -> ((Double, Double), (Double, Double)) {
  let mut lo = v2(@double.infinity, @double.infinity)
  let mut hi = v2(@double.neg_infinity, @double.neg_infinity)
  for l in loops {
    for q in l {
      let points = match q.pcurve {
        Spline(points~, ..) => points
        RationalSpline(homogeneous~, ..) =>
          homogeneous.map(h => v2(h.x / h.z, h.y / h.z))
      }
      for p in points {
        lo = v2(fmin(lo.x, p.x), fmin(lo.y, p.y))
        hi = v2(fmax(hi.x, p.x), fmax(hi.y, p.y))
      }
    }
  }
  ((lo.x, hi.x), (lo.y, hi.y))
}

///|
fn Draft::moved_cylinder(
  self : Draft,
  out : Draft,
  i : Int32,
  frame : @brep.Frame,
  radius : Double,
  scale : Double,
  from : FaceFrom,
) -> DFace raise DressError {
  let source = at(self.faces, i)
  // work with v along the axis, and turn back at the end
  guard source.nurbs is Some(RationalSpline(v_knots~, ..)) else {
    raise NotCovered("a cylinder without its spline form")
  }
  let turned = v_knots.length() != 4
  let f = if turned { source.turned() } else { source }
  guard f.nurbs is Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) &&
    f.loops is [_] else {
    raise NotCovered("a cylinder with a hole in it")
  }
  let z = frame.x_axis.cross(frame.y_axis)
  let net = homogeneous.map(row => {
    row.map(h => {
      let r = v3(
        h.x - frame.origin.x * h.w,
        h.y - frame.origin.y * h.w,
        h.z - frame.origin.z * h.w,
      )
      let up = r.dot(z)
      let p = frame.origin.scale(h.w) +
        z.scale(up) +
        (r - z.scale(up)).scale(scale)
      let q : @geom.HPoint = { x: p.x, y: p.y, z: p.z, w: h.w, }
      q
    })
  })
  // a wall ruled from a slanted end, as a sweep's leg to its mitre: each end goes as its own
  // edges do, and the walls' parameters stay
  let aslant = homogeneous
    .iter()
    .any(row => {
      let up = (h : @geom.HPoint) => {
        (h.x / h.w - frame.origin.x) * z.x +
        (h.y / h.w - frame.origin.y) * z.y +
        (h.z / h.w - frame.origin.z) * z.z
      }
      row.length() == 2 &&
      homogeneous
      .iter()
      .any(other => {
        other.length() == 2 &&
        (
          (up(row[0]) - up(other[0])).abs() > 1.0e-7 ||
          (up(row[1]) - up(other[1])).abs() > 1.0e-7
        )
      })
    })
  let net = if aslant {
    self.ruled_net(out, f, frame, homogeneous, v_knots, scale)
  } else {
    net
  }
  let whole = @brep.Surface::RationalSpline(u_knots~, v_knots~, homogeneous=net)
  // where a height along the axis is in v
  let (v0, v1) = f.domain.1
  let height = (v : Double) => {
    let (p, _, _) = surface_at(whole, f.domain.0.0, v)
    (p - frame.origin).dot(z)
  }
  let h0 = height(v0)
  let h1 = height(v1)
  guard (h1 - h0).abs() > 1.0e-12 else {
    raise Broken("a cylinder of no height")
  }
  let v_of = (p : @values.Vec3) => {
    v0 + ((p - frame.origin).dot(z) - h0) * (v1 - v0) / (h1 - h0)
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let list : Array[DUse] = []
  for q in at(f.loops, 0) {
    let old = at(self.edges, q.edge)
    if !(old.nurbs.unwrap_or(old.curve) is (Line(..) | Spline(_))) &&
      !aslant &&
      self.mitre(self.sides_of(q.edge)) is Some(center) {
      // the same angles, the heights grown from where the axes meet
      let mid = (center - frame.origin).dot(z)
      let lift = (v : Double) => {
        let h = h0 + (v - v0) * (h1 - h0) / (v1 - v0)
        v0 + (mid + (h - mid) * scale - h0) * (v1 - v0) / (h1 - h0)
      }
      let pcurve : @brep.Curve2 = match q.pcurve {
        Spline(knots~, points~) =>
          Spline(knots~, points=points.map(p => v2(p.x, lift(p.y))))
        RationalSpline(knots~, homogeneous~) =>
          RationalSpline(
            knots~,
            homogeneous=homogeneous.map(p => { ..p, y: lift(p.y / p.z) * p.z, }),
          )
      }
      for k in 0..<=8 {
        let t = old.interval.0 +
          (old.interval.1 - old.interval.0) * k.to_double() / 8.0
        let v = pcurve_at(pcurve, t).0.y
        lo = fmin(lo, v)
        hi = fmax(hi, v)
      }
      list.push({ ..q, pcurve, })
      continue
    }
    let e = at(out.edges, q.edge)
    let (p, _) = pcurve_at(q.pcurve, old.interval.0)
    let (r, _) = pcurve_at(q.pcurve, old.interval.1)
    let a = if aslant { p.y } else { v_of(at(out.vertices, e.ends.0).point) }
    let b = if aslant { r.y } else { v_of(at(out.vertices, e.ends.1).point) }
    lo = fmin(lo, fmin(a, b))
    hi = fmax(hi, fmax(a, b))
    let interval = if at(f.loops, 0)
      .iter()
      .any(o => o.edge == q.edge && o.forward != q.forward) {
      // the seam is parametrised by the wall's own v
      let (s, t) = if a < b { (a, b) } else { (b, a) }
      guard a < b else { raise NotCovered("a seam that runs down its wall") }
      out.edges[q.edge] = {
        ..e,
        curve: Spline(knots=[s, s, t, t], points=[
          at(out.vertices, e.ends.0).point,
          at(out.vertices, e.ends.1).point,
        ]),
        interval: (s, t),
      }
      (s, t)
    } else {
      e.interval
    }
    list.push({ ..q, pcurve: straight2(interval, v2(p.x, a), v2(r.x, b)), })
  }
  let made : DFace = {
    surface: Cylinder(frame~, radius=radius * scale),
    nurbs: Some(along_v(whole, lo, hi)),
    domain: (f.domain.0, (lo, hi)),
    loops: [list],
    forward: f.forward,
    from,
  }
  if turned {
    made.turned()
  } else {
    made
  }
}

///|
/// The net of a wall ruled between two ends, moved: an end that is a mitre grows from where the
/// axes meet, a square one goes along the axis with the face there.
fn Draft::ruled_net(
  self : Draft,
  out : Draft,
  f : DFace,
  frame : @brep.Frame,
  homogeneous : Array[Array[@geom.HPoint]],
  v_knots : Array[Double],
  scale : Double,
) -> Array[Array[@geom.HPoint]] raise DressError {
  let cannot = NotCovered("a wall aslant at an end of another kind")
  guard v_knots is [v0, _, v1, _] && f.domain.1 == (v0, v1) else {
    raise cannot
  }
  let z = frame.x_axis.cross(frame.y_axis)
  // how each end moves: about a place, or by a height
  let ends : Array[(@values.Vec3?, Double)?] = [None, None]
  for q in at(f.loops, 0) {
    let old = at(self.edges, q.edge)
    if old.nurbs.unwrap_or(old.curve) is (Line(..) | Spline(_)) {
      continue
    }
    let (a, _) = pcurve_at(q.pcurve, old.interval.0)
    let (b, _) = pcurve_at(q.pcurve, old.interval.1)
    let end = if a.y == v0 && b.y == v0 {
      0
    } else if a.y == v1 && b.y == v1 {
      1
    } else {
      raise cannot
    }
    let go = match self.mitre(self.sides_of(q.edge)) {
      Some(center) => (Some(center), 0.0)
      None => {
        let (g, h) = self.sides_of(q.edge)
        let flat = if at(self.faces, g).surface is Plane(..) { g } else { h }
        guard at(self.faces, flat).surface is Plane(..) &&
          self.flat_face(flat).1.cross(z).len() < 1.0e-9 else {
          raise cannot
        }
        let v = old.ends.0
        (None, (at(out.vertices, v).point - at(self.vertices, v).point).dot(z))
      }
    }
    match at(ends, end) {
      None => ends[end] = Some(go)
      Some(had) => {
        let same = match (had.0, go.0) {
          (Some(p), Some(q)) => (p - q).len() < 1.0e-9
          (None, None) => (had.1 - go.1).abs() < 1.0e-9
          _ => false
        }
        guard same else { raise cannot }
      }
    }
  }
  guard ends is [Some(low), Some(high)] else { raise cannot }
  homogeneous.map(row => {
    row.mapi((k, h) => {
      let p = v3(h.x / h.w, h.y / h.w, h.z / h.w)
      let to = match (if k == 0 { low } else { high }) {
        (Some(center), _) => center + (p - center).scale(scale)
        (None, by) => {
          let r = p - frame.origin
          let up = r.dot(z)
          frame.origin + z.scale(up + by) + (r - z.scale(up)).scale(scale)
        }
      }
      let q : @geom.HPoint = {
        x: to.x * h.w,
        y: to.y * h.w,
        z: to.z * h.w,
        w: h.w,
      }
      q
    })
  })
}

///|
/// The face with u and v exchanged, which turns its natural normal over.
fn DFace::turned(self : DFace) -> DFace raise DressError {
  guard self.nurbs is Some(_) else {
    raise NotCovered("a cylinder without its spline form")
  }
  { ..{ ..self, forward: false, }.facing_out(), forward: !self.forward, }
}

///|
/// Where the axes of two cylinders with one radius meet, that share an edge; both have to curve
/// the same way.
fn Draft::mitre(
  self : Draft,
  faces : (Int32, Int32),
) -> @values.Vec3? raise DressError {
  guard faces.0 != faces.1 &&
    at(self.faces, faces.0).surface is Cylinder(frame=a, radius=r) &&
    at(self.faces, faces.1).surface is Cylinder(frame=b, radius=s) &&
    (r - s).abs() < 1.0e-9 &&
    self.bulges(faces.0) == self.bulges(faces.1) else {
    return None
  }
  let x = a.x_axis.cross(a.y_axis)
  let y = b.x_axis.cross(b.y_axis)
  let across = x.cross(y)
  let size = across.dot(across)
  guard size > 1.0e-6 else { return None }
  let off = b.origin - a.origin
  let p = a.origin + x.scale(off.cross(y).dot(across) / size)
  let q = b.origin + y.scale(off.cross(x).dot(across) / size)
  if (p - q).len() < 1.0e-9 * (1.0 + r) {
    Some(p)
  } else {
    None
  }
}

///|
/// Whether an edge is a straight line in the parameters of each round face it is on, the ends
/// of its interval at the line's ends.
fn Draft::runs_evenly(self : Draft, edge : Int32) -> Bool {
  let mut some = false
  for f in self.faces {
    if f.surface is Plane(..) {
      continue
    }
    for l in f.loops {
      for q in l {
        if q.edge == edge {
          guard q.pcurve is Spline(points=[_, _], ..) else { return false }
          some = true
        }
      }
    }
  }
  some
}
