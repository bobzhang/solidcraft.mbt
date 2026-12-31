// Boards from their files. Ported from `crates/engine/src/cmd/board_import_tests.rs`, whose
// outlines and holes are written as files here.

///|
using @values {type Vec2, vec2}

///|
using @dxf {type Geom}

///|
let pi : Double = 3.141592653589793

///|
let top : @components.Active = { component: 0, path: [], }

///|
fn empty() -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
    ),
  )
}

///|
fn millionths(v : Double) -> String {
  (v * 1.0e6).round().to_int64().to_string()
}

///|
/// Curves as an outline layer.
fn gerber(geoms : Array[Geom]) -> (String, String) {
  let out = StringBuilder()
  out.write_string("%FSLAX66Y66*%%MOMM*%%ADD10C,0.1*%D10*G75*")
  let at = (p : Vec2) => "X\{millionths(p.x)}Y\{millionths(p.y)}"
  let round = (c : Vec2, a : Vec2, b : Vec2) => {
    out.write_string(
      "\{at(a)}D02*G03\{at(b)}I\{millionths(c.x - a.x)}J\{millionths(c.y - a.y)}D01*",
    )
  }
  for g in geoms {
    match g {
      Line(a, b) => out.write_string("G01*\{at(a)}D02*\{at(b)}D01*")
      Arc(c~, a~, b~) => round(c, a, b)
      Circle(c, r) => {
        let a = c + vec2(r, 0)
        round(c, a, a)
      }
      _ => ()
    }
  }
  out.write_string("M02*")
  ("pcb-Edge_Cuts.gm1", out.to_string())
}

///|
/// Holes of one size as a drill file.
fn holes(at : Array[(Double, Double)], diameter : Double) -> (String, String) {
  drilled(
    "T1C\{diameter}\n%\nT1\n\{at.map(p => "X\{p.0.to_string()}Y\{p.1.to_string()}").join("\n")}",
  )
}

///|
/// A drill file with decimal points.
fn drilled(body : String) -> (String, String) {
  let points = body
    .split("\n")
    .map(l => {
      if l.has_prefix("X") {
        pointed(l.to_owned())
      } else {
        l.to_owned()
      }
    })
    .join("\n")
  ("pcb-PTH.drl", "M48\n;TYPE=PLATED\nMETRIC\n\{points}\nM30\n")
}

///|
/// A place whose numbers all have a point.
fn pointed(line : String) -> String {
  let out = StringBuilder()
  let mut number = ""
  let end = () => {
    if number != "" {
      out.write_string(number)
      if !number.contains(".") {
        out.write_string(".0")
      }
    }
    number = ""
  }
  let mut code = false
  for c in line {
    if c.is_ascii_alphabetic() {
      end()
      code = c == 'G'
    }
    if !code && c is ('0'..<='9' | '.') {
      number = "\{number}\{c}"
    } else {
      end()
      out.write_char(c)
    }
  }
  end()
  out.to_string()
}

///|
fn rectangle(x : Double, y : Double, w : Double, h : Double) -> Array[Geom] {
  let a = vec2(x, y)
  let b = vec2(x + w, y)
  let c = vec2(x + w, y + h)
  let d = vec2(x, y + h)
  [Line(a, b), Line(b, c), Line(c, d), Line(d, a)]
}

///|
fn volume(m : @build.Model) -> Double raise {
  let mut v = 0.0
  for b in m.bodies() {
    guard! b.brep is Some(brep)
    v += @tess.measure(brep).volume
  }
  v
}

///|
fn check_volume(m : @build.Model, wanted : Double) -> Unit raise {
  let v = volume(m)
  if (v - wanted).abs() >= 1.0e-3 * wanted {
    fail("volume \{v}, not \{wanted}")
  }
}

///|
fn refusal(call : () -> Unit raise) -> String {
  try call() catch {
    @timeline.Refused(why) => why
    e => "?? \{e}"
  } noraise {
    _ => "made"
  }
}

///|
fn says(b : @boards.Board, what : String) -> Bool {
  b.said.any(s => s.contains(what))
}

///|
/// Where there are 3.2 mm holes, 3.5 mm in from each corner of a board of 30 x 20.
let corners : Array[(Double, Double)] = [
  (3.5, 3.5),
  (26.5, 3.5),
  (3.5, 16.5),
  (26.5, 16.5),
]

///|
/// The names and texts of the board's component.
fn component(m : @build.Model, id : UInt64) -> Json raise {
  guard! m.design.root().get("components") is Some(Array(all))
  guard! all
    .iter()
    .find_first(c => c is { "id": Number(n, ..), .. } && n == id.to_double())
    is Some(c)
  c
}

