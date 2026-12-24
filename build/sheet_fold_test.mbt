// Folds of a sheet in the timeline. The first two tests are those of
// `crates/doc/src/history_names_tests.rs`.

///|
/// A round plate, 40 mm in radius, with the lines at these heights across it, and what follows.
fn round_plate(
  heights : Array[Double],
  steps : Array[String],
) -> @build.Model raise {
  let points = []
  let curves = []
  for i, y in heights {
    points.push("{\"id\":\"f\{i}a\",\"fixed\":false,\"pos\":[-45,\{y}]}")
    points.push("{\"id\":\"f\{i}b\",\"fixed\":false,\"pos\":[45,\{y}]}")
    curves.push(
      "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"construction\":true,\"a\":\{2 * i + 2},\"b\":\{2 * i + 3}}",
    )
  }
  let sketch = "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"constraints\":[],\"counters\":{\"c\":2,\"k\":0,\"l\":4},\"curves\":[{\"id\":\"c1\",\"type\":\"circle\",\"construction\":false,\"c\":1,\"r\":40},\{curves.join(",")}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"c1.center\",\"fixed\":false,\"pos\":[0,0]},\{points.join(",")}]}}"
  let base = "{\"id\":2,\"name\":\"BaseFlange1\",\"type\":\"sheet_base\",\"suppressed\":false,\"body_names\":[\"Body1\"],\"profiles\":{\"loops\":[[\"c1\"]],\"type\":\"curves\"},\"sketch\":1}"
  sheet_model([sketch, base, ..steps].join("\n"))
}

///|
fn folded_at(id : Int32, line : Int32, y : Double, stays : String) -> String {
  "{\"id\":\{id},\"name\":\"Fold\{id}\",\"type\":\"sheet_fold\",\"suppressed\":false,\"sketch\":1,\"curve\":\"l\{line}\",\"a\":[-45,\{y},0],\"b\":[45,\{y},0],\"angle\":\"90 deg\",\"position\":\"centerline\",\"stays\":\"\{stays}\"}"
}

///|
/// The pieces of a round panel's cap a fold parted are named by the fold's role of each, and keep
/// the number by place earlier builds gave them as a synonym. A later sheet feature that keeps both
/// pieces carries each name to the same piece only.
test "a folded cap's piece answers only to its own names after a later sheet feature" {
  let unfold = "{\"id\":31,\"name\":\"Unfold1\",\"type\":\"sheet_unfold\",\"suppressed\":false}"
  for steps in [[], [unfold]] {
    let model = round_plate([-20.0], [folded_at(30, 1, -20.0, "left"), ..steps])
    for i in 1..<model.features().length() {
      made(model, i)
    }
    let faces = body(model, "Body1").shape.faces
    for
      want in [
        ("top", "stay", 2),
        ("top", "1", 1),
        ("bottom", "stay", 2),
        ("bottom", "1", 1),
      ] {
      let (side, role, number) = want
      let name = "F2:\{side}#[F30:fold:\{role}]"
      let former = "F2:\{side}#\{number}"
      let own = faces.filter(f => f.name == name)
      guard own is [face] else {
        fail("\{name}: \{faces.map(f => f.name).join(" ")}")
      }
      assert_true(face.verified)
      assert_true(face.synonyms.contains(former))
      assert_eq(
        faces
        .filter(f => f.name == former || f.synonyms.contains(former))
        .length(),
        1,
      )
    }
  }
}

///|
/// Two folds of one round panel: the second folds the part the first left. The bends around the
/// pieces of the cap tell them apart, so they are named by them.
test "the pieces of a round cap two folds parted are named by the bends around them" {
  let model = round_plate([-20.0, 20.0], [
    folded_at(30, 1, -20.0, "left"),
    folded_at(31, 2, 20.0, "right"),
  ])
  for i in 1..<model.features().length() {
    made(model, i)
  }
  let tops = body(model, "Body1").shape.faces.filter(f => {
    f.name.has_prefix("F2:top#")
  })
  let got = tops.map(f => f.name)
  got.sort_by((a, b) => {
    if a == b {
      0
    } else if a.lexical_compare(b) < 0 {
      -1
    } else {
      1
    }
  })
  assert_eq(got, [
    "F2:top#[F30:bend.inner:F2:top,F31:bend.inner:F2:top]", "F2:top#[F30:bend.inner:F2:top]",
    "F2:top#[F31:bend.inner:F2:top]",
  ])
  assert_true(tops.all(f => f.verified && f.synonyms.is_empty()))
}
