// Not a port (see error.mbt): where a curve meets a surface.

///|
/// How a piece of a curve meets a surface.
priv enum Meets {
  /// It runs on it.
  Along
  /// It crosses or touches it at these parameters, in order.
  At(Array[Double])
}

///|
/// Where the piece `[t0, t1]` of `c` meets the surface `s`. `seam` where `c` is the seam of a
/// face that bulges against it; a dip no deeper than `shallow` has it there is a
/// touch however wide it is.
fn curve_surface(
  c : Crv,
  t0 : Double,
  t1 : Double,
  s : Srf,
  eps : Double,
  seam~ : Bool = false,
  shallow~ : (@values.Vec3) -> Double = _ => 0.0,
) -> Meets raise BooleanError {
  if s is Wall(w) {
    return w.curve(c, t0, t1, eps)
  }
  if s is Net(w) {
    return w.curve(c, t0, t1, eps)
  }
  if s is Spun(w) {
    return w.curve(c, t0, t1, eps)
  }
  if s is Cap(w) {
    return w.curve(c, t0, t1, eps)
  }
  // (a shallow cap of a ball or of a ring's bulge is far wider than deep, and the original cuts
  // it off as long as its rim is wider than the tolerance. So does a seam that runs over it.)
  let wide = if seam || s is (Sphere(_, ..) | Torus(_, ..)) {
    2.0 * eps
  } else {
    inf
  }
  if s is Torus(_, ..) {
    match curve_equation(c, t0, t1, s, eps, wide, shallow) {
      Some(m) => return m
      None => return At([])
    }
  }
  let kind = match (c, s) {
    (Line(_, _), Plane(..)) => 0
    (Line(_, _), Cone(_, ..)) => 2
    _ => 1
  }
  curve_field(
    c,
    t0,
    t1,
    p => (s.dist(p), s.grad(p)),
    kind,
    eps,
    wide~,
    shallow~,
  )
}

///|
/// Where the piece `[t0, t1]` of `c` meets the zero set of a distance (given with its unit
/// gradient). A stretch between two crossings that leaves it by less than `eps` is one
/// touch, at its deepest, unless its ends are more than `wide` apart; so is a near miss by
/// less. `kind` is 0 where the distance is
/// linear along the curve, 2 where its slope may jump, else 1.
fn curve_field(
  c : Crv,
  t0 : Double,
  t1 : Double,
  field : (@values.Vec3) -> (Double, @values.Vec3),
  kind : Int32,
  eps : Double,
  wide~ : Double = inf,
  shallow~ : (@values.Vec3) -> Double = _ => 0.0,
  at? : Array[Double],
) -> Meets {
  // along it: every probe within the tolerance
  if along_field(c, t0, t1, p => field(p).0, eps) {
    return Along
  }
  let value = (t : Double) => {
    let (p, d, _) = c.ders(t)
    let (f, g) = field(p)
    (f, g.dot(d))
  }
  // a plane meets a line once and a conic where a cos + b sin = const; everything else goes
  // by the signs of the distance and of its slope between stations
  if kind == 0 {
    let (h, g) = value(0.0)
    if g == 0.0 {
      return At([])
    }
    let t = -h / g
    return if t >= t0 && t <= t1 { At([t]) } else { At([]) }
  }
  let st = match at {
    Some(st) => st
    None => c.stations(t0, t1, 64, per_span=8)
  }
  let st = if kind == 2 {
    [t0, 0.75 * t0 + 0.25 * t1, 0.5 * (t0 + t1), 0.25 * t0 + 0.75 * t1, t1]
  } else {
    st
  }
  let out = []
  let mut a = st[0]
  let mut fa = value(a)
  if fa.0.abs() <= TINY {
    out.push(a)
  }
  for i in 1..<st.length() {
    let b = st[i]
    let fb = value(b)
    // an end on the surface: look from just inside the stretch
    let (lo, flo) = off_zero(value, a, fa, b)
    let (hi, fhi) = off_zero(value, b, fb, a)
    if (flo.0 > 0.0) != (fhi.0 > 0.0) {
      if flo.0.abs() > TINY && fhi.0.abs() > TINY {
        out.push(bracket(value, lo, flo.0, hi, fhi.0))
      }
    } else {
      // the same side at both ends: does it turn towards the surface and back between?
      let side = if flo.0 > 0.0 { 1.0 } else { -1.0 }
      if side * flo.1 < 0.0 && side * fhi.1 > 0.0 {
        let mut x = lo
        let mut y = hi
        let mut crossed = false
        let mut m = x
        for _ in 0..<80 {
          m = 0.5 * (x + y)
          let fm = value(m)
          if side * fm.0 < 0.0 {
            crossed = true
            break
          }
          if side * fm.1 < 0.0 {
            x = m
          } else {
            y = m
          }
          if y - x <= 1.0e-15 * (1.0 + m.abs()) {
            break
          }
        }
        let fm = value(m)
        if crossed {
          out.push(bracket(value, lo, flo.0, m, fm.0))
          out.push(bracket(value, m, fm.0, hi, fhi.0))
        } else if fm.0.abs() <= eps {
          out.push(m)
        }
      }
    }
    if fb.0.abs() <= TINY {
      out.push(b)
    }
    a = b
    fa = fb
  }
  let met = one_touch(
    c,
    out,
    t => value(t).0,
    t => value(t).1,
    eps,
    wide,
    shallow,
  )
  At(met.map(t => at_an_end(c, t, t0, t1, t => value(t).0, eps, wide, shallow)))
}

