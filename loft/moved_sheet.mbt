// After `swept_sheet` of crates/kernel-solidcore/src/surfaces.rs with the frame of `SweepOrientation::Parallel`
// (`SweepFrame::Translate`): curves that only move along a path and don't turn with it.

///|
/// The surface left by `chains` of segments on `plane`, open or closed, moved along `path` as they are drawn:
/// a wall for each curve along each piece of the path, the exact sum of the two. Along more than one line,
/// curves that run on into each other smoothly make one wall. Only the walls along the first piece of the path
/// have segments. Flat walls are planes along one line only. `one_curve` is `sweep_sheet`'s.
///
/// Round a corner of the path the original sews the walls of each stretch after cutting them with no planes, a
/// tool its kernel refuses: `no faces`, SolidCraft 0.70.0's words for every such sweep; the reason after them is ours.
pub fn sweep_sheet_parallel(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@geom.PathSpan],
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
  if smooth_runs(path).length() > 1 {
    raise Invalid(
      "no faces: curves kept parallel can't follow a path round a corner",
    )
  }
  let (pieces, _) = moving_pieces(path)
  let straight = one_line(path) is Some(_)
  let start = at(path, 0).start()
  let parts : Array[Walls] = []
  let mut first = 0
  for chain in chains {
    let curves : Array[Array[Run]] = []
    for i, s in chain {
      let run : Run = {
        curve: segment_curve(plane, s, false),
        numbers: [first + i],
      }
      if i > 0 &&
        (
          one_curve(chain[i - 1], s) ||
          (!straight && swept_as_one(chain[i - 1], s))
        ) {
        at(curves, curves.length() - 1).push(run)
      } else {
        curves.push([run])
      }
    }
    first = first + chain.length()
    let whole = curves.map(own => {
      let run : Run = {
        curve: joined_runs(own),
        numbers: own.map(x => at(x.numbers, 0)),
      }
      run
    })
    for i, piece in pieces {
      for run in whole {
        let run = if i == 0 { run } else { { ..run, numbers: [], } }
        let wall = moved_wall(run, piece.0, start)
        parts.push(
          if straight {
            wall
          } else {
            // a net there even where it is flat: neighbours in one plane count as two
            {
              ..wall,
              brep: { ..wall.brep, faces: wall.brep.faces.map(as_net), },
            }
          },
        )
      }
    }
  }
  sewn_walls(parts)
}

///|
/// The wall of one curve moved along another, from where it is when the path is at `start`. It faces the way
/// the curve runs crossed with the way along the path.
fn moved_wall(
  run : Run,
  along : SectionCurve,
  start : @values.Vec3,
) -> Walls raise LoftError {
  let moved = (h : @geom.HPoint) => {
    let by = v3(h.x, h.y, h.z) - start.scale(h.w)
    run.curve.points.map(p => {
      hp(
        h.w * p.x + p.w * by.x,
        h.w * p.y + p.w * by.y,
        h.w * p.z + p.w * by.z,
        h.w * p.w,
      )
    })
  }
  let skin : Skin = {
    u_degree: along.degree,
    v_degree: run.curve.degree,
    u_knots: along.knots.map(u => u / at(along.knots, along.knots.length() - 1)),
    v_knots: run.curve.knots,
    rows: along.points.map(moved),
  }
  let up = h_point(at(along.points, 1)) - h_point(at(along.points, 0))
  let sections = [along.first(), along.last()].map(p => {
    let carry = { ..Carry::still(), t: p - start, }
    let section : Section = {
      origin: p,
      normal: up,
      loops: [[{ ..run, curve: carry.curve(run.curve), }]],
    }
    section
  })
  let made = open_walls(sections, skin, Some(up))
  { brep: made.brep, segments: made.segments.map(s => at(s, 0)), }
}

