// Which edges and faces a feature's saved picks mean: after `resolve_edges` and `in_ref_box` of
// crates/doc/src/eval.rs and `resolve` of crates/kernel-solidcore/src/blend_smlib.rs. The
// lookup by persistent name is a small part of the original's (crates/doc/src/name_lookup.rs):
// a name must read as the names of the edge's two faces.

///|
/// What a feature keeps with a picked edge: the way it ran, and the body's box then.
#derive(Eq, @debug.Debug)
pub(all) struct EdgeRef {
  dir : @values.Vec3
  min : @values.Vec3
  max : @values.Vec3
}

///|
/// Edges as a design keeps them: `edges`, `edge_refs` and `edge_names` of a feature. The last
/// two may be shorter than the first, or empty.
#derive(Eq, @debug.Debug)
pub(all) struct EdgePicks {
  points : Array[@values.Vec3]
  refs : Array[EdgeRef]
  names : Array[String]
}

///|
/// The picks of these points alone.
pub fn EdgePicks::at(points : Array[@values.Vec3]) -> EdgePicks {
  { points, refs: [], names: [], }
}

///|
/// A body's box, from points along its edges and over its curved faces.
fn bounds(draft : Draft) -> (@values.Vec3, @values.Vec3) raise DressError {
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  let add = (p : @values.Vec3) => {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  for v in draft.vertices {
    add(v.point)
  }
  for e in draft.edges {
    if e.curve is Line(..) {
      continue
    }
    for k in 0..<=64 {
      let t = e.interval.0 +
        (e.interval.1 - e.interval.0) * (k.to_double() / 64.0)
      let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t)
      add(p)
    }
  }
  (lo, hi)
}

///|
/// The box with what the body's whole free walls (their edges along the sides of the surface)
/// bulge past their edges.
fn Draft::with_bulges(
  self : Draft,
  lo : @values.Vec3,
  hi : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let mut lo = lo
  let mut hi = hi
  for f in self.faces {
    guard f.nurbs is None && f.surface is (Spline(..) | RationalSpline(..)) else {
      continue
    }
    let ((u0, u1), (v0, v1)) = f.domain
    let near = (a : Double, b : Double, r : Double) => {
      (a - b).abs() <= 1.0e-9 * r
    }
    let whole = f.loops
      .iter()
      .all(l => {
        l
        .iter()
        .all(q => {
          let (t0, t1) = at(self.edges, q.edge).interval
          let on = [0.0, 0.3, 0.7, 1.0].map(s => {
            pcurve_at(q.pcurve, t0 + (t1 - t0) * s).0
          })
          [u0, u1].iter().any(k => on.iter().all(p => near(p.x, k, u1 - u0))) ||
          [v0, v1].iter().any(k => on.iter().all(p => near(p.y, k, v1 - v0)))
        }) catch {
          _ => false
        }
      })
    guard whole else { continue }
    for i in 0..<=32 {
      for j in 0..<=32 {
        let (p, _, _) = surface_at(
          f.surface,
          u0 + (u1 - u0) * i.to_double() / 32.0,
          v0 + (v1 - v0) * j.to_double() / 32.0,
        )
        lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
        hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      }
    }
  }
  (lo, hi)
}

///|
fn to_segment(p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = b - a
  let l = d.dot(d)
  let t = if l > 0.0 { (p - a).dot(d) / l } else { 0.0 }
  let t = if t < 0.0 { 0.0 } else if t > 1.0 { 1.0 } else { t }
  (p - (a + d.scale(t))).len()
}

///|
/// How far `p` is from an edge, sampled along its curve.
fn DEdge::distance(self : DEdge, p : @values.Vec3) -> Double raise DressError {
  let line = self.nurbs.unwrap_or(self.curve) is Line(..)
  self.distance_in(p, if line { 1 } else { 512 })
}

///|
/// How far `p` is from the edge's curve run through in so many straight steps.
fn DEdge::distance_in(
  self : DEdge,
  p : @values.Vec3,
  steps : Int32,
) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let mut best = @double.infinity
  let mut last = evaluated(curve, t0)
  for k in 1..<=steps {
    let t = t0 + (t1 - t0) * k.to_double() / steps.to_double()
    let next = evaluated(curve, t)
    best = fmin(best, to_segment(p, last, next))
    last = next
  }
  best
}

