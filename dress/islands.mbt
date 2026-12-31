// New in this port, not ported: blends beside a hole, a pocket or a boss that stands in a flat face
// they take part of. The original trims its blends with every face they meet (solidcore-blend);
// here the body is blended as it is without them, and they are cut out of it, or put on it, again.

///|
/// A hole or boss in flat faces: its faces, and the loops of other faces that are its rims.
priv struct Island {
  faces : Array[Int32]
  /// Face and loop.
  rims : Array[(Int32, Int32)]
}

///|
/// Twice the area a loop goes round in its surface's own (u, v), positive counter-clockwise.
fn turned_area(points : Array[@values.Vec2]) -> Double raise DressError {
  let mut sum = 0.0
  for i, p in points {
    let q = at(points, (i + 1) % points.length())
    sum += p.x * q.y - q.x * p.y
  }
  sum
}

///|
/// How far a place is from an edge, and from the other pieces of its arc where a wall's seam cuts
/// that: these are blended with it.
fn Draft::off_arc(
  self : Draft,
  edge : Int32,
  p : @values.Vec3,
) -> Double raise DressError {
  let e = at(self.edges, edge)
  let mut far = e.nearest(p)
  guard e.curve is Circle(frame~, radius~) && e.ends.0 != e.ends.1 else {
    return far
  }
  let own = self.edge_faces(edge)
  let ends = [e.ends.0, e.ends.1]
  let seen = [edge]
  // from piece to piece over the corners between them
  for _ in self.edges {
    let before = seen.length()
    for i, o in self.edges {
      guard !seen.contains(i) &&
        (ends.contains(o.ends.0) || ends.contains(o.ends.1)) &&
        o.curve is Circle(frame=other, radius=size) &&
        (size - radius).abs() < 1.0e-9 &&
        (other.origin - frame.origin).len() < 1.0e-9 else {
        continue
      }
      // (the wall may be in two faces there)
      let its = self.edge_faces(i) catch { _ => continue }
      if [its.0, its.1]
        .iter()
        .any(f => {
          (f == own.0 || f == own.1) && at(self.faces, f).surface is Plane(..)
        }) {
        seen.push(i)
        ends.append([o.ends.0, o.ends.1])
        far = fmin(far, o.nearest(p))
      }
    }
    if seen.length() == before {
      break
    }
  }
  far
}

///|
/// The island a loop of a flat face is the rim of, if the loop goes round a gap in the face and
/// all that hangs on it ends in such loops of flat faces. None that has a face of `supports`.
fn Draft::island(
  self : Draft,
  face : Int32,
  loop_ : Int32,
  supports : Array[Int32],
) -> Island? raise DressError {
  let is_gap = (f : Int32, l : Int32) => {
    let it = at(self.faces, f)
    it.surface is Plane(..) &&
    it.loops.length() > 1 &&
    turned_area(at(it.outlines(), l)) < 0.0
  }
  guard is_gap(face, loop_) else { return None }
  // each edge's faces and loops
  let on : Array[Array[(Int32, Int32)]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for k, l in f.loops {
      for q in l {
        at(on, q.edge).push((i, k))
      }
    }
  }
  let faces : Array[Int32] = []
  let rims = [(face, loop_)]
  let visit : Array[Int32] = []
  let across = (f : Int32, l : Array[DUse]) => {
    for q in l {
      for o in at(on, q.edge) {
        if o.0 == f || rims.contains(o) || faces.contains(o.0) {
          continue
        }
        if faces.length() > 0 && is_gap(o.0, o.1) {
          rims.push(o)
        } else {
          faces.push(o.0)
          visit.push(o.0)
        }
      }
    }
  }
  across(face, at(at(self.faces, face).loops, loop_))
  while visit.pop() is Some(f) {
    guard faces.length() <= 64 && !supports.contains(f) else { return None }
    for l in at(self.faces, f).loops {
      across(f, l)
    }
  }
  // a rim is the island's all round, and its face no part of the island
  for r in rims {
    guard !faces.contains(r.0) else { return None }
    for q in at(at(self.faces, r.0).loops, r.1) {
      guard at(on, q.edge).iter().all(o => o == r || faces.contains(o.0)) else {
        return None
      }
    }
  }
  Some({ faces, rims, })
}

///|
/// The island as a solid of its own, closed over its rims: `solid` as the boss it is, else
/// the space of a hole.
fn Draft::island_body(
  self : Draft,
  island : Island,
  solid : Bool,
) -> Draft raise DressError {
  let faces : Array[DFace] = []
  for i in island.faces {
    let f = at(self.faces, i)
    faces.push({ ..f, forward: f.forward == solid, })
  }
  for r in island.rims {
    let f = at(self.faces, r.0)
    let rim = at(f.loops, r.1)
    let back : Array[DUse] = []
    for k in 0..<rim.length() {
      let q = at(rim, rim.length() - 1 - k)
      back.push({ ..q, forward: !q.forward, })
    }
    faces.push({ ..f, loops: [back], forward: f.forward != solid, })
  }
  { ..self, faces, }
}

