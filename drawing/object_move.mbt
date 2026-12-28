// Ported from crates/engine/src/cmd/drawing_object.rs (drawing.object.move), and `DimensionDrag`,
// `dragged_with`, `linear_dragged` and `across_dragged` of drawing_dimension.rs and
// drawing_dimension_paper.rs: things on the sheets moved by one way on paper, all at once.

///|
/// The most a call moves.
const MOST_MOVED : Int32 = 10_000

///|
/// The furthest a call moves anything, in millimetres of paper either way.
const FURTHEST_MM : Double = 100_000.0

///|
/// A drawing after things on it were moved.
pub struct MovedObjects {
  drawing : Drawing
  /// What moved, and the views that followed one lined up with them.
  moved : Array[UInt64]
  /// What stayed where it was, each with why.
  stayed : Array[(UInt64, String)]
}

///|
/// Where a drag holds a dimension on its view: by the middle of its text, or by a line.
priv enum Grip {
  ByText(Vec2, Vec2)
  ByLine(Vec2)
}

///|
/// What a drag holds of a dimension as it is laid out: the first line of a chain or a baseline set,
/// the end of an ordinate set's leaders, or the text, with its half size.
fn Laid::grip(self : Laid, kind : Measures) -> Grip raise DrawingError {
  match kind {
    Chain(_, _) | Baseline(_, _, _) =>
      match self.measured {
        [[p, ..], ..] => ByLine(p)
        _ => raise Invalid("its line has no place on the sheet to move")
      }
    Ordinate(_, _, _) =>
      match self.extensions {
        [[.., p], ..] => ByLine(p)
        _ => raise Invalid("its line has no place on the sheet to move")
      }
    _ =>
      match self.boxes {
        [(a, b, c, d), ..] =>
          ByText(
            (a + b + c + d).scale(0.25),
            vec2(a.dist(b) * 0.5, b.dist(c) * 0.5),
          )
        _ => raise Invalid("its text has no box on the sheet to move")
      }
  }
}

///|
/// The offset of a line from `a` to `b` whose text, `half` its size, is to have its middle at `p`:
/// as far across as that is, less the text's lift above the line.
fn text_offset(
  a : Vec2,
  b : Vec2,
  coords : LineCoords,
  above : Bool,
  half : Vec2,
  p : Vec2,
) -> Double {
  let frame : @dims.DimFrame = Linear(p0=a, p1=b, dir=coords.unit)
  let sizes : @dims.DimSizes = {
    arrow: ARROW_MM,
    gap: GAP_MM,
    overshoot: 2.0,
    offset: 10.0,
    above,
  }
  let layout = @dims.dim_layout_sized(
    frame,
    At(vec2(0.0, 0.0)),
    sizes,
    half,
    (None, None),
  )
  let lift = layout.text - (a + b).scale(0.5)
  @dims.encode_text(frame, p - lift).y
}

///|
/// The offset that puts the middle of a dimension's text at `p`, on its view's own axes. Its text's
/// place is then `p`.
fn Measures::dragged(
  self : Measures,
  on : Array[Vec2],
  offset : Double,
  above : Bool,
  half : Vec2,
  p : Vec2,
) -> Double raise DrawingError {
  let none = "what it measures has no place to draw on its view"
  match (self, on) {
    (
      Linear(_, _, way, ..)
      | Length(_, way, ..)
      | FlatDistance(_, _, _, way)
      | FlatLength(_, _, way),
      [a, b],
    ) => {
      guard LineCoords::forward(way, b - a) is Some(coords) else {
        raise Invalid(none)
      }
      text_offset(a, b, coords, above, half, p)
    }
    (Cylinder(_) | Outlines(_, _, _) | Faces(_, _, _), [_, _, _, _]) => {
      let way = match self {
        Outlines(_, _, way) | Faces(_, _, way) => way
        _ => Aligned
      }
      for side in [1.0, -1.0] {
        guard across_ends(on, way, side) is Some((a, b, coords)) else {
          raise Invalid(none)
        }
        let offset = text_offset(a, b, coords, above, half, p)
        if (offset < 0.0) == (side < 0.0) {
          return offset
        }
      }
      raise Invalid(
        "the dimension line cannot be placed between the measured ends. Place it past an end.",
      )
    }
    (Angle(_, _, ..) | Cone(_), [a0, a1, b0, b1]) => {
      guard crossing_of(a0, a1, b0, b1) is Some(vertex) else {
        raise Invalid(none)
      }
      let far = p.dist(vertex)
      // The offset keeps its sign.
      if offset < 0.0 || 1.0 / offset < 0.0 {
        -far
      } else {
        far
      }
    }
    (
      Radial(_, ..)
      | FlatRadial(_, _, ..)
      | Sphere(_)
      | Torus(_),
      [centre, start, _, _],
    ) => p.dist(centre) - centre.dist(start)
    _ => raise Invalid(none)
  }
}

