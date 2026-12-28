// Ported from the tests of crates/io/src/svg.rs.

///|
let pixel : Double = 25.4 / 96.0

///|
fn n(x : Double) -> String {
  let r = (x * 1.0e8).round() / 1.0e8
  (if r == 0.0 { 0.0 } else { r }).to_string()
}

///|
fn p(v : @values.Vec2) -> String {
  "\{n(v.x)},\{n(v.y)}"
}

///|
fn far(a : @values.Vec2, b : @values.Vec2) -> Double {
  let (x, y) = (a.x - b.x, a.y - b.y)
  (x * x + y * y).sqrt()
}

///|
/// What a drawing holds, each thing in a few words, to 1e-8 mm.
fn say(g : @dxf.Geom) -> String {
  match g {
    Point(a) => "point \{p(a)}"
    Line(a, b) => "line \{p(a)} \{p(b)}"
    Circle(c, r) => "circle \{p(c)} \{n(r)}"
    Arc(c~, a~, b~) => "arc \{p(c)} \{p(a)} \{p(b)}"
    Ellipse(c~, major~, minor~) =>
      "ellipse \{p(c)} \{n(far(major, c))} \{n(minor)}"
    Spline(points~, control~, degree~) =>
      "spline \{points.length()} \{control} \{degree}"
    Nurbs(points~, ..) => "nurbs \{points.length()}"
    Conic(..) => "conic"
    Text(text~, at~, height~, ..) => "text \{text} \{p(at)} \{n(height)}"
  }
}

///|
fn read(svg : String, dpi~ : Double = @svg.DPI) -> Array[String] raise {
  @svg.read(@utf8.encode(svg), dpi~).geoms.map(say)
}

///|
/// A drawing whose unit is a millimetre, `width` by `height`.
fn sized(
  body : String,
  width~ : Int32 = 100,
  height~ : Int32 = 100,
) -> Array[String] raise {
  read(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"\{width}mm\" height=\"\{height}mm\" viewBox=\"0 0 \{width} \{height}\">\{body}</svg>",
  )
}

///|
/// One without a size: a pixel to the unit.
fn bare(body : String) -> Array[String] raise {
  read("<svg xmlns=\"http://www.w3.org/2000/svg\">\{body}</svg>")
}

///|
/// Why a drawing is refused.
fn refused(svg : String) -> String {
  try {
    @svg.read(@utf8.encode(svg)) |> ignore
    "read"
  } catch {
    e => e.message()
  }
}

///|
test "the sheet follows the root like the geometry" {
  let sheet = (svg : String) => {
    @svg.read(@utf8.encode(svg)).sheet.map(s => "\{p(s.0)} \{p(s.1)}")
  }
  assert_eq(
    sheet("<svg width=\"100mm\" height=\"50mm\" viewBox=\"0 0 200 100\"/>"),
    Some("0,-50 100,0"),
  )
  assert_eq(
    sheet("<svg viewBox=\"10 20 200 100\"/>"),
    Some("0,\{n(-100.0 * pixel)} \{n(200.0 * pixel)},0"),
  )
  assert_eq(sheet("<svg width=\"30mm\" height=\"20mm\"/>"), Some("0,-20 30,0"))
  assert_eq(sheet("<svg><rect width=\"3\" height=\"4\"/></svg>"), None)
  assert_eq(sheet("<svg viewBox=\"0 0 0 10\"/>"), None)
  assert_eq(
    sheet("<svg width=\"20mm\" height=\"10mm\" viewBox=\"0 0 10 10\"/>"),
    Some("5,-10 15,0"),
  )
}

///|
test "the root fits its viewBox as preserveAspectRatio says" {
  for
    row in [
      ("", "line 5,0 15,-10"),
      (" preserveAspectRatio=\"xMinYMin\"", "line 0,0 10,-10"),
      (" preserveAspectRatio=\"xMidYMid slice\"", "line 0,5 20,-15"),
      (" preserveAspectRatio=\"none\"", "line 0,0 20,-10"),
    ] {
    assert_eq(
      read(
        "<svg width=\"20mm\" height=\"10mm\" viewBox=\"0 0 10 10\"\{row.0}><line x1=\"0\" y1=\"0\" x2=\"10\" y2=\"10\"/></svg>",
      ),
      [row.1],
    )
  }
}

