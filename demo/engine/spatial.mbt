// Sketches in space: lines, arcs, splines and points through places given by three coordinates, for
// pipes, sweeps and frames. As `sketch.create3d`, `line3d`, `spline3d`, `arc3d`, `point3d`,
// `move3d` and `constraint.along_axis` of `crates/engine/src/cmd/sketch_3d.rs`; coordinates are in the
// space of the component that the sketch is in.

///|
/// The degree of a spline drawn by control points.
const CONTROL_DEGREE : Int32 = 3

///|
/// Where the component of a sketch stands: where it is worked on, or its first place.
fn stands_at(s : Session, component : UInt64) -> @build.Placement raise {
  if component == 0 {
    return @build.Placement::identity()
  }
  let of : Map[UInt64, UInt64] = Map([])
  for item in list_of(s.model.design.root().get("occurrences")) {
    if item is Object(o) &&
      id_of(o.get("id")) is Some(id) &&
      id_of(o.get("component")) is Some(own) {
      of[id] = own
    }
  }
  let mut first : @build.Placement? = None
  for standing in s.model.standings() {
    let (path, place) = standing
    guard path.last() is Some(last) && of.get(last) == Some(component) else {
      continue
    }
    if s.active.component == component && s.active.path == path {
      return place
    }
    if first is None {
      first = Some(place)
    }
  }
  first.unwrap_or(@build.Placement::identity())
}

///|
fn sketch_index(s : Session, sketch : Json?) -> Int32? {
  guard id_of(sketch) is Some(id) else { return None }
  s.model.design.sketches.search_by(k => k.id == id)
}

///|
/// Does the sketch have curves in space, or was it made for them.
fn is_spatial(sketch : @sketch.Sketch) -> Bool {
  sketch.view.three_d || sketch.has_drawn_wires()
}

///|
/// The coordinates of a place as a person typed them: where it is, and the formulas that place it for
/// those that name a parameter.
fn place_typed(
  s : Session,
  item : Json,
) -> (@values.Vec3, Map[String, Json]) raise {
  guard item is Array([String(x), String(y), String(z)]) else {
    raise Unfit("A point is three coordinates.")
  }
  let formulas : Map[String, Json] = Map([])
  let one = (name : String, text : String) => {
    let text = text.trim().to_owned()
    if text == "" {
      raise Unfit("Every point needs its x, y and z.")
    }
    let text = in_units(s, text)
    if !@expr.references(text).is_empty() {
      formulas[name] = Json::string(text)
    }
    value_as(s, text, Length)
  }
  let x = one("x", x)
  let y = one("y", y)
  let z = one("z", z)
  (@values.vec3(x, y, z), formulas)
}

///|
/// Draw a path through the places, and say its curves: one for each line, else one.
fn draw_path(
  sketch : @sketch.Sketch,
  kind : String,
  places : Array[(@values.Vec3, Map[String, Json])],
) -> Array[String] raise {
  let at = places.map(p => p.0)
  let needs = (n : Int32, what : String) => {
    if at.length() < n {
      raise Unfit("\{what} needs \{n} points or more.")
    }
  }
  let ids = match kind {
    "line" => {
      needs(2, "A line")
      let ids = []
      for i in 1..<at.length() {
        ids.push(sketch.draw_wire([at[i - 1], at[i]], Through))
      }
      ids
    }
    "spline" => {
      needs(2, "A smooth curve")
      [sketch.draw_wire(at, Through)]
    }
    "control" => {
      needs(3, "A curve by control points")
      [sketch.draw_wire(at, Control(CONTROL_DEGREE))]
    }
    "arc" => {
      if at.length() != 3 {
        raise Unfit(
          "An arc needs three points: its start, one it goes through, and its end.",
        )
      }
      [sketch.draw_wire(at, Arc)]
    }
    "point" => at.map(p => sketch.draw_wire([p], Through))
    _ => raise Unfit("There is no such curve.")
  }
  sketch.join_wire_ends(ids) |> ignore
  for k, place in places {
    let at : @sketch.WirePoint = if kind == "point" ||
      (kind == "line" && k < ids.length()) {
      { wire: ids[k], index: 0, }
    } else if kind == "line" {
      { wire: ids[ids.length() - 1], index: 1, }
    } else {
      { wire: ids[0], index: k, }
    }
    hold_place(sketch, at, place)
  }
  ids
}

