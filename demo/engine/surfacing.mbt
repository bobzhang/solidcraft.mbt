// The surface tools of the page, as SolidCraft's commands save them (`cmd/surface.rs`,
// `cmd/surface_match.rs`, `cmd/surface_boundary.rs` of `crates/engine/src`).

///|
/// Places picked on one body: its name, and for each the point and the name that a design keeps.
priv struct Picks {
  body : String
  points : Array[Json]
  names : Array[Json]
}

///|
/// One pick on a face or an edge of a body of the design itself.
fn pick_on(
  s : Session,
  picked : Json?,
  what : String,
) -> (@build.Shown, Json, Json) raise Unfit {
  guard picked is Some(Object({ "body": _, .. })) else {
    raise Unfit("Pick \{what}.")
  }
  let (b, _) = body_of(s, picked)
  if b.component != 0 || Inward::of(b) is Some(_) || s.active.component != 0 {
    raise Unfit(
      "This port can't do that in a component yet: \{b.title} belongs to one, or one is active.",
    )
  }
  guard geo_ref(s, picked, what)
    is Object({ "at": at, "name": String(name), .. }) else {
    raise Unfit("Pick \{what}.")
  }
  (b, at, Json::string(name))
}

///|
/// The picks that a tool's place holds, all on one body.
fn picks_on(s : Session, picked : Json?, what : String) -> Picks raise Unfit {
  guard picked is Some(Array([first, ..] as all)) else {
    raise Unfit("Pick \{what}.")
  }
  let (body, _, _) = pick_on(s, Some(first), what)
  let points = []
  let names = []
  for one in all {
    let (b, at, name) = pick_on(s, Some(one), what)
    guard b.key == body.key else {
      raise Unfit(
        "Pick \{what} of one body: they are on \{body.title} and \{b.title}.",
      )
    }
    points.push(at)
    names.push(name)
  }
  { body: body.name, points, names, }
}

///|
/// Names worth keeping: none at all when every one is empty.
fn some_names(names : Array[Json]) -> Json? {
  if names.all(n => n == Json::string("")) {
    None
  } else {
    Some(Json::array(names))
  }
}

///|
/// A place on a face, as steps between two bodies keep it.
fn on_face(b : @build.Shown, at : Json) -> Json {
  { "body": Json::string(b.name), "point": at }
}

///|
/// A length or angle that may be left empty: kept when it says something.
fn take_filled(
  given : Map[String, Json],
  fields : Map[String, Json],
  name : String,
) -> Int32 {
  let text = typed(given, name)
  if text == "" {
    return 0
  }
  fields[name] = Json::string(text)
  1
}

///|
/// The lines of the sketch, or the regions clicked in it.
fn lines_or_regions(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let sketch = sketch_in(s, typed(given, "sketch"))
  fields["sketch"] = Json::number(sketch.id.to_double())
  if given.get("points") is Some(Array([_, ..])) {
    fields["profiles"] = regions_taken(s, sketch, given, "all")
  } else {
    fields["curves"] = path_in(s, sketch)
  }
}

