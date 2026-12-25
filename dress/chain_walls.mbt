// New in this port, not ported: rounds and chamfers of a chain of edges that ends at a wall smaller
// than the blend, as at a shallow step or notch across the edge. The original's blend executives
// (solidcore-blend) carry the wall on and stop the blend there; here the body beyond the wall is
// taken out in a small box, the chain blended up to the wall it has then, and the box's part put
// back. to_walls.mbt has it for edges by themselves.
//
// What SolidCraft's own app does with a round there was found by asking it (packs 451300, ask/si):
// - an arc of the round's own radius next to the edge that ends at the wall is left out, "removed
//   by the larger round": the two rounds beside it run on past it, and three cylinders meet there
//   instead of a ball;
// - with one arc in the chain and such a wall at both of its ends, a round between the arc's
//   distance from its sharp corner and its radius is refused, a chamfer isn't;
// - a round a little smaller than an arc is refused, how little isn't known;
// - so is a round at a wall nearly as deep as its radius (0.91 of it is built, 0.95 not), and a blend at two walls that meet, one of them less than half as deep (`stops_at`).

///|
/// A flat wall square to the chain at one of its ends, facing away from it, whose sides are
/// shorter there than the blend is wide.
priv struct ShortWall {
  /// The end's vertex, the wall's face, and the way out through it.
  vertex : Int32
  face : Int32
  out : @values.Vec3
  strip : Strip
  /// How long its shortest side there is, of the blend's width along it.
  share : Double
  /// Whether one of its sides there ends nearly as far off as that, or its far corner is on the
  /// blend.
  nearly : Bool
}

