// Outlines of bodies and of letters in the sketch: Project, Break Link and Text, from
// `crates/engine/src/cmd/sketch_project.rs`, `text` of `sketch_create.rs` there and `resolve_uncached` of
// `crates/doc/src/project.rs`. Lines, and circles and arcs the sketch faces, are followed
// when the body changes; anything else is refused.

///|
/// `project` a face or an edge of a body, `intersect` one with the sketch, set a `text`, draw the `profile` of
/// a frame, insert the `drawing` that was opened or an `airfoil`, or `unlink` curves; false when it
/// is none of these.
fn linked(
  k : Sketching,
  what : String,
  asked : Map[String, Json],
) -> Bool raise {
  match what {
    "project" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      project(s, k, asked)
    }
    "intersect" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      intersect(s, k, asked)
    }
    "relink" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      relink(s, k, asked)
    }
    "text" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      letters(s, k, asked)
    }
    "drawing" => insert_drawing(k, asked)
    "airfoil" => insert_airfoil(k, asked)
    "profile" => {
      guard session.val is Some(s) else { raise Unfit("No design is open.") }
      insert_profile(s, k, asked)
    }
    "unlink" => {
      let links = []
      for c in indexes(asked.get("curves"), k.sketch.curves.length()) {
        if k.sketch.curves[c].link is Some(id) && !links.contains(id) {
          links.push(id)
        }
      }
      if links.is_empty() {
        raise Unfit("Pick a line that follows a body, or a letter.")
      }
      for id in links {
        if !k.sketch.break_link(id) {
          raise Unfit("This port can't free that yet.")
        }
      }
    }
    _ => return false
  }
  true
}

///|
/// `relink`: the lines of `"link"` follow another `"face"`, `"edge"` or `"body"`, given as `project` and
/// `intersect` have them. They stay the same lines, with what is constrained to them (`repair_link` of
/// `crates/engine/src/cmd/sketch_links.rs`), so the new one must leave as many of the same kinds.
fn relink(s : Session, k : Sketching, asked : Map[String, Json]) -> Unit raise {
  let id = typed(asked, "link")
  guard k.sketch.link(id) is Some({ kind, .. }) else {
    raise Unfit("Those lines are not there any more.")
  }
  let blank = { ..k, sketch: @sketch.Sketch::new(), }
  match kind {
    Project => project(s, blank, asked)
    Intersect => intersect(s, blank, asked)
    _ => raise Unfit("Letters follow nothing.")
  }
  // Curve by curve, in the order the outline is read, as SolidCraft pairs them.
  let mine = Array::makei(k.sketch.curves.length(), i => i).filter(i => {
    k.sketch.curves[i].link is Some(own) && own == id
  })
  let theirs = Array::makei(blank.sketch.curves.length(), i => i)
  // Where each point of the old lines goes.
  let to : Map[Int32, Int32] = Map([])
  let mut alike = mine.length() == theirs.length()
  if alike && mine.is_empty() {
    // Points alone: where an edge goes through the sketch.
    let mine = Array::makei(k.sketch.points.length(), i => i).filter(i => {
      k.sketch.points[i].link is Some(own) && own == id
    })
    let theirs = Array::makei(blank.sketch.points.length(), i => i).filter(i => {
      blank.sketch.points[i].link is Some(_)
    })
    alike = mine.length() == theirs.length()
    if alike {
      for n, i in mine {
        to[i] = theirs[n]
      }
    }
  } else if alike {
    for n, i in mine {
      let (a, b) = (k.sketch.curves[i].kind, blank.sketch.curves[n].kind)
      alike = alike &&
        (
          (a is Line(..) && b is Line(..)) ||
          (a is Circle(..) && b is Circle(..)) ||
          (a is Arc(..) && b is Arc(..))
        )
      let there = b.point_ids()
      for m, from in a.point_ids() {
        guard there.get(m) is Some(place) else {
          alike = false
          continue
        }
        match to.get(from) {
          Some(had) => alike = alike && had == place
          None => to[from] = place
        }
      }
    }
  }
  if !alike {
    raise Unfit(
      "That leaves other lines than these, and this port can only put the same kind of outline in their place. Draw it with Project, and delete these.",
    )
  }
  guard blank.sketch.to_json()
    is Object({ "links": Array([Object(fresh)]), .. }) &&
    k.sketch.to_json() is Object(whole) else {
    raise Unfit("The sketch can't be read.")
  }
  whole["links"] = Json::array(
    list_of(whole.get("links")).map(link => {
      guard link is Object({ "id": String(own), .. } as link) && own == id else {
        return link
      }
      let link = link.copy()
      for name in ["lost", "frozen", "omit_edges"] {
        link.remove(name)
      }
      for
        name in [
          "source", "face_name", "edge_name", "vertex_name", "placement", "sketch_placements",
          "auto_face", "curve_edges",
        ] {
        match fresh.get(name) {
          Some(value) => link[name] = value
          None => link.remove(name)
        }
      }
      // SolidCraft writes the edge's name here too once a link was given another edge.
      if kind is Project && fresh.get("edge_name") is Some(name) {
        link["curve_edges"] = [name]
      }
      Json::object(link)
    }),
  )
  let sk = @sketch.Sketch::from_json(Json::object(whole))
  for from, place in to {
    sk.points[from].pos = blank.sketch.points[place].pos
  }
  for n, i in mine {
    if (sk.curves[i].kind, blank.sketch.curves[n].kind)
      is (Circle(c~, ..), Circle(r~, ..)) {
      sk.curves[i].kind = Circle(c~, r~)
    }
  }
  k.sketch = sk
}

