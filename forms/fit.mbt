// Bicubic B-spline patches on the subdivision surface of a cage: one for each quad, or tiles where
// one doesn't reach the tolerance. A quad with nothing but quads and plain edges round it has its
// patch exactly. The deviation is measured on the next finer grid of points; it is no bound.
// Ported from `crates/feature-forms/src/fitting.rs` and the files beside it, and from
// `solidcore/crates/solidcore-kernel/src/geom/spline_interpolation.rs`.

///|
/// The most points on all the grids of a level.
const MAX_SAMPLES : Int64 = 500000

///|
/// The most places along a side that a patch is fitted at.
const MAX_STATIONS : Int32 = 33

///|
/// How the patches meet at a smooth star point, an inner point of the cage with other than four
/// edges, none of them creased for good. The surface has one tangent plane there.
#derive(Eq)
pub(all) enum StarFit {
  /// Each patch on its own, as Finish fits them: their normals differ by a few degrees.
  Independent
  /// All with that plane, as an offset needs it.
  SharedTangentPlane
}

///|
/// The part of a quad that a patch covers, in its own parameters.
#derive(Eq)
pub(all) struct PatchChart {
  face : Int32
  u : (Double, Double)
  v : (Double, Double)
}

///|
pub fn PatchChart::whole(face : Int32) -> PatchChart {
  { face, u: (0, 1), v: (0, 1), }
}

///|
/// The places along a side that patches are fitted at: every one of `indices` of a side cut into
/// 2^`level` parts, the same from either end.
#derive(Eq)
pub(all) struct RootBasis {
  level : Int32
  indices : Array[Int32]
}

///|
pub(all) struct Fit {
  /// Where every patch is fitted at the same places.
  root_basis : RootBasis?
  patches : Array[@nurbs.NurbsSurface]
  /// The face of the cage that each patch belongs to.
  patch_roots : Array[Int32]
  charts : Array[PatchChart]
  /// The corners of each patch, at (0, 0), (1, 0), (1, 1) and (0, 1), by number: patches with two
  /// corners in common share the side between them. Empty for tiles.
  corners : Array[Array[Int32]]
  sampled_deviation : Double
  subdivision_level : Int32
}

///|
fn is_fit_tolerance(tolerance : Double) -> Unit raise FormError {
  if !(tolerance >= 1.0e-6 && tolerance <= 1.0) {
    refuse("CAD fit tolerance must be 0.000001..1 mm")
  }
}

///|
/// A refusal that says which tolerance would do.
fn[T] fit_failure(why : String, deviation : Double) -> T raise FormError {
  if !(deviation >= 0.0 && deviation <= 1.0) {
    refuse(why)
  }
  let up = (deviation * 1000000.0).ceil() / 1000000.0
  let retry = if up > deviation { up } else { up + 0.000001 }
  let retry = if retry < 1.0 { retry } else { 1.0 }
  refuse("\{why}. Try a CAD fit tolerance of at least \{micro(retry)} mm")
}

///|
/// A number with six decimals.
fn micro(x : Double) -> String {
  if x.is_inf() {
    return "inf"
  }
  let n = (x * 1000000.0).round().to_int64()
  let rest = (n % 1000000L).to_string()
  "\{n / 1000000L}.\{"0".repeat(6 - rest.length())}\{rest}"
}

///|
fn too_many_samples(roots : Int32, width : Int32) -> Bool {
  roots.to_int64() * width.to_int64() * width.to_int64() > MAX_SAMPLES
}

///|
/// The surface points of every quad on a grid of 2^`level` steps, along v within along u.
fn Cage::patch_grids(
  self : Cage,
  level : Int32,
) -> Array[Array[@values.Vec3]] raise FormError {
  if self.faces.any(f => f.length() != 4) {
    refuse("CAD fitting currently requires quad root patches")
  }
  self.refined_budget(level, limit=7, budget=MAX_EVAL_FACES)
  let n = 1 << level
  let width = n + 1
  let roots = self.faces.length()
  // Where the corners of each refined face are on the grid of its quad, four numbers a face.
  let places = Array::makei(4 * roots, i => {
    match i % 4 {
      0 => 0
      1 => n * width
      2 => n * width + n
      _ => n
    }
  })
  sample_grids(self, Array::makei(roots, i => i), places, level, width, roots)
}

