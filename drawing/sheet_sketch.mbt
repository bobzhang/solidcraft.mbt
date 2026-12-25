// Sketches on a sheet or on a view, as lines on paper: crates/doc/src/drawing/sketch.rs and
// crates/engine/src/drawing_scene/sketch.rs.

///|
/// A sketch a drawing holds. A sheet's is in millimetres of paper from the sheet's lower left corner;
/// a view's is in millimetres of the model on the view's plane, and moves and scales with it.
priv struct SheetSketch {
  id : UInt64
  sheet : UInt64
  view : UInt64?
  drawn : @sketch.Sketch
}

///|
/// The sketches of the drawing, by id.
fn Drawing::sheet_sketches(
  self : Drawing,
) -> Array[SheetSketch] raise DrawingError {
  guard self.record.get("sketches") is Some(items) else { return [] }
  let out = as_list(items, "the sheet sketches").map(item => {
    self.read_sketch(item)
  })
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
fn sketch_bad(why : String) -> DrawingError {
  Invalid("sheet sketch: \{why}")
}

///|
fn Drawing::read_sketch(
  self : Drawing,
  item : Json,
) -> SheetSketch raise DrawingError {
  let fields = fields_of(item, "a sheet sketch", [
    "id", "owner", "name", "sketch", "format",
  ])
  let (kind, owner) = variant_of(needed(fields, "owner"), "a sketch's owner")
  let owner = as_id(owner)
  let (sheet, view) = match kind {
    "sheet" => (owner, None)
    "view" =>
      match self.view(owner) {
        Some(view) => (view.sheet, Some(owner))
        None => raise sketch_bad("its view doesn't exist")
      }
    _ => damaged("a sketch's owner is `\{kind}`")
  }
  let drawn = @sketch.Sketch::from_json(needed(fields, "sketch")) catch {
    e => raise sketch_bad(sketch_said(e))
  }
  let one = { id: as_id(needed(fields, "id")), sheet, view, drawn, }
  one.check()
  one
}

///|
fn sketch_said(e : Error) -> String {
  match e {
    @sketch.Invalid(why) => why
    @sketch.Unknown(what) => "unknown \{what}"
    @sketch.WrongKind(what, wanted) => "\{what} is not \{wanted}"
    @sketch.Duplicate(what) => "\{what} is there twice"
    @sketch.TooLarge => "the sketch is too large"
    _ => "it can't be read"
  }
}

///|
/// What a sheet's sketch can't hold.
fn SheetSketch::check(self : SheetSketch) -> Unit raise DrawingError {
  let sk = self.drawn
  if !sk.links.is_empty() ||
    !sk.patterns.is_empty() ||
    !sk.offsets.is_empty() ||
    !sk.freeform_offsets.is_empty() ||
    !sk.freeform_chain_offsets.is_empty() ||
    !sk.wires.is_empty() ||
    sk.points.any(p => p.link is Some(_)) ||
    sk.curves.any(c => c.link is Some(_)) {
    raise Invalid(
      "not supported yet: sheet sketch links, patterns, offsets or 3D wires",
    )
  }
  if !sk.equations.is_empty() {
    raise Invalid("not supported yet: sheet sketch equations")
  }
  guard sk.points.get(0) is Some(origin) &&
    origin.id == "origin" &&
    origin.fixed &&
    origin.pos == vec2(0.0, 0.0) else {
    raise Invalid("sheet sketch point zero must be its fixed local origin")
  }
  for c in sk.curves {
    if c.centerline && !(c.kind is Line(..) && !c.construction && !c.infinite) {
      raise Invalid(
        "a sheet sketch centerline must be a finite, non-construction line",
      )
    }
    if c.infinite && !(c.kind is Line(..) && c.construction) {
      raise Invalid(
        "only a construction line can be infinite in a sheet sketch",
      )
    }
  }
}

///|
/// The sketch with the design's parameters as they are, solved. `values` are asked for only where
/// one of its expressions names a parameter.
fn SheetSketch::solved(
  self : SheetSketch,
  sources : Int32,
  values : () -> Map[String, @expr.Value] raise DrawingError,
) -> @sketch.Sketch raise DrawingError {
  let sk = self.drawn.copy()
  let names = []
  let read = (text : String?) => {
    if text is Some(text) {
      names.append(@expr.references(text))
    }
  }
  for p in sk.points {
    if p.exprs is Some(at) {
      read(at.x)
      read(at.y)
    }
  }
  for c in sk.constraints {
    read(c.param)
  }
  let known : Map[String, @expr.Value] = if names.is_empty() {
    Map([])
  } else {
    if sources != 1 {
      raise Invalid(
        "sheet sketch parameters need the drawing's declared design source",
      )
    }
    let known = values()
    for name in names {
      if !known.contains(name) {
        raise Invalid("sheet sketch: unknown source parameter `\{name}`")
      }
    }
    known.copy()
  }
  let kinds : Map[String, Bool] = Map([])
  for c in sk.constraints {
    guard c.param is Some(text) else { continue }
    let angle = c.kind.is_angle()
    if kinds.get(text) is Some(before) && before != angle {
      raise Invalid("one sheet expression cannot drive both lengths and angles")
    }
    kinds[text] = angle
    if known.contains(text) {
      continue
    }
    let kind : @expr.Kind = if angle { Angle } else { Length }
    let value = @expr.eval_with(text, name => {
      match known.get(name) {
        Some(value) => value
        None => raise @expr.ExprError("unknown parameter `\{name}`")
      }
    }).to_kind(kind) catch {
      e => raise Invalid(e.message())
    }
    known[text] = @expr.Value::of_kind(kind, value)
  }
  let report = try {
    sk.apply_values(known)
    sk.solve_after_value_edit(self.drawn.driving_values())
  } catch {
    e => raise sketch_bad(sketch_said(e))
  }
  if !report.keeps_orientation() {
    raise Invalid(
      report.failure(names => "sheet sketch edit would conflict with \{names}"),
    )
  }
  sk
}

///|
/// A solved sketch's lines, a construction line left out, in the sketch's own coordinates. A
/// centreline is chained as a centre mark's is.
fn sketch_strokes(
  sk : @sketch.Sketch,
  group : LineGroup,
  iso : Bool,
) -> Array[Item] raise DrawingError {
  let out = []
  for i, c in sk.curves {
    if c.construction {
      continue
    }
    let bad = (why : String) => sketch_bad("curve `\{c.id}`: \{why}")
    if c.kind is Conic(rho~, ..) && 1.0 - rho < 1.0e-9 {
      raise bad("conic rho is too close to one for exact paper conversion")
    }
    let same_ends = c.kind.ends() is Some((a, b)) &&
      sk.points[a].pos == sk.points[b].pos
    let mut path = sk.exact_pieces(i)
    if path.is_empty() {
      raise bad("exact conversion did not retain every curve piece")
    }
    if c.kind is Arc(b~, ..) {
      let end = sk.points[b].pos
      if (path[path.length() - 1].end() - end).len() > 1.0e-9 {
        raise bad(
          "analytic arc does not retain its authored end within the paper endpoint tolerance",
        )
      }
    }
    if c.reversed {
      path = path.rev().map(seg => seg.reversed())
    }
    let closed = match c.kind {
      Line(..) => false
      Circle(..) | Ellipse(..) => true
      Spline(periodic~, ..) => periodic || same_ends
      _ => same_ends
    }
    let item = if c.centerline {
      centre_stroke(path[0], group, iso)
    } else {
      Item::Stroke(path~, closed~, width=group.wide(), pattern=None)
    }
    check_path(path, closed) catch {
      e => raise bad(e.message())
    }
    out.push(item)
  }
  out
}

///|
/// A view's sketch on paper round the view's middle.
fn through_view(
  items : Array[Item],
  frame : ViewFrame,
  rotation : Double,
) -> Array[Item] raise DrawingError {
  let map = frame.map
  guard Similarity2::new(
      map.scale,
      map.angle + rotation * (PI / 180.0),
      map.apply(vec2(0.0, 0.0)),
    )
    is Some(turned) else {
    raise Invalid("a view's turn is a finite number of degrees")
  }
  items.map(item => {
    guard item is Stroke(path~, closed~, width~, pattern~) else {
      raise Invalid(
        "not supported yet: a fill, text or picture in a view's sketch",
      )
    }
    let path = path.map(seg => seg.similar(turned))
    let pattern = match (pattern, path) {
      (Some(dashes), [Line(a~, b~)]) =>
        Some(centred_dashes(dashes.lengths, (b - a).len()))
      _ => pattern
    }
    Item::Stroke(path~, closed~, width~, pattern~)
  })
}
