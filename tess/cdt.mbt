// `solidcore-tess/src/mesher/cdt.rs`: faces the structured grid cannot take (planar faces,
// trimmed faces, holes): a constrained Delaunay triangulation of the boundary loops in (u, v)
// scaled by the surface's mean metric, seeded with an equilateral lattice, refined wherever a
// triangle sags more than the tolerance from the surface, has a side longer than the target or
// bends more than the facet angle, then Ruppert refinement for shape. Constraint edges are never
// split, so the boundary stays exactly the shared edge nodes.

///|
/// Smallest angle Ruppert refinement aims for.
const MIN_ANGLE_DEG : Double = 25.0

///|
/// A side is split once it is this many times the target length (the lattice's own
/// sides, exactly the target, and the slightly longer ones where it meets the
/// boundary, stay whole).
const LONG : Double = 1.5

///|
/// Seeds closer than this fraction of the side length to the boundary are left
/// out.
const CLEARANCE : Double = 0.5

///|
/// Rounds of sag refinement.
const SAG_ROUNDS : Int32 = 16

///|
/// Most lattice seeds of one face.
const MAX_SEEDS : Double = 200000.0

///|
/// The circumradius to shortest side ratio of a triangle whose smallest angle is
/// `degrees`: `1 / (2 sin a)`.
fn angle_ratio(degrees : Double) -> Double {
  let sin = @det.sin(degrees * (PI / 180.0))
  if sin == 0.0 {
    inf
  } else {
    0.5 / sin
  }
}

///|
/// The smallest triangle (mm²) shaping still splits, for the chord tolerance
/// `tol`: a side a thousandth of the tolerance, squared.
fn smallest_area(tol : Double) -> Double {
  if tol.is_finite() && tol > 0.0 {
    let side = 1.0e-3 * tol
    side * side
  } else {
    0.0
  }
}

///|
/// The surface, for refining where the triangles leave it.
priv struct Sag {
  /// Point and unit normal (when not degenerate) at (u, v).
  eval : (@values.Vec2) -> (@values.Vec3, @values.Vec3?)?
  tol : Double
  /// Longest triangle side (mm).
  h : Double
  /// The facet angle, if any: corner normals turning more get a point in the middle.
  turn : Turn?
  /// Scale of u and v in the triangulation (the surface's mean |S_u|, |S_v|).
  scale : @values.Vec2
}

///|
/// How a flat face with no size asked of it is shaped.
priv struct Flat {
  /// The smallest angle (degrees) its triangles keep, where its boundary allows.
  min_angle : Double
  /// The most interior points that may take.
  max_points : Int32
  /// Triangles smaller than this (mm²) are left as they are.
  min_area : Double
}

///|
/// How to fill the inside of the loops.
priv struct Fill {
  /// Interior points (already inside the loops).
  seeds : Array[@values.Vec2]
  /// Refinement, adding at most this many points in all.
  refine : (Sag, Int32)?
  /// Ruppert refinement for shape after it.
  shape : Bool
  /// A flat face with no size asked of it (no `refine`): Ruppert refinement for shape
  /// alone.
  flat : Flat?
  /// A side crossing one already kept is left out instead of refusing the loops: the last
  /// resort for a face whose boundary crosses itself in (u, v), so that a picture has no hole.
  lenient : Bool
}

