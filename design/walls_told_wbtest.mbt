// The walls of drawings are told by the model as it was before the first change, whatever designs a
// change makes in between.

///|
/// A design with two sketches whose lines are `d1` and `d2` long, `more` after its features.
fn two_sketches(second~ : String = "d1", more~ : String = "") -> String {
  let sketch = (id : Int32, param : String) => {
    "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"suppressed\":false,\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[0,0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[10,0],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false}],\"constraints\":[{\"id\":\"k1\",\"type\":\"coincident\",\"p\":0,\"q\":1},{\"id\":\"k3\",\"type\":\"length\",\"l\":0,\"value\":10,\"param\":\"\{param}\"}],\"links\":[],\"counters\":{\"p\":2,\"l\":1,\"k\":3}}}"
  }
  "{\"format\":\"solidcraft/99\",\"name\":\"P\",\"units\":\"mm\",\"params\":[{\"name\":\"d1\",\"expr\":\"10\",\"unit\":\"mm\",\"model\":true},{\"name\":\"d2\",\"expr\":\"\{second}\",\"unit\":\"mm\",\"model\":true}],\"next_id\":9,\"features\":[\{sketch(3, "d1")},\{sketch(4, "d2")}]\{more},\"drawings\":[{\"format\":\"solidcraft-drawing/32\",\"id\":\"0000000000001\",\"name\":\"One\"}]}"
}

///|
/// What `d1`, the units and the features were in the designs that were asked about since `run` began.
/// Each drawing is given the same text, to see that the answer gets into the design.
fn asked_by(
  run : (Array[String]) -> Unit raise,
  incomplete~ : (Design) -> Bool = _ => false,
) -> Array[String] raise {
  let asked = []
  let before = teller.val
  defer {
    teller.val = before
  }
  tell_walls_by(design => {
    try {
      guard design.root()
        is { "units": String(units), "features": Array(features), .. } else {
        return None
      }
      let d1 = design.parameter("d1").map(p => p.expr).unwrap_or("none")
      let seen = "d1=\{d1} \{units} \{features.length()} steps"
      asked.push(seen)
      let drawings = design
        .drawings()
        .map(drawing => {
          guard drawing is Object(fields) else { return drawing }
          let fields = fields.copy()
          fields["told"] = Json::string(seen)
          marked(Json::object(fields))
        })
      Some({ drawings, files: [], incomplete: incomplete(design), })
    } catch {
      _ => None
    }
  })
  run(asked)
  asked
}

///|
fn told_in(design : Design) -> String raise {
  guard! design.drawings() is [{ "told": String(told), .. }, ..]
  told
}

///|
let as_opened : String = "d1=10 mm 2 steps"

///|
test "the walls are told by the design as it was opened" {
  let configs =
    #|,"configs":{"columns":[{"param":"d1"}],"rows":[{"id":1,"name":"S","cells":["10"]},{"id":2,"name":"L","cells":["20"]}],"active":"S"}
  let longer = (design : Design) => {
    let sketch = design.sketch(0).sketch
    for c in sketch.constraints {
      if c.id == "k3" {
        c.set_value(17.0)
      }
    }
    design.replace(0, sketch) |> ignore
  }
  let changes : Array[(String, String, (Design) -> Unit raise DesignError)] = [
    (
      "a parameter that both sketches follow",
      two_sketches(),
      d => d.change_parameters([("d1", "12 mm")]) |> ignore,
    ),
    ("a sketch, with one that follows", two_sketches(), longer),
    ("a sketch alone", two_sketches(second="10"), longer),
    (
      "a sketch, then a parameter",
      two_sketches(second="10"),
      d => {
        longer(d)
        d.set_parameter("d2", "30") |> ignore
      },
    ),
    (
      "another configuration",
      two_sketches(more=configs),
      d => d.apply_row(Name("L")) |> ignore,
    ),
    ("units", two_sketches(), d => d.change_units("in") |> ignore),
    ("a step less", two_sketches(), d => d.delete_feature(3) |> ignore),
    ("a step suppressed", two_sketches(), d => d.suppress_feature(4, true)),
  ]
  for change in changes {
    let asked = asked_by(_ => {
      let design = Design::open(@utf8.encode(change.1))
      (change.2)(design)
      if told_in(design) != as_opened ||
        told_in(Design::open(design.save())) != as_opened {
        fail("\{change.0}: \{told_in(design)}")
      }
    })
    if asked != [as_opened] {
      fail("\{change.0}: asked about \{asked.join("; ")}")
    }
  }
}