///|
/// The point of a curve to the last digit of `CurveEval::point` of
/// solidcore-kernel/src/eval/curve.rs, which sums in another order than `curve_at`.
fn evaluated(curve : @brep.Curve, t : Double) -> @values.Vec3 raise DressError {
  let conic = (f : @brep.Frame, a : Double, b : Double) => {
    let (s, c) = @det.sin_cos(t)
    f.origin + f.x_axis.scale(a * c) + f.y_axis.scale(b * s)
  }
  let (knots, net) = match curve {
    Circle(frame~, radius~) => return conic(frame, radius, radius)
    Ellipse(frame~, radii~) => return conic(frame, radii.0, radii.1)
    Spline(knots~, points~) => {
      let net : Array[@geom.HPoint] = points.map(p => {
        x: p.x,
        y: p.y,
        z: p.z,
        w: 1.0,
      })
      (knots, net)
    }
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
    _ => return curve_at(curve, t).0
  }
  let degree = knots.length() - net.length() - 1
  guard degree >= 1 && degree <= 25 && net.length() > degree else {
    raise Broken("a spline's knots don't fit its points")
  }
  let span = @nurbs.span_of(knots, degree, net.length(), t)
  guard @nurbs.basis_ders(knots, span, degree, t) is Some((n0, _)) else {
    return curve_at(curve, t).0
  }
  let mut a = @geom.hpoint_zero
  for k in 0..<=degree {
    a = a + at(net, span + k - degree).scale(n0[k])
  }
  v3(a.x / a.w, a.y / a.w, a.z / a.w)
}

///|
/// How far `p` is from an edge's own curve, as `edge_distance` of
/// crates/kernel-solidcore/src/curvature_comb.rs has it: the nearest of 33 even samples, and by
/// golden section on the steps beside it, whose last digits decide between edges as near.
fn DEdge::true_distance(
  self : DEdge,
  p : @values.Vec3,
) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let dist = (t : Double) => (evaluated(curve, t) - p).len()
  let place = (k : Int32) => t0 + (t1 - t0) * k.to_double() / 32.0
  let mut k = 0
  let mut coarse = dist(place(0))
  for i in 1..<=32 {
    let d = dist(place(i))
    if d < coarse {
      coarse = d
      k = i
    }
  }
  let beside = (k : Int32) => {
    let step = (t1 - t0) / 32.0
    let mid = t0 + step * k.to_double()
    let mut a = fmax(mid - step, fmin(t0, t1))
    let mut b = fmin(mid + step, fmax(t0, t1))
    let ratio = 0.5 * (5.0.sqrt() - 1.0)
    let mut best = dist(mid)
    let mut x = b - (b - a) * ratio
    let mut y = a + (b - a) * ratio
    let mut fx = dist(x)
    let mut fy = dist(y)
    for _ in 0..<90 {
      if fx < fy {
        b = y
        y = x
        fy = fx
        x = b - (b - a) * ratio
        fx = dist(x)
      } else {
        a = x
        x = y
        fx = fy
        y = a + (b - a) * ratio
        fy = dist(y)
      }
    }
    for d in [fx, fy, dist(a), dist(b)] {
      best = fmin(best, d)
    }
    best
  }
  let near = beside(k)
  if k != 0 && k != 32 {
    return near
  }
  // the ends of a closed curve are one place, and either step may lie by it
  let start = curve_at(curve, t0).0
  if (start - curve_at(curve, t1).0).len() <
    (start - curve_at(curve, place(1)).0).len() {
    fmin(near, beside(32 - k))
  } else {
    near
  }
}

///|
/// The edge nearest `p` by `true_distance`, none further than `within`.
fn Draft::nearest_of_all(
  self : Draft,
  p : @values.Vec3,
  chained : Bool,
  within : Double,
  seams : Array[Bool],
  balls : Array[(@values.Vec3, Double)?],
) -> Int32 raise DressError {
  let near : Array[(Double, Int32)] = []
  let mut best = (@double.infinity, -1)
  for i, e in self.edges {
    if at(seams, i) ||
      (at(balls, i) is Some((o, r)) && (p - o).len() - r > within) {
      continue
    }
    let far = e.true_distance(p)
    near.push((far, i))
    if far < best.0 {
      best = (far, i)
    }
  }
  if best.1 >= 0 {
    self.no_tie(p, near, best, chained)
  }
  best.1
}

///|
/// Whether edge `f` goes on smoothly from the end of edge `e`, as a tangent chain does.
fn Draft::goes_on(self : Draft, e : Int32, f : Int32) -> Bool raise DressError {
  let a = at(self.edges, e).ends
  let b = at(self.edges, f).ends
  for v in [a.0, a.1] {
    if (v == b.0 || v == b.1) && self.turn_at(e, f, v) < CHAIN_ANGLE {
      return match (self.convex(e), self.convex(f)) {
        (Some(x), Some(y)) => x == y
        _ => true
      }
    }
  }
  false
}