///|
test "a root with a width or a height alone takes the other from its viewBox" {
  let line = "<line x1=\"0\" y1=\"0\" x2=\"200\" y2=\"100\"/>"
  for
    size in [
      "width=\"100mm\"", "height=\"50mm\"", "width=\"3.937007874015748in\"", "width=\"377.9527559055118\"",
    ] {
    assert_eq(read("<svg \{size} viewBox=\"0 0 200 100\">\{line}</svg>"), [
      "line 0,0 100,-50",
    ])
  }
  for size in ["width=\"100%\"", ""] {
    assert_eq(read("<svg \{size} viewBox=\"0 0 200 100\">\{line}</svg>"), [
      "line 0,0 \{n(200.0 * pixel)},\{n(-100.0 * pixel)}",
    ])
  }
  // The product of a length and a side would be too large.
  for size in ["width=\"100mm\"", "height=\"100mm\""] {
    assert_eq(
      read(
        "<svg \{size} viewBox=\"0 0 1e308 1e308\"><line x1=\"0\" y1=\"0\" x2=\"1e308\" y2=\"1e308\"/></svg>",
      ),
      ["line 0,0 100,-100"],
    )
  }
  assert_eq(
    read(
      "<svg width=\"100mm\" height=\"100mm\" viewBox=\"0 0 200 100\">\{line}</svg>",
    ),
    ["line 0,-25 100,-75"],
  )
}

///|
test "damaged files are read or refused" {
  let good =
    #|<svg xmlns="http://www.w3.org/2000/svg" width="100mm" height="50mm" viewBox="0 0 100 50"><g transform="translate(10 5)"><rect x="1" y="2" width="3" height="4"/><path d="M0 0 L5 5 Z"/></g></svg>
  let cases = [
    "",
    "<svg",
    "<svg><",
    "<svg><path d=",
    "<svg><path d='M 1 1 L'/></svg>",
    "<svg><path d='M nan nan L inf inf'/></svg>",
    "<svg><path d='M 1e400 1e400 L 1 1'/></svg>",
    "<svg><rect width='-1' height='-1'/></svg>",
    "<svg><use href='#a'/><g id='a'><use href='#a'/></g></svg>",
    "<svg>\{"<g>".repeat(300)}\{"</g>".repeat(300)}</svg>",
    "<svg>\{"<g>".repeat(300)}</svg>",
    "<svg><![CDATA[<g>]]></svg>",
    "<?xml version='1.0'?><!DOCTYPE svg [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><svg>&x;</svg>",
    "<!DOCTYPE svg [<!ENTITY x '",
    "<svg><path d='\{"L 1 1 ".repeat(20000)}'/></svg>",
  ]
  for cut in 0..<good.length() {
    cases.push(good[:cut].to_owned())
  }
  for text in cases {
    refused(text) |> ignore
    @svg.nothing_drawn(@utf8.encode(text)) |> ignore
  }
  // The names an own document type gives are not looked up.
  assert_eq(
    read(
      "<!DOCTYPE svg [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><svg><text>a&x;b</text></svg>",
    ),
    ["text ab 0,0 \{n(16.0 * pixel * 0.7)}"],
  )
}

///|
test "shapes, paths and units" {
  let made = sized(
    "<rect x=\"10\" y=\"10\" width=\"20\" height=\"10\"/><circle cx=\"50\" cy=\"25\" r=\"5\"/><g transform=\"translate(70 0)\"><path d=\"M0 0 C 10 0 10 10 20 10 Q 25 20 30 10 A 5 5 0 0 1 40 10 Z\"/></g><ellipse cx=\"80\" cy=\"40\" rx=\"6\" ry=\"3\"/>",
    height=50,
  )
  assert_eq(made.map(s => s.split(" ").collect()[0].to_owned()), [
    "line", "line", "line", "line", "circle", "spline", "conic", "arc", "line", "ellipse",
  ])
  assert_eq(made[4], "circle 50,-25 5")
  assert_eq(made[9], "ellipse 80,-40 6 3")
  assert_eq(read("<svg><line x1=\"0\" y1=\"0\" x2=\"96\" y2=\"0\"/></svg>"), [
    "line 0,0 25.4,0",
  ])
}

