// The roots of a joint: edges of the resting part with one face on the part below and the other
// rising off it, chained end to end. Ported from `crates/feature-weld/src/weld_contact.rs`.

///|
/// How far into a face from its edge's middle the face is asked for the other part under it (mm).
const STEP_IN = 0.5

///|
/// The steps a curved edge is read in along its parameter, before thinning.
const CURVE_STEPS = 24

///|
/// The farthest apart two stations may be (mm).
const MAX_GAP = 8.0

///|
/// How far a root may turn (radians) from the last station before another is laid.
const TURN = 0.17

///|
/// How far (mm) the line between two stations may miss the edge.
const DIP = 0.01

///|
/// How far a side's way at a joint may lean out of the other side's face (the sine).
const SAME_FACE = 0.1

///|
/// The angles two faces may open to at a root.
const LEAST_ANGLE = 0.17

///|
const MOST_ANGLE = 3.054

///|
/// How near a point lies on a tube's wall to be on it outright (mm).
const ON_WALL = 1.0e-3

///|
/// One root as read along its edge.
priv struct Root {
  rest : Int32
  below : Int32
  /// The face under the middle of the root, not a buried cut.
  support_face : Int32
  /// The resting part's face that rises off the part below.
  wall : Int32
  edge : Int32
  /// Points of the edge in order, each with the edge's direction there.
  at : Array[(Vec3, Vec3)]
  /// Which way a wall's normal across the direction runs up the wall.
  up : Double
  /// The edge's middle and the way out from under the seat there.
  middle : Vec3
  out : Vec3
}

///|
fn Root::reversed(self : Root) -> Root {
  let at = self.at.map(s => (s.0, -s.1))
  at.rev_in_place()
  { ..self, at, up: -self.up, }
}

///|
fn Root::ends(self : Root) -> (Vec3, Vec3) {
  (self.at[0].0, self.at[self.at.length() - 1].0)
}

///|
/// The angle between two directions.
fn turn_between(a : Vec3, b : Vec3) -> Double {
  match (a.normalized(), b.normalized()) {
    (Some(a), Some(b)) => @det.acos(clamp1(a.dot(b)))
    _ => 0.0
  }
}

///|
/// The edge's points and directions: a straight edge's a step apart, a curved one's where it has
/// turned or run on since the last; its ends always.
fn stations(curve : EdgeCurve) -> Array[(Vec3, Vec3)]? {
  let (a, b) = curve.interval
  guard curve.point(a) is Some(p) && curve.point(b) is Some(q) else {
    return None
  }
  let steps = if curve.shape is Line(_, _) {
    ((q - p).len() / MAX_GAP)
    .ceil()
    .max(1.0)
    .min(CURVE_STEPS.to_double())
    .to_int()
  } else {
    CURVE_STEPS
  }
  let read = []
  for i in 0..<=steps {
    let t = a + (b - a) * i.to_double() / steps.to_double()
    guard curve.point(t) is Some(p) && curve.tangent(t) is Some(d) else {
      return None
    }
    read.push((p, d))
  }
  let kept : Array[(Vec3, Vec3)] = []
  for i, one in read {
    let (p, t) = one
    if kept.last() is Some((q, u)) && i < steps {
      let far = (p - q).len()
      let turned = turn_between(u, t)
      if turned <= TURN &&
        far < MAX_GAP &&
        0.5 * far * @det.tan(0.25 * turned) <= DIP {
        continue
      }
    }
    kept.push((p, t))
  }
  Some(kept)
}

