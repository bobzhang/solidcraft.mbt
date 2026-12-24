// Ported from crates/kernel-solidcore/src/loft_rails.rs (`railed_ending`, `rail`, `rail_points`,
// `spaced`, `section_normals`, `section_planes`), sweep_path.rs (`rail_crossing`, `clean`) and
// solidcore-sweep sweep/loft_rails.rs (`turn_map`) and loft_rails/side_planes.rs (`side_planes`):
// guide rails for a loft, one or two of them. Between each two sections, stations are added:
// each is the plain loft there, moved so that the point of it a rail guides lands on the rail.

///|
/// How the rails size a loft's stations. Three or more rails move every station onto them all,
/// whichever is given of the first two.
#derive(Eq, @debug.Debug)
pub(all) enum RailFit {
  /// Alike every way across the loft.
  Scale
  /// Along the way to the rail (between the two rails) only.
  Stretch
  /// As `Scale` along one or two rails; along three or more the walls lean beside a section that
  /// is not square to the loft, as lofts saved with `rails_leaning` keep it.
  LeaningWarp
}

///|
/// The most curves a railed loft is skinned through, sections and even stations together.
const MAX_WIRES : Int32 = 33

///|
/// The most stations between two sections.
const MAX_PER_SPAN : Int32 = 15

///|
/// Steps between two even stations at which the rails are followed.
const TRACK_STEPS : Int32 = 8

///|
/// The most curves in all the sections and stations of a loft.
const MAX_ROW_CURVES : Int32 = 16384

///|
/// A section of a railed loft: its plane (a point and the normal) and its curves, one for each
/// run.
priv struct RailSection {
  origin : @values.Vec3
  normal : @values.Vec3
  curves : Array[@nurbs.CurveN]
}

///|
/// Where a rail meets a section: the point of the section it guides (the curve's index plus how
/// far along its range), that point, the nudge onto it from where the rail meets the plane, and
/// how far along the rail that is (segment and fraction).
priv struct Anchor {
  g : Double
  on : @values.Vec3
  nudge : @values.Vec3
  place : (Int32, Double)
}

///|
priv struct Rail {
  pts : Array[@values.Vec3]
  anchors : Array[Anchor]
}

///|
/// The points a loft follows a rail through, for a rail that is the chain of curves `path`.
pub fn rail_through(path : Array[@geom.PathSpan]) -> Array[@values.Vec3] {
  let pts : Array[@values.Vec3] = []
  for i, s in path {
    if i == 0 {
      pts.push(s.start())
    }
    pts.append(s.points_after_start(1.0e-2))
  }
  pts
}

///|
fn to_curve_n(c : SectionCurve) -> @nurbs.CurveN {
  {
    degree: c.degree,
    knots: c.knots,
    ctrl: c.points.map(h => [h.x, h.y, h.z, h.w]),
  }
}

///|
fn of_curve_n(c : @nurbs.CurveN) -> SectionCurve {
  {
    degree: c.degree,
    knots: c.knots,
    points: c.ctrl.map(h => hp(h[0], h[1], h[2], h[3])),
  }
}

///|
/// The point a homogeneous control point or value stands for.
fn space_point(h : Array[Double]) -> @values.Vec3 {
  v3(h[0] / h[3], h[1] / h[3], h[2] / h[3])
}

///|
fn curve_range(c : @nurbs.CurveN) -> (Double, Double) raise LoftError {
  (at(c.knots, c.degree), at(c.knots, c.ctrl.length()))
}

///|
fn curve_value(
  c : @nurbs.CurveN,
  t : Double,
) -> (Array[Double], Array[Double]) raise LoftError {
  match c.eval(t) {
    Some((h, d)) if h[3].abs() > 1.0e-300 => (h, d)
    _ => raise Failed("loft rails: section")
  }
}

///|
/// The point `f` (0…1) of the way along a curve's parameter range.
fn point_along(c : @nurbs.CurveN, f : Double) -> @values.Vec3 raise LoftError {
  let (t0, t1) = curve_range(c)
  space_point(curve_value(c, t0 + (t1 - t0) * clamp(f, 0.0, 1.0)).0)
}

