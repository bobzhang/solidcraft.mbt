// Ported from the `inspect` of crates/engine/src/cmd/drawing_dimension.rs, drawing_balloon.rs,
// drawing_note.rs, drawing_table.rs, drawing_centre_mark.rs, drawing_centre_line.rs,
// drawing_centre_circle.rs, drawing_gdt.rs and drawing_fill.rs: one thing of a drawing as the model
// has it now. The answers have the names of the original's; what they give besides, such as the
// model's edges that a lost reference may have meant, isn't here.

///|
/// The records that can be asked after, by their list.
let inspected : ReadOnlyArray[(String, ObjectKind)] = [
  ("dimensions", Dimension),
  ("balloons", Balloon),
  ("notes", Note),
  ("tables", PartsList),
  ("centre_marks", CentreMark),
  ("centre_lines", CentreLine),
  ("centre_circles", CentreLine),
  ("feature_frames", FeatureFrame),
  ("datum_features", DatumFeature),
  ("fills", Fill),
  ("patterns", Fill),
]

///|
fn space_json(p : Vec3) -> Json {
  [number(p.x), number(p.y), number(p.z)]
}

///|
fn paper_json(p : Vec2) -> Json {
  [number(p.x), number(p.y)]
}

///|
fn box_json(b : Aabb2) -> Json {
  [number(b.min.x), number(b.min.y), number(b.max.x), number(b.max.y)]
}

///|
/// What a dimension's text says, a tolerance's two lines one after the other.
fn Shown::said(self : Shown) -> String {
  match self {
    Plain(text) => text
    Stacked(before, upper, lower, after, ..) =>
      if before.is_empty() {
        "\{upper}/\{lower}\{after}"
      } else {
        "\{before} \{upper}/\{lower}\{after}"
      }
  }
}

