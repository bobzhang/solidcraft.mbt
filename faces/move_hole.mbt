// New in this port, not ported: a round hole, straight or tapered, moved level, to where it runs into a
// side of the body or a corner. The original offsets the wall and finds the new
// edges where it meets what is there (solidcore/crates/solidcore-offset); here the hole is filled
// and drilled again at its new place, which gives the same body.

///|
/// The body with the hole whose wall the `faces` are, shifted by `shift`; `None` where they aren't
/// the whole wall of a round hole between two flat ends that the shift runs along.
fn Model::hole_moved(
  self : Model,
  body : @brep.Brep,
  faces : Array[Int32],
  shift : @values.Vec3,
) -> Edited? raise FacesError {
  guard faces is [first, ..] else { return None }
  // its axis, and its radius by the height on it
  let (o, z, wide) = match self.face(first).sup {
    Cyl(o, z, r) => (o, z, (_ : Double) => r)
    Cone(o, z, k) => (o, z, (h : Double) => k * h)
    _ => return None
  }
  let near = 1.0e-9 * fmax(self.size, 1.0)
  guard shift.dot(z).abs() <= near else { return None }
  let users = self.users()
  // its rims: height, angle round, the flat faces there
  let rims : Array[(Double, Double, Array[Int32])] = []
  for i in faces {
    let f = self.face(i)
    guard f.outward() < 0.0 else { return None }
    for l in f.loops {
      for u in l {
        let list = at(users, u.edge)
        guard list.length() == 2 else { return None }
        if list.iter().all(g => faces.contains(g)) {
          continue
        }
        let g = if faces.contains(list[0]) { list[1] } else { list[0] }
        guard self.face(g).sup is Plane(_, n) &&
          n.cross(z).len() <= 1.0e-9 &&
          self.edge(u.edge).path.shape is Arc(c, t0, t1) else {
          return None
        }
        let h = (c.o - o).dot(z)
        let mut put = false
        for k, rim in rims {
          if (rim.0 - h).abs() <= near {
            let flat = rim.2
            if !flat.contains(g) {
              flat.push(g)
            }
            rims[k] = (rim.0, rim.1 + (t1 - t0).abs(), flat)
            put = true
          }
        }
        if !put {
          rims.push((h, (t1 - t0).abs(), [g]))
        }
      }
    }
  }
  guard rims is [a, b] &&
    (a.1 - @values.TAU).abs() <= 1.0e-6 &&
    (b.1 - @values.TAU).abs() <= 1.0e-6 else {
    return None
  }
  let (low, high) = if a.0 < b.0 { (a, b) } else { (b, a) }
  let rod = (to : @values.Vec3) => {
    let foot = o + z.scale(low.0) + to
    let tall = high.0 - low.0
    let made = Some(
      if self.face(first).sup is Cone(_, _, _) {
        @primitives.make_cone(foot, z, wide(low.0), wide(high.0), tall)
      } else {
        @primitives.make_cylinder(foot, z, wide(0.0), tall)
      },
    ) catch {
      e => raise Unsupported("a hole moved (\{e})")
    }
    guard made is Some(made) else { raise Broken("a hole moved") }
    made.brep
  }
  let put = (a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) => {
    let made = @boolean.boolean(a, b, op) catch {
      e => raise Unsupported("a hole moved to where it runs into \{e}")
    }
    guard made.body is Some(whole) else {
      raise Unsupported("a move that leaves nothing of the body")
    }
    (whole, made.origins)
  }
  let old = rod(v3(0.0, 0.0, 0.0))
  let (filled, first) = put(body, old, Union)
  let filled_from = first.map(o => [ for f in o.faces if f.0 == 0 => f.1 ])
  let new = rod(shift)
  let (whole, second) = put(filled, new, Difference)
  let walls = Model::of(new)
  let from = []
  for origin in second {
    let list : Array[Int32] = []
    let add = (more : Array[Int32]) => {
      for i in more {
        if !list.contains(i) {
          list.push(i)
        }
      }
    }
    for f in origin.faces {
      if f.0 == 0 {
        add(at(filled_from, f.1))
      } else {
        match walls.face(f.1).sup {
          Plane(p, _) => {
            let h = (p - o).dot(z)
            add(
              if (h - low.0).abs() <= (h - high.0).abs() {
                low.2
              } else {
                high.2
              },
            )
          }
          _ => add(faces)
        }
      }
    }
    list.sort()
    from.push(list)
  }
  // The app refuses one that runs into another hole, and one that opens a side which doesn't go
  // from rim to rim, as with a hole that ends inside or a step (packs 452600 and 454700).
  let made = Model::of(whole)
  let within = (i : Int32) => {
    for l in self.face(i).loops {
      for u in l {
        for v in [self.edge(u.edge).ends.0, self.edge(u.edge).ends.1] {
          let h = (self.point(v) - o).dot(z)
          if (h - low.0).abs() > 1.0e3 * near &&
            (h - high.0).abs() > 1.0e3 * near {
            return false
          }
        }
      }
    }
    true
  }
  for list in made.users() {
    if list.iter().any(i => at(from, i).contains(faces[0])) {
      for i in list {
        if at(from, i).contains(faces[0]) {
          continue
        }
        if !(made.face(i).sup is Plane(_, _)) || !at(from, i).iter().all(within) {
          return None
        }
      }
    }
  }
  Some({ body: whole, faces: from, added: [], })
}
