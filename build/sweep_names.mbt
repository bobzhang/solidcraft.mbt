// Which walls of a sweep round corners its profile names. Ported from the naming of
// `cornered`, `segment_seeds`, `carried_along`, `smooth_runs` and `roles` of
// `crates/kernel-solidcore/src/smlib_sweeps.rs`: past the first run a wall is known by the
// middle of its profile curve carried half way along the run, so a wall the mitres cut that
// point off has no name of its own.

///|
/// A line or an arc of a path in space.
priv struct Stretch {
  start : @values.Vec3
  finish : @values.Vec3
  leaving : @values.Vec3
  arriving : @values.Vec3
  length : Double
  /// An arc's centre and unit axis, and its angle (positive about the axis).
  arc : (@values.Vec3, @values.Vec3, Double)?
}

///|
/// `v` turned by `angle` about the unit `k`.
fn turned_about(
  v : @values.Vec3,
  k : @values.Vec3,
  angle : Double,
) -> @values.Vec3 {
  let c = @det.cos(angle)
  let s = @det.sin(angle)
  v.scale(c) + k.cross(v).scale(s) + k.scale(k.dot(v) * (1.0 - c))
}

///|
fn line_stretch(a : @values.Vec3, b : @values.Vec3) -> Stretch? {
  guard (b - a).normalized() is Some(d) else { return None }
  Some({
    start: a,
    finish: b,
    leaving: d,
    arriving: d,
    length: (b - a).len(),
    arc: None,
  })
}

