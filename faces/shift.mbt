// New in this port, not ported: moving faces' supports and trimming what is round them again.
// The original's kernel does it in solidcore/crates/solidcore-offset (offset_faces.rs); this
// follows its results, not its steps.

///|
/// How one face moves: its support a part of the way there.
priv struct Mover {
  /// `None`: it closes to nothing on the way.
  sup : (Double) -> Sup?
  /// A surface carried along with it.
  carry : (Sup, Double) -> Sup
  /// The record's surface at the end of the way, a turned one without its form.
  surface : (@brep.Surface) -> @brep.Surface
  /// A surface this package only shifts whole, and its shift.
  rigid : @values.Vec3?
  /// Its whole shift, where it is only shifted: a flat face, and the rounds beside it.
  slides : @values.Vec3?
}

///|
/// The move by `d` along the outward normal.
fn Mover::offset(f : MFace, d : Double) -> Mover {
  let d = d * f.outward()
  {
    sup: s => f.sup.offset(d * s),
    carry: (g, _) => g,
    surface: old => {
      match old {
        Plane(origin~, u_axis~, v_axis~) =>
          match f.sup {
            Plane(_, n) => Plane(origin=origin + n.scale(d), u_axis~, v_axis~)
            _ => old
          }
        PlaneThrough(origin~, u_point~, v_point~) =>
          match f.sup {
            Plane(_, n) => {
              let m = n.scale(d)
              PlaneThrough(
                origin=origin + m,
                u_point=u_point + m,
                v_point=v_point + m,
              )
            }
            _ => old
          }
        _ => old
      }
    },
    rigid: None,
    slides: if f.sup is Plane(_, n) {
      Some(n.scale(d))
    } else {
      None
    },
  }
}

///|
fn Motion::part(self : Motion, s : Double) -> Motion {
  { ..self, angle: self.angle * s, shift: self.shift.scale(s), }
}

///|
fn Mover::motion(f : MFace, m : Motion) -> Mover {
  let frame = (g : @brep.Frame) => {
    (
      {
        origin: m.point(g.origin),
        x_axis: m.turn(g.x_axis),
        y_axis: m.turn(g.y_axis),
      } : @brep.Frame)
  }
  // `take` puts the face on its new surface while others still ask where this one goes
  let from = f.sup
  {
    sup: s => Some(from.moved(m.part(s))),
    carry: (g, s) => g.moved(m.part(s)),
    surface: old => {
      match old {
        Plane(origin~, u_axis~, v_axis~) =>
          Plane(
            origin=m.point(origin),
            u_axis=m.turn(u_axis),
            v_axis=m.turn(v_axis),
          )
        PlaneThrough(origin~, u_point~, v_point~) =>
          PlaneThrough(
            origin=m.point(origin),
            u_point=m.point(u_point),
            v_point=m.point(v_point),
          )
        Cylinder(frame=f, radius~) => Cylinder(frame=frame(f), radius~)
        Cone(frame=f, radius_at_origin~, half_angle~) =>
          Cone(frame=frame(f), radius_at_origin~, half_angle~)
        Sphere(frame=f, radius~) => Sphere(frame=frame(f), radius~)
        Torus(frame=f, major_radius~, minor_radius~, tube_start~) =>
          Torus(frame=frame(f), major_radius~, minor_radius~, tube_start~)
        _ => old
      }
    },
    rigid: None,
    slides: None,
  }
}

///|
/// The face edges of a move, all at its end.
priv struct Rim {
  points : Map[Int32, @values.Vec3]
  paths : Map[Int32, Curved]
  /// Unmoved edges cut to new ends.
  rails : Map[Int32, Curved]
  /// Edges between a moved face and an unmoved one on the same surface.
  steps : Array[Int32]
  /// Whether an unmoved edge beside a moved face closes to a point at the end of the move.
  closed : Bool
}

///|
/// Why a move can't keep the body's edges and corners as they are.
priv suberror Event {
  Event(String)
}

