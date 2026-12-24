///|
/// A design with parameters of each kind, laid out by hand: `w` of the user, `d1` and
/// `d2` of the dimensions of a sketch, `d2` with a formula, and a text.
let plate : String =
  #|{
  #|  "format": "solidcraft/98", "name": "Plate", "units": "mm",
  #|  "params": [
  #|    {"name": "w", "expr": "40", "unit": "mm", "comment": "Width", "model": false},
  #|    {"name": "d1", "expr": "w", "unit": "mm", "model": true},
  #|    {"name": "d2", "expr": "w / 2 + 5", "unit": "mm", "model": true},
  #|    {"name": "n", "expr": "3", "unit": "", "model": false}
  #|  ],
  #|  "text_params": [{"name": "Label", "text": "TAG-1"}],
  #|  "features": [
  #|    {"id": 1, "name": "Base", "type": "sketch", "plane": {"type":"origin","name":"XY"}, "sketch":
  #|{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,25],"fixed":false}],"curves":[{"id":"l1","type":"line","a":0,"b":1,"construction":false},{"id":"l2","type":"line","a":1,"b":2,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"vertical","l":1},{"id":"k3","type":"length","l":0,"value":40,"param":"d1"},{"id":"k4","type":"length","l":1,"value":25,"param":"d2"}],"counters":{}}},
  #|    {"id": 2, "name": "Lid", "type": "sketch", "plane": {"type":"origin","name":"XZ"}, "sketch":
  #|{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[7,0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":0,"b":1,"construction":false}],"constraints":[{"id":"k1","type":"horizontal","l":0}],"counters":{}}}
  #|  ]
  #|}

///|
fn opened(text : String) -> @design.Design raise {
  @design.Design::open(@utf8.encode(text))
}

///|
/// The values of the parameters, `name=value` in their units.
fn values(design : @design.Design) -> String raise {
  design
  .parameters()
  .map(p => {
    let value = match (p.text, p.display_value) {
      (Some(text), _) => text
      (None, Some(value)) => value.to_string()
      (None, None) => "?"
    }
    "\{p.name}=\{value}\{if p.text is None { p.unit } else { "" }}"
  })
  .join(" ")
}

///|
/// Where the points of the sketch `i` are.
fn points(design : @design.Design, i : Int32) -> String raise {
  design.sketch(i).sketch.points
  .map(p => {
    let near = x => @math.round(x * 1.0e6) / 1.0e6 + 0.0
    "\{near(p.pos.x)},\{near(p.pos.y)}"
  })
  .join(" ")
}

///|
test "parameters are listed with their values" {
  let design = opened(plate)
  assert_eq(values(design), "w=40mm d1=40mm d2=25mm n=3 Label=TAG-1")
  let rows = design.parameters()
  assert_eq(rows[0].comment, "Width")
  assert_true(rows[0].source is User)
  assert_true(rows[2].source is Dimension)
  assert_eq(rows[2].expression, "w / 2 + 5")
  // Looking changes nothing.
  assert_eq(design.save(), @utf8.encode(plate))
}

///|
test "a changed parameter moves the sketches that read it" {
  let design = opened(plate)
  let followed = design.set_parameter("w", "60")
  assert_true(followed.changed == [0] && followed.left.is_empty())
  assert_eq(values(design), "w=60mm d1=60mm d2=35mm n=3 Label=TAG-1")
  assert_eq(points(design, 0), "0,0 60,0 60,35")
  // The change of the expression, and of the sketch; every other line stays.
  let old = plate.split("\n").to_array()
  let new = @utf8.decode(design.save()).split("\n").to_array()
  assert_eq(new.length(), old.length())
  let changed = []
  for i, line in old {
    if new[i] != line {
      changed.push(i)
    }
  }
  assert_eq(changed, [3, 11])
  assert_eq(
    new[3].to_owned(),
    old[3].to_owned().replace(old="\"40\"", new="\"60\""),
  )
  // And it opens again as it is.
  let again = @design.Design::open(design.save())
  assert_eq(values(again), values(design))
  assert_eq(points(again, 0), "0,0 60,0 60,35")
}

