// Ported from crates/doc/src/drawing.rs, drawing/view.rs and drawing/format: a drawing as a
// design stores it, its sheets and its views. What this port doesn't draw is kept as it was read
// and named (`SheetPicture::missing`), so nothing is lost and nothing is left out without a word.

///|
/// The stored format this port writes, and the oldest it reads.
const FORMAT : Int32 = 32

///|
const OLDEST_FORMAT : Int32 = 5

///|
const FORMAT_PREFIX : String = "solidcraft-drawing/"

///|
pub const MAX_DRAWINGS : Int32 = 1000

///|
const MAX_SHEETS : Int32 = 1000

///|
const MAX_VIEWS : Int32 = 4096

///|
/// The most views from one up to its base view.
const MAX_VIEW_DEPTH : Int32 = 32

///|
const MAX_NAME_BYTES : Int32 = 256

///|
/// The fields of a stored drawing, in the order they are written.
let record_fields : ReadOnlyArray[String] = [
  "format", "id", "name", "sources", "properties", "units", "drafting_profile", "length_format",
  "projection", "updates", "language", "font", "line_group", "text_height", "tangent_edges",
  "dimension_spacing", "view_letters", "sheets", "views", "dimensions", "balloons",
  "images", "sheet_images", "tables", "notes", "centre_marks", "centre_lines", "centre_circles",
  "symbols", "placed_symbols", "gdt_standard", "feature_frames", "datum_features",
  "revisions", "sketches", "fills", "patterns", "image_files", "placed_images", "logo_cells",
]

///|
/// A design a drawing draws: the one it is in when it has no path.
pub struct Source {
  id : UInt64
  path : String?
}

///|
/// One sheet as stored.
pub struct Sheet {
  id : UInt64
  name : String
  paper : Paper
  border : BorderProfile?
  title_block : TitleBlock?
  /// The texts typed over the block's cells, by the cells' names.
  overrides : Map[String, String]
  /// The design and the component it shows (0: the design itself), whose title block it carries.
  documents : (UInt64, Double)?
  /// It is left out of the count of sheets.
  uncounted : Bool
  dpi : Double
  /// The scale of its views that have none of their own.
  scale : Scale?
  line_group : LineGroup?
  /// It keeps the border fields it was drawn with, whatever its standard asks for now.
  saved_zones : Bool
}

///|
/// What a view is: how it comes from the model or from its parent.
#derive(Eq, @debug.Debug)
pub enum ViewKind {
  /// Of a source, along a direction of its own.
  Base(UInt64, Plane)
  /// Folded from its parent to a side of it.
  Projected(UInt64, ProjectedSide)
  /// From a corner of its parent: ±1 to the right, ±1 up.
  Pictorial(UInt64, Double, Double, Axonometry)
  Auxiliary(UInt64, Vec2)
  Looking(UInt64, Vec3)
  /// Cut along a line across its parent.
  Section(UInt64, CuttingLine)
  /// A region of its parent, in the coordinates of its plane, and whether its outline is drawn
  /// round the detail itself.
  Detail(UInt64, Region, Bool)
  /// A body's flat pattern.
  Flat(UInt64, FlatOf)
}

///|
/// The view it is made from; none for a base view and a flat pattern.
pub fn ViewKind::parent(self : ViewKind) -> UInt64? {
  match self {
    Base(_, _) | Flat(_, _) => None
    Projected(parent, _)
    | Pictorial(parent, _, _, _)
    | Auxiliary(parent, _)
    | Looking(parent, _)
    | Section(parent, _)
    | Detail(parent, _, _) => Some(parent)
  }
}

///|
pub fn ViewKind::name(self : ViewKind) -> String {
  match self {
    Base(_, _) => "base"
    Projected(_, _) => "projected"
    Pictorial(_, _, _, _) => "pictorial"
    Auxiliary(_, _) | Looking(_, _) => "auxiliary"
    Section(_, _) => "section"
    Detail(_, _, _) => "detail"
    Flat(_, _) => "flat"
  }
}

///|
/// Where a view sits on its sheet.
#derive(Eq, @debug.Debug)
pub(all) enum ViewPlace {
  At(Vec2)
  /// In line with its parent, at this place along the free axis.
  Aligned(Double)
}

///|
/// What names a view on its sheet.
pub struct ViewLabel {
  letter : String
  /// What it prints before its letter, and before its scale.
  words : String
  scale_words : String
  /// A name of its own, in place of the view's.
  name : String
  show_letter : Bool
  show_scale : Bool
  shown : Bool
  /// Where its middle is from the view's; none: above the view.
  offset : Vec2?
}

///|
/// One view as stored.
pub struct View {
  id : UInt64
  sheet : UInt64
  kind : ViewKind
  place : ViewPlace
  name : String
  /// Its turn on the sheet, in degrees anticlockwise.
  rotation : Double
  scale : Scale?
  /// Hidden lines are drawn (`visible_hidden`) or not (`visible`).
  hidden : Bool?
  /// How it draws the model, when it says so itself.
  style : VisualStyle?
  /// The same for reference parts, whether these hide the others, and how much of them shows.
  priv reference_style : VisualStyle?
  priv reference_hides_model : Bool?
  priv reference_shown_percent : Double
  tangent_edges : Bool?
  line_group : LineGroup?
  label : ViewLabel?
  /// What it asks for that this port can't draw, in words.
  not_yet : Array[String]
  /// Its own breaks, which the views made from it don't have.
  breaks : ViewBreaks?
  /// The rule of its automatic centre marks, when it has them.
  priv auto_marks : Json?
}

///|
/// A drawing of a design.
pub struct Drawing {
  id : UInt64
  name : String
  sources : Array[Source]
  projection : Projection
  line_group : LineGroup
  tangent_edges : Bool?
  /// By their order in the drawing.
  sheets : Array[Sheet]
  /// By id.
  views : Array[View]
  /// Free letters are given again; else counting goes on from `letters_given`.
  priv letters_again : Bool
  priv letters_given : Int32
  priv zones : (Double, Double, Double, Double)?
  /// Its image files and where they are placed, by id.
  priv images : Array[ImageFile]
  priv sheet_images : Array[SheetImage]
  /// The record as stored, in this port's format.
  priv record : Map[String, Json]
}