///|
test "arc flags without separators read as flags" {
  let path = (d : String) => sized("<path d=\"\{d}\"/>", width=24, height=24)
  let half = path("M0 0 a5 5 0 0 1 10 0")
  assert_true(half is [a] && a.has_prefix("arc 5,0 "))
  for
    compact in [
      "M0 0a5 5 0 0110 0", "M0 0a5 5 0 01 10 0", "M0 0a5 5 0 0 110 0", "M0 0a5,5,0,0,1,10,0",
    ] {
    assert_eq(path(compact), half)
  }
  assert_eq(path("M0 0a5 5 0 01.5 9"), path("M0 0 a5 5 0 0 1 0.5 9"))
  let circle = path("M21 12a9 9 0 11-18 0 9 9 0 0118 0z")
  assert_eq(circle, path("M21 12 a9 9 0 1 1 -18 0 a9 9 0 0 1 18 0 z"))
  assert_true(circle.all(s => s.has_prefix("arc 12,-12 ")))
}

///|
test "a cubic that is nearly its chord is a line" {
  let path = (d : String, transform : String) => {
    sized("<path transform=\"\{transform}\" d=\"\{d}\"/>", width=10, height=10)
  }
  assert_eq(path("M1 1 C1 1 1 1 1 1", ""), [])
  let flat = "M0 0 C1 0.000005 2 0.000005 3 0"
  assert_eq(path(flat, ""), ["line 0,0 3,0"])
  assert_eq(path(flat, "scale(10)"), ["spline 4 true 3"])
  assert_eq(path("M0 0 C1 0.0005 2 0.0005 3 0", ""), ["spline 4 true 3"])
  assert_eq(path("M0 0 C10 10 -10 10 0 0", ""), ["spline 4 true 3"])
  // One that turns back on itself is kept and named: a body from it fails.
  let drawing = @svg.read(
    @utf8.encode(
      "<svg width=\"10mm\" height=\"10mm\" viewBox=\"0 0 10 10\"><path d=\"M0 0 L0 5 M0 0 C-10 0 20 0 1 0 M0 3 C-10 3 20 3 1 3\"/></svg>",
    ),
  )
  assert_eq(drawing.geoms.map(say), [
    "line 0,0 0,-5", "spline 4 true 3", "spline 4 true 3",
  ])
  assert_eq(drawing.warnings.length(), 2)
  assert_true(
    drawing.warnings[1].has_prefix(
      "curve 3 of the drawing, from (0.0000, -3.0000) to (1.0000, -3.0000) mm, bends",
    ),
  )
}

///|
test "a drawing with nothing to import says why" {
  let why = (svg : String) => @svg.nothing_drawn(@utf8.encode(svg))
  let picture = "<svg><defs><pattern id=\"p\"><use href=\"#i\"/></pattern><image id=\"i\" width=\"64\" height=\"64\"/></defs><rect width=\"0\" height=\"0\"/></svg>"
  assert_eq(read(picture), [])
  assert_true(
    why(picture).contains("embedded picture") && why(picture).contains("Canvas"),
  )
  assert_true(
    why("<svg><use href=\"shapes.svg#logo\"/></svg>").contains("another file"),
  )
  assert_true(
    why("<html><body>Not found</body></html>").contains("not an SVG drawing"),
  )
  assert_true(why("<svg><g/></svg>").contains("no shapes"))
}

///|
test "a file in UTF-16 or with a mark is read, a packed one is refused" {
  let square = "<svg><rect width=\"10\" height=\"10\"/></svg>"
  let plain = @utf8.encode(square)
  let little = Buffer()
  let big = Buffer()
  little.write_bytesview(b"\xFF\xFE")
  big.write_bytesview(b"\xFE\xFF")
  for byte in plain {
    little.write_byte(byte)
    little.write_byte(0)
    big.write_byte(0)
    big.write_byte(byte)
  }
  let marked = Buffer()
  marked.write_bytesview(b"\xEF\xBB\xBF")
  marked.write_bytesview(plain)
  for bytes in [little.to_bytes(), big.to_bytes(), marked.to_bytes(), plain] {
    assert_eq(@svg.read(@svg.text_of(bytes)).geoms.length(), 4)
  }
  let packed = try {
    @svg.text_of(b"\x1F\x8B\x08\x00\x00\x00") |> ignore
    ""
  } catch {
    e => e.message()
  }
  assert_true(packed.contains("gzip"))
  for bytes in [b"\xFF\xFE\x3C", b"\xFE\xFF\xD8\x00", b""] {
    @svg.text_of(bytes) |> ignore
  }
}

