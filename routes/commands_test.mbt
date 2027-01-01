// Saved cable routes and their check, on a small design with a hinge.

///|
/// Two boxes with a hinge along z at the origin of B, and a part C in a component placed twice.
fn hinged() -> @build.Model raise {
  let turn = "[1,0,0,0],[0,1,0,0],[0,0,1,0]"
  let snap = "\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}"
  let box = (id : Int32, component : Int32) => {
    "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"box\",\"component\":\{component},\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"20\",\"width\":\"10\",\"height\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"Body\{component}\"]}"
  }
  let place = (
    id : Int32,
    component : Int32,
    parent : Int32,
    name : String,
    at : String,
  ) => {
    "{\"id\":\{id},\"component\":\{component},\"parent\":\{parent},\"name\":\"\{name}\",\"grounded\":\{id == 20},\"transform\":[\{turn},[\{at},1]]}"
  }
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"top\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"components\":[{\"id\":1,\"name\":\"A\",\"parent\":0},{\"id\":2,\"name\":\"B\",\"parent\":0},{\"id\":3,\"name\":\"Sub\",\"parent\":0},{\"id\":4,\"name\":\"C\",\"parent\":3}],\"occurrences\":[" +
      [
        place(20, 1, 0, "A:1", "0,0,0"),
        place(21, 2, 0, "B:1", "0,0,0"),
        place(22, 3, 0, "Sub:1", "50,0,0"),
        place(23, 3, 0, "Sub:2", "90,0,0"),
        place(24, 4, 3, "C:1", "0,5,0"),
      ].join(",") +
      "],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Hinge\",\"kind\":\"revolute\",\"a\":{\"occurrence\":20,\{snap}},\"b\":{\"occurrence\":21,\{snap}},\"values\":[0]}]},\"features\":[\{box(10, 1)},\{box(11, 2)},\{box(12, 4)}]}",
    ),
  )
}

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
}

///|
fn dist(a : @values.Vec3, b : @values.Vec3) -> Double {
  @geom.Vec3Geom::len(b - a)
}

///|
fn near(a : Double, b : Double, by~ : Double) -> Unit raise {
  if !((a - b).abs() <= by) {
    fail("\{a} is not \{b}")
  }
}

///|
fn on(
  part : String,
  point : @values.Vec3,
  radius? : Double,
  round~ : Bool = false,
  direction? : @values.Vec3,
  slides~ : Bool = false,
  normal? : @values.Vec3,
) -> @routes.NewAnchor {
  { on: Named(part), point, radius, round, direction, slides, normal, }
}

///|
fn why(f : () -> Unit raise) -> String {
  f() catch {
    @timeline.Refused(why) => return why
    e => return "\{e}"
  }
  "done"
}

///|
fn refused(
  model : @build.Model,
  anchors : Array[@routes.NewAnchor],
  length? : @routes.CableLength,
  ribbon? : @cables.Ribbon,
  od? : Double,
) -> String {
  why(() => ignore(@routes.create(model, anchors, length?, ribbon?, od?)))
}

///|
test "a route is saved on its parts, listed, changed and deleted" {
  let model = hinged()
  let made = @routes.create(
    model,
    [
      on("A", at(0, 0, 5)),
      { ..on("", at(60, 5, 5)), on: Along([22, 24]), },
      on("0", at(0, 0, 30)),
    ],
    od=3.0,
  )
  assert_eq((made.id, made.name), (60, "Route1"))
  assert_eq(made.anchors.map(a => (a.path, a.component)), [
    ([20], 1),
    ([22, 24], 4),
    ([], 0),
  ])
  assert_eq(made.anchors[1].point, at(10, 0, 5))
  let model = @build.Model::open(model.design.save())
  guard! @routes.listed(model) is [(kept, seen)]
  assert_eq(kept, made)
  assert_eq(seen.map(s => s.unwrap().at), [
    at(0, 0, 5),
    at(60, 5, 5),
    at(0, 0, 30),
  ])
  let _ = @routes.edit(model, 60, name="Harness", od=None)
  assert_eq(@routes.find(model.design, "Harness"), 60)
  assert_eq(@routes.cable_routes(model.design)[0].od, None)
  // One that changes nothing leaves the design as it was.
  let before = model.design.save()
  let _ = @routes.edit(model, 60, name="Harness")
  assert_eq(model.design.save(), before)
  @routes.delete(model, 60)
  assert_true(@routes.cable_routes(model.design).is_empty())
}

