// New in this port, not ported: walls of a hollow that come to lie on each other. Where two faces
// move by the thickness and end in one plane from its two sides (a pocket's floor over the body's,
// say), nothing is between them, and neither is a face there.

///|
/// Whether two flat outlines, both in the first's (u, v), have more than their borders in common.
fn outlines_overlap(
  a : Array[Array[@values.Vec2]],
  b : Array[Array[@values.Vec2]],
) -> Bool {
  let box = (o : Array[Array[@values.Vec2]]) => {
    let mut lo = v2(@double.infinity, @double.infinity)
    let mut hi = v2(-@double.infinity, -@double.infinity)
    for l in o {
      for p in l {
        lo = v2(fmin(lo.x, p.x), fmin(lo.y, p.y))
        hi = v2(fmax(hi.x, p.x), fmax(hi.y, p.y))
      }
    }
    (lo, hi)
  }
  let (al, ah) = box(a)
  let (bl, bh) = box(b)
  let (x0, x1) = (fmax(al.x, bl.x), fmin(ah.x, bh.x))
  let (y0, y1) = (fmax(al.y, bl.y), fmin(ah.y, bh.y))
  guard x1 - x0 > 1.0e-7 && y1 - y0 > 1.0e-7 else { return false }
  for i in 0..<40 {
    for j in 0..<40 {
      let p = v2(
        x0 + (x1 - x0) * (i.to_double() + 0.5) / 40.0,
        y0 + (y1 - y0) * (j.to_double() + 0.5) / 40.0,
      )
      if inside_loops(a, p) && inside_loops(b, p) {
        return true
      }
    }
  }
  false
}

///|
/// Points round a loop in its order, `n` steps to an edge.
fn Draft::outline_of(
  self : Draft,
  l : Array[DUse],
  n : Int32,
) -> Array[@values.Vec3] raise DressError {
  let points : Array[@values.Vec3] = []
  for q in l {
    let e = at(self.edges, q.edge)
    let curve = e.nurbs.unwrap_or(e.curve)
    let (a, b) = if q.forward {
      e.interval
    } else {
      (e.interval.1, e.interval.0)
    }
    for j in 0..<n {
      points.push(
        curve_at(curve, a + (b - a) * (j.to_double() / n.to_double())).0,
      )
    }
  }
  points
}

///|
/// The hollow with a face taken out where it lies on another from the other side, all inside that
/// one's outline: the other has a gap there. Refused where they lie on each other in another way.
/// The indexes stay: the face taken out is left without loops.
fn Draft::without_touching(self : Draft) -> Draft raise DressError {
  let hard = () => NotCovered("walls that come to lie on each other")
  let faces = self.faces.copy()
  for i in 0..<faces.length() {
    for j in 0..<i {
      let (f, g) = (at(faces, i), at(faces, j))
      if f.loops.is_empty() || g.loops.is_empty() {
        continue
      }
      match (f.surface, g.surface) {
        (Cylinder(frame=a, radius=r), Cylinder(frame=b, radius=s)) => {
          // on one cylinder, the material on its two sides
          let axis = a.x_axis.cross(a.y_axis)
          let off = b.origin - a.origin
          let off = off - axis.scale(off.dot(axis))
          if (r - s).abs() < 1.0e-9 &&
            off.len() < 1.0e-9 &&
            axis.cross(b.x_axis.cross(b.y_axis)).len() < 1.0e-9 {
            let out = (f : DFace) => {
              let ((u0, u1), (v0, v1)) = f.domain
              let (p, x, y) = surface_at(
                f.nurbs.unwrap_or(f.surface),
                0.5 * (u0 + u1),
                0.5 * (v0 + v1),
              )
              let n = x.cross(y)
              let d = p - a.origin
              ((d - axis.scale(d.dot(axis))).dot(n) > 0.0) == f.forward
            }
            guard out(f) == out(g) else { raise hard() }
          }
        }
        (Plane(..), Plane(..)) => {
          let (p, n) = self.flat_face(i)
          let (q, m) = self.flat_face(j)
          if n.dot(m) >= 0.0 ||
            n.cross(m).len() > 1.0e-9 ||
            (q - p).dot(n).abs() > 1.0e-9 {
            continue
          }
          let on = (big : DFace, small : DFace) => {
            guard big.surface is Plane(origin~, u_axis~, v_axis~) else {
              raise hard()
            }
            let out : Array[Array[@values.Vec2]] = []
            for l in small.loops {
              out.push(
                self
                .outline_of(l, 32)
                .map(p => on_plane(origin, u_axis, v_axis, p)),
              )
            }
            out
          }
          guard outlines_overlap(on(f, f), on(f, g)) else { continue }
          let within = (big : DFace, small : DFace) => {
            guard small.loops is [l] else { return false }
            let around = on(big, big)
            for p in self.loop_points(l, 32) {
              guard big.surface is Plane(origin~, u_axis~, v_axis~) &&
                inside_loops(around, on_plane(origin, u_axis, v_axis, p)) else {
                return false
              }
              for k in big.loops {
                for q in k {
                  guard at(self.edges, q.edge).nearest(p) > 1.0e-6 else {
                    return false
                  }
                }
              }
            }
            // none of its gaps in there
            let inner = on(big, small)
            for k in 1..<around.length() {
              for p in at(around, k) {
                guard !inside_loops(inner, p) else { return false }
              }
            }
            true
          }
          let (big, small) = if within(f, g) {
            (i, j)
          } else if within(g, f) {
            (j, i)
          } else {
            raise hard()
          }
          let (b, s) = (at(faces, big), at(faces, small))
          let turned = b.forward != s.forward
          let gap : Array[DUse] = []
          let rim = at(s.loops, 0)
          for k in 0..<rim.length() {
            let q = at(rim, if turned { rim.length() - 1 - k } else { k })
            gap.push({
              edge: q.edge,
              forward: q.forward != turned,
              pcurve: plane_pcurve(b.surface, at(self.edges, q.edge)),
            })
          }
          faces[big] = { ..b, loops: [..b.loops, gap], }
          faces[small] = { ..s, loops: [], }
        }
        _ => ()
      }
    }
  }
  { ..self, faces, }
}
