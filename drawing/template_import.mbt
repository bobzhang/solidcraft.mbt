// Ported from crates/engine/src/cmd/drawing_template_import.rs: another program's sheet format, an
// SVG file, as a template. Its page is the template's one sheet, its lines one fixed sketch and its
// texts notes, all the sheet's format.

///|
/// How close two ends must be to become one point, in millimetres.
const FORMAT_JOIN : Double = 1.0e-6

///|
/// Where an imported template's ids come from: one file always gives the same template.
const IMPORT_SEED : UInt64 = 15643

///|
/// How close a page must be to a standard size to take it, in millimetres.
const PAPER_MATCH : Double = 2.0

///|
/// The standard sizes in the order they are tried.
let paper_names : ReadOnlyArray[String] = [
  "a0", "a1", "a2", "a3", "a4", "a5", "letter", "legal", "ansi_a", "ansi_b", "ansi_c",
  "ansi_d", "ansi_e", "ansi_f", "arch_a", "arch_b", "arch_c", "arch_d", "arch_e",
  "arch_e1", "a0x2", "a0x3", "a1x3", "a1x4", "a2x3", "a2x4", "a2x5", "a3x3", "a3x4",
  "a3x5", "a3x6", "a3x7", "a4x3", "a4x4", "a4x5", "a4x6", "a4x7", "a4x8", "a4x9",
]

///|
/// A text of the file that is marked as a field: what it reads from now on, the cell of the built-in
/// title block of that name or a property of the drawing. One with neither keeps its text.
#derive(Eq, @debug.Debug)
pub struct ImportedField {
  name : String
  text : String
  cell : String?
  property : String?
}

///|
/// A template read from a sheet format, and what is to be told of it: how many curves and texts it
/// has, its fields, and what was left out, each kind with its count.
pub struct ImportedTemplate {
  template : Drawing
  paper : Paper
  curves : Int32
  texts : Int32
  fields : Array[ImportedField]
  left_out : Array[(String, Int32)]
}

///|
/// A field's name as a key: lower case, each run of anything but letters and digits one underscore.
fn field_key(name : String) -> String {
  let out = StringBuilder()
  let mut gap = false
  for c in name {
    // Letters of other alphabets belong to no name that is looked for.
    if c.is_ascii_alphabetic() || c.is_numeric() || c > '\u{7f}' {
      if gap && !out.is_empty() {
        out.write_char('_')
      }
      gap = false
      out.write_char(c)
    } else {
      gap = true
    }
  }
  if out.is_empty() {
    "field"
  } else {
    out.to_string().to_lower()
  }
}

///|
/// The drawing property a field reads.
fn property_named(name : String) -> String? {
  let key = field_key(name)
  ["project", "description", "license"].iter().find_first(k => k == key)
}

///|
/// The cell of the built-in title block a field stands for, by its own name or a common other one,
/// and what it reads. None for a cell that reads nothing.
fn cell_named(name : String) -> (String, Json)? {
  let key = field_key(name)
  let cell = match key {
    "drawing_title" | "part_name" => "title"
    "drawing_number" | "drawing_no" | "dwg_no" | "dwg_number" | "part_number" =>
      "identification_number"
    "author" | "designed_by" | "drawn_by" => "created_by"
    "checked_by" => "approved_by"
    "date" => "date_of_issue"
    "sheet_no" | "sheet_number" => "sheet"
    "weight" => "mass"
    "company" | "organization" => "legal_owner"
    "rev" => "revision"
    other => other
  }
  guard default_block() is Object({ "cells": Array(cells), .. }) else {
    return None
  }
  for one in cells {
    if one
      is Object(
        {
          "name": String(own),
          "kind": Object({ "text": Object({ "content": content, .. }), .. }),
          ..
        },
      ) &&
      own == cell {
      guard content is Array(parts) &&
        parts.any(part => part is Object({ "field": _, .. })) else {
        return None
      }
      return Some((cell, content))
    }
  }
  None
}

///|
/// The sheet a page takes: the standard size close to it, lying as it does, or a size of its own.
fn paper_of(page : Vec2) -> Paper {
  let portrait = page.y > page.x
  let (short, long) = (fmin(page.x, page.y), fmax(page.x, page.y))
  for name in paper_names {
    if paper_size(name) is Some((a, b, _)) &&
      (a - short).abs() <= PAPER_MATCH &&
      (b - long).abs() <= PAPER_MATCH {
      return { size: Standard(name), portrait, }
    }
  }
  { size: Custom(page.x, page.y), portrait, }
}

