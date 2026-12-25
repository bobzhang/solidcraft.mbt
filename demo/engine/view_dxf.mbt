// `file.export_view_dxf` (crates/engine/src/cmd/view_dxf.rs), with the lines worked out of the
// exact edges as those of a drawing's view are.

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
    // The two directions are the page's, rounded: made square to one another again.
    let square = (v : @values.Vec3, x : @values.Vec3) => {
      @geom.Vec3Geom::normalized(v - x.scale(dot(v, x)))
    }
    guard @geom.Vec3Geom::normalized(vector("x")) is Some(x) &&
      square(vector("y"), x) is Some(y) &&
      square(y, x) is Some(y) else {
      raise Unfit("The view has no direction.")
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
    let seen : Set[String] = Set([])
    for b in s.shown {
      if b.visible {
        seen.insert(b.key)
      }
    }
    if seen.is_empty() {
      raise Unfit("No body is visible.")
    }
    let hidden = asked.get("hidden") is Some(True)
    let middle = @values.vec2(0.0, 0.0)
    let view = @drawing.view_lines(
      @drawing.Bodies::of(s.model).bodies.filter(b => seen.contains(b.name)),
      @drawing.ViewFrame::new(
        { origin, x, y, },
        @drawing.Scale::parse("1:1"),
        middle,
        middle,
      ),
      hidden~,
      tangent_edges=true,
    )
    let entities : Array[@dxf.Entity] = []
    let mut behind = 0
    let mut reach : @geom.Aabb2? = None
    // Those behind first, so that what is seen is drawn over them.
    for hides in [true, false] {
      for line in view.lines {
        for piece in line.pieces {
          if piece.hidden != hides {
            continue
          }
          if hides {
            behind += 1
          }
          for seg in piece.path {
            let box = @profile.Seg2Geom::bounds(seg)
            reach = Some(
              match reach {
                None => box
                Some(all) => all.union(box)
              },
            )
          }
          // A curve seen at a slant is a chain of short lines: one polyline.
          let style : @dxf.Style = if piece.path.length() > 1 &&
            piece.path.all(g => g is Line(..)) {
            Joined
          } else {
            Exact
          }
          for shape in @dxf.path_shapes(piece.path, closed=false, style) {
            entities.push({
              layer: if hides {
                "HIDDEN"
              } else {
                "VISIBLE"
              },
              shape,
              weight: None,
            })
          }
        }
      }
    }
    guard reach is Some(reach) && !entities.is_empty() else {
      raise Unfit("Nothing is seen in this view.")
    }
    let layers : Array[@dxf.Layer] = [
      { name: "VISIBLE", color: 7, linetype: Continuous, weight: None, },
    ]
    if behind > 0 {
      layers.push({ name: "HIDDEN", color: 8, linetype: Hidden, weight: None, })
    }
    put(@utf8.encode(@dxf.write(layers, entities, unit=Millimetre)))
    let notes : Array[Json] = []
    if view.provenance() != "hidden_lines" {
      notes.push(
        "Some lines are straight pieces near the true curve, for their faces are drawn from triangles.",
      )
    }
    for name in perforated(s.shown.filter(b => b.visible)) {
      notes.push(
        Json::string("The holes of the perforation of \{name} are not in it."),
      )
    }
    let size = reach.size()
    {
      "lines": whole(entities.length()),
      "hidden_lines": whole(behind),
      "size": [Json::number(size.x), Json::number(size.y)],
      "notes": Json::array(notes),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}
