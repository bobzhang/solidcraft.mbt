///|
/// A box 200 × 100 × 50 on z = 0 round the origin.
fn chassis() -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[],\"occurrences\":[],\"features\":[{\"id\":10,\"name\":\"A\",\"type\":\"box\",\"corner\":[-100,-50,0],\"length\":\"200\",\"width\":\"100\",\"height\":\"50\",\"operation\":\"new_body\",\"body_names\":[\"A\"]}]}",
    ),
  )
}

///|
const CORNERS : String = "\"contacts\":[{\"point\":[-100,-50,0]},{\"point\":[100,-50,0]},{\"point\":[100,50,0]},{\"point\":[-100,50,0]}]"

///|
fn near(a : Double, b : Double) -> Unit raise {
  if !((a - b).abs() < 1.0e-6) {
    fail("\{a} is not \{b}")
  }
}

///|
fn degrees(of : Double) -> Double {
  @math.atan(of) * 180.0 / @math.PI
}

///|
test "a box on its four corners, with a payload and with too much of it" {
  let model = chassis()
  let r = @motion.stability(model, asked("{\{CORNERS}}"))
  near(r.centre.x, 0)
  near(r.centre.y, 0)
  near(r.centre.z, 25)
  near(r.margin, 50)
  assert_true(r.stable && r.mass > 0.0 && r.samples.is_empty())
  assert_eq(r.polygon, [(-100, -50), (100, -50), (100, 50), (-100, 50)])
  assert_eq(r.warnings, [])
  guard r.tip is Some(tip) else { fail("no tilt") }
  near(tip.angle, degrees(2))
  let with_ = (times : Double, y : Double) => {
    @motion.stability(
      model,
      asked(
        "{\{CORNERS},\"payload\":{\"mass_kg\":\{r.mass * times},\"point\":[0,\{y},40]}}",
      ),
    )
  }
  let one = with_(1.0, 40.0)
  near(one.mass, 2.0 * r.mass)
  near(one.centre.y, 20)
  near(one.centre.z, 32.5)
  near(one.margin, 30)
  guard one.tip is Some(tip) else { fail("no tilt") }
  near(tip.angle, degrees(30.0 / 32.5))
  assert_eq(tip.about, ((100, 50), (-100, 50)))
  let ten = with_(10.0, 80.0)
  near(ten.margin, 50.0 - 800.0 / 11.0)
  assert_true(!ten.stable && ten.tip is None)
}

///|
test "two contacts are a line" {
  let model = chassis()
  let on = (y : Int32) => {
    @motion.stability(
      model,
      asked(
        "{\"contacts\":[{\"point\":[-100,\{y},0]},{\"point\":[100,\{y},0]}]}",
      ),
    )
  }
  let side = on(-50)
  near(side.margin, -50)
  assert_true(!side.stable && side.tip is None)
  assert_eq(side.warnings, [
    "the contacts stand on a line: the assembly tips sideways without limit",
  ])
  let under = on(0)
  near(under.margin, 0)
  assert_true(under.stable && under.tip is None)
}

///|
test "a study takes the centre of mass along" {
  // A base 100 × 100 × 20 and an arm 20 × 20 × 100 hinged on top of it.
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[{\"id\":1,\"name\":\"A\",\"parent\":0},{\"id\":2,\"name\":\"B\",\"parent\":0}],\"occurrences\":[{\"id\":20,\"component\":1,\"parent\":0,\"name\":\"A:1\",\"grounded\":true,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":21,\"component\":2,\"parent\":0,\"name\":\"B:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Hinge\",\"kind\":\"revolute\",\"a\":{\"occurrence\":20,\"snap\":{\"type\":\"frame\",\"origin\":[0,0,20],\"z\":[1,0,0],\"x\":[0,1,0]}},\"b\":{\"occurrence\":21,\"snap\":{\"type\":\"frame\",\"origin\":[0,0,20],\"z\":[1,0,0],\"x\":[0,1,0]}},\"values\":[0],\"flip\":true}]},\"features\":[{\"id\":10,\"name\":\"A\",\"type\":\"box\",\"component\":1,\"corner\":[-50,-50,0],\"length\":\"100\",\"width\":\"100\",\"height\":\"20\",\"operation\":\"new_body\",\"body_names\":[\"A\"]},{\"id\":11,\"name\":\"B\",\"type\":\"box\",\"component\":2,\"corner\":[-10,-10,20],\"length\":\"20\",\"width\":\"20\",\"height\":\"100\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}]}",
    ),
  )
  ignore(
    @motion.save(
      model,
      asked(
        "{\"name\":\"Swing\",\"steps\":10,\"keys\":[{\"joint\":\"Hinge\",\"points\":[[0,0],[10,90]]}]}",
      ),
    ),
  )
  let before = model.design.save()
  let r = @motion.stability(
    model,
    asked(
      "{\"contacts\":[{\"point\":[-50,-50,0]},{\"point\":[50,-50,0]},{\"point\":[50,50,0]},{\"point\":[-50,50,0]}],\"study\":\"Swing\"}",
    ),
  )
  assert_eq(before, model.design.save())
  assert_eq(r.samples.length(), 11)
  let first = r.samples[0]
  near(first.centre.z, 20)
  near(first.margin, 50)
  let last = r.samples[10]
  near(last.step, 10)
  near(last.centre.y.abs(), 50.0 * 4.0 / 24.0)
  near(last.centre.z, 35.0 / 3.0)
  near(last.margin, 50.0 - 50.0 / 6.0)
  for i in 1..<11 {
    assert_true(r.samples[i].margin <= r.samples[i - 1].margin + 1.0e-9)
  }
}

///|
test "what a stability check refuses" {
  let model = chassis()
  let one = "{\"point\":[0,0,0]}"
  let said = [
    "{}",
    "{\"contacts\":[\{one}]}",
    "{\"contacts\":[\{Array::make(17, one).join(",")}]}",
    "{\"contacts\":[\{one},\{one}]}",
    "{\"contacts\":[\{one},{\"occurrence\":\"No such part\",\"point\":[0,0,0]}]}",
    "{\{CORNERS},\"payload\":{\"mass_kg\":0,\"point\":[0,0,0]}}",
    "{\{CORNERS},\"payload\":{\"mass_kg\":1e12,\"point\":[0,0,0]}}",
    "{\{CORNERS},\"payload\":{\"mass_kg\":\"heavy\",\"point\":[0,0,0]}}",
    "{\{CORNERS},\"payload\":{\"mass_kg\":1}}",
    "{\{CORNERS},\"study\":\"No such study\"}",
    "{\{CORNERS},\"samples\":2}",
  ].map(text => refusal(() => ignore(@motion.stability(model, asked(text)))))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`contacts` must list 2 to 16 of them",
      #|  "`contacts` must list 2 to 16 of them",
      #|  "`contacts` must list 2 to 16 of them",
      #|  "the contacts must be two different points on the ground",
      #|  "no occurrence `No such part`",
      #|  "`payload.mass_kg` must be a positive number of kg",
      #|  "`payload.mass_kg` must be a number of kg above 0 and below 1e12",
      #|  "`payload.mass_kg` must be a positive number of kg",
      #|  "a payload without an occurrence needs its `point` in the world",
      #|  "no motion study `No such study`",
      #|  "`samples` needs a `study`",
      #|]
    ),
  )
}
