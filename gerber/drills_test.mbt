// Drill files. Ported from `crates/io/src/excellon_tests.rs`. Every file is written by hand but
// the last, the plated holes of a contributor's own board: `treasure_hunt_pth.drl`, by Kikomali,
// under the licences of SolidCraft.

///|
fn drills(text : String) -> @gerber.Drills raise {
  @gerber.read_drills(text)
}

///|
/// The holes and slots of `body` with tools of 1 and 0.6 mm.
fn metric(body : String) -> @gerber.Drills raise {
  drills("M48\nMETRIC\nT1C1.0\nT2C0.6\n%\nT1\n\{body}\nM30\n")
}

///|
/// Holes, slots and arcs in short.
fn listed(d : @gerber.Drills) -> String {
  let p = (v : @values.Vec2) => "\{near(v.x)},\{near(v.y)}"
  let said = (name : String, v : Bool?) => {
    match v {
      Some(true) => " \{name}"
      Some(false) => " not \{name}"
      None => ""
    }
  }
  [
    ..d.hits.map(h => {
      "\{p(h.at)} ø\{near(h.diameter)}\{said("plated", h.plated)}\{said("via", h.via)}"
    }),
    ..d.slots.map(s => {
      "\{p(s.a)} to \{p(s.b)} ø\{near(s.diameter)}\{said("plated", s.plated)}"
    }),
    ..d.arcs.map(a => {
      "about \{p(a.c)}: \{p(a.a)} to \{p(a.b)} ø\{near(a.diameter)}\{said("plated", a.plated)}"
    }),
  ].join("\n")
}

///|
fn not_drills(text : String) -> String {
  try @gerber.read_drills(text) catch {
    e => e.message()
  } noraise {
    _ => "read"
  }
}

///|
test "a file with decimal points and attributes" {
  let d = drills(
    (
      #|M48
      #|; DRILL file {test writer} date 2026-01-01
      #|; FORMAT={-:-/ absolute / metric / decimal}
      #|; #@! TF.FileFunction,Plated,1,2,PTH
      #|FMAT,2
      #|METRIC
      #|; #@! TA.AperFunction,Plated,PTH,ComponentDrill
      #|T1C0.800
      #|; #@! TA.AperFunction,Plated,PTH,ViaDrill
      #|T2C1.000
      #|%
      #|G90
      #|G05
      #|T1
      #|X10.0Y-5.0
      #|X12.54Y-5.0
      #|T2
      #|X20Y30.5
      #|T0
      #|M30
    ),
  )
  json_inspect(d.said, content=[])
  inspect(
    listed(d),
    content=(
      #|10,-5 ø0.8 plated not via
      #|12.54,-5 ø0.8 plated not via
      #|20,30.5 ø1 plated via
    ),
  )
}

///|
test "what comments say about plating" {
  inspect(
    listed(
      drills(
        "M48\nINCH,LZ\n;TYPE=PLATED\nT1C0.00984\n;TYPE=NON_PLATED\nT2C0.12795\n%\nT01\nX001000Y001000\nT02\nX002000Y001000\nM30\n",
      ),
    ),
    content=(
      #|2.54,2.54 ø0.249936 plated
      #|5.08,2.54 ø3.24993 not plated
    ),
  )
  inspect(
    listed(
      drills(
        "M48\n; #@! TF.FileFunction,MixedPlating,1,2\nMETRIC\n; #@! TA.AperFunction,Plated,PTH,ComponentDrill\nT1C1.0\n; #@! TA.AperFunction,NonPlated,NPTH,ComponentDrill\nT2C3.0\n%\nT1\nX1.0Y1.0\nT2\nX2.0Y2.0G85X4.0Y2.0\nM30\n",
      ),
    ),
    content=(
      #|1,1 ø1 plated not via
      #|2,2 to 4,2 ø3 not plated
    ),
  )
  inspect(
    listed(
      drills(
        "M48\n; #@! TF.FileFunction,NonPlated,1,2,NPTH\nMETRIC\nT1C3.0\n%\nT1\nX1.0Y1.0\nM30\n",
      ),
    ),
    content=(
      #|1,1 ø3 not plated
    ),
  )
  inspect(
    listed(
      drills(
        ";TYPE=NON_PLATED\nM48\nMETRIC,LZ,0000.00000\nT01C2.54000\n%\nG05\nG90\nT01\nX168.529Y-73.152\nM30\n",
      ),
    ),
    content=(
      #|168.529,-73.152 ø2.54 not plated
    ),
  )
}

