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
  // What was worked out of the bodies that stay is kept.
  let before = drawn_bodies.val.map(kept => kept.1)
  drawn_bodies.val = None
  let bodies = @drawing.Bodies::of(s.model, before?)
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
    let now = @drawing.drawings_in(to)
    let before = @drawing.drawings_of(s.model.design)
    @drawing.keep_drawings(s.model.design, now)
    number_new_lists(s, before, now)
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
/// Drawings saved by an earlier version may be on walls that had other names there. They get the
/// present ones without a step to undo; when the bodies can't be made now, the next time.
fn present_names(s : Session) -> Unit raise {
  let all = @drawing.drawings_of(s.model.design)
  let waits = (d : @drawing.Drawing) => {
    d.to_confirm().iter().any(one => !one.can_confirm)
  }
  guard all.iter().any(waits) else { return }
  let bodies = bodies_to_draw(s) catch { _ => return }
  let now = all.map(d => if waits(d) { d.with_present_names(bodies) } else { d })
  if now.map(d => d.to_json()) != all.map(d => d.to_json()) {
    @drawing.keep_drawings(s.model.design, now)
  }
}

///|
/// The bodies a drawing's walls are looked up on; none when there is nothing to confirm or they
/// can't be made now.
fn confirm_bodies(s : Session, d : @drawing.Drawing) -> @drawing.Bodies? {
  guard !d.to_confirm().is_empty() else { return None }
  Some(bodies_to_draw(s)) catch {
    _ => None
  }
}

///|
/// What of a drawing the person has to look at once, changed dimensions first.
fn walls_told(s : Session, d : @drawing.Drawing) -> Json {
  let bodies = confirm_bodies(s, d)
  Json::array(
    d
    .to_confirm(bodies?)
    .map(one => {
      Json::object({
        "id": id_text(one.id),
        "what": Json::string(one.what),
        "view": match one.view {
          Some(id) => id_text(id)
          None => Json::null()
        },
        "why": Json::string(one.why),
        "can": Json::boolean(one.can_confirm),
        "changed": Json::boolean(one.changed is Some(_)),
      })
    }),
  )
}