///|
/// The middle of a section: the centroid of its curves by length, each knot span by 8-point
/// Gauss-Legendre.
fn length_centroid(
  section : Array[@nurbs.CurveN],
) -> @values.Vec3 raise LoftError {
  let mut sum = v3(0.0, 0.0, 0.0)
  let mut length = 0.0
  for c in section {
    let (lo, hi) = curve_range(c)
    for i in 1..<c.knots.length() {
      let a = fmax(c.knots[i - 1], lo)
      let b = fmin(c.knots[i], hi)
      if !(b > a) {
        continue
      }
      let mid = 0.5 * (a + b)
      let half = 0.5 * (b - a)
      for x in @nurbs.gauss_8 {
        let (h, d) = curve_value(c, mid + half * x.0)
        let p = space_point(h)
        // the rational point's derivative: (h' - p w') / w
        let speed = (v3(d[0], d[1], d[2]) - p.scale(d[3])).scale(1.0 / h[3])
        let ds = x.1 * half * speed.len()
        sum = sum + p.scale(ds)
        length = length + ds
      }
    }
  }
  guard length > 0.0 && sum.is_finite() else {
    raise Failed("loft rails: the plain loft")
  }
  sum.scale(1.0 / length)
}

///|
/// The point of a section (its curves) nearest `p`: where, the point, and how far it is. Each
/// curve is searched from its nearest of 256 even samples by golden-section search.
fn nearest_on(
  section : Array[@nurbs.CurveN],
  p : @values.Vec3,
) -> (Double, @values.Vec3, Double) raise LoftError {
  let samples = 256
  let ratio = 0.5 * (5.0.sqrt() - 1.0)
  let mut best : (Double, @values.Vec3, Double)? = None
  for k, c in section {
    let mut i = 0
    let mut least = @double.infinity
    for j in 0..<=samples {
      let d = distance(point_along(c, j.to_double() / samples.to_double()), p)
      if d < least {
        least = d
        i = j
      }
    }
    let mut lo = fmax(i.to_double() - 1.0, 0.0) / samples.to_double()
    let mut hi = fmin(i.to_double() + 1.0, samples.to_double()) /
      samples.to_double()
    for _ in 0..<80 {
      let a = hi - ratio * (hi - lo)
      let b = lo + ratio * (hi - lo)
      if distance(point_along(c, a), p) < distance(point_along(c, b), p) {
        hi = b
      } else {
        lo = a
      }
    }
    let f = 0.5 * (lo + hi)
    let q = point_along(c, f)
    let d = distance(q, p)
    match best {
      Some(b) if !(d < b.2) => ()
      _ => best = Some((k.to_double() + f, q, d))
    }
  }
  match best {
    Some(b) => b
    None => raise Failed("loft rails: section")
  }
}

///|
/// The rail's points, each unlike the one before.
fn cleaned(path : Array[@values.Vec3]) -> Array[@values.Vec3] raise LoftError {
  let out : Array[@values.Vec3] = []
  let big = (x : Double) => !(x.abs() < 1.0e9)
  let mut bad = path.length() < 2 || path.length() > 100000
  if !bad {
    for p in path {
      if !p.is_finite() || big(p.x) || big(p.y) || big(p.z) {
        bad = true
        break
      }
      if !(out.last() is Some(q) && !(distance(q, p) > 1.0e-9)) {
        out.push(p)
      }
    }
  }
  if bad || out.length() < 2 {
    raise Invalid(
      "a guide rail needs 2…100000 finite points along its length",
    )
  }
  out
}

///|
/// Where a rail polyline crosses the plane through `p` square to `t`: the first crossing at or
/// after `from` (segment index and fraction along it), with the position it was found at. Within
/// `tol` of the plane a rail's first and last points count as on it.
fn rail_crossing(
  rail : Array[@values.Vec3],
  p : @values.Vec3,
  t : @values.Vec3,
  from : (Int32, Double),
  tol : Double,
) -> (@values.Vec3, (Int32, Double))? {
  let f = (q : @values.Vec3) => (q - p).dot(t)
  let (k0, u0) = from
  guard rail.get(0) is Some(first) && rail.last() is Some(last) else {
    return None
  }
  if k0 == 0 && u0 == 0.0 && f(first).abs() <= tol {
    return Some((first, (0, 0.0)))
  }
  for k in k0..<(rail.length() - 1) {
    let b = rail[k + 1]
    let a = if k == k0 { lerp3(rail[k], b, u0) } else { rail[k] }
    let base = if k == k0 { u0 } else { 0.0 }
    let (fa, fb) = (f(a), f(b))
    if fa == 0.0 && (k != k0 || u0 == 0.0) {
      return Some((a, (k, base)))
    }
    if (fa < 0.0) != (fb < 0.0) || fb == 0.0 {
      let s = fa / (fa - fb)
      return Some((lerp3(a, b, s), (k, base + (1.0 - base) * s)))
    }
  }
  if f(last).abs() <= tol {
    let k = if rail.length() > 2 { rail.length() - 2 } else { 0 }
    Some((last, (k, 1.0)))
  } else {
    None
  }
}