///|
/// The drawings of a design, by name and then id.
/// `files` has the bytes of a part of the design's package: without it the drawings' pictures are told
/// as missing.
pub fn drawings_in(
  list : Json,
  files? : (String) -> Bytes? raise DrawingError,
) -> Array[Drawing] raise DrawingError {
  let items = as_list(list, "the design's drawings")
  require(
    items.length() <= MAX_DRAWINGS,
    "a design holds at most \{MAX_DRAWINGS} drawings",
  )
  let drawings = items.map(item => {
    Drawing::read(with_old_names_marked(item), files?)
  })
  let seen : Set[UInt64] = Set([])
  for drawing in drawings {
    require(
      !seen.contains(drawing.id),
      "two drawings have the id \{encode_id(drawing.id)}",
    )
    seen.insert(drawing.id)
  }
  drawings.sort_by((a, b) => {
    match by_code_points(a.name, b.name) {
      0 => a.id.compare(b.id)
      c => c
    }
  })
  drawings
}

///|
/// The order of two texts' code points, which is that of their UTF-8 bytes.
fn by_code_points(a : String, b : String) -> Int32 {
  let (a, b) = (a.to_array(), b.to_array())
  for i in 0..<a.length() {
    if i >= b.length() {
      return 1
    }
    let c = a[i].compare(b[i])
    if c != 0 {
      return c
    }
  }
  if a.length() < b.length() {
    -1
  } else {
    0
  }
}

///|
/// The number of a stored format, `solidcraft-drawing/32`.
fn format_of(record : Map[String, Json]) -> Int32 raise DrawingError {
  guard record.get("format") is Some(String(format)) &&
    format.strip_prefix(FORMAT_PREFIX) is Some(digits) &&
    digits.length() > 0 &&
    digits.length() <= 6 &&
    digits.iter().all(c => c is ('0'..<='9')) else {
    raise Invalid("not a SolidCraft drawing")
  }
  digits.iter().fold(init=0, (n, c) => n * 10 + (c.to_int() - '0'.to_int()))
}

///|
/// The record in the format this port writes. From 5 on, the only steps that change a record are
/// the two of 32: where a dimension's extension lines start, and the border fields of ASME sheets.
fn upgraded(record : Map[String, Json]) -> Map[String, Json] raise DrawingError {
  let version = format_of(record)
  if version > FORMAT {
    raise NotYet(
      "a drawing saved by a newer SolidCraft (format \{version}, this port reads up to \{FORMAT})",
    )
  }
  if given(record, "format_pending") is Some(Array(pending)) &&
    !pending.is_empty() {
    raise NotYet("a drawing saved by a development version of SolidCraft")
  }
  if version < OLDEST_FORMAT {
    raise NotYet("a drawing of the old format \{version}")
  }
  let record = record.copy()
  record.remove("format_pending")
  record["format"] = Json::string("\{FORMAT_PREFIX}\{FORMAT}")
  if version == FORMAT {
    return record
  }
  if record.get("dimensions") is Some(Array(dimensions)) {
    record["dimensions"] = Json::array(
      dimensions.map(dimension => {
        match dimension {
          Object({ "kind": Object(kind), .. } as fields) if [
              "linear", "length", "flat_length", "chain", "baseline",
            ]
            .iter()
            .any(key => kind.contains(key)) => {
            let fields = fields.copy()
            fields["extension_from_point"] = Json::boolean(true)
            Json::object(fields)
          }
          _ => dimension
        }
      }),
    )
  }
  if record.get("gdt_standard") is Some(String("asme_y14_5_2018")) &&
    given(record, "drafting_profile") is None &&
    record.get("sheets") is Some(Array(sheets)) {
    record["sheets"] = Json::array(
      sheets.map(sheet => {
        match sheet {
          Object(fields) => {
            let fields = fields.copy()
            fields["saved_zones"] = Json::boolean(true)
            Json::object(fields)
          }
          _ => sheet
        }
      }),
    )
  }
  record
}

///|
fn check_name(name : String, whose : String) -> Unit raise DrawingError {
  let bytes = @utf8.encode(name).length()
  require(
    !name.trim().is_empty() &&
    bytes <= MAX_NAME_BYTES &&
    !name.iter().any(c => is_control(c)),
    "\{whose} name is 1 to \{MAX_NAME_BYTES} bytes, not only spaces, without control characters",
  )
}

///|
fn is_control(c : Char) -> Bool {
  let c = c.to_int()
  c < 32 || (c >= 127 && c < 160)
}

///|
/// Reads a stored drawing and checks its sheets and views.
pub fn Drawing::read(
  json : Json,
  files? : (String) -> Bytes? raise DrawingError,
) -> Drawing raise DrawingError {
  match files {
    Some(files) => read_record(json, files, true)
    None => read_record(json, _ => None, false)
  }
}

///|
/// Reads a drawing's record. With `whole` each of its image files must be among `files`.
fn read_record(
  json : Json,
  files : (String) -> Bytes? raise DrawingError,
  whole : Bool,
) -> Drawing raise DrawingError {
  guard json is Object(record) else {
    raise Invalid("not a SolidCraft drawing")
  }
  let record = upgraded(record)
  take_back(record)
  let images = read_images(record, files, whole)
  let fields = fields_of(Json::object(record), "the drawing", record_fields)
  check_settings(fields) catch {
    // A missing or mistyped field already says it.
    Invalid(why) if !why.has_prefix("damaged drawing: ") => damaged(why)
    e => raise e
  }
  let sources = as_list(needed(fields, "sources"), "the sources").map(item => {
    let item = fields_of(item, "a source", ["id", "path"])
    (
      {
        id: as_id(needed(item, "id")),
        path: given(item, "path").map(path => as_text(path, "a source's path")),
      } : Source)
  })
  let sources = by_id(sources, source => source.id)
  let letters = match given(fields, "view_letters") {
    Some(json) => fields_of(json, "view_letters", ["reuse", "given"])
    None => Map([])
  }
  let drawing : Drawing = {
    id: as_id(needed(fields, "id")),
    name: as_text(needed(fields, "name"), "the drawing's name"),
    sources,
    projection: match given(fields, "projection") {
      Some(json) => {
        let name = as_text(json, "the projection")
        match Projection::of_name(name) {
          Some(projection) => projection
          None => damaged("unknown projection `\{name}`")
        }
      }
      None => Third
    },
    line_group: match given(fields, "line_group") {
      Some(json) => read_line_group(json)
      None => Mm0_5
    },
    tangent_edges: given(fields, "tangent_edges").map(read_tangent_edges),
    sheets: as_list(needed(fields, "sheets"), "the sheets").map(read_sheet),
    views: by_id(
      match given(fields, "views") {
        Some(json) => as_list(json, "the views").map(read_view)
        None => []
      },
      view => view.id,
    ),
    letters_again: match given(letters, "reuse") {
      Some(json) => as_bool(json, "reuse")
      None => true
    },
    letters_given: match given(letters, "given") {
      Some(json) => as_number(json, "given").to_int()
      None => 0
    },
    zones: read_zones(fields),
    images,
    sheet_images: read_sheet_images(record),
    record,
  }
  drawing.check() catch {
    Invalid(why) => damaged(why)
    e => raise e
  }
  drawing
}