///|
/// Dimension, balloon, note, table, centre mark, line or circle, frame, datum, fill or pattern `id`
/// as the model has it now, under the names of SolidCraft's `drawing.….inspect`. `picture` is its
/// sheet as it is shown.
///
/// Its `status` is `ok`, or `overridden`, `ambiguous`, `suppressed`, `lost`, `failed` or
/// `unmeasurable` with `why`, or `not_covered_here` where this port can't tell. `to_check` says what
/// needs a look though it is `ok`.
pub fn Drawing::inspect(
  self : Drawing,
  id : UInt64,
  picture : SheetPicture,
  model : @build.Model,
  bodies : () -> Result[Bodies, DrawingError],
  subject : () -> Result[Subject, DrawingError],
) -> Json raise DrawingError {
  for one in inspected {
    let (list, kind) = one
    guard self
      .stored(list)
      .iter()
      .find_first(json => stored_id(json) == Some(id))
      is Some(record) else {
      continue
    }
    let steps = Steps::of(model)
    let mut status = "ok"
    let out : Map[String, Json] = Map([])
    let stands = (why : DrawingError) => {
      let (kind, text) = steps.stands(why, record)
      status = kind.name()
      out["why"] = Json::string(text)
    }
    // What the sheet found out about it.
    if [..picture.unshown, ..picture.loose].iter().find_first(u => u.id == id)
      is Some(one) {
      stands(one.why)
    }
    let view = match record {
      Object({ "view": view, .. }) => Some(as_id(view))
      _ => None
    }
    if view is Some(view) {
      out["view"] = id_json(view)
    }
    out["record"] = record
    let name = match list {
      "dimensions" => {
        self.tell_dimension(record, picture, bodies, out, stands, text => {
          status = text
        })
        "dimension"
      }
      "balloons" => {
        self.tell_balloon(record, bodies, subject, out)
        "balloon"
      }
      "notes" => {
        if picture.notes.iter().find_first(n => n.id == id) is Some(note) {
          out["text"] = Json::string(note.text)
          out["box_mm"] = box_json(note.box)
          let sheet = match note.view {
            Some(view) => self.view(view).map(v => v.sheet)
            None =>
              match Note::read(record).on {
                Sheet(sheet) => Some(sheet)
                View(_) => None
              }
          }
          if note.text_box is Some(text_box) &&
            sheet is Some(sheet) &&
            self.sheet(sheet) is Some(sheet) &&
            Note::read(record).off_paper(text_box, sheet.paper.size_mm())
            is Some(why) {
            out["warnings"] = Json::array([Json::string(why)])
          }
        }
        let note = Note::read(record)
        out["align"] = match note.align.unwrap_or(Left) {
          Left => "left"
          Center => "center"
          Right => "right"
        }
        if note.on is View(view) && note.ends.length() > note.branches {
          let end = note.ends[0]
          let point = Some(
            {
              let own = self.source_bodies(self.resolve(view), bodies)
              if note.hardware is Some(hole) {
                ignore(own.hardware_now(hole))
              }
              own.note_end(end)
            },
          ) catch {
            _ => None
          }
          if point is Some(p) {
            out["point"] = space_json(p)
          }
        }
        "note"
      }
      "tables" => {
        self.tell_table(id, record, picture, subject, out)
        "table"
      }
      "centre_marks" | "centre_lines" | "centre_circles" => {
        guard view is Some(view) else { damaged("a mark without its view") }
        if self.tell_centre(list, record, view, bodies, out) is Some(why) {
          stands(why)
        }
        match list {
          "centre_marks" => "mark"
          "centre_lines" => "line"
          _ => "circle"
        }
      }
      "feature_frames" | "datum_features" => {
        let needs = self
          .gdt_findings()
          .filter(f => f.0 == id)
          .map(f => Json::string(f.1))
        if !needs.is_empty() {
          out["attention"] = Json::array(needs)
        }
        if kind is DatumFeature {
          let letters = DatumFeature::read(record).letters
          out["letters"] = Json::string(letters)
          let naming = self
            .feature_frames()
            .filter(f => f.frame.datums.iter().any(d => d.0 == letters))
            .map(f => id_json(f.id))
          if !naming.is_empty() {
            out["frames"] = Json::array(naming)
          }
          "datum"
        } else {
          // In millimetres, as it is saved; the sheet shows it in the drawing's unit.
          if self.feature_frames().iter().find_first(f => f.id == id)
            is Some(one) {
            out["text"] = Json::string(one.frame.text())
          }
          out["standard"] = if self.is_asme() { "asme" } else { "iso" }
          "frame"
        }
      }
      "fills" => {
        if record is Object({ "sketch": sketch, "boundary": b, "paint": p, .. }) {
          out["sketch"] = sketch
          out["boundary"] = b
          out["paint"] = p
        }
        if status == "ok" {
          status = "current"
        }
        "fill"
      }
      _ => {
        if record is Object({ "pattern": Object(pattern), .. }) {
          for key in ["name", "description", "families"] {
            if pattern.get(key) is Some(value) {
              out[key] = value
            }
          }
        }
        "pattern"
      }
    }
    out[name] = id_json(id)
    out["status"] = Json::string(status)
    return Json::object(out)
  }
  raise Invalid("the drawing has nothing \{encode_id(id)} to tell of")
}

