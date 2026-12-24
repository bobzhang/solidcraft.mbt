///|
/// What a file is refused with, or nothing.
fn refusal(f : () -> Unit raise @design.DesignError) -> String {
  try f() catch {
    e => e.to_string()
  } noraise {
    _ => ""
  }
}

///|
fn text_refusal(text : String) -> String {
  refusal(() => @design.Design::open(@utf8.encode(text)) |> ignore)
}

///|
/// A design as someone may have laid it out by hand: a sketch with a dimension, `d1`,
/// one with an angle, and things nothing here knows about.
let by_hand : String =
  #|{
  #|   "name" : "Pl\u00e4te \" }",  "units": "mm", "format": "solidcraft/98",
  #|   "extra": {"sketch": [1.50, 2e0, "features"], "features": [{"type": "sketch"}]},
  #|   "params": [ {"name": "d1", "expr": "10", "unit": "mm", "model": true},
  #|     {"name":"d2","expr":"45","unit":"deg","model":true},
  #|     {"name": "w", "expr": "2*d1", "unit": "mm"} ],
  #|   "features": [
  #|      {"id": 1, "name": "Base", "type": "sketch", "plane": {"type":"origin","name":"XY"},
  #|         "sketch": {
  #|            "points": [{"id": "origin", "pos": [0, 0], "fixed": true},
  #|              {"id": "p1", "pos": [0.0, 0.0], "fixed": false},
  #|              {"id": "p2", "pos": [10.0, 0.0], "fixed": false}],
  #|            "curves": [{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}],
  #|            "constraints": [{"id": "k1", "type": "length", "l": 0, "value": 10.0, "param": "d1"}],
  #|            "counters": {"p": 2, "l": 1, "k": 1}
  #|         }, "suppressed": false },
  #|      {"id": 2, "name": "Pull", "type": "extrude", "sketch": 1, "extent": {"a": 5.000}},
  #|      {"id": 7, "name": "Lid", "component": 3, "suppressed": true, "type": "sketch",
  #|"sketch": {"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[1,0],"fixed":false},{"id":"p2","pos":[2,1],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false}],"constraints":[{"id":"k1","type":"line_angle","l":0,"value":0.7853981633974483,"param":"d2"}],"counters":{}}}
  #|   ]
  #|}
  #|

///|
fn hand() -> @design.Design raise {
  @design.Design::open(@utf8.encode(by_hand))
}

///|
fn text_of(design : @design.Design) -> String raise {
  @utf8.decode(design.save())
}

///|
/// The value of the constraint `k1`.
fn set_value(sketch : @sketch.Sketch, value : Double) -> Unit {
  for c in sketch.constraints {
    if c.id == "k1" {
      c.set_value(value)
    }
  }
}

///|
test "the sketches of a design are listed" {
  let design = hand()
  debug_inspect(
    design.sketches.map(s => (s.id, s.name, s.component, s.suppressed)),
    content=(
      #|[(1, "Base", 0, false), (7, "Lid", 3, true)]
    ),
  )
  assert_eq(design.format, 98)
  assert_false(design.newer)
  let base = design.sketch(0)
  assert_eq(base.sketch.points.length(), 3)
  assert_eq(base.unknown, [])
  assert_eq(
    refusal(() => design.sketch(2) |> ignore),
    "the design has no sketch 2",
  )
  assert_eq(
    refusal(() => design.sketch(-1) |> ignore),
    "the design has no sketch -1",
  )
}

///|
test "a design nothing was changed in is saved as it was" {
  let bytes = @utf8.encode(by_hand)
  let design = @design.Design::open(bytes)
  assert_eq(design.save(), bytes)
  // The same sketch is no change, though it would be laid out otherwise.
  design.replace(0, design.sketch(0).sketch) |> ignore
  assert_eq(design.save(), bytes)
  // Nor is a change that was taken back.
  let sketch = design.sketch(0).sketch
  sketch.add_point({ x: 3, y: 4, }) |> ignore
  set_value(sketch, 12)
  design.replace(0, sketch) |> ignore
  assert_true(design.save() != bytes)
  design.replace(0, hand().sketch(0).sketch) |> ignore
  assert_eq(design.save(), bytes)
}