///|
fn read_line_group(json : Json) -> LineGroup raise DrawingError {
  let name = as_text(json, "a line group")
  match LineGroup::of_name(name) {
    Some(group) => group
    None => damaged("unknown line group `\{name}`")
  }
}

///|
fn read_tangent_edges(json : Json) -> Bool raise DrawingError {
  match json {
    String("show") => true
    String("hide") => false
    _ => damaged("tangent edges are neither `show` nor `hide`")
  }
}

///|
/// The border fields the drawing's profile asks for: their labels' heights (wanted and least) and
/// their widths (wanted and tight). With no profile, ASME's standard has its own.
fn read_zones(
  fields : Map[String, Json],
) -> (Double, Double, Double, Double)? raise DrawingError {
  match given(fields, "drafting_profile") {
    Some(Object(profile)) =>
      match given(profile, "border_zones") {
        Some(json) => {
          let zones = fields_of(json, "border_zones", [
            "cap_mm", "min_cap_mm", "strip_mm", "tight_strip_mm",
          ])
          let mm = (key : String) => as_number(needed(zones, key), key)
          let (cap, least) = (mm("cap_mm"), mm("min_cap_mm"))
          let (strip, tight) = (mm("strip_mm"), mm("tight_strip_mm"))
          require(
            cap >= 2.0 &&
            cap <= 5000.0 &&
            least >= 2.0 &&
            least <= cap &&
            strip >= 1.0 &&
            strip <= 5000.0 &&
            tight >= 1.0 &&
            tight <= strip,
            "the drawing's border zone dimensions are out of range",
          )
          Some((cap, least, strip, tight))
        }
        None => None
      }
    Some(_) => damaged("the drafting profile is not an object")
    None =>
      if fields.get("gdt_standard") is Some(String("asme_y14_5_2018")) {
        Some((6.0, 6.0, 10.0, 8.5))
      } else {
        None
      }
  }
}

///|
fn read_sheet(json : Json) -> Sheet raise DrawingError {
  let fields = fields_of(json, "a sheet", [
    "id", "name", "sheet", "border", "title_block", "title_block_overrides", "dpi",
    "scale", "documents", "excluded", "line_group", "terminator", "saved_zones",
  ])
  let paper = fields_of(needed(fields, "sheet"), "a sheet's paper", [
    "size", "orientation",
  ])
  let size : PaperSize = match
    variant_of(needed(paper, "size"), "a sheet's size") {
    ("standard", name) => Standard(as_text(name, "a sheet's size"))
    ("custom", inner) => {
      let inner = fields_of(inner, "a sheet's size", ["sides_mm"])
      let sides = as_numbers(needed(inner, "sides_mm"), 2, "a sheet's sides")
      Custom(sides[0], sides[1])
    }
    (name, _) => damaged("unknown sheet size `\{name}`")
  }
  let portrait = match given(paper, "orientation") {
    None | Some(String("landscape")) => false
    Some(String("portrait")) => true
    _ => damaged("a sheet is neither `landscape` nor `portrait`")
  }
  {
    id: as_id(needed(fields, "id")),
    name: as_text(needed(fields, "name"), "a sheet's name"),
    paper: { size, portrait, },
    border: match given(fields, "border") {
      Some(json) => Some(BorderProfile::read(json))
      None => None
    },
    title_block: match given(fields, "title_block") {
      Some(json) => Some(TitleBlock::read(json))
      None => None
    },
    overrides: match given(fields, "title_block_overrides") {
      Some(Object(typed)) => {
        let out : Map[String, String] = Map([])
        for name, text in typed {
          out[name] = as_text(text, "a cell's typed text")
        }
        out
      }
      None => Map([])
      _ => damaged("title_block_overrides is not an object")
    },
    documents: match given(fields, "documents") {
      Some(json) => {
        let what = fields_of(json, "documents", ["source", "component"])
        Some(
          (
            as_id(needed(what, "source")),
            as_number(needed(what, "component"), "a component's id"),
          ),
        )
      }
      None => None
    },
    uncounted: match given(fields, "excluded") {
      Some(json) => {
        let from = fields_of(json, "excluded", ["count", "print"])
        match given(from, "count") {
          Some(json) => as_bool(json, "count")
          None => false
        }
      }
      None => false
    },
    dpi: match given(fields, "dpi") {
      Some(json) => as_number(json, "a sheet's dpi")
      None => 300.0
    },
    scale: match given(fields, "scale") {
      Some(json) => Some(Scale::parse(as_text(json, "a scale")))
      None => None
    },
    line_group: match given(fields, "line_group") {
      Some(json) => Some(read_line_group(json))
      None => None
    },
    saved_zones: match given(fields, "saved_zones") {
      Some(json) => as_bool(json, "saved_zones")
      None => false
    },
  }
}

