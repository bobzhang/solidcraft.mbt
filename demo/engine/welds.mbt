// Welds: laid along the edges and faces picked, listed with how they stand, and written to a file.
// Their beads are no bodies of the design: the page draws them.

///|
/// The corners of the triangles of the beads, nine numbers for each, for the view.
fn bead_places(beads : Array[@brep.Brep]) -> Json {
  let out : Array[Json] = []
  for bead in beads {
    let mesh = @tess.tessellate(bead, quality) catch { _ => continue }
    for corners in mesh.triangles {
      for i in [corners.0, corners.1, corners.2] {
        out.push(point(mesh.positions[i]))
      }
    }
  }
  Json::array(out)
}

///|
fn told_words(all : Array[String]) -> Json {
  Json::array(all.map(t => Json::string(sentence(t))))
}

///|
/// The settings asked for, with the picks of the page, `{body, face or edge, point}`, as a weld
/// names them. A pick that was followed from a saved weld, `{saved}`, stays as it is.
fn weld_asked(
  s : Session,
  asked : Map[String, Json],
) -> Map[String, Json] raise Unfit {
  guard asked.get("weld") is Some(Object(weld)) else {
    raise Unfit("Nothing was asked.")
  }
  let out = weld.copy()
  let line = list_of(asked.get("picks")).map(pick => {
    if pick is Object({ "saved": saved, .. }) {
      return saved
    }
    let (b, brep) = body_of(s, Some(pick))
    guard pick is Object(p) && vec(p.get("point")) is Some(at) else {
      raise Unfit("Pick an edge or a face where two parts meet.")
    }
    let whole = (key : String) => {
      if p.get(key) is Some(Number(n, ..)) {
        Some(n.to_int())
      } else {
        None
      }
    }
    let edge = whole("edge")
    let face = whole("face")
    let (kind, index) = match (edge, face) {
      (Some(i), _) => ("edge", i)
      (_, Some(i)) => ("face", i)
      _ => raise Unfit("Pick an edge or a face where two parts meet.")
    }
    let named : Map[String, Json] = {
      "body": Json::string(b.title),
      "index": Json::number(index.to_double()),
    }
    named[kind] = point(on_wall(brep, face, edge, at))
    Json::object(named)
  })
  if line.is_empty() {
    raise Unfit("Pick an edge or a face where two parts meet.")
  }
  out["picks"] = Json::object({ "line": Json::array(line) })
  if id_of(asked.get("replace")) is Some(id) {
    out["replace"] = Json::number(id.to_double())
  }
  out
}

///|
/// What the weld asked for, `{weld, picks, replace}`, would be, without laying it:
/// `{places, notes}`, or `{error}`.
#export_name("weld_preview")
pub fn weld_preview(text : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let laid = @welding.preview_weld(s.model, weld_asked(s, asked))
    { "places": bead_places(laid.beads), "notes": told_words(laid.notes) }
  } catch {
    e => { "error": reason(e) }
  }
  out.stringify()
}