///|
/// The surface through edge `e` square to the surface `s` it lies within (its own seam, or a
/// line between two pieces of one surface).
fn Model::guide(self : Model, e : Int32, s : Sup) -> Sup raise FacesError {
  let path = self.edge(e).path
  let (p, d) = path.at(0.5)
  match (s, path.shape) {
    (Plane(_, n), Line(_, _)) => Plane(p, unit_of(n.cross(d)))
    (Plane(_, n), Arc(c, _, _)) if c.a == c.b => Cyl(c.o, n, c.a)
    (Cyl(o, z, _), Line(_, _)) | (Cone(o, z, _), Line(_, _)) =>
      Plane(o + z.scale((p - o).dot(z)), unit_of(z.cross(across(p - o, z))))
    (Cyl(_, _, _), Arc(c, _, _))
    | (Cone(_, _, _), Arc(c, _, _))
    | (Ball(_, _), Arc(c, _, _))
    | (Ring(_, _, _, _), Arc(c, _, _)) => Plane(c.o, unit_of(c.x.cross(c.y)))
    _ => raise Unsupported("a dividing line of this kind on \{s.name()}")
  }
}

///|
/// How many steps a move is followed in.
const STEPS : Int32 = 8

///|
/// The new corners and edges of the moved faces. `steps_taken`: one, for corners that only fit at the
/// move's end.
fn Model::rim(
  self : Model,
  movers : Map[Int32, Mover],
  scale : Double,
  ledges : Bool,
  steps_taken? : Int32 = STEPS,
) -> Rim raise {
  let users = self.users()
  // the edges at each corner
  let corner : Array[Array[Int32]] = self.vertices.map(_ => [])
  for i, e in self.edges {
    if !at(users, i).is_empty() {
      at(corner, e.ends.0).push(i)
      if e.ends.1 != e.ends.0 {
        at(corner, e.ends.1).push(i)
      }
    }
  }
  let mine : Array[Int32] = []
  let touched : Array[Int32] = []
  let steps = []
  // the two surfaces an edge lies on, from their places at `s`
  let sup_at = (f : Int32, s : Double) => {
    match movers.get(f) {
      Some(m) =>
        match (m.sup)(s) {
          Some(x) => x
          None => raise Event("a face closes to nothing")
        }
      None => self.face(f).sup
    }
  }
  let guides : Map[Int32, Sup] = Map([])
  let smooth : Map[Int32, Bool] = Map([])
  let twin = (e : Int32) => {
    let list = at(users, e)
    if list.length() != 2 {
      raise Unsupported("an open sheet's edge")
    }
    if list[0] == list[1] {
      return true
    }
    let p = self.edge(e).path.at(0.5).0
    self.face(list[0]).sup.same(self.face(list[1]).sup, p, self.size, 1.0e-6)
  }
  for i, _ in self.edges {
    let list = at(users, i)
    if list.is_empty() || !list.any(f => movers.contains(f)) {
      continue
    }
    mine.push(i)
    if list.length() == 1 {
      // a sheet's own edge goes along with its face, square to it
      guides[i] = self.wall_of(i, self.face(list[0]).sup)
    } else if twin(i) {
      guides[i] = self.guide(i, self.face(list[0]).sup)
      if !movers.contains(list[0]) || !movers.contains(list[1]) {
        steps.push(i)
      }
    } else if self.smooth(i, list[0], list[1]) {
      if ledges && movers.contains(list[0]) != movers.contains(list[1]) {
        let f = if movers.contains(list[0]) { list[0] } else { list[1] }
        guides[i] = self.guide(i, self.face(f).sup)
        steps.push(i)
      } else {
        smooth[i] = true
      }
    }
    for v in [self.edges[i].ends.0, self.edges[i].ends.1] {
      if !touched.contains(v) {
        touched.push(v)
      }
    }
  }
  let sides = (e : Int32, s : Double) => {
    let list = at(users, e)
    match guides.get(e) {
      Some(g) => {
        let f = if movers.contains(list[0]) { list[0] } else { list[1] }
        let g = match movers.get(f) {
          Some(m) => (m.carry)(g, s)
          None => g
        }
        (sup_at(f, s), g)
      }
      None => {
        let a = sup_at(list[0], s)
        let b = sup_at(list[1], s)
        if smooth.contains(e) && !(a is Other(_) || b is Other(_)) {
          match touching(a, b) {
            Some(x) => x
            None =>
              raise Unsupported(
                "\{a.name()} running smoothly into \{b.name()} beside the moved face",
              )
          }
        } else {
          (a, b)
        }
      }
    }
  }
  // the whole shift an edge or corner takes with a surface that is only shifted
  let rigid = (faces : Array[Int32]) => {
    let mut t : @values.Vec3? = None
    for f in faces {
      if movers.get(f) is Some(m) && m.rigid is Some(d) {
        if t is Some(o) && (o - d).len() > 1.0e-9 {
          raise Unsupported(
            "two blends beside the moved face going different ways",
          )
        }
        t = Some(d)
      }
    }
    t
  }
  let rails : Array[Int32] = []
  let mut closed = false
  let hold : Map[Int32, Array[Int32]] = Map([])
  for v in touched {
    let list = []
    for e in at(corner, v) {
      if !mine.contains(e) {
        list.push(e)
        if !rails.contains(e) {
          rails.push(e)
        }
      }
    }
    hold[v] = list
  }
  // surfaces that hold an unmoved edge's own curve
  let holders = (e : Int32) => {
    let path = self.edge(e).path
    match path.shape {
      Line(a, b) => {
        let d = unit_of(b - a)
        let n = square_to(d)
        [Sup::Plane(a, n), Plane(a, d.cross(n))]
      }
      Arc(c, _, _) if c.a == c.b => {
        let z = c.x.cross(c.y)
        [Plane(c.o, z), Cyl(c.o, z, c.a)]
      }
      _ => {
        let list = at(users, e)
        [self.face(at(list, 0)).sup, self.face(at(list, 1)).sup]
      }
    }
  }
  let points : Map[Int32, @values.Vec3] = Map([])
  for v in touched {
    points[v] = self.point(v)
  }
  let paths : Map[Int32, Curved] = Map([])
  let slack = slack_of(scale)
  let cut : Map[Int32, Curved] = Map([])
  for k in 1..<=steps_taken {
    let s = k.to_double() / steps_taken.to_double()
    for v in touched {
      let sups : Array[Sup] = []
      let faces : Array[Int32] = []
      let twins : Array[Int32] = []
      for e in at(corner, v) {
        for f in at(users, e) {
          if !faces.contains(f) {
            faces.push(f)
          }
        }
        if steps.contains(e) {
          for f in at(users, e) {
            if !movers.contains(f) {
              twins.push(f)
            }
          }
        }
      }
      // where two surfaces touch, one of them and one across stand for both
      let doubled : Array[Int32] = []
      for e in at(corner, v) {
        if mine.contains(e) && smooth.contains(e) {
          let list = at(users, e)
          if !(self.face(list[0]).sup is Other(_)) &&
            !(self.face(list[1]).sup is Other(_)) {
            let (a, b) = sides(e, s)
            sups.push(a)
            sups.push(b)
            doubled.append(list)
          }
        }
      }
      for f in faces {
        if movers.contains(f) && !doubled.contains(f) {
          sups.push(sup_at(f, s))
        }
      }
      let held = hold.get_or_default(v, [])
      // an unmoved edge of a piece left behind doesn't hold the corner
      let held = held.filter(e => !at(users, e).any(f => twins.contains(f)))
      match held.get(0) {
        Some(e) => sups.append(holders(e))
        None =>
          for f in faces {
            if !movers.contains(f) && !twins.contains(f) && !doubled.contains(f) {
              sups.push(sup_at(f, s))
            }
          }
      }
      for e in at(corner, v) {
        if mine.contains(e) && guides.contains(e) {
          sups.push(sides(e, s).1)
        }
      }
      let from = points.get_or_default(v, v3(0.0, 0.0, 0.0))
      let p = match rigid(faces) {
        Some(t) => self.point(v) + t.scale(s)
        None =>
          match meeting(sups, from, scale) {
            Some(p) => p
            None => raise Event("the faces at a corner no longer meet")
          }
      }
      for f in faces {
        let sup = sup_at(f, s)
        if sup is Other(_) {
          if !(movers.get(f) is Some(m) && m.rigid is Some(_)) {
            raise Unsupported("\{sup.name()} beside the moved face")
          }
        } else if !twins.contains(f) && sup.dist(p).abs() > slack {
          raise Event("a corner of more than three faces comes apart")
        }
      }
      points[v] = p
    }
    for e in mine {
      let edge = self.edge(e)
      let old = paths.get(e).unwrap_or(edge.path)
      let list = at(users, e)
      if rigid(list) is Some(t) {
        if k == steps_taken {
          let path = edge.path.shifted(t)
          for f in list {
            let sup = sup_at(f, 1.0)
            if sup is Other(_) {
              continue
            }
            for i in 1..<8 {
              let p = path.at(i.to_double() / 8.0).0
              if sup.dist(p).abs() > slack + edge.tolerance {
                raise Unsupported(
                  "a blend beside the moved face that would have to be made again",
                )
              }
            }
          }
          paths[e] = path
        }
        continue
      }
      let (a, b) = sides(e, s)
      if k < steps_taken && meet(a, b) is None {
        continue
      }
      let p = points.get_or_default(edge.ends.0, v3(0.0, 0.0, 0.0))
      let q = points.get_or_default(edge.ends.1, v3(0.0, 0.0, 0.0))
      match joined(a, b, p, q, edge.ends.0 == edge.ends.1, old, scale) {
        Some(path) => paths[e] = path
        None => raise Event("an edge of the moved face closes to nothing")
      }
    }
    for e in rails {
      let edge = self.edge(e)
      let old = cut.get(e).unwrap_or(edge.path)
      let end = (v : Int32) => {
        match points.get(v) {
          Some(p) => p
          None => self.point(v)
        }
      }
      let a = end(edge.ends.0)
      let b = end(edge.ends.1)
      let list = at(users, e)
      if list.length() != 2 {
        raise Unsupported("an open sheet's edge")
      }
      match trimmed(old, a, b, scale) {
        Some(path) => cut[e] = path
        None =>
          if k == steps_taken &&
            !(old.shape is Free) &&
            (a - b).len() <= 1.0e-7 * fmax(scale, 1.0) {
            // the face lands on what the edge ends at
            closed = true
          } else if old.shape is Free {
            if k == steps_taken {
              match
                joined(
                  self.face(list[0]).sup,
                  self.face(list[1]).sup,
                  a,
                  b,
                  false,
                  old,
                  scale,
                ) {
                Some(path) => cut[e] = path
                None => raise Event("an edge beside the moved face closes up")
              }
            }
          } else {
            raise Event("an edge beside the moved face closes up")
          }
      }
    }
  }
  { points, paths, rails: cut, steps, closed, }
}

