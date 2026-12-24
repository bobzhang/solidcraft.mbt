// Jogs of a sheet in the timeline: the tests of
// `crates/engine/tests/unit/cmd/sheet_surface_jog_tests.rs`, at the K-factor of these tests' rule.

///|
/// A flat sheet of this outline, 2 mm thick.
fn sheet_plate(outline : Array[(Double, Double)]) -> String {
  let n = outline.length()
  let points = outline.mapi((i, p) => {
    "{\"id\":\"q\{i}\",\"fixed\":false,\"pos\":[\{p.0},\{p.1}]}"
  })
  let curves = Array::makei(n, i => {
    "{\"id\":\"l\{i}\",\"type\":\"line\",\"construction\":false,\"a\":\{i},\"b\":\{(i + 1) % n}}"
  })
  "{\"id\":1,\"name\":\"Base\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"curves\":[\{curves.join(",")}],\"points\":[\{points.join(",")}]}}\n{\"id\":2,\"name\":\"BaseFlange\",\"type\":\"sheet_base\",\"suppressed\":false,\"body_names\":[\"Body1\"],\"profiles\":{\"type\":\"all\"},\"sketch\":1}"
}

///|
let jog_outline : Array[(Double, Double)] = [
  (0.0, 0.0),
  (120.0, 0.0),
  (120.0, 60.0),
  (0.0, 60.0),
]

///|
/// A jog of the plate along x = 50: the small side, x < 50, steps.
fn jogged(
  offset : String,
  measure~ : String = "outside",
  angle~ : String = "90 deg",
  position~ : String = "start",
  fixed~ : String = "[100,30,2]",
  line~ : String = "\"a\":[50,0,2],\"b\":[50,60,2]",
  more~ : String = "",
) -> String {
  "{\"id\":9,\"name\":\"Jog\",\"type\":\"sheet_jog\",\"suppressed\":false,\{line},\"offset\":\"\{offset}\",\"measure\":\"\{measure}\",\"angle\":\"\{angle}\",\"position\":\"\{position}\",\"fixed\":\{fixed}\{more}}"
}

///|
fn jogs(steps : Array[String]) -> @brep.Brep raise {
  let model = sheet_model([sheet_plate(jog_outline), ..steps].join("\n"))
  for i, f in model.features() {
    if f.kind != "sketch" {
      made(model, i)
    }
  }
  assert_eq(model.bodies().length(), 1)
  body(model, "Body1").shape.brep.unwrap()
}

///|
fn spans(b : @brep.Brep) -> (@values.Vec3, @values.Vec3) {
  let mut lo = b.vertices[0].point
  let mut hi = lo
  for v in b.vertices {
    let p = v.point
    lo = @values.vec3(lo.x.min(p.x), lo.y.min(p.y), lo.z.min(p.z))
    hi = @values.vec3(hi.x.max(p.x), hi.y.max(p.y), hi.z.max(p.z))
  }
  (lo, hi)
}

///|
let jog_allowance : Double = 1.5707963267948966 * (2.0 + 0.44 * 2.0)

///|
test "a jog keeps the size of the flat and turns two bends" {
  let quarter = 1.5707963267948966
  let plain = 120.0 * 60.0 * 2.0
  let want = plain -
    2.0 * jog_allowance * 2.0 * 60.0 +
    2.0 * quarter * 2.0 * 3.0 * 60.0
  let folded = jogs([jogged("20")])
  assert_true((@tess.measure(folded).volume - want).abs() < 1.0e-9 * want)
  let unfold = "{\"id\":31,\"name\":\"Unfold1\",\"type\":\"sheet_unfold\",\"suppressed\":false}"
  let flat = jogs([jogged("20"), unfold])
  let (lo, hi) = spans(flat)
  assert_true((hi.x - lo.x - 120.0).abs() < 1.0e-9)
  assert_true((hi.y - lo.y - 60.0).abs() < 1.0e-9)
  assert_true((@tess.measure(flat).volume - plain).abs() < 1.0e-9 * plain)
}

///|
test "a jog steps by its offset for every measure and angle" {
  for angle in ["90 deg", "45 deg"] {
    for
      m in [
        ("outside", "20", 18.0),
        ("inside", "16", 18.0),
        ("faces", "18", 18.0),
      ] {
      let (measure, offset, h) = m
      // The plate's own lower face is z = 0; the stepped part's same face is H above it.
      let (lo, hi) = spans(jogs([jogged(offset, measure~, angle~)]))
      assert_true(lo.z.abs() < 1.0e-9)
      assert_true((hi.z - (h + 2.0)).abs() < 1.0e-9)
      assert_true((hi.x - 120.0).abs() < 1.0e-9)
    }
  }
  let (lo, hi) = spans(jogs([jogged("20", more=",\"flip\":true")]))
  assert_true((hi.z - 2.0).abs() < 1.0e-9)
  assert_true((lo.z + 18.0).abs() < 1.0e-9)
}

///|
/// At 90°, R2, T2, outside 20: H = 18 and the wall is 12 long.
test "a jog line's position moves the step by half the span and the span" {
  let span = 2.0 * jog_allowance + 12.0
  for p in [("start", 0.0), ("middle", span / 2.0), ("end", span)] {
    let b = jogs([jogged("20", position=p.0)])
    // where the lower face of the side that stays ends
    let ends = b.vertices.filter(v => v.point.z.abs() < 1.0e-9)
    let first = ends.fold(init=1000.0, (m, v) => m.min(v.point.x))
    assert_true((first - (50.0 + p.1)).abs() < 1.0e-9)
  }
}