///|
/// The surface points on a grid of `width` lines each way for each of `roots` charts. Of each face
/// of the cage `owner` has the chart, and `places` where its corners are on that chart's grid, four
/// numbers a face; the cage is refined `steps` times until it has a face for every cell.
fn sample_grids(
  cage : Cage,
  owner : Array[Int32],
  places : Array[Int32],
  steps : Int32,
  width : Int32,
  roots : Int32,
) -> Array[Array[@values.Vec3]] raise FormError {
  if too_many_samples(roots, width) {
    refuse("patch sample budget exceeded")
  }
  let mut cage = cage
  let mut places = places
  let mut owner = owner
  for _ in 0..<steps {
    let next = Array::make(4 * places.length(), 0)
    let below = Array::make(4 * owner.length(), 0)
    for f, root in owner {
      let mut center = 0
      for i in 0..<4 {
        center += places[4 * f + i]
      }
      for i in 0..<4 {
        let a = places[4 * f + i]
        let at = 16 * f + 4 * i
        below[4 * f + i] = root
        next[at] = a
        next[at + 1] = (a + places[4 * f + (i + 1) % 4]) / 2
        next[at + 2] = center / 4
        next[at + 3] = (a + places[4 * f + (i + 3) % 4]) / 2
      }
    }
    cage = cage.step()
    places = next
    owner = below
  }
  let limit = cage.limit_vertices()
  let nowhere = @values.vec3(@double.not_a_number, 0, 0)
  let grids = Array::makei(roots, _ => Array::make(width * width, nowhere))
  for f, face in cage.faces {
    for i, v in face {
      grids[owner[f]][places[4 * f + i]] = limit[v]
    }
  }
  if !grids.all(g => g.all(p => p.is_finite())) {
    refuse("incomplete patch sample grid")
  }
  grids
}

///|
/// The tangents that the sides of a patch have at its corners (0, 0), (1, 0), (1, 1) and (0, 1):
/// towards the next corner and towards the one before.
type CornerTangents = Array[(@values.Vec3?, @values.Vec3?)]

///|
fn free_corners() -> CornerTangents {
  Array::make(4, (None, None))
}

///|
fn[T] spline_fault(why : String) -> T raise FormError {
  refuse("spline interpolation: invalid input: \{why}")
}

///|
fn[T] space_fault(why : @nurbs.SpaceRefusal) -> T raise FormError {
  refuse("spline space: \{@debug.to_string(why)}")
}

///|
/// The cubic patch through a grid of points at `parameters` in both directions, whose sides leave
/// its corners along `tangents` where given.
fn fit_grid(
  samples : Array[@values.Vec3],
  parameters : Array[Double],
  tangents : CornerTangents,
) -> @nurbs.NurbsSurface raise FormError {
  let n = parameters.length()
  if n < 4 || n > 65 || samples.length() != n * n {
    misfit("a cubic tensor fit requires a complete bounded grid")
  }
  let plain = @nurbs.interpolate_cubic_tensor(samples, parameters, p => p) catch {
    e => spline_fault(e.reason())
  }
  let points = plain.controls.map(c => @values.vec3(c[0], c[1], c[2]))
  if tangents.all(t => t.0 is None && t.1 is None) {
    surface_of(plain.knots, points)
  } else {
    let (knots, points) = with_tangents(
      samples,
      parameters,
      tangents,
      plain.knots,
      points,
    ) catch {
      e => space_fault(e)
    }
    surface_of(knots, points)
  }
}

///|
/// The knot that an axis gains in its first and last span, as a part of the span from the end: near
/// it a tangent bends only its corner.
const END_KNOT : Double = 0.1

