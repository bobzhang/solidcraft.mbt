// Ported from the tests of crates/io/src/dxf.rs that read a drawing for a sketch. The files are
// written with `~` for each line's end.

///|
fn n(x : Double) -> String {
  let r = (x * 1.0e9).round() / 1.0e9
  (if r == 0.0 { 0.0 } else { r }).to_string()
}

///|
fn p(v : @values.Vec2) -> String {
  "\{n(v.x)},\{n(v.y)}"
}

///|
/// What a drawing holds, each thing in a few words, to 1e-9 mm.
fn say(g : @dxf.Geom) -> String {
  match g {
    Point(a) => "point \{p(a)}"
    Line(a, b) => "line \{p(a)} \{p(b)}"
    Circle(c, r) => "circle \{p(c)} \{n(r)}"
    Arc(c~, a~, b~) => "arc \{p(c)} \{p(a)} \{p(b)}"
    Ellipse(c~, major~, minor~) => "ellipse \{p(c)} \{p(major)} \{n(minor)}"
    Spline(points~, control~, degree~) =>
      "spline \{points.length()} \{control} \{degree}"
    Nurbs(points~, degree~, ..) => "nurbs \{points.length()} \{degree}"
    Conic(a~, b~, ..) => "conic \{p(a)} \{p(b)}"
    Text(text~, at~, height~, angle~) =>
      "text \{text} \{p(at)} \{n(height)} \{n(angle * 180.0 / 3.141592653589793)}"
  }
}

///|
fn geoms(file : String) -> Array[@dxf.Geom] raise {
  @dxf.read(file.replace_all(old="~", new="\n")).geoms
}

///|
/// What a file with these entities holds.
fn read(entities : String) -> Array[String] raise {
  geoms("0~SECTION~2~ENTITIES~\{entities}0~ENDSEC~0~EOF~").map(say)
}

///|
/// The same with blocks before them.
fn placed(blocks : String, entities : String) -> Array[String] raise {
  geoms(
    "0~SECTION~2~BLOCKS~\{blocks}0~ENDSEC~0~SECTION~2~ENTITIES~\{entities}0~ENDSEC~0~EOF~",
  ).map(say)
}

///|
fn refused(file : String) -> String {
  try {
    geoms(file) |> ignore
    "read"
  } catch {
    e => e.to_string()
  }
}

///|
test "damaged files are read or refused" {
  let good = "0~SECTION~2~HEADER~9~$INSUNITS~70~4~0~ENDSEC~0~SECTION~2~BLOCKS~0~BLOCK~2~B~10~0~20~0~0~ARC~10~0~20~0~40~1~50~0~51~90~0~ENDBLK~0~ENDSEC~0~SECTION~2~ENTITIES~0~LINE~10~0~20~0~11~10~21~0~0~SPLINE~71~2~40~0~40~0~40~0~40~1~40~1~40~1~10~0~20~0~10~5~20~5~10~9~20~0~0~INSERT~2~B~10~3~20~3~41~2~0~MTEXT~10~0~20~0~40~3~1~{\\H2x;a}~0~ENDSEC~0~EOF~"
  assert_eq(geoms(good).length(), 4)
  let cases = [
    "",
    "0",
    "0~",
    "garbage",
    "0~SECTION~2~",
    "0~SECTION~2~ENTITIES~0~EOF~",
    "0~SECTION~2~ENTITIES~0~LWPOLYLINE~90~4~10~0~20~0~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~LWPOLYLINE~90~-1~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~LWPOLYLINE~90~99999999~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~CIRCLE~10~nan~20~inf~40~-1~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~CIRCLE~10~1e400~20~1e400~40~1e400~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~SPLINE~71~255~10~0~20~0~10~1~20~1~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~SPLINE~71~-5~10~0~20~0~10~1~20~1~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~SPLINE~71~1e400~10~0~20~0~0~ENDSEC~0~EOF~",
    "0~SECTION~2~BLOCKS~\{"0~BLOCK~2~b~0~ENDBLK~".repeat(300)}0~ENDSEC~0~EOF~",
    "0~SECTION~2~BLOCKS~0~BLOCK~2~a~1~INSERT~2~a~0~ENDBLK~0~ENDSEC~0~EOF~",
    // An ellipse's arc that ends far before it starts, and one without a length.
    "0~SECTION~2~ENTITIES~0~ELLIPSE~10~0~20~0~11~5~21~0~40~0.5~41~99999999999~42~0~0~ENDSEC~0~EOF~",
    "0~SECTION~2~ENTITIES~0~ELLIPSE~10~0~20~0~11~0~21~0~40~0~41~1~42~2~0~ENDSEC~0~EOF~",
    good.replace_all(old="SECTION", new="SECTI0N"),
    good.replace_all(old="EOF", new="EOFF"),
    good.replace_all(old="~0~", new="~1~"),
  ]
  for cut in 0..<good.length() {
    cases.push(good[:cut].to_owned())
  }
  // Every value once as others that a file could have there.
  let values = good.split("~").map(v => v.to_owned()).collect()
  for i in 0..<values.length() {
    for other in ["-1", "1e308", "nan", "99999999999", ""] {
      let changed = values.copy()
      changed[i] = other
      cases.push(changed.join("~"))
    }
  }
  for file in cases {
    refused(file) |> ignore
    @dxf.leaves_one_plane(file.replace_all(old="~", new="\n")) |> ignore
  }
}

