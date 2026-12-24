// The search for a plain offset's crossings by its sweep over boxes, against the full
// scan it replaced (kept here), on random and hostile samples and on both budgets. The
// tests of `crates/sketch/src/freeform_offset/trim_crossings_tests.rs`, but for the
// ignored bench.

///|
/// The original's pseudo-random numbers.
priv struct XorShift {
  mut state : UInt64
}

///|
fn XorShift::next(self : XorShift) -> UInt64 {
  self.state = self.state ^ (self.state << 13)
  self.state = self.state ^ (self.state >> 7)
  self.state = self.state ^ (self.state << 17)
  self.state
}

///|
fn XorShift::unit(self : XorShift) -> Double {
  (self.next() >> 11).to_double() / 9007199254740992.0
}

///|
fn XorShift::below(self : XorShift, n : Int32) -> Int32 {
  (self.next() % n.to_int64().reinterpret_as_uint64()).to_int()
}

///|
/// `crossings` as it was: every pair of boxes is looked at. `tested` counts them.
fn old_crossings(
  raw : PlainOffset,
  us : Array[Double],
  pts : Array[@values.Vec2],
  tested : Ref[Int32],
) -> Array[Crossing] raise SketchError {
  let segments = pts.length() - 1
  let chunks = (segments + 7) / 8
  let boxes = Array::makei(chunks, c => {
    let to = c * 8 + 9
    Corners::around(
      pts[c * 8:if to < pts.length() { to } else { pts.length() }],
    )
  })
  let found = []
  for a in 0..<chunks {
    for b in a..<chunks {
      tested.val += 1
      if tested.val > MAX_PAIR_WORK {
        raise Invalid("offset crossing search work limit exceeded")
      }
      let (p, q) = (boxes[a], boxes[b])
      if p.hi.x < q.lo.x ||
        q.hi.x < p.lo.x ||
        p.hi.y < q.lo.y ||
        q.hi.y < p.lo.y {
        continue
      }
      raw.search_chunks(us, pts, a, b, found)
    }
  }
  raw.search_corners(found)
  found
}

///|
/// The crossings bit for bit, or the error.
fn crossing_bits(
  f : () -> Array[Crossing] raise SketchError,
) -> Result[Array[Array[UInt64]], String] {
  let found = f() catch { error => return Err(error.text()) }
  Ok(
    found.map(c => {
      [c.u, c.w, c.at.x, c.at.y].map(x => x.reinterpret_as_uint64())
    }),
  )
}

///|
/// Both ways on the same samples, which must agree to the bit: the outcome, and the box
/// tests of the old and the new way.
fn parity(
  raw : PlainOffset,
  us : Array[Double],
  pts : Array[@values.Vec2],
) -> (Result[Array[Array[UInt64]], String], Int32, Int32) raise {
  let (before, after) = (Ref(0), Ref(0))
  let old = crossing_bits(() => old_crossings(raw, us, pts, before))
  let new = crossing_bits(() => raw.crossings(us, pts, tested=after))
  assert_true(old == new)
  (old, before.val, after.val)
}

///|
fn spline_raw(
  coords : Array[(Double, Double)],
  periodic : Bool,
  distance : Double,
) -> PlainOffset raise {
  let (sk, source) = one_spline(coords, periodic~)
  PlainOffset::of_chain(sk, [(source, true)], distance)
}

///|
fn gentle_raw() -> PlainOffset raise {
  spline_raw([(0.0, 0.0), (10.0, 5.0), (20.0, -5.0), (30.0, 0.0)], false, 1.0)
}

///|
/// `n` even parameters over the whole offset.
fn linspace(raw : PlainOffset, n : Int32) -> Array[Double] {
  Array::makei(n, i => raw.span() * i.to_double() / (n - 1).to_double())
}

///|
/// A wavy open spline that runs along x, like a long outline.
fn long_wave(count : Int32, seed : UInt64) -> Array[(Double, Double)] {
  let rng : XorShift = { state: seed, }
  Array::makei(count, i => {
    (i.to_double() * 10.0, rng.below(200).to_double() / 100.0)
  })
}

///|
fn scattered(
  rng : XorShift,
  count : Int32,
  side : Int32,
) -> Array[(Double, Double)] {
  Array::makei(count, _ => {
    let x = rng.below(side).to_double() / 10.0
    (x, rng.below(side).to_double() / 10.0)
  })
}

///|
test "sweep matches the full scan on random offsets" {
  let rng : XorShift = { state: 0x9E3779B97F4A7C15UL, }
  for case in 0..<40 {
    let coords = scattered(rng, 4 + rng.below(12), 400)
    let distance = [0.5, 3.0, 9.0, -4.0, -12.0][case % 5]
    let raw = spline_raw(coords, case % 3 == 0, distance) catch {
      _ => continue
    }
    let us = raw.samples()
    parity(raw, us, raw.points(us)) |> ignore
    for n in [9, 64, 1000, 3001] {
      let us = linspace(raw, n)
      parity(raw, us, raw.points(us)) |> ignore
    }
  }
}