///|
/// Refuses the edge `best` for the pick `p` where another is as near: as where a notch has taken
/// away the picked middle of an edge. The original takes the first of them in its own order of
/// edges, or one that the last digit puts nearer. Neither is known here but for a block nothing
/// was cut from, and for two rims of a hole. Two pieces of one smooth rim or outline are the same
/// pick where the blend goes on along it, `chained`.
fn Draft::no_tie(
  self : Draft,
  p : @values.Vec3,
  near : Array[(Double, Int32)],
  best : (Double, Int32),
  chained : Bool,
) -> Unit raise DressError {
  let plain = self.edges.length() == 12 &&
    self.edges
    .iter()
    .all(e => e.curve is Line(..) && e.nurbs is None && e.interval == (0.0, 1.0))
  let round = (i : Int32) => {
    match at(self.edges, i).curve {
      Circle(radius~, ..) => Some(radius)
      _ => None
    }
  }
  for n in near {
    guard plain ||
      n.1 == best.1 ||
      n.0 > best.0 + 1.0e-12 * (1.0 + best.0 + p.len()) ||
      (round(n.1) is Some(a) && round(best.1) is Some(b) && a == b) ||
      (chained && self.goes_on(best.1, n.1)) else {
      raise NotCovered(
        "an edge whose picked point is as near to another edge (pick the edge again)",
      )
    }
  }
}

///|
/// A ball about the edge and all chords of it, where one is at hand.
fn DEdge::ball(self : DEdge) -> (@values.Vec3, Double)? {
  let points = match self.nurbs.unwrap_or(self.curve) {
    Circle(frame~, radius~) => return Some((frame.origin, radius))
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) if homogeneous.all(h => h.w > 0.0) =>
      homogeneous.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w))
    _ => return None
  }
  guard points.get(0) is Some(first) else { return None }
  let mut lo = first
  let mut hi = first
  for p in points {
    lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  let c = (lo + hi).scale(0.5)
  Some((c, points.fold(init=0.0, (r, p) => fmax(r, (p - c).len()))))
}

///|
fn DEdge::middle(self : DEdge) -> @values.Vec3 raise DressError {
  let (t0, t1) = self.interval
  let (p, _) = curve_at(self.nurbs.unwrap_or(self.curve), t0 + (t1 - t0) * 0.5)
  p
}

///|
/// The outward normal of face `face` at the middle of its use `use_`.
fn Draft::normal_at(
  self : Draft,
  face : Int32,
  use_ : DUse,
) -> @values.Vec3 raise DressError {
  let f = at(self.faces, face)
  let (t0, t1) = at(self.edges, use_.edge).interval
  let (uv, _) = pcurve_at(use_.pcurve, 0.5 * (t0 + t1))
  let (_, su, sv) = surface_at(f.nurbs.unwrap_or(f.surface), uv.x, uv.y)
  let n = unit_of(su.cross(sv))
  if f.forward {
    n
  } else {
    -n
  }
}

///|
/// The outward normal of a face at the middle of one of its edges.
fn Draft::normal_of(
  self : Draft,
  face : Int32,
  edge : Int32,
) -> @values.Vec3 raise DressError {
  for l in at(self.faces, face).loops {
    for q in l {
      if q.edge == edge {
        return self.normal_at(face, q)
      }
    }
  }
  raise Broken("a face without its edge")
}

///|
/// Per edge, whether no blend ever means it: a seam, or a join its faces cross smoothly.
fn Draft::hidden_edges(self : Draft) -> Array[Bool] raise DressError {
  let uses : Array[Array[(Int32, DUse)]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        at(uses, q.edge).push((i, q))
      }
    }
  }
  let out : Array[Bool] = []
  for list in uses {
    if list.length() != 2 {
      out.push(true)
      continue
    }
    let (f, q) = at(list, 0)
    let (g, r) = at(list, 1)
    out.push(
      f == g ||
      (
        self.normal_at(f, q).cross(self.normal_at(g, r)).len() < 1.0e-3 &&
        self.normal_at(f, q).dot(self.normal_at(g, r)) > 0.0
      ),
    )
  }
  out
}

///|
/// Per edge, whether it is a face's own seam.
fn Draft::own_seams(self : Draft) -> Array[Bool] raise DressError {
  let faces : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        at(faces, q.edge).push(i)
      }
    }
  }
  faces.map(list => {
    list.length() >= 2 && list.get(0) is Some(f) && list.iter().all(g => g == f)
  })
}

