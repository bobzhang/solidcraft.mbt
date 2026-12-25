// Which side of its line stays for a fold or a jog about to be added.

///|
const PLATE =
  #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","fixed":false,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[100,0]},{"id":"p2","fixed":false,"pos":[100,60]},{"id":"p3","fixed":false,"pos":[0,60]}],"curves":[{"id":"e0","type":"line","a":0,"b":1},{"id":"e1","type":"line","a":1,"b":2},{"id":"e2","type":"line","a":2,"b":3},{"id":"e3","type":"line","a":3,"b":0}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}

///|
fn plate_and(step : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[\{PLATE}\{step}]}",
    ),
  )
}

///|
/// Where the bodies' middles are, to a thousandth.
fn middles(model : @build.Model) -> Array[(Double, Double, Double)] raise {
  let to = (x : Double) => (x * 1000.0).round() / 1000.0 + 0.0
  model
  .bodies()
  .map(shown => {
    guard shown.brep is Some(brep) else { return (0.0, 0.0, 0.0) }
    let c = @tess.measure(brep).centre
    (to(c.x), to(c.y), to(c.z))
  })
}

///|
test "the side that stays is told before a fold or a jog is made, and the step made with it is the same" {
  let bare = plate_and("")
  @debug.assert_eq(bare.features().filter_map(f => f.reason()), [])
  for
    step in [
      (
        "sheet_fold",
        (
          #|"a":[30,0,0],"b":[30,60,0],"angle":"90 deg","position":"centerline"
        ),
      ),
      (
        "sheet_jog",
        (
          #|"a":[30,0,0],"b":[30,60,0],"offset":"10","measure":"outside","angle":"45 deg","position":"start"
        ),
      ),
    ] {
    let (kind, own) = step
    for
      case in [
        ("", "right"),
        (",\"fixed\":[10,30,0]", "left"),
        (",\"fixed\":[80,30,0]", "right"),
      ] {
      let (fixed, side) = case
      guard @json.parse("{\{own}\{fixed}}") is Object(fields) else { fail("") }
      @debug.assert_eq(bare.side_that_stays(kind, fields), Ok(Some(side)))
      let with_ = (more : String) => {
        plate_and(
          ",{\"id\":5,\"name\":\"S5\",\"type\":\"\{kind}\",\"suppressed\":false,\{own}\{more}}",
        )
      }
      let (as_drawn, as_saved) = (with_(fixed), with_(",\"stays\":\"\{side}\""))
      @debug.assert_eq(as_saved.features()[2].reason(), None)
      @debug.assert_eq(middles(as_drawn), middles(as_saved))
    }
  }
}

///|
test "a fixed point off the sheet picks no side, and other steps keep none" {
  let bare = plate_and("")
  let fields = (text : String) => {
    guard! @json.parse(text) is Object(fields)
    fields
  }
  let on = (at : String) => {
    fields(
      "{\"a\":[30,0,0],\"b\":[30,60,0],\"angle\":\"90 deg\",\"fixed\":\{at}}",
    )
  }
  @debug.assert_eq(
    bare.side_that_stays("sheet_fold", on("[80,30,9]")),
    Err(
      "the fixed point (80.000, 30.000, 9.000) is not on the sheet: pick a point on the face of the side that stays",
    ),
  )
  @debug.assert_eq(bare.side_that_stays("sheet_cut", on("[80,30,0]")), Ok(None))
  @debug.assert_eq(
    bare.side_that_stays(
      "sheet_fold",
      fields("{\"a\":[30,0,50],\"b\":[30,60,50],\"angle\":\"90 deg\"}"),
    ),
    Ok(None),
  )
}

///|
test "a sheet whose fold line halves it says on the step and on the body that the other half may stay" {
  let folded = (more : String) => {
    let model = plate_and(
      ",{\"id\":5,\"name\":\"S5\",\"type\":\"sheet_fold\",\"suppressed\":false,\"a\":[20,0,0],\"b\":[80,60,0],\"angle\":\"90 deg\",\"position\":\"centerline\"\{more}}",
    )
    (
      model.features()[2].notes.map(note => {
        note.contains("the same size on both sides of the line")
      }),
      model.bodies().map(b => b.not_final),
    )
  }
  @debug.assert_eq(
    folded(""),
    (
      [true],
      [
        Some(
          "It may stand the other way round: S5's line halves the sheet to within rounding.",
        ),
      ],
    ),
  )
  @debug.assert_eq(folded(",\"fixed\":[90,10,0]"), ([], [None]))
}