///|
test "a board with four holes" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(rectangle(0, 0, 30, 20)),
    drills=[holes(corners, 3.2)],
    name="PCB",
  )
  assert_eq((b.holes, b.slots, b.vias, b.skipped), (4, 0, 0, 0))
  json_inspect(b.bodies, content=["Board"])
  json_inspect(b.said, content=[])
  check_volume(m, 30.0 * 20.0 * 1.6 - 4.0 * pi * 1.6 * 1.6 * 1.6)
  json_inspect(component(m, b.component), content={
    "id": 1,
    "identification_color_index": 0,
    "name": "PCB",
    "parent": 0,
    "properties": {
      "pcb.drills": "pcb-PTH.drl",
      "pcb.outline": "pcb-Edge_Cuts.gm1",
      "pcb.thickness": "1.6",
    },
  })
  inspect(
    m.features().map(f => "\{f.id} \{f.name} \{f.component}").join("\n"),
    content=(
      #|3 Outline 1
      #|4 Extrude1 1
    ),
  )
  assert_true(m.own_bodies().all(b2 => b2.component == b.component))
  assert_eq((b.mask.length(), b.plated.length()), (2, 4))
  // It is the same after saving and opening it.
  let again = @build.Model::of(@design.Design::open(m.design.save()))
  check_volume(again, 30.0 * 20.0 * 1.6 - 4.0 * pi * 1.6 * 1.6 * 1.6)
}

///|
test "the thickness, and where the board is" {
  for t in [0.8, 3.0] {
    let m = empty()
    let b = @boards.insert_board(
      m,
      top,
      outline=gerber(rectangle(100, 50, 30, 20)),
      drills=[holes([(105, 55)], 2)],
      thickness=t,
      corner=t == 3.0,
    )
    check_volume(m, (600.0 - pi) * t)
    let (x, y) = if t == 3.0 { (0.0, 0.0) } else { (100.0, 50.0) }
    assert_eq((b.moved.x, b.moved.y), (x - 100, y - 50))
    guard! m.bodies() is [{ brep: Some(brep), .. }]
    let mesh = @tess.tessellate(brep, Export(Standard))
    let mut low = mesh.positions[0]
    for p in mesh.positions {
      low = @values.vec3(
        Double::min(low.x, p.x),
        Double::min(low.y, p.y),
        Double::min(low.z, p.z),
      )
    }
    assert_eq((low.x, low.y), (x, y))
    assert_true(low.z.abs() < 1.0e-12)
    guard! component(m, b.component) is { "name": String(name), .. }
    assert_eq(name, "pcb-Edge_Cuts")
  }
}

///|
test "slots, straight and curved" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(rectangle(0, 0, 30, 20)),
    drills=[drilled("T1C2.0\n%\nT1\nX10Y10G85X20Y12")],
  )
  assert_eq((b.holes, b.slots, b.skipped), (0, 1, 0))
  check_volume(m, (600.0 - (104.0.sqrt() * 2.0 + pi)) * 1.6)
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(rectangle(0, 0, 30, 20)),
    drills=[
      drilled(
        "T1C2.0\n%\nT1\nG00X20.0Y10.0\nM15\nG03X10.0Y10.0I-5.0\nM16\nG00X24.5Y10.0\nM15\nG03X5.5Y10.0I-9.5\nM16",
      ),
    ],
  )
  assert_eq((b.holes, b.slots, b.skipped), (0, 1, 1))
  assert_true(says(b, "curved slot from (24.5, 10) to (5.5, 10)"))
  check_volume(m, (600.0 - (pi / 2.0 * (36.0 - 16.0) + pi)) * 1.6)
}

///|
test "holes off the board are left out and overlapping ones are one" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(rectangle(0, 0, 30, 20)),
    drills=[
      holes([(40, 10), (0.5, 10), (10, 10), (12, 10), (10, 10)], 4),
      drilled("T1C1.0\n%\nT1\nX25Y25G85X25Y30"),
    ],
  )
  assert_eq((b.holes, b.slots, b.skipped), (2, 0, 4))
  json_inspect(b.said, content=[
    "skipped the 4 mm hole at (40, 10): it is not wholly inside the board", "skipped the 4 mm hole at (0.5, 10): it is not wholly inside the board",
    "skipped the 1 mm slot from (25, 25) to (25, 30): it is not wholly inside the board",
    "1 holes or slots drilled twice at the same place were made once",
  ])
  let lens = 8.0 * @det.acos(0.5) - 12.0.sqrt()
  check_volume(m, (600.0 - (8.0 * pi - lens)) * 1.6)
}