///|
/// The rim of a move that shifts its faces all alike, along every face beside them: whatever
/// they meet in is shifted with them, and only the edges they end are longer or shorter.
/// `None` where it isn't such a move, or an edge would run backwards.
fn Model::glided(
  self : Model,
  movers : Map[Int32, Mover],
  scale : Double,
) -> Rim? raise FacesError {
  let mut t : @values.Vec3? = None
  for _, m in movers {
    guard m.slides is Some(d) else { return None }
    if t is Some(o) && (o - d).len() > 1.0e-9 * (1.0 + d.len()) {
      return None
    }
    if t is None {
      t = Some(d)
    }
  }
  guard t is Some(t) else { return None }
  let users = self.users()
  let points : Map[Int32, @values.Vec3] = Map([])
  let paths : Map[Int32, Curved] = Map([])
  let beside = (f : Int32) => {
    let flat = 1.0e-9 * (1.0 + t.len())
    match self.face(f).sup {
      Plane(_, n) => n.dot(t).abs() <= flat
      Cyl(_, z, _) => across(t, z).len() <= flat
      _ => false
    }
  }
  for i, e in self.edges {
    let list = at(users, i)
    if !list.any(f => movers.contains(f)) {
      continue
    }
    guard list.length() == 2 else { return None }
    let p = e.path.at(0.5).0
    for f in list {
      if !movers.contains(f) &&
        (
          !beside(f) ||
          self.face(f).sup.same(
            self.face(if f == list[0] { list[1] } else { list[0] }).sup,
            p,
            self.size,
            1.0e-6,
          )
        ) {
        return None
      }
    }
    paths[i] = e.path.shifted(t)
    for v in [e.ends.0, e.ends.1] {
      points[v] = self.point(v) + t
    }
  }
  let rails : Map[Int32, Curved] = Map([])
  let end = (v : Int32) => points.get(v).unwrap_or(self.point(v))
  for ;; {
    let mut pushed = false
    for i, e in self.edges {
      let list = at(users, i)
      if list.is_empty() ||
        paths.contains(i) ||
        !(points.contains(e.ends.0) || points.contains(e.ends.1)) {
        continue
      }
      guard list.all(beside) && e.path.shape is Line(_, _) else { return None }
      match trimmed(e.path, end(e.ends.0), end(e.ends.1), scale) {
        Some(path) => rails[i] = path
        None => {
          // a point that only parts a line is pushed along
          let v = if points.contains(e.ends.0) { e.ends.1 } else { e.ends.0 }
          let mut meet = 0
          for j, o in self.edges {
            if !at(users, j).is_empty() && (o.ends.0 == v || o.ends.1 == v) {
              meet += 1
              if !(o.path.shape is Line(_, _)) ||
                !at(users, j).all(f => list.contains(f)) {
                return None
              }
            }
          }
          if meet != 2 || points.contains(v) {
            return None
          }
          points[v] = self.point(v) + t
          pushed = true
        }
      }
    }
    if !pushed {
      break
    }
  }
  Some({ points, paths, rails, steps: [], closed: false, })
}