///|
/// The fit `knots`, `plain` with the given tangents at its corners. Every sample is still met; where
/// no tangent is given the sides leave as they did. So a side depends only on what is given along it.
fn with_tangents(
  samples : Array[@values.Vec3],
  parameters : Array[Double],
  tangents : CornerTangents,
  knots : Array[Double],
  plain : Array[@values.Vec3],
) -> (Array[Double], Array[@values.Vec3]) raise @nurbs.SpaceRefusal {
  let n = parameters.length()
  let net = Array::makei(n, v => Array::makei(n, u => vector(plain[v * n + u])))
  let space = @nurbs.Space::new(3, knots)
  let (a, b) = space.domain()
  let refined = space.refined([
    a + END_KNOT * (knots[4] - a),
    b + END_KNOT * (knots[n - 1] - b),
  ])
  let hermite = @nurbs.Interpolant::complete(refined, parameters)
  let rows = []
  for c in hermite.conds() {
    rows.push(space.basis(c.t, c.der))
  }
  // Along an axis: the places, then the slopes at its start and end.
  let last = n - 1
  let start = n
  let end = n + 1
  let given : Map[Int32, @geom.HPoint] = Map([])
  let give = (u : Int32, v : Int32, t : @values.Vec3?, sign : Double) => {
    if t is Some(t) {
      given[u * (n + 2) + v] = vector(t.scale(sign))
    }
  }
  give(start, 0, tangents[0].0, 1)
  give(0, start, tangents[0].1, 1)
  give(last, start, tangents[1].0, 1)
  give(end, 0, tangents[1].1, -1)
  give(end, last, tangents[2].0, -1)
  give(last, end, tangents[2].1, -1)
  give(0, end, tangents[3].0, -1)
  give(start, last, tangents[3].1, 1)
  let fitted = @nurbs.tensor_fit(hermite, hermite, (u, v) => {
    if u < n && v < n {
      return vector(samples[u * n + v])
    }
    match given.get(u * (n + 2) + v) {
      Some(t) => t
      None => @nurbs.contract(net, rows[v], rows[u])
    }
  })
  let out = []
  for v in 0..<(n + 2) {
    for across in fitted {
      out.push(across[v].xyz())
    }
  }
  (hermite.space().knots().to_owned(), out)
}

///|
fn vector(p : @values.Vec3) -> @geom.HPoint {
  { x: p.x, y: p.y, z: p.z, w: 0, }
}

///|
/// The tangent that the cubic through `points` has at its start.
fn start_tangent(
  parameters : Array[Double],
  points : Array[@values.Vec3],
) -> @values.Vec3 raise FormError {
  let fit = @nurbs.interpolate_curve(
    parameters,
    points.map(p => [p.x, p.y, p.z]),
    3,
  ) catch {
    e => spline_fault(e.reason())
  }
  let slope = try {
    let space = @nurbs.Space::new(3, fit.knots)
    let controls = fit.controls.map(c => vector(@values.vec3(c[0], c[1], c[2])))
    space.eval(controls, space.domain().0, 1)
  } catch {
    e => space_fault(e)
  }
  slope.xyz()
}

///|
fn surface_of(
  knots : Array[Double],
  controls : Array[@values.Vec3],
) -> @nurbs.NurbsSurface raise FormError {
  @nurbs.NurbsSurface::new(
    (3, 3),
    (knots, knots),
    controls,
    Array::make(controls.length(), 1.0),
  ) catch {
    e => refuse(e.to_string())
  }
}

///|
/// The tangents of the curves along the edges of a smooth star point brought into one plane: their
/// first harmonic round it, which the limit surface's own tangents are. What it drops are errors of
/// the fit.
fn star_tangents(slopes : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let n = slopes.length()
  let share = Array::makei(n, k => {
    @det.cos(TAU * k.to_double() / n.to_double()) * 2.0 / n.to_double()
  })
  Array::makei(n, j => {
    let mut sum = @values.vec3(0, 0, 0)
    for i, d in slopes {
      sum = sum + d.scale(share[(i - j).abs()])
    }
    sum
  })
}

///|
/// The bicubic patch of a quad that has only quads round it and no boundary or crease near.
fn Cage::exact_patches(
  self : Cage,
) -> Array[@nurbs.NurbsSurface?] raise FormError {
  let t = self.topology()
  let (edge_sharp, point_sharp) = self.sharpness(t)
  let out = []
  for f in 0..<self.faces.length() {
    out.push(
      match self.regular_net(t, edge_sharp, point_sharp, f) {
        None => None
        Some(net) =>
          Some(
            surface_of(
              [0, 0, 0, 0, 1, 1, 1, 1],
              regular_bezier(net.map(v => self.points[v])),
            ),
          )
      },
    )
  }
  out
}

