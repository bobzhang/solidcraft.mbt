// A Form that follows the curves it was made from: its cage is made anew from the sketch or the edges
// as they are now. Ported from `form_tool` of `crates/doc/src/eval.rs` and `PipeSource` of
// `crates/doc/src/forms/pipe.rs`.

///|
/// The definition with the cage its curves make now, and what tells that cage from another. A Form
/// that follows no curves is as it was saved.
fn Run::followed_form(
  self : Run,
  f : Feature,
  definition : @forms.Definition,
) -> (@forms.Definition, String) raise Failure {
  guard definition.pipe is Some(pipe) && pipe.follow_path else {
    return (definition, "")
  }
  let cage = match pipe.source {
    Sketch(sketch~, curves~) => {
      let ss = self.sketch_for(f, sketch, live=true)
      let source : @formpaths.Source = {
        sketch: ss.sketch,
        plane: ss.plane,
        id: sketch,
        curves,
      }
      source.cage(pipe) catch {
        e => raise form_failure(e)
      }
    }
    Edges(body~, edges~) => {
      let edges = self.form_edges(f, body, edges, pipe.extrude is Some(_))
      let source : @formpaths.BodySource = { body, edges, }
      source.cage(pipe) catch {
        e => raise form_failure(e)
      }
    }
  }
  let key = cage.points.map(vec_key).join(",")
  ({ ..definition, cage, }, key)
}

///|
/// The edges a Form is made from, as the Form's component sees them.
fn Run::form_edges(
  self : Run,
  f : Feature,
  name : String,
  edges : Array[@forms.NamedEdge],
  profile : Bool,
) -> Array[@formpaths.BodyEdge] raise Failure {
  let (missing, twice) = if profile {
    (
      "the body of the profile's edges is missing", "two of the profile's edges resolve to the same edge of the body",
    )
  } else {
    (
      "the pipe source body is missing", "pipe path references resolve to the same edge",
    )
  }
  guard self.find(name) is Some(i) else { raise Failure::Invalid(missing) }
  let body = self.bodies[i]
  if !body.not_final.is_empty() || body.name_note is Some(_) {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  guard body.shape.brep is Some(brep) &&
    EdgeTable::of(body.shape, makers=self.makers()) is Some(table) else {
    raise NotCovered("a Form along the edges of a mesh")
  }
  let by = self.seen_from(f, body)
  let brep = if by.is_identity() { brep } else { moved_brep(brep, by) }
  let used = Set([])
  let out : Array[@formpaths.BodyEdge] = []
  for edge in edges {
    let hit = match table.locate(edge.name, into_body(by, edge.pick)) {
      One(hit) => hit
      Pieces(_) =>
        raise Failure::Invalid(
          "the edge `\{elided(edge.name)}` of a Form is in several pieces now",
        )
      Unsure =>
        raise NotCovered("finding the edge `\{elided(edge.name)}` again")
      Gone => raise reselect(f, edge.name)
    }
    if !hit.verified && !hit.on_point {
      self.notes.push(
        "edge `\{elided(edge.name)}` was found by geometry, not exact history; check it",
      )
    }
    if !used.insert_and_check(hit.edge) {
      raise Failure::Invalid(twice)
    }
    let e = brep.edges[hit.edge]
    out.push({
      name: edge.name,
      pick: edge.pick,
      curve: e.parameters(),
      interval: e.interval,
    })
  }
  out
}
