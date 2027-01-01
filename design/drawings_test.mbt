///|
let plain : String =
  #|{
  #|  "format": "solidcraft/70",
  #|  "name": "Part",
  #|  "features": []
  #|}

///|
let first : Json = {
  "format": "solidcraft-drawing/32",
  "id": "0000000000001",
  "name": "One",
}

///|
let second : Json = {
  "format": "solidcraft-drawing/32",
  "id": "0000000000002",
  "name": "Two",
}

///|
test "drawings in a design of plain JSON" {
  let design = @design.Design::open(@utf8.encode(plain))
  assert_eq(design.drawings(), [])
  // Taking none away leaves the file as it is.
  design.set_drawings([])
  assert_eq(design.save(), @utf8.encode(plain))
  let before = design.copy()
  design.set_drawings([first, second])
  assert_eq(design.drawings(), [first, second])
  let again = @design.Design::open(design.save())
  assert_eq(again.drawings(), [first, second])
  again.set_drawings([second])
  assert_eq(again.drawings(), [second])
  design.restore(before)
  assert_eq(design.drawings(), [])
}

///|
test "drawings in a package are files of their own" {
  let bytes = @zip.write([
    ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
    ("document.json", @utf8.encode(plain)[:]),
    ("drawings/0000000000001.json", @utf8.encode(first.stringify())[:]),
    ("blobs/a.step", b"ISO"[:]),
  ])
  let design = @design.Design::open(bytes)
  assert_eq(design.drawings(), [first])
  let before = design.copy()
  design.set_drawings([second])
  assert_eq(design.drawings(), [second])
  let archive = @zip.Archive::open(design.save())
  assert_eq(archive.entries.map(e => e.name), [
    "container.json", "document.json", "blobs/a.step", "drawings/0000000000002.json",
  ])
  assert_eq(@design.Design::open(design.save()).drawings(), [second])
  design.restore(before)
  assert_eq(design.drawings(), [first])
}

///|
test "a design becomes one that was opened from other bytes, with what its package holds" {
  let blob = "blobs/" + "a".repeat(64) + ".step"
  let packed = (drawing : Json, step : Bytes) => {
    @zip.write([
      ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
      ("document.json", @utf8.encode(plain)[:]),
      (
        "drawings/\{if drawing == first { "0000000000001" } else { "0000000000002" }}.json",
        @utf8.encode(drawing.stringify())[:],
      ),
      (blob, step[:]),
    ])
  }
  let design = @design.Design::open(packed(first, b"ONE"))
  let other = packed(second, b"TWO")
  design.restore(@design.Design::open(other))
  assert_eq(design.drawings(), [second])
  assert_eq(design.blob(blob), Some(b"TWO"))
  assert_eq(design.save(), other)
}

///|
test "a drawing needs an id of its own" {
  let design = @design.Design::open(@utf8.encode(plain))
  for
    list in [
      [first, first],
      [({ "id": "../../x" } : Json)],
      [Json::null()],
      // no such digit, no id, more than 64 bits
      [({ "id": "000000000000u" } : Json)],
      [({ "id": "0000000000000" } : Json)],
      [({ "id": "g000000000001" } : Json)],
    ] {
    let refused = try design.set_drawings(list) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}

///|
/// `a_container_refuses_drawing_entries_it_cant_take` of `crates/io/src/design/drawing_tests.rs`.
test "drawings that can't be read are not replaced" {
  let one = first.stringify()
  let inline =
    #|{"format": "solidcraft/70", "name": "Part", "features": [], "drawings": [{"id": "0000000000001"}]}
  for
    c in [
      ("drawings/0000000000001.svg", one, plain),
      ("drawings/x/0000000000001.json", one, plain),
      ("drawings/0000000000002.json", one, plain),
      ("drawings/0000000000001.json", "{", plain),
      ("drawings/0000000000001.json", one, inline),
    ] {
    let (name, drawing, document) = c
    let bytes = @zip.write([
      ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
      ("document.json", @utf8.encode(document)[:]),
      (name, @utf8.encode(drawing)[:]),
    ])
    let design = @design.Design::open(bytes)
    let refused = try design.set_drawings([second]) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
    assert_eq(design.save(), bytes)
  }
}

///|
/// A drawing with an image in the file `part`.
fn pictured(id : String, part : String) -> Json {
  { "id": Json::string(id), "image_files": [{ "part": Json::string(part) }] }
}

///|
test "images of drawings are files of the package, which a plain design becomes" {
  let name = (c : String) => "blobs/" + c.repeat(64) + ".png"
  let one = pictured("0000000000001", name("a"))
  let two = pictured("0000000000002", name("b"))
  let design = @design.Design::open(@utf8.encode(plain))
  design.set_drawings([first])
  // Without images it stays plain.
  assert_true(design.save() is [.. b"{", ..])
  let before = design.copy()
  design.set_drawings([one, two], files=[(name("a"), b"A"), (name("b"), b"B")])
  assert_eq(design.blob(name("a")), Some(b"A"))
  let packed = @design.Design::open(design.save())
  assert_eq(packed.drawings(), [one, two])
  assert_eq(packed.blob(name("b")), Some(b"B"))
  // One that no drawing shows now goes, and a new one comes.
  let three = pictured("0000000000003", name("c"))
  packed.set_drawings([two, three], files=[(name("c"), b"C")])
  let again = @design.Design::open(packed.save())
  assert_eq(again.drawings(), [two, three])
  assert_eq(["a", "b", "c"].map(c => again.blob(name(c))), [
    None,
    Some(b"B"),
    Some(b"C"),
  ])
  design.restore(before)
  assert_true(design.save() is [.. b"{", ..])
}

///|
test "a file that another field of a drawing names stays" {
  let name = "blobs/" + "a".repeat(64) + ".png"
  let design = @design.Design::open(@utf8.encode(plain))
  design.set_drawings([pictured("0000000000001", name)], files=[(name, b"A")])
  let packed = @design.Design::open(design.save())
  let other : Json = { "id": "0000000000002", "stamp": Json::string(name) }
  packed.set_drawings([other])
  let again = @design.Design::open(packed.save())
  assert_eq(again.blob(name), Some(b"A"))
  // One that names a part which is no file of its own takes nothing with it.
  again.set_drawings([pictured("0000000000003", "container.json")])
  let third = @design.Design::open(again.save())
  third.set_drawings([other])
  assert_eq(@design.Design::open(third.save()).drawings(), [other])
}

///|
/// The fields of the first drawing in the order they are written.
fn written_order(design : @design.Design) -> Array[String] raise {
  guard! @design.Design::open(design.save()).drawings() is [Object(fields), ..]
  fields.keys().collect()
}

///|
/// A design with a body, whose drawing version 21.2 wrote.
fn with_old_drawing() -> @design.Design raise {
  let one = first.stringify()
  @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"Part\",\"units\":\"mm\",\"params\":[],\"features\":[{\"id\":3,\"name\":\"Box1\",\"suppressed\":false,\"body_names\":[\"Plate\"],\"requested_body_names\":[\"Plate\"],\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"6\",\"height\":\"2\",\"operation\":\"new_body\"}],\"next_id\":4,\"drawings\":[\{one}]}",
    ),
  )
}

