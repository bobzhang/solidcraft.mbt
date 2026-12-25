// New in this port, not ported: blends of part of a rim, where a boss stands against another and
// the edge round the first ends at the second's wall. The original trims its blends with every
// wall they meet (solidcore-blend); here the whole rim is blended on a bare post, and that put on
// the body or taken from it.

///|
/// The cuts with the other pieces of an arc that a wall's seam cut in two: a seam is no end of an
/// edge to the original, whose blend runs on over it even where only the picked edges are blended.
fn Draft::with_pieces(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[(Int32, Int32, Cut)] raise DressError {
  let out = cuts.copy()
  let mut next = 0
  while out.get(next) is Some((pick, edge, cut)) {
    next += 1
    let e = at(self.edges, edge)
    if e.curve is Line(..) || e.ends.0 == e.ends.1 {
      continue
    }
    guard self.both_faces(edge) is Some((a, b)) else { continue }
    for v in [e.ends.0, e.ends.1] {
      let there : Array[Int32] = []
      for i, o in self.edges {
        if i != edge && (o.ends.0 == v || o.ends.1 == v) {
          there.push(i)
        }
      }
      // the seam and the piece it runs on into
      guard there is [x, y] else { continue }
      let (x, y) = if at(self.edges, x).curve is Line(..) {
        (y, x)
      } else {
        (x, y)
      }
      guard at(self.edges, x).curve is Circle(..) &&
        e.curve is Circle(..) &&
        at(self.edges, y).curve is Line(..) else {
        continue
      }
      guard self.both_faces(x) is Some((c, d)) else { continue }
      guard self.both_faces(y) is Some((f, g)) else { continue }
      let (near, far) = if a == c {
        (b, d)
      } else if b == d {
        (a, c)
      } else if a == d {
        (b, c)
      } else if b == c {
        (a, d)
      } else {
        continue
      }
      guard ((f == near && g == far) || (f == far && g == near)) &&
        self.one_cylinder(near, far) else {
        continue
      }
      if !out.iter().any(o => o.1 == x) {
        let cut = match cut {
          Flat(p, q) if a == d || b == c => Flat(q, p)
          _ => cut
        }
        out.push((pick, x, cut))
      }
    }
  }
  out
}

///|
/// The two faces of an edge, or none for one that a face runs along twice or that bounds a sheet.
fn Draft::both_faces(self : Draft, edge : Int32) -> (Int32, Int32)? {
  Some(self.edge_faces(edge)) catch {
    _ => None
  }
}

///|
/// Whether two faces lie on one cylinder.
fn Draft::one_cylinder(
  self : Draft,
  f : Int32,
  g : Int32,
) -> Bool raise DressError {
  guard at(self.faces, f).surface is Cylinder(frame=a, radius=r) &&
    at(self.faces, g).surface is Cylinder(frame=b, radius=s) else {
    return false
  }
  let axis = a.x_axis.cross(a.y_axis)
  let off = b.origin - a.origin
  (r - s).abs() < 1.0e-9 &&
  axis.cross(b.x_axis.cross(b.y_axis)).len() < 1.0e-9 &&
  (off - axis.scale(off.dot(axis))).len() < 1.0e-9
}

///|
/// An arc round a post, whole though a seam cut it in pieces.
priv struct Around {
  /// The flat face beside it, and the post's wall.
  flat : Int32
  walls : Array[Int32]
  /// The pieces and all their ends.
  edges : Array[Int32]
  vertices : Array[Int32]
  center : @values.Vec3
  /// Away from the flat face, out of the material.
  up : @values.Vec3
  radius : Double
  /// The walls it ends at.
  stops : Array[Int32]
}

///|
fn Draft::around(self : Draft, edge : Int32) -> Around raise DressError {
  let hard = () => NotCovered("part of a rim that isn't one round a post")
  let (a, b) = self.edge_faces(edge)
  let (flat, wall) = if at(self.faces, a).surface is Plane(..) {
    (a, b)
  } else {
    (b, a)
  }
  guard at(self.faces, flat).surface is Plane(..) &&
    at(self.faces, wall).surface is Cylinder(frame~, radius~) else {
    raise hard()
  }
  let (o, up) = self.flat_face(flat)
  let axis = frame.x_axis.cross(frame.y_axis)
  guard axis.cross(up).len() < 1.0e-9 else { raise hard() }
  let center = frame.origin +
    axis.scale((o - frame.origin).dot(up) / axis.dot(up))
  // all there is on the circle, which is to be one run
  let left : Array[Int32] = []
  for i, e in self.edges {
    if !(e.curve is Line(..)) &&
      self
      .edge_points(i, 4)
      .iter()
      .all(p => {
        let d = p - center
        d.dot(up).abs() < 1.0e-7 && (d.len() - radius).abs() < 1.0e-7
      }) {
      left.push(i)
    }
  }
  guard place_of(left, i => i == edge) is Some(k) else { raise hard() }
  let edges = [left.remove(k)]
  let walls = [wall]
  let ends = at(self.edges, edge).ends
  let vertices = [ends.0, ends.1]
  let tips = [ends.0, ends.1]
  while place_of(left, i => {
          let e = self.edges[i].ends
          vertices.contains(e.0) || vertices.contains(e.1)
        })
        is Some(k) {
    let i = left.remove(k)
    edges.push(i)
    let (a, b) = self.edge_faces(i)
    guard a == flat || b == flat else { raise hard() }
    let w = if a == flat { b } else { a }
    if !walls.contains(w) {
      walls.push(w)
    }
    let e = at(self.edges, i).ends
    for v in [e.0, e.1] {
      if place_of(tips, t => t == v) is Some(k) {
        ignore(tips.remove(k))
      } else {
        tips.push(v)
      }
      if !vertices.contains(v) {
        vertices.push(v)
      }
    }
  }
  guard left.is_empty() && tips.length() == 2 && tips[0] != tips[1] else {
    raise hard()
  }
  for w in walls {
    guard self.is_post(w, frame.origin, axis) else { raise hard() }
  }
  let stops : Array[Int32] = []
  for v in tips {
    let there : Array[Int32] = []
    for i, f in self.faces {
      if i != flat &&
        !walls.contains(i) &&
        f.loops
        .iter()
        .any(l => {
          l
          .iter()
          .any(q => {
            let ends = self.edges[q.edge].ends
            ends.0 == v || ends.1 == v
          })
        }) {
        there.push(i)
      }
    }
    guard there is [stop] else { raise hard() }
    stops.push(stop)
  }
  { flat, walls, edges, vertices, center, up, radius, stops, }
}

///|
/// Points along an edge, `n` steps, both ends too.
fn Draft::edge_points(
  self : Draft,
  edge : Int32,
  n : Int32,
) -> Array[@values.Vec3] raise DressError {
  let e = at(self.edges, edge)
  let curve = e.nurbs.unwrap_or(e.curve)
  Array::makei(n + 1, j => {
    let t = e.interval.0 +
      (e.interval.1 - e.interval.0) * (j.to_double() / n.to_double())
    curve_at(curve, t).0
  })
}

///|
/// Whether a cylinder's face has its material inside.
fn Draft::is_post(
  self : Draft,
  face : Int32,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> Bool raise DressError {
  let f = at(self.faces, face)
  let ((u0, u1), (v0, v1)) = f.domain
  let (p, x, y) = surface_at(
    f.nurbs.unwrap_or(f.surface),
    0.5 * (u0 + u1),
    0.5 * (v0 + v1),
  )
  let d = p - origin
  ((d - axis.scale(d.dot(axis))).dot(x.cross(y)) > 0.0) == f.forward
}

///|
/// The largest radius at the foot of a post whose round still ends at the boss beside it: what
/// that stands out past the post's own wall; and whether it may be all of that. `step`: that of the
/// sizes tried.
///
/// At that size the round's ends just meet beyond the boss. Of 57 such rounds SolidCraft's app builds
/// all with a boss under 0.36 times as wide as the post, and none with one from 0.59 times on, where
/// it takes the size below. Between them it is now one and now the other: up to 0.43 mostly the
/// first (6 of 8), and from there on it is left.
fn Draft::room_around(
  self : Draft,
  edges : Array[(Int32, Int32)],
  step : Double,
) -> (Double, Bool)? raise DressError {
  guard edges is [(_, edge), .. others] else { return None }
  let a = self.around(edge)
  guard others.iter().all(o => a.edges.contains(o.1)) &&
    self.convex(edge) is Some(false) else {
    return None
  }
  let mut room = @double.infinity
  let mut wide = 0.0
  for stop in a.stops {
    guard at(self.faces, stop).surface is Cylinder(frame~, radius~) else {
      return None
    }
    let axis = frame.x_axis.cross(frame.y_axis)
    guard axis.cross(a.up).len() < 1.0e-9 &&
      self.is_post(stop, frame.origin, axis) else {
      return None
    }
    let off = frame.origin - a.center
    let off = off - a.up.scale(off.dot(a.up))
    let left = off.len() + radius - a.radius
    if left < room {
      room = left
      wide = radius / a.radius
    }
  }
  let on_a_step = (room / step - (room / step).round()).abs() < 1.0e-6
  if on_a_step && wide > 0.43 && wide < 0.59 {
    return None
  }
  Some((room, wide <= 0.43))
}

///|
/// The blend of one edge that goes part of the way round a post, by `blend`.
fn blend_around(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  guard cuts is [cut, .. others] else { raise Broken("no edge to blend") }
  let edge = cut.1
  let a = draft.around(edge)
  // the arc's other pieces, blended alike
  let flat_first = (e : Int32) => draft.edge_faces(e).0 == a.flat
  for c in others {
    let alike = match (cut.2, c.2) {
      (Cut::Round(r), Cut::Round(s)) => r == s
      (Flat(x, y), Flat(z, w)) =>
        if flat_first(edge) == flat_first(c.1) {
          x == z && y == w
        } else {
          x == w && y == z
        }
      _ => false
    }
    guard alike && a.edges.contains(c.1) else {
      raise NotCovered("a blend round a post beside others")
    }
  }
  guard draft.convex(edge) is Some(convex) else {
    raise NotCovered("a smooth edge round a post")
  }
  // how far the blend goes over the flat face, and along the wall
  let (over, along) = match cut.2 {
    Cut::Round(r) => (r, r)
    Flat(x, y) =>
      if draft.edge_faces(edge).0 == a.flat {
        (x, y)
      } else {
        (y, x)
      }
  }
  let size = fmax(over, along)
  let post = (radius : Double, from : Double, to : Double) => {
    @primitives.make_cylinder(
      a.center + a.up.scale(from),
      a.up,
      radius,
      to - from,
    ).brep catch {
      _ => raise NotCovered("a post of this size")
    }
  }
  // where its edge on the flat face doesn't meet the walls it is to end at, there is no such blend
  let rail = if convex { a.radius - over } else { a.radius + over }
  for stop in a.stops {
    if at(draft.faces, stop).surface is Cylinder(frame~, radius~) {
      let off = frame.origin - a.center
      let off = (off - a.up.scale(off.dot(a.up))).len()
      guard rail <= (off + radius) * (1.0 + 1.0e-9) &&
        rail >= (off - radius).abs() * (1.0 - 1.0e-9) else {
        raise too_large()
      }
      // a chamfer may carry on no more than half the way to the middle between its ends (found by
      // asking the original's app, which gives the largest that fits)
      if convex && cut.2 is Flat(_) {
        let turn = (r : Double) => {
          @det.acos(
            fmin(
              fmax(
                (off * off + r * r - radius * radius) / (2.0 * off * r),
                -1.0,
              ),
              1.0,
            ),
          )
        }
        guard turn(rail) >= 0.5 * turn(a.radius) else { raise too_large() }
      }
    }
  }
  guard !convex || over < a.radius * (1.0 - 1.0e-6) else { raise too_large() }
  let bare = if convex {
    post(a.radius, -1.25 * along, 0.0)
  } else {
    let plate = post(a.radius + 1.25 * over, -0.25 * size, 0.0)
    combined(plate, post(a.radius, -0.25 * size, 1.25 * along), Union).0
  }
  let volume = (b : @brep.Brep) => Draft::reading(b).measure().0
  let whole = volume(bare)
  let (inside, _) = combined(body, bare, Intersection)
  guard (volume(inside) - whole).abs() <= 1.0e-9 * whole else {
    raise NotCovered("a blend round a post past what is beside it")
  }
  // nothing but the edges at its ends in the way
  let sign = if convex { -1.0 } else { 1.0 }
  for i, o in draft.edges {
    let (x, y) = draft.edge_faces(i)
    let known = (f : Int32) => {
      f == a.flat || a.walls.contains(f) || a.stops.contains(f)
    }
    if a.vertices.contains(o.ends.0) ||
      a.vertices.contains(o.ends.1) ||
      (known(x) && known(y)) {
      continue
    }
    for p in draft.edge_points(i, 32) {
      let d = p - a.center
      let h = d.dot(a.up)
      let r = (d - a.up.scale(h)).len()
      let x = sign * (r - a.radius) / over
      let y = sign * h / along
      if x > -1.0e-9 && y > -1.0e-9 && x + y < 1.0 + 1.0e-9 {
        raise NotCovered("a blend round a post with something in it")
      }
    }
  }
  let at_ = Draft::of(bare)
  let mut rim : Int32? = None
  for i, o in at_.edges {
    if (o.middle() - a.center).dot(a.up).abs() < 1.0e-9 &&
      ((o.middle() - a.center).len() - a.radius).abs() < 1.0e-7 &&
      o.ends.0 == o.ends.1 {
      rim = Some(i)
    }
  }
  guard rim is Some(rim) else { raise Broken("a post without its rim") }
  let size = match cut.2 {
    Cut::Round(r) => Cut::Round(r)
    Flat(_) =>
      if at(at_.faces, at_.edge_faces(rim).0).surface is Plane(..) {
        Flat(over, along)
      } else {
        Flat(along, over)
      }
  }
  let made = blend(bare, [(cut.0, rim, size)])
  let is_blend = (i : Int32) => made.faces.get(i) is Some(Blend(_))
  let names : Array[FaceFrom] = []
  let kept : Array[Int32] = []
  let solid = if convex {
    // the ring it takes, less what is the other bosses'
    let (ring, from) = combined(bare, made.body, Difference)
    let mut ring = ring
    let mut kinds = from.map(o => o.iter().any(k => k.0 == 1 && is_blend(k.1)))
    let taken : Array[(@values.Vec3, Double)] = []
    for stop in a.stops {
      guard at(draft.faces, stop).surface is Cylinder(frame~, radius~) else {
        raise NotCovered("a blend round a post up to a flat wall")
      }
      let axis = frame.x_axis.cross(frame.y_axis)
      guard axis.cross(a.up).len() < 1.0e-9 &&
        draft.is_post(stop, frame.origin, axis) else {
        raise NotCovered("a blend round a post up to a wall of another kind")
      }
      let foot = frame.origin + a.up.scale((a.center - frame.origin).dot(a.up))
      if taken
        .iter()
        .any(t => (t.0 - foot).len() < 1.0e-9 && (t.1 - radius).abs() < 1.0e-9) {
        continue
      }
      taken.push((foot, radius))
      let other = @primitives.make_cylinder(
          foot - a.up.scale(2.0 * along),
          a.up,
          radius,
          3.0 * along,
        ).brep catch {
          _ => raise NotCovered("a post of this size")
        }
      let (less, from) = combined(ring, other, Difference)
      kinds = from.map(o => o.iter().any(k => k.0 == 0 && kinds[k.1]))
      ring = less
    }
    let (solid, from) = combined(body, ring, Difference)
    for o in from {
      for k in o {
        if k.0 == 0 {
          kept.push(k.1)
        }
      }
      match o {
        [(0, i), ..] => names.push(Operand(i))
        [(1, i), ..] if at(kinds, i) => names.push(Blend(edge~, pick=cut.0))
        _ => raise too_large()
      }
    }
    solid
  } else {
    let (solid, from) = combined(body, made.body, Union)
    for o in from {
      for k in o {
        if k.0 == 0 {
          kept.push(k.1)
        }
      }
      match o {
        [(0, i), ..] => names.push(Operand(i))
        [(1, i), ..] if is_blend(i) => names.push(Blend(edge~, pick=cut.0))
        _ => raise too_large()
      }
    }
    solid
  }
  // one blend, that ends at the walls it is to end at, and all else still there
  let done = Draft::of(solid)
  for i in 0..<draft.faces.length() {
    guard kept.contains(i) else { raise too_large() }
  }
  let beside : Array[Int32] = []
  for i, f in done.faces {
    if !(at(names, i) is Blend(_)) {
      continue
    }
    for l in f.loops {
      for q in l {
        let (x, y) = done.edge_faces(q.edge)
        if at(names, if x == i { y } else { x }) is Operand(f) {
          beside.push(f)
        }
        let o = at(done.edges, q.edge)
        guard o.ends.0 != o.ends.1 else { raise too_large() }
      }
    }
  }
  guard beside.contains(a.flat) &&
    a.walls.iter().any(w => beside.contains(w)) &&
    a.stops.iter().all(w => beside.contains(w)) else {
    raise too_large()
  }
  done.check_joined()
  ignore(done.measure(facing=true))
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces: names, warning: made.warning, }
}
