// The original's tests of Paste New (`crates/engine/src/cmd/component_clone_tests.rs`), on designs
// that SolidCraft 0.70.0 saved, with the original's numbers.

///|
fn stored(text : String) -> @build.Model raise {
  @build.Model::of(@design.Design::open(@utf8.encode(text)))
}

///|
/// The parameters of a step.
fn parameters_of(model : @build.Model, step : UInt64) -> Array[String] raise {
  guard kept_step(model, step).get("param_names") is Some(Array(names)) else {
    return []
  }
  names.filter_map(name => if name is String(name) { Some(name) } else { None })
}

///|
test "definitions placed twice stay so in a copy that shares nothing" {
  let m = stored(
    (
      #|{"format":"solidcraft/99","name":"m","units":"mm","params":[],"features":[{"id":5,"name":"Box1","suppressed":false,"body_names":["Cube"],"requested_body_names":["Cube"],"param_names":["d1","d2","d3"],"component":3,"type":"box","corner":[0,0,0],"length":"2","width":"2","height":"2","operation":"new_body"}],"next_id":7,"components":[{"id":1,"identification_color_index":0,"name":"Assembly","parent":0},{"id":3,"identification_color_index":1,"name":"Child","parent":1}],"next_component_color_index":2,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Assembly:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":4,"component":3,"parent":1,"name":"Child:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":6,"component":3,"parent":1,"name":"Child:2","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}]}
    ),
  )
  let made = @components.paste_new(m, component=1, by=(20, 0, 0))
  assert_eq((made.name, made.components), ("Assembly (2)", 2))
  let inner = m
    .bodies()
    .filter(b => b.path[0] == made.occurrence)
    .map(b => b.component)
  assert_eq(inner.length(), 2)
  assert_eq(inner[0], inner[1])
  let ends = () => {
    m
    .bodies()
    .map(b => {
      (b.name, b.path.length(), box_at(m, b.path[b.path.length() - 1])[3])
    })
  }
  debug_inspect(
    ends(),
    content=(
      #|[
      #|  ("Cube", 2, 2),
      #|  ("Cube", 2, 2),
      #|  ("Cube (2)", 2, 22),
      #|  ("Cube (2)", 2, 22),
      #|]
    ),
  )
  ignore(m.set_parameter("d1", "3 mm"))
  debug_inspect(
    ends(),
    content=(
      #|[
      #|  ("Cube", 2, 3),
      #|  ("Cube", 2, 3),
      #|  ("Cube (2)", 2, 22),
      #|  ("Cube (2)", 2, 22),
      #|]
    ),
  )
}

///|
test "a copy's dimensions are its own, and refer to one another" {
  let m = stored(
    (
      #|{"format":"solidcraft/99","name":"m","units":"mm","params":[],"features":[{"id":3,"name":"Box1","suppressed":false,"body_names":["Cube"],"requested_body_names":["Cube"],"param_names":["d1","d2","d3"],"component":1,"type":"box","corner":[0,0,0],"length":"2","width":"d1 * 2","height":"2","operation":"new_body"}],"next_id":4,"components":[{"id":1,"identification_color_index":0,"name":"Part","parent":0}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Part:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}]}
    ),
  )
  let made = @components.paste_new(m, component=1, by=(20, 0, 0))
  let names = parameters_of(m, made.features[0])
  debug_inspect(
    names,
    content=(
      #|["d4", "d5", "d6"]
    ),
  )
  let boxes = () => (box_at(m, 2), box_at(m, made.occurrence))
  debug_inspect(
    boxes(),
    content=(
      #|([0, 0, 0, 2, 4, 2], [20, 0, 0, 22, 4, 2])
    ),
  )
  ignore(m.set_parameter("d1", "3 mm"))
  ignore(m.set_parameter(names[0], "4 mm"))
  debug_inspect(
    boxes(),
    content=(
      #|([0, 0, 0, 3, 6, 2], [20, 0, 0, 24, 8, 2])
    ),
  )
}

///|
test "a part is copied from the second placement of what holds it" {
  let m = stored(
    (
      #|{"format":"solidcraft/99","name":"m","units":"mm","params":[],"features":[{"id":5,"name":"Box1","suppressed":false,"body_names":["Cube"],"requested_body_names":["Cube"],"param_names":["d1","d2","d3"],"component":3,"type":"box","corner":[0,0,0],"length":"2","width":"2","height":"2","operation":"new_body"}],"next_id":7,"components":[{"id":1,"identification_color_index":0,"name":"Parent","parent":0},{"id":3,"identification_color_index":1,"name":"Child","parent":1}],"next_component_color_index":2,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Parent:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":4,"component":3,"parent":1,"name":"Child:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":6,"component":1,"parent":0,"name":"Parent:2","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[50,0,0,1]],"grounded":false}]}
    ),
  )
  debug_inspect(
    refused(() => ignore(@components.paste_new(m, source=4, in_place=true))),
    content=(
      #|"occurrence has multiple placements; supply its `path`"
    ),
  )
  let made = @components.paste_new(m, source=4, path=[6, 4], by=(10, 0, 0))
  debug_inspect(
    m.bodies().map(b => (b.name, b.path)),
    content=(
      #|[
      #|  ("Cube", [2, 4]),
      #|  ("Cube", [6, 4]),
      #|  ("Cube (2)", [2, 8]),
      #|  ("Cube (2)", [6, 8]),
      #|]
    ),
  )
  debug_inspect(
    made.bodies,
    content=(
      #|["Cube (2)"]
    ),
  )
}

