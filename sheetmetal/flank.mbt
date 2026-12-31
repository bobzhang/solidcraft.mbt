// A body's planar faces as charts: which way each faces, where it lies and its outline there.
// Ported from `Shape` and `face_chart` of crates/doc/src/sheet_surface_convert.rs.

///|
/// A planar face of a body: where it lies, x and y along it and z into the material, and its
/// outline there with the face beyond each edge.
priv struct Flank {
  place : @geom.Rigid3
  region : @values.Region2
  beyond : Array[(@values.Seg2, Int32)]
}

///|
/// Which way a body's faces' natural normals leave it: for each face, whether it is used forward.
fn facings(b : @brep.Brep) -> Array[Bool] {
  let out = b.faces.map(_ => true)
  for s in b.shells {
    if s is Faces(faces~, ..) {
      for f in faces {
        if f.face >= 0 && f.face < out.length() {
          out[f.face] = f.forward
        }
      }
    }
  }
  out
}

///|
fn vec_of(v : @values.Vec3) -> @values.Vec3 raise SheetError {
  guard v.normalized() is Some(u) else { raise Broken("a plane with no way") }
  u
}

///|
/// How far a free curve's ends may lie from its edge's corners, and the curve from the plane.
const FREE_END : Double = 1.0e-6

///|
/// An edge on a spline in the plane of `back`'s chart, as its spans there between the spline's
/// knots, from the edge's start (`segments` of the original).
fn free_spans(
  e : @brep.Edge,
  back : @geom.Rigid3,
) -> Array[@values.Seg2] raise SheetError {
  let (knots, points) : (Array[Double], Array[@geom.HPoint]) = match
    e.parameters() {
    Spline(knots~, points~) => (knots, points.map(p => hp(p, 1.0)))
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
    _ => raise NotCovered("a face with an edge that is no line, arc or spline")
  }
  let n = points.length()
  let d = knots.length() - n - 1
  guard d >= 1 && d <= 9 && n > d && points.all(p => p.w > 0.0) else {
    raise NotCovered("a face with an edge on a spline of degree \{d}")
  }
  let (lo, hi) = e.interval
  let rational = points.any(p => p.w != points[0].w)
  let out : Array[@values.Seg2] = []
  for k in d..<n {
    let (a, b) = (fmax(knots[k], lo), fmin(knots[k + 1], hi))
    if !(b > a) {
      continue
    }
    // the span's own control points: the spline's blossom at its two ends, each so many times
    let ctrl = Array::makei(d + 1, i => {
      let row = points[k - d:k + 1].to_owned()
      for r in 1..<(d + 1) {
        let x = if r <= i { b } else { a }
        for j = d; j >= r; j = j - 1 {
          let (from, to) = (knots[j + k - d], knots[j + 1 + k - r])
          let t = if to > from { (x - from) / (to - from) } else { 0.0 }
          let (p, q) = (row[j - 1], row[j])
          row[j] = {
            x: p.x + (q.x - p.x) * t,
            y: p.y + (q.y - p.y) * t,
            z: p.z + (q.z - p.z) * t,
            w: p.w + (q.w - p.w) * t,
          }
        }
      }
      row[d]
    })
    guard ctrl.all(p => p.w > 0.0) else {
      raise NotCovered("a face with an edge on a spline that has no end")
    }
    let flat = ctrl.map(p => back.point(v3(p.x / p.w, p.y / p.w, p.z / p.w)))
    guard flat.all(p => p.z.abs() <= FREE_END) else {
      raise NotCovered("a face with an edge that isn't in its plane")
    }
    let ps = flat.map(p => v2(p.x, p.y))
    if ps.all(p => p.dist2(ps[0]) <= FREE_END) {
      continue
    }
    out.push(
      match ps {
        [a, b] => Line(a~, b~)
        [a, apex, b] => {
          let w = if rational {
            ctrl[1].w / (ctrl[0].w * ctrl[2].w).sqrt()
          } else {
            1.0
          }
          Conic(a~, apex~, b~, w~)
        }
        _ if rational =>
          raise NotCovered("a face with an edge on a rational spline")
        [p0, p1, p2, p3] => Cubic(p0~, p1~, p2~, p3~)
        _ => Bezier(ps)
      },
    )
  }
  out
}

