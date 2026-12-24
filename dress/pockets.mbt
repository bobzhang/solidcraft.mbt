// New in this port, not ported: shells of a body that is one convex shape less pockets, holes and
// notches, each of them what a few sides have in common. The cavity is the shape with its sides
// moved in, less the pockets with theirs moved out, however near a pocket is to a side.

///|
/// The other side of the same plane, ball or cylinder.
fn Within::turned(self : Within) -> Within {
  match self {
    Below(o, n) => Below(o, -n)
    Ball(f, r, inside~) => Ball(f, r, inside=!inside)
    Tube(f, r, inside~, span~) => Tube(f, r, inside=!inside, span~)
  }
}

///|
/// The body's own sides, and those of each of its pockets, turned to look at the pocket.
fn Draft::less_pockets(
  self : Draft,
  margin : Double,
) -> (Array[(Within, Array[Int32])], Array[Array[(Within, Array[Int32])]])? raise DressError {
  guard self.sides_met(margin) is Some(sides) else { return None }
  // places along every edge, to tell which planes have all of the body on one side
  let spots : Array[@values.Vec3] = self.vertices.map(v => v.point)
  for e in self.edges {
    for k in 1..<8 {
      let t = e.interval.0 +
        (e.interval.1 - e.interval.0) * (k.to_double() / 8.0)
      spots.push(curve_at(e.nurbs.unwrap_or(e.curve), t).0)
    }
  }
  let outer = []
  let rest : Array[Int32] = []
  let side_of : Map[Int32, Int32] = Map([])
  for k, s in sides {
    for f in s.1 {
      side_of[f] = k
    }
    let holds = match s.0 {
      Below(o, n) => spots.iter().all(p => (p - o).dot(n) <= 1.0e-7)
      Ball(_, _, inside~) | Tube(_, _, inside~, ..) => inside
    }
    if holds {
      outer.push(s)
    } else {
      rest.push(k)
    }
  }
  guard !outer.is_empty() && !rest.is_empty() else { return None }
  // the rest in groups that hang together by edges
  let group : Map[Int32, Int32] = Map([])
  for k in rest {
    group[k] = k
  }
  let root = (k : Int32) => {
    let mut k = k
    while group.get(k) is Some(up) && up != k {
      k = up
    }
    k
  }
  for e in 0..<self.edges.length() {
    let (a, b) = self.sides_of(e)
    if side_of.get(a) is Some(a) &&
      side_of.get(b) is Some(b) &&
      group.contains(a) &&
      group.contains(b) {
      group[root(a)] = root(b)
    }
  }
  let pockets : Map[Int32, Array[(Within, Array[Int32])]] = Map([])
  for k in rest {
    let r = root(k)
    let side = (sides[k].0.turned(), sides[k].1)
    match pockets.get(r) {
      Some(p) => p.push(side)
      None => pockets[r] = [side]
    }
  }
  Some((outer, pockets.values().to_array()))
}

///|
/// The shell with its walls inside of a body that is one shape less pockets, or None where it
/// isn't one.
fn Draft::hollowed_less_pockets(
  self : Draft,
  body : @brep.Brep,
  opened : Array[Int32],
  into : Double,
) -> Dressed? raise DressError {
  let up = 2.0 * into + 1.0
  guard self.less_pockets(2.0 * up) is Some((outer, pockets)) else {
    return None
  }
  guard self.smooth_openings(opened).is_empty() else { return None }
  for i in opened {
    guard at(self.faces, i).surface is Plane(..) else { return None }
  }
  let about = at(self.vertices, 0).point
  let mut size = 1.0
  for v in self.vertices {
    size = fmax(size, (v.point - about).len())
  }
  for s in outer {
    if s.0 is (Ball(_, r, inside=true) | Tube(_, r, inside=true, ..)) {
      size = fmax(size, r)
    }
  }
  let far = 8.0 * (size + up)
  let is_open = (s : (Within, Array[Int32])) => {
    let n = s.1.filter(i => opened.contains(i)).length()
    guard n == 0 || n == s.1.length() else {
      raise NotCovered("an opened face beside another of the same surface")
    }
    n > 0
  }
  // the shape less the pockets: each face's own number, whether it is a pocket's
  let build = (
    of_outer : ((Within, Array[Int32])) -> Double raise DressError,
    of_pocket : ((Within, Array[Int32])) -> Double raise DressError,
  ) => {
    let deltas = []
    for s in outer {
      deltas.push(of_outer(s))
    }
    let (first, from) = common_to(outer, deltas, about, far, flat=true)
    let mut made = first
    let mut from = from.map(k => if k < 0 { -1 } else { at(outer, k).1[0] })
    for pocket in pockets {
      let deltas = []
      for s in pocket {
        deltas.push(of_pocket(s))
      }
      let (hole, sides) = common_to(pocket, deltas, about, far, flat=true)
      let (next, origins) = combined(made, hole, Difference)
      let old = from
      from = origins.map(o => {
        match o {
          [(0, i), ..] => at(old, i)
          [(_, i), ..] => {
            let k = at(sides, i)
            if k < 0 {
              -1
            } else {
              at(pocket, k).1[0]
            }
          }
          [] => raise Broken("faces of no origin")
        }
      })
      made = next
    }
    guard from.iter().all(k => k >= 0) else {
      raise NotCovered("walls between faces that don't close")
    }
    (made, from)
  }
  let (volume, area) = self.measure()
  let (same, _) = build(_ => 0.0, _ => 0.0)
  let (v, a) = measure(same)
  guard (v - volume).abs() <= 1.0e-9 * volume &&
    (a - area).abs() <= 1.0e-9 * area else {
    return None
  }
  let own = outer.map(s => (s.0, s.1, false))
  for pocket in pockets {
    for s in pocket {
      own.push((s.0.turned(), s.1, true))
    }
  }
  self.walls_have_room(own, opened, into)
  // an opened side of a pocket stays where it is, so that the walls beside it end on its plane
  let (tool, tool_from) = build(s => if is_open(s) { up } else { -into }, s => {
    if is_open(s) {
      0.0
    } else {
      into
    }
  })
  let (made, from) = combined(body, tool, Difference)
  // where a round hole comes out of a round face the app keeps the edges it had, or moves seams
  let mut round = false
  for e in 0..<self.edges.length() {
    let (a, b) = self.sides_of(e)
    if a != b &&
      !(at(self.faces, a).surface is Plane(..)) &&
      !(at(self.faces, b).surface is Plane(..)) {
      round = true
    }
  }
  if round {
    let (within, _) = build(s => if is_open(s) { 0.0 } else { -into }, s => {
      if is_open(s) {
        0.0
      } else {
        into
      }
    })
    let count = (b : @brep.Brep) => {
      @counts.merged(b) catch {
        e => raise NotCovered(e.message())
      }
    }
    guard count(within) == count(body) else {
      raise NotCovered("walls whose edges meet otherwise once moved")
    }
  }
  // walls round a space the body had already are a body of their own
  let made = in_pieces(made, from)
  let faces = from.map(o => {
    match o {
      [(0, i), ..] => Operand(i)
      [(_, i), ..] => {
        let i = at(tool_from, i)
        if opened.contains(i) {
          Operand(i)
        } else {
          Inner(i)
        }
      }
      [] => raise Broken("faces of no origin")
    }
  })
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  Some({ body: made, faces, warning: "", })
}

