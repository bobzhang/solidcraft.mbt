// A cable's body along its route, ported from `crates/engine/src/cmd/motion_tests.rs`.

///|
/// The volume, area and centre of a body.
fn mass(model : @build.Model, name : String) -> (Double, @values.Vec3) raise {
  let all = @inspect.masses(model, names=[name])
  (all.volume, all.centre)
}

///|
fn turn(model : @build.Model, degrees : Int32) -> Unit raise {
  ignore(model.drive_joint(50, Values(["\{degrees}"])))
}

///|
test "a cable's body follows its route and keeps its length" {
  let model = turning([])
  let route = @routes.create(
    model,
    [
      on("A", at(-10, 10, 12), direction=at(1, 0, 0)),
      on("B", at(10, 30, 12), direction=at(0, 1, 0)),
    ],
    length=Cut(40),
    od=4.0,
  )
  let made = @routes.body(model, route.id, name="Lead")
  assert_eq((made.body, made.notes), ("Lead", []))
  let of = (length : Double) => PI * 4.0 * length
  let (volume, rest) = mass(model, "Lead")
  near(volume, of(40), by=0.01 * of(40))
  turn(model, 60)
  let (volume, turned) = mass(model, "Lead")
  near(volume, of(40), by=0.01 * of(40))
  assert_true(dist(rest, turned) > 5.0)
  turn(model, 0)
  near(dist(mass(model, "Lead").1, rest), 0.0, by=1.0e-6)
  ignore(@routes.edit(model, route.id, length=Some(Cut(50))))
  near(mass(model, "Lead").0, of(50), by=0.01 * of(50))
  let again = @build.Model::open(model.design.save())
  near(mass(again, "Lead").0, mass(model, "Lead").0, by=1.0e-9)
  // Turned until the cable doesn't reach, there is no body and the step says why.
  ignore(@routes.edit(model, route.id, length=Some(Cut(40))))
  turn(model, -90)
  guard! model.features().iter().find_first(f => f.id == made.feature)
    is Some({ outcome: Failed(why), .. })
  inspect(
    why,
    content=(
      #|the cable of route `Route1` is 4.8 mm too short to reach from anchor 1 to anchor 2 where the parts are now
    ),
  )
  @routes.delete(model, route.id)
  guard! model.features().iter().find_first(f => f.id == made.feature)
    is Some({ outcome: Failed(why), .. })
  inspect(
    why,
    content=(
      #|the cable route of this body was deleted
    ),
  )
}

///|
/// 30 mm along x and then 30 mm along y.
fn corner(
  round~ : Bool = false,
  first? : @values.Vec3,
) -> Array[@routes.NewAnchor] {
  [
    on("A", at(-20, -50, -6), normal?=first),
    if round {
      on("A", at(10, -50, -6), radius=8.0, round=true)
    } else {
      on("A", at(10, -50, -6))
    },
    on("A", at(10, -20, -6)),
  ]
}

