// The outline a cam's follower rides: a sketch's profile, or edges of the cam's bodies. Ported
// from `profile_points`, `chain` and `sketch_profile` of `crates/doc/src/joints_cam.rs` and
// `edge_points` of `crates/kernel-solidcore/src/body.rs`.

///|
/// How far an outline's points may leave it, by its size.
fn outline_tolerance(size : Double) -> Double {
  1.0e-4 * fmax(size / 100.0, 1.0)
}

///|
fn Seats::cam_sketch(self : Seats, id : UInt64) -> Solved raise Failure {
  let made = self.run.document.features
    .iter()
    .take(self.marker)
    .any(f => f.id == id && !f.suppressed)
  match self.run.sketches.get(id) {
    Some(Ok(solved)) if made => solved
    Some(Err(NotCovered(why))) if made => raise NotCovered(why)
    _ => raise Invalid("cam: no sketch \{id}")
  }
}

///|
fn Seats::cam_outline(
  self : Seats,
  component : UInt64,
  profile : @joints.CamProfile,
  frame : @joints.Mat,
) -> (Array[@values.Vec3], Double) raise Failure {
  match profile {
    Sketch(sketch~, curves~) => {
      let solved = self.cam_sketch(sketch)
      if solved.incomplete {
        raise NotCovered(
          "the profiles of `\{solved.name}`, which has too many,",
        )
      }
      guard cam_profile(solved.profiles, curves) is Some(profile) else {
        raise Invalid(
          "cam: the sketch has no closed profile (or the cam's profile is gone)",
        )
      }
      let sampled = (tol : Double) => {
        let out = []
        for seg in profile.region.outer.segs {
          let points = @geom.seg_polyline(seg, tol)
          for i in 0..<(points.length() - 1) {
            out.push(points[i])
          }
          if out.length() > @joints.MAX_OUTLINE_POINTS {
            raise Failure::Invalid(
              "cam: the profile is too detailed (more than \{@joints.MAX_OUTLINE_POINTS} points)",
            )
          }
        }
        out
      }
      let size = @geom.Aabb2::from_iter(sampled(0.1).iter()).diagonal()
      let plane = solved.plane
      (
        sampled(outline_tolerance(size)).map(q => {
          plane.origin + plane.x.scale(q.x) + plane.y.scale(q.y)
        }),
        size,
      )
    }
    Edges(picks~, names~, ..) => self.cam_edges(component, picks, names, frame)
  }
}

///|
/// The profile that shares most of the `curves`, at least half of them, the larger of two that
/// share as many; without `curves` the largest.
fn cam_profile(
  profiles : Array[@regions.Profile],
  curves : Array[String],
) -> @regions.Profile? {
  if curves.length() > @joints.MAX_OUTLINE_POINTS {
    return None
  }
  let named = Set::from_array(curves)
  let mut best : (Int32, Double, @regions.Profile)? = None
  for p in profiles {
    let shared = p.outer_curves.filter(c => named.contains(c)).length()
    if !curves.is_empty() && 2 * shared < curves.length() {
      continue
    }
    let area = p.region.outer.signed_area().abs()
    if best is Some((most, larger, _)) &&
      (most > shared || (most == shared && larger > area)) {
      continue
    }
    best = Some((shared, area, p))
  }
  best.map(x => x.2)
}

///|
/// An edge of a cam's bodies, and its points.
priv struct CamEdge {
  body : Int32
  edge : Int32
  points : Array[@values.Vec3]
}