///|
/// The fields of a surface step. The answer is how many of its inputs get a parameter and how
/// many new bodies it makes; none for another kind.
fn surface_fields(
  s : Session,
  kind : String,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> (Int32, Int32)? raise Unfit {
  let text = name => Json::string(typed(given, name))
  match kind {
    "patch" => {
      if typed(given, "way") == "sketch" {
        let sketch = sketch_in(s, typed(given, "sketch"))
        fields["sketch"] = Json::number(sketch.id.to_double())
        fields["profiles"] = regions_taken(s, sketch, given, "all")
      } else {
        let edges = picks_on(s, given.get("on_edges"), "open edges")
        fields["body"] = Json::string(edges.body)
        fields["edges"] = Json::array(edges.points)
        if some_names(edges.names) is Some(names) {
          fields["edge_names"] = names
        }
        if typed(given, "continuity") is ("g1" | "g2" as order) {
          fields["continuity"] = { "all": Json::string(order) }
        }
      }
      Some((0, 1))
    }
    "surface_extend" => {
      let edges = picks_on(s, given.get("on_edges"), "open edges")
      fields["body"] = Json::string(edges.body)
      fields["edges"] = Json::array(edges.points)
      fields["distance"] = text("distance")
      if typed(given, "mode") is ("tangent" | "curvature" as mode) {
        fields["mode"] = Json::string(mode)
      }
      fields["stays_surface"] = true
      fields["picks_on_bodies"] = true
      Some((1, 0))
    }
    "surface_ruled" => {
      let edges = picks_on(s, given.get("on_edges"), "edges in one chain")
      fields["body"] = Json::string(edges.body)
      fields["edges"] = Json::array(edges.points)
      if some_names(edges.names) is Some(names) {
        fields["edge_names"] = names
      }
      fields["distance"] = text("distance")
      let mode = typed(given, "mode")
      if mode is ("tangent" | "angle" | "direction") {
        fields["mode"] = Json::string(mode)
      }
      if mode == "angle" {
        fields["angle"] = text("angle")
      }
      let along = given.get("along")
      if mode == "direction" || (mode == "angle" && along is Some(Object(_))) {
        fields["direction"] = point(tidy(line_now(s, along).1))
      }
      if given.get("beside") is (Some(Object(_)) as face) {
        let (body, at, name) = pick_on(s, face, "a face beside the edges")
        guard body.name == edges.body else {
          raise Unfit(
            "The face must be one of the body whose edges are picked.",
          )
        }
        fields["face"] = at
        if some_names([name]) is Some(names) {
          fields["face_names"] = names
        }
      }
      if typed(given, "side") == "other" {
        fields["flip"] = true
      }
      if typed(given, "corners") == "round" {
        fields["corners"] = "round"
      }
      fields["stays_surface"] = true
      Some((if mode == "angle" { 2 } else { 1 }, 1))
    }
    "surface_untrim" => {
      let (body, at, name) = pick_on(s, given.get("face"), "the face to untrim")
      fields["face"] = on_face(body, at)
      if some_names([name]) is Some(names) {
        fields["face_names"] = names
      }
      match typed(given, "holes") {
        "some" => {
          let edges = picks_on(s, given.get("on_edges"), "edges of the holes")
          guard edges.body == body.name else {
            raise Unfit("The holes must be in the face that is picked.")
          }
          fields["holes"] = Json::array(edges.points)
        }
        "none" => fields["holes"] = []
        _ => ()
      }
      let outer = typed(given, "outer")
      if outer is ("span" | "full") {
        fields["outer"] = true
      } else if typed(given, "holes") == "none" {
        raise Unfit(
          "That leaves the face as it is: fill holes or restore the outline.",
        )
      }
      if outer == "full" {
        fields["full"] = true
      }
      let in_place = typed(given, "in_place") == "yes"
      if in_place {
        fields["in_place"] = true
      }
      Some((0, if in_place && body.sheet { 0 } else { 1 }))
    }
    "surface_trim" => {
      let (body, keep, _) = pick_on(
        s,
        given.get("keep"),
        "the part of a surface to keep",
      )
      fields["body"] = Json::string(body.name)
      fields["keep"] = keep
      fields["plane"] = { "type": "origin", "name": "XY" }
      match typed(given, "by") {
        "other" => {
          let (other, keep, _) = pick_on(
            s,
            given.get("keep_with"),
            "the part of the other surface to keep",
          )
          guard other.key != body.key else {
            raise Unfit("Pick two different surfaces.")
          }
          fields["with"] = Json::string(other.name)
          fields["keep_with"] = [keep]
          if typed(given, "join") == "yes" {
            fields["stitch"] = true
          }
        }
        "lines" => {
          let sketch = sketch_in(s, typed(given, "sketch"))
          fields["curves"] = { "sketch": Json::number(sketch.id.to_double()) }
        }
        "sheet" => {
          let (other, _, _) = pick_on(
            s,
            given.get("cutter"),
            "the surface to cut with",
          )
          guard other.key != body.key else {
            raise Unfit("Pick two different surfaces.")
          }
          fields["tool_body"] = Json::string(other.name)
        }
        _ =>
          match given.get("tool") {
            Some(Object({ "body": _, .. })) as picked => {
              let (b, at, _) = pick_on(s, picked, "a plane or a face")
              fields["tool"] = on_face(b, at)
            }
            picked => fields["plane"] = plane_ref(s, picked, centred=false)
          }
      }
      Some((0, 0))
    }
    "surface_blend" => {
      let side = name => {
        let edges = picks_on(s, given.get(name), "open edges")
        Json::object({
          "body": Json::string(edges.body),
          "edges": Json::array(edges.points),
        })
      }
      fields["from"] = side("from")
      fields["to"] = side("to")
      fields["continuity"] = [text("start"), text("end")]
      fields["bulge"] = [0, 0]
      Some((0, 1))
    }
    "surface_fillet" | "surface_chamfer" => {
      let (a, at_a, name_a) = pick_on(
        s,
        given.get("a"),
        "a face of the first surface",
      )
      let (b, at_b, name_b) = pick_on(
        s,
        given.get("b"),
        "a face of the other surface",
      )
      guard a.key != b.key else {
        raise Unfit("Pick faces of two different bodies.")
      }
      fields["a"] = on_face(a, at_a)
      fields["b"] = on_face(b, at_b)
      if some_names([name_a, name_b]) is Some(names) {
        fields["face_names"] = names
      }
      let inputs = if kind == "surface_fillet" {
        fields["radius"] = text("radius")
        1
      } else {
        fields["distance"] = text("distance")
        1 + take_filled(given, fields, "distance2")
      }
      let trim = typed(given, "trim")
      if trim is ("first" | "none") {
        fields["trim"] = Json::string(trim)
      }
      Some((inputs, if trim == "none" { 1 } else { 0 }))
    }
    "surface_match" => {
      let (body, _, _) = pick_on(s, given.get("surface"), "the surface to bend")
      let edges = picks_on(
        s,
        given.get("on_edges"),
        "edges of the body it should meet",
      )
      guard edges.body != body.name else {
        raise Unfit("Pick the edges on another body than the surface.")
      }
      fields["body"] = Json::string(body.name)
      fields["target"] = Json::string(edges.body)
      fields["edges"] = Json::array(edges.points)
      fields["order"] = text("order")
      Some((0, 0))
    }
    "surface_boundary" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      let curves = lines_in_a_row(s, sketch)
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["curves"] = Json::array(curves.map(id => Json::string(id)))
      fields["orders"] = Json::array(curves.map(_ => "g1"))
      fields["crown"] = 0
      fields["samples"] = 25
      Some((0, 1))
    }
    "surface_sweep" => {
      lines_or_regions(s, given, fields)
      let along = sketch_in(s, typed(given, "path_sketch"))
      guard typed(given, "sketch") != typed(given, "path_sketch") else {
        raise Unfit("The section and the path need a sketch each.")
      }
      fields["path_sketch"] = Json::number(along.id.to_double())
      fields["path"] = path_in(s, along)
      let mut inputs = 0
      if typed(given, "orientation") == "parallel" {
        fields["orientation"] = "parallel"
      } else {
        if !(typed(given, "twist") is ("0" | "0 deg")) {
          inputs += take_filled(given, fields, "twist")
        }
        if typed(given, "scale") != "1" {
          inputs += take_filled(given, fields, "scale")
        }
      }
      fields["stays_surface"] = true
      fields["whole_curves"] = true
      Some((inputs, 1))
    }
    "surface_loft" => {
      guard given.get("sections") is Some(Array([_, _, ..] as ids)) else {
        raise Unfit("A loft needs the lines of at least two sketches.")
      }
      fields["sections"] = Json::array(
        ids.map(id => {
          let sketch = sketch_in(s, if id is String(id) { id } else { "" })
          {
            "sketch": Json::number(sketch.id.to_double()),
            "curves": path_in(s, sketch),
          }
        }),
      )
      fields["faced"] = true
      fields["stays_surface"] = true
      fields["measured_spacing"] = true
      Some((0, 1))
    }
    "edit_face" => {
      // Without the name of the face, which the step doesn't take yet: it is found by its point.
      let (body, at, _) = pick_on(s, given.get("face"), "the face to edit")
      guard vec(Some(at)) is Some(point) else { raise Unfit("Pick the face.") }
      let moves = []
      for one in list_of(given.get("moves")) {
        guard one is { "at": [Number(i, ..), Number(j, ..)], "by": by, .. } &&
          vec(Some(by)) is Some(by) else {
          raise Unfit("A point has no way to go.")
        }
        moves.push(((i.to_int(), j.to_int()), by))
      }
      if moves.is_empty() {
        raise Unfit("Drag a point, or type how far it goes.")
      }
      let start = s.model.edit_face_start(
        body.name,
        point,
        moves,
        locks=locks_in(given),
        freeform=given.get("freeform") is Some(True),
      ) catch {
        _ =>
          raise Unfit(
            "The points can't be moved like that: one of them is held, or none goes anywhere.",
          )
      }
      for key, value in start {
        fields[key] = value
      }
      Some((0, 0))
    }
    "surface_rebuild" | "surface_fair" => {
      let faces = picks_on(s, given.get("on_faces"), "faces of a surface")
      fields["body"] = Json::string(faces.body)
      let count = (name : String, what : String, least : Int32, most : Int32) => {
        let n = @string.parse_int(typed(given, name).trim()) catch { _ => -1 }
        guard n >= least && n <= most else {
          raise Unfit("\{what}: from \{least} to \{most}.")
        }
        Json::number(n.to_double())
      }
      if kind == "surface_rebuild" {
        fields["faces"] = Json::array(faces.points)
        fields["degree"] = {
          "u": count("degree_u", "The degree", 1, 16),
          "v": count("degree_v", "The degree", 1, 16),
        }
        fields["spans"] = {
          "u": count("spans_u", "The spans", 1, 4095),
          "v": count("spans_v", "The spans", 1, 4095),
        }
        if typed(given, "continuity") == "g0" {
          fields["continuity"] = "g0"
        }
        fields["tolerance"] = Json::string(typed(given, "tolerance"))
      } else {
        if typed(given, "take") != "all" {
          fields["faces"] = Json::array(faces.points)
        }
        let strength = @string.parse_double(typed(given, "strength").trim()) catch {
          _ => 0.0
        }
        guard strength > 0.0 && strength <= 1.0 else {
          raise Unfit("The strength is above 0 and at most 1.")
        }
        fields["strength"] = Json::number(strength)
        fields["iterations"] = count("iterations", "The steps", 1, 1000)
        fields["keep_edges"] = Json::boolean(typed(given, "edges") != "move")
        fields["tolerance"] = Json::string(
          match typed(given, "tolerance").trim() {
            "" => thousandth_of(s, given.get("on_faces"))
            text => text.to_owned()
          },
        )
      }
      if fields.contains("faces") && some_names(faces.names) is Some(names) {
        fields["face_names"] = names
      }
      Some((1, 0))
    }
    "unstitch" | "reverse_normal" => {
      let faces = picks_on(s, given.get("on_faces"), "faces of a surface")
      fields["body"] = Json::string(faces.body)
      if typed(given, "take") != "all" {
        fields["faces"] = Json::array(faces.points)
      }
      Some((0, 0))
    }
    _ => None
  }
}

