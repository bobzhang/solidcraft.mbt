// The changes of a drawing that write on its views and sheets: centre marks and lines, notes,
// parts lists, revisions and balloons; and the bill of materials.

///|
/// The drawing changed as `what` says, or None when it isn't one of these changes. The id of what
/// was made goes to `made`.
fn marked(
  s : Session,
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
  ids : @drawing.IdSource,
  made : Map[String, Json],
) -> @drawing.Drawing? raise {
  let view = () => asked_id(asked, "view")
  let place = () => {
    guard asked_point(asked) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    at
  }
  let picked = (bodies : @drawing.Bodies) => {
    asked_picks(asked).map(at => {
      guard d.pick(view(), at, bodies) is Some(picked) else {
        raise Unfit("There is no line of the view there.")
      }
      picked
    })
  }
  let told = (key : String, one : (@drawing.Drawing, UInt64)) => {
    made[key] = id_text(one.1)
    one.0
  }
  let subject = () => Ok(subject_of(s)) catch { e => Err(e) }
  let overshoot = match asked.get("overshoot") {
    Some(Number(n, ..)) => n
    _ => 2.0
  }
  let next = match what {
    "centres" => {
      let bodies = bodies_to_draw(s)
      let (next, new) = d.add_centres(
        view(),
        picked(bodies),
        overshoot,
        bodies,
        ids,
      )
      made["centres"] = Json::array(new.map(id_text))
      next
    }
    "centre_line" => {
      let bodies = bodies_to_draw(s)
      guard picked(bodies) is [from, to] else {
        raise Unfit("A centre line needs two points.")
      }
      told(
        "centre",
        d.add_centre_line(view(), from, to, overshoot, bodies, ids),
      )
    }
    "set_centre" =>
      d.set_overshoot(
        asked_id(asked, "centre"),
        overshoot,
        end?=asked_whole(asked, "end"),
      )
    "remove_centre" => d.remove_centre(asked_id(asked, "centre"))
    "automatic_marks" =>
      d.set_automatic_marks(view(), asked.get("on") is Some(True))
    "leave_out_mark" => {
      let bodies = bodies_to_draw(s)
      guard picked(bodies) is [one] else {
        raise Unfit("Choose one circle of the view.")
      }
      d.leave_out_mark(view(), one, bodies)
    }
    "restore_marks" => d.restore_marks(view())
    "auxiliary" => {
      let bodies = bodies_to_draw(s)
      guard picked(bodies) is [one] else {
        raise Unfit("Choose one straight edge of the view.")
      }
      told(
        "view",
        d.add_auxiliary(
          view(),
          one,
          asked_point(
            Map([("at", asked.get("toward").unwrap_or(Json::null()))]),
          ),
          asked_point(asked),
          bodies,
          ids,
          along=asked.get("along") is Some(True),
        ),
      )
    }
    "remove_sheet" => d.remove_sheet(asked_sheet(d, asked))
    "rename_sheet" =>
      d.rename_sheet(
        asked_sheet(d, asked),
        asked_text(asked, "name").unwrap_or(""),
      )
    "order_sheets" => {
      guard asked.get("sheets") is Some(Array(items)) else {
        raise Unfit("The sheets have no order.")
      }
      d.order_sheets(
        items.map(item => asked_id(Map([("sheet", item)]), "sheet")),
      )
    }
    "note" => {
      let text = asked_text(asked, "text").unwrap_or("")
      let look = asked_look(asked)
      if asked.get("view") is None {
        told(
          "note",
          d.add_sheet_note(asked_sheet(d, asked), place(), text, look, ids),
        )
      } else {
        let bodies = bodies_to_draw(s)
        let picks = if asked.get("picks") is None { [] } else { picked(bodies) }
        told(
          "note",
          d.add_view_note(view(), place(), text, picks, look, bodies, ids),
        )
      }
    }
    "move_note" => d.move_note(asked_id(asked, "note"), place())
    "set_note" =>
      d.set_note(
        asked_id(asked, "note"),
        text?=asked_text(asked, "text"),
        look=asked_look(asked),
      )
    "remove_note" => d.remove_note(asked_id(asked, "note"))
    "parts_list" =>
      told(
        "table",
        d.add_parts_list(
          asked_sheet(d, asked),
          asked_listing(asked),
          subject,
          sheet_letters.val,
          ids,
        ),
      )
    "set_parts_list" =>
      d.set_parts_list(asked_id(asked, "table"), asked_listing(asked))
    "revision_table" =>
      told(
        "table",
        d.add_revision_table(
          asked_sheet(d, asked),
          subject,
          sheet_letters.val,
          ids,
        ),
      )
    "move_table" => d.move_table(asked_id(asked, "table"), place())
    "set_cell" => {
      guard asked_text(asked, "row") is Some(row) &&
        asked_text(asked, "column") is Some(column) else {
        raise Unfit("Choose a cell of the table.")
      }
      d.set_cell(
        asked_id(asked, "table"),
        row,
        column,
        asked_text(asked, "text"),
      )
    }
    "remove_table" => d.remove_table(asked_id(asked, "table"))
    "revision" => told("revision", d.add_revision(asked_revision(asked), ids))
    "set_revision" =>
      d.set_revision(
        asked_id(asked, "revision"),
        asked_revision(asked),
        hidden?=match asked.get("hidden") {
          Some(True) => Some(true)
          Some(False) => Some(false)
          _ => None
        },
      )
    "remove_revision" => d.remove_revision(asked_id(asked, "revision"))
    "revision_tag" =>
      told(
        "tag",
        d.add_revision_tag(
          asked_id(asked, "revision"),
          asked_sheet(d, asked),
          place(),
          ids,
          text?=asked_text(asked, "text"),
        ),
      )
    "move_revision_tag" => d.move_revision_tag(asked_id(asked, "tag"), place())
    "remove_revision_tag" => d.remove_revision_tag(asked_id(asked, "tag"))
    "balloon" => {
      guard picked(bodies_to_draw(s)) is [one] else {
        raise Unfit("Choose one place on a part.")
      }
      let list = if asked.get("table") is None {
        None
      } else {
        Some(asked_id(asked, "table"))
      }
      told("balloon", d.add_balloon(view(), one, place(), ids, list?))
    }
    "move_balloon" => d.move_balloon(asked_id(asked, "balloon"), place())
    "remove_balloon" => d.remove_balloon(asked_id(asked, "balloon"))
    _ => return None
  }
  Some(next)
}