///|
/// The loop the picked edges are in: it goes on along the edges in their plane, square to the
/// cam's axis, that lie beside a face of theirs.
fn Seats::cam_edges(
  self : Seats,
  component : UInt64,
  picks : Array[@values.Vec3],
  names : Array[String],
  frame : @joints.Mat,
) -> (Array[@values.Vec3], Double) raise Failure {
  let bodies = self.bodies(component)
  let mut size = 0.0
  let tolerances = bodies.map(b => {
    let box = exact_box(self.finder.table(b).brep)
    let own = (box.hi - box.lo).len()
    size = fmax(size, own)
    outline_tolerance(own)
  })
  if bodies.is_empty() || !@values.is_finite(size) || size <= 0.0 {
    raise Invalid("cam: the cam has no body")
  }
  let points = (k : Int32, edge : Int32) => {
    edge_points(self.finder.table(bodies[k]).brep.edges[edge], tolerances[k])
  }
  let lines : Array[CamEdge] = []
  for k, pick in picks {
    let mut found : (Int32, Int32)? = None
    match names.get(k) {
      Some(name) if name != "" => {
        // On the body that has it, and only there: beside the place it is at now.
        for i, b in bodies {
          if self.edge_index(b, Some(name), pick) is Some(edge) {
            found = Some((i, edge))
            break
          }
        }
        if found is None {
          raise Invalid(
            "cam: the edge `\{name}` no longer exists (edit the cam to pick again)",
          )
        }
      }
      _ => {
        let mut least = @double.infinity
        for i, b in bodies {
          if self.finder.table(b).nearest_edge(pick) is Some((d, edge)) &&
            d < least {
            least = d
            found = Some((i, edge))
          }
        }
        if !(least <= 1.0e-3 * size + 1.0e-3) {
          raise Invalid("cam: no edge there")
        }
      }
    }
    guard found is Some((body, edge)) else {
      raise Invalid("cam: no edge there")
    }
    if !lines.any(l => l.body == body && l.edge == edge) {
      lines.push({ body, edge, points: points(body, edge), })
    }
  }
  let axis = frame.axis(2)
  let level = lines[0].points[0].dot(axis)
  // By the picked edges' own size: a small cam in a component with a large part keeps its gaps.
  let extent = (points : Iter[@values.Vec3]) => {
    @geom.Aabb3::from_iter(points).diagonal()
  }
  let span = extent(lines.iter().flat_map(l => l.points.iter()))
  let near = 1.0e-6 * span + 1.0e-9
  let pool = []
  for k, b in bodies {
    let table = self.finder.table(b)
    let flat = fmax(exact_size(table.brep) * 1.0e-7, 1.0e-9) * 10.0
    for edge in 0..<table.brep.edges.length() {
      let faces = table.sides[edge]
      if lines.any(l => l.body == k && l.edge == edge) ||
        !lines.any(l => {
          l.body == k &&
          table.sides[l.edge].any(f => {
            faces.any(g => f == g || table.joins_halves(f, g))
          })
        }) {
        continue
      }
      if faces is [p, q] && p != q && table.joins_halves(p, q) {
        continue
      }
      let ends = table.ends(edge)
      if !ends.iter().any(p => (p.dot(axis) - level).abs() <= near) {
        continue
      }
      let points = points(k, edge)
      if (points[0].dot(axis) - level).abs() <= near &&
        points.all(p => (p.dot(axis) - points[0].dot(axis)).abs() <= flat) {
        pool.push(points)
      }
    }
  }
  guard cam_chain(lines.map(l => l.points), pool, near) is Some(outline) else {
    raise Invalid(
      "cam: the picked edges must form one closed loop (of at most \{@joints.MAX_OUTLINE_POINTS} points)",
    )
  }
  (outline, extent(outline.iter()))
}

