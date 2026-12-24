// The step to format 62 for what is picked on sheets: their edges and faces were saved by the
// sheet's own names, and are by the model's since. Ported from
// `crates/doc/src/format/v62/sheet-edge-names.rs` and `sheet-face-names.rs`, whose notes say which
// names are left as they are.

///|
/// How deep a flange stands on flanges before it, at most, whose names are followed.
const FLANGE_DEPTH = 64

///|
const MAX_LINE_CHECKS = 20000000

///|
/// The features that make a sheet, and of them those that convert a body.
let sheet_makers : Array[String] = [
  "sheet_base", "sheet_contour", "sheet_convert", "sheet_recognize", "sheet_surface_convert",
]

///|
fn converts_to_sheet(f : Map[String, Json]) -> Bool {
  ["sheet_convert", "sheet_recognize", "sheet_surface_convert"].contains(
    text_at(f, "type"),
  )
}

///|
/// Whether the feature may copy a body, and a sheet with it.
fn copies_bodies(f : Map[String, Json]) -> Bool {
  match text_at(f, "type") {
    "pattern" | "mirror" => true
    "move" => is_true(f, "copy")
    _ => false
  }
}

///|
/// A straight line of a sketch, with its ends.
priv struct SketchLine {
  id : String
  ends : ((Double, Double), (Double, Double))?
}

///|
/// The lines of the sketch `id` that are no construction lines.
fn sketch_lines(
  features : Array[Map[String, Json]],
  id : UInt64,
) -> Array[SketchLine] {
  guard features
    .iter()
    .find_first(f => {
      text_at(f, "type") == "sketch" && id_at(f, "id") == Some(id)
    })
    is Some(f) &&
    fields_at(f, "sketch") is Some(sketch) else {
    return []
  }
  let points = items_at(sketch, "points")
  let end = (c : Map[String, Json], name : String) => {
    guard whole(c.get(name)) is Some(i) &&
      i < points.length().to_uint64() &&
      points[i.to_int()]
      is Object({ "pos": Array([Number(x, ..), Number(y, ..), ..]), .. }) else {
      None
    }
    Some((x, y))
  }
  let out = []
  for c in items_at(sketch, "curves") {
    if c is Object(c) &&
      text_at(c, "type") == "line" &&
      !is_true(c, "construction") &&
      c.get("id") is Some(String(id)) {
      let ends = match (end(c, "a"), end(c, "b")) {
        (Some(a), Some(b)) => Some((a, b))
        _ => None
      }
      out.push({ id, ends })
    }
  }
  out
}

///|
/// Whether both points lie on the line through `s` and `e`.
fn in_line(
  p : (Double, Double),
  q : (Double, Double),
  s : (Double, Double),
  e : (Double, Double),
) -> Bool {
  let (tx, ty) = (e.0 - s.0, e.1 - s.1)
  let size = (tx * tx + ty * ty).sqrt()
  let off = (p : (Double, Double)) => {
    ((p.0 - s.0) * ty - (p.1 - s.1) * tx).abs() / size
  }
  off(p) < 1.0e-6 && off(q) < 1.0e-6
}

///|
/// The features of a design and the sheets they made, as the step reads them.
priv struct OldSheets {
  features : Array[Map[String, Json]]
  /// The base flange of each body whose name it alone keeps and nothing converts, by its place.
  bases : Map[String, Int32]
  /// The one base flange before each feature, where it made every sheet before it.
  sole : Array[Int32?]
  /// The lines of each base flange's sketch, and whether a line has no other in line with it.
  lines : Map[UInt64, Array[SketchLine]]
  alone : Map[(UInt64, String), Bool]
  mut checks : Int32
}