///|
/// How a note looks where the request says it: `cap`, `wrap` and `align`.
fn asked_look(asked : Map[String, Json]) -> @drawing.NoteLook raise Unfit {
  let length = (key : String) => {
    match asked.get(key) {
      Some(Number(n, ..)) => Some(n)
      _ => None
    }
  }
  {
    cap_mm: length("cap"),
    wrap_mm: length("wrap"),
    align: match asked_text(asked, "align") {
      None => None
      Some("left") => Some(Left)
      Some("centre") => Some(Center)
      Some("right") => Some(Right)
      Some(_) => raise Unfit("A note is aligned left, centre or right.")
    },
  }
}

///|
/// What a parts list lists where the request says it: `component` (a number, 0 the design),
/// `levels`, `group`, `fold`, `purchased_contents`, `mass_unit` with `mass_decimals`.
fn asked_listing(asked : Map[String, Json]) -> @drawing.ListLook raise Unfit {
  let flag = (key : String) => {
    match asked.get(key) {
      Some(True) => Some(true)
      Some(False) => Some(false)
      _ => None
    }
  }
  {
    component: asked_component(asked),
    levels: asked_view(asked),
    group: asked_group(asked),
    fold: flag("fold"),
    purchased_contents: flag("purchased_contents"),
    mass: match asked_text(asked, "mass_unit") {
      None => None
      Some("g" | "kg" | "lb" as unit) =>
        Some((unit, asked_whole(asked, "mass_decimals").unwrap_or(2)))
      Some(_) => raise Unfit("A mass is in g, kg or lb.")
    },
  }
}

///|
fn asked_component(asked : Map[String, Json]) -> UInt64? raise Unfit {
  match asked.get("component") {
    None => None
    Some(Number(n, ..)) if n >= 0.0 && n.floor() == n && n <= 9007199254740991.0 =>
      Some(n.to_uint64())
    _ => raise Unfit("There is no such component.")
  }
}