///|
test "a drawing is marked as looked at only when it was" {
  let design = with_old_drawing()
  assert_eq(written_order(design), ["format", "id", "name"])
  // Another name of a body goes into the drawings, without a look at the walls they are on.
  design.rename_body({
    old: "Plate",
    name: "Panel",
    maker: 3,
    slot: Made(0),
    own: InOrder(["Plate"]),
    held: [],
    from: 0,
    along: Map([]),
  })
  assert_eq(written_order(design), ["format", "id", "name"])
  design.set_drawings(design.drawings(), checked=false)
  assert_eq(written_order(design), ["format", "id", "name"])
  design.set_drawings(design.drawings())
  assert_eq(written_order(design), ["id", "format", "name"])
  // The mark stays when a body is renamed later.
  design.set_drawings(design.drawings(), checked=false)
  assert_eq(written_order(design), ["id", "format", "name"])
}

///|
test "a drawing that can't be read doesn't keep a design from being saved" {
  let broken = b"{\"format\": \"solidcraft-drawing/32\", \"id\": "
  let packed = (drawing : Bytes) => {
    @zip.write([
      ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
      ("document.json", @utf8.encode(plain)[:]),
      ("drawings/0000000000001.json", drawing[:]),
      ("cache/model.json", b"{}"[:]),
    ])
  }
  let saved = (drawing : Bytes) => {
    let design = @design.Design::open(packed(drawing))
    design.change_units("in") |> ignore
    let archive = @zip.Archive::open(design.save())
    guard! archive.entries
      .iter()
      .find_first(e => e.name.has_prefix("drawings/"))
      is Some(entry)
    archive.read(entry, 1 << 20)
  }
  assert_eq(saved(broken), broken)
  // One that can be read is marked: the cache that told SolidCraft wrote it is gone.
  assert_true(
    @utf8.decode(saved(@utf8.encode(first.stringify()))).has_prefix(
      "{\n  \"id\"",
    ),
  )
}

///|
/// The fields of the drawing in the package that a plain file becomes with a canvas in it.
fn order_in_package(plain_file : String) -> Array[String] raise {
  let design = @design.Design::open(@utf8.encode(plain_file))
  design.set_canvases([canvas_on(1, canvas_picture, "png")], files=[
    (@design.canvas_file(canvas_picture, "png"), canvas_picture),
  ])
  let archive = @zip.Archive::open(design.save())
  guard! archive.entries.iter().find_first(e => e.name.has_prefix("drawings/"))
    is Some(entry)
  guard! @json.parse(@utf8.decode(archive.read(entry, 1 << 20)))
    is Object(fields)
  fields.keys().collect()
}

///|
test "who wrote a plain file's drawing is still known when it becomes a package" {
  let file = (drawings : String) => {
    "{\n  \"format\": \"solidcraft/70\",\n  \"name\": \"Part\",\n  \"features\": [],\n  \"drawings\": \{drawings}\n}"
  }
  let by_solidcraft =
    #|[
    #|    {
    #|      "format": "solidcraft-drawing/32",
    #|      "id": "0000000000001",
    #|      "name": "One",
    #|      "at": [210.0, 148.5]
    #|    }
    #|  ]
  let by_this_page =
    #|[{"format":"solidcraft-drawing/32","id":"0000000000001","name":"One","at":[210.0,148.5]}]
  assert_eq(order_in_package(file(by_solidcraft)), [
    "id", "format", "name", "at",
  ])
  assert_eq(order_in_package(file(by_this_page)), ["format", "id", "name", "at"])
}