///|
/// Hold a point where its formulas place it, when it has any.
fn hold_place(
  sketch : @sketch.Sketch,
  at : @sketch.WirePoint,
  place : (@values.Vec3, Map[String, Json]),
) -> Unit raise {
  if !place.1.is_empty() {
    sketch.hold_wires({
      "type": Json::string("fix"),
      "p": {
        "wire": Json::string(at.wire),
        "index": Json::number(at.index.to_double()),
      },
      "at": point_json(place.0),
      "exprs": Json::object(place.1),
    })
    |> ignore
  }
}

///|
fn settle_wires(
  sketch : @sketch.Sketch,
  hold? : @sketch.WirePoint,
) -> Unit raise {
  let report = sketch.solve_wires(hold?, count=false)
  if !report.ok {
    raise Unfit(
      report.failure(_ => {
        "The curves can't do that: it goes against what holds them."
      }),
    )
  }
}

///|
/// The point that a `fix` or another law of the sketch is about.
fn law_point(value : Json?) -> @sketch.WirePoint? {
  match value {
    Some(Object({ "wire": String(wire), "index": Number(index, ..), .. })) =>
      Some({ wire, index: index.to_int(), })
    _ => None
  }
}

///|
/// Put a point of a curve somewhere else, with all that is joined to it.
fn move_place(
  sketch : @sketch.Sketch,
  at : @sketch.WirePoint,
  place : (@values.Vec3, Map[String, Json]),
) -> Unit raise {
  let places : Map[@sketch.WirePoint, @values.Vec3] = Map([])
  for curve in sketch.drawn_wires() {
    for i, p in curve.2 {
      places[{ wire: curve.0, index: i, }] = p
    }
  }
  guard places.get(at) is Some(from) else {
    raise Unfit("The curve is not there any more.")
  }
  // What fixed it before gives way to where it is put now.
  let fixes = []
  for law in sketch.wire_laws() {
    if law is Object({ "type": String("fix"), "id": String(id), .. } as fields) &&
      law_point(fields.get("p")) is Some(p) &&
      places.get(p) is Some(there) &&
      (there - from).len() < 1.0e-9 {
      fixes.push(id)
    }
  }
  sketch.remove_wire_constraints(fixes)
  sketch.move_wire_point(at, place.0)
  hold_place(sketch, at, place)
  settle_wires(sketch, hold=at)
  for curve in sketch.drawn_wires() {
    if curve.0 == at.wire &&
      curve.2.get(at.index) is Some(now) &&
      (now - place.0).len() > 1.0e-6 {
      raise Unfit(
        "The point can't go there: something else holds it, such as a line kept along an axis.",
      )
    }
  }
}