///|
test "a rectangle with corner radii has round corners" {
  let round = [
    "line 15,-10 45,-10", "arc 45,-15 50,-15 45,-10", "line 50,-15 50,-25", "arc 45,-25 45,-30 50,-25",
    "line 45,-30 15,-30", "arc 15,-25 10,-25 15,-30", "line 10,-25 10,-15", "arc 15,-15 15,-10 10,-15",
  ]
  for
    radii in [
      "rx=\"5\"", "ry=\"5\"", "rx=\"5\" ry=\"5\"", "rx=\"5%\" ry=\"10%\"",
    ] {
    assert_eq(
      sized(
        "<rect x=\"10\" y=\"10\" width=\"40\" height=\"20\" \{radii}/>",
        height=50,
      ),
      round,
    )
  }
  assert_eq(
    bare(
      "<rect x=\"10mm\" y=\"10mm\" width=\"40mm\" height=\"20mm\" rx=\"5mm\"/>",
    ),
    round,
  )
  assert_eq(
    bare(
      "<rect x=\"1cm\" y=\"1cm\" width=\"4cm\" height=\"2cm\" rx=\"0.5cm\" ry=\"5mm\"/>",
    ),
    round,
  )
  // Half the sides leave none of them straight.
  let circle = sized(
    "<rect x=\"10\" y=\"10\" width=\"20\" height=\"20\" rx=\"10\"/>",
  )
  assert_eq(circle.length(), 4)
  assert_true(circle.all(s => s.has_prefix("arc 20,-20 ")))
  // More than half a side is half of it.
  let long = sized(
    "<rect x=\"10\" y=\"10\" width=\"40\" height=\"20\" rx=\"30\" ry=\"4\"/>",
  )
  assert_eq(long.filter(s => s.has_prefix("line")), [
    "line 50,-14 50,-26", "line 10,-26 10,-14",
  ])
  for radii in ["", "rx=\"0\" ry=\"5\"", "rx=\"5\" ry=\"0\"", "rx=\"-5\""] {
    assert_eq(
      sized("<rect x=\"10\" y=\"10\" width=\"40\" height=\"20\" \{radii}/>"),
      [
        "line 10,-10 50,-10", "line 50,-10 50,-30", "line 50,-30 10,-30", "line 10,-30 10,-10",
      ],
    )
  }
}

///|
test "what a file only defines or hides is not drawn" {
  let ring = "<circle cx=\"20\" cy=\"20\" r=\"10\"/>"
  for
    body in [
      "",
      "<defs><clipPath id=\"c\">\{ring}</clipPath></defs>",
      "<defs><mask id=\"m\">\{ring}</mask></defs>",
      "<defs><symbol id=\"s\">\{ring}</symbol></defs>",
      "<defs>\{ring}<text x=\"1\" y=\"1\">A</text></defs>",
      "<clipPath id=\"c\"><g>\{ring}</g></clipPath>",
      "<marker id=\"k\"><path d=\"M0 0 L5 5\"/></marker><pattern id=\"p\"><line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\"/></pattern>",
      "<circle cx=\"20\" cy=\"20\" r=\"10\" style=\"display:none\"/>",
      "<circle cx=\"20\" cy=\"20\" r=\"10\" style=\"fill: red; display : none !important\"/>",
      "<g display=\"none\">\{ring}<g><line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\"/></g></g>",
      "<g transform=\"scale(1e308)\" display=\"none\"><circle r=\"5\"/></g>",
    ] {
    assert_eq(sized(body), [])
  }
  assert_eq(
    sized(
      "<defs><circle r=\"1\"/></defs><g style=\"display:inline\">\{ring}</g>",
    ),
    ["circle 20,-20 10"],
  )
}

///|
test "hidden things are not drawn, and what they hold can show again" {
  let ring = (more : String) => "<circle cx=\"20\" cy=\"20\" r=\"10\" \{more}/>"
  let defs = "<defs><circle id=\"d\" cx=\"20\" cy=\"20\" r=\"10\"/></defs>"
  for
    body in [
      ring("visibility=\"hidden\""),
      ring("style=\"fill: red; visibility : collapse\""),
      "<g visibility=\"hidden\">\{ring("visibility=\"visible\" style=\"visibility:inherit\"")}</g>",
      ring("style=\"visibility:visible;visibility:hidden;visibility:nonsense\""),
      "<g visibility=\"hidden\">\{ring("")}<g><line x1=\"0\" y1=\"0\" x2=\"5\" y2=\"5\"/></g></g>",
      ring("visibility=\"visible\" style=\"visibility:hidden\""),
      "\{defs}<use href=\"#d\" visibility=\"hidden\"/>",
      "<text x=\"1\" y=\"1\" visibility=\"hidden\">A</text>",
    ] {
    assert_eq(sized(body), [])
  }
  for
    body in [
      "<g visibility=\"hidden\">\{ring("visibility=\"visible\"")}</g>",
      ring("visibility=\"inherit\""),
      ring("style=\"visibility:hidden;visibility:inherit\""),
      ring("style=\"visibility:visible!important;visibility:hidden\""),
      "<g visibility=\"hidden\">\{ring("style=\"visibility:hidden;visibility:visible !important\"")}</g>",
      "\{defs}<g visibility=\"hidden\"><use href=\"#d\" visibility=\"visible\"/></g>",
      "<g style=\"visibility:hidden\"><g>\{ring("style=\"visibility:visible\"")}</g></g>",
    ] {
    assert_eq(sized(body), ["circle 20,-20 10"])
  }
}

