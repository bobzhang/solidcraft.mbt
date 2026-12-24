// New in this port, not ported: a round over a sliver of a face beside its edge. Where the round
// takes the whole of a three-sided face the original's marching solver goes on along the wall
// behind it; here that wall, and the flat one on the sliver's other side, are first carried on
// until they meet the flat face along the edge, the sliver gone, and the round is made on that.
// What the two bodies differ by lies where the round takes everything away, which is checked.
// The app leaves the blend in two there, parted where the ball's centre passes the plane square
// to the sliver's edge at the end it shares with the next one.

///|
/// A three-sided face beside a picked edge.
priv struct Sliver {
  face : Int32
  /// The flat face the picked edges lie on, the wall behind, and the flat one at the other side.
  flat : Int32
  wall : Int32
  next : Int32
  /// The picked edges: the sliver's own, and the wall's.
  own : Int32
  onward : Int32
  /// The edge of the two walls behind the sliver, and the one of the flat face and `next`.
  seam : Int32
  side : Int32
  /// The corners: of both picked edges, of the walls, and the third.
  a : Int32
  b : Int32
  c : Int32
}

///|
fn Draft::edges_at(self : Draft, v : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  for f in self.faces {
    for l in f.loops {
      for q in l {
        if self.edges.get(q.edge) is Some(e) &&
          (e.ends.0 == v || e.ends.1 == v) &&
          !out.contains(q.edge) {
          out.push(q.edge)
        }
      }
    }
  }
  out
}

///|
/// The sliver beside one of the picked edges, where there is one.
fn Draft::sliver(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
) -> Sliver? raise DressError {
  for i, f in self.faces {
    guard f.loops is [[p, q, r]] else { continue }
    let picked = [p, q, r].filter(u => run.iter().any(c => c.1 == u.edge))
    guard picked is [own] else { continue }
    let (one, two) = self.edge_faces(own.edge)
    let flat = if one == i { two } else { one }
    guard at(self.faces, flat).surface is Plane(..) else { continue }
    let ends = at(self.edges, own.edge).ends
    // the picked edge that goes on from it
    for turn in [(ends.0, ends.1), (ends.1, ends.0)] {
      let (a, c) = turn
      guard run
        .iter()
        .find_first(o => {
          o.1 != own.edge &&
          self.edges.get(o.1) is Some(e) &&
          (e.ends.0 == a || e.ends.1 == a)
        })
        is Some((_, onward, _)) else {
        continue
      }
      let across = [p.edge, q.edge, r.edge].filter(e => e != own.edge)
      let at_a = across.filter(e => {
        self.edges.get(e) is Some(e) && (e.ends.0 == a || e.ends.1 == a)
      })
      guard at_a is [crease] else { continue }
      guard across.iter().find_first(e => e != crease) is Some(last) else {
        continue
      }
      let other = (edge : Int32) => {
        let (f, g) = self.edge_faces(edge)
        if f == i {
          g
        } else {
          f
        }
      }
      let (wall, next) = (other(crease), other(last))
      let b = {
        let (x, y) = at(self.edges, crease).ends
        if x == a {
          y
        } else {
          x
        }
      }
      let (f, g) = self.edge_faces(onward)
      guard at(self.faces, next).surface is Plane(..) &&
        ((f == flat && g == wall) || (f == wall && g == flat)) &&
        wall != next &&
        next != flat else {
        continue
      }
      let third = (v : Int32, known : Array[Int32]) => {
        let all = self.edges_at(v)
        guard all.length() == 3 else { return None }
        all.iter().find_first(e => !known.contains(e))
      }
      guard self.edges_at(a).length() == 3 &&
        third(b, [crease, last]) is Some(seam) &&
        third(c, [own.edge, last]) is Some(side) else {
        continue
      }
      return Some({
        face: i,
        flat,
        wall,
        next,
        own: own.edge,
        onward,
        seam,
        side,
        a,
        b,
        c,
      })
    }
  }
  None
}

///|
/// A canal along the wall from `start` to `end`, whichever its edge has of that.
fn Canal::between_places(
  self : Canal,
  start : Double,
  end : Double,
  near : Double,
) -> Canal {
  {
    ..self,
    start,
    end,
    from: start,
    to: end,
    guess: _ => near,
    found: Map([]),
  }
}