///|
/// The root along a contact edge; `None` for an edge inside the contact and for one that is no
/// root of a fillet. `also`: the other parts rested on.
fn root_along(
  parts : Array[Body],
  e : ContactEdge,
  also : Array[Int32],
) -> Root? {
  let (rest, below) = (parts[e.part], parts[e.on])
  guard rest.beside(e.edge) is Some((f, g)) && rest.curve(e.edge) is Some(curve) else {
    return None
  }
  let (a, b) = curve.interval
  guard curve.point(0.5 * (a + b)) is Some(mid) &&
    curve.tangent(0.5 * (a + b)) is Some(t) else {
    return None
  }
  // each face a little in from the edge: on the part below, or risen off it
  let asked = (face : Int32) => {
    match rest.inward(e.edge, face) {
      None => None
      Some(inward) => {
        let q = mid + inward.scale(STEP_IN)
        let q = rest.onto_face(face, q, STEP_IN).unwrap_or(q)
        Some((below.touches(q), inward, q))
      }
    }
  }
  guard asked(f) is Some((on_f, in_f, at_f)) &&
    asked(g) is Some((on_g, in_g, at_g)) else {
    return None
  }
  let (wall, in_seat, in_wall, at_wall, inside) = match (on_f, on_g) {
    (true, false) => (g, in_f, in_g, at_g, at_f)
    (false, true) => (f, in_g, in_f, at_f, at_g)
    _ => return None
  }
  // an edge between two parts rested on has no wall; a part across the middle of a real wall only
  // stands in the way of a length of the weld
  for o in also {
    if o != e.on &&
      o != e.part &&
      parts[o].touches(at_wall) &&
      covered_along(rest, curve, wall, in_wall, p => parts[o].touches(p)) {
      return None
    }
  }
  // at a mitre the buried cut and the exposed face are equally near: the exposed one
  let mut best : (Bool, Double, Int32, Vec3)? = None
  for face in 0..<below.boxes.length() {
    guard below.off_face(face, mid, TOUCH) is Some(d) &&
      below.normal(face, mid) is Some(n) &&
      n.dot(t).abs() <= SAME_FACE else {
      continue
    }
    let buried = below.off_face(face, inside, TOUCH) is Some(_)
    let nearer = match best {
      None => true
      Some((was, far, _, _)) => if was == buried { d < far } else { !buried }
    }
    if nearer {
      best = Some((buried, d, face, n))
    }
  }
  guard best is Some((_, _, support_face, nb)) &&
    rest.normal(wall, mid) is Some(nw) &&
    nb.cross(t).normalized() is Some(d1) &&
    nw.cross(t).normalized() is Some(d2) else {
    return None
  }
  // out from under the seat along the part below, and up the wall
  let out = if d1.dot(in_seat) < 0.0 { 1.0 } else { -1.0 }
  let up = if d2.dot(in_wall) > 0.0 { 1.0 } else { -1.0 }
  // both legs must leave the material of the other part: the inside and the outside of a mitre
  // open to the same angle
  if out * d1.dot(nw) < 0.0 || up * d2.dot(nb) < 0.0 {
    return None
  }
  let angle = @det.acos(clamp1(out * up * d1.dot(d2)))
  if !(angle >= LEAST_ANGLE && angle <= MOST_ANGLE) {
    return None
  }
  guard stations(curve) is Some(at) && at.length() >= 2 else { return None }
  Some({
    rest: e.part,
    below: e.on,
    support_face,
    wall,
    edge: e.edge,
    at,
    up,
    middle: mid,
    out: -in_seat,
  })
}

///|
/// Whether a face of a body is `covered` all along its edge, a little in from it. `inward`: the way
/// into the face at the edge's middle.
fn covered_along(
  body : Body,
  curve : EdgeCurve,
  face : Int32,
  inward : Vec3,
  covered : (Vec3) -> Bool,
) -> Bool {
  let (a, b) = curve.interval
  let way = (s : Double) => {
    let u = a + s * (b - a)
    guard curve.point(u) is Some(p) &&
      curve.tangent(u) is Some(v) &&
      body.normal(face, p) is Some(n) else {
      return None
    }
    Some((p, n.cross(v)))
  }
  guard way(0.5) is Some((_, middle)) else { return false }
  let side = if middle.dot(inward) < 0.0 { -1.0 } else { 1.0 }
  ([0.0625, 0.25, 0.75, 0.9375] : Array[Double]).all(s => {
    way(s) is Some((p, d)) &&
    d.normalized() is Some(d) &&
    body.onto_face(face, p + d.scale(side * STEP_IN), STEP_IN) is Some(q) &&
    covered(q)
  })
}

///|
/// Whether an edge lies inside a contact, with no wall for a bead on either side of it: both its
/// faces are `covered` by other parts, or it is the seam of one face.
fn inside_contact(body : Body, edge : Int32, covered : (Vec3) -> Bool) -> Bool {
  guard body.beside(edge) is Some((f, g)) && body.curve(edge) is Some(curve) else {
    return false
  }
  f == g ||
  [f, g].all(face => {
    body.inward(edge, face) is Some(inward) &&
    covered_along(body, curve, face, inward, covered)
  })
}

