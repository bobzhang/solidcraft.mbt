// Path flanges of a sheet in the timeline: `SheetPath` of `crates/doc/src/eval_more.rs`.

///|
fn Run::sheet_path_step(self : Run, f : Feature) -> Unit raise Failure {
  guard f.fields.get("edge") is Some(edge) &&
    points_in(Some([edge])) is Some([edge]) else {
    raise Invalid("damaged design: `edge` is not a point")
  }
  let (i, metal, at) = self.sheet_edges(
    f,
    [edge],
    cuts=false,
    flat="refold the sheet before adding flanges",
  )
  f.only("a path flange", ["edge", "sketch", "curves", "radius", "body"])
  guard at.get(0) is Some(at) else {
    raise Invalid("pick a free edge of the sheet")
  }
  guard whole(f.fields.get("sketch")) is Some(sketch) else {
    raise Invalid("damaged design: a path flange has no sketch")
  }
  let ss = self.sketch_for(f, sketch)
  let most = @sheetmetal.MAX_PATH_LINES
  let curves = list_in(f.fields, "curves").map(c => {
    guard c is String(id) else {
      raise Failure::Invalid("damaged design: `curves` is not a list of names")
    }
    id
  })
  if curves.is_empty() || curves.length() > most {
    raise Invalid("a path flange's path must have 1…\{most} lines")
  }
  for id in curves {
    guard ss.sketch.curve_index(id) is Some(c) else {
      raise Unknown("curve `\{id}`")
    }
    if !drawn_pieces(ss.sketch, c).all(s => s is Line(..)) {
      raise Invalid(
        "not supported yet: arcs in a path flange's path (use lines; the bends are made for you)",
      )
    }
  }
  let order = chain_order(ss, curves)
  let segs = contour_profile(ss, order).0
  let path = []
  if segs.get(0) is Some(first) {
    path.push(ss.plane.to_world(first.start()))
  }
  for s in segs {
    path.push(ss.plane.to_world(s.end()))
  }
  // The path's lines, in its order.
  let lines = []
  for id in order {
    if ss.sketch.curve_index(id) is Some(c) {
      for _ in drawn_pieces(ss.sketch, c) {
        lines.push(id)
      }
    }
  }
  let radius = self
    .length_if(f, "radius")
    .unwrap_or(self.rule_at(metal).bend_radius)
  self.change_sheet(
    f,
    i,
    metal,
    "\{vec_key(at)}|\{points_key(path)}|\{lines.join(",")}|\{bits(radius)}",
    () => metal.sheet.path_flange(at, path, lines, radius, feature="F\{f.id}"),
  )
}
