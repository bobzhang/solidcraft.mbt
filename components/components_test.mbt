///|
fn boxed(id : Int32, corner : String, component : Int32) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a\{id}\",\"b\{id}\",\"c\{id}\"],\"component\":\{component},\"body_names\":[\"Body\{id}\"]}"
}

///|
fn opened(rest : String) -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\{rest}}",
      ),
    ),
  )
}

///|
fn plain() -> @build.Model raise {
  opened("\"features\":[\{boxed(1, "0,0,0", 0)},\{boxed(2, "50,0,0", 0)}]")
}

///|
/// `Outer` stands at x = 100 turned by a quarter, and holds `Inner` 40 above it.
fn nested() -> @build.Model raise {
  opened(
    "\"features\":[\{boxed(1, "0,0,0", 0)},\{boxed(2, "50,0,0", 20)},\{boxed(3, "0,0,0", 30)}]," +
    "\"components\":[{\"id\":20,\"name\":\"Outer\",\"parent\":0,\"identification_color_index\":0},{\"id\":30,\"name\":\"Inner\",\"parent\":20,\"identification_color_index\":1}]," +
    "\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Outer:1\",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[100,0,0,1]],\"grounded\":false}," +
    "{\"id\":31,\"component\":30,\"parent\":20,\"name\":\"Inner:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,40,1]],\"grounded\":false}]," +
    "\"next_component_color_index\":2",
  )
}

///|
/// The components in one another, the placements, and each body with the corner of its box in the
/// world.
fn seen(model : @build.Model) -> String {
  let components = model
    .components()
    .map(c => "\{c.id} \{c.name} in \{c.parent}")
  let bodies = model
    .bodies()
    .map(b => {
      let mut least = (1.0e9, 1.0e9, 1.0e9)
      if b.brep is Some(brep) {
        for v in brep.vertices {
          let p = v.point
          least = (
            if p.x < least.0 {
              p.x
            } else {
              least.0
            },
            if p.y < least.1 {
              p.y
            } else {
              least.1
            },
            if p.z < least.2 {
              p.z
            } else {
              least.2
            },
          )
        }
      }
      let near = (x : Double) => (x * 1000.0).round() / 1000.0 + 0.0
      "\{b.title} of \{b.component} at \{near(least.0)},\{near(least.1)},\{near(least.2)}"
    })
  "\{components.join(", ")}; \{bodies.join(", ")}"
}

///|
fn refused(change : () -> Unit raise @timeline.Refused) -> String {
  try {
    change()
    ""
  } catch {
    Refused(why) => why
  }
}

///|
test "a component is made in the active one" {
  let m = plain()
  let (id, placed) = @components.create(
    m,
    @components.Active::design(),
    name=" Arm ",
  )
  let arm = @components.activate(m, id)
  @components.create(m, arm) |> ignore
  inspect(
    placed,
    content=(
      #|101
    ),
  )
  inspect(
    seen(m),
    content=(
      #|100 Arm in 0, 102 Component2 in 100; Body1 of 0 at 0,0,0, Body2 of 0 at 50,0,0
    ),
  )
  inspect(
    refused(() => @components.create(m, arm, parent=77) |> ignore),
    content=(
      #|no component `77`
    ),
  )
}

///|
test "bodies stay where they are when they get a component" {
  let m = plain()
  let made = @components.from_bodies(m, @components.Active::design(), [
    "Body2", "Body1",
  ])
  inspect(
    made.map(id => id.to_string()).join(" "),
    content=(
      #|100 102
    ),
  )
  inspect(
    seen(m),
    content=(
      #|100 Body2 in 0, 102 Body1 in 0; Body1 of 102 at 0,0,0, Body2 of 100 at 50,0,0
    ),
  )
  let m = nested()
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body3 of 30 at 90,0,40
    ),
  )
  @components.move_bodies(
    m,
    @components.Active::design(),
    ["Body1", "Body2"],
    30,
  )
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 30 at 0,0,0, Body2 of 30 at 90,50,0, Body3 of 30 at 90,0,40
    ),
  )
  let copies = @components.copy_bodies(
    m,
    @components.Active::design(),
    [("Body3", None)],
    0,
  )
  inspect(
    copies.join(" "),
    content=(
      #|Body3 (2)
    ),
  )
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 30 at 0,0,0, Body2 of 30 at 90,50,0, Body3 of 30 at 90,0,40, Body3 (2) of 0 at 90,0,40
    ),
  )
}

