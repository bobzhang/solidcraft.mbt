///|
/// A plate 40 × 30 × Height with a pin on it, and a sheet of extras.
fn opened(rest~ : String = "", params~ : String = "") -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[{\"name\":\"Width\",\"expr\":\"40\",\"unit\":\"mm\",\"comment\":\"\"},{\"name\":\"Height\",\"expr\":\"Width / 4\",\"unit\":\"mm\",\"comment\":\"\"}\{params}]," +
        "\"features\":[{\"id\":1,\"name\":\"Plate\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"Width\",\"width\":\"30\",\"height\":\"Height\",\"operation\":\"new_body\",\"param_names\":[\"a1\",\"b1\",\"c1\"],\"body_names\":[\"Plate\"]}," +
        "{\"id\":2,\"name\":\"Pin\",\"type\":\"box\",\"corner\":[5,5,0],\"length\":\"5\",\"width\":\"5\",\"height\":\"50\",\"operation\":\"join\",\"param_names\":[\"a2\",\"b2\",\"c2\"]}," +
        "{\"id\":3,\"name\":\"Lid\",\"type\":\"box\",\"corner\":[0,0,80],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"param_names\":[\"a3\",\"b3\",\"c3\"],\"body_names\":[\"Lid\"]}]\{rest}}",
      ),
    ),
  )
}

///|
/// The table as text, with a star at the active row, and the bodies with their sizes.
fn seen(model : @build.Model) -> String raise {
  let table = model.design.configurations()
  let rows = table.rows.map(row => {
    let star = if table.active == Some(row.name) { "*" } else { "" }
    "\{star}\{row.id} \{row.name}: \{row.cells.join(" | ")}"
  })
  let bodies = model
    .bodies()
    .map(b => {
      let mut most = 0.0
      let mut high = 0.0
      if b.brep is Some(brep) {
        for v in brep.vertices {
          most = Double::max(most, v.point.x)
          high = Double::max(high, v.point.z)
        }
      }
      "\{b.name} to \{most} \{high}"
    })
  [
    table.columns.map(c => c.1).join(" | "),
    ..rows,
    if table.matches {
      "as the row"
    } else {
      "not as the row"
    },
    ..bodies,
  ].join("\n")
}

///|
fn refused(change : () -> Unit raise) -> String {
  try {
    change()
    "done"
  } catch {
    e => @timeline.said(e)
  }
}

///|
/// Three rows: the pin is left out of the second, the third is wide.
fn three() -> @build.Model raise {
  let model = opened()
  @configs.configure(model, [Param("Width"), Suppress(2), Appearance("Lid")])
  @configs.set_row(model, Name("Bare"), values=[("suppress:Pin", "yes")])
  |> ignore
  @configs.set_row(model, Name("Wide"), values=[
    ("param:Width", "60"),
    ("appearance:Lid", "{\"name\":\"Red\",\"color\":[200,10,10]}"),
  ])
  |> ignore
  model
}

///|
test "rows are made, switched to and taken from the design" {
  let model = three()
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|*100 Default: 40 | false | 
      #|101 Bare: 40 | yes | 
      #|102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|as the row
      #|Plate to 40 50
      #|Lid to 10 90
    ),
  )
  let done = @configs.activate(model, Name("Wide"))
  inspect(done.failing.length(), content="0")
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|100 Default: 40 | false | 
      #|101 Bare: 40 | yes | 
      #|*102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|as the row
      #|Plate to 60 50
      #|Lid to 10 90
    ),
  )
  @configs.activate(model, Name("Bare")) |> ignore
  model.design.set_parameter("Width", "44 mm") |> ignore
  model.update()
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|100 Default: 40 | false | 
      #|*101 Bare: 40 | yes | 
      #|102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|not as the row
      #|Plate to 44 11
      #|Lid to 10 90
    ),
  )
  inspect(
    @configs.take(model).0.join(", "),
    content=(
      #|param:Width, suppress:Pin
    ),
  )
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|100 Default: 40 | false | 
      #|*101 Bare: 44 mm | true | 
      #|102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|as the row
      #|Plate to 44 11
      #|Lid to 10 90
    ),
  )
  let copy = @build.Model::of(@design.Design::open(model.design.save()))
  assert_eq(seen(copy), seen(model))
}