///|
test "only what was changed is written again" {
  let design = hand()
  let sketch = design.sketch(0).sketch
  set_value(sketch, 12.5)
  assert_true(sketch.solve().status is Solved)
  design.replace(0, sketch) |> ignore
  let saved = text_of(design)
  // All text before and after the sketch, but for the parameter.
  let sketch_at = by_hand.find("{\n            \"points\"").unwrap()
  let sketch_end = by_hand.find(", \"suppressed\": false }").unwrap()
  let before = by_hand[:sketch_at]
    .to_owned()
    .replace(old="\"expr\": \"10\"", new="\"expr\": \"12.5 mm\"")
  assert_true(saved.has_prefix(before))
  assert_true(saved.has_suffix(by_hand[sketch_end:]))
  inspect(
    saved[before.length():saved.length() - (by_hand.length() - sketch_end)],
    content=(
      #|{
      #|           "points": [
      #|             {
      #|               "id": "origin",
      #|               "pos": [0.0, 0.0],
      #|               "fixed": true
      #|             },
      #|             {
      #|               "id": "p1",
      #|               "pos": [-1.2499999966714446, 0.0],
      #|               "fixed": false
      #|             },
      #|             {
      #|               "id": "p2",
      #|               "pos": [11.25000000332855, 0.0],
      #|               "fixed": false
      #|             }
      #|           ],
      #|           "curves": [
      #|             {
      #|               "id": "l1",
      #|               "type": "line",
      #|               "a": 1,
      #|               "b": 2,
      #|               "construction": false
      #|             }
      #|           ],
      #|           "constraints": [
      #|             {
      #|               "id": "k1",
      #|               "type": "length",
      #|               "l": 0,
      #|               "value": 12.5,
      #|               "param": "d1"
      #|             }
      #|           ],
      #|           "counters": {
      #|             "k": 1,
      #|             "l": 1,
      #|             "p": 2
      #|           }
      #|         }
    ),
  )
  let again = @design.Design::open(design.save())
  assert_true(again.sketch(0).sketch == sketch)
  assert_true(design.sketch(0).sketch == sketch)
}

///|
test "a sketch on one line stays on one line" {
  let design = hand()
  let sketch = design.sketch(1).sketch
  sketch.add_point({ x: 0.5, y: -0.0, }) |> ignore
  // Thirty degrees.
  set_value(sketch, 0.5235987755982988)
  design.replace(1, sketch) |> ignore
  let (old, new) = (
    by_hand.split("\n").to_array(),
    text_of(design).split("\n").to_array(),
  )
  assert_eq(old.length(), new.length())
  let changed = []
  for i in 0..<old.length() {
    if old[i] != new[i] {
      changed.push(new[i].to_owned())
    }
  }
  assert_eq(changed.length(), 2)
  assert_eq(
    changed[0],
    "     {\"name\":\"d2\",\"expr\":\"30 deg\",\"unit\":\"deg\",\"model\":true},",
  )
  assert_true(changed[1].has_prefix("\"sketch\": {\"points\":[{"))
  assert_true(@design.Design::open(design.save()).sketch(1).sketch == sketch)
}

///|
test "line ends and a byte order mark are kept" {
  let text = by_hand.replace_all(old="\n", new="\r\n")
  let bytes = @utf8.encode(text, bom=true)
  let design = @design.Design::open(bytes)
  assert_eq(design.save(), bytes)
  let sketch = design.sketch(0).sketch
  sketch.add_point({ x: 3, y: 4, }) |> ignore
  design.replace(0, sketch) |> ignore
  let saved = design.save()
  assert_true(saved is [.. b"\xEF\xBB\xBF{\r\n", ..])
  let lines = @utf8.decode(saved).split("\n").to_array()
  assert_true(
    lines.iter().take(lines.length() - 1).all(l => l.has_suffix("\r")),
  )
  assert_true(@design.Design::open(saved).sketch(0).sketch == sketch)
}