///|
/// Triangulate the region bounded by `loops` (ranges of `boundary`, each closed).
/// Boundary vertices keep their indices; added points follow. Triangles are
/// counter-clockwise in (u, v). `None` when a loop cannot be kept as constraints (it
/// crosses itself or another).
fn triangulate(
  boundary : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  fill : Fill,
) -> (Array[@values.Vec2], Array[Triangle])? {
  if boundary.iter().any(p => !p.is_finite()) {
    return None
  }
  let scale : @values.Vec2 = match fill.refine {
    Some((sag, _)) if sag.scale.is_finite() &&
      sag.scale.x > 0.0 &&
      sag.scale.y > 0.0 => sag.scale
    _ => { x: 1.0, y: 1.0, }
  }
  let from = (p : @values.Vec2) => @values.Vec2::{
    x: p.x / scale.x,
    y: p.y / scale.y,
  }
  let to = (p : @values.Vec2) => {
    no_underflow({ x: p.x * scale.x, y: p.y * scale.y, })
  }
  guard bounded(boundary.map(to), loops, fill.lenient)
    is Some({ cdt, index, slits, }) else {
    return None
  }
  for s in fill.seeds {
    if s.is_finite() {
      ignore(cdt.insert(to(s)))
    }
  }
  let constraints = cdt.constraints
  if fill.refine is None && fill.flat is Some(flat) {
    cdt.refine(angle_ratio(flat.min_angle), flat.min_area, flat.max_points)
  }
  if fill.refine is Some((sag, budget)) {
    let added = refine_sag(cdt, sag, budget, from, slits)
    if fill.shape {
      let before = cdt.vertices()
      cdt.refine(
        angle_ratio(MIN_ANGLE_DEG),
        smallest_area(sag.tol),
        (budget - added).max(0),
      )
      let shaped = cdt.vertices() - before
      // Shaping flips sides and adds points of its own; the triangles it leaves may
      // sag again (a long strip round a cylinder), so the sag is checked once more.
      if shaped > 0 {
        ignore(
          refine_sag(cdt, sag, (budget - (added + shaped)).max(0), from, slits),
        )
      }
    }
  }
  // A split constraint would put a point on the boundary the neighbour does not
  // have.
  if cdt.constraints != constraints {
    return None
  }
  Some(collect(cdt, index, boundary.length(), slits, from))
}

///|
/// A face's boundary loops triangulated with their sides as constraints, before it
/// is filled.
priv struct Bounded {
  cdt : Cdt
  /// Each vertex's index in the output: the first boundary node there.
  index : Array[Int32]
  /// The sides the loops run along both ways.
  slits : Map[(Int32, Int32), Unit]
}

///|
/// The constrained Delaunay triangulation of `points` with the sides of `loops` as
/// constraints. `None` when a side crosses one already kept, unless `lenient`: then it is left
/// out.
fn bounded(
  points : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  lenient : Bool,
) -> Bounded? {
  guard spread_vertices(points) is Some((cdt, handles)) else { return None }
  let index = Array::make(cdt.vertices(), -1)
  for i, h in handles {
    if index[h] < 0 {
      index[h] = i
    }
  }
  // A side the loops run along both ways (a slit, where a face's boundary goes out
  // along a line its two sides share and back) bounds the face on neither.
  let sides : Array[(Int32, Int32)] = []
  for r in loops {
    let n = r.1 - r.0
    for k in 0..<n {
      let a = handles[r.0 + k]
      let b = handles[r.0 + (k + 1) % n]
      if a != b {
        sides.push((a, b))
      }
    }
  }
  let slits = slits_of(sides)
  for s in sides {
    let (a, b) = s
    if cdt.has_constraint(a, b) {
      continue
    }
    if !cdt.constrain(a, b) && !lenient {
      return None
    }
  }
  Some({ cdt, index, slits, })
}

///|
/// The sides a boundary runs along an even number of times (a slit: out along a
/// line and back): the region lies on both sides of them.
fn slits_of(sides : Array[(Int32, Int32)]) -> Map[(Int32, Int32), Unit] {
  let out = Map([])
  if sides.is_empty() {
    return out
  }
  let keyed = sides.map(s => in_order(s.0, s.1))
  keyed.sort()
  let mut run = 1
  for i in 1..<(keyed.length() + 1) {
    if i < keyed.length() && keyed[i] == keyed[i - 1] {
      run += 1
    } else {
      if run % 2 == 0 {
        out[keyed[i - 1]] = ()
      }
      run = 1
    }
  }
  out
}

///|
/// Point lists this long or longer are inserted in a biased randomized order;
/// shorter ones keep their order along the loop.
const SPREAD_ORDER : Int32 = 1024

///|
/// A triangulation of `points` and each point's vertex, in the points' order. Two
/// points at one place share a vertex.
fn spread_vertices(points : Array[@values.Vec2]) -> (Cdt, Array[Int32])? {
  let cdt = Cdt::new()
  let handles = Array::make(points.length(), -1)
  let place = (i : Int32) => {
    match cdt.insert(points[i]) {
      Some(v) => {
        handles[i] = v
        true
      }
      None => false
    }
  }
  if points.length() < SPREAD_ORDER {
    for i in 0..<points.length() {
      guard place(i) else { return None }
    }
  } else {
    for i in brio_order(points) {
      guard place(i) else { return None }
    }
  }
  Some((cdt, handles))
}

