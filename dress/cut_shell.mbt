// New in this port, not ported: shells made as solidcore-ops/src/offset.rs ends them, by taking
// one body from another with the boolean: where an opened face is round, or walls that go
// outwards run on past the plane of an opened face.

///|
/// Whether a shell is to be made that way: an opened face is a round between smooth joins, or
/// walls that grow outwards leave an opened face smoothly.
fn Draft::needs_cutting(
  self : Draft,
  opened : Array[Int32],
  outwards : Bool,
) -> Bool raise DressError {
  for i in opened {
    let f = at(self.faces, i)
    let flat = f.surface is Plane(..)
    if flat && !outwards {
      continue
    }
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == i { b } else { a }
        if other != i && self.is_smooth(i, other, q.edge) {
          return true
        }
      }
    }
  }
  false
}

///|
/// The rounds that an opened flat face runs into smoothly, each with the faces it rolls on, its
/// radius, and whether it is a ridge's.
fn Draft::rolled_beside(
  self : Draft,
  opened : Array[Int32],
) -> Array[(Int32, Array[Int32], Double, Bool)] raise DressError {
  let out : Array[(Int32, Array[Int32], Double, Bool)] = []
  for i, f in self.faces {
    if opened.contains(i) || f.surface is Plane(..) {
      continue
    }
    let on : Array[Int32] = []
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == i { b } else { a }
        if other != i && !on.contains(other) && self.is_smooth(i, other, q.edge) {
          on.push(other)
        }
      }
    }
    if !on.iter().any(j => opened.contains(j)) {
      continue
    }
    guard on is [_, _] else {
      raise NotCovered(
        "walls outside a wall that runs smoothly into an opened face",
      )
    }
    let radius = match f.surface {
      Cylinder(radius~, ..) => radius
      _ =>
        match f.round_shape() {
          Some(Ring(minor~, ..)) => minor
          _ => raise NotCovered("walls outside a wall that is no plain round")
        }
    }
    out.push((i, on, radius, self.bulges(i)))
  }
  out
}

///|
/// The body with each face moved out by its `delta`, the rounds beside opened flat faces taken
/// off before and rolled again `turn` tighter (a ridge's) or wider (a valley's): `picked_rounds`
/// of solidcore-offset/src/offset/offset_faces.rs. And the face of this body each face is of.
fn Draft::rerolled(
  self : Draft,
  opened : Array[Int32],
  delta : Array[Double],
  turn : Double,
  reach : Double,
) -> (@brep.Brep, Array[Int32]) raise DressError {
  let rounds = self.rolled_beside(opened)
  let gone = Array::makei(self.faces.length(), i => {
    rounds.iter().any(r => r.0 == i)
  })
  let sharp = if rounds.is_empty() { self } else { self.without(gone, Map([])) }
  let moved = sharp.moved(delta, reach, i => Operand(i))
  let live = moved.faces.filter(f => !f.loops.is_empty())
  // (`without` leaves the seams of the walls it carries on as splines)
  let edges = moved.edges.map(e => {
    match e {
      { curve: Spline(points=[a, b], ..), nurbs: None, interval: (t0, t1), .. } => {
        let run = (b - a).scale(1.0 / (t1 - t0))
        let start = a - run.scale(t0)
        { ..e, curve: Line(start~, end=start + run), }
      }
      _ => e
    }
  })
  let plain = { ..moved, edges, faces: live, }.checked(v => v > 0.0)
  let mut body = plain.body
  let mut from = plain.faces.map(x => {
    guard x is Operand(i) else { raise Broken("a moved face of no origin") }
    i
  })
  let size_of = (r : (Int32, Array[Int32], Double, Bool)) => {
    if r.3 {
      r.2 - turn
    } else {
      r.2 + turn
    }
  }
  let sizes : Array[Double] = []
  for r in rounds {
    let size = size_of(r)
    guard size > 1.0e-6 else {
      raise NotCovered("a round smaller than the walls beside an opened face")
    }
    if !sizes.iter().any(x => (x - size).abs() < 1.0e-9) {
      sizes.push(size)
    }
  }
  for size in sizes {
    let now = Draft::of(body)
    let points : Array[@values.Vec3] = []
    let which : Array[(Int32, Int32)] = []
    for r in rounds {
      if (size_of(r) - size).abs() >= 1.0e-9 {
        continue
      }
      let mut found = false
      for e, edge in now.edges {
        let (a, b) = now.sides_of(e)
        let (a, b) = (at(from, a), at(from, b))
        if (a == at(r.1, 0) && b == at(r.1, 1)) ||
          (a == at(r.1, 1) && b == at(r.1, 0)) {
          points.push(edge.middle())
          which.push((e, r.0))
          found = true
        }
      }
      guard found else { raise NotCovered("a round whose edge is gone") }
    }
    let made = fillet(body, EdgePicks::at(points), size)
    let next : Array[Int32] = []
    for x in made.faces {
      match x {
        Operand(i) => next.push(at(from, i))
        Blend(edge~, ..) => {
          guard place_of(which, w => w.0 == edge) is Some(k) else {
            raise Broken("a round of another edge")
          }
          next.push(at(which, k).1)
        }
        _ =>
          raise NotCovered("rounds beside an opened face that meet in a ball")
      }
    }
    body = made.body
    from = next
  }
  (body, from)
}