///|
fn lerp3(a : @values.Vec3, b : @values.Vec3, t : Double) -> @values.Vec3 {
  a + (b - a).scale(t)
}

///|
/// The box diagonal of the control points of all the sections.
fn sections_size(
  sections : Array[Array[@nurbs.CurveN]],
) -> Double raise LoftError {
  let inf = @double.infinity
  let mut lo = v3(inf, inf, inf)
  let mut hi = v3(-inf, -inf, -inf)
  for s in sections {
    for c in s {
      for h in c.ctrl {
        let p = space_point(h)
        guard p.is_finite() else { raise Failed("loft rails: sections") }
        lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
        hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      }
    }
  }
  distance(lo, hi)
}

///|
/// The rail oriented toward the first section, and where it meets every section in order: every
/// section but the last at the first crossing after the section before, the last at the first
/// crossing walking back from the end.
fn anchored(
  given : Array[@values.Vec3],
  sections : Array[RailSection],
  tol : Double,
) -> Rail raise LoftError {
  let pts = cleaned(given)
  let n = pts.length()
  if n > 2 && distance(pts[0], pts[n - 1]) <= tol {
    raise Unsupported("a loft along a closed guide rail")
  }
  let back = pts.rev()
  let near = (p : @values.Vec3) => nearest_on(at(sections, 0).curves, p).2
  let turned = near(back[0]) < near(pts[0])
  let first = if turned { back } else { pts }
  let second = if turned { pts } else { back }
  let anchors = anchors_of(first, second, sections, tol) catch {
    Invalid(_) as e => {
      let other = anchors_of(second, first, sections, tol) catch {
        Invalid(_) => raise e
        x => raise x
      }
      return { pts: second, anchors: other, }
    }
    x => raise x
  }
  { pts: first, anchors, }
}

///|
/// Where the rail `points`, `back` the other way round, meets each section.
fn anchors_of(
  points : Array[@values.Vec3],
  back : Array[@values.Vec3],
  sections : Array[RailSection],
  tol : Double,
) -> Array[Anchor] raise LoftError {
  let mut cursor = (0, 0.0)
  let out : Array[Anchor] = []
  for i, section in sections {
    let missed = "a guide rail does not reach section \{i + 1}: a rail has to run from the first section to the last, through every one"
    let (hit, place) = if i + 1 == sections.length() {
      guard rail_crossing(back, section.origin, section.normal, (0, 0.0), tol)
        is Some((hit, (k, u))) else {
        raise Invalid(missed)
      }
      let j = points.length() - 2 - k
      let place = (if j > 0 { j } else { 0 }, 1.0 - u)
      if place.0 < cursor.0 || (place.0 == cursor.0 && place.1 < cursor.1) {
        raise Invalid(missed)
      }
      (hit, place)
    } else {
      guard rail_crossing(points, section.origin, section.normal, cursor, tol)
        is Some(x) else {
        raise Invalid(missed)
      }
      x
    }
    cursor = place
    let (g, on, d) = nearest_on(section.curves, hit)
    if d > tol {
      raise Invalid(
        "a guide rail crosses section \{i + 1}'s plane \{(d * 1000.0).round() / 1000.0} mm from its curves: a guide rail runs along the outside of the loft, through a point of every section's outline (a single curve through the middle of every section is a centerline instead)",
      )
    }
    out.push({ g, on, nudge: on - hit, place, })
  }
  out
}