///|
/// Lines joined end to end into one closed loop, each of `lines` once and either way round, going
/// on along `pool` where none of them does. The closing point is left out.
fn cam_chain(
  lines : Array[Array[@values.Vec3]],
  pool : Array[Array[@values.Vec3]],
  tol : Double,
) -> Array[@values.Vec3]? {
  guard lines is [first, .. rest] else { return None }
  let out = first.copy()
  let used = Array::make(rest.length(), false)
  let taken = Array::make(pool.length(), false)
  // The ends of the pool by their cell of a grid.
  let cell = (p : @values.Vec3) => {
    let c = p.scale(1.0 / tol)
    if c.is_finite() && fmax(c.x.abs(), fmax(c.y.abs(), c.z.abs())) < 1.0e15 {
      Some(
        (
          (p.x / tol).round().to_int64(),
          (p.y / tol).round().to_int64(),
          (p.z / tol).round().to_int64(),
        ),
      )
    } else {
      None
    }
  }
  let ends : Map[(Int64, Int64, Int64), Array[(Int32, Bool)]] = Map([])
  for k, line in pool {
    for end in [(line[0], false), (line[line.length() - 1], true)] {
      if cell(end.0) is Some(c) {
        ends.get_or_init(c, () => []).push((k, end.1))
      }
    }
  }
  let near_end = (end : @values.Vec3) => {
    guard cell(end) is Some(c) else { return None }
    for d in 0L..<27L {
      let key = (c.0 + d % 3 - 1, c.1 + d / 3 % 3 - 1, c.2 + d / 9 - 1)
      for found in ends.get(key).unwrap_or([]) {
        let line = pool[found.0]
        let p = if found.1 { line[line.length() - 1] } else { line[0] }
        if !taken[found.0] && gap(p, end) <= tol {
          return Some(found)
        }
      }
    }
    None
  }
  let next = (end : @values.Vec3) => {
    for k, line in rest {
      if used[k] {
        continue
      }
      if gap(line[0], end) <= tol {
        return Some((k, false))
      }
      if gap(line[line.length() - 1], end) <= tol {
        return Some((k, true))
      }
    }
    None
  }
  for _ in 0..<(rest.length() + pool.length()) {
    let end = out[out.length() - 1]
    if out.length() > 3 && gap(out[0], end) <= tol {
      break
    }
    if out.length() > @joints.MAX_OUTLINE_POINTS {
      return None
    }
    let (line, backwards) = match next(end) {
      Some((k, backwards)) => {
        used[k] = true
        (rest[k], backwards)
      }
      None =>
        match near_end(end) {
          Some((k, backwards)) => {
            taken[k] = true
            (pool[k], backwards)
          }
          None => return None
        }
    }
    for i in 1..<line.length() {
      out.push(line[if backwards { line.length() - 1 - i } else { i }])
    }
  }
  if out.length() < 4 ||
    out.length() > @joints.MAX_OUTLINE_POINTS + 1 ||
    gap(out[0], out[out.length() - 1]) > tol ||
    !used.all(u => u) {
    return None
  }
  ignore(out.pop())
  Some(out)
}

///|
/// The most points an edge is drawn with.
const MOST_EDGE_POINTS = 4096

///|
/// Points of an edge: a line's ends, else halved until each middle is within `chord` of the curve
/// and no piece turns more than a drawn one may. A spline is within `chord` all along.
fn edge_points(
  edge : @brep.Edge,
  chord : Double,
) -> Array[@values.Vec3] raise Failure {
  let (t0, t1) = edge.interval
  let at = (t : Double) => {
    let p = curve_point(edge, t)
    if !p.is_finite() {
      raise Failure::Invalid("edge curve has no point at \{t}")
    }
    p
  }
  if edge.curve is Line(..) {
    return [at(t0), at(t1)]
  }
  let spline = match edge.parameters() {
    Spline(knots~, points~) =>
      Some((knots, points.map(p => @geom.HPoint::weighted(p, 1.0))))
    RationalSpline(knots~, homogeneous~) => Some((knots, homogeneous))
    _ => None
  }
  let half_turn = @det.cos(@mesh.DISPLAY_ANGLE * 0.5)
  let done = [(t0, at(t0))]
  let ahead = [(t1, at(t1))]
  while done.length() + ahead.length() < MOST_EDGE_POINTS {
    guard done.last() is Some((a, pa)) && ahead.last() is Some((b, pb)) else {
      break
    }
    let m = 0.5 * (a + b)
    let pm = at(m)
    let (first, second) = (gap(pa, pm), gap(pm, pb))
    let across = gap(pa, pb)
    let turns = fmin(first, second) > 1.0e-3 &&
      (across * across - first * first - second * second) /
      (2.0 * first * second) <
      half_turn
    if turns ||
      gap(pm, pa + (pb - pa).scale(0.5)) > chord ||
      (
        spline is Some((knots, ctrl)) &&
        strays(knots, ctrl, (a, b), pa, pb, chord)
      ) {
      ahead.push((m, pm))
    } else if ahead.pop() is Some(next) {
      done.push(next)
    }
  }
  let out = done.map(p => p.1)
  for p in ahead.rev_iter() {
    out.push(p.1)
  }
  out
}

///|
/// The most times `strays` halves a piece; then it says the curve strays.
const MOST_STRAY_CUTS = 256