///|
/// The indices of `points` in rounds, each sorted along a Hilbert curve: a point's
/// round is the count of leading zeros of a hash of its index, so about half the
/// points fall in the last round, a quarter in the one before, and so on (Amenta, Choi
/// and Rote 2003, BRIO). The hash is fixed, so the order is the same on every run.
fn brio_order(points : Array[@values.Vec2]) -> Array[Int32] {
  let bbox = ParamBox::of(points)
  let cell = (v : Double, r : (Double, Double)) => {
    let t = if r.1 > r.0 { (v - r.0) / (r.1 - r.0) } else { 0.0 }
    (t * 65535.0).within(0.0, 65535.0).to_int()
  }
  let keyed = points.mapi((i, p) => {
    let round = mix(i.to_int64().reinterpret_as_uint64()).clz()
    (-round, hilbert_key(cell(p.x, bbox.u), cell(p.y, bbox.v)), i)
  })
  keyed.sort()
  keyed.map(k => k.2)
}

///|
/// A fixed 64-bit mix of `x` (the SplitMix64 finaliser).
fn mix(x : UInt64) -> UInt64 {
  let x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9UL
  let x = (x ^ (x >> 27)) * 0x94D049BB133111EBUL
  x ^ (x >> 31)
}

///|
/// The distance of cell (`x`, `y`) along a Hilbert curve over a 2¹⁶ × 2¹⁶ grid.
fn hilbert_key(x : Int32, y : Int32) -> Int64 {
  let mut x = x
  let mut y = y
  let mut key = 0L
  let mut s = 1 << 15
  while s > 0 {
    let rx = if (x & s) != 0 { 1 } else { 0 }
    let ry = if (y & s) != 0 { 1 } else { 0 }
    key += s.to_int64() * s.to_int64() * ((3 * rx) ^ ry).to_int64()
    if ry == 0 {
      if rx == 1 {
        x = 65535 - x.min(65535)
        y = 65535 - y.min(65535)
      }
      let t = x
      x = y
      y = t
    }
    s = s >> 1
  }
  key
}

///|
/// The triangles of `cdt` inside the region its constraints bound, with the points
/// added after the boundary's `n` in the order the triangles first use them, each back
/// in (u, v) by `from`.
fn collect(
  cdt : Cdt,
  index : Array[Int32],
  n : Int32,
  slits : Map[(Int32, Int32), Unit],
  from : (@values.Vec2) -> @values.Vec2,
) -> (Array[@values.Vec2], Array[Triangle]) {
  let extra = []
  let tris = []
  let names = Array::makei(cdt.vertices(), v => {
    if v < index.length() {
      index[v]
    } else {
      -1
    }
  })
  let region = cdt.region(slits)
  let name = (v : Int32) => {
    if names[v] < 0 {
      names[v] = n + extra.length()
      extra.push(from(cdt.at(v)))
    }
    names[v]
  }
  for t in 0..<cdt.triangles() {
    if region[t] && cdt.real(t) {
      let (a, b, c) = cdt.corners(t)
      let a = name(a)
      let b = name(b)
      tris.push((a, b, name(c)))
    }
  }
  (extra, tris)
}