///|
test "rows are renamed, moved and deleted, and columns go with their cells" {
  let model = three()
  @configs.set_row(model, Name("Default"), rename="Usual") |> ignore
  @configs.move_row(model, Name("Wide"), 0)
  @configs.delete_row(model, Name("Bare"))
  @configs.remove_column(model, Suppress(2))
  inspect(
    seen(model),
    content=(
      #|param:Width | appearance:Lid
      #|102 Wide: 60 | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|*100 Usual: 40 | 
      #|as the row
      #|Plate to 40 50
      #|Lid to 10 90
    ),
  )
  @configs.set_row(model, Name("Usual 2"), from=Name("Wide")) |> ignore
  inspect(
    model.design.configurations().rows.map(r => r.name).join(", "),
    content=(
      #|Wide, Usual, Usual 2
    ),
  )
}

///|
test "what can't be is refused, and the design stays" {
  let model = three()
  let before = model.design.save()
  let whys = [
    refused(() => @configs.configure(model, [Param("None")])),
    refused(() => @configs.configure(model, [Material("Nobody")])),
    refused(() => @configs.set_row(model, Id(5)) |> ignore),
    refused(() => @configs.set_row(model, Name(" ")) |> ignore),
    refused(() => @configs.set_row(model, Name("Wide"), rename="Bare") |> ignore),
    refused(() => @configs.set_row(model, Name("New"), rename="Bare") |> ignore),
    refused(() => {
      @configs.set_row(model, Name("Wide"), values=[("suppress:Pin", "maybe")])
      |> ignore
    }),
    refused(() => {
      @configs.set_row(model, Name("Wide"), values=[("param:Width", "Height")])
      |> ignore
    }),
    refused(() => {
      @configs.set_row(model, Name("Wide"), values=[("height", "1")]) |> ignore
    }),
    refused(() => @configs.move_row(model, Name("Wide"), 3)),
    refused(() => @configs.delete_row(model, Name("Gone"))),
    refused(() => @configs.activate(model, Name("Gone")) |> ignore),
    refused(() => @configs.remove_column(model, Suppress(3))),
    refused(() => @configs.put_rules(model, [Json::object(Map([]))])),
  ]
  inspect(
    whys.join("\n"),
    content=(
      #|no parameter `None`
      #|no body `Nobody`
      #|no row 5
      #|`name` is required
      #|configuration name already exists
      #|rename requires an existing row and a nonempty name up to 128 bytes
      #|suppression must be true or false
      #|parameter `Width`: circular reference: Width → Height → Width
      #|`height` is not a column (config.column adds one)
      #|valid index required
      #|no row `Gone`
      #|unknown configuration `Gone`
      #|not a column of the table
      #|configuration rules: rule id and name are required
    ),
  )
  assert_eq(model.design.save(), before)
}

///|
fn rule(id : String, condition : String, effect : String) -> Json raise {
  @json.parse(
    "{\"id\":\"\{id}\",\"name\":\"\{id}\",\"condition\":\{condition},\"effect\":\{effect}}",
  )
}

///|
let wide : String = "{\"type\":\"parameter\",\"parameter\":\"Width\",\"operator\":\"gt\",\"expression\":\"50\"}"

