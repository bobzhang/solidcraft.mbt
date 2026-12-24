// Tabs of a sheet in the timeline: the tests of
// `crates/engine/tests/unit/cmd/sheet_surface_tab_tests.rs`.

///|
/// A design whose sheets are this thick, bent at this radius.
fn tab_model(
  steps : Array[String],
  thickness~ : String = "2 mm",
  radius~ : String = "2 mm",
  k~ : String = "0.4",
  gap~ : String = "Thickness",
) -> @build.Model raise {
  let rule = "{\"name\":\"S\",\"thickness\":\"\{thickness}\",\"bend_radius\":\"\{radius}\",\"k_factor\":\"\{k}\",\"gap\":\"\{gap}\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}"
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"S\",\"rules\":[\{rule}]},\"features\":[\{steps.join(",")}]}",
    ),
  )
}

///|
/// A closed sketch through these points, in the plane with this origin and these axes.
fn outline_on(
  id : Int32,
  origin : String,
  axes : String,
  points : Array[(Double, Double)],
) -> String {
  let n = points.length()
  let ps = points.mapi((i, p) => {
    "{\"id\":\"q\{i}\",\"fixed\":false,\"pos\":[\{p.0},\{p.1}]}"
  })
  let cs = Array::makei(n, i => {
    "{\"id\":\"l\{i}\",\"type\":\"line\",\"construction\":false,\"a\":\{i},\"b\":\{(i + 1) % n}}"
  })
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":\{origin},\{axes}}},\"sketch\":{\"constraints\":[],\"counters\":{},\"curves\":[\{cs.join(",")}],\"points\":[\{ps.join(",")}]}}"
}

///|
let level_axes : String = "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]"

///|
fn corners_of(
  a : (Double, Double),
  b : (Double, Double),
) -> Array[(Double, Double)] {
  [a, (b.0, a.1), b, (a.0, b.1)]
}

///|
fn on_top(
  id : Int32,
  a : (Double, Double),
  b : (Double, Double),
  z~ : Double = 2.0,
) -> String {
  outline_on(id, "[0,0,\{z}]", level_axes, corners_of(a, b))
}

///|
/// A flat sheet of this outline.
fn plate_of(points : Array[(Double, Double)], id~ : Int32 = 1) -> Array[String] {
  [
    outline_on(id, "[0,0,0]", level_axes, points),
    "{\"id\":\{id + 1},\"name\":\"Base\{id}\",\"type\":\"sheet_base\",\"suppressed\":false,\"body_names\":[\"Body\{id}\"],\"profiles\":{\"type\":\"all\"},\"sketch\":\{id}}",
  ]
}

///|
fn metal_plate() -> Array[String] {
  plate_of(corners_of((0.0, 0.0), (100.0, 60.0)))
}

///|
fn wall_at(
  id : Int32,
  at : String,
  height : String,
  more~ : String = "",
) -> String {
  "{\"id\":\{id},\"name\":\"Flange\{id}\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[\{at}],\"height\":\"\{height}\",\"angle\":\"90 deg\",\"position\":\"inside\"\{more}}"
}

///|
fn tab_of(id : Int32, sketch : Int32, more~ : String = "") -> String {
  "{\"id\":\{id},\"name\":\"Tab\{id}\",\"type\":\"sheet_tab\",\"suppressed\":false,\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"}\{more}}"
}

///|
/// The volume of the only body once every step is made.
fn metal_of(model : @build.Model) -> (@brep.Brep, Double) raise {
  for i, f in model.features() {
    if f.kind != "sketch" {
      made(model, i)
    }
  }
  guard model.bodies() is [b] else { fail("bodies") }
  let brep = b.brep.unwrap()
  (brep, @tess.measure(brep).volume)
}

///|
fn holds(b : @brep.Brep, x : Double, y : Double, z : Double) -> Bool raise {
  @boolean.contains(b, [@values.vec3(x, y, z)]) is [true]
}

///|
fn is_near(
  got : Double,
  want : Double,
  within~ : Double = 1.0e-6,
) -> Unit raise {
  if !((got - want).abs() < within) {
    fail("\{got} where \{want} is due")
  }
}

///|
/// Why the last step isn't made.
fn refusal(model : @build.Model) -> String {
  match model.features().last().unwrap().outcome {
    Failed(why) => why
    NotCovered(why) => "not covered: " + why
    _ => "it is made"
  }
}

///|
let unfolded_step : String = "{\"id\":70,\"name\":\"Unfold\",\"type\":\"sheet_unfold\",\"suppressed\":false}"

///|
let refolded_step : String = "{\"id\":72,\"name\":\"Refold\",\"type\":\"sheet_unfold\",\"refold\":true,\"suppressed\":false}"

