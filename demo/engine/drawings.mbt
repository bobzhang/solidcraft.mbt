// The technical drawings of the open design, for the page: what there are, a sheet as an SVG
// picture, changes, and files of a sheet.

///|
/// The bodies as the views take them, and the revisions they were made of.
let drawn_bodies : Ref[(Array[(String, Int32)], @drawing.Bodies)?] = Ref(None)

///|
/// The bodies of the whole design, wherever its marker is.
fn bodies_to_draw(s : Session) -> @drawing.Bodies raise @drawing.DrawingError {
  let marker = s.model.marker()
  s.model.set_marker(s.model.features().length())
  defer s.model.set_marker(marker)
  let key = s.model.bodies().map(b => (b.key, b.revision))
  if drawn_bodies.val is Some((of, bodies)) && of == key {
    return bodies
  }
  drawn_bodies.val = None
  let bodies = @drawing.Bodies::of(s.model)
  drawn_bodies.val = Some((key, bodies))
  bodies
}

///|
/// The bodies' names, materials and masses for a title block, of the whole design.
fn subject_of(s : Session) -> @drawing.Subject raise @drawing.DrawingError {
  let marker = s.model.marker()
  s.model.set_marker(s.model.features().length())
  defer s.model.set_marker(marker)
  @drawing.Subject::of(s.model)
}

///|
/// Take the design of `length` bytes from the memory in the place of the one that is open. What
/// was built of the same features is kept. For an engine that only draws.
#export_name("drawing_design")
pub fn drawing_design(length : Int32) -> String {
  if session.val is Some(s) {
    let kept = try {
      s.model.design.restore(@design.Design::open(received(length)))
      s.model.update()
      s.model.set_marker(s.model.features().length())
      true
    } catch {
      _ => false
    }
    if kept {
      return ""
    }
  }
  session.val = None
  open(length, "")
}

///|
/// The drawings of the design as they are saved, to give to `drawing_keep` of another engine.
#export_name("drawing_text")
pub fn drawing_text() -> String {
  let answer : Json = match session.val {
    None => Json::object({ "error": "No design is open." })
    Some(s) =>
      try kept_drawings(s) catch {
        e => Json::object({ "error": Json::string(reason(e)) })
      } noraise {
        list => Json::object({ "drawings": list })
      }
  }
  answer.stringify()
}

///|
fn kept_drawings(s : Session) -> Json raise {
  Json::array(@drawing.drawings_of(s.model.design).map(d => d.to_json()))
}

///|
/// Take over the drawings that another engine made of the same design, as one step to undo:
/// `{from, to}`, `from` being those it started with. What went wrong, or "".
#export_name("drawing_keep")
pub fn drawing_keep(text : String) -> String {
  changed(s => {
    guard @json.parse(text) is Object({ "from": from, "to": to, .. }) else {
      raise Unfit("Nothing was asked.")
    }
    guard kept_drawings(s) == from else {
      raise Unfit("The drawings were changed meanwhile. Do it once more.")
    }
    @drawing.keep_drawings(s.model.design, @drawing.drawings_in(to))
  })
}

///|
/// The fonts of the drawings' texts, once the page has given them.
let sheet_letters : Ref[@drawing.Lettering?] = Ref(None)

///|
/// Take the drawing fonts from the memory: the text font's file of `own` bytes, and that of the
/// symbols after it. What went wrong, or "". Without them the texts of a sheet are `missing`.
#export_name("drawing_fonts")
pub fn drawing_fonts(own : Int32, symbols : Int32) -> String {
  if own < 0 || symbols < 0 {
    return "There is no font."
  }
  let both = received(own + symbols)
  try {
    sheet_letters.val = Some(
      @drawing.Lettering::parse(both[:own].to_owned(), both[own:].to_owned()),
    )
    ""
  } catch {
    e => reason(e)
  }
}

///|
fn id_text(id : UInt64) -> Json {
  Json::string(@drawing.encode_id(id))
}

///|
fn on_paper(at : @values.Vec2) -> Json {
  Json::array([number(Some(at.x)), number(Some(at.y))])
}