///|
/// A number as Rust's `{}` writes it: the shortest digits that read back, never an exponent.
fn plain_number(x : Double) -> String {
  let text = x.abs().to_string()
  let sign = if x < 0.0 { "-" } else { "" }
  guard text.find("e") is Some(at) else {
    return sign +
      (if text.has_suffix(".0") {
        text[:text.length() - 2].to_owned()
      } else {
        text
      })
  }
  let digits = StringBuilder()
  let mut whole = 0
  let mut seen = false
  for c in text[:at] {
    if c == '.' {
      seen = true
    } else {
      digits.write_char(c)
      if !seen {
        whole += 1
      }
    }
  }
  let mut power = 0
  let mut down = false
  for c in text[at + 1:] {
    if c == '-' {
      down = true
    } else if c >= '0' && c <= '9' {
      power = power * 10 + (c.to_int() - 48)
    }
  }
  let digits = digits.to_string()
  let point = whole + (if down { -power } else { power })
  sign +
  (if point <= 0 {
    "0." + "0".repeat(-point) + digits
  } else if point >= digits.length() {
    digits + "0".repeat(point - digits.length())
  } else {
    digits[:point].to_owned() + "." + digits[point:].to_owned()
  })
}

///|
/// Points along a loop, `n` steps to an edge, each edge from its start to its end.
fn Draft::loop_points(
  self : Draft,
  l : Array[DUse],
  n : Int32,
) -> Array[@values.Vec3] raise DressError {
  let points : Array[@values.Vec3] = []
  for q in l {
    let r = at(self.edges, q.edge)
    let curve = r.nurbs.unwrap_or(r.curve)
    for j in 0..<n {
      let t = r.interval.0 +
        (r.interval.1 - r.interval.0) * (j.to_double() / n.to_double())
      points.push(curve_at(curve, t).0)
    }
  }
  points
}

///|
/// What the original says of a hole or a boss its round would lose (solidcore-ops, error.rs), with
/// the middle of the rim as its band_islands.rs reads it.
fn Draft::lost_in_band(
  self : Draft,
  l : Array[DUse],
  what : String,
  style : String,
) -> DressError raise DressError {
  let mut sum = v3(0.0, 0.0, 0.0)
  let points = self.loop_points(l, 8)
  for p in points {
    sum = sum + p
  }
  let m = sum.scale(1.0 / points.length().to_double())
  let (x, y, z) = (plain_number(m.x), plain_number(m.y), plain_number(m.z))
  Refused(
    "SMLib \{style}: operation: solidcore: blend_call: the round would remove the \{what} inside its band at (\{x}, \{y}, \{z}), which it cannot keep yet: round it smaller, or make the \{what} after the round",
  )
}

///|
/// How a rim lies to the band of a blend, the strip of its face the blend takes or covers.
priv enum Reach {
  Clear
  Over
  Inside
}

///|
/// An island and how it lies to the cut beside it.
priv struct Beside {
  island : Island
  reach : Reach
  /// How deep the blend goes under the rim's face, or how high over it.
  depth : Double
  /// How far along the rim's face it reaches.
  width : Double
}

