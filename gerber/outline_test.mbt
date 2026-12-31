// Board outlines. Ported from `crates/io/src/gerber_tests.rs`. Every file is written by hand but
// the last, the outline of a contributor's own board: `treasure_hunt_outline.gko`, by Kikomali,
// under the licences of SolidCraft.

///|
fn read(text : String) -> @gerber.Outline raise {
  @gerber.read_outline(text)
}

///|
/// The outline of `body` in mm with 6 decimals.
fn mm(body : String) -> @gerber.Outline raise {
  read("%FSLAX46Y46*%%MOMM*%\{body}")
}

///|
/// Lines and arcs in short.
fn shown(o : @gerber.Outline) -> String {
  let p = (v : @values.Vec2) => "\{near(v.x)},\{near(v.y)}"
  o.geometry
  .map(g => {
    match g {
      Line(a, b) => "line \{p(a)} \{p(b)}"
      Arc(c~, a~, b~) => "arc \{p(c)}: \{p(a)} \{p(b)}"
      Circle(c, r) => "circle \{p(c)} \{near(r)}"
      _ => "?"
    }
  })
  .join("\n")
}

///|
fn near(x : Double) -> Double {
  let v = (x * 1.0e9).round() / 1.0e9
  if v == 0.0 {
    0.0
  } else {
    v
  }
}

///|
fn refusal(text : String) -> String {
  try @gerber.read_outline(text) catch {
    e => e.message()
  } noraise {
    _ => "read"
  }
}

///|
fn says(o : @gerber.Outline, what : String) -> Bool {
  o.said.any(s => s.contains(what))
}

///|
/// Whether each piece shares an end, bit for bit, with the next.
fn joined(o : @gerber.Outline) -> Bool {
  let ends = (g : @dxf.Geom) => {
    match g {
      Line(a, b) | Arc(a~, b~, ..) => [a, b]
      _ => []
    }
  }
  let n = o.geometry.length()
  for i, g in o.geometry {
    let next = ends(o.geometry[(i + 1) % n])
    if !ends(g).any(a => next.contains(a)) {
      return false
    }
  }
  true
}

///|
test "a rounded rectangle is lines and arcs" {
  let o = read(
    (
      #|G04 Board outline, hand-written test fixture*
      #|%TF.FileFunction,Profile,NP*%
      #|%FSLAX46Y46*%
      #|G04 Gerber Fmt 4.6, Leading zero omitted, Abs format (unit mm)*
      #|%MOMM*%
      #|%LPD*%
      #|G01*
      #|G04 APERTURE LIST*
      #|%ADD10C,0.100000*%
      #|G04 APERTURE END LIST*
      #|D10*
      #|X2000000Y0D02*
      #|X28000000D01*
      #|G75*
      #|G03X30000000Y2000000I0J2000000D01*
      #|G01*
      #|X30000000Y18000000D01*
      #|G03X28000000Y20000000I-2000000J0D01*
      #|G01*
      #|X2000000Y20000000D01*
      #|G03X0Y18000000I0J-2000000D01*
      #|G01*
      #|X0Y2000000D01*
      #|G03X2000000Y0I2000000J0D01*
      #|M02*
    ),
  )
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 2,0 28,0
      #|arc 28,2: 28,0 30,2
      #|line 30,2 30,18
      #|arc 28,18: 30,18 28,20
      #|line 28,20 2,20
      #|arc 2,18: 2,20 0,18
      #|line 0,18 0,2
      #|arc 2,2: 0,2 2,0
    ),
  )
  assert_true(joined(o))
  // The same board the other way round: arcs still run counter-clockwise.
  let o = mm(
    "%ADD10C,0.1*%D10*G75*X0Y2000000D02*G01X0Y18000000D01*G02X2000000Y20000000I2000000J0D01*G01X28000000Y20000000D01*G02X30000000Y18000000I0J-2000000D01*G01X30000000Y2000000D01*G02X28000000Y0I-2000000J0D01*G01X2000000Y0D01*G02X0Y2000000I0J2000000D01*M02*",
  )
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 0,2 0,18
      #|arc 2,18: 2,20 0,18
      #|line 2,20 28,20
      #|arc 28,18: 30,18 28,20
      #|line 30,18 30,2
      #|arc 28,2: 28,0 30,2
      #|line 28,0 2,0
      #|arc 2,2: 0,2 2,0
    ),
  )
  assert_true(joined(o))
}