///|
test "whole numbers have their decimals left out" {
  let d = drills(
    (
      #|M48
      #|;Layer_Color=9474304
      #|;FILE_FORMAT=2:4
      #|INCH,LZ
      #|;TYPE=PLATED
      #|T1F00S00C0.0280
      #|T2F00S00C0.0400
      #|%
      #|T01
      #|X011500Y-0175
      #|X02Y003
      #|T02
      #|X0105Y01
      #|M30
    ),
  )
  json_inspect(d.said, content=[])
  inspect(
    listed(d),
    content=(
      #|29.21,-44.45 ø0.7112 plated
      #|50.8,7.62 ø0.7112 plated
      #|26.67,25.4 ø1.016 plated
    ),
  )
  inspect(
    [
      "INCH,TZ\nT1C0.035\n%\nT1\nX11500Y-17500\nX500Y5", "METRIC\nT1C1.0\n%\nT1\nX12500Y-3000",
      "METRIC,LZ,000.00\nT1C1.0\n%\nT1\nX01234Y005", ";FORMAT={3:3/ absolute / metric / suppress leading zeros}\nMETRIC\nT1C1.0\n%\nT1\nX1500Y-20",
    ]
    .map(body => {
      try listed(drills("M48\n\{body}\nM30\n")) catch {
        _ => "refused"
      } noraise {
        l => l
      }
    })
    .join("\n"),
    content=(
      #|29.21,-44.45 ø0.889
      #|1.27,0.0127 ø0.889
      #|12.5,-3 ø1
      #|12.34,5 ø1
      #|1.5,-0.02 ø1
    ),
  )
  // The usual digits are a guess.
  let guessed = (body : String) => {
    drills("M48\nMETRIC\{body}\nM30\n").guessed_decimals
  }
  assert_eq(guessed("\nT1C1.0\n%\nT1\nX1100000Y600000"), Some(3))
  assert_eq(guessed(",TZ,000.0000\nT1C1.0\n%\nT1\nX1100000Y600000"), None)
  assert_eq(guessed("\nT1C1.0\n%\nT1\nX110.0Y60.0"), None)
  let d = drills(
    "M48\nMETRIC,LZ,\{"0".repeat(200)}\nT1C1.0\n%\nT1\nX012500Y-0030\nM30\n",
  )
  assert_true(d.said.any(s => s.contains("number format")))
  assert_eq(listed(d), "12.5,-3 ø1")
}

///|
test "places go on from the last one" {
  inspect(
    listed(metric("X1.0Y2.0\nX3.0\nY4.0")),
    content=(
      #|1,2 ø1
      #|3,2 ø1
      #|3,4 ø1
    ),
  )
  inspect(
    listed(metric("G91\nX1.0Y1.0\nX1.0Y1.0\nY-0.5\nG90\nX7.0")),
    content=(
      #|1,1 ø1
      #|2,2 ø1
      #|2,1.5 ø1
      #|7,1.5 ø1
    ),
  )
  inspect(
    listed(drills("M48\nMETRIC\nICI,ON\nT1C1.0\n%\nT1\nX1.0Y1.0\nX1.0\nM30\n")),
    content=(
      #|1,1 ø1
      #|2,1 ø1
    ),
  )
  let d = metric("X1.0Y1.0\nR3X2.0\nR2Y-0.5\nR0X9.0\nX20.0")
  json_inspect(d.said, content=[])
  inspect(
    listed(d),
    content=(
      #|1,1 ø1
      #|3,1 ø1
      #|5,1 ø1
      #|7,1 ø1
      #|7,0.5 ø1
      #|7,0 ø1
      #|20,0 ø1
    ),
  )
}

