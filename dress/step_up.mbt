// New in this port, not ported: the cavity of a shell opened at a face that runs on smoothly
// into a wall. The wall, moved in, no longer reaches the opened face; SolidCraft closes the way
// up with a step square to that face, along the edge they share (the engine is
// solidcore-ops/src/offset.rs). Made here from the cavity of the closed shell, by raising the
// opened face's own cap back to where it was.

///|
/// Whether two faces meet smoothly in all of an edge between them, as far as its ends and
/// middle tell.
fn Draft::is_smooth(
  self : Draft,
  a : Int32,
  b : Int32,
  edge : Int32,
) -> Bool raise DressError {
  let n = self.normal_of(a, edge)
  let m = self.normal_of(b, edge)
  (n - m).len() < 1.0e-6
}

///|
/// The opened flat faces that some wall runs into smoothly.
fn Draft::smooth_openings(
  self : Draft,
  opened : Array[Int32],
) -> Array[Int32] raise DressError {
  let out : Array[Int32] = []
  for i in opened {
    let f = at(self.faces, i)
    guard f.surface is Plane(..) else { continue }
    let mut smooth = false
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == i { b } else { a }
        if other != i &&
          !opened.contains(other) &&
          self.is_smooth(i, other, q.edge) {
          smooth = true
        }
      }
    }
    if smooth {
      out.push(i)
    }
  }
  out
}

///|
/// Whether a face is flat or curves away from its outer side at its middle.
fn Draft::bulges(self : Draft, face : Int32) -> Bool raise DressError {
  let f = at(self.faces, face)
  if f.surface is Plane(..) {
    return true
  }
  let ((u0, u1), (v0, v1)) = f.domain
  let s = f.nurbs.unwrap_or(f.surface)
  let u = 0.5 * (u0 + u1)
  let v = 0.5 * (v0 + v1)
  let (p, su, sv) = surface_at(s, u, v)
  let n = su.cross(sv)
  let n = if f.forward { n } else { -n }
  for k in 0..<4 {
    let (a, b) = [(u0, v), (u1, v), (u, v0), (u, v1)][k]
    let (q, _, _) = surface_at(s, a, b)
    if (q - p).dot(n) > 1.0e-9 * n.len() {
      return false
    }
  }
  true
}