///|
test "units, old formats and places that are left out" {
  let o = read(
    "%FSLAX24Y24*%\n%MOIN*%\n%ADD10C,0.004*%\nD10*\nG01*\nX0Y0D02*\nX10000Y0D01*\nX10000Y5000D01*\nX0Y5000D01*\nX0Y0D01*\nM02*\n",
  )
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 0,0 25.4,0
      #|line 25.4,0 25.4,12.7
      #|line 25.4,12.7 0,12.7
      #|line 0,12.7 0,0
    ),
  )
  assert_true(joined(o))
  let o = mm("D10*G01*X0Y0D02*X10000000D01*Y5000000D01*X0D01*Y0D01*M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 0,0 10,0
      #|line 10,0 10,5
      #|line 10,5 0,5
      #|line 0,5 0,0
    ),
  )
  let o = mm("G01*X0Y0D02*X1000000Y0D01*X1000000Y1000000*M02*")
  json_inspect(o.said, content=[
    "Coordinates without an operation code reuse the previous one (deprecated); read anyway.",
  ])
  inspect(
    shown(o),
    content=(
      #|line 0,0 1,0
      #|line 1,0 1,1
    ),
  )
  // Trailing zeros left out: `01` is 1 inch.
  let o = read("%FSTAX24Y24*%%MOIN*%G01*X0Y0D02*X01D01*M02*")
  json_inspect(o.said, content=[
    "The file omits trailing zeros, a deprecated coordinate format; read anyway.",
  ])
  inspect(
    shown(o),
    content=(
      #|line 0,0 25.4,0
    ),
  )
  let o = read("%FSLIX46Y46*%%MOMM*%G01*X1000000Y0D02*X1000000Y0D01*M02*")
  json_inspect(o.said, content=[
    "The file uses incremental coordinates, a deprecated coordinate format; read anyway.",
  ])
  inspect(
    shown(o),
    content=(
      #|line 1,0 2,0
    ),
  )
  let o = read("%FSLAX24Y24*%G70*G01*X0Y0D02*X10000Y0D01*G55D03*M02*")
  inspect(
    shown(o),
    content=(
      #|line 0,0 25.4,0
    ),
  )
  let o = read("%FSLAX24Y24*%%MOIN*%G70*G01*X0Y0D02*X10000Y0D01*M02*")
  json_inspect(o.said, content=[])
}

///|
test "arcs, circles and regions" {
  let o = mm("D10*G75*X5000000Y0D02*G03X5000000Y0I-5000000J0D01*M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|circle 0,0 5
    ),
  )
  // By its offsets alone.
  let o = mm("G75*X5000000Y0D02*G03I-5000000J0D01*M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|circle 0,0 5
    ),
  )
  let o = mm(
    "G01*G36*X0Y0D02*X10000000Y0D01*X10000000Y10000000D01*X0Y10000000D01*X0Y0D01*G37*M02*",
  )
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 0,0 10,0
      #|line 10,0 10,10
      #|line 10,10 0,10
      #|line 0,10 0,0
    ),
  )
  let o = mm("G01*G36*X0Y0D02*X10000000Y0D01*X10000000Y10000000D01*G37*M02*")
  assert_true(
    o.geometry.length() == 2 && says(o, "does not end where it starts"),
  )
  // Offsets without signs.
  let o = mm("G74*X0Y10000000D02*G02X10000000Y0I0J10000000D01*M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|arc 0,0: 10,0 0,10
    ),
  )
  let o = mm("G74*X5000000Y1000000D02*G03X1000000Y5000000I4000000J0D01*M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|arc 1,1: 5,1 1,5
    ),
  )
  let o = mm("G75*X0Y0D02*G03X1000000Y0I0J0D01*M02*")
  assert_true(says(o, "zero radius"))
  inspect(
    shown(o),
    content=(
      #|line 0,0 1,0
    ),
  )
}