///|
test "slots, and cuts with the tool down" {
  inspect(
    listed(metric("X1.0Y2.0G85X5.0\nY3.0")),
    content=(
      #|5,3 ø1
      #|1,2 to 5,2 ø1
    ),
  )
  inspect(
    listed(
      metric(
        "G05\nT2\nX0.5Y0.5\nG00X1.0Y1.0\nM15\nG01X1.0Y4.0\nX2.0\nM16\nG01X8.0Y8.0\nG05\nX9.0Y9.0",
      ),
    ),
    content=(
      #|0.5,0.5 ø0.6
      #|9,9 ø0.6
      #|1,1 to 1,4 ø0.6
      #|1,4 to 2,4 ø0.6
    ),
  )
  let cut = (cut : String) => metric("G00X10.0Y0.0\nM15\n\{cut}\nM16\nG05")
  inspect(
    listed(cut("G03X0.0Y10.0I-10.0J0.0")),
    content=(
      #|about 0,0: 10,0 to 0,10 ø1
    ),
  )
  inspect(
    listed(metric("G00X0.0Y10.0\nM15\nG02X10.0Y0.0I0.0J-10.0\nM16")),
    content=(
      #|about 0,0: 10,0 to 0,10 ø1
    ),
  )
  let d = cut("G03X10.0Y0.0I-10.0")
  inspect(
    listed(d),
    content=(
      #|about 0,0: 10,0 to 10,0 ø1
    ),
  )
  assert_true(
    d.geometry()
    is [Circle({ x: 0, y: 0, }, 10.5), Circle({ x: 0, y: 0, }, 9.5)],
  )
  inspect(
    listed(cut("G03X0.0Y10.0A10.0")),
    content=(
      #|about 0,0: 10,0 to 0,10 ø1
    ),
  )
  inspect(
    listed(cut("G02X0.0Y10.0A10.0")),
    content=(
      #|about 10,10: 0,10 to 10,0 ø1
    ),
  )
  inspect(
    listed(cut("G03X0.0Y10.0A-10.0")),
    content=(
      #|about 10,10: 10,0 to 0,10 ø1
    ),
  )
  // Too small a radius, no centre, and tighter than the tool: the tool goes there all the same.
  let d = cut("G03X0.0Y10.0A1.0\nG02X0.0Y0.0\nG03X0.4Y0.0I0.2\nG01X5.0Y0.0")
  inspect(
    listed(d),
    content=(
      #|0.4,0 to 5,0 ø1
    ),
  )
  json_inspect(d.said, content=[
    "3 routed arc(s) had no usable centre (missing, unreachable, or tighter than the tool); they were skipped",
  ])
}

///|
test "what can't be used is said" {
  for
    body in [
      "T3\nX1.0Y1.0\nX2.0Y2.0\nT1\nX5.0Y5.0", "T4C0\nT5C1000\nT4\nX1.0Y1.0\nT5\nX2.0Y2.0\nT1\nX9999999.0Y0.0\nX3.0Y3.0",
      "FROB,1\nG93X0Y0\nX1.0Y1.0\nM30\nX2.0Y2.0", "X1.2.3Y-\nX1.0Y1.0\nRX1\nR1Z1\nG00\nR2X1.0",
    ] {
    let d = metric(body)
    assert_true(d.hits.length() == 1 && !d.said.is_empty())
  }
  let d = drills("M48\nMETRIC\nT1C1.0\n%\nX1.0Y1.0\nM30\n")
  json_inspect(d.said, content=[
    "the drill file has no holes or slots", "1 hole(s) came before any tool was chosen; they were skipped",
  ])
  let d = drills("M48\nMETRIC\nT1C1.0\n%\nX0.0Y0.0\nR4294967295X0.001\nM30\n")
  json_inspect(d.said, content=[
    "the drill file has no holes or slots", "4294967296 hole(s) came before any tool was chosen; they were skipped",
  ])
  json_inspect(
    metric("T5C1000\nT5\nX2.0Y2.0\nT1\nX9999999.0Y0.0\nFROB,1\nG93").said,
    content=[
      "the drill file has no holes or slots", "tool T5 has an unusable size `C1000`; its holes are skipped",
      "`FROB` in the drill file is not understood and was ignored", "`G93` in the drill file is not understood and was ignored",
      "1 hole(s) use tool T5, whose size was refused; they were skipped", "1 position(s) lie more than 1000000 mm from the origin; they were skipped",
    ],
  )
}

///|
test "a repeat without end stops at the limit" {
  let d = metric("X0.0Y0.0\nR4294967295X0.0001")
  assert_eq(d.hits.length(), 1_000_000)
  assert_true(d.said.any(s => s.contains("more than 1000000")))
}

///|
test "a file without holes is empty and another text is refused" {
  for
    text in [
      "M48\n; FORMAT={-:-/ absolute / metric / decimal}\n; #@! TF.FileFunction,NonPlated,1,2,NPTH\nFMAT,2\nMETRIC\n%\nG90\nG05\nM30\n",
      "M48\nMETRIC\nT1C1.0\n%\nM30\n", "M48\n",
    ] {
    let d = drills(text)
    assert_eq(listed(d), "")
    json_inspect(d.said, content=["the drill file has no holes or slots"])
  }
  for text in ["", "\n\n", "%", "hello world\n"] {
    assert_true(not_drills(text).contains("not an Excellon drill file"))
  }
}

