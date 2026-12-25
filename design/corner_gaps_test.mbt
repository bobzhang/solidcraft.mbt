///|
/// The names of a frame's inputs after it gets these corners in place of those.
fn gap_names(
  corners : Array[Json],
  names : Array[String],
  made~ : Array[Json],
  give~ : Array[String] = [],
) -> (Array[String], Array[String]) raise {
  let frame = (corners : Array[Json]) => {
    let fields : Map[String, Json] = {
      "path_sketch": 1,
      "profile": {
        "source": "library",
        "profile": {
          "kind": "rect_tube",
          "width": "30",
          "height": "20",
          "wall": "2",
        },
      },
      "corner": "auto",
      "gap": "1",
      "corners": Json::array(corners),
    }
    fields
  }
  let feature = frame(corners)
  feature["id"] = 2
  feature["type"] = "frame_member"
  feature["name"] = "F"
  feature["suppressed"] = false
  feature["param_names"] = Json::array(names.map(n => Json::string(n)))
  let root : Json = {
    "format": "solidcraft/99",
    "name": "t",
    "units": "mm",
    "params": [],
    "features": [Json::object(feature)],
  }
  let design = @design.Design::open(@utf8.encode(root.stringify()))
  design.redefine_feature(
    2,
    {
      kind: "frame_member",
      title: "",
      fields: frame(made),
      inputs: 0,
      bodies: 0,
    },
    give~,
  )
  let inputs = design.parameters().filter(p => p.source is Input)
  (inputs.map(p => p.name), inputs.map(p => p.expression))
}

///|
fn corner(a : String, b : String, gap : String) -> Json {
  { "members": [a, b], "kind": "none", "gap": gap }
}

///|
/// An expression that reads the frame's gap must not read a corner's after that.
test "a corner's gap doesn't take the name of the frame's" {
  debug_inspect(
    gap_names([], ["d1", "d2", "d3", "d4"], made=[]),
    content=(
      #|(["d1", "d2", "d3", "d4"], ["20", "2", "30", "1"])
    ),
  )
  debug_inspect(
    gap_names([], ["d1", "d2", "d3", "d4"], made=[corner("c1", "c2", "3")]),
    content=(
      #|(["d1", "d2", "d3", "d8", "d4"], ["20", "2", "30", "3", "1"])
    ),
  )
  // With names given in turn.
  debug_inspect(
    gap_names([], ["d1", "d2", "d3", "d4"], made=[corner("c1", "c2", "3")], give=[
      "param_names",
    ]),
    content=(
      #|(["d1", "d2", "d3", "d5", "d4"], ["20", "2", "30", "3", "1"])
    ),
  )
  // A corner is known by its lines in any order, and one that is gone leaves its name to none.
  debug_inspect(
    gap_names(
      [corner("c1", "c2", "3"), corner("c2", "c3", "4")],
      ["d1", "d2", "d3", "a", "b", "d4"],
      made=[corner("c3", "c2", "5"), corner("c3", "c4", "6")],
    ),
    content=(
      #|(
      #|  ["d1", "d2", "d3", "b", "d9", "d4"],
      #|  ["20", "2", "30", "5", "6", "1"],
      #|)
    ),
  )
}