///|
/// The edge of the flat face and the wall from the part `low` of the canal's way to `high`.
fn Canal::edge_piece(
  self : Canal,
  low : Double,
  high : Double,
  ends : (Int32, Int32),
  tolerance : Double,
) -> DEdge raise DressError {
  let breaks = self
    .breaks()
    .map(s => (s - low) / (high - low))
    .filter(x => x > 1.0e-9 && x < 1.0 - 1.0e-9)
  let way = (x : Double) => self.station(low + (high - low) * x).e
  // so many pieces that they are on the edge
  let mut pieces = LEVEL_PIECES
  let mut made = fitted(way, breaks~, pieces~)
  for _ in 0..<4 {
    let known = distinct(made.0)
    let mut off = 0.0
    for i in 1..<known.length() {
      let x = 0.5 * (at(known, i - 1) + at(known, i))
      let (p, _) = curve_at(Spline(knots=made.0, points=made.1), x)
      off = fmax(off, (p - way(x)).len())
    }
    if off < 1.0e-8 {
      break
    }
    pieces *= 2
    made = fitted(way, breaks~, pieces~)
  }
  let (knots, points) = made
  {
    curve: Spline(knots~, points~),
    nurbs: None,
    interval: (0.0, 1.0),
    ends,
    tolerance,
  }
}

///|
/// The run's edges where they are in `now`, made of `draft`; `moved` tells which edge of
/// `draft` stands for each.
fn found_again(
  draft : Draft,
  now : Draft,
  run : Array[(Int32, Int32, Cut)],
  moved : (Int32) -> Int32,
) -> Array[(Int32, Int32, Cut)] raise DressError {
  run.map(c => {
    let place = at(draft.edges, moved(c.1)).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if e.distance_to(place) < 1.0e-7 {
        guard found is None else { raise NotCovered("two edges in one place") }
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise Broken("a blend without its edge") }
    (c.0, edge, c.2)
  })
}

///|
/// Two of a run's edges that are one edge in two pieces: the same flat face and wall beside
/// both, nothing else at the place between them.
fn Draft::in_two(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
) -> (Int32, Int32, Int32)? raise DressError {
  for i, c in run {
    guard self.flat_beside(c.1) is Some(_) else { continue }
    let (a, b) = at(self.edges, c.1).ends
    let (f, g) = self.edge_faces(c.1)
    for j in (i + 1)..<run.length() {
      let o = at(run, j).1
      let (x, y) = at(self.edges, o).ends
      let (h, k) = self.edge_faces(o)
      guard (f == h && g == k) || (f == k && g == h) else { continue }
      let same = (a == x || a == y, b == x || b == y)
      let (v, far) = match same {
        (true, false) => (a, b)
        (false, true) => (b, a)
        _ => continue
      }
      if far != v &&
        self.edges_at(v).length() == 2 &&
        self.turn_at(c.1, o, v) < CHAIN_ANGLE {
        return Some((i, j, v))
      }
    }
  }
  None
}

///|
/// The run blended, an edge that some earlier step left in two pieces in one, as the app does.
fn blend_run(
  body : @brep.Brep,
  run : Array[(Int32, Int32, Cut)],
  beside~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  if beside {
    return blend_canals(body, run, beside~)
  }
  if draft.in_two(run) is Some(pair) {
    return blend_joined(draft, run, pair) catch {
      NotCovered(_) | Broken(_) => blend_run_apart(body, run)
      e => raise e
    }
  }
  blend_run_apart(body, run)
}

///|
/// The run blended with its edges as they are.
fn blend_run_apart(
  body : @brep.Brep,
  run : Array[(Int32, Int32, Cut)],
) -> Dressed raise DressError {
  blend_canals(body, run) catch {
    NotCovered(_) as first =>
      blend_past_sliver(body, run) catch {
        _ => raise first
      }
    e => raise e
  }
}

///|
/// The run blended with the pieces `i` and `j` of it, that meet at `v`, made one edge first.
fn blend_joined(
  draft : Draft,
  run : Array[(Int32, Int32, Cut)],
  pair : (Int32, Int32, Int32),
) -> Dressed raise DressError {
  let (i, j, v) = pair
  let (one, two) = (at(run, i).1, at(run, j).1)
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let (before, _) = draft.measure()
  let c = draft.canal(one, at(run, i).2)
  let d = draft.canal(two, at(run, j).2)
  guard c.ruled && c.swapped == d.swapped && same_cut(c.cut, d.cut) else {
    raise NotCovered("an edge in two pieces")
  }
  let (first, second) = (at(draft.edges, one), at(draft.edges, two))
  // from the first piece's far end to the second's
  let (start, meet, from) = if first.ends.1 == v {
    (c.start, c.end, first.ends.0)
  } else {
    (c.end, c.start, first.ends.1)
  }
  let (end, again, to) = if second.ends.0 == v {
    (d.end, d.start, second.ends.1)
  } else {
    (d.start, d.end, second.ends.0)
  }
  // (a round wall counts the second piece from another turn where its seam is between them)
  let end = end + (meet - again)
  let whole = c.between_places(start, end, (c.guess)(0.5))
  draft.edges[one] = whole.edge_piece(0.0, 1.0, (from, to), tolerance)
  let forward_was = first.ends.0 == from
  for k, f in draft.faces.copy() {
    if !f.loops.iter().any(l => l.iter().any(q => q.edge == one)) {
      continue
    }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      let out : Array[DUse] = []
      for q in l {
        if q.edge == one {
          out.push({
            edge: one,
            forward: q.forward == forward_was,
            pcurve: f.laid(at(draft.edges, one), breaks=whole.breaks()),
          })
        } else if q.edge != two {
          out.push(q)
        }
      }
      loops.push(out)
    }
    draft.faces[k] = { ..f, loops, }
  }
  let plain = draft.checked(x => (x - before).abs() <= 1.0e-9 * before.abs())
  let now = Draft::hollow(plain.body)
  let left = run.filter(c => c.1 != two)
  let here = found_again(draft, now, left, e => e)
  let made = blend_run(plain.body, here)
  { ..made, faces: named_over(made.faces, plain.faces, left, here), }
}