///|
/// Blends the body without the holes and bosses beside its edges, by `blend`, then cuts them out
/// of it or puts them on it again. None of an island but its walls may be reached.
///
/// Learned from the original: a round loses, and so refuses, a hole that the line across its
/// band from a rim's own vertex runs through; at an inner corner it loses a boss that stands in
/// the band whole, and at a boss's foot a hole too. A chamfer loses these without a word: such a
/// body is not made here. A hole right through at one wall's foot stays open
/// under either.
fn blend_past_islands(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  style : String,
  crossing : Bool,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  let supports : Array[Int32] = []
  let mut outer : Bool? = None
  for c in cuts {
    guard draft.convex(c.1) is Some(convex) &&
      (outer is None || outer == Some(convex)) else {
      raise NotCovered("inner and outer edges beside a hole or a boss")
    }
    outer = Some(convex)
    let (a, b) = draft.edge_faces(c.1)
    supports.push(a)
    supports.push(b)
  }
  let convex = outer is Some(true)
  let near : Array[(Island, Int32)] = []
  // the other loops of their faces within two and a half times a blend's size
  let mut crowd : Int32 = 0
  for j, c in cuts {
    let size = match c.2 {
      Cut::Round(r) => r
      Flat(a, b) => fmax(a, b)
    }
    let (a, b) = draft.edge_faces(c.1)
    for f in [a, b] {
      for k, l in at(draft.faces, f).loops {
        if near.iter().any(i => i.0.rims.contains((f, k))) {
          continue
        }
        let mut far = @double.infinity
        for p in draft.loop_points(l, 16) {
          far = fmin(far, draft.off_arc(c.1, p))
        }
        if far < 1.8 * size && !l.iter().any(q => q.edge == c.1) {
          crowd += 1
        }
        if far < 2.0 * size && draft.island(f, k, supports) is Some(island) {
          near.push((island, j))
        }
      }
    }
  }
  guard !near.is_empty() && near.length() <= 32 else {
    raise NotCovered("no hole or boss beside the edges")
  }
  // the body without them
  let gone : Array[Int32] = []
  let open : Array[(Int32, Int32)] = []
  for i in near {
    gone.append(i.0.faces)
    open.append(i.0.rims)
  }
  let faces : Array[DFace] = []
  for i, f in draft.faces {
    if !gone.contains(i) {
      let loops : Array[Array[DUse]] = []
      for k, l in f.loops {
        if !open.contains((i, k)) {
          loops.push(l)
        }
      }
      faces.push({ ..f, loops, })
    }
  }
  let whole = { ..draft, faces, }
  let (v, _) = whole.measure()
  let plain = whole.checked(x => (x - v).abs() <= 1.0e-12 * v.abs())
  let now = Draft::of(plain.body)
  let here : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    let middle = at(draft.edges, c.1).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if e.nearest(middle) < 1.0e-9 {
        guard found is None else { raise NotCovered("two edges in one place") }
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise Broken("a blend without its edge") }
    here.push((c.0, edge, c.2))
  }
  let made = blend(plain.body, here)
  let mut names : Array[FaceFrom] = []
  for f in made.faces {
    names.push(
      match f {
        Operand(i) => at(plain.faces, i)
        Blend(edge~, pick~) => {
          guard place_of(here, h => h.1 == edge) is Some(k) else {
            raise Broken("a blend without its edge")
          }
          Blend(edge=at(cuts, k).1, pick~)
        }
        Corner(_) => raise NotCovered("a corner beside a hole or a boss")
        _ => raise Broken("a face of no origin")
      },
    )
  }
  let blended = Draft::of(made.body)
  let islands : Array[Beside] = []
  let mut lost : DressError? = None
  for i in near {
    let it = draft.lies_beside(blended, names, i.0, cuts, i.1, convex, style) catch {
      Refused(_) as e if !convex => {
        lost = Some(e)
        continue
      }
      e => raise e
    }
    guard crossing || !(it.reach is Over) else { raise NotCovered(CROSSED) }
    islands.push(it)
  }
  if lost is Some(e) {
    // beside another that the blend ends within the original keeps it, another way
    raise if islands.iter().any(i => i.reach is Over) {
      NotCovered("a hole or a boss inside a blend that ends within another")
    } else {
      e
    }
  }
  if convex &&
    draft.refused_within(body, cuts, islands, style, crossing, blend)
    is Some(why) {
    raise why
  }
  let straight = cuts.iter().all(c => at(draft.edges, c.1).curve is Line(..))
  // a whole rim with one hole or boss near it. (Of two posts of which the round ends within one,
  // the app left some of the rim as it was with the other up to 1.7 radii off, and in none of 149
  // designs from 1.8 on; with one alone in none of 72, all round the rim.)
  let one_on_a_rim = islands.iter().filter(i => !(i.reach is Clear)).count() ==
    1 &&
    crowd < 2 &&
    cuts.length() == 1 &&
    cuts
    .iter()
    .all(c => {
      let e = at(draft.edges, c.1)
      e.ends.0 == e.ends.1
    })
  let mut warning = made.warning
  let mut hanging : Array[Bool] = islands.map(_ => false)
  if convex && cuts.iter().any(c => c.2 is Flat(_, _)) {
    hanging = draft.hang_over(cuts, islands)
  }
  let mut solid = made.body
  for n, i in islands {
    let island = i.island
    let boss = draft.island_body(island, true)
    let (v, _) = boss.measure()
    let is_boss = v > 0.0
    let mut hangs = false
    if is_boss && convex && i.reach is Over {
      if cuts.iter().any(c => c.2 is Flat(_, _)) {
        hangs = at(hanging, n)
      } else if !straight {
        // else the original leaves some of the edge between them, or beyond the one, as it was
        // (and beside a straight part of a chain it does as beside a straight edge)
        if !(one_on_a_rim || draft.beside_straight(cuts, islands)) {
          guard crowd <= islands.length() &&
            draft.posts_apart(cuts, islands) is Some(far) else {
            raise NotCovered("a round of a curved edge that ends within a boss")
          }
          if far > 2.001 && !warning.contains(WHOLE_RIM) {
            warning = if warning == "" {
              WHOLE_RIM
            } else {
              warning + " " + WHOLE_RIM
            }
          }
        }
      }
    }
    let sole = draft
      .island_body(island, is_boss)
      .checked(x => (x - v.abs()).abs() <= 1.0e-12 * v.abs())
    // carried on to where the blend has left material, or through what it has put there
    let tool = if is_boss == convex && !(i.reach is Clear) && !hangs {
      guard !is_boss || island.rims.length() == 1 else {
        raise NotCovered("a boss between two faces")
      }
      let own = Draft::of(sole.body)
      let delta : Array[Double] = []
      let mut area = 0.0
      for k, f in own.faces {
        let is_foot = at(sole.faces, k) == Operand(at(island.rims, 0).0)
        delta.push(if is_foot { i.depth } else { 0.0 })
        if is_foot {
          area = face_measure(f, own, v3(0.0, 0.0, 0.0), false).1
        }
      }
      let due = v.abs() + area * i.depth
      // (the gap at a hair's corner, within the tolerance, counts by how far off the body is)
      let slack = if own.has_a_hair() { 1.0e-4 } else { 1.0e-9 }
      let long = own
        .moved(delta, i.depth, k => sole.faces.get(k).unwrap_or(Operand(k)))
        .checked(x => (x - due).abs() <= slack * due)
      // which is all inside the body as it was, or all outside
      let (inside, _) = combined(plain.body, long.body, Intersection)
      let (x, _) = Draft::reading(inside).measure()
      let own = if is_boss { area * i.depth } else { v.abs() }
      guard (x - own).abs() <= slack * due else {
        raise NotCovered("a hole or a boss that would run into the body")
      }
      long
    } else {
      sole
    }
    let (next, from) = combined(
      solid,
      tool.body,
      if is_boss {
        Union
      } else {
        Difference
      },
    )
    let after : Array[FaceFrom] = []
    for o in from {
      match o {
        [(0, k), ..] => after.push(at(names, k))
        [(1, k), ..] => {
          let name = at(tool.faces, k)
          // (what hangs over the cut shows the face it stood on, from below)
          guard name is Operand(f) &&
            (island.faces.contains(f) || (hangs && f == at(island.rims, 0).0)) else {
            raise NotCovered("a hole's mouth left over")
          }
          after.push(name)
        }
        _ => raise Broken("a face of no origin")
      }
    }
    solid = next
    names = after
  }
  let done = Draft::of(solid)
  done.check_joined()
  ignore(done.measure(facing=true))
  // all of the islands but their walls' ends is where it was
  for i in islands {
    let rim : Array[Int32] = []
    for r in i.island.rims {
      for q in at(at(draft.faces, r.0).loops, r.1) {
        rim.push(q.start(draft))
        rim.push(q.end(draft))
      }
    }
    for f in i.island.faces {
      guard names.contains(Operand(f)) else {
        raise NotCovered("a hole or a boss lost in a blend")
      }
      for l in at(draft.faces, f).loops {
        for q in l {
          let e = at(draft.edges, q.edge)
          if rim.contains(e.ends.0) || rim.contains(e.ends.1) {
            continue
          }
          for p in draft.loop_points([q], 8) {
            let mut near = @double.infinity
            for o in done.edges {
              near = fmin(near, o.nearest(p))
            }
            guard near < 1.0e-6 else {
              raise NotCovered("a hole or a boss lost in a blend")
            }
          }
        }
      }
    }
  }
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces: names, warning, }
}