///|
test "a text keeps the characters its references stand for" {
  let texts = (body : String) => {
    @svg.read(@utf8.encode("<svg>\{body}</svg>")).geoms.filter_map(g => {
      match g {
        Text(text~, ..) => Some(text)
        _ => None
      }
    })
  }
  for
    row in [
      ("<text>R&amp;D &lt;1&gt;</text>", ["R&D <1>"]),
      ("<text>&#65;B&#x43; d &quot;e&apos;</text>", ["ABC d \"e'"]),
      ("<text>&lt;</text>", ["<"]),
      ("<text><![CDATA[x < y]]></text>", ["x < y"]),
      ("<text>a<!-- not text -->b</text>", ["ab"]),
      ("<text><tspan>5 &#xB5;m</tspan></text>", ["5 \u{b5}m"]),
      ("<text>a&unknown;b</text>", ["ab"]),
      ("<text>\n   Hi there \n</text>", ["Hi there"]),
      ("<text>a<tspan>b</tspan>c</text>", ["a"]),
      ("<text> <tspan>ab</tspan><tspan>cd</tspan></text>", ["ab"]),
      ("<text></text><desc>made by hand</desc>", []),
      ("<text x=\"5\"/><g><title>a group</title></g>", []),
      ("<text> </text><text>second</text>", ["second"]),
      ("<text><tspan display=\"none\">&amp;</tspan>shown</text>", ["shown"]),
      (
        "<text><tspan display=\"none\">hidden</tspan>shown &amp; read</text>",
        ["shown & read"],
      ),
      (
        "<text>\{" ".repeat(200000)}\{"<tspan/>".repeat(20000)}late</text>",
        ["late"],
      ),
    ] {
    assert_eq(texts(row.0), row.1)
  }
  assert_eq(
    sized(
      "<text x=\"2\" y=\"3\" font-size=\"1\">&gt;</text>",
      width=10,
      height=10,
    ),
    ["text > 2,-3 0.7"],
  )
}

///|
test "what a file draws through a reference is drawn where it stands" {
  let defs = "<defs><path id=\"drawn\" d=\"M0 0 L10 10\"/><circle id=\"only\" cx=\"50\" cy=\"50\" r=\"5\"/></defs>"
  assert_eq(
    sized("\{defs}<g><use xlink:href=\"#drawn\" x=\"20\" y=\"30\"/></g>"),
    ["line 20,-30 30,-40"],
  )
  assert_eq(sized("\{defs}<use href=\"#drawn\"/>"), ["line 0,0 10,-10"])
  assert_eq(
    sized(
      "\{defs}<g transform=\"translate(10 20)\"><use xlink:href=\"#drawn\"/></g>",
    ),
    ["line 10,-20 20,-30"],
  )
  assert_eq(
    sized(
      "<defs><g id=\"group\"><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\"/></g></defs><use xlink:href=\"#group\"/>",
    ).length(),
    4,
  )
  assert_eq(sized(defs), [])
  assert_eq(sized("<use xlink:href=\"#nowhere\"/>"), [])
  assert_eq(
    sized(
      "<defs><path id=\"hidden\" display=\"none\" d=\"M0 0 L10 10\"/></defs><use xlink:href=\"#hidden\"/>",
    ),
    [],
  )
  assert_eq(
    sized(
      "<defs><g id=\"loop\"><use xlink:href=\"#loop\"/><path d=\"M0 0 L1 1\"/></g></defs><use xlink:href=\"#loop\"/>",
    ),
    ["line 0,0 1,-1"],
  )
  assert_true(
    refused(
      "<svg><defs><path id=\"big\" transform=\"scale(1e308)\" d=\"M0 0 L10 10\"/></defs><use href=\"#big\"/></svg>",
    ).contains("out of range"),
  )
}