///|
test "damaged and cut-off drill files never stop the reader" {
  for
    text in [
      "M48\nMETRIC\nT1C1.0\n%\nT1\nX99999999999999999999999999999Y1\n", "M48\nMETRIC\nT1C1.0\n%\nT1\nX1e400Y1\n",
      "M48\nMETRIC\nT1C.\n%\nT1\nX1Y1\n", "M48\nMETRIC\nT4294967296C1\n%\nT99999999999\nX1Y1\n",
      "M48\nMETRIC,LZ,000000000000.0000000000\nT1C1\n%\nT1\nX1Y1\n", "X1Y1G85G85G85\nG85\nX--1Y++1\nT\nC\n;\n;#@!\n;FORMAT={\n;FORMAT={9:9\n",
      "\u{feff}M48\r\nINCH,TZ\r\nT1C0.01\r\n%\r\nT1\r\nX1Y1\r\nM30\r\n", "M48\nMETRIC\nT1C1.0\n%\nT1\nG91\nX900000.0\nX900000.0\nX900000.0\n",
      "M48\nMETRIC\nT1C1.0\n%\nT1\nX0Y0\nR4294967295X999999\nR99999999999X1\nRX1\nR-1\nR1Z1\n",
      "M48\nMETRIC\nT1C1.0\n%\nT1\nG00X0Y0\nM15\nG02X1Y1I1e9\nG03X1Y1I999999999J999999999\nG03X5Y5A0\nG02X5Y5\nG03X1Y1A-0.0001\n",
      ";TYPE\n;TF\n;#@! TA.AperFunction,\n;#@! TF.FileFunction,\n;FORMAT\n;FILE_FORMAT=:\n",
    ] {
    not_drills(text) |> ignore
  }
  let random : Random = { state: 0x2545f4914f6cdd1dUL, }
  let letters = "XYTCGMFSRIJA0123456789.-+%;,\n LZTZINCHMETRIC#@!".to_array()
  for _ in 0..<300 {
    let text = String::from_array(
      Array::makei(random.next(400), _ => letters[random.next(letters.length())]),
    )
    drills("M48\nMETRIC\nT1C1.0\nT2C0.5\n%\nT1\n\{text}").geometry() |> ignore
  }
  for cut in 0..<treasure_holes.length() {
    not_drills(treasure_holes[:cut].to_owned()) |> ignore
  }
}

///|
test "the outline of a slot is one closed ring" {
  let ends = (g : @dxf.Geom) => {
    guard! g is (Line(a, b) | Arc(a~, b~, ..))
    (a, b)
  }
  for
    way in [
      ((1.0, 2.0), (5.0, 2.0)),
      ((-3.3, 0.7), (4.1, -2.9)),
      ((0.0, 0.0), (0.0, -7.0)),
    ] {
    let a = @values.vec2(way.0.0, way.0.1)
    let b = @values.vec2(way.1.0, way.1.1)
    let d = @gerber.Drills::new()
    d.slots.push({ a, b, diameter: 1.0, plated: None, })
    let g = d.geometry()
    assert_eq(g.length(), 4)
    for i in 0..<4 {
      assert_eq(ends(g[i]).1, ends(g[(i + 1) % 4]).0)
    }
    // The half circles bulge away from the slot.
    for one in [(g[1], b, b - a), (g[3], a, a - b)] {
      guard! one.0 is Arc(c~, a=p, ..)
      assert_eq(c, one.1)
      assert_true(-(p.y - c.y) * one.2.x + (p.x - c.x) * one.2.y > 0.0)
    }
  }
  let dot = @gerber.Drills::new()
  let at = @values.vec2(2.0, 3.0)
  dot.slots.push({ a: at, b: at, diameter: 1.2, plated: None, })
  assert_true(dot.geometry() is [Circle({ x: 2, y: 3, }, 0.6)])
  let arc : @gerber.ArcSlot = {
    c: @values.vec2(0.0, 0.0),
    a: @values.vec2(10.0, 0.0),
    b: @values.vec2(0.0, 10.0),
    diameter: 1.0,
    plated: None,
  }
  let g = arc.outline()
  assert_eq(g.length(), 4)
  let all = g.iter().flat_map(g => [ends(g).0, ends(g).1].iter()).to_array()
  assert_true(all.iter().all(p => all.iter().filter(q => q == p).count() == 2))
  assert_true({ ..arc, diameter: 25.0, }.outline().is_empty())
}

///|
test "a real board's plated holes" {
  let d = drills(treasure_holes)
  json_inspect(d.said, content=[])
  assert_eq((d.hits.length(), d.slots.length()), (90, 2))
  assert_true(
    d.hits.all(h => h.plated == Some(true)) &&
    d.slots.all(s => s.plated == Some(true)),
  )
  assert_eq(d.geometry().length(), 90 + 2 * 4)
  let lines = listed(d).split("\n").to_array()
  assert_eq(lines[0], "136.525,-93.345 ø0.305 plated")
  assert_eq(lines[90], "133.75,-95.4629 to 132.95,-95.4629 ø0.8 plated")
}