///|
/// Whether of a chain's rounds just one straight one ends within a boss: with nothing else near,
/// the curved ones only have to miss that; else nothing may be within two and a half times their
/// size.
fn Draft::beside_straight(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  islands : Array[Beside],
) -> Bool raise DressError {
  let mut over = 0
  let mut width = 0.0
  for i in islands {
    width = fmax(width, i.width)
    if i.reach is Over {
      over += 1
    }
  }
  let mut size = 0.0
  let faces : Array[Int32] = []
  for c in cuts {
    size = fmax(
      size,
      match c.2 {
        Cut::Round(r) => r
        Flat(a, b) => fmax(a, b)
      },
    )
    let (a, b) = self.edge_faces(c.1)
    for f in [a, b] {
      if !faces.contains(f) {
        faces.push(f)
      }
    }
  }
  let mut others = 0
  let mut from_arcs = @double.infinity
  for f in faces {
    for l in at(self.faces, f).loops {
      if l.iter().any(q => cuts.iter().any(c => c.1 == q.edge)) {
        continue
      }
      let mut near = @double.infinity
      for p in self.loop_points(l, 16) {
        for c in cuts {
          let e = at(self.edges, c.1)
          let d = e.nearest(p)
          near = fmin(near, d)
          if !(e.curve is Line(..)) {
            from_arcs = fmin(from_arcs, d)
          }
        }
      }
      if near < 2.5 * size {
        others += 1
      }
    }
  }
  over == 1 &&
  from_arcs > (if others < 2 { 1.001 * fmax(size, width) } else { 2.5 * size })
}

///|
/// How the original ends a chamfer within a boss that stands alone beside the edge.
priv enum Under {
  /// Cut straight through, with the rest of the boss hanging over it: one of which the chamfer ends
  /// within a flat side, and any beside a curved edge but the next one.
  Hangs
  /// Carried down, by its round wall alone, beside a curved edge.
  Down
  /// Carried down: a round one beside a straight edge. Whether its wall, as it was made, went deep
  /// enough into the body for the chamfer to end on it, where that is known.
  Stops(Bool?)
  /// Refused, beside a straight edge: one with both kinds of wall of which it reaches the round one
  /// alone.
  TooNear
}

///|
const WHOLE_RIM : String = "SolidCraft may round only one of the gaps between these posts; this port rounds the whole rim."

///|
/// How far apart the two posts beside the cut that are farthest from each other are, in radii of
/// its round, where the cut is one whole circle and all beside it are posts at least a tenth of that
/// apart: then its round is at each as if that stood alone.
///
/// SolidCraft's app goes all the way round such a rim where the posts are up to 2 radii apart, as
/// asked of it from 0.1 on. Farther apart (from 2.5 on) it rounds one of the gaps between them and
/// leaves the rest of the rim as it was, without a word and wherever the rim was picked. What a
/// round takes off can't depend on the angle between two posts, and doesn't here.
fn Draft::posts_apart(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  islands : Array[Beside],
) -> Double? raise DressError {
  guard cuts is [(_, edge, Round(r))] else { return None }
  let e = at(self.edges, edge)
  guard e.curve is Circle(..) && e.ends.0 == e.ends.1 else { return None }
  let feet : Array[Array[@values.Vec3]] = []
  for i in islands {
    guard i.island.rims is [(face, rim)] &&
      self.island_body(i.island, true).measure().0 > 0.0 else {
      return None
    }
    feet.push(self.loop_points(at(at(self.faces, face).loops, rim), 32))
  }
  let mut far = 0.0
  for i, a in feet {
    for j in 0..<i {
      let mut near = @double.infinity
      for p in a {
        for q in at(feet, j) {
          near = fmin(near, (p - q).len())
        }
      }
      if near < 0.099 * r {
        return None
      }
      far = fmax(far, near / r)
    }
  }
  Some(far)
}