///|
/// Where each of the rails meets each section as given (planes and outlines in the order the
/// loft is built): what turns the matching. `None` where a rail misses a section, which the
/// stations then refuse.
fn rail_guides(
  sections : Array[LoftSection],
  rails : Array[Array[@values.Vec3]],
) -> Array[Array[SectionPoint]]? raise LoftError {
  let planes : Array[@values.Plane] = sections.map(s => {
    origin: s.origin,
    x: s.x,
    y: s.y,
  })
  let given : Array[RailSection] = []
  for i, s in sections {
    let curves : Array[@nurbs.CurveN] = []
    for x in s.segs {
      curves.push(to_curve_n(segment_curve(planes[i], x, false)))
    }
    given.push({ origin: s.origin, normal: planes[i].normal(), curves, })
  }
  let tol = fmax(sections_size(given.map(s => s.curves)) * 1.0e-4, 1.0e-6)
  let out : Array[Array[SectionPoint]] = []
  for r in rails {
    let found = anchored(r, given, tol) catch {
      Unsupported(_) as e => raise e
      _ => return None
    }
    let row : Array[SectionPoint] = []
    for i, a in found.anchors {
      row.push(section_point(planes[i], sections[i].segs, a.on))
    }
    out.push(row)
  }
  Some(out)
}

///|
/// The sections' normals, turned so that the stations between two sections turn the right way
/// whichever way the sections face: within 60 degrees of each other the short way, further apart
/// along the loft.
fn facing_normals(
  normals : Array[@values.Vec3],
  directions : Array[@values.Vec3?],
) -> Array[@values.Vec3] {
  let turn = (n : @values.Vec3, to : @values.Vec3) => {
    if n.dot(to) < 0.0 {
      n.scale(-1.0)
    } else {
      n
    }
  }
  let mut decided : @values.Vec3? = None
  let forward = normals.mapi((i, n) => {
    let facing = match directions[i] {
      Some(d) => n.dot(d)
      None => 0.0
    }
    let f = if !(facing.abs() > 1.0e-3) {
      None
    } else if facing < 0.0 {
      Some(n.scale(-1.0))
    } else {
      Some(n)
    }
    if decided is None {
      decided = f
    }
    f
  })
  let out : Array[@values.Vec3] = []
  for i, n in normals {
    out.push(
      match (out.last(), forward[i]) {
        (None, Some(f)) => f
        (None, None) =>
          match decided {
            Some(f) => turn(n, f)
            None => n
          }
        (Some(prev), Some(f)) if n.dot(prev).abs() < 0.5 => f
        (Some(prev), _) => turn(n, prev)
      },
    )
  }
  out
}

///|
/// A section parameter `f` of the way from `g0` to `g1`, the shorter way round `n` curves.
fn between_places(g0 : Double, g1 : Double, f : Double, n : Int32) -> Double {
  let n = n.to_double()
  let mut d = g1 - g0
  if d > n / 2.0 {
    d = d - n
  } else if d < -n / 2.0 {
    d = d + n
  }
  rem_euclid(g0 + f * d, n)
}

///|
fn place_point(
  section : Array[@nurbs.CurveN],
  g : Double,
) -> @values.Vec3 raise LoftError {
  let mut k = fmax(g.floor(), 0.0).to_int()
  if k > section.length() - 1 {
    k = section.length() - 1
  }
  point_along(at(section, k), g - k.to_double())
}

///|
/// Whether some column of the sections' curves lies in one plane that also holds a rail: the
/// original then keeps that side in its plane.
fn keeps_a_plane(
  sections : Array[Array[@nurbs.CurveN]],
  rails : Array[Array[@values.Vec3]],
  size : Double,
) -> Bool raise LoftError {
  let tol = 1.0e-9 * size
  for k in 0..<at(sections, 0).length() {
    let pts : Array[@values.Vec3] = []
    for s in sections {
      pts.append(at(s, k).ctrl.map(space_point))
    }
    let a = at(pts, 0)
    let mut b = a
    for p in pts {
      if distance(a, p) >= distance(a, b) {
        b = p
      }
    }
    guard @geom.vector_unit(b - a) is Some(ab) else { continue }
    let off = (p : @values.Vec3) => {
      let v = p - a
      v - ab.scale(v.dot(ab))
    }
    let mut c = a
    for p in pts {
      if off(p).len() >= off(c).len() {
        c = p
      }
    }
    if off(c).len() <= tol {
      continue
    }
    guard @geom.vector_unit(ab.cross(off(c))) is Some(normal) else { continue }
    let holds = (pts : Array[@values.Vec3]) => {
      pts.iter().all(p => normal.dot(p - a).abs() <= tol)
    }
    if holds(pts) && rails.iter().any(holds) {
      return true
    }
  }
  false
}