///|
/// Setting `k1` of the first sketch in `by_hand` with `new` in place of `old`.
fn change_refusal(old : String, new : String, value : Double) -> String raise {
  let text = by_hand.replace(old~, new~)
  assert_true(text != by_hand)
  let design = @design.Design::open(@utf8.encode(text))
  let sketch = design.sketch(0).sketch
  set_value(sketch, value)
  let why = refusal(() => design.replace(0, sketch) |> ignore)
  if why != "" {
    // What is refused changes nothing.
    assert_eq(design.save(), @utf8.encode(text))
  }
  why
}

///|
test "a dimension that something else gives its value is not changed" {
  inspect(
    change_refusal("\"expr\": \"10\"", "\"expr\": \"w / 2\"", 12),
    content="Base: the value of `d1` comes from its formula `w / 2`, so it can't be changed in the sketch",
  )
  inspect(
    change_refusal("\"name\": \"d1\"", "\"name\": \"d9\"", 12),
    content="Base: a dimension has the parameter `d1`, which is not there",
  )
  inspect(
    change_refusal(
      "\"extra\"", "\"configs\": {\"columns\": [{\"param\": \"d1\"}], \"rows\": []}, \"extra\"",
      12,
    ),
    content="Base: the value of `d1` comes from the design's configurations, so it can't be changed in the sketch",
  )
  // Without a change of the value none of this matters.
  assert_eq(change_refusal("\"expr\": \"10\"", "\"expr\": \"w / 2\"", 10), "")
  // A value with a unit is written there too.
  assert_eq(change_refusal("\"expr\": \"10\"", "\"expr\": \"1 cm\"", 12), "")
}

///|
test "two sketches can't give a parameter two values" {
  let text = by_hand
    .replace(old="\"param\":\"d2\"", new="\"param\":\"d1\"")
    .replace(old="\"type\":\"line_angle\"", new="\"type\":\"length\"")
  let design = @design.Design::open(@utf8.encode(text))
  let (a, b) = (design.sketch(0).sketch, design.sketch(1).sketch)
  set_value(a, 12)
  set_value(b, 13)
  design.replace(0, a) |> ignore
  inspect(
    refusal(() => design.replace(1, b) |> ignore),
    content="Lid: Base gives `d1` another value, 12 mm",
  )
  set_value(b, 12)
  design.replace(1, b) |> ignore
  assert_true(text_of(design).contains("\"expr\": \"12 mm\""))
}

///|
test "a sketch that would not open again is not taken" {
  let design = hand()
  let sketch = design.sketch(0).sketch
  sketch.points[1].pos = { x: 2.0e9, y: 0, }
  inspect(
    refusal(() => design.replace(0, sketch) |> ignore),
    content="Base: the sketch would not open again: damaged design: the number 2000000000.0 is out of range",
  )
  assert_eq(text_of(design), by_hand)
}

///|
test "what is not known of a sketch is not lost" {
  let text = by_hand.replace(
    old="\"counters\": {\"p\"",
    new="\"glow\": 3, \"next_id\": 4, \"counters\": {\"p\"",
  )
  let design = @design.Design::open(@utf8.encode(text))
  let opened = design.sketch(0)
  assert_eq(opened.unknown, ["glow", "next_id"])
  // Reading it and putting it back is no change.
  design.replace(0, opened.sketch) |> ignore
  opened.sketch.add_point({ x: 3, y: 4, }) |> ignore
  inspect(
    refusal(() => design.replace(0, opened.sketch) |> ignore),
    content="Base: saving it would lose what this version doesn't know: glow",
  )
  // The number that the first designs counted ids in may go.
  let old = @design.Design::open(
    @utf8.encode(text.replace(old="\"glow\": 3, ", new="")),
  )
  old.replace(0, opened.sketch) |> ignore
  assert_false(text_of(old).contains("next_id"))
}