///|
/// Which of the bosses that a chamfer ends within hang over it; the others are carried down. The
/// original ends its chamfer on a round boss's wall as far as the wall's own surface goes, which
/// is as deep as the boss was sunk into the body before they were joined, and leaves one with
/// flat sides hanging. Where one round wall is too short for that, it builds the chamfer another
/// way, which carries all of them down. (Asked of SolidCraft's app with two and three bosses of
/// each kind.)
fn Draft::hang_over(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  islands : Array[Beside],
) -> Array[Bool] raise DressError {
  let ways : Array[Under?] = []
  let mut inside = false
  for i in islands {
    let (v, _) = self.island_body(i.island, true).measure()
    ways.push(
      match i.reach {
        Over if v > 0.0 => Some(self.under_boss(cuts, i))
        r => {
          inside = inside || (v > 0.0 && r is Inside)
          None
        }
      },
    )
  }
  let two_kinds = () => {
    NotCovered("a chamfer that ends within bosses of two kinds")
  }
  let over = ways.filter(w => w is Some(_)).length()
  let any = (way : (Under) -> Bool) => {
    ways.iter().any(w => w is Some(w) && way(w))
  }
  let hangs = any(w => w is Hangs)
  let short = any(w => w is Stops(Some(false)))
  let unlike = any(w => w is Down) || (any(w => w is TooNear) && inside)
  if (over > 1 && unlike) || (hangs && !short && any(w => w is Stops(None))) {
    raise two_kinds()
  }
  // one that hangs beside one that the chamfer takes the whole foot of is refused too
  if any(w => w is TooNear) || (hangs && !short && inside) {
    raise self.bosses_too_near(cuts, islands).unwrap_or(two_kinds())
  }
  ways.map(w => w is Some(Hangs) && !short)
}

///|
fn Draft::under_boss(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  beside : Beside,
) -> Under raise DressError {
  let unknown = () => {
    NotCovered("a chamfer that ends within a boss of several walls")
  }
  let { island, width, depth, .. } = beside
  let (face, rim) = at(island.rims, 0)
  let mut flat = false
  let mut bent = false
  let mut reached = false
  let mut crossed = false
  let mut close = false
  for q in at(at(self.faces, face).loops, rim) {
    let e = at(self.edges, q.edge)
    match e.curve {
      Line(..) => {
        flat = true
        for c in cuts {
          let a = self.off_arc(c.1, at(self.vertices, e.ends.0).point)
          let b = self.off_arc(c.1, at(self.vertices, e.ends.1).point)
          let slack = 1.0e-3 * width
          guard (a - width).abs() > slack && (b - width).abs() > slack else {
            close = true
            continue
          }
          reached = reached || fmin(a, b) < width
          crossed = crossed || (a < width) != (b < width)
        }
      }
      _ => bent = true
    }
  }
  guard island.rims.length() == 1 && !(flat && bent && close) else {
    raise unknown()
  }
  let straight = cuts
    .iter()
    .all(c => self.edges.get(c.1) is Some({ curve: Line(..), .. }))
  if flat && bent && !reached {
    if straight {
      return TooNear
    }
    // of its rim's corners there can only be the round wall's seam within the band: with it the
    // boss hangs over the chamfer, without it it is carried down
    let mut seam = false
    for q in at(at(self.faces, face).loops, rim) {
      let v = at(self.vertices, q.start(self)).point
      for c in cuts {
        let d = self.off_arc(c.1, v) - width
        guard d.abs() > 1.0e-3 * width else { raise unknown() }
        seam = seam || d < 0.0
      }
    }
    return if seam { Hangs } else { Down }
  }
  if crossed || (flat && !bent) || !straight {
    Hangs
  } else {
    Stops(self.long_enough(cuts, face, rim, width, depth))
  }
}

///|
/// Whether the surface of a round boss's wall, whatever of it is the face, goes as deep as a
/// chamfer beside a straight edge that ends on it.
fn Draft::long_enough(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  face : Int32,
  rim : Int32,
  width : Double,
  depth : Double,
) -> Bool? raise DressError {
  let own = at(at(self.faces, face).loops, rim)
  guard own
    .iter()
    .all(q => self.edges.get(q.edge) is Some({ curve: Circle(..), .. })) else {
    return None
  }
  let mut deep = 0.0
  for q in own {
    guard at(self.edges, q.edge).curve is Circle(frame~, radius~) else {
      return None
    }
    for c in cuts {
      let near = at(self.edges, c.1).nearest(frame.origin) - radius
      deep = fmax(deep, depth * (width - near) / width)
    }
  }
  guard self.sunk(face, rim) is Some(sunk) && (deep - sunk).abs() > 1.0e-6 else {
    return None
  }
  Some(deep < sunk)
}

///|
/// How deep below the flat face `face` the surfaces of the walls round its loop `rim` go, whatever
/// of them is the faces: as deep as the boss was sunk into the body before they were joined.
fn Draft::sunk(
  self : Draft,
  face : Int32,
  rim : Int32,
) -> Double? raise DressError {
  let (o, n) = self.flat_face(face)
  let mut low = 0.0
  for q in at(at(self.faces, face).loops, rim) {
    for i, f in self.faces {
      guard i != face &&
        f.loops.iter().any(l => l.iter().any(u => u.edge == q.edge)) else {
        continue
      }
      guard f.nurbs is Some(RationalSpline(homogeneous~, ..)) else {
        return None
      }
      let mut own = 0.0
      for row in homogeneous {
        for p in row {
          own = fmin(own, (p.xyz().scale(1.0 / p.w) - o).dot(n))
        }
      }
      low = if low == 0.0 { own } else { fmax(low, own) }
    }
  }
  Some(-low)
}

