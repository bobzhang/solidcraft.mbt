// Surface Fillet: `round_seam`, `round_to_solid_face` and `round_to_faces` of
// crates/doc/src/eval_surface.rs, for flat faces that meet along one straight seam. By other
// means here: the original blends the sewn body with its kernel's fillet; here the two faces are
// cut back to where the round touches them and the round, a part of a cylinder, is put between.
// Not covered: several seams, seams round corners or along curves, faces that end at a slant to
// the seam, rounds larger than the faces beside them.

///|
/// Two surfaces rounded where they meet.
pub(all) struct SeamRound {
  /// The two surfaces trimmed by each other and sewn, over them (operands 0 and 1).
  sewn : Made
  /// Over `sewn` (operand 0): both cut back and sewn to the round.
  both : Made
  /// The first cut back and sewn to the round.
  first : Made
  /// The round alone.
  round : Made
  /// The faces of the second surface along the seam.
  met : Array[Int32]
}

///|
priv struct Seam {
  /// The face of the first surface and those of the second along it.
  face : Int32
  others : Array[Int32]
  edges : Array[Int32]
  from : @values.Vec3
  to : @values.Vec3
}

///|
/// The straight seam between the faces of operand 0 and those of operand 1; `None` where no
/// edge is sewn.
fn Net::straight_seam(self : Net, sewn : Made) -> Seam? raise SurfacesError {
  let second = (f : Int32) => {
    at(sewn.faces, f).origins
    .iter()
    .any(o => {
      o is (Face(operand=1, ..) | Offset(operand=1, ..) | Edge(operand=1, ..))
    })
  }
  let of_edge : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        at(of_edge, u.edge).push(i)
      }
    }
  }
  let edges = []
  let faces = []
  let others = []
  for e, fs in of_edge {
    guard fs is [f, g] && second(f) != second(g) else { continue }
    let (f, g) = if second(f) { (g, f) } else { (f, g) }
    edges.push(e)
    if !faces.contains(f) {
      faces.push(f)
    }
    if !others.contains(g) {
      others.push(g)
    }
  }
  if edges.is_empty() {
    return None
  }
  guard faces is [face] else {
    raise NotCovered("rounding a seam across several faces of a surface")
  }
  let ends = []
  for e in edges {
    guard at(self.edges, e).curve is Line(..) else {
      raise NotCovered("rounding a seam that is not straight")
    }
    let (a, b) = at(self.edges, e).ends
    ends.push(at(self.vertices, a).point)
    ends.push(at(self.vertices, b).point)
  }
  // the two ends farthest apart, everything between them on one line and without a gap
  let mut far = (at(ends, 0), at(ends, 1))
  for p in ends {
    for q in ends {
      if p.dist(q) > far.0.dist(far.1) + 1.0e-9 {
        far = (p, q)
      }
    }
  }
  let long = far.0.dist(far.1)
  let mut sum = 0.0
  for i in 0..<edges.length() {
    sum += at(ends, 2 * i).dist(at(ends, 2 * i + 1))
  }
  let way = unit_of(far.1 - far.0)
  if (sum - long).abs() > 1.0e-7 * (1.0 + long) ||
    ends.iter().any(p => (p - far.0).cross(way).len() > 1.0e-6) {
    raise NotCovered("rounding several seams, or one round a corner")
  }
  Some({ face, others, edges, from: far.0, to: far.1, })
}

///|
/// What a face is beside a seam: its plane with x along the seam from its start, its outline
/// there, and whether the face runs on past each end.
priv struct Bank {
  plane : @values.Plane
  region : @values.Region2
  past : (Bool, Bool)
}

///|
/// Which edges of the seam are the face's, and from where to where along it they run.
fn Net::span(
  self : Net,
  face : Int32,
  seam : Seam,
) -> (Array[Int32], Double, Double) raise SurfacesError {
  let along = unit_of(seam.to - seam.from)
  let own = []
  let mut lo = @double.infinity
  let mut hi = -@double.infinity
  for l in at(self.faces, face).loops {
    for u in l {
      if seam.edges.contains(u.edge) {
        own.push(u.edge)
        let (a, b) = at(self.edges, u.edge).ends
        for v in [a, b] {
          let x = (at(self.vertices, v).point - seam.from).dot(along)
          lo = fmin(lo, x)
          hi = fmax(hi, x)
        }
      }
    }
  }
  (own, lo, hi)
}