///|
/// The curves in space of the design: `{"sketch": id or null, "unit", "sketches": [{id, name}], "curves":
/// [{id, kind, points: [[x, y, z]], axis, line}], "place"}`. The coordinates are texts as a person
/// reads them, formulas where they have them; `line` is where the curve runs in the design, and
/// `place` the matrix from the sketch's space to the design, row by row.
#export_name("space_facts")
pub fn space_facts(sketch : String) -> String {
  guard session.val is Some(s) else { return "{}" }
  try {
    let sketches = []
    for i, k in s.model.design.sketches {
      let drawn = s.model.design.sketch(i).sketch catch { _ => continue }
      if is_spatial(drawn) {
        let name = s.model
          .features()
          .iter()
          .find_first(f => f.id == k.id)
          .map(f => f.name)
          .unwrap_or("Sketch")
        sketches.push(
          Json::object({
            "id": Json::number(k.id.to_double()),
            "name": Json::string(name),
          }),
        )
      }
    }
    let out : Map[String, Json] = { "sketches": Json::array(sketches) }
    if sketch_index(s, Some(@json.parse(sketch))) is Some(index) {
      let id = s.model.design.sketches[index].id
      let owner = id_of(s.model.design.feature_fields(id).get("component"))
      let place = stands_at(s, owner.unwrap_or(0))
      let drawn = s.model.design.solved(index)
      out["sketch"] = Json::number(id.to_double())
      out["place"] = placement_json(place)
      out["curves"] = curves_said(s, drawn, place)
    } else {
      out["place"] = placement_json(stands_at(s, s.active.component))
    }
    Json::object(out).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
fn placement_json(place : @build.Placement) -> Json {
  let c = place.columns
  Json::array(
    Array::makei(3, r => {
      Json::array(Array::makei(4, k => Json::number(c[k][r])))
    }),
  )
}

///|
fn curves_said(
  s : Session,
  drawn : @sketch.Sketch,
  place : @build.Placement,
) -> Json raise {
  let laws = drawn.wire_laws()
  let unit = unit_size(s)
  let curves = []
  for curve in drawn.drawn_wires() {
    let (id, shape, points) = curve
    guard drawn.wires.iter().find_first(w => w.id == id) is Some(record) else {
      continue
    }
    let place = if record.is_in_world() {
      @build.Placement::identity()
    } else {
      place
    }
    let mut axis = Json::null()
    let texts = points.map(p => {
      [p.x, p.y, p.z].map(x => Json::string(shown_number(x / unit)))
    })
    for law in laws {
      match law {
        Object(
          { "type": String("along_axis"), "line": String(line), .. } as own,
        ) if line == id => axis = own.get("axis").unwrap_or(Json::null())
        Object({ "type": String("fix"), "exprs": Object(formulas), .. } as own) if law_point(
            own.get("p"),
          )
          is Some(p) &&
          p.wire == id &&
          p.index < texts.length() =>
          for k, name in ["x", "y", "z"] {
            if formulas.get(name) is Some(String(text)) {
              texts[p.index][k] = Json::string(text)
            }
          }
        _ => ()
      }
    }
    curves.push(
      Json::object({
        "id": Json::string(id),
        "kind": Json::string(
          match shape {
            Arc => "arc"
            Control(_) => "control"
            Through =>
              if points.length() == 1 {
                "point"
              } else if points.length() == 2 {
                "line"
              } else {
                "spline"
              }
          },
        ),
        "points": Json::array(texts.map(t => Json::array(t))),
        "axis": axis,
        "line": Json::array(
          record.shown_points().map(p => point_json(place.point(p))),
        ),
      }),
    )
  }
  Json::array(curves)
}

///|
/// A number for a field: nine places at most, without zeros at its end.
fn shown_number(x : Double) -> String {
  let near = (x * 1.0e9).round() / 1.0e9
  let near = if near == 0.0 { 0.0 } else { near }
  if near == near.round() && near.abs() < 1.0e9 {
    near.to_int().to_string()
  } else {
    near.to_string()
  }
}

///|
/// Where a path not drawn yet would run: `{"sketch"?, "kind", "points"}` gives `{"lines": [[[x, y, z]]],
/// "at": [[x, y, z]]}` in the design, or `{"error"}`.
#export_name("space_try")
pub fn space_try(text : String) -> String {
  guard session.val is Some(s) else { return "{}" }
  try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let owner = match sketch_index(s, asked.get("sketch")) {
      Some(index) =>
        id_of(
          s.model.design
          .feature_fields(s.model.design.sketches[index].id)
          .get("component"),
        ).unwrap_or(0)
      None => s.active.component
    }
    let place = stands_at(s, owner)
    let places = list_of(asked.get("points")).map(p => place_typed(s, p))
    let sketch = @sketch.Sketch::new()
    let mut why = Json::null()
    (draw_path(sketch, typed(asked, "kind"), places) |> ignore) catch {
      e => why = Json::string(reason(e))
    }
    let lines = if why is Null {
      sketch.wires.map(w => {
        Json::array(w.shown_points().map(p => point_json(place.point(p))))
      })
    } else {
      []
    }
    Json::object({
      "lines": Json::array(lines),
      "at": Json::array(places.map(p => point_json(place.point(p.0)))),
      "why": why,
    }).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
/// Change the curves in space: `{"do": "draw", "sketch"?: id, "name"?, "kind": "line" | "spline" | "control" |
/// "arc" | "point", "points": [[x, y, z]]}`, in a new sketch without one; `{"do": "move", "sketch",
/// "curve", "points": [null or [x, y, z]]}`; `{"do": "remove", "sketch", "curves": [id]}`; or `{"do":
/// "axis", "sketch", "curve", "axis": "x" | "y" | "z" | ""}`. "" or why not.
#export_name("space_do")
pub fn space_do(text : String) -> String {
  changed(s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let (index, sketch) = match sketch_index(s, asked.get("sketch")) {
      Some(index) => (index, s.model.design.solved(index).copy())
      None => {
        if what != "draw" || !(asked.get("sketch") is (None | Some(Null))) {
          raise Unfit("The sketch is not there any more.")
        }
        s.model.design.add_sketch(
          { "type": "origin", "name": "XY" },
          among=new_in_active(s),
        )
        |> ignore
        let index = s.model.design.sketches.length() - 1
        let sketch = s.model.design.solved(index).copy()
        sketch.view.three_d = true
        sketch.view.no_plane_chosen = true
        (index, sketch)
      }
    }
    match what {
      "draw" => {
        let places = list_of(asked.get("points")).map(p => place_typed(s, p))
        draw_path(sketch, typed(asked, "kind"), places) |> ignore
        settle_wires(sketch)
      }
      "move" =>
        for i, item in list_of(asked.get("points")) {
          if !(item is Null) {
            let at : @sketch.WirePoint = {
              wire: typed(asked, "curve"),
              index: i,
            }
            move_place(sketch, at, place_typed(s, item))
          }
        }
      "remove" => {
        let ids = list_of(asked.get("curves")).filter_map(x => {
          if x is String(x) {
            Some(x)
          } else {
            None
          }
        })
        sketch.remove_wires(ids)
      }
      "axis" => {
        let line = typed(asked, "curve")
        let old = sketch
          .wire_laws()
          .filter_map(law => {
            match law {
              Object(
                {
                  "type": String("along_axis"),
                  "line": String(own),
                  "id": String(id),
                  ..
                },
              ) if own == line => Some(id)
              _ => None
            }
          })
        sketch.remove_wire_constraints(old)
        let axis = typed(asked, "axis")
        if axis != "" {
          sketch.join_wire_ends([]) |> ignore
          sketch.hold_wires({
            "type": Json::string("along_axis"),
            "line": Json::string(line),
            "axis": Json::string(axis),
          })
          |> ignore
        }
        settle_wires(sketch)
      }
      _ => raise Unfit("Nothing was asked.")
    }
    if !s.model.design.write_sketch(index, sketch, Map([])).left.is_empty() {
      raise Unfit("The sketch does not hold with these values.")
    }
  })
}

///|
/// The corner of a body that a click means: `{"at": [x, y, z]}`, the middle of a round edge that was
/// clicked, or else the corner nearest to `point`; without `at` when the body has none.
#export_name("space_corner")
pub fn space_corner(body : Int32, point : String, edge : Int32) -> String {
  guard session.val is Some(s) &&
    s.shown.get(body) is Some({ brep: Some(brep), .. }) &&
    (Some(@json.parse(point)) catch { _ => None })
    is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    return "{}"
  }
  let clicked = @values.vec3(x, y, z)
  if brep.edges.get(edge) is Some({ curve: Circle(frame~, ..), .. }) {
    return Json::object({ "at": point_json(frame.origin) }).stringify()
  }
  let mut best : (@values.Vec3, Double)? = None
  for v in brep.vertices {
    let off = (v.point - clicked).len()
    if best is None || (best is Some((_, was)) && off < was) {
      best = Some((v.point, off))
    }
  }
  match best {
    Some((at, _)) => Json::object({ "at": point_json(at) }).stringify()
    None => "{}"
  }
}