///|
/// The outline of a board with round corners, each in `steps` lines or an arc.
fn round_board(
  w : Double,
  h : Double,
  r : Double,
  steps~ : Int32 = 0,
) -> Array[Geom] {
  let out : Array[Geom] = []
  let corners = [
    (vec2(w - r, r), -pi / 2.0),
    (vec2(w - r, h - r), 0.0),
    (vec2(r, h - r), pi / 2.0),
    (vec2(r, r), pi),
  ]
  let at = (c : Vec2, a : Double) => c + vec2(@det.cos(a) * r, @det.sin(a) * r)
  for k, corner in corners {
    let (c, from) = corner
    if steps == 0 {
      out.push(Arc(c~, a=at(c, from), b=at(c, from + pi / 2.0)))
    } else {
      let step = pi / 2.0 / steps.to_double()
      for n in 0..<steps {
        out.push(
          Line(
            at(c, from + step * n.to_double()),
            at(c, from + step * (n + 1).to_double()),
          ),
        )
      }
    }
    let next = corners[(k + 1) % 4]
    out.push(Line(at(c, from + pi / 2.0), at(next.0, next.1)))
  }
  out
}

///|
test "round corners and a cut-out" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber([..round_board(30, 20, 2), ..rectangle(10, 5, 10, 10)]),
    drills=[holes([(0.3, 0.3), (15, 10), (5, 10)], 0.6)],
  )
  assert_eq((b.holes, b.skipped), (1, 2))
  check_volume(m, (600.0 - 4.0 * (4.0 - pi) - 100.0 - pi * 0.09) * 1.6)
}

///|
test "an outline drawn twice is one" {
  let once = round_board(34, 16, 1)
  let hole : Geom = Circle(vec2(10, 8), 1.5)
  for second in [once, round_board(34, 16, 1, steps=20)] {
    let m = empty()
    let b = @boards.insert_board(
      m,
      top,
      outline=gerber([..once, hole, ..second, hole]),
    )
    assert_true(says(b, "drawn twice were used once"))
    check_volume(m, (544.0 - (4.0 - pi) - pi * 2.25) * 1.6)
  }
  // Two half circles between the same points are a circle.
  let (c, l, r) = (vec2(15, 10), vec2(13, 10), vec2(17, 10))
  let m = empty()
  @boards.insert_board(
    m,
    top,
    outline=gerber(
      [..rectangle(0, 0, 30, 20), Arc(c~, a=r, b=l), Arc(c~, a=l, b=r)],
    ),
  )
  |> ignore
  check_volume(m, (600.0 - pi * 4.0) * 1.6)
}

///|
test "corners in hundreds of lines are arcs" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(round_board(30, 20, 2, steps=200)),
  )
  json_inspect(b.said, content=[
    "the board outline draws its curves in 800 short lines; they were read as the 4 arcs and lines they trace, within 0.05 mm",
  ])
  check_volume(m, (600.0 - (4.0 - pi) * 4.0) * 1.6)
  guard! m.design.sketches.search_by(s => s.id == b.sketch) is Some(index)
  assert_eq(m.design.sketch(index).sketch.curves.length(), 8)
}

///|
test "an open outline names its gap, and a tiny one is closed" {
  let m = empty()
  let outline = (y : Double) => {
    let out = rectangle(0, 0, 30, 20)
    out[3] = Line(vec2(0, 20), vec2(0, y))
    gerber(out)
  }
  inspect(
    refusal(() => @boards.insert_board(m, top, outline=outline(0.5)) |> ignore),
    content=(
      #|pcb-Edge_Cuts.gm1: the board outline is not closed: there is a gap of 0.5 mm between (0, 0) and (0, 0.5)
    ),
  )
  assert_true(m.features().is_empty() && m.components().is_empty())
  let b = @boards.insert_board(m, top, outline=outline(0.01))
  json_inspect(b.said, content=["closed a gap of 0.01 mm in the board outline"])
}

///|
test "vias are in a sketch of their own and not cut" {
  let m = empty()
  let b = @boards.insert_board(
    m,
    top,
    outline=gerber(rectangle(0, 0, 30, 20)),
    drills=[
      (
        "a.drl", "M48\nMETRIC\n;TYPE=PLATED\nT1C0.4\n; #@! TA.AperFunction,Plated,PTH,ViaDrill\nT2C1.0\n; #@! TA.AperFunction,Plated,PTH,ComponentDrill\nT3C0.4\n; #@! TA.AperFunction,NonPlated,NPTH,ComponentDrill\nT4C0.4\n%\nT1\nX5.0Y5.0\nT2\nX10.0Y5.0\nT3\nX15.0Y5.0\nT4\nX20.0Y5.0\nM30\n",
      ),
    ],
  )
  assert_eq((b.holes, b.vias, b.plated.length()), (2, 2, 1))
  check_volume(m, (600.0 - 2.0 * pi * 0.04) * 1.6)
  guard! b.via_sketch is Some(id)
  guard! m.features().iter().find_first(f => f.id == id)
    is Some({ name: "Vias", outcome: Sketch(plane~, ..), .. })
  assert_eq(plane.origin.z, 1.6)
}