///|
fn box_cut(
  id : Int32,
  at : (Double, Double, Double),
  size : (Double, Double, Double),
) -> String {
  "{\"id\":\{id},\"name\":\"Cut\{id}\",\"type\":\"box\",\"suppressed\":false,\"corner\":[\"\{at.0}\",\"\{at.1}\",\"\{at.2}\"],\"length\":\"\{size.0}\",\"width\":\"\{size.1}\",\"height\":\"\{size.2}\",\"operation\":\"cut\"}"
}

///|
test "a tab joins the sheet and unfolds with it" {
  let ear = on_top(3, (30.0, 50.0), (70.0, 90.0))
  let (_, v) = metal_of(tab_model([..metal_plate(), ear, tab_of(4, 3)]))
  is_near(v, 14400.0)
  let (flat, v) = metal_of(
    tab_model([..metal_plate(), ear, tab_of(4, 3), unfolded_step]),
  )
  is_near(v, 14400.0)
  let (lo, hi) = spans(flat)
  is_near(hi.x - lo.x, 100.0)
  is_near(hi.y - lo.y, 90.0)
  // The tab's far edge takes a flange.
  ignore(
    metal_of(
      tab_model(
        [
          ..metal_plate(),
          ear,
          tab_of(4, 3),
          wall_at(5, "[50,90,2]", "15"),
          unfolded_step,
        ],
      ),
    ),
  )
}

///|
test "a tab on a folded wall and tabs that are refused" {
  let walled = [..metal_plate(), wall_at(3, "[50,0,2]", "20")]
  let (b, before) = metal_of(tab_model(walled))
  let (lo, hi) = spans(b)
  let (y0, top) = (lo.y, hi.z)
  // A 20 x 10 lug on the wall's outer face over its top edge.
  let lug = outline_on(
    4,
    "[0,\{y0},0]",
    "\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]",
    corners_of((40.0, top - 5.0), (60.0, top + 10.0)),
  )
  let (b, v) = metal_of(tab_model([..walled, lug, tab_of(5, 4)]))
  is_near(v - before, 400.0)
  assert_true(holds(b, 50.0, y0 + 1.0, top + 9.0))
  for
    x in [
      (
        on_top(4, (30.0, 70.0), (70.0, 90.0)),
        "the tab must touch or overlap the outline of the face it is drawn on: draw it from an edge of that face out",
      ),
      (
        on_top(4, (30.0, -2.0), (70.0, 10.0)),
        "the tab reaches into a bend: keep it on the flat of its panel, clear of the bend zones",
      ),
      (
        on_top(4, (30.0, 50.0), (70.0, 90.0), z=10.0),
        "draw the tab on a flat face of a sheet metal body (either side), or in a plane level with one",
      ),
      (
        on_top(4, (10.0, 20.0), (70.0, 30.0)),
        "the tab adds no material: it lies inside the face already; draw it out past an edge of the face",
      ),
    ] {
    assert_eq(refusal(tab_model([..walled, x.0, tab_of(5, 4)])), x.1)
  }
  let ear = on_top(4, (30.0, 50.0), (70.0, 90.0))
  assert_true(
    refusal(tab_model([..walled, ear, tab_of(5, 4, more=",\"body\":\"Nope\"")])).contains(
      "not a sheet metal body",
    ),
  )
  assert_eq(
    refusal(tab_model([..walled, ear, unfolded_step, tab_of(5, 4)])),
    "refold the sheet before adding a tab",
  )
}

///|
/// Two plates side by side in one plane, 10 mm apart: a profile over the gap touching both is
/// refused, and one touching only the second joins the second.
test "a tab two sheets would take is refused" {
  let two = [
    ..metal_plate(),
    ..plate_of(corners_of((110.0, 0.0), (210.0, 60.0)), id=11),
  ]
  let both = on_top(20, (95.0, 20.0), (115.0, 40.0))
  assert_eq(
    refusal(tab_model([..two, both, tab_of(21, 20)])),
    "not supported yet: a tab that would join more than one panel; draw it out from an edge of one panel only",
  )
  let one = on_top(20, (200.0, 20.0), (230.0, 40.0))
  let model = tab_model([..two, one, tab_of(21, 20)])
  is_near(kept_volume(model, "Body1"), 12000.0)
  is_near(kept_volume(model, "Body11"), 12800.0)
}

///|
/// A 100 x 60 base, a flange 20 high on its y = 60 edge and, where `cut`, a box cut that takes the
/// whole bend over x 40..60 with the base's last millimetre and the flange's first 2 mm.
fn gap_part(cut : Bool) -> Array[String] {
  let out = [..metal_plate(), wall_at(3, "[50,60,2]", "20")]
  if cut {
    out.push(box_cut(4, (40.0, 55.0, -1.0), (20.0, 6.0, 7.0)))
  }
  out
}