///|
/// The move putting a station's guided points on the rails (`pairs`: each guided point with its
/// rail's point): turned about the loft's direction `dir` and sized about its middle (one rail)
/// or with the line between the rails (two), leaning along `dir`.
fn station_move(
  pairs : Array[(@values.Vec3, @values.Vec3)],
  middle : @values.Vec3,
  dir : @values.Vec3,
  fit : RailFit,
  size : Double,
) -> ((@values.Vec3) -> @values.Vec3) raise LoftError {
  let (from, to, a, r, two) = match pairs {
    [(p, q)] => (middle, middle, p - middle, q - middle, false)
    [(p1, q1), (p2, q2)] => (p1, q1, p2 - p1, q2 - q1, true)
    _ => raise Invalid("a loft takes one or two guide rails")
  }
  let flat = (v : @values.Vec3) => v - dir.scale(v.dot(dir))
  let (ap, rp) = (flat(a), flat(r))
  let tiny = 1.0e-6 * fmax(size, 1.0e-9)
  let shrinks = if two {
    "loft along guide rails: the two guide rails come together between the sections: the loft would shrink to nothing"
  } else {
    "loft along guide rails: a guide rail runs through the middle of the loft: it has to guide a point of the sections away from their middle"
  }
  guard @geom.vector_unit(ap) is Some(u0) && @geom.vector_unit(rp) is Some(u1) else {
    raise Invalid(shrinks)
  }
  let across = a.dot(u0)
  if !(ap.len() > tiny && rp.len() > tiny && across > 0.0) {
    raise Invalid(shrinks)
  }
  let k = rp.len() / across
  let k_other = match fit {
    Scale | LeaningWarp => k
    Stretch => 1.0
  }
  let (w0, w1) = (dir.cross(u0), dir.cross(u1))
  let lead = (r - a).dot(dir)
  let lean = if two { lead / across } else { 0.0 }
  let to = if two { to } else { to + dir.scale(lead) }
  x => {
    let v = x - from
    to +
    dir.scale(v.dot(dir) + lean * v.dot(u0)) +
    u1.scale(k * v.dot(u0)) +
    w1.scale(k_other * v.dot(w0))
  }
}

///|
/// A span's stations, as steps of the rails' `tracks`: the `per` even ones, or twice as many
/// (and one) where the loft would stray from a rail between the even ones by more than `tol` and
/// every rail moves on by more than that from each station to the next.
fn spaced_steps(
  tracks : Array[Array[@values.Vec3]],
  per : Int32,
  tol : Double,
  place : (Int32) -> Double,
) -> Array[Int32] {
  let params = Array::makei(per + 2, q => place(q * TRACK_STEPS))
  let mut strays = false
  for track in tracks {
    let pts = Array::makei(per + 2, q => {
      let p = track[q * TRACK_STEPS]
      [p.x, p.y, p.z, 1.0]
    })
    let degree = if per + 1 < 3 { per + 1 } else { 3 }
    let cubic = @nurbs.CurveN::interpolate(params, pts, degree) catch {
      _ => continue
    }
    for s in 1..<(TRACK_STEPS * (per + 1)) {
      if s % TRACK_STEPS != 0 &&
        cubic.eval(place(s)) is Some((h, _)) &&
        distance(track[s], space_point(h)) > tol {
        strays = true
      }
    }
  }
  let half = TRACK_STEPS / 2
  let count = TRACK_STEPS * (per + 1) / half
  let moves = tracks
    .iter()
    .all(t => {
      let mut ok = true
      for q in 0..<count {
        ok = ok && distance(t[q * half], t[(q + 1) * half]) > tol
      }
      ok
    })
  let step = if strays && moves { half } else { TRACK_STEPS }
  Array::makei(TRACK_STEPS * (per + 1) / step - 1, q => (q + 1) * step)
}