///|
test "references and files that nest too deeply are refused" {
  let chain = (n : Int32) => {
    let defs = StringBuilder()
    for i in 1..<n {
      defs.write_string("<g id=\"d\{i}\"><use href=\"#d\{i + 1}\"/></g>")
    }
    defs.write_string("<g id=\"d\{n}\"><path d=\"M0 0 L1 1\"/></g>")
    "<svg><defs>\{defs}</defs><use href=\"#d1\"/></svg>"
  }
  assert_eq(read(chain(16)).length(), 1)
  assert_true(refused(chain(17)).contains("too complex"))
  assert_true(
    refused("<svg><use href=\"#nowhere\"/>\{"<g>".repeat(266)}</svg>").contains(
      "to index its references",
    ),
  )
}

///|
test "references that draw a large part again and again are refused" {
  let pad = "a".repeat(1 << 20)
  let doc = (uses : Int32) => {
    "<svg><defs><g id=\"big\"><!--\{pad}--><path d=\"M0 0 L10 10\"/></g></defs>\{"<use href=\"#big\"/>".repeat(uses)}</svg>"
  }
  assert_eq(read(doc(2)).length(), 2)
  assert_true(refused(doc(257)).contains("too complex"))
}

///|
test "a symbol that a reference points at is drawn though it hides itself" {
  let symbol = "<defs><symbol id=\"s\" display=\"none\"><path d=\"M0 0 L10 10\"/></symbol></defs>"
  assert_eq(sized("\{symbol}<use href=\"#s\"/>"), ["line 0,0 10,-10"])
  assert_eq(sized("\{symbol}<use href=\"#s\" display=\"none\"/>"), [])
  assert_eq(
    sized(
      "<defs><symbol id=\"s\"><path d=\"M0 0 L10 10\" display=\"none\"/><path d=\"M0 0 L5 5\"/></symbol></defs><use href=\"#s\"/>",
    ),
    ["line 0,0 5,-5"],
  )
}

///|
test "a reference without a size fills the viewport it stands in" {
  let symbol = "<defs><symbol id=\"s\" viewBox=\"0 0 10 10\"><path d=\"M0 0 L10 0\"/></symbol></defs>"
  let length = (use_ : String) => {
    match
      @svg.read(
        @utf8.encode(
          "<svg width=\"100mm\" height=\"100mm\" viewBox=\"0 0 100 100\">\{symbol}\{use_}</svg>",
        ),
      ).geoms {
      [Line(a, b)] => n(far(a, b))
      _ => "not a line"
    }
  }
  assert_eq(length("<use href=\"#s\"/>"), "100")
  assert_eq(length("<use href=\"#s\" width=\"50%\"/>"), "50")
  assert_eq(length("<use href=\"#s\" width=\"20\" height=\"20\"/>"), "20")
  // A box or a `viewBox` of no size holds nothing.
  assert_eq(sized("\{symbol}<use href=\"#s\" width=\"0\" height=\"10\"/>"), [])
  assert_eq(
    sized(
      "<defs><symbol id=\"t\" viewBox=\"0 0 0 10\"><path d=\"M0 0 L10 10\"/></symbol></defs><use href=\"#t\"/>",
    ),
    [],
  )
}