///|
/// The face seen from the seam. Raises where it isn't flat or ends at a slant to the seam, or
/// at a face that isn't one of the seam's `others`.
fn Net::bank(self : Net, face : Int32, seam : Seam) -> Bank raise SurfacesError {
  let f = at(self.faces, face)
  guard f.surface is Plane(..) else {
    raise NotCovered("rounding between surfaces that are not flat")
  }
  let along = unit_of(seam.to - seam.from)
  let n = f.facing(seam.from)
  let (own, x0, x1) = self.span(face, seam)
  let users = self.uses()
  let slack = 1.0e-6
  let place = (y : @values.Vec3) => {
    ({ origin: seam.from, x: along, y, } : @values.Plane)
  }
  // the way into the face: its seam edges have it on one side
  let mut plane = place(n.cross(along))
  let mut region = self.region_on(f, plane)
  let mut inside = false
  for e in own {
    let (a, b) = at(self.edges, e).ends
    let m = in_plane(
      plane,
      (at(self.vertices, a).point + at(self.vertices, b).point).scale(0.5),
    )
    let up = contains2(region, v2(m.x, m.y + 1.0e-4))
    let down = contains2(region, v2(m.x, m.y - 1.0e-4))
    if up == down {
      if up {
        raise NotCovered("rounding a seam in the middle of a face")
      }
      continue
    }
    if down {
      plane = place(along.cross(n))
      region = self.region_on(f, plane)
    }
    inside = true
    break
  }
  guard inside else {
    raise NotCovered("rounding beside a face narrower than its round")
  }
  // the edges that leave from the seam's ends
  let past = [false, false]
  let met = [false, false]
  for l in f.loops {
    for u in l {
      let e = at(self.edges, u.edge)
      if seam.edges.contains(u.edge) {
        continue
      }
      let a = in_plane(plane, at(self.vertices, e.ends.0).point)
      let b = in_plane(plane, at(self.vertices, e.ends.1).point)
      for k, x in [x0, x1] {
        let end = v2(x, 0.0)
        for pq in [(a, b), (b, a)] {
          if pq.0.dist2(end) > slack {
            continue
          }
          guard e.curve is Line(..) else {
            raise NotCovered("rounding beside a face with a curved side")
          }
          if users[u.edge] != 1 && !self.between(u.edge, seam.others) {
            raise NotCovered("rounding a seam that ends at another face")
          }
          met[k] = true
          let d = pq.1 - pq.0
          if d.y.abs() <= slack && (if k == 0 { d.x < 0.0 } else { d.x > 0.0 }) {
            past[k] = true
          } else if d.x.abs() > slack || d.y <= 0.0 {
            raise NotCovered(
              "rounding a seam where a face ends at a slant to it",
            )
          }
        }
      }
    }
  }
  if !(met[0] && met[1]) {
    raise NotCovered("rounding a seam that closes on itself")
  }
  { plane, region, past: (past[0], past[1]), }
}

///|
/// Whether every face at an edge is one of `faces`.
fn Net::between(self : Net, edge : Int32, faces : Array[Int32]) -> Bool {
  for i, f in self.faces {
    if f.loops.iter().any(l => l.iter().any(u => u.edge == edge)) &&
      !faces.contains(i) {
      return false
    }
  }
  true
}

///|
fn strip(x0 : Double, x1 : Double, high : Double) -> @values.Region2 {
  {
    outer: @values.Loop2::polygon([
      v2(x0, 0.0),
      v2(x1, 0.0),
      v2(x1, high),
      v2(x0, high),
    ]),
    holes: [],
  }
}