///|
/// The two to four lines of a sketch a boundary surface is spanned between, in the order in
/// which they follow each other.
fn lines_in_a_row(
  s : Session,
  sketch : @design.SavedSketch,
) -> Array[String] raise Unfit {
  let index = s.model.design.sketches.search_by(k => k.id == sketch.id)
  let drawn = s.model.design.sketch(index.unwrap_or(0)).sketch catch {
      e => raise Unfit(reason(e))
    }
  let ends = []
  for curve in drawn.curves {
    if curve.construction {
      continue
    }
    guard curve.kind.ends() is Some((from, to)) &&
      drawn.points.get(from) is Some(a) &&
      drawn.points.get(to) is Some(b) &&
      (a.pos - b.pos).len() > 1.0e-9 else {
      raise Unfit("A boundary surface needs open lines: \{curve.id} is closed.")
    }
    ends.push((curve.id, a.pos, b.pos))
  }
  guard ends.length() is (2..<=4) else {
    raise Unfit(
      "A boundary surface is spanned between two to four lines; this sketch has \{ends.length()}.",
    )
  }
  if ends.length() == 2 {
    return ends.map(e => e.0)
  }
  let row = [ends[0].0]
  let mut at = ends[0].2
  let left = ends[1:].to_owned()
  while !left.is_empty() {
    let mut best = 0
    let mut near = 1.0e300
    let mut turned = false
    for i, e in left {
      for flip in [false, true] {
        let gap = ((if flip { e.2 } else { e.1 }) - at).len()
        if gap < near {
          best = i
          near = gap
          turned = flip
        }
      }
    }
    let next = left.remove(best)
    row.push(next.0)
    at = if turned { next.1 } else { next.2 }
  }
  row
}