///|
/// The four faces at a point, `None` unless they are quads with plain edges between them.
fn Cage::plain_fan(
  self : Cage,
  t : Topology,
  edge_sharp : Array[Double],
  point_sharp : Array[Double],
  v : Int32,
) -> Array[Int32]? {
  if t.incident[v].length() != 4 || point_sharp[v] > 0.0 {
    return None
  }
  let quads = []
  for ei in t.incident[v] {
    let e = t.edges[ei]
    if edge_sharp[ei] != 0.0 || e.second < 0 {
      return None
    }
    for f in e.sides() {
      if self.faces[f].length() != 4 {
        return None
      }
      if !quads.contains(f) {
        quads.push(f)
      }
    }
  }
  if quads.length() == 4 {
    quads.sort()
    Some(quads)
  } else {
    None
  }
}

///|
/// The 4 by 4 points round a quad whose surface is one bicubic patch, along its first side first.
fn Cage::regular_net(
  self : Cage,
  t : Topology,
  edge_sharp : Array[Double],
  point_sharp : Array[Double],
  face : Int32,
) -> Array[Int32]? {
  guard self.faces[face] is [a, b, c, d] else { return None }
  let fan = v => self.plain_fan(t, edge_sharp, point_sharp, v)
  guard (fan(a), fan(b), fan(c), fan(d))
    is (Some(at_a), Some(at_b), Some(at_c), Some(at_d)) else {
    return None
  }
  // The quad across the side from `p` to `q`, and its far corners beside `p` and `q`.
  let across = (p : Int32, q : Int32) => {
    guard t.edge(p, q) is Some(ei) else { return None }
    let e = t.edges[ei]
    let other = if e.first == face { e.second } else { e.first }
    let quad = self.faces[other]
    guard quad.search(q) is Some(at) else { return None }
    if quad[(at + 1) % 4] == p {
      Some((other, quad[(at + 2) % 4], quad[(at + 3) % 4]))
    } else {
      None
    }
  }
  guard (across(a, b), across(b, c), across(c, d), across(d, a))
    is (
      Some((f0, a0, b0)),
      Some((f1, b1, c1)),
      Some((f2, c2, d2)),
      Some((f3, d3, a3)),
    ) else {
    return None
  }
  let beside = [f0, f1, f2, f3]
  beside.sort()
  beside.dedup()
  if beside.length() != 4 {
    return None
  }
  // The far corner of the quad that touches the face only at `v`.
  let diagonal = (v : Int32, fan : Array[Int32]) => {
    guard fan.iter().find_first(f => f != face && !beside.contains(f))
      is Some(f) else {
      return None
    }
    let quad = self.faces[f]
    guard quad.search(v) is Some(at) else { return None }
    Some(quad[(at + 2) % 4])
  }
  guard (
      diagonal(a, at_a),
      diagonal(b, at_b),
      diagonal(c, at_c),
      diagonal(d, at_d),
    )
    is (Some(aa), Some(bb), Some(cc), Some(dd)) else {
    return None
  }
  Some([aa, a0, b0, bb, a3, a, b, b1, d3, d, c, c1, dd, d2, c2, cc])
}

///|
/// A span of a uniform cubic B-spline as a Bézier patch.
fn regular_bezier(net : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let weights : Array[Array[Double]] = [
    [1, 4, 1, 0],
    [0, 4, 2, 0],
    [0, 2, 4, 0],
    [0, 1, 4, 1],
  ]
  let out = []
  for v in weights {
    for u in weights {
      let mut p = @values.vec3(0, 0, 0)
      for i, q in net {
        p = p + q.scale(u[i % 4] * v[i / 4] / 36.0)
      }
      out.push(p)
    }
  }
  out
}

///|
/// The corners `(root, corner)` round a smooth star point in turn: the edge to the corner before one
/// is the edge to the corner after the next one.
type StarRing = Array[(Int32, Int32)]