///|
/// The origins of faces made of a body itself made of another, `plain` its own.
fn named_over(
  faces : Array[FaceFrom],
  plain : Array[FaceFrom],
  run : Array[(Int32, Int32, Cut)],
  here : Array[(Int32, Int32, Cut)],
) -> Array[FaceFrom] raise DressError {
  let names : Array[FaceFrom] = []
  for f in faces {
    names.push(
      match f {
        Operand(i) => at(plain, i)
        Blend(edge~, pick~) => {
          guard place_of(here, h => h.1 == edge) is Some(k) else {
            raise Broken("a blend without its edge")
          }
          Blend(edge=at(run, k).1, pick~)
        }
        _ => raise Broken("a face of no origin")
      },
    )
  }
  names
}

///|
/// The centre of the ball at `s`.
fn Canal::center(self : Canal, s : Double) -> @values.Vec3 raise DressError {
  guard self.cut is Round(r) else { raise NotCovered(BETWEEN_CURVED) }
  self.station(s).p + self.normal.scale(if self.convex { -r } else { r })
}

///|
/// Whether the round takes away the place `x`: it lies farther out than the ball, between the
/// ways from its centre to its two contacts.
fn Canal::takes(self : Canal, x : @values.Vec3) -> Bool raise DressError {
  guard self.cut is Round(r) else { return false }
  let h = 1.0e-4
  let f = (s : Double) => {
    let (low, high) = (fmax(s - h, 0.0), fmin(s + h, 1.0))
    (x - self.center(s)).dot(self.center(high) - self.center(low))
  }
  let s = root_near(f, 0.5, 0.0, 1.0)
  let k = self.station(s)
  let c = self.center(s)
  let (w, p, q) = (x - c, k.p - c, k.q - c)
  guard w.len() > r + 1.0e-6 else { return false }
  let (a, b, d) = (p.dot(p), p.dot(q), q.dot(q))
  let det = a * d - b * b
  guard det > 1.0e-9 * a * d else { return false }
  let (u, v) = (w.dot(p), w.dot(q))
  let (i, j) = ((d * u - b * v) / det, (a * v - b * u) / det)
  i > -1.0e-7 && j > -1.0e-7
}