///|
/// The font sketches are lettered in.
let lettering : Ref[@fonts.Font?] = Ref(None)

///|
/// Take the font whose file is the first `length` bytes of the memory.
#export_name("sketch_font")
pub fn sketch_font(length : Int32) -> String {
  lettering.val = Some(@fonts.Font::parse(received(length))) catch {
    BadFont(why) => return sentence(why)
  }
  ""
}

///|
/// Set `{"text", "at": {x, y}, "height", "angle", "align"}`; with `curves` in place of the
/// text one of them belongs to.
fn letters(s : Session, k : Sketching, asked : Map[String, Json]) -> Unit raise {
  guard lettering.val is Some(font) else {
    raise Unfit("The letters are still being loaded.")
  }
  let text = @sketchedit.clean_text(typed(asked, "text"))
  if text.trim().is_empty() {
    raise Unfit("Type what it should say.")
  }
  guard asked.get("at") is Some(Object(at)) else {
    raise Unfit("That is not a place on the sketch.")
  }
  let at = @values.vec2(number_of(at, "x"), number_of(at, "y"))
  for name in ["height", "angle"] {
    if !@expr.is_literal(typed(asked, name)) {
      raise Unfit(
        "The letters can't follow a parameter here yet: type a number.",
      )
    }
  }
  let height = typed_value(s, typed(asked, "height"), false)
  let angle = typed_value(s, typed(asked, "angle"), true)
  let align : @sketchedit.Align = match typed(asked, "align") {
    "center" => Center
    "right" => Right
    _ => Left
  }
  let (traces, missing) = @sketchedit.text_traces(
    font, text, at, height, angle, align,
  )
  if traces.is_empty() {
    raise Unfit("That leaves nothing to see.")
  }
  let old = with_text(
    k.sketch,
    indexes(asked.get("curves"), k.sketch.curves.length()),
  )
  if !old.is_empty() {
    k.sketch.remove_curves(old)
  }
  let source : Map[String, Json] = {
    "type": "text",
    "text": Json::string(text),
    "at": Json::array([Json::number(at.x), Json::number(at.y)]),
    "height": Json::number(height),
    "angle": Json::number(angle),
  }
  match align {
    Left => ()
    Center => source["style"] = { "align": "center" }
    Right => source["style"] = { "align": "right" }
  }
  @sketchedit.project(
    k.sketch,
    { "kind": "text", "source": Json::object(source) },
    traces,
    [],
  )
  |> ignore
  if !missing.is_empty() {
    let list = missing.map(c => c.to_string()).join(" ")
    told.val = "The font has no \{list}; it is drawn as ?."
  }
}

