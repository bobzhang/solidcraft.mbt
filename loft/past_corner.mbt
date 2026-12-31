// After `cornered` and `cut_back` of crates/kernel-solidcore/src/surfaces.rs: the walls along a line of a path
// with corners, carried on past each corner as far as would do for a profile square to the path, and
// cut back to the corner's mitre. Walls of a profile that leans on the path, or is drawn ahead of it or
// behind it, may end before the mitre on one side; they stay as they are there, and the sheet is open.

///|
/// The profile's reach: how far its farthest point is from the start of the path, from nine points of each
/// segment.
fn reach_of(
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  start : @values.Vec3,
) -> Double {
  let mut reach = 0.0
  for s in chain {
    for i in 0..<=8 {
      let p = plane.to_world(seg_point(s, i.to_double() / 8.0))
      reach = fmax(reach, distance(p, start))
    }
  }
  reach
}

///|
/// How far the walls are carried on past the corner where `h` follows `g`; 0 where there is none.
fn carried_past(reach : Double, joint : Passing?, g : Leg, h : Leg) -> Double {
  guard joint is Some({ corner: true, .. }) else { return 0.0 }
  let turn = @det.acos(clamp(g.arriving.dot(h.leaving), -1.0, 1.0))
  reach * @det.tan(turn * 0.5) * 1.1 + reach * 1.0e-3 + 1.0e-6
}

///|
/// How far the walls of leg `i` are carried on before its start and past its end.
fn Route::carried_on(
  self : Route,
  i : Int32,
  reach : Double,
) -> (Double, Double) {
  let n = self.legs.length()
  let g = self.legs[i]
  (
    carried_past(reach, self.joints[i], self.legs[(i + n - 1) % n], g),
    carried_past(reach, self.joints[i + 1], g, self.legs[(i + 1) % n]),
  )
}

///|
/// Whether some of the walls of `chain` along leg `i`, carried on by `past`, end before a mitre, or leave no
/// room between the mitres at both ends, or lean by more than the line is long.
fn Route::wants_cutting(
  self : Route,
  i : Int32,
  chain : Array[@values.Seg2],
  past : (Double, Double),
) -> Bool {
  let g = self.legs[i]
  if g.arc is Some(_) {
    return false
  }
  let apart = g.apart(self.planes[i])
  let from = self.joints[i] is Some({ corner: true, .. })
  let to = self.joints[i + 1] is Some({ corner: true, .. })
  // The original's cut parts a full circle's mitre at the ends of its long axis, and names both halves.
  if (from || to) &&
    chain is [Arc(sweep~, ..)] &&
    sweep.abs() >= TAU - 1.0e-9 &&
    self.planes[i].normal().cross(g.leaving).len() <= 1.0e-9 {
    return true
  }
  hull_of({ outer: { segs: chain, }, holes: [], })
  .iter()
  .any(q => {
    let p = self.planes[i].to_world(q)
    let first = if from { ahead(self.joints[i], p, g.leaving) } else { 0.0 }
    let last = if to {
      ahead(self.joints[i + 1], p, g.leaving)
    } else {
      g.length
    }
    // a leaning rim past the middle of a short line can't be told from the other end's; nor is there an offset
    // (0/0) where the path runs in the profile's plane
    let ahead_by = (p - g.start).dot(g.leaving) - apart
    ((from || to) && !(ahead_by.abs() <= 0.45 * g.length)) ||
    first < -past.0 ||
    last > g.length + past.1 ||
    !(last - first > 2.0 * BODY_TOL)
  })
}

