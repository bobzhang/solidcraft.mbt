// New in this port, not ported: shells of a body with pockets sunk in it, or notched into it. The pockets
// are filled, the full body is hollowed, and the pockets grown by the wall are taken out of the
// cavity.

///|
/// The faces of each pocket, which meet each other at valleys, with the faces round its opening.
fn Draft::sunk_pockets(
  self : Draft,
) -> Array[(Array[Int32], Array[Int32])] raise DressError {
  let n = self.faces.length()
  let group = Array::makei(n, i => i)
  let root = (k : Int32) => {
    let mut k = k
    while group.get(k) is Some(up) && up != k {
      k = up
    }
    k
  }
  for e in 0..<self.edges.length() {
    let (a, b) = self.sides_of(e)
    if a != b && self.convex(e) is Some(false) {
      group[root(a)] = root(b)
    }
  }
  let found = []
  for r in 0..<n {
    let faces = Array::makei(n, i => i).filter(i => root(i) == r)
    if faces.length() < 2 {
      continue
    }
    let lids = []
    for e in 0..<self.edges.length() {
      let (a, b) = self.sides_of(e)
      if faces.contains(a) != faces.contains(b) {
        let other = if faces.contains(a) { b } else { a }
        if !lids.contains(other) {
          lids.push(other)
        }
      }
    }
    if !lids.is_empty() {
      found.push((faces, lids))
    }
  }
  found
}