///|
fn Drawing::tell_dimension(
  self : Drawing,
  record : Json,
  picture : SheetPicture,
  bodies : () -> Result[Bodies, DrawingError],
  out : Map[String, Json],
  stands : (DrawingError) -> Unit,
  put : (String) -> Unit,
) -> Unit raise DrawingError {
  let d = Dimension::read(record)
  let is_angle = d.kind.is_angle()
  let shown = (value : Double) => {
    number(if is_angle { value * (180.0 / PI) } else { value })
  }
  let usual = self.view_ends(d.view)
  out["first_end"] = d.ends.0.unwrap_or(usual).to_json()
  out["second_end"] = d.ends.1.unwrap_or(usual).to_json()
  let view = self.resolve(d.view)
  let (bodies, found) = try {
    let bodies = self.source_bodies(view, bodies)
    (bodies, bodies.measured(d, view))
  } catch {
    e => {
      stands(e)
      if d.last_good is Some(last) {
        out["last_good"] = shown(last)
      }
      return
    }
  }
  let style = self.number_style(d, bodies.unit)
  if d.override_text is Some(text) && !text_pieces(text).contains(None) {
    put("overridden")
  }
  if found.by_size || found.by_place {
    out["to_check"] = "what it measures was told from others by the value or the place saved with it"
  }
  out["value"] = shown(found.value)
  if bodies.short_edge(d, view.basis, found) is Some(why) {
    out["warnings"] = Json::array([Json::string(why)])
  }
  if d.kind is (Chain(_, _) | Baseline(_, _, _) | Ordinate(_, _, _)) {
    out["members"] = Json::array(
      found.members.map(value => {
        Json::object(
          Map([
            ("value", number(value)),
            ("text", Json::string(style.length(value))),
          ]),
        )
      }),
    )
  } else {
    let plain : Dimension = {
      ..d,
      override_text: None,
      tolerance: None,
      role: Normal,
    }
    out["measured_text"] = Json::string(
      plain.shown(found.value, style, sign?=found.sign).said(),
    )
    out["text"] = Json::string(
      d.shown(found.value, style, sign?=found.sign).said(),
    )
  }
  // As the sheet shows it.
  guard picture.dimensions.iter().find_first(one => one.id == d.id)
    is Some(shown) else {
    return
  }
  let lines = (lines : Array[Array[Vec2]]) => {
    Json::array(lines.map(line => Json::array(line.map(paper_json))))
  }
  out["layout"] = Json::object(
    Map([
      ("extension_lines", lines(shown.extensions)),
      ("dimension_lines", lines(shown.lines)),
      ("text_boxes", lines(shown.boxes)),
    ]),
  )
}

///|
fn Drawing::tell_balloon(
  self : Drawing,
  record : Json,
  bodies : () -> Result[Bodies, DrawingError],
  subject : () -> Result[Subject, DrawingError],
  out : Map[String, Json],
) -> Unit raise DrawingError {
  let b = Balloon::read(record)
  let point = Some(
    self
    .source_bodies(self.resolve(b.view), bodies)
    .note_end(Edge(b.edge, b.along)),
  ) catch {
    _ => None
  }
  if point is Some(p) {
    out["point"] = space_json(p)
  }
  match self.list_of(b) {
    Ok(list) => out["parts_list"] = id_json(list.id)
    Err(_) => {
      let lists = self.parts_lists()
      if !lists.is_empty() {
        out["choices"] = Json::array(lists.map(t => id_json(t.id)))
      }
    }
  }
  match self.balloon_row(b, subject) {
    Ok(item) => {
      out["item"] = Json::string(item)
      out["row_status"] = "ok"
    }
    Err((word, why)) => {
      out["row_status"] = Json::string(word)
      out["row_why"] = Json::string(why)
    }
  }
}

///|
fn Drawing::tell_table(
  self : Drawing,
  id : UInt64,
  record : Json,
  picture : SheetPicture,
  subject : () -> Result[Subject, DrawingError],
  out : Map[String, Json],
) -> Unit raise DrawingError {
  let table = SheetTable::read(record)
  out["sheet"] = id_json(table.sheet)
  guard picture.tables.iter().find_first(t => t.id == id) is Some(shown) else {
    return
  }
  out["outline_mm"] = box_json(shown.box)
  let read = self.rows_of(table, subject)
  out["listed"] = number(read.length().to_double())
  let overrides = []
  let warnings = []
  let warned = (row : String?, cell : ShownCell) => {
    guard cell.too_wide || cell.too_high else { return }
    let told : Map[String, Json] = Map([
      ("column", Json::string(cell.column)),
      ("warning", Json::string(if cell.too_wide { "width" } else { "height" })),
    ])
    if row is Some(row) {
      told["row"] = Json::string(row)
    }
    warnings.push(Json::object(told))
  }
  for cell in shown.heading {
    warned(None, cell)
  }
  let rows = shown.rows.map(row => {
    let told : Map[String, Json] = Map([
      ("key", Json::string(row.key)),
      ("rect_mm", box_json(row.box)),
    ])
    if read.iter().find_first(one => one.key == row.key) is Some(one) &&
      one.fields.get("ballooned") is Some(count) &&
      (Some(@string.parse_double(count)) catch { _ => None }) is Some(count) {
      told["balloons"] = number(count)
    }
    for cell in row.cells {
      if cell.replaced is Some(replaced) {
        overrides.push(
          Json::object(
            Map([
              ("row", Json::string(row.key)),
              ("column", Json::string(cell.column)),
              ("text", Json::string(cell.text)),
              ("replaced", Json::string(replaced)),
            ]),
          ),
        )
      }
      warned(Some(row.key), cell)
    }
    Json::object(told)
  })
  out["rows"] = Json::array(rows)
  if !overrides.is_empty() {
    out["overrides"] = Json::array(overrides)
  }
  if !warnings.is_empty() {
    out["warnings"] = Json::array(warnings)
  }
}

