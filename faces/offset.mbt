// Press and pull: faces moved along their normals, or shifted and turned, the faces round
// them trimmed again. What the original does in crates/kernel-solidcore/src/polyhedron.rs
// (offset_faces, transform_face) and offset_backend.rs, by other means (see shift.mbt).

///|
/// A body after an edit of its faces.
#derive(Eq, @debug.Debug)
pub(all) struct Edited {
  body : @brep.Brep
  /// Per face of `body`: the faces of the input it holds a part of; none for a new one.
  faces : Array[Array[Int32]]
  /// Faces taken along with those picked.
  added : Array[Int32]
}

///|
/// Points round a thing, each with the room it may bulge by.
priv struct Cloud {
  spots : Array[(@values.Vec3, Double)]
}

///|
fn Cloud::path(self : Cloud, c : Curved) -> Unit raise FacesError {
  if c.shape is Line(a, b) {
    self.spots.push((a, 0.0))
    self.spots.push((b, 0.0))
    return
  }
  let mut prev = c.at(0.0).0
  self.spots.push((prev, 0.0))
  for i in 1..<=16 {
    let p = c.at(i.to_double() / 16.0).0
    self.spots.push((p, (p - prev).len() * 0.1))
    prev = p
  }
}

///|
fn Cloud::ends(self : Cloud, d : @values.Vec3) -> (Double, Double) {
  let mut lo = 1.0e300
  let mut hi = -1.0e300
  for s in self.spots {
    let x = s.0.dot(d)
    lo = fmin(lo, x - s.1)
    hi = fmax(hi, x + s.1)
  }
  (lo, hi)
}

///|
/// Whether some direction of `ways` has a gap between the two.
fn Cloud::apart(
  self : Cloud,
  other : Cloud,
  ways : Array[@values.Vec3],
  gap : Double,
) -> Bool {
  ways
  .iter()
  .any(d => {
    let a = self.ends(d)
    let b = other.ends(d)
    a.0 > b.1 + gap || b.0 > a.1 + gap
  })
}

///|
fn Model::face_cloud(self : Model, f : MFace) -> Cloud raise FacesError {
  let c : Cloud = { spots: [], }
  for l in f.loops {
    for u in l {
      c.path(self.edge(u.edge).path)
    }
  }
  let form = f.nurbs.unwrap_or(f.surface)
  match f.sup {
    // these bulge past their edges
    Ball(_, _) | Ring(_, _, _, _) if form is (Spline(..) | RationalSpline(..)) => {
      let ((u0, u1), (v0, v1)) = f.domain
      c.spots.append(grid_spots(form, u0, u1, v0, v1, 12))
    }
    Ball(o, r) => c.spots.push((o, r))
    Ring(o, _, major, r) => c.spots.push((o, major + r))
    Other(_) =>
      match f.nurbs.unwrap_or(f.surface) {
        RationalSpline(homogeneous~, ..) =>
          for row in homogeneous {
            for h in row {
              c.spots.push((v3(h.x / h.w, h.y / h.w, h.z / h.w), 0.0))
            }
          }
        Spline(points~, ..) =>
          for row in points {
            for p in row {
              c.spots.push((p, 0.0))
            }
          }
        _ => c.spots.push((v3(0.0, 0.0, 0.0), 1.0e30))
      }
    _ => ()
  }
  c
}

///|
/// Points over a patch of a surface, each cell bulging by less than its size.
fn grid_spots(
  form : @brep.Surface,
  u0 : Double,
  u1 : Double,
  v0 : Double,
  v1 : Double,
  n : Int32,
) -> Array[(@values.Vec3, Double)] raise FacesError {
  let spots = []
  let grid = Array::makei(n + 1, i => {
    Array::makei(n + 1, j => {
      surface_at(
        form,
        u0 + (u1 - u0) * i.to_double() / n.to_double(),
        v0 + (v1 - v0) * j.to_double() / n.to_double(),
      ).0
    })
  })
  for i in 0..<=n {
    for j in 0..<=n {
      let p = grid[i][j]
      let a = grid[if i < n { i + 1 } else { i - 1 }][j]
      let b = grid[i][if j < n { j + 1 } else { j - 1 }]
      spots.push((p, 0.25 * fmax((a - p).len(), (b - p).len())))
    }
  }
  spots
}

///|
/// `near` for a curved face, asked of ever smaller patches of its surface.
fn patch_near(f : MFace, near : (Cloud) -> Bool) -> Bool raise FacesError {
  let form = f.nurbs.unwrap_or(f.surface)
  guard form is (Spline(..) | RationalSpline(..)) else { return true }
  fn go(
    u0 : Double,
    u1 : Double,
    v0 : Double,
    v1 : Double,
    depth : Int32,
  ) -> Bool raise FacesError {
    let spots = grid_spots(form, u0, u1, v0, v1, 4)
    if !near({ spots, }) {
      return false
    }
    if depth >= 5 {
      return true
    }
    let u = 0.5 * (u0 + u1)
    let v = 0.5 * (v0 + v1)
    go(u0, u, v0, v, depth + 1) ||
    go(u, u1, v0, v, depth + 1) ||
    go(u0, u, v, v1, depth + 1) ||
    go(u, u1, v, v1, depth + 1)
  }

  let ((u0, u1), (v0, v1)) = f.domain
  go(u0, u1, v0, v1, 0)
}