///|
/// The curves, with all the others of the texts they belong to.
fn with_text(sk : @sketch.Sketch, curves : Array[Int32]) -> Array[Int32] {
  let texts = []
  for c in curves {
    if sk.curves[c].link is Some(id) &&
      !texts.contains(id) &&
      sk.link(id) is Some({ kind: Text, .. }) {
      texts.push(id)
    }
  }
  if texts.is_empty() {
    return curves
  }
  let out = curves.copy()
  let had = Set::from_array(curves)
  for i, c in sk.curves {
    if c.link is Some(id) && texts.contains(id) && !had.contains(i) {
      out.push(i)
    }
  }
  out
}

///|
/// What the texts of the sketch say and where, for changing them, by their link.
fn texts_of(sk : @sketch.Sketch) -> Map[String, Json] {
  let out : Map[String, Json] = Map([])
  if sk.links.any(l => l.kind is Text) &&
    sk.to_json() is Object({ "links": Array(links), .. }) {
    for link in links {
      if link
        is Object(
          { "id": String(id), "source": Object(source), "kind": "text", .. },
        ) {
        out[id] = Json::object(source)
      }
    }
  }
  out
}

///|
fn project(s : Session, k : Sketching, asked : Map[String, Json]) -> Unit raise {
  let of_face = asked.get("face") is Some(Object(_))
  let picked = if of_face { asked.get("face") } else { asked.get("edge") }
  let (b, _) = body_of(s, picked)
  guard picked is Some(Object(picked)) else {
    raise Unfit("Pick a face or an edge of a body.")
  }
  let body = body_before(s, k, b)
  guard body.shape.brep is Some(brep) else {
    raise Unfit("That body has no faces here.")
  }
  let edge_names = body.edge_names()
  let source = (kind, at) => {
    Json::object({
      "type": Json::string(kind),
      "body": Json::string(body.name),
      "at": point(at),
    })
  }
  if of_face {
    guard picked.get("face") is Some(Number(index, ..)) &&
      index.to_int() is face &&
      brep.faces.get(face) is Some(surface) &&
      body.shape.faces.get(face) is Some({ name, .. }) &&
      name != "" &&
      vec(picked.get("point")) is Some(at) else {
      raise Unfit("That face has no name to find it again by.")
    }
    let edges = outline_order(brep, surface, k.plane)
    let traces = edges.map(e => trace_of(brep, brep.edges[e], k.plane))
    guard traces.all(t => t is Some(_)) else {
      raise Unfit(
        "Seen from this sketch, part of that face is only a line. Pick its edges one by one.",
      )
    }
    @sketchedit.project(
      k.sketch,
      {
        "kind": "project",
        "source": source("face", at),
        "face_name": Json::string(name),
      },
      traces.filter_map(t => t),
      edges.map(e => edge_names[e]),
    )
    |> ignore
  } else {
    guard picked.get("edge") is Some(Number(index, ..)) &&
      index.to_int() is e &&
      brep.edges.get(e) is Some(edge) &&
      edge_names.get(e) is Some(name) &&
      name.contains("|") else {
      raise Unfit("That edge has no name to find it again by.")
    }
    let points = edge_points(brep, edge)
    let last = points.length() - 1
    let middle = if last == 1 {
      (points[0] + points[1]).scale(0.5)
    } else {
      points[last / 2]
    }
    guard trace_of(brep, edge, k.plane) is Some(trace) else {
      raise Unfit(
        "That edge stands square on the sketch, so it leaves no line there.",
      )
    }
    @sketchedit.project(
      k.sketch,
      {
        "kind": "project",
        // Its middle.
        "source": source("edge", middle),
        "edge_name": Json::string(name),
      },
      [trace],
      [name],
    )
    |> ignore
  }
}