///|
/// Whether the bead of a root lies in a hollow of its own part: up the wall from the root the part
/// stands across from the wall, and on both sides half way there, as a tube's walls do.
fn in_own_hollow(body : Body, root : Root) -> Bool {
  let p = root.middle
  let mut t = root.at[0].1
  let mut least = @double.infinity
  for s in root.at {
    let d = (s.0 - p).len()
    if d < least {
      least = d
      t = s.1
    }
  }
  guard body.normal(root.wall, p) is Some(n) &&
    n.cross(t).normalized() is Some(d) else {
    return false
  }
  let up = d.scale(root.up)
  // up the wall by these (mm): past the end of a tube cut at a slant, whose far wall stops short
  ([1.0, 5.0, 20.0, 60.0, 120.0] : Array[Double]).any(rise => {
    body.onto_face(root.wall, p + up.scale(rise), STEP_IN) is Some(q) &&
    body.normal(root.wall, q) is Some(n) &&
    body.hit(q, n) is Some(across) &&
    body.hit(q + n.scale(0.5 * across), t) is Some(_) &&
    body.hit(q + n.scale(0.5 * across), -t) is Some(_)
  })
}

///|
/// A tube's wall: which part's, its axis and radius, and whether it is the outside.
priv struct Skin {
  owner : Int32
  origin : Vec3
  axis : Vec3
  radius : Double
  outside : Bool
}

///|
fn Skin::radial(self : Skin, p : Vec3) -> Vec3 {
  let v = p - self.origin
  v - self.axis.scale(v.dot(self.axis))
}

///|
fn Skin::encloses(self : Skin, other : Skin) -> Bool {
  self.radius > other.radius + ON_WALL &&
  self.axis.cross(other.axis).len() < 1.0e-8 &&
  self.radial(other.origin).len() <= ON_WALL
}

///|
/// Which of the roots go round the inside of a tube or a bore.
fn bores(parts : Array[Body], roots : Array[Root]) -> Array[Bool] {
  // a root whose bead lies towards the middle of its footprint (the box of every root between the
  // same two parts), in a hollow of its own part
  let hidden = roots.map(l => {
    let mut lo = l.at[0].0
    let mut hi = lo
    for m in roots {
      if m.rest == l.rest && m.below == l.below {
        for s in m.at {
          lo = lowest(lo, s.0)
          hi = highest(hi, s.0)
        }
      }
    }
    l.out.dot(l.middle - (lo + hi).scale(0.5)) < 0.0 &&
    in_own_hollow(parts[l.rest], l)
  })
  // a part rested on can see just a sliver of the inside of a tube: the two skins of one tube tell
  let skins = roots.map(l => {
    guard parts[l.rest].shape(l.wall).surf
      is Some(Cylinder(origin~, axis~, radius~, out~)) else {
      return None
    }
    let skin = { owner: l.rest, origin, axis, radius, outside: out > 0.0, }
    if (skin.radial(l.middle).len() - radius).abs() > ON_WALL {
      return None
    }
    Some(skin)
  })
  for i, skin in skins {
    guard skin is Some(skin) else { continue }
    let has = (fits : (Skin) -> Bool) => {
      skins.any(s => s is Some(s) && s.owner == skin.owner && fits(s))
    }
    if skin.outside {
      if has(s => !s.outside && skin.encloses(s)) {
        hidden[i] = false
      }
    } else if has(s => s.outside && s.encloses(skin)) {
      hidden[i] = true
    }
  }
  hidden
}

///|
fn close(a : Vec3, b : Vec3) -> Bool {
  (a - b).len() <= TOUCH
}

