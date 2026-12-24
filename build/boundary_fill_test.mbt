// Boundary fills. Ported from the `boundary_fill_…` tests of `crates/engine/src/tests.rs` and
// `boundary_fill_classifies_cells_on_exact_surfaces` of `crates/doc/src/tests.rs`.

///|
/// The bodies' volumes, in order, after a fill with these fields.
fn filled(first : Array[String], rest : String) -> @build.Model raise {
  opened(
    [
      ..first,
      step_of(
        first.length() + 1,
        "boundary_fill",
        "\{rest},\"body_names\":[\"Fill\"]",
      ),
    ],
  )
}

///|
fn fill_volumes(first : Array[String], rest : String) -> Array[Double] raise {
  let model = filled(first, rest)
  made(model, first.length())
  model.own_bodies().map(volume)
}

///|
fn same_volumes(got : Array[Double], want : Array[Double]) -> Unit raise {
  assert_eq(got.length(), want.length())
  for i, v in got {
    near(v, want[i])
  }
}

///|
fn two_blocks() -> Array[String] {
  [boxed(1, "A", "0,0,0", "20 20 20"), boxed(2, "B", "10,0,0", "20 20 20")]
}

///|
test "a fill is the lens two boxes share, or one less the other" {
  same_volumes(
    fill_volumes(
      two_blocks(),
      "\"tools\":[\"A\",\"B\"],\"cells\":[[15,10,10]],\"remove_tools\":true",
    ),
    [4000.0],
  )
  same_volumes(
    fill_volumes(
      two_blocks(),
      "\"tools\":[\"A\",\"B\"],\"cells\":[[5,10,10],[25,10,10]],\"remove_tools\":true",
    ),
    [4000.0, 4000.0],
  )
}

///|
/// A cup: a post of radius 10 and height 40, bored to radius 6 from 10 up.
fn cup() -> Array[String] {
  [
    step_of(
      1, "cylinder", "\"base\":[\"0\",\"0\",\"0\"],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"40\",\"operation\":\"new_body\",\"body_names\":[\"Cup\"]",
    ),
    step_of(
      2, "cylinder", "\"base\":[\"0\",\"0\",\"10\"],\"axis\":[0,0,1],\"radius\":\"6\",\"height\":\"30\",\"operation\":\"cut\"",
    ),
  ]
}

///|
fn level_plane(name : String, level : Int32) -> String {
  "{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"\{name}\"},\"distance\":\"\{level}\"}"
}

///|
test "a plane across an open cup closes its bore" {
  let left = (100.0 * 40.0 - 36.0 * 30.0) * pi
  for level in [30, 25] {
    same_volumes(
      fill_volumes(
        cup(),
        "\"tools\":[\"Cup\"],\"planes\":[\{level_plane("XY", level)}],\"cells\":[[0,0,20]]",
      ),
      [left, 36.0 * (level.to_double() - 10.0) * pi],
    )
  }
}

///|
test "a fill takes the half of a box on one side of a plane" {
  let block = [boxed(1, "A", "0,0,0", "20 20 20")]
  let mid = level_plane("YZ", 10)
  same_volumes(
    fill_volumes(
      block,
      "\"tools\":[\"A\"],\"planes\":[\{mid}],\"cells\":[[15,10,10]]",
    ),
    [8000.0, 4000.0],
  )
  same_volumes(
    fill_volumes(
      block,
      "\"tools\":[\"A\"],\"planes\":[\{mid}],\"cells\":[[5,10,10],[15,10,10]],\"remove_tools\":true",
    ),
    [4000.0, 4000.0],
  )
}

///|
test "a cylinder on its own is a cell, but not at a point on its wall" {
  let post = [
    step_of(
      1, "cylinder", "\"base\":[\"0\",\"0\",\"0\"],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"A\"]",
    ),
  ]
  same_volumes(
    fill_volumes(
      post, "\"tools\":[\"A\"],\"cells\":[[0,0,5]],\"remove_tools\":true",
    ),
    [250.0 * pi],
  )
  let model = filled(
    post, "\"tools\":[\"A\"],\"cells\":[[3,4,5]],\"remove_tools\":true",
  )
  assert_true(
    reason(model, 1).contains(
      "Boundary Fill cell points must be away from tool boundaries",
    ),
  )
  assert_eq(model.own_bodies().length(), 1)
}

///|
test "fills that close nothing are refused with the reason" {
  let cap = level_plane("XY", 30)
  for
    case in [
      ("\"tools\":[\"Cup\"],\"cells\":[[0,0,20]]", "is outside every tool"),
      (
        "\"tools\":[\"Cup\"],\"planes\":[\{level_plane("XY", 5)}],\"cells\":[[0,0,20]]",
        "leave open",
      ),
      (
        "\"tools\":[\"Cup\"],\"planes\":[\{cap}],\"cells\":[[0,0,30]]",
        "away from tool planes",
      ),
      (
        "\"tools\":[],\"cells\":[[0,0,30]]", "Boundary Fill needs 1…64 tool bodies and 1…1000 cells",
      ),
      (
        "\"tools\":[\"Cup\"],\"cells\":[]", "Boundary Fill needs 1…64 tool bodies and 1…1000 cells",
      ),
      ("\"tools\":[\"Bowl\"],\"cells\":[[0,0,20]]", "nknown body `Bowl`"),
    ] {
    let model = filled(cup(), case.0)
    let text = reason(model, 2)
    assert_true(text.contains(case.1), msg="\{case.0}: \{text}")
    assert_eq(model.own_bodies().length(), 1)
  }
}
