// What a thing on a sheet is and how all of them stand, several things moved at once, and what a
// new view or a break would come to before it is made.

///|
/// An answer of its own on the design at its end: what `tell` gives, or `{error}`.
fn told_of(
  text : String,
  tell : (Session, @drawing.Drawing, Map[String, Json]) -> Json raise,
) -> String {
  guard session.val is Some(s) else {
    return "{\"error\":\"No design is open.\"}"
  }
  let back = rolled_to_end(s)
  defer back()
  let answer : Json = try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    tell(s, asked_drawing(s, asked), asked)
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
fn sheet_picture(
  s : Session,
  d : @drawing.Drawing,
  sheet : UInt64,
) -> @drawing.SheetPicture raise {
  d.picture(
    sheet,
    () => Ok(bodies_to_draw(s)) catch { e => Err(e) },
    () => Ok(subject_of(s)) catch { e => Err(e) },
    sheet_letters.val,
  )
}

///|
/// The thing `id` on `{drawing, sheet}`: its kind, its record, how it stands and what belongs to
/// its kind, under SolidCraft's names, or `{error}`.
#export_name("drawing_inspect")
pub fn drawing_inspect(text : String) -> String {
  told_of(text, (s, d, asked) => {
    d.inspect(
      asked_id(asked, "id"),
      sheet_picture(s, d, asked_sheet(d, asked)),
      s.model,
      () => Ok(bodies_to_draw(s)) catch { e => Err(e) },
      () => Ok(subject_of(s)) catch { e => Err(e) },
    )
  })
}

///|
/// How the views and the dimensions of every sheet of `{drawing}` stand:
/// `{views, dimensions}`, each `[{id, sheet, status, why}]`, or `{error}`.
#export_name("drawing_status")
pub fn drawing_status(text : String) -> String {
  told_of(text, (s, d, _) => {
    let pictures = d.sheets.map(sheet => sheet_picture(s, d, sheet.id))
    let (views, dimensions) = d.status(pictures, s.model)
    let list = (all : Array[@drawing.Standing]) => {
      Json::array(
        all.map(one => {
          Json::object({
            "id": id_text(one.id),
            "sheet": id_text(one.sheet),
            "status": Json::string(one.status),
            "why": Json::string(one.why.unwrap_or("")),
          })
        }),
      )
    }
    Json::object({ "views": list(views), "dimensions": list(dimensions) })
  })
}

///|
/// The view that a projection from `view` to the place `at` on the sheet would be:
/// `{named, lined_up, scale}`, `named` the side it is seen from, or "", or `{error}`.
#export_name("drawing_projected")
pub fn drawing_projected(text : String) -> String {
  told_of(text, (_, d, asked) => {
    guard asked_point(asked) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    let view = asked_id(asked, "view")
    let one = d.projection_for(view, at - d.view_centre(view))
    Json::object({
      "named": Json::string(side_towards(one.x.cross(one.y))),
      "lined_up": Json::boolean(one.lined_up),
      "scale": Json::string("\{one.scale}"),
    })
  })
}

///|
/// By how many millimetres on the sheet a break of `view` between two `picks` makes its picture
/// shorter: `{shorter}`, or `{error}`.
#export_name("drawing_shorter")
pub fn drawing_shorter(text : String) -> String {
  told_of(text, (s, d, asked) => {
    let view = asked_id(asked, "view")
    let breaks = asked_break(d, view, asked, bodies_to_draw(s))
    let one = breaks.preview(d.resolve(view).scale)
    Json::object({ "shorter": number(Some(one.shortening_mm)) })
  })
}

///|
/// The break of a view between two picks, across the way they are further apart.
fn asked_break(
  d : @drawing.Drawing,
  view : UInt64,
  asked : Map[String, Json],
  bodies : @drawing.Bodies,
) -> @drawing.ViewBreaks raise {
  guard asked_picks(asked) is [a, b] else {
    raise Unfit("A break goes from one place of the view to another.")
  }
  let by = b - a
  let axis = if by.x.abs() >= by.y.abs() {
    @values.vec2(1.0, 0.0)
  } else {
    @values.vec2(0.0, 1.0)
  }
  let gap = match asked.get("gap") {
    Some(Number(n, ..)) => n
    _ => 5.0
  }
  d.break_between(view, a, b, axis, gap, bodies)
}

///|
/// What moves things on the sheet by a way, `at`: `move_objects` those of `things`, of the views in
/// `labels` their names; `drag_dimension` one by its text or its line. `made` gets `moved` and
/// `stayed`, each of these with why.
fn moved_by(
  s : Session,
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
  made : Map[String, Json],
) -> @drawing.Drawing? raise {
  if what != "move_objects" && what != "drag_dimension" {
    return None
  }
  guard asked_point(asked) is Some(by) else {
    raise Unfit("Say how far to move it.")
  }
  guard sheet_letters.val is Some(letters) else {
    raise Unfit("The letters are not there yet.")
  }
  if what == "drag_dimension" {
    let id = asked_id(asked, "dimension")
    return Some(d.drag_dimension(id, by, bodies_to_draw(s), letters))
  }
  let list = (name : String) => {
    match asked.get(name) {
      Some(Array(items)) =>
        items.map(item => asked_id(Map([("thing", item)]), "thing"))
      _ => []
    }
  }
  let done = d.move_objects(
    list("things"),
    by,
    bodies_to_draw(s),
    letters,
    labels=list("labels"),
    picture=sheet_picture(s, d, asked_sheet(d, asked)),
  )
  made["moved"] = Json::array(done.moved.map(id => id_text(id)))
  made["stayed"] = Json::array(
    done.stayed.map(one => {
      Json::object({ "id": id_text(one.0), "why": Json::string(one.1) })
    }),
  )
  Some(done.drawing)
}

///|
/// The faces that the end `slot` of the dimension `dimension` can go to, seen in its view or not:
/// `{faces: [{body, name, value, lines}]}`, `value` what it would then read, in millimetres or degrees, and `lines` the
/// face's edges on the sheet, or `{error}`.
#export_name("drawing_faces")
pub fn drawing_faces(text : String) -> String {
  told_of(text, (s, d, asked) => {
    let all = d.faces_for(
      asked_id(asked, "dimension"),
      asked_slot(asked),
      bodies_to_draw(s),
    )
    let at = (p : @values.Vec2) => {
      Json::array([Json::number(p.x), Json::number(p.y)])
    }
    let own = asked.get("dimension")
    let angle = d.to_json() is Object({ "dimensions": Array(stored), .. }) &&
      stored
      .iter()
      .any(x => {
        x is Object({ "id": id, "kind": Object({ "angle": _, .. }), .. }) &&
        Some(id) == own
      })
    Json::object({
      "faces": Json::array(
        all.map(f => {
          Json::object({
            "body": Json::string(f.body),
            "name": Json::string(f.name),
            "value": number(
              Some(if angle { f.value * 180.0 / @math.PI } else { f.value }),
            ),
            "lines": Json::array(f.lines.map(l => Json::array(l.map(at)))),
          })
        }),
      ),
    })
  })
}