///|
/// Read another program's sheet format, an SVG file, as a template called `name`, which is the file's
/// name without its ending. A text marked as a field (`data-field`, or FreeCAD's `freecad:editable`)
/// fills in where it stands. Turned texts and single points are left out, and told.
pub fn import_template(
  file : BytesView,
  name : String,
) -> ImportedTemplate raise DrawingError {
  let (text, read) = try {
    let text = @svg.text_of(file)
    (text, @svg.read_template(text))
  } catch {
    Invalid(why) => raise Invalid(why)
  }
  guard read.drawing.sheet is Some((low, high)) else {
    ignore(text)
    raise Invalid(
      "the SVG gives its page no width and height or viewBox, so there is no sheet size to take",
    )
  }
  let paper = paper_of(high - low)
  let left_out : Array[(String, Int32)] = []
  let skip = (kind : String, count : Int32) => {
    if count > 0 {
      match left_out.search_by(one => one.0 == kind) {
        Some(i) => left_out[i] = (kind, left_out[i].1 + count)
        None => left_out.push((kind, count))
      }
    }
  }
  let names = Map(read.fields)
  let lines = []
  let words : Array[(Vec2, Double, String, String?)] = []
  for i, g in read.drawing.geoms {
    match g {
      Point(_) => skip("point", 1)
      Text(text~, at~, height~, angle~) => {
        let text = String::from_iter(text.iter().filter(c => !is_control(c)))
        let field = names.get(i)
        // A blank field is kept when it fills in.
        let fills = field is Some(name) &&
          (cell_named(name) is Some(_) || property_named(name) is Some(_))
        if text.trim().is_empty() && !fills {
          skip("empty text", 1)
        } else if @utf8.encode(text).length() > MAX_PROPERTY_TEXT {
          skip("text over 4096 bytes", 1)
        } else if !(height >= 0.5 && height <= 100.0) {
          skip("text too small or large to print", 1)
        } else if @det.sin(angle).abs() > 1.0e-6 || @det.cos(angle) < 0.0 {
          // A note has no angle.
          skip("turned text", 1)
        } else if words.length() >= MAX_NOTES {
          skip("text over the most notes a drawing may have", 1)
        } else {
          // A note stands on the middle of its capitals, the file's text on its baseline.
          words.push((at - low + vec2(0.0, height / 2.0), height, text, field))
        }
      }
      line => lines.push(line)
    }
  }
  let sketch = @sketch.Sketch::new()
  let (curves, _) = @sketchfile.add_geometry(
    sketch,
    lines,
    p => p - low,
    1.0,
    FORMAT_JOIN,
  ) catch {
    e => raise Invalid(@sketchfile.said(e))
  }
  skip("curve", lines.length() - curves.length())
  skip("text after its first run", read.unread)
  for i in 0..<sketch.points.length() {
    sketch.points[i] = { ..sketch.points[i], fixed: true, }
  }
  for i in 0..<sketch.curves.length() {
    sketch.curves[i] = { ..sketch.curves[i], fixed: true, }
  }
  guard built_in_template("iso-a3-part") is Some(start) else {
    raise Invalid("no built-in template to start from")
  }
  let sheet = start.sheets[0].id
  let ids = IdSource::seeded(IMPORT_SEED)
  let used = Set::from_iter([start.id, sheet].iter())
  let next = () => {
    let id = ids.next(used)
    used.insert(id)
    id
  }
  let sketches : Array[Json] = if curves.is_empty() {
    []
  } else {
    [
      {
        "id": id_json(next()),
        "owner": { "sheet": id_json(sheet) },
        "name": "Sheet format",
        "sketch": sketch.to_json(),
        "format": true,
      },
    ]
  }
  let fields = []
  let properties : Map[String, Json] = Map([])
  let notes : Array[Json] = words.map(word => {
    let (at, cap, text, field) = word
    let plain : Json = [{ "text": Json::string(text) }]
    let content = match field {
      None => plain
      Some(name) => {
        let (content, cell, property) : (Json, String?, String?) = match
          cell_named(name) {
          Some((cell, content)) => (content, Some(cell), None)
          None =>
            match property_named(name) {
              Some(key) => {
                // Of two texts of one name the first says what the property starts as.
                if !properties.contains(key) && !text.trim().is_empty() {
                  properties[key] = Json::string(text)
                }
                let field : Json = {
                  "field": {
                    "source": "drawing",
                    "key": Json::string("properties." + key),
                    "format": { "unit": Json::null(), "decimals": Json::null() },
                  },
                }
                ([field], None, Some(key))
              }
              None => (plain, None, None)
            }
        }
        fields.push({ name, text, cell, property, })
        content
      }
    }
    (
      {
        "id": id_json(next()),
        "anchor": { "sheet": id_json(sheet) },
        "at": [number(at.x), number(at.y)],
        "content": content,
        "cap_mm": number(cap),
        "align": "left",
        "format": true,
      } : Json)
  })
  guard sheet_json(sheet, start.sheets[0].name, paper, None, 0UL, false)
    is Object(page) else {
    raise Invalid("the built-in template has no sheet")
  }
  page["documents"] = Json::null()
  let short = String::from_iter(name.iter().take(100))
  let (made, _) = start
    .with_fields([
      ("name", Json::string(short)),
      ("sheets", [Json::object(page)]),
      ("sketches", Json::array(sketches)),
      ("notes", Json::array(notes)),
    ])
    .set_properties(properties)
  ignore(made.sheet_sketches())
  made.check_template()
  {
    template: made,
    paper,
    curves: curves.length(),
    texts: notes.length(),
    fields,
    left_out,
  }
}