///|
test "an arc of an ellipse comes in as conics on it" {
  let turn = 6.283185307179586
  let rad = 3.141592653589793 / 180.0
  let (sin30, cos30) = @det.sin_cos(30.0 * rad)
  // The middle (5, 2), 10 long at 30 degrees and 4 wide.
  let ellipse = (from : Double, to : Double) => {
    geoms(
      "0~SECTION~2~ENTITIES~0~ELLIPSE~10~5~20~2~11~\{10.0 * cos30}~21~\{10.0 * sin30}~40~0.4~41~\{from}~42~\{to}~0~ENDSEC~0~EOF~",
    )
  }
  let at = (t : Double) => {
    let (sin, cos) = @det.sin_cos(t)
    @values.vec2(
      5.0 + 10.0 * cos * cos30 - 4.0 * sin * sin30,
      2.0 + 10.0 * cos * sin30 + 4.0 * sin * cos30,
    )
  }
  let off = (x : Double, y : Double) => {
    let (x, y) = (x - 5.0, y - 2.0)
    let u = (x * cos30 + y * sin30) / 10.0
    let v = (y * cos30 - x * sin30) / 4.0
    (u * u + v * v - 1.0).abs()
  }
  for
    row in [
      (20.0, 250.0, 3),
      (0.0, 90.0, 1),
      (300.0, 40.0, 2),
      (10.0, 359.0, 4),
    ] {
    let made = ellipse(row.0 * rad, row.1 * rad)
    assert_eq(made.length(), row.2)
    let mut from = at(row.0 * rad)
    for g in made {
      guard g is Conic(a~, apex~, b~, rho~) else { fail("not a conic") }
      assert_eq(p(a), p(from))
      assert_true(rho > 0.0 && rho < 0.5)
      let w = rho / (1.0 - rho)
      for k in 0..<=50 {
        let t = k.to_double() / 50.0
        let (i, j, l) = ((1.0 - t) * (1.0 - t), 2.0 * t * (1.0 - t) * w, t * t)
        let s = i + j + l
        assert_true(
          off(
            (a.x * i + apex.x * j + b.x * l) / s,
            (a.y * i + apex.y * j + b.y * l) / s,
          ) <
          1.0e-9,
        )
      }
      from = b
    }
    assert_eq(p(from), p(at(row.1 * rad)))
  }
  for row in [(0.0, turn), (1.0, 1.0), (1.0, 1.0 + 2.0 * turn)] {
    assert_true(
      ellipse(row.0, row.1) is [Ellipse(minor~, ..)] &&
      (minor - 4.0).abs() < 1.0e-9,
    )
  }
  assert_eq(ellipse(1.0, 2.0).length(), ellipse(1.0, 2.0 + 3.0 * turn).length())
}

///|
test "a spline's degree is read up to nine" {
  let points = Array::makei(10, i => "10~\{i}~20~\{i % 3}~").join("")
  for
    row in [
      ("71~9~", 9),
      ("71~8~", 8),
      ("71~7~", 7),
      ("71~10~", 9),
      ("71~0~", 1),
      ("71~nan~", 3),
      ("71~inf~", 3),
      ("", 3),
    ] {
    assert_eq(read("0~SPLINE~\{row.0}\{points}"), ["spline 10 true \{row.1}"])
  }
}