///|
/// The shell with its walls inside, by filling the pockets first, or None where there are none.
fn Draft::hollowed_filled(
  self : Draft,
  body : @brep.Brep,
  opened : Array[Int32],
  into : Double,
) -> Dressed? raise DressError {
  // holes that cut into each other go in groups
  let groups = self.crossed_groups() catch { _ => [] }
  let grouped = (i : Int32) => groups.iter().any(g => g.0.contains(i))
  let holes = self
    .turned_holes()
    .filter(h => !h.faces.iter().any(i => grouped(i)))
  let pockets = [
    ..holes.map(h => {
      let lids = [h.lids.0]
      if h.lids.1 is Some(l) {
        lids.push(l)
      }
      (h.faces, lids)
    }),
    ..groups.map(g => (g.0, g.1)),
  ]
  for p in self.sunk_pockets() {
    let inside = p.0.filter(i => {
      grouped(i) || holes.iter().any(h => h.faces.contains(i))
    })
    if inside.length() == p.0.length() {
      continue
    }
    guard inside.is_empty() else { return None }
    pockets.push(
      (
        p.0,
        p.1.filter(i => {
          !grouped(i) && holes.iter().all(h => !h.faces.contains(i))
        }),
      ),
    )
  }
  // an opened face down in a recess stays where it is, with the recess round it
  let kept = pockets.filter(p => p.0.iter().any(i => opened.contains(i)))
  guard kept.length() < pockets.length() &&
    kept.iter().all(p => holes.iter().all(h => h.faces != p.0)) else {
    return None
  }
  guard kept.iter().all(p => groups.iter().all(g => g.0 != p.0)) else {
    return None
  }
  let pockets = pockets.filter(p => kept.iter().all(k => k.0 != p.0))
  let up = 2.0 * into + 1.0
  let about = at(self.vertices, 0).point
  let mut size = 1.0
  for v in self.vertices {
    size = fmax(size, (v.point - about).len())
  }
  let far = 8.0 * (size + up)
  let mut full = body
  let mut from = Array::makei(self.faces.length(), i => i)
  let plugs = []
  for pocket in pockets {
    let (faces, lids) = pocket
    let group = if holes.iter().find_first(h => h.faces == faces) is Some(hole) {
      [hole]
    } else if groups.iter().find_first(g => g.0 == faces) is Some(group) {
      group.2
    } else {
      []
    }
    if group is [hole, .. others] {
      let (plug, plug_from, _) = hole.solid(0.0, 0.0)
      let mut plug = plug
      let mut plug_from = plug_from
      for other in others {
        let (more, more_from, _) = other.solid(0.0, 0.0)
        let (next, origins) = combined(plug, more, Union)
        let old = plug_from
        plug_from = origins.map(o => {
          match o {
            [(0, i), ..] => at(old, i)
            [(_, i), ..] => at(more_from, i)
            [] => raise Broken("faces of no origin")
          }
        })
        plug = next
      }
      let (next, origins) = combined(full, plug, Union)
      let old = from
      from = origins.map(o => {
        match o {
          [(0, i), ..] => at(old, i)
          [(_, i), ..] => {
            guard at(plug_from, i) < 0 else {
              raise NotCovered("walls between faces that don't close")
            }
            hole.lids.0
          }
          [] => raise Broken("faces of no origin")
        }
      })
      full = next
      continue
    }
    let own : Array[(Within, Array[Int32])] = []
    for i in faces {
      guard self.side_at(i, 2.0 * up) is Some(side) else { return None }
      match place_of(own, s => s.0.same(side)) {
        Some(k) => {
          own[k].1.push(i)
          own[k] = (own[k].0.spanning(side), own[k].1)
        }
        None => own.push((side, [i]))
      }
    }
    for k, s in own {
      own[k] = (s.0.turned(), s.1)
    }
    let n = own.length()
    for i in lids {
      guard self.side_at(i, 2.0 * up) is Some(side) else { return None }
      match place_of(own[n:].to_owned(), s => s.0.same(side)) {
        Some(k) => own[n + k].1.push(i)
        None => own.push((side, [i]))
      }
    }
    plugs.push((own, n))
    let (plug, plug_from) = common_to(
      own,
      own.map(_ => 0.0),
      about,
      far,
      flat=true,
    )
    let (next, origins) = combined(full, plug, Union)
    let old = from
    from = origins.map(o => {
      match o {
        [(0, i), ..] => at(old, i)
        [(_, i), ..] => {
          let k = at(plug_from, i)
          guard k >= n else {
            raise NotCovered("walls between faces that don't close")
          }
          at(own, k).1[0]
        }
        [] => raise Broken("faces of no origin")
      }
    })
    full = next
  }
  let own = []
  for i in 0..<self.faces.length() {
    if self.side_at(i, 0.0) is Some(side) {
      own.push((side, [i], pockets.iter().any(p => p.0.contains(i))))
    }
  }
  self.walls_have_room(own, opened, into, meet_only=true)
  self.edges_stay(pockets.map(p => p.0), into)
  self.lines_stay(pockets, into)
  guard from.iter().all(i => pockets.iter().all(p => !p.0.contains(i))) else {
    return None
  }
  let draft = Draft::of(full)
  let shown = Array::makei(full.faces.length(), i => i).filter(i => {
    opened.contains(at(from, i))
  })
  let whole = shell_of(full, draft, shown, Inside, into) catch {
    why => {
      let made = draft.hollowed_between(full, shown, 0.0, into) catch {
        _ => None
      }
      guard made is Some(made) else { raise why }
      made
    }
  }
  let (cavity, sources) = combined(full, whole.body, Difference)
  let mut tool = cavity
  let mut tool_from = sources.map(o => {
    match o {
      [(0, i), ..] => at(from, i)
      [(_, i), ..] =>
        match at(whole.faces, i) {
          Inner(k) | Operand(k) | Outer(k) => at(from, k)
          _ => -1
        }
      [] => -1
    }
  })
  let outlines : Array[(TurnedHole, Array[(Double, Double)])] = []
  for hole in [..holes, ..groups.iter().flat_map(g => g.2.iter())] {
    let (plug, plug_from, outline) = hole.solid(into, up)
    outlines.push((hole, outline))
    let (next, origins) = combined(tool, plug, Difference)
    let old = tool_from
    tool_from = origins.map(o => {
      match o {
        [(0, i), ..] => at(old, i)
        [(_, i), ..] => at(plug_from, i)
        [] => -1
      }
    })
    tool = next
  }
  for plug in plugs {
    let (own, n) = plug
    let (plug, plug_from) = common_to(
      own,
      Array::makei(own.length(), k => if k < n { into } else { up }),
      about,
      far,
      flat=true,
    )
    let (next, origins) = combined(tool, plug, Difference)
    let old = tool_from
    tool_from = origins.map(o => {
      match o {
        [(0, i), ..] => at(old, i)
        [(_, i), ..] => {
          let k = at(plug_from, i)
          if k < 0 || k >= n {
            -1
          } else {
            at(own, k).1[0]
          }
        }
        [] => -1
      }
    })
    tool = next
  }
  let (made, origins) = combined(body, tool, Difference)
  let made = in_pieces(made, origins)
  let faces = origins.map(o => {
    match o {
      [(0, i), ..] => Operand(i)
      [(_, i), ..] => {
        let i = at(tool_from, i)
        guard i >= 0 else {
          raise NotCovered("walls between faces that don't close")
        }
        Inner(i)
      }
      [] => raise Broken("faces of no origin")
    }
  })
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  walls_meet(made, faces, outlines, opened, into)
  let warning = if groups
    .iter()
    .any(g => self.meet_anew(g.0, made, faces) catch { _ => true }) {
    WALLS_JOINED_NOTE
  } else {
    ""
  }
  Some({ body: made, faces, warning, })
}