///|
/// Insert the parameters of the surface point under every triangle centre that lies
/// more than the tolerance from the triangle or whose corner normals turn more than
/// the facet angle, and under the middle of every non-constraint side that sags more
/// than the tolerance or is longer than `LONG` times `h`, until none does or `budget`
/// points were added. Returns the points added.
fn refine_sag(
  cdt : Cdt,
  sag : Sag,
  budget : Int32,
  from : (@values.Vec2) -> @values.Vec2,
  slits : Map[(Int32, Int32), Unit],
) -> Int32 {
  let mut added = 0
  // Per vertex: its surface point and normal, once.
  let cache : Array[(@values.Vec3, @values.Vec3?)?] = []
  let known : Array[Bool] = []
  let at = (v : Int32) => {
    while known.length() <= v {
      known.push(false)
      cache.push(None)
    }
    if !known[v] {
      cache[v] = (sag.eval)(from(cdt.at(v)))
      known[v] = true
    }
    cache[v]
  }
  // Triangles that already passed every check need not be looked at again.
  let passed : Map[Triangle, Unit] = Map([])
  // Whether a side is to be split at its middle, once per side.
  let edge_split : Map[(Int32, Int32), Bool] = Map([])
  let angle = (a : @values.Vec3, b : @values.Vec3) => {
    @det.acos(a.dot(b).within(-1.0, 1.0))
  }
  for _ in 0..<SAG_ROUNDS {
    // `(point, located)`: `located` when `point` was already checked off the
    // boundary.
    let todo : Array[(@values.Vec2, Bool)] = []
    let region = cdt.region(slits)
    for t in 0..<cdt.triangles() {
      if !region[t] || !cdt.real(t) {
        continue
      }
      let (i, j, k) = cdt.corners(t)
      let key = {
        let (a, b) = in_order(i, j)
        if k < a {
          (k, a, b)
        } else if k < b {
          (a, k, b)
        } else {
          (a, b, k)
        }
      }
      if passed.contains(key) {
        continue
      }
      let pi = cdt.at(i)
      let pj = cdt.at(j)
      let pk = cdt.at(k)
      let c : @values.Vec2 = {
        x: (pi.x + pj.x + pk.x) / 3.0,
        y: (pi.y + pj.y + pk.y) / 3.0,
      }
      guard at(i) is Some((a, na)) &&
        at(j) is Some((b, nb)) &&
        at(k) is Some((d, nd)) else {
        passed[key] = ()
        continue
      }
      let mut middle = 0.0
      let mut folds = false
      if (sag.eval)(from(c)) is Some((s, nc)) {
        middle = s.dist((a + b + d).scale(1.0 / 3.0))
        if nc is Some(nc) {
          for n in [na, nb, nd] {
            if n is Some(n) && angle(n, nc) > QUARTER_TURN {
              folds = true
            }
          }
        }
      }
      // Whatever the tolerance, the surface under a triangle turns at most a quarter
      // turn from any of its corners, as no edge segment spans more of its curve.
      let exceeds = () => {
        guard sag.turn is Some(turn) else { return false }
        // The widest turn between two corner normals, over the sides that are not
        // the boundary's.
        let mut spread = 0.0
        if na is Some(na) && nb is Some(nb) && nd is Some(nd) {
          for side in [(na, nb, 0), (nb, nd, 1), (nd, na, 2)] {
            if !cdt.fixed[3 * t + side.2] {
              spread = spread.fmax(angle(side.0, side.1))
            }
          }
        }
        turn.exceeds(spread, middle)
      }
      let side_middle = (e : Int32) => {
        let p = cdt.at(cdt.org[e])
        let q = cdt.at(cdt.org[next_of(e)])
        @values.Vec2::{ x: 0.5 * (p.x + q.x), y: 0.5 * (p.y + q.y), }
      }
      if middle > sag.tol || folds || exceeds() {
        // A sliver whose corners lie on one line to rounding has its centroid on the
        // boundary chord, where inserting it would split the boundary: it is split
        // at the middles of its inner sides instead.
        let cm = no_underflow(c)
        if !(cdt.locate(cm.x, cm.y, t) is OnEdge(e) && cdt.fixed[e]) {
          todo.push((cm, true))
          continue
        }
        for e in (3 * t)..<(3 * t + 3) {
          if !cdt.fixed[e] {
            todo.push((no_underflow(side_middle(e)), false))
          }
        }
        continue
      }
      let mut any = false
      for side in [(a, b, 0), (b, d, 1), (d, a, 2)] {
        let e = 3 * t + side.2
        if cdt.fixed[e] {
          continue
        }
        let ends = in_order(cdt.org[e], cdt.org[next_of(e)])
        let m = side_middle(e)
        let needs = match edge_split.get(ends) {
          Some(x) => x
          None => {
            let x = side.0.dist(side.1) > LONG * sag.h ||
              (match (sag.eval)(from(m)) {
                Some((s, _)) => s.dist((side.0 + side.1).scale(0.5)) > sag.tol
                None => false
              })
            edge_split[ends] = x
            x
          }
        }
        if needs {
          todo.push((no_underflow(m), false))
          any = true
        }
      }
      if !any {
        passed[key] = ()
      }
    }
    if todo.is_empty() {
      return added
    }
    stable_sort(todo, (a, b) => {
      match total_cmp(a.0.x, b.0.x) {
        0 =>
          match total_cmp(a.0.y, b.0.y) {
            0 => b.1.compare(a.1)
            c => c
          }
        c => c
      }
    })
    let mut last : @values.Vec2? = None
    for item in todo {
      let (p, located) = item
      if last is Some(l) && l == p {
        continue
      }
      last = Some(p)
      if added >= budget {
        return added
      }
      // A point that lands on the boundary is no inner point.
      if !located && cdt.locate(p.x, p.y, cdt.near) is OnEdge(e) && cdt.fixed[e] {
        continue
      }
      if cdt.insert(p) is Some(_) {
        added += 1
      }
    }
  }
  added
}