///|
/// Face `f` where it is a plane; none where it is no plane.
fn flank(b : @brep.Brep, f : Int32, forward : Bool) -> Flank? raise SheetError {
  let face = at(b.faces, f)
  let (origin, u, w) = match face.surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, u_point - origin, v_point - origin)
    _ => return None
  }
  let normal = vec_of(u.cross(w))
  let into = if forward { -normal } else { normal }
  // the chart's origin is the plane's point nearest the model's
  let origin = match normal.normalized() {
    Some(n) => n.scale(n.dot(origin))
    None => origin
  }
  guard @geom.plane_from_normal(origin, into) is Some(chart) else {
    raise Broken("a plane with no way")
  }
  let (x, y, z) = (chart.x, chart.y, into)
  let place : @geom.Rigid3 = { x, y, z, shift: origin, }
  let back = place.inverse()
  let flat = (p : @values.Vec3) => {
    let q = p - origin
    v2(q.dot(x), q.dot(y))
  }
  let beyond = []
  let loops : Array[@values.Loop2] = []
  for l in face.loops {
    guard l is Edges(edges~) else {
      raise NotCovered("a face bounded by a point")
    }
    let runs : Array[Array[@values.Seg2]] = []
    for u in edges {
      let e = at(b.edges, u.edge)
      let (p, q) = if u.forward {
        (e.vertices.0, e.vertices.1)
      } else {
        (e.vertices.1, e.vertices.0)
      }
      let (p, q) = (
        flat(at(b.vertices, p).point),
        flat(at(b.vertices, q).point),
      )
      let along : Array[@values.Seg2] = match e.curve {
        Line(..) => [Line(a=p, b=q)]
        Circle(frame~, radius~) => {
          let c = flat(frame.origin)
          let turn = frame.x_axis.cross(frame.y_axis).dot(z)
          guard turn.abs() > 0.5 else {
            raise NotCovered("a circle that isn't in its face's plane")
          }
          let ccw = (turn > 0.0) == u.forward
          let a = @det.atan2(p.y - c.y, p.x - c.x)
          let b = @det.atan2(q.y - c.y, q.x - c.x)
          let by = if ccw { b - a } else { a - b }
          let by = by - TAU * (by / TAU).floor()
          let by = if by <= 1.0e-9 { TAU } else { by }
          [Arc(center=c, radius~, start=a, sweep=if ccw { by } else { -by })]
        }
        _ => {
          let spans = free_spans(e, back)
          let run = if u.forward {
            spans
          } else {
            spans.rev().map(s => s.turned_back())
          }
          guard run.get(0) is Some(first) &&
            run.last() is Some(last) &&
            first.start().dist2(p) <= FREE_END &&
            last.end().dist2(q) <= FREE_END else {
            raise NotCovered("a face with an edge that isn't its curve's")
          }
          run
        }
      }
      runs.push(along)
      for other in e.uses {
        if other.face != f {
          for seg in along {
            beyond.push((seg, other.face))
          }
        }
      }
    }
    loops.push({ segs: kept_apart(runs).flatten(), })
  }
  // the outline is the loop round the rest
  let mut outer = 0
  for i, l in loops {
    if l.signed_area().abs() > at(loops, outer).signed_area().abs() {
      outer = i
    }
  }
  let holes = []
  for i, l in loops {
    if i != outer {
      holes.push(l.ccw().run_back())
    }
  }
  guard loops.get(outer) is Some(l) else {
    raise NotCovered("a face with no edges")
  }
  Some({ place, region: { outer: l.ccw(), holes, }, beyond, })
}

///|
/// A body's size as tolerances follow it: the diagonal of the box of its vertices and of three
/// points along each edge (`span_of` of crates/kernel-solidcore/src/body.rs). The halves of a
/// closed curve count as the one edge they are there, with the points at its quarters.
fn size_of_body(b : @brep.Brep) -> Double {
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  let add = (p : @values.Vec3) => {
    if @values.is_finite(p.x + p.y + p.z) {
      lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
    }
  }
  for v in b.vertices {
    add(v.point)
  }
  let bent : Map[(Int32, Int32), Int32] = Map([])
  let ends = (e : @brep.Edge) => {
    let (p, q) = e.vertices
    (Int32::min(p, q), Int32::max(p, q))
  }
  for e in b.edges {
    if !(e.parameters() is Line(..)) {
      bent[ends(e)] = bent.get(ends(e)).unwrap_or(0) + 1
    }
  }
  for e in b.edges {
    let (t0, t1) = e.interval
    let line = e.parameters() is Line(..)
    let (p, q) = e.vertices
    let half = !line && p != q && bent.get(ends(e)) == Some(2)
    if line {
      continue
    }
    for k in (if half { [2.0] } else { [1.0, 2.0, 3.0] }) {
      let p = edge_point(e, t0 + (t1 - t0) * k / 4.0) catch { _ => continue }
      add(p)
    }
  }
  if lo.x <= hi.x {
    lo.dist(hi)
  } else {
    0.0
  }
}
