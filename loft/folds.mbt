// Ported from solidcore-sweep: sweep/loft_sections/folds.rs: whether the walls between two
// matched loft sections fold through themselves, and the start of a smooth section that keeps
// them from it.

///|
/// How close to half a turn (radians) a sampled angle between the wall's normals at its two
/// ends counts as a fold.
const HALF_TURN_TOL : Double = 1.0e-9

///|
const SAMPLES_PER_PIECE : Int32 = 32

///|
const MOST_SAMPLES : Int32 = 4096

///|
const START_PIECES : Int32 = 8

///|
const MOST_STARTS : Int32 = 2048

///|
/// How much of the larger of `|A'| |D|` and `|B'| |D|` a normal at a wall's end must keep to
/// have a direction.
const NORMAL_SHARE : Double = 1.0e-12

///|
/// A section's plane: its loop's plane coordinates placed in space.
priv struct Placed {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
}

///|
fn Placed::point(self : Placed, p : @values.Vec2) -> @values.Vec3 {
  self.origin + self.x.scale(p.x) + self.y.scale(p.y)
}

///|
fn Placed::dir(self : Placed, d : @values.Vec2) -> @values.Vec3 {
  self.x.scale(d.x) + self.y.scale(d.y)
}

///|
/// Whether `other`'s plane is parallel to this one, as the skin keeps a section's start.
fn Placed::parallel(self : Placed, other : Placed) -> Bool {
  let a = self.x.cross(self.y)
  let b = other.x.cross(other.y)
  let (la, lb) = (a.dot(a).sqrt(), b.dot(b).sqrt())
  let c = a.cross(b)
  la > 0.0 && lb > 0.0 && c.dot(c).sqrt() <= eff_zero_rad * la * lb
}

///|
/// A loop's segments on the parameters the skin pairs them by: each run of segments on [0, 1],
/// each segment on the width that keeps the speed through the joint before it.
priv struct RunParams {
  segs : Array[@values.Seg2]
  /// Each run's first segment, then the number of segments.
  bounds : Array[Int32]
  starts : Array[Double]
  widths : Array[Double]
}

///|
/// The runs of `segs`, each starting at a segment `starts_run` says starts one (the first
/// always does). `None` for no segments or a run with no width.
fn RunParams::new(
  segs : Array[@values.Seg2],
  starts_run : (Int32) -> Bool,
) -> RunParams? {
  let n = segs.length()
  if n == 0 {
    return None
  }
  let bounds : Array[Int32] = []
  for i in 0..<n {
    if i == 0 || starts_run(i) {
      bounds.push(i)
    }
  }
  bounds.push(n)
  let starts = Array::make(n, 0.0)
  let widths = Array::make(n, 0.0)
  for w in 1..<bounds.length() {
    let a = bounds[w - 1]
    let b = bounds[w]
    let raw : Array[Double] = []
    let mut h = 1.0
    for i in a..<b {
      if i > a {
        let ratio = len_of(seg_derivative(segs[i], 0.0)) /
          len_of(seg_derivative(segs[i - 1], 1.0))
        let ratio = if ratio.is_finite() && ratio > 0.0 {
          ratio
        } else {
          let r = seg_length(segs[i]) / seg_length(segs[i - 1])
          if r.is_finite() && r > 0.0 {
            r
          } else {
            1.0
          }
        }
        h = h * ratio
      }
      raw.push(h)
    }
    let total = sum_of(raw)
    if !(total.is_finite() && total > 0.0) {
      return None
    }
    let mut at = 0.0
    for i in a..<b {
      let h = raw[i - a] / total
      starts[i] = at
      widths[i] = h
      at = at + h
    }
  }
  Some({ segs, bounds, starts, widths, })
}

///|
fn RunParams::runs(self : RunParams) -> Int32 {
  self.bounds.length() - 1
}

///|
/// How many segments run `r` has.
fn RunParams::pieces(self : RunParams, r : Int32) -> Int32 {
  self.bounds[r + 1] - self.bounds[r]
}

///|
/// The segment and its parameter at the parameter `u` of run `r`.
fn RunParams::place(self : RunParams, r : Int32, u : Double) -> (Int32, Double) {
  let last = self.bounds[r + 1] - 1
  let mut i = self.bounds[r]
  while i < last && !(u < self.starts[i] + self.widths[i]) {
    i = i + 1
  }
  let w = self.widths[i]
  (i, if w > 0.0 { clamp((u - self.starts[i]) / w, 0.0, 1.0) } else { 0.0 })
}

///|
/// The point and the derivative's direction at the parameter `u` of run `r`, in space.
fn RunParams::at(
  self : RunParams,
  r : Int32,
  u : Double,
  p : Placed,
) -> (@values.Vec3, @values.Vec3) {
  let (i, t) = self.place(r, u)
  let s = self.segs[i]
  (p.point(seg_point(s, t)), p.dir(seg_derivative(s, t)))
}