///|
/// Seeds for a face: an equilateral (hexagonal) lattice over the parameter box
/// `bbox` with side `step` in each parameter (rows `step.y·√3/2` apart, every other row
/// shifted half a step), keeping the points inside the region bounded by the loops
/// (even–odd, so holes are out) and at least `CLEARANCE` of a side from the boundary in
/// the metric `scale`.
fn lattice(
  bbox : ParamBox,
  step : @values.Vec2,
  polys : Array[ArrayView[@values.Vec2]],
  scale : @values.Vec2,
) -> Array[@values.Vec2] {
  let out = []
  ignore(
    scan(bbox, step, polys, scale, q => {
      out.push(q)
      true
    }),
  )
  out
}

///|
/// Whether the face has room for a point of its own: a lattice point inside the loops
/// and clear of them (or too many to try).
fn has_room(
  bbox : ParamBox,
  step : @values.Vec2,
  polys : Array[ArrayView[@values.Vec2]],
  scale : @values.Vec2,
) -> Bool {
  let mut found = false
  let scanned = scan(bbox, step, polys, scale, _ => {
    found = true
    false
  })
  found || !scanned
}

///|
/// The lattice's points in turn, until `visit` says to stop. Whether they were tried: not
/// with a step or box that has no size, nor more than `MAX_SEEDS`.
fn scan(
  bbox : ParamBox,
  step : @values.Vec2,
  polys : Array[ArrayView[@values.Vec2]],
  scale : @values.Vec2,
  visit : (@values.Vec2) -> Bool,
) -> Bool {
  let whole = (r : (Double, Double)) => {
    r.0.is_finite() && r.1.is_finite() && r.1 > r.0
  }
  if !(step.is_finite() && step.x > 0.0 && step.y > 0.0) ||
    !(whole(bbox.u) && whole(bbox.v)) {
    return false
  }
  let row = step.y * 3.0.sqrt() * 0.5
  let rows = ((bbox.v.1 - bbox.v.0) / row).ceil()
  let cols = ((bbox.u.1 - bbox.u.0) / step.x).ceil()
  if !(rows * cols <= MAX_SEEDS) {
    return false
  }
  let near = Clearance::new(polys, scale, CLEARANCE * step.x * scale.x)
  let xs = []
  for j in 1..<rows.to_int() {
    let v = bbox.v.0 + row * j.to_double()
    xs.clear()
    for poly in polys {
      let n = poly.length()
      for k in 0..<n {
        let a = poly[k]
        let b = poly[(k + 1) % n]
        if (a.y > v) != (b.y > v) {
          xs.push(a.x + (v - a.y) * (b.x - a.x) / (b.y - a.y))
        }
      }
    }
    xs.sort_by(total_cmp)
    let shift = if j % 2 == 1 { 0.5 * step.x } else { 0.0 }
    let mut below = 0
    for i in 0..<(cols.to_int() + 1) {
      let u = bbox.u.0 + shift + step.x * i.to_double()
      while below < xs.length() && xs[below] < u {
        below += 1
      }
      if u < bbox.u.1 &&
        below % 2 == 1 &&
        !near.within({ x: u, y: v, }) &&
        !visit({ x: u, y: v, }) {
        return true
      }
    }
  }
  true
}