///|
test "parameters are added in the unit of their value" {
  let design = opened(plate)
  design.set_parameter("h", "12") |> ignore
  design.set_parameter("a", "30 deg", comment="Tilt") |> ignore
  design.set_parameter("r", "w / h") |> ignore
  design.set_parameter("t", "0.5", unit="in") |> ignore
  assert_eq(
    values(design),
    "w=40mm d1=40mm d2=25mm n=3 h=12mm a=30deg r=3.33333333333 t=0.5in Label=TAG-1",
  )
  let text = @utf8.decode(design.save())
  assert_true(
    text.contains(
      "\"n\", \"expr\": \"3\", \"unit\": \"\", \"model\": false},\n    {\"name\":\"h\",\"expr\":\"12\",\"unit\":\"mm\",\"model\":false},\n    {\"name\":\"a\",\"expr\":\"30 deg\",\"unit\":\"deg\",\"comment\":\"Tilt\",\"model\":false}",
    ),
  )
}

///|
/// Refused with this, and nothing changed.
fn refused(
  text : String,
  change : (@design.Design) -> Unit raise @design.DesignError,
  why : String,
) -> Unit raise {
  let design = opened(text)
  let said = try change(design) catch {
    Invalid(why) => why
  } noraise {
    _ => ""
  }
  assert_eq(said, why)
  assert_eq(design.save(), @utf8.encode(text))
}

///|
test "refused changes leave the design as it was" {
  let set = (name, expr) => {
    (design : @design.Design) => design.set_parameter(name, expr) |> ignore
  }
  refused(plate, set("w", "2 *"), "parameter `w`: unexpected end of expression")
  refused(plate, set("w", " "), "empty expression")
  refused(plate, set("w", "x".repeat(4097)), "expression too long")
  refused(
    plate,
    set("w", "d1"),
    "parameter `w`: circular reference: w → d1 → w",
  )
  refused(
    plate,
    set("w", "nope + 1"),
    "parameter `w`: unknown parameter `nope`",
  )
  refused(
    plate,
    set("sin", "1"),
    "`sin` is a function name, so it cannot be a parameter name",
  )
  refused(
    plate,
    set("9a", "1"),
    "`9a` is not a valid parameter name (letters, digits and _, starting with a letter)",
  )
  refused(plate, set("a.b", "1"), "unknown parameter namespace `a`")
  refused(
    plate,
    d => d.change_parameters([("w", "1"), ("w", "2")]) |> ignore,
    "duplicate parameter `w`",
  )
  refused(
    plate,
    d => d.change_parameters([("w", "1"), ("v", "2")]) |> ignore,
    "unknown parameter `v`",
  )
  refused(
    plate,
    d => d.set_parameter("Label", "3", unit="mm") |> ignore,
    "`Label` is a text parameter",
  )
  refused(
    plate,
    d => d.set_parameter("w", "3", unit="qq") |> ignore,
    "unknown unit `qq` (mm, cm, m, um, µm, in, inch, ft, yd, km, mil, nm, deg, rad, g, kg, lb, ml, mm³, cm³, m³, in³, ft³, mm², cm², m², in², ft² or none)",
  )
}

///|
test "several parameters change at once, whatever their order" {
  let design = opened(plate)
  let followed = design.change_parameters([
    ("w", "n * 10 mm"),
    ("n", "2 + 3"),
    ("Label", "'it''s'"),
  ])
  assert_true(followed.changed == [0])
  assert_eq(values(design), "w=50mm d1=50mm d2=30mm n=5 Label=it's")
}

///|
test "a sketch that can't take a value stays, and says so" {
  let design = opened(plate)
  let followed = design.set_parameter("w", "-20")
  assert_true(followed.changed.is_empty())
  assert_true(followed.left is [(0, _)])
  assert_eq(points(design, 0), "0,0 40,0 40,25")
}

