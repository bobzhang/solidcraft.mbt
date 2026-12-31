// Where the planes of a stack are. Ported from `crates/engine/src/cmd/mesh_tests.rs`.

///|
fn offsets(
  from : Double,
  to : Double,
  step : Double,
  reach : (Double, Double),
  most : Int32,
) -> Array[Double] raise Refused {
  stack_offsets(from, to, step, reach, most, v => "\{mm(v)} mm")
}

///|
fn why_not(
  from : Double,
  to : Double,
  step : Double,
  reach : (Double, Double),
  most : Int32,
) -> String {
  try offsets(from, to, step, reach, most) catch {
    Refused(why) => why
  } noraise {
    _ => "made"
  }
}

///|
fn close(a : Array[Double], b : Array[Double]) -> Bool {
  a.length() == b.length() && a.zip(b).all(p => (p.0 - p.1).abs() < 1.0e-9)
}

///|
test "planes are spaced from the lower end and the upper one is always cut" {
  let wide = (-100.0, 100.0)
  let cases : Array[(Double, Double, Double, Array[Double])] = [
    (0, 10, 2, [0, 2, 4, 6, 8, 10]),
    (0, 10, 3, [0, 3, 6, 9, 10]),
    (10, 0, 3, [0, 3, 6, 9, 10]),
    // 6 is 0.005 short of the end: it moves onto it.
    (0, 6.005, 2, [0, 2, 4, 6.005]),
    (0, 6.02, 2, [0, 2, 4, 6, 6.02]),
    // A tenth of a small spacing counts.
    (0, 0.00405, 0.001, [0, 0.001, 0.002, 0.003, 0.00405]),
    (0, 0.0045, 0.001, [0, 0.001, 0.002, 0.003, 0.004, 0.0045]),
    (3, 3, 1, [3]),
    (3, 3.004, 1, [3]),
    (3, 3.00005, 0.001, [3]),
    (3, 3.0004, 0.001, [3, 3.0004]),
    (0, 0.3, 0.1, [0, 0.1, 0.2, 0.30000000000000004]),
  ]
  for one in cases {
    assert_true(close(offsets(one.0, one.1, one.2, wide, 1000), one.3))
  }
  assert_true(
    close(offsets(-50, 50, 5, (0, 12), 1000), [0.001, 5.001, 10.001, 11.999]),
  )
  assert_true(close(offsets(-50, 0, 1, (0, 12), 1000), [0.001]))
  assert_true(
    why_not(20, 30, 1, (0, 12), 1000).contains("reaches from 0 mm to 12 mm"),
  )
}

///|
test "what can't be cut is refused with the spacing that fits" {
  let why = why_not(0, 100, 0.1, (-1, 101), 200)
  assert_true(why.contains("max_sections") && why.contains("0.503 mm"))
  assert_true(offsets(0, 100, 0.503, (-1, 101), 200).length() <= 200)
  assert_true(
    why_not(0, 1.0e300, 1.0e-300, (-1.0e301, 1.0e301), 1000).contains(
      "max_sections",
    ),
  )
  assert_true(why_not(0, 1, 0, (-1, 2), 10).contains("more than 0"))
  assert_true(why_not(0, 1, -1, (-1, 2), 10).contains("more than 0"))
  assert_true(why_not(0.0 / 0.0, 1, 1, (-1, 2), 10).contains("finite"))
  assert_true(why_not(0, 1, 1.0 / 0.0, (-1, 2), 10).contains("finite"))
  assert_true(why_not(0, 1, 0.1, (0, 0.001), 10).contains("thick"))
  assert_true(why_not(0, 1, 0.5, (-1, 2), 1).contains("same value"))
  assert_true(close(offsets(0.5, 0.5, 0.5, (-1, 2), 1), [0.5]))
}

///|
test "slabs run to the next plane and never past the body" {
  let cases : Array[(Array[Double], Double, Double, Array[Double?])] = [
    ([0, 2, 4], 2, 5, [Some(2), Some(2), Some(1)]),
    ([0, 2, 4], 2, 10, [Some(2), Some(2), Some(2)]),
    ([0, 2, 4, 4.2], 2, 5, [Some(2), Some(2), Some(1), None]),
    ([0, 2, 4, 5], 2, 5, [Some(2), Some(2), Some(1), None]),
    ([0, 2, 4, 4.995], 2, 5, [Some(2), Some(2), Some(1), None]),
    ([3], 2, 5, [None]),
    ([], 2, 5, []),
    ([0, 1], 1, 1.005, [Some(1), None]),
  ]
  for one in cases {
    let got = stack_extrudes(one.0, one.1, one.2)
    assert_eq(got.length(), one.3.length())
    for i, want in one.3 {
      assert_true(
        match (got[i], want) {
          (Some(a), Some(b)) => (a - b).abs() < 1.0e-9
          (None, None) => true
          _ => false
        },
      )
    }
  }
}

///|
test "the stack keeps its rules over a grid of inputs" {
  let ends = [-40.0, -7.3, 0.0, 0.004, 2.5, 9.999, 13.0, 55.0]
  let mut checked = 0
  for from in ends {
    for to in ends {
      for step in [0.003, 0.25, 0.7, 1.0, 3.3, 20.0] {
        for reach in [(0.0, 10.0), (-5.0, 5.0), (-30.0, 2.0)] {
          let ats = offsets(from, to, step, reach, 1000) catch { _ => continue }
          let (lo, hi) = (reach.0 + 1.0e-3, reach.1 - 1.0e-3)
          let keep = (v : Double) => Double::min(Double::max(v, lo), hi)
          let (a, b) = if from <= to {
            (keep(from), keep(to))
          } else {
            (keep(to), keep(from))
          }
          let hair = Double::min(0.01, step / 10)
          let n = ats.length()
          assert_true(n > 0 && n <= 1000)
          let end = if b - a < hair { a } else { b }
          assert_true(
            (ats[0] - a).abs() < 1.0e-9 && (ats[n - 1] - end).abs() < 1.0e-9,
          )
          for i in 1..<n {
            let gap = ats[i] - ats[i - 1]
            assert_true(
              gap > 0 && gap <= step + hair + 1.0e-9 && gap >= hair - 1.0e-9,
            )
          }
          assert_true(ats.all(v => v >= lo - 1.0e-9 && v <= hi + 1.0e-9))
          let slabs = stack_extrudes(ats, step, hi)
          assert_eq(slabs.length(), n)
          for k, slab in slabs {
            match slab {
              Some(h) => {
                assert_true(h > 0 && ats[k] + h <= hi + 1.0e-9)
                if k + 1 < n {
                  assert_true(ats[k] + h >= ats[k + 1] - 1.0e-9)
                } else {
                  assert_true(h >= 0.01 - 1.0e-12)
                }
              }
              None => assert_true(k == n - 1)
            }
          }
          checked += 1
        }
      }
    }
  }
  assert_true(checked > 500)
}

///|
test "lengths in a refusal are in the design's unit" {
  assert_eq([25.4, 40.0, 0.1, 0.0015, -0.00001].map(v => in_unit(v, "in")), [
    "1 in", "1.57480315 in", "0.00393701 in", "0.00005906 in", "-0.00000039 in",
  ])
  assert_eq([25.4, 2.8216, -0.00001].map(v => in_unit(v, "mm")), [
    "25.4 mm", "2.822 mm", "0 mm",
  ])
}
