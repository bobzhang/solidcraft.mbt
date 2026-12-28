// Port of Delete Face (crates/kernel-solidcore/src/delete_face.rs): which selections heal, the
// faces taken along with them (`Growth`) and the refusals. The closing itself is close.mbt's.

///|
/// Why faces were taken along with those picked.
priv enum Growth {
  /// Every edge of theirs is on a picked face: a blind hole's floor with its wall.
  Enclosed
  /// They would be left with one other face to meet: the last side of a wall.
  Stranded
  /// The rest of a boss or pocket that no longer closes round.
  Lump
}

///|
const OPEN_GAP : String = "the neighbouring faces do not close the gap"

///|
/// The corners of a face.
fn Model::corners(self : Model, f : MFace) -> Array[Int32] raise FacesError {
  let out = []
  for l in f.loops {
    for u in l {
      let ends = self.edge(u.edge).ends
      for v in [ends.0, ends.1] {
        if !out.contains(v) {
          out.push(v)
        }
      }
    }
  }
  out
}

///|
/// The deleted faces in sets that touch.
fn Model::sets(
  self : Model,
  gone : Array[Int32],
) -> Array[Array[Int32]] raise FacesError {
  let left = gone.copy()
  let out = []
  while left.pop() is Some(first) {
    let set = [first]
    let mut k = 0
    while k < set.length() {
      let mine = self.corners(self.face(set[k]))
      k = k + 1
      for g in left.copy() {
        if self.corners(self.face(g)).any(v => mine.contains(v)) {
          set.push(g)
          left.retain(x => x != g)
        }
      }
    }
    set.sort()
    out.push(set)
  }
  out.rev_in_place()
  out
}

///|
/// Whether a band between two others may be closed by running them on until they meet: a
/// groove between two round walls, a round, or a chamfer (see band.mbt).
fn Closing::is_bevel(
  self : Closing,
  a : Side,
  b : Side,
) -> Bool raise FacesError {
  if self.is_groove(a, b) {
    return true
  }
  guard self.gone is [i] else {
    // several: rounds and what lies between them
    return self.gone.any(i => {
      !(self.model.face(i).sup is (Cyl(_, _, _) | Cone(_, _, _) | Plane(_, _)))
    })
  }
  match self.model.face(i).sup {
    Ring(_, _, _, _) | Ball(_, _) as s =>
      self.smooth_to(s, a) && self.smooth_to(s, b)
    Other(s) => s.contains("blend")
    _ => self.is_chamfer(a, b)
  }
}

///|
/// Whether a flat face of the input holds a point.
fn Model::holds(
  self : Model,
  f : MFace,
  p : @values.Vec3,
) -> Bool raise FacesError {
  guard f.sup is Plane(_, n) else { return false }
  let x = square_to(n)
  let y = n.cross(x)
  let mut turns = 0.0
  for l in f.loops {
    for u in l {
      let path = self.edge(u.edge).path
      let m = if path.shape is Line(_, _) { 1 } else { 48 }
      let mut a = path.at(0.0).0 - p
      let mut sum = 0.0
      for i in 1..<=m {
        let b = path.at(i.to_double() / m.to_double()).0 - p
        let (ax, ay, bx, by) = (a.dot(x), a.dot(y), b.dot(x), b.dot(y))
        sum = sum + @det.atan2(ax * by - ay * bx, ax * bx + ay * by)
        a = b
      }
      turns = if u.forward { turns + sum } else { turns - sum }
    }
  }
  turns.abs() > PI
}