///|
test "refused moves change nothing" {
  let m = nested()
  let before = m.design.save()
  let design = @components.Active::design()
  let all = [
    refused(() => @components.move_bodies(m, design, ["Body9"], 30)),
    refused(() => @components.move_bodies(m, design, ["Body1", "Body1"], 30)),
    refused(() => @components.move_bodies(m, design, ["Body1"], 5)),
    refused(() => @components.rename(m, 20, "  ")),
    refused(() => @components.delete(m, 0) |> ignore),
    refused(() => {
      @components.copy_occurrence(m, design, 21, parent=30) |> ignore
    }),
    refused(() => {
      @components.move_occurrence(m, 21, {
        by: (0, 0, 0),
        origin: (0, 0, 0),
        axis: (0, 0, 0),
        angle: 1,
      })
    }),
    refused(() => @components.activate(m, 30, path=[31]) |> ignore),
  ]
  inspect(
    all.join("\n"),
    content=(
      #|no body `Body9`
      #|bodies must list 1..1000 distinct existing definition bodies
      #|no component `5`
      #|`name` must be 1…128 characters
      #|the design itself can't be deleted
      #|a component can't contain itself
      #|rotation axis must have a finite nonzero length
      #|path belongs to another component
    ),
  )
  assert_true(m.design.save() == before)
}

///|
test "placements" {
  let m = nested()
  let design = @components.Active::design()
  @components.copy_occurrence(m, design, 21, by=(0, 0, 200)) |> ignore
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body2 (Outer:2) of 20 at 90,50,200, Body3 of 30 at 90,0,40, Body3 (Outer:2/Inner:1) of 30 at 90,0,240
    ),
  )
  @components.move_occurrence(m, 31, {
    by: (5, 0, 0),
    origin: (0, 0, 0),
    axis: (0, 0, 1),
    angle: 0,
  })
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0, 30 Inner in 20; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body2 (Outer:2) of 20 at 90,50,200, Body3 of 30 at 90,5,40, Body3 (Outer:2/Inner:1) of 30 at 90,5,240
    ),
  )
  @components.delete(m, 30) |> ignore
  inspect(
    seen(m),
    content=(
      #|20 Outer in 0; Body1 of 0 at 0,0,0, Body2 of 20 at 90,50,0, Body2 (Outer:2) of 20 at 90,50,200
    ),
  )
}

///|
/// A sketch of the design used by a component keeps where the component stood.
test "a new step in the active component" {
  let m = nested()
  let fields : Map[String, Json] = Map([])
  @components.place_new(m, @components.Active::design(), fields)
  assert_eq(fields.length(), 0)
  let active = @components.activate(m, 30)
  inspect(
    refused(() => @components.place_new(m, active, fields)),
    content=(
      #|Inner doesn't stand where it was made. This port can't add to it there yet: activate the design, and move the bodies into it.
    ),
  )
  @components.place_new(m, active, fields, own=true)
  inspect(
    Json::object(fields).stringify(),
    content=(
      #|{"component":30}
    ),
  )
}

///|
/// Files say anything: components in themselves, places that are none.
test "hostile designs" {
  let odd = [
    "\"components\":[{\"id\":20,\"name\":\"A\",\"parent\":30},{\"id\":30,\"name\":\"B\",\"parent\":20}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":30},{\"id\":31,\"component\":30,\"parent\":20}]",
    "\"components\":[{\"id\":20}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"transform\":[[0,0,0,0],[0,0,0,0],[0,0,0,0],[0,0,0,0]]}]",
    "\"components\":[7,{\"id\":\"x\"},{\"id\":20,\"name\":4,\"parent\":-1}],\"occurrences\":{\"id\":21}",
    "\"components\":[{\"id\":20,\"name\":\"A\",\"parent\":0}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"transform\":\"no\"},{\"id\":21,\"component\":99,\"parent\":20}]",
  ]
  for rest in odd {
    let m = opened("\"features\":[\{boxed(1, "0,0,0", 20)}],\{rest}") catch {
      _ => continue
    }
    let design = @components.Active::design()
    let tries : Array[() -> Unit raise @timeline.Refused] = [
      () => @components.activate(m, 20) |> ignore,
      () => @components.create(m, design, parent=20) |> ignore,
      () => @components.from_bodies(m, design, ["Body1"]) |> ignore,
      () => @components.copy_bodies(m, design, [("Body1", None)], 20) |> ignore,
      () => @components.copy_occurrence(m, design, 21) |> ignore,
      () => @components.ground(m, 21, true),
      () => @components.delete(m, 20) |> ignore,
    ]
    for one in tries {
      refused(one) |> ignore
      refused(() => @components.listed(m) |> ignore) |> ignore
      m.design.save() |> ignore
    }
  }
}