///|
test "a copy of a changed design asks about the design as it was opened" {
  for second in ["10", "d1"] {
    let asked = asked_by(_ => {
      let design = Design::open(@utf8.encode(two_sketches(second~)))
      let untouched = design.copy()
      let sketch = design.sketch(0).sketch
      for c in sketch.constraints {
        if c.id == "k3" {
          c.set_value(17.0)
        }
      }
      design.replace(0, sketch) |> ignore
      let kept = design.copy()
      assert_eq(told_in(kept), as_opened)
      // Saved without anything asked of its drawings.
      let kept = design.copy()
      assert_eq(told_in(Design::open(kept.save())), as_opened)
      // Undone and done again, and then another change.
      let kept = design.copy()
      design.restore(untouched)
      design.restore(kept)
      design.set_parameter("d1", "40") |> ignore
      assert_eq(told_in(design), as_opened)
      design.restore(untouched)
      design.set_parameter("d1", "50") |> ignore
      assert_eq(told_in(design), as_opened)
    })
    assert_true(asked.iter().all(seen => seen == as_opened))
  }
}

///|
test "drawings given later are told by the model they were given with" {
  let asked = asked_by(_ => {
    let design = Design::open(@utf8.encode(two_sketches()))
    // Another name for a drawing is no change of the model.
    design.set_drawings([
      {
        "format": "solidcraft-drawing/32",
        "id": "0000000000001",
        "name": "Other",
      },
    ])
    design.set_parameter("d1", "20") |> ignore
    assert_eq(told_in(design), as_opened)
    guard! design.drawings() is [{ "name": "Other", .. }]
    design.set_drawings(design.drawings())
    design.set_parameter("d1", "30") |> ignore
    assert_eq(told_in(design), "d1=20 mm 2 steps")
  })
  assert_eq(asked, [as_opened, "d1=20 mm 2 steps"])
}

///|
test "walls that aren't in the model are asked for again when other steps are suppressed" {
  let asked = asked_by(incomplete=d => !d.suppressed_steps().is_empty(), _ => {
    let design = Design::open(@utf8.encode(two_sketches()))
    design.walls_told = Told
    design.suppress_feature(3, true)
    let design = Design::open(design.save())
    design.set_parameter("d1", "20") |> ignore
    design.set_parameter("d1", "30") |> ignore
    design.suppress_feature(3, false)
    design.set_parameter("d1", "40") |> ignore
    design.set_parameter("d1", "50") |> ignore
    assert_eq(told_in(design), "d1=30 mm 2 steps")
  })
  assert_eq(asked, [as_opened, "d1=30 mm 2 steps"])
}

///|
test "nobody is asked twice about what can't be told" {
  let mut times = 0
  let before = teller.val
  defer {
    teller.val = before
  }
  // Two drawings where there is one: they can't be put in.
  tell_walls_by(_ => {
    times += 1
    Some({
      drawings: [Json::null(), Json::null()],
      files: [],
      incomplete: false,
    })
  })
  let design = Design::open(@utf8.encode(two_sketches()))
  design.set_parameter("d1", "20") |> ignore
  design.set_parameter("d1", "30") |> ignore
  assert_eq(times, 1)
  guard! design.drawings() is [{ "name": "One", .. } as one]
  guard! one is Object(fields)
  assert_eq(fields.keys().collect(), ["format", "id", "name"])
}