///|
/// Whether the move may run into something: a face or an edge of the body other than those
/// it moves comes near the space it goes through.
fn Model::clashes(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
  behind~ : (Cloud, Int32) -> Bool = (_, _) => false,
  across~ : Array[(Int32, Int32)] = [],
) -> Bool raise FacesError {
  let gap = 10.0 * self.tolerance + 1.0e-6
  let swept : Array[(Int32, Cloud)] = []
  let ways = [v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)]
  let users = self.users()
  let way = (f : Int32) => {
    if self.face(f).sup is Plane(_, n) &&
      !ways.iter().any(w => w.cross(n).len() < 1.0e-6) {
      ways.push(n)
    }
  }
  for i, m in movers {
    let f = self.face(i)
    way(i)
    let b = self.face_cloud(f)
    for l in f.loops {
      for u in l {
        if rim.paths.get(u.edge) is Some(p) {
          b.path(p)
        }
        for g in at(users, u.edge) {
          way(g)
        }
      }
    }
    match (m.sup)(1.0) {
      Some(Plane(_, n)) => ways.push(n)
      Some(Ball(_, _) as t) | Some(Ring(_, _, _, _) as t) =>
        // where its points go
        for s in b.spots.copy() {
          let q = s.0 - t.grad(s.0).scale(t.dist(s.0))
          b.spots.push((q, s.1))
        }
      _ => ()
    }
    swept.push((i, b))
  }
  let near = (c : Cloud) => swept.iter().any(s => !s.1.apart(c, ways, gap))
  let cloud = (p : Curved) => {
    let c : Cloud = { spots: [], }
    c.path(p)
    c
  }
  let changed = (e : Int32) => rim.paths.contains(e) || rim.rails.contains(e)
  for i, f in self.faces {
    guard f is Some(f) else { continue }
    if movers.contains(i) {
      // its own openings against each other
      let loops = f.loops.map(l => {
        l.map(u => {
          cloud(rim.paths.get(u.edge).unwrap_or(self.edge(u.edge).path))
        })
      })
      let ways = ways.copy()
      for l in f.loops {
        for u in l {
          // across each straight edge too
          if f.sup is Plane(_, n) && self.edge(u.edge).path.shape is Line(a, b) {
            ways.push(unit_or(n.cross(b - a)))
          }
        }
      }
      for a in 0..<loops.length() {
        for c in 0..<a {
          if loops[a]
            .iter()
            .any(x => loops[c].iter().any(y => !x.apart(y, ways, gap))) {
            return true
          }
        }
      }
      continue
    }
    if !f.loops.iter().any(l => l.iter().any(u => changed(u.edge))) {
      if near(self.face_cloud(f)) &&
        !behind(self.face_cloud(f), i) &&
        patch_near(f, near) {
        return true
      }
      continue
    }
    for l in f.loops {
      for u in l {
        if !changed(u.edge) &&
          near(cloud(self.edge(u.edge).path)) &&
          !behind(cloud(self.edge(u.edge).path), i) {
          return true
        }
      }
    }
  }
  // two moved faces that aren't neighbours
  for a in 0..<swept.length() {
    for c in 0..<a {
      if !swept[a].1.apart(swept[c].1, ways, gap) {
        let mine = self.face(swept[a].0).loops
        let other = self.face(swept[c].0).loops
        let joined = mine
          .iter()
          .any(l => {
            l
            .iter()
            .any(u => other.iter().any(m => m.iter().any(w => w.edge == u.edge)))
          })
        let (i, k) = (swept[a].0, swept[c].0)
        if !joined &&
          !across.contains((i, k)) &&
          !across.contains((k, i)) &&
          !self.round_between(i, k, movers, users) {
          return true
        }
      }
    }
  }
  false
}

///|
/// Whether two moved flat faces end at one round that moves with them: it keeps them apart, each
/// on its own side of the edge it rounds.
fn Model::round_between(
  self : Model,
  a : Int32,
  b : Int32,
  movers : Map[Int32, Mover],
  users : Array[Array[Int32]],
) -> Bool raise FacesError {
  if !(self.face(a).sup is Plane(_, _) && self.face(b).sup is Plane(_, _)) {
    return false
  }
  for l in self.face(a).loops {
    for u in l {
      for g in at(users, u.edge) {
        if g != a &&
          movers.contains(g) &&
          self.face(g).sup is Cyl(_, _, _) &&
          self.smooth(u.edge, a, g) &&
          self.face(g).loops
          .iter()
          .any(l => {
            l
            .iter()
            .any(w => at(users, w.edge).contains(b) && self.smooth(w.edge, g, b))
          }) {
          return true
        }
      }
    }
  }
  false
}