///|
/// The drawings of the design as JSON: `{drawings: [{id, name, projection, sheets: [{id, name,
/// paper, size, views}]}]}`, or `{error}`.
#export_name("drawings")
pub fn drawings() -> String {
  guard session.val is Some(s) else { return "{\"drawings\":[]}" }
  let answer : Json = try {
    let list = []
    for d in @drawing.drawings_of(s.model.design) {
      let sheets = []
      for sheet in d.sheets {
        sheets.push(
          Json::object({
            "id": id_text(sheet.id),
            "name": Json::string(sheet.name),
            "paper": Json::string(sheet.paper.label()),
            "size": on_paper(sheet.paper.size_mm()),
            "views": whole(
              d.views.iter().filter(v => v.sheet == sheet.id).count(),
            ),
          }),
        )
      }
      list.push(
        Json::object({
          "id": id_text(d.id),
          "name": Json::string(d.name),
          "projection": Json::string(d.projection.name()),
          "sheets": Json::array(sheets),
        }),
      )
    }
    Json::object({ "drawings": Json::array(list) })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// The id that the field `name` of a request holds.
fn asked_id(asked : Map[String, Json], name : String) -> UInt64 raise Unfit {
  guard asked.get(name) is Some(String(text)) &&
    @drawing.decode_id(text) is Some(id) else {
    raise Unfit("The \{name} is not there any more.")
  }
  id
}

///|
fn asked_drawing(
  s : Session,
  asked : Map[String, Json],
) -> @drawing.Drawing raise {
  let id = asked_id(asked, "drawing")
  guard @drawing.drawings_of(s.model.design).iter().find_first(d => d.id == id)
    is Some(d) else {
    raise Unfit("The drawing is not there any more.")
  }
  d
}

///|
fn asked_sheet(
  d : @drawing.Drawing,
  asked : Map[String, Json],
) -> UInt64 raise Unfit {
  let id = asked_id(asked, "sheet")
  guard d.sheet(id) is Some(_) else {
    raise Unfit("The sheet is not there any more.")
  }
  id
}

///|
fn asked_text(asked : Map[String, Json], name : String) -> String? {
  match asked.get(name) {
    Some(String(text)) => Some(text)
    _ => None
  }
}

///|
/// The point `at`, in millimetres of the paper from its lower left corner.
fn asked_point(asked : Map[String, Json]) -> @values.Vec2? raise Unfit {
  match asked.get("at") {
    None | Some(Null) => None
    Some([Number(x, ..), Number(y, ..)]) if !(x.is_nan() ||
      x.is_inf() ||
      y.is_nan() ||
      y.is_inf()) => Some({ x, y, })
    _ => raise Unfit("That is no place on the sheet.")
  }
}

///|
fn asked_scale(
  asked : Map[String, Json],
) -> @drawing.Scale? raise @drawing.DrawingError {
  match asked_text(asked, "scale") {
    None | Some("") => None
    Some(text) => Some(@drawing.Scale::parse(text))
  }
}

///|
fn asked_settings(
  asked : Map[String, Json],
) -> @drawing.ViewSettings raise @drawing.DrawingError {
  let flag = (name : String) => {
    match asked.get(name) {
      Some(True) => Some(true)
      Some(False) => Some(false)
      _ => None
    }
  }
  {
    scale: asked_scale(asked),
    hidden: flag("hidden"),
    tangent_edges: flag("tangent"),
  }
}

///|
fn asked_direction(asked : Map[String, Json]) -> @drawing.NamedView raise Unfit {
  let name = asked_text(asked, "direction").unwrap_or("front")
  guard @drawing.NamedView::of_name(name) is Some(view) else {
    raise Unfit("There is no view named \{name}.")
  }
  view
}

///|
/// Change the drawings as a request says (`changed` keeps them as one step to undo), as one step
/// to undo. The answer is JSON: `{error}`, "" when it worked, and the ids of what was made:
/// `drawing`, `sheet` and `view`.
#export_name("drawing_do")
pub fn drawing_do(text : String) -> String {
  let made : Map[String, Json] = Map([])
  let error = changed(s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    // The page gives a random number, as the engine has none.
    let ids = @drawing.IdSource::seeded(
      match asked.get("seed") {
        Some(Number(n, ..)) if n >= 1.0 && n <= 9007199254740991.0 =>
          n.to_uint64()
        _ => raise Unfit("The request has no number for new names.")
      },
    )
    let all = @drawing.drawings_of(s.model.design)
    if what == "new" {
      let paper = asked_text(asked, "paper").unwrap_or("a3")
      let name = asked_text(asked, "name").unwrap_or(
        "Drawing \{all.length() + 1}",
      )
      let projection = asked_text(asked, "projection").unwrap_or("third")
      guard @drawing.Projection::of_name(projection) is Some(projection) else {
        raise Unfit("There is no such projection.")
      }
      let border = if asked.get("border") is Some(True) {
        Some(@drawing.BorderProfile::iso())
      } else {
        None
      }
      let d = @drawing.Drawing::new(
        name,
        {
          size: Standard(paper),
          portrait: asked.get("portrait") is Some(True),
        },
        border,
        projection,
        all.map(d => d.id),
        ids,
        title_block=asked.get("title_block") is Some(True),
      )
      all.push(d)
      @drawing.keep_drawings(s.model.design, all)
      made["drawing"] = id_text(d.id)
      made["sheet"] = id_text(d.sheets[0].id)
      return
    }
    let d = asked_drawing(s, asked)
    if what == "delete" {
      @drawing.keep_drawings(s.model.design, all.filter(o => o.id != d.id))
      return
    }
    let view = () => asked_id(asked, "view")
    let told = (made_view : (@drawing.Drawing, UInt64)) => {
      made["view"] = id_text(made_view.1)
      made_view.0
    }
    let next = match what {
      "sheet" => {
        let border = if asked.get("border") is Some(True) {
          Some(@drawing.BorderProfile::iso())
        } else {
          None
        }
        let (next, id) = d.add_sheet(
          asked_text(asked, "name").unwrap_or("Sheet \{d.sheets.length() + 1}"),
          {
            size: Standard(asked_text(asked, "paper").unwrap_or("a3")),
            portrait: asked.get("portrait") is Some(True),
          },
          border,
          ids,
          title_block=asked.get("title_block") is Some(True),
        )
        made["sheet"] = id_text(id)
        next
      }
      "base" =>
        told(
          d.add_base(
            asked_sheet(d, asked),
            asked_direction(asked),
            asked_point(asked),
            asked_settings(asked),
            bodies_to_draw(s),
            ids,
          ),
        )
      "standard" =>
        told(
          d.add_standard(
            asked_sheet(d, asked),
            asked_direction(asked),
            asked_scale(asked),
            bodies_to_draw(s),
            ids,
          ),
        )
      "projected" => {
        let parent = view()
        let at = asked_point(asked)
        let beside = match (asked_text(asked, "side"), at) {
          (Some(side), _) => @drawing.Beside::of_name(side)
          (None, Some(at)) =>
            @drawing.Beside::of_offset(at - d.view_centre(parent))
          (None, None) => None
        }
        guard beside is Some(beside) else {
          raise Unfit("Choose the side of the view the new one goes to.")
        }
        told(d.add_projected(parent, beside, at, bodies_to_draw(s), ids))
      }
      "move" => {
        guard asked_point(asked) is Some(at) else {
          raise Unfit("That is no place on the sheet.")
        }
        d.move_view(view(), at, apart=asked.get("apart") is Some(True))
      }
      "set" => d.set_view(view(), asked_settings(asked))
      "remove" => d.remove_view(view())
      _ => raise Unfit("There is no such change of a drawing.")
    }
    @drawing.keep_drawings(
      s.model.design,
      all.map(o => if o.id == d.id { next } else { o }),
    )
  })
  if error != "" {
    made.clear()
  }
  made["error"] = Json::string(error)
  Json::object(made).stringify()
}

///|
/// The picture of the sheet that the JSON `{drawing, sheet}` names.
fn asked_picture(
  s : Session,
  text : String,
) -> (@drawing.Drawing, @drawing.SheetPicture) raise {
  guard @json.parse(text) is Object(asked) else {
    raise Unfit("Nothing was asked.")
  }
  let d = asked_drawing(s, asked)
  let sheet = asked_sheet(d, asked)
  let picture = d.picture(
    sheet,
    () => Ok(bodies_to_draw(s)) catch { e => Err(e) },
    () => Ok(subject_of(s)) catch { e => Err(e) },
    sheet_letters.val,
  )
  (d, picture)
}

///|
/// A sheet to look at: `{svg, size, views: [{id, name, kind, scale, at, box, error}], missing}`,
/// or `{error}`. A view's `box` is `[left, bottom, right, top]` in millimetres from the lower left
/// corner of the paper; one that can't be drawn has `error` and is not in the picture. `missing`
/// names what else the sheet holds that isn't in the picture: the page must show it.
#export_name("drawing_show")
pub fn drawing_show(text : String) -> String {
  guard session.val is Some(s) else {
    return "{\"error\":\"No design is open.\"}"
  }
  let answer : Json = try {
    let (d, picture) = asked_picture(s, text)
    let views = picture.views.map(v => {
      let box = match v.boundary {
        Some(b) =>
          Json::array(
            [b.min.x, b.min.y, b.max.x, b.max.y].map(x => number(Some(x))),
          )
        None => Json::null()
      }
      let seen = Some(d.resolve(v.id)) catch { _ => None }
      Json::object({
        "id": id_text(v.id),
        "name": Json::string(v.name),
        "kind": Json::string(v.kind),
        "scale": match seen {
          Some(r) => Json::string("\{r.scale}")
          None => Json::null()
        },
        "hidden": Json::boolean(seen is Some({ hidden: true, .. })),
        "tangent": Json::boolean(seen is Some({ tangent_edges: true, .. })),
        "at": on_paper(v.centre),
        "box": box,
        "error": Json::string(
          match v.failed {
            Some(why) => reason(why)
            None => ""
          },
        ),
      })
    })
    Json::object({
      "svg": Json::string(picture.scene.to_svg()),
      "size": on_paper(picture.scene.size),
      "views": Json::array(views),
      "missing": Json::array(picture.missing.map(w => Json::string(w))),
    })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// Put a sheet as a file in the memory, `kind` being "svg" or "dxf": what went wrong, or "";
/// `exported` then has the length. Refused while anything on the sheet can't be drawn.
#export_name("drawing_file")
pub fn drawing_file(kind : String, text : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  try {
    let (_, picture) = asked_picture(s, text)
    let file = match kind {
      "svg" => picture.to_svg()
      "dxf" => picture.to_dxf()
      _ => raise Unfit("There is no such kind of file.")
    }
    put(@utf8.encode(file))
    ""
  } catch {
    e => reason(e)
  }
}
