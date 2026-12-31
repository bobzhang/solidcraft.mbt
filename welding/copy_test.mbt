// The original's test of `weld.copy` (`crates/engine/src/schema/weld.rs`): a base of 100 mm with
// webs whose right sides stand at 4, 44 and 54.

///|
fn webs(first : Double) -> Json {
  let web = (id : Int32, x : Double, wide : Double) => {
    let one = boxed(id, (x, -20.0, 8.0), (wide, 40.0, 32.0))
    one["body_names"] = [if id == 2 { "Web" } else { "Web \{id - 1}" }]
    one
  }
  let base = boxed(1, (-30.0, -20.0, 0.0), (100.0, 40.0, 8.0))
  base["body_names"] = ["Base"]
  let hung = boxed(5, (56.0, -20.0, 14.0), (8.0, 40.0, 26.0))
  hung["body_names"] = ["Hung"]
  features([
    base,
    web(2, -4.0, first),
    web(3, 36.0, 8.0),
    web(4, 46.0, 8.0),
    hung,
  ])
}

///|
test "a weld is copied onto other parts, mirrored or moved" {
  let model = model_of({ "features": webs(8.0) })
  let asked : Map[String, Json] = {
    "weld_type": "fillet",
    "size": { "z": 4 },
    "face": "flat",
    "picks": {
      "line": [
        {
          "body": "Web",
          "index": index_of(model, "Web", (1.0, 0.0, 0.0), 4.0),
          "face": [4, 5, 20],
        },
        {
          "body": "Base",
          "index": index_of(model, "Base", (0.0, 0.0, 1.0), 8.0),
          "face": [6, 5, 8],
        },
      ],
    },
  }
  let id = @welding.create_weld(model, asked).id
  let x = @values.vec3(1.0, 0.0, 0.0)
  let mirror = at => (@values.vec3(at, 0.0, 0.0), x)
  let mirrored = @welding.copy_weld(
    model,
    id,
    onto={ "Web": "Web 2" },
    mirror=mirror(20.0),
  )
  assert_eq(mirrored.number, 2)
  let moved = @welding.copy_weld(
    model,
    id,
    onto={ "Web": "Web 3" },
    offset=x.scale(50.0),
  )
  assert_eq(moved.number, 3)
  for one in @welding.weld_status(model) {
    assert_true(one.status is Built)
    assert_true((volume(one.beads[0]) - 320.0).abs() < 1.0e-6)
  }
  let parts = @welding.welds(model).map(w => {
    w.settings.picks["line"].map(p => p.body.unwrap())
  })
  assert_eq(parts, [["Web", "Base"], ["Web 2", "Base"], ["Web 3", "Base"]])
  let before = saved(model, "welds")
  let zero = x.scale(0.0)
  let says = [
    refusal(() => {
      @welding.copy_weld(
        model,
        id,
        onto={ "Web": "Web 2" },
        offset=@values.vec3(0.0, 0.0, 100.0),
      )
      |> ignore
    }),
    refusal(() => @welding.copy_weld(model, id) |> ignore),
    refusal(() => @welding.copy_weld(model, id, offset=zero) |> ignore),
    refusal(() => @welding.copy_weld(model, id, onto={ "Web": "Web" }) |> ignore),
    refusal(() => {
      @welding.copy_weld(model, id, offset=x, mirror=mirror(0.0)) |> ignore
    }),
    refusal(() => @welding.copy_weld(model, id, mirror=(x, zero)) |> ignore),
    refusal(() => {
      @welding.copy_weld(model, id, onto={ "Web": "Gone" }, offset=x) |> ignore
    }),
    refusal(() => @welding.copy_weld(model, 99) |> ignore),
  ]
  assert_eq(says, [
    "a `line` pick lands on no face of Web 2", "give an offset, a mirror plane or other parts: a copy in place on its own parts welds the joint twice",
    "a copy in place on its own parts welds the joint twice: give an offset, a mirror plane or other parts",
    "a copy in place on its own parts welds the joint twice: give an offset, a mirror plane or other parts",
    "give an offset or a mirror plane, not both", "the mirror plane's normal has no length",
    "the part Gone is not in the design", "weld graphic does not exist",
  ])
  // 6 mm over the base: no bead of 4 bridges that
  let hung = refusal(() => {
    @welding.copy_weld(model, id, onto={ "Web": "Hung" }, offset=x.scale(60.0))
    |> ignore
  })
  assert_false(hung.contains("lands on no"))
  assert_eq(saved(model, "welds"), before)
}

///|
test "a copy starts from where the weld is now" {
  let model = model_of({ "features": webs(8.0) })
  let asked : Map[String, Json] = {
    "weld_type": "fillet",
    "size": { "z": 4 },
    "face": "flat",
    "picks": {
      "line": [
        {
          "body": "Web",
          "index": index_of(model, "Web", (1.0, 0.0, 0.0), 4.0),
          "face": [4, 5, 20],
        },
        {
          "body": "Base",
          "index": index_of(model, "Base", (0.0, 0.0, 1.0), 8.0),
          "face": [6, 5, 8],
        },
      ],
    },
  }
  let id = @welding.create_weld(model, asked).id
  guard saved(model, "welds") is Some(welds) else { fail("no welds") }
  // the web made 10 mm long: its side moves from 4 to 6, which lies at 46 mirrored about 26
  let model = model_of({ "features": webs(10.0), "welds": welds })
  let copy = @welding.copy_weld(
    model,
    id,
    onto={ "Web": "Web 3" },
    mirror=(@values.vec3(26.0, 0.0, 0.0), @values.vec3(1.0, 0.0, 0.0)),
  )
  assert_true((volume(copy.beads[0]) - 320.0).abs() < 1.0e-6)
  let on_web = (n : Int32) => {
    @welding.welds(model)[n].settings.picks["line"][0].face.unwrap().x
  }
  assert_true((on_web(1) - 46.0).abs() < 1.0e-6)
  assert_eq(on_web(0), 4.0)
}