///|
/// The body with flat face `i` moved out by `h`: the flat faces that meet it at an edge, and the
/// round ones square to it, run on with it, and from each edge it shares smoothly with a face a step goes up, square to it.
/// The steps come after the other faces, named after the face they stand on.
fn Draft::raised(self : Draft, i : Int32, h : Double) -> Draft raise DressError {
  let f = at(self.faces, i)
  guard f.surface is Plane(origin~, u_axis~, v_axis~) else {
    raise NotCovered("raising a round face")
  }
  let (_, n) = self.flat_face(i)
  let out : Draft = {
    tolerance: self.tolerance,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  let place = 2.0e-5
  let top = @brep.Surface::Plane(origin=origin + n.scale(h), u_axis~, v_axis~)
  let changed : Array[Int32] = []
  let arcs : Array[Int32] = []
  let steps : Array[DFace] = []
  // by a wall's use of an edge of the cap: the edges before and after it in the wall's loop
  let added : Map[(Int32, Int32), (DUse?, DUse?)] = Map([])
  let cap : Array[Array[DUse]] = []
  for l in f.loops {
    let count = l.length()
    let others : Array[Int32] = []
    let smooth : Array[Bool] = []
    let away : Array[(@values.Vec3, @values.Vec3)] = []
    for q in l {
      let (a, b) = self.sides_of(q.edge)
      let other = if a == i { b } else { a }
      guard other != i else { raise NotCovered("an opened face with a seam") }
      others.push(other)
      let s = self.is_smooth(i, other, q.edge)
      smooth.push(s)
      let upright = at(self.faces, other).surface is Cylinder(frame~, ..) &&
        frame.x_axis.cross(frame.y_axis).cross(n).len() < 1.0e-9
      if s || upright {
        away.push(self.outward(q, n))
      } else {
        let (_, m) = self.flat_face(other)
        away.push((m, m))
      }
    }
    // where each corner goes, by the edge that starts there
    let up : Array[Int32] = []
    let rise : Array[Int32?] = []
    for k in 0..<count {
      let before = (k + count - 1) % count
      let v = at(l, k).start(self)
      let p = at(self.vertices, v).point
      let planes = [(n, h), (at(away, before).1, 0.0)]
      let m = at(away, k).0
      if (planes[1].0 - m).len() > 1.0e-7 {
        planes.push((m, 0.0))
      }
      let to = match planes {
        [a, b, c] => planes_meet(p, a, b, c)
        [a, b] => {
          let c = a.0.dot(b.0)
          guard c.abs() < 1.0 - 1.0e-9 else {
            raise NotCovered("a flat corner")
          }
          let det = 1.0 - c * c
          p + a.0.scale(a.1 / det) - b.0.scale(c * a.1 / det)
        }
        _ => raise Broken("a corner without faces")
      }
      if at(smooth, before) || at(smooth, k) {
        let t = out.vertex(to, place)
        up.push(t)
        rise.push(
          Some(
            out.edge({
              curve: Spline(knots=[0.0, 0.0, h, h], points=[p, to]),
              nurbs: None,
              interval: (0.0, h),
              ends: (v, t),
              tolerance: place,
            }),
          ),
        )
      } else {
        out.vertices[v] = { ..at(out.vertices, v), point: to, }
        up.push(v)
        rise.push(None)
        for e, edge in self.edges {
          if (edge.ends.0 == v || edge.ends.1 == v) && !changed.contains(e) {
            changed.push(e)
          }
        }
      }
    }
    let ring : Array[DUse] = []
    for k in 0..<count {
      let q = at(l, k)
      let e = at(self.edges, q.edge)
      let next = (k + 1) % count
      let ends = if q.forward {
        (at(up, k), at(up, next))
      } else {
        (at(up, next), at(up, k))
      }
      if at(smooth, k) {
        let edge = out.edge(lifted(e, n.scale(h), ends, out))
        ring.push({ edge, forward: q.forward, pcurve: q.pcurve, })
        guard (at(rise, k), at(rise, next)) is (Some(first), Some(last)) else {
          raise Broken("a step without its sides")
        }
        steps.push(
          out.step(
            q,
            edge,
            (first, last),
            n,
            h,
            at(self.faces, at(others, k)).from,
          ),
        )
      } else {
        if e.nurbs.unwrap_or(e.curve) is Line(..) {
          out.edges[q.edge] = { ..e, ends, }
        } else {
          out.edges[q.edge] = lifted(e, n.scale(h), ends, out)
          arcs.push(q.edge)
        }
        if !changed.contains(q.edge) {
          changed.push(q.edge)
        }
        ring.push(q)
        let side = (e : Int32?, forward : Bool) => {
          e.map(edge => { edge, forward, pcurve: q.pcurve, })
        }
        // the wall goes the other way: up at the far end, back, and down
        added[(at(others, k), q.edge)] = (
          side(at(rise, next), true),
          side(at(rise, k), false),
        )
      }
    }
    cap.push(ring)
  }
  for e in changed {
    if arcs.contains(e) {
      continue
    }
    let edge = at(out.edges, e)
    guard edge.curve is Line(..) && edge.nurbs is None else {
      raise NotCovered("an opened face that a curved edge runs up to")
    }
    out.edges[e] = {
      ..edge,
      curve: Line(
        start=at(out.vertices, edge.ends.0).point,
        end=at(out.vertices, edge.ends.1).point,
      ),
      interval: (0.0, 1.0),
    }
  }
  for j, g in self.faces {
    if j == i {
      let loops = cap.map(l => {
        l.map(q => { ..q, pcurve: plane_pcurve(top, at(out.edges, q.edge)), })
      })
      out.faces[i] = { ..f, surface: top, domain: around(loops), loops, }
      continue
    }
    let mut touched = false
    let loops = g.loops.map(l => {
      let list : Array[DUse] = []
      for q in l {
        let (before, after) = added.get((j, q.edge)).unwrap_or((None, None))
        if changed.contains(q.edge) || before is Some(_) || after is Some(_) {
          touched = true
        }
        if before is Some(b) {
          list.push(b)
        }
        list.push(q)
        if after is Some(a) {
          list.push(a)
        }
      }
      list
    })
    if touched && g.surface is Cylinder(frame~, radius~) {
      let made = self.moved_cylinder(out, j, frame, radius, 1.0, g.from)
      let loops = made.loops.map(l => {
        let list : Array[DUse] = []
        for k, q in l {
          let (before, after) = added.get((j, q.edge)).unwrap_or((None, None))
          let e = at(out.edges, q.edge)
          let (from, to) = if q.forward {
            e.interval
          } else {
            (e.interval.1, e.interval.0)
          }
          if before is Some(b) {
            let last = at(l, (k + l.length() - 1) % l.length())
            let i = at(out.edges, last.edge).interval
            let low = pcurve_at(
                last.pcurve,
                if last.forward {
                  i.1
                } else {
                  i.0
                },
              ).0
            list.push({
              ..b,
              pcurve: straight2((0.0, h), low, pcurve_at(q.pcurve, from).0),
            })
          }
          list.push(q)
          if after is Some(a) {
            let next = at(l, (k + 1) % l.length())
            let i = at(out.edges, next.edge).interval
            let low = pcurve_at(
                next.pcurve,
                if next.forward {
                  i.0
                } else {
                  i.1
                },
              ).0
            list.push({
              ..a,
              pcurve: straight2((0.0, h), low, pcurve_at(q.pcurve, to).0),
            })
          }
        }
        list
      })
      out.faces[j] = { ..made, loops, }
      continue
    }
    if touched {
      guard g.surface is Plane(..) else {
        raise NotCovered("an opened face that a round wall meets at an edge")
      }
      let loops = loops.map(l => {
        l.map(q => {
          ..q,
          pcurve: plane_pcurve(g.surface, at(out.edges, q.edge)),
        })
      })
      check_loops_apart(loops)
      out.faces[j] = { ..g, domain: around(loops), loops, }
    }
  }
  out.faces.append(steps)
  out
}

///|
/// The way off a flat face with outward normal `n`, along the face, at the start and end of one
/// of its uses.
fn Draft::outward(
  self : Draft,
  q : DUse,
  n : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let e = at(self.edges, q.edge)
  let curve = e.nurbs.unwrap_or(e.curve)
  let off = (t : Double) => {
    let (_, d) = curve_at(curve, t)
    unit_of((if q.forward { d } else { -d }).cross(n))
  }
  if q.forward {
    (off(e.interval.0), off(e.interval.1))
  } else {
    (off(e.interval.1), off(e.interval.0))
  }
}

///|
/// An edge moved by `by`, between the corners `ends`; a straight one as long as they are apart.
fn lifted(
  e : DEdge,
  by : @values.Vec3,
  ends : (Int32, Int32),
  out : Draft,
) -> DEdge raise DressError {
  let a = at(out.vertices, ends.0).point
  let b = at(out.vertices, ends.1).point
  match e.nurbs.unwrap_or(e.curve) {
    Line(..) =>
      {
        curve: Line(start=a, end=b),
        nurbs: None,
        interval: (0.0, 1.0),
        ends,
        tolerance: 2.0e-5,
      }
    RationalSpline(knots~, homogeneous~) => {
      guard e.curve is Circle(frame~, radius~) else {
        raise NotCovered(
          "an opened face with an edge neither straight nor round",
        )
      }
      let old = (t : Double) => curve_at(e.nurbs.unwrap_or(e.curve), t).0 + by
      guard (old(e.interval.0) - a).len() < 1.0e-9 &&
        (old(e.interval.1) - b).len() < 1.0e-9 else {
        raise NotCovered("a round step that ends at a slanted wall")
      }
      {
        curve: Circle(frame={ ..frame, origin: frame.origin + by, }, radius~),
        nurbs: Some(
          RationalSpline(
            knots~,
            homogeneous=homogeneous.map(p => raised_point(p, by)),
          ),
        ),
        interval: e.interval,
        ends,
        tolerance: 2.0e-5,
      }
    }
    _ =>
      raise NotCovered("an opened face with an edge neither straight nor round")
  }
}

///|
fn raised_point(p : @geom.HPoint, by : @values.Vec3) -> @geom.HPoint {
  { x: p.x + by.x * p.w, y: p.y + by.y * p.w, z: p.z + by.z * p.w, w: p.w, }
}

///|
/// The step over a cap's use `q` of an edge, up to `top` by the edges `sides`.
fn Draft::step(
  self : Draft,
  q : DUse,
  top : Int32,
  sides : (Int32, Int32),
  n : @values.Vec3,
  h : Double,
  from : FaceFrom,
) -> DFace raise DressError {
  let low = at(self.edges, q.edge)
  match low.nurbs.unwrap_or(low.curve) {
    Line(..) => {
      let a = at(self.vertices, q.start(self)).point
      let b = at(self.vertices, q.end(self)).point
      let surface = @brep.Surface::Plane(
        origin=a,
        u_axis=unit_of(b - a),
        v_axis=n,
      )
      let use_ = (edge : Int32, forward : Bool) => {
        edge,
        forward,
        pcurve: plane_pcurve(surface, at(self.edges, edge)),
      }
      let loops = [
        [
          use_(q.edge, q.forward),
          use_(sides.1, true),
          use_(top, !q.forward),
          use_(sides.0, false),
        ],
      ]
      {
        surface,
        nurbs: None,
        domain: around(loops),
        loops,
        forward: true,
        from,
      }
    }
    RationalSpline(knots~, homogeneous~) => {
      guard low.curve is Circle(frame~, radius~) else {
        raise NotCovered(
          "an opened face with an edge neither straight nor round",
        )
      }
      let (t0, t1) = low.interval
      let net = homogeneous.map(p => [p, raised_point(p, n.scale(h))])
      let (first, last) = if q.forward { (t0, t1) } else { (t1, t0) }
      let along = (edge : Int32, forward : Bool, v : Double) => {
        edge,
        forward,
        pcurve: straight2((t0, t1), v2(t0, v), v2(t1, v)),
      }
      let up = (edge : Int32, forward : Bool, u : Double) => {
        edge,
        forward,
        pcurve: straight2((0.0, h), v2(u, 0.0), v2(u, h)),
      }
      let ring = [
        along(q.edge, q.forward, 0.0),
        up(sides.1, true, last),
        along(top, !q.forward, h),
        up(sides.0, false, first),
      ]
      // a face that looks against its surface has its outline the other way round
      let turned = ring.rev().map(q => { ..q, forward: !q.forward, })
      let face : DFace = {
        surface: Cylinder(frame~, radius~),
        nurbs: Some(
          RationalSpline(
            u_knots=knots,
            v_knots=[0.0, 0.0, h, h],
            homogeneous=net,
          ),
        ),
        domain: ((t0, t1), (0.0, h)),
        loops: [if q.forward { ring } else { turned }],
        forward: q.forward,
        from,
      }
      face
    }
    _ =>
      raise NotCovered("an opened face with an edge neither straight nor round")
  }
}

///|
/// Whether every arc round a face is of one piece, as the prism's own way of writing its cavity
/// has them.
fn Draft::plain_rims(self : Draft, face : Int32) -> Bool raise DressError {
  for l in at(self.faces, face).loops {
    for q in l {
      if at(self.edges, q.edge).nurbs is Some(RationalSpline(homogeneous~, ..)) &&
        homogeneous.length() != 3 {
        return false
      }
    }
  }
  true
}
