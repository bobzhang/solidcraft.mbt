// New in this port, not ported: sheets of flat and turned faces moved along their normals as
// one, and thickened. The original's kernel does it in solidcore/crates/solidcore-offset
// (thicken, offset_sheet_joined); this follows its results, not its steps: across a sharp edge
// the faces run on until they meet, or are cut where they cross.

///|
/// What a face of a thickened sheet comes from.
#derive(Eq, @debug.Debug)
pub(all) enum Skin {
  /// The wall over this edge of the sheet.
  Wall(Int32)
  /// This face of the sheet, moved.
  Moved(Int32)
  /// This face of the sheet itself.
  Kept(Int32)
}

///|
/// The surface a free edge's normals sweep, for an edge along or across the face.
fn Model::wall_of(self : Model, e : Int32, s : Sup) -> Sup raise FacesError {
  let path = self.edge(e).path
  let near = LINE_GAP + self.edge(e).tolerance
  let made = match (s, path.shape) {
    (Plane(_, _), Line(_, _))
    | (Plane(_, _), Arc(_, _, _))
    | (Cyl(_, _, _), Line(_, _))
    | (Cone(_, _, _), Line(_, _)) => self.guide(e, s)
    (Cyl(o, z, _), Arc(c, _, _))
    | (Cone(o, z, _), Arc(c, _, _))
    | (Ring(o, z, _, _), Arc(c, _, _)) if c.a == c.b &&
      unit_or(c.x.cross(c.y)).cross(z).len() <= TURN &&
      across(c.o - o, z).len() <= near =>
      square_round(c, z, s.grad(c.o + c.x.scale(c.a)))
    (Ring(o, z, _, _), Arc(c, _, _)) if c.a == c.b &&
      unit_or(c.x.cross(c.y)).dot(z).abs() <= TURN &&
      (o - c.o).dot(unit_or(c.x.cross(c.y))).abs() <= near =>
      Plane(c.o, unit_or(c.x.cross(c.y)))
    (Ball(o, _), Arc(c, _, _)) if c.a == c.b => {
      let z = unit_or(c.x.cross(c.y))
      if across(c.o - o, z).len() > near {
        raise Unsupported("a sheet's edge of this kind on \{s.name()}")
      }
      square_round(c, z, s.grad(c.o + c.x.scale(c.a)))
    }
    _ => raise Unsupported("a sheet's edge of this kind on \{s.name()}")
  }
  // the edge and its normals lie on it
  for i in 0..<=4 {
    let p = path.at(i.to_double() / 4.0).0
    if made.dist(p).abs() > 1.0e-6 * fmax(self.size, 1.0) ||
      made.grad(p).dot(s.grad(p)).abs() > 1.0e-6 {
      raise Unsupported("a sheet's edge of this kind on \{s.name()}")
    }
  }
  made
}

///|
/// The plane, cylinder or cone about `z` through the circle `c` that holds the direction `n`
/// at the circle's first point.
fn square_round(c : Conic, z : @values.Vec3, n : @values.Vec3) -> Sup {
  let out = n.dot(c.x)
  let up = n.dot(z)
  if up.abs() <= TURN {
    Plane(c.o, z)
  } else if out.abs() <= TURN {
    Cyl(c.o, z, c.a)
  } else {
    // the apex, where the normals meet the axis
    let apex = c.o - z.scale(c.a * up / out)
    let k = (out / up).abs()
    Cone(apex, if out * up > 0.0 { z } else { -z }, k)
  }
}

///|
const CLOSES : String = "the offset is refused: an edge of its offset closes to nothing: a vertex moves onto or past the edge's other end"

///|
/// The least turn (radians) at a sharp edge a wall is made over: at some smaller ones the
/// original finds no solid, or one a little off.
const ALMOST : Double = 9.5e-3

