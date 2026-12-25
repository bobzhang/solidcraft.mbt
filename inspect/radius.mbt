// Ported from crates/kernel-solidcore/src/curvature_comb.rs (`face_min_radius`) and
// crates/engine/src/cmd/sketch_inspect.rs (`inspect.minimum_radius`).

///|
/// The fewest rows across a face, and stations along each, of the first look.
const LOOK : Double = 32.0

///|
/// Curvatures under this, in 1/mm, are a face with no bend.
const FLAT : Double = 1.0e-6

///|
/// Within this of a pole, in mm, the derivatives shrink to nothing and say nothing.
const POLE_REACH : Double = 1.0e-3

///|
/// A point the search has reached: how sharp it is, where, and the size of the piece of the
/// first look it set out from.
priv struct Bend {
  mut k : Double
  mut uv : (Double, Double)
  mut at : @values.Vec3
  piece : (Double, Double)
}

///|
/// The knots inside the range, each once, those of a closed surface moved into it.
fn knots_inside(
  knots : Array[Double],
  range : (Double, Double),
  period : Double?,
) -> Array[Double] {
  let (lo, hi) = range
  let gap = 1.0e-9 * (hi - lo)
  let inside = knots
    .map(t => {
      match period {
        Some(p) => t + p * ((lo - t) / p).ceil()
        None => t
      }
    })
    .filter(t => t > lo + gap && t < hi - gap)
  inside.sort()
  let out : Array[Double] = []
  for t in inside {
    if !(out.last() is Some(last) && t - last <= gap) {
      out.push(t)
    }
  }
  out
}

///|
/// The range cut at the knots, and each span into `each` equal pieces or more.
fn look_pieces(
  range : (Double, Double),
  knots : Array[Double],
  each : Int32,
) -> Array[(Double, Double)] {
  let (lo, hi) = range
  let out : Array[(Double, Double)] = []
  let mut a = lo
  for k in 0..<=knots.length() {
    let b = if k < knots.length() { knots[k] } else { hi }
    let share = ((b - a) / (hi - lo) * LOOK - 1.0e-6).ceil().to_int()
    let n = if share > each { share } else { each }
    for i in 0..<n {
      let at = (i : Int32) => a + (b - a) * i.to_double() / n.to_double()
      out.push((at(i), at(i + 1)))
    }
    a = b
  }
  out
}

///|
/// The cells of the look that no neighbour is sharper than, the sharpest first.
fn look_peaks(
  look : Array[(Double, (Double, Double))],
  across : Int32,
) -> Array[Int32] {
  let level = 1.0e-9
  let peaks : Array[Int32] = []
  for i in 0..<look.length() {
    let k = look[i].0
    if !(k > FLAT) {
      continue
    }
    let (row, col) = (i / across, i % across)
    let mut beaten = false
    for r in (row - 1)..<=(row + 1) {
      for c in (col - 1)..<=(col + 1) {
        let n = r * across + c
        if r < 0 || c < 0 || c >= across || n >= look.length() || n == i {
          continue
        }
        let h = look[n].0
        // Of neighbours just as sharp only the first counts.
        if (n < i && h >= k * (1.0 - level)) || (n > i && h > k * (1.0 + level)) {
          beaten = true
        }
      }
    }
    if !beaten {
      peaks.push(i)
    }
  }
  peaks.sort_by((a, b) => {
    match look[b].0.compare(look[a].0) {
      0 => a.compare(b)
      c => c
    }
  })
  peaks
}

///|
/// The larger principal curvature at the point, either way, and the point.
fn Surf::sharpness(
  self : Surf,
  form : @brep.Surface,
  u : Double,
  v : Double,
) -> (Double, @values.Vec3)? {
  if self.partials(u, v, 0) is Some(d) && round_bend(form, d[0][0]) is Some(k) {
    return Some((k, d[0][0]))
  }
  guard self.partials(u, v, 2) is Some(d) &&
    principal_curvatures(d) is Some((a, b, _)) else {
    return None
  }
  Some((a.abs().fmax(b.abs()), d[0][0]))
}

