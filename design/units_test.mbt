///|
fn sized(
  params : String,
  length : String,
  width : String,
  height : String,
  more~ : String = "",
) -> @design.Design raise {
  @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[\{params}],\"features\":[{\"id\":1,\"name\":\"B1\",\"type\":\"box\",\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"\{length}\",\"width\":\"\{width}\",\"height\":\"\{height}\",\"operation\":\"new_body\",\"suppressed\":false,\"param_names\":[\"a1\",\"a2\",\"a3\"]}]\{more}}",
    ),
  )
}

///|
fn param(name : String, expr : String, unit~ : String = "") -> String {
  "{\"name\":\"\{name}\",\"expr\":\"\{expr}\",\"unit\":\"\{unit}\"}"
}

///|
/// The parameters as they are written, and the three sizes of the box.
fn written(design : @design.Design) -> String raise {
  let f = design.feature_fields(1)
  let sizes = ["length", "width", "height"].map(name => {
    match f.get(name) {
      Some(String(text)) => text
      _ => ""
    }
  })
  let values = design
    .parameters()
    .filter(p => p.source is Input)
    .map(p => "\{p.value.unwrap_or(0.0)}")
  let own = design
    .parameters()
    .filter(p => p.source is User)
    .map(p => "\{p.name}=\{p.expression}")
  "\{design.units()} \{own.join(", ")} | \{sizes.join(", ")} | [\{values.join(", ")}]"
}

///|
fn why(change : () -> Unit raise) -> String {
  try change() catch {
    e => e.to_string()
  } noraise {
    _ => "nothing refused"
  }
}

///|
test "sizes stay in other units" {
  let design = sized(param("w", "10"), "w", "w + 1", "10/2")
  debug_inspect(
    design.change_units("in"),
    content=(
      #|["w"]
    ),
  )
  inspect(
    written(design),
    content=(
      #|in w=10 mm | w, w + 1 mm, (10/2) * 1 mm | [10, 11, 5]
    ),
  )
  debug_inspect(
    design.change_units("ft"),
    content=(
      #|[]
    ),
  )
  inspect(
    written(design),
    content=(
      #|ft w=10 mm | w, w + 1 mm, (10/2) * 1 mm | [10, 11, 5]
    ),
  )
  debug_inspect(
    design.change_units("ft"),
    content=(
      #|[]
    ),
  )
  let design = sized(
    param("m1", "1 in + 3 mm", unit="mm"),
    "m1 + 1",
    "2 * m1",
    "(20) / 2",
  )
  debug_inspect(
    design.change_units("cm"),
    content=(
      #|[]
    ),
  )
  inspect(
    written(design),
    content=(
      #|cm m1=1 in + 3 mm | m1 + 1 mm, 2 * m1, (20 mm) / 2 | [29.4, 56.8, 10]
    ),
  )
}

///|
/// Where a formula or a count reads the parameter too, it can't have a unit.
test "a parameter that is no length only stays without a unit" {
  let design = sized(
    "\{param("w", "10")},\{param("h", "w * 2")}",
    "w",
    "h",
    "3",
  )
  debug_inspect(
    design.change_units("in"),
    content=(
      #|[]
    ),
  )
  inspect(
    written(design),
    content=(
      #|in w=10, h=w * 2 | (w) * 1 mm, (h) * 1 mm, 3 | [10, 20, 3]
    ),
  )
}

///|
test "what can not be kept is refused" {
  let design = sized(param("w", "10", unit="mm"), "max(w, 1)", "5", "5")
  let before = design.save()
  inspect(
    why(() => design.change_units("in") |> ignore),
    content=(
      #|can't change the units to in: `max(w, 1)` in B1 would come out otherwise; write its unit first
    ),
  )
  assert_eq(design.save(), before)
  inspect(
    why(() => design.change_units("yd") |> ignore),
    content=(
      #|`units` must be one of mm, cm, m, in, ft (not `yd`)
    ),
  )
}

///|
test "rows, rules and drawings in other units" {
  let more =
    #|,"configs":{"columns":[{"param":"w"},{"param":"a3"}],"rows":[{"id":1,"name":"S","cells":["10","5"]},{"id":2,"name":"L","cells":["20","w"]}],"active":"S","rules":[{"id":"r","name":"R","enabled":true,"condition":{"type":"parameter","parameter":"w","operator":"gt","expression":"30"},"effect":{"type":"drive_parameter","parameter":"a3","expression":"7"}}]}
  let design = sized(param("w", "10"), "w", "4", "5", more~)
  let drawing : Json = {
    "format": "solidcraft-drawing/32",
    "id": "0000000000001",
    "name": "One",
    "units": "follow_model",
  }
  design.set_drawings([drawing])
  debug_inspect(
    design.change_units("in"),
    content=(
      #|["w"]
    ),
  )
  inspect(
    written(design),
    content=(
      #|in w=10 mm | w, 4, 5 mm | [10, 4, 5]
    ),
  )
  inspect(
    design.root()["configs"].stringify(),
    content=(
      #|{"columns":[{"param":"w"},{"param":"a3"}],"rows":[{"id":1,"name":"S","cells":["10 mm","5 mm"]},{"id":2,"name":"L","cells":["20 mm","w"]}],"active":"S","rules":[{"id":"r","name":"R","enabled":true,"condition":{"type":"parameter","parameter":"w","operator":"gt","expression":"30 mm"},"effect":{"type":"drive_parameter","parameter":"a3","expression":"7 mm"},"length_unit":"mm"}]}
    ),
  )
  assert_eq(design.drawings(), [drawing])
  design.apply_row(Name("L")) |> ignore
  inspect(
    written(design),
    content=(
      #|in w=20 mm | w, 4, w | [20, 4, 20]
    ),
  )
}
