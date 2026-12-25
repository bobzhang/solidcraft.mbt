// How each face of a body lies against a pull and the plane it starts from. Ported from
// `solidcore/crates/solidcore-kernel/src/query/pull_side.rs`.
//
// The range of a face's normals is read off its exact surface and its edges, where the original
// has a proved bound that may be a hair wider. Whether a flat face hangs over material is told
// at places along a line under it, not from the line's crossings.

///|
/// How close to square (as the sine of the angle) counts as along the pull or across it.
const PULL_SQUARE : Double = 1.0e-6

///|
priv struct Pull {
  origin : @values.Vec3
  direction : @values.Vec3
  /// How close a round's axis must come to the plane to lie in it.
  on_plane : Double
  size : Double
}

///|
fn Pull::height(self : Pull, p : @values.Vec3) -> Double {
  (p - self.origin).dot(self.direction)
}

///|
fn Pull::on(self : Pull, p : @values.Vec3) -> Bool {
  self.height(p).abs() <= self.on_plane
}

///|
priv enum PullLie {
  /// A plane along the pull, or a cylinder or cone about an axis along it.
  Along
  /// A plane square to the pull.
  Across
  /// A round the plane cuts through its axis or centre.
  CutThroughAxis
  /// A cylinder whose axis is square to the pull, off the plane.
  RoundAcross
  Slanted
}

///|
/// What keeps a face from pulling free.
priv enum PullCatch {
  Free
  /// A plane that faces back at the start with material between them.
  Overhang
  /// A hole or an inside round across the pull.
  Bore
  /// An outside cylinder with part of it facing straight back.
  FacesBack
}

///|
priv struct PullFacts {
  lie : PullLie
  surface : Analytic?
  /// The least and most angle between its outward normals and the pull.
  normals : (Double, Double)?
  catch_ : PullCatch
  /// The faces it is tangent to, each with whether they share an edge.
  tangent : Array[(Int32, Bool)]
  /// For a plane, the first face on the same plane.
  plane : Int32?
  mut full_round : Bool
}

///|
fn axis_along(axis : @values.Vec3, n : @values.Vec3) -> Bool {
  axis.normalized() is Some(a) && a.cross(n).len() < PULL_SQUARE
}

///|
fn axis_across(axis : @values.Vec3, n : @values.Vec3) -> Bool {
  axis.normalized() is Some(a) && a.dot(n).abs() < PULL_SQUARE
}

///|
fn Pull::lie(self : Pull, surface : Analytic?) -> PullLie {
  let n = self.direction
  match surface {
    Some(Flat(_, normal)) =>
      if axis_across(normal, n) {
        Along
      } else if axis_along(normal, n) {
        Across
      } else {
        Slanted
      }
    Some(Round(origin, axis, _)) =>
      if axis_along(axis, n) {
        Along
      } else if axis_across(axis, n) {
        if self.on(origin) {
          CutThroughAxis
        } else {
          RoundAcross
        }
      } else {
        Slanted
      }
    Some(Pointed(apex, axis, _)) =>
      if axis_along(axis, n) {
        Along
      } else if axis_across(axis, n) && self.on(apex) {
        CutThroughAxis
      } else {
        Slanted
      }
    Some(Ring(centre, axis, _, _)) =>
      if axis_across(axis, n) && self.on(centre) {
        CutThroughAxis
      } else {
        Slanted
      }
    Some(Ball(centre, _)) =>
      if self.on(centre) {
        CutThroughAxis
      } else {
        Slanted
      }
    None => Slanted
  }
}

///|
/// Whether two lengths agree within the record's tolerance for tangency.
fn lengths_agree(d : Double, r : Double) -> Bool {
  (d - r).abs() < 1.0e-7 * fmax(r.abs(), 1.0)
}

