// The original's tests of deleting placements that patterns copy
// (`crates/engine/src/cmd/patterns_tests.rs`), with its numbers.

///|
/// A screw placed twice and a washer; `rows` are the patterns: `Row` of the second screw alone and
/// `Pair` of that and the washer. A cap and a nut are held by joints on a copy of each.
fn screws(rows : String) -> @build.Model raise {
  let place = (id : Int32, component : Int32, name : String, at : String) => {
    "{\"id\":\{id},\"component\":\{component},\"parent\":0,\"name\":\"\{name}\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{at},1]],\"grounded\":false}"
  }
  let part = (id : Int32, name : String) => {
    "{\"id\":\{id},\"name\":\"\{name}\",\"parent\":0,\"identification_color_index\":0}"
  }
  let side = (id : Int32, at : String) => {
    "{\"occurrence\":\{id},\"snap\":{\"type\":\"frame\",\"origin\":[\{at}],\"z\":[0,0,1],\"x\":[1,0,0]}}"
  }
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"components\":[" +
    part(10, "Screw") +
    "," +
    part(20, "Washer") +
    "," +
    part(30, "Cap") +
    "," +
    part(40, "Nut") +
    "],\"occurrences\":[" +
    [
      place(11, 10, "Screw:1", "0,0,0"),
      place(12, 10, "Screw:2", "0,50,0"),
      place(21, 20, "Washer:1", "0,0,0"),
      place(13, 10, "Screw:3", "30,50,0"),
      place(14, 10, "Screw:4", "60,50,0"),
      place(15, 10, "Screw:5", "0,50,30"),
      place(22, 20, "Washer:2", "0,0,30"),
      place(31, 30, "Cap:1", "30,50,0"),
      place(41, 40, "Nut:1", "0,50,30"),
    ].join(",") +
    "],\"features\":[" +
    [
      boxed(1, "0,0,0", 10),
      boxed(2, "0,0,0", 20),
      boxed(3, "0,0,10", 30),
      boxed(4, "0,0,10", 40),
    ].join(",") +
    rows +
    "],\"assembly\":{\"joints\":[{\"id\":50,\"name\":\"Cap mount\",\"kind\":\"rigid\",\"a\":" +
    side(13, "0,0,0") +
    ",\"b\":" +
    side(31, "0,0,0") +
    "},{\"id\":51,\"name\":\"Nut mount\",\"kind\":\"rigid\",\"a\":" +
    side(15, "0,0,0") +
    ",\"b\":" +
    side(41, "0,0,0") +
    "}]},\"next_component_color_index\":1}"
  @build.Model::of(@design.Design::open(@utf8.encode(text)))
}

///|
let row = ",{\"id\":5,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"3\",\"spacing1\":\"30\"},\"components\":[10],\"seeds\":[12],\"occurrences\":[13,14]}"

///|
let pair = ",{\"id\":6,\"name\":\"Pair\",\"type\":\"pattern\",\"features\":[],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,0,1],\"count1\":\"2\",\"spacing1\":\"30\"},\"components\":[10,20],\"seeds\":[12],\"occurrences\":[15,22]}"

///|
fn placed_names(model : @build.Model) -> Array[String] raise {
  guard model.design.root().get("occurrences") is Some(Array(all)) else {
    return []
  }
  all.filter_map(o => {
    if o is { "name": String(name), .. } {
      Some(name)
    } else {
      None
    }
  })
}

///|
fn kept_step(model : @build.Model, id : UInt64) -> Map[String, Json] raise {
  model.design.feature_fields(id)
}

///|
test "a seed goes with the copies made from it, and another part's stay" {
  let m = screws(row + pair)
  // The copy that went with its pattern is not refused as unknown.
  let gone = @components.delete_placed(m, [12, 13])
  debug_inspect(
    (gone.occurrences, gone.joints, gone.features, gone.components),
    content=(
      #|(
      #|  [(12, "Screw:2"), (13, "Screw:3"), (14, "Screw:4"), (15, "Screw:5")],
      #|  [50, 51],
      #|  [5],
      #|  [],
      #|)
    ),
  )
  debug_inspect(
    placed_names(m),
    content=(
      #|["Screw:1", "Washer:1", "Washer:2", "Cap:1", "Nut:1"]
    ),
  )
  let left = kept_step(m, 6)
  debug_inspect(
    (left.get("components"), left.get("seeds"), left.get("occurrences")),
    content=(
      #|(
      #|  Some(Array([Number(20, repr=Some("20"))])),
      #|  None,
      #|  Some(Array([Number(22, repr=Some("22"))])),
      #|)
    ),
  )
}

///|
test "the last placement of a patterned part takes the part" {
  let m = screws(row + pair)
  @components.delete_placed(m, [11]) |> ignore
  debug_inspect(
    kept_step(m, 5).get("seeds"),
    content=(
      #|Some(Array([Number(12, repr=Some("12"))]))
    ),
  )
  let gone = @components.delete_placed(m, [12])
  debug_inspect(
    (gone.occurrences, gone.joints, gone.features, gone.components),
    content=(
      #|(
      #|  [(12, "Screw:2"), (13, "Screw:3"), (14, "Screw:4"), (15, "Screw:5")],
      #|  [50, 51],
      #|  [5, 1],
      #|  [10],
      #|)
    ),
  )
  debug_inspect(
    placed_names(m),
    content=(
      #|["Washer:1", "Washer:2", "Cap:1", "Nut:1"]
    ),
  )
}

///|
test "a pattern of the first placement goes with it when only its copies are left" {
  let m = screws(row.replace(old=",\"seeds\":[12]", new=""))
  // The second placement is the next one to copy.
  @components.delete_placed(m, [11]) |> ignore
  debug_inspect(
    placed_names(m),
    content=(
      #|[
      #|  "Screw:2",
      #|  "Washer:1",
      #|  "Screw:3",
      #|  "Screw:4",
      #|  "Screw:5",
      #|  "Washer:2",
      #|  "Cap:1",
      #|  "Nut:1",
      #|]
    ),
  )
  let gone = @components.delete_placed(m, [12, 15])
  debug_inspect(
    (gone.features, gone.components),
    content=(
      #|([5, 1], [10])
    ),
  )
  debug_inspect(
    placed_names(m),
    content=(
      #|["Washer:1", "Washer:2", "Cap:1", "Nut:1"]
    ),
  )
}

///|
test "a pattern of parts goes with its copies" {
  let m = screws(row + pair)
  guard @components.delete_pattern(m, 5) is Some(gone) else { fail("no") }
  debug_inspect(
    (gone.occurrences, gone.joints),
    content=(
      #|([(13, "Screw:3"), (14, "Screw:4")], [50])
    ),
  )
  debug_inspect(
    placed_names(m),
    content=(
      #|[
      #|  "Screw:1",
      #|  "Screw:2",
      #|  "Washer:1",
      #|  "Screw:5",
      #|  "Washer:2",
      #|  "Cap:1",
      #|  "Nut:1",
      #|]
    ),
  )
  assert_true(@components.delete_pattern(m, 1) is None)
}

///|
test "what can't be deleted" {
  let m = screws(row)
  let before = placed_names(m)
  debug_inspect(
    refused(() => @components.delete_placed(m, [11, 99]) |> ignore),
    content=(
      #|"no occurrence `99`"
    ),
  )
  debug_inspect(
    refused(() => @components.delete_placed(m, []) |> ignore),
    content=(
      #|"nothing to delete"
    ),
  )
  assert_eq(placed_names(m), before)
}