///|
fn measured(b : @brep.Brep) -> @tess.Measures raise FacesError {
  @tess.measure(b) catch {
    e => raise Broken("measuring the result: \{e.message()}")
  }
}

///|
fn volume_of(b : @brep.Brep) -> Double raise FacesError {
  measured(b).volume
}

///|
const PASSES : String = "the face would pass through another face of the body; try a smaller distance or angle"

///|
/// Whether a flat moved face goes past a closed hollow: all of it lies under the face before
/// the move, and on the other side of it after. The original refuses that
/// (`a_block_0_69_0_lost_to_its_hollow_is_back_when_the_step_runs_again`).
fn Model::passes_hollow(
  self : Model,
  movers : Map[Int32, Mover],
) -> Bool raise FacesError {
  let hollows : Array[Array[(@values.Vec3, Double)]] = []
  for k, region in self.regions {
    if k == 0 || !region.void_ {
      continue
    }
    let spots = []
    for f in self.faces {
      if f is Some(f) && region.shells.contains(f.shell) {
        spots.append(self.face_cloud(f).spots)
      }
    }
    if !spots.is_empty() {
      hollows.push(spots)
    }
  }
  for i, m in movers {
    let f = self.face(i)
    guard f.sup is Plane(o, n) && (m.sup)(1.0) is Some(Plane(q, k)) else {
      continue
    }
    let n = n.scale(f.outward())
    let k = k.scale(f.outward())
    let sheet = self.sheet(f)
    for h in hollows {
      let mut past = true
      for s in h {
        past = past &&
          (s.0 - o).dot(n) < -s.1 &&
          (s.0 - q).dot(k) > s.1 &&
          sheet.depth_in(sheet.loops, s.0) > s.1
      }
      if past {
        return true
      }
    }
  }
  false
}

///|
/// The body with its faces moved. `adds`: every one goes out of the material, or every one
/// into it; `None` where that isn't known. `ledges`: a round beside a moved face stays and
/// ends on a step where the face was.
fn move_faces(
  body : @brep.Brep,
  faces : Array[Int32],
  mover : (MFace) -> Mover raise FacesError,
  adds : Bool?,
  far : Double,
  rounds? : Double,
  ledges~ : Bool = false,
  passes~ : Bool = true,
  leans~ : Bool = false,
) -> Edited raise FacesError {
  let model = Model::of(body)
  // Pieces of one flat face moved together are one face after: the lines that kept them apart
  // stay where they were (kernel-solidcore's `inherit_split_lines`).
  if model.pieces_as_one(
      (a, b) => faces.contains(a) && faces.contains(b),
      round=true,
    )
    is Some((parent, seams)) {
    let (whole, from) = model.united(parent, seams).finish()
    let moved = []
    for i, list in from {
      if list.iter().any(f => faces.contains(f)) {
        moved.push(i)
      }
    }
    let made = move_faces(
      whole,
      moved,
      mover,
      adds,
      far,
      rounds?,
      ledges~,
      passes~,
      leans~,
    )
    let faces = made.faces.map(list => {
      let out : Array[Int32] = []
      for i in list {
        out.append(at(from, i))
      }
      out.sort()
      out
    })
    return { ..made, faces, }
  }
  let movers : Map[Int32, Mover] = Map([])
  for i in faces {
    let f = model.face(i)
    if f.sup is Other(s) {
      raise Unsupported("moving \{s}")
    }
    movers[i] = mover(f)
  }
  let (split, across) = if leans {
    model.lean_rounds(movers)
    model.split_mitres(movers)
  } else {
    (false, [])
  }
  if rounds is Some(d) {
    let users = model.users()
    let mut rolled = false
    for i in faces {
      if model.rerolled(i, users, d) is Some(m) {
        movers[i] = m
        rolled = true
      }
    }
    if !rolled {
      model.followers(movers, d)
    } else if faces.length() > 1 {
      raise Unsupported("moving a round together with other faces")
    }
  }
  let scale = model.size + far
  let rim = model.rim(movers, scale, ledges) catch {
    Event(why) => {
      if rounds is Some(_) && model.glided(movers, scale) is Some(rim) {
        return model.after_gliding(rim, movers, why)
      }
      if passes && model.passes_hollow(movers) {
        raise Refused(PASSES)
      }
      raise Unsupported("a move so far that \{why}")
    }
    FacesError::Refused(s) => raise FacesError::Refused(s)
    FacesError::Unsupported(s) => {
      // rounds that all go with the face, whose edges between each other needn't be made again
      guard rounds is Some(_) &&
        (model.glided(movers, scale) catch { _ => None }) is Some(rim) else {
        raise FacesError::Unsupported(s)
      }
      rim
    }
    FacesError::Broken(s) => raise FacesError::Broken(s)
    _ => raise Broken("a move")
  }
  if rounds is Some(_) {
    model.check_pins(rim, movers, scale)
  }
  if rim.steps.is_empty() && !rim.closed && !model.clashes(rim, movers, across~) {
    let made = model.moved(model.as_glided(rim, movers, scale), movers)
    made.check_apart(model, movers)
    return made.whole()
  }
  if split {
    raise Unsupported(
      "a drafted wall whose round runs into the rest of the body",
    )
  }
  let adds = if adds is Some(_) { adds } else { model.sense(rim, movers) }
  guard adds is Some(adds) else {
    raise Unsupported(
      "a move that runs into the rest of the body, or splits a face",
    )
  }
  let straight = model.straight(rim, movers)
  let lands = [ for _, m in movers => (m.sup)(1.0) ]
  let made = model.by_plug(body, rim, movers, adds, scale)
  if rim.steps.is_empty() && !rim.closed {
    // the same body with its own faces, where nothing was in the way after all
    let whole = Some(model.moved(model.as_glided(rim, movers, scale), movers)) catch {
      _ => None
    }
    // (whose loops may cross, so that it can't be measured)
    let size = whole.bind(e => Some(measured(e.body)) catch { _ => None })
    if whole is Some(whole) && size is Some(a) {
      // a face come to lie on another the wrong way round shows in the area alone
      let b = measured(made.body)
      if (a.volume - b.volume).abs() <= 1.0e-9 * b.volume.abs() &&
        (a.area - b.area).abs() <= 1.0e-9 * b.area.abs() &&
        whole.body.faces.length() >= made.body.faces.length() {
        whole.check_apart(model, movers)
        return whole.whole()
      }
    }
  }
  if rounds is Some(d) && d < 0.0 {
    // `model` may have been moved just above
    Model::of(body).check_walls(movers, made, -d)
  }
  if passes && Model::of(body).passed_whole(movers, made, straight, lands) {
    raise Refused(PASSES)
  }
  made.check_apart(model, movers)
  made.whole()
}