///|
/// The rings of the smooth star points of a cage of quads. None when only two edges meet somewhere:
/// Finish gives such a corner charts of its own, a face for every span, which the denser fit at the
/// stars would multiply.
fn Cage::star_rings(self : Cage) -> Array[StarRing] raise FormError {
  let t = self.topology()
  if t.incident.any(e => e.length() == 2) {
    return []
  }
  let (edge_sharp, point_sharp) = self.sharpness(t)
  // The corner of each face at each point, by the next point along the face.
  let corners : Array[Map[Int32, (Int32, Int32)]] = Array::makei(
    self.points.length(),
    _ => Map([]),
  )
  for root, face in self.faces {
    for i, v in face {
      corners[v][face[(i + 1) % 4]] = (root, i)
    }
  }
  let rings = []
  for v, edges in t.incident {
    let smooth = edges.all(e => {
      t.edges[e].second >= 0 && edge_sharp[e] < FOR_GOOD
    })
    if edges.length() == 4 ||
      edges.is_empty() ||
      point_sharp[v] >= FOR_GOOD ||
      !smooth {
      continue
    }
    let mut first = @int.MAX_VALUE
    for next in corners[v].keys() {
      if next < first {
        first = next
      }
    }
    let ring = [corners[v][first]]
    while ring.length() < edges.length() {
      let (root, corner) = ring[ring.length() - 1]
      guard corners[v].get(self.faces[root][(corner + 3) % 4]) is Some(next) else {
        refuse("vertex fan is not a closed cycle")
      }
      ring.push(next)
    }
    rings.push(ring)
  }
  rings
}

///|
/// How many patches and edges a fit with shared tangent planes has; `None` where there are no star
/// points that it would treat apart.
pub fn Cage::star_fit_counts(self : Cage) -> (Int32, Int32)? raise FormError {
  let quads = if self.faces.all(f => f.length() == 4) {
    self
  } else {
    self.step()
  }
  if quads.star_rings().is_empty() {
    None
  } else {
    Some((quads.faces.length(), quads.topology().edges.length()))
  }
}

///|
/// The tangents at the corners of each patch: round every ring those of the plain curves along the
/// edges brought into one plane. Both patches along an edge get the same.
fn corner_tangents(
  rings : Array[StarRing],
  grids : Array[Array[@values.Vec3]],
  span : Int32,
  stations : Array[Int32],
  parameters : Array[Double],
) -> Array[CornerTangents] raise FormError {
  let out = Array::makei(grids.length(), _ => free_corners())
  for ring in rings {
    let plain = []
    for at in ring {
      let (root, corner) = at
      plain.push(
        start_tangent(
          parameters,
          stations.map(s => {
            let (u, v) = match corner {
              0 => (s, 0)
              1 => (span, s)
              2 => (span - s, span)
              _ => (0, span - s)
            }
            grids[root][u * (span + 1) + v]
          }),
        ),
      )
    }
    let shared = star_tangents(plain)
    for i, at in ring {
      let (root, corner) = at
      out[root][corner] = (
        Some(shared[i]),
        Some(shared[(i + 1) % shared.length()]),
      )
    }
  }
  out
}

///|
/// The largest distance of a patch from a finer grid of points, and where on the grid.
fn farthest_sample(
  patch : @nurbs.NurbsSurface,
  reference : Array[@values.Vec3],
  steps : Int32,
) -> (Double, Int32, Int32) raise FormError {
  let mut worst = 0.0
  let mut at = (0, 0)
  for i in 0..<=steps {
    for j in 0..<=steps {
      let p = patch.eval(
        i.to_double() / steps.to_double(),
        j.to_double() / steps.to_double(),
      ) catch {
        e => refuse(e.to_string())
      }
      let d = p.dist(reference[i * (steps + 1) + j])
      if d > worst {
        worst = d
        at = (i, j)
      }
    }
  }
  (worst, at.0, at.1)
}

///|
/// The points of a grid at the stations of a basis.
fn at_stations(
  grid : Array[@values.Vec3],
  stations : Array[Int32],
  width : Int32,
) -> Array[@values.Vec3] {
  let out = []
  for i in stations {
    for j in stations {
      out.push(grid[i * width + j])
    }
  }
  out
}

