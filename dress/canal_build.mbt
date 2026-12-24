// New in this port, not ported: a body with one run of curved edges blended (`canal.mbt`): a
// closed run, all of one loop of the flat face, or an open one that ends at flat faces.

///|
/// How a run ends at a vertex.
priv struct CanalEnd {
  /// The vertices on the flat face and on the wall, and the edge from the first to the second.
  vertices : (Int32, Int32)
  across : Int32
  /// Where the blend's rails and the edge between them end, by the blend's own parameter: none
  /// where the end is square.
  slant : ((Double) -> Double raise DressError)?
  /// The face it ends on.
  face : Int32?
}

///|
/// The runs of the edges `cuts` this file blends: edges of one flat face, one size and one
/// pick's kind that follow each other.
fn canal_runs(
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Array[(Int32, Int32, Cut)]] raise DressError {
  let runs : Array[Array[(Int32, Int32, Cut)]] = []
  let left = cuts.copy()
  let flat_of = (edge : Int32) => {
    let (a, b) = draft.edge_faces(edge)
    if at(draft.faces, a).surface is Plane(..) {
      a
    } else {
      b
    }
  }
  while left.pop() is Some(first) {
    let run = [first]
    let flat = flat_of(first.1)
    let mut i = 0
    while run.get(i) is Some(c) {
      let ends = at(draft.edges, c.1).ends
      let rest = left.copy()
      left.clear()
      for o in rest {
        let to = at(draft.edges, o.1).ends
        let meets = [to.0, to.1].iter().any(v => v == ends.0 || v == ends.1)
        if meets && flat_of(o.1) == flat {
          run.push(o)
        } else {
          left.push(o)
        }
      }
      i += 1
    }
    runs.push(run)
  }
  runs
}

///|
/// Whether two blends of one run are of one size, each by its flat face and its wall.
fn same_cut(a : Cut, b : Cut) -> Bool {
  match (a, b) {
    (Round(r), Round(s)) => r == s
    (Flat(a, b), Flat(c, d)) => a == c && b == d
    _ => false
  }
}

///|
/// The body with one run blended; where a wall's seam is in the way, on that wall with its seam
/// elsewhere.
fn blend_canals(
  body : @brep.Brep,
  run : Array[(Int32, Int32, Cut)],
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  if draft.cut_by_seam(run) {
    return blend_unseamed(draft, before, run) catch {
      _ => blend_canals_on(draft, before, run)
    }
  }
  blend_canals_on(draft, before, run) catch {
    // (a chamfer in two pieces has other offsets on each than the one along both)
    NotCovered(_) as first if run.length() == 1 || first_cut(run) is Round(_) =>
      blend_unseamed(draft, before, run) catch {
        _ => raise first
      }
    e => raise e
  }
}

///|
fn first_cut(run : Array[(Int32, Int32, Cut)]) -> Cut raise DressError {
  at(run, 0).2
}

///|
/// Whether two edges of an open run are one that a wall's seam cuts in two, and the smaller
/// piece of the wall lies no farther from its edge than the blend's size: there the original
/// has one blend along both, elsewhere one on either side.
fn Draft::cut_by_seam(
  self : Draft,
  run : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  let wall_of = (edge : Int32) => {
    let (a, b) = self.edge_faces(edge)
    if at(self.faces, a).surface is Plane(..) {
      (b, a)
    } else {
      (a, b)
    }
  }
  for c in run {
    let (wall, flat) = wall_of(c.1)
    guard at(self.faces, wall).surface is Cylinder(frame~, radius~) else {
      continue
    }
    let axis = frame.x_axis.cross(frame.y_axis)
    let (p, q) = at(self.edges, c.1).ends
    let joined = run
      .iter()
      .any(o => {
        o.1 != c.1 &&
        ({
          let (other, base) = wall_of(o.1)
          let (r, s) = at(self.edges, o.1).ends
          base == flat &&
          other != wall &&
          (p == r || p == s || q == r || q == s) &&
          at(self.faces, other).surface is Cylinder(frame=f, radius=r) &&
          (r - radius).abs() < 1.0e-9 * radius &&
          axis.cross(f.x_axis.cross(f.y_axis)).len() < 1.0e-9 &&
          axis.cross(f.origin - frame.origin).len() < 1.0e-9 * radius
        })
      })
    guard joined else { continue }
    let size = match c.2 {
      Round(r) => r
      Flat(_, on_wall) => on_wall
    }
    let edge = at(self.edges, c.1)
    let mut far = 0.0
    for l in at(self.faces, wall).loops {
      for q in l {
        let ends = at(self.edges, q.edge).ends
        for v in [ends.0, ends.1] {
          far = fmax(far, edge.distance_to(at(self.vertices, v).point))
        }
      }
    }
    if far <= size {
      return true
    }
  }
  false
}