///|
/// Where flat neighbours may meet to close a gap (`near_gap` of `Gap::new`): the box of the
/// deleted faces' corners, grown on every side by its own diagonal.
priv struct Reach {
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
fn Reach::holds(self : Reach, p : @values.Vec3) -> Bool {
  p.x >= self.lo.x &&
  p.y >= self.lo.y &&
  p.z >= self.lo.z &&
  p.x <= self.hi.x &&
  p.y <= self.hi.y &&
  p.z <= self.hi.z
}

///|
fn Model::reach(self : Model, gone : Array[Int32]) -> Reach raise FacesError {
  let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = -lo
  for i in gone {
    for v in self.corners(self.face(i)) {
      let q = self.point(v)
      lo = v3(fmin(lo.x, q.x), fmin(lo.y, q.y), fmin(lo.z, q.z))
      hi = v3(fmax(hi.x, q.x), fmax(hi.y, q.y), fmax(hi.z, q.z))
    }
  }
  let by = fmax((hi - lo).len(), self.size * 1.0e-3)
  let by = v3(by, by, by)
  { lo: lo - by, hi: hi + by, }
}

///|
/// Closes the gap one set of touching faces leaves.
fn Model::heal_set(
  self : Model,
  gone : Array[Int32],
  near : Reach,
  stiff : (Int32, Int32) -> Bool,
) -> Model raise FacesError {
  let c : Closing = { model: self, walks: self.walks(), gone, tries: 4000, }
  let rings = c.rings()
  if rings.is_empty() {
    raise Unsupported("a selection that is a whole body of its own")
  }
  let mut last : FacesError = Refused(OPEN_GAP)
  let mut made : Model? = None
  let mut shown = 0
  let mut flat = true
  for r in rings {
    for s in r.sides {
      if !(c.sup(s) is Plane(_, _)) {
        flat = false
      }
    }
  }
  let accept = (p : Plan) => {
    shown = shown + 1
    if shown > 24 {
      return true
    }
    if flat && p.points.any(q => !near.holds(q)) {
      last = Refused(
        "the gap left by face \{gone[0]} cannot close: no neighbouring plane extends across it",
      )
      return false
    }
    if flat && c.stretches(rings, p, stiff) is Some(f) {
      last = Refused("face \{f} has a curved edge that would have to stretch")
      return true
    }
    // a gap in a part turn, round walls beside it
    if !flat && rings is [r] && r.sides.length() > 1 && p.points.length() > 0 {
      if c.loses_flat(r, near, p.points) is Some(f) {
        last = Refused(self.loses_words(f))
        return true
      }
      if p.points.any(q => !near.holds(q) || c.at_a_tip(r, q)) &&
        self.curved_beside(gone) is Some(f) {
        last = Refused(self.curved_refusal(gone, f))
        return false
      }
    }
    let m = c.carry_out(p) catch {
      Broken(s) => raise Broken(s)
      e => {
        last = e
        return false
      }
    }
    m.keeps(self, gone) catch {
      e => {
        last = e
        return false
      }
    }
    m.whole_faces(self, gone) catch {
      e => {
        last = e
        return false
      }
    }
    m.check(self) catch {
      e => {
        last = e
        return false
      }
    }
    made = Some(m)
    true
  }
  // a pipe's bend: its removal finds no sharp edge between the two pipes (delete_fillet_chain)
  if gone is [i] &&
    self.face(i).sup is Ring(_, _, _, _) &&
    rings is [a, b] &&
    [a, b].all(r => r.sides is [s] && c.sup(s) is Cyl(_, _, _)) {
    let axis = (r : Ring) => {
      match c.sup(r.sides[0]) {
        Cyl(_, z, _) => z
        _ => v3(0.0, 0.0, 0.0)
      }
    }
    if axis(a).cross(axis(b)).len() > 1.0e-9 {
      raise Refused(
        "the blend failed (status 1001): removal_not_exact: TangentSurfacesDoNotMeet",
      )
    }
  }
  // a band first: a round or chamfer all round, or a chain of them
  let bands = match rings {
    [a, b] =>
      if a.sides.length() == 1 &&
        b.sides.length() == 1 &&
        c.can_drop(a.sides[0]) &&
        a.spokes.is_empty() &&
        c.can_drop(b.sides[0]) &&
        b.spokes.is_empty() {
        // a hole through
        []
      } else if a.sides.length() == 1 && b.sides.length() == 1 {
        if a.spokes.is_empty() {
          [(a, b)]
        } else if b.spokes.is_empty() {
          [(b, a)]
        } else {
          [(a, b)]
        }
      } else if a.sides.length() == 1 {
        [(a, b)]
      } else if b.sides.length() == 1 {
        [(b, a)]
      } else {
        []
      }
    _ => []
  }
  for band in bands {
    let (one, many) = band
    if many.sides.length() == 1 && !c.is_bevel(one.sides[0], many.sides[0]) {
      continue
    }
    if c.close_band(one, many, Plan::new(), p => {
        // the flat neighbours only grow
        for l in [..one.sides, ..many.sides] {
          let f = self.face(l.face)
          for q in p.points {
            if f.sup is Plane(o, n) &&
              (q - o).dot(n).abs() < 1.0e-6 * fmax(self.size, 1.0) &&
              self.holds(f, q) {
              return false
            }
          }
        }
        accept(p)
      }) &&
      made is Some(m) {
      return m
    }
  }
  // a chamfer's cone over a wall is run on by a boolean (run_cone_on)
  if rings is [a, b] &&
    [a, b].any(r => r.sides is [s] && c.sup(s) is Cone(_, _, _)) {
    if last is Refused(why) &&
      why == OPEN_GAP &&
      gone is [i] &&
      self.face(i).sup is (Cone(_, _, _) | Ring(_, _, _, _)) &&
      !c.narrows_to_flat(a.sides[0], b.sides[0]) &&
      self.curved_beside(gone) is Some(f) {
      raise Refused(self.curved_refusal(gone, f))
    }
    raise last
  }
  if self.stopped_at(gone, rings.length()) is Some(f) {
    raise Refused(self.curved_refusal(gone, f))
  }
  // else each on its own
  fn next(k : Int32, p : Plan) -> Bool raise FacesError {
    if k == rings.length() {
      accept(p)
    } else {
      c.close(rings[k], p, p => next(k + 1, p))
    }
  }

  ignore(next(0, Plan::new()))
  if made is None && last is Refused(_) {
    for r in rings {
      for s in r.sides {
        if c.sup(s) is Other(name) {
          raise Unsupported("extending \{name}")
        }
      }
    }
  }
  match made {
    Some(m) => m
    None => raise last
  }
}

///|
/// A ball or a ring beside the gap that the original doesn't carry on. With no flat face
/// picked, told from the app (0.70.0) by some thirty designs: a ball whose edge the gap breaks
/// into, its seam counted as an edge; a ring only where the gap does so on both sides of it.
/// Rounds go another way before this. For flat picks see `stopped_flat`.
fn Model::stopped_at(
  self : Model,
  gone : Array[Int32],
  gaps : Int32,
) -> Int32? raise FacesError {
  let users = self.users()
  let flat = gone.iter().any(i => self.face(i).sup is Plane(_, _))
  for i, f in self.faces {
    guard f is Some(f) &&
      !gone.contains(i) &&
      f.sup is (Ball(_, _) | Ring(_, _, _, _)) else {
      continue
    }
    for l in f.loops {
      let on = l.map(u => at(users, u.edge).iter().any(g => gone.contains(g)))
      let mut stretches = 0
      for k, x in on {
        if x && !at(on, (k + on.length() - 1) % on.length()) {
          stretches = stretches + 1
        }
      }
      if stretches == 0 {
        continue
      }
      if f.sup is Ball(_, _) {
        if !flat {
          return Some(i)
        }
      } else if stretches > 1 && gaps > 1 {
        return Some(i)
      }
    }
  }
  None
}

///|
/// A ball beside a selection with a flat face in it. The original's `heal_extending_curved`
/// closes one boundary loop only (`remove_extending_neighbours_retrying`), so more than one
/// is refused; a ball and a plane alone go another way before (`Closing::CrossingPair`).
fn Model::flat_beside_ball(
  self : Model,
  gone : Array[Int32],
) -> Int32? raise FacesError {
  guard gone.iter().any(i => self.face(i).sup is Plane(_, _)) else {
    return None
  }
  let beside = []
  for fs in self.users() {
    if fs.iter().any(i => gone.contains(i)) {
      for i in fs {
        if !gone.contains(i) && !beside.contains(i) {
          beside.push(i)
        }
      }
    }
  }
  if beside is [a, b] &&
    (self.face(a).sup, self.face(b).sup)
    is ((Ball(_, _), Plane(_, _)) | (Plane(_, _), Ball(_, _))) {
    return None
  }
  for i in beside {
    if self.face(i).sup is Ball(_, _) {
      return Some(i)
    }
  }
  None
}

///|
/// A flat cut across a ball's pole taken off: the ball's seam runs on to the pole. `None`
/// where the gap is not one closed run of the ball's edges with the seam at its end.
fn Model::to_the_pole(
  self : Model,
  gone : Array[Int32],
) -> Model? raise FacesError {
  let users = self.users()
  let mut ball : Int32? = None
  for fs in users {
    if fs.iter().any(i => gone.contains(i)) {
      for i in fs {
        if gone.contains(i) || ball == Some(i) {
          continue
        }
        if ball is Some(_) {
          return None
        }
        ball = Some(i)
      }
    }
  }
  guard ball is Some(of) else { return None }
  let f = self.face(of)
  guard f.sup is Ball(o, r) && f.surface is Sphere(frame~, ..) else {
    return None
  }
  let z = frame.x_axis.cross(frame.y_axis)
  for i, l in f.loops {
    let n = l.length()
    let on = l.map(u => at(users, u.edge).iter().any(g => gone.contains(g)))
    if !on.contains(true) {
      continue
    }
    // where the one stretch at the gap ends
    let mut ends = 0
    let mut after = 0
    for k, x in on {
      if x && !at(on, (k + 1) % n) {
        ends = ends + 1
        after = (k + 1) % n
      }
    }
    guard ends == 1 else { return None }
    let left = on.iter().filter(x => !x).count()
    let rest = Array::makei(left, k => l[(after + k) % n])
    guard left >= 2 &&
      rest[0].edge == rest[left - 1].edge &&
      rest[0].forward != rest[left - 1].forward else {
      return None
    }
    let seam = self.edge(rest[0].edge)
    let head = rest[0].forward
    guard seam.path.shape is Arc(c, t0, t1) &&
      (c.o - o).len() <= 1.0e-7 &&
      (c.a - r).abs() <= 1.0e-7 &&
      (c.b - r).abs() <= 1.0e-7 &&
      c.x.cross(c.y).dot(z).abs() <= 1.0e-9 else {
      return None
    }
    // the first of the two poles past the end at the gap
    let up = c.angle(o + z.scale(r))
    let half = @values.TAU / 2.0
    let (a, b) = if head {
      (t0 - (t0 - up - ((t0 - up) / half).floor() * half), t1)
    } else {
      (t0, t1 + (up - t1 - ((up - t1) / half).floor() * half))
    }
    guard b - a > t1 - t0 + 1.0e-9 && b - a <= half + 1.0e-9 else {
      return None
    }
    let m = self.copy()
    let pole = m.add_vertex(c.at(if head { a } else { b }))
    let path = turned_arc(c, a, b)
    let edge = if head {
      m.add_edge(path, pole, seam.ends.1)
    } else {
      m.add_edge(path, seam.ends.0, pole)
    }
    let loops = f.loops.copy()
    loops[i] = rest.mapi((k, u) => {
      if k == 0 || k == left - 1 {
        ({ edge, forward: u.forward, pcurve: None, } : MUse)
      } else {
        u
      }
    })
    m.face(of).loops = loops
    for g in gone {
      m.faces[g] = None
    }
    m.check(self)
    return Some(m)
  }
  None
}

///|
/// Whether a round face that stays borders the deleted ones.
fn Model::beside_round(
  self : Model,
  gone : Array[Int32],
) -> Bool raise FacesError {
  for fs in self.users() {
    if fs.iter().any(i => gone.contains(i)) &&
      fs
      .iter()
      .any(i => !gone.contains(i) && !(self.face(i).sup is Plane(_, _))) {
      return true
    }
  }
  false
}

///|
/// The first face beside the deleted ones that isn't flat: `curved_neighbour`.
fn Model::curved_beside(
  self : Model,
  gone : Array[Int32],
) -> Int32? raise FacesError {
  let mut first : Int32? = None
  for fs in self.users() {
    if fs.iter().any(i => gone.contains(i)) {
      for i in fs {
        if !gone.contains(i) &&
          !(self.face(i).sup is Plane(_, _)) &&
          (first is None || (first is Some(k) && i < k)) {
          first = Some(i)
        }
      }
    }
  }
  first
}

///|
/// Port of `curved_refusal`: the original's words where the round face `f` beside the deleted
/// ones can't close the gap. Not told apart: a face that carries a picked chain on.
fn Model::curved_refusal(
  self : Model,
  gone : Array[Int32],
  f : Int32,
) -> String raise FacesError {
  let users = self.users()
  let mut by = gone[0]
  for i in gone {
    if self.face(i).loops
      .iter()
      .any(l => l.iter().any(u => at(users, u.edge).contains(f))) {
      by = i
      break
    }
  }
  let kind = (i : Int32) => {
    match self.face(i).sup {
      Plane(_, _) => "a plane"
      Cyl(_, _, _) => "a cylinder"
      Ball(_, _) => "a sphere"
      Cone(_, _, _) => "a cone"
      Ring(_, _, _, _) => "a torus (as a fillet or round often is)"
      Other(_) => "a free-form (spline) face"
    }
  }
  let reason = if self.face(by).sup is Plane(_, _) {
    "healing this selection requires planar neighbours to close the gap. If a feature created the selected face, edit that feature in the timeline"
  } else if gone.length() > 1 && !gone.any(i => self.face(i).sup is Plane(_, _)) {
    "no round or chamfer could be taken off with this selection; take off the feature that made the selected faces in the timeline"
  } else {
    "to remove a tangent chain of rounds, select all the round faces. Include face \{f} if it should go too, or take off the feature that made it in the timeline"
  }
  "face \{by} (\{kind(by)}), borders face \{f}, \{kind(f)}: \{reason}"
}

///|
/// Refuses a closing that takes away a part of a round face that stays: the faces round a gap
/// only run on. A flat one may be cut short where another slopes across it.
fn Model::keeps(
  self : Model,
  old : Model,
  gone : Array[Int32],
) -> Unit raise FacesError {
  for i, f in old.faces {
    guard f is Some(f) &&
      !gone.contains(i) &&
      f.sup is (Cyl(_, _, _) | Cone(_, _, _)) else {
      continue
    }
    guard self.faces.search_by(x => x is Some(x) && x.from.contains(f.from[0]))
      is Some(k) else {
      continue
    }
    let g = self.face(k)
    let same = g.loops.length() == f.loops.length() &&
      g.loops
      .mapi((a, l) => {
        l.length() == f.loops[a].length() &&
        l.mapi((b, u) => u.edge == f.loops[a][b].edge).all(x => x)
      })
      .all(x => x)
    if same {
      continue
    }
    let was = old.sheet(f)
    let now = self.sheet(g)
    let area = (s : Sheet) => {
      let mut sum = 0.0
      for l in s.loops {
        sum = sum + turned_area(l)
      }
      sum
    }
    let slack = 1.0e-6 * area(was).abs()
    if area(now) < area(was) - slack {
      raise Refused(OPEN_GAP)
    }
  }
}

///|
/// The body the model gives, if it is a sound one; the faces that differ from `old`'s looked
/// at closely.
fn Model::check(self : Model, old : Model) -> Unit raise FacesError {
  let (body, from) = self.copy().finish()
  let changed = []
  for i, l in from {
    let same = l is [k] &&
      (match old.faces.get(k) {
        Some(Some(g)) => {
          let mine = self.faces.search_by(x => {
            x is Some(x) && x.from.contains(k)
          })
          match mine {
            Some(m) => {
              let h = self.face(m)
              h.loops.length() == g.loops.length() &&
              h.loops
              .mapi((a, l) => {
                l.length() == g.loops[a].length() &&
                l.mapi((b, u) => u.edge == g.loops[a][b].edge).all(x => x)
              })
              .all(x => x)
            }
            None => false
          }
        }
        _ => false
      })
    if !same {
      changed.push(i)
    }
  }
  check_sound(body, changed)
  if self.regions.length() > 1 && !(volume_of(body) > 0.0) {
    raise Unsupported("a body turned inside out")
  }
}

///|
/// Deleted pieces of split flat faces, each joined to a piece of it that stays: the pieces
/// become one again. `None` where some face isn't one.
fn Model::rejoin(self : Model, gone : Array[Int32]) -> Model? raise FacesError {
  guard self.pieces_as_one((a, b) => gone.contains(a) || gone.contains(b))
    is Some((parent, seams)) else {
    return None
  }
  for f in gone {
    let mut stays = false
    for i, g in self.faces {
      if g is Some(_) && !gone.contains(i) && parent[i] == parent[f] {
        stays = true
      }
    }
    if !stays {
      return None
    }
  }
  Some(self.united(parent, seams))
}

///|
/// Of every face the first of the pieces of its flat face it is one with, and the edges between
/// them: those of two faces `joins` holds of. `round`: of round faces too, whose halves stay
/// halves. `None` where there are none.
fn Model::pieces_as_one(
  self : Model,
  joins : (Int32, Int32) -> Bool,
  round~ : Bool = false,
) -> (Array[Int32], Array[Int32])? raise FacesError {
  let users = self.users()
  let parent = Array::makei(self.faces.length(), i => i)
  let root = (f : Int32) => {
    let mut k = f
    while parent[k] != k {
      k = parent[k]
    }
    k
  }
  let eps = fmin(fmax(self.size * 1.0e-7, 1.0e-9) * 100.0, 1.0e-5)
  let seams = []
  for e, fs in users {
    guard fs is [a, b] && a != b && joins(a, b) else { continue }
    let f = self.face(a)
    let g = self.face(b)
    let (p, way) = self.edge(e).path.at(0.5)
    let one = match f.sup {
      Plane(_, _) => true
      // (not along the axis, where a wall all round is parted for the kernel's sake)
      Cyl(_, d, _) => round && d.dot(way).abs() < 0.5 * way.len()
      _ => false
    }
    guard one && f.sup.same(g.sup, p, self.size, eps) else { continue }
    if f.sup.grad(p).dot(g.sup.grad(p)) * f.outward() * g.outward() < 0.0 {
      continue
    }
    seams.push(e)
    let ra = root(a)
    let rb = root(b)
    if ra != rb {
      if ra < rb {
        parent[rb] = ra
      } else {
        parent[ra] = rb
      }
    }
  }
  if seams.is_empty() {
    return None
  }
  Some((Array::makei(parent.length(), root), seams))
}

///|
/// The body with the pieces of its flat faces made one, as `pieces_as_one` tells them.
fn Model::united(
  self : Model,
  parent : Array[Int32],
  seams : Array[Int32],
) -> Model raise FacesError {
  let m = self.copy()
  let w = m.walks()
  let spots = []
  for e in seams {
    w.drop_edge(e)
    let ends = m.edge(e).ends
    for v in [ends.0, ends.1] {
      if !spots.contains(v) {
        spots.push(v)
      }
    }
  }
  let changed = []
  for i, r in parent {
    if r != i {
      let a = m.face(r)
      for x in m.face(i).from {
        if !a.from.contains(x) {
          a.from.push(x)
        }
      }
      a.from.sort()
      if !changed.contains(r) {
        changed.push(r)
      }
    }
  }
  m.rewalk(w, changed, i => parent[i])
  for i, r in parent {
    if r != i {
      m.faces[i] = None
    }
  }
  m.join_edges(spots)
  m.check(self)
  m
}

///|
fn Model::heal(
  self : Model,
  gone : Array[Int32],
  stiff : (Int32, Int32) -> Bool,
) -> Model raise FacesError {
  let joined = Some(self.rejoin(gone)) catch {
    Broken(s) => raise Broken(s)
    _ => None
  }
  if joined is Some(Some(m)) {
    return m
  }
  let mut m = self
  let near = self.reach(gone)
  let sets = self.sets(gone)
  if self.flat_beside_ball(gone) is Some(f) {
    let walks = self.walks()
    let mut gaps = 0
    for set in sets {
      let c : Closing = { model: self, walks, gone: set, tries: 1, }
      gaps = gaps + c.rings().length()
    }
    if gaps > 1 {
      raise Refused(self.curved_refusal(gone, f))
    }
    if self.to_the_pole(gone) is Some(m) {
      return m
    }
    return self.heal_set(gone, near, stiff) catch {
      Refused(why) if why == OPEN_GAP =>
        raise Refused(self.curved_refusal(gone, f))
      e => raise e
    }
  }
  if sets.length() > 1 && self.several_grooves(gone, sets) is Some(f) {
    raise Refused(self.curved_refusal(gone, f))
  }
  for set in sets {
    m = m.heal_set(set, near, stiff)
  }
  m
}

///|
/// A wall beside several grooves picked at once: the original's `heal_ring_groove` takes a
/// selection with two neighbours, so only one groove between two pieces of one wall.
fn Model::several_grooves(
  self : Model,
  gone : Array[Int32],
  sets : Array[Array[Int32]],
) -> Int32? raise FacesError {
  let users = self.users()
  for set in sets {
    let beside : Array[Int32] = []
    let mut rim : @values.Vec3? = None
    for i, fs in users {
      if fs.iter().any(f => set.contains(f)) {
        for f in fs {
          if !set.contains(f) && !beside.contains(f) {
            beside.push(f)
            rim = Some(self.edge(i).path.at(0.0).0)
          }
        }
      }
    }
    if beside is [a, b] &&
      rim is Some(p) &&
      self.face(a).sup is (Cyl(_, _, _) | Cone(_, _, _)) {
      let c : Closing = { model: self, walks: self.walks(), gone, tries: 1, }
      if c.one_surface(a, b, p) {
        return self.curved_beside(gone)
      }
    }
  }
  None
}

///|
/// Port of `heal_by_cone` with solidcore-local's cone_plug.rs: a hole's wall under a chamfer,
/// the wall alone or with the hole's floor. The chamfer's cone runs on to its tip, or out
/// through the underside. The plug between the wall and the cone is put on the body, then the
/// cone past a deleted floor is cut away. `None` where the selection is not that shape.
fn Model::run_cone_on(
  self : Model,
  body : @brep.Brep,
  gone : Array[Int32],
) -> Edited? raise FacesError {
  let tol = self.size * 1.0e-6
  let users = self.users()
  let walls = []
  let ends : Array[(@values.Vec3, @values.Vec3, Bool)] = []
  let cones : Array[(Int32, @values.Vec3, @values.Vec3, Double)] = []
  let rims = []
  let kept : Array[Int32] = []
  for i in gone {
    let f = self.face(i)
    match f.sup {
      Cyl(o, z, r) if f.outward() < 0.0 => walls.push((o, z, r))
      Plane(p, n) => ends.push((p, n, false))
      _ => return None
    }
    for l in f.loops {
      for u in l {
        for g in at(users, u.edge) {
          if gone.contains(g) {
            continue
          }
          let h = self.face(g)
          match h.sup {
            Cone(v, z, k) if h.outward() < 0.0 => {
              if !cones.any(c => c.0 == g) {
                cones.push((g, v, z, k))
              }
              for s in 0..<8 {
                rims.push(self.edge(u.edge).path.at(s.to_double() / 8.0).0)
              }
            }
            Plane(p, n) =>
              if !kept.contains(g) {
                kept.push(g)
                ends.push((p, n, true))
              }
            _ => return None
          }
        }
      }
    }
  }
  guard cones.get(0) is Some((cone, v, a, k)) && !walls.is_empty() else {
    return None
  }
  for c in cones {
    if (c.1 - v).len() > tol ||
      c.2.dot(a) <= 0.0 ||
      c.2.cross(a).len() > 1.0e-9 ||
      (c.3 - k).abs() > 1.0e-9 {
      return None
    }
  }
  let height = (p : @values.Vec3) => (p - v).dot(a)
  let off_axis = (p : @values.Vec3) => (p - v).cross(a).len()
  let rim = height(at(rims, 0))
  let r = rim * k
  if !(r > tol) {
    return None
  }
  if rims.any(p => {
      (height(p) - rim).abs() > tol || (off_axis(p) - r).abs() > tol
    }) ||
    walls.any(w => {
      w.1.cross(a).len() > 1.0e-9 ||
      off_axis(w.0) > tol ||
      (w.2 - r).abs() > tol
    }) {
    return None
  }
  guard ends.get(0) is Some((p, _, stays)) else { return None }
  let end = height(p)
  if ends.any(e => {
      e.1.cross(a).len() > 1.0e-9 ||
      e.2 != stays ||
      (height(e.0) - end).abs() > tol
    }) ||
    end >= rim - tol {
    return None
  }
  // the end closes nothing but the hole
  for g in kept {
    for l in self.face(g).loops {
      for u in l {
        if at(users, u.edge).any(f => gone.contains(f)) {
          continue
        }
        for s in 0..<8 {
          if off_axis(self.edge(u.edge).path.at(s.to_double() / 8.0).0) <
            r - tol {
            return None
          }
        }
      }
    }
  }
  let mut cut : Array[(Double, Double)]? = None
  let profile = if end < -tol {
    [(0.0, end), (r, end), (r, rim), (0.0, 0.0)]
  } else if end > tol {
    let inner = end * k
    if !stays {
      cut = Some([(0.0, 0.0), (inner, end), (0.0, end)])
    }
    [(inner, end), (r, end), (r, rim)]
  } else {
    return None
  }
  let plug = turned(v, a, profile)
  // which faces of the plug lie on which of the body's
  let mine = (b : @brep.Brep) => {
    b.faces.map(f => {
      match f.surface {
        Cone(..) => [cone]
        Plane(..) | PlaneThrough(..) => if stays { kept } else { [] }
        _ => []
      }
    })
  }
  let failed = "running the chamfer on where the wall was"
  let run = (a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) => {
    @boolean.boolean(a, b, op) catch {
      e =>
        raise Unsupported("\{failed} \{@debug.to_string(op)}: \{e.to_string()}")
    }
  }
  let put = run(body, plug, Union)
  guard put.body is Some(result) else { raise Unsupported(failed) }
  // the plug must have been all air
  let before = volume_of(body)
  let added = volume_of(plug)
  if (volume_of(result) - before - added).abs() >
    1.0e-6 * added + 1.0e-9 * before {
    return None
  }
  let own = Array::makei(body.faces.length(), i => [i])
  let mut faces = origins_of(put.origins, own, mine(plug))
  let mut result = result
  if cut is Some(cut) {
    let tool = turned(v, a, cut)
    guard run(body, tool, Intersection).body is Some(shared) else {
      raise Unsupported(failed)
    }
    if shared.regions.length() > 2 {
      raise Unsupported("a chamfer that would run on across a gap in the part")
    }
    // the same solid: the hole filled up with its chamfer, less the whole cone
    let chamfers = cones.map(c => c.0)
    let mut top = rim
    for g in chamfers {
      for l in self.face(g).loops {
        for u in l {
          for s in 0..<8 {
            let p = self.edge(u.edge).path.at(s.to_double() / 8.0).0
            top = fmax(top, height(p))
          }
        }
      }
    }
    let plain = self.heal([..gone, ..chamfers], (_, _) => false) catch {
      Broken(s) => raise Broken(s)
      _ => raise Unsupported(failed)
    }
    let (filled, from) = plain.finish()
    let whole = turned(v, a, [(0.0, 0.0), (top * k, top), (0.0, top)])
    let step = run(filled, whole, Difference)
    guard step.body is Some(cut_body) else { raise Unsupported(failed) }
    // it differs from the plugged body by the cone past the floor alone
    let gone = volume_of(shared)
    let left = volume_of(cut_body)
    if (volume_of(result) - gone - left).abs() > 1.0e-6 * gone + 1.0e-9 * before {
      raise Unsupported(failed)
    }
    faces = origins_of(step.origins, from, mine(whole))
    result = cut_body
  }
  if result.regions.length() != body.regions.length() {
    return None
  }
  Some({ body: result, faces, added: [], })
}

///|
/// Each face's faces of the input, through a boolean's.
fn origins_of(
  origins : Array[@boolean.Origin],
  first : Array[Array[Int32]],
  second : Array[Array[Int32]],
) -> Array[Array[Int32]] raise FacesError {
  origins.map(o => {
    let list : Array[Int32] = []
    for f in o.faces {
      for i in at(if f.0 == 0 { first } else { second }, f.1) {
        if !list.contains(i) {
          list.push(i)
        }
      }
    }
    list.sort()
    list
  })
}

///|
/// A profile of (radius, height) points turned about an axis, its seam where the original has
/// it: square to the axis and to the world axis least along it.
fn turned(
  origin : @values.Vec3,
  axis : @values.Vec3,
  profile : Array[(Double, Double)],
  start? : @values.Vec3,
) -> @brep.Brep raise FacesError {
  let mut least = v3(1.0, 0.0, 0.0)
  for w in [v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)] {
    if w.dot(axis).abs() < least.dot(axis).abs() {
      least = w
    }
  }
  let x = start.unwrap_or(unit_of(axis.cross(least)))
  let points = profile.map(p => v2(p.0, p.1))
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon(points),
    holes: [],
  }
  let plane : @values.Plane = { origin, x, y: axis, }
  @primitives.revolve_region(
    plane,
    region,
    v2(0.0, 0.0),
    v2(0.0, 1.0),
    @values.TAU,
  ).brep catch {
    e => raise Unsupported("running the chamfer on: \{e.message()}")
  }
}

