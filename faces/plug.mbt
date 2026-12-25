// New in this port, not ported: the solid a move adds or takes away, between the old faces
// and the new ones and closed by strips of the surfaces round them. Where a move runs into
// the rest of the body, the exact booleans put it on or cut it off.

///|
/// Whether edge `path` goes all round the axis of `sup`.
fn goes_round(path : Curved, sup : Sup) -> Bool raise FacesError {
  if sup is (Plane(_, _) | Other(_)) {
    return false
  }
  let c = Chart::of(
    sup,
    Plane(
      origin=v3(0.0, 0.0, 0.0),
      u_axis=v3(1.0, 0.0, 0.0),
      v_axis=v3(0.0, 1.0, 0.0),
    ),
  )
  let mut near = c.at(path.at(0.0).0, v2(0.0, 0.0)).0
  let first = near.x
  for i in 1..<=SPOTS {
    near = c.at(path.at(i.to_double() / SPOTS.to_double()).0, near).0
  }
  (near.x - first).abs() > PI
}

///|
/// A record surface on the support, turned ones without their form.
fn Sup::surface(self : Sup) -> @brep.Surface raise FacesError {
  let frame = (o : @values.Vec3, z : @values.Vec3) => {
    let x = square_to(z)
    ({ origin: o, x_axis: x, y_axis: z.cross(x), } : @brep.Frame)
  }
  match self {
    Plane(o, n) => {
      let x = square_to(n)
      Plane(origin=o, u_axis=x, v_axis=n.cross(x))
    }
    Cyl(o, z, r) => Cylinder(frame=frame(o, z), radius=r)
    Cone(o, z, k) =>
      Cone(frame=frame(o, z), radius_at_origin=0.0, half_angle=@det.atan(k))
    Ball(o, r) => Sphere(frame=frame(o, v3(0.0, 0.0, 1.0)), radius=r)
    Ring(o, z, major, r) =>
      Torus(
        frame=frame(o, z),
        major_radius=major,
        minor_radius=r,
        tube_start=0.0,
      )
    Other(s) => raise Unsupported("a new face on \{s}")
  }
}

///|
/// A face from its loops walked with the material on the left seen from outside.
fn MFace::made(
  sup : Sup,
  surface : @brep.Surface,
  outward : Double,
  walks : Array[Array[(Int32, Bool)]],
  from : Array[Int32],
) -> MFace {
  let out = outward > 0.0
  {
    surface,
    nurbs: None,
    domain: ((0.0, 1.0), (0.0, 1.0)),
    sup,
    sign: 1.0,
    out,
    loops: walks.map(w => {
      let l : Array[MUse] = w.map(u => {
        edge: u.0,
        forward: u.1 == out,
        pcurve: None,
      })
      if !out {
        l.rev_in_place()
      }
      l
    }),
    points: [],
    shell: 0,
    from,
    was: None,
  }
}

///|
priv struct Plug {
  body : @brep.Brep
  /// Per face: the input's face it is of; none for the wall of a step.
  from : Array[Array[Int32]]
  /// Per face: which way out the input has it, against its support's gradient; 0 for one
  /// that isn't of the input's boundary.
  want : Array[Double]
  /// The plug's own outward way.
  have : Array[Double]
}