///|
/// How far the place `p` lies from an edge.
fn DEdge::distance_to(
  self : DEdge,
  p : @values.Vec3,
) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let mut best = @double.infinity
  let mut t = t0
  for k in 0..<=64 {
    let s = t0 + (t1 - t0) * k.to_double() / 64.0
    let far = (curve_at(curve, s).0 - p).len()
    if far < best {
      best = far
      t = s
    }
  }
  for _ in 0..<20 {
    let (q, d) = curve_at(curve, t)
    guard d.dot(d) > 0.0 else { break }
    t = fmin(fmax(t + (p - q).dot(d) / d.dot(d), t0), t1)
  }
  fmin(best, (curve_at(curve, t).0 - p).len())
}

///|
/// The run blended with the seam of a wall of its elsewhere.
fn blend_unseamed(
  draft : Draft,
  before : Double,
  run : Array[(Int32, Int32, Cut)],
) -> Dressed raise DressError {
  let no = () => NotCovered("a wall whose seam stays where it is")
  let walls : Array[Int32] = []
  for c in run {
    let (a, b) = draft.edge_faces(c.1)
    for f in [a, b] {
      if at(draft.faces, f).surface is Cylinder(..) && !walls.contains(f) {
        walls.push(f)
      }
    }
  }
  guard walls.get(0) is Some(wall) else { raise no() }
  guard draft.unseamed(wall, run.map(c => c.1)) is Some((draft, gone)) else {
    raise no()
  }
  let left : Array[(Int32, Int32, Cut)] = []
  for c in run {
    let edge = gone.get(c.1).unwrap_or(c.1)
    if !left.iter().any(o => o.1 == edge) {
      left.push((c.0, edge, c.2))
    }
  }
  // the same body still
  let (same, _) = draft.measure()
  guard (same - before).abs() <= 1.0e-9 * before.abs() else { raise no() }
  let made = blend_canals_on(draft, before, left)
  // by the edges as they were picked
  let faces = made.faces.map(f => {
    match f {
      Blend(edge~, pick~) => {
        for c in run {
          if gone.get(c.1).unwrap_or(c.1) == edge {
            return Blend(edge=c.1, pick~)
          }
        }
        f
      }
      _ => f
    }
  })
  { ..made, faces, }
}

