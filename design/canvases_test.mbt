///|
let canvas_picture : Bytes = b"\x89PNG picture"

///|
let decal_picture : Bytes = b"\xff\xd8 photo"

///|
fn canvas_on(id : Int32, file : Bytes, format : String) -> Json {
  {
    "id": Json::number(id.to_double()),
    "name": "Canvas\{id}",
    "format": Json::string(format),
    "image_blob": Json::string(@design.canvas_file(file, format)),
    "pixels": [4, 2],
    "plane": { "type": "origin", "name": "XY" },
    "center": [0, 0],
    "width": 100,
  }
}

///|
test "a canvas makes a package of a plain design" {
  let design = @design.Design::open(@utf8.encode(plain))
  assert_eq(design.canvases(), [])
  design.set_canvases([])
  assert_eq(design.save(), @utf8.encode(plain))
  let before = design.copy()
  let canvas = canvas_on(1, canvas_picture, "png")
  let file = @design.canvas_file(canvas_picture, "png")
  design.set_canvases([canvas], files=[(file, canvas_picture)])
  let archive = @zip.Archive::open(design.save())
  assert_eq(archive.entries.map(e => e.name), [
    "container.json", "document.json", file,
  ])
  let again = @design.Design::open(design.save())
  assert_eq(again.canvases(), [canvas])
  assert_eq(again.canvas_picture(canvas), Some(canvas_picture))
  design.restore(before)
  assert_eq(design.canvases(), [])
  assert_eq(design.save(), @utf8.encode(plain))
}

///|
test "pictures in a plain design go into the package with a new one" {
  let old : Json = {
    "id": 1,
    "name": "Canvas1",
    "format": "jpeg",
    "data": Json::string(@base64.encode(decal_picture)),
  }
  let text = "{\"format\":\"solidcraft/70\",\"canvases\":[\{old.stringify()}],\"features\":[]}"
  let design = @design.Design::open(@utf8.encode(text))
  assert_eq(design.canvas_picture(old), Some(decal_picture))
  let new = canvas_on(2, canvas_picture, "png")
  design.set_canvases([..design.canvases(), new], files=[
    (@design.canvas_file(canvas_picture, "png"), canvas_picture),
  ])
  let again = @design.Design::open(design.save())
  guard! again.canvases() is [first, second]
  assert_eq(second, new)
  guard! first is Object(fields)
  assert_eq(fields.get("data"), Some(""))
  assert_eq(
    fields.get("image_blob"),
    Some(Json::string(@design.canvas_file(decal_picture, "jpeg"))),
  )
  assert_eq(again.canvas_picture(first), Some(decal_picture))
}

///|
test "a canvas taken away takes its picture along, but not one a drawing has" {
  let mine = @design.canvas_file(canvas_picture, "png")
  let shared = @design.canvas_file(decal_picture, "jpeg")
  let drawing : Json = {
    "format": "solidcraft-drawing/32",
    "id": "0000000000001",
    "name": "One",
    "image_files": [{ "part": Json::string(shared) }],
  }
  let canvases : Array[Json] = [
    canvas_on(1, canvas_picture, "png"),
    canvas_on(2, decal_picture, "jpeg"),
  ]
  let bytes = @zip.write([
    ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
    (
      "document.json",
      @utf8.encode(
        "{\"canvases\":\{Json::array(canvases).stringify()},\"features\":[],\"format\":\"solidcraft/70\",\"name\":\"P\"}",
      )[:],
    ),
    ("drawings/0000000000001.json", @utf8.encode(drawing.stringify())[:]),
    (mine, canvas_picture[:]),
    (shared, decal_picture[:]),
  ])
  let design = @design.Design::open(bytes)
  assert_eq(design.canvases(), canvases)
  design.set_canvases([canvases[1]])
  let one = @zip.Archive::open(design.save())
  assert_eq(one.entries.map(e => e.name), [
    "container.json", "document.json", "drawings/0000000000001.json", shared,
  ])
  design.set_canvases([])
  let none = @zip.Archive::open(design.save())
  assert_eq(none.entries.map(e => e.name), [
    "container.json", "document.json", "drawings/0000000000001.json", shared,
  ])
}

///|
test "a package gets no picture as text" {
  let file = @design.canvas_file(canvas_picture, "png")
  let text = (data : String, format : String) => {
    (
      {
        "id": 3,
        "name": "Old",
        "format": Json::string(format),
        "data": Json::string(data),
      } : Json)
  }
  let design = @design.Design::open(@utf8.encode(plain))
  design.set_canvases([canvas_on(1, canvas_picture, "png")], files=[
    (file, canvas_picture),
  ])
  let packed = @design.Design::open(design.save())
  packed.set_canvases([text(@base64.encode(decal_picture), "jpeg")])
  let again = @design.Design::open(packed.save())
  guard! again.canvases() is [one]
  assert_eq(again.canvas_picture(one), Some(decal_picture))
  assert_eq(again.blob(file), None)
  // A damaged one is an empty picture, as in the original.
  again.set_canvases([text("not base64!", "png")])
  let third = @design.Design::open(again.save())
  assert_eq(third.canvas_picture(third.canvases()[0]), Some(b""))
  let refused = try {
    third.set_canvases([text("", "gif")])
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(refused.contains("`Old`"))
}

///|
test "a new canvas has an id no step gets after it" {
  let text = "{\"format\":\"solidcraft/70\",\"features\":[],\"canvases\":[{\"id\":7,\"name\":\"C\"}]}"
  let design = @design.Design::open(@utf8.encode(text))
  let id = design.add_canvas({ "name": "New", "format": "png" }, canvas_picture)
  assert_eq(id, 8)
  guard! design.canvases() is [_, made]
  assert_eq(design.canvas_picture(made), Some(canvas_picture))
  json_inspect(design.root()["next_id"], content=9)
}

///|
test "a design whose ids are used up takes no new canvas" {
  let text = "{\"format\":\"solidcraft/70\",\"features\":[],\"canvases\":[{\"id\":9007199254740991,\"name\":\"C\"}]}"
  let design = @design.Design::open(@utf8.encode(text))
  let refused = try {
    ignore(design.add_canvas({ "format": "png" }, canvas_picture))
    false
  } catch {
    _ => true
  }
  assert_true(refused)
  assert_eq(design.canvases().length(), 1)
}
