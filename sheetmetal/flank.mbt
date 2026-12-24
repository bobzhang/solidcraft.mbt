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
/// Face `f` where it is a plane bounded by lines and circles; none where it is no plane.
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
  guard @geom.plane_from_normal(origin, into) is Some(chart) else {
    raise Broken("a plane with no way")
  }
  let (x, y, z) = (chart.x, chart.y, into)
  let place : @geom.Rigid3 = { x, y, z, shift: origin, }
  let back = place.inverse()
  let flat = (p : @values.Vec3) => {
    let q = back.point(p)
    v2(q.x, q.y)
  }
  let beyond = []
  let loops : Array[@values.Loop2] = []
  for l in face.loops {
    guard l is Edges(edges~) else {
      raise NotCovered("a face bounded by a point")
    }
    let segs : Array[@values.Seg2] = []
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
      let seg : @values.Seg2 = match e.curve {
        Line(..) => Line(a=p, b=q)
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
          Arc(center=c, radius~, start=a, sweep=if ccw { by } else { -by })
        }
        _ => raise NotCovered("a face with an edge that is no line or circle")
      }
      segs.push(seg)
      for other in e.uses {
        if other.face != f {
          beyond.push((seg, other.face))
        }
      }
    }
    loops.push({ segs, })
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
fn size_of_body(b : @brep.Brep) -> Double {
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  for v in b.vertices {
    let p = v.point
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  if lo.x <= hi.x {
    lo.dist(hi)
  } else {
    0.0
  }
}