///|
test "a shape keeps the units its lengths are given in" {
  assert_eq(bare("<circle cx=\"50mm\" cy=\"30mm\" r=\"20mm\"/>"), [
    "circle 50,-30 20",
  ])
  assert_eq(bare("<line x1=\"1cm\" y1=\"0\" x2=\"1in\" y2=\"72pt\"/>"), [
    "line 10,0 25.4,-25.4",
  ])
  let top = n(-25.4 / 3.0)
  assert_eq(
    bare("<rect x=\"1cm\" y=\"2pc\" width=\"100mm\" height=\"96px\"/>")[0],
    "line 10,\{top} 110,\{top}",
  )
  assert_eq(bare("<ellipse cx=\"1in\" cy=\"0\" rx=\"20mm\" ry=\"10mm\"/>"), [
    "ellipse 25.4,0 20 10",
  ])
  assert_eq(bare("<text x=\"10mm\" y=\"20mm\" font-size=\"10mm\">A</text>"), [
    "text A 10,-20 7",
  ])
  assert_eq(
    bare(
      "<defs><symbol id=\"s\" viewBox=\"0 0 10 10\"><path d=\"M0 0 L10 0\"/></symbol></defs><use href=\"#s\" x=\"10mm\" y=\"1cm\" width=\"50mm\" height=\"50mm\"/>",
    ),
    ["line 10,-10 60,-10"],
  )
  for x in ["96", "96px", " 96 ", "9.6e1"] {
    assert_eq(bare("<line x1=\"0\" y1=\"0\" x2=\"\{x}\" y2=\"0\"/>"), [
      "line 0,0 25.4,0",
    ])
  }
  assert_eq(
    read(
      "<svg width=\"100mm\" height=\"100mm\" viewBox=\"0 0 50 50\"><circle cx=\"25\" cy=\"25\" r=\"1in\"/></svg>",
    ),
    ["circle 50,-50 192"],
  )
  assert_eq(
    read(
      "<svg><line x1=\"0\" y1=\"0\" x2=\"1in\" y2=\"0\"/><line x1=\"0\" y1=\"0\" x2=\"0\" y2=\"72\"/></svg>",
      dpi=72.0,
    ),
    ["line 0,0 25.4,0", "line 0,0 0,-25.4"],
  )
  let wide = (body : String) => sized(body, width=200)
  assert_eq(
    wide("<rect x=\"25%\" y=\"50%\" width=\"50%\" height=\"50%\"/>")[:2].to_owned(),
    ["line 50,-50 150,-50", "line 150,-50 150,-100"],
  )
  assert_eq(
    sized("<circle cx=\"50%\" cy=\"50%\" r=\"50%\"/>", width=300, height=400),
    ["circle 150,-200 \{n(250.0 / 2.0.sqrt())}"],
  )
  let all = "<line x1=\"0\" y1=\"0\" x2=\"100%\" y2=\"100%\"/>"
  assert_eq(wide("<svg width=\"100\" height=\"50\">\{all}</svg>\{all}"), [
    "line 0,0 100,-50", "line 0,0 200,-100",
  ])
  assert_eq(wide("<svg width=\"25%\" height=\"50%\"><svg>\{all}</svg></svg>"), [
    "line 0,0 50,-50",
  ])
}

///|
test "a nested drawing stands in the box it gives itself" {
  let wide = (body : String) => sized(body, width=200)
  let line = "<line x1=\"0\" y1=\"0\" x2=\"10\" y2=\"10\"/>"
  for
    row in [
      (
        "<svg x=\"10\" y=\"20\" width=\"40\" height=\"40\" viewBox=\"0 0 10 10\">\{line}</svg>",
        ["line 10,-20 50,-60"],
      ),
      (
        "<svg width=\"40\" height=\"20\" viewBox=\"0 0 10 10\"><line x1=\"0\" y1=\"0\" x2=\"10\" y2=\"0\"/></svg>",
        ["line 10,0 30,0"],
      ),
      (
        "<svg x=\"50%\" width=\"10\" height=\"10\" viewBox=\"5 5 10 10\"><line x1=\"5\" y1=\"5\" x2=\"15\" y2=\"5\"/></svg>",
        ["line 100,0 110,0"],
      ),
      (
        "<svg x=\"10\" y=\"10\"><svg x=\"5\" y=\"5\"><line x1=\"0\" y1=\"0\" x2=\"1\" y2=\"0\"/></svg></svg>",
        ["line 15,-15 16,-15"],
      ),
      (
        "<svg x=\"10\" y=\"20\" width=\"40\" height=\"40\" viewBox=\"0 0 10 10\"/>\{line}",
        ["line 0,0 10,-10"],
      ),
      ("<svg width=\"0\" height=\"40\">\{line}</svg>", []),
      ("<svg width=\"40\" height=\"40\" viewBox=\"0 0 0 10\">\{line}</svg>", []),
    ] {
    assert_eq(wide(row.0), row.1)
  }
}

