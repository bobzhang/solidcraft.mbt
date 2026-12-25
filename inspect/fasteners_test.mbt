// Ported from crates/engine/tests/unit/cmd/fastener_rationalize_tests.rs. The screws are plain
// rods: only their records and places matter.

///|
/// Six screws of 20 mm through a plate and one of 16 mm in what `block` makes, a hole at 105, 15
/// that starts at height 10.
fn with_screws(block : Array[String]) -> @build.Model raise {
  let hole = (id : Int32, x : Int32) => {
    "{\"id\":\{id},\"name\":\"H\{id}\",\"type\":\"cylinder\",\"base\":[\{x},15,0],\"axis\":[0,0,1],\"radius\":\"3.2\",\"height\":\"10\",\"operation\":\"cut\",\"participants\":[\"Body1\"]}"
  }
  let steps = [
    "{\"id\":1,\"name\":\"Plate\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"95\",\"width\":\"30\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
  ]
  for i in 0..<6 {
    steps.push(hole(2 + i, 10 + 15 * i))
  }
  steps.append(block)
  let rod = (id : Int32, component : Int32, length : Int32) => {
    "{\"id\":\{id},\"name\":\"Rod\{id}\",\"component\":\{component},\"type\":\"cylinder\",\"base\":[0,0,-\{length}],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"\{length}\",\"operation\":\"new_body\",\"body_names\":[\"Rod\{id}\"]}"
  }
  steps.push(rod(40, 21, 20))
  steps.push(rod(41, 22, 16))
  let at = Array::makei(6, i => {
    placed(30 + i, 21, 0, "\{10 + 15 * i},15,10", "")
  })
  at.push(placed(36, 22, 0, "105,15,10", ""))
  assembled(
    [(21, 0, ""), (22, 0, "")],
    at,
    steps,
    more=",\"parts\":{\"21\":{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":20},\"22\":{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":16}}",
  )
}

///|
/// A block of this height under the short screw, with a hole of this radius and depth.
fn hole_under(height : Int32, radius : String, depth : Int32) -> Array[String] {
  [
    "{\"id\":10,\"name\":\"Block\",\"type\":\"box\",\"corner\":[96,0,\{10 - height}],\"length\":\"18\",\"width\":\"30\",\"height\":\"\{height}\",\"operation\":\"new_body\",\"body_names\":[\"Body2\"]}",
    "{\"id\":11,\"name\":\"Hole\",\"type\":\"cylinder\",\"base\":[105,15,\{10 - depth}],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{depth}\",\"operation\":\"cut\",\"participants\":[\"Body2\"]}",
  ]
}

///|
/// The kinds, and whether each fold found is safe.
fn folds_of(
  model : @build.Model,
) -> (Array[(Double, Int32)], Array[Bool]) raise {
  let found = @inspect.fasteners(model)
  (
    found.kinds.map(k => (k.length, k.occurrences.length())),
    found.folds.map(f => f.safe),
  )
}

///|
test "a design without standard parts has no kinds of them" {
  let found = @inspect.fasteners(assembled([], [], []))
  assert_true(found.kinds.is_empty() && found.folds.is_empty())
}

///|
test "a rare length folds into the common one through a hole" {
  let model = with_screws(hole_under(10, "3.2", 10))
  let found = @inspect.fasteners(model)
  assert_eq(found.kinds.map(k => (k.length, k.occurrences.length())), [
    (16.0, 1),
    (20.0, 6),
  ])
  guard found.folds is [fold] else { fail("not one fold") }
  assert_eq((fold.longer, fold.safe), (4.0, true))
  assert_eq(fold.from.occurrences, [36])
  assert_true(@inspect.fasteners(model, most=3.0).folds.is_empty())
  assert_true(@inspect.fasteners(model, rare=0).folds.is_empty())
  for wrong in [(-1, 5.0), (2, 2000.0)] {
    let made = Some(@inspect.fasteners(model, rare=wrong.0, most=wrong.1)) catch {
      _ => None
    }
    assert_true(made is None)
  }
}

///|
test "the floor of a blind hole stops the longer screw" {
  assert_eq(folds_of(with_screws(hole_under(30, "3.2", 18))).1, [])
  assert_eq(folds_of(with_screws(hole_under(30, "3.2", 25))).1, [true])
  // Narrower than the screw it is tapped: two pitches of 1 mm stay free.
  assert_eq(folds_of(with_screws(hole_under(30, "2.5", 21))).1, [])
  assert_eq(folds_of(with_screws(hole_under(30, "2.5", 22))).1, [true])
}

///|
test "what a longer screw reaches inside a tapped bore is no matter" {
  assert_eq(folds_of(with_screws(hole_under(20, "2.5", 20))).1, [true])
  assert_eq(folds_of(with_screws(hole_under(18, "2.5", 18))).1, [true])
}

///|
test "a screw in no hole is looked at only ahead" {
  assert_eq(folds_of(with_screws([])).1, [false])
}