///|
/// The edit, refused where a face of its body can't be measured (so not drawn either): its
/// loops enclose nothing.
fn Edited::whole(self : Edited) -> Edited raise FacesError {
  let measured = Some(@tess.measure(self.body)) catch {
    e => raise Unsupported("a result with \{e.message()}")
  }
  ignore(measured)
  self
}

///|
/// Whether a face has a corner at a point.
fn Model::has_corner(
  self : Model,
  f : MFace,
  p : @values.Vec3,
  near : Double,
) -> Bool raise FacesError {
  for l in f.loops {
    for u in l {
      let ends = self.edge(u.edge).ends
      if (at(self.vertices, ends.0).point - p).len() <= near ||
        (at(self.vertices, ends.1).point - p).len() <= near {
        return true
      }
    }
  }
  false
}

///|
/// Whether a point lies on a straight or round edge of a face.
fn Model::on_outline(
  self : Model,
  f : MFace,
  p : @values.Vec3,
  near : Double,
) -> Bool raise FacesError {
  for l in f.loops {
    for u in l {
      let on = match self.edge(u.edge).path.shape {
        Line(a, b) => {
          let d = b - a
          let t = fmin(fmax((p - a).dot(d) / d.dot(d), 0.0), 1.0)
          (a + d.scale(t) - p).len() <= near
        }
        Arc(c, t0, t1) => {
          let t = c.angle(p)
          let t = t + ((t0 - t) / @values.TAU).ceil() * @values.TAU
          t <= t1 && (c.at(t) - p).len() <= near
        }
        Free => false
      }
      if on {
        return true
      }
    }
  }
  false
}

///|
/// How many corners of the faces asked for are pinched: the faces round them make more than one
/// ring, so that parts of the body, or of the space round it, only touch there; or one of the
/// faces passes the corner twice, hanging together there in one point only; or two faces lie side by
/// side in one plane and meet in the corner, which the original doesn't join.
fn Model::pinched(
  self : Model,
  of : (Int32) -> Bool raise FacesError,
) -> Int32 raise FacesError {
  // each edge has two ends, 2 i and 2 i + 1; two follow one another where a face passes a corner
  let next : Array[Array[Int32]] = Array::makei(2 * self.edges.length(), _ => [])
  let mine : Array[Bool] = self.vertices.map(_ => false)
  let used : Array[Bool] = self.edges.map(_ => false)
  let users = self.users()
  let ends_at : Array[Int32] = self.vertices.map(_ => 0)
  for i, edge in self.edges {
    if !at(users, i).is_empty() {
      ends_at[edge.ends.0] = at(ends_at, edge.ends.0) + 1
      ends_at[edge.ends.1] = at(ends_at, edge.ends.1) + 1
    }
  }
  let twice : Array[Bool] = self.vertices.map(_ => false)
  // the ways out of the flat faces at each corner
  let flat : Array[Array[(Int32, @values.Vec3)]] = self.vertices.map(_ => [])
  for k, f in self.faces {
    guard f is Some(f) else { continue }
    let here = of(k)
    let passed : Array[Int32] = []
    for l in f.loops {
      for j, u in l {
        let end = if u.forward {
          self.edge(u.edge).ends.1
        } else {
          self.edge(u.edge).ends.0
        }
        if passed.contains(end) && at(ends_at, end) > 3 {
          twice[end] = true
        }
        passed.push(end)
        if f.sup is Plane(_, n) && at(ends_at, end) > 3 {
          let n = n.scale(f.outward())
          for g in at(flat, end) {
            if g.0 != k && g.1.dot(n) > 1.0 - 1.0e-12 {
              twice[end] = true
            }
          }
          at(flat, end).push((k, n))
        }
        used[u.edge] = true
        let w = at(l, if j + 1 < l.length() { j + 1 } else { 0 })
        let a = 2 * u.edge + (if u.forward { 1 } else { 0 })
        let b = 2 * w.edge + (if w.forward { 0 } else { 1 })
        at(next, a).push(b)
        at(next, b).push(a)
        if here {
          let ends = self.edge(u.edge).ends
          mine[ends.0] = true
          mine[ends.1] = true
        }
      }
    }
  }
  let seen : Array[Bool] = next.map(_ => false)
  let rings : Array[Int32] = self.vertices.map(_ => 0)
  for s in 0..<seen.length() {
    if at(seen, s) || !at(used, s / 2) {
      continue
    }
    let ends = self.edge(s / 2).ends
    let v = if s % 2 == 0 { ends.0 } else { ends.1 }
    rings[v] = at(rings, v) + 1
    let todo = [s]
    seen[s] = true
    while todo.pop() is Some(x) {
      for y in at(next, x) {
        if !at(seen, y) {
          seen[y] = true
          todo.push(y)
        }
      }
    }
  }
  let mut n = 0
  for v, k in rings {
    if (k > 1 || at(twice, v)) && at(mine, v) {
      n = n + 1
    }
  }
  n
}