///|
/// The drawing with dimension `id` dragged by `by` on paper from where it is drawn: by its text, or a
/// chain or a set by its line. Refused where it can't go, such as a set's line inside what it
/// measures.
pub fn Drawing::drag_dimension(
  self : Drawing,
  id : UInt64,
  by : Vec2,
  bodies : Bodies,
  lettering : Lettering,
) -> Drawing raise DrawingError {
  let d = self.stored_dimension(id)
  let view = self.resolve(d.view)
  let bodies = self.source_bodies(view, () => Ok(bodies))
  let items = if d.kind is Ordinate(_, _, _) {
    bodies.picture(view).items
  } else {
    []
  }
  let grip = self
    .dimension_items(d, view, bodies, items, [], lettering, [])
    .grip(d.kind)
  match grip {
    ByLine(p) =>
      self.move_dimension(id, p + by + self.view_centre(d.view), bodies)
    ByText(middle, half) => {
      let found = bodies.measured(d, view)
      let frame = bodies.view_frame(view, vec2(0.0, 0.0))
      guard view.anchors(frame, found) is Some(on) else {
        raise Invalid("what it measures has no place to draw on its view")
      }
      let (sin, cos) = turn_sin_cos(view.rotation)
      let turn : Turn = { sin, cos, }
      let on = on.map(p => turn.back(p))
      let p = turn.back(middle + by)
      let offset = d.kind.dragged(on, d.offset, !self.is_asme(), half, p)
      require(is_paper_coordinate(offset), "a dimension's offset is on paper")
      self.changed_dimension(id, record => {
        record["offset_mm"] = number(offset)
        record["text"] = { "at": [number(p.x), number(p.y)] }
      })
    }
  }
}

///|
fn shift_pair(json : Json, by : Vec2) -> Json raise DrawingError {
  let at = as_numbers(json, 2, "a place on the sheet")
  [number(at[0] + by.x), number(at[1] + by.y)]
}

///|
/// The view a record on a sheet is on; None for one on the sheet itself.
fn view_under(fields : Map[String, Json]) -> UInt64? raise DrawingError {
  match fields.get("view") {
    Some(view) => Some(as_id(view))
    None =>
      match read_note_place(needed(fields, "anchor")) {
        Sheet(_) => None
        View(view) => Some(view)
      }
  }
}