///|
fn asked_view(asked : Map[String, Json]) -> @bom.View? raise Unfit {
  match asked_text(asked, "levels") {
    None => None
    Some(word) => {
      guard @bom.View::parse(word) is Some(view) else {
        raise Unfit("A list is of the levels flat, top or all.")
      }
      Some(view)
    }
  }
}

///|
fn asked_group(asked : Map[String, Json]) -> @bom.Group? raise Unfit {
  match asked_text(asked, "group") {
    None => None
    Some(word) => {
      guard @bom.Group::parse(word) is Some(group) else {
        raise Unfit("Parts are grouped by part_number or definition.")
      }
      Some(group)
    }
  }
}

///|
/// The texts of a revision that the request gives.
fn asked_revision(asked : Map[String, Json]) -> Map[String, String] {
  let texts = Map([])
  for key in ["description", "designer", "checker", "date"] {
    if asked_text(asked, key) is Some(text) {
      texts[key] = text
    }
  }
  if asked_text(asked, "number") is Some(text) {
    texts["revision"] = text
  }
  texts
}

///|
/// Save the item numbers of the parts lists in `now` that `before` doesn't have or lists otherwise,
/// so that what is printed doesn't move when parts are added.
fn number_new_lists(
  s : Session,
  before : Array[@drawing.Drawing],
  now : Array[@drawing.Drawing],
) -> Unit raise {
  for d in now {
    let old = before.iter().find_first(o => o.id == d.id)
    for id in d.parts_list_ids() {
      let request = d.parts_request(id)
      let same = match old {
        Some(old) => (old.parts_request(id) == request) catch { _ => false }
        None => false
      }
      if !same {
        whole_design(s, () => d.keep_numbers(id, s.model))
      }
    }
  }
}

///|
/// After a change, give the parts that are new in a numbered bill of materials their numbers for
/// good. A list that can't be told keeps the numbers it has.
fn record_numbers(s : Session) -> Unit {
  try whole_design(s, () => ignore(@bom.record(s.model))) catch {
    _ => ()
  } noraise {
    _ => ()
  }
}

///|
/// The sheet that `{drawing, sheet}` names as a PDF file, or without `sheet` all of the drawing's.
fn asked_pdf(
  s : Session,
  text : String,
) -> (Bytes, Array[(String, @drawing.SheetPicture)]) raise {
  guard @json.parse(text) is Object(asked) else {
    raise Unfit("Nothing was asked.")
  }
  let d = asked_drawing(s, asked)
  let sheets = if asked.get("sheet") is None {
    d.sheets.map(sheet => sheet.id)
  } else {
    [asked_sheet(d, asked)]
  }
  let pictures = sheets.map(sheet => {
    d.picture(
      sheet,
      () => Ok(bodies_to_draw(s)) catch { e => Err(e) },
      () => Ok(subject_of(s)) catch { e => Err(e) },
      sheet_letters.val,
    )
  })
  // A viewer is asked to print it as large as the paper.
  let file = @drawing.pdf_of(pictures, d.name, actual_size=true)
  let named = pictures.mapi((i, picture) => (sheet_name(d, sheets[i]), picture))
  (file, named)
}

///|
fn sheet_name(d : @drawing.Drawing, sheet : UInt64) -> String {
  for s in d.sheets {
    if s.id == sheet {
      return s.name
    }
  }
  ""
}

///|
/// What a file made of these sheets is without, by sheet, as `drawing_file` answers it: "" when it
/// has everything. In a DXF that is every picture too.
fn file_lacks(
  sheets : Array[(String, @drawing.SheetPicture)],
  dxf~ : Bool,
) -> String {
  let out = []
  for one in sheets {
    let (name, picture) = one
    let what = picture.left_out.copy()
    let pictures = if dxf { picture.scene.pictures() } else { 0 }
    if pictures == 1 {
      what.push("1 picture or shaded view, which a DXF can't hold")
    } else if pictures > 1 {
      what.push("\{pictures} pictures or shaded views, which a DXF can't hold")
    }
    if !what.is_empty() {
      out.push(
        Json::object({
          "sheet": Json::string(name),
          "what": Json::array(what.map(w => Json::string(w))),
        }),
      )
    }
  }
  if out.is_empty() {
    ""
  } else {
    Json::object({ "without": Json::array(out) }).stringify()
  }
}