///|
/// The shell of `body`, walls `out` thick outside its faces and `into` thick inside.
fn hollowed_by_cut(
  body : @brep.Brep,
  draft : Draft,
  opened : Array[Int32],
  out : Double,
  into : Double,
) -> Dressed raise DressError {
  let count = draft.faces.length()
  let opened = draft.whole_cylinders(opened)
  let rounds = opened.filter(i => !(draft.faces[i].surface is Plane(..)))
  let flats = opened.filter(i => draft.faces[i].surface is Plane(..))
  let walls = Array::makei(count, i => !opened.contains(i))
  // what the walls beside opened half rounds take out past them
  let ends : Array[(@brep.Brep, Array[FaceFrom])] = []
  let (outer, outer_from, tool, tool_from) = if out > 0.0 {
    guard rounds.is_empty() else {
      raise NotCovered("walls outside a body with a round face opened")
    }
    // the opened faces go up by twice the wall and 1 mm
    let up = 2.0 * (out + into) + 1.0
    let far = (out + into + up) * (1.0 + 3.0.sqrt())
    let (a, af) = draft.rerolled(
      opened,
      walls.map(w => if w { out } else { 0.0 }),
      out,
      far,
    )
    let (b, bf) = draft.rerolled(
      opened,
      walls.map(w => if w { -into } else { up }),
      -into,
      far,
    )
    (a, af.map(i => if at(walls, i) { Outer(i) } else { Operand(i) }), b, bf)
  } else {
    let over = into
    // without an opened round the faces beside it run on through it
    let halves = rounds.filter(i => draft.half_round(i) is Some(_))
    for i in rounds {
      if !halves.contains(i) {
        guard draft.whole_cylinders([i]).length() == 1 else {
          raise NotCovered("part of a round face opened")
        }
        draft.runs_through(i)
      }
    }
    let base = draft.without(
      Array::makei(count, i => rounds.contains(i) && !halves.contains(i)),
      Map([]),
    ) catch {
      _ => raise NotCovered("an opened round face with a sharp edge")
    }
    let shrink = Array::makei(count, i => {
      if at(walls, i) || halves.contains(i) {
        -into
      } else {
        0.0
      }
    })
    let stepped = base.sharpened(shrink).smooth_openings(flats)
    let delta = Array::makei(count, i => {
      if at(walls, i) || stepped.contains(i) || halves.contains(i) {
        -into
      } else if flats.contains(i) {
        over
      } else {
        0.0
      }
    })
    let moved = base.moved(
      delta,
      over * (1.0 + 2.0.sqrt()),
      i => Inner(i),
      tips=true,
    )
    moved.stays_apart(draft, walls, into)
    let mut cavity = moved
    for i in flats {
      if stepped.contains(i) {
        cavity = cavity.raised(i, into + over)
      }
    }
    let cavity = cavity.round_tips(base, delta)
    let live = cavity.faces.filter(f => !f.loops.is_empty())
    let made = { ..cavity, faces: live, }.checked(v => v > 0.0)
    let from = made.faces.map(x => {
      guard x is Inner(i) else { raise Broken("a cavity's face of no origin") }
      i
    })
    // each of them once, however many faces it is of
    for i in halves {
      if draft.whole_cylinders([i])[0] == i {
        ends.push(draft.run_out(i, opened, into, over))
      }
    }
    (body, Array::makei(count, i => Operand(i)), made.body, from)
  }
  let (made, from) = combined(outer, tool, Difference)
  let mut made = made
  let mut faces = from.map(o => {
    match o {
      [(0, i), ..] => at(outer_from, i)
      [(_, i), ..] => Inner(at(tool_from, i))
      [] => raise Broken("faces of no origin")
    }
  })
  for end in ends {
    let (next, from) = combined(made, end.0, Difference)
    let old = faces
    faces = from.map(o => {
      match o {
        [(0, i), ..] => at(old, i)
        [(_, i), ..] => at(end.1, i)
        [] => raise Broken("faces of no origin")
      }
    })
    made = next
  }
  // (outside, an opened face pushed up leaves off the walls that rise over it where it stops)
  guard (out > 0.0 && draft.rises_over(opened)) ||
    faces.iter().all(x => !(x is Inner(k) && opened.contains(k))) else {
    raise NotCovered("a shell that doesn't open where it should")
  }
  // (outside, a post on an opened face has a wall of its own, clear of the others)
  if out == 0.0 && @boolean.material_regions(made).length() != 1 {
    let parts = @boolean.lumps(made) catch {
      e => raise NotCovered(e.message())
    }
    guard parts is [a, b] else { raise pieces_apart }
    let ((v, _), (w, _)) = (measure(a.brep), measure(b.brep))
    guard (v - w).abs() <= 1.0e-9 * v else { raise pieces_apart }
  }
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  if !rounds.is_empty() {
    // walls thicker than the round leaves room for meet before they come out at it
    let left = Draft::reading(made)
    let about = at(left.vertices, 0).point
    for i in rounds {
      let mut area = 0.0
      let mut whole = 0.0
      let pieces = draft.whole_cylinders([i])
      for k, x in faces {
        if x is Operand(j) && pieces.contains(j) {
          area += face_measure(at(left.faces, k), left, about, false).1
        }
      }
      for j in pieces {
        whole += face_measure(at(draft.faces, j), draft, about, false).1
      }
      guard area < whole * (1.0 - 1.0e-6) else {
        raise NotCovered("walls that close behind an opened round face")
      }
    }
  }
  { body: made, faces, warning: "", }
}