///|
/// The walls of `chain` on `plane` along the line `g`, carried on by `past` and cut back to the mitres at
/// `before` and `after`. `finished` is what else is done to the walls before they are cut.
fn Leg::past_corners(
  self : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  before : Passing?,
  after : Passing?,
  past : (Double, Double),
  finished : (Walls, @values.Plane, Leg) -> Walls raise LoftError,
) -> Walls raise LoftError {
  let d = self.leaving
  if before is Some({ corner: true, .. }) && after is Some({ corner: true, .. }) {
    // Where the mitres at both ends cross within the first wall there is of an open chain, or within one of a
    // closed one, SolidCraft 0.70.0 leaves that wall running on past the second mitre; with a whole wall
    // before it in an open chain it is cut as here (measured on 60 designs).
    let mut whole = false
    for wall in chain {
      let rooms = hull_of({ outer: { segs: [wall], }, holes: [], }).map(q => {
        let p = plane.to_world(q)
        fmin(ahead(after, p, d), self.length + past.1) -
        fmax(ahead(before, p, d), -past.0)
      })
      let some = rooms.iter().any(r => r > 2.0 * BODY_TOL)
      if (
          !(whole && !chain_closes(chain)) &&
          some &&
          rooms.iter().any(r => r <= 2.0 * BODY_TOL)
        ) ||
        rooms.iter().any(r => r.abs() <= 2.0 * BODY_TOL) {
        raise Unsupported(
          "a line of the path too short for the mitres at its ends",
        )
      }
      if rooms.iter().all(r => r > 0.0) {
        whole = true
      }
    }
  }
  let g : Leg = {
    ..self,
    start: self.start - d.scale(past.0),
    finish: self.finish + d.scale(past.1),
    length: self.length + past.0 + past.1,
  }
  let from = { ..plane, origin: plane.origin - d.scale(past.0), }
  let walls = finished(g.sheet(from, chain, one_curve), from, g)
  walls.cut_back(before, d, false).cut_back(after, d, true)
}

///|
/// The walls cut at a corner's mitre, with what lies before it along `d` kept, or after it.
fn Walls::cut_back(
  self : Walls,
  joint : Passing?,
  d : @values.Vec3,
  before : Bool,
) -> Walls raise LoftError {
  guard joint is Some({ corner: true, place, normal: n, }) else { return self }
  guard unit3(
      n.cross(
        if n.x.abs() < 0.9 {
          v3(1.0, 0.0, 0.0)
        } else {
          v3(0.0, 1.0, 0.0)
        },
      ),
    )
    is Some(u) else {
    raise Invalid("mitre plane")
  }
  let side = if before { -1.0 } else { 1.0 }
  let made = @surfaces.trim(
    self.brep,
    Plane({ origin: place, x: u, y: n.cross(u), }),
    Side(place + d.scale(side)),
  ) catch {
    // none of the walls gets as far as the mitre
    Refused("the tool does not cross the selected faces") => return self
    // Nor is one cut where the mitre runs along the edge between a wall and what carries it on past a corner:
    // SolidCraft 0.70.0 leaves both standing.
    NotCovered("a tool that runs along an edge two faces share") => return self
    e => raise sheet_trouble(e)
  }
  {
    brep: made.body,
    segments: made.faces.map(f => {
      match f.origins {
        [Face(face~, ..)] if self.segments.get(face) is Some(own) => own
        _ => []
      }
    }),
  }
}

///|
/// The last leg of the smooth stretch of the path that starts with leg `i`, where the stretch has a bend and a
/// corner at one of its ends.
fn Route::bent_stretch(self : Route, i : Int32) -> Int32? {
  let mut last = i
  let mut bent = self.legs[i].arc is Some(_)
  while last + 1 < self.legs.length() &&
        !(self.joints[last + 1] is Some({ corner: true, .. })) {
    last = last + 1
    bent = bent || self.legs[last].arc is Some(_)
  }
  if bent &&
    (
      self.joints[i] is Some({ corner: true, .. }) ||
      self.joints[last + 1] is Some({ corner: true, .. })
    ) {
    Some(last)
  } else {
    None
  }
}

