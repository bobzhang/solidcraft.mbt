///|
test "only what differs is written" {
  let text = "{\n  \"format\": \"solidcraft/99\", \"name\": \"t\", \"units\": \"mm\",\n  \"next_id\": 9,\n  \"notes\": [ 1.50 ],\n  \"features\": [\n    {\"id\": 1, \"name\": \"A\", \"type\": \"pattern\", \"x\": 1.0},\n    {\"id\": 2, \"name\": \"B\", \"type\": \"pattern\", \"y\":  2}\n  ]\n}"
  let design = @design.Design::open(@utf8.encode(text))
  let root = design.root()
  design.take_root(root)
  inspect(@utf8.decode(design.save()) == text, content="true")
  root["name"] = "other"
  root.remove("notes")
  root["metadata"] = { "description": "d" }
  guard root["features"] is Array([_, Object(b)]) else { fail("features") }
  b["component"] = 3
  b.remove("y")
  design.take_root(root)
  inspect(
    @utf8.decode(design.save()),
    content=(
      #|{
      #|  "format": "solidcraft/99", "name": "other", "units": "mm",
      #|  "next_id": 9,
      #|  "features": [
      #|    {"id": 1, "name": "A", "type": "pattern", "x": 1.0},
      #|    {"id": 2, "name": "B", "type": "pattern", "component": 3}
      #|  ],
      #|  "metadata": {"description":"d"}
      #|}
    ),
  )
  root["features"] = []
  let why = try {
    design.take_root(root)
    ""
  } catch {
    Invalid(why) => why
  }
  inspect(why, content="these are the features of another design")
}

///|
test "a component without a placement gets one" {
  let design = @design.Design::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"features\":[],\"components\":[{\"id\":4,\"name\":\"Part\"}]}",
    ),
  )
  json_inspect(design.root()["occurrences"], content=[
    {
      "id": 9,
      "component": 4,
      "parent": 0,
      "name": "Part:1",
      "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
    },
  ])
}