///|
/// The angle from the wall's normal at the first section to its normal at the second, signed
/// about the wall's line from the first point to the second; `None` where either has no
/// direction.
fn wall_turn(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
) -> Double? {
  let (pa, ta) = a
  let (pb, tb) = b
  let d = pb - pa
  let dl = d.dot(d).sqrt()
  let (n0, n1) = (ta.cross(d), tb.cross(d))
  let (l0, l1) = (n0.dot(n0).sqrt(), n1.dot(n1).sqrt())
  let scale = fmax(ta.dot(ta).sqrt(), tb.dot(tb).sqrt()) * dl
  if !(dl > 0.0) ||
    !scale.is_finite() ||
    !(l0 > NORMAL_SHARE * scale) ||
    !(l1 > NORMAL_SHARE * scale) {
    return None
  }
  let sin = n0.cross(n1).dot(d) / dl
  let a = @det.atan2(sin, n0.dot(n1))
  if a.is_finite() {
    Some(a)
  } else {
    None
  }
}

///|
/// The furthest the angle of the walls goes from nought along `turns` (round again to the first
/// when `closed`), or `None` where it reaches half a turn or goes further than `bound`.
fn furthest(
  count : Int32,
  turns : (Int32) -> Double?,
  closed : Bool,
  bound : Double,
) -> Double? {
  let mut worst = 0.0
  let mut first : Double? = None
  let mut last : Double? = None
  let crosses = (a : Double, b : Double) => (a - b).abs() > PI
  for i in 0..<count {
    guard turns(i) is Some(a) else { continue }
    if a.abs() >= PI - HALF_TURN_TOL ||
      a.abs() > bound ||
      (last is Some(b) && crosses(a, b)) {
      return None
    }
    worst = fmax(worst, a.abs())
    if first is None {
      first = Some(a)
    }
    last = Some(a)
  }
  if closed && first is Some(a) && last is Some(b) && crosses(a, b) {
    return None
  }
  Some(worst)
}

///|
/// How many samples a run of `pieces` segments is checked at.
fn samples_of(pieces : Int32) -> Int32 {
  let p = if pieces < 1 { 1 } else { pieces }
  if p >= MOST_SAMPLES / SAMPLES_PER_PIECE {
    MOST_SAMPLES
  } else {
    p * SAMPLES_PER_PIECE
  }
}

///|
/// Whether the ruled walls from the loop `a` (in the plane `pa`) to the loop `b` (in `pb`), both
/// cut alike and started alike, with `joins[i]` saying segment `i` goes on the run of the one
/// before it, fold through themselves anywhere.
fn walls_fold(
  a : Array[@values.Seg2],
  pa : Placed,
  b : Array[@values.Seg2],
  pb : Placed,
  joins : Array[Bool],
) -> Bool {
  let starts_run = (i : Int32) => !joins.get(i).unwrap_or(false)
  guard RunParams::new(a, starts_run) is Some(ra) &&
    RunParams::new(b, starts_run) is Some(rb) &&
    ra.runs() == rb.runs() else {
    return false
  }
  let one_run = ra.runs() == 1
  for r in 0..<ra.runs() {
    let (x, y) = (ra.pieces(r), rb.pieces(r))
    let n = samples_of(if x > y { x } else { y })
    let count = if one_run { n } else { n + 1 }
    let turns = (i : Int32) => {
      let u = i.to_double() / n.to_double()
      wall_turn(ra.at(r, u, pa), rb.at(r, u, pb))
    }
    if furthest(count, turns, one_run, @double.infinity) is None {
      return true
    }
  }
  false
}

///|
/// For the loop `b` (one smooth run from its own start) paired with the loop `a` (one smooth run
/// from its start), and `near`, the segment and parameter of `b` where it would start: `None`
/// when the walls from that start do not fold, else the start of `b` on a grid of its run's
/// parameter whose walls turn least far from nought, of equals the nearest `near` along the run
/// (also `None` when every start folds).
fn unfolded_start(
  a : Array[@values.Seg2],
  pa : Placed,
  b : Array[@values.Seg2],
  pb : Placed,
  near : (Int32, Double),
) -> (Int32, Double)? {
  guard RunParams::new(a, _ => false) is Some(ra) &&
    RunParams::new(b, _ => false) is Some(rb) else {
    return None
  }
  let more = if a.length() > b.length() { a.length() } else { b.length() }
  let n = samples_of(more + START_PIECES)
  let n = if n > MOST_STARTS { MOST_STARTS } else { n }
  let nf = n.to_double()
  let first = Array::makei(n, i => ra.at(0, i.to_double() / nf, pa))
  guard rb.starts.get(near.0) is Some(s) && rb.widths.get(near.0) is Some(w) else {
    return None
  }
  let from = s + near.1 * w
  let at_near = (i : Int32) => {
    wall_turn(
      first[i],
      rb.at(0, rem_euclid(from + i.to_double() / nf, 1.0), pb),
    )
  }
  if furthest(n, at_near, true, @double.infinity) is Some(_) {
    return None
  }
  let second = Array::makei(n, j => rb.at(0, j.to_double() / nf, pb))
  let mut best : (Double, Double, Int32)? = None
  for shift in 0..<n {
    let bound = match best {
      Some(x) => x.0
      None => @double.infinity
    }
    guard furthest(
        n,
        i => wall_turn(first[i], second[(i + shift) % n]),
        true,
        bound,
      )
      is Some(worst) else {
      continue
    }
    let u = shift.to_double() / nf
    let off = rem_euclid(u - from, 1.0)
    let away = fmin(off, 1.0 - off)
    let take = match best {
      None => true
      Some((w, a, _)) => worst < w || (worst == w && away < a)
    }
    if take {
      best = Some((worst, away, shift))
    }
  }
  match best {
    Some((_, _, shift)) => Some(rb.place(0, shift.to_double() / nf))
    None => None
  }
}
