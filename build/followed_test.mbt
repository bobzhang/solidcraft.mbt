///|
/// A plate of `long` by 20 by 5 mm at (30, 10, 0), and what else `more` puts into the design.
fn followed_design(
  occurrences : String,
  mirrors : String,
  joints~ : String = "",
  gap~ : String = "5 mm",
) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":900,\"params\":[{\"name\":\"long\",\"expr\":\"40 mm\",\"unit\":\"mm\"},{\"name\":\"gap\",\"expr\":\"\{gap}\",\"unit\":\"mm\"}],\"components\":[{\"id\":3,\"name\":\"Plate\",\"parent\":0},{\"id\":4,\"name\":\"Base\",\"parent\":0}],\"occurrences\":[\{occurrences}],\"assembly\":{\"joints\":[\{joints}],\"mirrors\":[\{mirrors}]},\"features\":[{\"id\":2,\"name\":\"Plate\",\"type\":\"box\",\"component\":3,\"corner\":[0,0,0],\"length\":\"long\",\"width\":\"20\",\"height\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"Plate\"]},{\"id\":5,\"name\":\"Base\",\"type\":\"box\",\"component\":4,\"corner\":[0,0,0],\"length\":\"9\",\"width\":\"9\",\"height\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Base\"]}]}",
    ),
  )
}

///|
fn followed_part(
  id : Int32,
  component : Int32,
  at : String,
  more~ : String = "",
) -> String {
  "{\"id\":\{id},\"component\":\{component},\"parent\":0,\"name\":\"P\{id}\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{at},1]]\{more}}"
}

///|
fn followed_mirror(
  id : Int32,
  source : Int32,
  plane : String,
  own : String,
) -> String {
  "{\"occurrence\":\{id},\"source\":\{source},\"plane\":\{plane},\"local\":\{own}}"
}

///|
const TURNED_X = "[[-1,0,0,0],[0,1,0,0],[0,0,1,0],[40,0,0,1]]"

///|
const TURNED_Y = "[[1,0,0,0],[0,-1,0,0],[0,0,1,0],[0,20,0,1]]"

///|
/// The middle of each box, with what is said of it.
fn followed_places(model : @build.Model) -> Array[(String, String, String?)] {
  model
  .bodies()
  .map(b => {
    let mut c = @values.vec3_zero
    for v in b.brep.unwrap().vertices {
      c = c + v.point.scale(0.125)
    }
    let r = (v : Double) => (v * 1.0e6).round() / 1.0e6 + 0.0
    (b.title, "\{r(c.x)} \{r(c.y)} \{r(c.z)}", b.not_final)
  })
}

///|
test "a mirror image follows the size of its part, and an image of it in one step" {
  let model = followed_design(
    [
      followed_part(10, 3, "30,10,0"),
      followed_part(11, 3, "-70,10,0"),
      followed_part(12, 3, "-70,-30,0"),
    ].join(","),
    [
      followed_mirror(11, 10, "{\"type\":\"origin\",\"name\":\"YZ\"}", TURNED_X),
      followed_mirror(12, 11, "{\"type\":\"origin\",\"name\":\"XZ\"}", TURNED_Y),
    ].join(","),
  )
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "50 20 2.5", None),
      #|  ("Plate (P11)", "-50 20 2.5", None),
      #|  ("Plate (P12)", "-50 -20 2.5", None),
      #|  ("Base", "4.5 4.5 4.5", None),
      #|]
    ),
  )
  model.set_parameter("long", "60 mm") |> ignore
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "60 20 2.5", None),
      #|  ("Plate (P11)", "-60 20 2.5", None),
      #|  ("Plate (P12)", "-60 -20 2.5", None),
      #|  ("Base", "4.5 4.5 4.5", None),
      #|]
    ),
  )
}

///|
test "a mirror image follows its plane, under the parameter's new name too" {
  let model = followed_design(
    [followed_part(10, 3, "30,10,0"), followed_part(11, 3, "-60,10,0")].join(
      ",",
    ),
    followed_mirror(
      11,
      10,
      "{\"type\":\"placed\",\"origin\":[\"gap\",0,0],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}",
      TURNED_X,
    ),
  )
  model.design.rename_parameter("gap", "offset") |> ignore
  model.set_parameter("offset", "10 mm") |> ignore
  // x 30 to 70 across x = 10 is x -50 to -10.
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "50 20 2.5", None),
      #|  ("Plate (P11)", "-30 20 2.5", None),
      #|  ("Base", "4.5 4.5 4.5", None),
      #|]
    ),
  )
}