///|
/// The rows of a loft following one or two rails: each a section's (with its index) or a
/// station's curves, in loft order. `vertices` holds the points the sections' places along the
/// loft are measured at.
fn railed(
  sections : Array[RailSection],
  vertices : Array[Array[@values.Vec3]],
  rails : Array[Array[@values.Vec3]],
  fit : RailFit,
) -> Array[(Int32?, Array[@nurbs.CurveN])] raise LoftError {
  if rails.is_empty() || rails.length() > 2 {
    raise Invalid("a loft takes one or two guide rails")
  }
  let count = sections.length()
  let n = at(sections, 0).curves.length()
  if count < 2 || n == 0 || !sections.iter().all(s => s.curves.length() == n) {
    raise Invalid("the loft sections have different numbers of curves")
  }
  let lead = sections[0].curves
  let size = sections_size(sections.map(s => s.curves))
  let tol = fmax(size * 1.0e-4, 1.0e-6)
  // Each section's control points in space with their weights.
  let points = sections.map(s => {
    s.curves.map(c => {
      c.ctrl.map(h => {
        let p = space_point(h)
        [p.x, p.y, p.z, h[3]]
      })
    })
  })
  // The sections' parameters along the loft: in proportion to the mean distance between their
  // vertices.
  let along = [0.0]
  for i in 1..<count {
    let (a, b) = (at(vertices, i - 1), at(vertices, i))
    let m = if a.length() < b.length() { a.length() } else { b.length() }
    let mut step = 0.0
    for j in 0..<m {
      step = step + distance(a[j], b[j])
    }
    along.push(along[i - 1] + step / (if m > 1 { m } else { 1 }).to_double())
  }
  let total = along[count - 1]
  for i in 1..<count {
    if !(total > 1.0e-9) || !(along[i] - along[i - 1] > 1.0e-9 * total) {
      raise Invalid("two loft sections sit on top of each other")
    }
  }
  let along = along.map(u => u / total)
  // The plain loft between the sections: each control point (and its weight) straight between
  // two sections, the curve (quadratic, or cubic from four) through them across more.
  let across : Array[Array[@nurbs.CurveN]] = []
  if count > 2 {
    let degree = if count - 1 < 3 { count - 1 } else { 3 }
    for k in 0..<n {
      let row : Array[@nurbs.CurveN] = []
      for j in 0..<lead[k].ctrl.length() {
        let pts : Array[Array[Double]] = []
        for s in points {
          pts.push(at(at(s, k), j))
        }
        row.push(
          @nurbs.CurveN::interpolate(along, pts, degree) catch {
            _ => raise Failed("loft rails: the plain loft")
          },
        )
      }
      across.push(row)
    }
  }
  let plain = (v : Double) => {
    let out : Array[@nurbs.CurveN] = []
    for k in 0..<n {
      let ctrl : Array[Array[Double]] = []
      for j in 0..<lead[k].ctrl.length() {
        let q = if count == 2 {
          let (a, b) = (points[0][k][j], at(points[1][k], j))
          Array::makei(4, i => a[i] + (b[i] - a[i]) * v)
        } else {
          match across[k][j].eval(v) {
            Some((h, _)) => h
            None => raise Failed("loft rails: the plain loft")
          }
        }
        guard q[3] > 0.0 && q.iter().all(x => x.is_finite()) else {
          raise Failed("loft rails: the plain loft")
        }
        ctrl.push([q[0] * q[3], q[1] * q[3], q[2] * q[3], q[3]])
      }
      out.push({ degree: lead[k].degree, knots: lead[k].knots, ctrl, })
    }
    out
  }
  // The plain loft's direction at `v`.
  let direction = (v : Double) => {
    let h = 1.0e-4
    let d = length_centroid(plain(fmin(v + h, 1.0))) -
      length_centroid(plain(fmax(v - h, 0.0)))
    guard @geom.vector_unit(d) is Some(d) else {
      raise Invalid("two loft sections sit on top of each other")
    }
    d
  }
  if keeps_a_plane(sections.map(s => s.curves), rails, size) {
    raise Unsupported(
      "a loft along a guide rail in the plane of one of its flat sides",
    )
  }
  let rails = rails.map(r => anchored(r, sections, tol))
  if rails is [a, b] {
    for i, p in a.anchors {
      if distance(p.on, b.anchors[i].on) <= tol {
        raise Invalid("the two guide rails meet a section at the same point")
      }
    }
  }
  let directions : Array[@values.Vec3?] = []
  for v in along {
    directions.push(Some(direction(v)) catch { _ => None })
  }
  let normals = facing_normals(sections.map(s => s.normal), directions)
  let spans = count - 1
  let per = {
    let q = (MAX_WIRES - count) / spans
    if q < 1 {
      1
    } else if q > MAX_PER_SPAN {
      MAX_PER_SPAN
    } else {
      q
    }
  }
  let out : Array[(Int32?, Array[@nurbs.CurveN])] = []
  for i in 0..<spans {
    out.push((Some(i), sections[i].curves))
    let (v0, v1) = (along[i], along[i + 1])
    let (n0, n1) = (normals[i], normals[i + 1])
    let start = rails.map(r => r.anchors[i].place)
    // The plain loft's station `f` of the way through the span and each guided point of it with
    // its rail's point, walking each rail on from `cursors`.
    let guided = (f : Double, cursors : Array[(Int32, Double)]) => {
      let station = plain(v0 + f * (v1 - v0))
      guard @geom.vector_unit(lerp3(n0, n1, f)) is Some(normal) else {
        raise Failed("loft rails: section planes")
      }
      let pairs : Array[(@values.Vec3, @values.Vec3)] = []
      for j, r in rails {
        let (a0, a1) = (r.anchors[i], r.anchors[i + 1])
        let anchor = place_point(station, between_places(a0.g, a1.g, f, n))
        // Where the rail crosses the station's plane through the point it guides, nudged so that
        // at each section it is the section's own point.
        guard rail_crossing(r.pts, anchor, normal, cursors[j], tol)
          is Some((hit, place)) else {
          raise Invalid(
            "a guide rail turns back between sections \{i + 1} and \{i + 2}: it has to run on from one section to the next",
          )
        }
        cursors[j] = place
        pairs.push((anchor, hit + a0.nudge.scale(1.0 - f) + a1.nudge.scale(f)))
      }
      (station, pairs)
    }
    // Each rail's track: where it meets the stations at fine, even steps through the span.
    let steps = TRACK_STEPS * (per + 1)
    let place = (s : Int32) => {
      if s % TRACK_STEPS == 0 {
        (s / TRACK_STEPS).to_double() / (per + 1).to_double()
      } else {
        s.to_double() / steps.to_double()
      }
    }
    let cursors = start.copy()
    let tracks = rails.map(r => [r.anchors[i].on])
    for s in 1..<steps {
      let (_, pairs) = guided(place(s), cursors)
      for j, x in pairs {
        tracks[j].push(x.1)
      }
    }
    for j, r in rails {
      tracks[j].push(r.anchors[i + 1].on)
    }
    let cursors = start.copy()
    for s in spaced_steps(tracks, per, 0.5 * tol, place) {
      let f = place(s)
      let v = v0 + f * (v1 - v0)
      let (station, pairs) = guided(f, cursors)
      let move_ = station_move(
        pairs,
        length_centroid(plain(v)),
        direction(v),
        fit,
        size,
      )
      out.push(
        (
          None,
          station.map(c => {
            ..c,
            ctrl: c.ctrl.map(h => {
              let p = move_(space_point(h))
              [p.x * h[3], p.y * h[3], p.z * h[3], h[3]]
            }),
          }),
        ),
      )
    }
  }
  out.push((Some(spans), sections[spans].curves))
  out
}