///|
/// The page's tool filled with what a surface step was made of. False for another kind.
fn surface_form(
  s : Session,
  kind : String,
  fields : Map[String, Json],
  form : Form,
) -> Bool raise Unfit {
  let values = form.values
  let put = (name : String, text : String) => values[name] = Json::string(text)
  let given = name => put(name, text_of(fields.get(name)))
  // A place that is not found any more is to be picked again.
  let place = (name : String, found : Json?) => {
    values[name] = found.unwrap_or(Json::null())
    if found is None {
      form.lost.push(name)
    }
  }
  let all = (name : String, points : Json?, again : (Json, Int32) -> Json?) => {
    let found = []
    let kept = list_of(points)
    for i, at in kept {
      if again(at, i) is Some(one) {
        found.push(one)
      }
    }
    values[name] = Json::array(found)
    if found.length() < kept.length() {
      form.lost.push(name)
    }
  }
  let edges = (name, points) => {
    all(name, points, (at, _) => edge_again(s, Some(at), ""))
  }
  let side = (name : String, index : Int32) => {
    let on = object_of(fields.get(name))
    let named = list_of(fields.get("face_names"))
      .get(index)
      .map_or("", n => text_of(Some(n)))
    place(name, face_again(s, text_of(on.get("body")), on.get("point"), named))
  }
  let sketch = (name : String, of : Json?) => {
    guard of is Some(Number(id, ..)) else {
      raise not_here("It is made on something the tool has no place for.")
    }
    put(name, id.to_uint64().to_string())
  }
  let lines = () => {
    sketch("sketch", fields.get("sketch"))
    guard object_of(fields.get("profiles")).get("type") is (None | Some("all")) else {
      raise not_here("It follows only some regions of its sketch.")
    }
  }
  match kind {
    "patch" =>
      if fields.get("sketch") is Some(Number(_, ..)) {
        put("way", "sketch")
        lines()
      } else {
        let names = list_of(fields.get("edge_names"))
        put("way", "edges")
        all("on_edges", fields.get("edges"), (at, i) => {
          edge_again(
            s,
            Some(at),
            names.get(i).map_or("", n => text_of(Some(n))),
          )
        })
        let order = object_of(fields.get("continuity")).get("all")
        put("continuity", text_or(order, "g0"))
      }
    "surface_extend" => {
      if fields.get("up_to") is Some(_) || fields.get("angle") is Some(_) {
        raise not_here("It goes up to something or at an angle.")
      }
      edges("on_edges", fields.get("edges"))
      given("distance")
      put("mode", text_or(fields.get("mode"), "natural"))
    }
    "surface_ruled" => {
      if list_of(fields.get("far")).any(h => !(h is Null)) {
        raise not_here("Its far edges were moved by hand.")
      }
      let named = list_of(fields.get("edge_names"))
      all("on_edges", fields.get("edges"), (at, i) => {
        edge_again(s, Some(at), named.get(i).map_or("", n => text_of(Some(n))))
      })
      given("distance")
      put("mode", text_or(fields.get("mode"), "normal"))
      put("angle", text_or(fields.get("angle"), "5 deg"))
      values["along"] = match fields.get("direction") {
        Some(way) =>
          match axis_name(Some(way)) {
            "" => raise not_here("It goes along something other than an axis.")
            name => { "name": Json::string(name) }
          }
        None => Json::null()
      }
      values["beside"] = Json::null()
      if fields.get("face") is Some(at) {
        place(
          "beside",
          face_again(
            s,
            text_of(fields.get("body")),
            Some(at),
            list_of(fields.get("face_names"))
            .get(0)
            .map_or("", n => text_of(Some(n))),
          ),
        )
      }
      put(
        "side",
        if fields.get("flip") is Some(True) {
          "other"
        } else {
          "one"
        },
      )
      put("corners", text_or(fields.get("corners"), "mitre"))
    }
    "surface_untrim" => {
      side("face", 0)
      values["on_edges"] = []
      match fields.get("holes") {
        Some(Array([])) => put("holes", "none")
        Some(Array(_)) as holes => {
          put("holes", "some")
          edges("on_edges", holes)
        }
        _ => put("holes", "all")
      }
      put(
        "outer",
        match (fields.get("outer"), fields.get("full")) {
          (Some(True), Some(True)) => "full"
          (Some(True), _) => "span"
          _ => "kept"
        },
      )
      put(
        "in_place",
        if fields.get("in_place") is Some(True) {
          "yes"
        } else {
          "no"
        },
      )
    }
    "surface_trim" => {
      if list_of(fields.get("keep_more")) is [_, ..] ||
        list_of(fields.get("with_more")) is [_, ..] ||
        list_of(fields.get("keep_with")) is [_, _, ..] {
        raise not_here("It keeps several parts of a surface.")
      }
      place(
        "keep",
        face_again(s, text_of(fields.get("body")), fields.get("keep"), ""),
      )
      if fields.get("with") is Some(other) {
        put("by", "other")
        place(
          "keep_with",
          face_again(
            s,
            text_of(Some(other)),
            list_of(fields.get("keep_with")).get(0),
            "",
          ),
        )
        put(
          "join",
          if fields.get("stitch") is Some(True) {
            "yes"
          } else {
            "no"
          },
        )
      } else if fields.get("curves") is Some(curves) {
        let curves = object_of(Some(curves))
        if list_of(curves.get("curves")) is [_, ..] ||
          curves.get("direction") is Some(_) ||
          curves.get("face_normal") is Some(True) {
          raise not_here(
            "It is cut by some lines of a sketch, or not straight.",
          )
        }
        put("by", "lines")
        sketch("sketch", curves.get("sketch"))
      } else if fields.get("tool_body") is Some(cutter) {
        put("by", "sheet")
        place("cutter", some_face(s, text_of(Some(cutter))))
      } else {
        put("by", "one")
        if fields.get("tool") is Some(tool) {
          let tool = object_of(Some(tool))
          place(
            "tool",
            face_again(s, text_of(tool.get("body")), tool.get("point"), ""),
          )
        } else {
          place("tool", ref_again(s, fields.get("plane")))
        }
      }
    }
    "surface_blend" => {
      edges("from", object_of(fields.get("from")).get("edges"))
      edges("to", object_of(fields.get("to")).get("edges"))
      let orders = list_of(fields.get("continuity"))
      put("start", text_or(orders.get(0), "g1"))
      put("end", text_or(orders.get(1), "g1"))
    }
    "surface_fillet" | "surface_chamfer" => {
      if fields.get("angle") is Some(_) {
        raise not_here("It is given by an angle.")
      }
      side("a", 0)
      side("b", 1)
      if kind == "surface_fillet" {
        given("radius")
      } else {
        given("distance")
        given("distance2")
      }
      put("trim", text_or(fields.get("trim"), "both"))
    }
    "surface_match" => {
      let body = text_of(fields.get("body"))
      if list_of(fields.get("faces")) is [_, ..] {
        raise not_here("It bends one face of a body.")
      }
      place("surface", some_face(s, body))
      edges("on_edges", fields.get("edges"))
      put("order", text_or(fields.get("order"), "g2"))
    }
    "surface_boundary" => sketch("sketch", fields.get("sketch"))
    "surface_sweep" => {
      if list_of(fields.get("rails")) is [_, ..] ||
        fields.get("path_body") is Some(_) {
        raise not_here("It has rails, or follows edges.")
      }
      lines()
      sketch("path_sketch", fields.get("path_sketch"))
      put(
        "orientation",
        if text_of(fields.get("orientation")) == "parallel" {
          "parallel"
        } else {
          "perpendicular"
        },
      )
      put("twist", text_or(fields.get("twist"), "0 deg"))
      put("scale", text_or(fields.get("scale"), "1"))
    }
    "surface_loft" => {
      if list_of(fields.get("rails")) is [_, ..] ||
        fields.get("centerline") is Some(_) {
        raise not_here("It has rails or a centre line.")
      }
      values["sections"] = Json::array(
        list_of(fields.get("sections")).map(one => {
          let section = object_of(Some(one))
          guard section.get("body") is None &&
            section.get("sketch") is Some(Number(id, ..)) else {
            raise not_here("It goes through edges of a body.")
          }
          Json::string(id.to_uint64().to_string())
        }),
      )
    }
    "surface_rebuild" | "surface_fair" => {
      let body = text_of(fields.get("body"))
      if list_of(fields.get("faces")) is [] {
        put("take", "all")
        values["on_faces"] = match some_face(s, body) {
          Some(face) => Json::array([face])
          None => []
        }
      } else {
        put("take", "faces")
        let names = list_of(fields.get("face_names"))
        all("on_faces", fields.get("faces"), (at, i) => {
          let name = names.get(i).map_or("", n => text_of(Some(n)))
          face_again(s, body, Some(at), name)
        })
      }
      given("tolerance")
      let count = (name : String, of : Json?, otherwise : Double) => {
        put(
          name,
          match of {
            Some(Number(n, ..)) => "\{n}"
            _ => "\{otherwise}"
          },
        )
      }
      if kind == "surface_rebuild" {
        for what in ["degree", "spans"] {
          let both = object_of(fields.get(what))
          count("\{what}_u", both.get("u"), 3.0)
          count("\{what}_v", both.get("v"), 3.0)
        }
        put("continuity", text_or(fields.get("continuity"), "keep"))
      } else {
        count("strength", fields.get("strength"), 1.0)
        count("iterations", fields.get("iterations"), 1.0)
        put(
          "edges",
          if fields.get("keep_edges") is Some(False) {
            "move"
          } else {
            "keep"
          },
        )
      }
    }
    "unstitch" | "reverse_normal" => {
      let body = text_of(fields.get("body"))
      if list_of(fields.get("faces")) is [] {
        put("take", "all")
        values["on_faces"] = match some_face(s, body) {
          Some(face) => Json::array([face])
          None => []
        }
      } else {
        put("take", "faces")
        all("on_faces", fields.get("faces"), (at, _) => {
          face_again(s, body, Some(at), "")
        })
      }
    }
    _ => return false
  }
  true
}