///|
/// The solid between the moved faces and their places at the end of the move. `adds`: it
/// lies outside the body.
fn Model::plug(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
  adds : Bool,
  scale : Double,
) -> Plug raise FacesError {
  let users = self.users()
  let p : Model = {
    tolerance: self.tolerance,
    vertices: [],
    edges: [],
    faces: [],
    regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
    size: self.size,
  }
  let want = []
  let old_v : Map[Int32, Int32] = Map([])
  let new_v : Map[Int32, Int32] = Map([])
  let old_e : Map[Int32, Int32] = Map([])
  let new_e : Map[Int32, Int32] = Map([])
  let small = 1.0e-7 * fmax(scale, 1.0)
  for v, q in rim.points {
    let old = p.add_vertex(self.point(v))
    old_v[v] = old
    // a corner on the line a flat face turns about stays
    new_v[v] = if (q - self.point(v)).len() <= small {
      old
    } else {
      p.add_vertex(q)
    }
  }
  let get = (m : Map[Int32, Int32], k : Int32) => {
    match m.get(k) {
      Some(x) => x
      None => raise Broken("a plug's corner")
    }
  }
  for e, path in rim.paths {
    let edge = self.edge(e)
    old_e[e] = p.add_edge(
      edge.path,
      get(old_v, edge.ends.0),
      get(old_v, edge.ends.1),
    )
    // and so does the edge along it
    let stays = edge.ends.0 != edge.ends.1 &&
      get(old_v, edge.ends.0) == get(new_v, edge.ends.0) &&
      get(old_v, edge.ends.1) == get(new_v, edge.ends.1) &&
      edge.path.shape is Line(_, _) &&
      path.shape is Line(_, _)
    new_e[e] = if stays {
      get(old_e, e)
    } else {
      p.add_edge(path, get(new_v, edge.ends.0), get(new_v, edge.ends.1))
    }
  }
  // strips: the edge, the way the moved face walks it seen from outside, and its surface
  let strips : Array[(Int32, Bool, Int32?, Sup)] = []
  for i, m in movers {
    let f = self.face(i)
    guard (m.sup)(1.0) is Some(sup) else {
      raise Unsupported("a face that closes to nothing")
    }
    let walks = f.loops.map(l => {
      let w = l.map(u => (u.edge, u.forward == f.out))
      if !f.out {
        w.rev_in_place()
      }
      w
    })
    for w in walks {
      for u in w {
        let list = at(users, u.0)
        let g = if at(list, 0) == i { at(list, 1) } else { at(list, 0) }
        if movers.contains(g) || get(old_e, u.0) == get(new_e, u.0) {
          continue
        }
        if rim.steps.contains(u.0) {
          strips.push((u.0, u.1, None, self.guide(u.0, f.sup)))
        } else {
          strips.push((u.0, u.1, Some(g), self.face(g).sup))
        }
      }
    }
    let renamed = (names : Map[Int32, Int32], turn : Bool) => {
      walks.map(w => {
        let w = w.map(u => (get(names, u.0), u.1 != turn))
        if turn {
          w.rev_in_place()
        }
        w
      })
    }
    // against the gradient, seen from outside the body
    let outward = f.outward()
    p.faces.push(
      Some(
        MFace::made(
          f.sup,
          f.surface,
          if adds {
            -outward
          } else {
            outward
          },
          renamed(old_e, adds),
          [i],
        ),
      ),
    )
    want.push(0.0)
    p.faces.push(
      Some(
        MFace::made(
          sup,
          (m.surface)(f.surface),
          if adds {
            outward
          } else {
            -outward
          },
          renamed(new_e, !adds),
          [i],
        ),
      ),
    )
    want.push(0.0)
  }
  // risers: from each corner's old place to its new one, along both strips there
  let risers : Map[Int32, Int32] = Map([])
  let at_corner : Map[Int32, Array[Int32]] = Map([])
  let whole = strips.map(s => {
    let ends = self.edge(s.0).ends
    ends.0 == ends.1 && !goes_round(self.edge(s.0).path, s.3)
  })
  for k, s in strips {
    if whole[k] {
      continue
    }
    let ends = self.edge(s.0).ends
    for v in [ends.0, ends.1] {
      match at_corner.get(v) {
        Some(list) => list.push(k)
        None => at_corner[v] = [k]
      }
    }
  }
  for v, list in at_corner {
    if get(old_v, v) == get(new_v, v) {
      continue
    }
    guard list.length() == 2 else {
      raise Unsupported("a corner where a moved face touches itself")
    }
    let a = p.point(get(old_v, v))
    let b = p.point(get(new_v, v))
    let s = strips[list[0]].3
    let t = strips[list[1]].3
    let hint = line_path(a, b)
    let path = if s.same(t, a, self.size, 1.0e-6) {
      match s {
        Plane(_, _) => hint
        _ => {
          guard s.axis() is Some((o, z)) else {
            raise Unsupported("a corner on \{s.name()}")
          }
          let n = unit_of(z.cross(across(a - o, z)))
          match joined(s, Plane(o, n), a, b, false, hint, scale) {
            Some(x) => x
            None => raise Unsupported("a corner that moves back over itself")
          }
        }
      }
    } else {
      match joined(s, t, a, b, false, hint, scale) {
        Some(x) => x
        None => raise Unsupported("a corner that moves back over itself")
      }
    }
    risers[v] = p.add_edge(path, get(old_v, v), get(new_v, v))
  }
  for k, s in strips {
    let (e, way, g, sup) = s
    let ends = self.edge(e).ends
    let (a, b) = if way { ends } else { (ends.1, ends.0) }
    let o = get(old_e, e)
    let n = get(new_e, e)
    // the strip lies to the left of the walk: towards the new edge from the old, or back
    guard rim.paths.get(e) is Some(path) else { raise Broken("a plug's edge") }
    // (where the two edges are farthest apart: a leaning pin's rims touch in the middle)
    let mut outward = 0.0
    let mut against = 0.0
    let mut size = 0.0
    for t in [0.5, 0.125, 0.25, 0.375, 0.625, 0.75, 0.875] {
      let (from, d) = self.edge(e).path.at(t)
      let along = if way { d } else { -d }
      let up = path.at(t).0 - from
      let x = along.cross(up).dot(sup.grad(from)) *
        (if adds { 1.0 } else { -1.0 })
      size = fmax(size, along.len() * up.len())
      if x * outward < 0.0 {
        if x.abs() > outward.abs() {
          against = outward.abs()
          outward = x
        } else {
          against = fmax(against, x.abs())
        }
      } else if x.abs() > outward.abs() {
        outward = x
      }
    }
    if outward.abs() <= 1.0e-9 * size {
      raise Unsupported("a move along the surface beside the face")
    }
    if against > 0.1 * outward.abs() {
      raise Unsupported("a face whose edge crosses where it was as it moves")
    }
    let walks = if whole[k] {
      if adds {
        [[(o, way)], [(n, !way)]]
      } else {
        [[(n, way)], [(o, !way)]]
      }
    } else {
      let riser = (v : Int32, up : Bool) => {
        match risers.get(v) {
          Some(e) => [(e, up)]
          None => []
        }
      }
      if adds {
        [[(o, way), ..riser(b, true), (n, !way), ..riser(a, false)]]
      } else {
        [[(n, way), ..riser(b, false), (o, !way), ..riser(a, true)]]
      }
    }
    if walks.length() == 2 {
      // the wider loop goes round the other
      let wide = (c : Curved) => {
        let q = c.at(0.0).0
        let mut w = 0.0
        for i in 1..<8 {
          w = fmax(w, (c.at(i.to_double() / 8.0).0 - q).len())
        }
        w
      }
      if wide(p.edge(walks[0][0].0).path) < wide(p.edge(walks[1][0].0).path) {
        walks.rev_in_place()
      }
    }
    let surface = match g {
      Some(g) =>
        match self.face(g).surface {
          Plane(..) | PlaneThrough(..) => self.face(g).surface
          _ => sup.surface()
        }
      None => sup.surface()
    }
    p.faces.push(
      Some(
        MFace::made(
          sup,
          surface,
          if outward > 0.0 {
            1.0
          } else {
            -1.0
          },
          walks,
          match g {
            Some(g) => [g]
            None => []
          },
        ),
      ),
    )
    want.push(
      match g {
        Some(g) => self.face(g).outward()
        None => 0.0
      },
    )
  }
  let marks = p.faces.mapi((i, f) => {
    match f {
      Some(f) => (f.from.copy(), at(want, i), f.outward())
      None => ([], 0.0, 0.0)
    }
  })
  // the record's order of faces, followed by a number in place of the names
  for i, f in p.faces {
    if f is Some(f) {
      f.from.clear()
      f.from.push(i)
    }
  }
  let (body, order) = p.finish()
  {
    body,
    from: order.map(l => at(marks, at(l, 0)).0),
    want: order.map(l => at(marks, at(l, 0)).1),
    have: order.map(l => at(marks, at(l, 0)).2),
  }
}