///|
test "a dimension's new value reaches what is worked out from it" {
  // `d2` reads `w`, and a dimension gives `w` its value.
  let text = plate.replace(old="\"param\":\"d1\"", new="\"param\":\"w\"")
  let design = opened(text)
  let sketch = design.sketch(0).sketch
  for c in sketch.constraints {
    if c.id == "k3" {
      c.set_value(80.0)
    }
  }
  assert_true(sketch.solve_after_value_edit({ "k3": 40.0, "k4": 25.0 }).ok())
  let followed = design.replace(0, sketch)
  assert_true(followed.changed == [0])
  assert_eq(values(design), "w=80mm d1=80mm d2=45mm n=3 Label=TAG-1")
  assert_eq(points(design, 0), "0,0 80,0 80,45")
}

///|
test "favourites and comments" {
  let design = opened(plate)
  design.set_favorite("w", true)
  design.set_favorite("Label", true)
  design.set_comment("n", "How many")
  design.set_comment("w", "")
  let rows = design.parameters()
  assert_eq(rows.filter(r => r.favorite).map(r => r.name), ["w", "Label"])
  assert_eq(rows.map(r => r.comment), ["", "", "", "How many", ""])
  assert_true(
    @utf8.decode(design.save()).contains("\"favorites\": [\"Label\",\"w\"]"),
  )
  design.set_favorite("w", false)
  assert_eq(
    @design.Design::open(design.save())
    .parameters()
    .filter(r => r.favorite)
    .map(r => r.name),
    ["Label"],
  )
}

///|
test "a removed parameter is gone, unless something uses it" {
  let design = opened(plate)
  design.remove_parameter("n")
  design.remove_parameter("Label")
  assert_eq(values(design), "w=40mm d1=40mm d2=25mm")
  assert_true(@utf8.decode(design.save()).contains("\"text_params\": []"))
  refused(
    plate,
    d => d.remove_parameter("w"),
    "`w` is used by parameter d1, parameter d2",
  )
  refused(
    plate,
    d => d.remove_parameter("d1"),
    "`d1` is used by Base dimension k3",
  )
  refused(plate, d => d.remove_parameter("x"), "unknown parameter `x`")
}

///|
test "parameters as CSV, there and back" {
  let design = opened(plate)
  design.set_favorite("w", true)
  let csv = design.parameters_csv()
  assert_eq(
    csv, "name,unit,expression,value,comment,favorite\nw,mm,40,40,Width,true\nn,,3,3,,false\nLabel,text,TAG-1,,,false\n",
  )
  let followed = design.import_parameters(
    "name,expression,comment\nz,q * 2,\nq,n * 1 mm,New\nw,70,Wide\nLabel,TAG-2,\n",
  )
  assert_true(followed.changed == [0])
  assert_eq(
    values(design),
    "w=70mm d1=70mm d2=40mm n=3 z=6mm q=3mm Label=TAG-2",
  )
  refused(
    plate,
    d => d.import_parameters("name,expression\na,b\nb,a\n") |> ignore,
    "circular parameter references in import",
  )
}

///|
test "a driven dimension can be read, and not changed" {
  let text = plate
    .replace(
      old="{\"id\":\"k4\",\"type\":\"length\",\"l\":1,\"value\":25,\"param\":\"d2\"}",
      new="{\"id\":\"k4\",\"type\":\"length\",\"l\":1,\"value\":25,\"param\":\"d2\"},{\"id\":\"k5\",\"type\":\"distance\",\"p\":0,\"q\":2,\"value\":47.16990566028302,\"driven\":true,\"driven_param\":\"span\"}",
    )
    .replace(
      old="\"expr\": \"3\", \"unit\": \"\"",
      new="\"expr\": \"span * 2\", \"unit\": \"mm\"",
    )
  let design = opened(text)
  assert_eq(
    values(design),
    "w=40mm d1=40mm d2=25mm n=94.3398113206mm span=47.1699056603mm Label=TAG-1",
  )
  // It measures the sketch as it is after the change.
  assert_true(design.set_parameter("w", "60").changed == [0])
  assert_eq(
    values(design),
    "w=60mm d1=60mm d2=35mm n=138.924439894mm span=69.4622199472mm Label=TAG-1",
  )
  refused(
    text,
    d => d.set_parameter("span", "3") |> ignore,
    "`span` is a read-only driven dimension parameter and cannot be edited",
  )
  // `w` moves what `span` measures.
  refused(
    text,
    d => d.set_parameter("d2", "span / 2") |> ignore,
    "circular reference: `d2` would depend on itself through driven dimension `span`, which measures geometry `d2` moves",
  )
}