///|
/// Where the curve stays within the tolerance from a meeting on to an end of the piece, that
/// end: it ends in the middle of a touch.
fn at_an_end(
  c : Crv,
  t : Double,
  t0 : Double,
  t1 : Double,
  value : (Double) -> Double,
  eps : Double,
  wide : Double,
  shallow : (@values.Vec3) -> Double,
) -> Double {
  for end in [t0, t1] {
    if (end - t).abs() > 0.5 * (t1 - t0) {
      continue
    }
    let eps = if c.at(end).dist(c.at(t)) > wide {
      dmin(eps, shallow(c.at(t)))
    } else {
      eps
    }
    let mut most = 0.0
    for k in 1..<17 {
      most = dmax(most, value(t + (end - t) * k.to_double() / 16.0).abs())
      if most > eps {
        break
      }
    }
    if most <= eps {
      return end
    }
  }
  t
}

///|
/// Stations on the piece `[t0, t1]` of a curve for telling where it meets a surface by the
/// sign of its distance: near the surface no more than about `small` apart, and so close
/// that the point of the surface nearest the curve moves on without a jump. Over a jump, as
/// from one turn of a thread's flank to the next, the sign turns over without a meeting, and
/// would hide a real one beside it. `foot` gives the nearest point and its distance.
fn near_stations(
  c : Crv,
  t0 : Double,
  t1 : Double,
  small : Double,
  foot : (@values.Vec3) -> (@values.Vec3, Double),
  eps : Double,
) -> Array[Double] raise BooleanError {
  let at = [t0]
  letrec visit = (p : Coords, a : Double, b : Double, to : (Double) -> Double) => {
    let m = p.on_side(true, false, 0.5)
    let mut r = 0.0
    for i in 0..<p.w.c.length() {
      r = dmax(p.point(i).dist(m), r)
    }
    let (q, far) = foot(m)
    let split = far <= r + eps &&
      (
        r > small ||
        (
          r > 1.0e-4 &&
          [0.0, 1.0]
          .iter()
          .any(k => {
            let e = p.on_side(true, false, k)
            foot(e).0.dist(q) > 2.0 * e.dist(m) + 10.0 * eps
          })
        )
      )
    if split {
      let (l, h) = p.halves(false)
      let m = 0.5 * (a + b)
      visit(l, a, m, to)
      visit(h, m, b, to)
    } else {
      at.push(to(b))
    }
  }
  for piece in c.pieces(t0, t1) {
    visit(piece.0, 0.0, 1.0, piece.1)
  }
  at[at.length() - 1] = t1
  at
}