///|
fn OldSheets::of(features : Array[Map[String, Json]]) -> OldSheets {
  let keepers : Map[String, Int32?] = Map([])
  let converted : Set[String] = Set([])
  let sole = []
  let mut makers = 0
  let mut first = None
  let mut copied = false
  for i, f in features {
    sole.push(
      if makers == 1 &&
        !copied &&
        first is Some(m) &&
        text_at(features[m], "type") == "sheet_base" {
        first
      } else {
        None
      },
    )
    for name in items_at(f, "body_names") {
      if name is String(name) {
        match keepers.get(name) {
          None => keepers[name] = Some(i)
          Some(Some(k)) if k == i => ()
          _ => keepers[name] = None
        }
      }
    }
    if converts_to_sheet(f) && f.get("body") is Some(String(body)) {
      converted.insert(body)
    }
    if sheet_makers.contains(text_at(f, "type")) {
      makers += 1
      if first is None {
        first = Some(i)
      }
    }
    copied = copied || copies_bodies(f)
  }
  let bases = Map([])
  for name, keeper in keepers {
    if name != "" &&
      !converted.contains(name) &&
      keeper is Some(i) &&
      text_at(features[i], "type") == "sheet_base" {
      bases[name] = i
    }
  }
  { features, bases, sole, lines: Map([]), alone: Map([]), checks: 0, }
}

///|
/// The base flange of the sheet whose edges the feature at `at` picked.
fn OldSheets::base_of(self : OldSheets, at : Int32) -> Int32? {
  let body = text_at(self.features[at], "body")
  if body != "" && self.bases.get(body) is Some(i) {
    return Some(i)
  }
  self.sole[at]
}

///|
/// Whether `line` is in the sketch, and no other in line with it: then its name says which edge.
fn OldSheets::is_alone(
  self : OldSheets,
  sketch : UInt64,
  line : String,
) -> Bool raise DesignError {
  if self.alone.get((sketch, line)) is Some(known) {
    return known
  }
  let lines = self.lines.get_or_init(sketch, () => {
    sketch_lines(self.features, sketch)
  })
  let alone = {
    guard lines.iter().find_first(l => l.id == line && l.ends is Some(_))
      is Some({ ends: Some((a, b)), .. }) &&
      (b.0 - a.0).abs() + (b.1 - a.1).abs() > 1.0e-9 else {
      false
    }
    self.checks += lines.length()
    if self.checks > MAX_LINE_CHECKS {
      raise Invalid("too many sheet edge comparisons during format upgrade")
    }
    !lines.any(other => {
      other.id != line &&
      other.ends is Some((c, d)) &&
      (in_line(c, d, a, b) || in_line(a, b, c, d))
    })
  }
  self.alone[(sketch, line)] = alone
  alone
}

///|
/// The model's names for the rim and the cap that meet at the edge the sheet of base flange `base`
/// named `name`, as the feature at `at` saved it.
fn OldSheets::faces(
  self : OldSheets,
  base : (UInt64, UInt64),
  name : String,
  at : Int32,
  depth : Int32,
) -> (String, String)? raise DesignError {
  guard name.rev_find(":") is Some(cut) && depth <= FLANGE_DEPTH else {
    return None
  }
  let edge = name[:cut].to_owned()
  let side = name[cut + 1:].to_owned()
  guard side is ("top" | "bottom") else { return None }
  let (b, sketch) = base
  if edge.has_prefix("base:") {
    let line = edge[5:].to_owned()
    return if self.is_alone(sketch, line) {
      Some(("F\{b}:side:\{line}", "F\{b}:\{side}"))
    } else {
      None
    }
  }
  guard edge.find(":") is Some(cut) &&
    edge[:cut] is ['F', .. tag] &&
    tag.find(".") is Some(dot) &&
    digits(tag[:dot]) is Some(f) &&
    digits(tag[dot + 1:]) is Some(k) else {
    return None
  }
  // The end rims are named from the bend's anchor, which runs the edge the other way.
  let rim = match edge[cut + 1:] {
    "far" => "far"
    "side0" => "end1"
    "side1" => "end0"
    _ => return None
  }
  guard self.features.search_by(x => id_at(x, "id") == Some(f)) is Some(made) &&
    made < at else {
    return None
  }
  let feature = self.features[made]
  if self.base_of(made) is Some(i) && id_at(self.features[i], "id") != Some(b) {
    return None
  }
  // Its flange `k` is on its own edge `k` where each edge up to it makes one.
  let edges = items_at(feature, "edges")
  guard k < edges.length().to_uint64() else { return None }
  let k = k.to_int()
  let one_each = match text_at(feature, "type") {
    "sheet_hem" => true
    "sheet_flange" =>
      edges[:k + 1].all(e => {
        !(e is Object({ "segments": Array([_, ..]), .. }))
      })
    _ => false
  }
  guard one_each &&
    items_at(feature, "edge_names").get(k) is Some(String(picked)) &&
    self.faces(base, picked, made, depth + 1) is Some((on, _)) else {
    return None
  }
  Some(("F\{f}:\{rim}:\{on}", "F\{f}:\{side}:\{on}"))
}

