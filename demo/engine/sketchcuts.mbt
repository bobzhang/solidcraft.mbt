// Intersect: where a body, a face or an edge goes through the sketch, from
// `crates/engine/src/cmd/sketch_project.rs`; the cut itself is `Body::cut_outline` of build/.

///|
/// A piece of the cut as what is drawn in the sketch.
fn cut_trace(piece : @build.CutPiece) -> @sketchedit.Trace {
  match piece {
    Straight(a, b) => Straight(a, b)
    Ring(middle, radius) => Ring(middle, radius)
    Bow(middle, a, b) => Bow(middle, a, b)
  }
}

///|
/// What could be told of the cut, or why not.
fn[T] cut_or_why(cut : Result[T, String]) -> T raise Unfit {
  match cut {
    Ok(cut) => cut
    Err(why) => raise Unfit(sentence(why))
  }
}

///|
/// `{"body": {"body"}}`, `{"face": {…}}` or `{"edge": {…}}`, as `project` has them.
fn intersect(
  s : Session,
  k : Sketching,
  asked : Map[String, Json],
) -> Unit raise {
  let picked = match asked {
    { "face": Object(_) as given, .. } => given
    { "edge": Object(_) as given, .. } => given
    { "body": Object(_) as given, .. } => given
    _ => raise Unfit("Pick a body, a face or an edge.")
  }
  let (b, _) = body_of(s, Some(picked))
  let body = body_before(s, k, b)
  guard body.shape.brep is Some(brep) else {
    raise Unfit("That body has no faces here.")
  }
  let source = (kind, at) => {
    let source = { "type": Json::string(kind), "body": Json::string(body.name) }
    if at is Some(at) {
      source["at"] = point(at)
    }
    Json::object(source)
  }
  let index = (what : String) => {
    guard picked is Object(of) && of.get(what) is Some(Number(n, ..)) else {
      raise Unfit("Pick a body, a face or an edge.")
    }
    n.to_int()
  }
  if asked.get("edge") is Some(Object(_)) {
    let e = index("edge")
    guard brep.edges.get(e) is Some(edge) &&
      body.edge_names().get(e) is Some(name) &&
      name.contains("|") else {
      raise Unfit("That edge has no name to find it again by.")
    }
    let spots = cut_or_why(body.cut_edge(k.plane, e))
    guard !spots.is_empty() else {
      raise Unfit("That edge doesn't go through this sketch.")
    }
    let points = edge_points(brep, edge)
    let last = points.length() - 1
    let middle = if last == 1 {
      (points[0] + points[1]).scale(0.5)
    } else {
      points[last / 2]
    }
    @sketchedit.project(
      k.sketch,
      {
        "kind": "intersect",
        "source": source("edge", Some(middle)),
        "edge_name": Json::string(name),
      },
      spots.map(p => @sketchedit.Trace::Spot(p)),
      [],
    )
    |> ignore
    return
  }
  let face = if asked.get("face") is Some(Object(_)) {
    Some(index("face"))
  } else {
    None
  }
  let pieces = cut_or_why(
    match face {
      Some(face) => body.cut_outline(k.plane, face~)
      None => body.cut_outline(k.plane)
    },
  )
  let names = pieces.map(p => {
    match body.shape.faces.get(p.0) {
      Some({ name, .. }) => name
      None => ""
    }
  })
  guard !pieces.is_empty() else {
    raise Unfit(
      if face is None {
        "That body doesn't go through this sketch."
      } else {
        "That face doesn't go through this sketch."
      },
    )
  }
  let link : Map[String, Json] = { "kind": "intersect" }
  match face {
    Some(f) => {
      guard body.shape.faces.get(f) is Some({ name, .. }) &&
        name != "" &&
        picked is Object(of) &&
        vec(of.get("point")) is Some(at) else {
        raise Unfit("That face has no name to find it again by.")
      }
      link["source"] = source("face", Some(at))
      link["face_name"] = Json::string(name)
    }
    None => link["source"] = source("body", None)
  }
  @sketchedit.project(k.sketch, link, pieces.map(p => cut_trace(p.1)), names)
  |> ignore
}