///|
/// How far face `i` goes round: the least and greatest of its two parameters along its edges.
/// `from`: a point of the parameters near where the first edge starts.
fn Model::spread(
  self : Model,
  i : Int32,
  from : @values.Vec2?,
) -> (@values.Vec2, @values.Vec2, @values.Vec2) raise FacesError {
  let f = self.face(i)
  let chart = Chart::of(f.sup, f.surface)
  let mut near = from.unwrap_or(v2(0.0, 0.0))
  let mut first : @values.Vec2? = None
  let mut lo = v2(1.0e300, 1.0e300)
  let mut hi = v2(-1.0e300, -1.0e300)
  for l in f.loops {
    if first is Some(q) {
      near = q
    }
    for u in l {
      let path = self.edge(u.edge).path
      for s in 0..<=SPOTS {
        let t = s.to_double() / SPOTS.to_double()
        let q = chart.at(path.at(if u.forward { t } else { 1.0 - t }).0, near).0
        near = q
        if first is None {
          first = Some(q)
        }
        lo = v2(fmin(lo.x, q.x), fmin(lo.y, q.y))
        hi = v2(fmax(hi.x, q.x), fmax(hi.y, q.y))
      }
    }
  }
  (lo, hi, first.unwrap_or(near))
}

///|
/// Refuses a skin whose round face has to run on round its axis or tube past where it ended in
/// `was`: the original's faces of these kinds (a torus always; a cylinder or cone once moved
/// half back) are splines there, and run on straight.
fn Model::check_runs_on(
  self : Model,
  was : Model,
  moved : Bool,
) -> Unit raise FacesError {
  for i, f in self.faces {
    guard f is Some(f) else { continue }
    let ring = f.sup is Ring(_, _, _, _)
    if !(ring || (moved && f.sup is (Cyl(_, _, _) | Cone(_, _, _)))) {
      continue
    }
    let (lo, hi, from) = was.spread(i, None)
    let (a, b, _) = self.spread(i, Some(from))
    if a.x < lo.x - 1.0e-7 ||
      b.x > hi.x + 1.0e-7 ||
      (ring && (a.y < lo.y - 1.0e-7 || b.y > hi.y + 1.0e-7)) {
      raise Unsupported(
        "a sharp edge \{f.sup.name()} would have to run on round to",
      )
    }
  }
}

///|
fn sheet_movers(
  model : Model,
  d : Double,
) -> Map[Int32, Mover] raise FacesError {
  let movers : Map[Int32, Mover] = Map([])
  for i, f in model.faces {
    if f is Some(f) {
      if f.sup is Other(s) {
        raise Unsupported("offsetting a face on \{s}")
      }
      movers[i] = Mover::offset(f, d)
    }
  }
  movers
}

///|
/// The sheet, all its faces moved by `d` the way they face, with its vertices, edges and faces
/// numbered as they were.
fn Model::shifted_sheet(
  self : Model,
  d : Double,
  least~ : Double = 1.0e-3,
) -> Model raise FacesError {
  let out = self.copy()
  for f in self.faces {
    if f is Some(f) && f.sup is Cone(apex, _, _) {
      // the original rounds or cuts it, or finds no bound
      for
        v in [
          ..f.points,
          ..f.loops.map(l => l.map(u => self.edge(u.edge).ends.0)).flatten(),
          ..f.loops.map(l => l.map(u => self.edge(u.edge).ends.1)).flatten(),
        ] {
        if (self.point(v) - apex).len() <= 1.0e-6 {
          raise Unsupported("offsetting the tip of a cone")
        }
      }
    }
  }
  let movers = sheet_movers(out, d)
  // faces that lie nearly but not quite in line
  let users = self.users()
  for e, list in users {
    if list is [f, g] && f != g && !self.smooth(e, f, g) {
      for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
        let p = self.edge(e).path.at(t).0
        let a = self.normal_at(f, e, t, p)
        let b = self.normal_at(g, e, t, p)
        if a.cross(b).len() < (if a.dot(b) > 0.0 { least } else { 0.035 }) {
          raise Unsupported(
            if a.dot(b) > 0.0 {
              "faces that run almost smoothly into one another"
            } else {
              "faces folded back on one another"
            },
          )
        }
      }
    }
  }
  let rim = out.rim(movers, out.size + 4.0 * d.abs(), false) catch {
    Event(why) => {
      if why.has_prefix("an edge") {
        raise Refused(CLOSES)
      }
      raise Unsupported("offsets so far that \{why}")
    }
    FacesError::Refused(s) => raise FacesError::Refused(s)
    FacesError::Unsupported(s) => raise FacesError::Unsupported(s)
    FacesError::Broken(s) => raise FacesError::Broken(s)
    _ => raise Broken("an offset")
  }
  if out.faces.any(f => f is Some(f) && !f.points.is_empty()) {
    raise Unsupported("a face with a point for a boundary")
  }
  out.take(rim, movers)
  for f in out.faces {
    if f is Some(f) {
      f.nurbs = None
      for l in f.loops {
        for u in l {
          u.pcurve = None
        }
      }
    }
  }
  out
}