///|
test "rules set what follows from a row, and hold for changes by hand" {
  let model = three()
  @configs.put_rules(model, [
    rule(
      "no lid", wide, "{\"type\":\"drive_suppression\",\"feature\":3,\"value\":true}",
    ),
  ])
  let done = @configs.activate(model, Name("Wide"))
  inspect(done.rules.join(", "), content="no lid")
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|100 Default: 40 | false | 
      #|101 Bare: 40 | yes | 
      #|*102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|as the row
      #|Plate to 60 50
    ),
  )
  @configs.activate(model, Name("Default")) |> ignore
  inspect(
    seen(model),
    content=(
      #|param:Width | suppress:Pin | appearance:Lid
      #|*100 Default: 40 | false | 
      #|101 Bare: 40 | yes | 
      #|102 Wide: 60 | false | {"name":"Red","color":[200,10,10],"opacity":1.0}
      #|as the row
      #|Plate to 40 50
      #|Lid to 10 90
    ),
  )
  model.design.set_parameter("Width", "70") |> ignore
  model.update()
  inspect(
    model.bodies().map(b => b.name).join(", "),
    content=(
      #|Plate
    ),
  )
  let why = refused(() => {
    @configs.put_rules(model, [
      rule(
        "narrow", "{\"type\":\"always\"}", "{\"type\":\"parameter_range\",\"parameter\":\"Width\",\"minimum\":\"10\",\"maximum\":\"55\"}",
      ),
    ])
  })
  inspect(
    why,
    content=(
      #|row `Wide`: configuration rules: rule `narrow` restricts the final value
    ),
  )
  inspect(
    refused(() => {
      for name in ["Default", "Bare", "Wide"] {
        @configs.delete_row(model, Name(name))
      }
    }),
    content=(
      #|delete rules before deleting the last configuration row
    ),
  )
  @configs.move_rule(model, "no lid")
  inspect(model.design.configurations().rules.length(), content="0")
}

///|
test "a rule that must hold refuses a change by hand" {
  let model = three()
  @configs.delete_row(model, Name("Wide"))
  @configs.put_rules(model, [
    @json.parse(
      "{\"id\":\"r\",\"name\":\"narrow\",\"enforce_on_edit\":true,\"condition\":{\"type\":\"always\"},\"effect\":{\"type\":\"allow_parameter_values\",\"parameter\":\"Width\",\"expressions\":[\"40\",\"4.4 cm\"]}}",
    ),
  ])
  model.design.set_parameter("Width", "44") |> ignore
  inspect(
    refused(() => model.design.set_parameter("Width", "45") |> ignore),
    content=(
      #|configuration rules: rule `narrow` restricts the final value
    ),
  )
}

///|
test "damaged tables are refused and do no harm" {
  for
    table in [
      "7", "{\"columns\":7}", "{\"columns\":[7]}", "{\"columns\":[{\"suppress\":-1}]}",
      "{\"rows\":[7,{}]}", "{\"columns\":[{\"param\":\"Width\"}],\"rows\":[{\"id\":4,\"name\":\"a\",\"cells\":[]}],\"active\":\"a\"}",
      "{\"rules\":[7],\"rows\":[{\"id\":4,\"name\":\"a\",\"cells\":[]}]}", "{\"rules\":[{\"id\":\"a\"}]}",
      "{\"columns\":[{\"suppress_folder\":9}],\"rows\":[{\"id\":4,\"name\":\"a\",\"cells\":[\"true\"]}]}",
      "{\"columns\":[{\"suppress\":77}],\"rows\":[{\"id\":4,\"name\":\"a\",\"cells\":[\"true\"]}],\"row_identities\":{\"4\":-3,\"5\":\"x\"}}",
    ] {
    let model = opened(rest=",\"configs\":\{table}") catch { _ => continue }
    for
      change in [
        () => @configs.activate(model, Name("a")) |> ignore,
        () => @configs.take(model, key=Name("a")) |> ignore,
        () => @configs.failures(model) |> ignore,
        () => @configs.move_rule(model, "a"),
      ] {
      let before = model.design.save()
      if refused(() => change()) != "done" {
        assert_eq(model.design.save(), before)
      }
    }
    refused(() => @configs.set_row(model, Name("b")) |> ignore) |> ignore
  }
}
