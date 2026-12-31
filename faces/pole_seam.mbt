// New in this port, not ported: seams for a ball's faces that a move has laid over one of the
// ball's poles, or both.

///|
/// Gives each ball's face with a pole inside it a seam to that pole, along the meridian the surface
/// starts at, from the pole to where it first meets the outline; and a corner to each edge that has
/// come to run on over a pole.
fn Model::pole_seams(self : Model) -> Unit raise FacesError {
  let near = 1.0e-7 * fmax(self.size, 1.0)
  for f in self.faces {
    guard f is Some(f) && f.sup is Ball(o, r) && f.surface is Sphere(frame~, ..) else {
      continue
    }
    let z = unit_of(frame.x_axis.cross(frame.y_axis))
    let x = unit_of(frame.x_axis)
    for way in [1.0, -1.0] {
      let up = z.scale(way)
      if !self.corner_at(f, o + up.scale(r), near) {
        self.seam_to(f, o, r, up, x, near)
      }
    }
  }
}

///|
/// Whether a face's outline goes through a point, which is a corner of it then: an edge running
/// over it is cut there.
fn Model::corner_at(
  self : Model,
  f : MFace,
  p : @values.Vec3,
  near : Double,
) -> Bool raise FacesError {
  for l in f.loops {
    for u in l {
      let e = self.edge(u.edge)
      if (self.point(e.ends.0) - p).len() <= near ||
        (self.point(e.ends.1) - p).len() <= near {
        return true
      }
    }
  }
  let mut found = false
  let looked : Array[Int32] = []
  for l in f.loops {
    for u in l.copy() {
      if looked.contains(u.edge) {
        continue
      }
      looked.push(u.edge)
      let e = self.edge(u.edge)
      guard e.path.shape is Arc(c, t0, t1) else { continue }
      let t = c.angle(p)
      let t = t + ((t0 - t) / @values.TAU).ceil() * @values.TAU
      if t < t1 && (c.at(t) - p).len() <= near {
        let old = self.edge(u.edge)
        let v = self.add_vertex(p)
        let first = self.add_edge(turned_arc(c, t0, t), old.ends.0, v)
        let second = self.add_edge(turned_arc(c, t, t1), v, old.ends.1)
        self.put_two(u.edge, first, second)
        found = true
      }
    }
  }
  found
}

///|
/// Puts two edges in the place of one, in every face.
fn Model::put_two(
  self : Model,
  e : Int32,
  first : Int32,
  second : Int32,
) -> Unit {
  for f in self.faces {
    guard f is Some(f) &&
      f.loops.iter().any(l => l.iter().any(u => u.edge == e)) else {
      continue
    }
    f.loops = f.loops.map(l => {
      let out : Array[MUse] = []
      for u in l {
        if u.edge == e {
          let (a, b) = if u.forward { (first, second) } else { (second, first) }
          out.push({ edge: a, forward: u.forward, pcurve: None, })
          out.push({ edge: b, forward: u.forward, pcurve: None, })
        } else {
          out.push(u)
        }
      }
      out
    })
    f.anew()
  }
}

///|
/// The face's net and its edges' places in it are to be made again.
fn MFace::anew(self : MFace) -> Unit {
  self.nurbs = None
  for l in self.loops {
    for u in l {
      u.pcurve = None
    }
  }
}

///|
/// The seam from the pole towards `up`, if that lies inside the face.
fn Model::seam_to(
  self : Model,
  f : MFace,
  o : @values.Vec3,
  r : Double,
  up : @values.Vec3,
  x : @values.Vec3,
  near : Double,
) -> Unit raise FacesError {
  let side = up.cross(x)
  // where the meridian first meets the outline: its angle from the pole, loop, edge and place
  let mut hit : (Double, Int32, MUse, Double)? = None
  for k, l in f.loops {
    for u in l {
      let path = self.edge(u.edge).path
      let off = (t : Double) => {
        let (p, _) = path.at(t) catch { _ => return 1.0 }
        (p - o).dot(side)
      }
      for t in [0.0, 1.0, ..scanned(off, 0.0, 1.0, 256)] {
        let p = path.at(t).0 - o
        if p.dot(side).abs() <= near && p.dot(x) > 0.0 {
          let turn = @det.atan2(p.dot(x), p.dot(up))
          if hit is Some((best, _, _, _)) && best <= turn {
            continue
          }
          hit = Some((turn, k, u, t))
        }
      }
    }
  }
  guard hit is Some((turn, k, u, t)) else { return }
  let edge = self.edge(u.edge)
  // the face lies to the left of its outline: whether the way down the meridian comes out of it
  let (p, along) = edge.path.at(t)
  let left = f.sup
    .grad(p)
    .scale(f.sign)
    .cross(unit_of(if u.forward { along } else { -along }))
  let (s, c) = @det.sin_cos(turn)
  let down = x.scale(c) - up.scale(s)
  if down.dot(left) > -1.0e-6 {
    return
  }
  let corner = if (self.point(edge.ends.0) - p).len() <= near {
    edge.ends.0
  } else if (self.point(edge.ends.1) - p).len() <= near {
    edge.ends.1
  } else {
    let fresh = self.add_vertex(p)
    ignore(self.cut_edge(u.edge, [(t, fresh)]))
    fresh
  }
  let pole = self.add_vertex(o + up.scale(r))
  let conic : Conic = { o, x: up, y: x, a: r, b: r, }
  let seam = self.add_edge(arc_path(conic, 0.0, turn), pole, corner)
  let out : Array[MUse] = []
  let mut done = false
  for u in f.loops[k] {
    out.push(u)
    let ends = self.edge(u.edge).ends
    if !done && (if u.forward { ends.1 } else { ends.0 }) == corner {
      out.push({ edge: seam, forward: false, pcurve: None, })
      out.push({ edge: seam, forward: true, pcurve: None, })
      done = true
    }
  }
  f.loops[k] = out
  f.anew()
}