///|
/// The body's pieces in the order of its own faces. Which of them keeps the body's name is for
/// the caller to say (`largest_piece` of crates/doc/src/lineage.rs).
fn in_pieces(
  made : @brep.Brep,
  origins : Array[Array[(Int32, Int32)]],
) -> @brep.Brep raise DressError {
  let ids = @boolean.material_regions(made)
  guard ids.length() > 1 else { return made }
  let keyed : Array[(Int32, Double, Int32)] = []
  for r in ids {
    let region = at(made.regions, r)
    let mut least = made.faces.length() + at(origins, 0).length() + 1000000
    for s in region.shells {
      guard at(made.shells, s) is Faces(faces~, ..) else {
        raise NotCovered("a shell that comes apart")
      }
      for f in faces {
        for o in at(origins, f.face) {
          if o.0 == 0 && o.1 < least {
            least = o.1
          }
        }
      }
    }
    let piece = @boolean.part(made, [r]) catch {
      e => raise NotCovered(e.message())
    }
    let volume = @boolean.measure(piece.brep).0 catch {
        _ => measure(piece.brep).0
      }
    keyed.push((least, volume, r))
  }
  // an opened face can lie in several
  keyed.sort_by((a, b) => {
    if a.0 != b.0 {
      a.0.compare(b.0)
    } else {
      b.1.compare(a.1)
    }
  })
  let order = keyed.map(k => k.2)
  if order == ids {
    return made
  }
  // (a space with a piece in it stays where it is, listed by its shells)
  let regions = made.regions.copy()
  for k, r in ids {
    regions[r] = at(made.regions, at(order, k))
  }
  { ..made, regions, }
}

///|
/// Refuses, as the app does, a wall no thinner than an edge is long that runs from a pocket to
/// where a round begins: the edge closes to nothing.
fn Draft::edges_stay(
  self : Draft,
  pockets : Array[Array[Int32]],
  into : Double,
) -> Unit raise DressError {
  let sunk = (f : Int32) => pockets.iter().any(p => p.contains(f))
  let at_vertex : Array[Array[Int32]] = self.vertices.map(_ => [])
  for i, e in self.edges {
    at(at_vertex, e.ends.0).push(i)
    if e.ends.1 != e.ends.0 {
      at(at_vertex, e.ends.1).push(i)
    }
  }
  for i, e in self.edges {
    let (a, b) = self.sides_of(i)
    guard e.nurbs.unwrap_or(e.curve) is Line(..) && !sunk(a) && !sunk(b) else {
      continue
    }
    let run = at(self.vertices, e.ends.1).point -
      at(self.vertices, e.ends.0).point
    if run.len() > into + 1.0e-9 {
      continue
    }
    let from_pocket = (v : Int32) => {
      let mut some = false
      for o in at(at_vertex, v) {
        let (f, g) = self.sides_of(o)
        some = some || sunk(f) || sunk(g)
      }
      some
    }
    let to_round = (v : Int32) => {
      let mut some = false
      for o in at(at_vertex, v) {
        let (f, g) = self.sides_of(o)
        if o != i && f != g && (f == a || f == b || g == a || g == b) {
          some = some || self.is_smooth(f, g, o)
        }
      }
      some
    }
    if (from_pocket(e.ends.0) && to_round(e.ends.1)) ||
      (from_pocket(e.ends.1) && to_round(e.ends.0)) {
      raise NotCovered("walls that leave no room for an edge between them")
    }
  }
}

///|
/// Refuses a pocket whose wall, moved, passes the line where a round begins in a face round its
/// opening: the app's body has loose edges there, which this port doesn't make
/// (shell-slot-floor-past-round-0.69.0.sc).
fn Draft::lines_stay(
  self : Draft,
  pockets : Array[(Array[Int32], Array[Int32])],
  into : Double,
) -> Unit raise DressError {
  for i, e in self.edges {
    guard e.nurbs.unwrap_or(e.curve) is Line(..) else { continue }
    let (a, b) = self.sides_of(i)
    guard a != b && self.is_smooth(a, b, i) else { continue }
    let p = at(self.vertices, e.ends.0).point
    let q = at(self.vertices, e.ends.1).point
    for pocket in pockets {
      if !pocket.1.contains(a) && !pocket.1.contains(b) {
        continue
      }
      for f in pocket.0 {
        guard at(self.faces, f).surface is Plane(..) else { continue }
        let (o, n) = self.flat_face(f)
        let far = (o - p).dot(n)
        if (p - q).dot(n).abs() < 1.0e-9 && far > 1.0e-9 && far < into {
          raise NotCovered("a pocket whose wall passes where a round begins")
        }
      }
    }
  }
}

///|
/// Refuses, as the app does, a wall that would only touch the one along a round hole.
fn Draft::holes_have_room(
  self : Draft,
  opened : Array[Int32],
  into : Double,
) -> Unit raise DressError {
  let own = []
  let mut holes = false
  for i in 0..<self.faces.length() {
    if self.side_at(i, 0.0) is Some(side) {
      // (a round in a valley runs on smoothly into its neighbours)
      let mut hole = side is Tube(_, _, inside=false, ..)
      if hole {
        for l in at(self.faces, i).loops {
          for q in l {
            let (a, b) = self.sides_of(q.edge)
            if a != b && self.is_smooth(a, b, q.edge) {
              hole = false
            }
          }
        }
      }
      holes = holes || hole
      own.push((side, [i], hole))
    }
  }
  if holes {
    self.walls_have_room(own, opened, into, meet_only=true)
  }
}