///|
/// The centre of the curves of a row and its plane's normal on the side they run
/// counter-clockwise round. A row that is not flat is refused.
fn row_plane(
  curves : Array[@nurbs.CurveN],
) -> (@values.Vec3, @values.Vec3) raise LoftError {
  let pts : Array[@values.Vec3] = []
  for c in curves {
    let (spans, _) = beziers(of_curve_n(c))
    for s in spans {
      for j in 0..<8 {
        let (l, _) = split_span(s, j.to_double() / 8.0)
        pts.push(h_point(l[l.length() - 1]))
      }
    }
  }
  let origin = length_centroid(curves)
  let mut area = v3(0.0, 0.0, 0.0)
  for i in 0..<pts.length() {
    area = area + (pts[i] - origin).cross(pts[(i + 1) % pts.length()] - origin)
  }
  guard @geom.vector_unit(area) is Some(normal) else {
    raise Failed("loft rails: a station with no area")
  }
  for c in curves {
    for h in c.ctrl {
      if normal.dot(space_point(h) - origin).abs() > BODY_TOL {
        raise Unsupported(
          "a loft along guide rails whose stations are not flat (sections on planes at an angle)",
        )
      }
    }
  }
  (origin, normal)
}

///|
/// Every section's k-th curve on one degree and one knot vector, without changing any curve.
fn unified_rows(
  rows : Array[Array[SectionCurve]],
) -> Array[Array[@nurbs.CurveN]] raise LoftError {
  let out : Array[Array[@nurbs.CurveN]] = rows.map(_ => [])
  for k in 0..<at(rows, 0).length() {
    let column : Array[SectionCurve] = []
    for r in rows {
      let c = at(r, k)
      check_curve(c)
      column.push(normalized(c))
    }
    let first = at(column, 0)
    let made = if column
      .iter()
      .all(c => c.degree == first.degree && c.knots == first.knots) {
      column
    } else {
      let chains : Array[Chain] = []
      for c in column {
        let (spans, widths) = beziers(c)
        chains.push({
          degree: c.degree,
          spans,
          widths,
          pieces: [],
          given: None,
          joined: true,
        })
      }
      unify_column(chains)
    }
    for s, c in made {
      out[s].push(to_curve_n(c))
    }
  }
  out
}