///|
test "polylines with bulges, units and blocks" {
  // A closed slot in inches: two lines and two half circles.
  let slot = geoms(
    "0~SECTION~2~HEADER~9~$INSUNITS~70~1~0~ENDSEC~0~SECTION~2~ENTITIES~0~LWPOLYLINE~90~4~70~1~10~0~20~0~10~2~20~0~42~1~10~2~20~1~10~0~20~1~42~1~0~ENDSEC~0~EOF~",
  ).map(say)
  assert_eq(slot.length(), 4)
  assert_eq(slot[1], "arc 50.8,12.7 50.8,0 50.8,25.4")
  // A block of a line and a circle: turned, stretched in a row of two, and inside another.
  let made = placed(
    "0~BLOCK~2~SQ~10~0~20~0~0~LINE~10~0~20~0~11~1~21~0~0~CIRCLE~10~0~20~0~40~1~0~ENDBLK~0~BLOCK~2~OUTER~10~0~20~0~0~INSERT~2~SQ~10~5~20~5~0~ENDBLK~",
    "0~INSERT~2~SQ~10~10~20~0~50~90~0~INSERT~2~SQ~10~0~20~20~41~2~42~1~70~2~44~10~0~INSERT~2~OUTER~10~100~20~0~0~INSERT~2~NOPE~0~LINE~67~1~10~0~20~0~11~1~21~1~",
  )
  assert_eq(made.length(), 8)
  assert_eq(made[0], "line 10,0 10,1")
  assert_eq(made[5], "ellipse 10,20 12,20 1")
  assert_eq(made[7], "circle 105,5 1")
  // One that places itself stops at the depth that is read.
  assert_eq(
    placed(
      "0~BLOCK~2~A~0~INSERT~2~A~0~LINE~10~0~20~0~11~1~21~0~0~ENDBLK~", "0~INSERT~2~A~",
    ).length(),
    16,
  )
}

///|
test "other files are refused in words" {
  assert_true(refused("garbage") != "read")
  assert_true(refused("AutoCAD Binary DXF\r\n") != "read")
  let dwg = refused("AC1018\u{0}\u{0}\u{FFFD}")
  assert_true(dwg.contains("DWG") && dwg.contains("ASCII DXF"))
}

///|
test "blocks without end are refused, empty ones place nothing" {
  let six = "0~INSERT~2~A~".repeat(6)
  assert_true(
    refused(
      "0~SECTION~2~BLOCKS~0~BLOCK~2~A~\{six}0~ENDBLK~0~ENDSEC~0~SECTION~2~ENTITIES~0~INSERT~2~A~0~ENDSEC~0~EOF~",
    ) !=
    "read",
  )
  let made = placed(
    "0~BLOCK~2~E~0~ENDBLK~",
    "0~INSERT~2~E~70~10000~71~10000~".repeat(1000),
  ) catch {
    _ => []
  }
  assert_eq(made, [])
}

///|
test "an arc of a whole turn is its circle" {
  let circle = ["circle 4,2 1.5"]
  let arc = (rest : String) => read("0~ARC~10~4~20~2~40~1.5~\{rest}")
  for
    rest in [
      "50~0~51~360~", "50~90~51~450~", "50~360~51~0~", "50~0~51~720~", "50~0~51~359.99999999999994~",
    ] {
    assert_eq(arc(rest), circle)
  }
  assert_eq(
    read("0~ARC~10~-4~20~2~40~1.5~50~0~51~360~210~0~220~0~230~-1~"),
    circle,
  )
  assert_eq(
    placed(
      "0~BLOCK~2~B~10~0~20~0~0~ARC~10~0~20~0~40~1.5~50~0~51~360~0~ENDBLK~", "0~INSERT~2~B~10~4~20~2~",
    ),
    circle,
  )
  for
    rest in [
      "50~0~51~359~", "50~359.9999999999~51~0.0000000001~", "50~179.9999999999~51~180.0000000001~230~-1~",
    ] {
    assert_true(arc(rest) is [one] && one.has_prefix("arc"))
  }
}