///|
/// A body the page shows, as it is before the sketch.
fn body_before(
  s : Session,
  k : Sketching,
  shown : @build.Shown,
) -> @build.Body raise Unfit {
  let steps = s.model.features()
  let next = match k.index {
    Some(i) => {
      let id = s.model.design.sketches[i].id
      steps.search_by(f => f.id == id).unwrap_or(0)
    }
    None => steps.length()
  }
  let before = if next > 0 { steps[next - 1].after } else { [] }
  guard before
    .iter()
    .find_first(b => {
      b.name == shown.name && b.shape.revision == shown.own_revision
    })
    is Some(body) else {
    raise Unfit(
      "That body is made or changed after this sketch, so the sketch can't follow it.",
    )
  }
  if shown.place != @build.Placement::identity() ||
    body.component != component_of(s, k) {
    raise Unfit(
      "That body belongs to another component; this port can't follow it from here yet.",
    )
  }
  if !body.not_final.is_empty() {
    raise Unfit(
      "This port has not worked out that body completely, so its outline may be wrong.",
    )
  }
  body
}

///|
/// The component the sketch belongs to.
fn component_of(s : Session, k : Sketching) -> UInt64 {
  match k.index {
    Some(i) => {
      let id = s.model.design.sketches[i].id
      match s.model.features().iter().find_first(f => f.id == id) {
        Some(f) => f.component
        None => 0
      }
    }
    None => s.active.component
  }
}

///|
/// What an edge leaves on the plane; `None` for a line square to it.
fn trace_of(
  brep : @brep.Brep,
  edge : @brep.Edge,
  plane : @values.Plane,
) -> @sketchedit.Trace? raise Unfit {
  let a = @geom.PlaneGeom::to_local(plane, brep.vertices[edge.vertices.0].point)
  let b = @geom.PlaneGeom::to_local(plane, brep.vertices[edge.vertices.1].point)
  match edge.curve {
    Line(..) => if size(b - a) > 1.0e-7 { Some(Straight(a, b)) } else { None }
    Circle(frame~, radius~) => {
      let axis = cross(frame.x_axis, frame.y_axis)
      if cross(axis, plane.normal()).len() > 1.0e-9 {
        raise Unfit(
          "Seen from this sketch, that circle is not round. This port can't do that yet.",
        )
      }
      let centre = @geom.PlaneGeom::to_local(plane, frame.origin)
      if edge.vertices.0 == edge.vertices.1 {
        return Some(Ring(centre, radius))
      }
      // The middle goes where it is as far from both ends.
      let across = (b - a).scale(1.0 / size(b - a))
      let middle = (a + b).scale(0.5)
      let side = @values.vec2(-across.y, across.x)
      let centre = middle + side.scale(dot2(centre - middle, side))
      Some(
        if dot(axis, plane.normal()) > 0.0 {
          Bow(centre, a, b)
        } else {
          Bow(centre, b, a)
        },
      )
    }
    _ =>
      raise Unfit(
        "Only straight and round edges can be projected; this port can't do the others yet.",
      )
  }
}

