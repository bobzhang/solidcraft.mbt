// Surfaces swept from chains of curves. After `sweep_sheet_with`, `sweep_sheet_whole_curves` and
// `cornered` of crates/kernel-solidcore/src/surfaces.rs. New in this port: the walls along each
// line and arc of the path are the extrusion's and the revolution's, built to end in the mitre
// planes of the path's corners, and those along a spline are the solid sweep's.

///|
/// A swept surface, and for each of its faces the segments it runs over, counted on through the
/// chains; none where the original finds no segment, past the first piece of a smooth stretch.
pub(all) struct Walls {
  brep : @brep.Brep
  segments : Array[Array[Int32]]
}

///|
fn sheet_trouble(e : @surfaces.SurfacesError) -> LoftError {
  match e {
    Refused(why) | Unfit(why) | NotCovered(why) =>
      Unsupported("a stretch of the path: \{why}")
    Broken(why) => Failed(why)
  }
}

///|
/// Two lines of the path that run on from each other are one.
fn joined_legs(legs : Array[Leg]) -> Array[Leg] {
  let out : Array[Leg] = []
  for g in legs {
    if out.last() is Some(last) &&
      last.arc is None &&
      g.arc is None &&
      last.leaving.cross(g.leaving).len() <= 1.0e-12 &&
      last.leaving.dot(g.leaving) > 0.0 &&
      distance(last.finish, g.start) <= 1.0e-7 {
      ignore(out.pop())
      out.push({
        ..last,
        finish: g.finish,
        length: distance(last.start, g.finish),
      })
    } else {
      out.push(g)
    }
  }
  out
}