///|
/// The body without `faces`, the gap closed by extending the faces round it (see close.mbt).
fn healed(
  body : @brep.Brep,
  gone : Array[Int32],
  stiff : (Int32, Int32) -> Bool,
) -> Edited raise FacesError {
  let model = Model::of(body)
  let mut refused : FacesError = Refused(OPEN_GAP)
  let plain = Some(
    {
      let (made, faces) = model.heal(gone, stiff).finish()
      model.stays_near(body, made, gone)
      ({ body: made, faces, added: [], } : Edited)
    },
  ) catch {
    e => {
      refused = e
      None
    }
  }
  if plain is Some(made) {
    return made
  }
  if model.run_cone_on(body, gone) is Some(made) {
    return made
  }
  if model.run_cone_over(body, gone) is Some(made) {
    return made
  }
  raise refused
}

///|
/// The faces every edge of which borders one of `gone`.
fn Model::enclosed(
  self : Model,
  gone : Array[Int32],
) -> Array[Int32] raise FacesError {
  let users = self.users()
  let out = []
  for i, f in self.faces {
    guard f is Some(f) && !gone.contains(i) && !f.loops.is_empty() else {
      continue
    }
    if f.loops.all(l => {
        l.all(u => at(users, u.edge).any(g => g != i && gone.contains(g)))
      }) {
      out.push(i)
    }
  }
  out
}