///|
/// What a pick may mean: how far the nearest edge that is no seam is, how far the next is, and the
/// edge taken where the pick lies on it (-1 none to blend).
priv struct Near {
  far : Double
  second : Double
  meant : Int32
  /// The sharp edges the point is on.
  ends : Array[(Double, Int32)]
}

///|
/// The two face names of an edge's name: the text either side of its outermost `|`.
fn edge_name_faces(name : String) -> (String, String)? {
  let mut depth = 0
  for i, c in name.to_array() {
    match c {
      '(' | '[' => depth += 1
      ')' | ']' => depth -= 1
      '|' =>
        if depth == 0 {
          let chars = name.to_array()
          return Some(
            (String::from_array(chars[:i]), String::from_array(chars[i + 1:])),
          )
        }
      _ => ()
    }
  }
  None
}

///|
fn in_ref_box(r : EdgeRef, p : @values.Vec3) -> Bool {
  let slack = fmax((r.max - r.min).len() * 1.0e-2, 1.0e-3)
  p.x >= r.min.x - slack &&
  p.x <= r.max.x + slack &&
  p.y >= r.min.y - slack &&
  p.y <= r.max.y + slack &&
  p.z >= r.min.z - slack &&
  p.z <= r.max.z + slack
}

///|
fn boxes_overlap(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
  slack : Double,
) -> Bool {
  a.0.x <= b.1.x + slack &&
  a.1.x + slack >= b.0.x &&
  a.0.y <= b.1.y + slack &&
  a.1.y + slack >= b.0.y &&
  a.0.z <= b.1.z + slack &&
  a.1.z + slack >= b.0.z
}

