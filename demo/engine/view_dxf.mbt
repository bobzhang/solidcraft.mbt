// The visible bodies as a DXF file of the view: see `@viewfile.view_file`.

///|
/// The visible bodies as they are seen, as a DXF of true size in millimetres: `{"x", "y": the
/// directions to the right and up on the screen, "target": what the view turns about, "zero":
/// "target" | "origin", which of them is at 0,0, "hidden": whether the lines behind are there,
/// dashed}`. The file is put in the memory and its length is `exported`; the answer is `{"lines",
/// "hidden_lines", "size": [width, height], "notes"}`, or `{"error"}`. The view is a parallel one, whatever
/// the page's is, and has no sketches and no section.
#export_name("view_dxf")
pub fn view_dxf(text : String) -> String {
  exported_size.val = 0
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("The page asked for nothing.")
    }
    let vector = (key : String) => {
      guard asked.get(key)
        is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) &&
        @values.vec3(x, y, z) is v &&
        v.is_finite() else {
        raise Unfit("`\{key}` must be three numbers")
      }
      v
    }
    let origin = match asked.get("zero") {
      Some(String("origin")) => @values.vec3(0.0, 0.0, 0.0)
      None | Some(Null) | Some(String("target")) =>
        if asked.contains("target") {
          vector("target")
        } else {
          @values.vec3(0.0, 0.0, 0.0)
        }
      _ => raise Unfit("`zero` must be `target` or `origin`")
    }
    let shown = s.shown.filter(b => b.visible)
    let made = @viewfile.view_file(
      s.model,
      shown.map(b => b.key),
      vector("x"),
      vector("y"),
      origin~,
      hidden=asked.get("hidden") is Some(True),
    )
    put(@utf8.encode(made.dxf))
    let notes : Array[Json] = []
    if !made.exact {
      notes.push(
        "Some lines are straight pieces near the true curve, for their faces are drawn from triangles.",
      )
    }
    for name in perforated(shown) {
      notes.push(
        Json::string("The holes of the perforation of \{name} are not in it."),
      )
    }
    {
      "lines": whole(made.seen + made.behind),
      "hidden_lines": whole(made.behind),
      "size": [Json::number(made.size.0), Json::number(made.size.1)],
      "notes": Json::array(notes),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}