///|
test "corners are rounded, or refused where they are sharp" {
  let model = turning([])
  let sharp = @routes.create(model, corner(), od=3.0)
  inspect(
    why(() => ignore(@routes.body(model, sharp.id))),
    content=(
      #|cable route `Route1` turns at anchor 2 without rounding it, and no cable's body turns so: round that corner, give the body a corner radius, or give the route its cable's lengths
    ),
  )
  assert_eq(model.features().length(), 0)
  let round = @routes.create(model, corner(round=true), od=3.0)
  // Two straights of 22 mm and a quarter of a circle of 8 mm.
  let length = 44.0 + 4.0 * PI
  let tube = (length : Double) => PI * 2.25 * length
  let made = @routes.body(model, round.id)
  assert_eq(made.body, "Body1")
  near(mass(model, made.body).0, tube(length), by=1.0e-6 * tube(length))
  let made = @routes.body(model, sharp.id, corner_radius=8.0)
  assert_eq((made.body, made.notes), ("Body2", []))
  near(mass(model, made.body).0, tube(length), by=1.0e-6 * tube(length))
  // 40 mm take more than there is: 30 mm fit, and that is told.
  let made = @routes.body(model, sharp.id, corner_radius=40.0, name="Wide")
  near(mass(model, "Wide").0, tube(15.0 * PI), by=1.0e-3 * tube(15.0 * PI))
  debug_inspect(
    made.notes,
    content=(
      #|["cable route `Route1`: the corner radius of 40 mm does not fit every corner where the parts are now, so the body is rounded less there: anchor 2 at 30 mm"]
    ),
  )
  assert_eq(@routes.cable_routes(model.design)[0], sharp)
  let words = []
  words.push(
    why(() => ignore(@routes.body(model, sharp.id, corner_radius=0.0))),
  )
  words.push(why(() => ignore(@routes.body(model, sharp.id, name="Wide"))))
  words.push(why(() => ignore(@routes.body(model, 7))))
  ignore(@routes.edit(model, sharp.id, length=Some(Spans([31, 31]))))
  words.push(
    why(() => ignore(@routes.body(model, sharp.id, corner_radius=8.0))),
  )
  let bare = @routes.create(model, corner())
  words.push(why(() => ignore(@routes.body(model, bare.id))))
  debug_inspect(
    words,
    content=(
      #|[
      #|  "the corner radius must be above 0, in mm (smaller than 1e7)",
      #|  "there is a body `Wide` already",
      #|  "no route `7`",
      #|  "route `Route1` holds its cable's lengths, so its body has the shape that these give: a corner radius rounds only a route without lengths",
      #|  "route `Route3` has no outside diameter: give it one first",
      #|]
    ),
  )
}

///|
test "a flat cable's body lies as its faces are held" {
  let model = turning([])
  let ribbon = @cables.Ribbon::{ width: 16, thickness: 0.1, }
  let length = 44.0 + 4.0 * PI
  let route = @routes.create(
    model,
    corner(round=true, first=at(0, 1, 0)),
    ribbon~,
  )
  let made = @routes.body(model, route.id)
  near(mass(model, made.body).0, 1.6 * length, by=1.6e-3 * length)
  let route = @routes.create(model, corner(first=at(0, 1, 0)), ribbon~)
  let made = @routes.body(model, route.id, corner_radius=8.0)
  near(mass(model, made.body).0, 1.6 * length, by=1.6e-3 * length)
  // A quarter turn along 40 mm.
  let route = @routes.create(
    model,
    [
      on("A", at(-20, -50, -6), normal=at(0, 0, 1)),
      on("A", at(20, -50, -6), normal=at(0, 1, 0)),
    ],
    ribbon~,
  )
  let made = @routes.body(model, route.id)
  near(mass(model, made.body).0, 64.0, by=0.64)
  // Turned 5° within 1 mm, and held flat on both sides of it.
  let a = 5.0 * PI / 180.0
  let turned = at(0, -@det.sin(a), @det.cos(a))
  let route = @routes.create(
    model,
    [
      on("root", at(0, 0, 0), normal=at(0, 0, 1)),
      on("root", at(100, 0, 0), normal=at(0, 0, 1)),
      on("root", at(101, 0, 0), normal=turned),
      on("root", at(201, 0, 0), normal=turned),
    ],
    ribbon={ width: 4, thickness: 1, },
  )
  let made = @routes.body(model, route.id)
  near(mass(model, made.body).0, 804.0, by=4.02)
  // The face can't look along the cable.
  let route = @routes.create(
    model,
    [on("A", at(-20, -50, -6), normal=at(1, 0, 0)), on("A", at(20, -50, -6))],
    ribbon~,
  )
  inspect(
    why(() => ignore(@routes.body(model, route.id))),
    content=(
      #|anchor 1 of cable route `Route5` has a normal along the route there: a flat cable's face looks across it
    ),
  )
}
