// The check of a cable against parts, ported from `crates/engine/src/cmd/motion_tests.rs`, on designs
// written out here.

///|
const PI : Double = 3.141592653589793

///|
/// A step that makes a box.
fn box_step(
  id : Int32,
  component : Int32,
  name : String,
  corner : String,
  size : String,
) -> String {
  "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"box\",\"component\":\{component},\"corner\":[\{corner}],\"length\":\{size},\"operation\":\"new_body\",\"body_names\":[\"\{name}\"]}"
}

///|
/// Part A stands still and part B turns round z; D stands
/// still too. `steps` are their bodies.
fn turning(steps : Array[String]) -> @build.Model raise {
  let snap = "\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}"
  let names = ["A", "B", "D"]
  let components = names.mapi((i, n) => {
    "{\"id\":\{i + 1},\"name\":\"\{n}\",\"parent\":0}"
  })
  let occurrences = names.mapi((i, n) => {
    "{\"id\":\{i + 20},\"component\":\{i + 1},\"parent\":0,\"name\":\"\{n}:1\",\"grounded\":\{i != 1},\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}"
  })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"top\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[\{components.join(",")}],\"occurrences\":[\{occurrences.join(",")}],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Hinge\",\"kind\":\"revolute\",\"flip\":true,\"a\":{\"occurrence\":20,\{snap}},\"b\":{\"occurrence\":21,\{snap}},\"values\":[0]}]},\"features\":[\{steps.join(",")}]}",
    ),
  )
}

///|
/// A cable as long as a quarter of a circle of 20 mm, and a cube of 1 mm where its middle is at
/// rest, `off` along x from it. B has a like cube when it `rides`.
fn quarter(
  off~ : Double = 0.0,
  rides~ : Bool = false,
) -> (@build.Model, UInt64) raise {
  let mid = 14.142135623730951
  let cube = (id : Int32, component : Int32, name : String, off : Double) => {
    box_step(
      id,
      component,
      name,
      "\"\{mid - 10.5 + off}\",\"\{29.5 - mid}\",\"11.5\"",
      "\"1\",\"width\":\"1\",\"height\":\"1\"",
    )
  }
  let model = turning(
    [
      cube(10, 3, "Block", off),
      box_step(
        11, 2, "Arm", "\"-2.5\",\"0\",\"3\"", "\"5\",\"width\":\"30\",\"height\":\"4\"",
      ),
      ..if rides {
        [cube(12, 2, "Rider", 0.0)]
      } else {
        []
      },
    ],
  )
  let route = @routes.create(
    model,
    [
      on("A", at(-10, 10, 12), direction=at(1, 0, 0)),
      on("B", at(10, 30, 12), direction=at(0, 1, 0)),
    ],
    length=Cut(10.0 * PI),
    od=2.0,
  )
  (model, route.id)
}

///|
fn sweep(to : Double, samples : Int32) -> Map[String, Json] {
  {
    "joint": "Hinge",
    "from": 0,
    "to": Json::number(to),
    "samples": Json::number(samples.to_double()),
  }
}

///|
test "a cable of set lengths runs through a part that its anchors' line misses" {
  let (model, id) = quarter()
  let found = @routes.check(
    model,
    Saved(id),
    against=Cable([Named("D")]),
    motion=sweep(-10, 11),
  ).overlaps.unwrap()
  assert_eq(found.samples.length(), 11)
  let volumes = found.samples.map(s => {
    guard s is [Overlaps(v)] else { return -1.0 }
    v
  })
  assert_true(volumes.all(v => v > 0.0))
  assert_true(volumes[0] > 0.99)
  assert_true(volumes[10] < volumes[0])
  let line = @routes.check(
    model,
    Saved(id),
    against=Tube([Named("D:1")]),
    motion=sweep(0, 2),
  )
  assert_true(line.overlaps is None)
  near(line.clearance.unwrap().nearest.unwrap().2, 4.131543, by=1.0e-4)
  // Too far for the cable, there is no answer. Just before that it bends too sharply at its ends
  // for a body here; the original makes one.
  let found = @routes.check(
    model,
    Saved(id),
    against=Cable([Named("D")]),
    motion=sweep(-15, 16),
  ).overlaps.unwrap()
  let missing = found.samples.filter_map(s => {
    if s is [Unchecked(why)] {
      Some(why)
    } else {
      None
    }
  })
  debug_inspect(
    missing,
    content=(
      #|[
      #|  "the cable's body could not be made at this pose: the profile reaches past the centre of a bend in the path: it must stay inside the radius of every bend it turns towards",
      #|  "the cable is 0.1 mm too short to reach from anchor 1 to anchor 2 at this pose",
      #|  "the cable is 0.3 mm too short to reach from anchor 1 to anchor 2 at this pose",
      #|  "the cable is 0.6 mm too short to reach from anchor 1 to anchor 2 at this pose",
      #|]
    ),
  )
}

///|
test "a cable that passes a part is apart from it" {
  let (model, id) = quarter(off=2.5)
  let found = @routes.check(
    model,
    Saved(id),
    against=Cable([Named("D")]),
    motion=sweep(-10, 11),
  ).overlaps.unwrap()
  assert_true(found.samples.all(s => s is [Apart]))
}

///|
test "a part that moves is checked where it is" {
  let (model, id) = quarter(rides=true)
  let found = @routes.check(
    model,
    Saved(id),
    against=Cable([Named("B:1")]),
    motion=sweep(-10, 11),
  ).overlaps.unwrap()
  let rider = found.bodies.search_by(b => b.contains("Rider")).unwrap()
  let arm = found.bodies.search_by(b => b.contains("Arm")).unwrap()
  assert_true(found.samples[0][rider] is Overlaps(v) && v > 0.99)
  assert_true(found.samples[10][rider] is Apart)
  assert_true(found.samples.all(s => s[arm] is Apart))
}

///|
test "the gap between a cable's line and a wall" {
  let model = turning([
    box_step(
      10, 3, "Wall", "\"50\",\"-50\",\"-50\"", "\"10\",\"width\":\"100\",\"height\":\"100\"",
    ),
  ])
  let anchors = [on("A", at(10, 0, 5)), on("B", at(0, 30, 5))]
  let sweep = sweep(360, 5)
  let check = (against : @routes.Against, od : Double?) => {
    @routes.check(
      model,
      Unsaved(anchors, lengths=None),
      od?,
      against~,
      motion=sweep,
    )
  }
  let gap = check(Tube([Named("D")]), Some(6)).clearance.unwrap()
  assert_true(gap.stopped_at is None)
  guard! gap.nearest is Some((sample, body, mm, at))
  // What the tube's flat sides may be off comes off the 20 mm.
  near(mm, 20.0 - 3.0 * (1.0 - @det.cos(PI / 16.0)), by=1.0e-9)
  assert_true(sample is (1 | 3))
  assert_eq(body, "Wall")
  near(at.x, 50.0, by=1.0e-6)
  assert_true(at.y * at.y + (at.z - 5.0) * (at.z - 5.0) <= 9.0 + 1.0e-6)
  debug_inspect(
    [
      why(() => ignore(check(Tube([Named("D")]), None))),
      why(() => ignore(check(Tube([Named("root")]), Some(6)))),
      why(() => ignore(check(Tube([Named("Q")]), Some(6)))),
      why(() => ignore(check(Cable([Named("D")]), Some(6)))),
    ],
    content=(
      #|[
      #|  "the check against parts needs the cable's diameter",
      #|  "the design itself is no part to check against",
      #|  "no occurrence `Q`",
      #|  "only a cable of set lengths has a body to check: give the route lengths",
      #|]
    ),
  )
}