///|
/// The faces beside the gap with at most one other face to meet.
fn Model::stranded(
  self : Model,
  gone : Array[Int32],
) -> Array[Int32] raise FacesError {
  let users = self.users()
  let out = []
  for i, f in self.faces {
    guard f is Some(f) && !gone.contains(i) else { continue }
    let met = []
    let mut at_gap = false
    for l in f.loops {
      for u in l {
        for g in at(users, u.edge) {
          if gone.contains(g) {
            at_gap = true
          } else if g != i && !met.contains(g) {
            met.push(g)
          }
        }
      }
    }
    if at_gap && !(f.sup is Plane(_, _)) {
      // the original names such faces only where the planar healing was tried
      return []
    }
    if at_gap && met.length() <= 1 {
      out.push(i)
    }
  }
  out
}

///|
/// The rest of the boss or pocket the picks are on, where what is left of it can't stand
/// (`fallen_lump`).
fn Model::lump(
  self : Model,
  gone : Array[Int32],
) -> Array[Int32] raise FacesError {
  let n = self.faces.length()
  // the outer loop first, as the record has it
  let owners : Array[Array[(Int32, Int32)]] = self.edges.map(_ => [])
  for i, f in self.faces {
    if f is Some(f) {
      for k, l in f.loops {
        for u in l {
          at(owners, u.edge).push((i, k))
        }
      }
    }
  }
  let lump = gone.copy()
  let bases : Array[(Int32, Int32)] = []
  let mut k = 0
  while k < lump.length() {
    let f = self.face(lump[k])
    k = k + 1
    for l in f.loops {
      for u in l {
        for o in at(owners, u.edge) {
          if lump.contains(o.0) {
            continue
          }
          if o.1 > 0 {
            if !bases.contains(o) {
              bases.push(o)
            }
          } else {
            lump.push(o.0)
            if lump.length() + 4 > n {
              return []
            }
          }
        }
      }
    }
  }
  if bases.is_empty() || lump.length() == gone.length() {
    return []
  }
  for b in bases {
    if lump.contains(b.0) {
      return []
    }
    for u in at(self.face(b.0).loops, b.1) {
      if !at(owners, u.edge).any(o => lump.contains(o.0)) {
        return []
      }
    }
  }
  let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
  let mut hi = -lo
  for i in lump {
    for l in self.face(i).loops {
      for u in l {
        for s in 0..<=16 {
          let p = self.edge(u.edge).path.at(s.to_double() / 16.0).0
          lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
          hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
        }
      }
    }
  }
  if (hi - lo).len() > 0.5 * self.size {
    return []
  }
  // whether what is left closes round (solidcore-local's open_direction.rs)
  let normals = []
  let axes = []
  for i in lump {
    if gone.contains(i) {
      continue
    }
    let f = self.face(i)
    match f.sup {
      Plane(_, n) => normals.push(n.scale(f.outward()))
      Cyl(_, z, _) => axes.push(z)
      _ => return []
    }
  }
  for b in bases {
    let f = self.face(b.0)
    guard f.sup is Plane(_, n) else { return [] }
    normals.push(n.scale(-f.outward()))
  }
  if !opens(normals, axes, 1.0e-6) {
    return []
  }
  lump.filter(i => !gone.contains(i))
}

