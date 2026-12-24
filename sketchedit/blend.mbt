// Blend Curve, from `blend` in `crates/engine/src/cmd/sketch_create.rs` and `hermite_bezier`
// in `crates/geom/src/blend.rs`.

///|
/// Most derivatives a blend matches at each end.
const MAX_ORDER : Int32 = 4

///|
fn binom(n : Int32, k : Int32) -> Double {
  let mut out = 1.0
  for i in 0..<k {
    out = out * (n - i).to_double() / (i + 1).to_double()
  }
  out
}

///|
fn odd_sign(i : Int32) -> Double {
  if i % 2 == 0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// The control points of the curve from `p0` to `p1` with the derivatives `d0` and `d1`, first
/// order first, at its ends. None when a number is not finite.
fn hermite_bezier(
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  d0 : Array[@values.Vec2],
  d1 : Array[@values.Vec2],
) -> Array[@values.Vec2]? {
  let k = d0.length()
  let n = 2 * k + 1
  let c = Array::make(n + 1, @values.vec2(0.0, 0.0))
  c[0] = p0
  c[n] = p1
  let falling = (j : Int32) => {
    let mut out = 1.0
    for i in 0..<j {
      out = out * (n - i).to_double()
    }
    1.0 / out
  }
  for j in 1..<=k {
    let mut value = d0[j - 1].scale(falling(j))
    for i in 0..<j {
      value = value + c[i].scale(odd_sign(j - i) * binom(j, i))
    }
    c[j] = value
  }
  for j in 1..<=k {
    let mut value = d1[j - 1].scale(falling(j) * odd_sign(j + 1))
    for i in 0..<j {
      value = value + c[n - i].scale(odd_sign(j + i) * binom(j, i))
    }
    c[n - j] = value
  }
  if c.all(p => p.x - p.x == 0.0 && p.y - p.y == 0.0) {
    Some(c)
  } else {
    None
  }
}

///|
/// The derivatives of the curve `ci` at its end `p`, up to `order`, read out of the curve
/// (`leaving`) or into it.
fn joint_derivatives(
  sk : @sketch.Sketch,
  ci : Int32,
  p : Int32,
  order : Int32,
  leaving : Bool,
) -> Array[@values.Vec2] raise Refused {
  let id = curve_id(sk, ci)
  guard sk.curves[ci].kind.ends() is Some((start, end)) else {
    raise Refused("`\{id}` has no end points")
  }
  let at_end = end == p
  if !at_end && start != p {
    raise Refused("that is not an end point of `\{id}`")
  }
  let pieces = sk.exact_pieces(ci)
  if pieces.is_empty() {
    raise Refused("`\{id}` has no exact geometry")
  }
  let seg = if at_end { pieces[pieces.length() - 1] } else { pieces[0] }
  guard @profile.Seg2Geom::derivatives(
      seg,
      if at_end {
        1.0
      } else {
        0.0
      },
      order,
    )
    is Some(d) else {
    raise Refused(
      "`\{id}` has no finite derivatives up to order \{order} there",
    )
  }
  // Reading the piece against its direction turns the odd derivatives round.
  if at_end != leaving {
    for i in 0..<d.length() {
      if i % 2 == 0 {
        d[i] = d[i].scale(-1.0)
      }
    }
  }
  if d.is_empty() || !(d[0].len() > 0.0) {
    raise Refused("`\{id}` has no tangent there")
  }
  d
}

///|
/// The curve that ends at point `p`, an ordinary one before a construction one.
fn ending_at(sk : @sketch.Sketch, p : Int32) -> Int32? {
  for construction in [false, true] {
    for i, c in sk.curves {
      if c.construction == construction &&
        c.kind.ends() is Some((a, b)) &&
        (a == p || b == p) {
        return Some(i)
      }
    }
  }
  None
}

///|
/// Join the curve ends `a` and `b` smoothly: with `order` 1 a cubic held tangent to both, above
/// it one curve that has the first `order` derivatives of both. The id of the new curve.
pub fn blend(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
  order~ : Int32 = 1,
) -> String raise Refused {
  if order < 1 || order > MAX_ORDER {
    raise Refused("a blend is smooth to an order from 1 to \{MAX_ORDER}")
  }
  guard ending_at(sk, a) is Some(ca) else {
    raise Refused("no curve ends at `a`")
  }
  guard ending_at(sk, b) is Some(cb) else {
    raise Refused("no curve ends at `b`")
  }
  let (qa, qb) = (at_point(sk, a), at_point(sk, b))
  let l = qa.dist(qb)
  if l < 1.0e-9 {
    raise Refused("the ends must differ")
  }
  let first_new = sk.points.length()
  let da = joint_derivatives(sk, ca, a, order, true)
  let db = joint_derivatives(sk, cb, b, order, false)
  let (points, degree) = if order == 1 {
    let ta = da[0].scale(1.0 / da[0].len())
    let tb = db[0].scale(-1.0 / db[0].len())
    let c1 = new_point(sk, qa + ta.scale(l / 3.0))
    let c2 = new_point(sk, qb + tb.scale(l / 3.0))
    ([a, c1, c2, b], 3)
  } else {
    guard hermite_bezier(qa, qb, da, db) is Some(controls) else {
      raise Refused("the blend curve could not be built between these ends")
    }
    let points = [a]
    for i in 1..<(controls.length() - 1) {
      points.push(new_point(sk, controls[i]))
    }
    points.push(b)
    (points, 2 * order + 1)
  }
  let made = asked(() => {
    sk.add_curve(@sketch.CurveKind::spline(points, control=true, degree~))
  })
  if order == 1 {
    put_c(sk, Tangent(a=ca, b=made))
    put_c(sk, Tangent(a=cb, b=made))
  }
  solve_new_only(sk, first_new)
  curve_id(sk, made)
}

///|
/// Solve with only the points from `first_new` on free, so that the drawing stays where it is
/// when what is new can do it alone.
fn solve_new_only(sk : @sketch.Sketch, first_new : Int32) -> Unit {
  let trial = sk.copy()
  for i in 0..<first_new {
    trial.points[i].fixed = true
  }
  guard trial.solve().ok() else { return }
  for i in first_new..<sk.points.length() {
    sk.points[i].pos = trial.points[i].pos
  }
  for i in 0..<sk.curves.length() {
    if sk.curves[i].kind is Circle(c~, ..) &&
      trial.curves[i].kind is Circle(r~, ..) {
      sk.curves[i].kind = Circle(c~, r~)
    }
  }
}