///|
/// The plate with a driven `span`, and a text on it with these expressions.
fn plate_with_text(exprs : String) -> String {
  plate.replace(
    old="{\"id\":\"k4\",\"type\":\"length\",\"l\":1,\"value\":25,\"param\":\"d2\"}],",
    new="{\"id\":\"k4\",\"type\":\"length\",\"l\":1,\"value\":25,\"param\":\"d2\"},{\"id\":\"k5\",\"type\":\"distance\",\"p\":0,\"q\":2,\"value\":47.16990566028302,\"driven\":true,\"driven_param\":\"span\"}],\"links\":[{\"id\":\"t1\",\"kind\":\"text\",\"source\":{\"type\":\"text\",\"text\":\"47.2\",\"at\":[0,0],\"height\":5,\"exprs\":\{exprs}},\"points\":[],\"curves\":[]}],",
  )
}

///|
test "a text may show a driven dimension of its sketch, but not be sized by it" {
  let design = opened(plate_with_text("{\"text\":\"number(span, 1)\"}"))
  assert_true(design.set_parameter("w", "60").changed == [0])
  assert_true(values(design).contains("span=69.4622199472mm"))
  // The numbers of a text move its outlines, which the sketch may be dimensioned to.
  refused(
    plate_with_text("{\"height\":\"span / 10\"}"),
    d => d.set_parameter("w", "60") |> ignore,
    "circular reference: driven dimension `span` cannot be used in the sketch `Base` that defines it",
  )
}

///|
test "a design in inches" {
  let text = plate.replace(old="\"units\": \"mm\"", new="\"units\": \"in\"")
  let design = opened(text)
  design.set_parameter("h", "2") |> ignore
  design.set_parameter("k", "h + 1") |> ignore
  assert_true(values(design).contains("h=2in k=3in"))
}

///|
test "a rename reaches every place, and no value changes" {
  let design = opened(plate)
  design.set_favorite("w", true)
  // `d1`, `d2` read it.
  assert_eq(design.rename_parameter("w", "width"), 2)
  // The dimension has it.
  assert_eq(design.rename_parameter("d1", "long"), 1)
  assert_eq(values(design), "width=40mm long=40mm d2=25mm n=3 Label=TAG-1")
  assert_eq(design.parameters().map(p => p.expression), [
    "40", "width", "width / 2 + 5", "3", "TAG-1",
  ])
  assert_true(design.parameters()[0].favorite)
  assert_true(design.set_parameter("width", "50").changed == [0])
  assert_eq(points(design, 0), "0,0 50,0 50,30")
  refused(
    plate,
    d => d.rename_parameter("w", "n") |> ignore,
    "there is already a parameter `n`",
  )
  refused(
    plate,
    d => d.rename_parameter("w", "mm") |> ignore,
    "`mm` is a unit name, so it cannot be a parameter name",
  )
  refused(
    plate,
    d => d.rename_parameter("z", "y") |> ignore,
    "unknown parameter `z`",
  )
}

///|
test "points placed by a parameter follow it" {
  let design = opened(
    plate
    .replace(
      old="{\"id\":\"p1\",\"pos\":[7,0],\"fixed\":false}",
      new="{\"id\":\"p1\",\"pos\":[7,0],\"fixed\":true,\"exprs\":{\"x\":\"w / 10 + n\"}}",
    )
    .replace(
      old="\"expr\": \"3\", \"unit\": \"\"",
      new="\"expr\": \"3\", \"unit\": \"mm\"",
    ),
  )
  let followed = design.set_parameter("w", "50")
  // SolidCraft keeps such a sketch as it was drawn, and starts there each time.
  assert_true(followed == { changed: [0], placed: [1], left: [], })
  assert_eq(points(design, 1), "0,0 7,0")
  let now = design.solved(1)
  assert_eq(now.points.map(p => p.pos.x), [0.0, 8.0])
  assert_true(design.solved(0) == design.sketch(0).sketch)
}

