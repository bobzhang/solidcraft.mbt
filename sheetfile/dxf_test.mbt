// A flat pattern made by hand and written every way, with what the tests of
// crates/engine/src/cmd/sheet_dxf_tests.rs expect of such files.

///|
fn at(x : Double, y : Double) -> @values.Vec2 {
  { x, y, }
}

///|
fn ring(points : Array[(Double, Double)]) -> @values.Loop2 {
  let segs : Array[@values.Seg2] = points.mapi((i, p) => {
    let q = points[(i + 1) % points.length()]
    @values.Seg2::Line(a=at(p.0, p.1), b=at(q.0, q.1))
  })
  { segs, }
}

///|
fn rectangle(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @values.Loop2 {
  ring([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
}

///|
/// Two half circles.
fn round(x : Double, y : Double, r : Double) -> @values.Loop2 {
  let pi = 3.141592653589793
  {
    segs: [
      Arc(center=at(x, y), radius=r, start=0.0, sweep=pi),
      Arc(center=at(x, y), radius=r, start=pi, sweep=pi),
    ],
  }
}

///|
/// A plate 100 by 60 and 2 thick with a round hole, a loose piece in a square one, a bend each way,
/// a pocket from below, two perforated holes, a bead and a slit.
fn plate() -> @build.FlatDrawing {
  let half = 3.141592653589793 / 2.0
  {
    sheet: {
      regions: [
        {
          outer: rectangle(0.0, 0.0, 100.0, 60.0),
          holes: [round(20.0, 20.0, 5.0), rectangle(40.0, 10.0, 60.0, 30.0)],
        },
        { outer: rectangle(45.0, 15.0, 55.0, 25.0), holes: [], },
      ],
      bends: [
        {
          number: 1,
          start: at(30.0, 0.0),
          end: at(30.0, 25.0),
          length: 25.0,
          angle: half,
          radius: 2.5,
          up: true,
          allowance: 5.5,
          k_factor: None,
        },
        {
          number: 1,
          start: at(30.0, 35.0),
          end: at(30.0, 60.0),
          length: 25.0,
          angle: half,
          radius: 2.5,
          up: true,
          allowance: 5.5,
          k_factor: None,
        },
        {
          number: 2,
          start: at(100.0, 50.0),
          end: at(0.0, 50.0),
          length: 100.0,
          angle: half / 3.0,
          radius: 1.0,
          up: false,
          allowance: 1.25,
          k_factor: Some(0.4),
        },
      ],
      holes: [{ diameter: 3.0, centres: [at(80.0, 10.0), at(86.0, 10.0)], }],
      bend_count: 2,
      rolls: [],
      beads: [
        {
          start: at(70.0, 30.0),
          end: at(90.0, 30.0),
          footprint: [
            at(65.0, 25.0),
            at(95.0, 25.0),
            at(95.0, 35.0),
            at(65.0, 35.0),
          ],
          up: false,
          shape: {
            depth: 2.0,
            width: 10.0,
            angle: half / 2.0,
            base_radius: 1.0,
            crown_radius: 1.0,
            end_length: 5.0,
          },
        },
      ],
      slits: [(at(30.0, 60.0), at(30.0, 55.0))],
      thickness: 2.0,
      k_factor: 0.44,
    },
    pockets: [
      {
        region: { outer: rectangle(70.0, 40.0, 90.0, 45.0), holes: [], },
        z0: 0.0,
        z1: 1.0,
      },
    ],
    rule: "Steel, mild",
    angle_display: "bend",
    unfolded: false,
    labels: [],
    left_out: [],
  }
}

///|
/// Each layer of a file with its colour and linetype.
fn layers(text : String) -> Array[String] {
  let lines = text.split("\n").map(l => l.trim().to_owned()).to_array()
  let out = []
  for i, l in lines {
    if l == "AcDbLayerTableRecord" {
      out.push("\{lines[i + 2]} \{lines[i + 6]} \{lines[i + 8]}")
    }
  }
  out
}

///|
/// The layer and kind of each entity, those that follow each other counted together.
fn drawn(text : String) -> Array[String] {
  let lines = text.split("\n").map(l => l.trim().to_owned()).to_array()
  let runs : Array[(String, Int32)] = []
  for i, l in lines {
    if l != "AcDbEntity" || lines[i - 6] is ("BLOCK" | "ENDBLK") {
      continue
    }
    let what = "\{lines[i + 2]} \{lines[i - 6]}"
    match runs.last() {
      Some((last, n)) if last == what => runs[runs.length() - 1] = (what, n + 1)
      _ => runs.push((what, 1))
    }
  }
  runs.map(r => "\{r.0} \{r.1}")
}

///|
/// The texts of a file's notes.
fn notes(text : String) -> Array[String] {
  let lines = text.split("\n").map(l => l.trim().to_owned()).to_array()
  let out = []
  for i, l in lines {
    if l == "AcDbText" && lines[i + 1] == "10" {
      out.push(
        "\{lines[i + 2]},\{lines[i + 4]} \{lines[i + 8]} \{lines[i + 10]} \{lines[i + 12]}",
      )
    }
  }
  out
}

///|
fn dxf(asked : Json) -> String raise @sheetfile.Refused {
  @sheetfile.export_dxf("Tray", plate(), @sheetfile.Options::read(asked)).text
}

///|
test "a layer for each role, the outline last" {
  let text = dxf({})
  json_inspect(layers(text), content=[
    "0 7 Continuous", "BEND_DOWN 5 DASHED", "BEND_UP 1 DASHED", "CUT 4 Continuous",
    "FORM_DOWN 5 DASHED", "OUTLINE 7 Continuous", "PERFORATION 3 Continuous", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM 3 Continuous",
  ])
  json_inspect(drawn(text), content=[
    "CUT CIRCLE 1", "CUT LINE 8", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4",
    "OUTLINE LINE 6", "BEND_UP LINE 2", "BEND_DOWN LINE 1", "PERFORATION CIRCLE 2",
    "FORM_DOWN LINE 5",
  ])
  json_inspect(notes(dxf({ "bend_notes": true })), content=[
    "28.5,12.5 3.0 B1 UP 90%%d R2.5 90.0", "28.5,47.5 3.0 B1 UP 90%%d R2.5 90.0",
    "50.0,51.5 3.0 B2 DOWN 30%%d R1 0.0", "80.0,38.0 3.0 BEAD DOWN D2 W10 0.0",
  ])
  json_inspect(
    notes(dxf({ "bend_notes": true, "units": "inches", "note_height": 2 })),
    content=[
      "1.141732283,0.492125984 0.078740157 B1 UP 90%%d R0.0984 90.0", "1.141732283,1.87007874 0.078740157 B1 UP 90%%d R0.0984 90.0",
      "1.968503937,2.007874016 0.078740157 B2 DOWN 30%%d R0.0394 0.0", "3.149606299,1.456692913 0.078740157 BEAD DOWN D0.0787 W0.3937 0.0",
    ],
  )
}

///|
test "roles can be left out or put on one layer" {
  json_inspect(
    drawn(dxf({ "bend_lines": false, "bend_notes": true, "markings": false })),
    content=[
      "CUT CIRCLE 1", "CUT LINE 8", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4",
      "OUTLINE LINE 6", "PERFORATION CIRCLE 2", "FORM_DOWN LINE 5", "BEND_NOTES TEXT 1",
    ],
  )
  let single = dxf({ "layers": "single", "bend_notes": true })
  json_inspect(layers(single), content=["0 7 Continuous"])
  json_inspect(drawn(single), content=[
    "0 CIRCLE 1", "0 LINE 19", "0 TEXT 1", "0 LINE 1", "0 TEXT 1", "0 LINE 1", "0 TEXT 1",
    "0 CIRCLE 2", "0 LINE 5", "0 TEXT 1",
  ])
}

///|
test "a profile gives each role its layer, colour and linetype" {
  let profile : Json = {
    "format": "solidcraft-dxf-profile",
    "version": 1,
    "name": "Example laser",
    "roles": {
      "outline": { "layer": "CUT", "color": 7 },
      "cut": { "layer": "CUT", "color": 7 },
      "bend_up": { "layer": "FOLD", "color": 3, "linetype": "hidden" },
      "bend_down": { "layer": "FOLD", "color": 3, "linetype": "hidden" },
      "pockets": { "layer": "MILL", "color": 6 },
      "perforation": { "on": false },
    },
  }
  let text = dxf({ "profile": profile })
  json_inspect(layers(text), content=[
    "0 7 Continuous", "CUT 7 Continuous", "FOLD 3 HIDDEN", "FORM_DOWN 5 DASHED",
    "MILL_BOTTOM_Z0.000000_TO_1.000000_MM 6 Continuous",
  ])
  json_inspect(drawn(text), content=[
    "CUT CIRCLE 1", "CUT LINE 8", "MILL_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4",
    "CUT LINE 6", "FOLD LINE 3", "FORM_DOWN LINE 5",
  ])
  assert_eq(dxf({ "profile": { "format": "solidcraft-dxf-profile" } }), dxf({}))
}

///|
test "what can't be used is refused" {
  let refusal = (asked : Json) => {
    try dxf(asked) catch {
      e => e.message()
    } noraise {
      _ => "written"
    }
  }
  let profile = (roles : Json) => {
    refusal({
      "profile": { "format": "solidcraft-dxf-profile", "roles": roles },
    })
  }
  json_inspect(
    [
      refusal({ "units": "cm" }),
      refusal({ "note_height": 0.05 }),
      refusal({ "layers": "many" }),
      refusal({
        "layers": "single",
        "profile": { "format": "solidcraft-dxf-profile" },
      }),
      refusal({ "profile": 7 }),
      refusal({ "profile": { "roles": {} } }),
      refusal({
        "profile": { "format": "solidcraft-dxf-profile", "version": 2 },
      }),
      profile({ "bend_sideways": { "layer": "FOLD" } }),
      profile({ "cut": { "color": 300 } }),
      profile({ "bend_up": { "linetype": "center" } }),
      profile({ "outline": { "layer": "CUT" } }),
    ],
    content=[
      "`units` must be mm or inches", "`note_height` must be a number of mm from 0.1 to 100",
      "`layers` must be roles or single", "`layers: single` writes everything on layer 0 and a `profile` gives each role its layer: use one of them",
      "`profile` must be a profile object", "`profile`: DXF profile: `format` must be \"solidcraft-dxf-profile\"",
      "`profile`: DXF profile: the profile is version 2; this SolidCraft reads version 1",
      "`profile`: DXF profile: role `bend_sideways` is not known; the roles are outline, cut, cut_text, etch, bend_up, bend_down, bend_notes, pockets, perforation, roll, form_up, form_down",
      "`profile`: DXF profile: role `cut`: `color` must be an AutoCAD colour index, a whole number from 1 to 255, not 300",
      "`profile`: DXF profile: role `bend_up`: `linetype` must be continuous, dashed or hidden, not \"center\"",
      "`profile`: DXF profile: roles `outline` and `cut` share layer \"CUT\" but give it different colours or linetypes",
    ],
  )
}

///|
test "what the drawing lacks is said" {
  let said = (flat : @build.FlatDrawing, asked : Json) => {
    try
      @sheetfile.export_dxf("Tray", flat, @sheetfile.Options::read(asked))
    catch {
      e => "refused: \{e}"
    } noraise {
      file => file.warning.unwrap_or("")
    }
  }
  let sunk = { ..plate(), left_out: ["a countersink"], }
  json_inspect([said(plate(), {}), said(sunk, {})], content=[
    "", "The file does not show a countersink.",
  ])
}

///|
test "letters are on a layer of their own, cut or etched, or left out" {
  let plain = plate()
  let letter = plain.sheet.regions[0].holes[0]
  let lettered = { ..plain, labels: [{ outer: letter, holes: [], }], }
  let of = (asked : Json) => {
    drawn(
      @sheetfile.export_dxf("Tray", lettered, @sheetfile.Options::read(asked)).text,
    )
  }
  json_inspect([of({}), of({ "text": "etch" }), of({ "markings": false })], content=[
    [
      "TEXT CIRCLE 1", "CUT LINE 8", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4",
      "OUTLINE LINE 6", "BEND_UP LINE 2", "BEND_DOWN LINE 1", "PERFORATION CIRCLE 2",
      "FORM_DOWN LINE 5",
    ],
    [
      "CUT LINE 8", "ETCH CIRCLE 1", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4",
      "OUTLINE LINE 6", "BEND_UP LINE 2", "BEND_DOWN LINE 1", "PERFORATION CIRCLE 2",
      "FORM_DOWN LINE 5",
    ],
    [
      "CUT LINE 8", "POCKET_BOTTOM_Z0.000000_TO_1.000000_MM LINE 4", "OUTLINE LINE 6",
      "BEND_UP LINE 2", "BEND_DOWN LINE 1", "PERFORATION CIRCLE 2", "FORM_DOWN LINE 5",
    ],
  ])
}

///|
test "the table of bends" {
  assert_eq(@sheetfile.bend_count(plate()), 2)
  json_inspect(
    @sheetfile.bend_table("=Tray", plate())
    .split("\r\n")
    .map(row => row.to_owned())
    .to_array(),
    content=[
      "body,rule,thickness_mm,k_factor,bend,angle_deg,direction,radius_mm,allowance_mm,length_mm,start_x_mm,start_y_mm,end_x_mm,end_y_mm,included_angle_deg",
      "\"'=Tray\",\"Steel, mild\",2.000000000,0.440000000,1,90.000000000,up,2.500000000,5.500000000,25.000000000,30.000000000,0.000000000,30.000000000,25.000000000,90.000000000",
      "\"'=Tray\",\"Steel, mild\",2.000000000,0.440000000,1,90.000000000,up,2.500000000,5.500000000,25.000000000,30.000000000,35.000000000,30.000000000,60.000000000,90.000000000",
      "\"'=Tray\",\"Steel, mild\",2.000000000,0.400000000,2,30.000000000,down,1.000000000,1.250000000,100.000000000,100.000000000,50.000000000,0.000000000,50.000000000,150.000000000",
      "",
    ],
  )
}

///|
test "the lines of a roll are on a layer of their own" {
  let flat = plate()
  let rolled = {
    ..flat,
    sheet: {
      ..flat.sheet,
      rolls: [5.0, 12.5, 20.0].map(x => (at(x, 0.0), at(x, 60.0))),
    },
  }
  let text = (asked : Json) => {
    @sheetfile.export_dxf("Tray", rolled, @sheetfile.Options::read(asked)).text
  }
  assert_true(layers(text({})).contains("ROLL 3 Continuous"))
  assert_true(drawn(text({})).contains("ROLL LINE 3"))
  assert_eq(drawn(text({})).filter(l => !l.has_prefix("ROLL")), drawn(dxf({})))
  assert_eq(
    drawn(text({ "bend_lines": false })),
    drawn(dxf({ "bend_lines": false })),
  )
}
