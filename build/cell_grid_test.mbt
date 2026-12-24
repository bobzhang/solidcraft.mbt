// Cell grids in designs. Ported from `crates/engine/tests/unit/cmd/cell_grid_tests.rs`, as the
// features its commands save.

///|
/// A sketch at the height `z` of rectangles `[x0, y0, x1, y1]`.
fn rectangles(
  id : Int32,
  z : String,
  boxes : Array[(Double, Double, Double, Double)],
) -> String {
  let points = []
  let curves = []
  for k, b in boxes {
    for i, p in [(b.0, b.1), (b.2, b.1), (b.2, b.3), (b.0, b.3)] {
      points.push("{\"id\":\"p\{4 * k + i}\",\"pos\":[\{p.0},\{p.1}]}")
      curves.push(side("s\{4 * k + i}", 4 * k + i, 4 * k + (i + 1) % 4))
    }
  }
  "{\"id\":\{id},\"name\":\"Sk\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,\{z}],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
/// A 62 x 62 x 3 plate with the same square sketched on its bottom face.
fn square_plate() -> Array[String] {
  [boxed(1, "Plate", "0,0,0", "62 62 3"), rectangles(2, "0", [(0, 0, 62, 62)])]
}

///|
let whole_plate : Double = 62.0 * 62.0 * 3.0

///|
/// Those of the fields that `rest` does not give, then `rest`.
fn with_rest(fields : Array[(String, String)], rest : String) -> String {
  let mut out = rest
  for f in fields {
    if !rest.contains("\"\{f.0}\":") {
      out = "\"\{f.0}\":\"\{f.1}\"," + out
    }
  }
  out
}

///|
/// The plate with cells of 10 on a pitch of 12 from (6, 6).
fn cells_cut(rest : String, shape~ : String = "square") -> @build.Model raise {
  opened(
    [
      ..square_plate(),
      step_of(
        3,
        "cell_grid",
        "\"sketch\":2,\"profiles\":{\"type\":\"drawn_material\"},\"shape\":\"\{shape}\",\"anchor\":[\"6\",\"6\",\"0\"]," +
        with_rest([("size", "10"), ("web", "2")], rest),
      ),
    ],
  )
}

///|
/// What those cells take from the plate.
fn cells_take(rest : String, shape? : String) -> Double raise {
  let model = cells_cut(rest, shape?)
  made(model, 2)
  whole_plate - volume(body(model, "Plate"))
}

///|
/// Within the original tests' own 1e-6.
fn as_much(got : Double, want : Double) -> Unit raise {
  assert_true((got - want).abs() < 1.0e-6, msg="\{got} is not \{want}")
}

///|
test "square cells take exactly their volume, to a depth or through" {
  let whole = "\"clip\":\"whole\","
  as_much(cells_take(whole + "\"depth\":\"1.5\""), 25.0 * 100.0 * 1.5)
  for
    rest in [
      "\"through_all\":true", "\"depth\":\"10\"", "\"through_all\":true,\"direction\":\"symmetric\"",
      "\"through_all\":true,\"targets\":[\"*\"]", "\"through_all\":true,\"margin\":\"0.5\"",
    ] {
    as_much(cells_take(whole + rest), 25.0 * 100.0 * 3.0)
  }
  for margin in [("1.5", 16.0), ("3.5", 9.0)] {
    as_much(
      cells_take(whole + "\"through_all\":true,\"margin\":\"\{margin.0}\""),
      margin.1 * 100.0 * 3.0,
    )
  }
}

///|
test "cells turned 45 degrees make diamonds, clipped as asked" {
  let took = (clip : String) => {
    let model = opened(
      [
        ..square_plate(),
        step_of(
          3,
          "cell_grid",
          "\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"shape\":\"square\",\"size\":\"10\",\"web\":\"2\",\"anchor\":[\"31\",\"31\",\"0\"],\"angle\":\"45 deg\",\"through_all\":true,\"clip\":\"\{clip}\"",
        ),
      ],
    )
    made(model, 2)
    whole_plate - volume(body(model, "Plate"))
  }
  let whole = took("whole")
  as_much(whole, 13.0 * 100.0 * 3.0)
  assert_true(took("snap") > whole + 1.0)
  assert_true(took("free") > whole + 1.0)
}

///|
test "a grid that meets nothing changes nothing and says so" {
  let model = cells_cut(
    "\"clip\":\"whole\",\"depth\":\"2\",\"direction\":\"negative\"",
  )
  made(model, 2)
  as_much(volume(body(model, "Plate")), whole_plate)
  assert_true(
    model.features()[2].notes.any(n => {
      n.contains("removes no material") &&
      n.contains("the direction and the depth")
    }),
  )
}

///|
test "raised cells add what a cut of them takes" {
  for case in [("square", "whole"), ("hexagon", "snap"), ("triangle", "free")] {
    let (shape, clip) = case
    let cut = cells_take("\"clip\":\"\{clip}\",\"depth\":\"1.5\"", shape~)
    let raised = -cells_take(
      "\"clip\":\"\{clip}\",\"depth\":\"1.5\",\"mode\":\"raised\",\"direction\":\"negative\"",
      shape~,
    )
    assert_true(cut > 1.0 && (cut - raised).abs() < 1.0e-6 * cut)
  }
  // Half of them stands in the plate.
  as_much(
    cells_take(
      "\"clip\":\"whole\",\"depth\":\"2\",\"mode\":\"raised\",\"direction\":\"symmetric\"",
    ),
    -25.0 * 100.0,
  )
}

///|
test "raised cells over two plates join the one each meets, and both where one bridges them" {
  let over = (a : Int32, b : Int32) => {
    opened([
      boxed(1, "A", "0,0,0", "\{a} 62 3"),
      boxed(2, "B", "\{b},0,0", "\{62 - b} 62 3"),
      rectangles(3, "0", [(0, 0, 62, 62)]),
      step_of(
        4, "cell_grid", "\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"shape\":\"square\",\"size\":\"10\",\"web\":\"2\",\"anchor\":[\"6\",\"6\",\"0\"],\"clip\":\"whole\",\"mode\":\"raised\",\"depth\":\"1.5\",\"direction\":\"negative\",\"targets\":[\"A\",\"B\"]",
      ),
    ])
  }
  let apart = over(30, 40)
  made(apart, 3)
  as_much(volume(body(apart, "A")), 30.0 * 62.0 * 3.0 + 15.0 * 150.0)
  as_much(volume(body(apart, "B")), 22.0 * 62.0 * 3.0 + 10.0 * 150.0)
  let bridged = over(30, 32)
  made(bridged, 3)
  assert_eq(bridged.own_bodies().length(), 1)
  as_much(volume(bridged.own_bodies()[0]), 60.0 * 62.0 * 3.0 + 25.0 * 150.0)
}

///|
test "grids that cannot be are refused with the reason" {
  let said = (rest : String) => reason(cells_cut(rest), 2)
  for
    case in [
      ("\"depth\":\"0\"", "the depth of a cell grid must be more than 0"),
      ("\"clip\":\"snap\"", "a cell grid needs a `depth` or `through_all`"),
      ("\"depth\":\"1\",\"web\":\"0\"", "the web must be from"),
      (
        "\"through_all\":true,\"mode\":\"raised\"", "give `depth`, not `through_all`",
      ),
      (
        "\"through_all\":true,\"margin\":\"1\",\"clip\":\"snap\"", "a margin needs `clip: whole`",
      ),
      (
        "\"through_all\":true,\"snap_inset\":\"1.5\"", "the snap inset is a whole number of lattice lines",
      ),
      (
        "\"through_all\":true,\"snap_inset\":\"1\",\"clip\":\"free\"", "a snap inset needs `clip: snap`",
      ),
      (
        "\"through_all\":true,\"size\":\"0.5\",\"web\":\"0.1\"", "cells, more than the 1000 a cell grid cuts",
      ),
      ("\"depth\":\"1\",\"size\":\"100\"", "no cell fits inside the profiles"),
    ] {
    let text = said(case.0)
    assert_true(text.to_lower().contains(case.1), msg="\{case.0}: \{text}")
  }
}

///|
/// An L with a round end, 42.53 mm2, as the cell of a grid on a 100 x 100 x 3 plate.
fn sketched_cells(rest : String) -> Double raise {
  let cell = drawn(
    3,
    "XY",
    [(0, 0), (8, 0), (8, 3), (3, 3), (3, 8), (0, 8), (1.5, 8)],
    [
      side("a", 0, 1),
      side("b", 1, 2),
      side("c", 2, 3),
      side("d", 3, 4),
      "{\"id\":\"e\",\"type\":\"arc\",\"c\":6,\"a\":4,\"b\":5,\"construction\":false}",
      side("f", 5, 0),
    ],
  )
  let model = opened([
    boxed(1, "Plate", "0,0,0", "100 100 3"),
    rectangles(2, "0", [(0, 0, 100, 100)]),
    cell,
    step_of(
      4,
      "cell_grid",
      "\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"cell_sketch\":3,\"web\":\"2\",\"anchor\":[\"3\",\"4\",\"0\"],\"clip\":\"whole\",\"depth\":\"1.5\",\{rest}",
    ),
  ])
  made(model, 3)
  let area = 39.0 + 9.0 * 3.141592653589793 / 8.0
  (30000.0 - volume(body(model, "Plate"))) / (area * 1.5)
}

///|
test "sketched cells are staggered, turned, mirrored and placed by their origin" {
  let staggered = "\"pitch_x\":\"20\",\"pitch_y\":\"20\",\"stagger\":\"0.5\""
  let plain = "\"pitch_x\":\"30\",\"pitch_y\":\"30\""
  for
    case in [
      (staggered, 25.0),
      ("\"pitch_x\":\"25\",\"pitch_y\":\"20\",\"stagger\":\"0.5\"", 20.0),
      (staggered + ",\"cell_origin_x\":\"0\",\"cell_origin_y\":\"0\"", 23.0),
      (plain, 16.0),
      (plain + ",\"flip\":true", 14.0),
      (plain + ",\"cell_angle\":\"90 deg\"", 12.0),
    ] {
    as_much(sketched_cells(case.0), case.1)
  }
}