///|
test "what is drawn from behind is mirrored" {
  assert_eq(
    geoms(
      "0~SECTION~2~HEADER~9~$INSUNITS~70~5~0~ENDSEC~0~SECTION~2~ENTITIES~0~CIRCLE~10~-4~20~2~40~1~210~0~220~0~230~-1~0~CIRCLE~10~-6~20~3~40~2~230~-1~0~CIRCLE~10~-8~20~4~40~3~230~1~0~CIRCLE~10~-9~20~5~40~4~0~ENDSEC~0~EOF~",
    ).map(say),
    [
      "circle 40,20 10", "circle 60,30 20", "circle -80,40 30", "circle -90,50 40",
    ],
  )
  let behind = "210~0~220~0~230~-1~"
  let arc = read("0~ARC~10~-4~20~2~40~1~50~0~51~90~\{behind}")
  assert_eq(arc, ["arc 4,2 4,3 3,2"])
  assert_eq(arc, read("0~ARC~10~4~20~2~40~1~50~90~51~180~"))
  assert_eq(
    read("0~ARC~10~-4~20~2~40~1~50~350~51~10~230~-1~"),
    read("0~ARC~10~4~20~2~40~1~50~170~51~190~"),
  )
  assert_eq(
    read("0~ARC~10~-4~20~2~40~1~50~0~51~90~230~1~"),
    read("0~ARC~10~-4~20~2~40~1~50~0~51~90~"),
  )
  // A bulge turns the other way.
  let front = "0~LWPOLYLINE~90~3~70~0~10~1~20~0~42~-1~10~3~20~0~10~3~20~5~"
  assert_eq(read(front), ["arc 2,0 3,0 1,0", "line 3,0 3,5"])
  assert_eq(
    read(
      "0~LWPOLYLINE~90~3~70~0~10~-1~20~0~42~1~10~-3~20~0~10~-3~20~5~\{behind}",
    ),
    read(front),
  )
  let polyline = (flags : Int32, axis : String) => {
    read(
      "0~POLYLINE~66~1~70~\{flags}~\{axis}0~VERTEX~10~-1~20~0~42~1~0~VERTEX~10~-3~20~0~0~VERTEX~10~-3~20~5~0~SEQEND~",
    )
  }
  assert_eq(polyline(0, behind), read(front))
  // A polyline in space has the world's points.
  assert_eq(polyline(8, behind), polyline(8, ""))
  assert_eq(
    read(
      "0~ELLIPSE~10~0~20~0~11~2~21~0~40~0.5~41~0~42~1.5707963267948966~\{behind}",
    ),
    ["conic 0,-1 2,0"],
  )
  let whole = "0~ELLIPSE~10~1~20~2~11~2~21~0~40~0.5~"
  assert_eq(read("\{whole}\{behind}"), read(whole))
  let block = "0~BLOCK~2~B~10~0~20~0~0~LINE~10~0~20~0~11~1~21~0~0~ARC~10~0~20~0~40~1~50~0~51~90~0~ENDBLK~"
  assert_eq(placed(block, "0~INSERT~2~B~10~-4~20~2~50~90~\{behind}"), [
    "line 4,2 4,3", "arc 4,2 5,2 4,3",
  ])
  let row = placed(block, "0~INSERT~2~B~10~-4~20~2~70~2~44~10~\{behind}")
  assert_eq(row.length(), 4)
  assert_eq(row[0], "line 4,2 3,2")
  assert_eq(row[2], "line -6,2 -7,2")
}

///|
test "a text's own codes are read, in a paragraph only" {
  let texts = (value : String) => {
    read("0~MTEXT~10~1~20~2~40~3~1~\{value}~0~TEXT~10~0~20~0~40~1~1~\{value}~")
  }
  assert_eq(texts("{\\fArial|b1;Hello} \\Sx^y;\\P50%%d"), [
    "text Hello x/y\n50\u{b0} 1,2 3 0", "text {\\fArial|b1;Hello} \\Sx^y;\n50%%d 0,0 1 0",
  ])
  assert_eq(texts("\\Hbad\\Pnext")[0], "text \\Hbad\nnext 1,2 3 0")
}

///|
test "a paragraph is turned by its vector or its angle" {
  let turned = (fields : String) => {
    read("0~MTEXT~10~1~20~2~40~3~1~up\\Pwards~\{fields}")
  }
  for
    row in [
      ("11~0~21~1~31~0~", "90"),
      ("11~-1~21~0~", "180"),
      ("11~3~21~-3~", "-45"),
      ("", "0"),
      ("11~1~21~0~", "0"),
      // The later of the two counts; the angle is in radians.
      ("50~0.5235987755982988~11~0~21~1~", "90"),
      ("11~0~21~1~50~0.5235987755982988~", "30"),
    ] {
    assert_eq(turned(row.0), ["text up\nwards 1,2 3 \{row.1}"])
  }
  // Of a TEXT it is another point.
  assert_true(
    read("0~TEXT~10~1~20~2~40~3~1~flat~72~1~11~1~21~9~") is [one] &&
    one.has_suffix(" 0"),
  )
}