///|
/// The surface left by `chains` of segments on `plane`, open or closed, carried along the smooth `path` as
/// `control` says (`swept_stations`): each chain a skin through its places along the path, one wall between two
/// creases. The profile stays where it is drawn, and the ends are open, those of a closed path too.
pub fn sweep_sheet_controlled(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  path : Array[@geom.PathSpan],
  control : SweepControl,
) -> Walls raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  guard !chains.is_empty() &&
    chains.length() <= 10_000 &&
    chains.iter().all(c => c.length() >= 1 && c.length() <= 4096) else {
    raise Invalid("pick the curves or profiles to sweep")
  }
  control.check()
  if smooth_runs(path).length() > 1 {
    raise Unsupported(
      "a twist, an end scale, a direction or guide rails along a path with corners",
    )
  }
  if control.orientation is Parallel && control.rails.is_empty() {
    refuse_lying_along(plane, path)
  }
  let (points, ways) = control.sheet_samples(path)
  let n = points.length() - 1
  let maps = control.stations(points, ways)
  let parts : Array[Walls] = []
  let mut first = 0
  for chain in chains {
    let runs = [
      chain.mapi((i, s) => {
        let run : Run = {
          curve: segment_curve(plane, s, false),
          numbers: [first + i],
        }
        run
      }),
    ]
    first = first + chain.length()
    let sections = maps.map(m => section_at(runs, plane, m))
    let row = compatible(sections.map(s => joined_runs(at(s.loops, 0))))
    let skin = skin_through(row, 3, chord_params(row, false), None, None).refined()
    // facing along the skin's own normal
    let made = open_walls([sections[0], sections[n]], skin, None)
    parts.push({ brep: made.brep, segments: made.segments.map(s => at(s, 0)), })
  }
  sewn_walls(parts)
}

///|
/// The point and unit direction at `f` (0 to 1) of a segment's parameter.
fn at_parameter(
  s : @geom.PathSpan,
  f : Double,
) -> (@values.Vec3, @values.Vec3)? {
  if s is (Line(..) | Arc(..)) {
    return s.along(f)
  }
  guard s.space_bezier() is Some(b) &&
    b.point(f) is Some(p) &&
    b.derivative(f) is Some(d) &&
    unit3(d) is Some(t) else {
    return None
  }
  Some((p, t))
}

///|
/// The points and unit directions a sheet's sections are at: one for every degree the path and the twist turn,
/// spread by length from segment to segment and by the parameter within one (`turn_of`, `samples`).
fn SweepControl::sheet_samples(
  self : SweepControl,
  path : Array[@geom.PathSpan],
) -> (Array[@values.Vec3], Array[@values.Vec3]) raise LoftError {
  let mut turn = 0.0
  for s in path {
    turn = turn +
      (match s {
        Line(..) => 0.0
        Arc(angle~, ..) => angle.abs()
        _ => {
          let ways : Array[@values.Vec3] = []
          for i in 0..<=TURN_SAMPLES {
            if at_parameter(s, i.to_double() / TURN_SAMPLES.to_double())
              is Some((_, t)) {
              ways.push(t)
            }
          }
          let mut sum = 0.0
          for i in 1..<ways.length() {
            sum = sum +
              @det.atan2(
                ways[i - 1].cross(ways[i]).len(),
                ways[i - 1].dot(ways[i]),
              )
          }
          sum
        }
      })
  }
  let mut most = 0
  for r in self.rails {
    if r.length() > most {
      most = r.length()
    }
  }
  let steps = fmin(
    ((turn + self.twist.abs()) / (PI / 180.0)).ceil(),
    MAX_STATIONS.to_double(),
  ).to_int()
  let steps = if steps > most - 1 { steps } else { most - 1 }
  let n = steps.max(MIN_STATIONS).min(MAX_STATIONS)
  let lengths = path.map(s => s.length().unwrap_or(0.0))
  let total = sum_of(lengths)
  if !(total > 1.0e-12) {
    raise Invalid("the sweep path has no length")
  }
  let points : Array[@values.Vec3] = []
  let ways : Array[@values.Vec3] = []
  for i in 0..<=n {
    let mut left = total * i.to_double() / n.to_double()
    let mut k = 0
    while k + 1 < path.length() && left > lengths[k] {
      left = left - lengths[k]
      k = k + 1
    }
    let f = clamp(left / fmax(lengths[k], 1.0e-300), 0.0, 1.0)
    guard at_parameter(path[k], f) is Some((p, t)) else {
      raise Invalid("a path segment has no direction")
    }
    points.push(p)
    ways.push(t)
  }
  (points, ways)
}

///|
/// Samples of a segment's parameter its turn is read from.
const TURN_SAMPLES : Int32 = 64
