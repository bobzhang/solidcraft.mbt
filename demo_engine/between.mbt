///|
/// Measure one or two picked faces or edges: an array of `{ body, face }` or `{ body, edge }`,
/// the body by its key. What was found, as JSON, or `{ error }`.
#export_name("between")
pub fn measure_items(text : String) -> String {
  try {
    guard session.val is Some(s) && @json.parse(text) is Array(asked) else {
      raise Unfit("There is nothing to measure.")
    }
    let picks = asked.map(one => {
      let (_, brep) = body_of(s, Some(one))
      let pick : @between.Pick = match one {
        Object({ "edge": Number(i, ..), .. }) => Edge(i.to_int())
        Object({ "face": Number(i, ..), .. }) => Face(i.to_int())
        _ => raise Unfit("Click a face or an edge.")
      }
      (brep, pick)
    })
    let point = (p : @values.Vec3) => {
      Json::array([p.x, p.y, p.z].map(v => number(Some(v))))
    }
    let items = picks.map(picked => {
      let (brep, pick) = picked
      let m = @between.measure(brep, pick)
      Json::object({
        "kind": Json::string(m.kind),
        "length": number(m.length),
        "area": number(m.area),
        "radius": number(m.radius),
        "ring": number(m.ring_radius),
        "sweep": number(m.sweep),
        "centre": m.centre.map_or(Json::null(), point),
        "direction": m.direction.map_or(Json::null(), point),
        // What to draw to show which it is.
        "edges": Json::array(
          match pick {
            Edge(i) => [whole(i)]
            Face(i) =>
              brep.edges
              .mapi((e, edge) => (e, edge))
              .filter(e => e.1.uses.iter().any(used => used.face == i))
              .map(e => whole(e.0))
          },
        ),
      })
    })
    let out : Map[String, Json] = { "items": Json::array(items) }
    if picks is [one, other] {
      let m = @between.between(one, other)
      out["distance"] = number(Some(m.distance))
      out["from"] = point(m.from)
      out["to"] = point(m.to)
      out["exact"] = Json::boolean(m.exact)
      out["angle"] = number(m.angle)
      if m.centres is Some((d, p, q)) {
        out["centres"] = number(Some(d))
        out["centre_from"] = point(p)
        out["centre_to"] = point(q)
      }
    }
    Json::object(out).stringify()
  } catch {
    @between.MeasureError(why) =>
      Json::object({ "error": Json::string(sentence(why)) }).stringify()
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}