///|
/// Along a sketch line, with nothing said of the side: the larger one stays. The side a design
/// names stays however large it is.
test "a jog keeps the larger side unless told" {
  let line = "{\"id\":3,\"name\":\"JogLine\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"2\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"curves\":[{\"id\":\"jl\",\"type\":\"line\",\"construction\":false,\"a\":0,\"b\":1}],\"points\":[{\"id\":\"a\",\"fixed\":false,\"pos\":[50,0]},{\"id\":\"b\",\"fixed\":false,\"pos\":[50,60]}]}}"
  let along = "\"sketch\":3,\"curve\":\"jl\",\"a\":[0,0,0],\"b\":[0,0,0]"
  let (lo, hi) = spans(jogs([line, jogged("20", line=along, fixed="null")]))
  assert_true(lo.z.abs() < 1.0e-9 && (hi.z - 20.0).abs() < 1.0e-9)
  assert_true((hi.x - 120.0).abs() < 1.0e-9 && lo.x > 1.0)
  let (lo, hi) = spans(
    jogs([
      line,
      jogged("20", line=along, fixed="null", more=",\"stays\":\"left\""),
    ]),
  )
  assert_true(lo.x.abs() < 1.0e-9 && hi.x < 119.0)
}

///|
test "a jog refuses what it can't make" {
  let unfold = "{\"id\":8,\"name\":\"Unfold1\",\"type\":\"sheet_unfold\",\"suppressed\":false}"
  let plate = sheet_plate(jog_outline)
  let small = "the offset is too small for two bends of radius 2.000 mm at "
  for
    case in [
      // At 90° the wall is H - 2R - T: an outside offset of 8 is H = 6, no wall at all.
      (
        [jogged("8")],
        small +
        "90.0°: measured outside to outside it must be more than 8.000 mm (it is 8.000 mm)",
      ),
      (
        [jogged("3", measure="inside")],
        small +
        "90.0°: measured inside to inside it must be more than 4.000 mm (it is 3.000 mm)",
      ),
      (
        [jogged("3", angle="45 deg")],
        small +
        "45.0°: measured outside to outside it must be more than 3.757 mm (it is 3.000 mm)",
      ),
      (
        [jogged("20", measure="sideways")],
        "unknown jog measure `sideways` (outside, inside or faces)",
      ),
      (
        [jogged("20", position="centerline")],
        "unknown jog position `centerline` (start, middle or end)",
      ),
      ([jogged("-5")], "the jog offset must be a number that is not negative"),
      (
        [jogged("20", angle="0 deg")],
        "the fold angle must be more than 0° and at most 180°",
      ),
      (
        [jogged("20", angle="180 deg")],
        "the fold angle must be between 0 and 180°",
      ),
      (
        [jogged("20", more=",\"radius\":\"-1 mm\"")],
        "the bend radius must not be negative",
      ),
      (
        [jogged("20", line="\"a\":[50,0,40],\"b\":[50,60,40]")],
        "the jog line must lie on a flat face of a sheet metal body",
      ),
      ([unfold, jogged("20")], "refold the sheet before jogging it"),
    ] {
    let (steps, why) = case
    let model = sheet_model([plate, ..steps].join("\n"))
    guard model.features().last().unwrap().outcome is Failed(said) else {
      fail("it makes this: \{why}")
    }
    assert_eq(said, why)
  }
  // A 120 x 60 plate with a 40 x 10 slot in from its x = 0 edge: two prongs there.
  let prongs = sheet_plate([
    (0.0, 0.0),
    (120.0, 0.0),
    (120.0, 60.0),
    (0.0, 60.0),
    (0.0, 35.0),
    (40.0, 35.0),
    (40.0, 25.0),
    (0.0, 25.0),
  ])
  let model = sheet_model(
    [prongs, jogged("20", line="\"a\":[30,0,2],\"b\":[30,60,2]")].join("\n"),
  )
  guard model.features().last().unwrap().outcome is Failed(said) else {
    fail("two prongs")
  }
  assert_eq(
    said, "not supported yet: a jog whose first bend splits the sheet into separate tabs",
  )
}

///|
/// Across the wall of a flange: the top of the wall steps, and the base stays.
test "a jog on a flange's wall" {
  let flange = "{\"id\":4,\"name\":\"Flange1\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[[60,0,2]],\"height\":\"30 mm\",\"angle\":\"90 deg\",\"position\":\"inside\"}"
  let before = jogs([flange])
  let (lo, hi) = spans(before)
  let z = hi.z - 20.0
  let after = jogs([
    flange,
    jogged(
      "10",
      line="\"a\":[0,\{lo.y},\{z}],\"b\":[120,\{lo.y},\{z}]",
      fixed="[60,30,2]",
    ),
  ])
  let quarter = 1.5707963267948966
  let want = @tess.measure(before).volume -
    2.0 * jog_allowance * 2.0 * 120.0 +
    2.0 * quarter * 2.0 * 3.0 * 120.0
  assert_true((@tess.measure(after).volume - want).abs() < 1.0e-9 * want)
  let (l, h) = spans(after)
  let step = h.y - l.y - (hi.y - lo.y)
  assert_true((step - 8.0).abs() < 1.0e-9 || step.abs() < 1.0e-9)
}