///|
/// Port of solidcore-local's `open_direction`: whether some direction leaves the planes'
/// inside and runs along every axis.
fn opens(
  all : Array[@values.Vec3],
  axes : Array[@values.Vec3],
  tol : Double,
) -> Bool {
  let normals : Array[@values.Vec3] = []
  for n in all {
    if !normals.any(m => (n - m).len() <= tol) {
      normals.push(n)
    }
  }
  let fits = (d : @values.Vec3) => {
    normals.all(n => n.dot(d) <= tol) && axes.all(a => a.cross(d).len() <= tol)
  }
  if axes.get(0) is Some(a) {
    return fits(a) || fits(-a)
  }
  let world = [v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)]
  for i, n in normals {
    if fits(-n) {
      return true
    }
    let others = []
    for j in (i + 1)..<normals.length() {
      others.push(normals[j])
    }
    others.append(world)
    for m in others {
      let c = n.cross(m)
      if c.len() > 1.0e-12 {
        let d = c.scale(1.0 / c.len())
        if fits(d) || fits(-d) {
          return true
        }
      }
    }
  }
  normals.is_empty()
}

///|
/// Whether a face left standing would have no edges: all of its neighbours go, or it has two
/// corners and both fall on one where it and its last neighbour meet another flat face round
/// the gap. The original says so (`loses_its_boundary`) and takes no stranded faces along
/// then; it does that only where the gap stays open.
fn Model::loses_a_boundary(
  self : Model,
  gone : Array[Int32],
) -> Bool raise FacesError {
  if !self.enclosed(gone).is_empty() {
    return true
  }
  let users = self.users()
  let round = []
  for i in gone {
    for l in self.face(i).loops {
      for u in l {
        for g in at(users, u.edge) {
          if !gone.contains(g) &&
            !round.contains(g) &&
            self.face(g).sup is Plane(_, _) {
            round.push(g)
          }
        }
      }
    }
  }
  let near = self.reach(gone)
  for i in self.stranded(gone) {
    let f = self.face(i)
    guard f.sup is Plane(p, n) && self.corners(f).length() <= 2 else {
      continue
    }
    for l in f.loops {
      for u in l {
        for g in at(users, u.edge) {
          guard g != i && !gone.contains(g) && self.face(g).sup is Plane(q, m) else {
            continue
          }
          for h in round {
            guard h != i && h != g && self.face(h).sup is Plane(r, k) else {
              continue
            }
            let w = n.cross(m)
            let det = w.dot(k)
            if det.abs() < 1.0e-9 {
              continue
            }
            let x = (m.cross(k).scale(p.dot(n)) +
            k.cross(n).scale(q.dot(m)) +
            w.scale(r.dot(k))).scale(1.0 / det)
            if near.holds(x) {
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
/// Deletes `faces`. With `heal` the gap is closed by extending the faces round it, else the
/// body is left open as a sheet. The faces on the same surface joined to a picked one go with
/// it (`apart` lists the pieces of faces divided on purpose, which stay on their own). With
/// `grow`, faces that could not stand without those picked are taken along where the picks
/// alone don't heal; `added` lists them. `stiff` tells of two faces whether the original keeps
/// the edge between them as a spline, however straight it is: its healing between flat faces
/// refuses to stretch one.
pub fn delete_faces(
  body : @brep.Brep,
  faces : Array[Int32],
  heal~ : Bool = true,
  grow~ : Bool = false,
  apart~ : Array[Int32] = [],
  stiff~ : (Int32, Int32) -> Bool = (_, _) => false,
) -> Edited raise FacesError {
  let picked = check_faces(body, faces)
  let model = Model::of(body)
  let all = model.with_same_surface(picked, apart)
  if all.length() >= body.faces.length() {
    raise Refused(
      "that would delete every face of the body: to remove the body, select the body itself (not its faces) and delete it",
    )
  }
  let joined = all.filter(i => !picked.contains(i))
  if !heal {
    for i in all {
      model.faces[i] = None
    }
    let (body, faces) = model.finish()
    return ({ body, faces, added: joined, } : Edited).whole()
  }
  let mut refused : FacesError = Refused(OPEN_GAP)
  let made = Some(healed(body, all, stiff)) catch {
    e => {
      refused = e
      None
    }
  }
  if made is Some(made) {
    return { ..made.whole(), added: joined, }
  }
  // `with_faces_left_without_area`
  if refused is Refused(_) {
    let more = []
    for i in all {
      for g in model.without_area(i) {
        if !all.contains(g) && !more.contains(g) {
          more.push(g)
        }
      }
    }
    if !more.is_empty() && more.length() + all.length() < body.faces.length() {
      let made = Some(healed(body, [..all, ..more], stiff)) catch { _ => None }
      if made is Some(made) {
        return { ..made.whole(), added: joined, }
      }
    }
  }
  // only where the picks can't heal, not where this port can't heal them
  if grow && refused is Refused(_) {
    for rule in [Enclosed, Stranded, Lump] {
      let more = match rule {
        Enclosed => model.enclosed(all)
        Stranded =>
          if model.loses_a_boundary(all) {
            []
          } else {
            model.stranded(all)
          }
        Lump => model.lump(all)
      }
      if more.is_empty() || more.length() + all.length() >= body.faces.length() {
        continue
      }
      let made = Some(healed(body, [..all, ..more], stiff)) catch { _ => None }
      if made is Some(made) {
        return { ..made.whole(), added: [..joined, ..more], }
      }
    }
  }
  // the original closes some of these by ways not ported
  if refused is Refused(why) && why == OPEN_GAP && model.beside_round(all) {
    raise Unsupported("closing a gap beside a round face")
  }
  raise refused
}