///|
/// How thick the material is between two sides that run along each other.
fn Within::wall_to(self : Within, other : Within) -> Double? {
  let axis = (f : @brep.Frame) => f.x_axis.cross(f.y_axis)
  match (self, other) {
    (Below(o, n), Below(p, m)) =>
      if n.dot(m) < -1.0 + 1.0e-9 {
        Some((o - p).dot(n))
      } else {
        None
      }
    (Below(o, n), Tube(f, r, inside=false, ..))
    | (Tube(f, r, inside=false, ..), Below(o, n)) =>
      if n.dot(axis(f)).abs() < 1.0e-9 {
        Some((o - f.origin).dot(n) - r)
      } else {
        None
      }
    (Below(o, n), Ball(f, r, inside=false))
    | (Ball(f, r, inside=false), Below(o, n)) => Some((o - f.origin).dot(n) - r)
    (Tube(f, r, inside~, ..), Tube(g, q, inside=also, ..)) => {
      let a = axis(f)
      guard a.cross(axis(g)).len() < 1.0e-9 else { return None }
      let d = g.origin - f.origin
      let far = (d - a.scale(d.dot(a))).len()
      match (inside, also) {
        (false, false) => Some(far - r - q)
        (true, false) => Some(r - far - q)
        (false, true) => Some(q - far - r)
        _ => None
      }
    }
    _ => None
  }
}

///|
/// Refuses walls that would only touch. The sides are the shape's own and those of its pockets,
/// which are marked.
fn Draft::walls_have_room(
  self : Draft,
  own : Array[(Within, Array[Int32], Bool)],
  opened : Array[Int32],
  into : Double,
  meet_only~ : Bool = false,
) -> Unit raise DressError {
  // Walls of twice the thickness exactly meet: the app refuses that at a pocket's side that runs
  // up to a face of the shape itself, and not at a floor that ends on the pocket's own sides.
  let runs_up = (side : (Within, Array[Int32], Bool)) => {
    let mut some = false
    for i in side.1 {
      for l in at(self.faces, i).loops {
        for q in l {
          let (a, b) = self.sides_of(q.edge)
          let other = if a == i { b } else { a }
          if own.iter().any(s => !s.2 && s.1.contains(other)) {
            some = true
          }
        }
      }
    }
    some
  }
  let comes_out = (
    side : (Within, Array[Int32], Bool),
    but : (Within, Array[Int32], Bool),
  ) => {
    let mut some = false
    for i in side.1 {
      for l in at(self.faces, i).loops {
        for q in l {
          let (a, b) = self.sides_of(q.edge)
          let other = if a == i { b } else { a }
          if opened.contains(other) && !but.1.contains(other) {
            some = true
          }
        }
      }
    }
    some
  }
  for i, a in own {
    for b in own[i + 1:] {
      // nor is there a wall to cut back to behind an opened face as thick as that before a
      // pocket, or thinner where the pocket comes out at another opened face
      if !meet_only && a.0.wall_to(b.0) is Some(d) && d > -1.0e-6 {
        let shown = a.1.iter().any(f => opened.contains(f)) ||
          b.1.iter().any(f => opened.contains(f))
        if shown &&
          (
            (d - into).abs() <= 1.0e-6 ||
            (d < into && ((a.2 && comes_out(a, b)) || (b.2 && comes_out(b, a))))
          ) {
          raise NotCovered("an opening without room for a wall behind it")
        }
      }
      if a.0.wall_to(b.0) is Some(d) &&
        (d - 2.0 * into).abs() <= 1.0e-6 &&
        !a.1.iter().any(f => opened.contains(f)) &&
        !b.1.iter().any(f => opened.contains(f)) &&
        ((a.2 && runs_up(a)) || (b.2 && runs_up(b))) {
        raise NotCovered("walls that would meet along a line")
      }
    }
  }
}