///|
/// The run blended with the sliver beside it gone.
fn blend_past_sliver(
  body : @brep.Brep,
  run : Array[(Int32, Int32, Cut)],
) -> Dressed raise DressError {
  let no = () => NotCovered("a face beside the edge that the round takes whole")
  let draft = Draft::hollow(body)
  let whole = draft
  guard first_cut(run) is Round(_) && draft.sliver(run) is Some(s) else {
    raise no()
  }
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let (before, _) = draft.measure()
  let canal = draft.canal(s.onward, first_cut(run))
  guard canal.flat == s.flat && canal.ruled else { raise no() }
  let onward = at(draft.edges, s.onward)
  let seam = at(draft.edges, s.seam)
  let side = at(draft.edges, s.side)
  guard seam.is_straight() && side.is_straight() else { raise no() }
  let other_end = (e : DEdge, v : Int32) => {
    if e.ends.0 == v {
      e.ends.1
    } else {
      e.ends.0
    }
  }
  let point = (v : Int32) => at(draft.vertices, v).point
  let (far, behind, below) = (
    other_end(onward, s.a),
    other_end(seam, s.b),
    other_end(side, s.c),
  )
  // where the walls and the flat face meet
  let d = unit_of(point(s.b) - point(behind))
  let fall = d.dot(canal.normal)
  guard fall.abs() > 1.0e-3 else { raise no() }
  let corner = point(s.b) +
    d.scale((canal.origin - point(s.b)).dot(canal.normal) / fall)
  guard (corner - point(behind)).dot(d) > 1.0e-6 else { raise no() }
  // the wall's edge with the flat face, on to there
  let wall = at(draft.faces, s.wall)
  let (uv, off) = wall.foot(point(s.b))
  let along = if canal.swapped { uv.y } else { uv.x }
  let (_, _, line, _) = canal.wall_at(along, 0.0)
  guard off < 1.0e-6 && line.cross(d).len() < 1.0e-9 * line.len() else {
    raise no()
  }
  let (start, known, near) = if onward.ends.1 == s.a {
    (canal.start, canal.end, (canal.guess)(1.0))
  } else {
    (canal.end, canal.start, (canal.guess)(0.0))
  }
  let long = along - start
  let share = (known - start) / long
  guard share > 0.0 && share < 1.0 - 1.0e-9 else { raise no() }
  let grown = canal.between_places(start, along, near)
  guard (grown.station(1.0).e - corner).len() < 1.0e-6 else { raise no() }
  // the app's parting of the blend
  let way = at(draft.edges, s.own).leaving(s.a)
  let mark = point(s.a)
  let part = root_near(x => (grown.center(x) - mark).dot(way), share, 0.0, 1.0)
  guard part > 0.01 && part < 0.99 else { raise no() }
  let middle = draft.vertex(grown.station(part).e, tolerance)
  let last = draft.vertex(corner, tolerance)
  let piece = (low, high, ends) => grown.edge_piece(low, high, ends, tolerance)
  let straight = (from : Int32) => {
    let e : DEdge = {
      curve: Line(start=point(from), end=corner),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (from, last),
      tolerance,
    }
    e
  }
  draft.edges[s.onward] = piece(0.0, part, (far, middle))
  let rest = draft.edge(piece(part, 1.0, (middle, last)))
  draft.edges[s.seam] = straight(behind)
  draft.edges[s.side] = straight(below)
  let faces : Array[DFace] = []
  for i, f in draft.faces {
    if i == s.face {
      continue
    }
    if i != s.flat && i != s.wall && i != s.next {
      faces.push(f)
      continue
    }
    // (a wall that is a spline surface itself grows as one)
    let own_net = f.nurbs is None && f.surface is RationalSpline(..)
    let f = if own_net { { ..f, nurbs: Some(f.surface), } } else { f }
    let lay = (edge : Int32, forward : Bool) => {
      let q : DUse = { edge, forward, pcurve: f.laid(at(draft.edges, edge)), }
      q
    }
    let loops : Array[Array[DUse]] = []
    for l in f.loops {
      let out : Array[DUse] = []
      for q in l {
        let (x, y) = whole.edge_faces(q.edge)
        if q.edge == s.onward {
          let forward = q.forward == (onward.ends.0 == far)
          if forward {
            out.push(lay(s.onward, true))
            out.push(lay(rest, true))
          } else {
            out.push(lay(rest, false))
            out.push(lay(s.onward, false))
          }
        } else if q.edge == s.seam {
          out.push(lay(s.seam, q.forward == (seam.ends.0 == behind)))
        } else if q.edge == s.side {
          out.push(lay(s.side, q.forward == (side.ends.0 == below)))
        } else if x != s.face && y != s.face {
          out.push(q)
        }
      }
      loops.push(out)
    }
    let f = { ..f, loops, }.reaching()
    faces.push(
      if own_net {
        { ..f, surface: f.nurbs.unwrap_or(f.surface), nurbs: None, }
      } else {
        f
      },
    )
  }
  let filled = { ..draft, faces, }
  let reach = match first_cut(run) {
    Round(r) => r
    Flat(a, b) => fmax(a, b)
  }
  let plain = filled.checked(x => {
    (x - before).abs() <= reach * reach * (corner - mark).len()
  })
  // the edges there
  let now = Draft::hollow(plain.body)
  let here = found_again(draft, now, run, e => if e == s.own { rest } else { e })
  // nothing of the sliver may be left
  let canals = now.canals(here)
  let sliver = at(whole.faces, s.face)
  let places = whole.loop_points(at(sliver.loops, 0), 8)
  let mut mean = v3(0.0, 0.0, 0.0)
  for p in places {
    mean = mean + p.scale(1.0 / places.length().to_double())
  }
  for p in places.copy() {
    places.push(mean.scale(0.5) + p.scale(0.5))
  }
  for p in places {
    let mut gone = false
    for c in canals {
      gone = gone || (c.takes(p) catch { _ => false })
    }
    guard gone else { raise no() }
  }
  let made = blend_canals(plain.body, here)
  { ..made, faces: named_over(made.faces, plain.faces, run, here), }
}
