// When the numbers of a face's pieces hang on rounding, and what is said of it.

///|
fn order_hangs(points : Array[(Double, Double, Double)]) -> Bool {
  let centres = points.mapi((i, p) => (i, @values.vec3(p.0, p.1, p.2)))
  hangs_on_rounding(centres, along_spread(centres))
}

///|
test "pieces apart along the longest axis are numbered for certain" {
  assert_true(!order_hangs([(0.0, 0.0, 0.0), (10.0, 0.0, 0.0)]))
  assert_true(
    !order_hangs([(10.0, 3.0, 0.0), (0.0, 0.0, 0.0), (5.0, 9.0, 0.0)]),
  )
}

///|
test "pieces level along the longest axis are not" {
  assert_true(
    order_hangs([(0.0, 0.0, 0.0), (10.0, 0.0, 0.0), (10.0, 4.0, 0.0)]),
  )
  assert_true(
    order_hangs([(0.0, 0.0, 0.0), (10.0, 0.0, 0.0), (10.000001, 4.0, 0.0)]),
  )
}

///|
test "nor are pieces as far apart along two axes that order them differently" {
  assert_true(order_hangs([(0.0, 10.0, 0.0), (10.0, 0.0, 0.0)]))
  assert_true(!order_hangs([(0.0, 0.0, 0.0), (10.0, 10.0, 0.0)]))
}

///|
test "a pick speaks of a piece by its whole number" {
  assert_true(speaks_of("F1:+z#1", "F1:+z#1"))
  assert_true(speaks_of("F1:+z#1|F2:side", "F1:+z#1"))
  assert_true(!speaks_of("F1:+z#12", "F1:+z#1"))
  assert_true(speaks_of("F1:+z#12|F1:+z#1", "F1:+z#1"))
  assert_true(!speaks_of("F1:+z", "F1:+z#1"))
}
