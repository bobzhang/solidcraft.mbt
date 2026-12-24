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
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let steps = if curve is Line(..) { 1 } else { 512 }
  let mut best = @double.infinity
  let (first, _) = curve_at(curve, t0)
  let mut last = first
  for k in 1..<=steps {
    let t = t0 + (t1 - t0) * k.to_double() / steps.to_double()
    let (next, _) = curve_at(curve, t)
    best = fmin(best, to_segment(p, last, next))
    last = next
  }
  best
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
  let size = (hi - lo).len()
  let tight = fmax(size * 2.0e-3, 1.0e-3)
  let reach = size * 0.05 + 1.0e-3
  let hidden = draft.hidden_edges()
  let balls = draft.edges.map(e => e.ball())
  let nearest = (p : @values.Vec3) => {
    // a pick as near to a seam as to a sharp edge takes the sharp one
    let mut any : (Double, Int32)? = None
    let mut sharp : (Double, Int32)? = None
    let mut second = @double.infinity
    for i, e in draft.edges {
      // one too far off to be the nearest or the second nearest isn't measured
      if any is Some((b, _)) &&
        balls[i] is Some((c, r)) &&
        (p - c).len() - r > fmax(b, second) + 1.0e-9 * (1.0 + p.len()) {
        continue
      }
      let d = e.distance(p)
      if any is None || (any is Some((b, _)) && d < b) {
        any = Some((d, i))
      }
      if !at(hidden, i) {
        if sharp is None || (sharp is Some((b, _)) && d < b) {
          if sharp is Some((b, _)) {
            second = b
          }
          sharp = Some((d, i))
        } else if d < second {
          second = d
        }
      }
    }
    let tie = fmax(size * 1.0e-6, 1.0e-6)
    match (any, sharp) {
      (Some((d, _)), Some((s, i))) => (s, i, second, s <= d + tie)
      _ => (@double.infinity, -1, second, false)
    }
  }
  let out : Array[(Int32, Int32)] = []
  let taken : Map[Int32, Bool] = Map([])
  let take = (k : Int32, e : Int32) => {
    if !taken.contains(e) {
      taken[e] = true
      out.push((k, e))
    }
  }
  let mut moved = 0
  let mut lost = 0
  for k, p in picks.points {
    let (d, e, _, clear) = nearest(p)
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
    if d <= tight && clear {
      take(k, e)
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
      let (d, e, _, clear) = nearest(q)
      if d <= tight && clear {
        let way = match at(draft.edges, e).curve {
          Line(start~, end~) => unit_of(end - start)
          _ => v3(0.0, 0.0, 0.0)
        }
        if r.dir.len() < 0.5 || way.cross(r.dir).len() < 1.0e-3 {
          take(k, e)
          continue
        }
      }
    }
    let (d, e, second, _) = nearest(p)
    if e >= 0 && d <= reach {
      take(k, e)
    } else if e >= 0 && allow_nearest && d <= size * 0.25 && d + tight < second {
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