///|
/// Whether two surfaces are tangent: a cylinder and a plane along its side, a torus and the
/// cylinder or the plane its tube rounds into.
fn surfaces_touch(a : Analytic, b : Analytic) -> Bool {
  match (a, b) {
    (Round(o, axis, r), Flat(p, n)) | (Flat(p, n), Round(o, axis, r)) =>
      axis.normalized() is Some(a) &&
      n.normalized() is Some(n) &&
      n.dot(a).abs() < PULL_SQUARE &&
      lengths_agree((o - p).dot(n).abs(), r)
    (Ring(c, axis, major, minor), Round(o, ca, r))
    | (Round(o, ca, r), Ring(c, axis, major, minor)) => {
      guard axis.normalized() is Some(axis) && ca.normalized() is Some(ca) else {
        return false
      }
      let off = o - c
      ca.cross(axis).len() < PULL_SQUARE &&
      (off - axis.scale(off.dot(axis))).len() < 1.0e-7 * fmax(major, 1.0) &&
      lengths_agree((major - r).abs(), minor)
    }
    (Ring(c, axis, _, minor), Flat(p, n))
    | (Flat(p, n), Ring(c, axis, _, minor)) =>
      axis.normalized() is Some(axis) &&
      n.normalized() is Some(n) &&
      n.cross(axis).len() < PULL_SQUARE &&
      lengths_agree((p - c).dot(axis).abs(), minor)
    _ => false
  }
}

///|
/// Whether two planes are one within `tol` over the body's box.
fn planes_agree(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
  tol : Double,
  box : Box,
) -> Bool {
  guard a.1.normalized() is Some(n) && b.1.normalized() is Some(m) else {
    return false
  }
  let m = if n.dot(m) < 0.0 { -m } else { m }
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        let p = @values.vec3(x, y, z)
        if !(((p - a.0).dot(n) - (p - b.0).dot(m)).abs() <= tol) {
          return false
        }
      }
    }
  }
  true
}

///|
/// Points along each of the edges, in order.
fn rim_points(
  brep : @brep.Brep,
  edges : Array[Int32],
) -> Array[Array[@values.Vec3]] {
  let steps = 128
  edges.filter_map(e => {
    guard brep.edges.get(e) is Some(edge) else { return None }
    let (t0, t1) = edge.interval
    Some(
      Array::makei(steps + 1, k => {
        curve_point(edge, t0 + (t1 - t0) * k.to_double() / steps.to_double())
      }),
    )
  })
}

///|
/// The points of a ring's face where its normals lean most or least to `d` other than on its rim.
fn ring_turns(
  centre : @values.Vec3,
  axis : @values.Vec3,
  major : Double,
  minor : Double,
  d : @values.Vec3,
) -> Array[@values.Vec3] {
  let out = []
  match (d - axis.scale(d.dot(axis))).normalized() {
    // The normal runs along the pull, one way or the other, at a point on each side.
    Some(u) =>
      for turn in [1.0, -1.0] {
        for way in [1.0, -1.0] {
          out.push(centre + u.scale(turn * major) + d.scale(way * minor))
        }
      }
    // Along the axis: on the circles the tube turns over at.
    None => {
      guard perpendicular(axis) is Some(u) else { return out }
      let v = axis.cross(u)
      for k in 0..<16 {
        let (s, c) = @det.sin_cos(k.to_double() * @values.TAU / 16.0)
        let at = centre + (u.scale(c) + v.scale(s)).scale(major)
        out.push(at + axis.scale(minor))
        out.push(at - axis.scale(minor))
      }
    }
  }
  out
}