///|
/// One patch for every quad, all fitted at the same places: more of them near the worst place until
/// the tolerance is met. `None` when that takes too many; `last` has the deviation then.
fn fit_roots(
  faces : Array[Array[Int32]],
  grids : Array[Array[@values.Vec3]],
  fine : Array[Array[@values.Vec3]],
  level : Int32,
  tolerance : Double,
  last : Ref[Double],
  exact : Array[@nurbs.NurbsSurface?],
  rings : Array[StarRing],
) -> Fit? raise FormError {
  let span = 1 << level
  let chosen = Array::make(span + 1, false)
  let choose = (i : Int32) => {
    chosen[i] = true
    chosen[span - i] = true
  }
  let first = if span < 8 { span } else { 8 }
  for i in 0..<=first {
    choose(i * span / first)
  }
  // Two more places at each end beside a star point, where the surface's parameters are singular.
  let near = if rings.is_empty() {
    [1, 2, 4]
  } else {
    [1, 2, 4, 3, 3 * span / 16]
  }
  for i in near {
    if i < span / 2 {
      choose(i)
    }
  }
  while true {
    let stations = []
    for i, on in chosen {
      if on {
        stations.push(i)
      }
    }
    let parameters = stations.map(i => i.to_double() / span.to_double())
    let tangents = corner_tangents(rings, grids, span, stations, parameters)
    let patches = []
    let mut worst = 0.0
    let mut at = (0, 0)
    for root, grid in grids {
      let patch = match exact[root] {
        Some(patch) => patch
        None =>
          fit_grid(
            at_stations(grid, stations, span + 1),
            parameters,
            tangents[root],
          )
      }
      let (d, i, j) = farthest_sample(patch, fine[root], 2 * span)
      if d > worst {
        worst = d
        at = (i, j)
      }
      patches.push(patch)
    }
    last.val = worst
    if worst <= tolerance {
      return Some(
        whole_fit(
          faces,
          patches,
          worst,
          level,
          Some({ level, indices: stations, }),
        ),
      )
    }
    let count = () => chosen.filter(on => on).length()
    let before = count()
    for i in [at.0, at.1] {
      // The worst place may lie between two points of the grid.
      choose(i / 2)
      choose((i + 1) / 2)
    }
    if count() == before {
      let mut next = -1
      let mut nearest = @int.MAX_VALUE
      for i in 1..<span {
        let to_first = (2 * i - at.0).abs()
        let to_second = (2 * i - at.1).abs()
        let d = if to_first < to_second { to_first } else { to_second }
        if !chosen[i] && d < nearest {
          next = i
          nearest = d
        }
      }
      if next >= 0 {
        choose(next)
      }
    }
    if count() == before || count() > MAX_STATIONS {
      return None
    }
  }
  None
}

///|
/// A fit with one patch for each quad.
fn whole_fit(
  corners : Array[Array[Int32]],
  patches : Array[@nurbs.NurbsSurface],
  sampled_deviation : Double,
  subdivision_level : Int32,
  root_basis : RootBasis?,
) -> Fit {
  {
    root_basis,
    patch_roots: Array::makei(patches.length(), i => i),
    charts: Array::makei(patches.length(), i => PatchChart::whole(i)),
    corners,
    patches,
    sampled_deviation,
    subdivision_level,
  }
}

///|
/// The least level that patches at a star point are fitted at. Inside the first span their seams kink
/// by up to 0.25° at level 4 and 0.11° at level 5; the kernel offsets a seam within 0.5° as one edge
/// of both faces.
const STAR_LEVEL : Int32 = 5

