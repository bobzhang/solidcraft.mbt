// Tolerance frames and datums on a drawing, views put on another sheet, and views broken to be shorter.

///|
/// The drawing changed as `what` says, or None when it isn't one of these changes. The id of what
/// was made goes to `made`.
fn toleranced(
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
  // An edge picked on the view, or a dimension of a size.
  let on = () => {
    if asked.contains("dimension") {
      return @drawing.GdtOn::Dimension(asked_id(asked, "dimension"))
    }
    guard asked_picks(asked) is [at] &&
      d.pick(view(), at, bodies_to_draw(s)) is Some(picked) else {
      raise Unfit("There is no line of the view there.")
    }
    Picked(picked)
  }
  let told = (one : (@drawing.Drawing, UInt64)) => {
    made["gdt"] = id_text(one.1)
    one.0
  }
  let next = match what {
    "datum" =>
      told(
        d.add_datum_feature(
          view(),
          on(),
          place(),
          ids,
          letters?=asked_text(asked, "letters"),
        ),
      )
    "frame" =>
      told(d.add_feature_frame(view(), on(), place(), asked_frame(asked), ids))
    "set_frame" =>
      d.set_feature_frame(asked_id(asked, "gdt"), asked_frame(asked))
    "set_datum" =>
      d.set_datum_letters(
        asked_id(asked, "gdt"),
        asked_text(asked, "letters").unwrap_or(""),
      )
    "move_gdt" => d.move_gdt(asked_id(asked, "gdt"), place())
    "remove_gdt" => d.remove_gdt(asked_id(asked, "gdt"))
    "gdt_standard" => d.set_gdt_standard(asked.get("asme") is Some(True))
    "to_sheet" => {
      let sheet = asked_sheet(d, asked)
      let linked = asked.get("linked") is Some(True)
      let (next, views) = if asked.get("copy") is Some(True) {
        d.copy_view_to_sheet(
          view(),
          sheet,
          asked_point(asked),
          Some(linked),
          ids,
        )
      } else {
        d.move_view_to_sheet(view(), sheet, asked_point(asked), apart=!linked)
      }
      made["sheet"] = id_text(sheet)
      if views is [first, ..] {
        made["view"] = id_text(first)
      }
      next
    }
    "break" => {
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
      let bodies = bodies_to_draw(s)
      let breaks = d.break_between(view(), a, b, axis, gap, bodies)
      let (next, shorter) = d.break_view(view(), Some(breaks), bodies)
      made["shorter"] = number(Some(shorter))
      next
    }
    "mend" => d.break_view(view(), None, bodies_to_draw(s)).0
    _ => return None
  }
  Some(next)
}

///|
/// What a tolerance frame says: `characteristic`, `tolerance` in millimetres, `diameter`,
/// `material`, `projected` in millimetres, and `datums`, each a pair of letters and material.
fn asked_frame(asked : Map[String, Json]) -> @drawing.FrameSpec raise Unfit {
  guard asked.get("tolerance") is Some(Number(tolerance, ..)) else {
    raise Unfit("The tolerance is a number of millimetres.")
  }
  {
    characteristic: asked_text(asked, "characteristic").unwrap_or(""),
    tolerance,
    diameter: asked.get("diameter") is Some(True),
    material: asked_text(asked, "material").unwrap_or("none"),
    projected: match asked.get("projected") {
      Some(Number(n, ..)) => Some(n)
      _ => None
    },
    datums: list_of(asked.get("datums")).map(one => {
      guard one is [String(letters), String(material)] else {
        raise Unfit("A datum is given by its letters.")
      }
      (letters, material)
    }),
  }
}

///|
/// `gdt`, the frames and datums that are drawn; `to_check`, what is drawn and may be wrong; `asme`;
/// and `characteristics`: each word with why it can't be on a surface and why not on a size.
fn toleranced_on(
  d : @drawing.Drawing,
  picture : @drawing.SheetPicture,
  out : Map[String, Json],
) -> Unit {
  out["to_check"] = Json::array(picture.to_check.map(w => Json::string(w)))
  out["gdt"] = Json::array(
    picture.gdt.map(g => {
      Json::object({
        "id": id_text(g.id),
        "view": id_text(g.view),
        "datum": Json::boolean(g.datum),
        "text": Json::string(g.text),
        "attention": Json::string(g.attention),
        "box": box_json(g.box),
      })
    }),
  )
  out["asme"] = Json::boolean(d.reads_asme())
  let on_size = d.gdt_choices(true)
  out["characteristics"] = Json::array(
    d
    .gdt_choices(false)
    .mapi((i, one) => {
      [Json::string(one.0), Json::string(one.1), Json::string(on_size[i].1)]
    }),
  )
}