///|
test "a drill file without its decimals is read to fit the board" {
  let b = @boards.insert_board(
    empty(),
    top,
    outline=gerber(rectangle(100, 50, 30, 20)),
    drills=[("a.drl", "M48\nMETRIC\nT1C1.0\n%\nT1\nX1100000Y600000\nM30\n")],
  )
  assert_eq(b.holes, 1)
  assert_true(says(b, "read with 4, not the usual 3"))
}

///|
test "a board's files as one" {
  let files = (more : Array[(String, String)]) => {
    @gerber.read_files(
      [
        ("board.GKO", gerber(rectangle(0, 0, 30, 20)).1),
        ("board.DRL", holes(corners, 3.2).1),
        ..more,
      ].map(f => (f.0, @utf8.encode(f.1))),
      "Treasure",
    )
  }
  let m = empty()
  let b = @boards.insert_files(
    m,
    top,
    files([
      ("top.GTL", "%FSLAX46Y46*%%MOMM*%%ADD10R,2X2*%D10*X5Y5D03*M02*"),
      ("b.gbrjob", "{\"GeneralSpecs\": {\"BoardThickness\": 1.0}}"),
    ]),
  )
  assert_eq((b.holes, b.thickness), (4, 1.0))
  json_inspect(b.said, content=[
    "the board's copper, solder mask and print are not shown: top.GTL",
  ])
  json_inspect(component(m, b.component), content={
    "id": 1,
    "identification_color_index": 0,
    "name": "Treasure",
    "parent": 0,
    "properties": {
      "pcb.drills": "board.DRL",
      "pcb.outline": "board.GKO",
      "pcb.thickness": "1",
    },
  })
  let refused = (call : () -> @boards.Board raise) => {
    refusal(() => call() |> ignore)
  }
  inspect(
    [
      refused(() => @boards.insert_files(m, top, files([]), outline="gone.gko")),
      refused(() => {
        @boards.insert_files(m, top, @gerber.read_files([], "Nothing"))
      }),
      refused(() => {
        @boards.insert_files(
          m,
          top,
          files([]),
          drills=Array::make(17, "board.DRL"),
        )
      }),
      ..[0.0, -1.0, 25.0, @double.not_a_number].map(t => {
        refused(() => @boards.insert_files(m, top, files([]), thickness=t))
      }),
      refused(() => {
        @boards.insert_board(m, top, outline=("a.gko", "G04 nothing*M02*"))
      }),
    ].join("\n"),
    content=(
      #|`gone.gko` is not one of the files in Treasure
      #|Nothing: no board outline file was found; name it in `outline`
      #|give at most 16 drill files
      #|`thickness` must be more than 0 and at most 20 mm
      #|`thickness` must be more than 0 and at most 20 mm
      #|`thickness` must be more than 0 and at most 20 mm
      #|`thickness` must be more than 0 and at most 20 mm
      #|a.gko: the Gerber file draws no lines or arcs, so there is no board outline in it.
    ),
  )
  let b = @boards.insert_files(
    empty(),
    top,
    files(Array::makei(18, i => ("Drill_\{10 + i}.DRL", holes(corners, 3.2).1))),
  )
  assert_true(
    says(b, "19 drill files") && says(b, "Drill_25.DRL, Drill_26.DRL"),
  )
}

///|
test "too many holes are refused" {
  let m = empty()
  inspect(
    refusal(() => {
      @boards.insert_board(m, top, outline=gerber(rectangle(0, 0, 30, 20)), drills=[
        drilled("T1C0.1\n%\nT1\nX5Y5\nR6000X0.001"),
      ])
      |> ignore
    }),
    content=(
      #|the board's outline and holes have more than the 20000 points of a sketch
    ),
  )
  assert_true(m.components().is_empty())
}

///|
test "a board in a component, and two of one name" {
  let m = empty()
  let (id, o) = @components.create(m, top, name="Box")
  let active = @components.activate(m, id, path=[o])
  let put = () => {
    @boards.insert_board(
      m,
      active,
      outline=gerber(rectangle(0, 0, 30, 20)),
      name="PCB",
    )
  }
  let one = put()
  let two = put()
  inspect(
    m.components().map(c => "\{c.id} \{c.name} in \{c.parent}").join("\n"),
    content=(
      #|1 Box in 0
      #|3 PCB in 1
      #|7 PCB in 1
    ),
  )
  json_inspect([..one.bodies, ..two.bodies], content=["Board", "Board (2)"])
  check_volume(m, 2.0 * 600.0 * 1.6)
}
