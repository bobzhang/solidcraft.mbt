// New in this port, not ported: a flat face turned so that part of it goes out of the material and
// part into it, where the edges round it don't stay as they are: it opens a hole that ran beneath,
// or a sink beside it comes to reach a side. The original finds all the new edges at once
// (solidcore/crates/solidcore-offset); here the face is first raised over its new plane, and the
// body then cut there.

///|
/// How far along `up` a curve goes at most, over a circle or ellipse by the whole of it.
fn highest(path : Curved, up : @values.Vec3) -> Double raise FacesError {
  match path.shape {
    Line(a, b) => fmax(a.dot(up), b.dot(up))
    Arc(c, _, _) =>
      c.o.dot(up) + @det.hypot(c.a * c.x.dot(up), c.b * c.y.dot(up))
    Free => {
      let mut top = -1.0e300
      for i in 0..<=32 {
        top = fmax(top, path.at(i.to_double() / 32.0).0.dot(up))
      }
      top
    }
  }
}

///|
/// The body with the flat face `i` on the plane `m` takes it to; `None` where the body doesn't all
/// lie to the one side of the face.
fn Model::tilted(
  self : Model,
  body : @brep.Brep,
  i : Int32,
  m : Motion,
) -> Edited? raise FacesError {
  let f = self.face(i)
  guard f.sup is Plane(o, n) else { return None }
  let up = n.scale(f.outward())
  let near = 1.0e-7 * fmax(self.size, 1.0)
  let users = self.users()
  // a round beside it stays where it is, which raising the face wouldn't leave
  for l in f.loops {
    for u in l {
      let list = at(users, u.edge)
      guard list.length() == 2 else { return None }
      if self.smooth(u.edge, list[0], list[1]) {
        return None
      }
    }
  }
  for k, e in self.edges {
    if !at(users, k).is_empty() && highest(e.path, up) > o.dot(up) + near {
      return None
    }
  }
  for g in self.faces {
    if g is Some(g) &&
      !(g.sup is (Plane(_, _) | Cyl(_, _, _) | Cone(_, _, _))) &&
      self.face_cloud(g).ends(up).1 > o.dot(up) + near {
      return None
    }
  }
  let to = m.point(o)
  let way = m.turn(up)
  guard way.dot(up) > 0.1 else { return None }
  // how far the new plane lies over a point, along the old one's normal
  let over = (p : @values.Vec3) => (to - p).dot(way) / way.dot(up)
  let corners = (model : Model, k : Int32) => {
    let out = []
    for l in model.face(k).loops {
      for u in l {
        for j in 0..<4 {
          out.push(model.edge(u.edge).path.at(j.to_double() / 4.0).0)
        }
      }
    }
    out
  }
  let mut rise = 0.0
  for p in corners(self, i) {
    rise = fmax(rise, over(p))
  }
  guard rise > near else { return None }
  let mut raised : Edited? = None
  let mut far = 1.1 * rise
  for _ in 0..<4 {
    let made = offset_faces(body, [i], far)
    let model = Model::of(made.body)
    let mut short = false
    let mut found = false
    for k, from in made.faces {
      if from.contains(i) {
        found = true
        if corners(model, k).iter().any(p => over(p) > -0.01 * rise) {
          short = true
        }
      }
    }
    if found && !short {
      raised = Some(made)
      break
    }
    far = 1.6 * far
  }
  guard raised is Some(raised) else { return None }
  // the point of the new plane beside the body's middle
  let c = body.vertices.fold(init=v3(0.0, 0.0, 0.0), (s, v) => {
    s + v.point.scale(1.0 / body.vertices.length().to_double())
  })
  let foot = c + way.scale((to - c).dot(way))
  let wide = 4.0 * (self.size + far)
  let tool = @primitives.make_cylinder(foot, way, wide, wide).brep catch {
      e => raise Unsupported("a face turned (\{e})")
    }
  let made = @boolean.boolean(raised.body, tool, Difference) catch {
    e => raise Unsupported("a face turned to where it runs into \{e}")
  }
  guard made.body is Some(whole) else {
    raise Unsupported("a move that leaves nothing of the body")
  }
  let from = made.origins.map(origin => {
    let list : Array[Int32] = []
    for g in origin.faces {
      for k in (if g.0 == 0 { at(raised.faces, g.1) } else { [i] }) {
        if !list.contains(k) {
          list.push(k)
        }
      }
    }
    list.sort()
    list
  })
  // (the app refuses one that leaves nothing of a face beside it, as a bevel or a step's wall: pack
  // 454800)
  for k in 0..<body.faces.length() {
    if !from.iter().any(list => list.contains(k)) {
      return None
    }
  }
  Some({ body: whole, faces: from, added: [], })
}