///|
/// The edges round a face, as `boundary_edges` of `crates/doc/src/project_order.rs` has them:
/// the outer loop before the holes, and those of a loop by where they are.
fn outline_order(
  brep : @brep.Brep,
  face : @brep.Face,
  plane : @values.Plane,
) -> Array[Int32] raise Unfit {
  let mut low = brep.vertices[0].point
  let mut high = low
  for v in brep.vertices {
    let p = v.point
    low = @values.vec3(
      least_of(low.x, p.x),
      least_of(low.y, p.y),
      least_of(low.z, p.z),
    )
    high = @values.vec3(
      most_of(high.x, p.x),
      most_of(high.y, p.y),
      most_of(high.z, p.z),
    )
  }
  let join = most_of((high - low).len() * 1.0e-6, 1.0e-9)
  let cell = (p : @values.Vec3) => {
    let p = (p - low).scale(1.0 / join)
    (p.x.round(), p.y.round(), p.z.round())
  }
  let key = e => {
    let points = edge_points(brep, brep.edges[e])
    let mut from = points[0]
    let mut to = points[0]
    for p in points {
      from = @values.vec3(
        least_of(from.x, p.x),
        least_of(from.y, p.y),
        least_of(from.z, p.z),
      )
      to = @values.vec3(
        most_of(to.x, p.x),
        most_of(to.y, p.y),
        most_of(to.z, p.z),
      )
    }
    (cell(from), cell(to))
  }
  let loops = []
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    let mut twice = 0.0
    for used in edges {
      let points = edge_points(brep, brep.edges[used.edge]).map(p => {
        @geom.PlaneGeom::to_local(plane, p)
      })
      let mut sum = 0.0
      for i in 1..<points.length() {
        sum += points[i - 1].x * points[i].y - points[i - 1].y * points[i].x
      }
      twice += if used.forward { sum } else { -sum }
    }
    let own = edges.map(used => used.edge)
    if Set::from_array(own).length() != own.length() {
      raise Unfit(
        "That face meets itself along an edge. Pick its edges one by one.",
      )
    }
    let keyed = own.map(e => (key(e), e))
    keyed.sort_by((a, b) => a.0.compare(b.0))
    loops.push((twice.abs(), keyed))
  }
  let same = (high - low).len() * (high - low).len() * 1.0e-8
  loops.sort_by((a, b) => {
    if (a.0 - b.0).abs() <= same {
      a.1[0].0.compare(b.1[0].0)
    } else {
      b.0.compare(a.0)
    }
  })
  loops.map(l => l.1.map(pair => pair.1)).flatten()
}

///|
/// Points along an edge: the ends of a line, many of a circle.
fn edge_points(brep : @brep.Brep, edge : @brep.Edge) -> Array[@values.Vec3] {
  match edge.curve {
    Circle(frame~, radius~) => {
      let (from, to) = edge.interval
      Array::makei(65, i => {
        let t = from + (to - from) * (i.to_double() / 64.0)
        frame.origin +
        (
          frame.x_axis.scale(radius * @math.cos(t)) +
          frame.y_axis.scale(radius * @math.sin(t))
        )
      })
    }
    _ =>
      [
        brep.vertices[edge.vertices.0].point,
        brep.vertices[edge.vertices.1].point,
      ]
  }
}

///|
/// Whether what was done left every outline that follows a body whole and where it is.
fn links_held(before : @sketch.Sketch, sk : @sketch.Sketch) -> Bool {
  before.links
  .iter()
  .all(l => {
    if sk.link(l.id) is None {
      return true
    }
    let of = (sk : @sketch.Sketch) => {
      sk.curves
      .iter()
      .filter(c => c.link == Some(l.id))
      .map(c => (c.id, c.kind))
      .collect()
    }
    let points = (sk : @sketch.Sketch) => {
      sk.points
      .iter()
      .filter(p => p.link == Some(l.id))
      .map(p => (p.id, p.pos))
      .collect()
    }
    let (was, now) = (of(before), of(sk))
    let (had, has) = (points(before), points(sk))
    was.length() == now.length() &&
    was.iter().all(a => now.iter().any(b => a.0 == b.0 && same_kind(a.1, b.1))) &&
    had.length() == has.length() &&
    had
    .iter()
    .all(a => has.iter().any(b => a.0 == b.0 && size(a.1 - b.1) <= 1.0e-9))
  })
}

///|
fn same_kind(a : @sketch.CurveKind, b : @sketch.CurveKind) -> Bool {
  match (a, b) {
    (Line(..), Line(..)) | (Arc(..), Arc(..)) => true
    (Circle(r~, ..), Circle(r=s, ..)) => (r - s).abs() <= 1.0e-9
    _ => a == b
  }
}