///|
test "a nested viewBox is fitted as preserveAspectRatio says" {
  let nested = (ratio : String) => {
    sized(
      "<svg width=\"40\" height=\"20\" viewBox=\"0 0 10 10\" preserveAspectRatio=\"\{ratio}\"><line x1=\"0\" y1=\"5\" x2=\"10\" y2=\"10\"/></svg>",
      width=200,
    )
  }
  for
    row in [
      ("none", "line 0,-10 40,-20"),
      ("xMinYMid meet", "line 0,-10 20,-20"),
      ("xMidYMid", "line 10,-10 30,-20"),
      ("xMaxYMin", "line 20,-10 40,-20"),
      ("defer xMaxYMax meet", "line 20,-10 40,-20"),
      ("xMidYMin slice", "line 0,-20 40,-40"),
      ("xMidYMid slice", "line 0,-10 40,-30"),
      ("xMinYMax slice", "line 0,0 40,-20"),
      ("", "line 10,-10 30,-20"),
      ("stretch", "line 10,-10 30,-20"),
      ("xMidYMid fit", "line 10,-10 30,-20"),
      ("xmidymid", "line 10,-10 30,-20"),
      ("none meet slice", "line 10,-10 30,-20"),
      ("defer defer none", "line 10,-10 30,-20"),
    ] {
    assert_eq(nested(row.0), [row.1])
  }
  assert_eq(
    sized(
      "<svg width=\"40\" height=\"20\" viewBox=\"0 0 10 10\" preserveAspectRatio=\"none\"><text x=\"1\" y=\"5\" font-size=\"1\">A</text></svg>",
      width=200,
    ),
    ["text A 4,-10 1.4"],
  )
  assert_eq(
    sized(
      "<defs><symbol id=\"s\" viewBox=\"0 0 10 10\" preserveAspectRatio=\"none\"><path d=\"M0 0 L10 10\"/></symbol></defs><use href=\"#s\" width=\"20\" height=\"10\"/>",
    ),
    ["line 0,0 20,-10"],
  )
}

///|
test "skewed text keeps its height above the baseline" {
  for transform in ["", "skewX(45)", "matrix(1e-10 0 0 1 0 0)"] {
    let made = sized(
      "<text x=\"1\" y=\"5\" font-size=\"1\" transform=\"\{transform}\">A</text>",
    )
    assert_true(made is [text] && text.has_suffix(" 0.7"))
  }
}

///|
test "what is scaled past all numbers is refused" {
  for
    body in [
      "<g transform=\"scale(1e308)\"><circle r=\"5\"/></g>", "<g transform=\"scale(1e308)\"><g transform=\"scale(1e308)\"></g></g>",
      "<g transform=\"scale(1e308)\"><rect width=\"5\" height=\"5\"/></g>", "<g transform=\"scale(1e308)\"><path d=\"M0 0 C 1 1 2 2 5 5\"/></g>",
      "<g transform=\"matrix(1e308 0 0 1e308 1e308 1e308)\"><line x1=\"1\" y1=\"1\" x2=\"5\" y2=\"5\"/></g>",
      "<g transform=\"scale(1e308)\"><text x=\"0\" y=\"0\" font-size=\"16\">A</text></g>",
    ] {
    assert_true(
      refused(
        "<svg viewBox=\"0 0 100 100\" width=\"100mm\" height=\"100mm\">\{body}</svg>",
      ).contains("out of range"),
    )
  }
  assert_eq(sized("<g transform=\"scale(1e6)\"><circle r=\"5\"/></g>"), [
    "circle 0,0 5000000",
  ])
}

///|
test "a template's fields keep their blanks, and texts with more runs are counted" {
  let doc = (body : String) => {
    @utf8.encode(
      "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:freecad=\"f\">\{body}</svg>",
    )
  }
  let body =
    #|<text x="0" y="0" data-field=" " freecad:editable="title">T</text><text x="0" y="5" data-field="project"/><text x="0" y="9" data-field="date"></text><text x="0" y="12">ACME <tspan>LTD</tspan></text><text x="0" y="15"><tspan>A</tspan><tspan>B</tspan></text><text x="0" y="18"><tspan display="none">x</tspan>one</text><text x="0" y="21">C<tspan>&amp;</tspan></text><text x="0" y="24">D<tspan>&#x20;</tspan></text>
  let made = @svg.read_template(doc(body))
  assert_eq(
    made.drawing.geoms.filter_map(g => {
      if g is Text(text~, ..) {
        Some(text)
      } else {
        None
      }
    }),
    ["T", "", "", "ACME", "A", "one", "C", "D"],
  )
  assert_eq(made.fields, [(0, "title"), (1, "project"), (2, "date")])
  assert_eq(made.unread, 3)
  let blank =
    #|<text x="0" y="5" data-field="project"/><text data-field="date"></text>
  assert_true(@svg.read(doc(blank)).geoms.is_empty())
}