///|
test "a damaged sketch does not keep the others from being read" {
  let text = by_hand.replace(
    old="\"type\": \"length\"",
    new="\"type\": \"girth\"",
  )
  let design = @design.Design::open(@utf8.encode(text))
  assert_true(
    refusal(() => design.sketch(0) |> ignore).has_prefix(
      "Base: damaged design: ",
    ),
  )
  let lid = design.sketch(1).sketch
  assert_true(
    refusal(() => design.replace(0, lid) |> ignore).has_prefix(
      "Base: damaged design: ",
    ),
  )
  lid.add_point({ x: 3, y: 4, }) |> ignore
  design.replace(1, lid) |> ignore
  assert_true(
    text_of(design).contains("\"type\": \"girth\", \"l\": 0, \"value\": 10.0"),
  )
}

///|
test "what is no design is refused" {
  let cases = [
    "",
    "[]",
    "{",
    "{}",
    "{\"a\": 1}",
    "{\"format\": 98, \"features\": []}",
    "{\"format\": \"solidcraft/0\", \"features\": []}",
    "{\"format\": \"solidcraft/9x\", \"features\": []}",
    "{\"format\": \"solidcraft/4294967296\", \"features\": []}",
    "{\"format\": \"solidcraft-drawing/3\", \"features\": []}",
    "{\"format\": \"solidcraft/98\"}",
    "{\"format\": \"solidcraft/98\", \"features\": {}}",
    "{\"format\": \"solidcraft/98\", \"format_pending\": \"a\", \"features\": []}",
    "{\"format\": \"solidcraft/98\", \"features\": [{\"type\": \"sketch\", \"id\": 1, \"name\": \"A\"}]}",
    "{\"format\": \"solidcraft/98\", \"features\": [], \"features\": []}",
    "AC1032",
    "{\"format\": \"solidcraft/98\", \"features\": [], \"x\": " +
    "[".repeat(200) +
    "]".repeat(200) +
    "}",
  ]
  debug_inspect(
    cases.map(text_refusal),
    content=(
      #|[
      #|  "not a SolidCraft design: Unexpected end of file",
      #|  "not a SolidCraft design (expected a JSON object)",
      #|  "not a SolidCraft design: Unexpected end of file",
      #|  "not a SolidCraft design",
      #|  "not a SolidCraft design",
      #|  "not a SolidCraft design (format is not a string)",
      #|  "not a SolidCraft design (format 0)",
      #|  "not a SolidCraft design (format `solidcraft/9x`)",
      #|  "not a SolidCraft design (format `solidcraft/4294967296`)",
      #|  "this file is a SolidCraft drawing, not a design: give it a .scdwg name and open that (the design it draws opens with it)",
      #|  "damaged design: `features` is not a list",
      #|  "damaged design: `features` is not a list",
      #|  "damaged design: `format_pending` is not a short list of names",
      #|  "damaged design: feature 1 is not a whole sketch",
      #|  "not a SolidCraft design: Duplicate key \"features\" at line 1, column 44",
      #|  "this is a DWG file, which SolidCraft can't read",
      #|  "not a SolidCraft design: nested too deeply",
      #|]
    ),
  )
  assert_eq(
    refusal(() => @design.Design::open(b"{\"name\": \"\xFF\"}") |> ignore),
    "design file is not UTF-8 JSON",
  )
}

///|
/// The format of a design and whether it is a newer one.
fn format_of(format : String, pending : String) -> (UInt32, Bool) raise {
  let design = @design.Design::open(
    @utf8.encode(
      "{\"format\": \{format}, \"format_pending\": \{pending}, \"features\": []}",
    ),
  )
  (design.format, design.newer)
}

///|
test "newer and older designs" {
  assert_eq(format_of("\"solidcraft/1\"", "[]"), (1, false))
  assert_eq(format_of("\"solvecraft/7\"", "[]"), (7, false))
  // Beside an older format the list means nothing here.
  assert_eq(format_of("\"solidcraft/98\"", "[\"some-change\"]"), (98, false))
  assert_eq(format_of("\"solidcraft/100\"", "[\"rib-new-body\"]"), (100, false))
  assert_eq(format_of("\"solidcraft/100\"", "[\"some-change\"]"), (100, true))
  assert_eq(format_of("\"solidcraft/101\"", "[]"), (101, true))
  // The first ones had no format.
  let design = @design.Design::open(b"{\"name\": \"\", \"features\": []}")
  assert_eq(design.format, 1)
}