///|
/// The drawings of the design as JSON: `{drawings: [{id, name, projection, sheets: [{id, name,
/// paper, size, views}]}]}`, or `{error}`.
#export_name("drawings")
pub fn drawings() -> String {
  guard session.val is Some(s) else { return "{\"drawings\":[]}" }
  let answer : Json = try {
    present_names(s)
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
          "confirm": walls_told(s, d),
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
/// The part of a view a detail shows, in millimetres on the sheet: `circle` as its centre and
/// radius, `rectangle` as two opposite corners.
fn asked_region(asked : Map[String, Json]) -> @drawing.Region raise Unfit {
  match (asked.get("circle"), asked.get("rectangle")) {
    (Some([Number(x, ..), Number(y, ..), Number(radius, ..)]), None) =>
      Circle(centre={ x, y, }, radius~)
    (
      None,
      Some([Number(x0, ..), Number(y0, ..), Number(x1, ..), Number(y1, ..)]),
    ) => Rectangle(min={ x: x0, y: y0, }, max={ x: x1, y: y1, })
    _ => raise Unfit("Say which part of the view the detail shows.")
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
/// How a flat pattern lies on the sheet: `lie` is "0", "90", "180", "270" or "longest".
fn asked_lie(asked : Map[String, Json]) -> @drawing.FlatLie raise Unfit {
  match asked_text(asked, "lie").unwrap_or("0") {
    "0" => Turned(0)
    "90" => Turned(90)
    "180" => Turned(180)
    "270" => Turned(270)
    "longest" => LongestEdge
    _ => raise Unfit("A flat pattern is turned by 0, 90, 180 or 270 degrees.")
  }
}

///|
/// Change the drawings as a request says (`changed` keeps them as one step to undo), as one step
/// to undo. The answer is JSON: `{error}`, "" when it worked, and the ids of what was made:
/// `drawing`, `sheet` and `view`.
#export_name("drawing_do")
pub fn drawing_do(text : String) -> String {
  drawing_changed(text, None)
}

///|
/// The same with a file of `length` bytes from the memory: a picture, a logo or a template.
#export_name("drawing_give")
pub fn drawing_give(length : Int32, text : String) -> String {
  drawing_changed(text, Some(received(length)))
}

///|
fn drawing_changed(text : String, file : Bytes?) -> String {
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
      if file is Some(_) || asked_text(asked, "template") is Some(_) {
        let d = asked_template(asked, file).from_template(
          name,
          all.map(d => d.id),
          ids,
        )
        all.push(d)
        @drawing.keep_drawings(s.model.design, all)
        made["drawing"] = id_text(d.id)
        made["sheet"] = id_text(d.sheets[0].id)
        return
      }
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
    if what == "open_file" {
      guard file is Some(bytes) else { raise Unfit("No file was given.") }
      let d = drawing_from_file(
        bytes,
        asked_text(asked, "design").unwrap_or(""),
        asked.get("anyway") is Some(True),
        all,
        ids,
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
    if what == "confirm" {
      let ids = list_of(asked.get("ids")).filter_map(id => {
        if id is String(text) {
          @drawing.decode_id(text)
        } else {
          None
        }
      })
      let bodies = confirm_bodies(s, d)
      let sure = d.confirm(ids, bodies?)
      @drawing.keep_drawings(
        s.model.design,
        all.map(o => if o.id == d.id { sure } else { o }),
      )
      return
    }
    let back = rolled_to_end(s)
    defer back()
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
      "flat" =>
        told(
          d.add_flat(
            asked_sheet(d, asked),
            asked_text(asked, "body").unwrap_or(""),
            asked_lie(asked),
            asked_scale(asked),
            asked_point(asked),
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
        told(
          d.add_projected(
            parent,
            beside,
            at,
            bodies_to_draw(s),
            ids,
            axonometry=if beside is Diagonal(_, _) &&
              asked.get("dimetric") is Some(True) {
              Dimetric
            } else {
              Isometric
            },
          ),
        )
      }
      "detail" =>
        told(
          d.add_detail(
            view(),
            asked_region(asked),
            asked_point(asked),
            asked_scale(asked),
            bodies_to_draw(s),
            ids,
          ),
        )
      "section" => {
        let line = asked_line(asked)
        told(
          d.add_section_along(
            view(),
            match line.length() {
              2 => Full
              3 => Half
              _ => Offset
            },
            line,
            asked.get("left") is Some(True),
            asked_point(asked),
            bodies_to_draw(s),
            ids,
          ),
        )
      }
      "move" => {
        guard asked_point(asked) is Some(at) else {
          raise Unfit("That is no place on the sheet.")
        }
        d.move_view(view(), at, apart=asked.get("apart") is Some(True))
      }
      "set" => d.set_view(view(), asked_settings(asked))
      "style" =>
        d.set_style(
          view(),
          match asked_text(asked, "style") {
            None | Some("") => None
            Some(name) => {
              guard @drawing.VisualStyle::named(name) is Some(style) else {
                raise Unfit("A view can't be drawn as \{name}.")
              }
              Some(style)
            }
          },
        )
      "dimension" => {
        let bodies = bodies_to_draw(s)
        let picks = asked_picks(asked).map(at => {
          guard d.pick(view(), at, bodies) is Some(picked) else {
            raise Unfit("There is no line of the view there.")
          }
          picked
        })
        let usual = @drawing.NewDimension::usual()
        let (next, id) = d.add_dimension(
          view(),
          picks,
          {
            direction: asked_text(asked, "direction").unwrap_or(usual.direction),
            at: asked_point(asked),
            diameter: match asked.get("diameter") {
              Some(True) => Some(true)
              Some(False) => Some(false)
              _ => None
            },
            other_side: asked.get("other_side") is Some(True),
            decimals: asked_whole(asked, "decimals").unwrap_or(usual.decimals),
          },
          bodies,
          ids,
          lettering?=sheet_letters.val,
        )
        made["dimension"] = id_text(id)
        next
      }
      "overall" => {
        let bodies = bodies_to_draw(s)
        guard asked_text(asked, "body") is Some(key) &&
          s.model.bodies().iter().find_first(b => b.key == key) is Some(body) else {
          raise Unfit("The body is not there any more.")
        }
        let (next, id) = d.add_overall(
          view(),
          body.name,
          height=asked.get("height") is Some(True),
          path=body.path,
          {
            ..@drawing.NewDimension::usual(),
            decimals: asked_whole(asked, "decimals").unwrap_or(
              @drawing.NewDimension::usual().decimals,
            ),
          },
          bodies,
          ids,
          lettering?=sheet_letters.val,
        )
        made["dimension"] = id_text(id)
        next
      }
      "dimension_set" => {
        let bodies = bodies_to_draw(s)
        let picks = asked_picks(asked).map(at => {
          guard d.pick(view(), at, bodies) is Some(picked) else {
            raise Unfit("There is no line of the view there.")
          }
          picked
        })
        let usual = @drawing.NewDimension::usual()
        let (next, id) = d.add_dimension_set(
          view(),
          asked_text(asked, "kind").unwrap_or("chain"),
          picks,
          {
            ..usual,
            direction: asked_text(asked, "direction").unwrap_or(usual.direction),
            at: asked_point(asked),
            decimals: asked_whole(asked, "decimals").unwrap_or(usual.decimals),
          },
          bodies,
          ids,
          lettering?=sheet_letters.val,
        )
        made["dimension"] = id_text(id)
        next
      }
      "move_dimension" => {
        guard asked_point(asked) is Some(at) else {
          raise Unfit("That is no place on the sheet.")
        }
        d.move_dimension(asked_id(asked, "dimension"), at, bodies_to_draw(s))
      }
      "set_dimension" =>
        d.set_dimension(
          asked_id(asked, "dimension"),
          decimals?=asked_whole(asked, "decimals"),
          text?=asked_text(asked, "text"),
        )
      "remove_dimension" => d.remove_dimension(asked_id(asked, "dimension"))
      "model_dimensions" => model_dimensions(s, d, asked, ids, made)
      "remove" => d.remove_view(view())
      _ =>
        match marked(s, d, what, asked, ids, made) {
          Some(next) => next
          None =>
            match toleranced(s, d, what, asked, ids, made) {
              Some(next) => next
              None =>
                match furnished(d, what, asked, file, ids, made) {
                  Some(next) => next
                  None =>
                    match drawn_on(s, d, what, asked, file, ids, made) {
                      Some(next) => next
                      None =>
                        match mended(s, d, what, asked) {
                          Some(next) => next
                          None =>
                            match set_up(s, d, what, asked, made) {
                              Some(next) => next
                              None =>
                                match moved_by(s, d, what, asked, made) {
                                  Some(next) => next
                                  None =>
                                    raise Unfit(
                                      "There is no such change of a drawing.",
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    @drawing.keep_drawings(
      s.model.design,
      all.map(o => if o.id == d.id { next } else { o }),
    )
    number_new_lists(s, [d], [next])
  })
  if error != "" {
    made.clear()
  }
  made["error"] = Json::string(error)
  Json::object(made).stringify()
}

///|
/// The points of `picks`, one or two, in millimetres on the sheet.
fn asked_picks(asked : Map[String, Json]) -> Array[@values.Vec2] raise Unfit {
  guard asked.get("picks") is Some(Array(items)) else {
    raise Unfit("Nothing was picked.")
  }
  items.map(item => {
    guard asked_point(Map([("at", item)])) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    at
  })
}

///|
/// The ends and corners of a cutting line, `line`, on the sheet.
fn asked_line(asked : Map[String, Json]) -> Array[@values.Vec2] raise Unfit {
  guard asked.get("line") is Some(Array(items)) && items.length() >= 2 else {
    raise Unfit("The cutting line needs two ends.")
  }
  items.map(item => {
    guard asked_point(Map([("at", item)])) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    at
  })
}

///|
/// A small whole number asked for.
fn asked_whole(asked : Map[String, Json], key : String) -> Int32? {
  match asked.get(key) {
    Some(Number(n, ..)) if n.floor() == n && n.abs() <= 1000.0 =>
      Some(n.to_int())
    _ => None
  }
}

///|
/// What a click at `at` on `view` picks, asked as `{drawing, view, at}`: `{kind, line}` with
/// `corner`, `centre`, `edge`, `circle` or `curve` and its points in millimetres from the lower
/// left corner of the paper, or `{}` where nothing is.
#export_name("drawing_pick")
pub fn drawing_pick(text : String) -> String {
  let found : Json = try {
    guard session.val is Some(s) &&
      @json.parse(text) is Object(asked) &&
      asked_point(asked) is Some(at) else {
      raise Unfit("Nothing was asked.")
    }
    let d = asked_drawing(s, asked)
    let back = rolled_to_end(s)
    defer back()
    match d.pick(asked_id(asked, "view"), at, bodies_to_draw(s)) {
      Some(picked) =>
        {
          "kind": Json::string(picked.kind),
          "line": Json::array(picked.line.map(on_paper)),
        }
      None => Json::object({})
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  found.stringify()
}

///|
/// `View 1 of 4: Meshing body ` of `View 1 of 4: Meshing body 7 of 69`.
fn kind_of_step(step : String) -> String {
  let words = match step.find(" body ") {
    Some(at) => step[:at]
    None => step[:]
  }
  words.to_owned()
}

///|
/// Do the next short steps, `steps` at most, of what showing a sheet needs, asked as `{drawing,
/// sheet, steps}`, or of what adding a view needs, asked as `{steps}`: `{text}`, the last thing
/// done, or "" when nothing is left. The page calls it until then, so that it can tell how far the
/// drawing is.
#export_name("drawing_ahead")
pub fn drawing_ahead(text : String) -> String {
  let mut last = ""
  try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let steps = match asked.get("steps") {
      Some(Number(n, ..)) if n >= 1.0 && n <= 1000.0 => n.to_int()
      _ => 1
    }
    let back = rolled_to_end(s)
    defer back()
    let bodies = bodies_to_draw(s)
    let views = if asked.get("sheet") is None {
      []
    } else {
      let d = asked_drawing(s, asked)
      let sheet = asked_sheet(d, asked)
      // A view that can't be read is refused where the sheet is shown.
      d.views
      .filter(v => v.sheet == sheet)
      .map(v => Some(d.resolve(v.id)) catch { _ => None })
    }
    for _ in 0..<steps {
      let mut step = ""
      if views.is_empty() {
        step = bodies.ahead().unwrap_or("")
      }
      for i, view in views {
        guard view is Some(view) else { continue }
        if bodies.ahead(view~) is Some(done) {
          step = "View \{i + 1} of \{views.length()}: \{done}"
          break
        }
      }
      if step == "" {
        break
      }
      // Another kind of step may take far longer, so the page counts them anew.
      let other = last != "" && kind_of_step(step) != kind_of_step(last)
      last = step
      if other {
        break
      }
    }
  } catch {
    _ => ()
  }
  Json::object({ "text": Json::string(last) }).stringify()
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
/// The name of the side a view looks from, or "" when it is none of the usual ones.
fn seen_from(basis : @values.Plane) -> String {
  side_towards(basis.x.cross(basis.y))
}

///|
/// The name of the usual view that looks from `toward`, or "".
fn side_towards(toward : @values.Vec3) -> String {
  for
    name in [
      "front", "back", "top", "bottom", "left", "right", "iso_front_right", "iso_front_left",
      "iso_back_right", "iso_back_left",
    ] {
    if @drawing.NamedView::of_name(name) is Some(side) {
      let own = side.basis()
      if (own.x.cross(own.y) - toward).len() < 1.0e-6 {
        return name
      }
    }
  }
  ""
}

///|
/// Roll the history to its end, as a drawing shows the whole design and reads some of it only when
/// it needs it. The answer puts the history back.
fn rolled_to_end(s : Session) -> () -> Unit {
  let marker = s.model.marker()
  s.model.set_marker(s.model.features().length())
  () => s.model.set_marker(marker)
}

///|
/// A sheet to look at: `{svg, size, views: [{id, name, kind, side, scale, at, box, error}], missing}`,
/// or `{error}`. A view's `side` is the name of the side it looks from, or "". Its `box` is `[left, bottom, right, top]` in millimetres from the lower left
/// corner of the paper, and its `style` how it is drawn; one that can't be drawn has `error` and is not in the picture. `missing`
/// names what else the sheet holds that isn't in the picture, and `left_out` what the design itself
/// leaves off it: the page must show both. `written_on` tells the rest of the answer.
#export_name("drawing_show")
pub fn drawing_show(text : String) -> String {
  guard session.val is Some(s) else {
    return "{\"error\":\"No design is open.\"}"
  }
  let back = rolled_to_end(s)
  defer back()
  let answer : Json = try {
    let (d, picture) = asked_picture(s, text)
    // None where the bodies can't be drawn: a view tells why.
    let flats = bodies_to_draw(s).sheet_metal() catch { _ => [] }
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
        "side": Json::string(
          match seen {
            Some(r) => seen_from(r.basis)
            None => ""
          },
        ),
        "hidden": Json::boolean(seen is Some({ hidden: true, .. })),
        "tangent": Json::boolean(seen is Some({ tangent_edges: true, .. })),
        "style": Json::string(d.style_of(v.id).name()) catch {
          _ => Json::string("")
        },
        "left_out_marks": match (d.automatic_marks(v.id) catch { _ => None }) {
          Some(n) => whole(n)
          None => Json::null()
        },
        "breaks": match seen {
          Some({ breaks: Some(b), .. }) => whole(b.bands.length())
          _ => whole(0)
        },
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
    let out : Map[String, Json] = Map([])
    written_on(d, picture, out)
    toleranced_on(d, picture, out)
    if @json.parse(text) is Object(asked) {
      furnished_on(d, asked_sheet(d, asked), picture, out)
      out["tags"] = Json::array(revision_tags(d, asked_sheet(d, asked)))
      drawn_there(d, asked_sheet(d, asked), picture, s.model, out)
      out["spacing"] = number(Some(d.dimension_spacing()))
    }
    for
      key, value in {
        "svg": Json::string(picture.scene.to_svg(dpi=120.0)),
        "size": on_paper(picture.scene.size),
        "views": Json::array(views),
        // The bodies a flat pattern view can be made of.
        "flats": Json::array(flats.map(name => Json::string(name))),
        "dimensions": Json::array(
          picture.dimensions.map(d => {
            let b = d.box
            Json::object({
              "id": id_text(d.id),
              "view": id_text(d.view),
              "decimals": number(Some(d.decimals.to_double())),
              "text": Json::string(d.text),
              "box": Json::array(
                [b.min.x, b.min.y, b.max.x, b.max.y].map(x => number(Some(x))),
              ),
            })
          }),
        ),
        "missing": Json::array(
          [
            ..picture.missing,
            ..if picture.views.is_empty() {
              []
            } else {
              perforated(s.shown.filter(b => b.visible)).map(name => {
                "the holes of the perforation of \{name}"
              })
            },
          ].map(w => Json::string(w)),
        ),
      } {
      out[key] = value
    }
    Json::object(out)
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// Put a sheet as a file in the memory, `kind` being "svg", "dxf" or "pdf", which holds every sheet
/// of the drawing when the request names none, "own", the drawing in a file that names the `design`'s
/// file, "template", the drawing's formats alone, or "imported",
/// the template that `drawing_import` read last: what went
/// wrong, "", or `{without: [{sheet, what: [text]}]}` where the file was made but lacks something;
/// `exported` then has the length. Refused while this port can't draw something on the sheet.
#export_name("drawing_file")
pub fn drawing_file(kind : String, text : String) -> String {
  exported_size.val = 0
  guard session.val is Some(s) else { return "No design is open." }
  let back = rolled_to_end(s)
  defer back()
  try {
    if kind == "imported" {
      guard imported.val is Some(template) else {
        raise Unfit("No sheet format was read.")
      }
      put(template.to_file())
      return ""
    }
    if kind == "own" {
      guard @json.parse(text)
        is Object({ "design": String(design), .. } as asked) else {
        raise Unfit("Nothing was asked.")
      }
      put(with_design_file(asked_drawing(s, asked), Some(design)).to_file())
      return ""
    }
    if kind == "template" {
      guard @json.parse(text) is Object(asked) else {
        raise Unfit("Nothing was asked.")
      }
      put(asked_drawing(s, asked).as_template().to_file())
      return ""
    }
    if kind == "pdf" {
      let (file, sheets) = asked_pdf(s, text)
      put(file)
      return file_lacks(sheets, dxf=false)
    }
    let (d, picture) = asked_picture(s, text)
    let file = match kind {
      "svg" => picture.to_svg()
      "dxf" => picture.to_dxf()
      _ => raise Unfit("There is no such kind of file.")
    }
    put(@utf8.encode(file))
    let name = match @json.parse(text) {
      Object(asked) => sheet_name(d, asked_sheet(d, asked))
      _ => ""
    }
    file_lacks([(name, picture)], dxf=kind == "dxf")
  } catch {
    e => reason(e)
  }
}