///|
/// Reads a stored drawing border.
pub fn BorderProfile::read(json : Json) -> BorderProfile raise DrawingError {
  let fields = fields_of(json, "a drawing border", [
    "margins", "filing_margin", "drawing_border_line_mm", "grid", "skip_i_and_o",
    "label_sides", "zone_labels", "grid_border_mm", "zone_label_cap_mm", "zone_label_min_cap_mm",
    "centring_mark_mm", "centring_mark_start", "trimming_mark_mm",
  ])
  let margins = fields_of(needed(fields, "margins"), "a border's margins", [
    "left_mm", "right_mm", "top_mm", "bottom_mm",
  ])
  let mm = (from : Map[String, Json], key : String) => {
    as_number(needed(from, key), key)
  }
  let flag = (key : String, otherwise : Bool) => {
    match fields.get(key) {
      Some(json) => as_bool(json, key)
      None => otherwise
    }
  }
  let count = (from : Map[String, Json], key : String) => {
    let v = mm(from, key)
    if v != v.floor() || v < 0.0 || v > 1.0e6 {
      damaged("\{key} is not a count")
    }
    v.to_int()
  }
  let grid : GridRule = match
    variant_of(needed(fields, "grid"), "a border's grid") {
    ("none", _) => NoGrid
    ("from_centre", inner) =>
      FromCentre(
        mm(fields_of(inner, "a border's grid", ["field_mm"]), "field_mm"),
      )
    ("equal", inner) => {
      let inner = fields_of(inner, "a border's grid", ["columns", "rows"])
      Equal(count(inner, "columns"), count(inner, "rows"))
    }
    (name, _) => damaged("unknown border grid `\{name}`")
  }
  let label_sides : Sides? = match
    variant_of(needed(fields, "label_sides"), "label_sides") {
    ("iso", _) => None
    ("fixed", inner) => {
      let inner = fields_of(inner, "label_sides", [
        "top", "bottom", "left", "right",
      ])
      let on = (key : String) => as_bool(needed(inner, key), key)
      Some({
        top: on("top"),
        bottom: on("bottom"),
        left: on("left"),
        right: on("right"),
      })
    }
    (name, _) => damaged("unknown label_sides `\{name}`")
  }
  let or = (key : String, otherwise : Double) => {
    match fields.get(key) {
      Some(json) => as_number(json, key)
      None => otherwise
    }
  }
  if fields.get("skip_i_and_o") is None {
    damaged("missing field `skip_i_and_o`")
  }
  {
    margins: (
      mm(margins, "left_mm"),
      mm(margins, "right_mm"),
      mm(margins, "top_mm"),
      mm(margins, "bottom_mm"),
    ),
    filing_margin: flag("filing_margin", false),
    line: mm(fields, "drawing_border_line_mm"),
    grid,
    skip_i_and_o: flag("skip_i_and_o", true),
    label_sides,
    zone_labels: flag("zone_labels", false),
    grid_border: mm(fields, "grid_border_mm"),
    zone_cap: or("zone_label_cap_mm", 3.5),
    zone_min_cap: or("zone_label_min_cap_mm", 2.0),
    centring_mark: match given(fields, "centring_mark_mm") {
      Some(json) => Some(as_number(json, "centring_mark_mm"))
      None => None
    },
    centring_from_grid: match given(fields, "centring_mark_start") {
      None | Some(String("sheet_edge")) => false
      Some(String("grid_border")) => true
      _ => damaged("unknown centring_mark_start")
    },
    trimming_mark: match given(fields, "trimming_mark_mm") {
      Some(json) => {
        let sides = as_numbers(json, 2, "trimming_mark_mm")
        Some((sides[0], sides[1]))
      }
      None => None
    },
  }
}

///|
/// Reads a view's direction: a named view, or `{direction, up, origin?}`.
fn read_direction(json : Json) -> Plane raise DrawingError {
  let wrong = "view is front, back, top, bottom, left, right, iso, iso_front_right, iso_front_left, iso_back_right, iso_back_left, or {direction, up, origin?}"
  match json {
    String(name) =>
      match NamedView::of_name(name) {
        Some(view) => view.basis()
        None => damaged(wrong)
      }
    Object({ "direction": direction, "up": up, .. } as fields) => {
      ignore(
        fields_of(Json::object(fields), "a view's direction", [
          "direction", "up", "origin",
        ]),
      )
      let vector = (json : Json) => {
        let v = as_numbers(json, 3, "a view's direction")
        vec3(v[0], v[1], v[2])
      }
      let origin = match fields.get("origin") {
        Some(json) => vector(json)
        None => vec3_zero
      }
      basis_looking(vector(direction), vector(up), origin)
    }
    _ => damaged(wrong)
  }
}

///|
fn read_kind(json : Json) -> ViewKind raise DrawingError {
  let (name, inner) = variant_of(json, "a view's kind")
  let inner = match inner {
    Object(fields) => fields
    _ => damaged("a view's kind holds nothing")
  }
  let only = (keys : ReadOnlyArray[String]) => {
    ignore(fields_of(Json::object(inner), "a view's kind", keys))
  }
  let id = (key : String) => as_id(needed(inner, key))
  let direction = (key : String) => {
    let v = as_numbers(needed(inner, key), 2, key)
    vec2(v[0], v[1])
  }
  match name {
    "base" => {
      only(["source", "view"])
      Base(id("source"), read_direction(needed(inner, "view")))
    }
    "projected" => {
      only(["parent", "side"])
      let side = as_text(needed(inner, "side"), "a view's side")
      match ProjectedSide::of_name(side) {
        Some(side) => Projected(id("parent"), side)
        None => damaged("unknown side `\{side}`")
      }
    }
    "pictorial" => {
      only(["parent", "diagonal", "axonometry"])
      let diagonal = as_text(needed(inner, "diagonal"), "a view's diagonal")
      guard diagonal_signs(diagonal) is Some((right, up)) else {
        damaged("unknown diagonal `\{diagonal}`")
      }
      let axonometry : Axonometry = match given(inner, "axonometry") {
        None | Some(String("isometric")) => Isometric
        Some(String("dimetric")) => Dimetric
        Some(Object({ "scales": scales, .. })) => {
          let v = as_numbers(scales, 3, "an axonometry's scales")
          Scales(v[0], v[1], v[2])
        }
        _ => damaged("unknown axonometry")
      }
      Pictorial(id("parent"), right, up, axonometry)
    }
    "auxiliary" => {
      only(["parent", "toward"])
      Auxiliary(id("parent"), direction("toward"))
    }
    "looking" => {
      only(["parent", "toward", "look"])
      ignore(direction("toward"))
      let v = as_numbers(needed(inner, "look"), 3, "look")
      Looking(id("parent"), vec3(v[0], v[1], v[2]))
    }
    "section" => {
      only(["parent", "line"])
      Section(id("parent"), CuttingLine::read(needed(inner, "line")))
    }
    "detail" => {
      only(["parent", "boundary", "border"])
      let border = match given(inner, "border") {
        Some(json) => as_bool(json, "border")
        None => false
      }
      Detail(id("parent"), read_region(needed(inner, "boundary")), border)
    }
    "flat" => {
      only(["source", "body", "turn"])
      let body = as_text(needed(inner, "body"), "a flat pattern's body")
      let turn = match given(inner, "turn") {
        Some(json) => as_number(json, "turn")
        None => 0.0
      }
      guard [0, 90, 180, 270].iter().find_first(t => t.to_double() == turn)
        is Some(turn) else {
        damaged("a turn is 0, 90, 180 or 270 degrees")
      }
      Flat(id("source"), { body, turn, })
    }
    _ => damaged("unknown kind of view `\{name}`")
  }
}

