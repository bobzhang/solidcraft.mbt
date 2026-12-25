// A flat face of a body written to a DXF file for the page. Ported from
// `crates/engine/src/cmd/face_dxf.rs`.

///|
/// The outline and the holes of the picked face, `{"face": {"body", "face", "point"}}`, in
/// millimetres as seen from outside the body, the design's origin at 0,0: `{"text", "curves",
/// "warning"}`, or `{"error"}`.
#export_name("face_file")
pub fn face_file(asked : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(asked) is Object(asked) else {
      raise Unfit("Pick a flat face.")
    }
    let (b, brep) = body_of(s, asked.get("face"))
    if b.sheet {
      raise Unfit(
        "Only a solid body's face can be exported: this is a surface body.",
      )
    }
    if b.not_final is Some(_) {
      raise Unfit(
        "This port has not worked out that body completely, so its outline may be wrong.",
      )
    }
    let (at, normal, _) = picked_face(s, asked)
    guard asked.get("face") is Some(Object({ "face": Number(index, ..), .. })) &&
      brep.faces.get(index.to_int()) is Some(face) &&
      @geom.plane_from_normal(normal.scale(dot(at, normal)), normal)
      is Some(plane) else {
      raise Unfit("Pick a flat face.")
    }
    let traces = []
    for e in outline_order(brep, face, plane) {
      guard trace_of(brep, brep.edges[e], plane) is Some(trace) else {
        raise Unfit("An edge of that face leaves no line.")
      }
      traces.push(trace)
    }
    if traces.is_empty() {
      raise Unfit("The face has no edges to export, so no file was written.")
    }
    let sketch = @sketch.Sketch::new()
    let link : Map[String, Json] = {
      "kind": "project",
      "source": {
        "type": "face",
        "body": Json::string(b.name),
        "at": point(at),
      },
    }
    @sketchedit.project(sketch, link, traces, []) |> ignore
    let made = @sketchfile.export_dxf(
      sketch,
      unit=Millimetre,
      layer="0",
      layers=Single,
      join=false,
      curves=Exact,
    )
    let out : Map[String, Json] = {
      "text": Json::string(made.text),
      "curves": Json::number(made.curves.to_double()),
    }
    if b.holes is Some(_) {
      out["warning"] = "The holes of the sheet's perforation are not in the file."
    } else if made.warning is Some(why) {
      out["warning"] = Json::string(why)
    }
    Json::object(out)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}