///|
/// The body's faces moved by `d` the way they face, as one sheet that keeps its shared edges.
/// Each face of the result, and the face it was.
pub fn offset_sheet(
  body : @brep.Brep,
  d : Double,
) -> (@brep.Brep, Array[Int32]) raise FacesError {
  let sheet = Model::of(body)
  let moved = sheet.shifted_sheet(d)
  moved.check_runs_on(sheet, false)
  let (made, from) = moved.finish()
  check_sound(made, Array::makei(made.faces.length(), i => i))
  (made, from.map(l => at(l, 0)))
}

///|
/// The sheet made a solid by a skin `d` away the way it faces (behind it when negative), or
/// by one half as far on either side; closed sheets make hollow ones. The faces come for each
/// face of the sheet: the walls over its free edges, the skin it was moved to, the face itself.
pub fn thicken_sheet(
  body : @brep.Brep,
  d : Double,
  symmetric : Bool,
) -> (@brep.Brep, Array[Skin]) raise FacesError {
  let sheet = Model::of(body)
  let base = if symmetric {
    sheet.shifted_sheet(-d.abs() / 2.0, least=ALMOST)
  } else {
    sheet.copy()
  }
  let far = sheet.shifted_sheet(
    if symmetric {
      d.abs() / 2.0
    } else {
      d
    },
    least=ALMOST,
  )
  if symmetric {
    base.check_runs_on(sheet, false)
  }
  far.check_runs_on(base, symmetric)
  let ahead = symmetric || d > 0.0
  let users = sheet.users()
  let nv = base.vertices.length()
  let ne = base.edges.length()
  let vertices = [..base.vertices, ..far.vertices]
  let edges = [
    ..base.edges,
    ..far.edges.map(e => { ..e, ends: (e.ends.0 + nv, e.ends.1 + nv), }),
  ]
  // the sheet's free edges at each corner
  let rims : Array[Array[Int32]] = base.vertices.map(_ => [])
  let mut closed = true
  for e, edge in sheet.edges {
    if at(users, e).length() == 1 {
      closed = false
      at(rims, edge.ends.0).push(e)
      if edge.ends.1 != edge.ends.0 {
        at(rims, edge.ends.1).push(e)
      }
    }
  }
  if closed && sheet.regions.length() != 2 {
    raise Unsupported("thickening a body of several shells")
  }
  if !closed && sheet.regions.length() > 1 {
    raise Unsupported("thickening sheets of which some are closed")
  }
  let shell_far = if closed && !ahead { 1 } else { 0 }
  let shell_base = if closed && ahead { 1 } else { 0 }
  let regions : Array[@brep.Region] = if closed {
    [
      { shells: [0], void_: false, },
      { shells: [0, 1], void_: false, },
      { shells: [1], void_: true, },
    ]
  } else {
    [{ shells: [0], void_: false, }, { shells: [0], void_: false, }]
  }
  let faces : Array[MFace?] = []
  let model : Model = {
    tolerance: sheet.tolerance,
    vertices,
    edges,
    faces,
    regions,
    size: fmax(base.size, far.size) + d.abs(),
  }
  let walls : Map[Int32, Sup] = Map([])
  for e, list in users {
    if list is [f] {
      walls[e] = sheet.wall_of(e, sheet.face(f).sup)
    }
  }
  let wall = (e : Int32) => {
    match walls.get(e) {
      Some(s) => s
      None => raise Broken("a wall without a surface")
    }
  }
  // the edge from a corner of one skin to the same corner of the other
  let posts : Map[Int32, Int32] = Map([])
  let post = (v : Int32) => {
    if posts.get(v) is Some(e) {
      return e
    }
    let a = model.point(v)
    let b = model.point(v + nv)
    let straight = line_path(a, b)
    let on = (s : Sup) => {
      [0.25, 0.5, 0.75]
      .iter()
      .all(t => s.dist(a + (b - a).scale(t)).abs() <= slack_of(model.size))
    }
    let path = match at(rims, v) {
      [e] if on(wall(e)) => straight
      [e, g] =>
        if on(wall(e)) && on(wall(g)) {
          straight
        } else {
          match joined(wall(e), wall(g), a, b, false, straight, model.size) {
            Some(path) => path
            None => raise Unsupported("walls that don't meet at a corner")
          }
        }
      _ => raise Unsupported("a corner where several free edges meet")
    }
    let e = model.add_edge(path, v, v + nv)
    posts[v] = e
    e
  }
  let names : Array[Skin] = []
  for i in 0..<sheet.faces.length() {
    let near = base.face(i)
    let skin = far.face(i)
    let near_out = near.out != ahead
    for l in near.loops {
      for u in l {
        if at(users, u.edge).length() != 1 {
          continue
        }
        let s = wall(u.edge)
        let edge = model.edge(u.edge)
        // the way round the wall, seen from outside it
        let way = u.forward != near_out
        let (p, t) = edge.path.at(0.5)
        let t = if way { t } else { -t }
        let up = skin_way(sheet.face(i), p).scale(
          if ahead {
            1.0
          } else {
            -1.0
          },
        )
        let outward = t.cross(up).dot(s.grad(p))
        let (a, b) = if way {
          (edge.ends.0, edge.ends.1)
        } else {
          (edge.ends.1, edge.ends.0)
        }
        let low = (u.edge, way)
        let high = (u.edge + ne, !way)
        let walks = if a == b && s is Plane(_, _) {
          [[low], [high]]
        } else {
          [[low, (post(b), true), high, (post(a), false)]]
        }
        let made = MFace::made(s, s.surface(), outward, walks, [names.length()])
        if walks.length() > 1 {
          model.outer_first(made)
        }
        faces.push(Some(made))
        names.push(Wall(u.edge))
      }
    }
    faces.push(
      Some({
        ..skin,
        out: skin.out == ahead,
        loops: skin.loops.map(l => l.map(u => { ..u, edge: u.edge + ne, })),
        points: skin.points.map(v => v + nv),
        shell: shell_far,
        from: [names.length()],
      }),
    )
    names.push(Moved(i))
    faces.push(
      Some({ ..near, out: near_out, shell: shell_base, from: [names.length()], }),
    )
    names.push(Kept(i))
  }
  let (made, from) = model.finish()
  check_sound(made, Array::makei(made.faces.length(), i => i))
  if !(volume_of(made) > 0.0) {
    raise Unsupported("a wall turned inside out")
  }
  (made, from.map(l => at(names, at(l, 0))))
}

///|
/// The way a face of a sheet faces at `p`.
fn skin_way(f : MFace, p : @values.Vec3) -> @values.Vec3 {
  f.sup.grad(p).scale(f.outward())
}