///|
fn blend_canals_on(
  draft : Draft,
  before : Double,
  run : Array[(Int32, Int32, Cut)],
) -> Dressed raise DressError {
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let canals = run.map(c => draft.canal(c.1, c.2))
  let first = at(canals, 0)
  let flat = first.flat
  for c in canals {
    guard same_cut(c.cut, first.cut) && c.convex == first.convex else {
      raise NotCovered("blends of several kinds along one curved edge")
    }
  }
  let picked = run.map(c => c.1)
  // the runs' ends
  let meets : Map[Int32, Int32] = Map([])
  for edge in picked {
    let (a, b) = at(draft.edges, edge).ends
    for v in [a, b] {
      meets[v] = meets.get(v).unwrap_or(0) + 1
    }
  }
  guard meets.values().all(n => n <= 2) else {
    raise NotCovered("curved edges that branch")
  }
  let used = draft.edges.map(_ => false)
  for f in draft.faces {
    for l in f.loops {
      for q in l {
        used[q.edge] = true
      }
    }
  }
  let others = (v : Int32) => {
    let out : Array[Int32] = []
    for i, e in draft.edges {
      if used.get(i) == Some(true) &&
        (e.ends.0 == v || e.ends.1 == v) &&
        !picked.contains(i) {
        out.push(i)
      }
    }
    out
  }
  // the original keeps one pair of offsets along an open chain of several edges, not the setbacks
  guard first.cut is Round(_) ||
    run.length() == 1 ||
    meets.values().all(n => n == 2) else {
    raise NotCovered("a chamfer of several curved edges that isn't closed")
  }
  // each edge's own ends: the plane of the face it ends on
  let planes : Array[Array[(Int32, @values.Vec3, @values.Vec3)?]] = canals.map(c => {
    let (a, b) = at(draft.edges, c.edge).ends
    [a, b].map(v => {
      guard meets.get(v) == Some(1) else { return None }
      let rest = others(v)
      guard rest is [x, y] && x != y else {
        raise NotCovered("a blend that ends where other than three faces meet")
      }
      let mut end : Int32? = None
      for f in [draft.edge_faces(x).0, draft.edge_faces(x).1] {
        let (g, h) = draft.edge_faces(y)
        if f == g || f == h {
          end = Some(f)
        }
      }
      guard end is Some(f) && f != c.flat && f != c.wall else {
        raise NotCovered("a blend that ends where other than three faces meet")
      }
      let (o, n) = draft.flat_face(f)
      Some((f, o, n))
    })
  })
  // how far past its edge, or short of it, each blend runs
  let canals = canals.mapi((k, c) => {
    let mut low = 0.0
    let mut high = 1.0
    // what the wall has of it
    let (us, vs) = surface_breaks(c.surface)
    let knots = if c.swapped { vs } else { us }
    let part = (k : Double) => (k - c.start) / (c.end - c.start)
    let a = part(at(knots, 0))
    let b = part(at(knots, knots.length() - 1))
    let (least, most) = (fmin(a, b), fmax(a, b))
    for j, plane in at(planes, k) {
      guard plane is Some((_, o, n)) else { continue }
      let s0 = j.to_double()
      let mut a = s0
      let mut b = s0
      for i in 0..<=8 {
        let x = i.to_double() / 8.0
        let s = root_near(
          s => (c.place(s, x) - o).dot(n),
          s0,
          fmin(least, 0.0),
          fmax(most, 1.0),
        )
        a = fmin(a, s)
        b = fmax(b, s)
      }
      let room = 0.02 * (b - a)
      low = fmin(low, if a < -1.0e-12 { a - room } else { a })
      high = fmax(high, if b > 1.0 + 1.0e-12 { b + room } else { b })
    }
    let long = c.end - c.start
    let from = if low < 0.0 { c.start + long * low } else { c.start }
    let to = if high > 1.0 { c.start + long * high } else { c.end }
    guard low >= least - 1.0e-12 && high <= most + 1.0e-12 else {
      raise NotCovered("a blend that ends across its wall's seam")
    }
    { ..c, from, to, found: Map([]), }
  })
  let ribs = canals.map(c => c.ribs())
  let square = (c : Canal, j : Int32) => {
    ((if j == 0 { c.start } else { c.end }) - c.from) / (c.to - c.from)
  }
  // the sections at the ends, and what they cut back
  let trimmed : Map[Int32, Bool] = Map([])
  let cut_back = (edge : Int32, old : Int32, to : Int32) => {
    let e = at(draft.edges, edge)
    let (t, whole) = e.parameter_of(at(draft.vertices, to).point)
    let (t0, t1) = e.interval
    let (interval, ends) = if e.ends.0 == old {
      ((t, t1), (to, e.ends.1))
    } else {
      ((t0, t), (e.ends.0, to))
    }
    guard interval.1 - interval.0 > 1.0e-9 else { raise too_large() }
    draft.edges[edge] = if e.curve is Line(..) && e.nurbs is None {
      { ..e, interval, ends, }
    } else if e.nurbs is None {
      { ..e, curve: clipped(whole, interval.0, interval.1), interval, ends, }
    } else {
      {
        ..e,
        nurbs: Some(clipped(whole, interval.0, interval.1)),
        interval,
        ends,
      }
    }
    trimmed[edge] = true
  }
  let ends_at : Map[Int32, CanalEnd] = Map([])
  let mut volume = 0.0
  let sides : Array[Array[CanalEnd]] = []
  for k, c in canals {
    let rib = at(ribs, k)
    let (a, b) = at(draft.edges, c.edge).ends
    let mine : Array[CanalEnd] = []
    let mut own = c.between(rib, square(c, 0), square(c, 1))
    let sign = if own > 0.0 { 1.0 } else { -1.0 }
    for j, v in [a, b] {
      let s0 = square(c, j)
      match at(at(planes, k), j) {
        None => {
          let section = c.station(s0)
          if ends_at.get(v) is Some(end) {
            let near = (v : Int32, p : @values.Vec3) => {
              (at(draft.vertices, v).point - p).len() < 1.0e-6
            }
            guard near(end.vertices.0, section.p) &&
              near(end.vertices.1, section.q) else {
              raise NotCovered("a curved edge whose wall turns a corner")
            }
            mine.push(end)
            continue
          }
          let rest = others(v)
          let p = draft.vertex(section.p, tolerance)
          let q = draft.vertex(section.q, tolerance)
          for edge in rest {
            cut_back(edge, v, q)
          }
          let across = draft.edge({
            curve: match c.cut {
              Round(_) => quarter(section.p, section.m, section.q, section.w)
              Flat(_, _) => Line(start=section.p, end=section.q)
            },
            nurbs: None,
            interval: (0.0, 1.0),
            ends: (p, q),
            tolerance,
          })
          let end : CanalEnd = {
            vertices: (p, q),
            across,
            slant: None,
            face: None,
          }
          ends_at[v] = end
          mine.push(end)
        }
        Some((face, o, n)) => {
          let known : Map[Int64, Double] = Map([])
          let slant = (x : Double) => {
            let key = x.reinterpret_as_int64()
            match known.get(key) {
              Some(s) => s
              None => {
                let s = root_near(s => (c.place(s, x) - o).dot(n), s0, 0.0, 1.0)
                known[key] = s
                s
              }
            }
          }
          let p = draft.vertex(c.place(slant(0.0), 0.0), tolerance)
          let q = draft.vertex(c.place(slant(1.0), 1.0), tolerance)
          for edge in others(v) {
            let (f, g) = draft.edge_faces(edge)
            cut_back(edge, v, if f == flat || g == flat { p } else { q })
          }
          let (knots, points) = fitted(x => c.place(slant(x), x))
          let across = draft.edge({
            curve: Spline(knots~, points~),
            nurbs: None,
            interval: (0.0, 1.0),
            ends: (p, q),
            tolerance,
          })
          let end : CanalEnd = {
            vertices: (p, q),
            across,
            slant: Some(slant),
            face: Some(face),
          }
          ends_at[v] = end
          mine.push(end)
          let past = c.wedge(rib, s0, (o, n))
          own += if j == 0 { -past } else { past }
        }
      }
    }
    volume += own * sign
    sides.push(mine)
  }
  // the rails
  let rails : Array[((Double, Double), Int32, (Double, Double), Int32)] = []
  for k, c in canals {
    let rib = at(ribs, k)
    let ends = at(sides, k)
    let (a, b) = (at(ends, 0), at(ends, 1))
    let reach = (x : Double) => {
      let stop = (e : CanalEnd, j : Int32) => {
        match e.slant {
          Some(f) => f(x)
          None => square(c, j)
        }
      }
      (stop(a, 0), stop(b, 1))
    }
    let rail = (points : Array[@values.Vec3], r : (Double, Double), ends) => {
      guard r.1 - r.0 > 1.0e-6 else { raise too_large() }
      draft.edge({
        curve: clipped(Spline(knots=rib.knots, points~), r.0, r.1),
        nurbs: None,
        interval: r,
        ends,
        tolerance,
      })
    }
    let rp = reach(0.0)
    let rq = reach(1.0)
    rails.push(
      (
        rp,
        rail(rib.p, rp, (a.vertices.0, b.vertices.0)),
        rq,
        rail(rib.q, rq, (a.vertices.1, b.vertices.1)),
      ),
    )
  }
  // the old faces
  let beside : Array[Int32] = [flat]
  for i, f in draft.faces.copy() {
    let mut changed = false
    let loops = f.loops.map(l => {
      let out : Array[DUse] = []
      for q in l {
        if place_of(picked, e => e == q.edge) is Some(k) {
          changed = true
          let c = at(canals, k)
          let (_, on_flat, rq, on_wall) = at(rails, k)
          if i == c.flat {
            out.push({
              edge: on_flat,
              forward: q.forward,
              pcurve: plane_pcurve(f.surface, at(draft.edges, on_flat)),
            })
          } else {
            let rib = at(ribs, k)
            let pcurve : @brep.Curve2 = Spline(
              knots=rib.knots,
              points=rib.wall.map(p => {
                if c.swapped {
                  v2(p.y, p.x)
                } else {
                  v2(p.x, p.y)
                }
              }),
            )
            if !beside.contains(i) {
              beside.push(i)
            }
            out.push({
              edge: on_wall,
              forward: q.forward,
              pcurve: recut(pcurve, rq),
            })
          }
        } else if trimmed.contains(q.edge) {
          changed = true
          let e = at(draft.edges, q.edge)
          out.push({
            ..q,
            pcurve: if f.surface is Plane(..) {
              plane_pcurve(f.surface, e)
            } else {
              recut(q.pcurve, e.interval)
            },
          })
        } else {
          out.push(q)
        }
      }
      // the edges across the ends on this face
      let whole : Array[DUse] = []
      for p, q in out {
        whole.push(q)
        let next = at(out, (p + 1) % out.length())
        let from = q.end(draft)
        let to = next.start(draft)
        for end in ends_at.values() {
          guard end.face == Some(i) && from != to else { continue }
          let forward = end.vertices == (from, to)
          if forward || end.vertices == (to, from) {
            changed = true
            if !beside.contains(i) {
              beside.push(i)
            }
            whole.push({
              edge: end.across,
              forward,
              pcurve: plane_pcurve(f.surface, at(draft.edges, end.across)),
            })
          }
        }
      }
      whole
    })
    if changed {
      check_loops_apart(loops)
      draft.faces[i] = { ..f, loops, }
    }
  }
  // the blends' own faces
  for k, c in canals {
    let rib = at(ribs, k)
    let (rp, on_flat, rq, on_wall) = at(rails, k)
    let ends = at(sides, k)
    let middle = c.station(0.5 * (square(c, 0) + square(c, 1)))
    let along = {
      let (_, d) = curve_at(
        Spline(knots=rib.knots, points=rib.e),
        0.5 * (square(c, 0) + square(c, 1)),
      )
      d
    }
    // the way out of the body at a ridge is towards the edge, at a valley away from it
    let half = middle.p.scale(0.5) + middle.q.scale(0.5)
    let out = if c.convex { middle.e - half } else { half - middle.e }
    let from_flat = along.cross(middle.q - middle.p).dot(out) > 0.0
    let x_of = (x : Double) => if from_flat { x } else { 1.0 - x }
    let row = (points : Array[@values.Vec3], i : Int32) => {
      weighted(at(points, i), 1.0)
    }
    let net : Array[Array[@geom.HPoint]] = []
    for i in 0..<rib.p.length() {
      let line = match c.cut {
        Flat(_, _) => [row(rib.p, i), row(rib.q, i)]
        Round(_) => {
          let m = at(rib.m, i)
          let mid : @geom.HPoint = {
            x: m.x,
            y: m.y,
            z: m.z,
            w: at(rib.w, i).x,
          }
          [row(rib.p, i), mid, row(rib.q, i)]
        }
      }
      net.push(if from_flat { line } else { line.rev() })
    }
    let rail = (edge : Int32, r : (Double, Double), x : Double, forward) => {
      let use_ : DUse = {
        edge,
        forward,
        pcurve: straight2(r, v2(r.0, x_of(x)), v2(r.1, x_of(x))),
      }
      use_
    }
    let across = (j : Int32) => {
      let e = at(ends, j)
      let use_ : DUse = {
        edge: e.across,
        forward: (j == 1) == from_flat,
        pcurve: match e.slant {
          None => {
            let s = square(c, j)
            straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0)))
          }
          Some(slant) => {
            let (knots, points) = fitted(x => v3(slant(x), x_of(x), 0.0))
            Spline(knots~, points=points.map(p => v2(p.x, p.y)))
          }
        },
      }
      use_
    }
    let a = rail(on_flat, rp, 0.0, from_flat)
    let b = rail(on_wall, rq, 1.0, !from_flat)
    let loop_ = if from_flat {
      [a, across(1), b, across(0)]
    } else {
      [b, across(1), a, across(0)]
    }
    let (pick, edge, _) = at(run, k)
    draft.faces.push({
      surface: RationalSpline(
        u_knots=rib.knots,
        v_knots=match c.cut {
          Round(_) => [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
          Flat(_, _) => [0.0, 0.0, 1.0, 1.0]
        },
        homogeneous=net,
      ),
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: [loop_],
      forward: true,
      from: Blend(edge~, pick~),
    })
  }
  let expected = if first.convex { before - volume } else { before + volume }
  draft.check_clear([canal_taken(canals, ribs, beside)])
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
}