///|
/// Raises where a moved face ends with a corner or an edge just on another face of the body:
/// nothing is left between the two there, so the body would touch itself. Raises too where an
/// edge of a face beside a moved one runs over another edge, which should have cut it.
fn Edited::check_apart(
  self : Edited,
  old : Model,
  movers : Map[Int32, Mover],
) -> Unit raise FacesError {
  let now = Model::of(self.body)
  let users = now.users()
  let near = 1.0e-7 * fmax(now.size, 1.0)
  let moved = (k : Int32) => {
    at(self.faces, k).iter().any(i => movers.contains(i))
  }
  if now.pinched(moved) > old.pinched(_ => true) {
    raise Unsupported("a move that ends just touching another edge")
  }
  let beside : Array[Int32] = []
  for i, _ in now.edges {
    let fs = at(users, i)
    if fs.iter().any(moved) {
      beside.append(fs.filter(k => !beside.contains(k)))
    }
  }
  for k in beside {
    if edges_cross(at(self.body.faces, k)) {
      raise Unsupported(RUNS_OVER)
    }
    if now.opening_left(now.face(k), near) {
      raise Unsupported(OPENING_LEAVES)
    }
  }
  let sheets : Map[Int32, Sheet] = Map([])
  for i, edge in now.edges {
    let fs = at(users, i)
    if fs.is_empty() {
      continue
    }
    let mine = fs.iter().any(moved)
    if edge.path.shape is Arc(c, t0, t1) {
      // where it is nearest to a flat face across
      for k, f in now.faces {
        guard f is Some({ sup: Plane(_, n), .. } as f) &&
          !fs.contains(k) &&
          (mine || moved(k)) else {
          continue
        }
        let (x, y) = (c.a * c.x.dot(n), c.b * c.y.dot(n))
        guard @det.hypot(x, y) > near else { continue }
        let turn = @det.atan2(y, x)
        for half in [0.0, @values.TAU / 2.0] {
          let t = turn + half
          let t = t + ((t0 - t) / @values.TAU).ceil() * @values.TAU
          let p = c.at(t)
          if t <= t1 &&
            f.sup.dist(p).abs() <= near &&
            now.on_outline(f, p, 10.0 * near) &&
            // (at an end of it only where that is no corner of the flat face)
            (
              (
                (p - edge.path.at(0.0).0).len() > 10.0 * near &&
                (p - edge.path.at(1.0).0).len() > 10.0 * near
              ) ||
              !now.has_corner(f, p, 10.0 * near)
            ) {
            raise Unsupported("a move that ends just touching another edge")
          }
        }
      }
    }
    for t in [0.0, 0.25, 0.5, 0.75, 1.0] {
      let p = edge.path.at(t).0
      for k, f in now.faces {
        guard f is Some(f) &&
          !(f.sup is Other(_)) &&
          !fs.contains(k) &&
          (mine || moved(k)) &&
          f.sup.dist(p).abs() <= near else {
          continue
        }
        // (along an edge of it alone the parts, or the hollows, meet in a line there: that is made)
        let on = if mine {
          let sheet = match sheets.get(k) {
            Some(sheet) => sheet
            None => {
              let sheet = now.sheet(f)
              sheets[k] = sheet
              sheet
            }
          }
          sheet.depth_in(sheet.loops, p) > 10.0 * near
        } else {
          false
        }
        if on {
          raise Unsupported("a move that ends just touching another face")
        }
      }
    }
  }
}