///|
/// Which way a diagonal place lies: right (1) or left (-1), above (1) or below (-1).
pub fn diagonal_signs(name : String) -> (Double, Double)? {
  match name {
    "above_right" => Some((1.0, 1.0))
    "above_left" => Some((-1.0, 1.0))
    "below_right" => Some((1.0, -1.0))
    "below_left" => Some((-1.0, -1.0))
    _ => None
  }
}

///|
fn read_view(json : Json) -> View raise DrawingError {
  let fields = fields_of(json, "a view", [
    "id", "sheet", "kind", "place", "settings", "reference_shown_percent", "centre_marks",
    "label", "rotation", "breaks", "name",
  ])
  let kind = read_kind(needed(fields, "kind"))
  let place : ViewPlace = match
    variant_of(needed(fields, "place"), "a view's place") {
    ("at", inner) => {
      let v = as_numbers(inner, 2, "a view's place")
      At(vec2(v[0], v[1]))
    }
    ("aligned", inner) => Aligned(as_number(inner, "a view's place"))
    (name, _) => damaged("unknown place of a view `\{name}`")
  }
  let settings = match given(fields, "settings") {
    Some(json) =>
      fields_of(json, "a view's settings", [
        "scale", "visual_style", "reference_style", "reference_hides_model", "tangent_edges",
        "occurrences", "hide", "hide_bodies", "shows", "line_group", "exploded",
        "pose", "overlays", "configuration",
      ])
    None => Map([])
  }
  let not_yet = []
  let style = (key : String) => {
    match given(settings, key) {
      None => None
      Some(String(name)) if VisualStyle::named(name) is Some(style) =>
        Some(style)
      _ => damaged("unknown visual style")
    }
  }
  let own_style = style("visual_style")
  let reference_style = style("reference_style")
  let default = (key : String, name : String, words : String) => {
    match given(settings, key) {
      None => ()
      Some(String(value)) if value == name => ()
      _ => not_yet.push(words)
    }
  }
  default("shows", "all", "views of only the bodies the design shows")
  default("exploded", "assembled", "exploded views")
  default("pose", "designed", "views at a position of their own")
  default("configuration", "active", "views of a configuration")
  if given(settings, "overlays") is Some(json) && !(json is Array([])) {
    not_yet.push("views with other positions drawn over them")
  }
  for key in ["occurrences", "hide", "hide_bodies"] {
    if given(settings, key) is Some(json) &&
      !(key != "occurrences" && json is Array([])) {
      not_yet.push("views of some of the design's parts")
      break
    }
  }
  match kind {
    Section(_, { kind: Aligned, .. }) => not_yet.push("aligned section views")
    _ => ()
  }
  let label = match given(fields, "label") {
    Some(json) => {
      let label = fields_of(json, "a view's label", [
        "letter", "words", "scale_words", "name", "show_letter", "show_scale", "shown",
        "offset",
      ])
      let flag = (key : String) => {
        match given(label, key) {
          Some(json) => as_bool(json, key)
          None => true
        }
      }
      let words = (key : String) => as_text(needed(label, key), key)
      Some(
        (
          {
            letter: words("letter"),
            words: words("words"),
            scale_words: words("scale_words"),
            name: match given(label, "name") {
              Some(json) => as_text(json, "a label's name")
              None => ""
            },
            show_letter: flag("show_letter"),
            show_scale: flag("show_scale"),
            shown: flag("shown"),
            offset: match given(label, "offset") {
              Some(json) => {
                let v = as_numbers(json, 2, "a label's offset")
                Some(vec2(v[0], v[1]))
              }
              None => None
            },
          } : ViewLabel),
      )
    }
    None => None
  }
  {
    id: as_id(needed(fields, "id")),
    sheet: as_id(needed(fields, "sheet")),
    kind,
    place,
    name: match given(fields, "name") {
      Some(json) => as_text(json, "a view's name")
      None => ""
    },
    rotation: match given(fields, "rotation") {
      Some(json) => as_number(json, "a view's rotation")
      None => 0.0
    },
    scale: match given(settings, "scale") {
      Some(json) => Some(Scale::parse(as_text(json, "a scale")))
      None => None
    },
    hidden: own_style.map(s => s.draws_hidden()),
    style: own_style,
    reference_style,
    reference_hides_model: match given(settings, "reference_hides_model") {
      Some(json) => Some(as_bool(json, "reference_hides_model"))
      None => None
    },
    reference_shown_percent: match given(fields, "reference_shown_percent") {
      Some(json) => as_number(json, "reference_shown_percent")
      None => 0.0
    },
    tangent_edges: match given(settings, "tangent_edges") {
      Some(json) => Some(read_tangent_edges(json))
      None => None
    },
    line_group: match given(settings, "line_group") {
      Some(json) => Some(read_line_group(json))
      None => None
    },
    label,
    not_yet,
    breaks: match given(fields, "breaks") {
      Some(json) => Some(ViewBreaks::read(json))
      None => None
    },
    auto_marks: given(fields, "centre_marks"),
  }
}

///|
/// The rules of what was read.
fn Drawing::check(self : Drawing) -> Unit raise DrawingError {
  require(
    self.sheets.length() >= 1 && self.sheets.length() <= MAX_SHEETS,
    "a drawing has 1 to \{MAX_SHEETS} sheets",
  )
  require(self.sources.length() <= 64, "a drawing draws at most 64 designs")
  require(
    self.sources.filter(source => source.path is None).length() <= 1,
    "a drawing draws the design it is in at most once",
  )
  check_name(self.name, "the drawing's")
  let seen : Set[UInt64] = Set([])
  for id in self.ids() {
    require(!seen.contains(id), "two objects have the id \{encode_id(id)}")
    seen.insert(id)
  }
  for sheet in self.sheets {
    self.check_sheet(sheet) catch {
      Invalid(why) => raise Invalid("sheet \{encode_id(sheet.id)}: \{why}")
      e => raise e
    }
  }
  require(
    self.views.length() <= MAX_VIEWS,
    "a drawing has at most \{MAX_VIEWS} views",
  )
  for view in self.views {
    self.check_view(view) catch {
      Invalid(why) => raise Invalid("view \{encode_id(view.id)}: \{why}")
      e => raise e
    }
  }
  self.check_breaks()
  self.check_centres()
  ignore(self.revisions())
  self.check_tables()
  self.check_notes()
  self.check_balloons()
  self.check_gdt()
  self.check_images()
}