///|
fn arc_stretch(
  a : @values.Vec3,
  center : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> Stretch? {
  guard axis.normalized() is Some(k) else { return None }
  let out = a - center
  let finish = turned_about(out, k, angle)
  let way = if angle < 0.0 { -1.0 } else { 1.0 }
  guard k.cross(out).scale(way).normalized() is Some(leaving) &&
    k.cross(finish).scale(way).normalized() is Some(arriving) else {
    return None
  }
  Some({
    start: a,
    finish: center + finish,
    leaving,
    arriving,
    length: out.len() * angle.abs(),
    arc: Some((center, k, angle)),
  })
}

///|
/// The path's lines and arcs; `None` when it has another curve.
fn Route::stretches(self : Route) -> Array[Stretch]? {
  let out = []
  match self {
    Drawn(path) =>
      for p in path {
        let made = match p.seg {
          Line(a~, b~) => line_stretch(p.plane.to_world(a), p.plane.to_world(b))
          Arc(center~, sweep~, ..) =>
            arc_stretch(
              p.plane.to_world(@geom.seg_point_at(p.seg, 0.0)),
              p.plane.to_world(center),
              p.plane.normal(),
              sweep,
            )
          _ => None
        }
        guard made is Some(made) else { return None }
        out.push(made)
      }
    Spatial(path) =>
      for s in path {
        let made = match s {
          Line(a~, b~) => line_stretch(a, b)
          Arc(a~, center~, axis~, angle~) => arc_stretch(a, center, axis, angle)
          _ => None
        }
        guard made is Some(made) else { return None }
        out.push(made)
      }
  }
  Some(out)
}

///|
/// `q` carried the length `along` by the run, straight on before its start and past its end.
fn carried_along(
  run : ArrayView[Stretch],
  q : @values.Vec3,
  along : Double,
) -> @values.Vec3 {
  let mut at = q
  let mut left = along
  for i, s in run {
    if left <= 0.0 && i > 0 {
      break
    }
    let d = if left < s.length { left } else { s.length }
    at = match s.arc {
      Some((center, k, angle)) if d > 0.0 =>
        center + turned_about(at - center, k, angle * d / s.length)
      _ => at + s.leaving.scale(d)
    }
    left -= d
    if left < 0.0 {
      break
    }
  }
  if left > 0.0 && run.length() > 0 {
    at = at + run[run.length() - 1].arriving.scale(left)
  }
  at
}

///|
/// For each curve of the profile (loops in order, outline first), the points its walls are
/// known by past the first run. `None` where the path has no corner, ends where it starts, has
/// other curves than lines and arcs, or the profile stands away from its start.
fn wall_points(
  plane : @values.Plane,
  region : @values.Region2,
  route : Route,
) -> Array[Array[Array[@values.Vec3]]]? {
  guard route.stretches() is Some(path) &&
    path.get(0) is Some(first) &&
    path.last() is Some(end) &&
    (end.finish - first.start).len() > 1.0e-6 &&
    (first.start - plane.origin).dot(plane.normal()).abs() <= 1.0e-6 else {
    return None
  }
  let corner = @det.cos(1.0e-3)
  let runs = []
  let mut from = 0
  for i in 1..<path.length() {
    if path[i - 1].arriving.dot(path[i].leaving) < corner {
      runs.push(path[from:i])
      from = i
    }
  }
  if runs.is_empty() {
    return None
  }
  runs.push(path[from:])
  Some(
    loops_of(region).map(loop_ => {
      loop_.segs.map(seg => {
        // The curve's middle where each run starts.
        let mut q = plane.to_world(@geom.seg_point_at(seg, 0.5))
        let points = []
        for r, run in runs {
          let length = run.fold(init=0.0, (sum, s) => sum + s.length)
          let ahead = (q - run[0].start).dot(run[0].leaving)
          points.push(carried_along(run, q, 0.5 * length - ahead))
          let mut before = 0.0
          for s in run {
            points.push(carried_along(run, q, before + 0.5 * s.length - ahead))
            before += s.length
          }
          // On to the run's end, and through the corner onto the next.
          let last = run[run.length() - 1]
          q = carried_along(run, q, length)
          if runs.get(r + 1) is Some(next) {
            let (s, t) = (last.arriving, next[0].leaving)
            guard s.cross(t).normalized() is Some(axis) else { break }
            let turn = @det.acos(s.dot(t).clamp(min=-1.0, max=1.0))
            q = last.finish + turned_about(q - last.finish, axis, turn)
          }
        }
        points
      })
    }),
  )
}

///|
/// Takes the names off the walls of a sweep round corners that hold none of the points they
/// are known by: those neither starting on the profile nor under its curve half way along.
fn drop_unknown_walls(
  plane : @values.Plane,
  region : @values.Region2,
  route : Route,
  brep : @brep.Brep,
  origins : Array[@loft.FaceOrigin],
  roles : Array[Array[String]],
) -> Array[Array[String]] raise Failure {
  guard wall_points(plane, region, route) is Some(known) else { return roles }
  let size = exact_size(brep)
  let near = size * 1.0e-5 + 1.0e-9
  let mut reach = near
  // The walls with an edge in the profile's plane.
  let starting : Set[Int32] = Set([])
  let normal = plane.normal()
  let low = (v : Int32) => {
    brep.vertices.get(v) is Some(v) &&
    (v.point - plane.origin).dot(normal).abs() <= near
  }
  for e in brep.edges {
    if e.tolerance > reach {
      reach = e.tolerance
    }
    if low(e.vertices.0) && low(e.vertices.1) {
      for u in e.uses {
        starting.insert(u.face)
      }
    }
  }
  let seen : Map[String, Array[Double]] = Map([])
  let out = []
  for i, role in roles {
    let kept = match origins.get(i) {
      Some(Side(loop_~, segments=[own, ..])) if !starting.contains(i) => {
        let mut found = false
        for k in own {
          let points = known.get(loop_).bind(l => l.get(k)).unwrap_or([])
          for j, p in points {
            let key = "\{loop_}|\{k}|\{j}"
            let far = match seen.get(key) {
              Some(far) => far
              None => {
                let far = face_distances(brep, p)
                seen[key] = far
                far
              }
            }
            if far.get(i) is Some(d) && d <= reach {
              found = true
              break
            }
          }
        }
        found
      }
      _ => true
    }
    out.push(if kept { role } else { [] })
  }
  out
}
