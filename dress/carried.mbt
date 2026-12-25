// New in this port, not ported: blends of a block's or a rib's foot that run past a straight edge
// of the flat face it stands on. SolidCraft carries that face on, blends there, and stops the blend
// in the plane of the wall below the edge (foot_past.mbt has it for a round boss, where the ring
// can be made by itself). Here the body is made longer past that wall, blended, and cut back.
//
// SolidCraft's own app builds a round so along a chain without corners and one round all of a foot;
// with corners in it and open ends it finds no corner to build, and a chamfer it builds along one
// edge only. A round of one straight edge it sometimes builds so and sometimes with the ball held
// on the plate's edge, which of the two turning on sizes that have nothing to do with it (a plate
// of 40 one way, those of 20 and 100 the other): that one is refused here.

///|
/// An edge of a flat face that a blend runs past: its ends, the way out over it, the face's
/// outward normal, how far down the wall below goes at least, and that wall.
priv struct PastEdge {
  a : @values.Vec3
  b : @values.Vec3
  ends : (Int32, Int32)
  out : @values.Vec3
  up : @values.Vec3
  deep : Double
  below : Int32
}

///|
/// What makes the body longer past the edge, for blends of this size, or what cuts that `off` again
/// with all that is on it. `at_a`, `at_b`: whether it is to go on past the edge's ends.
fn PastEdge::block(
  self : PastEdge,
  at_a : Bool,
  at_b : Bool,
  size : Double,
  off : Bool,
) -> @brep.Brep raise DressError {
  let far = 3.0 * size
  let more = if off { 0.25 * size } else { 0.0 }
  let x = unit_of(self.b - self.a)
  let low = -(if at_a { far + more } else { more })
  let high = (self.b - self.a).len() + (if at_b { far + more } else { more })
  let out = far + more
  let down = (if off { 0.75 } else { 0.5 }) * self.deep
  let over = if off { 2.0 * size } else { 0.0 }
  let along = x.cross(self.out).dot(self.up) > 0.0
  let made = @extrude.extrude_region(
    { origin: self.a, x, y: self.out, },
    {
      outer: @values.Loop2::polygon([
        v2(low, 0.0),
        v2(high, 0.0),
        v2(high, out),
        v2(low, out),
      ]),
      holes: [],
    },
    if along {
      -down
    } else {
      -over
    },
    if along {
      over
    } else {
      down
    },
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the space past a wall: \{m}")
  }
  made.brep
}

///|
/// Whether the edges are one chain without corners, or go all the way round.
fn Draft::has_no_open_corner(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  let mut sharp = false
  let mut open = false
  for c in cuts {
    let e = at(self.edges, c.1)
    if e.ends.0 == e.ends.1 {
      continue
    }
    for v in pair_list(e.ends) {
      let others = cuts.filter(o => o.1 != c.1 && l_has(self.edges[o.1].ends, v))
      match others {
        [] => open = true
        [o] => {
          let a = unit_of(e.leaving(v))
          let b = unit_of(at(self.edges, o.1).leaving(v))
          sharp = sharp || a.dot(b) > -1.0 + 1.0e-9
        }
        _ => return false
      }
    }
  }
  !(sharp && open)
}

///|
/// Whether face `i` lies on the flat face `old` of `other`, facing the same way.
fn Draft::is_like(
  self : Draft,
  i : Int32,
  other : Draft,
  old : Int32,
) -> Bool raise DressError {
  guard at(self.faces, i).surface is Plane(..) else { return false }
  let (o, n) = self.flat_face(i)
  let (p, m) = other.flat_face(old)
  (n - m).len() < 1.0e-9 && (o - p).dot(m).abs() < 1.0e-6
}

///|
/// The corners of the faces that are the operand's face `i`.
fn Draft::corners_named(
  self : Draft,
  names : Array[FaceFrom?],
  i : Int32,
) -> Array[@values.Vec3] raise DressError {
  let out : Array[@values.Vec3] = []
  for k, n in names {
    if n == Some(Operand(i)) {
      for l in at(self.faces, k).loops {
        for q in l {
          out.push(at(self.vertices, q.start(self)).point)
        }
      }
    }
  }
  out
}

///|
/// Refuses unless the corners of the faces that aren't `beside` a blend are where they were, or
/// where they came to be `made` in between.
fn Draft::check_as_it_was(
  self : Draft,
  after : Draft,
  faces : Array[FaceFrom],
  beside : Array[Int32],
  made? : (Draft, Array[FaceFrom?]),
) -> Unit raise DressError {
  let names = faces.map(f => Some(f))
  let own : Array[FaceFrom?] = Array::makei(self.faces.length(), i => {
    Some(Operand(i))
  })
  for i in 0..<self.faces.length() {
    if beside.contains(i) {
      continue
    }
    let now = after.corners_named(names, i)
    let like = (old : Array[@values.Vec3]) => {
      now.length() == old.length() &&
      old.iter().all(p => now.iter().any(q => (p - q).len() < 1.0e-6))
    }
    guard like(self.corners_named(own, i)) ||
      (made is Some((d, n)) && like(d.corners_named(n, i))) else {
      raise NotCovered("a blend that changes what isn't beside it")
    }
  }
}