///|
/// The band between a face's boundary `loops` (ranges of the first `points`) and the
/// `stairs` of a grid inside it, triangulated with both as constraints and no point added:
/// triangles over `points`, counter-clockwise. `None` when a side crosses another.
fn band(
  points : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  stairs : Array[(Int32, Int32)],
  scale : @values.Vec2,
) -> Array[Triangle]? {
  // The points the band's sides join, each once, in the order the sides first reach
  // them.
  let rims = loop_sides(loops)
  let slot = Array::make(points.length(), -1)
  let order = []
  let reach = (i : Int32) => {
    if slot[i] < 0 {
      slot[i] = order.length()
      order.push(i)
    }
  }
  for list in [rims, stairs] {
    for s in list {
      reach(s.0)
      reach(s.1)
    }
  }
  if order.iter().any(i => !points[i].is_finite()) {
    return None
  }
  let at = order.map(i => {
    no_underflow({ x: points[i].x * scale.x, y: points[i].y * scale.y, })
  })
  guard spread_vertices(at) is Some((cdt, handles)) else { return None }
  // Two points at one place (pole copies) share a vertex: the first index names it.
  let index = Array::make(cdt.vertices(), -1)
  for k, i in order {
    if index[handles[k]] < 0 {
      index[handles[k]] = i
    }
  }
  let vertices = (s : (Int32, Int32)) => {
    (handles[slot[s.0]], handles[slot[s.1]])
  }
  let sides = rims.map(vertices)
  // The band runs along both sides of a slit (see `triangulate`): its sides bound it on
  // neither.
  let slits = slits_of(sides.filter(s => s.0 != s.1))
  sides.append(stairs.map(vertices))
  for s in sides {
    if s.0 != s.1 && !cdt.has_constraint(s.0, s.1) && !cdt.constrain(s.0, s.1) {
      return None
    }
  }
  let region = cdt.region(slits)
  let out = []
  for t in 0..<cdt.triangles() {
    if region[t] && cdt.real(t) {
      let (a, b, c) = cdt.corners(t)
      out.push((index[a], index[b], index[c]))
    }
  }
  Some(out)
}

///|
/// Boundary segments bucketed on a square grid (cell = the clearance), for "is this
/// point within the clearance of the boundary" in constant time per point.
priv struct Clearance {
  cells : Map[(Int32, Int32), Array[(@values.Vec2, @values.Vec2)]]
  scale : @values.Vec2
  r : Double
}

///|
fn Clearance::new(
  polys : Array[ArrayView[@values.Vec2]],
  scale : @values.Vec2,
  r : Double,
) -> Clearance {
  let cells = Map([])
  if !(r.is_finite() && r > 0.0) {
    return { cells, scale, r: 0.0, }
  }
  let to = (p : @values.Vec2) => @values.Vec2::{
    x: p.x * scale.x,
    y: p.y * scale.y,
  }
  let cell = (x : Double) => (x / r).floor().to_int()
  for poly in polys {
    let n = poly.length()
    for k in 0..<n {
      let a = to(poly[k])
      let b = to(poly[(k + 1) % n])
      let x0 = cell(a.x.fmin(b.x))
      let x1 = cell(a.x.fmax(b.x))
      let y0 = cell(a.y.fmin(b.y))
      let y1 = cell(a.y.fmax(b.y))
      // A segment much longer than the clearance is checked from every cell of its
      // box; cap that box.
      if (x1.to_int64() - x0.to_int64() + 1L) *
        (y1.to_int64() - y0.to_int64() + 1L) >
        4096L {
        continue
      }
      for x in x0..<(x1 + 1) {
        for y in y0..<(y1 + 1) {
          match cells.get((x, y)) {
            Some(list) => list.push((a, b))
            None => cells[(x, y)] = [(a, b)]
          }
        }
      }
    }
  }
  { cells, scale, r, }
}

///|
fn Clearance::within(self : Clearance, p : @values.Vec2) -> Bool {
  if self.r == 0.0 {
    return false
  }
  let p : @values.Vec2 = { x: p.x * self.scale.x, y: p.y * self.scale.y, }
  let cx = (p.x / self.r).floor().to_int()
  let cy = (p.y / self.r).floor().to_int()
  for x in (cx - 1)..<(cx + 2) {
    for y in (cy - 1)..<(cy + 2) {
      guard self.cells.get((x, y)) is Some(list) else { continue }
      for s in list {
        if segment_distance(p, s.0, s.1) < self.r {
          return true
        }
      }
    }
  }
  false
}

///|
fn segment_distance(
  p : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Double {
  let d = b - a
  let l2 = d.x * d.x + d.y * d.y
  let t = if l2 > 0.0 {
    (((p.x - a.x) * d.x + (p.y - a.y) * d.y) / l2).within(0.0, 1.0)
  } else {
    0.0
  }
  @det.hypot(p.x - a.x - t * d.x, p.y - a.y - t * d.y)
}