///|
/// Whether the space every moved face goes through is the face's own shape carried along its
/// normal. Round faces count as such: the original looks at flat ones only.
fn Model::straight(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
) -> Bool raise FacesError {
  let near = 1.0e-6 * fmax(self.size, 1.0)
  for i, m in movers {
    let f = self.face(i)
    guard f.sup is Plane(_, n) else { continue }
    guard (m.sup)(1.0) is Some(Plane(o, k)) else { return false }
    if n.cross(k).len() > 1.0e-9 {
      return false
    }
    for l in f.loops {
      for u in l {
        guard rim.paths.get(u.edge) is Some(new) else { continue }
        let old = self.edge(u.edge).path
        let gap = (t : Double, s : Double) => {
          let p = old.at(t).0
          (p + k.scale((o - p).dot(k)) - new.at(s).0).len()
        }
        let ends = fmin(
          fmax(gap(0.0, 0.0), gap(1.0, 1.0)),
          fmax(gap(0.0, 1.0), gap(1.0, 0.0)),
        )
        if fmax(ends, gap(0.5, 0.5)) > near {
          return false
        }
      }
    }
  }
  true
}

///|
/// Whether a move went right past a face that is not beside the moved ones: one that was cut
/// or is gone, and does not end on a moved face now. The original
/// (crates/kernel-solidcore/src/swept_face.rs) refuses that where the space gone through is
/// not the face's own shape, while a moved face cut off by the one it meets is kept. Where it
/// is (`straight`) only a closed hollow gone past is refused.
/// `lands`: the moved faces' new supports.
fn Model::passed_whole(
  self : Model,
  movers : Map[Int32, Mover],
  made : Edited,
  straight : Bool,
  lands : Array[Sup?],
) -> Bool raise FacesError {
  let shells = [ for i, _ in movers => self.face(i).shell ]
  let near = 1.0e-6 * fmax(self.size, 1.0)
  let users = self.users()
  let now = Model::of(made.body)
  let uses = now.users()
  let middles = (m : Model, f : MFace) => {
    let out : Array[@values.Vec3] = []
    for l in f.loops {
      for u in l {
        out.push(m.edge(u.edge).path.at(0.5).0)
      }
    }
    out
  }
  let within = (a : Array[@values.Vec3], b : Array[@values.Vec3]) => {
    a.iter().all(p => b.iter().any(q => (p - q).len() <= near))
  }
  let moved = (i : Int32) => {
    at(made.faces, i).iter().any(k => movers.contains(k))
  }
  for i, f in self.faces {
    guard f is Some(f) && !movers.contains(i) else { continue }
    if straight && shells.contains(f.shell) {
      continue
    }
    if f.loops
      .iter()
      .any(l => {
        l.iter().any(u => at(users, u.edge).iter().any(g => movers.contains(g)))
      }) {
      continue
    }
    let mine : Array[@values.Vec3] = []
    // a moved face that lands on it takes nothing past it
    let mut meets = lands
      .iter()
      .any(s => {
        f.sup is Plane(o, n) &&
        s is Some(Plane(p, k)) &&
        n.cross(k).len() <= 1.0e-9 &&
        (p - o).dot(n).abs() <= near
      })
    for k, from in made.faces {
      guard from.contains(i) else { continue }
      let g = now.face(k)
      mine.append(middles(now, g))
      for l in g.loops {
        for u in l {
          meets = meets || at(uses, u.edge).iter().any(moved)
        }
      }
    }
    let old = middles(self, f)
    if !meets && !(!mine.is_empty() && within(old, mine) && within(mine, old)) {
      return true
    }
  }
  false
}

///|
const WALLS_TOUCH : String = "offset faces: the walls would meet along a line (between a hole and the side, for example), which leaves no solid there; use a thinner or thicker wall, or move the feature"

///|
const NO_ROOM : String = "offset faces: the face may move in too far: no room could be shown inside the body behind it; try a smaller distance"