///|
/// A design with a parameter in every sort of place that `uses` finds, and a hem.
let everywhere : String =
  #|{"format": "solidcraft/78", "name": "D", "units": "mm",
  #| "params": [{"name": "k", "expr": "2", "unit": "mm"}, {"name": "q", "expr": "k * 2", "unit": "mm"}],
  #| "text_params": [{"name": "Label", "text": "'L' + number(k)", "built": true}],
  #| "configs": {"columns": [{"param": "k"}, {"param": "Label"}],
  #|  "rows": [{"name": "Big", "cells": ["q + 1", "'x' + number(q)"]}]},
  #| "features": [
  #|  {"id": 1, "name": "Tap", "type": "thread", "designation": "'M' + number(q)", "suppressed": false},
  #|  {"id": 2, "name": "Hem", "type": "sheet_hem", "param_names": ["len", "gap"], "edges": [[0, 0, 0]], "length": "10 mm", "gap": "q"}],
  #| "sheet": {"rules": [{"name": "Steel", "thickness": "q", "hem_gap": "Thickness + q"}]},
  #| "components": [{"id": 1, "name": "Bolt", "metadata": {"bom_quantity": "q / 1 mm"}}]}

///|
test "who uses a parameter, in the order the original looks" {
  let design = opened(everywhere)
  assert_eq(design.parameter_users("q"), [
    "configuration `Big` (param:k)", "configuration `Big` (param:Label)", "Tap (Thread size)",
    "parameter gap", "component Bolt (quantity)", "sheet metal rule Steel (thickness)",
    "sheet metal rule Steel (hem_gap)",
  ])
  assert_eq(design.parameter_users("k"), [
    "configuration column param:k", "parameter q", "parameter Label",
  ])
  refused(
    everywhere,
    d => d.remove_parameter("k"),
    "`k` is used by configuration column param:k, parameter q, parameter Label",
  )
}

///|
test "a rename reaches configurations, threads, rules and quantities" {
  let design = opened(everywhere)
  assert_eq(design.rename_parameter("q", "wide"), 7)
  let text = @utf8.decode(design.save())
  let expected = everywhere
    .replace(old="\"name\": \"q\"", new="\"name\": \"wide\"")
    .replace(
      old="[\"q + 1\", \"'x' + number(q)\"]",
      new="[\"wide + 1\", \"'x' + number(wide)\"]",
    )
    .replace(old="'M' + number(q)", new="'M' + number(wide)")
    .replace(old="\"gap\": \"q\"", new="\"gap\": \"wide\"")
    .replace(old="\"thickness\": \"q\"", new="\"thickness\": \"wide\"")
    .replace(old="Thickness + q", new="Thickness + wide")
    .replace(old="q / 1 mm", new="wide / 1 mm")
  assert_eq(text, expected)
  refused(
    everywhere,
    d => d.rename_parameter("q", "Thickness") |> ignore,
    "`q` can't be renamed to `Thickness`: sheet metal rule Steel (hem_gap) would read the rule's thickness instead",
  )
}

///|
test "the gap of a hem from before format 62 means twice what is saved" {
  let gap = text => opened(text).parameters().filter(p => p.name == "gap")[0]
  assert_eq(gap(everywhere).value, Some(4.0))
  let old = everywhere.replace(
    old="\"format\": \"solidcraft/78\"",
    new="\"format\": \"solidcraft/61\"",
  )
  assert_eq(gap(old).expression, "2 * (q)")
  assert_eq(gap(old).value, Some(8.0))
  refused(
    old,
    d => d.set_parameter("gap", "3") |> ignore,
    "`gap` is kept as half of it in a design from before format 62: save the design with SolidCraft first",
  )
  // Its text is renamed as it is saved.
  let design = opened(old)
  design.rename_parameter("q", "wide") |> ignore
  assert_true(@utf8.decode(design.save()).contains("\"gap\": \"wide\""))
}

///|
test "a list taken back as it was given changes nothing" {
  let design = opened(plate)
  let before = design.save()
  design.import_parameters(design.parameters_csv()) |> ignore
  assert_eq(design.save(), before)
}
