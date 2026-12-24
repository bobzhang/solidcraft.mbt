// Lips, grooves and rests. The volumes are worked out by hand; the web app 0.70.0 gave the
// same, and refused the same.

///|
/// A tray of 80 × 50 × 30 with walls and a floor of 2.
fn tray() -> Array[String] {
  [box(1, "0,0,0", "80 50 30", "new_body"), box(2, "2,2,2", "76 46 40", "cut")]
}

///|
const TRAY : Double = 22112.0

///|
fn lip_of(width : String, more : String) -> String {
  "{\"id\":5,\"name\":\"Lip5\",\"type\":\"lip\",\"face\":[1,25,30],\"width\":\"\{width}\",\"height\":\"2\"\{more}}"
}

///|
fn rest_of(more : String) -> String {
  "{\"id\":6,\"name\":\"Rest6\",\"type\":\"rest\",\"position\":[40,25,2],\"direction\":[0,0,1],\"width\":\"8\",\"height\":\"3\"\{more}}"
}

///|
fn said_by_last(steps : Array[String]) -> String raise {
  let model = opened(steps)
  let last = model.features()[steps.length() - 1]
  guard! last.outcome is Failed(why)
  why
}

///|
/// A design with a plastic rule.
fn ruled(steps : Array[String], plastic : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"plastic\":\{plastic},\"features\":[\{steps.join(",")}]}",
    ),
  )
}

///|
test "a lip stands on its rim, along either edge" {
  near(
    after([..tray(), lip_of("1", "")]),
    TRAY + (78.0 * 48.0 - 76.0 * 46.0) * 2.0,
  )
  near(
    after([..tray(), lip_of("1", ",\"outside\":true")]),
    TRAY + (80.0 * 50.0 - 78.0 * 48.0) * 2.0,
  )
  // Wider than the rim it hangs over.
  near(
    after([..tray(), lip_of("3", "")]),
    TRAY + (82.0 * 52.0 - 76.0 * 46.0) * 2.0,
  )
  let faces = body(opened([..tray(), lip_of("1", "")]), "Body1").shape.faces
  assert_eq(faces.length(), 16)
  assert_true(faces.any(n => n.name == "F5:inner(F1:+z)"))
  assert_true(faces.any(n => n.name == "F5:blend(F1:+z|F2:-x)#[F1:+z]"))
}

///|
test "a groove is as deep and as wide as asked, with its gap" {
  let cut = (more : String) => {
    after([..tray(), lip_of("1", ",\"groove\":true\{more}")])
  }
  near(cut(""), TRAY - (78.0 * 48.0 - 76.0 * 46.0) * 2.0)
  near(cut(",\"gap\":\"0.2\""), TRAY - (78.4 * 48.4 - 76.0 * 46.0) * 2.2)
  near(
    cut(",\"gap\":\"0.2\",\"outside\":true"),
    TRAY - (80.0 * 50.0 - 77.6 * 47.6) * 2.2,
  )
  // The active rule's clearance is the gap of a groove that has none.
  let model = ruled(
    [..tray(), lip_of("1", ",\"groove\":true")],
    "{\"active\":\"ABS (1.5mm)\"}",
  )
  near(volume(body(model, "Body1")), TRAY - (78.2 * 48.2 - 76.0 * 46.0) * 2.1)
}

///|
test "faces that are no rim for a lip" {
  assert_eq(
    said_by_last([..tray(), lip_of("2", "")]),
    "the operation failed: raising a band: the band is as wide as the rim, so no face is left beside it",
  )
  assert_eq(
    said_by_last([..tray(), lip_of("-1", "")]),
    "the lip's width must be at least 0.01 mm (got -1 mm)",
  )
  assert_true(
    said_by_last([box(1, "0,0,0", "80 50 30", "new_body"), lip_of("1", "")]).has_prefix(
      "Lip needs the rim of a shelled body",
    ),
  )
  assert_true(
    said_by_last([
      box(1, "0,0,0", "80 50 30", "new_body"),
      box(2, "20,20,30", "10 10 10", "join"),
      lip_of("1", ""),
    ]).has_prefix("Lip needs a rim around an opening"),
  )
}

///|
test "rests, solid and hollow" {
  let left = (more : String) => after([..tray(), rest_of(more)])
  near(left(""), TRAY + 8.0 * @values.TAU * 3.0)
  near(left(",\"length\":\"12\""), TRAY + 8.0 * 12.0 * 3.0)
  near(
    left(",\"length\":\"12\",\"thickness\":\"1\",\"along\":[1,1,0]"),
    TRAY + (8.0 * 12.0 - 6.0 * 10.0) * 3.0,
  )
  assert_eq(
    said_by_last([..tray(), rest_of(",\"thickness\":\"4\"")]),
    "the rest's wall must be thinner than half its width",
  )
  assert_eq(
    said_by_last([..tray(), rest_of(",\"draft\":\"60\"")]),
    "the rest's draft must be under 57°",
  )
}

///|
test "a rest leans as the rule of its body says" {
  let rule = "{\"name\":\"Mine\",\"thickness\":\"2 mm\",\"nominal_radius\":\"0.5 * Thickness\",\"clearance\":\"0.1 mm\",\"knife_edge\":\"1 mm\",\"reveal_height\":\"0.5 mm\",\"thickness_variation\":\"0.15 * Thickness\",\"draft\":\"atan(0.05 * Thickness / 1 mm)\",\"max_thickness\":\"4 mm\",\"min_thickness\":\"1 mm\",\"min_draft\":\"0.5 deg\"}"
  let model = ruled(
    [..tray(), rest_of(",\"length\":\"12\"")],
    "{\"rules\":[\{rule}],\"assigned\":{\"Body1\":\"Mine\"},\"active\":\"ABS (1.5mm)\"}",
  )
  // Sides leaning in by 0.1 a millimetre: ∫ (8 - 0.2 z)(12 - 0.2 z) dz to 3.
  near(
    volume(body(model, "Body1")),
    TRAY + 96.0 * 3.0 - 4.0 * 9.0 / 2.0 + 0.04 * 9.0,
  )
  let none = ruled(
    [..tray(), rest_of(",\"length\":\"12\"")],
    "{\"active\":\"Unknown\"}",
  )
  near(volume(body(none, "Body1")), TRAY + 288.0)
  let bad = ruled(
    [..tray(), rest_of("")],
    "{\"rules\":[\{rule.replace(old="0.1 mm", new="-1 mm")}],\"active\":\"Mine\"}",
  )
  guard! bad.features()[2].outcome is Failed(why)
  assert_eq(why, "plastic rule `Mine`: `-1 mm` must not be negative")
}