///|
fn Drawing::check_sheet(
  self : Drawing,
  sheet : Sheet,
) -> Unit raise DrawingError {
  check_name(sheet.name, "its")
  ignore(sheet.paper.size_mm())
  ignore(self.room(sheet))
  for name, _ in sheet.overrides {
    require(
      sheet.title_block is Some(block) && block.has_text(name),
      "its title block has no text cell `\{name}` to override",
    )
  }
  check_dpi(sheet.dpi)
  if sheet.documents is Some((source, _)) {
    require(
      self.sources.iter().any(s => s.id == source),
      "it documents source \{encode_id(source)}, which the drawing doesn't have",
    )
  }
}

///|
/// Every id in the record: its own, and that of each object in its lists.
fn Drawing::ids(self : Drawing) -> Array[UInt64] {
  let out = [self.id]
  for _, value in self.record {
    if value is Array(items) {
      for item in items {
        if item is Object({ "id": String(text), .. }) &&
          decode_id(text) is Some(id) {
          out.push(id)
        }
      }
    }
  }
  if self.record.get("revisions") is Some(Object(revisions)) {
    for key, value in revisions {
      // An issued copy has its row's id.
      if key != "issued" && value is Array(items) {
        for item in items {
          if item is Object({ "id": String(text), .. }) &&
            decode_id(text) is Some(id) {
            out.push(id)
          }
        }
      }
    }
  }
  out
}

///|
pub fn Drawing::sheet(self : Drawing, id : UInt64) -> Sheet? {
  self.sheets.iter().find_first(sheet => sheet.id == id)
}

///|
pub fn Drawing::view(self : Drawing, id : UInt64) -> View? {
  self.views.iter().find_first(view => view.id == id)
}

///|
/// The views from `id` up to its base view, nearest first.
fn Drawing::chain(
  self : Drawing,
  id : UInt64,
) -> Array[View] raise DrawingError {
  let chain : Array[View] = []
  let mut at = id
  while true {
    guard self.view(at) is Some(view) else {
      let gone = encode_id(at)
      raise Invalid(
        match chain {
          [] => "the drawing has no view \{gone}"
          [_] => "its parent \{gone} isn't one of the drawing's views"
          [.., child] =>
            "its chain of parents reaches view \{encode_id(child.id)}, whose parent \{gone} isn't one of the drawing's views"
        },
      )
    }
    require(chain.iter().all(v => v.id != at), "its chain of parents loops")
    chain.push(view)
    match view.kind.parent() {
      None => break
      Some(parent) => at = parent
    }
    require(
      chain.length() < MAX_VIEW_DEPTH,
      "a chain of views is at most \{MAX_VIEW_DEPTH} views",
    )
  }
  chain
}

///|
/// Whether a view can be made from view `parent`.
fn Drawing::can_project_from(
  self : Drawing,
  parent : UInt64,
) -> Unit raise DrawingError {
  let chain = self.chain(parent)
  require(
    chain.length() < MAX_VIEW_DEPTH,
    "a chain of views is at most \{MAX_VIEW_DEPTH} views",
  )
  require(
    !(chain[0].kind is Pictorial(_, _, _, _)),
    "not supported yet: a view projected from a pictorial view",
  )
  require(
    !(chain[chain.length() - 1].kind is Flat(_, _)),
    "not supported yet: a view made from a flat pattern view",
  )
  require(
    !(chain[0].kind is Detail(_, _, _)),
    "not supported yet: a view made from a detail view",
  )
}

///|
/// A turn of `degrees` as a view keeps it: 0 up to 360, to 0.01°.
pub fn kept_turn(degrees : Double) -> Double {
  let v = rem_euclid(degrees, 360.0) * 100.0
  // Half goes up: `v` is never below 0.
  let whole = v.floor()
  let kept = (if v - whole >= 0.5 { whole + 1.0 } else { whole }) / 100.0
  if kept < 360.0 {
    kept
  } else {
    0.0
  }
}

///|
fn Drawing::check_view(self : Drawing, view : View) -> Unit raise DrawingError {
  guard self.sheet(view.sheet) is Some(sheet) else {
    raise Invalid(
      "it is on sheet \{encode_id(view.sheet)}, which the drawing doesn't have",
    )
  }
  let placed = match view.place {
    At(p) => is_paper_coordinate(p.x) && is_paper_coordinate(p.y)
    Aligned(along) => is_paper_coordinate(along)
  }
  require(placed, "its place is at most 5000 mm from the sheet's origin")
  require(
    view.reference_shown_percent >= 0.0 && view.reference_shown_percent <= 100.0,
    "its reference_shown_percent is 0 to 100",
  )
  require(
    view.rotation == kept_turn(view.rotation),
    "its rotation is 0 up to 360 degrees, kept to 0.01°",
  )
  view.check_words()
  let apart = view.place is At(_)
  require(
    view.rotation == 0.0 || apart,
    "a turned view is placed at a point: it no longer lines up with its parent",
  )
  let unparented = (source : UInt64, what : String) => {
    require(
      self.sources.iter().any(s => s.id == source),
      "it draws source \{encode_id(source)}, which the drawing doesn't have",
    )
    require(
      view.scale is Some(_) || sheet.scale is Some(_),
      "\{what} has a scale",
    )
    require(
      apart,
      "\{what} is placed at a point: it has no parent to line up with",
    )
  }
  let unturned = (parent : UInt64) => {
    require(
      !(self.view(parent) is Some(p) && p.rotation != 0.0),
      "not supported yet: a section, auxiliary, looking or detail view of a turned view",
    )
  }
  match view.kind {
    Base(source, _) => unparented(source, "a base view")
    Flat(source, _) => unparented(source, "a flat pattern view")
    Projected(parent, _) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      guard self.view(parent) is Some(parent) else { return }
      require(
        apart || parent.sheet == view.sheet,
        "a view lined up with its parent is on its parent's sheet",
      )
      require(
        apart || parent.rotation == 0.0,
        "a view lined up with its parent: its parent isn't turned",
      )
    }
    Pictorial(parent, _, _, axonometry) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      ignore(
        pictorial_basis(
          NamedView::Front.basis(),
          1.0,
          1.0,
          self.projection,
          axonometry,
        ),
      )
      require(
        apart, "a pictorial view is placed at a point: it isn't lined up with its parent",
      )
    }
    Auxiliary(parent, toward) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      unturned(parent)
      require(
        about_unit([toward.x, toward.y]),
        "an auxiliary view's toward is a direction of about unit length: each number at most 1 either way, one at least 0.5",
      )
      require(
        apart, "an auxiliary view is placed at a point: it isn't lined up with its parent",
      )
    }
    Looking(parent, look) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      unturned(parent)
      require(
        about_unit([look.x, look.y, look.z]),
        "a view looking along a reference has a toward and a look of about unit length: each number at most 1 either way, one at least 0.5",
      )
      ignore(looking_basis(NamedView::Front.basis(), look))
      require(
        apart, "a view looking along a reference is placed at a point: it isn't lined up with its parent",
      )
    }
    Section(parent, _) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      unturned(parent)
      require(
        apart, "a section view is placed at a point: it has no side to line up on",
      )
    }
    Detail(parent, region, _) => {
      ignore(self.chain(view.id))
      self.can_project_from(parent)
      unturned(parent)
      // Its region is on its parent's unturned plane.
      require(view.rotation == 0.0, "not supported yet: a turned detail view")
      ignore(region.checked())
      require(view.scale is Some(_), "a detail view has a scale of its own")
      require(
        apart, "a detail view is placed at a point: it isn't lined up with its parent",
      )
    }
  }
}