///|
fn box_json(b : @geom.Aabb2) -> Json {
  Json::array([b.min.x, b.min.y, b.max.x, b.max.y].map(x => number(Some(x))))
}

///|
/// What is written on a sheet, for `drawing_show`: `centres`, `notes`, `tables`, `balloons`,
/// `revisions` and `left_out`.
fn written_on(
  d : @drawing.Drawing,
  picture : @drawing.SheetPicture,
  out : Map[String, Json],
) -> Unit raise {
  out["centres"] = Json::array(
    picture.centres.map(c => {
      Json::object({
        "id": id_text(c.id),
        "view": id_text(c.view),
        "kind": Json::string(c.kind),
        "box": box_json(c.box),
      })
    }),
  )
  // How each note is written, where it says so itself.
  let looks = Map([])
  if d.to_json() is Object({ "notes": Array(notes), .. }) {
    for note in notes {
      if note is Object({ "id": String(id), .. } as fields) {
        looks[id] = fields
      }
    }
  }
  let own = (id : UInt64, key : String) => {
    match looks.get(@drawing.encode_id(id)) {
      Some(fields) => fields.get(key).unwrap_or(Json::null())
      None => Json::null()
    }
  }
  out["notes"] = Json::array(
    picture.notes.map(n => {
      Json::object({
        "cap": own(n.id, "cap_mm"),
        "wrap": own(n.id, "wrap_mm"),
        "align": own(n.id, "align"),
        "id": id_text(n.id),
        "view": match n.view {
          Some(view) => id_text(view)
          None => Json::null()
        },
        "text": Json::string(n.text),
        "fields": Json::boolean(n.fields),
        "box": box_json(n.box),
      })
    }),
  )
  out["tables"] = Json::array(
    picture.tables.map(t => {
      Json::object({
        "id": id_text(t.id),
        "kind": Json::string(t.kind),
        "box": box_json(t.box),
        "rows": Json::array(
          t.rows.map(row => {
            Json::object({
              "key": Json::string(row.key),
              "box": box_json(row.box),
              "cells": Json::array(
                row.cells.map(c => {
                  Json::object({
                    "column": Json::string(c.column),
                    "box": box_json(c.box),
                    "value": match c.replaced {
                      Some(text) => Json::string(text)
                      None => Json::null()
                    },
                    "too_wide": Json::boolean(c.too_wide),
                  })
                }),
              ),
            })
          }),
        ),
      })
    }),
  )
  out["balloons"] = Json::array(
    picture.balloons.map(b => {
      Json::object({
        "id": id_text(b.id),
        "view": id_text(b.view),
        "item": Json::string(b.item),
        "box": box_json(b.box),
      })
    }),
  )
  let issued = d.issued_revisions().map(r => r.id)
  out["revisions"] = Json::array(
    d
    .revision_rows()
    .map(row => {
      let one : Map[String, Json] = Map([
        ("id", id_text(row.id)),
        ("hidden", Json::boolean(row.hidden)),
        ("issued", Json::boolean(issued.contains(row.id))),
      ])
      for key, text in row.texts {
        one[if key == "revision" { "number" } else { key }] = Json::string(text)
      }
      Json::object(one)
    }),
  )
  out["left_out"] = Json::array(picture.left_out.map(w => Json::string(w)))
}

///|
/// The revision tags of a sheet: `id`, `box` and `text`, what is typed in place of the revision.
fn revision_tags(d : @drawing.Drawing, sheet : UInt64) -> Array[Json] {
  guard d.to_json()
    is Object({ "revisions": Object({ "tags": Array(tags), .. }), .. }) else {
    return []
  }
  tags.filter_map(tag => {
    guard tag
      is Object(
        {
          "id": own,
          "sheet": on,
          "at": Array([Number(x, ..), Number(y, ..)]),
          "size_mm": Number(size, ..),
          "text"? : text,
          ..
        },
      ) &&
      on == id_text(sheet) else {
      return None
    }
    // A triangle with equal sides about its centre.
    let high = size * 0.8660254037844386
    Some(
      Json::object({
        "id": own,
        "box": box_json({
          min: @values.vec2(x - size / 2.0, y - high / 3.0),
          max: @values.vec2(x + size / 2.0, y + high * 2.0 / 3.0),
        }),
        "text": match text {
          Some(String(_) as text) => text
          _ => Json::null()
        },
        "size": number(Some(size)),
      }),
    )
  })
}

