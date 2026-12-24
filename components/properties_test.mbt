// Part properties, as `crates/engine/src/cmd/bom_tests.rs` has them.

///|
fn strip() -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[{\"name\":\"k\",\"expr\":\"4\",\"unit\":\"\"}],\"text_params\":[{\"name\":\"code\",\"text\":\"STRIP\"}],\"metadata\":{\"part_number_expression\":\"'KIT-' + number(k * 2, 0)\"},\"features\":[\{boxed(1, "0,0,0", 0)}],\"components\":[{\"id\":20,\"name\":\"Strip\",\"parent\":0,\"identification_color_index\":0},{\"id\":30,\"name\":\"Full\",\"parent\":0,\"identification_color_index\":1}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"Strip:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":31,\"component\":30,\"parent\":0,\"name\":\"Full:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{\"id\":32,\"component\":20,\"parent\":30,\"name\":\"Strip:2\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]}],\"next_component_color_index\":2}",
      ),
    ),
  )
}

///|
/// What the design keeps of the component `id` under `name`.
fn kept(model : @build.Model, id : Double, name : String) -> Json raise {
  guard model.design.root().get("components") is Some(Array(components)) else {
    fail("no components")
  }
  for c in components {
    if c is Object(c) && c.get("id") is Some(Number(n, ..)) && n == id {
      return c.get(name).unwrap_or(null)
    }
  }
  fail("no component")
}

///|
test "a part number follows the parameters it is built from" {
  let m = strip()
  let design = @components.Active::design()
  let set = (given : Map[String, Json]) => {
    @components.set_properties(m, design, 20, given)
  }
  debug_inspect(
    set({ "part_number_expression": "code + '-' + number(k, 0)" }),
    content=(
      #|["part_number_expression", "part_number"]
    ),
  )
  json_inspect(kept(m, 20, "metadata"), content={
    "part_number_expression": "code + '-' + number(k, 0)",
    "part_number": "STRIP-4",
  })
  m.design.set_parameter("k", "12") |> ignore
  json_inspect(kept(m, 20, "metadata"), content={
    "part_number_expression": "code + '-' + number(k, 0)",
    "part_number": "STRIP-12",
  })
  json_inspect(m.design.root().get("metadata"), content=[
    {
      "part_number_expression": "'KIT-' + number(k * 2, 0)",
      "part_number": "KIT-24",
    },
  ])
  // One that can't be worked out is refused; one that is typed ends it.
  inspect(
    refused(() => set({ "part_number_expression": "'A' + nope" }) |> ignore),
    content=(
      #|`part_number_expression`: unknown parameter `nope`
    ),
  )
  debug_inspect(
    set({ "part_number": "MANUAL-1" }),
    content=(
      #|["part_number", "part_number_expression"]
    ),
  )
  m.design.set_parameter("k", "5") |> ignore
  json_inspect(kept(m, 20, "metadata"), content={ "part_number": "MANUAL-1" })
}