///|
/// What a centre mark, line or circle marks; or why it finds nothing.
fn Drawing::tell_centre(
  self : Drawing,
  list : String,
  record : Json,
  view : UInt64,
  bodies : () -> Result[Bodies, DrawingError],
  out : Map[String, Json],
) -> DrawingError? raise DrawingError {
  let centre = Centre::read(list, record)
  let view = self.resolve(view)
  try {
    let bodies = self.source_bodies({ ..view, cut: None, }, bodies)
    match centre.kind {
      Cross(edge, _) => {
        let (at, radii) = bodies.mark_circle(edge, view.drawn())
        out["centre"] = space_json(at)
        out["radius_mm"] = number(
          match bodies.edges(edge).circle(SAME_WAY) {
            Some([circle, ..]) => circle.radius
            _ => radii.0
          },
        )
      }
      Join(a, b, _) =>
        out["points"] = [
          space_json(bodies.point(a)),
          space_json(bodies.point(b)),
        ]
      Pitch(edges, _) => {
        let (at, radius, holes) = bodies.pitch(edges, view.basis)
        out["centre"] = space_json(at)
        out["radius_mm"] = number(radius)
        out["holes"] = Json::array(
          holes.map(hole => {
            Json::object(
              Map([
                ("centre", space_json(hole.0)),
                ("radius_mm", number(hole.1)),
              ]),
            )
          }),
        )
      }
    }
    None
  } catch {
    e => Some(e)
  }
}

///|
/// How much farther than a measured edge its body must reach for a word on it, in millimetres.
const EDGE_SHORT_MM : Double = 1.0e-3

///|
/// What to say when a length reads less than its body reaches the same way: its edge stops where a
/// corner is rounded or chamfered, so it isn't the body's width or height. None too where that reach
/// can't be told.
fn Bodies::short_edge(
  self : Bodies,
  d : Dimension,
  basis : Plane,
  found : Measured,
) -> String? {
  guard d.kind is Length(edge, way, ..) && !self.unfolded else { return None }
  let along = match way {
    Horizontal => Some(basis.x)
    Vertical => Some(basis.y)
    Along(v) => (basis.x.scale(v.x) + basis.y.scale(v.y)).normalized()
    Aligned =>
      if found.points is [a, b, ..] {
        let run = b - a
        (basis.x.scale(run.dot(basis.x)) + basis.y.scale(run.dot(basis.y))).normalized()
      } else {
        None
      }
  }
  guard along is Some(along) &&
    self.parts
    .iter()
    .find_first(p => p.name == edge.body && p.path == edge.path)
    is Some(part) &&
    part.along_own_axes(along) else {
    return None
  }
  let reach = Some(self.reach_of(self.on_all_faces(part), along)) catch {
    _ => None
  }
  guard reach is Some((from, to)) && to - from > found.value + EDGE_SHORT_MM else {
    return None
  }
  Some(
    "this edge reads \{fixed(found.value, 2)} mm but body `\{edge.body}` reaches \{fixed(to - from, 2)} mm the same way: the edge stops where a corner is rounded or chamfered. For the part's overall size add an overall dimension of the body",
  )
}

///|
/// Whether a direction runs along one of the axes a body was made on.
fn Part::along_own_axes(self : Part, along : Vec3) -> Bool {
  let own = self.vector_back(along)
  [own.x, own.y, own.z].iter().any(c => c.abs() >= 1.0 - 1.0e-9)
}