///|
/// Raises where a flat face moved in by `far` came onto a flat wall that faces the other way, or
/// went past it, as the side of a tube through to its inside, in the cases that SolidCraft refuses
/// by all the answers of its app (to 170 designs): where the wall lies behind the whole face,
/// or where the two end at the same face or, for one gone past, along the same line. Else it breaks
/// through, as in the original's test
/// a_pocket_floor_that_breaks_through_keeps_a_separate_piece. The app refuses some of those too,
/// for want of room behind the face; it searches for that from points of the face
/// (solidcore-offset's wall_room.rs), and the source at our commit finds room where the app
/// doesn't, so that isn't ported.
fn Model::check_walls(
  self : Model,
  movers : Map[Int32, Mover],
  made : Edited,
  far : Double,
) -> Unit raise FacesError {
  let near = 1.0e-6 * fmax(self.size, 1.0)
  let now = Model::of(made.body)
  let middles = (m : Model, f : MFace) => {
    let out : Array[@values.Vec3] = []
    for l in f.loops {
      for u in l {
        out.push(m.edge(u.edge).path.at(0.5).0)
      }
    }
    out
  }
  for i, _ in movers {
    let f = self.face(i)
    guard f.sup is Plane(o, n) else { continue }
    let out = n.scale(f.outward())
    for k, g in self.faces {
      guard g is Some(g) &&
        !movers.contains(k) &&
        g.sup is Plane(p, q) &&
        out.dot(q.scale(g.outward())) < -1.0 + 1.0e-12 else {
        continue
      }
      let depth = (o - p).dot(out)
      if depth < near || depth > far + near {
        continue
      }
      let old = middles(self, g)
      let mine : Array[@values.Vec3] = []
      for j, from in made.faces {
        if from.contains(k) {
          mine.append(middles(now, now.face(j)))
        }
      }
      let within = (a : Array[@values.Vec3], b : Array[@values.Vec3]) => {
        a.iter().all(x => b.iter().any(y => (x - y).len() <= near))
      }
      if !mine.is_empty() && within(old, mine) && within(mine, old) {
        continue
      }
      let onto = depth >= far - near
      if self.end_together(i, k) {
        raise Refused(if onto { WALLS_TOUCH } else { PASSES })
      }
      if self.lies_over(f, g) {
        raise Refused(NO_ROOM)
      }
      if !onto && self.flush(f, g) {
        raise Refused(PASSES)
      }
    }
  }
}

///|
/// Whether the flat face `f`, seen square to it, lies over the parallel one `g` as a whole.
fn Model::lies_over(
  self : Model,
  f : MFace,
  g : MFace,
) -> Bool raise FacesError {
  guard g.sup is Plane(o, n) else { return false }
  // (the border counts)
  let hair = 1.0e-5 * fmax(self.size, 1.0)
  let x = square_to(n).scale(hair)
  let y = n.cross(square_to(n)).scale(hair)
  for l in f.loops {
    for u in l {
      let path = self.edge(u.edge).path
      for i in 0..<8 {
        let p = path.at(i.to_double() / 8.0).0
        let p = p - n.scale((p - o).dot(n))
        if !self.holds(g, p + x + y) &&
          !self.holds(g, p + x - y) &&
          !self.holds(g, p - x + y) &&
          !self.holds(g, p - x - y) {
          return false
        }
      }
    }
  }
  true
}

///|
/// Whether a third face of the body has an edge with each of two.
fn Model::end_together(
  self : Model,
  i : Int32,
  k : Int32,
) -> Bool raise FacesError {
  let users = self.users()
  let beside = (a : Int32) => {
    let out : Array[Int32] = []
    for fs in users {
      if fs.contains(a) {
        for f in fs {
          if f != a && f != i && f != k {
            out.push(f)
          }
        }
      }
    }
    out
  }
  let mine = beside(i)
  beside(k).iter().any(f => mine.contains(f))
}