///|
fn Draft::short_walls(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[ShortWall] raise DressError {
  let corners = self.corners()
  let found : Array[ShortWall] = []
  for c in cuts {
    guard self.convex(c.1) == Some(true) else { continue }
    let e = at(self.edges, c.1)
    guard e.curve is Line(..) else { continue }
    let (a, b) = self.edge_faces(c.1)
    let point = (v : Int32) => at(self.vertices, v).point
    let way = unit_of(point(e.ends.1) - point(e.ends.0))
    for end in [(e.ends.1, way), (e.ends.0, -way)] {
      let (v, out) = end
      if cuts
        .iter()
        .any(k => {
          k.1 != c.1 &&
          (self.edges[k.1].ends.0 == v || self.edges[k.1].ends.1 == v)
        }) {
        continue
      }
      for h in at(corners, v) {
        guard h.0 != a &&
          h.0 != b &&
          at(self.faces, h.0).surface is Plane(..) &&
          self.flat_face(h.0).1.dot(out) > 1.0 - 1.0e-12 else {
          continue
        }
        let strip = strip_of(self, c.0, c.1, c.2, None)
        let mut share = 1.0
        let mut nearly = false
        let sides : Array[Double] = []
        for side in [h.1, h.2] {
          let s = at(self.edges, side)
          let far = if s.ends.0 == v { s.ends.1 } else { s.ends.0 }
          let along = point(far) - point(v)
          // (an edge that runs on smoothly from there, as into an arc, is no end of the wall)
          let mut goes_on = false
          for i, other in self.edges {
            if i != side &&
              (other.ends.0 == far || other.ends.1 == far) &&
              other.ends.0 != other.ends.1 &&
              (other.leaving(far) + s.leaving(far)).len() < 1.0e-6 {
              goes_on = true
            }
          }
          for k in [(strip.into.0, strip.back.0), (strip.into.1, strip.back.1)] {
            if along.cross(k.0).len() < 1.0e-9 * (1.0 + along.len()) &&
              along.dot(k.0) > 0.0 &&
              along.len() < k.1 - 1.0e-7 {
              share = fmin(share, along.len() / k.1)
              nearly = nearly ||
                (
                  c.2 is Round(_) &&
                  !goes_on &&
                  along.len() > (0.91 + 1.0e-9) * k.1
                )
              sides.push(along.len() / k.1)
            }
          }
        }
        if sides is [x, y] {
          let over = match c.2 {
            Round(_) => @det.hypot(1.0 - x, 1.0 - y) - 1.0
            Flat(_, _) => x + y - 1.0
          }
          nearly = nearly || over.abs() < 1.0e-6
        }
        if share < 1.0 {
          found.push({ vertex: v, face: h.0, out, strip, share, nearly, })
        }
      }
    }
  }
  found
}

///|
/// The chain `cuts` blended by `blend` up to the walls it ends at.
fn blend_chain_to_walls(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let walls = draft.short_walls(cuts)
  guard !walls.is_empty() else { raise too_large() }
  let arcs : Array[(Int32, Int32, Double)] = []
  let alike : Array[(Int32, Int32, Double)] = []
  for c in cuts {
    if at(draft.edges, c.1).curve is Circle(radius~, ..) {
      arcs.push((c.0, c.1, radius))
      guard c.2 is Round(r) && draft.round_ridge(c.1) is Some(_) else {
        continue
      }
      if (radius - r).abs() <= 1.0e-9 * r {
        // the one next to a wall alone: one further along the chain gets its ball
        let ends = at(draft.edges, c.1).ends
        if walls
          .iter()
          .any(w => {
            let last = draft.edges[w.strip.edge].ends
            [last.0, last.1].contains(ends.0) ||
            [last.0, last.1].contains(ends.1)
          }) {
          alike.push((c.0, c.1, radius))
        }
      } else if r < radius && r > 0.9 * radius {
        raise too_large()
      }
    }
  }
  guard draft.stops_at(walls) else { raise too_large() }
  if walls.length() > 1 && arcs is [arc] && at(cuts, 0).2 is Round(r) {
    // (asked of square corners alone)
    let (a, b) = at(draft.edges, arc.1).ends
    let across = (at(draft.vertices, a).point - at(draft.vertices, b).point).len()
    let corner = arc.2 * (1.0 - @det.cos(0.25 * PI))
    guard (across - arc.2 * 2.0.sqrt()).abs() < 1.0e-6 &&
      (r < corner - 1.0e-6 || r > arc.2 + 1.0e-6) else {
      raise too_large()
    }
  }
  let warning = if alike.is_empty() {
    warning
  } else {
    let places = alike.map(a => {
      let p = draft.edges[a.1].middle()
      "(\{shown_mm(p.x)}, \{shown_mm(p.y)}, \{shown_mm(p.z)})"
    })
    let said = if places is [one] {
      "the edge at \{one} was removed by the larger round, so it is not rounded"
    } else {
      "the edges at \{places.join(", ")} were removed by the larger round, so they are not rounded"
    }
    if warning == "" {
      said
    } else {
      warning + "; " + said
    }
  }
  let middles = [ for a in alike => draft.edges[a.1].middle() ]
  draft.blend_past_walls(body, cuts, warning, (b, c) => {
    blend_less_arcs(b, c, middles, warning, blend)
  })
}

///|
/// Whether SolidCraft's app stops a blend at these walls: no round at one nearly as deep as its
/// radius, nothing at one whose far corner is on the blend, and none at two that meet, as those of crossing slots, one of them less than half as
/// deep as the blend.
fn Draft::stops_at(
  self : Draft,
  walls : Array[ShortWall],
) -> Bool raise DressError {
  for w in walls {
    if w.nearly {
      return false
    }
  }
  if walls is [a, b] &&
    a.face != b.face &&
    fmin(a.share, b.share) < 0.5 + 1.0e-6 {
    let edges : Array[Int32] = []
    for l in at(self.faces, a.face).loops {
      for q in l {
        edges.push(q.edge)
      }
    }
    for l in at(self.faces, b.face).loops {
      if l.iter().any(q => edges.contains(q.edge)) {
        return false
      }
    }
  }
  true
}

///|
/// `stops_at` for the walls of `cuts`; where they can't be told, nothing is known against them.
fn stops_short(body : @brep.Brep, cuts : Array[(Int32, Int32, Cut)]) -> Bool {
  try {
    let draft = Draft::hollow(body)
    draft.stops_at(draft.short_walls(cuts))
  } catch {
    _ => true
  }
}

///|
/// The cylinder's face beside an arc of a flat face's rim that the material is inside of.
fn Draft::round_ridge(self : Draft, edge : Int32) -> Int32? raise DressError {
  let (a, b) = self.edge_faces(edge)
  let (wall, flat) = if at(self.faces, a).surface is Cylinder(..) {
    (a, b)
  } else {
    (b, a)
  }
  if at(self.faces, wall).surface is Cylinder(..) &&
    at(self.faces, wall).forward &&
    at(self.faces, flat).surface is Plane(..) &&
    self.convex(edge) == Some(true) {
    Some(wall)
  } else {
    None
  }
}

///|
/// The chain blended by `blend` with a box taken out of the body beyond each short wall in turn.
fn Draft::blend_past_walls(
  self : Draft,
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let walls = self.short_walls(cuts)
  guard walls.get(0) is Some(wall) else { return blend(body, cuts) }
  let s = wall.strip
  let out = wall.out
  let x = s.into.0
  let y = out.cross(x)
  let from = at(self.vertices, wall.vertex).point
  // the section's extent, with room round it that no feature is likely to end at
  let spots = [
    v2(0.0, 0.0),
    v2(s.back.0, 0.0),
    v2(s.into.1.dot(x) * s.back.1, s.into.1.dot(y) * s.back.1),
  ]
  let mut x0 = 0.0
  let mut x1 = 0.0
  let mut y0 = 0.0
  let mut y1 = 0.0
  for p in spots {
    x0 = fmin(x0, p.x)
    x1 = fmax(x1, p.x)
    y0 = fmin(y0, p.y)
    y1 = fmax(y1, p.y)
  }
  let wide = fmax(s.back.0, s.back.1)
  let (m, k) = (0.413 * wide, 0.371 * wide)
  let box = @extrude.extrude_region(
    { origin: from, x, y, },
    {
      outer: @values.Loop2::polygon([
        v2(x0 - m, y0 - m),
        v2(x1 + m, y0 - m),
        v2(x1 + m, y1 + m),
        v2(x0 - m, y1 + m),
      ]),
      holes: [],
    },
    0.0,
    k,
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the walls of a blend: \{m}")
  }
  let part = (op : @boolean.Op) => {
    let (made, from) = combined(body, box.brep, op)
    let kinds : Array[ToolFace] = []
    for o in from {
      match o {
        [(0, i), ..] => kinds.push(Carried(i))
        [(1, i), ..] =>
          kinds.push(
            if at(box.origins, i) is StartCap {
              Wall(wall.face)
            } else {
              Air
            },
          )
        _ => raise Broken("a face of no origin")
      }
    }
    (made, kinds)
  }
  blend_on_part(cuts, warning, self, part(Difference), part(Intersection), (
    b,
    c,
  ) => {
    let next = Draft::hollow(b)
    guard next.short_walls(c).length() < walls.length() else {
      raise too_large()
    }
    next.blend_past_walls(b, c, warning, blend)
  })
}

///|
/// The chain blended by `blend`, but for the arcs with their middles at `middles`: the body has its
/// sharp corners back there while the edges beside them are rounded, and those are rounded after.
fn blend_less_arcs(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  middles : Array[@values.Vec3],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  for c in cuts {
    let middle = at(draft.edges, c.1).middle()
    guard c.2 is Round(r) &&
      middles.iter().any(m => (m - middle).len() < 1.0e-9 * (1.0 + m.len())) &&
      draft.round_ridge(c.1) is Some(wall) else {
      continue
    }
    return draft.blend_less_arc(body, cuts, c, wall, r, middles, warning, blend)
  }
  blend(body, cuts)
}

///|
fn Draft::blend_less_arc(
  self : Draft,
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  arc : (Int32, Int32, Cut),
  wall : Int32,
  r : Double,
  middles : Array[@values.Vec3],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let no = () => NotCovered("an arc that a round of its own radius runs over")
  let (a, b) = self.edge_faces(arc.1)
  let flat = if a == wall { b } else { a }
  let (_, n) = self.flat_face(flat)
  let e = at(self.edges, arc.1)
  guard e.curve is Circle(frame~, ..) else { raise no() }
  let c = frame.origin
  let p = at(self.vertices, e.ends.0).point
  let q = at(self.vertices, e.ends.1).point
  let mid = e.middle()
  let half = @det.atan2(
    0.5 * (q - p).len(),
    (p + (q - p).scale(0.5) - c).dot(unit_of(mid - c)),
  )
  guard half < 0.45 * PI else { raise no() }
  let tip = c + unit_of(mid - c).scale(r / @det.cos(half))
  // the sharp corner's column, a little deeper than the rounds
  let deep = 1.417 * r
  let x = unit_of(p - c)
  let y = n.cross(x)
  let on = (p : @values.Vec3) => v2((p - c).dot(x), (p - c).dot(y))
  let turn = if on(q).y > 0.0 { 2.0 * half } else { -2.0 * half }
  let column = @extrude.extrude_region(
    { origin: c, x, y, },
    {
      outer: {
        segs: [
          Arc(center=v2(0.0, 0.0), radius=r, start=0.0, sweep=turn),
          Line(a=on(q), b=on(tip)),
          Line(a=on(tip), b=on(p)),
        ],
      },
      holes: [],
    },
    -deep,
    0.0,
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("a sharp corner: \{m}")
  }
  let (sharp, from) = combined(body, column.brep, Union)
  let mine : Array[Int32?] = from.map(o => {
    match o {
      [(0, i), ..] => Some(i)
      _ => None
    }
  })
  let now = Draft::hollow(sharp)
  let (v0, _) = self.measure()
  let (v1, _) = Draft::of(column.brep).measure()
  let (v, _) = now.measure()
  guard (v - v0 - v1).abs() <= 1.0e-9 * v else { raise no() }
  let here : Array[(Int32, Int32, Cut)] = []
  let was : Array[Int32] = []
  for k in cuts {
    if k.1 == arc.1 {
      continue
    }
    let middle = at(self.edges, k.1).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if e.distance(middle) < 1.0e-9 * (1.0 + middle.len()) {
        guard found is None else { raise no() }
        found = Some(i)
      }
    }
    guard found is Some(i) else { raise no() }
    here.push((k.0, i, k.2))
    was.push(k.1)
  }
  // its edge, and the round of that
  let low = tip - n.scale(0.5 * deep)
  let mut upright : Int32? = None
  for i, e in now.edges {
    if e.curve is Line(..) && e.distance(low) < 1.0e-9 * (1.0 + low.len()) {
      upright = Some(i)
    }
  }
  guard upright is Some(upright) else { raise no() }
  let s = strip_of(now, arc.0, upright, Round(r), None)
  guard !s.concave && (s.length - deep).abs() < 1.0e-7 * (1.0 + deep) else {
    raise no()
  }
  let prism : Prism = {
    pick: s.pick,
    edge: s.edge,
    start: s.start,
    d: s.d,
    outline: slice_of(s).outline(s.cut),
    bounds: [],
    ends: [],
    capped: false,
  }
  let (tool, kinds) = if s.d.dot(n) > 0.0 {
    prism.body(0.0, s.length + r)
  } else {
    prism.body(-r, s.length)
  }
  let made = blend_less_arcs(sharp, here, middles, warning, blend)
  let (whole, from) = combined(made.body, tool, Difference)
  let faces : Array[FaceFrom] = []
  for o in from {
    faces.push(
      match o {
        [(0, i), ..] =>
          match at(made.faces, i) {
            Operand(k) => {
              guard at(mine, k) is Some(k) else { raise no() }
              Operand(k)
            }
            Blend(edge~, pick~) => {
              guard place_of(here, h => h.1 == edge) is Some(k) else {
                raise Broken("a blend without its edge")
              }
              Blend(edge=was[k], pick~)
            }
            _ => raise no()
          }
        [(1, i), ..] if at(kinds, i) is Round_ => Operand(wall)
        _ => raise no()
      },
    )
  }
  let after = Draft::of(whole)
  after.check_joined()
  whole.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: whole, faces, warning, }
}