///|
/// The blend `cuts` past the edges of the one face they are all on.
fn blend_carried(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("a foot that doesn't run past an edge")
  let first = Draft::hollow(body)
  let corners = first.corners()
  let before = first.measure().0
  let mut flats : Array[Int32] = []
  let mut size = 0.0
  for k, c in cuts {
    guard first.convex(c.1) == Some(false) else { raise no() }
    let (a, b) = first.edge_faces(c.1)
    let on = [a, b].filter(f => first.faces[f].surface is Plane(..))
    flats = if k == 0 { on } else { flats.filter(f => on.contains(f)) }
    match c.2 {
      Round(r) => size = fmax(size, r)
      Flat(x, y) => {
        guard cuts.length() == 1 else { raise too_large() }
        size = fmax(size, fmax(x, y))
      }
    }
  }
  guard !flats.is_empty() && first.has_no_open_corner(cuts) else { raise no() }
  if cuts is [(_, edge, Round(_))] && at(first.edges, edge).curve is Line(..) {
    raise no()
  }
  // the places on the edges, and how near to them another is
  let along : Array[@values.Vec3] = []
  for c in cuts {
    let e = at(first.edges, c.1)
    let curve = e.nurbs.unwrap_or(e.curve)
    let steps = if e.curve is Line(..) { 1 } else { 32 }
    for k in 0..<=steps {
      let t = e.interval.0 +
        (e.interval.1 - e.interval.0) * k.to_double() / steps.to_double()
      along.push(curve_at(curve, t).0)
    }
  }
  let near = (e : DEdge) => {
    let mut low = @double.infinity
    for p in along {
      low = fmin(low, e.nearest(p))
    }
    for c in cuts {
      for v in [e.ends.0, e.ends.1] {
        low = fmin(low, first.edges[c.1].nearest(first.vertices[v].point))
      }
    }
    low
  }
  // the edges they run past, each with what makes the body longer there and what cuts it back
  let past : Array[PastEdge] = []
  for flat in flats {
    let (_, up) = first.flat_face(flat)
    for l in at(first.faces, flat).loops {
      for q in l {
        let e = at(first.edges, q.edge)
        guard !cuts
          .iter()
          .any(c => {
            let d = first.edges[c.1]
            c.1 == q.edge || l_has(d.ends, e.ends.0) || l_has(d.ends, e.ends.1)
          }) &&
          near(e) < size - 1.0e-9 else {
          continue
        }
        let (f, g) = first.edge_faces(q.edge)
        let below = if f == flat { g } else { f }
        guard e.curve is Line(..) &&
          first.convex(q.edge) == Some(true) &&
          at(first.faces, below).surface is Plane(..) else {
          // (a hole or another boss there is for others)
          continue
        }
        let (_, out) = first.flat_face(below)
        guard out.dot(up).abs() < 1.0e-9 else { raise too_large() }
        let a = at(first.vertices, e.ends.0).point
        let b = at(first.vertices, e.ends.1).point
        guard cuts
          .iter()
          .all(c => {
            let d = first.edges[c.1]
            d.nearest(a) > size || d.nearest(b) > size
          }) else {
          raise too_large()
        }
        let mut deep = size
        for l in at(first.faces, below).loops {
          for q in l {
            let h = -(at(first.vertices, q.start(first)).point - a).dot(up)
            if h > 1.0e-9 {
              deep = fmin(deep, h)
            }
          }
        }
        past.push({ a, b, ends: e.ends, out, up, deep, below, })
      }
    }
  }
  guard !past.is_empty() else { raise no() }
  let mut now = body
  let mut names : Array[FaceFrom?] = Array::makei(body.faces.length(), i => {
    Some(Operand(i))
  })
  let step = (tool : @brep.Brep, op : @boolean.Op, wall : Int32) => {
    let (next, from) = combined(now, tool, op)
    let old = names
    let own = Draft::of(next)
    names = []
    for k, o in from {
      names.push(
        match o {
          [(0, i), ..] => old.get(i).unwrap_or(None)
          // the wall again, where it is cut back to
          _ if op is Difference && own.is_like(k, first, wall) =>
            Some(Operand(wall))
          _ => None
        },
      )
    }
    now = next
  }
  let cut_off : Array[@brep.Brep] = []
  for p in past {
    // on past a corner of the face, where the blend may go past both its edges
    let shared = (v : Int32) => {
      past.iter().any(o => o.below != p.below && l_has(o.ends, v))
    }
    let (at_a, at_b) = (shared(p.ends.0), shared(p.ends.1))
    let off = p.block(at_a, at_b, size, true)
    // nothing of the body is there already
    let (rest, _) = combined(body, off, Difference)
    guard (Draft::of(rest).measure().0 - before).abs() <= 1.0e-9 * before else {
      raise too_large()
    }
    cut_off.push(off)
    step(p.block(at_a, at_b, size, false), Union, p.below)
  }
  let draft = Draft::of(now)
  let made = blend(now, cuts.map(c => (c.0, draft.edge_like(first, c.1), c.2)))
  let edges = cuts.map(c => (draft.edge_like(first, c.1), c.1))
  let old = names
  names = made.faces.map(f => {
    match f {
      Operand(i) => old.get(i).unwrap_or(None)
      Blend(edge~, pick~) =>
        match edges.iter().find_first(p => p.0 == edge) {
          Some(p) => Some(Blend(edge=p.1, pick~))
          None => Some(f)
        }
      _ => Some(f)
    }
  })
  let between = (Draft::of(made.body), names)
  now = made.body
  for k, p in past {
    step(cut_off[k], Difference, p.below)
  }
  let faces : Array[FaceFrom] = []
  for n in names {
    guard n is Some(n) else { raise no() }
    faces.push(n)
  }
  let after = Draft::of(now)
  let beside = flats.copy()
  for p in past {
    beside.push(p.below)
  }
  for c in cuts {
    let (a, b) = first.edge_faces(c.1)
    beside.push(a)
    beside.push(b)
    // and the faces at the ends of the edges
    for h in pair_list(at(first.edges, c.1).ends) {
      for k in at(corners, h) {
        beside.push(k.0)
      }
    }
  }
  first.check_as_it_was(after, faces, beside, made=between)
  after.check_joined()
  now.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: now, faces, warning, }
}