///|
/// The flange's inner face is y = 58, the bend's tangent line on the base y = 56, and its
/// allowance pi / 2 x (2 + 0.4 x 2) = 4.398, so the flat is 76.398 long.
test "a tab fills the gap a cut took out of a bend" {
  let part = gap_part(true)
  let (_, cut) = metal_of(tab_model(part))
  is_near(cut, 15033.982, within=1.0e-3)
  let gap = on_top(5, (45.0, 50.0), (55.0, 59.0))
  let (b, with_tab) = metal_of(tab_model([..part, gap, tab_of(6, 5)]))
  is_near(with_tab - cut, 80.0, within=1.0e-3)
  // Folded, it lies flat with the base: in the wall's thickness, not standing up with it.
  assert_true(holds(b, 50.0, 58.5, 1.0))
  assert_false(holds(b, 50.0, 59.5, 1.0))
  let (flat, _) = metal_of(
    tab_model([..part, gap, tab_of(6, 5), unfolded_step]),
  )
  let (lo, hi) = spans(flat)
  is_near(hi.x - lo.x, 100.0)
  is_near(hi.y - lo.y, 76.398, within=1.0e-3)
  let short = on_top(5, (42.0, 55.0), (58.0, 58.0))
  let (_, v) = metal_of(tab_model([..part, short, tab_of(6, 5)]))
  is_near(v - cut, 96.0, within=1.0e-3)
  // Past the flange's outer face, where the base's own trim ends, short of the bend's far side.
  let gap = on_top(5, (45.0, 50.0), (55.0, 60.2))
  let (b, v) = metal_of(tab_model([..part, gap, tab_of(6, 5)]))
  is_near(v - cut, 104.0, within=1.0e-3)
  assert_true(holds(b, 50.0, 60.1, 1.0))
  assert_false(holds(b, 50.0, 60.1, 3.0))
  // What the tab leaves of the cut stays cut, however small.
  let lobe = [
    (40.0, 55.1),
    (40.05, 55.1),
    (40.05, 50.0),
    (55.0, 50.0),
    (55.0, 59.0),
    (45.0, 59.0),
    (45.0, 55.5),
    (40.0, 55.5),
  ]
  let (b, v) = metal_of(
    tab_model(
      [..part, outline_on(5, "[0,0,2]", level_axes, lobe), tab_of(6, 5)],
    ),
  )
  is_near(v - cut, 84.99, within=1.0e-3)
  assert_false(holds(b, 40.025, 55.05, 1.0))
  assert_true(holds(b, 40.025, 55.3, 1.0))
}

///|
/// The bend's far side in the flat.
let gap_far : Double = 56.0 + 1.5707963267948966 * 2.8

///|
fn cut_flat(a : (Double, Double), b : (Double, Double)) -> Array[String] {
  [
    ..gap_part(false),
    unfolded_step,
    box_cut(71, (a.0, a.1, -1.0), (b.0 - a.0, b.1 - a.1, 4.0)),
    refolded_step,
  ]
}

///|
test "tabs a cut bend can't take are refused" {
  let past = "not supported yet: a tab that fills where a cut took a bend away must end before the far side of that bend; past it, the tab would run into the next panel in the flat pattern"
  let inside = "the tab reaches into a bend: keep it on the flat of its panel, clear of the bend zones"
  let apart = "the tab must touch or overlap the outline of the face it is drawn on: draw it from an edge of that face out"
  for
    x in [
      (gap_part(true), (45.0, 55.0), (55.0, 62.0), past),
      (gap_part(true), (40.0, 55.0), (60.0, 57.5), inside),
      (gap_part(true), (45.0, 50.0), (55.0, 70.0), past),
      (gap_part(true), (45.0, 57.0), (55.0, 58.0), apart),
      (gap_part(false), (45.0, 50.0), (55.0, 59.0), inside),
      (gap_part(true), (45.0, 50.0), (55.0, gap_far), past),
      // It runs off the base as well, where it adds material whatever the cut does.
      (gap_part(true), (45.0, -10.0), (60.0, 57.5), inside),
      // A cut in the flat that takes the bend over x 40..60 and stops at its far side.
      (
        cut_flat((40.0, 55.0), (60.0, gap_far)),
        (45.0, 50.0),
        (55.0, 65.0),
        past,
      ),
      (
        cut_flat((-1.0, 55.0), (20.0, gap_far + 2.0)),
        (-10.0, 50.0),
        (20.0, 57.5),
        inside,
      ),
      (
        cut_flat((-1.0, 55.0), (20.0, gap_far)),
        (0.0, 50.0),
        (10.0, gap_far),
        past,
      ),
      (
        cut_flat((-1.0, 55.0), (20.0, gap_far)),
        (-10.0, 50.0),
        (10.0, gap_far),
        past,
      ),
    ] {
    let (part, a, b, why) = x
    assert_eq(
      refusal(tab_model([..part, on_top(80, a, b), tab_of(81, 80)])),
      why,
    )
  }
}