///|
test "a polyline is drawn without its frame, a mesh not at all" {
  let frame = [
    "0~VERTEX~10~0~20~0~70~16~", "0~VERTEX~10~5~20~10~70~16~", "0~VERTEX~10~10~20~0~70~16~",
  ]
  let curve = [
    "0~VERTEX~10~0~20~0~70~8~", "0~VERTEX~10~5~20~5~70~8~", "0~VERTEX~10~10~20~0~70~8~",
  ]
  let open = ["line 0,0 5,5", "line 5,5 10,0"]
  let all = frame.join("") + curve.join("")
  assert_eq(read("0~POLYLINE~66~1~70~4~\{all}0~SEQEND~"), open)
  let mixed = frame.mapi((i, f) => f + curve[i]).join("")
  assert_eq(read("0~POLYLINE~66~1~70~4~\{mixed}0~SEQEND~"), open)
  assert_eq(
    read("0~POLYLINE~66~1~70~5~\{all}0~SEQEND~"),
    [..open, "line 10,0 0,0"],
  )
  let after = ["point 8,9"]
  assert_eq(
    read(
      "0~POLYLINE~66~1~70~64~71~4~72~1~0~VERTEX~10~0~20~0~70~192~0~VERTEX~10~4~20~0~70~192~0~VERTEX~10~4~20~3~70~192~0~VERTEX~10~0~20~3~70~192~0~VERTEX~10~0~20~0~70~128~71~1~72~2~73~3~74~4~0~SEQEND~0~POINT~10~8~20~9~",
    ),
    after,
  )
  assert_eq(
    read(
      "0~POLYLINE~66~1~70~16~71~2~72~2~0~VERTEX~10~0~20~0~70~64~0~VERTEX~10~4~20~0~70~64~0~VERTEX~10~0~20~3~70~64~0~VERTEX~10~4~20~3~70~64~0~SEQEND~0~POINT~10~8~20~9~",
    ),
    after,
  )
  assert_eq(
    read(
      "0~POLYLINE~66~1~70~8~0~VERTEX~10~0~20~0~70~32~0~VERTEX~10~5~20~5~70~32~0~VERTEX~10~10~20~0~70~32~0~SEQEND~",
    ),
    open,
  )
  assert_eq(
    read(
      "0~POLYLINE~66~1~70~2~0~VERTEX~10~0~20~0~70~2~0~VERTEX~10~5~20~5~70~1~0~VERTEX~10~10~20~0~70~2~0~SEQEND~",
    ),
    open,
  )
}

///|
test "a circle stretched twice across is followed by a spline" {
  let made = geoms(
    "0~SECTION~2~BLOCKS~0~BLOCK~2~C~0~CIRCLE~10~0~20~0~40~1~0~ENDBLK~0~BLOCK~2~E~0~INSERT~2~C~41~2~42~1~0~ENDBLK~0~ENDSEC~0~SECTION~2~ENTITIES~0~INSERT~2~E~41~1~42~3~50~90~0~ENDSEC~0~EOF~",
  )
  guard made is [Spline(points~, control=false, degree=3)] else {
    fail("not one spline")
  }
  assert_eq(points.length(), 33)
  assert_eq(p(points[0]), "0,2")
  assert_eq(p(points[8]), "-3,0")
  assert_eq(points[0], points[32])
}

///|
test "letters of old files come from their code page" {
  let file = (page : String, name : Bytes) => {
    let out = Buffer()
    out.write_bytesview(
      @utf8.encode(
        "0\nSECTION\n2\nHEADER\n9\n$DWGCODEPAGE\n3\n\{page}\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n0\nTEXT\n10\n0\n20\n0\n40\n1\n1\n",
      ),
    )
    out.write_bytesview(name)
    out.write_bytesview(b"\n0\nENDSEC\n0\nEOF\n")
    @dxf.text_of(out.to_bytes())
  }
  let read = file("ANSI_1252", b"\xD8 5")
  assert_eq(read.unread_page, None)
  assert_eq(@dxf.read(read.text).geoms.map(say), ["text \u{D8} 5 0,0 1 0"])
  let read = file("ANSI_1251", b"\xC0")
  assert_eq(@dxf.read(read.text).geoms.map(say), ["text \u{410} 0,0 1 0"])
  // One that isn't known here is said, not guessed.
  assert_true(file("ANSI_932", b"\x82\xA0").unread_page is Some(_))
}