///|
fn about_unit(v : Array[Double]) -> Bool {
  v.iter().all(c => finite(c) && c.abs() <= 1.0) &&
  v.iter().any(c => c.abs() >= 0.5)
}

///|
/// A view as it is drawn.
pub struct ResolvedView {
  /// The design it draws.
  source : UInt64
  /// The model's plane it looks at.
  basis : Plane
  scale : Scale
  hidden : Bool
  style : VisualStyle
  reference_style : VisualStyle
  /// How it draws reference parts.
  reference : ReferenceLook
  tangent_edges : Bool
  line_group : LineGroup
  rotation : Double
  /// The region a detail view shows, on its plane, and whether its outline is drawn round it.
  detail : (Region, Bool)?
  /// The cut of a section view and of a detail of one.
  priv cut : Cut?
  breaks : ViewBreaks?
  /// The flat pattern it draws in place of the bodies.
  flat : FlatOf?
}

///|
/// The sine and cosine of a view's turn, exact at the quarter turns.
fn turn_sin_cos(degrees : Double) -> (Double, Double) {
  if degrees == 0.0 {
    (0.0, 1.0)
  } else if degrees == 90.0 {
    (1.0, 0.0)
  } else if degrees == 180.0 {
    (0.0, -1.0)
  } else if degrees == 270.0 {
    (-1.0, 0.0)
  } else {
    // Rust's `to_radians`.
    @det.sin_cos(degrees * (PI / 180.0))
  }
}

///|
/// Its basis turned on paper by its rotation: what its picture is drawn through.
pub fn ResolvedView::drawn(self : ResolvedView) -> Plane {
  if self.rotation == 0.0 {
    return self.basis
  }
  let (sin, cos) = turn_sin_cos(self.rotation)
  let { origin, x, y, } = self.basis
  { origin, x: x.scale(cos) - y.scale(sin), y: x.scale(sin) + y.scale(cos), }
}

///|
/// View `id` as it is drawn: its basis folded down its chain of parents, and each setting from the
/// nearest view that gives it, then its sheet, the drawing and the default.
pub fn Drawing::resolve(
  self : Drawing,
  id : UInt64,
) -> ResolvedView raise DrawingError {
  let chain = self.chain(id)
  for view in chain {
    if view.not_yet is [what, ..] {
      raise NotYet(what)
    }
  }
  let (source, start, flat) = match chain[chain.length() - 1].kind {
    Base(source, start) => (source, start, None)
    Flat(source, of) if chain.length() == 1 => (source, of.basis(), Some(of))
    Flat(_, _) =>
      raise Invalid("not supported yet: a view made from a flat pattern view")
    _ => raise Invalid("view \{encode_id(id)} has no base view")
  }
  let mut basis = start
  let mut cut = None
  for i = chain.length() - 2; i >= 0; i = i - 1 {
    basis = match chain[i].kind {
      Projected(_, side) => projected_basis(basis, side, self.projection)
      Pictorial(_, right, up, axonometry) =>
        pictorial_basis(basis, right, up, self.projection, axonometry)
      Auxiliary(_, toward) => auxiliary_basis(basis, toward, self.projection)
      Looking(_, look) => looking_basis(basis, look)
      Section(_, line) => {
        // Views projected from it show their parts whole.
        if i == 0 || (i == 1 && chain[0].kind is Detail(_, _, _)) {
          cut = Some({ line, parent: basis, plane: line.first_plane(basis), })
        }
        line.basis(basis)
      }
      Base(_, _) | Detail(_, _, _) | Flat(_, _) => basis
    }
  }
  let scale = self.scale_of(id)
  let style = self.style_of(id)
  let reference_style = chain
    .iter()
    .filter_map(v => v.reference_style)
    .head()
    .unwrap_or(Visible)
  let detail = match chain[0].kind {
    Detail(_, region, border) => Some((region.checked(), border))
    _ => None
  }
  let line_group = match chain.iter().filter_map(v => v.line_group).head() {
    Some(group) => group
    None =>
      match self.sheet(chain[0].sheet) {
        Some({ line_group: Some(group), .. }) => group
        _ => self.line_group
      }
  }
  let tangent_edges = match
    chain.iter().filter_map(v => v.tangent_edges).head() {
    Some(on) => on
    None => self.tangent_edges.unwrap_or(false)
  }
  {
    source,
    basis,
    scale,
    hidden: style.draws_hidden(),
    style,
    reference_style,
    reference: {
      hidden: reference_style.draws_hidden(),
      hides_model: chain
      .iter()
      .filter_map(v => v.reference_hides_model)
      .head()
      .unwrap_or(false),
      shown_percent: chain[0].reference_shown_percent,
    },
    tangent_edges,
    line_group,
    rotation: chain[0].rotation,
    detail,
    cut,
    breaks: chain[0].breaks,
    flat,
  }
}

///|
/// The scale view `id` is drawn at: the nearest its chain of parents gives, else its base view's
/// sheet's.
fn Drawing::scale_of(self : Drawing, id : UInt64) -> Scale raise DrawingError {
  let chain = self.chain(id)
  match chain.iter().filter_map(v => v.scale).head() {
    Some(scale) => scale
    None =>
      match self.sheet(chain[chain.length() - 1].sheet) {
        Some({ scale: Some(scale), .. }) => scale
        _ => raise Invalid("view \{encode_id(id)} has no scale")
      }
  }
}