///|
/// The range over the face's normals of their angle to `d`; `None` for a surface it isn't read
/// from.
fn normals_from(
  brep : @brep.Brep,
  face : Int32,
  surface : Analytic?,
  outward : (@values.Vec3) -> @values.Vec3?,
  rim : Array[Array[@values.Vec3]],
  d : @values.Vec3,
) -> (Double, Double)? raise Failure {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let take = (p : @values.Vec3) => {
    if outward(p) is Some(n) {
      let angle = @det.atan2(n.cross(d).len(), n.dot(d))
      lo = fmin(lo, angle)
      hi = fmax(hi, angle)
    }
  }
  for line in rim {
    line.each(take)
  }
  let further = match surface {
    None => return None
    Some(Flat(p, _)) => {
      take(p)
      []
    }
    // The normals turn with the angle round the axis alone: most and least where the pull leans.
    Some(Round(o, axis, _)) | Some(Pointed(o, axis, _)) => {
      if (d - axis.scale(d.dot(axis))).normalized() is Some(lean) {
        let side = axis.cross(lean)
        for line in rim {
          for k in 1..<line.length() {
            let a = (line[k - 1] - o).dot(side)
            let b = (line[k] - o).dot(side)
            if (a > 0.0) != (b > 0.0) && a != b {
              take(line[k - 1] + (line[k] - line[k - 1]).scale(a / (a - b)))
            }
          }
        }
      }
      []
    }
    Some(Ball(c, r)) => [c + d.scale(r), c - d.scale(r)]
    Some(Ring(c, axis, major, minor)) => ring_turns(c, axis, major, minor, d)
  }
  for p in further {
    if face_distances(brep, p).get(face) is Some(far) && far <= 1.0e-6 {
      take(p)
    }
  }
  if lo <= hi {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// The outward normal of a face at a point of it, from its surface and which way it faces.
fn outward_of(
  surface : Analytic?,
  forward : Bool?,
  given : @values.Vec3?,
) -> (@values.Vec3) -> @values.Vec3? {
  let sense = match forward {
    Some(true) => 1.0
    Some(false) => -1.0
    None => return _ => None
  }
  p => {
    let n = match surface {
      Some(Flat(_, _)) => return given
      Some(Round(o, axis, _)) => {
        let off = p - o
        (off - axis.scale(off.dot(axis))).normalized()
      }
      Some(Pointed(apex, axis, half)) => {
        let off = p - apex
        let (s, c) = @det.sin_cos(half)
        (off - axis.scale(off.dot(axis)))
        .normalized()
        .map(radial => radial.scale(c) - axis.scale(s))
      }
      Some(Ball(c, _)) => (p - c).normalized()
      Some(Ring(c, axis, major, _)) => {
        let off = p - c
        let h = off.dot(axis)
        let out = off - axis.scale(h)
        out
        .normalized()
        .bind(radial => (out - radial.scale(major) + axis.scale(h)).normalized())
      }
      None => None
    }
    n.map(n => n.scale(sense))
  }
}

///|
/// The point of a flat face nearest `p`, a point of its plane.
fn nearest_on_flat(
  brep : @brep.Brep,
  face : Int32,
  edges : Array[Int32],
  p : @values.Vec3,
) -> @values.Vec3 raise Failure {
  if face_distances(brep, p).get(face) is Some(d) && d <= 1.0e-9 {
    return p
  }
  let mut best = @double.infinity
  let mut at = p
  for e in edges {
    guard brep.edges.get(e) is Some(edge) else { continue }
    let (t0, t1) = edge.interval
    let steps = 128
    let step = (t1 - t0) / steps.to_double()
    let far = (t : Double) => (curve_point(edge, t) - p).len()
    let mut near = 0
    let mut least = @double.infinity
    for k in 0..<=steps {
      let d = far(t0 + step * k.to_double())
      if d < least {
        least = d
        near = k
      }
    }
    let mut a = t0 + step * fmax(near.to_double() - 1.0, 0.0)
    let mut b = t0 + step * fmin(near.to_double() + 1.0, steps.to_double())
    for _ in 0..<60 {
      let c = a + (b - a) / 3.0
      let d = b - (b - a) / 3.0
      if far(c) <= far(d) {
        b = d
      } else {
        a = c
      }
    }
    let q = curve_point(edge, (a + b) * 0.5)
    if (q - p).len() < best {
      best = (q - p).len()
      at = q
    }
  }
  at
}

///|
/// Whether a flat face that looks back at the plane has material between them, straight under its
/// point nearest its plane's own.
fn Pull::overhangs(
  self : Pull,
  brep : @brep.Brep,
  face : Int32,
  edges : Array[Int32],
  plane : (@values.Vec3, @values.Vec3),
) -> Bool raise Failure {
  let p = self.direction
  // A plane's own point is where the design's origin falls on it.
  let foot = p.scale(plane.0.dot(p))
  let at = nearest_on_flat(brep, face, edges, foot)
  // Off the face's rim, under which a wall would stand.
  let within = @faces.point_inside(brep, face) catch {
    e => raise faces_failure(e, "telling what a face hangs over:")
  }
  let at = at + (within - at).scale(1.0e-3)
  let top = self.height(at)
  if top <= self.on_plane {
    return false
  }
  let step = skin_step(brep)
  let levels = Array::makei(63, k => top * (k + 1).to_double() / 64.0)
  for other in brep.faces {
    if flat_side(other.surface) is Some((q, n)) && axis_along(n, p) {
      levels.push(self.height(q) - step)
    }
  }
  let under = levels
    .filter(h => h > self.on_plane && h < top - step)
    .map(h => at - p.scale(top - h))
  if under.is_empty() {
    return false
  }
  let holds = (q : @values.Vec3) => {
    let one = [q]
    try @boolean.contains(brep, one[:]) catch {
      Ambiguous(_) => None
      e =>
        raise Failure::NotCovered(
          "telling what a face hangs over (\{e.message()})",
        )
    } noraise {
      inside => inside.get(0)
    }
  }
  // On a face the line crosses, the places just above and below it tell; along a wall none does.
  let aside = p.scale(4.0 * fmax(brep.tolerance, 2.0e-5))
  let mut unsaid = false
  for q in under {
    let said = match holds(q) {
      Some(inside) => [Some(inside)]
      None =>
        [q + aside, q - aside].filter_map(r => {
          let h = self.height(r)
          if h > self.on_plane && h < top - step {
            Some(holds(r))
          } else {
            None
          }
        })
    }
    if said.contains(Some(true)) {
      return true
    }
    unsaid = unsaid || said.is_empty() || said.contains(None)
  }
  if unsaid {
    raise NotCovered("telling what a face hangs over: it ends along a wall")
  }
  false
}

///|
/// Whether a cylinder touches two parallel planes on opposite sides of its axis, of those given.
fn is_full_round(
  surfaces : Array[Analytic?],
  k : Int32,
  planes : Array[Int32],
) -> Bool {
  guard surfaces.get(k) is Some(Some(Round(origin, _, _) as cylinder)) else {
    return false
  }
  let sides = []
  for j in planes {
    if surfaces.get(j) is Some(Some(Flat(p, n) as plane)) &&
      surfaces_touch(cylinder, plane) &&
      n.normalized() is Some(n) {
      sides.push((n, (p - origin).dot(n)))
    }
  }
  for i, one in sides {
    for other in sides[i + 1:] {
      let far = if one.0.dot(other.0) < 0.0 { -other.1 } else { other.1 }
      if one.0.cross(other.0).len() < PULL_SQUARE && one.1 * far < 0.0 {
        return true
      }
    }
  }
  false
}

///|
/// Whether a face's surface is held as a sphere's net with a pole, whether the face reaches it or
/// not: a line of its net is one point.
fn has_poles(face : @brep.Face) -> Bool {
  guard face.surface is Sphere(..) &&
    face.nurbs is Some(RationalSpline(homogeneous=net, ..)) &&
    net is [first, .., last] else {
    return false
  }
  let one_point = (line : Array[@geom.HPoint]) => {
    guard line is [p, ..] else { return false }
    line.all(q => (h_position(q) - h_position(p)).len() < 1.0e-9)
  }
  one_point(first) ||
  one_point(last) ||
  one_point(net.filter_map(row => row.get(0))) ||
  one_point(net.filter_map(row => row.last()))
}

///|
/// The facts about each face against the pull (`faces_on_side`).
fn Pull::facts(
  self : Pull,
  brep : @brep.Brep,
) -> Array[PullFacts] raise Failure {
  let p = self.direction
  let plane_tol = 1.0e-7 * fmax(self.size, 1.0)
  let box = exact_box(brep)
  let faced = BoneBody::of(brep)
  // A ring held as a blend has no bounded normals.
  let surfaces = brep.faces.map(face => {
    match face.surface {
      Blend(definition~) =>
        blend_torus(definition).map(t => Analytic::Ring(t.0, t.1, t.2, t.3))
      other => analytic_of(other)
    }
  })
  let edges = edges_of_faces(brep)
  let meets = (i : Int32, j : Int32) => edges[i].any(e => edges[j].contains(e))
  let firsts : Array[(Int32, (@values.Vec3, @values.Vec3))] = []
  let out : Array[PullFacts] = []
  for i, surface in surfaces {
    let plane = match surface {
      Some(Flat(q, n)) =>
        match firsts.search_by(g => planes_agree((q, n), g.1, plane_tol, box)) {
          Some(g) => Some(firsts[g].0)
          None => {
            firsts.push((i, (q, n)))
            Some(i)
          }
        }
      _ => None
    }
    let lie = self.lie(surface)
    let outward = outward_of(surface, faced.forward[i], faced.outward[i])
    let normals = if brep.faces[i].surface is Blend(..) ||
      has_poles(brep.faces[i]) {
      None
    } else {
      normals_from(brep, i, surface, outward, rim_points(brep, edges[i]), p)
    }
    let catch_ : PullCatch = match surface {
      Some(Flat(q, n)) =>
        if lie is Across &&
          faced.outward[i] is Some(out) &&
          out.dot(p) <= -1.0 + PULL_SQUARE &&
          self.overhangs(brep, i, edges[i], (q, n)) {
          Overhang
        } else {
          Free
        }
      Some(Round(_, axis, _)) =>
        if axis_along(axis, p) {
          Free
        } else if faced.forward[i] == Some(false) {
          Bore
        } else if axis_across(axis, p) &&
          normals is Some((_, hi)) &&
          hi >= HALF_TURN - 1.0e-7 {
          FacesBack
        } else {
          Free
        }
      _ => Free
    }
    let tangent = []
    if surface is Some(a) {
      for j, other in surfaces {
        if j != i && other is Some(b) && surfaces_touch(a, b) {
          tangent.push((j, meets(i, j)))
        }
      }
    }
    let ends = tangent.filter(t => t.1).map(t => t.0)
    let full_round = is_full_round(surfaces, i, ends)
    out.push({ lie, surface, normals, catch_, tangent, plane, full_round, })
  }
  // A round kept in pieces meets each of its ends with another piece.
  for i, facts in out {
    guard surfaces[i] is Some(Round(o, axis, r)) && !facts.full_round else {
      continue
    }
    let planes = facts.tangent.filter(t => t.1).map(t => t.0)
    let mut pieces = false
    for j, other in surfaces {
      guard j != i && other is Some(Round(o2, axis2, r2)) && meets(i, j) else {
        continue
      }
      let off = o2 - o
      if axis_along(axis2, axis) &&
        (r - r2).abs() <= plane_tol &&
        (off - axis.scale(off.dot(axis))).len() <= plane_tol {
        pieces = true
        for t in out[j].tangent {
          if t.1 {
            planes.push(t.0)
          }
        }
      }
    }
    if pieces {
      facts.full_round = is_full_round(surfaces, i, planes)
    }
  }
  out
}

///|
/// The faces in the plane the pull starts from: how many, how many look along the pull, and how
/// many against it (`faces_in_plane`).
fn Pull::faces_in_plane(
  self : Pull,
  brep : @brep.Brep,
) -> (Int32, Int32, Int32) raise Failure {
  let box = exact_box(brep)
  let faced = BoneBody::of(brep)
  let mut count = 0
  let mut ahead = 0
  let mut against = 0
  for i, face in brep.faces {
    guard flat_side(face.surface) is Some(plane) &&
      planes_agree(plane, (self.origin, self.direction), self.on_plane, box) else {
      continue
    }
    count += 1
    if faced.outward[i] is Some(n) {
      if n.dot(self.direction) > 0.0 {
        ahead += 1
      } else {
        against += 1
      }
    }
  }
  (count, ahead, against)
}