///|
/// One patch for every quad within `tolerance`, fitted on a grid of at least 2^`minimum_level` steps.
pub fn Cage::fit_root_patches(
  self : Cage,
  tolerance : Double,
  minimum_level~ : Int32 = 2,
  stars~ : StarFit = Independent,
) -> Fit raise FormError {
  is_fit_tolerance(tolerance)
  if self.faces.any(f => f.length() != 4) {
    refuse("root surface fitting requires quads")
  }
  if minimum_level < 2 || minimum_level > 6 {
    refuse("root fitting requires a sampling level in 2..6")
  }
  let last = Ref(@double.infinity)
  let exact = self.exact_patches()
  let rings = if stars == SharedTangentPlane { self.star_rings() } else { [] }
  let start = if rings.is_empty() || minimum_level > STAR_LEVEL {
    minimum_level
  } else {
    STAR_LEVEL
  }
  let mut over : FormError? = None
  // The finer grids of one level are the grids of the next.
  let mut kept : (Int32, Array[Array[@values.Vec3]])? = None
  let levels = Array::makei(7 - start, i => start + i)
  for level = start - 1; level >= minimum_level; level = level - 1 {
    levels.push(level)
  }
  for level in levels {
    // A coarser level than the stars' only where the budget allows no finer one.
    if level < start && over is None {
      break
    }
    let fitted = try {
      let grids = match kept {
        Some((at, grids)) if at == level => grids
        _ => self.patch_grids(level)
      }
      let fine = self.patch_grids(level + 1)
      kept = Some((level + 1, fine))
      fit_roots(self.faces, grids, fine, level, tolerance, last, exact, rings)
    } catch {
      e => {
        if rings.is_empty() {
          raise e
        }
        if over is None {
          over = Some(e)
        }
        None
      }
    }
    if fitted is Some(fit) {
      return fit
    }
  }
  match over {
    Some(e) => raise e
    None =>
      refuse(
        "root surface sampled deviation \{micro(last.val)} mm exceeds \{micro(tolerance)} mm",
      )
  }
}

///|
/// The exact patches with the others fitted on only the faces near them, for a cage whose whole grid
/// would be too large.
fn Cage::fit_neighborhood(
  self : Cage,
  tolerance : Double,
) -> Fit? raise FormError {
  let mut level = 2
  while level <= 6 &&
        !too_many_samples(self.faces.length(), (1 << (level + 1)) + 1) {
    level += 1
  }
  if level > 6 {
    return None
  }
  let exact = self.exact_patches()
  let needed = Array::make(self.points.length(), false)
  for i, face in self.faces {
    if exact[i] is None {
      for v in face {
        needed[v] = true
      }
    }
  }
  // Every face at a corner of a fitted one: a step then keeps all that is round each new corner, so
  // the grids are those of the whole cage.
  let roots = []
  for i, face in self.faces {
    if face.any(v => needed[v]) {
      roots.push(i)
    }
  }
  if roots.is_empty() || roots.length() == self.faces.length() {
    return None
  }
  let near = { ..self, faces: roots.map(i => self.faces[i]), }.finish_edit()
  let part = near.cage.fit_root_patches(tolerance, minimum_level=level)
  let patches = []
  for i, patch in exact {
    patches.push(
      match patch {
        Some(patch) => patch
        None => part.patches[roots.binary_search(i).unwrap()]
      },
    )
  }
  Some(
    whole_fit(
      self.faces,
      patches,
      part.sampled_deviation,
      part.subdivision_level,
      None,
    ),
  )
}

///|
/// Patches that cover the surface of the cage within `tolerance`, 0.000001 to 1 mm: one for every
/// quad where that is enough, else tiles. A face with another number of corners becomes a quad for
/// each corner.
pub fn Cage::fit_patches(
  self : Cage,
  tolerance : Double,
  stars~ : StarFit = Independent,
) -> Fit raise FormError {
  is_fit_tolerance(tolerance)
  if self.faces.any(f => f.length() != 4) {
    self.validate()
    let fit = self.step().fit_patches(tolerance, stars~)
    let roots = []
    for i, face in self.faces {
      for _ in face {
        roots.push(i)
      }
    }
    return {
      ..fit,
      root_basis: None,
      patch_roots: fit.patch_roots.map(r => roots[r]),
      subdivision_level: fit.subdivision_level + 1,
    }
  }
  return self.fit_root_patches(tolerance, stars~) catch {
    e =>
      // Tiles are fitted each on its own, without the plane asked for.
      if stars == SharedTangentPlane {
        raise e
      } else {
        self.fit_tiles(tolerance) catch {
          tiled => {
            let near = self.fit_neighborhood(tolerance) catch { _ => None }
            match near {
              Some(fit) => fit
              None => raise tiled
            }
          }
        }
      }
  }
}