///|
/// How view `id` draws the model: as the nearest of it and its parents that says.
pub fn Drawing::style_of(
  self : Drawing,
  id : UInt64,
) -> VisualStyle raise DrawingError {
  self.chain(id).iter().filter_map(v => v.style).head().unwrap_or(Visible)
}

///|
/// Where the middle of view `id` is on its sheet.
pub fn Drawing::view_centre(
  self : Drawing,
  id : UInt64,
) -> Vec2 raise DrawingError {
  let chain = self.chain(id)
  let mut centre = vec2(0.0, 0.0)
  for i = chain.length() - 1; i >= 0; i = i - 1 {
    let view = chain[i]
    centre = match (view.place, view.kind) {
      (At(p), _) => p
      (Aligned(along), Projected(_, side)) => side.on_free_axis(centre, along)
      _ =>
        raise Invalid(
          "\{view.kind.name()} view \{encode_id(view.id)} isn't placed at a point",
        )
    }
  }
  centre
}

///|
/// Whether a view's label names it: it stands apart from its projection place, or is turned.
fn View::needs_letter(self : View) -> Bool {
  (self.rotation != 0.0 && !(self.kind is Flat(_, _))) ||
  (match self.kind {
    Projected(_, _) => self.place is At(_)
    Section(_, _) | Auxiliary(_, _) | Looking(_, _) | Detail(_, _, _) => true
    Base(_, _) | Pictorial(_, _, _, _) | Flat(_, _) => false
  })
}

///|
/// What view `id`'s label reads, a line for each part shown: its words and letter with its turn,
/// its name, and its scale when that isn't its sheet's. None when it has no label to show.
fn Drawing::label_text(self : Drawing, id : UInt64) -> String? {
  guard self.view(id) is Some(view) &&
    view.needs_letter() &&
    view.label is Some(label) &&
    label.shown else {
    return None
  }
  let after = (words : String, what : String) => {
    if words.is_empty() {
      what
    } else {
      "\{words} \{what}"
    }
  }
  let section = view.kind is Section(_, _)
  let named = if section {
    "\{label.letter}-\{label.letter}"
  } else {
    label.letter
  }
  let words = if section && label.words == "VIEW" { "" } else { label.words }
  let first = []
  if label.show_letter {
    first.push(after(words, named))
  }
  if view.rotation != 0.0 && !(view.kind is Flat(_, _)) {
    let turn = fixed(view.rotation, 2)
    let turn = turn.trim_end(chars="0").trim_end(chars=".").to_owned()
    first.push("\{turn}°")
  }
  let lines = []
  if !first.is_empty() {
    lines.push(first.join(" "))
  }
  if !label.name.is_empty() {
    lines.push(label.name)
  } else if !view.name.is_empty() {
    lines.push(view.name)
  }
  let scale : Scale? = Some(self.scale_of(id)) catch { _ => None }
  if label.show_scale &&
    scale is Some(scale) &&
    self.sheet_scale(view.sheet) != Some(scale) {
    lines.push(after(label.scale_words, "\{scale}"))
  }
  if lines.is_empty() {
    None
  } else {
    Some(lines.join("\n"))
  }
}

///|
/// How high a view's label stands: by the drawing's standard, or that of its first sheet's size.
fn Drawing::label_cap(self : Drawing) -> Double {
  let asme = match given(self.record, "gdt_standard") {
    Some(String(standard)) => standard == "asme_y14_5_2018"
    _ => !self.sheets[0].paper.is_iso_a()
  }
  if asme {
    6.0
  } else {
    5.0
  }
}

///|
/// Whether it is an A0 to A5 sheet.
fn Paper::is_iso_a(self : Paper) -> Bool {
  self.size is Standard("a0" | "a1" | "a2" | "a3" | "a4" | "a5")
}

///|
/// Where a sheet's views belong: its drawing space, off its title block.
pub struct Room {
  space : Aabb2
  block : Aabb2?
}

///|
/// A sheet's border as it is laid out: with the fields its standard asks for, when they fit.
pub fn Drawing::layout(
  self : Drawing,
  sheet : Sheet,
) -> SheetLayout? raise DrawingError {
  guard sheet.border is Some(base) else { return None }
  let own = base.layout(sheet.paper)
  if sheet.saved_zones || !base.zone_labels {
    return Some(own)
  }
  guard self.zones is Some((cap, least, strip, tight)) else { return Some(own) }
  let border = { ..base, zone_cap: cap, zone_min_cap: least, }
  let (left, right, top, bottom) = base.laid_out()
  let extra = fmax(strip - base.grid_border, 0.0)
  let preferred = {
    ..border,
    margins: (left + extra, right + extra, top + extra, bottom + extra),
    filing_margin: false,
    grid_border: strip,
  }
  for candidate in [preferred, { ..border, grid_border: tight, }] {
    try {
      let placed = candidate.layout(sheet.paper)
      if sheet.title_block is Some(block) {
        ignore(block.outline(placed))
      }
      placed
    } catch {
      _ => ()
    } noraise {
      placed => return Some(placed)
    }
  }
  Some(border.layout(sheet.paper))
}

///|
pub fn Drawing::room(self : Drawing, sheet : Sheet) -> Room raise DrawingError {
  match (self.layout(sheet), sheet.title_block) {
    (Some(layout), Some(block)) =>
      { space: layout.drawing_border, block: Some(block.outline(layout)), }
    (Some(layout), None) => { space: layout.drawing_border, block: None, }
    (None, Some(_)) =>
      raise Invalid("its title block sits on a drawing border, and it has none")
    (None, None) =>
      {
        space: { min: vec2(0.0, 0.0), max: sheet.paper.size_mm(), },
        block: None,
      }
  }
}

///|
/// The drawing as a design stores it, with its id first: what it is on has been told
/// (`with_old_names_marked`).
pub fn Drawing::to_json(self : Drawing) -> Json {
  let out : Map[String, Json] = Map([("id", id_json(self.id))])
  let record = self.record.copy()
  put_aside(record)
  for key in record_fields {
    if record.get(key) is Some(value) {
      // A list with nothing in it isn't written, but for the designs drawn.
      let empty = match value {
        Array(items) => items.is_empty()
        Object(fields) => fields.is_empty()
        _ => false
      }
      if empty && key != "sources" {
        continue
      }
      out[key] = value
    }
  }
  Json::object(out)
}