///|
/// These faces, and with each opened cylinder's the other faces of that same cylinder beside it,
/// lowest first: SolidCraft's walls run out through all of it, however a seam parts it.
fn Draft::whole_cylinders(
  self : Draft,
  opened : Array[Int32],
) -> Array[Int32] raise DressError {
  let out = opened.copy()
  let mut k = 0
  while k < out.length() {
    let i = at(out, k)
    k += 1
    guard at(self.faces, i).surface is Cylinder(frame=a, radius=r) else {
      continue
    }
    let axis = a.x_axis.cross(a.y_axis)
    for l in at(self.faces, i).loops {
      for q in l {
        let (g, h) = self.sides_of(q.edge)
        let other = if g == i { h } else { g }
        if !out.contains(other) &&
          at(self.faces, other).surface is Cylinder(frame=b, radius=s) &&
          (r - s).abs() < 1.0e-9 &&
          b.x_axis.cross(b.y_axis).cross(axis).len() < 1.0e-9 &&
          (b.origin - a.origin).cross(axis).len() < 1.0e-9 * (1.0 + r) {
          out.push(other)
        }
      }
    }
  }
  out.sort()
  out
}

///|
/// A ridge's half round between two parallel walls, that ends squarely: its axis, the way off
/// it, and the faces at its two straight edges and at its two ends.
fn Draft::half_round(
  self : Draft,
  i : Int32,
) -> (
  @brep.Frame,
  Double,
  @values.Vec3,
  @values.Vec3,
  (Int32, Int32),
  (Int32, Int32),
)? raise DressError {
  let f = at(self.faces, i)
  guard f.surface is Cylinder(frame~, radius~) && self.bulges(i) else {
    return None
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let sides : Array[Int32] = []
  let ends : Array[Int32] = []
  let pieces = self.whole_cylinders([i])
  for piece in pieces {
    for l in at(self.faces, piece).loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == piece { b } else { a }
        if pieces.contains(other) {
          if other == piece {
            return None
          }
          continue
        }
        guard at(self.faces, other).surface is Plane(..) else { return None }
        let (_, n) = self.flat_face(other)
        if self.is_smooth(piece, other, q.edge) {
          guard at(self.edges, q.edge).nurbs is None else { return None }
          sides.push(other)
        } else {
          guard n.cross(axis).len() < 1.0e-9 else { return None }
          if !ends.contains(other) {
            ends.push(other)
          }
        }
      }
    }
  }
  guard sides is [a, b] && ends is [c, d] && a != b && c != d else {
    return None
  }
  let across = self.flat_face(a).1
  guard (across + self.flat_face(b).1).len() < 1.0e-9 else { return None }
  // off the walls: the side of the axis its places are on
  let mut out = across.cross(axis)
  let mut most = 0.0
  for piece in pieces {
    for l in at(self.faces, piece).loops {
      for q in l {
        let far = (at(self.edges, q.edge).middle() - frame.origin).dot(out)
        if far.abs() > most.abs() {
          most = far
        }
      }
    }
  }
  guard most.abs() > 1.0e-3 * radius else { return None }
  if most < 0.0 {
    out = -out
  }
  Some((frame, radius, out, across, (a, b), (c, d)))
}