///|
/// The same line or conic between new ends; `None` where it is neither, or would run
/// backwards.
fn trimmed(
  old : Curved,
  a : @values.Vec3,
  b : @values.Vec3,
  scale : Double,
) -> Curved? {
  let small = 1.0e-7 * fmax(scale, 1.0)
  match old.shape {
    Line(p, q) => {
      let d = unit_or(q - p)
      if (b - a).dot(d) <= small {
        None
      } else {
        Some(line_path(a, b))
      }
    }
    Arc(c, t0, t1) => {
      let s0 = near_angle(c.angle(a), t0)
      let s1 = near_angle(c.angle(b), t1)
      if (s1 - s0) * fmin(c.a, c.b) <= small || s1 - s0 > @values.TAU + 1.0e-9 {
        None
      } else {
        Some(turned_arc(c, s0, s1))
      }
    }
    Free => None
  }
}

///|
/// Puts the rim's corners and edges in the body, and the moved faces on their new surfaces.
fn Model::take(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
) -> Unit raise FacesError {
  let kept = self.faces.map(f => {
    match f {
      Some(f) => f.loops.map(l => l.filter_map(u => u.pcurve))
      None => []
    }
  })
  for v, p in rim.points {
    at(self.vertices, v).point = p
  }
  let changed : Map[Int32, Bool] = Map([])
  for paths in [rim.paths, rim.rails] {
    for e, path in paths {
      self.edge(e).path = path
      self.redo_edge(e)
      changed[e] = true
    }
  }
  for i, m in movers {
    let f = self.face(i)
    guard (m.sup)(1.0) is Some(sup) else {
      raise Unsupported("a face that closes to nothing")
    }
    f.surface = (m.surface)(f.surface)
    f.sup = sup
    if m.rigid is Some(_) {
      // its edges keep their places on it
      f.nurbs = None
      for k, l in f.loops {
        for j, u in l {
          u.pcurve = Some(at(at(at(kept, i), k), j))
        }
      }
    } else if !(f.surface is (Plane(..) | PlaneThrough(..))) {
      f.nurbs = None
    }
  }
  for f in self.faces {
    if f is Some(f) &&
      !(f.sup is (Plane(_, _) | Other(_))) &&
      f.loops.any(l => l.any(u => changed.contains(u.edge))) {
      f.nurbs = None
      for l in f.loops {
        for u in l {
          u.pcurve = None
        }
      }
    }
  }
}