///|
/// The walls of `chain` along the leg, from the plane where it starts.
fn Leg::sheet(
  self : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Walls raise LoftError {
  let normal = plane.normal()
  let along = normal.dot(self.leaving)
  let square = normal.cross(self.leaving).len() <= 1.0e-9 * normal.len()
  if self.arc is None && !square {
    // leaning on the path: the profile moved along it as it is
    if along.abs() < 1.0e-6 && (chain.length() > 1 || chain_closes(chain)) {
      raise Unsupported("a profile whose plane the path runs in")
    }
    let joins = chain.mapi((i, s) => i > 0 && one_curve(chain[i - 1], s))
    let end = {
      ..plane,
      origin: plane.origin + self.leaving.scale(self.length),
    }
    let made = loft_sheet([
      Planar(plane~, segs=chain, joins~),
      Planar(plane=end, segs=chain, joins~),
    ])
    let segments = made.segments.map(s => {
      match s {
        [a, b] if a == b => a
        _ => []
      }
    })
    if segments.iter().any(s => s.is_empty()) {
      raise Unsupported(
        "an aslant sweep whose walls don't follow the profile's sides",
      )
    }
    return { brep: made.brep, segments, }
  }
  let made = try {
    match self.arc {
      None => {
        let (from, to) = if along > 0.0 {
          (0.0, self.length)
        } else {
          (-self.length, 0.0)
        }
        @surfaces.extrude_sheet(plane, [chain], from, to, one_curve~)
      }
      Some((o, axis, _, turn)) => {
        guard axis.dot(normal).abs() <= 1.0e-9 &&
          (o - plane.origin).dot(normal).abs() <=
          1.0e-9 * (1.0 + distance(o, plane.origin)) else {
          raise @surfaces.SurfacesError::NotCovered(
            "a bend aslant to the profile",
          )
        }
        let c = o - plane.origin
        @surfaces.revolve_sheet(
          plane,
          [chain],
          v2(c.dot(plane.x), c.dot(plane.y)),
          v2(axis.dot(plane.x), axis.dot(plane.y)),
          0.0,
          // a positive angle turns towards the plane's normal
          if along > 0.0 {
            turn
          } else {
            -turn
          },
          one_curve~,
        )
      }
    }
  } catch {
    e => raise sheet_trouble(e)
  }
  {
    brep: made.body,
    segments: made.faces.map(f => {
      let own = []
      for origin in f.origins {
        if origin is Profile(segment~) {
          own.push(segment)
        }
      }
      own
    }),
  }
}

///|
/// The bodies sewn into one, each face with the segments it had.
fn sewn_walls(parts : Array[Walls]) -> Walls raise LoftError {
  if parts is [only] {
    return only
  }
  let made = @surfaces.stitch(parts.map(p => p.brep), 1.0e-6) catch {
    e => raise sheet_trouble(e)
  }
  let segments = []
  for f in made.faces {
    guard f.origins is [Face(operand~, face~)] &&
      parts.get(operand) is Some(part) &&
      part.segments.get(face) is Some(own) else {
      raise Failed("a wall without an origin")
    }
    segments.push(own)
  }
  { brep: made.body, segments, }
}

///|
/// The walls of one chain along the legs of `route`, sewn at every joint.
fn sewn_along(parts : Array[Walls], route : Route) -> Walls raise LoftError {
  let made = sewn_walls(parts)
  let mut due = 0
  for p in parts {
    due = due + p.brep.edges.length()
  }
  let joints = parts.length() -
    (if route.closed && parts.length() > 1 { 0 } else { 1 })
  // at each joint every wall's end is one edge with the next one's
  guard made.brep.edges.length() ==
    due - joints * at(parts, 0).brep.faces.length() else {
    raise Failed("walls that don't meet at the joints of the path")
  }
  made
}

///|
/// Refuses a line of the path too short for the mitres at its ends.
fn refuse_short(
  g : Leg,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  before : Passing?,
  after : Passing?,
) -> Unit raise LoftError {
  if g.arc is Some(_) {
    return
  }
  let d = g.leaving
  for q in hull_of({ outer: { segs: chain, }, holes: [], }) {
    let p = plane.to_world(q)
    let left = g.length +
      ahead(after, p + d.scale(g.length), d) -
      ahead(before, p, d)
    if !(left > 2.0 * BODY_TOL) {
      raise Unsupported(
        "a line of the path too short for the mitres at its ends",
      )
    }
  }
}

///|
/// Thin outlines with the open `chain` along one side, and for each of their segments the
/// chain's it is.
fn beside(chain : Array[@values.Seg2]) -> Array[(@values.Loop2, Array[Int32?])] {
  let mut length = 0.0
  for s in chain {
    length = length + seg_length(s)
  }
  let out = []
  for part in [0.02, 0.002] {
    for left in [true, false] {
      let t = part * length
      let regions = @thin.thin_wall_regions(
        [chain],
        if left {
          t
        } else {
          0.0
        },
        if left {
          0.0
        } else {
          t
        },
      ) catch {
        _ => continue
      }
      guard regions is [{ region: { outer, holes: [], }, .. }] else { continue }
      let near = (a : @values.Vec2, b : @values.Vec2) => {
        (a.x - b.x).abs() <= 1.0e-9 && (a.y - b.y).abs() <= 1.0e-9
      }
      let own = outer.segs.map(s => {
        chain.search_by(c => {
          let (a, b) = (seg_start(c), seg_end(c))
          let (p, q) = (seg_start(s), seg_end(s))
          ((near(a, p) && near(b, q)) || (near(a, q) && near(b, p))) &&
          near(seg_point(c, 0.5), seg_point(s, 0.5))
        })
      })
      if own.filter(k => k is Some(_)).length() == chain.length() {
        out.push((outer, own))
      }
    }
  }
  out
}

///|
/// The walls of the solid sweep of `outline` along a path with a spline over the segments that
/// `own` numbers.
fn solid_walls(
  plane : @values.Plane,
  outline : @values.Loop2,
  path : Array[@dress.PathPiece],
  own : Array[Int32?],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Walls raise LoftError {
  let made = @dress.sweep(
    plane,
    { outer: outline, holes: [], },
    path,
    folding=false,
    parted=(a, b) => !one_curve(a, b),
  ) catch {
    Refused(m) | NotCovered(m) => raise Unsupported(m)
    Broken(m) => raise Failed(m)
  }
  let segments = []
  let open = @surfaces.open_sheet(made.body, i => {
    match made.faces.get(i) {
      Some(Side(segment~, piece~)) if own.get(segment) is Some(Some(k)) => {
        segments.push(if piece == 0 { [k] } else { [] })
        Some({
          origins: [Profile(segment=segments.length() - 1)],
          change: Generated,
        })
      }
      _ => None
    }
  }) catch {
    e => raise sheet_trouble(e)
  }
  {
    brep: open.body,
    segments: open.faces.map(f => {
      match f.origins {
        [Profile(segment=k)] => segments[k]
        _ => []
      }
    }),
  }
}

///|
/// The walls of a chain along a path with a spline.
fn spline_walls(
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  path : Array[@dress.PathPiece],
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Walls raise LoftError {
  let n = chain.length()
  if chain_closes(chain) {
    return if loop_area(chain) > 0.0 {
      solid_walls(
        plane,
        { segs: chain, },
        path,
        Array::makei(n, k => Some(k)),
        one_curve,
      )
    } else {
      solid_walls(
        plane,
        { segs: chain.rev().map(seg_reversed), },
        path,
        Array::makei(n, k => Some(n - 1 - k)),
        one_curve,
      )
    }
  }
  let mut why = LoftError::Unsupported(
    "an open chain without room beside it, along a spline path",
  )
  for one in beside(chain) {
    return solid_walls(plane, one.0, path, one.1, one_curve) catch {
      e => {
        why = e
        continue
      }
    }
  }
  raise why
}

///|
/// The surface swept from `chains` of segments on `plane`, each open or closed, along `path`
/// (segments end to end, as `@dress.chain_path` gives them), turning with it: a wall for each
/// segment along each line and arc, with no caps; at a corner of the path they meet in its
/// mitre. A profile drawn part way along the path is taken back to its start. `one_curve(s, t)`
/// says that `t` carries on the free-form curve of `s`: they make one wall.
pub fn sweep_sheet(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@dress.PathPiece],
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
) -> Walls raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  guard !chains.is_empty() &&
    chains.length() <= 10_000 &&
    chains.iter().all(c => c.length() >= 1 && c.length() <= 4096) else {
    raise Invalid("pick the curves or profiles to sweep")
  }
  let bodies = []
  let mut first = 0
  let counted = (w : Walls, first : Int32) => {
    ..w,
    segments: w.segments.map(s => s.map(k => k + first)),
  }
  guard legs_of(path) is Some(legs) else {
    for chain in chains {
      bodies.push(counted(spline_walls(plane, chain, path, one_curve), first))
      first = first + chain.length()
    }
    return sewn_walls(bodies)
  }
  for i in 1..<legs.length() {
    ignore(joint_of(legs[i - 1], legs[i]))
  }
  let legs = joined_legs(legs)
  let head = at(legs, 0)
  // the original takes the profile back along the path's first smooth stretch
  let run = [head]
  for i in 1..<legs.length() {
    if joint_of(legs[i - 1], legs[i]).corner {
      break
    }
    run.push(legs[i])
  }
  let plane = at_path_start(
    plane,
    { outer: { segs: chains.flatten(), }, holes: [], },
    run,
  )
  if (head.start - plane.origin).dot(plane.normal()).abs() > 1.0e-7 {
    raise Unsupported("a profile drawn ahead of its path or behind it")
  }
  let route = route_of(plane, legs)
  for chain in chains {
    let parts = []
    for i, g in route.legs {
      let (before, after) = (route.joints[i], route.joints[i + 1])
      let here = route.planes[i]
      refuse_short(g, here, chain, before, after)
      let made = g.sheet(here, chain, one_curve)
      let brep = match g.arc {
        None => {
          let part : Part = { brep: made.brep, origins: [], }
          part.mitred(g, before, after).brep
        }
        Some(_) => made.brep
      }
      // the original finds the walls' segments where a smooth stretch starts
      let starts = match before {
        None => true
        Some(j) => j.corner || i == 0
      }
      parts.push(
        counted(
          {
            brep,
            segments: if starts {
              made.segments
            } else {
              made.segments.map(_ => [])
            },
          },
          first,
        ),
      )
    }
    first = first + chain.length()
    bodies.push(sewn_along(parts, route))
  }
  sewn_walls(bodies)
}

///|
/// `sweep_sheet` along curves in space, where each lies in a plane.
pub fn sweep_sheet_along(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@geom.PathSpan],
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
) -> Walls raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  guard all_drawn(path) is Some(pieces) else {
    raise Unsupported("a surface swept along a spline in space")
  }
  sweep_sheet(plane, chains, pieces, one_curve~)
}