///|
/// The block between the walls beside opened half round `i`, `into` further in, from its
/// straight edges out past it; opened faces beside it are passed by `over`.
fn Draft::run_out(
  self : Draft,
  i : Int32,
  opened : Array[Int32],
  into : Double,
  over : Double,
) -> (@brep.Brep, Array[FaceFrom]) raise DressError {
  guard self.half_round(i) is Some((frame, radius, out, across, sides, ends)) else {
    raise Broken("a half round that is none")
  }
  let far = (f : Int32, d : @values.Vec3) => {
    (self.flat_face(f).0 - frame.origin).dot(d) +
    (if opened.contains(f) { over } else { -into }) * self.flat_face(f).1.dot(d)
  }
  let axis = out.cross(across)
  let (y0, y1) = (far(sides.1, across), far(sides.0, across))
  let (z0, z1) = (far(ends.0, axis), far(ends.1, axis))
  let (z0, z1, low, high) = if z0 < z1 {
    (z0, z1, ends.0, ends.1)
  } else {
    (z1, z0, ends.1, ends.0)
  }
  guard y1 - y0 > 1.0e-6 && z1 - z0 > 1.0e-6 else {
    raise NotCovered("walls that leave no cavity")
  }
  // each wall comes out at the piece of the round it is next to: past its seam SolidCraft
  // closes the wall square to the round instead
  let pieces = self.whole_cylinders([i])
  for j in pieces {
    for l in at(self.faces, j).loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        if pieces.contains(a) && pieces.contains(b) {
          let y = (at(self.edges, q.edge).middle() - frame.origin).dot(across)
          guard (opened.contains(sides.0) || y1 > y + 1.0e-6) &&
            (opened.contains(sides.1) || y0 < y - 1.0e-6) else {
            raise NotCovered("walls that come out of a round past its seam")
          }
        }
      }
    }
  }
  let x = radius + over + into
  let block = @extrude.extrude_region(
    { origin: frame.origin, x: out, y: across, },
    {
      outer: @values.Loop2::polygon([
        v2(0.0, y0),
        v2(x, y0),
        v2(x, y1),
        v2(0.0, y1),
      ]),
      holes: [],
    },
    z0,
    z1,
  ) catch {
    Invalid(m) | Failed(m) =>
      raise NotCovered("the walls past an opened round: \{m}")
  }
  let from = block.origins.map(o => {
    match o {
      EndCap => Inner(high)
      Side(segments=[0], ..) => Inner(sides.1)
      Side(segments=[2], ..) => Inner(sides.0)
      Side(..) => step_face
      _ => Inner(low)
    }
  })
  (block.brep, from)
}

///|
/// The walls beside opened round face `i` run on through it: it is a ridge's cylinder, smoothly
/// joined to flat faces along straight edges alone.
fn Draft::runs_through(self : Draft, i : Int32) -> Unit raise DressError {
  let f = at(self.faces, i)
  guard f.surface is Cylinder(..) && self.bulges(i) else {
    raise NotCovered("an opened face that is hollow or round both ways")
  }
  for l in f.loops {
    for q in l {
      let (a, b) = self.sides_of(q.edge)
      let other = if a == i { b } else { a }
      if other != i && self.is_smooth(i, other, q.edge) {
        guard at(self.edges, q.edge).curve is (Line(..) | Spline(..)) &&
          at(self.faces, other).surface is Plane(..) else {
          raise NotCovered("an opened round face that ends in a round edge")
        }
      }
    }
  }
}