///|
test "a file that is no outline is read and said, or refused" {
  let o = read(
    "%TF.FileFunction,Copper,L1,Top*%%FSLAX46Y46*%%MOMM*%%ADD10C,0.25*%D10*G01*X0Y0D02*X5000000Y0D01*X1000000Y1000000D03*M02*",
  )
  inspect(
    shown(o),
    content=(
      #|line 0,0 5,0
    ),
  )
  json_inspect(o.said, content=[
    "Flashed apertures (D03, pads) are not part of an outline and were skipped.",
    "The file says it is a `Copper,L1,Top` layer, not a board outline (Profile); its drawing was read as an outline anyway.",
  ])
  let o = read(
    "G04 #@! TF.FileFunction,Legend,Top*%FSLAX46Y46*%%MOMM*%G01*X0Y0D02*X5000000Y0D01*M02*",
  )
  assert_true(says(o, "`Legend,Top` layer"))
  inspect(
    [
      "%FSLAX46Y46*%%MOMM*%%ADD10C,1*%D10*X0Y0D03*X5000000Y0D03*M02*", "", "G04 only a comment*\nM02*",
      "G01*X0Y0D02*X1Y1D01*M02*", "%FSLAX46Y46*%%MOFT*%", "%FSQQX46Y46*%", "%FSLAX66Y66*%%MOIN*%G01*X0Y0D02*X999999999999D01*M02*",
      "%FSLAX46Y46*%%MOMM*%X99999999999999999999999Y1D02*M02*", "%FSLAX17Y17*%%MOMM*%X1Y1D02*M02*",
      "%FSLAX46Y36*%",
    ]
    .map(refusal)
    .join("\n"),
    content=(
      #|the Gerber file draws no lines or arcs, so there is no board outline in it. It only flashes apertures (pads), so it is probably not the board outline layer.
      #|the Gerber file draws no lines or arcs, so there is no board outline in it.
      #|the Gerber file draws no lines or arcs, so there is no board outline in it.
      #|a Gerber coordinate comes before the format statement (%FS...%), so its scale is unknown
      #|the Gerber file uses an unknown unit `MOFT` (expected %MOMM*% or %MOIN*%)
      #|the Gerber format statement `%FSQQX46Y46%` cannot be read
      #|a Gerber coordinate is more than a kilometre from the origin; the file is probably damaged
      #|a Gerber coordinate has 23 digits; at most 12 make sense
      #|the Gerber format statement `%FSLAX17Y17%` cannot be read: it needs 1 to 6 integer digits and at most 6 decimals
      #|the Gerber format statement `%FSLAX46Y36%` cannot be read: X and Y have different numbers of digits
    ),
  )
}

///|
test "G91 goes on from the last place and G90 back" {
  let o = mm(
    "G01*X1000000Y0D02*G91*X1000000Y0D01*X0Y1000000D01*G90*X0Y0D01*M02*",
  )
  assert_true(says(o, "G91"))
  inspect(
    shown(o),
    content=(
      #|line 1,0 2,0
      #|line 2,0 2,1
      #|line 2,1 0,0
    ),
  )
  let o = mm("G75*X1000000Y0D02*G91G03X-2000000Y0I-1000000J0D01*M02*")
  inspect(
    shown(o),
    content=(
      #|arc 0,0: 1,0 -1,0
    ),
  )
  let o = mm(
    "G75*G01*X10000000Y0D02*G91*X2000000Y0D01*G90*G03I-1000000J0D01*M02*",
  )
  inspect(
    shown(o),
    content=(
      #|line 10,0 12,0
      #|circle 11,0 1
    ),
  )
  let o = mm("G01*X1000000Y0D02*I1000000D04*X2000000Y1000000D01*M02*")
  inspect(
    shown(o),
    content=(
      #|line 1,0 2,1
    ),
  )
}

///|
test "a repeated block is at every place of its grid" {
  let o = mm("G01*%SRX3Y2I10J5*%X0Y0D02*X1000000Y0D01*%SR*%M02*")
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 0,0 1,0
      #|line 10,0 11,0
      #|line 20,0 21,0
      #|line 0,5 1,5
      #|line 10,5 11,5
      #|line 20,5 21,5
    ),
  )
  let o = read(
    "%FSLAX24Y24*%%MOIN*%G01*%SRX2Y1I1J0*%X0Y0D02*X10000Y0D01*%SR*%X0Y10000D02*X10000Y10000D01*M02*",
  )
  inspect(
    shown(o),
    content=(
      #|line 0,0 25.4,0
      #|line 25.4,0 50.8,0
      #|line 0,25.4 25.4,25.4
    ),
  )
  let o = mm("G01*%SRX2Y1I3J0*%X0Y0D02*X1000000Y0D01*M02*")
  assert_true(o.geometry.length() == 2 && says(o, "step and repeat"))
  let head = "%FSLAX46Y46*%%MOMM*%G01*"
  let line = "X0Y0D02*X1000000Y0D01*%SR*%"
  assert_true(
    refusal("\{head}%SRX99999Y99999I1J1*%\{line}M02*").contains(
      "step and repeat",
    ),
  )
  assert_true(
    refusal("\{head}%SRX9Y1I999999J1*%\{line}M02*").contains("kilometre"),
  )
  // Every block of a file counts.
  let block = "%SRX3000Y200I0J0*%\{line}"
  assert_eq(read("\{head}\{block}M02*").geometry.length(), 600_000)
  assert_true(
    refusal("\{head}\{block}\{block}M02*").contains("step and repeat"),
  )
}