///|
/// In a design of `format`: two 3D curves, one that a link projected onto a surface,
/// without the space of their coordinates.
fn old_wires(format : Int32) -> String raise {
  let text =
    #|"features": [{"id": 1, "name": "S", "type": "sketch", "sketch": {
    #|"points": [{"id": "origin", "pos": [0, 0], "fixed": true}], "curves": [], "constraints": [],
    #|"links": [{"id": "j1", "kind": "project", "source": {"type": "on_surface"}}],
    #|"wires": [{"id": "w1", "pts": [[0, 0, 0], [1, 0, 0]], "link": "j1"}, {"id": "w2", "pts": [[0, 0, 0], [1, 0, 0]]}]
    #|}}]}
  let design = @design.Design::open(
    @utf8.encode("{\"format\": \"solidcraft/\{format}\", \{text}"),
  )
  let sketch = design.sketch(0).sketch
  sketch.add_point({ x: 3, y: 4, }) |> ignore
  design.replace(0, sketch) |> ignore
  let saved = text_of(design)
  let after = saved.split("\"space\": ").to_array()[1:]
  after.map(s => s[:s.find("\n").unwrap()].to_owned()).join(" ")
}

///|
test "3D curves from before format 10 say where they are" {
  inspect(
    old_wires(9),
    content=(
      #|"component" "world"
    ),
  )
  inspect(old_wires(10), content="")
}

///|
/// The names and bytes in a package.
fn parts(bytes : Bytes) -> Array[(String, Bytes)] raise {
  let archive = @zip.Archive::open(bytes)
  archive.entries.map(e => (e.name, archive.read(e, 100000)))
}

///|
test "a design that SolidCraft saved" {
  let bytes = unhex(revolve)
  let design = @design.Design::open(bytes)
  assert_eq(design.format, 36)
  assert_eq(design.save(), bytes)
  let opened = design.sketch(0)
  let sketch = opened.sketch
  set_value(sketch, 30)
  assert_true(sketch.solve().status is Solved)
  design.replace(0, sketch) |> ignore
  let saved = design.save()
  let (old, new) = (parts(bytes), parts(saved))
  assert_eq(new.map(p => p.0), ["container.json", "document.json"])
  assert_eq(new[0].1, old[0].1)
  // Written as the original writes it: the text differs in what was changed alone.
  let old = @utf8.decode(old[1].1)
  let new = @utf8.decode(new[1].1)
  assert_eq(
    new
    .replace(old="\"value\":30.0", new="\"value\":25.0")
    .replace(old="\"expr\":\"30 mm\"", new="\"expr\":\"25\"")[:300],
    old[:300],
  )
  assert_true(
    new.has_suffix(
      old[old.find("\"suppressed\"").unwrap():]
      .to_owned()
      .replace(old="\"expr\":\"25\"", new="\"expr\":\"30 mm\""),
    ),
  )
  guard! sketch.curves[0].kind is Circle(r~, ..)
  assert_true((r - 15).abs() < 1.0e-9)
  assert_true(@design.Design::open(saved).sketch(0).sketch == sketch)
}

///|
fn package_of(files : Array[(String, Bytes)]) -> Bytes raise {
  @zip.write(files.map(f => (f.0, f.1[:])))
}

///|
let marker : Bytes = b"{\"format\":\"solidcraft-container/1\"}"

