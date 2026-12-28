// Where SolidCraft 0.70.0 puts screws in holes that were picked, recorded from it.

///|
/// Plates and blocks with holes, the last one placed twice and turned.
let drilled : Map[String, String] = {
  "h0": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "100", "width": "60", "height": "20", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [15, 15, 10], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Body1"]}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [40, 15, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 4, "name": "Cyl4", "type": "cylinder", "base": [40, 15, 14], "axis": [0, 0, 1], "radius": "5.5", "height": "6", "operation": "cut", "participants": ["Body1"]}, {"id": 5, "name": "Cyl5", "type": "cylinder", "base": [70, 15, 20], "axis": [0, 0, 1], "radius": "4", "height": "12", "operation": "join", "participants": ["Body1"]}, {"id": 6, "name": "Cyl6", "type": "cylinder", "base": [88, 0, 10], "axis": [0, 1, 0], "radius": "2.75", "height": "60", "operation": "cut", "participants": ["Body1"]}, {"id": 7, "name": "Cyl7", "type": "cylinder", "base": [15, 45, 0], "axis": [0, 0, 1], "radius": "4.25", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 8, "name": "Cyl8", "type": "cylinder", "base": [25, 45, 0], "axis": [0, 0, 1], "radius": "4.25", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 9, "name": "Cyl9", "type": "cylinder", "base": [50, 45, -5], "axis": [0.6, 0, 0.8], "radius": "3", "height": "45", "operation": "cut", "participants": ["Body1"]}, {"id": 10, "name": "Cyl10", "type": "cylinder", "base": [70, 45, 0], "axis": [0, 0, 1], "radius": "2.459", "height": "20", "operation": "cut", "participants": ["Body1"]}, {"id": 11, "name": "Cyl11", "type": "cylinder", "base": [70, 55, 0], "axis": [0, 0, 1], "radius": "2", "height": "20", "operation": "cut", "participants": ["Body1"]}]}
  ),
  "h1": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "60", "width": "40", "height": "12", "operation": "new_body", "body_names": ["Body1"]}, {"id": 2, "name": "Hole2", "type": "hole", "suppressed": false, "position": [15, 20, 12], "direction": [0, 0, -1], "diameter": "6.6", "hole": {"type": "countersink", "cs_diameter": "12.6", "cs_angle": "90 deg"}}, {"id": 3, "name": "Hole3", "type": "hole", "suppressed": false, "position": [40, 20, 12], "direction": [0, 0, -1], "diameter": "5.5", "hole": {"type": "countersink", "cs_diameter": "11", "cs_angle": "82 deg"}}]}
  ),
  "h2": (
    #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 40, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 0], "length": "60", "width": "40", "height": "12", "operation": "new_body", "body_names": ["Body1"], "component": 20}, {"id": 2, "name": "Cyl2", "type": "cylinder", "base": [10, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}, {"id": 3, "name": "Cyl3", "type": "cylinder", "base": [30, 20, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "12", "operation": "cut", "participants": ["Body1"], "component": 20}], "components": [{"id": 20, "identification_color_index": 0, "name": "Plate", "parent": 0}], "occurrences": [{"id": 21, "component": 20, "parent": 0, "name": "Plate:1", "transform": [[0.8660254037844387, 0.49999999999999994, 0, 0], [0, 0, 1, 0], [0.49999999999999994, -0.8660254037844387, 0, 0], [5, 7, 9, 1]], "grounded": false}, {"id": 22, "component": 20, "parent": 0, "name": "Plate:2", "transform": [[0.8660254037844387, 0.49999999999999994, 0, 0], [0, 0, 1, 0], [0.49999999999999994, -0.8660254037844387, 0, 0], [75, 7, 9, 1]], "grounded": false}], "next_component_color_index": 1}
  ),
}