///|
/// A pick on the first face of the body `name`, for a tool that takes the whole body.
fn some_face(s : Session, name : String) -> Json? {
  for b in s.shown {
    if b.name == name &&
      b.brep is Some(brep) &&
      (Some(@tess.tessellate(brep, quality)) catch { _ => None }) is Some(mesh) &&
      mesh.triangles is [(a, b1, b2), ..] {
      let middle = (mesh.positions[a] + mesh.positions[b1] + mesh.positions[b2]).scale(
        1.0 / 3.0,
      )
      return Some({
        "body": Json::string(b.key),
        "face": whole(mesh.face_of_triangle[0]),
        "point": point(b.place.point(middle)),
      })
    }
  }
  None
}

///|
/// A thousandth of the size of the body picked, the diagonal of the box around it, as a length
/// with six decimals of a millimetre.
fn thousandth_of(s : Session, picked : Json?) -> String raise Unfit {
  guard picked is Some(Array([one, ..])) else {
    raise Unfit("Pick faces of a surface.")
  }
  let (shown, brep) = body_of(s, Some(one))
  let (low, high) = match shown.bounds() {
    Some(box) => box
    // Freeform faces have no exact box: that of their triangles.
    None => {
      let found = @tess.measure(brep) catch {
        _ => raise Unfit("Say how far the surface may move.")
      }
      (found.min, found.max)
    }
  }
  let far = ((high - low).len() * 1000.0).round() / 1.0e6
  let text = "\{far.max(1.0e-6)}"
  if s.units() == "mm" {
    text
  } else {
    "\{text} mm"
  }
}