///|
/// The number of pieces before the first that `found` is false of.
fn count_before(
  pieces : Array[(Double, Double)],
  found : ((Double, Double)) -> Bool,
) -> Int32 {
  let mut lo = 0
  let mut hi = pieces.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if found(pieces[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// The smallest radius of curvature found on a face, and where; none for a face that does not
/// bend. A search from many points of the face's own surface, not a proof: a bend narrower than
/// a part of one piece of a spline can be missed.
pub fn face_min_radius(
  body : @brep.Brep,
  face : Int32,
) -> (Double, @values.Vec3)? raise Refused {
  let trims = Trims::of(body, face)
  let surf = trims.surf
  let form = body.faces[face].surface
  if surf is Flat(_, _, _) {
    return None
  }
  let (eu, ev) = trims.extent()
  let (u0, u1) = eu
  let (v0, v1) = ev
  if !(u1 > u0 && v1 > v0 && (u1 - u0).is_finite() && (v1 - v0).is_finite()) {
    return None
  }
  let (ku, kv) = surf.knots()
  let (pu, pv) = surf.periods()
  let ku = knots_inside(ku, eu, pu)
  let kv = knots_inside(kv, ev, pv)
  let mut us = []
  let mut vs = []
  for way in [(8, 4096), (4, 4096), (2, 65536), (1, 2147483647)] {
    us = look_pieces(eu, ku, way.0)
    vs = look_pieces(ev, kv, way.0)
    if us.length().to_int64() * vs.length().to_int64() <= way.1.to_int64() {
      break
    }
  }
  let across = us.length()
  let look = Array::make(across * vs.length(), (0.0, (0.0, 0.0)))
  let mut sharpest = 0.0
  for row in 0..<vs.length() {
    let v = 0.5 * (vs[row].0 + vs[row].1)
    for range in trims.ranges(true, v) {
      let (a, b) = range
      let try_at = (u : Double, end : Bool) => {
        guard surf.sharpness(form, u, v) is Some((k, _)) else { return }
        if end && k > sharpest && surf.at_pole(u, v, POLE_REACH) {
          return
        }
        let col = count_before(us, p => p.0 <= u) - 1
        let cell = row * across + (if col < 0 { 0 } else { col })
        if k > look[cell].0 {
          look[cell] = (k, (u, v))
          sharpest = sharpest.fmax(k)
        }
      }
      for i in count_before(us, p => p.0 <= a)..<count_before(us, p => p.0 < b) {
        try_at(us[i].0, false)
      }
      try_at(a, true)
      try_at(b, true)
    }
  }
  // The box of a piece each way round a point, when no loop runs through it: then all of it is
  // inside the face, and away from its sides, where alone a face can have a pole.
  let open = (uv : (Double, Double), piece : (Double, Double)) => {
    let bu = (uv.0 - piece.0, uv.0 + piece.0)
    let bv = (uv.1 - piece.1, uv.1 + piece.1)
    if bu.0 > u0 &&
      bu.1 < u1 &&
      bv.0 > v0 &&
      bv.1 < v1 &&
      trims.clear_of(bu, bv) {
      Some((bu, bv))
    } else {
      None
    }
  }
  // Steps each way in u and v to the sharpest point of the face, halved when none is sharper.
  let climb = (
    bend : Bend,
    rounds : Int32,
    first : (Double, Double),
    stop : (Double, Double),
  ) => {
    let around = open(bend.uv, bend.piece)
    let inside = (q : (Double, Double)) => {
      (
        around is Some((bu, bv)) &&
        q.0 >= bu.0 &&
        q.0 <= bu.1 &&
        q.1 >= bv.0 &&
        q.1 <= bv.1
      ) ||
      (trims.contains(q) && !surf.at_pole(q.0, q.1, POLE_REACH))
    }
    let mut step = first
    for _ in 0..<rounds {
      let (su, sv) = step
      if su < stop.0 && sv < stop.1 {
        break
      }
      let mut moved = false
      for way in [(su, 0.0), (-su, 0.0), (0.0, sv), (0.0, -sv)] {
        let q = (bend.uv.0 + way.0, bend.uv.1 + way.1)
        if surf.sharpness(form, q.0, q.1) is Some((k, at)) &&
          k > bend.k * (1.0 + 1.0e-13) &&
          inside(q) {
          bend.k = k
          bend.uv = q
          bend.at = at
          moved = true
        }
      }
      if !moved {
        step = (0.5 * su, 0.5 * sv)
      }
    }
  }
  let part = (p : (Double, Double), of : Double) => (p.0 * of, p.1 * of)
  let starts = if look.length() / 64 > 32 { look.length() / 64 } else { 32 }
  let bends : Array[Bend] = []
  let mut reached = 0.0
  for i in look_peaks(look, across).iter().take(starts) {
    let (k, uv) = look[i]
    if k < reached * 0.25 {
      break
    }
    let (pu, pv) = (us[i % across], vs[i / across])
    let piece = (pu.1 - pu.0, pv.1 - pv.0)
    if open(uv, piece) is None && surf.at_pole(uv.0, uv.1, POLE_REACH) {
      continue
    }
    guard surf.sharpness(form, uv.0, uv.1) is Some((k, at)) else { continue }
    let bend = { k, uv, at, piece, }
    climb(bend, 40, piece, part(piece, 1.0 / 16.0))
    reached = reached.fmax(bend.k)
    bends.push(bend)
  }
  bends.sort_by((a, b) => b.k.compare(a.k))
  let mut best : Bend? = None
  for bend in bends.iter().take(4) {
    climb(
      bend,
      400,
      part(bend.piece, 1.0 / 16.0),
      part((u1 - u0, v1 - v0), 1.0e-9),
    )
    if !(best is Some(b) && b.k >= bend.k) {
      best = Some(bend)
    }
  }
  match best {
    Some(b) if b.k > FLAT => Some((1.0 / b.k, b.at))
    _ => None
  }
}