///|
/// The roots chained end to end, whichever parts they lie between.
fn runs(lines : Array[Root]) -> Array[Array[Root]] {
  let out = []
  let take = (i : Int32) => {
    let one = lines[i]
    let last = lines.pop().unwrap()
    if i < lines.length() {
      lines[i] = last
    }
    one
  }
  while !lines.is_empty() {
    // an edge the run goes on from at both ends before a dangling one
    let mut start = lines.length() - 1
    for i = lines.length() - 1; i >= 0; i = i - 1 {
      let (a, b) = lines[i].ends()
      let met = (p : Vec3) => {
        for j, other in lines {
          if i != j {
            let (q, r) = other.ends()
            if close(p, q) || close(p, r) {
              return true
            }
          }
        }
        false
      }
      if close(a, b) || (met(a) && met(b)) {
        start = i
        break
      }
    }
    let mut run = [take(start)]
    while true {
      let (first, last) = (run[0], run[run.length() - 1])
      let (head, tail) = (first.ends().0, last.ends().1)
      if close(head, tail) {
        break
      }
      // the same part's wall first, then the smoothest way on
      let mut best : (Bool, Double, Int32)? = None
      for i, l in lines {
        let (a, b) = l.ends()
        let incoming = last.at[last.at.length() - 1].1
        let outgoing = first.at[0].1
        let (into, from) = (l.at[0].1, l.at[l.at.length() - 1].1)
        let (owner, turn) = if close(a, tail) {
          (last.rest, incoming.dot(into))
        } else if close(b, tail) {
          (last.rest, -incoming.dot(from))
        } else if close(b, head) {
          (first.rest, outgoing.dot(from))
        } else if close(a, head) {
          (first.rest, -outgoing.dot(into))
        } else {
          continue
        }
        let own = owner == l.rest
        let better = match best {
          None => true
          Some((was, t, _)) => if was == own { turn >= t } else { own }
        }
        if better {
          best = Some((own, turn, i))
        }
      }
      guard best is Some((_, _, i)) else { break }
      let next = take(i)
      let (a, b) = next.ends()
      if close(a, tail) {
        run.push(next)
      } else if close(b, tail) {
        run.push(next.reversed())
      } else if close(b, head) {
        run = [next, ..run]
      } else {
        run = [next.reversed(), ..run]
      }
    }
    out.push(run)
  }
  out
}

///|
/// The roots along `edges` as runs; with `outside_only` without those round a bore.
fn contact_roots(
  parts : Array[Body],
  edges : Array[ContactEdge],
  outside_only : Bool,
) -> Array[Array[Root]] {
  let rested_on = edges.map(e => e.on)
  // the part under an edge's middle need not carry both its ends
  for e in edges {
    guard parts[e.part].curve(e.edge) is Some(curve) else { continue }
    let (a, b) = curve.interval
    for s in ([0.25, 0.75] : Array[Double]) {
      guard curve.point(a + s * (b - a)) is Some(q) && !parts[e.on].touches(q) else {
        continue
      }
      let mut best : (Double, Int32)? = None
      for i, body in parts {
        if i != e.part &&
          body.near(q, TOUCH) is Some((d, _)) &&
          (best is None || (best is Some(b) && d < b.0)) {
          best = Some((d, i))
        }
      }
      if best is Some((_, i)) {
        rested_on.push(i)
      }
    }
  }
  rested_on.sort()
  rested_on.dedup()
  let mut lines : Array[Root] = []
  for e in edges {
    if root_along(parts, e, rested_on) is Some(root) &&
      !lines.any(o => o.rest == root.rest && o.edge == root.edge) {
      lines.push(root)
    }
  }
  if outside_only {
    let bore = bores(parts, lines)
    let kept = []
    for i, line in lines {
      if !bore[i] {
        kept.push(line)
      }
    }
    lines = kept
  }
  runs(lines)
}

///|
/// The roots a weld along `edges` is laid on, one that two parts share once.
fn joint_roots(parts : Array[Body], edges : Array[ContactEdge]) -> Array[Root] {
  let used : Array[ContactEdge] = []
  let out = []
  let mut i = 0
  while i < edges.length() {
    let owner = edges[i].part
    let group = []
    while i < edges.length() && edges[i].part == owner {
      group.push(edges[i])
      i += 1
    }
    for run in contact_roots(parts, group, true) {
      let chosen = run.filter_map(r => {
        guard group.iter().find_first(e => e.edge == r.edge) is Some(e) else {
          return None
        }
        if used.any(u => {
            u.part == e.on &&
            u.on == owner &&
            same_trim(parts[owner], e.edge, parts[u.part], u.edge)
          }) {
          None
        } else {
          Some((r, e))
        }
      })
      for one in chosen {
        used.push(one.1)
        out.push(one.0)
      }
    }
  }
  out
}