///|
/// The original's refusal of a chamfer of a straight edge that ends within the round part of a
/// boss which has flat sides too, or within a flat side of one boss and past all of another: with
/// the largest that builds. `None` where that is not known.
fn Draft::bosses_too_near(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  islands : Array[Beside],
) -> DressError? raise DressError {
  guard cuts is [(_, edge, Flat(a, b))] && a == b else { return None }
  let edge = at(self.edges, edge)
  guard edge.curve is Line(start~, end~) else { return None }
  let along = unit_of(end - start)
  // of each boss: where it begins and ends, its flat sides, and whether it has round ones
  let bosses = []
  for i in islands {
    let (face, rim) = at(i.island.rims, 0)
    let mut near = @double.infinity
    let mut far = 0.0
    let flats : Array[Double] = []
    let mut bent = false
    for q in at(at(self.faces, face).loops, rim) {
      let e = at(self.edges, q.edge)
      let x = edge.nearest(at(self.vertices, e.ends.0).point)
      let y = edge.nearest(at(self.vertices, e.ends.1).point)
      near = fmin(near, fmin(x, y))
      far = fmax(far, fmax(x, y))
      match e.curve {
        Line(..) => flats.push(fmin(x, y))
        Circle(frame~, radius~) => {
          bent = true
          let out = start - frame.origin
          let out = unit_of(out - along.scale(out.dot(along))).scale(radius)
          for p in [frame.origin + out, frame.origin - out] {
            if e.nearest(p) < 1.0e-9 {
              near = fmin(near, edge.nearest(p))
              far = fmax(far, edge.nearest(p))
            }
          }
        }
        _ => return None
      }
    }
    bosses.push((near, far, flats, bent))
  }
  let fits = (d : Double) => {
    let mut hangs = false
    let mut inside = false
    for b in bosses {
      let (near, far, flats, bent) = b
      if d <= near + 1.0e-9 {
        continue
      }
      if d >= far {
        inside = true
      } else if !flats.is_empty() {
        if bent && flats.iter().all(x => x >= d) {
          return false
        }
        hangs = true
      }
    }
    !(hangs && inside)
  }
  guard !fits(a) &&
    largest_that_fits(a, None, d => if fits(d) { Ok(()) } else { Err(None) })
    is Some((largest, _)) else {
    return None
  }
  Some(
    Refused(
      "the chamfer is larger than the faces beside its edges allow; the largest distance that fits is \{trimmed_mm(largest)} mm",
    ),
  )
}

///|
/// How an island lies to the blend beside it, on the body `blended` without it; refused
/// where the original loses it.
fn Draft::lies_beside(
  self : Draft,
  blended : Draft,
  names : Array[FaceFrom],
  island : Island,
  cuts : Array[(Int32, Int32, Cut)],
  cut : Int32,
  convex : Bool,
  style : String,
) -> Beside raise DressError {
  let c = at(cuts, cut)
  let edge = at(self.edges, c.1)
  let (face, loop_) = at(island.rims, 0)
  let rim = at(at(self.faces, face).loops, loop_)
  let (o, n) = self.flat_face(face)
  // the blend's faces, how far their edge with the rim's face is from the picked one, and
  // how deep they go
  let mut width = 0.0
  let mut depth = 0.0
  let on_face : Array[Int32] = []
  for i, f in blended.faces {
    if at(names, i) == Operand(face) {
      for l in f.loops {
        for q in l {
          on_face.push(q.edge)
        }
      }
    }
  }
  for i, f in blended.faces {
    if at(names, i) is Blend(edge=e, ..) && e == c.1 {
      for l in f.loops {
        for q in l {
          for p in blended.loop_points([q], 16) {
            depth = fmax(depth, (p - o).dot(n).abs())
          }
          if on_face.contains(q.edge) {
            width = fmax(
              width,
              self.off_arc(c.1, at(blended.edges, q.edge).middle()),
            )
          }
        }
      }
    }
  }
  guard width > 0.0 && depth > 0.0 else {
    raise NotCovered(
      "a blend that leaves nothing of the face with a hole or a boss",
    )
  }
  let points = self.loop_points(rim, 64)
  let mut near = @double.infinity
  let mut far = 0.0
  for p in points {
    let d = self.off_arc(c.1, p)
    near = fmin(near, d)
    far = fmax(far, d)
  }
  let slack = 1.0e-3 * width
  let reach = if near >= width + slack {
    Clear
  } else if far <= width - slack {
    Inside
  } else if near < width - slack && far > width + slack {
    Over
  } else {
    raise NotCovered("a hole or a boss that ends where a blend does")
  }
  let round = c.2 is Cut::Round(_)
  let (v, _) = self.island_body(island, true).measure()
  let what = if v > 0.0 { "boss" } else { "hole" }
  let whole_rim = edge.ends.0 == edge.ends.1
  if convex && whole_rim && !(reach is Clear) {
    // the line across the band from the rim's vertex
    let start = at(self.vertices, edge.ends.0).point
    let (_, along) = curve_at(edge.nurbs.unwrap_or(edge.curve), edge.interval.0)
    let along = unit_of(along)
    let mut least = @double.infinity
    let mut most = -@double.infinity
    let slack = 1.0e-3 * width
    // (what is on that line beyond the band, or at the rim's far side, isn't across it)
    let mut across = false
    for i, p in points {
      let q = at(points, (i + 1) % points.length())
      let (x, y) = ((p - start).dot(along), (q - start).dot(along))
      if (x <= slack && y >= -slack) || (y <= slack && x >= -slack) {
        let part = if x == y { 0.0 } else { fmax(0.0, fmin(1.0, x / (x - y))) }
        let there = p + (q - p).scale(part)
        across = across || (there - start).len() <= 1.1 * width
      }
    }
    for p in points {
      if across && (p - start).len() <= 1.1 * (width + (far - near)) {
        let x = (p - start).dot(along)
        least = fmin(least, x)
        most = fmax(most, x)
      }
    }
    if least < slack && most > -slack {
      guard least < -slack &&
        most > slack &&
        round &&
        v < 0.0 &&
        reach is Inside else {
        raise NotCovered("a hole or a boss across the seam of a rim's blend")
      }
      // (the app builds one of which the line only cuts a corner off, 0.03 of the width deep)
      guard fmin(-least, most) > 0.1 * width else {
        raise NotCovered("a hole beside the seam of a rim's blend")
      }
      raise self.lost_in_band(rim, what, style)
    }
  }
  if !convex && reach is Inside {
    if round && (whole_rim || v > 0.0) {
      raise self.lost_in_band(rim, what, style)
    }
    // (a chamfer at one wall's foot leaves a hole that goes through open; it fills a blind one and
    // loses a boss without a word, and at two walls the original refuses)
    guard round ||
      (
        v < 0.0 &&
        !whole_rim &&
        cuts.length() == 1 &&
        edge.curve is Line(..) &&
        island.rims.length() == 2
      ) else {
      raise NotCovered("a hole or a boss a chamfer covers")
    }
  }
  { island, reach, depth, width, }
}