///|
/// Things on the drawing's sheets, and the labels of the views in `labels`, moved by `by` on paper,
/// all at once: views, dimensions, notes, balloons, frames, datums, tables, revision tags, placed
/// symbols and images. What sits on a view asked for goes with it, once; the views lined up with it
/// follow. What can't move stays and is told with why. `picture` is the sheet as it is shown: a label
/// that was never moved is moved from where it stands there.
pub fn Drawing::move_objects(
  self : Drawing,
  objects : Array[UInt64],
  by : Vec2,
  bodies : Bodies,
  lettering : Lettering,
  labels~ : Array[UInt64] = [],
  picture? : SheetPicture,
) -> MovedObjects raise DrawingError {
  require(
    finite(by.x) &&
    finite(by.y) &&
    by.x.abs() <= FURTHEST_MM &&
    by.y.abs() <= FURTHEST_MM,
    "a move is a finite way on paper, at most 100000 mm either way",
  )
  require(
    objects.length() + labels.length() <= MOST_MOVED,
    "at most 10000 things a call",
  )
  let moved = []
  let stayed = []
  let went = (id : UInt64) => if !moved.contains(id) { moved.push(id) }
  // Views first: the views lined up with one follow it.
  let centres = (d : Drawing) => {
    let found : Map[UInt64, Vec2] = Map([])
    for view in d.views {
      found[view.id] = d.view_centre(view.id) catch { _ => continue }
    }
    found
  }
  let before = centres(self)
  let listed = objects.filter(id => self.view(id) is Some(_))
  listed.sort()
  listed.dedup()
  let mut d = self
  let followed : Map[UInt64, Unit] = Map([])
  for id in listed {
    if followed.contains(id) {
      continue
    }
    let from = centres(d)
    d = d.move_view(id, d.view_centre(id) + by)
    followed[id] = ()
    went(id)
    for view, at in centres(d) {
      if from.get(view) is Some(old) && old != at {
        followed[view] = ()
        went(view)
      }
    }
  }
  let after = centres(d)
  // How far a thing on a view still has to go: nothing with a view asked for, and the rest of the way
  // on one that only followed.
  let rest = (view : UInt64?) => {
    match view {
      None => Some(by)
      Some(view) if listed.contains(view) => None
      Some(view) =>
        match (before.get(view), after.get(view)) {
          (Some(a), Some(b)) => Some(by - (b - a))
          _ => Some(by)
        }
    }
  }
  let wanted : Map[UInt64, Unit] = Map([])
  for id in objects {
    if self.view(id) is None {
      wanted[id] = ()
    }
  }
  let known : Map[UInt64, Unit] = Map([])
  let lists : Array[(String, Json)] = []
  for
    key in [
      "notes", "balloons", "feature_frames", "datum_features", "placed_symbols",
    ] {
    let records = d.stored(key)
    let mut any = false
    for i, record in records {
      guard record is Object(fields) &&
        stored_id(record) is Some(id) &&
        wanted.contains(id) else {
        continue
      }
      known[id] = ()
      if key == "notes" && fields.get("format") is Some(True) {
        stayed.push(
          (
            id, "it is part of its sheet's format: apply another template to change it",
          ),
        )
        continue
      }
      went(id)
      if rest(view_under(fields)) is Some(way) {
        let fields = fields.copy()
        fields["at"] = shift_pair(needed(fields, "at"), way)
        records[i] = Json::object(fields)
        any = true
      }
    }
    if any {
      lists.push((key, Json::array(records)))
    }
  }
  let tables = d.stored("tables")
  let mut any = false
  for i, record in tables {
    guard record is Object(fields) &&
      stored_id(record) is Some(id) &&
      wanted.contains(id) else {
      continue
    }
    known[id] = ()
    let fields = fields.copy()
    fields["place"] = match
      variant_of(needed(fields, "place"), "a table's place") {
      ("at", at) => { "at": shift_pair(at, by) }
      ("anchor", Object(inner)) => {
        let inner = inner.copy()
        inner["offset_mm"] = shift_pair(needed(inner, "offset_mm"), by)
        { "anchor": Json::object(inner) }
      }
      _ => damaged("unknown place of a table")
    }
    tables[i] = Json::object(fields)
    any = true
    went(id)
  }
  if any {
    lists.push(("tables", Json::array(tables)))
  }
  let images = d.stored("sheet_images")
  let mut any = false
  for i, record in images {
    guard record is Object(fields) &&
      stored_id(record) is Some(id) &&
      wanted.contains(id) else {
      continue
    }
    known[id] = ()
    let fields = fields.copy()
    let r = as_numbers(needed(fields, "rect_mm"), 4, "an image's rectangle")
    fields["rect_mm"] = [
      number(r[0] + by.x),
      number(r[1] + by.y),
      number(r[2] + by.x),
      number(r[3] + by.y),
    ]
    images[i] = Json::object(fields)
    any = true
    went(id)
  }
  if any {
    lists.push(("sheet_images", Json::array(images)))
  }
  if !lists.is_empty() {
    d = d.with_fields(lists)
  }
  if d.record.contains("revisions") {
    let tagged = []
    let next = d.changed_revisions((_, tags) => {
      for i, tag in tags {
        guard tag is Object(fields) &&
          stored_id(tag) is Some(id) &&
          wanted.contains(id) else {
          continue
        }
        let fields = fields.copy()
        fields["at"] = shift_pair(needed(fields, "at"), by)
        tags[i] = Json::object(fields)
        tagged.push(id)
      }
    })
    if !tagged.is_empty() {
      d = next
      for id in tagged {
        known[id] = ()
        went(id)
      }
    }
  }
  for
    one in [
      (
        ["centre_marks", "centre_lines", "centre_circles"],
        "it sits on what it marks: it moves with its view",
      ),
      (
        ["sketches", "fills"],
        "a sheet sketch or fill moves by editing its sketch",
      ),
    ] {
    for key in one.0 {
      for record in d.stored(key) {
        if stored_id(record) is Some(id) && wanted.contains(id) {
          known[id] = ()
          stayed.push((id, one.1))
        }
      }
    }
  }
  for record in self.stored("dimensions") {
    guard record is Object(fields) &&
      stored_id(record) is Some(id) &&
      wanted.contains(id) else {
      continue
    }
    known[id] = ()
    if rest(view_under(fields)) is Some(way) {
      d = d.drag_dimension(id, way, bodies, lettering) catch {
        e => {
          stayed.push((id, e.message()))
          continue
        }
      }
    }
    went(id)
  }
  for id in objects {
    if self.view(id) is None && !known.contains(id) {
      raise Invalid(
        "the drawing has nothing \{encode_id(id)} on its sheets to move",
      )
    }
  }
  for id in labels {
    guard self.view(id) is Some({ label: Some(label), .. }) else {
      raise Invalid("the drawing has no view \{encode_id(id)} with a label")
    }
    guard rest(Some(id)) is Some(way) else { continue }
    let from = match label.offset {
      Some(at) => at
      None =>
        match (picture.bind(p => p.labels.get(id)), before.get(id)) {
          (Some(box), Some(centre)) => box.center() - centre
          _ => {
            stayed.push((id, "its label isn't on the sheet"))
            continue
          }
        }
    }
    let to = from + way
    d = d.with_fields([
      (
        "views",
        d.changed_view(id, fields => {
          if fields.get("label") is Some(Object(label)) {
            let label = label.copy()
            label["offset"] = [number(to.x), number(to.y)]
            fields["label"] = Json::object(label)
          }
        }),
      ),
    ])
    went(id)
  }
  { drawing: d, moved, stayed, }
}