///|
/// The plug with the round holes in the flat faces beside it carried on through it, where a
/// round that follows a wall rolls over their mouths: the original keeps such a hole open
/// (`a_round_that_follows_a_wall_over_a_pin_or_a_hole_keeps_it` of its
/// crates/engine/src/tests/offset_over_features.rs). One that a flat moved face would pass is
/// left to be refused.
fn Plug::bored(
  self : Plug,
  model : Model,
  movers : Map[Int32, Mover],
  scale : Double,
) -> Plug raise FacesError {
  let rolls = movers
    .iter()
    .any(m => {
      model.faces.get(m.0)
      is Some(Some({ sup: Cyl(_, _, _) | Ring(_, _, _, _), .. }))
    })
  if !rolls {
    return self
  }
  let users = model.users()
  let mut plug = self
  let near = 1.0e-7 * fmax(scale, 1.0)
  for i, f in model.faces {
    guard f is Some(f) && f.sup is Plane(o, g) && !movers.contains(i) else {
      continue
    }
    let up = g.scale(f.outward())
    for l in f.loops {
      // one wall all round, that goes down into the body
      let walls : Array[Int32] = []
      for u in l {
        for k in at(users, u.edge) {
          if k != i && !walls.contains(k) {
            walls.push(k)
          }
        }
      }
      guard !walls.is_empty() && !walls.any(k => movers.contains(k)) else {
        continue
      }
      let wall = model.face(walls[0])
      guard wall.sup is Cyl(c, z, r) &&
        wall.outward() < 0.0 &&
        z.cross(up).len() <= 1.0e-9 &&
        walls.all(k => {
          model.faces.get(k) is Some(Some(w)) &&
          w.outward() < 0.0 &&
          w.sup.same(wall.sup, c, model.size, 1.0e-6)
        }) else {
        continue
      }
      let mut turn = 0.0
      for u in l {
        if model.edge(u.edge).path.shape is Arc(_, a, b) {
          turn += (b - a).abs()
        }
      }
      if (turn - 2.0 * PI).abs() > 1.0e-9 {
        continue
      }
      let mut deep = 0.0
      for k in walls {
        guard model.faces.get(k) is Some(Some(w)) else { continue }
        for l in w.loops {
          for u in l {
            let path = model.edge(u.edge).path
            for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
              deep = fmax(deep, (o - path.at(t).0).dot(up))
            }
          }
        }
      }
      if deep <= near {
        continue
      }
      // nothing of the plug over the mouth: the hole is as it was
      let mut over = false
      for e in plug.body.edges {
        let path = Curved::of(e)
        for t in 0..<8 {
          over = over || (path.at(t.to_double() / 8.0).0 - o).dot(up) > near
        }
      }
      if !over {
        continue
      }
      let mouth = c - up.scale((c - o).dot(up))
      // no flat moved face may come over it
      let side = square_to(up)
      let across_ = up.cross(side)
      let mut passed = false
      for j, m in movers {
        let from = model.face(j)
        guard from.sup is Plane(_, _) && (m.sup)(1.0) is Some(Plane(q, n)) else {
          continue
        }
        let n = n.scale(from.outward())
        for k in 0..<32 {
          let a = PI * k.to_double() / 16.0
          let p = mouth +
            side.scale(r * @det.cos(a)) +
            across_.scale(r * @det.sin(a))
          passed = passed || (p - q).dot(n) < near
        }
      }
      if passed {
        continue
      }
      let drill = @primitives.make_cylinder(
        mouth - up.scale(fmin(deep, scale * 0.25)),
        up,
        r,
        scale * 4.0,
      ) catch {
        e => raise Unsupported("a hole a round rolls over (\{e.message()})")
      }
      let made = @boolean.boolean(plug.body, drill.brep, Difference) catch {
        _ => raise Unsupported("a round that rolls over the edge of a hole")
      }
      guard made.body is Some(body) else {
        raise Unsupported("a round that ends inside a hole")
      }
      let from = []
      let want = []
      let have = []
      for o in made.origins {
        guard o.faces is [first, .. rest] && !rest.any(x => x.0 != first.0) else {
          raise Unsupported("a round that rolls over the edge of a hole")
        }
        if first.0 == 0 {
          let list = []
          for x in o.faces {
            for y in at(plug.from, x.1) {
              if !list.contains(y) {
                list.push(y)
              }
            }
          }
          from.push(list)
          want.push(at(plug.want, first.1))
          have.push(at(plug.have, first.1))
        } else {
          let list = []
          for k in walls {
            for x in model.face(k).from {
              list.push(x)
            }
          }
          from.push(list)
          want.push(-1.0)
          have.push(-1.0)
        }
      }
      plug = { body, from, want, have, }
    }
  }
  plug
}