///|
/// The body's edges the picks mean, `(pick, edge)` in pick order with repeats left out, and
/// what the original warns of. `face_names`: the persistent name of each of the body's faces,
/// where the caller has them. `allow_nearest`: a pick on no edge may follow the one nearest it
/// within a quarter of the body's size (the original allows it on the only body of a design).
fn resolve_edges(
  draft : Draft,
  picks : EdgePicks,
  face_names : Array[String],
  allow_nearest : Bool,
  chained : Bool,
) -> (Array[(Int32, Int32)], String) raise DressError {
  guard picks.points.length() <= 4096 else {
    raise NotCovered("more than 4096 picked edges")
  }
  for p in picks.points {
    guard p.is_finite() else {
      raise Refused("edge picks must be finite points")
    }
  }
  guard !picks.points.is_empty() else { raise Refused("no edges selected") }
  let (lo, hi) = bounds(draft)
  let (lo, hi) = draft.with_bulges(lo, hi)
  let size = (hi - lo).len()
  let tight = fmax(size * 2.0e-3, 1.0e-3)
  let reach = size * 0.05 + 1.0e-3
  let hidden = draft.hidden_edges()
  let balls = draft.edges.map(e => e.ball())
  // a face's own seam is never near a pick when it is looked for (`coarse_near` of
  // curvature_comb.rs), a smooth join is; only then `resolve` takes the nearest of all of them,
  // a sharp edge before one as near that isn't
  let seams = draft.own_seams()
  let nearest = (p : @values.Vec3) => {
    let mut best = @double.infinity
    let mut any = @double.infinity
    let ends : Array[(Double, Int32)] = []
    let mut sharp : (Double, Int32)? = None
    let mut second = @double.infinity
    let tie = fmax(size * 1.0e-6, 1.0e-6)
    for i, e in draft.edges {
      // one too far off to be the nearest or the second nearest isn't measured
      if best < @double.infinity &&
        balls[i] is Some((c, r)) &&
        (p - c).len() - r > fmax(best, second) + tie + 1.0e-9 * (1.0 + p.len()) {
        continue
      }
      let d = e.distance(p)
      // at an edge's end the last digits decide: a line in as many steps as the original's
      let d = if d < 1.0e-9 * (1.0 + p.len()) {
        let d = e.distance_in(p, 512)
        if !at(hidden, i) {
          ends.push((d, i))
        }
        d
      } else {
        d
      }
      any = fmin(any, d)
      if !at(hidden, i) && (sharp is None || (sharp is Some((b, _)) && d < b)) {
        sharp = Some((d, i))
      }
      if at(seams, i) {
        continue
      }
      if d < best {
        second = fmin(second, best)
        best = d
      } else if d < second {
        second = d
      }
    }
    {
      far: best,
      second,
      meant: match sharp {
        Some((s, i)) if s <= any + tie => i
        _ => -1
      },
      ends,
    }
  }
  let out : Array[(Int32, Int32)] = []
  let taken : Map[Int32, Bool] = Map([])
  let take = (k : Int32, e : Int32) => {
    guard e >= 0 else { raise NotCovered("a pick that falls on a smooth edge") }
    if !taken.contains(e) {
      taken[e] = true
      out.push((k, e))
    }
  }
  let mut moved = 0
  let mut lost = 0
  for k, p in picks.points {
    let { far: d, second, meant, ends, } = nearest(p)
    let r = picks.refs.get(k)
    // a name by its faces' places in the body only stands where the pick no longer does
    let name = match picks.names.get(k) {
      Some(n) if n != "" && !(r is Some(r) && !in_ref_box(r, p)) => n
      _ => ""
    }
    if name != "" && !name.contains(":face:") {
      if edge_name_faces(name) is Some((a, b)) &&
        edge_named(draft, face_names, a, b, p) is Some(e) {
        take(k, e)
        continue
      }
    }
    if d <= tight {
      if meant >= 0 {
        draft.no_tie(p, ends, (0.0, meant), chained)
      }
      take(k, meant)
      continue
    }
    if r is Some(r) &&
      in_ref_box(r, p) &&
      boxes_overlap((r.min, r.max), (lo, hi), tight) {
      let map = (v : Double, a0 : Double, a1 : Double, b0 : Double, b1 : Double) => {
        if (a1 - a0).abs() > 1.0e-9 {
          b0 + (v - a0) * (b1 - b0) / (a1 - a0)
        } else {
          v + (b0 - a0)
        }
      }
      let q = v3(
        map(p.x, r.min.x, r.max.x, lo.x, hi.x),
        map(p.y, r.min.y, r.max.y, lo.y, hi.y),
        map(p.z, r.min.z, r.max.z, lo.z, hi.z),
      )
      let mut fits = false
      for i, e in draft.edges {
        if at(seams, i) ||
          (balls[i] is Some((c, r)) && (q - c).len() - r > 2.0 * tight) ||
          e.distance(q) > tight {
          continue
        }
        let way = match e.curve {
          Line(start~, end~) => unit_of(end - start)
          _ => v3(0.0, 0.0, 0.0)
        }
        fits = fits || r.dir.len() < 0.5 || way.cross(r.dir).len() < 1.0e-3
      }
      if fits {
        let on = nearest(q)
        if on.meant >= 0 {
          draft.no_tie(q, on.ends, (0.0, on.meant), chained)
        }
        take(k, on.meant)
        continue
      }
    }
    // on no edge: the nearest by its own curve. Further off than `reach` only one that is nearer
    // than the next by a margin is taken, so there is no tie to refuse there
    let followed = d <= reach ||
      (allow_nearest && d <= size * 0.25 && d + tight < second)
    let e = if followed {
      draft.nearest_of_all(p, chained, d + tight, seams, balls)
    } else {
      -1
    }
    let e = if e >= 0 && at(hidden, e) { -1 } else { e }
    if d <= reach {
      take(k, e)
    } else if followed {
      moved += 1
      take(k, e)
    } else {
      lost += 1
    }
  }
  guard !out.is_empty() else {
    raise Refused("none of the selected edges exist any more")
  }
  let notes : Array[String] = []
  if moved > 0 {
    notes.push("\{moved} edge reference(s) re-found on the nearest edge")
  }
  if lost > 0 {
    notes.push("\{lost} edge reference(s) no longer found and skipped")
  }
  (out, notes.join("; "))
}

///|
/// The edge between the faces of these names, the nearest to `p` where they share several.
fn edge_named(
  draft : Draft,
  face_names : Array[String],
  a : String,
  b : String,
  p : @values.Vec3,
) -> Int32? raise DressError {
  let mut best : (Double, Int32)? = None
  let sides : Array[(Bool, Bool)] = draft.edges.map(_ => (false, false))
  for i, f in draft.faces {
    guard face_names.get(i) is Some(name) else { continue }
    if name != a && name != b {
      continue
    }
    for l in f.loops {
      for q in l {
        let (x, y) = at(sides, q.edge)
        sides[q.edge] = (x || name == a, y || name == b)
      }
    }
  }
  for i, s in sides {
    if s.0 && s.1 {
      let d = at(draft.edges, i).distance(p)
      if best is None || (best is Some((c, _)) && d < c) {
        best = Some((d, i))
      }
    }
  }
  best.map(x => x.1)
}
