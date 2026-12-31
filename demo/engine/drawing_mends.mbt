// The references of dimensions and balloons put right, revisions issued, and the distance of new
// dimensions.

///|
/// The name of a slot as the page knows it: `a`, `b`, `edge`, `face`, `origin` or a number.
fn slot_name(slot : @drawing.DimensionSlot) -> String {
  match slot {
    A => "a"
    B => "b"
    Edge => "edge"
    Face => "face"
    Origin => "origin"
    Point(i) => "\{i}"
  }
}

///|
fn asked_slot(asked : Map[String, Json]) -> @drawing.DimensionSlot raise Unfit {
  match asked_text(asked, "slot") {
    Some("a") => A
    Some("b") => B
    Some("edge") => Edge
    Some("face") => Face
    Some("origin") => Origin
    Some(text) => {
      let n = @string.parse_int(text) catch {
        _ => raise Unfit("The dimension has no such end.")
      }
      Point(n)
    }
    None => raise Unfit("Choose which end of the dimension.")
  }
}

///|
/// The ends of a stored dimension that a pick can be put on: each its slot and what it takes.
fn ends_of(record : Map[String, Json]) -> Array[(String, String)] {
  let numbered = (points : Array[Json]) => {
    points.mapi((i, _) => ("\{i}", "corner"))
  }
  let line = (end : Json) => {
    if end is Object({ "axis": _, .. }) {
      "axis"
    } else {
      "edge"
    }
  }
  match record.get("kind") {
    Some({ "linear": _, .. }) => [("a", "corner"), ("b", "corner")]
    Some({ "length": _, .. }) =>
      [("edge", "edge"), ("a", "corner"), ("b", "corner")]
    Some({ "radial": _, .. }) => [("edge", "edge")]
    Some({ "angle": { "a": a, "b": b, .. }, .. }) =>
      [("a", line(a)), ("b", line(b))]
    Some({ "chain": { "points": Array(points), .. }, .. }) => numbered(points)
    Some({ "baseline": { "targets": Array(points), .. }, .. })
    | Some({ "ordinate": { "targets": Array(points), .. }, .. }) =>
      [("origin", "corner"), ..numbered(points)]
    Some({ "faces": _, .. }) | Some({ "silhouettes": _, .. }) =>
      [("a", "face"), ("b", "face")]
    Some({ "cylinder": _, .. })
    | Some({ "sphere": _, .. })
    | Some({ "cone": _, .. })
    | Some({ "torus": _, .. }) => [("face", "face")]
    _ => []
  }
}