///|
const CROSSED : String = "a blend past a face's far edge that ends within a hole or a boss"

///|
/// `blend`; where that is too large, the first of `past` that will do on the body without the
/// holes and bosses beside the edges. Each says whether it may end within one of those: a round
/// that runs over a face may not, and where it was to stop at that face's edge the original
/// then has it roll past.
fn blend_or_past(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  style : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
  past : Array[
    (Bool, (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError),
  ],
  around~ : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError = blend,
  last? : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let cuts = Draft::hollow(body).with_pieces(cuts)
  let blend = (b, c) => {
    blend(b, c) catch {
      e if e.is_a_corner() =>
        blend_past_sides(b, c, blend) catch {
          _ => raise e
        }
      e => raise e
    }
  }
  blend(body, cuts) catch {
    Refused(why) => raise Refused(why)
    e =>
      // part of a rim, that ends at another boss
      blend_around(body, cuts, around) catch {
        _ if last is Some(last) => {
          let ends = (b, c) => {
            last(b, c) catch {
              _ => blend_around(b, c, last)
            }
          }
          ends(body, cuts) catch {
            _ =>
              if e.is_too_large() || e.is_hidden() {
                past_or(e, body, cuts, style, past)
              } else {
                raise e
              }
          }
        }
        _ =>
          if e.is_too_large() || e.is_hidden() {
            past_or(e, body, cuts, style, past)
          } else {
            raise e
          }
      }
  }
}

///|
/// The first of `past` that will do, or the reason `e` of what came before.
fn past_or(
  e : DressError,
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  style : String,
  past : Array[
    (Bool, (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError),
  ],
) -> Dressed raise DressError {
  for i, p in past {
    return blend_past_islands(body, cuts, style, p.0, p.1) catch {
      Refused(why) if why.contains("inside its band at") ||
        ends_within(why) ||
        why.contains("; the largest distance that fits is ") =>
        raise Refused(why)
      NotCovered(why) if why.contains(CROSSED) => continue
      _ => if i == 0 { continue } else { raise e }
    }
  }
  raise e
}

///|
/// Blends the picked edges, past the holes and bosses beside them where it takes that.
fn blend_all(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  styled~ : Bool = false,
  curvature~ : Bool = false,
  rounds~ : Array[Int32] = [],
  chained~ : Bool = false,
  carried~ : Bool = false,
) -> Dressed raise DressError {
  if !styled && !curvature {
    let refusal = pins_beside_ribs(body, cuts) catch { _ => None }
    if refusal is Some(why) {
      raise Refused(why)
    }
  }
  let style = if curvature {
    "G2 fillet"
  } else if styled {
    "chord fillet"
  } else {
    "fillet"
  }
  let past : Array[
    (Bool, (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError),
  ] = [
    (
      true,
      (b, c) => {
        blend_these(b, c, warning, keep_edges, styled=true, curvature~) catch {
          e if !styled && (e.is_too_large() || e.is_a_corner()) =>
            blend_to_ends(b, c, warning, islands=Some(body)) catch {
              _ => raise e
            }
          e => raise e
        }
      },
    ),
  ]
  // beside a hole or a boss the original makes no chamfer that runs over its faces
  if !styled && cuts.iter().all(c => c.2 is Round(_)) {
    past.push(
      (false, (b, c) => blend_these(b, c, warning, keep_edges, curvature~)),
    )
    if keep_edges {
      let rolled = "Couldn't keep the edge here, so the round rolls past it."
      let said = if warning == "" { rolled } else { warning + " " + rolled }
      past.push((false, (b, c) => blend_these(b, c, said, false, curvature~)))
    }
  }
  let before = (b, c) => {
    blend_these(b, c, warning, keep_edges, styled~, curvature~) catch {
      // (a chamfer's plane cuts the rounds made before as it does the flat faces)
      NotCovered(why) as e if !styled &&
        why.contains(FOUR_FACES) &&
        c.iter().all(c => c.2 is Flat(_, _)) =>
        blend_swallowing(b, c, warning, keep_edges, past=c.length() > 1) catch {
          _ => raise e
        }
      NotCovered(why) as e if !styled && why.contains(FOUR_FACES) =>
        blend_in_turn(b, c, warning, rounds, (b, c) => {
          blend_these(b, c, warning, keep_edges)
        }) catch {
          _ =>
            blend_swallowing(b, c, warning, keep_edges, past=c.length() > 1) catch {
              _ =>
                blend_running_on(b, c, warning, rounds, chained) catch {
                  _ => raise e
                }
            }
        }
      e => raise e
    }
  }
  let before = (b, c) => {
    before(b, c) catch {
      Refused(why) if past_the_seam(why) => raise Refused(why)
      NotCovered(why) as e if !styled && why.contains(UNLIKE) =>
        blend_odd_first(b, c, warning, before) catch {
          _ => raise e
        }
      e if !styled && (e.is_at_a_valley() || e.is_too_large()) =>
        blend_valley(b, c, warning, before) catch {
          _ => raise e
        }
      NotCovered(why) as e if !styled && why.contains(FOUR_FACES) =>
        blend_in_layer(b, c, warning, before) catch {
          _ => blend_sewn_layers(b, c, warning, before) catch { _ => raise e }
        }
      e => raise e
    }
  }
  let blend = (b, c) => {
    before(b, c) catch {
      Refused(why) if past_the_seam(why) => raise Refused(why)
      e if !styled && e.is_too_large() && !stops_short(b, c) => raise e
      e if !styled && (e.is_too_large() || e.is_hidden() || e.is_a_corner()) =>
        blend_to_walls(b, c, warning) catch {
          _ =>
            blend_to_ends(b, c, warning) catch {
              Refused(why) => raise Refused(why)
              _ =>
                blend_seam_away(b, c, warning, before, further=false) catch {
                  _ => raise e
                }
            }
        }
      // (an end that is laid wrong round a wall's seam may be built by what the blend takes off)
      Broken(why) | NotCovered(why) as e if !styled &&
        (
          why.contains(CURVED_CORNER) ||
          why.contains(BESIDE_CURVED) ||
          why.contains("a loop open in its face's parameters")
        ) =>
        blend_to_ends(b, c, warning) catch {
          _ => blend_each_taken(b, c, warning, before) catch { _ => raise e }
        }
      e => raise e
    }
  }
  let blend = (b, c) => {
    blend(b, c) catch {
      Refused(why) => raise Refused(why)
      e if !styled =>
        blend_rim_past(b, c, warning) catch {
          _ if e.is_a_corner() || e.is_too_large() =>
            blend_rim_seamless(b, c, warning) catch {
              _ if c.iter().all(c => c.2 is Round(_)) =>
                blend_sewn_layers(b, c, warning, before) catch {
                  _ => raise e
                }
              _ => raise e
            }
          _ if c.iter().all(c => c.2 is Round(_)) =>
            blend_sewn_layers(b, c, warning, before) catch {
              _ => raise e
            }
          _ => raise e
        }
      e => raise e
    }
  }
  // with the seams of more walls than one elsewhere, after all else
  let seams = (b, c) => {
    blend(b, c) catch {
      Refused(why) => raise Refused(why)
      e if !styled &&
        (
          e.is_too_large() ||
          e.is_hidden() ||
          e.is_a_corner() ||
          e.is_a_short_arc()
        ) =>
        blend_seam_away(b, c, warning, before) catch {
          _ =>
            blend_seam_away(b, c, warning, before, ends_first=true) catch {
              _ => raise e
            }
        }
      e => raise e
    }
  }
  let carried_down = (e : DressError) => {
    guard !carried && e.is_too_large() else { raise e }
    blend_carried(body, cuts, warning, (b, c) => {
      blend_all(b, c, warning, keep_edges, rounds~, chained~, carried=true)
    }) catch {
      _ => raise e
    }
  }
  let under_ribs = (e : DressError) => {
    guard cuts.iter().all(c => c.2 is Flat(_, _)) &&
      (e.is_too_large() || e.is_a_corner()) else {
      return carried_down(e)
    }
    blend_under_ribs(body, cuts, warning, (b, c) => {
      blend_all(b, c, warning, keep_edges, rounds~, chained~, carried~)
    }) catch {
      Refused(why) => raise Refused(why)
      _ => carried_down(e)
    }
  }
  let made = blend_or_past(body, cuts, style, blend, past, last=seams) catch {
    Refused(why) => raise Refused(why)
    e if !styled &&
      !curvature &&
      cuts.length() > 1 &&
      (e.is_too_large() || e.is_a_corner()) =>
      blend_chain_to_walls(body, cuts, warning, (b, c) => {
        blend_all(b, c, warning, keep_edges, rounds~, chained~, carried~)
      }) catch {
        _ => under_ribs(e)
      }
    e if !styled && !curvature => under_ribs(e)
    e => raise e
  }
  if curvature {
    return rings_apart(body, cuts, made)
  }
  if styled {
    return made
  }
  let made = by_each_edge(body, cuts, made) catch { _ => made }
  let made = without_strips(made) catch { _ => made }
  rounds_apart(body, cuts, made) catch {
    _ => made
  }
}