///|
/// Whether every probe of a piece lies within the tolerance.
fn along_field(
  c : Crv,
  t0 : Double,
  t1 : Double,
  field : (@values.Vec3) -> Double,
  eps : Double,
) -> Bool {
  for i in 0..<12 {
    let t = t0 + (t1 - t0) * i.to_double() / 11.0
    if field(c.at(t)).abs() > eps {
      return false
    }
  }
  true
}

///|
/// Meetings between which the curve stays within the tolerance, and no farther than `wide`
/// apart, as one, where it is deepest.
fn one_touch(
  c : Crv,
  out : Array[Double],
  value : (Double) -> Double,
  slope : (Double) -> Double,
  eps : Double,
  wide : Double,
  shallow : (@values.Vec3) -> Double,
) -> Array[Double] {
  let merged = []
  let mut i = 0
  while i < out.length() {
    let mut j = i
    let mut at = out[i]
    let mut deep = 0.0
    while j + 1 < out.length() {
      let mut most = 0.0
      let mut where_ = out[j]
      for k in 1..<16 {
        let t = out[j] + (out[j + 1] - out[j]) * k.to_double() / 16.0
        let f = value(t).abs()
        if f > most {
          most = f
          where_ = t
        }
      }
      if most > eps ||
        (
          c.at(out[j]).dist(c.at(out[j + 1])) > wide &&
          most > shallow(c.at(where_))
        ) {
        break
      }
      if most >= deep {
        deep = most
        at = where_
      }
      j += 1
    }
    if j > i {
      // where it turns: the roots about a touch are good to half the digits only
      let step = 1.0e-6 * (1.0 + at.abs())
      let mut lo = out[i] - step
      let mut hi = out[j] + step
      let from = slope(lo)
      if from * slope(hi) < 0.0 && c.at(lo).dist(c.at(hi)) < 1.0e-3 {
        for _ in 0..<80 {
          let m = 0.5 * (lo + hi)
          if slope(m) * from > 0.0 {
            lo = m
          } else {
            hi = m
          }
        }
        at = 0.5 * (lo + hi)
      }
    }
    merged.push(at)
    i = j + 1
  }
  merged
}

///|
/// The root of `f` between `a` and `b`, whose values have opposite signs: Newton kept inside
/// the bracket.
fn bracket(
  f : (Double) -> (Double, Double),
  a : Double,
  fa : Double,
  b : Double,
  fb : Double,
) -> Double {
  let mut lo = a
  let mut hi = b
  let mut t = a + (b - a) * (fa / (fa - fb))
  for _ in 0..<100 {
    let (y, dy) = f(t)
    if y == 0.0 {
      return t
    }
    if (y > 0.0) == (fa > 0.0) {
      lo = t
    } else {
      hi = t
    }
    let mut next = t - y / dy
    if !(next > dmin(lo, hi) && next < dmax(lo, hi)) {
      next = 0.5 * (lo + hi)
    }
    let step = (next - t).abs()
    t = next
    if step <= 2.0e-16 * (1.0 + t.abs()) || (hi - lo).abs() <= 1.0e-15 {
      break
    }
  }
  t
}

///|
/// A distance under this is none.
const TINY : Double = 1.0e-9

///|
/// `t` itself when the value there isn't zero, else a point a little towards `to`.
fn off_zero(
  f : (Double) -> (Double, Double),
  t : Double,
  ft : (Double, Double),
  to : Double,
) -> (Double, (Double, Double)) {
  if ft.0.abs() > TINY {
    return (t, ft)
  }
  let mut last = (t, ft)
  for step in [1.0e-4, 1.0e-3, 1.0e-2] {
    let x = t + step * (to - t)
    last = (x, f(x))
    if last.1.0.abs() > TINY {
      break
    }
  }
  last
}