///|
fn digits(text : StringView) -> UInt64? {
  if text.is_empty() || text.length() > 15 {
    return None
  }
  let mut n = 0UL
  for c in text {
    guard c is ('0'..<='9') else { return None }
    n = n * 10 + (c.to_int() - 48).to_uint64()
  }
  Some(n)
}

///|
/// The edges flanges and hems are on.
fn sheet_edges_by_the_model(
  root : Map[String, Json],
  _ : UInt32,
) -> Unit raise DesignError {
  let features = features_of(root)
  if !features.any(f => is_bend(f)) {
    return
  }
  let sheets = OldSheets::of(features)
  // All are read before any is written: a flange's name follows that of what it stands on.
  let renamed = []
  for i, f in features {
    guard is_bend(f) && sheets.base_of(i) is Some(b) else { continue }
    guard id_at(features[b], "id") is Some(id) &&
      whole(features[b].get("sketch")) is Some(sketch) else {
      continue
    }
    for k, name in items_at(f, "edge_names") {
      if name is String(name) &&
        sheets.faces((id, sketch), name, i, 0) is Some((rim, cap)) {
        let name = if rim.lexical_compare(cap) <= 0 {
          "\{rim}|\{cap}"
        } else {
          "\{cap}|\{rim}"
        }
        renamed.push((f, k, name))
      }
    }
  }
  for one in renamed {
    let (f, k, name) = one
    items_at(f, "edge_names")[k] = Json::string(name)
  }
}

///|
fn is_bend(f : Map[String, Json]) -> Bool {
  text_at(f, "type") is ("sheet_flange" | "sheet_hem") &&
  f.get("edge_names") is Some(Array(_))
}

///|
/// What made the first panel of a sheet: a base flange with its sketch's lines, or a conversion
/// and the model's name of the face it kept.
priv enum FirstPanel {
  Flange(UInt64, Set[String])
  Converted(UInt64, String)
}

///|
fn FirstPanel::of(
  f : Map[String, Json],
  features : Array[Map[String, Json]],
) -> FirstPanel? {
  guard id_at(f, "id") is Some(id) && whole(f.get("sketch")) is Some(sketch) else {
    return None
  }
  Some(
    Flange(
      id,
      Set::from_iter(sketch_lines(features, sketch).iter().map(l => l.id)),
    ),
  )
}

///|
/// Whether a base flange picked one profile, and so makes one sheet.
fn picks_one_profile(f : Map[String, Json]) -> Bool {
  guard fields_at(f, "profiles") is Some(p) else { return false }
  match text_at(p, "type") {
    "indices" =>
      items_at(p, "indices") is [first, ..] &&
      items_at(p, "indices").all(i => i == first)
    "curves" => items_at(p, "loops").length() == 1
    "points" => items_at(p, "points").length() == 1
    _ => false
  }
}