///|
test "what a route can't be is refused in words" {
  let model = hinged()
  let two = [on("A", at(0, 0, 0)), on("B", at(20, 0, 0))]
  debug_inspect(
    [
      refused(model, [two[0]]),
      refused(model, [on("C:1", at(0, 0, 0)), two[1]]),
      refused(model, [on("nothing", at(0, 0, 0)), two[1]]),
      refused(model, [on("99", at(0, 0, 0)), two[1]]),
      refused(model, [{ ..two[0], on: Along([24]), }, two[1]]),
      refused(model, [on("A", at(0.0 / 0.0, 0, 0)), two[1]]),
      refused(model, [{ ..two[0], radius: Some(-1.0), }, two[1]]),
      refused(model, [{ ..two[0], radius: Some(1.0), round: true, }, two[1]]),
      refused(model, [two[0], { ..two[0], round: true, }, two[1]]),
      refused(model, [{ ..two[0], slides: true, }, two[1]]),
      refused(model, [{ ..two[0], normal: Some(at(0, 0, 1)), }, two[1]]),
      refused(model, [{ ..two[0], direction: Some(at(0, 0, 0)), }, two[1]]),
      refused(model, two, od=0.0),
      refused(model, two, length=Cut(19.0)),
      refused(model, two, length=Spans([19.0])),
      refused(model, two, length=Spans([19.0, 3.0])),
      refused(model, two, ribbon={ width: 1, thickness: 2, }),
      refused(model, two, ribbon={ width: 5, thickness: 0.3, }, od=1.0),
      refused(model, two, ribbon={ width: 5, thickness: 0.3, }, length=Cut(30)),
    ],
    content=(
      #|[
      #|  "a route has 2…64 anchors along it",
      #|  "the occurrence has multiple placements; give its full occurrence path in `occurrence`",
      #|  "no occurrence `nothing`",
      #|  "no occurrence `99`",
      #|  "that placement is gone",
      #|  "an anchor's point must be three numbers",
      #|  "anchor 1's radius must be above 0, in mm (smaller than 1e7)",
      #|  "anchor 1 is an end of the route: only a corner between two spans can be rounded",
      #|  "anchor 2 is to be rounded without a bend radius: give the anchor one",
      #|  "anchor 1 is an end of the route: the cable slides only through a corner",
      #|  "an anchor's normal holds a flat cable's face: give the route a width and a thickness",
      #|  "an anchor's direction must be three numbers of some length",
      #|  "the cable's diameter must be above 0, in mm (smaller than 1e7)",
      #|  "a cable of 19 mm is shorter than the anchors are apart as shown (20 mm)",
      #|  "span 1 holds 19 mm, shorter than its anchors are apart as shown (20 mm)",
      #|  "there must be one length for each span: 1 for 2 anchors",
      #|  "a flat cable's width is across its face: at least its thickness",
      #|  "a flat cable's size is its width and thickness: leave the diameter out",
      #|  "a flat cable of set lengths is not solved yet: it is laid along its anchors, so leave the lengths out",
      #|]
    ),
  )
  assert_true(@routes.cable_routes(model.design).is_empty())
}

///|
test "an anchor whose part is gone is broken and its route isn't drawn" {
  let model = hinged()
  let _ = @routes.create(model, [on("A", at(0, 0, 0)), on("B", at(20, 0, 0))])
  assert_eq(@routes.drawn(model).map(d => (d.0, d.1, d.2.length())), [
    (60, "Route1", 2),
  ])
  let text = @utf8.decode(model.design.save())
  // Another component is placed there.
  let other = @build.Model::open(
    @utf8.encode(
      text.replace(
        old="\"id\":21,\"component\":2",
        new="\"id\":21,\"component\":1",
      ),
    ),
  )
  assert_true(@routes.listed(other)[0].1 is [Ok(_), Err(Component)])
  assert_true(@routes.drawn(other).is_empty())
  let gone = @build.Model::open(
    @utf8.encode(
      text.replace(old="\"occurrence\":[21]", new="\"occurrence\":[29]"),
    ),
  )
  assert_true(@routes.listed(gone)[0].1 is [Ok(_), Err(Path)])
  inspect(
    why(() => ignore(@routes.check(gone, Saved(60)))),
    content=(
      #|anchor 2 is broken: its occurrence path no longer resolves
    ),
  )
}