///|
/// The face without the strip `high` wide along its seam from `x0` to `x1`.
fn Bank::cut_back(
  self : Bank,
  x0 : Double,
  x1 : Double,
  high : Double,
) -> @values.Region2 raise SurfacesError {
  let s = strip(x0, x1, high)
  let slack = 1.0e-7
  let beyond = area_of(regions_of([s], [self.region], Difference, slack))
  let left = regions_of([self.region], [s], Difference, slack)
  guard left is [one] && beyond <= 1.0e-9 * (1.0 + high * (x1 - x0)) else {
    raise NotCovered("a round larger than the faces beside it")
  }
  let gone = area_of([self.region]) - area_of(left) - high * (x1 - x0)
  if gone.abs() > 1.0e-9 * (1.0 + area_of([self.region])) {
    raise Broken("a face cut back by the wrong area")
  }
  one
}

///|
/// `picks_off_the_rounds`: each pick belongs to the face of the rounded body nearest it, which
/// must be no round, and the two to different surfaces. A pick equally near a round and its own
/// face is on their edge; the original takes it for the round's there.
fn picks_off_the_round(
  both : Made,
  sewn : Made,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Unit raise SurfacesError {
  let net = Net::of(both.body, 0)
  let slack = 1.0e-7
  // how far a pick is from the first surface, the second and the round
  let far = (p : @values.Vec3) => {
    let d = [@double.infinity, @double.infinity, @double.infinity]
    for i, f in net.faces {
      let k = match at(both.faces, i).origins {
        [Face(face~, ..), ..] => {
          let second = at(sewn.faces, face).origins
            .iter()
            .any(o => o is (Face(operand=1, ..) | Offset(operand=1, ..)))
          if second {
            1
          } else {
            0
          }
        }
        _ => 2
      }
      d[k] = fmin(d[k], net.distance_to(f, p))
    }
    d
  }
  let side = (p : @values.Vec3) => {
    let d = far(p)
    if fmin(d[0], d[1]) >= d[2] - slack {
      raise Refused(
        "pick a point on each surface that is farther from the seam than the radius",
      )
    }
    if (d[0] - d[1]).abs() <= slack {
      raise NotCovered("a pick as near one surface as the other")
    }
    if d[0] < d[1] {
      0
    } else {
      1
    }
  }
  let (one, two) = (side(a), side(b))
  if one == two {
    raise Refused(
      "the body is not two surfaces and the rounds between them: the faces at the two points are joined other than through the rounds (pick a point on each surface)",
    )
  }
  if one != 0 {
    raise NotCovered("picks nearer the other surface than their own")
  }
}

///|
/// The faces of `net` but `gone`, as they are; `None` where none is left. `side`: only those of
/// this operand.
fn rest_of(
  sewn : Made,
  gone : Array[Int32],
  side : Int32?,
) -> Made? raise SurfacesError {
  let keep = (i : Int32) => {
    if gone.contains(i) {
      return None
    }
    let own = match side {
      None => true
      Some(k) =>
        sewn.faces[i].origins
        .iter()
        .any(o => o is Face(operand~, ..) && operand == k)
    }
    if own {
      Some(same_face(0, i, Kept))
    } else {
      None
    }
  }
  if !sewn.faces.mapi((i, _) => keep(i) is Some(_)).contains(true) {
    return None
  }
  Some(open_sheet(sewn.body, keep))
}

///|
/// `parts` sewn, each face with the history its part gives it.
fn sewn_parts(parts : Array[Made]) -> Made raise SurfacesError {
  if parts is [one] {
    return one
  }
  let made = stitch(parts.map(p => p.body), 0.0)
  let faces = made.faces.map(h => {
    guard h.origins is [Face(operand~, face~)] &&
      parts.get(operand) is Some(p) &&
      p.faces.get(face) is Some(own) else {
      raise Broken("a sewn face from nowhere")
    }
    own
  })
  { ..made, faces, }
}

///|
/// A body of one face, turned over unless it faces along `way` at `p`.
fn Made::facing_along(
  self : Made,
  p : @values.Vec3,
  way : @values.Vec3,
) -> Made raise SurfacesError {
  let net = Net::of(self.body, 0)
  if at(net.faces, 0).facing(p).dot(way) > 0.0 {
    return self
  }
  for f in net.faces {
    f.forward = !f.forward
  }
  { ..net.made(), faces: self.faces, notes: self.notes, }
}

///|
/// The surfaces `a` and `b` cut each other, keeping the sides the points are on, are sewn, and
/// the seam between them is rounded.
pub fn round_seam(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  radius : Double,
  extend_ : Bool,
) -> SeamRound raise SurfacesError {
  round_between(a, b, at_a, at_b, radius, extend_).0
}

///|
/// `round_seam`, and whether the first surface runs on past an end of the seam.
fn round_between(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  radius : Double,
  extend_ : Bool,
) -> (SeamRound, Bool) raise SurfacesError {
  guard radius.is_finite() && radius > 0.0 else {
    raise Refused("Surface Fillet: the radius must be positive")
  }
  if radius < 1.0e-3 {
    raise NotCovered("rounding a seam by next to nothing")
  }
  let (ta, tb) = mutual_trim(a, b, Side(at_a), Side(at_b), extend_)
  let over = (k : Int32, h : @brep.FaceHistory) => {
    let origins = h.origins.map(o => {
      match o {
        Face(face~, ..) => @brep.FaceOrigin::Face(operand=k, face~)
        o => o
      }
    })
    ({ ..h, origins, } : @brep.FaceHistory)
  }
  let raw = stitch([ta.body, tb.body], 0.0)
  let faces = raw.faces.map(h => {
    guard h.origins is [Face(operand~, face~)] else {
      raise Broken("a sewn face from nowhere")
    }
    over(operand, at((if operand == 0 { ta } else { tb }).faces, face))
  })
  let sewn : Made = { ..raw, faces, }
  let net = Net::of(sewn.body, 0)
  if net.edges.length() != sewn.body.edges.length() {
    raise Broken("edges that no face has")
  }
  guard net.straight_seam(sewn) is Some(seam) else {
    raise NotCovered("rounding surfaces that don't meet along an edge")
  }
  let long = seam.from.dist(seam.to)
  let bank = net.bank(seam.face, seam)
  // the other side: one plane, its faces next to each other along the seam
  let banks = seam.others.map(g => (g, net.bank(g, seam)))
  let inward = bank.plane.y
  let across = banks[0].1.plane.y
  for b in banks {
    if b.1.plane.y.dist(across) > 1.0e-6 {
      raise NotCovered("rounding a seam across faces that aren't level")
    }
  }
  let cos = inward.dot(across)
  if cos.abs() > 0.996 {
    raise NotCovered("rounding surfaces that are almost level")
  }
  // tan and sin of half the angle between them
  let sin_half = ((1.0 - cos) / 2.0).sqrt()
  let tan_half = ((1.0 - cos) / (1.0 + cos)).sqrt()
  let back = radius / tan_half
  let cut = bank.cut_back(0.0, long, back)
  let along = bank.plane.x
  // the round, seen along the seam: x into the first surface
  let up = along.cross(inward)
  let section : @values.Plane = { origin: seam.from, x: inward, y: up, }
  let flat = (v : @values.Vec3) => v2(v.dot(inward), v.dot(up))
  let middle = unit_of(inward + across).scale(radius / sin_half)
  let centre = flat(middle)
  let p = flat(inward.scale(back)) - centre
  let q = flat(across.scale(back)) - centre
  let start = @det.atan2(p.y, p.x)
  let sweep = @det.atan2(p.cross2(q), p.dot2(q))
  let wall = extrude_sheet(
    section,
    [[Arc(center=centre, radius~, start~, sweep~)]],
    0.0,
    long,
  )
  let named : @brep.FaceHistory = {
    origins: seam.edges.map(e => @brep.FaceOrigin::Edge(operand=0, edge=e)),
    change: Generated,
  }
  // every part faces as the sewn surfaces do there
  let faced = at(net.faces, seam.face).facing(seam.from)
  let wall = wall.facing_along(seam.from + inward.scale(back), faced)
  let round : Made = { ..wall, faces: wall.faces.map(_ => named), notes: [], }
  let trimmed = (bank : Bank, region : @values.Region2, face : Int32) => {
    let one = patch(bank.plane, region).facing_along(
      seam.from,
      at(net.faces, face).facing(seam.from),
    )
    ({ ..one, faces: [same_face(0, face, Modified)], } : Made)
  }
  let own = trimmed(bank, cut, seam.face)
  let firsts = [own]
  if rest_of(sewn, [seam.face], Some(0)) is Some(m) {
    firsts.push(m)
  }
  firsts.push(round)
  let first = sewn_parts(firsts)
  let parts = [own]
  for x in banks {
    let (g, b) = x
    let (_, x0, x1) = net.span(g, seam)
    let cut = b.cut_back(x0, x1, back)
    parts.push(trimmed(b, cut, g))
  }
  if rest_of(sewn, [seam.face, ..seam.others], None) is Some(m) {
    parts.push(m)
  }
  parts.push(round)
  let both = sewn_parts(parts)
  picks_off_the_round(both, sewn, at_a, at_b)
  let met = seam.others.map(g => {
    guard at(sewn.faces, g).origins is [Face(face~, ..)] else {
      raise Broken("a sewn face from nowhere")
    }
    face
  })
  ({ sewn, both, first, round, met, }, bank.past.0 || bank.past.1)
}

///|
/// The sheet `a` and the face of the solid `b` at `at_b`, rounded where they meet: what
/// `round_seam` makes of the face alone or, where the sheet runs on past it, of it and the
/// faces level with it that it touches. The solid is left as it was.
pub fn round_seam_on_solid(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  radius : Double,
  extend_ : Bool,
) -> SeamRound raise SurfacesError {
  guard face_on(b, at_b) is Some(face) else {
    raise NotCovered("a pick away from its body")
  }
  // its faces' numbers are the solid's
  let run = (faces : Array[Int32]) => {
    let faces = faces.copy()
    faces.sort()
    let taken = open_sheet(b, i => {
      if faces.contains(i) {
        Some(same_face(0, i, Kept))
      } else {
        None
      }
    })
    let (made, past) = round_between(a, taken.body, at_a, at_b, radius, extend_)
    let mut picked = false
    let named = made.sewn.faces.map(h => {
      guard h.origins is [Face(operand=1, face=k)] else { return h }
      let own = at(faces, k)
      ({ ..h, origins: [Face(operand=1, face=own)], } : @brep.FaceHistory)
    })
    for l in made.met {
      picked = picked || at(faces, l) == face
    }
    if !picked {
      raise NotCovered("a seam that doesn't touch the face picked")
    }
    ({ ..made, sewn: { ..made.sewn, faces: named, }, }, past)
  }
  let mut why : SurfacesError = NotCovered(
    "rounding a surface that runs on past the face it meets",
  )
  let alone = Some(run([face])) catch {
    Broken(m) => raise Broken(m)
    e => {
      why = e
      None
    }
  }
  if alone is Some((made, false)) {
    return made
  }
  // the faces level with it, one beside the other
  let net = Net::of(b, 0)
  let level = [face]
  let mut i = 0
  while i < level.length() {
    for l in at(net.faces, level[i]).loops {
      for u in l {
        for k, g in net.faces {
          if !level.contains(k) &&
            g.loops.iter().any(m => m.iter().any(w => w.edge == u.edge)) &&
            net.level_with(face, k) {
            level.push(k)
          }
        }
      }
    }
    i += 1
  }
  if level.length() == 1 {
    raise why
  }
  let (made, past) = run(level)
  // a level face counts where the surface cuts it, not where they meet along its border
  let whole = Net::of(b, 0)
  let left = Net::of(made.sewn.body, 0)
  for i, h in made.sewn.faces {
    guard h.origins is [Face(operand=1, face~)] && level.contains(face) else {
      continue
    }
    let f = at(whole.faces, face)
    guard f.surface is Plane(origin~, u_axis=x, v_axis=y) else { continue }
    let plane : @values.Plane = { origin, x, y, }
    let was = area_of([whole.region_on(f, plane)])
    let is_ = area_of([left.region_on(at(left.faces, i), plane)])
    if (was - is_).abs() <= 1.0e-9 * (1.0 + was) {
      raise NotCovered("rounding a seam along the border of a split face")
    }
  }
  if past {
    raise NotCovered("rounding a surface that runs on past the face it meets")
  }
  made
}