///|
/// The faces of sheets that sketches, planes and features are on.
fn sheet_faces_by_the_model(
  root : Map[String, Json],
  _ : UInt32,
) -> Unit raise DesignError {
  let features = features_of(root)
  if !features.any(f => sheet_makers.contains(text_at(f, "type"))) {
    return
  }
  let keepers : Map[String, Array[Map[String, Json]]] = Map([])
  let conversions : Map[String, Array[Map[String, Json]]] = Map([])
  for f in features {
    for name in items_at(f, "body_names") {
      if name is String(name) {
        keepers.get_or_init(name, () => []).push(f)
      }
    }
    if text_at(f, "type") == "sheet_convert" &&
      f.get("body") is Some(String(body)) {
      conversions.get_or_init(body, () => []).push(f)
    }
  }
  let is_base = (f : Map[String, Json]) => text_at(f, "type") == "sheet_base"
  let panels : Map[String, FirstPanel] = Map([])
  // Many bodies may be of one base flange.
  let flanges : Map[UInt64, FirstPanel?] = Map([])
  for body, kept in keepers {
    if kept is [f] &&
      is_base(f) &&
      !conversions.contains(body) &&
      id_at(f, "id") is Some(id) &&
      flanges.get_or_init(id, () => FirstPanel::of(f, features)) is Some(panel) {
      panels[body] = panel
    }
  }
  for body, by in conversions {
    if by is [f] &&
      !keepers.get(body).unwrap_or([]).any(is_base) &&
      !items_at(f, "bends").is_empty() &&
      id_at(f, "id") is Some(id) &&
      items_at(f, "face_names") is [String(face), ..] &&
      face != "" &&
      !face.has_prefix("?") {
      panels[body] = Converted(id, face)
    }
  }
  // The one sheet of a design whose features don't keep their bodies' names yet.
  let sole = match
    features.filter(f => sheet_makers.contains(text_at(f, "type"))) {
    [f] if is_base(f) &&
      picks_one_profile(f) &&
      !features.any(copies_bodies) &&
      items_at(f, "body_names").all(n => n is String("")) =>
      FirstPanel::of(f, features)
    _ => None
  }
  if panels.is_empty() && sole is None {
    return
  }
  let rename = (name : String) => {
    guard name.has_prefix("sheet:") &&
      name.rev_find(":") is Some(last) &&
      last > 6 &&
      name[6:last].rev_find(":") is Some(cut) else {
      None
    }
    let body = name[6:6 + cut].to_owned()
    let side = name[last + 1:].to_owned()
    guard body != "" && side != "" && name[6 + cut + 1:last] == "base" else {
      None
    }
    let panel = match panels.get(body) {
      Some(panel) => Some(panel)
      None =>
        if keepers.contains(body) || conversions.contains(body) {
          None
        } else {
          sole
        }
    }
    match (panel, side) {
      (Some(Flange(id, _)), "top" | "bottom") => Some("F\{id}:\{side}")
      (Some(Flange(id, lines)), _) =>
        if side.has_prefix("rim.") && lines.contains(side[4:].to_owned()) {
          Some("F\{id}:side:\{side[4:]}")
        } else {
          None
        }
      (Some(Converted(_, face)), "bottom") => Some(face)
      (Some(Converted(id, face)), "top") => Some("F\{id}:bottom:\{face}")
      _ => None
    }
  }
  rename_faces(Json::object(root), rename, 0)
}

///|
/// Every saved name of a face through `rename`: the `name` of a face picked at a point, and a
/// feature's `face_names`.
fn rename_faces(
  value : Json,
  rename : (String) -> String?,
  depth : Int32,
) -> Unit raise DesignError {
  if depth > 128 {
    raise Invalid("damaged design: nested too deeply")
  }
  let one = (value : Json) => {
    match value {
      String(name) => rename(name).map_or(value, name => Json::string(name))
      _ => value
    }
  }
  match value {
    Object(fields) => {
      let picked = text_at(fields, "type") == "face" && fields.contains("at")
      for key in fields.keys().collect() {
        guard fields.get(key) is Some(inner) else { continue }
        match (key, inner) {
          ("name", _) if picked => fields[key] = one(inner)
          ("face_names", Array(names)) =>
            for i, name in names {
              names[i] = one(name)
            }
          _ => rename_faces(inner, rename, depth + 1)
        }
      }
    }
    Array(items) =>
      for item in items {
        rename_faces(item, rename, depth + 1)
      }
    _ => ()
  }
}