///|
test "the files of a package beside the design" {
  let document = @utf8.encode(by_hand)
  let kept = [
    ("container.json", marker),
    ("blobs/ab.step", b"ISO-10303-21;".repeat(50)),
    ("plugins/gears/cache/x.bin", b"\x00\x01"),
    ("drawings/1.json", b"{}"),
    ("n\u{e4}me/new.bin", b"later"),
  ]
  let bytes = package_of(
    [
      ("cache/model.json", b"{}"),
      ..kept[:2],
      ("document.json", document),
      ..kept[2:],
      ("cache/thumbnail.png", b"PNG"),
      ("provenance/log.cbor", b"\xA0"),
    ],
  )
  let design = @design.Design::open(bytes)
  assert_eq(design.save(), bytes)
  let sketch = design.sketch(1).sketch
  sketch.add_point({ x: 3, y: 4, }) |> ignore
  design.replace(1, sketch) |> ignore
  let saved = parts(design.save())
  assert_eq(saved.map(p => p.0), [
    "container.json", "blobs/ab.step", "document.json", "plugins/gears/cache/x.bin",
    "drawings/1.json", "n\u{e4}me/new.bin",
  ])
  assert_eq(saved.filter(p => p.0 != "document.json"), kept)
  // By name and without spaces, as the original writes it in a package.
  let text = @utf8.decode(saved[2].1)
  assert_true(
    text.contains(
      "\"sketch\": {\"constraints\":[{\"id\":\"k1\",\"l\":0,\"param\":\"d2\"",
    ),
  )
}

///|
test "a damaged package is refused" {
  let document = @utf8.encode(by_hand)
  let why = files => {
    refusal(() => {
      let bytes = package_of(files) catch {
        _ => raise @design.DesignError::Invalid("test")
      }
      @design.Design::open(bytes) |> ignore
    })
  }
  debug_inspect(
    [
      why([("document.json", document)]),
      why([("container.json", marker)]),
      why([("container.json", b"{"), ("document.json", document)]),
      why([
        ("container.json", b"{\"format\":\"zip/1\"}"),
        ("document.json", document),
      ]),
      why([
        (
          "container.json", b"{\"format\":\"solidcraft-container/1\",\"content\":\"drawing\"}",
        ),
        ("document.json", document),
      ]),
      why([
        (
          "container.json", b"{\"format\":\"solidcraft-container/2\",\"content\":\"song\"}",
        ),
      ]),
      why([("container.json", b" ".repeat(5000)), ("document.json", document)]),
      why([
        ("container.json", marker),
        ("document.json", document),
        ("../up", b""),
      ]),
      why([
        ("container.json", marker),
        ("document.json", document),
        ("a\\b", b""),
      ]),
      why([("container.json", marker), ("document.json", b"\xFF")]),
    ],
    content=(
      #|[
      #|  "design container: missing container.json",
      #|  "design container: missing document.json",
      #|  "design container: Unexpected end of file",
      #|  "design container: unsupported container version",
      #|  "this file is a SolidCraft drawing, not a design: give it a .scdwg name and open that (the design it draws opens with it)",
      #|  "design container: it holds \"song\", which this version doesn't know",
      #|  "design container: `container.json` unpacks to more than 4096 bytes",
      #|  "design container: duplicate or invalid archive entry",
      #|  "design container: duplicate or invalid archive entry",
      #|  "design container: document.json is not UTF-8",
      #|]
    ),
  )
  // A later kind of package that has a design, and the name from before SolidCraft's.
  assert_eq(
    why([
      (
        "container.json", b"{\"format\":\"solidcraft-container/2\",\"content\":\"song\"}",
      ),
      ("document.json", document),
    ]),
    "",
  )
  assert_eq(
    why([
      ("container.json", b"{\"format\":\"solvecraft-container/1\"}"),
      ("document.json", document),
    ]),
    "",
  )
  // Cut short anywhere it is refused.
  let bytes = unhex(revolve)
  for n in 0..<bytes.length() {
    assert_true(
      refusal(() => @design.Design::open(bytes[:n].to_owned()) |> ignore) != "",
    )
  }
}

///|
test "a damaged file is not passed on" {
  let bytes = package_of([
    ("container.json", marker),
    ("document.json", @utf8.encode(by_hand)),
    ("blobs/x.bin", b"abcdefg"),
  ])
  let at = bytes.find(b"abcdefg").unwrap()
  let bad = Bytes::makei(bytes.length(), i => {
    if i == at {
      b'z'
    } else {
      bytes[i]
    }
  })
  let design = @design.Design::open(bad)
  let sketch = design.sketch(0).sketch
  sketch.add_point({ x: 3, y: 4, }) |> ignore
  design.replace(0, sketch) |> ignore
  assert_true(
    refusal(() => design.save() |> ignore).has_prefix("design container: "),
  )
}