///|
/// What the JSON `{levels, group, fold, mass, purchased_contents, suppressed_parts, component}`
/// asks for; what it leaves out is as usual.
fn asked_bom(asked : Map[String, Json]) -> @bom.Request raise Unfit {
  let usual = @bom.Request::usual()
  let flag = (key : String) => asked.get(key) is Some(True)
  {
    source: asked_component(asked).unwrap_or(0UL),
    view: asked_view(asked).unwrap_or(usual.view),
    group: asked_group(asked).unwrap_or(usual.group),
    fold: flag("fold"),
    mass: flag("mass"),
    purchased_contents: flag("purchased_contents"),
    suppressed_parts: flag("suppressed_parts"),
  }
}

///|
/// The bill of materials as JSON: `{rows, total, total_mass, numbered}`, or `{error}`. Each row is
/// as SolidCraft's command gives it, `total_mass` in grams or null.
#export_name("bom_list")
pub fn bom_list(text : String) -> String {
  guard session.val is Some(s) else {
    return "{\"error\":\"No design is open.\"}"
  }
  let answer : Json = try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let request = asked_bom(asked)
    let list = whole_design(s, () => @bom.Tree::of(s.model).list(request))
    Json::object({
      "rows": Json::array(list.rows_json(request)),
      "total": Json::number(list.occurrences.to_double()),
      "total_mass": match list.mass {
        Grams(g) => number(Some(g))
        _ => Json::null()
      },
      "numbered": Json::boolean(list.numbered),
    })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// Put the bill of materials as a CSV file in the memory: what went wrong, or ""; `exported` then
/// has the length.
#export_name("bom_file")
pub fn bom_file(text : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let request = asked_bom(asked)
    let list = whole_design(s, () => @bom.Tree::of(s.model).list(request))
    put(@utf8.encode(list.csv(request.mass)))
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// Number the rows of a bill of materials, as one step to undo. Besides what `bom_list` takes:
/// `renumber: {start, step, by_item}`, or `row` (its item, `[1, 2]` for 1.2) with `item` (its new
/// number) or `locked`. What went wrong, or "".
#export_name("bom_number")
pub fn bom_number(text : String) -> String {
  changed(s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let how : @bom.Numbering = match asked.get("renumber") {
      Some(Object(how)) =>
        Renumber(
          start=asked_item(how, "start").unwrap_or(1),
          step=asked_item(how, "step").unwrap_or(1),
          by_item=how.get("by_item") is Some(True),
        )
      _ => {
        guard asked.get("row") is Some(Array(row)) else {
          raise Unfit("Choose a row of the list.")
        }
        One(
          row=row.map(n => {
            guard asked_item(Map([("n", n)]), "n") is Some(n) else {
              raise Unfit("Choose a row of the list.")
            }
            n
          }),
          item=asked_item(asked, "item"),
          locked=match asked.get("locked") {
            Some(True) => Some(true)
            Some(False) => Some(false)
            _ => None
          },
        )
      }
    }
    whole_design(s, () => ignore(@bom.number(s.model, asked_bom(asked), how)))
  })
}

///|
/// An item number or a step between two.
fn asked_item(asked : Map[String, Json], key : String) -> Int32? raise Unfit {
  match asked.get(key) {
    None => None
    Some(Number(n, ..)) if n.floor() == n && n.abs() <= 2147483647.0 =>
      Some(n.to_int())
    _ => raise Unfit("An item number is a whole number.")
  }
}

///|
/// What `ask` tells of the design with its whole history, wherever the marker stands.
fn[T] whole_design(s : Session, ask : () -> T raise) -> T raise {
  let marker = s.model.marker()
  s.model.set_marker(s.model.features().length())
  defer s.model.set_marker(marker)
  ask()
}
