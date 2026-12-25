// The colours of bodies read from a file. What the web app 0.70.0 shows of the same designs.

///|
/// A block 20 long, blue and see-through, its top red and its end at x = 0 green, and a grey cube.
fn painted_file() -> String raise {
  let bodies = opened([
    box(1, "0,0,0", "20 10 10", "new_body"),
    box(2, "30,0,0", "10 10 10", "new_body"),
  ]).own_bodies()
  guard! (bodies[0].shape.brep, bodies[1].shape.brep) is (Some(a), Some(b))
  let face = (name : String) => {
    bodies[0].shape.faces.search_by(f => f.name == name).unwrap()
  }
  let look = (r : Float, g : Float, b : Float, name : String) => {
    ..@step.Color::rgb(r, g, b),
    name,
  }
  @step.write([
    @step.Part::new(
      "A",
      a,
      color={ ..look(0.0, 0.0, 1.0, "Glass"), opacity: 0.4, },
      faces=[
        (face("F1:+z"), look(1.0, 0.0, 0.0, "")),
        (face("F1:-x"), look(0.0, 1.0, 0.0, "Leaf")),
      ],
    ),
    @step.Part::new("B", b, color=look(0.2, 0.2, 0.2, "")),
  ])
}

///|
fn looks(model : @build.Model) -> String {
  model
  .bodies()
  .map(b => {
    let color = match b.color {
      Some((r, g, b)) => "\{r},\{g},\{b}"
      None => "none"
    }
    let faces = b.face_looks.map(f => {
      let name = b.face_color_names
        .iter()
        .find_first(n => n.0 == f.0)
        .map(n => n.1)
        .unwrap_or("")
      let (r, g, b) = f.1
      " / \{r},\{g},\{b} \{name}"
    })
    "\{b.name}: \{color} \{b.opacity} \{b.color_name.unwrap_or("")}\{faces.join("")}"
  })
  .join("\n")
}

///|
/// The design with these steps after the file and with these fields.
fn with_paint(steps : Array[String], more~ : String = "") -> String raise {
  let read = import_of(1, painted_file(), "")
  let text = design([read, ..steps])
  let text = @utf8.decode(text)
  let model = @build.Model::open(
    @utf8.encode("\{text[:text.length() - 1]}\{more}}"),
  )
  for i in 0..<(steps.length() + 1) {
    made(model, i)
  }
  looks(model)
}

///|
test "colours from a file" {
  inspect(
    with_paint([]),
    content=(
      #|A: 0,0,255 0.4000000059604645 Glass / 255,0,0 Custom(255,0,0) / 0,255,0 Leaf
      #|B: 51,51,51 1 Custom(51,51,51)
    ),
  )
}

///|
test "a cut in two leaves the colours with the body of the name" {
  inspect(
    with_paint([box(2, "8,-1,-1", "4 12 12", "cut")]),
    content=(
      #|A: 0,0,255 0.4000000059604645 Glass / 255,0,0 Custom(255,0,0)
      #|A (1): none 1 
      #|B: 51,51,51 1 Custom(51,51,51)
    ),
  )
  // A slot in the top leaves two red faces.
  inspect(
    with_paint([box(2, "8,-1,5", "4 12 12", "cut")]),
    content=(
      #|A: 0,0,255 0.4000000059604645 Glass / 255,0,0 Custom(255,0,0) / 255,0,0 Custom(255,0,0) / 0,255,0 Leaf
      #|B: 51,51,51 1 Custom(51,51,51)
    ),
  )
}

///|
test "copies have the colours of what they copy" {
  let mirror = "{\"id\":2,\"name\":\"M\",\"type\":\"mirror\",\"bodies\":[\"A\"],\"features\":[],\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"}}"
  inspect(
    with_paint([mirror, box(3, "8,-30,5", "4 60 12", "cut")]),
    content=(
      #|A: 0,0,255 0.4000000059604645 Glass / 255,0,0 Custom(255,0,0) / 255,0,0 Custom(255,0,0) / 0,255,0 Leaf
      #|B: 51,51,51 1 Custom(51,51,51)
      #|A (2): 0,0,255 0.4000000059604645 Glass / 255,0,0 Custom(255,0,0) / 255,0,0 Custom(255,0,0) / 0,255,0 Leaf
    ),
  )
}

///|
test "a look given in the design comes before the file's" {
  let look = "\"look\":{\"name\":\"Custom\",\"color\":[1,2,3],\"opacity\":1}"
  inspect(
    with_paint(
      [],
      more=",\"appearances\":{\"bodies\":{\"A\":{\"name\":\"Steel\",\"color\":[1,2,3],\"opacity\":1}}}",
    ),
    content=(
      #|A: 1,2,3 1 Steel
      #|B: 51,51,51 1 Custom(51,51,51)
    ),
  )
  inspect(
    with_paint(
      [],
      more=",\"appearances\":{\"faces\":[{\"body\":\"A\",\"name\":\"F1:face:5\",\"point\":[0,0,0],\{look}}]}",
    ),
    content=(
      #|A: 0,0,255 0.4000000059604645 Glass / 1,2,3  / 255,0,0 Custom(255,0,0) / 0,255,0 Leaf
      #|B: 51,51,51 1 Custom(51,51,51)
    ),
  )
}