///|
/// Tiles of at most 16 grid steps, on ever finer grids until the tolerance is met.
fn Cage::fit_tiles(
  self : Cage,
  tolerance : Double,
  levels~ : (Int32, Int32) = (2, 6),
) -> Fit raise FormError {
  let mut best = @double.infinity
  let mut kept : (Int32, Array[Array[@values.Vec3]])? = None
  for level in levels.0..<=levels.1 {
    let grids = match kept {
      Some((at, grids)) if at == level => grids
      _ => self.patch_grids(level)
    }
    let fine = self.patch_grids(level + 1) catch {
      FormError(why) =>
        fit_failure(
          "CAD fit validation budget: \{why}; best sampled deviation \{micro(best)} mm, requested \{micro(tolerance)} mm",
          best,
        )
    }
    kept = Some((level + 1, fine))
    let steps = 1 << level
    let span = if steps < 16 { steps } else { 16 }
    let tiles = steps / span
    let part = (i : Int32) => i.to_double() / tiles.to_double()
    let parameters = Array::makei(span + 1, i => {
      i.to_double() / span.to_double()
    })
    let patches = []
    let patch_roots = []
    let charts = []
    let mut worst = 0.0
    for root, grid in grids {
      for u in 0..<tiles {
        for v in 0..<tiles {
          let cut = (from : Array[@values.Vec3], span : Int32, steps : Int32) => {
            let out = []
            for i in 0..<=span {
              for j in 0..<=span {
                out.push(from[(u * span + i) * (steps + 1) + v * span + j])
              }
            }
            out
          }
          let patch = fit_grid(
            cut(grid, span, steps),
            parameters,
            free_corners(),
          )
          let reference = cut(fine[root], 2 * span, 2 * steps)
          let (d, _, _) = farthest_sample(patch, reference, 2 * span)
          if d > worst {
            worst = d
          }
          patches.push(patch)
          patch_roots.push(root)
          charts.push({
            face: root,
            u: (part(u), part(u + 1)),
            v: (part(v), part(v + 1)),
          })
        }
      }
    }
    if worst <= tolerance {
      return {
        root_basis: None,
        patches,
        patch_roots,
        charts,
        corners: [],
        sampled_deviation: worst,
        subdivision_level: level,
      }
    }
    if worst < best {
      best = worst
    }
  }
  fit_failure(
    "sampled CAD fit deviation \{micro(best)} mm exceeds \{micro(tolerance)} mm at the supported refinement budget",
    best,
  )
}

///|
/// Refuse places that no fit has, such as ones from a damaged file.
fn RootBasis::parameters(self : RootBasis) -> Array[Double] raise FormError {
  let n = self.indices.length()
  if self.level < 2 || self.level > 6 || n < 4 || n > MAX_STATIONS {
    refuse("root interpolation basis budget exceeded")
  }
  let span = 1 << self.level
  for i, at in self.indices {
    if (i == 0 && at != 0) ||
      (i > 0 && at <= self.indices[i - 1]) ||
      self.indices[n - 1 - i] != span - at {
      refuse("root interpolation requires distinct symmetric dyadic stations")
    }
  }
  self.indices.map(i => i.to_double() / span.to_double())
}

///|
/// The patches fitted at these places without a look at the tolerance. They are linear in the points
/// of the cage.
pub fn RootBasis::fit(
  self : RootBasis,
  cage : Cage,
) -> Array[@nurbs.NurbsSurface] raise FormError {
  let parameters = self.parameters()
  let exact = cage.exact_patches()
  let out = []
  for root, grid in cage.patch_grids(self.level) {
    out.push(
      match exact[root] {
        Some(patch) => patch
        None =>
          fit_grid(
            at_stations(grid, self.indices, (1 << self.level) + 1),
            parameters,
            free_corners(),
          )
      },
    )
  }
  out
}

///|
/// The same with the deviation measured on the next finer grid.
pub fn RootBasis::fit_checked(
  self : RootBasis,
  cage : Cage,
  tolerance : Double,
) -> Fit raise FormError {
  is_fit_tolerance(tolerance)
  let patches = self.fit(cage)
  let fine = cage.patch_grids(self.level + 1)
  let mut worst = 0.0
  for i, patch in patches {
    let (d, _, _) = farthest_sample(patch, fine[i], 2 << self.level)
    if d > worst {
      worst = d
    }
  }
  if worst > tolerance {
    refuse(
      "fixed root sampled deviation \{micro(worst)} mm exceeds \{micro(tolerance)} mm",
    )
  }
  whole_fit(cage.faces, patches, worst, self.level, Some(self))
}