///|
/// Whether an edge of the flat face `g` runs along one of `f`, seen square to them.
fn Model::flush(self : Model, f : MFace, g : MFace) -> Bool raise FacesError {
  guard f.sup is Plane(o, n) else { return false }
  let near = 1.0e-6 * fmax(self.size, 1.0)
  let flat = (p : @values.Vec3) => p - n.scale((p - o).dot(n))
  for l in g.loops {
    for u in l {
      let path = self.edge(u.edge).path
      guard path.shape is Line(_, _) else { continue }
      let a = flat(path.at(0.0).0)
      let b = flat(path.at(1.0).0)
      for m in f.loops {
        for w in m {
          let own = self.edge(w.edge).path
          guard own.shape is Line(_, _) else { continue }
          let p = own.at(0.0).0
          let q = own.at(1.0).0
          let long = (q - p).len()
          guard long > near else { continue }
          let d = (q - p).scale(1.0 / long)
          let off = (x : @values.Vec3) => (x - p).cross(d).len()
          if off(a) < near && off(b) < near {
            let s = (a - p).dot(d)
            let t = (b - p).dot(d)
            if fmin(fmax(s, t), long) - fmax(fmin(s, t), 0.0) > near {
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
/// The body after faces were shifted along all that is beside them, where nothing is in the
/// way: `why` it wasn't found step by step.
fn Model::after_gliding(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
  why : String,
) -> Edited raise FacesError {
  if self.clashes(rim, movers) {
    raise Unsupported("a move so far that \{why}")
  }
  let rounds = self.rolled_whole(movers)
  self.take(rim, movers)
  self.keep_rolled(rounds)
  let (body, faces) = self.finish()
  let made = { body, faces, added: [], }
  made.check_apart(self, movers)
  made.whole()
}

///|
fn Model::moved(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
) -> Edited raise FacesError {
  let rounds = self.rolled_whole(movers)
  self.take(rim, movers)
  self.pole_seams()
  self.keep_rolled(rounds)
  let (body, faces) = self.finish()
  { body, faces, added: [], }
}

///|
fn Model::by_plug(
  self : Model,
  body : @brep.Brep,
  rim : Rim,
  movers : Map[Int32, Mover],
  adds : Bool,
  scale : Double,
) -> Edited raise FacesError {
  let plug = self.plug(rim, movers, adds, scale)
  // where an opening runs over the rim, the solid between crosses itself
  for f in plug.body.faces {
    if edges_cross(f) {
      raise Unsupported(RUNS_OVER)
    }
  }
  let plug = if adds { plug.bored(self, movers, scale) } else { plug }
  apply_plug(body, plug, adds)
}

///|
/// Puts the plug on the body, or takes it off.
fn apply_plug(
  body : @brep.Brep,
  plug : Plug,
  adds : Bool,
) -> Edited raise FacesError {
  let made = @boolean.boolean(
    body,
    plug.body,
    if adds {
      Union
    } else {
      Difference
    },
  ) catch {
    BadOperand(s) => raise Unsupported("a move that runs into the body (\{s})")
    NotCovered(s) => raise Unsupported("a move that runs into \{s}")
    Ambiguous(s) | Failed(s) =>
      raise Unsupported(
        "a move that all but touches the rest of the body (\{s})",
      )
  }
  guard made.body is Some(result) else {
    raise Unsupported("a move that leaves nothing of the body")
  }
  let faces = made.origins.map(o => {
    let list : Array[Int32] = []
    for f in o.faces {
      let from = if f.0 == 0 {
        [f.1]
      } else {
        let want = at(plug.want, f.1)
        let have = at(plug.have, f.1) * (if adds { 1.0 } else { -1.0 })
        if want * have < 0.0 {
          raise Unsupported("a move past the face's own surroundings")
        }
        at(plug.from, f.1)
      }
      for i in from {
        if !list.contains(i) {
          list.push(i)
        }
      }
    }
    list.sort()
    list
  })
  { body: result, faces, added: [], }
}

///|
/// The farthest a face is moved, as the original has it.
const FARTHEST : Double = 1.0e6

///|
fn check_faces(
  body : @brep.Brep,
  faces : Array[Int32],
) -> Array[Int32] raise FacesError {
  let out : Array[Int32] = []
  for i in faces {
    if i < 0 || i >= body.faces.length() {
      raise Refused(
        "there is no face \{i} (the body has \{body.faces.length()})",
      )
    }
    if !out.contains(i) {
      out.push(i)
    }
  }
  if out.is_empty() {
    raise Refused("no faces given")
  }
  out
}

///|
/// Moves `faces` along their outward normals by `distance` (inward where it is negative).
/// The faces on the same surface joined to a picked one go with it, as the halves of a
/// hole's wall do; `apart` lists the pieces of faces divided on purpose, which stay on
/// their own.
pub fn offset_faces(
  body : @brep.Brep,
  faces : Array[Int32],
  distance : Double,
  apart~ : Array[Int32] = [],
) -> Edited raise FacesError {
  let picked = check_faces(body, faces)
  if !(distance.abs() <= FARTHEST) {
    raise Refused("the offset distance must be at most 1000000 mm either way")
  }
  if distance.abs() < 1.0e-9 {
    return {
      body,
      faces: Array::makei(body.faces.length(), i => [i]),
      added: [],
    }
  }
  let model = Model::of(body)
  let all = model.with_same_surface(picked, apart)
  let made = move_faces(
    body,
    all,
    f => Mover::offset(f, distance),
    Some(distance > 0.0),
    distance.abs(),
    rounds=distance,
  ) catch {
    Unsupported(s) as e if all is [i] && changes_shape(s) =>
      offset_in_stages(body, i, distance, e, 8)
    Unsupported(s) as e if all is [i] && (s == RUNS_OVER || s == OPENING_LEAVES) =>
      offset_over_rim(body, i, distance, e)
    e => raise e
  }
  { ..made, added: all.filter(i => !picked.contains(i)), }
}

///|
/// The faces on the same surface as those given and joined to them, with them.
pub fn same_surface(
  body : @brep.Brep,
  faces : Array[Int32],
  apart~ : Array[Int32] = [],
) -> Array[Int32] raise FacesError {
  Model::of(body).with_same_surface(check_faces(body, faces), apart)
}

///|
fn Model::with_same_surface(
  self : Model,
  faces : Array[Int32],
  apart : Array[Int32],
) -> Array[Int32] raise FacesError {
  let users = self.users()
  let out = faces.copy()
  let mut k = 0
  // the original's tolerance (offset.rs, with_same_surface)
  let eps = fmax(self.size * 1.0e-7, 1.0e-9) * 100.0
  let eps = fmin(eps, 1.0e-5)
  while k < out.length() {
    let i = out[k]
    k = k + 1
    if apart.contains(i) {
      continue
    }
    let f = self.face(i)
    for l in f.loops {
      for u in l {
        for g in at(users, u.edge) {
          if !out.contains(g) &&
            !apart.contains(g) &&
            f.sup.same(
              self.face(g).sup,
              self.edge(u.edge).path.at(0.5).0,
              self.size,
              eps,
            ) {
            out.push(g)
          }
        }
      }
    }
  }
  out
}