///|
/// The walls of `chain` along legs `first` to `last`, a smooth stretch with a bend. What carries them on past a
/// corner is a line of the path of its own here, so that the walls along it stay faces of their own; and where
/// no wall crosses the mitre, as when it runs along the edge between the two, nothing is cut off. Also whether
/// that is so at the stretch's start, and at its end.
fn Route::along_bends(
  self : Route,
  first : Int32,
  last : Int32,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  reach : Double,
  finished : (Walls, @values.Plane, Leg) -> Walls raise LoftError,
) -> (Walls, Bool, Bool) raise LoftError {
  let parts : Array[Walls] = []
  let add = (g : Leg, here : @values.Plane) => {
    let made = finished(g.sheet(here, chain, one_curve), here, g)
    // the original finds the walls' segments where the stretch starts
    parts.push(
      if parts.is_empty() {
        made
      } else {
        { ..made, segments: made.segments.map(_ => []), }
      },
    )
  }
  let (before, after) = (self.joints[first], self.joints[last + 1])
  let (pre, _) = self.carried_on(first, reach)
  let (_, post) = self.carried_on(last, reach)
  let g = self.legs[first]
  let h = self.legs[last]
  if pre > 0.0 {
    let d = g.leaving
    let here = self.planes[first]
    add({ ..g, start: g.start - d.scale(pre), finish: g.start, length: pre, }, {
      ..here,
      origin: here.origin - d.scale(pre),
    })
  }
  for i in first..<=last {
    add(self.legs[i], self.planes[i])
  }
  if post > 0.0 {
    let d = h.leaving
    let here = self.planes[last]
    add(
      { ..h, start: h.finish, finish: h.finish + d.scale(post), length: post, },
      { ..here, origin: here.origin + d.scale(h.length), },
    )
  }
  let whole = sewn_walls(parts)
  let once = whole.cut_back(before, g.leaving, false)
  let twice = once.cut_back(after, h.leaving, true)
  let from = pre > 0.0 && physical_equal(once, whole)
  let to = post > 0.0 && physical_equal(twice, once)
  if pre > 0.0 && post > 0.0 && from != to {
    raise Unsupported("a bend between two corners of which one cuts no wall")
  }
  (twice, from, to)
}

///|
/// The bodies as one, no edge sewn to another's; vertices in one place are one, as SolidCraft's stitch makes them.
fn beside_each_other(parts : Array[Walls]) -> Walls raise LoftError {
  let shells = []
  let faces = []
  let edges = []
  let vertices : Array[@brep.Vertex] = []
  let segments = []
  let mut tolerance = 0.0
  for p in parts {
    let (f0, e0) = (faces.length(), edges.length())
    let b = p.brep
    let before = vertices.length()
    let known = b.vertices.map(v => {
      for i in 0..<before {
        if distance(vertices[i].point, v.point) <= BODY_TOL {
          vertices[i] = {
            ..vertices[i],
            tolerance: fmax(vertices[i].tolerance, v.tolerance),
          }
          return i
        }
      }
      vertices.push(v)
      vertices.length() - 1
    })
    tolerance = fmax(tolerance, b.tolerance)
    for shell in b.shells {
      guard shell is Faces(faces=own, wires=[]) else {
        raise Failed("walls that are no sheet")
      }
      shells.push(
        @brep.Shell::Faces(faces=own.map(x => { ..x, face: x.face + f0, }), wires=[]),
      )
    }
    for f in b.faces {
      faces.push({
        ..f,
        loops: f.loops.map(l => {
          match l {
            Edges(edges~) =>
              Edges(edges=edges.map(u => { ..u, edge: u.edge + e0, }))
            Vertex(vertex~) => Vertex(vertex=at(known, vertex))
          }
        }),
      })
    }
    for e in b.edges {
      edges.push({
        ..e,
        vertices: (at(known, e.vertices.0), at(known, e.vertices.1)),
        uses: e.uses.map(u => { ..u, face: u.face + f0, }),
      })
    }
    segments.append(p.segments)
  }
  let brep : @brep.Brep = {
    version: @brep.VERSION,
    tolerance,
    regions: [{ shells: Array::makei(shells.length(), i => i), void_: false, }],
    shells,
    faces,
    edges,
    vertices,
  }
  brep.validate_built() catch {
    e => raise Failed("the result is no valid body: \{e}")
  }
  { brep, segments, }
}
