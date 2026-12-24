// A spline through few of many given points, within a tolerance, and the
// distance to a cubic. Ported from `crates/sketch/src/curves.rs`.

///|
/// The distance from `q` to a cubic piece: to its ends and to where the distance
/// turns, found between samples. Never less than the true one; a pair of turns
/// between two samples would be missed.
pub fn bezier_distance(piece : @values.Seg2, q : @values.Vec2) -> Double {
  guard piece is Cubic(p0~, p1~, p2~, p3~) else { return @double.infinity }
  fn at(t : Double) {
    let s = 1.0 - t
    p0.scale(s * s * s) +
    p1.scale(3.0 * t * s * s) +
    p2.scale(3.0 * t * t * s) +
    p3.scale(t * t * t)
  }

  fn slope(t : Double) {
    let s = 1.0 - t
    let d1 = (p1 - p0).scale(3.0 * s * s) +
      (p2 - p1).scale(6.0 * t * s) +
      (p3 - p2).scale(3.0 * t * t)
    let d0 = at(t) - q
    d0.x * d1.x + d0.y * d1.y
  }

  let mut best = fmin(at(0.0).dist(q), at(1.0).dist(q))
  let samples = 64
  let mut prev_t = 0.0
  let mut prev_s = slope(0.0)
  for i in 1..<=samples {
    let t = i.to_double() / samples.to_double()
    let s = slope(t)
    if prev_s * s <= 0.0 {
      let mut lo = prev_t
      let mut hi = t
      for _ in 0..<50 {
        let mid = 0.5 * (lo + hi)
        if slope(lo) * slope(mid) <= 0.0 {
          hi = mid
        } else {
          lo = mid
        }
      }
      best = fmin(best, at(0.5 * (lo + hi)).dist(q))
    }
    prev_t = t
    prev_s = s
  }
  best
}

///|
/// Some of the points of a contour, and how far the furthest of all is from the
/// spline through them.
#derive(Eq, Debug)
pub(all) struct ToleranceFit {
  /// In order along the contour; the closing point of a closed one only once.
  chosen : Array[@values.Vec2]
  deviation : Double
}

///|
/// Points nearer to each other than this count as one: by the size of the
/// contour, and never what the tolerance could tell apart.
fn dup_tolerance(points : Array[@values.Vec2], tolerance : Double) -> Double {
  let mut size = -@double.max_value
  for p in points {
    size = fmax(fmax(size, p.x.abs()), p.y.abs())
  }
  fmin(1.0e-9 * fmax(size, 1.0), tolerance * 1.0e-3)
}

///|
/// A spline through as few of the points, in order along the contour, as keep
/// them all within `tolerance` of it. It starts from the ends (three spread
/// points for a closed contour), and each round adds, between any two chosen, the
/// point furthest off. Raises when the points a spline can have do not reach the
/// tolerance.
pub fn fit_within_tolerance(
  points : Array[@values.Vec2],
  tolerance : Double,
  periodic : Bool,
) -> ToleranceFit raise SketchError {
  if !@values.is_finite(tolerance) || tolerance <= 0.0 {
    raise Invalid("the tolerance must be a positive number of mm")
  }
  // A point taken for its neighbour is off by this at most, so the rest aims
  // that much closer.
  let eps = dup_tolerance(points, tolerance)
  let budget = tolerance - eps
  let given : Array[@values.Vec2] = []
  for p in points {
    if !p.is_finite() {
      raise Invalid("a point is not a finite position")
    }
    match given.last() {
      Some(q) if !(q.dist(p) > eps) => ()
      _ => given.push(p)
    }
  }
  if periodic && given is [first, .., last] && first.dist(last) <= eps {
    given.pop() |> ignore
  }
  let n = given.length()
  if n < (if periodic { 3 } else { 2 }) {
    raise Invalid(
      if periodic {
        "a closed contour needs at least 3 distinct points"
      } else {
        "a curve needs at least 2 distinct points"
      },
    )
  }
  // The closing point counts too.
  let limit = MAX_SPLINE_POINTS - (if periodic { 1 } else { 0 })
  let cap = if limit < n { limit } else { n }
  let chosen = if periodic {
    [0, far_from_ends(given, eps), n - 1]
  } else {
    [0, n - 1]
  }
  while true {
    let through = chosen.map(i => given[i])
    if periodic {
      through.push(given[chosen[0]])
    }
    let pieces = fit_beziers_mode(through, periodic)
    let last = pieces.length() - 1
    let insert = []
    let mut worst_seen = 0.0
    for j in 0..<(chosen.length() - 1) {
      // Its own piece and those beside it: never nearer than the whole spline.
      let before = if j > 0 { j - 1 } else if periodic { last } else { 0 }
      let after = if j + 1 < last { j + 1 } else { last }
      let mut worst = 0.0
      let mut at = -1
      for i in (chosen[j] + 1)..<chosen[j + 1] {
        let mut d = @double.infinity
        for w in [before, j, after] {
          if pieces.get(w) is Some(piece) {
            d = fmin(d, bezier_distance(piece, given[i]))
          }
        }
        worst_seen = fmax(worst_seen, d)
        if d > budget && (at < 0 || d > worst) {
          worst = d
          at = i
        }
      }
      if at >= 0 {
        insert.push((j + 1, at))
      }
    }
    if insert.is_empty() {
      let mut deviation = 0.0
      for q in points {
        let mut d = @double.infinity
        for piece in pieces {
          d = fmin(d, bezier_distance(piece, q))
        }
        deviation = fmax(deviation, d)
      }
      return { chosen: chosen.map(i => given[i]), deviation, }
    }
    if chosen.length() + insert.length() > cap {
      raise Invalid(
        "even \{MAX_SPLINE_POINTS} spline points do not reach the tolerance: the largest deviation is still \{worst_seen} mm; the points may be too rough for a smooth spline, or the tolerance too tight",
      )
    }
    for e in insert.rev_iter() {
      chosen.insert(e.0, e.1)
    }
  } nobreak {
    raise Invalid("the fit does not end")
  }
}

///|
/// The point furthest from the first that is at neither end, or at least is not
/// one of the two.
fn far_from_ends(given : Array[@values.Vec2], eps : Double) -> Int32 {
  let n = given.length()
  let mut best = -1
  let mut any = 1
  for i in 1..<(n - 1) {
    let d = given[i].dist(given[0])
    if d >= given[any].dist(given[0]) {
      any = i
    }
    if d > eps &&
      given[i].dist(given[n - 1]) > eps &&
      (best < 0 || d >= given[best].dist(given[0])) {
      best = i
    }
  }
  if best >= 0 {
    best
  } else {
    any
  }
}