///|
/// What stays along the sides of a face that is edited: `locks`, `{u_min, u_max, v_min, v_max}`,
/// each "g0", "g1" or "g2", or free.
fn locks_in(given : Map[String, Json]) -> @network.Locks {
  let locks = object_of(given.get("locks"))
  let rows = (side : String) => {
    match text_of(locks.get(side)) {
      "g0" => 1
      "g1" => 2
      "g2" => 3
      _ => 0
    }
  }
  {
    u_min: rows("u_min"),
    u_max: rows("u_max"),
    v_min: rows("v_min"),
    v_max: rows("v_max"),
  }
}

///|
/// The control points that Edit Face moves, of the face picked, `{face, freeform}`:
/// `{degree, count, points, ties}`, `points[i][j]` in mm and `ties` the places that are one point,
/// or `{error}`, with `freeform` true where the face can be edited once it is made freeform.
#export_name("edit_face_net")
pub fn edit_face_net(text : String) -> String {
  let mut could = false
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("No design is open.")
    }
    let (body, at, _) = pick_on(s, asked.get("face"), "the face to edit")
    guard vec(Some(at)) is Some(point) else { raise Unfit("Pick the face.") }
    let net = s.model.face_net(
      body.name,
      point,
      freeform=asked.get("freeform") is Some(True),
    ) catch {
      _ => {
        could = asked.get("freeform") != Some(true) &&
          (try {
            s.model.face_net(body.name, point, freeform=true) |> ignore
            true
          } catch {
            _ => false
          })
        raise Unfit(
          if could {
            ""
          } else {
            "This face has no points to drag: it is trimmed, or it is a rounding."
          },
        )
      }
    }
    {
      "degree": [whole(net.degree.0), whole(net.degree.1)],
      "count": [whole(net.points.length()), whole(net.points[0].length())],
      "points": Json::array(
        net.points.map(row => Json::array(row.map(point_json))),
      ),
      "ties": Json::array(
        net.ties.map(g => Json::array(g.map(p => [whole(p.0), whole(p.1)]))),
      ),
    }
  } catch {
    e =>
      Json::object({
        "error": Json::string(reason(e)),
        "freeform": Json::boolean(could),
      })
  }
  answer.stringify()
}