///|
/// Whether a spline goes farther than `within` from the segment `from`-`to` between two
/// parameters: its control points hold it, and closer after each halving (`strays` of
/// `solidcore-nurbs/src/spline.rs`).
fn strays(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  range : (Double, Double),
  from : @values.Vec3,
  to : @values.Vec3,
  within : Double,
) -> Bool {
  let n = ctrl.length()
  let p = knots.length() - n - 1
  if p < 1 ||
    p > @nurbs.MAX_SPLINE_DEGREE ||
    p >= knots.length() ||
    n >= knots.length() {
    return false
  }
  let start = fmax(fmin(range.0, range.1), knots[p])
  let end = fmin(fmax(range.0, range.1), knots[n])
  if !(within > 0.0 && @values.is_finite(within) && start < end) {
    return false
  }
  let off = (q : @values.Vec3) => {
    let d = to - from
    let l = d.dot(d)
    let t = if l > 0.0 {
      fmin(fmax((q - from).dot(d) / l, 0.0), 1.0)
    } else {
      0.0
    }
    gap(q, from + d.scale(t))
  }
  let cut = (
    knots : Array[Double],
    ctrl : Array[@geom.HPoint],
    a : Double,
    b : Double,
  ) => {
    Ok(@nurbs.segment(p, knots, ctrl, a, b)) catch {
      e => Err(e is @nurbs.TooLarge(_))
    }
  }
  let open = match cut(knots, ctrl, start, end) {
    Ok(whole) => [(start, end, whole)]
    Err(large) => return large
  }
  let mut cuts = 0
  while open.pop() is Some((u, v, (knots, piece))) {
    let mut inside = true
    for h in piece {
      guard h.w > 0.0 && h.project() is Some(q) else { return false }
      if off(q) > within {
        inside = false
      }
    }
    if inside {
      continue
    }
    for h in [piece[0], piece[piece.length() - 1]] {
      if h.project() is Some(q) && off(q) > within {
        return true
      }
    }
    let m = 0.5 * (u + v)
    if cuts >= MOST_STRAY_CUTS || !(u < m && m < v) {
      return true
    }
    cuts += 1
    for half in [(u, m), (m, v)] {
      match cut(knots, piece, half.0, half.1) {
        Ok(found) => open.push((half.0, half.1, found))
        Err(large) => return large
      }
    }
  }
  false
}

///|
/// A cam's outline picked on a sketch: its largest profile, or the one with the number `index`,
/// kept by the curves round it.
pub fn Model::cam_sketch(
  self : Model,
  sketch : UInt64,
  index? : Int32,
) -> @joints.CamProfile raise @joints.JointError {
  let solved = self.seats().cam_sketch(sketch) catch {
      NotCovered(_) as e => raise e.for_joint()
      _ =>
        raise Invalid("that sketch is not evaluated (it is after the marker?)")
    }
  let found = match index {
    None => cam_profile(solved.profiles, [])
    Some(i) => solved.profiles.get(i)
  }
  guard found is Some(profile) else {
    raise Invalid(
      "the sketch has no such closed profile (an open curve makes none)",
    )
  }
  Sketch(sketch~, curves=profile.outer_curves.copy())
}

///|
/// A cam's outline picked on the edges of an occurrence, by points on them in the world.
pub fn Model::cam_edges(
  self : Model,
  occurrence : UInt64,
  points : Array[@values.Vec3],
) -> @joints.CamProfile raise @joints.JointError {
  if points.is_empty() || points.length() > @joints.MAX_OUTLINE_EDGES {
    raise Invalid("pick 1 to \{@joints.MAX_OUTLINE_EDGES} edges")
  }
  let setting = self.joint_setting()
  let component = setting.component_of(occurrence)
  guard setting.world(occurrence).inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  let seats = self.seats()
  let picks = points.map(p => inverse.point(p))
  let names = seats.cam_edge_names(component, picks) catch {
    e => raise e.for_joint()
  }
  Edges(occurrence~, picks~, names~)
}

///|
/// The name of the edge nearest each point, however far it is.
fn Seats::cam_edge_names(
  self : Seats,
  component : UInt64,
  picks : Array[@values.Vec3],
) -> Array[String] raise Failure {
  let bodies = self.bodies(component)
  let out = []
  for p in picks {
    let mut least = @double.infinity
    let mut name = ""
    for b in bodies {
      let table = self.finder.table(b)
      if table.nearest_edge(p) is Some((d, edge)) && d < least {
        least = d
        name = table.names[edge]
      }
    }
    out.push(name)
  }
  out
}
