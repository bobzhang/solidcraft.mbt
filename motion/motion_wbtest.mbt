///|
fn key_of(points : Array[(Double, Double)], easings : Array[Easing]) -> Key {
  { joint: 1, index: 0, points, exprs: [], easings, curves: [], }
}

///|
test "keys go from point to point and hold past their ends" {
  let k = key_of([(0.0, 0.0), (10.0, 1.0), (20.0, -1.0)], [])
  debug_inspect(
    [-5.0, 5.0, 15.0, 99.0].map(step => k.value_at(step)),
    content=(
      #|[Some(0), Some(0.5), Some(0), Some(-1)]
    ),
  )
  assert_true(key_of([], []).value_at(1.0) is None)
}

///|
test "easings" {
  let k = key_of([(0.0, 0.0), (10.0, 100.0), (20.0, 0.0)], [EaseIn, Step])
  debug_inspect(
    [5.0, 10.0, 15.0, 20.0].map(step => k.value_at(step)),
    content=(
      #|[Some(25), Some(100), Some(100), Some(0)]
    ),
  )
}

///|
test "the configuration and the parameters at a step" {
  let study : Study = {
    id: 2,
    name: "Modes",
    steps: 20,
    keys: [],
    configs: [(0, "Closed"), (10, "Open")],
    params: [
      (0, "gap", "base * 1"),
      (5, "gap", "base * 2"),
      (15, "angle", "45 deg"),
    ],
  }
  debug_inspect(
    [0.0, 9.5, 10.0, 20.0].map(step => {
      (study.config_at(step), study.params_at(step))
    }),
    content=(
      #|[
      #|  (Some("Closed"), [("gap", "base * 1")]),
      #|  (Some("Closed"), [("gap", "base * 2")]),
      #|  (Some("Open"), [("gap", "base * 2")]),
      #|  (Some("Open"), [("angle", "45 deg"), ("gap", "base * 2")]),
      #|]
    ),
  )
}