///|
test "renamed bodies of a pattern and what is done to them later are copied" {
  let m = stored(
    (
      #|{"format":"solidcraft/99","name":"m","units":"mm","params":[],"features":[{"id":3,"name":"Box1","suppressed":false,"body_names":["Cube"],"requested_body_names":["Cube"],"param_names":["d1","d2","d3"],"component":1,"type":"box","corner":[0,0,0],"length":"2","width":"2","height":"2","operation":"new_body"},{"id":4,"name":"RectangularPattern1","suppressed":false,"body_names":["Custom Output","Cube (3)"],"requested_body_names":["Custom Output"],"param_names":["d4","d5"],"component":1,"type":"pattern","features":[],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"3","spacing1":"5"},"bodies":["Cube"],"blend_copies_together":true},{"id":5,"name":"Move1","suppressed":false,"param_names":["d6","d7","d8"],"component":1,"type":"move","bodies":["Custom Output"],"translate":["0","5","0"]}],"next_id":6,"components":[{"id":1,"identification_color_index":0,"name":"PatternPart","parent":0}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"PatternPart:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}]}
    ),
  )
  let made = @components.paste_new(m, component=1, by=(20, 0, 0))
  debug_inspect(
    (made.bodies, made.notices),
    content=(
      #|(["Cube (2)", "Custom Output (2)", "Cube (3)(2)"], [])
    ),
  )
  debug_inspect(
    box_at(m, made.occurrence),
    content=(
      #|[20, 0, 0, 32, 7, 2]
    ),
  )
}

///|
test "a copied assembly follows the parameters its parts were moved by" {
  let m = stored(
    (
      #|{"format":"solidcraft/99","name":"m","units":"mm","params":[{"name":"gap","expr":"7 mm","unit":"mm","model":false}],"features":[{"id":5,"name":"Box1","suppressed":false,"body_names":["Cube"],"requested_body_names":["Cube"],"param_names":["d1","d2","d3"],"component":3,"type":"box","corner":[0,0,0],"length":"2","width":"2","height":"2","operation":"new_body"}],"next_id":6,"components":[{"id":1,"identification_color_index":0,"name":"Asm","parent":0},{"id":3,"identification_color_index":1,"name":"Part","parent":1}],"next_component_color_index":2,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Asm:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":4,"component":3,"parent":1,"name":"Part:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,7,0,1]],"grounded":false,"expressed_moves":[{"translate":[null,"gap",null],"at":[0,7,0]}]}]}
    ),
  )
  let made = @components.paste_new(m, component=1, by=(0, 10, 0))
  let boxes = () => {
    m.bodies().map(b => (b.name, box_at(m, b.path[b.path.length() - 1])))
  }
  debug_inspect(
    boxes(),
    content=(
      #|[("Cube", [0, 7, 0, 2, 9, 2]), ("Cube (2)", [0, 17, 0, 2, 19, 2])]
    ),
  )
  ignore(m.set_parameter("gap", "9 mm"))
  debug_inspect(
    boxes(),
    content=(
      #|[("Cube", [0, 9, 0, 2, 11, 2]), ("Cube (2)", [0, 19, 0, 2, 21, 2])]
    ),
  )
  assert_eq(made.components, 2)
}

///|
test "what a copy can't be made of is refused and nothing changes" {
  let m = nested()
  let text = m.design.save()
  debug_inspect(
    [
      refused(() => ignore(@components.paste_new(m))),
      refused(() => ignore(@components.paste_new(m, component=0))),
      refused(() => ignore(@components.paste_new(m, component=99))),
      refused(() => ignore(@components.paste_new(m, source=99))),
      refused(() => ignore(@components.paste_new(m, component=20, parent=99))),
      refused(() => ignore(@components.paste_new(m, component=20, path=[99]))),
    ],
    content=(
      #|[
      #|  "pick a component, not the design",
      #|  "pick a component, not the design",
      #|  "no component `99`",
      #|  "no occurrence `99`",
      #|  "no component `99`",
      #|  "path and occurrence disagree: `occurrence` is the last entry of `path`",
      #|]
    ),
  )
  assert_true(m.design.save() == text)
}