///|
/// Whose references find nothing or several things on a sheet, asked as `{drawing, sheet}`:
/// `{dimensions: [{id, view, ends: [{slot, takes, why}]}], balloons: [{id, why}]}`; and with `dimension`, all the
/// ends of that one as `{ends: [{slot, takes, why}]}`, `why` empty for one that is found.
#export_name("drawing_ends")
pub fn drawing_ends(text : String) -> String {
  let found : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let d = asked_drawing(s, asked)
    let back = rolled_to_end(s)
    defer back()
    guard d.to_json() is Object(record) else {
      raise Unfit("Nothing is there.")
    }
    let all = match record.get("dimensions") {
      Some(Array(all)) => all
      _ => []
    }
    let bodies = bodies_to_draw(s)
    let end = (slot : String, takes : String, why : String) => {
      Json::object({
        "slot": Json::string(slot),
        "takes": Json::string(takes),
        "why": Json::string(why),
      })
    }
    if asked.get("dimension") is Some(own) {
      let id = asked_id(asked, "dimension")
      let lost = d.lost_ends(id, bodies)
      let ends = all
        .iter()
        .find_first(x => x is Object({ "id": id, .. }) && id == own)
        .map(x => if x is Object(x) { ends_of(x) } else { [] })
        .unwrap_or([])
      let out = ends.map(e => {
        let why = match lost.iter().find_first(l => slot_name(l.slot) == e.0) {
          Some(l) => l.why
          None => ""
        }
        end(e.0, e.1, why)
      })
      // Any other is told when it is lost.
      for l in lost {
        if !ends.iter().any(e => e.0 == slot_name(l.slot)) {
          out.push(end(slot_name(l.slot), l.takes, l.why))
        }
      }
      { "ends": Json::array(out) }
    } else {
      let sheet = asked_sheet(d, asked)
      let views = d.views.filter(v => v.sheet == sheet).map(v => id_text(v.id))
      let out = []
      for x in all {
        guard x is Object({ "id": own, "view": view, .. }) &&
          views.contains(view) else {
          continue
        }
        let lost = d.lost_ends(
          asked_id(Map([("dimension", own)]), "dimension"),
          bodies,
        ) catch {
          _ => continue
        }
        if !lost.is_empty() {
          out.push(
            Json::object({
              "id": own,
              "view": view,
              "ends": Json::array(
                lost.map(l => end(slot_name(l.slot), l.takes, l.why)),
              ),
            }),
          )
        }
      }
      let check = d.review(
        [sheet],
        s.model,
        () => Ok(bodies),
        () => Ok(subject_of(s)) catch { e => Err(e) },
        match sheet_letters.val {
          Some(letters) => letters
          None => raise Unfit("The letters of the drawing are not there.")
        },
      )
      {
        "dimensions": Json::array(out),
        "balloons": Json::array(
          check.findings
          .filter(f => f.object is Balloon && f.kind is (Lost | Ambiguous))
          .map(f => {
            "id": id_text(f.id),
            "why": Json::string(sentence(f.why)),
          }),
        ),
      }
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  found.stringify()
}

///|
/// A change that puts a reference right, issues a revision or sets the distance of dimensions; None
/// for another kind of change.
fn mended(
  s : Session,
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
) -> @drawing.Drawing? raise {
  let picked = (bodies : @drawing.Bodies) => {
    guard asked_picks(asked) is [at] &&
      d.pick(asked_id(asked, "view"), at, bodies) is Some(picked) else {
      raise Unfit("There is no line of the view there.")
    }
    picked
  }
  let next = match what {
    "attach" => {
      let bodies = bodies_to_draw(s)
      let id = asked_id(asked, "dimension")
      let slot = asked_slot(asked)
      let lost = d.lost_ends(id, bodies).iter().any(l => l.slot == slot)
      let to = match (asked_text(asked, "body"), asked_text(asked, "face")) {
        (Some(body), Some(face)) => {
          let there = d.faces_for(id, slot, bodies)
          let fits = there.filter(f => f.body == body && f.name == face)
          match (fits, asked_whole(asked, "nth")) {
            ([one], _) => one.picked
            (_, Some(n)) if n >= 0 &&
              n < there.length() &&
              there[n].body == body &&
              there[n].name == face => there[n].picked
            _ => raise Unfit("The face is not there any more.")
          }
        }
        _ => picked(bodies)
      }
      if lost {
        d.repair_dimension(id, slot, to, bodies)
      } else {
        d.attach_dimension(id, slot, to, bodies)
      }
    }
    "attach_balloon" => {
      let bodies = bodies_to_draw(s)
      d.repair_balloon(asked_id(asked, "balloon"), picked(bodies), bodies)
    }
    "spacing" => {
      guard asked.get("mm") is Some(Number(mm, ..)) else {
        raise Unfit("The distance is a number of millimetres.")
      }
      d.set_dimension_spacing(mm)
    }
    "issue" => d.issue_revision(asked_id(asked, "revision"))
    "set_tag" =>
      d.set_revision_tag(
        asked_id(asked, "tag"),
        size?=match asked.get("size") {
          Some(Number(n, ..)) => Some(n)
          None => None
          _ => raise Unfit("The size of a tag is a number of millimetres.")
        },
        text?=asked_text(asked, "text"),
      )
    _ => return None
  }
  Some(next)
}