///|
/// A design, a body, faces or edges and how many it has, a point, the diameter of a countersunk
/// screw, and the seats that picks of all of them at the point give: the body, its placement, the
/// names of the wall and the end; the point, the way out, the x direction and the offset.
let bores : ReadOnlyArray[
  (
    String,
    String,
    String,
    Int32,
    (Double, Double, Double),
    Double,
    Array[(String, Array[Double])],
  ),
] = [
  (
    "h0",
    "Body1",
    "face",
    18,
    (18.3, 15.0, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F1:+z",
        [15.0, 15.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (18.3, 15.0, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F1:+z",
        [15.0, 15.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (18.3, 15.0, 13.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F2:bottom",
        [15.0, 15.0, 10.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h0", "Body1", "edge", 44, (18.3, 15.0, 13.0), 6.0, []),
  (
    "h0",
    "Body1",
    "face",
    18,
    (18.3, 15.0, 10.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F2:bottom",
        [15.0, 15.0, 10.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (18.3, 15.0, 10.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F2:bottom",
        [15.0, 15.0, 10.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (45.5, 15.0, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F4:side F1:+z",
        [40.0, 15.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -2.5],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (45.5, 15.0, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F4:side F1:+z",
        [40.0, 15.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -2.5],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (45.5, 15.0, 17.0),
    6.0,
    [
      (
        "Body1 0 [] F4:side F4:bottom",
        [40.0, 15.0, 14.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -2.5],
      ),
    ],
  ),
  ("h0", "Body1", "edge", 44, (45.5, 15.0, 17.0), 6.0, []),
  (
    "h0",
    "Body1",
    "face",
    18,
    (43.3, 15.0, 14.0),
    6.0,
    [
      (
        "Body1 0 [] F3:side F4:bottom",
        [40.0, 15.0, 14.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (43.3, 15.0, 14.0),
    6.0,
    [
      (
        "Body1 0 [] F3:side F4:bottom",
        [40.0, 15.0, 14.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (43.3, 15.0, 3.0),
    6.0,
    [
      (
        "Body1 0 [] F3:side F1:-z",
        [40.0, 15.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h0", "Body1", "edge", 44, (43.3, 15.0, 3.0), 6.0, []),
  (
    "h0",
    "Body1",
    "face",
    18,
    (43.3, 15.0, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F3:side F1:-z",
        [40.0, 15.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (43.3, 15.0, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F3:side F1:-z",
        [40.0, 15.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h0", "Body1", "face", 18, (74.0, 15.0, 32.0), 6.0, []),
  ("h0", "Body1", "edge", 44, (74.0, 15.0, 32.0), 6.0, []),
  ("h0", "Body1", "face", 18, (74.0, 15.0, 25.0), 6.0, []),
  ("h0", "Body1", "edge", 44, (74.0, 15.0, 25.0), 6.0, []),
  (
    "h0",
    "Body1",
    "face",
    18,
    (90.75, 0.0, 10.0),
    6.0,
    [
      (
        "Body1 0 [] F6:side F1:-y",
        [88.0, 0.0, 10.0, 0.0, -1.0, 0.0, 0.0, 0.0, 1.0, 0.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (90.75, 0.0, 10.0),
    6.0,
    [
      (
        "Body1 0 [] F6:side F1:-y",
        [88.0, 0.0, 10.0, 0.0, -1.0, 0.0, 0.0, 0.0, 1.0, 0.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (88.0, 60.0, 12.75),
    6.0,
    [
      (
        "Body1 0 [] F6:side F1:+y",
        [88.0, 60.0, 10.0, 0.0, 1.0, 0.0, 0.0, 0.0, -1.0, 0.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (88.0, 60.0, 12.75),
    6.0,
    [
      (
        "Body1 0 [] F6:side F1:+y",
        [88.0, 60.0, 10.0, 0.0, 1.0, 0.0, 0.0, 0.0, -1.0, 0.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (15.0, 49.25, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F7:side F1:+z",
        [15.0, 45.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -1.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (15.0, 49.25, 20.0),
    6.0,
    [
      (
        "Body1 0 [] F7:side F1:+z",
        [15.0, 45.0, 20.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -1.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "face",
    18,
    (15.0, 49.25, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F7:side F1:-z",
        [15.0, 45.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -1.25],
      ),
    ],
  ),
  (
    "h0",
    "Body1",
    "edge",
    44,
    (15.0, 49.25, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F7:side F1:-z",
        [15.0, 45.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -1.25],
      ),
    ],
  ),
  ("h0", "Body1", "face", 18, (72.459, 45.0, 20.0), 6.0, []),
  ("h0", "Body1", "edge", 44, (72.459, 45.0, 20.0), 6.0, []),
  (
    "h0",
    "Body1",
    "face",
    18,
    (18.4, 15.0, 13.0),
    6.0,
    [
      (
        "Body1 0 [] F2:side F2:bottom",
        [15.0, 15.0, 10.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h0", "Body1", "edge", 44, (18.4, 15.0, 13.0), 6.0, []),
  ("h0", "Body1", "face", 18, (15.0, 15.0, 10.0), 6.0, []),
  ("h0", "Body1", "edge", 44, (15.0, 15.0, 10.0), 6.0, []),
  (
    "h1",
    "Body1",
    "face",
    10,
    (21.3, 20.0, 12.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "edge",
    20,
    (21.3, 20.0, 12.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "face",
    10,
    (19.8, 20.0, 10.5),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h1", "Body1", "edge", 20, (19.8, 20.0, 10.5), 6.0, []),
  (
    "h1",
    "Body1",
    "face",
    10,
    (18.3, 20.0, 9.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "edge",
    20,
    (18.3, 20.0, 9.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F2:csink:side:0",
        [15.0, 20.0, 9.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "face",
    10,
    (18.3, 20.0, 4.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F1:-z",
        [15.0, 20.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  ("h1", "Body1", "edge", 20, (18.3, 20.0, 4.0), 6.0, []),
  (
    "h1",
    "Body1",
    "face",
    10,
    (18.3, 20.0, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F1:-z",
        [15.0, 20.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "edge",
    20,
    (18.3, 20.0, 0.0),
    6.0,
    [
      (
        "Body1 0 [] F2:bore:side:0 F1:-z",
        [15.0, 20.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, -0.3],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "face",
    10,
    (45.5, 20.0, 12.0),
    6.0,
    [
      (
        "Body1 0 [] F3:bore:side:0 F3:csink:side:0",
        [40.0, 20.0, 8.83648688, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.25],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "edge",
    20,
    (45.5, 20.0, 12.0),
    6.0,
    [
      (
        "Body1 0 [] F3:bore:side:0 F3:csink:side:0",
        [40.0, 20.0, 8.83648688, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.25],
      ),
    ],
  ),
  (
    "h1",
    "Body1",
    "face",
    10,
    (42.75, 20.0, 3.0),
    6.0,
    [
      (
        "Body1 0 [] F3:bore:side:0 F1:-z",
        [40.0, 20.0, 0.0, 0.0, 0.0, -1.0, 0.0, -1.0, 0.0, 0.25],
      ),
    ],
  ),
  ("h1", "Body1", "edge", 20, (42.75, 20.0, 3.0), 6.0, []),
  (
    "h2",
    "Body1 (Plate:2)",
    "face",
    8,
    (92.51813787, 3.257695155, 29.0),
    5.0,
    [
      (
        "Body1 22 [22] F2:side F1:+z",
        [
          89.660254038, 1.607695155, 29.0, 0.5, -0.866025404, 0.0, 0.0, 0.0, 1.0,
          -0.8,
        ],
      ),
    ],
  ),
  (
    "h2",
    "Body1 (Plate:2)",
    "edge",
    18,
    (92.51813787, 3.257695155, 29.0),
    5.0,
    [
      (
        "Body1 22 [22] F2:side F1:+z",
        [
          89.660254038, 1.607695155, 29.0, 0.5, -0.866025404, 0.0, 0.0, 0.0, 1.0,
          -0.8,
        ],
      ),
    ],
  ),
  (
    "h2",
    "Body1 (Plate:2)",
    "face",
    8,
    (89.01813787, 9.319872981, 29.0),
    5.0,
    [
      (
        "Body1 22 [22] F2:side F1:-z",
        [83.660254038, 12.0, 29.0, -0.5, 0.866025404, 0.0, 0.0, 0.0, -1.0, -0.8],
      ),
    ],
  ),
  (
    "h2",
    "Body1 (Plate:2)",
    "edge",
    18,
    (89.01813787, 9.319872981, 29.0),
    5.0,
    [],
  ),
  (
    "h2",
    "Body1 (Plate:2)",
    "face",
    8,
    (103.838645946, 23.65, 29.0),
    5.0,
    [
      (
        "Body1 22 [22] F3:side F1:-z",
        [
          100.980762114, 22.0, 29.0, -0.5, 0.866025404, 0.0, 0.0, 0.0, -1.0, -0.8,
        ],
      ),
    ],
  ),
  (
    "h2",
    "Body1 (Plate:2)",
    "edge",
    18,
    (103.838645946, 23.65, 29.0),
    5.0,
    [
      (
        "Body1 22 [22] F3:side F1:-z",
        [
          100.980762114, 22.0, 29.0, -0.5, 0.866025404, 0.0, 0.0, 0.0, -1.0, -0.8,
        ],
      ),
    ],
  ),
]

///|
fn pick(
  body : String,
  kind : String,
  index : Int32,
  at : (Double, Double, Double),
) -> Json {
  {
    "type": Json::string(kind),
    "body": Json::string(body),
    "index": Json::number(index.to_double()),
    "point": [Json::number(at.0), Json::number(at.1), Json::number(at.2)],
  }
}

///|
test "picks on walls, countersinks and rims find the seats of the app" {
  let models : Map[String, @build.Model] = Map([])
  for row in bores {
    let (host, body, kind, count, at, shank, seats) = row
    let what = "\{host} \{kind} \{at.0} \{at.1} \{at.2}"
    let model = match models.get(host) {
      Some(model) => model
      None => {
        guard drilled.get(host) is Some(design) else { fail(host) }
        let model = @build.Model::open(@utf8.encode(design))
        models[host] = model
        model
      }
    }
    let mine = []
    for index in 0..<count {
      let found = @parts.seats(model, {
        "picks": [pick(body, kind, index, at)],
        "countersunk_shank_diameter": Json::number(shank),
      }) catch {
        e => {
          assert_eq(
            @timeline.said(e),
            "pick 1 must be on a bore wall or its rim",
            msg=what,
          )
          continue
        }
      }
      guard found is [seat] else { fail(what) }
      let path = Json::array(seat.path.map(id => Json::number(id.to_double())))
      let numbers = []
      for v in [seat.point, seat.normal, seat.x_dir] {
        numbers.push_iter([v.x, v.y, v.z].iter())
      }
      numbers.push(seat.shank_offset)
      mine.push(
        (
          "\{seat.body} \{seat.occurrence} \{path.stringify()} \{seat.circle} \{seat.end}",
          numbers,
        ),
      )
    }
    mine.sort_by_key(s => s.0)
    assert_eq(mine.map(s => s.0), seats.map(s => s.0), msg=what)
    for i, seat in seats {
      for k, x in seat.1 {
        if (mine[i].1[k] - x).abs() > 1.0e-7 {
          fail("\{what}: \{mine[i].1[k]}, not \{x}")
        }
      }
    }
  }
}

///|
test "what is no hole has no seat" {
  let refused : Array[(String, String, String)] = [
    (
      "h2", "{\"picks\": [{\"type\": \"face\", \"body\": \"Body1 (Plate:1)\", \"index\": 0, \"point\": [22.51813787, 3.257695155, 29]}], \"countersunk_shank_diameter\": 5.0}",
      "no body `Body1 (Plate:1)`",
    ),
    ("h0", "{\"picks\": []}", "`picks` takes 1 to 1000 bore wall or rim picks"),
    (
      "h0", "{\"picks\": [{\"type\": \"face\", \"body\": \"Body1\", \"index\": 0, \"point\": [0, 0, 0]}], \"countersunk_shank_diameter\": 0}",
      "`countersunk_shank_diameter` must be positive",
    ),
    (
      "h0", "{\"picks\": [{\"type\": \"face\", \"body\": \"Nobody\", \"index\": 0, \"point\": [0, 0, 0]}]}",
      "no body `Nobody`",
    ),
    (
      "h0", "{\"picks\": [{\"type\": \"face\", \"body\": \"Body1\", \"index\": 99, \"point\": [0, 0, 0]}]}",
      "pick 1 must be on a bore wall or its rim",
    ),
  ]
  for row in refused {
    let (host, text, why) = row
    guard drilled.get(host) is Some(design) else { fail(host) }
    let model = @build.Model::open(@utf8.encode(design))
    let said = try @parts.seats(model, asked(text)) catch {
      e => @timeline.said(e)
    } noraise {
      _ => "a seat"
    }
    assert_eq(said, why, msg=text)
  }
}

///|
test "picks all over a hole are one seat, at the open end" {
  guard drilled.get("h0") is Some(design) else { fail("no design") }
  let model = @build.Model::open(@utf8.encode(design))
  let before = @utf8.decode(model.design.save())
  let picks = []
  for row in bores {
    let (host, body, kind, count, at, _, _) = row
    if host == "h0" && at.0 == 18.3 {
      for index in 0..<count {
        let one = pick(body, kind, index, at)
        ignore(@parts.seats(model, { "picks": [one] })) catch {
          _ => continue
        }
        picks.push(one)
      }
    }
  }
  assert_true(picks.length() > 3)
  picks.rev_in_place()
  guard @parts.seats(model, { "picks": Json::array(picks) }) is [seat] else {
    fail("not one seat")
  }
  assert_eq(seat.pick, 0)
  assert_eq(seat.shank_offset, 0.0)
  assert_true((seat.point.z - 20.0).abs() < 1.0e-9)
  assert_eq(@utf8.decode(model.design.save()), before)
}