///|
/// The loft through `rows`, each a section's curves (with its index, `numbers` naming the
/// segments they come from) or a station's.
fn through_rows(
  planes : Array[@values.Plane],
  matched : Array[MatchedSection],
  numbers : Array[Array[Array[Int32]]],
  rows : Array[(Int32?, Array[@nurbs.CurveN])],
  measured : Bool,
  ends : Ends,
) -> Solid raise LoftError {
  if rows.length() * at(rows, 0).1.length() > MAX_ROW_CURVES {
    raise Unsupported("a loft through more than 16384 curves")
  }
  let through : Array[Section] = []
  let own : Array[Int32] = []
  for i, row in rows {
    let (origin, normal) = match row.0 {
      Some(s) => {
        own.push(i)
        let segs = at(matched, s).segs
        (
          at(planes, s).to_world(loop_centroid(segs)),
          winding_normal(planes[s], segs),
        )
      }
      None => row_plane(row.1)
    }
    let runs = row.1.mapi((k, c) => {
      let numbers = match row.0 {
        Some(s) => numbers[s][k]
        None => []
      }
      ({ curve: of_curve_n(c), numbers, } : Run)
    })
    through.push({ origin, normal, loops: [runs], })
  }
  let solid = skinned(through, 3, measured, ends)
  {
    ..solid,
    origins: solid.origins.map(o => {
      match o {
        Side(loop_~, segments~) =>
          Side(loop_~, segments=own.map(i => segments[i]))
        o => o
      }
    }),
  }
}

///|
/// The loft through the matched sections along one or two rails.
fn rail_skin(
  planes : Array[@values.Plane],
  matched : Array[MatchedSection],
  rails : Array[Array[@values.Vec3]],
  fit : RailFit,
  measured : Bool,
  ends : Ends,
) -> Solid raise LoftError {
  let rows = section_runs(planes, matched, rails=true)
  let curves = unified_rows(rows.map(r => r.map(x => x.curve)))
  let vertices : Array[Array[@values.Vec3]] = []
  for s, plane in planes {
    // The sections' places are measured at the starts of their matched segments, however they
    // are joined into runs.
    let segs = at(matched, s).segs
    vertices.push(
      if segs.length() == curves[s].length() {
        curves[s].map(c => space_point(c.ctrl[0]))
      } else {
        segs.map(x => plane.to_world(seg_start(x)))
      },
    )
  }
  let sections = planes.mapi((s, plane) => {
    (
      { origin: plane.origin, normal: plane.normal(), curves: curves[s], } :
      RailSection)
  })
  through_rows(
    planes,
    matched,
    rows.map(r => r.map(x => x.numbers)),
    railed(sections, vertices, rails, fit),
    measured,
    ends,
  )
}
