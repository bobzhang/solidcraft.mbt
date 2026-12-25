// Where a line meets a surface carried on without end: solidcore-kernel's geom/extended_levels.rs.

///|
fn sign_of(x : Double) -> Double {
  if x < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// The value of a polynomial (lowest degree first), and the sum of the sizes of its terms.
fn poly_at(c : Array[Double], t : Double) -> (Double, Double) {
  let mut v = 0.0
  let mut m = 0.0
  for i = c.length() - 1; i >= 0; i = i - 1 {
    v = v * t + c[i]
    m = m * t.abs() + c[i].abs()
  }
  (v, m)
}

///|
/// The real roots of a polynomial (lowest degree first), sorted, a double root once.
fn real_roots(c : Array[Double]) -> Array[Double] {
  let mut top = 0.0
  for k in c {
    top = fmax(top, k.abs())
  }
  if !(top > 0.0) {
    return []
  }
  let mut degree = c.length() - 1
  while degree >= 0 && !(c[degree].abs() > 1.0e-14 * top) {
    degree -= 1
  }
  match degree {
    -1 | 0 => return []
    1 => return [-c[0] / c[1]]
    2 => {
      let disc = c[1] * c[1] - 4.0 * c[2] * c[0]
      if disc < -1.0e-14 * c[1] * c[1] {
        return []
      }
      let q = -0.5 * (c[1] + sign_of(c[1]) * fmax(disc, 0.0).sqrt())
      if q == 0.0 {
        return [0.0]
      }
      return merged_roots([q / c[2], c[0] / q], 1.0e-12)
    }
    _ => ()
  }
  let c = c[:degree + 1].to_owned()
  let slope = Array::makei(degree, i => c[i + 1] * (i + 1).to_double())
  let turns = real_roots(slope)
  let mut bound = 0.0
  for i in 0..<degree {
    bound = fmax(bound, (c[i] / c[degree]).abs())
  }
  let bound = 1.0 + bound
  let ends = [-bound, ..turns.filter(x => x.abs() < bound), bound]
  let out = turns.filter(x => {
    let (v, size) = poly_at(c, x)
    v.abs() <= 1.0e-12 * size
  })
  for i in 1..<ends.length() {
    let mut lo = ends[i - 1]
    let mut hi = ends[i]
    let (at_lo, at_hi) = (poly_at(c, lo).0, poly_at(c, hi).0)
    if at_lo == 0.0 || at_hi == 0.0 || (at_lo < 0.0) == (at_hi < 0.0) {
      continue
    }
    for _ in 0..<200 {
      let mid = 0.5 * (lo + hi)
      if mid == lo || mid == hi {
        break
      }
      if (poly_at(c, mid).0 < 0.0) == (at_lo < 0.0) {
        lo = mid
      } else {
        hi = mid
      }
    }
    out.push(0.5 * (lo + hi))
  }
  merged_roots(out, 1.0e-9)
}

///|
fn merged_roots(roots : Array[Double], near : Double) -> Array[Double] {
  roots.sort()
  let out = []
  for x in roots {
    if out.last() is Some(last) && (x - last).abs() <= near * (1.0 + x.abs()) {
      continue
    }
    out.push(x)
  }
  out
}

///|
/// The roots of `a t^2 + 2 b t + c`, `a` a product of unit directions.
fn half_roots(a : Double, b : Double, c : Double) -> Array[Double] {
  if a.abs() <= 16.0 * EPS {
    return if b != 0.0 { [-c / (2.0 * b)] } else { [] }
  }
  let disc = b * b - a * c
  if !(disc >= 0.0) {
    return []
  }
  let q = -(b + sign_of(b) * disc.sqrt())
  if q == 0.0 {
    [0.0]
  } else {
    [q / a, c / q]
  }
}

///|
/// The levels along the line through `on` along the unit `dir` where it meets the surface carried
/// on without end, a cone's other half too.
fn HoleSurface::levels(
  self : HoleSurface,
  on : Vec3,
  dir : Vec3,
) -> Array[Double] {
  let out = match self {
    Flat(p, n) => {
      let across = dir.dot(n)
      if across != 0.0 {
        [(p - on).dot(n) / across]
      } else {
        []
      }
    }
    Round(p, axis, r) => {
      let u = dir - axis.scale(dir.dot(axis))
      let w = on - p
      let v = w - axis.scale(w.dot(axis))
      half_roots(u.dot(u), u.dot(v), v.dot(v) - r * r)
    }
    Cone(apex, axis, half) => {
      let c = @det.cos(half)
      let c2 = c * c
      let w = on - apex
      let (da, wa) = (dir.dot(axis), w.dot(axis))
      half_roots(
        da * da - c2,
        wa * da - c2 * w.dot(dir),
        wa * wa - c2 * w.dot(w),
      )
    }
    Ball(p, r) => {
      let w = on - p
      half_roots(1.0, w.dot(dir), w.dot(w) - r * r)
    }
    Ring(p, axis, major, minor) => {
      let w = on - p
      let (s, p, m) = (w.dot(dir), w.dot(axis), dir.dot(axis))
      let a0 = w.dot(w) + major * major - minor * minor
      let r4 = 4.0 * major * major
      real_roots([
        a0 * a0 - r4 * (w.dot(w) - p * p),
        4.0 * s * a0 - 2.0 * r4 * (s - p * m),
        4.0 * s * s + 2.0 * a0 - r4 * (1.0 - m * m),
        4.0 * s,
        1.0,
      ])
    }
  }
  out.filter(t => !t.is_nan() && !t.is_inf())
}