///|
test "part properties are set all or none" {
  let m = strip()
  let design = @components.Active::design()
  let set = (given : Map[String, Json]) => {
    @components.set_properties(m, design, 20, given)
  }
  debug_inspect(
    set({
      "material": "5052-H32",
      "bom_type": "purchased",
      "bom_quantity": "2 * k",
      "values": { "com.example.tool": { "a": [1] } },
      "properties": { "Supplier": "Acme", "Lot": 7 },
      "name_split": {
        "separator": "-",
        "left_property": "No",
        "right_property": "Title",
      },
    }),
    content=(
      #|[
      #|  "name_split",
      #|  "com.example.tool",
      #|  "material",
      #|  "bom_type",
      #|  "bom_quantity",
      #|  "properties.Lot",
      #|  "properties.Supplier",
      #|]
    ),
  )
  json_inspect(kept(m, 20, "metadata"), content={
    "com.example.tool": { "a": [1] },
    "material": "5052-H32",
    "bom_type": "purchased",
    "bom_quantity": "2 * k",
  })
  json_inspect(kept(m, 20, "properties"), content={
    "Lot": "7",
    "Supplier": "Acme",
  })
  json_inspect(kept(m, 20, "name_split"), content={
    "separator": "-",
    "left_property": "No",
    "right_property": "Title",
  })
  let before = m.design.save()
  let bad : Array[Map[String, Json]] = [
    {},
    { "finish": "matt", "bom_type": "gift" },
    { "finish": 4 },
    { "values": { "cost": "4" } },
    { "values": { "com.example.tool": "4" } },
    { "values": [] },
    { "bom_quantity": "0" },
    { "bom_quantity": "2 kg" },
    { "bom_quantity": "2 mm * 3 mm" },
    { "bom_quantity": "30 deg" },
    { "bom_quantity": "many" },
    { "virtual": "yes" },
    { "properties": { " ": "x" } },
    { "properties": { "a": [] } },
    { "finish": "a\u{1}" },
    { "finish": "é".repeat(2049) },
    { "name_split": { "separator": "" } },
    {
      "name_split": {
        "separator": "-",
        "left_property": "A",
        "right_property": "A",
      },
    },
  ]
  inspect(
    bad.map(given => refused(() => set(given) |> ignore)).join("\n"),
    content=(
      #|give part_number, description, revision, material, finish, bom_type, bom_quantity, virtual, values or properties (project, part_number, revision, author, organization, description, material, finish, license, bom_type, bom_quantity, virtual)
      #|`bom_type` is one of normal, phantom, reference, purchased, inseparable, not `gift`
      #|`finish` takes text
      #|`cost` is not a part property: SolidCraft's are project, part_number, revision, author, organization, description, material, finish, license, bom_type, bom_quantity, virtual; another tool's data goes under a reverse-DNS key such as `com.example.tool`
      #|`com.example.tool` must hold an object (a tool keeps its own data as an object under its reverse-DNS key)
      #|`values` must be an object: {key: value, …}
      #|`bom_quantity`: a quantity is above 0 and at most 1e9
      #|`bom_quantity`: not supported yet: mass and volume quantities
      #|`bom_quantity`: not supported yet: area quantities
      #|`bom_quantity`: a quantity is a number of pieces or a length, not an angle
      #|`bom_quantity`: unknown parameter `many`
      #|`virtual` is true or false
      #|property name ` ` must be 1…128 bytes of text without control characters
      #|property `a` takes text
      #|`finish` has a control character
      #|`finish` is longer than 4096 bytes
      #|`name_split` takes separator, left_property and right_property, all text
      #|`name_split` must use two distinct property names
    ),
  )
  assert_eq(m.design.save(), before)
  debug_inspect(
    set({
      "material": "",
      "bom_type": null,
      "bom_quantity": "",
      "values": { "com.example.tool": null },
      "properties": { "Supplier": "", "Lot": null },
      "name_split": null,
    }),
    content=(
      #|[
      #|  "name_split",
      #|  "com.example.tool",
      #|  "material",
      #|  "bom_type",
      #|  "bom_quantity",
      #|  "properties.Lot",
      #|  "properties.Supplier",
      #|]
    ),
  )
  json_inspect(kept(m, 20, "metadata"), content=null)
  json_inspect(kept(m, 20, "properties"), content=null)
}

///|
test "what can be virtual" {
  let m = strip()
  let design = @components.Active::design()
  let on : Map[String, Json] = { "virtual": true }
  inspect(
    refused(() => @components.set_properties(m, design, 30, on) |> ignore),
    content=(
      #|`Full` is a virtual component: it can't hold bodies, sketches or components
    ),
  )
  inspect(
    refused(() => {
      let active = @components.activate(m, 20)
      @components.set_properties(m, active, 20, on) |> ignore
    }),
    content=(
      #|the active component can't be virtual: activate another one first
    ),
  )
  inspect(
    refused(() => @components.set_properties(m, design, 0, on) |> ignore),
    content=(
      #|the root is the design: its properties are document.metadata.set's
    ),
  )
  debug_inspect(
    @components.set_properties(m, design, 20, on),
    content=(
      #|["virtual"]
    ),
  )
  json_inspect(kept(m, 20, "metadata"), content={ "virtual": true })
}

///|
test "what a placement counts as, and colours in their order" {
  let m = strip()
  @components.set_bom_type(m, 21, Some("reference"))
  let own = () => {
    guard m.design.root().get("occurrences") is Some(Array([Object(o), ..])) else {
      fail("no occurrences")
    }
    o.get("bom_type")
  }
  json_inspect(own(), content=["reference"])
  inspect(
    refused(() => @components.set_bom_type(m, 21, Some("gift"))),
    content=(
      #|`bom_type` is one of normal, phantom, reference, purchased, inseparable, or same_as_component
    ),
  )
  @components.set_bom_type(m, 21, None)
  json_inspect(own(), content=null)
  debug_inspect(
    @components.cycle_color(m, 20),
    content=(
      #|(92, 230, 161)
    ),
  )
  debug_inspect(
    @components.cycle_color(m, 20),
    content=(
      #|(161, 92, 230)
    ),
  )
  @components.set_color(m, 20, Some((1, 2, 3)))
  debug_inspect(
    @components.cycle_color(m, 20),
    content=(
      #|(230, 161, 92)
    ),
  )
  inspect(
    refused(() => @components.cycle_color(m, 0) |> ignore),
    content=(
      #|choose a component below the design root
    ),
  )
}