///|
/// The space the blends take, and some round it: as deep off the flat face as they go, and as
/// far from the edge.
fn canal_taken(
  canals : Array[Canal],
  ribs : Array[Ribs],
  beside : Array[Int32],
) -> Taken raise DressError {
  let c = at(canals, 0)
  let edge : Array[@values.Vec3] = []
  let mut far = 0.0
  let mut deep = 0.0
  let mut step = 0.0
  for k, c in canals {
    let rib = at(ribs, k)
    let mut last : @values.Vec3? = None
    for i in 0..<=128 {
      let s = i.to_double() / 128.0
      let place = (points : Array[@values.Vec3]) => {
        curve_at(Spline(knots=rib.knots, points~), s).0
      }
      let e = place(rib.e)
      let q = place(rib.q)
      far = fmax(far, fmax((place(rib.p) - e).len(), (q - e).len()))
      deep = fmax(deep, (q - c.origin).dot(c.normal).abs())
      if last is Some(p) {
        step = fmax(step, (e - p).len())
      }
      last = Some(e)
      edge.push(e)
    }
  }
  let side = if c.convex { -1.0 } else { 1.0 }
  let reach = far + 0.6 * step
  {
    depth: q => {
      let h = side * (q - c.origin).dot(c.normal)
      let slab = fmax(-h, h - deep)
      if slab > 0.0 {
        return slab
      }
      let mut near = @double.infinity
      for e in edge {
        let r = q - e
        near = fmin(near, r.dot(r))
      }
      fmax(slab, near.sqrt() - reach)
    },
    size: far,
    beside,
  }
}