///|
let treasure_holes : String =
  #|;TYPE=PLATED
  #|;Layer: PTH_Through
  #|;EasyEDA Pro v3.2.148, 2026-06-20 05:31:56
  #|;Gerber Generator version 0.3
  #|M48
  #|METRIC,LZ,0000.00000
  #|;Hole size 1 = 0.30500 METRIC
  #|T01C0.30500
  #|;Hole size 2 = 0.40640 METRIC
  #|T02C0.40640
  #|;Hole size 3 = 0.80000 METRIC
  #|T03C0.80000
  #|;Hole size 4 = 0.90002 METRIC
  #|T04C0.90002
  #|;Hole size 5 = 0.91440 METRIC
  #|T05C0.91440
  #|;Hole size 6 = 1.00000 METRIC
  #|T06C1.00000
  #|;Hole size 7 = 1.10002 METRIC
  #|T07C1.10002
  #|;Hole size 8 = 1.20000 METRIC
  #|T08C1.20000
  #|%
  #|G05
  #|G90
  #|T01
  #|X136.525Y-93.345
  #|X145.923Y-91.694
  #|X136.525Y-90.678
  #|X142.24Y-86.233
  #|X140.208Y-88.646
  #|X142.367Y-88.9
  #|X141.986Y-78.613
  #|X143.002Y-78.613
  #|X144.018Y-78.613
  #|X144.018Y-80.772
  #|X143.002Y-80.772
  #|X141.986Y-80.772
  #|X156.972Y-85.598
  #|X140.462Y-84.836
  #|X157.607Y-90.17
  #|X146.05Y-86.106
  #|X142.367Y-82.677
  #|X140.208Y-82.296
  #|X140.081Y-74.549
  #|X143.764Y-71.755
  #|X156.337Y-66.548
  #|X166.497Y-62.357
  #|X158.877Y-62.738
  #|X168.656Y-61.595
  #|X155.702Y-70.104
  #|X152.781Y-64.897
  #|X161.417Y-78.994
  #|X151.511Y-61.722
  #|X161.417Y-80.518
  #|X150.368Y-60.706
  #|X166.243Y-68.707
  #|X161.036Y-64.643
  #|X158.496Y-61.595
  #|X151.003Y-54.229
  #|X166.243Y-67.437
  #|X161.29Y-63.627
  #|X159.004Y-60.833
  #|X152.654Y-54.61
  #|X202.184Y-87.122
  #|X202.819Y-78.105
  #|X164.719Y-89.027
  #|X168.529Y-91.948
  #|X162.433Y-91.567
  #|X161.417Y-85.471
  #|X149.225Y-84.836
  #|X144.78Y-79.248
  #|X152.781Y-86.614
  #|X155.067Y-97.917
  #|X136.906Y-97.409
  #|X134.366Y-80.772
  #|X149.987Y-75.184
  #|X148.336Y-68.707
  #|X165.735Y-54.864
  #|X198.501Y-55.118
  #|X179.324Y-77.978
  #|X195.199Y-84.455
  #|X208.915Y-91.821
  #|X206.756Y-72.644
  #|X179.705Y-96.139
  #|X152.019Y-82.169
  #|X154.178Y-79.375
  #|X139.065Y-76.2
  #|X135.636Y-75.057
  #|X163.068Y-71.247
  #|T02
  #|X132.08Y-75.057
  #|T03
  #|X133.75Y-95.4629G85X132.95Y-95.4629
  #|X133.75Y-87.16289G85X132.95Y-87.16289
  #|T04
  #|X138.684Y-78.02601
  #|X138.684Y-80.026
  #|X138.684Y-82.026
  #|X138.684Y-84.02599
  #|X205.486Y-78.02601
  #|X205.486Y-80.026
  #|X205.486Y-82.026
  #|X205.486Y-84.02599
  #|T05
  #|X133.35Y-89.313
  #|X133.35Y-91.313
  #|X133.35Y-93.313
  #|T06
  #|X189.008Y-57.785
  #|X193.008Y-57.785
  #|T07
  #|X167.767Y-88.9
  #|X167.767Y-86.36
  #|X167.767Y-83.82
  #|X167.767Y-81.28
  #|X187.17284Y-67.40126
  #|X189.71284Y-67.40126
  #|X192.25284Y-67.40126
  #|X194.79284Y-67.40126
  #|X197.33284Y-67.40126
  #|X199.87284Y-67.40126
  #|T08
  #|X144.145Y-89.789
  #|X144.145Y-87.249
  #|M30