///|
/// Boxes that touch exactly, repeated points, segments without length, collinear runs.
test "sweep matches the full scan on touching and degenerate samples" {
  let raw = gentle_raw()
  let rng : XorShift = { state: 0x2545F4914F6CDD1DUL, }
  for case in 0..<300 {
    let n = 2 + rng.below(120)
    let side = 1 + rng.below(8)
    let us = linspace(raw, n)
    let pts = Array::makei(n, _ => {
      let x = rng.below(side).to_double()
      v(x, rng.below(side).to_double())
    })
    parity(raw, us, pts) |> ignore
    let stairs = Array::makei(n, i => {
      v((i / 8 * 8 + case % 3).to_double(), (i % 8).to_double())
    })
    parity(raw, us, stairs) |> ignore
  }
}

///|
test "non finite and huge samples fall back to the full scan" {
  let raw = gentle_raw()
  let rng : XorShift = { state: 0xD1B54A32D192ED03UL, }
  let specials = [
    @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e300, -1.0e300,
    @double.max_value, @double.min_positive, -0.0,
  ]
  for _ in 0..<300 {
    let n = 2 + rng.below(90)
    let us = linspace(raw, n)
    let pts = Array::makei(n, _ => {
      let x = rng.below(6).to_double()
      v(x, rng.below(6).to_double())
    })
    for _ in 0..<(1 + rng.below(3)) {
      let at = rng.below(n)
      let x = specials[rng.below(8)]
      let y = specials[rng.below(8)]
      pts[at] = if rng.below(2) == 0 {
        v(x, pts[at].y)
      } else {
        v(pts[at].x, y)
      }
    }
    parity(raw, us, pts) |> ignore
  }
}

///|
/// Boxes along a straight line, apart in x: only the limit can fail. 2827 boxes make
/// 3 997 378 pairs, 2828 make 4 000 206.
test "the work limit fails at the same box count" {
  let raw = gentle_raw()
  for
    case in [
      (2826, false),
      (2827, false),
      (2828, true),
      (2829, true),
      (4096, true),
    ] {
    let (boxes, fails) = case
    let n = boxes * 8 + 1
    let pts = Array::makei(n, i => v(i.to_double() * 10.0, 0.0))
    let (outcome, _, _) = parity(raw, linspace(raw, n), pts)
    assert_eq(outcome is Err(_), fails)
  }
}

///|
/// The corners of the star polygon {n/k} of radius 100, in drawing order and closed. The
/// closed spline through them winds round the circle `k` times, every two windings
/// crossing twice a span, all along its length.
fn star(n : Int32, k : Int32) -> Array[(Double, Double)] {
  Array::makei(n + 1, i => {
    let a = @values.TAU * (i % n * k % n).to_double() / n.to_double()
    (100.0 * @det.cos(a), 100.0 * @det.sin(a))
  })
}

///|
/// Which budget is hit first, the crossings' or the pairs', depends on where the pairs
/// that cross lie in the scan's order, and must not change.
test "the crossing and work budgets keep their precedence" {
  let rng : XorShift = { state: 0x0123456789ABCDEFUL, }
  // Whether the source must make an offset, last.
  let sources = Array::makei(30, case => {
    let coords = scattered(rng, 30, 600)
    let periodic = case % 2 == 0
    if periodic {
      coords.push(coords[0])
    }
    (coords, periodic, [6.0, -6.0, 15.0, -15.0][case % 4], false)
  })
  sources.push((star(149, 9), true, 1.0, true))
  sources.push((star(211, 15), true, -1.0, true))
  let mut fine = 0
  let mut crossed = 0
  let mut pairs = 0
  let mut crossed_past_pairs = 0
  for source in sources {
    let (coords, periodic, distance, required) = source
    let raw = spline_raw(coords, periodic, distance) catch {
      error => {
        if required {
          raise error
        }
        continue
      }
    }
    for boxes in [200, 1000, 2000, 2827, 2828, 3000, 4096] {
      let us = linspace(raw, boxes * 8 + 1)
      match parity(raw, us, raw.points(us)).0 {
        Ok(_) => fine += 1
        Err(error) =>
          if error.contains("too many times") {
            crossed += 1
            if boxes * (boxes + 1) / 2 > MAX_PAIR_WORK {
              crossed_past_pairs += 1
            }
          } else {
            pairs += 1
          }
      }
    }
  }
  assert_true(fine > 0 && crossed > 0 && pairs > 0 && crossed_past_pairs > 0)
}

///|
/// A tightly wound offset, every box on every other: within the budget the sweep tests
/// each pair, past it it tests no more than the budget allows.
test "boxes that all overlap past the budget fail as before" {
  let raw = gentle_raw()
  for case in [(2827, false), (5120, true)] {
    let (boxes, fails) = case
    let n = boxes * 8 + 1
    let pts = Array::makei(n, i => v((i % 2).to_double() * 10.0, 0.0))
    let (outcome, old, new) = parity(raw, linspace(raw, n), pts)
    assert_eq(outcome is Err(error) && error.contains("work limit"), fails)
    assert_true(new <= MAX_PAIR_WORK && new <= old)
  }
}

///|
test "the sweep tests far fewer box pairs on a long outline" {
  let raw = spline_raw(long_wave(60, 7UL), false, 2.0)
  let us = linspace(raw, 2000 * 8 + 1)
  let (outcome, old, new) = parity(raw, us, raw.points(us))
  assert_true(outcome is Ok(_))
  assert_eq(old, 2000 * 2001 / 2)
  assert_true(new * 20 < old)
}
