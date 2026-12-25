// Sketches written to DXF and SVG files for the page, and such files put into the open sketch.

///|
/// The unit of a file by its name, "design" for the design's own.
fn file_unit(s : Session, name : String) -> @dxf.LengthUnit raise Unfit {
  match name {
    "mm" => Millimetre
    "in" | "inch" => Inch
    "ft" => Foot
    "cm" => Centimetre
    "m" => Metre
    "design" =>
      match s.units().to_lower() {
        "in" | "inch" => Inch
        "ft" => Foot
        "cm" => Centimetre
        "m" => Metre
        _ => Millimetre
      }
    _ =>
      raise Unfit(
        "unsupported unit `\{name}` (use \"design\", \"mm\", \"in\", \"cm\", \"m\", or \"ft\")",
      )
  }
}

///|
/// A sketch of the design, by the id of its feature, or the open one (""), as a file: `{"format": "dxf", "units",
/// "layer", "layers", "join", "curves"}` or `{"format": "svg", "units"}`. `{"text", "curves",
/// "warning"}`, or `{"error"}`.
#export_name("sketch_file")
pub fn sketch_file(id : String, asked : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let sketch = if id == "" {
      guard sketching.val is Some(k) else { raise Unfit("No sketch is open.") }
      k.sketch
    } else {
      guard s.model.design.sketches.search_by(k => k.id.to_string() == id)
        is Some(index) else {
        raise Unfit("That sketch is not in the design.")
      }
      sketch_now(s, index)
    }
    guard @json.parse(asked) is Object(asked) else {
      raise Unfit("The page asked for nothing.")
    }
    let named = (key : String, otherwise : String) => {
      match asked.get(key) {
        Some(String(text)) => text
        _ => otherwise
      }
    }
    let units = named("units", "mm").to_lower()
    let made = if named("format", "dxf") == "svg" {
      @sketchfile.export_svg(sketch, unit=units)
    } else {
      @sketchfile.export_dxf(
        sketch,
        unit=file_unit(s, units),
        layer=named("layer", "0"),
        layers=if named("layers", "single").to_lower() == "roles" {
          Roles
        } else {
          Single
        },
        join=asked.get("join") is Some(True),
        curves=match named("curves", "").to_lower() {
          "exact" => Exact
          "arcs" => Arcs
          "" | "lines" => Lines
          _ => raise Unfit("`curves` must be exact or arcs")
        },
      )
    }
    let out : Map[String, Json] = {
      "text": Json::string(made.text),
      "curves": Json::number(made.curves.to_double()),
    }
    if made.warning is Some(why) {
      out["warning"] = Json::string(why)
    }
    Json::object(out)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// The drawing that was opened last, to be inserted.
let opened : Ref[@sketchfile.Drawing?] = Ref(None)

///|
/// Whether a file is an SVG by its name, or else by how it begins.
fn is_svg(file : BytesView, name : String) -> Bool {
  let name = name.to_lower()
  if name.has_suffix(".svg") || name.has_suffix(".svgz") {
    return true
  }
  if name.has_suffix(".dxf") {
    return false
  }
  let start = file[:Int32::min(file.length(), 4096)]
  @utf8.decode_lossy(start).trim_start().has_prefix("<")
}

///|
/// Open a drawing: the first `length` bytes of the memory are a file called `name`, a DXF or an
/// SVG with `dpi` pixels in an inch. Its size in millimetres, how many things are in it, how much
/// it has to be simplified to fit a sketch (`null` when nothing helps), what is left out, and the
/// sheet of an SVG that has one: `{"min", "max", "edges", "simplify", "notes", "sheet"}`, or
/// `{"error"}`.
#export_name("drawing_open")
pub fn drawing_open(length : Int32, name : String, dpi : Double) -> String {
  opened.val = None
  let answer : Json = try {
    let file = received(length)
    let notes : Array[Json] = []
    let drawing = if is_svg(file, name) {
      @sketchfile.read_svg(file, name~, dpi~)
    } else {
      let file = @dxf.text_of(file)
      let drawing = @sketchfile.read_dxf(file.text, name~)
      if file.unread_page is Some(page) {
        notes.push(
          Json::string(
            "The file's letters are in the code page \{page}, which can't be read here: those outside ASCII are missing.",
          ),
        )
      }
      if @dxf.leaves_one_plane(file.text) {
        notes.push(
          "The drawing leaves one plane; it is flattened onto the sketch's.",
        )
      }
      drawing
    }
    opened.val = Some(drawing)
    if drawing.geoms.iter().all(g => g is Point(_)) {
      notes.push(
        "The drawing has only points, no curves. A sketch with only points in it can't be kept.",
      )
    }
    let corner = (p : @values.Vec2) => {
      Json::array([Json::number(p.x), Json::number(p.y)])
    }
    let out : Map[String, Json] = {
      "min": corner(drawing.lo),
      "max": corner(drawing.hi),
      "edges": Json::number(drawing.geoms.length().to_double()),
      "simplify": match drawing.fitting() {
        Some(d) => Json::number(d)
        None => Json::null()
      },
      "notes": Json::array(
        [..drawing.warnings.map(w => Json::string(sentence(w))), ..notes],
      ),
    }
    if drawing.sheet is Some((lo, hi)) {
      out["sheet"] = Json::array([corner(lo), corner(hi)])
    }
    Json::object(out)
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Put the opened drawing into the sketch: `{"at": {x, y}, "angle": degrees, "factor" |
/// "width" | "height": number, "centred", "sheet", "tolerance", "simplify", "group", "fixed"}`.
fn insert_drawing(k : Sketching, asked : Map[String, Json]) -> Unit raise {
  guard opened.val is Some(drawing) else {
    raise Unfit("Choose a drawing first.")
  }
  let number = (key : String, otherwise : Double) => {
    match asked.get(key) {
      None => otherwise
      Some(Number(v, ..)) if v.abs() < 1.0e9 => v
      _ => raise Unfit("That is not a number.")
    }
  }
  let yes = (key : String) => asked.get(key) is Some(True)
  let at = match asked.get("at") {
    Some(Object(at)) => @values.vec2(number_of(at, "x"), number_of(at, "y"))
    _ => @values.vec2(0.0, 0.0)
  }
  let angle = number("angle", 0.0) * (3.141592653589793 / 180.0)
  let made = @sketchfile.insert(k.sketch, drawing, {
    at,
    angle,
    size: if asked.contains("width") {
      Width(number("width", 0.0))
    } else if asked.contains("height") {
      Height(number("height", 0.0))
    } else {
      Factor(number("factor", 1.0))
    },
    centred: yes("centred"),
    sheet: yes("sheet"),
    tolerance: number("tolerance", 0.0),
    simplify: number("simplify", 0.0),
    group: yes("group"),
    fixed: yes("fixed"),
  })
  let notes = made.warnings.map(sentence)
  let mut left = 0
  if !made.texts.is_empty() && lettering.val is None {
    raise Unfit("The letters are still being loaded.")
  }
  for text in made.texts {
    if text is Text(text~, at~, height~, angle=own) {
      let set = letters_at(k, text, at, height, own + angle) catch {
        _ => false
      }
      if !set {
        left += 1
      }
    }
  }
  if left > 0 {
    notes.push("\{left} of the drawing's texts can't be set here.")
  }
  if made.group is Some(_) && made.texts.length() > left {
    notes.push("The drawing's text is not part of the group.")
  }
  told.val = notes.join(" ")
}

///|
/// The layout asked for of a section's file; none when its content tells.
fn layout_asked(
  asked : Map[String, Json],
) -> @sketchfile.AirfoilLayout? raise Unfit {
  match asked.get("format") {
    None | Some(Null) => None
    Some(String("selig")) => Some(Selig)
    Some(String("lednicer")) => Some(Lednicer)
    _ => raise Unfit("`format` must be `selig` or `lednicer`")
  }
}

///|
/// What a file of a wing section holds, for the dialog: `{"text", "format"}` gives `{"name",
/// "format", "points": [[x, y]] in chords}`, or `{"error"}`.
#export_name("airfoil_read")
pub fn airfoil_read(text : String) -> String {
  let answer : Json = try {
    guard @json.parse(text) is Object({ "text": String(file), .. } as asked) else {
      raise Unfit("Choose a file first.")
    }
    let read = @sketchfile.read_airfoil(file, layout?=layout_asked(asked))
    {
      "name": Json::string(read.name),
      "format": match read.layout {
        Selig => "selig"
        Lednicer => "lednicer"
      },
      "points": Json::array(
        read.points.map(p => [Json::number(p.x), Json::number(p.y)]),
      ),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Put a wing section into the sketch: `{"text": the file's, "format": "selig" | "lednicer",
/// "chord": mm, "pivot": the share of the chord it is held at, "at": {x, y}, "angle": degrees,
/// "flip", "tolerance"}`.
fn insert_airfoil(k : Sketching, asked : Map[String, Json]) -> Unit raise {
  guard asked.get("text") is Some(String(text)) else {
    raise Unfit("Choose a file first.")
  }
  let number = (key : String, otherwise : Double) => {
    match asked.get(key) {
      None | Some(Null) => otherwise
      Some(Number(v, ..)) if v.abs() < 1.0e9 => v
      _ => raise Unfit("That is not a number.")
    }
  }
  let read = @sketchfile.read_airfoil(text, layout?=layout_asked(asked))
  let made = @sketchfile.insert_airfoil(k.sketch, read, {
    chord: number("chord", 0.0),
    pivot: number("pivot", 0.0),
    at: match asked.get("at") {
      Some(Object(at)) => @values.vec2(number_of(at, "x"), number_of(at, "y"))
      _ => @values.vec2(0.0, 0.0)
    },
    angle: number("angle", 0.0) * (3.141592653589793 / 180.0),
    flip: asked.get("flip") is Some(True),
    tolerance: number("tolerance", 0.0),
  })
  let places = (v : Double) => (v * 1.0e4).round() / 1.0e4
  let notes = [
    "\{if read.name == "" { "The section" } else { read.name }} is a spline through \{read.points.length() - made.merged} points.",
    if made.closed {
      "Its trailing edge is closed."
    } else {
      "A line closes its trailing edge, which is \{places(made.gap)} mm open."
    },
    "Between its points it bows at most \{places(made.bulge)} mm off straight lines.",
  ]
  if made.merged > 0 {
    notes.push(
      "\{made.merged} points were within the tolerance of the one before and left out, at most \{places(made.deviation)} mm away.",
    )
  }
  told.val = notes.join(" ")
}

///|
/// Set a text of a drawing; false when it leaves nothing to see.
fn letters_at(
  k : Sketching,
  text : String,
  at : @values.Vec2,
  height : Double,
  angle : Double,
) -> Bool raise {
  guard lettering.val is Some(font) && !text.trim().is_empty() else {
    return false
  }
  let (traces, _) = @sketchedit.text_traces(font, text, at, height, angle, Left)
  if traces.is_empty() {
    return false
  }
  let kept = k.sketch.copy()
  errdefer {
    k.sketch = kept
  }
  let source : Json = {
    "type": "text",
    "text": Json::string(text),
    "at": Json::array([Json::number(at.x), Json::number(at.y)]),
    "height": Json::number(height),
    "angle": Json::number(angle),
  }
  let link : Map[String, Json] = { "kind": "text", "source": source }
  @sketchedit.project(k.sketch, link, traces, []) |> ignore
  true
}