///|
/// Stopping short of the bend that is left, a tab fills the cut under it: past the base's side it
/// adds 10 x 7.5, less the bend relief that opens there, 70 mm2, and 10 x 2.5 of the cut.
test "a tab over a cut at a bend's end fills it" {
  let part = cut_flat((-1.0, 55.0), (20.0, gap_far + 2.0))
  let (_, cut) = metal_of(tab_model(part))
  let side = on_top(80, (-10.0, 50.0), (10.0, 57.5))
  let (b, v) = metal_of(tab_model([..part, side, tab_of(81, 80)]))
  is_near(v - cut, 190.0, within=1.0e-3)
  assert_true(holds(b, -5.0, 52.0, 1.0))
  assert_true(holds(b, 5.0, 55.5, 1.0))
}

///|
/// A panel at 45 degrees leans in over the plate; a tab on an end wall under it stays under its
/// metal, whose inner face is at z 52.737 over y = 15, up to z 52.7, though the slanted panel's box
/// holds it.
test "a tab under a slanted panel builds and one into its metal is refused" {
  let part = [
    ..plate_of([
      (0.0, 0.0),
      (110.0, 0.0),
      (110.0, 10.0),
      (100.0, 10.0),
      (100.0, 60.0),
      (0.0, 60.0),
    ]),
    wall_at(3, "[50,0,0]", "40 mm", more=",\"flip\":true"),
    "{\"id\":4,\"name\":\"Lean\",\"type\":\"sheet_flange\",\"suppressed\":false,\"edges\":[[50,0.8,40]],\"height\":\"40 mm\",\"angle\":\"45 deg\",\"position\":\"inside\"}",
    wall_at(5, "[100,35,0]", "30 mm", more=",\"flip\":true"),
  ]
  let model = (steps : Array[String]) => {
    tab_model(steps, thickness="1.6 mm", radius="1 mm", k="0.48")
  }
  let on_end = (a, b) => {
    outline_on(
      6,
      "[100,0,0]",
      "\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]",
      corners_of(a, b),
    )
  }
  let (_, before) = metal_of(model(part))
  assert_eq(
    refusal(model([..part, on_end((15.0, 25.0), (28.0, 52.8)), tab_of(7, 6)])),
    "the tab would overlap another panel of the sheet once folded or in the flat pattern",
  )
  let (b, v) = metal_of(
    model([..part, on_end((15.0, 25.0), (28.0, 52.7)), tab_of(7, 6)]),
  )
  is_near(v - before, 13.0 * 22.7 * 1.6, within=1.0e-3)
  assert_true(holds(b, 99.2, 20.0, 52.0))
}

///|
/// A tab on an end wall, widening it into the hollow inside a bend of R 10, has its corner (5, 5)
/// 0.67 clear of the bend's metal: it builds, though the bend zone's box holds it. From (4, 4),
/// 0.75 into the metal, it is refused.
test "a tab in the hollow of a bend builds and one into its metal is refused" {
  let part = [
    ..plate_of([
      (0.0, 0.0),
      (101.0, 0.0),
      (101.0, 20.0),
      (100.0, 20.0),
      (100.0, 60.0),
      (0.0, 60.0),
    ]),
    wall_at(3, "[50,0,0]", "40 mm", more=",\"radius\":\"10 mm\",\"flip\":true"),
    wall_at(5, "[100,40,0]", "30 mm", more=",\"flip\":true"),
  ]
  let model = (steps : Array[String]) => {
    tab_model(steps, thickness="1.6 mm", radius="1 mm", k="0.48")
  }
  let on_end = (a, b) => {
    outline_on(
      6,
      "[100,0,0]",
      "\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]",
      corners_of(a, b),
    )
  }
  let (_, before) = metal_of(model(part))
  assert_eq(
    refusal(model([..part, on_end((4.0, 4.0), (25.0, 25.0)), tab_of(7, 6)])),
    "the tab would overlap another panel of the sheet once folded or in the flat pattern",
  )
  let (b, v) = metal_of(
    model([..part, on_end((5.0, 5.0), (25.0, 25.0)), tab_of(7, 6)]),
  )
  is_near(v - before, 15.0 * 20.0 * 1.6, within=1.0e-3)
  assert_true(holds(b, 99.2, 5.5, 5.5))
}
