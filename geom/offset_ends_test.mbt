// The tests of `crates/cad-geom/src/offset_ends.rs`.

///|
/// A source that runs along the x axis from (0, 0) to (len, 0) and ends in a half-circle
/// hook of radius `r` turning left (centre (len, r)), with its offset `d` > r on the left:
/// the offset folds at the hook, and its tail runs back over the source without crossing
/// the rest.
priv struct Hook {
  len : Double
  r : Double
  d : Double
}

///|
fn Hook::span(self : Hook) -> Double {
  self.len + 3.141592653589793 * self.r
}

///|
/// The point of the offset at the arc length `u` of the source.
fn Hook::offset(self : Hook, u : Double) -> (Double, Double) {
  if u <= self.len {
    return (u, self.d)
  }
  let (s, c) = @det.sin_cos((u - self.len) / self.r - 1.5707963267948966)
  let x = self.len + self.r * c
  let y = self.r + self.r * s
  (x + self.d * -c, y + self.d * -s)
}

///|
/// The exact distance to the source: the straight run, then the hook's right half.
fn Hook::clearance(self : Hook, x : Double, y : Double) -> Double {
  let on = if x < 0.0 { 0.0 } else if x > self.len { self.len } else { x }
  let line = ((x - on) * (x - on) + y * y).sqrt()
  let (dx, dy) = (x - self.len, y - self.r)
  let arc = if dx >= 0.0 {
    ((dx * dx + dy * dy).sqrt() - self.r).abs()
  } else {
    let up = y - 2.0 * self.r
    let top = (dx * dx + up * up).sqrt()
    let bottom = (dx * dx + y * y).sqrt()
    if top < bottom {
      top
    } else {
      bottom
    }
  }
  if line < arc {
    line
  } else {
    arc
  }
}

///|
fn Hook::gap(self : Hook, u : Double) -> Double {
  let (x, y) = self.offset(u)
  self.clearance(x, y)
}

///|
fn Hook::nearer(self : Hook, u : Double) -> Bool {
  self.gap(u) < self.d * (1.0 - 1.0e-9) - 1.0e-12
}

///|
fn Hook::samples(self : Hook, count : Int32) -> Array[Double] {
  Array::makei(count + 1, k => self.span() * k.to_double() / count.to_double())
}

///|
test "a hook tighter than the distance is cut back where the offset stops being the distance" {
  for sizes in [(0.002, 0.5), (0.05, 0.5), (0.1, 0.4), (0.2, 0.5)] {
    let (r, d) = sizes
    let hook : Hook = { len: 20.0, r, d, }
    guard! @geom.cut_back_free_ends(hook.span(), hook.samples(400), u => {
        Some(hook.nearer(u))
      })
      is Some((lo, hi))
    assert_eq(lo, 0.0)
    // The offset (x, d) of the straight run is `d` from the hook's top end (len, 2r) at
    // x = len - 2 sqrt(r (d - r)); nearer past it.
    let expected = hook.len - 2.0 * (r * (d - r)).sqrt()
    assert_true((hi - expected).abs() < 1.0e-7)
    for k in 0..<=256 {
      let u = lo + (hi - lo) * k.to_double() / 256.0
      assert_true((hook.gap(u) - d).abs() < 1.0e-8)
    }
    assert_true(hi > 18.0)
  }
}

///|
test "a hook at the start moves the start" {
  let hook : Hook = { len: 20.0, r: 0.05, d: 0.5, }
  let span = hook.span()
  // The same offset walked from the hook end.
  guard! @geom.cut_back_free_ends(span, hook.samples(400), u => {
      Some(hook.nearer(span - u))
    })
    is Some((lo, hi))
  assert_eq(hi, span)
  let expected = span - (hook.len - 2.0 * (hook.r * (hook.d - hook.r)).sqrt())
  assert_true((lo - expected).abs() < 1.0e-7)
  assert_true(hook.gap(span - lo) - hook.d > -1.0e-9)
}

///|
test "nothing is cut when neither end is nearer" {
  // Gentler than the distance: the offset swings round it.
  let hook : Hook = { len: 20.0, r: 1.0, d: 0.5, }
  assert_true(
    @geom.cut_back_free_ends(hook.span(), hook.samples(100), u => {
      Some(hook.nearer(u))
    })
    is None,
  )
  assert_true(
    @geom.cut_back_free_ends(10.0, [0.0, 5.0, 10.0], _ => Some(false)) is None,
  )
}

///|
test "nothing is left or nothing can be judged" {
  let ends = [0.0, 5.0, 10.0]
  assert_true(@geom.cut_back_free_ends(10.0, ends, _ => Some(true)) is None)
  assert_true(@geom.cut_back_free_ends(10.0, ends, _ => None) is None)
  let past = (u : Double) => Some(u > 5.0)
  assert_true(@geom.cut_back_free_ends(10.0, [0.0], past) is None)
  assert_true(@geom.cut_back_free_ends(10.0, [], past) is None)
  // A halving that cannot be judged refuses the cut.
  assert_true(
    @geom.cut_back_free_ends(10.0, ends, u => {
      if u == 10.0 {
        Some(true)
      } else if u == 5.0 {
        Some(false)
      } else {
        None
      }
    })
    is None,
  )
  for span in [@double.not_a_number, @double.infinity, -1.0, 0.0] {
    @geom.cut_back_free_ends(span, [0.0, @double.not_a_number, span], u => {
      Some(u.is_nan() || u > 1.0)
    })
    |> ignore
  }
}

///|
test "an offset nearer to the source between its cuts is not cut" {
  let samples = Array::makei(41, k => k.to_double() / 4.0)
  assert_true(
    @geom.cut_back_free_ends(10.0, samples, u => {
      Some(u < 1.0 || (u >= 4.6 && u <= 5.4))
    })
    is None,
  )
  // A sample between the cuts that cannot be judged counts as nearer.
  assert_true(
    @geom.cut_back_free_ends(10.0, samples, u => {
      if u == 5.0 {
        None
      } else {
        Some(u < 1.0)
      }
    })
    is None,
  )
  guard! @geom.cut_back_free_ends(10.0, samples, u => Some(u < 1.0))
    is Some((lo, hi))
  assert_true(lo >= 1.0 && lo - 1.0 < 1.0e-12 && hi == 10.0)
}

///|
test "the cut falls on the kept side of the boundary" {
  guard! @geom.cut_back_free_ends(10.0, [0.0, 2.5, 5.0, 7.5, 10.0], u => {
      Some(!(u >= 1.0 && u <= 6.0))
    })
    is Some((lo, hi))
  assert_true(lo >= 1.0 && lo - 1.0 < 1.0e-12)
  assert_true(hi <= 6.0 && 6.0 - hi < 1.0e-12)
}
