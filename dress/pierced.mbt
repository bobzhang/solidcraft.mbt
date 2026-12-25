// New in this port, not ported: whether a shell's inner walls come out through an opened face. The
// cup round a pocket or a blind hole does, whose bottom is nearer to that face than the walls are
// thick; the original's ends at the opened face.

///|
/// How far `p` is outside an opened face's surface, flat or round.
fn Draft::past_opened(
  self : Draft,
  face : Int32,
  p : @values.Vec3,
) -> Double raise DressError {
  let f = at(self.faces, face)
  match f.surface {
    Plane(..) => {
      let (o, n) = self.flat_face(face)
      (p - o).dot(n)
    }
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let r = p - frame.origin
      let far = (r - axis.scale(r.dot(axis))).len() - radius
      if self.bulges(face) {
        far
      } else {
        -far
      }
    }
    _ => 0.0
  }
}

///|
/// Whether some of the body's edges and corners, moved in with its walls to where they are in `moved`, come
/// through an opened face's surface.
fn Draft::pierced(
  self : Draft,
  moved : Draft,
  opened : Array[Int32],
) -> Bool raise DressError {
  // (the edges of an opened face move along it)
  let own : Array[Int32] = []
  for i in opened {
    for l in at(self.faces, i).loops {
      own.append(l.map(q => q.edge))
    }
  }
  let place = (d : Draft, k : Int32, t : Double) => {
    let e = at(d.edges, k)
    let (a, b) = e.interval
    curve_at(e.nurbs.unwrap_or(e.curve), a + (b - a) * t).0
  }
  let through = (p : @values.Vec3, to : @values.Vec3) => {
    for i in opened {
      if self.past_opened(i, p) < -1.0e-7 && self.past_opened(i, to) > 1.0e-7 {
        return true
      }
    }
    false
  }
  // (a cone's point, which its seam may end short of now)
  for i, v in self.vertices {
    if through(v.point, at(moved.vertices, i).point) {
      return true
    }
  }
  for j, f in self.faces {
    if opened.contains(j) {
      continue
    }
    for l in f.loops {
      for q in l {
        if own.contains(q.edge) {
          continue
        }
        for k in 0..<=8 {
          let t = k.to_double() / 8.0
          if through(place(self, q.edge, t), place(moved, q.edge, t)) {
            return true
          }
        }
      }
    }
  }
  false
}