///|
test "a cable of set lengths follows a hinge" {
  let model = hinged()
  let route = @routes.create(
    model,
    [
      on("A", at(20, 0, 0), direction=at(-1, 0, 0)),
      on("B", at(0, 10, 0), direction=at(0, 1, 0)),
    ],
    length=Cut(40),
    od=2.0,
  )
  let now = @routes.check(model, Saved(route.id))
  assert_eq(now.points.length(), 1)
  near(now.routed[0].unwrap(), 40.0, by=1.0e-6)
  let motion : Map[String, Json] = {
    "joint": "Hinge",
    "from": 0,
    "to": 90,
    "samples": 7,
  }
  let moved = @routes.check(model, Saved(route.id), motion~)
  assert_eq(moved.points.length(), 7)
  // B's point goes round a quarter of a circle.
  near(dist(moved.points[6][1], at(10, 0, 0)), 0.0, by=1.0e-9)
  assert_true(moved.routed.all(l => l is Some(l) && (l - 40.0).abs() < 1.0e-6))
  assert_eq(moved.cable.unwrap().followed_accepted, None)
  // An accepted shape is what a check starts from; new lengths end it.
  let _ = @routes.accept(model, route.id)
  let again = @routes.check(model, Saved(route.id)).cable.unwrap()
  assert_eq(again.followed_accepted, Some(true))
  let model = @build.Model::open(model.design.save())
  near(
    @routes.cable_routes(model.design)[0].accepted.unwrap().length(),
    40.0,
    by=1.0e-6,
  )
  let edited = @routes.edit(model, route.id, length=Some(Cut(50)))
  assert_true(edited.accepted is None)
  inspect(
    why(() => {
      ignore(
        @routes.check(model, Saved(route.id), wall={
          on: Named("A"),
          point: at(0, 0, 0),
          normal: at(0, 0, 0),
          radius: None,
        }),
      )
    }),
    content=(
      #|the wall needs a point and a direction on a part that is placed
    ),
  )
}

///|
test "a damaged route is told" {
  let design = (route : String) => {
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[],\"cable_routes\":[\{route}]}",
      ),
    )
  }
  debug_inspect(
    [
      "1", "{}", "{\"id\":1,\"anchors\":{}}", "{\"id\":1,\"anchors\":[{\"occurrence\":[-1],\"component\":0,\"point\":[0,0,0]}]}",
      "{\"id\":1,\"anchors\":[{\"occurrence\":[],\"component\":0,\"point\":[0,0]}]}",
      "{\"id\":1,\"anchors\":[],\"section\":{\"kind\":\"round\"}}", "{\"id\":1,\"anchors\":[],\"accepted\":{\"spans\":[{}]}}",
      "{\"id\":1,\"anchors\":[],\"lengths\":[true]}",
    ].map(r => why(() => ignore(@routes.cable_routes(design(r))))),
    content=(
      #|[
      #|  "damaged design: the record of a cable route",
      #|  "damaged design: `id` of a cable route",
      #|  "damaged design: `anchors` of a cable route",
      #|  "damaged design: `occurrence` of a cable route",
      #|  "damaged design: `point` of a cable route",
      #|  "damaged design: `section` of a cable route",
      #|  "damaged design: `accepted` of a cable route",
      #|  "damaged design: `lengths` of a cable route",
      #|]
    ),
  )
  let bare = @build.Model::of(
    design("{\"id\":1,\"name\":\"x\",\"anchors\":[]}"),
  )
  inspect(
    why(() => ignore(@routes.listed(bare))),
    content=(
      #|route `x` lists 2…64 anchors along it
    ),
  )
}