///|
test "broken and unknown commands are said" {
  let o = mm("G01*X0Y0D02*X1000000Y0D01*Q123*%ZZ1*%%MOMM")
  assert_eq(o.geometry.length(), 1)
  json_inspect(o.said, content=[
    "Skipped a command this reader does not know: `Q123`", "Skipped a command this reader does not know: `%ZZ1%`",
    "The file ends inside a `%` command; the rest was skipped.", "The file has no end command (M02); it may be cut short.",
  ])
  let draw = "G01*X0Y0D02*X1000000Y0D01*"
  for
    one in [
      ("\{draw}G0\nM02*", "unknown G code G00"),
      ("\{draw}G0\n", "missing its closing `*`"),
      ("\{draw}G0\u{e9}*M02*", "not plain ASCII"),
      ("\{draw}%SRX2*%M02*", "could not be read: `%SRX2*%`"),
      ("\{draw}%FSLAX24Y24*%M02*", "could not be read: `%FSLAX24Y24*%`"),
      ("\{draw}%MIA1B0*%M02*", "%MI% is not supported"),
      ("\{draw}%OFA0B0*%M02*", ""),
    ] {
    let o = mm(one.0)
    assert_eq(o.geometry.length(), 1)
    assert_true(if one.1 == "" { o.said.is_empty() } else { says(o, one.1) })
  }
  let o = mm(
    "%TF.FileFunction,Legend*%G04 #@! TF.FileFunction,Soldermask*\{draw}M02*",
  )
  assert_true(says(o, "`Soldermask` layer"))
}

///|
test "commands can share a line or be split over lines" {
  for
    text in [
      "%FSLAX46Y46*%%MOMM*%%ADD10C,0.1*%D10*G01*X0Y0D02*X1000000Y0D01*X1000000Y1000000D01*M02*",
      "%FSLAX4\n6Y46*%\n%MOMM*%G01*X0Y0\nD02*X1000000Y0D01*X10000\r\n00Y1000000D01*M02*",
      "%FSLAX46Y46*MOMM*%G01*X0Y0D02*X1000000Y0D01*X1000000Y1000000D01*M02*",
    ] {
    let o = read(text)
    json_inspect(o.said, content=[])
    assert_eq(shown(o), "line 0,0 1,0\nline 1,0 1,1")
  }
}

///|
/// Pseudo-random numbers, the same ones every time.
struct Random {
  mut state : UInt64
}

///|
fn Random::next(self : Random, below : Int32) -> Int32 {
  self.state = self.state ^ (self.state << 13)
  self.state = self.state ^ (self.state >> 7)
  self.state = self.state ^ (self.state << 17)
  (self.state % below.to_uint64()).to_int()
}

///|
/// What once made readers stop, and pieces of files.
let pieces : Array[String] = [
  "G0\n", "G0*", "G0\u{e9}*", "G1*", "G01X\u{e9}*", "%MIA1B1*%", "%MIA2B0*%", "%MIB*%",
  "X1Y1D4*", "X1Y1D0*", "X1D*", "G04 #@! *", "G04#@! TF.X*", "G4 c*", "D1*", "D4*",
  "D00*", "%ADD10OC8,1.5X$1X1+2*%", "%ADD10M,X*%", "%AMX*4,1,3,0,0,1,1,2,2,0*%",
  "%TF*%", "%TF.FileFunction,Legend*%", "%TA*%", "%TO*%", "G04 #@! TF*", "%FSLAX17Y17*%X1Y1D02*",
  "%FSLAX60Y60*%X9999999999999999999Y1D02*", "%FSTAX66Y66*%X999999999999999D02*",
  "%", "%%%%", "*****", "%FSLAX46Y46", "%FSLAX99Y99*%%MOIN*%G03X-999999999999999999Y999999999999999999I1J1D01*",
  "G74*G02X1Y1I0J0D01*G02X0Y0D01*", "G36*G36*G37*G37*D03*D99*M99*G999*X-Y+D01*",
  "%ABD10*%%AB*%%SRX3Y3I1J1*%%IR90*%%LMQ*%%LR*%%OFA*%%SFB*%%IPX*%%ASX*%%LPX*%", "G04 \u{1f600}*X\u{1f600}Y1D01*",
  "%FSLAX46Y46*%", "%FSTAX24Y24*%", "%FSLIX36Y36*%", "%MOMM*%", "%MOIN*%", "G01*",
  "G02*", "G03*", "G74*", "G75*", "G36*", "G37*", "D10*", "D01*", "D02*", "D03*",
  "%LPC*%", "%SRX2Y2I1J1*%", "M02*", "*", "\n", "%SRX1Y0I-1.J*%", "%SFA1.0B2*%",
  "%OFB-0.5*%",
]

