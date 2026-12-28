///|
/// Whether the assembly stands on its `contacts` (`assembly.stability`), each `{at, occurrence?}`
/// with `at` a point of the world as the design stands: with `occurrence` it moves with that part.
/// `payload` is `{mass_kg, at, occurrence?}`; with `study` (its id) the answer has `samples` along
/// it. Answers `{mass, centre, polygon, margin, stable, tip: {from, to, angle}, samples: [[step,
/// margin, stable]], warnings, skipped: [{body, why}]}` in kg, mm and degrees, or `{error}`.
#export_name("stability")
pub fn stability(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let setting = s.model.joint_setting() catch { e => raise unjointed(e) }
    // A point of the world, in the frame of the part it is on.
    let anchored = (json : Json) => {
      guard json is Object(one) && vec(one.get("at")) is Some(at) else {
        raise Unfit("A place is missing.")
      }
      let out : Map[String, Json] = Map([])
      let point = match id_of(one.get("occurrence")) {
        Some(id) => {
          guard setting.worlds().get(id) is Some(world) &&
            world.inverse() is Some(back) else {
            raise Unfit("That part is not there any more.")
          }
          out["occurrence"] = Json::number(id.to_double())
          back.point(at)
        }
        None => at
      }
      out["point"] = point_json(point)
      if one.get("mass_kg") is Some(mass) {
        out["mass_kg"] = mass
      }
      Json::object(out)
    }
    let ask : Map[String, Json] = {
      "contacts": Json::array(list_of(asked.get("contacts")).map(anchored)),
    }
    if asked.get("payload") is Some(Object(_) as payload) {
      ask["payload"] = anchored(payload)
    }
    if asked.get("study") is Some(Number(_, ..) as study) {
      ask["study"] = study
    }
    let found = @motion.stability(s.model, ask) catch {
      e => raise unjointed(e)
    }
    let flat = (p : (Double, Double)) => {
      Json::array([number(Some(p.0)), number(Some(p.1))])
    }
    let out : Map[String, Json] = {
      "mass": number(Some(found.mass)),
      "centre": point_json(found.centre),
      "polygon": Json::array(found.polygon.map(flat)),
      "margin": number(Some(found.margin)),
      "stable": Json::boolean(found.stable),
      "samples": Json::array(
        found.samples.map(x => {
          Json::array([
            number(Some(x.step)),
            number(Some(x.margin)),
            Json::boolean(x.stable),
          ])
        }),
      ),
      "warnings": texts(found.warnings.map(sentence)),
      "skipped": Json::array(
        found.skipped.map(x => {
          Json::object({ "body": Json::string(x.0), "why": Json::string(x.1) })
        }),
      ),
    }
    if found.tip is Some(tip) {
      out["tip"] = {
        "from": flat(tip.about.0),
        "to": flat(tip.about.1),
        "angle": number(Some(tip.angle)),
      }
    }
    Json::object(out)
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// The pairs of parts that touch or overlap by design: `{act}` is `list`, `add` with `a`, `b` and
/// `reason`, or `remove` with `a` and `b`; a side is a body's title or a placement's number.
/// Answers `{pairs: [{a, b, a_side, b_side, gone, reason}]}`, or `{error}`.
#export_name("meant")
pub fn meant(text : String) -> String {
  let asked : Map[String, Json] = match
    (@json.parse(text) catch { _ => Json::null() }) {
    Object(asked) => asked
    _ => Map([])
  }
  let side = (key : String) => asked.get(key).unwrap_or(Json::null())
  let list = (s : Session) => {
    let pairs = Json::array(
      @assembly.intended_contacts(s.model).map(pair => {
        let shown = (one : @assembly.Side) => {
          let it = @assembly.shown(s.model, one)
          let given = match one {
            Occurrence(id) => Json::number(id.to_double())
            Body(name) | GoneBody(name) => Json::string(name)
          }
          (it, given)
        }
        let (a, a_side) = shown(pair.a)
        let (b, b_side) = shown(pair.b)
        Json::object({
          "a": Json::string(a.name),
          "b": Json::string(b.name),
          "a_side": a_side,
          "b_side": b_side,
          "gone": Json::boolean(!(a.found && b.found)),
          "reason": Json::string(pair.reason),
        })
      }),
    )
    Json::object({ "pairs": pairs })
  }
  let mut out = Json::null()
  let why = match asked.get("act") {
    Some("add") =>
      changed(
        s => {
          let reason = asked_text(asked, "reason").unwrap_or("")
          @assembly.add_intended_contact(s.model, side("a"), side("b"), reason)
          |> ignore
          out = list(s)
        },
        solve=false,
      )
    Some("remove") =>
      changed(
        s => {
          @assembly.remove_intended_contact(s.model, side("a"), side("b"))
          |> ignore
          out = list(s)
        },
        solve=false,
      )
    _ =>
      try {
        guard session.val is Some(s) else { raise Unfit("No design is open.") }
        out = list(s)
        ""
      } catch {
        e => reason(e)
      }
  }
  if why != "" {
    Json::object({ "error": Json::string(why) }).stringify()
  } else {
    out.stringify()
  }
}
