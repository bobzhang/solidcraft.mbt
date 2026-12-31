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
/// How many passes each layer of a weld has, from the root out, where it is drawn in passes.
fn passes_of(stand : @welding.Stand) -> Array[UInt32]? {
  for notice in stand.notices {
    if notice is PassLayout(layers) {
      return Some(layers)
    }
  }
  None
}

///|
fn told_words(all : Array[String]) -> Json {
  Json::array(all.map(t => Json::string(sentence(t))))
}

///|
/// What the beads have to tell: the notes as they are given, and what a standard has against them.
fn notices_told(notes : Array[String], all : Array[@beads.Notice]) -> Json {
  let out = notes.copy()
  for notice in all {
    if notice.text() is None && notice.said() is Some(more) {
      out.push(more)
    }
  }
  told_words(out)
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
/// `{places, notes, corners}`, the last the outside corners two beads meet at, {at, corners, swaps},
/// or `{error}`.
#export_name("weld_preview")
pub fn weld_preview(text : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let laid = @welding.preview_weld(s.model, weld_asked(s, asked))
    let corners = laid.notices.filter_map(notice => {
      if notice is Corner(at~, corners~, swaps~) {
        Some(
          Json::object({
            "at": point(at),
            "corners": Json::string(corners),
            "swaps": Json::boolean(swaps),
          }),
        )
      } else {
        None
      }
    })
    {
      "places": bead_places(laid.beads),
      "notes": notices_told(laid.notes, laid.notices),
      "corners": Json::array(corners),
    }
  } catch {
    e => { "error": reason(e) }
  }
  out.stringify()
}

///|
fn laid_told(laid : @welding.Laid) -> String {
  let answer : Json = {
    "id": laid.id.to_double(),
    "number": laid.number.to_double(),
    "notes": notices_told(laid.notes, laid.notices),
  }
  answer.stringify()
}

///|
/// How large `size` of the fillet asked for, `{weld, picks, size, target}`, has to be to reach
/// `target`, a pick: `{mm}`, or `{error}`.
#export_name("weld_size")
pub fn weld_size(text : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) &&
      @json.parse(text)
      is Object({ "size": String(key), "target": target, .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let to = weld_asked(s, {
      "weld": Json::object(Map([])),
      "picks": Json::array([target]),
    })
    guard to.get("picks") is Some({ "line": [target], .. }) else {
      raise Unfit("Pick an edge or a face that it should reach.")
    }
    { "mm": @welding.size_up_to(s.model, weld_asked(s, asked), key, target) }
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
/// - `copy`: `id`, with `offset`, or `mirror` {point, normal}, and `onto`, new parts by the old ones' names
/// - `place`: where the symbol of `id` stands, `offset` and `along`, or `reset`
/// - `look`: `look` for the symbol of `id`, or without it for all of the design
/// - `bodies`: `ids`, the beads made bodies, the answer `{made, left}`: how many, and why not the others
/// - `show`: `ids`, `on`; `symbols`: `ids`, `on` to put deleted symbols back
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
      "lay" =>
        out = laid_told(@welding.create_weld(model, weld_asked(s, asked)))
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
      "copy" => {
        guard id_of(asked.get("id")) is Some(id) else {
          raise Unfit("Say which weld to copy.")
        }
        let onto : Map[String, String] = Map([])
        if asked.get("onto") is Some(Object(names)) {
          for old, name in names {
            if name is String(name) {
              onto[old] = name
            }
          }
        }
        let mirror = match asked.get("mirror") {
          Some(Object(m)) =>
            match (vec(m.get("point")), vec(m.get("normal"))) {
              (Some(point), Some(normal)) => Some((point, normal))
              _ => raise Unfit("Pick the flat face to mirror it across.")
            }
          _ => None
        }
        out = laid_told(
          @welding.copy_weld(
            model,
            id,
            onto~,
            offset?=vec(asked.get("offset")),
            mirror?,
          ),
        )
      }
      "place" => {
        guard id_of(asked.get("id")) is Some(id) else {
          raise Unfit("Say which weld's symbol to move.")
        }
        let along = match asked.get("along") {
          Some(Number(t, ..)) => Some(t)
          _ => None
        }
        @welding.place_symbol(
          model,
          id,
          offset?=vec(asked.get("offset")),
          along?,
          reset=flag_in(asked, "reset"),
        )
        |> ignore
      }
      "look" => {
        let look = match asked.get("look") {
          Some(Object(_) as look) => Some(@weld.Look::read(look))
          _ => None
        }
        @welding.set_symbol_look(model, id_of(asked.get("id")), look) |> ignore
      }
      "bodies" => {
        let (made, left) = @welding.beads_to_bodies(model, ids)
        let answer : Json = {
          "made": made.length().to_double(),
          "left": Json::array(
            left.map(l => Json::string("\{l.name}: \{sentence(l.why)}")),
          ),
        }
        out = answer.stringify()
      }
      "show" =>
        @welding.show_symbols(model, ids, flag_in(asked, "on")) |> ignore
      "symbols" =>
        @welding.delete_symbols(model, ids, restore=flag_in(asked, "on"))
        |> ignore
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
/// `name`, `settings`, `colour` of its bead, `symbol` (in words), `status`, `why`, `fits` {size, mm} where a smaller one
/// would fit, `passes` of each layer, `notes` and `places`, the triangles of its bead.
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
        "colour": {
          let (r, g, b) = @welding.bead_colour(record.settings)
          [
            Json::number(r.to_double()),
            Json::number(g.to_double()),
            Json::number(b.to_double()),
          ]
        },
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
          if passes_of(stand) is Some(layers) {
            row["passes"] = Json::array(
              layers.map(n => Json::number(n.to_double())),
            )
          }
          row["notes"] = notices_told(
            stand.notices.filter_map(n => n.text()),
            stand.notices,
          )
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
    let laid : Map[UInt64, Array[UInt32]] = Map([])
    for stand in @welding.weld_status(s.model) {
      let (status, why) = stand.status.told()
      standing[stand.id] = { status, why, }
      if passes_of(stand) is Some(layers) {
        laid[stand.id] = layers
      }
    }
    let text = if format == "json" {
      @welding.welds_json(s.model, laid~, standing~)
    } else {
      @welding.welds_csv(s.model, laid~, standing~).0
    }
    { "text": text }
  } catch {
    e => { "error": reason(e) }
  }
  out.stringify()
}