///|
test "damaged and cut-off files never stop the reader" {
  let random : Random = { state: 0x9e3779b97f4a7c15UL, }
  for piece in pieces {
    for
      text in [
        piece,
        "%FSLAX46Y46*%%MOMM*%G01*X0Y0D02*X1000000Y0D01*\{piece}M02*",
        "%FSLAX46Y46*%%MOMM*%G01*X0Y0D02*\{piece}\nX0Y0D01*M02*",
      ] {
      refusal(text) |> ignore
    }
  }
  let number = () => {
    let out = StringBuilder()
    if random.next(3) == 0 {
      out.write_string("-")
    }
    for _ in 0..<(1 + random.next(14)) {
      out.write_string(random.next(10).to_string())
    }
    out.to_string()
  }
  for _ in 0..<300 {
    let out = StringBuilder()
    for _ in 0..<40 {
      if random.next(3) == 0 {
        for letter in ["X", "Y", "I", "J"] {
          if random.next(2) == 0 {
            out.write_string(letter + number())
          }
        }
        out.write_string(["D01*", "D02*", "D03*", "*"][random.next(4)])
      } else {
        out.write_string(pieces[random.next(pieces.length())])
      }
    }
    refusal(out.to_string()) |> ignore
  }
  for cut in 0..<treasure.length() {
    refusal(treasure[:cut].to_owned()) |> ignore
  }
  for _ in 0..<300 {
    let mut text = treasure
    for _ in 0..<(1 + random.next(6)) {
      let at = random.next(text.length())
      let piece = pieces[random.next(pieces.length())]
      text = text[:at].to_owned() +
        piece +
        text[at + random.next(2):].to_owned()
    }
    refusal(text) |> ignore
  }
}

///|
test "a real board's outline" {
  let o = read(treasure)
  json_inspect(o.said, content=[])
  inspect(
    shown(o),
    content=(
      #|line 134.43288,-100.584 131.191,-97.13008
      #|line 131.191,-97.13008 131.191,-66.167
      #|line 131.191,-66.167 147.066,-50.292
      #|line 147.066,-50.292 197.65317,-50.292
      #|line 197.65317,-50.292 212.725,-65.95183
      #|line 212.725,-65.95183 212.725,-96.774
      #|line 212.725,-96.774 208.915,-100.584
      #|line 208.915,-100.584 134.43288,-100.584
    ),
  )
  assert_true(joined(o))
}

///|
let treasure : String =
  #|G04 Layer: BoardOutlineLayer*
  #|G04 EasyEDA Pro v3.2.148, 2026-06-20 05:31:55*
  #|G04 Gerber Generator version 0.3*
  #|G04 Scale: 100 percent, Rotated: No, Reflected: No*
  #|G04 Dimensions in millimeters*
  #|G04 Leading zeros omitted, absolute positions, 4 integers and 5 decimals*
  #|G04 Generated by one-click*
  #|G04 Object Configs: Pad,Via,Track,Text,Image,Dimension,BoardOutline,BoardCutout,CopperFilled,SolidRegion,FPCStiffener,Line,PlaneZone,ComponentProperty,ComponentSilkscreen,TearDrop*
  #|G04 Layer Configs: 1,2,3,4,5,6,7,8,9,10,11,13,14,56*
  #|G04 Copper Areas: 0*
  #|%FSLAX45Y45*%
  #|%MOMM*%
  #|%ADD10C,0.254*%
  #|%ADD11C,0.0947*%
  #|G75*
  #|
  #|
  #|G04 PolygonModel Start*
  #|G54D10*
  #|G01X13443288Y-10058400D02*
  #|G01X13119100Y-9713008D01*
  #|G01X13119100Y-6616700D01*
  #|G01X14706600Y-5029200D01*
  #|G01X19765317Y-5029200D01*
  #|G01X21272500Y-6595183D01*
  #|G01X21272500Y-9677400D01*
  #|G01X20891500Y-10058400D01*
  #|G01X13443288Y-10058400D01*
  #|
  #|M02*