///|
test "a mirror whose source is gone is dropped, and the image stays" {
  let model = followed_design(
    followed_part(11, 3, "-70,10,0"),
    followed_mirror(11, 10, "{\"type\":\"origin\",\"name\":\"YZ\"}", TURNED_X),
  )
  model.set_parameter("long", "60 mm") |> ignore
  debug_inspect(
    followed_places(model),
    content=(
      #|[("Plate", "-40 20 2.5", None), ("Base", "4.5 4.5 4.5", None)]
    ),
  )
  debug_inspect(
    model.design.root().get("assembly"),
    content=(
      #|Some(Object({ "joints": Array([]) }))
    ),
  )
}

///|
test "a part moved by expressions follows them, a grounded one only where it was asked for" {
  let moved = (more : String) => {
    ",\"expressed_moves\":[{\"translate\":[\"gap\",null,\"2 * gap\"],\"at\":[5,0,10],\"frame\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,0,0,1]]},{\"translate\":[null,null,null],\"at\":[0,0,0],\"origin\":[\"gap\",null,null],\"origin_at\":[5,0,0],\"rotation\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,0,0,1]]\{more}}]"
  }
  let model = followed_design(
    [
      followed_part(10, 4, "0,0,0", more=moved("")),
      followed_part(11, 4, "0,0,0", more=moved("") + ",\"grounded\":true"),
      followed_part(
        12,
        4,
        "0,0,0",
        more=moved(",\"grounded_ok\":true") + ",\"grounded\":true",
      ),
    ].join(","),
    "",
  )
  model.set_parameter("gap", "8 mm") |> ignore
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "20 10 2.5", None),
      #|  ("Base", "7.5 4.5 10.5", None),
      #|  ("Base (P11)", "4.5 4.5 4.5", None),
      #|  ("Base (P12)", "7.5 1.5 4.5", None),
      #|]
    ),
  )
  // Each keeps what its expressions gave last, the grounded one too, under a new name as well.
  model.design.rename_parameter("gap", "offset") |> ignore
  model.set_parameter("offset", "5 mm") |> ignore
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "20 10 2.5", None),
      #|  ("Base", "4.5 4.5 4.5", None),
      #|  ("Base (P11)", "4.5 4.5 4.5", None),
      #|  ("Base (P12)", "4.5 4.5 4.5", None),
      #|]
    ),
  )
}

///|
test "a mirror image goes with a part that a joint moves, and is as free" {
  let origin = (id : Int32) => {
    "{\"occurrence\":\{id},\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}}"
  }
  let model = followed_design(
    [
      followed_part(20, 4, "0,0,0", more=",\"grounded\":true"),
      followed_part(10, 3, "0,0,5"),
      followed_part(11, 3, "-40,0,5"),
    ].join(","),
    followed_mirror(11, 10, "{\"type\":\"origin\",\"name\":\"YZ\"}", TURNED_X),
    joints="{\"id\":100,\"name\":\"J\",\"kind\":\"slider\",\"a\":\{origin(10)},\"b\":\{origin(20)},\"values\":[0],\"limits\":[null],\"offset\":5,\"offset_xy\":[0,0],\"angle\":0,\"exprs\":{\"offset\":\"gap\"}}",
  )
  model.set_parameter("gap", "8 mm") |> ignore
  let solved = model.solve_joints()
  debug_inspect(
    followed_places(model),
    content=(
      #|[
      #|  ("Plate", "20 -10 5.5", None),
      #|  ("Plate (P11)", "-20 -10 5.5", None),
      #|  ("Base", "4.5 4.5 4.5", None),
      #|]
    ),
  )
  // Worked out again without a change, as when a preview is taken back.
  let shown = followed_places(model)
  model.update()
  debug_inspect(followed_places(model) == shown, content="true")
  debug_inspect(
    solved.unwrap().solution.dof.to_array(),
    content=(
      #|[(0, 0), (10, 1), (11, 1), (20, 0)]
    ),
  )
}