///|
/// Changes the welds; `text` is a JSON object with `act`:
///
/// - `lay`: `weld` as SolidCraft's `weld.create` takes it, `picks`, and `replace` for a weld that is there
/// - `delete`: `ids`; `suppress`: `ids`, `on`
/// - `edit`: `ids`, `set` and `clear`, the data for the workshop
/// - `order`: `ids`, the first made first, none to take the order away
/// - `class`: `class`, "EXC1" to "EXC4", or none
///
/// The answer is "" or `{number, notes}` for a weld that was laid.
#export_name("weld")
pub fn weld(text : String) -> String {
  let mut out = ""
  let why = changed(shapes=false, s => {
    guard @json.parse(text) is Object({ "act": String(act), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let model = s.model
    let ids = places_in(asked.get("ids")).unwrap_or([])
    match act {
      "lay" => {
        let laid = @welding.create_weld(model, weld_asked(s, asked))
        let answer : Json = {
          "id": laid.id.to_double(),
          "number": laid.number.to_double(),
          "notes": told_words(laid.notes),
        }
        out = answer.stringify()
      }
      "delete" => @welding.delete_welds(model, ids) |> ignore
      "suppress" =>
        @welding.suppress_welds(model, ids, flag_in(asked, "on")) |> ignore
      "edit" => {
        let set = match asked.get("set") {
          Some(Object(set)) => set
          _ => Map([])
        }
        let clear = list_of(asked.get("clear")).filter_map(t => {
          if t is String(t) {
            Some(t)
          } else {
            None
          }
        })
        @welding.edit_welds(model, ids, set, clear)
      }
      "order" => @welding.set_weld_sequence(model, ids) |> ignore
      "class" =>
        @welding.set_execution_class(
          model,
          match asked.get("class") {
            Some(String(name)) if name != "" => Some(name)
            _ => None
          },
        )
      _ => raise Unfit("There is no such change of the welds.")
    }
  })
  if why != "" {
    return why
  }
  out
}

///|
/// The welds of the design and how they stand: `{class, order, welds}`, each weld with `id`,
/// `name`, `settings`, `symbol` (in words), `status`, `why`, `fits` {size, mm} where a smaller one
/// would fit, `notes` and `places`, the triangles of its bead.
#export_name("weld_list")
pub fn weld_list() -> String {
  let out : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let records = @welding.welds(s.model)
    if records.is_empty() {
      return "{\"welds\":[]}"
    }
    let standing : Map[UInt64, @welding.Stand] = Map([])
    let mut lost = ""
    try {
      for stand in @welding.weld_status(s.model) {
        standing[stand.id] = stand
      }
    } catch {
      e => lost = reason(e)
    }
    let welds = records.map(record => {
      let row : Map[String, Json] = {
        "id": Json::number(record.id.to_double()),
        "name": Json::string(record.name()),
        "settings": record.settings.to_json(),
      }
      let settings = @welding.followed_settings(s.model, record.id) catch {
        _ => None
      }
      if settings is Some(settings) {
        row["followed"] = settings.to_json()
      }
      let symbol = match record.symbol {
        Some(symbol) => Some(symbol)
        None => Some(record.settings.symbol()) catch { _ => None }
      }
      if symbol is Some(symbol) {
        row["symbol"] = Json::string(symbol.shown()) catch { _ => Json::null() }
      }
      match standing.get(record.id) {
        Some(stand) => {
          let (status, why) = stand.status.told()
          row["status"] = Json::string(status)
          if why is Some(why) {
            row["why"] = Json::string(sentence(why))
          }
          if stand.status is NoLongerFits(size~, fits~, ..) {
            row["fits"] = { "size": size, "mm": fits }
          }
          row["notes"] = told_words(stand.notices.filter_map(n => n.text()))
          row["places"] = bead_places(stand.beads)
        }
        None => {
          row["status"] = Json::string("unknown")
          row["why"] = Json::string(lost)
        }
      }
      Json::object(row)
    })
    {
      "welds": Json::array(welds),
      "class": match @welding.execution_class(s.model) {
        Some(name) => Json::string(name)
        None => Json::null()
      },
      "order": Json::array(
        @welding.weld_sequence(s.model).map(step => {
          Json::number(step.0.to_double())
        }),
      ),
    }
  } catch {
    e => { "error": reason(e), "welds": [] }
  }
  out.stringify()
}

///|
/// The list of the welds for the workshop as a file: `format` is "csv" or "json". Answers
/// `{text}`, or `{error}`.
#export_name("weld_file")
pub fn weld_file(format : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let standing : Map[UInt64, @welding.Standing] = Map([])
    for stand in @welding.weld_status(s.model) {
      let (status, why) = stand.status.told()
      standing[stand.id] = { status, why, }
    }
    let text = if format == "json" {
      @welding.welds_json(s.model, standing~)
    } else {
      @welding.welds_csv(s.model, standing~).0
    }
    { "text": text }
  } catch {
    e => { "error": reason(e) }
  }
  out.stringify()
}
